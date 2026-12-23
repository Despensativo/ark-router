// SPDX-License-Identifier: GPL-2.0-only
/*
 * ARK Cone v1.0 — Zero-BTF IPv4 UDP Full Cone NAT1 (RFC 4787) + Anti-Port-Sweep Shield
 *
 * Key properties:
 *  - 100% BTF=n compatible (struct bpf_elf_map SEC("maps"), zero CO-RE, zero bpf_timer).
 *  - 3-instruction fast exit for all non-IPv4 / non-UDP packets (TCP, IPv6, ICMP untouched).
 *  - 1:1 external port preservation across 1024..65535 (consoles 3074/3478/3659/6672,
 *    WhatsApp/Discord 49152..65535) with atomic SMP CAS lock-free fallback probing.
 *  - Dynamic coexistence with miniupnpd NAT-PMP/UPnP leases & static DNAT:
 *    passive UPnP listeners (ts == 2) pass through to fw4 upnp_prerouting DNAT;
 *    active outbound sessions translate directly at TCX_INGRESS.
 *  - Direct-to-LAN wire spoofing drop at TCX_INGRESS.
 *  - Anti-Port-Sweep reverse-scan quarantine with outbound peer whitelist.
 *  - Exact RFC 768 zero-checksum handling + IPv4 UDP fragment tracking.
 */

#include <linux/bpf.h>
#include <linux/pkt_cls.h>
#include <linux/if_ether.h>
#include <linux/ip.h>
#include <linux/in.h>
#include <linux/udp.h>
#include <bpf/bpf_helpers.h>
#include <bpf/bpf_endian.h>

#include "ark_cone_common.h"

#ifndef ETH_P_8021Q
#define ETH_P_8021Q  0x8100
#endif
#ifndef ETH_P_8021AD
#define ETH_P_8021AD 0x88A8
#endif
#ifndef IP_MF
#define IP_MF        0x2000
#endif
#ifndef IP_OFFSET
#define IP_OFFSET    0x1FFF
#endif

#define ARK_FALLBACK_PROBES 24
#define ARK_FALLBACK_SPAN   (ARK_CONE_PORT_MAX_FALLBACK - ARK_CONE_PORT_MIN_DYNAMIC + 1U)
#define ARK_FRAG_TTL_NS     5000000000ULL /* 5s */

#define ARK_READ_ONCE(x)       (*(const volatile __typeof__(x) *)&(x))
#define ARK_WRITE_ONCE(x, val) do { *(volatile __typeof__(x) *)&(x) = (val); } while (0)

struct bpf_elf_map {
	__u32 type;
	__u32 size_key;
	__u32 size_value;
	__u32 max_elem;
	__u32 flags;
	__u32 id;
	__u32 pinning;
};

struct bpf_elf_map SEC("maps") ark_cone_cfg_map = {
	.type       = BPF_MAP_TYPE_ARRAY,
	.size_key   = sizeof(__u32),
	.size_value = sizeof(struct ark_cone_cfg),
	.max_elem   = 1,
};

struct bpf_elf_map SEC("maps") ark_port_table = {
	.type       = BPF_MAP_TYPE_ARRAY,
	.size_key   = sizeof(__u32),
	.size_value = sizeof(struct ark_port_slot),
	.max_elem   = ARK_CONE_PORT_COUNT,
};

struct bpf_elf_map SEC("maps") ark_int_map = {
	.type       = BPF_MAP_TYPE_LRU_HASH,
	.size_key   = sizeof(struct ark_int_key),
	.size_value = sizeof(struct ark_int_val),
	.max_elem   = ARK_CONE_INT_MAP_ENTRIES,
};

struct bpf_elf_map SEC("maps") ark_outbound_peers_map = {
	.type       = BPF_MAP_TYPE_LRU_HASH,
	.size_key   = sizeof(__be32),
	.size_value = sizeof(__u64),
	.max_elem   = ARK_CONE_PEERS_ENTRIES,
};

struct bpf_elf_map SEC("maps") ark_scanner_map = {
	.type       = BPF_MAP_TYPE_LRU_HASH,
	.size_key   = sizeof(__be32),
	.size_value = sizeof(struct ark_scanner_val),
	.max_elem   = ARK_CONE_SCANNER_ENTRIES,
};

struct bpf_elf_map SEC("maps") ark_frag_map = {
	.type       = BPF_MAP_TYPE_LRU_HASH,
	.size_key   = sizeof(struct ark_frag_key),
	.size_value = sizeof(struct ark_frag_val),
	.max_elem   = ARK_CONE_FRAG_ENTRIES,
};

struct bpf_elf_map SEC("maps") ark_cone_stats_map = {
	.type       = BPF_MAP_TYPE_PERCPU_ARRAY,
	.size_key   = sizeof(__u32),
	.size_value = sizeof(struct ark_cone_stats),
	.max_elem   = 1,
};

static __always_inline struct ark_cone_stats *get_stats(void)
{
	__u32 k = 0;

	return bpf_map_lookup_elem(&ark_cone_stats_map, &k);
}

static __always_inline struct ark_cone_cfg *get_cfg(void)
{
	__u32 k = 0;

	return bpf_map_lookup_elem(&ark_cone_cfg_map, &k);
}

static __always_inline __u64 live_ts(__u64 now)
{
	__u64 ts = now | 2ULL;

	return (ts <= ARK_TS_PASSIVE_UPNP) ? 3ULL : ts;
}

static __always_inline int parse_ipv4_offset(struct __sk_buff *skb, __u32 l2_mode,
					     __u32 *l3_off_out)
{
	void *data = (void *)(long)skb->data;
	void *data_end = (void *)(long)skb->data_end;

	if (l2_mode == ARK_CONE_L2_PPP) {
		__u8 *ver = data;

		if ((void *)(ver + 1) > data_end)
			return -1;
		if ((*ver >> 4) != 4)
			return -1;
		*l3_off_out = 0;
		return 0;
	}

	if (l2_mode == ARK_CONE_L2_AUTO) {
		if (skb->protocol == bpf_htons(ETH_P_IP)) {
			if (data + sizeof(struct ethhdr) <= data_end) {
				struct ethhdr *eth = data;

				if (eth->h_proto == bpf_htons(ETH_P_IP)) {
					*l3_off_out = sizeof(struct ethhdr);
					return 0;
				}
			}
			if (data + 1 <= data_end) {
				__u8 *ver = data;

				if ((*ver >> 4) == 4) {
					*l3_off_out = 0;
					return 0;
				}
			}
		}
	}

	/* Ethernet (possibly 1-2 VLAN tags) */
	struct ethhdr *eth = data;

	if ((void *)(eth + 1) > data_end)
		return -1;
	__be16 proto = eth->h_proto;
	__u32 off = sizeof(struct ethhdr);

#pragma unroll
	for (int i = 0; i < 2; i++) {
		if (proto == bpf_htons(ETH_P_8021Q) || proto == bpf_htons(ETH_P_8021AD)) {
			__u8 *vh = data + off;

			if ((void *)(vh + 4) > data_end)
				return -1;
			proto = *(__be16 *)(vh + 2);
			off += 4;
		}
	}
	if (proto != bpf_htons(ETH_P_IP))
		return -1;
	*l3_off_out = off;
	return 0;
}

static __always_inline int is_in_lan_nets(const struct ark_cone_cfg *cfg, __be32 addr)
{
	__u32 cnt = cfg->lan_cnt;

	if (cnt > ARK_CONE_MAX_LAN_NETS)
		cnt = ARK_CONE_MAX_LAN_NETS;

#pragma unroll
	for (__u32 i = 0; i < ARK_CONE_MAX_LAN_NETS; i++) {
		if (i >= cnt)
			break;
		if ((addr & cfg->lan_masks[i]) == cfg->lan_nets[i])
			return 1;
	}
	return 0;
}

static __always_inline int is_peer_whitelisted(__be32 remote_ip, __u64 now, __u64 ttl_ns)
{
	__u64 *ts = bpf_map_lookup_elem(&ark_outbound_peers_map, &remote_ip);

	if (!ts)
		return 0;
	if (now >= *ts && (now - *ts) <= ttl_ns)
		return 1;
	return 0;
}

static __always_inline void read_slot_consistent(struct ark_port_slot *slot,
						 __u64 *ts_out, __u64 *owner_out)
{
	__u64 ts1 = ARK_READ_ONCE(slot->last_seen_ns);

	if (ts1 < ARK_TS_PASSIVE_UPNP) {
		*ts_out = ts1;
		*owner_out = 0;
		return;
	}
	asm volatile("" ::: "memory");
	__u64 own = ARK_READ_ONCE(slot->owner);
	asm volatile("" ::: "memory");
	__u64 ts2 = ARK_READ_ONCE(slot->last_seen_ns);

	if (ts2 >= ARK_TS_PASSIVE_UPNP && (ts2 == ts1 || own == ARK_READ_ONCE(slot->owner))) {
		*ts_out = ts2;
		*owner_out = own;
	} else {
		*ts_out = ARK_TS_FREE;
		*owner_out = 0;
	}
}

static __always_inline int slot_is_expired(__u64 ts, __u64 owner, __u64 now, __u64 ttl_ns)
{
	__u16 flags = ark_owner_flags(owner);

	if (ts == ARK_TS_FREE)
		return 1;
	if (ts == ARK_TS_LOCKED)
		return 0;
	if (flags & (ARK_SLOT_DENY_CONE | ARK_SLOT_UPNP_PIN))
		return 0;
	if (now >= ts && (now - ts) > ttl_ns)
		return 1;
	return 0;
}

static __always_inline int try_claim_port(__u32 port, __u64 desired_owner,
					  __u32 int_ip_h, __u16 int_port_h,
					  __u64 now, __u64 ttl_ns)
{
	if (port < ARK_CONE_PORT_MIN_DYNAMIC || port > 65535U)
		return 0;

	struct ark_port_slot *slot = bpf_map_lookup_elem(&ark_port_table, &port);

	if (!slot)
		return 0;

	__u64 ts = ARK_READ_ONCE(slot->last_seen_ns);
	__u64 own = ARK_READ_ONCE(slot->owner);
	__u16 flags = ark_owner_flags(own);
	__u64 stamp = live_ts(now);

	/* Fast path: slot already owned by this exact (int_ip, int_port) */
	if (ts >= ARK_TS_PASSIVE_UPNP && !(flags & (ARK_SLOT_DENY_CONE | ARK_SLOT_RESERVED_HOST))) {
		if (ark_owner_ip(own) == int_ip_h && ark_owner_port(own) == int_port_h) {
			if (ts == ARK_TS_PASSIVE_UPNP) {
				/* Promote passive UPnP listener to active on first outbound */
				ARK_WRITE_ONCE(slot->last_seen_ns, stamp);
			} else {
				ARK_WRITE_ONCE(slot->last_seen_ns, stamp);
			}
			return 1;
		}
	}

	/* Can we claim this slot? Must be free or expired dynamic/host slot */
	if (!slot_is_expired(ts, own, now, ttl_ns))
		return 0;

	/* Atomic CAS transition: ts -> ARK_TS_LOCKED (1) */
	__u64 prev = __sync_val_compare_and_swap(&slot->last_seen_ns, ts, ARK_TS_LOCKED);

	if (prev != ts)
		return 0;

	ARK_WRITE_ONCE(slot->owner, desired_owner);
	asm volatile("" ::: "memory");
	ARK_WRITE_ONCE(slot->last_seen_ns, stamp);
	return 1;
}

static __always_inline int rewrite_udp_ipv4(struct __sk_buff *skb,
					    __u32 l3_off, __u32 l4_off,
					    int is_src,
					    __be32 old_ip, __be32 new_ip,
					    __be16 old_port, __be16 new_port,
					    int has_l4,
					    struct ark_cone_stats *st)
{
	if (old_ip != new_ip) {
		__u32 ip_csum_off = l3_off + 10U;
		__u32 ip_addr_off = l3_off + (is_src ? 12U : 16U);

		if (bpf_l3_csum_replace(skb, ip_csum_off, old_ip, new_ip, sizeof(new_ip)) < 0)
			return -1;

		if (has_l4) {
			__u16 old_uh_check = 0;

			if (bpf_skb_load_bytes(skb, l4_off + 6U, &old_uh_check, sizeof(old_uh_check)) < 0)
				return -1;
			if (old_uh_check == 0) {
				if (st)
					st->csum_zero_pkts++;
			} else {
				if (bpf_l4_csum_replace(skb, l4_off + 6U, old_ip, new_ip,
							BPF_F_PSEUDO_HDR | BPF_F_MARK_MANGLED_0 | sizeof(new_ip)) < 0)
					return -1;
				if (old_port != new_port) {
					if (bpf_l4_csum_replace(skb, l4_off + 6U, old_port, new_port,
								BPF_F_MARK_MANGLED_0 | sizeof(new_port)) < 0)
						return -1;
				}
			}
		}

		if (bpf_skb_store_bytes(skb, ip_addr_off, &new_ip, sizeof(new_ip), 0) < 0)
			return -1;
	}

	if (has_l4 && old_port != new_port) {
		__u32 p_off = l4_off + (is_src ? 0U : 2U);

		if (bpf_skb_store_bytes(skb, p_off, &new_port, sizeof(new_port), 0) < 0)
			return -1;
	}

	return 0;
}

static __always_inline void record_scanner_miss(struct ark_cone_cfg *cfg,
						__be32 src_ip, __u16 dport_h,
						__u64 now,
						struct ark_cone_stats *st)
{
	struct ark_scanner_val *sc = bpf_map_lookup_elem(&ark_scanner_map, &src_ip);

	if (!sc) {
		struct ark_scanner_val init = {
			.window_start_ns = now,
			.banned_until_ns = 0,
			.distinct_hits = 1,
			.last_p1 = dport_h,
			.last_p2 = 0,
			.last_p3 = 0,
		};
		bpf_map_update_elem(&ark_scanner_map, &src_ip, &init, BPF_ANY);
		return;
	}

	if (sc->banned_until_ns > now)
		return;

	if (now < sc->window_start_ns || (now - sc->window_start_ns) > cfg->sweep_window_ns) {
		sc->window_start_ns = now;
		sc->distinct_hits = 1;
		sc->last_p1 = dport_h;
		sc->last_p2 = 0;
		sc->last_p3 = 0;
		return;
	}

	if (dport_h == sc->last_p1 || dport_h == sc->last_p2 || dport_h == sc->last_p3)
		return;

	sc->last_p3 = sc->last_p2;
	sc->last_p2 = sc->last_p1;
	sc->last_p1 = dport_h;

	__u16 hits = sc->distinct_hits + 1U;

	sc->distinct_hits = hits;
	if (hits >= cfg->sweep_threshold) {
		sc->banned_until_ns = now + cfg->sweep_ban_ns;
		if (st)
			st->scanner_quarantines++;
	}
}

SEC("tc_eg")
int ark_cone_egress(struct __sk_buff *skb)
{
	struct ark_cone_cfg *cfg = get_cfg();

	if (!cfg || !cfg->enabled || cfg->wan_ipv4 == 0)
		return TC_ACT_UNSPEC;

	__u32 l3_off = 0;

	if (parse_ipv4_offset(skb, cfg->l2_mode, &l3_off) < 0)
		return TC_ACT_UNSPEC;

	struct iphdr iph;

	if (bpf_skb_load_bytes(skb, l3_off, &iph, sizeof(iph)) < 0)
		return TC_ACT_UNSPEC;
	if (iph.version != 4 || iph.protocol != IPPROTO_UDP)
		return TC_ACT_UNSPEC;
	if (iph.ihl < 5)
		return TC_ACT_UNSPEC;

	__u32 ihl_bytes = (__u32)iph.ihl * 4U;
	__u16 frag_raw = bpf_ntohs(iph.frag_off);
	__u16 frag_offset = frag_raw & IP_OFFSET;
	int is_mf = (frag_raw & IP_MF) != 0;
	__u64 now = bpf_ktime_get_ns();
	struct ark_cone_stats *st = get_stats();

	/* Record remote peer IP outbound to whitelist from Anti-Port-Sweep quarantine */
	if (cfg->anti_sweep) {
		__be32 dst = iph.daddr;

		bpf_map_update_elem(&ark_outbound_peers_map, &dst, &now, BPF_ANY);
	}

	/* Router local socket OR already fw4-masqueraded packet (Camera/IoT/Sensitive/Passive UPnP) */
	if (iph.saddr == cfg->wan_ipv4) {
		if (frag_offset == 0) {
			struct udphdr uh;

			if (bpf_skb_load_bytes(skb, l3_off + ihl_bytes, &uh, sizeof(uh)) == 0) {
				__u32 sport_h = bpf_ntohs(uh.source);

				if (sport_h >= ARK_CONE_PORT_MIN_DYNAMIC) {
					struct ark_port_slot *slot = bpf_map_lookup_elem(&ark_port_table, &sport_h);

					if (slot) {
						__u64 ts = ARK_READ_ONCE(slot->last_seen_ns);
						__u64 own = ARK_READ_ONCE(slot->owner);
						__u16 flags = ark_owner_flags(own);

						if (!(flags & (ARK_SLOT_UPNP_PIN | ARK_SLOT_DENY_CONE))) {
							if (ts == ARK_TS_FREE ||
							    (flags & ARK_SLOT_RESERVED_HOST) ||
							    (now >= ts && (now - ts) > cfg->udp_ttl_ns)) {
								__u64 new_own = ark_pack_owner(0, 0, ARK_SLOT_RESERVED_HOST);
								__u64 prev = __sync_val_compare_and_swap(&slot->last_seen_ns, ts, ARK_TS_LOCKED);

								if (prev == ts) {
									ARK_WRITE_ONCE(slot->owner, new_own);
									asm volatile("" ::: "memory");
									ARK_WRITE_ONCE(slot->last_seen_ns, live_ts(now));
								}
							}
						}
					}
				}
			}
		}
		if (st)
			st->local_router_passthru++;
		return TC_ACT_UNSPEC;
	}

	if (!is_in_lan_nets(cfg, iph.saddr))
		return TC_ACT_UNSPEC;

	/* Handle trailing IPv4 UDP fragments (no UDP header) */
	if (frag_offset != 0) {
		struct ark_frag_key fk = {
			.saddr = iph.saddr,
			.daddr = iph.daddr,
			.ip_id = bpf_ntohs(iph.id),
			.dir = 1,
			.pad = 0,
		};
		struct ark_frag_val *fv = bpf_map_lookup_elem(&ark_frag_map, &fk);

		if (fv && now >= fv->last_seen_ns && (now - fv->last_seen_ns) <= ARK_FRAG_TTL_NS) {
			if (rewrite_udp_ipv4(skb, l3_off, 0, 1, iph.saddr, fv->new_ip, 0, 0, 0, st) == 0) {
				if (st) {
					st->frag_pkts++;
					st->eg_nat_pkts++;
				}
			}
		}
		return TC_ACT_UNSPEC;
	}

	__u32 l4_off = l3_off + ihl_bytes;
	struct udphdr uh;

	if (bpf_skb_load_bytes(skb, l4_off, &uh, sizeof(uh)) < 0)
		return TC_ACT_UNSPEC;

	__u32 int_ip_h = bpf_ntohl(iph.saddr);
	__u16 int_port_h = bpf_ntohs(uh.source);

	/* Fast lookup in internal -> external map */
	struct ark_int_key ik = {
		.int_ip_h = int_ip_h,
		.int_port_h = int_port_h,
		.pad = 0,
	};
	__u32 ext_port_h = 0;
	__u64 stamp = live_ts(now);
	struct ark_int_val *iv = bpf_map_lookup_elem(&ark_int_map, &ik);

	if (iv && iv->ext_port_h >= ARK_CONE_PORT_MIN_DYNAMIC) {
		__u32 cand = iv->ext_port_h;
		struct ark_port_slot *slot = bpf_map_lookup_elem(&ark_port_table, &cand);

		if (slot) {
			__u64 ts = 0;
			__u64 own = 0;

			read_slot_consistent(slot, &ts, &own);
			if (ts >= ARK_TS_PASSIVE_UPNP &&
			    !(ark_owner_flags(own) & (ARK_SLOT_DENY_CONE | ARK_SLOT_RESERVED_HOST)) &&
			    ark_owner_ip(own) == int_ip_h &&
			    ark_owner_port(own) == int_port_h) {
				ext_port_h = cand;
				ARK_WRITE_ONCE(slot->last_seen_ns, stamp);
				iv->last_seen_ns = stamp;
			}
		}
	}

	/* Allocate new mapping: try 1:1 port preservation first! */
	if (ext_port_h == 0) {
		__u64 desired_owner = ark_pack_owner(int_ip_h, int_port_h, ARK_SLOT_DYNAMIC);

		if (int_port_h >= ARK_CONE_PORT_MIN_DYNAMIC &&
		    try_claim_port(int_port_h, desired_owner, int_ip_h, int_port_h,
				   now, cfg->udp_ttl_ns)) {
			ext_port_h = int_port_h;
			if (st)
				st->port_preserved_1to1++;
		} else {
			__u32 start = ARK_CONE_PORT_MIN_DYNAMIC +
				      (bpf_get_prandom_u32() % ARK_FALLBACK_SPAN);

#pragma clang loop unroll(disable)
			for (int i = 0; i < ARK_FALLBACK_PROBES; i++) {
				__u32 p = start + (__u32)i * 997U;

				if (p > ARK_CONE_PORT_MAX_FALLBACK)
					p = ARK_CONE_PORT_MIN_DYNAMIC +
					    ((p - ARK_CONE_PORT_MIN_DYNAMIC) % ARK_FALLBACK_SPAN);
				if (try_claim_port(p, desired_owner, int_ip_h, int_port_h,
						   now, cfg->udp_ttl_ns)) {
					ext_port_h = p;
					break;
				}
			}
			if (ext_port_h == 0)
				return TC_ACT_UNSPEC;
			if (st)
				st->port_remapped++;
		}

		struct ark_int_val new_iv = {
			.ext_port_h = (__u16)ext_port_h,
			.flags = ARK_SLOT_DYNAMIC,
			.pad = 0,
			.last_seen_ns = stamp,
		};
		bpf_map_update_elem(&ark_int_map, &ik, &new_iv, BPF_ANY);
	}

	/* If first fragment of a multi-fragment UDP datagram, record egress translation */
	if (is_mf) {
		struct ark_frag_key fk = {
			.saddr = iph.saddr,
			.daddr = iph.daddr,
			.ip_id = bpf_ntohs(iph.id),
			.dir = 1,
			.pad = 0,
		};
		struct ark_frag_val fv = {
			.new_ip = cfg->wan_ipv4,
			.pad = 0,
			.last_seen_ns = now,
		};
		bpf_map_update_elem(&ark_frag_map, &fk, &fv, BPF_ANY);
		if (st)
			st->frag_pkts++;
	}

	if (rewrite_udp_ipv4(skb, l3_off, l4_off, 1, iph.saddr, cfg->wan_ipv4,
			     uh.source, bpf_htons((__u16)ext_port_h), 1, st) == 0) {
		if (st)
			st->eg_nat_pkts++;
	}
	return TC_ACT_UNSPEC;
}

SEC("tc_in")
int ark_cone_ingress(struct __sk_buff *skb)
{
	struct ark_cone_cfg *cfg = get_cfg();

	if (!cfg || !cfg->enabled || cfg->wan_ipv4 == 0)
		return TC_ACT_UNSPEC;

	__u32 l3_off = 0;

	if (parse_ipv4_offset(skb, cfg->l2_mode, &l3_off) < 0)
		return TC_ACT_UNSPEC;

	struct iphdr iph;

	if (bpf_skb_load_bytes(skb, l3_off, &iph, sizeof(iph)) < 0)
		return TC_ACT_UNSPEC;
	if (iph.version != 4 || iph.protocol != IPPROTO_UDP)
		return TC_ACT_UNSPEC;
	if (iph.ihl < 5)
		return TC_ACT_UNSPEC;

	struct ark_cone_stats *st = get_stats();

	/* Direct-to-LAN wire spoofing defense: drop packets arriving from WAN addressed directly to LAN subnet */
	if (is_in_lan_nets(cfg, iph.daddr)) {
		if (st)
			st->spoof_drops++;
		return TC_ACT_SHOT;
	}

	if (iph.daddr != cfg->wan_ipv4)
		return TC_ACT_UNSPEC;

	__u32 ihl_bytes = (__u32)iph.ihl * 4U;
	__u16 frag_raw = bpf_ntohs(iph.frag_off);
	__u16 frag_offset = frag_raw & IP_OFFSET;
	int is_mf = (frag_raw & IP_MF) != 0;
	__u64 now = bpf_ktime_get_ns();

	/* Handle trailing IPv4 UDP fragments (no UDP header) */
	if (frag_offset != 0) {
		struct ark_frag_key fk = {
			.saddr = iph.saddr,
			.daddr = iph.daddr,
			.ip_id = bpf_ntohs(iph.id),
			.dir = 0,
			.pad = 0,
		};
		struct ark_frag_val *fv = bpf_map_lookup_elem(&ark_frag_map, &fk);

		if (fv && now >= fv->last_seen_ns && (now - fv->last_seen_ns) <= ARK_FRAG_TTL_NS) {
			if (rewrite_udp_ipv4(skb, l3_off, 0, 0, iph.daddr, fv->new_ip, 0, 0, 0, st) == 0) {
				if (st) {
					st->frag_pkts++;
					st->in_nat_pkts++;
				}
			}
		}
		return TC_ACT_UNSPEC;
	}

	__u32 l4_off = l3_off + ihl_bytes;
	struct udphdr uh;

	if (bpf_skb_load_bytes(skb, l4_off, &uh, sizeof(uh)) < 0)
		return TC_ACT_UNSPEC;

	__u32 dport_h = bpf_ntohs(uh.dest);
	struct ark_port_slot *slot = bpf_map_lookup_elem(&ark_port_table, &dport_h);

	if (!slot)
		return TC_ACT_UNSPEC;

	__u64 ts = 0;
	__u64 own = 0;

	read_slot_consistent(slot, &ts, &own);
	__u16 flags = ark_owner_flags(own);
	__u32 int_ip_h = ark_owner_ip(own);
	__u16 int_port_h = ark_owner_port(own);

	/* Passive UPnP/NAT-PMP listener (before client outbound): let fw4 upnp_prerouting DNAT handle it! */
	if ((flags & ARK_SLOT_UPNP_PIN) && ts == ARK_TS_PASSIVE_UPNP)
		return TC_ACT_UNSPEC;

	int is_active_host = ((flags & ARK_SLOT_RESERVED_HOST) != 0) &&
			     (ts >= ARK_TS_PASSIVE_UPNP) &&
			     (now >= ts && (now - ts) <= cfg->udp_ttl_ns);

	int is_active_cone = (ts > ARK_TS_PASSIVE_UPNP) &&
			     !(flags & (ARK_SLOT_DENY_CONE | ARK_SLOT_RESERVED_HOST)) &&
			     (int_ip_h != 0) &&
			     (((flags & ARK_SLOT_UPNP_PIN) != 0) ||
			      (now >= ts && (now - ts) <= cfg->udp_ttl_ns));

	if (!is_active_cone) {
		if (cfg->anti_sweep &&
		    !(flags & ARK_SLOT_UPNP_PIN) &&
		    !is_active_host &&
		    dport_h >= ARK_CONE_PORT_MIN_DYNAMIC &&
		    !is_peer_whitelisted(iph.saddr, now, cfg->peer_ttl_ns)) {
			record_scanner_miss(cfg, iph.saddr, (__u16)dport_h, now, st);
		}
		return TC_ACT_UNSPEC;
	}

	/* Active Full Cone mapping found — enforce Anti-Port-Sweep quarantine on uncontacted scanners */
	if (cfg->anti_sweep && !is_peer_whitelisted(iph.saddr, now, cfg->peer_ttl_ns)) {
		__be32 src = iph.saddr;
		struct ark_scanner_val *sc = bpf_map_lookup_elem(&ark_scanner_map, &src);

		if (sc && sc->banned_until_ns > now) {
			if (st)
				st->scanner_drops++;
			return TC_ACT_UNSPEC; /* Leave daddr == wan_ipv4 so fw4 input_wan drops silently */
		}
	}

	__be32 new_dst = bpf_htonl(int_ip_h);
	__be16 new_dport = bpf_htons(int_port_h);

	if (is_mf) {
		struct ark_frag_key fk = {
			.saddr = iph.saddr,
			.daddr = iph.daddr,
			.ip_id = bpf_ntohs(iph.id),
			.dir = 0,
			.pad = 0,
		};
		struct ark_frag_val fv = {
			.new_ip = new_dst,
			.pad = 0,
			.last_seen_ns = now,
		};
		bpf_map_update_elem(&ark_frag_map, &fk, &fv, BPF_ANY);
		if (st)
			st->frag_pkts++;
	}

	if (rewrite_udp_ipv4(skb, l3_off, l4_off, 0, iph.daddr, new_dst,
			     uh.dest, new_dport, 1, st) == 0) {
		if (st) {
			st->in_nat_pkts++;
			if (flags & ARK_SLOT_UPNP_PIN)
				st->upnp_pin_hits++;
		}
	}
	return TC_ACT_UNSPEC;
}

char _license[] SEC("license") = "GPL";
