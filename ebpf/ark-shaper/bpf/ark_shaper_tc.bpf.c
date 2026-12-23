// SPDX-License-Identifier: GPL-2.0
/*
 * ARK Shaper v2 — Hybrid EDT + Universal Full-MTU Sparse Boost + Anti-Swarm eBPF TC Dataplane
 *
 * Designed to pair with sch_fq (single-queue or mq + per-TXQ fq) on Linux 6.12:
 *  - Universal L2/L3/L4 parser: Ethernet (IPv4, IPv6, 802.1Q/802.1AD, PPPoE Session,
 *    ARP, 802.1X PAE, LLDP), pure L3 ARPHRD_PPP (pppoe-wan), and L4 ports/SPIs across
 *    TCP, UDP, SCTP, UDP-Lite, DCCP, ESP, AH, ICMP, ICMPv6 (with PMTUD protection),
 *    plus 3-tuple fallback for GRE, IPIP, SIT, IGMP, OSPF.
 *  - 4096-flow LRU hash tracking sparse cadence/credit up to full MTU (1600 B, covering
 *    56B VoIP/ACKs, 600B Web/QUIC, and 1380-1500B probes/frames at < ~1.5 Mbps) + DSCP
 *    tiers (EF/VA/CS5/CS4/AF41 vs CS1/LE scavenger), guarded by a 25% aggregate link
 *    fast-lane budget against connection/SYN floods.
 *  - 512-entry LRU Anti-Torrent / P2P uTP & DHT swarm shield detecting high-fanout
 *    local source ports (>= 6 peers + depleted port credit, or >= 12 peers in 250 ms),
 *    blocking sparse boost and demoting to sch_fq Band 2 (ARK_PRIO_BULK).
 *  - Lock-free Q32 fixed-point EDT engine (zero 64-bit division, 0.5-ns rounding across
 *    0.1 Mbps..100 Gbps, atomic 64-bit CMPXCHG virtual clock).
 *  - Safe TCX chaining via TC_ACT_UNSPEC (TCX_NEXT) so co-resident TC/TCX hooks such as
 *    einat-ebpf always execute cleanly on admitted packets.
 */

#include <linux/bpf.h>
#include <linux/pkt_cls.h>
#include <linux/if_ether.h>
#include <linux/ip.h>
#include <linux/ipv6.h>
#include <linux/in.h>
#include <linux/tcp.h>
#include <linux/udp.h>
#include <linux/icmp.h>
#include <linux/icmpv6.h>
#include <bpf/bpf_helpers.h>
#include <bpf/bpf_endian.h>

#include "ark_shaper_common.h"

#ifndef ETH_P_8021Q
#define ETH_P_8021Q   0x8100
#endif
#ifndef ETH_P_8021AD
#define ETH_P_8021AD  0x88A8
#endif
#ifndef ETH_P_PPP_SES
#define ETH_P_PPP_SES 0x8864
#endif
#ifndef ETH_P_PPP_DISC
#define ETH_P_PPP_DISC 0x8863
#endif
#ifndef ETH_P_PAE
#define ETH_P_PAE     0x888E
#endif
#ifndef ETH_P_LLDP
#define ETH_P_LLDP    0x88CC
#endif

#ifndef IPPROTO_DCCP
#define IPPROTO_DCCP    33
#endif
#ifndef IPPROTO_ESP
#define IPPROTO_ESP     50
#endif
#ifndef IPPROTO_AH
#define IPPROTO_AH      51
#endif
#ifndef IPPROTO_SCTP
#define IPPROTO_SCTP    132
#endif
#ifndef IPPROTO_UDPLITE
#define IPPROTO_UDPLITE 136
#endif

#define PPP_PROTO_IP    0x0021
#define PPP_PROTO_IPV6  0x0057

/* TC / sch_fq priority bands (sch_fq prio2band maps 6 -> band 0, 0 -> band 1, 2 -> band 2) */
#define ARK_PRIO_INTERACTIVE 6U
#define ARK_PRIO_BESTEFFORT  0U
#define ARK_PRIO_BULK        2U

/* Sparse flow token bucket constants (v2 full-MTU capable):
 * Normal refill: (dt >> 12) - (dt >> 14) = ~183 B/ms (~1.46 Mbps)
 * High-DSCP refill: dt >> 11 = ~488 B/ms (~3.90 Mbps)
 */
#define ARK_SPARSE_INIT_CREDIT  3600
#define ARK_SPARSE_MAX_CREDIT   4800
#define ARK_DSCP_MAX_CREDIT     6400

/* Anti-swarm per-source-port token bucket (~366 B/ms = ~2.93 Mbps aggregate per port) */
#define ARK_SWARM_INIT_CREDIT   9600
#define ARK_SWARM_MAX_CREDIT    12000
#define ARK_SWARM_WINDOW_NS     250000000ULL

/* Aggregate sparse fast-lane burst & horizon (caps sparse fast-lane to <= 25% of link) */
#define ARK_SPARSE_LANE_BURST_NS 4000000ULL
#define ARK_SPARSE_LANE_LIMIT_NS 8000000ULL

#define ARK_READ_ONCE(x)  (*(const volatile __typeof__(x) *)&(x))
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

struct bpf_elf_map SEC("maps") ark_cfg_map = {
	.type       = BPF_MAP_TYPE_ARRAY,
	.size_key   = sizeof(__u32),
	.size_value = sizeof(struct ark_shaper_cfg),
	.max_elem   = 1,
};

struct bpf_elf_map SEC("maps") ark_state_map = {
	.type       = BPF_MAP_TYPE_ARRAY,
	.size_key   = sizeof(__u32),
	.size_value = sizeof(struct ark_edt_state),
	.max_elem   = 1,
};

struct bpf_elf_map SEC("maps") ark_flow_map = {
	.type       = BPF_MAP_TYPE_LRU_HASH,
	.size_key   = sizeof(struct ark_flow_key),
	.size_value = sizeof(struct ark_flow_state),
	.max_elem   = ARK_FLOW_MAP_ENTRIES,
};

struct bpf_elf_map SEC("maps") ark_swarm_map = {
	.type       = BPF_MAP_TYPE_LRU_HASH,
	.size_key   = sizeof(struct ark_swarm_key),
	.size_value = sizeof(struct ark_swarm_state),
	.max_elem   = ARK_SWARM_MAP_ENTRIES,
};

struct bpf_elf_map SEC("maps") ark_stats_map = {
	.type       = BPF_MAP_TYPE_PERCPU_ARRAY,
	.size_key   = sizeof(__u32),
	.size_value = sizeof(struct ark_telemetry),
	.max_elem   = 1,
};

struct parsed_pkt {
	struct ark_flow_key key;
	__u8 dscp;
	__u8 ecn;
	__u8 is_ctrl;       /* ARP, 802.1X, LLDP, LCP/IPCP, ICMPv6 ND/RA, PMTUD */
	__u8 is_pppoe_ses;  /* Encapsulated inside ETH_P_PPP_SES on Ethernet */
	__u8 is_small_hint; /* ICMP, DNS/NTP, TCP SYN/FIN/RST or pure small ACK */
};

struct vlan_hdr_min {
	__be16 h_vlan_TCI;
	__be16 h_vlan_encapsulated_proto;
} __attribute__((packed));

struct pppoe_ses_hdr_min {
	__u8   ver_type;
	__u8   code;
	__be16 sid;
	__be16 length;
	__be16 ppp_proto;
} __attribute__((packed));

struct ipv6_ext_min {
	__u8 nexthdr;
	__u8 hdrlen;
} __attribute__((packed));

struct l4_ports_min {
	__be16 sport;
	__be16 dport;
} __attribute__((packed));

static __always_inline int is_high_prio_dscp(__u8 dscp)
{
	/* EF (46), VA (44), CS5 (40), CS4 (32), CS6 (48), CS7 (56), AF41 (34) */
	return (dscp == 46 || dscp == 44 || dscp == 40 || dscp == 32 ||
		dscp == 48 || dscp == 56 || dscp == 34);
}

static __always_inline int is_bulk_dscp(__u8 dscp)
{
	/* CS1 Scavenger (8) or LE (1) */
	return (dscp == 8 || dscp == 1);
}

static __always_inline int is_exempt_service_port(__u16 host_port)
{
	return (host_port == 53 || host_port == 123 || host_port == 67 ||
		host_port == 68 || host_port == 546 || host_port == 547);
}

static __always_inline void parse_l4(void *l4, void *data_end, __u8 proto,
				     __u32 pkt_len, __u32 gso_segs,
				     struct parsed_pkt *out)
{
	if (proto == IPPROTO_TCP) {
		struct tcphdr *th = l4;
		if ((void *)(th + 1) > data_end)
			return;
		out->key.src_port = th->source;
		out->key.dst_port = th->dest;
		__u8 flags = ((__u8 *)th)[13];
		if ((flags & 0x07) && pkt_len <= 160)
			out->is_small_hint = 1;
		else if ((flags & 0x10) && !(flags & 0x08) && gso_segs <= 1 && pkt_len <= 128)
			out->is_small_hint = 1;
	} else if (proto == IPPROTO_UDP || proto == IPPROTO_UDPLITE) {
		struct udphdr *uh = l4;
		if ((void *)(uh + 1) > data_end)
			return;
		out->key.src_port = uh->source;
		out->key.dst_port = uh->dest;
		__u16 sp = bpf_ntohs(uh->source);
		__u16 dp = bpf_ntohs(uh->dest);
		if (is_exempt_service_port(sp) || is_exempt_service_port(dp))
			out->is_small_hint = 1;
	} else if (proto == IPPROTO_SCTP || proto == IPPROTO_DCCP) {
		struct l4_ports_min *ph = l4;
		if ((void *)(ph + 1) > data_end)
			return;
		out->key.src_port = ph->sport;
		out->key.dst_port = ph->dport;
	} else if (proto == IPPROTO_ESP) {
		/* IPSec ESP: 32-bit SPI at offset 0..4 */
		struct l4_ports_min *esp_spi = l4;
		if ((void *)(esp_spi + 1) > data_end)
			return;
		out->key.src_port = esp_spi->sport;
		out->key.dst_port = esp_spi->dport;
	} else if (proto == IPPROTO_AH) {
		/* IPSec AH: 32-bit SPI at offset 4..8 */
		if ((void *)((__u8 *)l4 + 8) > data_end)
			return;
		struct l4_ports_min *ah_spi = (struct l4_ports_min *)((__u8 *)l4 + 4);
		out->key.src_port = ah_spi->sport;
		out->key.dst_port = ah_spi->dport;
	} else if (proto == IPPROTO_ICMP) {
		struct icmphdr *ic = l4;
		if ((void *)(ic + 1) > data_end)
			return;
		out->key.src_port = ic->un.echo.id;
		out->key.dst_port = ((__u16)ic->type << 8) | ic->code;
		out->is_small_hint = 1;
		/* Path MTU Discovery: Destination Unreachable (3) / Fragmentation Needed (4) */
		if (ic->type == 3 && ic->code == 4)
			out->is_ctrl = 1;
	} else if (proto == IPPROTO_ICMPV6) {
		struct icmp6hdr *ic6 = l4;
		if ((void *)(ic6 + 1) > data_end)
			return;
		out->key.src_port = ic6->icmp6_dataun.u_echo.identifier;
		out->key.dst_port = ((__u16)ic6->icmp6_type << 8) | ic6->icmp6_code;
		out->is_small_hint = 1;
		/* ICMPv6 Packet Too Big (2) + Neighbor Discovery / RA / RS (133..136) */
		if (ic6->icmp6_type == 2 || (ic6->icmp6_type >= 133 && ic6->icmp6_type <= 136))
			out->is_ctrl = 1;
	}
}

static __always_inline int parse_l3_ipv4(void *l3, void *data_end,
					 __u32 pkt_len, __u32 gso_segs,
					 struct parsed_pkt *out)
{
	struct iphdr *iph = l3;
	if ((void *)(iph + 1) > data_end)
		return -1;
	if (iph->version != 4 || iph->ihl < 5)
		return -1;

	__u8 tos = iph->tos;
	out->dscp = tos >> 2;
	out->ecn = tos & 0x03;
	out->key.family = 4;
	out->key.proto = iph->protocol;
	out->key.src_ip[0] = iph->saddr;
	out->key.dst_ip[0] = iph->daddr;

	__u32 ihl_bytes = ((__u32)(iph->ihl & 0x0f)) << 2;
	if (ihl_bytes < 20 || ihl_bytes > 60)
		return 0;

	void *l4 = (void *)((__u8 *)l3 + ihl_bytes);
	if ((void *)((__u8 *)l4 + 4) > data_end)
		return 0;

	if (bpf_ntohs(iph->frag_off) & 0x1FFF)
		return 0;

	parse_l4(l4, data_end, iph->protocol, pkt_len, gso_segs, out);
	return 0;
}

static __always_inline int parse_l3_ipv6(void *l3, void *data_end,
					 __u32 pkt_len, __u32 gso_segs,
					 struct parsed_pkt *out)
{
	struct ipv6hdr *ip6 = l3;
	if ((void *)(ip6 + 1) > data_end)
		return -1;

	__u8 *raw = (__u8 *)ip6;
	if ((raw[0] >> 4) != 6)
		return -1;

	__u8 tc = ((raw[0] & 0x0f) << 4) | (raw[1] >> 4);
	out->dscp = tc >> 2;
	out->ecn = tc & 0x03;
	out->key.family = 6;

	__builtin_memcpy(out->key.src_ip, &ip6->saddr, 16);
	__builtin_memcpy(out->key.dst_ip, &ip6->daddr, 16);

	__u8 nexthdr = ip6->nexthdr;
	void *cursor = (void *)(ip6 + 1);

#pragma unroll
	for (int i = 0; i < 2; i++) {
		if (nexthdr == IPPROTO_HOPOPTS || nexthdr == IPPROTO_ROUTING ||
		    nexthdr == IPPROTO_DSTOPTS) {
			struct ipv6_ext_min *ext = cursor;
			if ((void *)(ext + 1) > data_end)
				break;
			__u32 ext_len = (((__u32)ext->hdrlen + 1U) << 3) & 0xFFU;
			if (ext_len < 8 || ext_len > 128)
				break;
			void *next_ptr = (void *)((__u8 *)cursor + ext_len);
			if (next_ptr > data_end)
				break;
			nexthdr = ext->nexthdr;
			cursor = next_ptr;
		} else if (nexthdr == IPPROTO_FRAGMENT) {
			if ((void *)((__u8 *)cursor + 8) > data_end)
				break;
			nexthdr = *((__u8 *)cursor);
			cursor = (void *)((__u8 *)cursor + 8);
		} else {
			break;
		}
	}

	out->key.proto = nexthdr;
	parse_l4(cursor, data_end, nexthdr, pkt_len, gso_segs, out);
	return 0;
}

static __always_inline int parse_packet(struct __sk_buff *skb, __u32 l2_mode,
					__u32 pkt_len, __u32 gso_segs,
					struct parsed_pkt *out)
{
	void *data = (void *)(long)skb->data;
	void *data_end = (void *)(long)skb->data_end;
	void *l3 = NULL;
	__u16 l3_proto = 0;

	if ((void *)((__u8 *)data + 1) > data_end)
		return -1;

	/* Pure L3 ARPHRD_PPP (pppoe-wan) */
	if (l2_mode == ARK_L2_NONE_PPP) {
		__u8 *b = data;
		__u8 ver = b[0] >> 4;
		if (ver == 4) {
			l3 = data;
			l3_proto = ETH_P_IP;
		} else if (ver == 6) {
			l3 = data;
			l3_proto = ETH_P_IPV6;
		} else if ((void *)(b + 4) <= data_end) {
			__u16 p2 = ((__u16)b[0] << 8) | b[1];
			if (p2 == PPP_PROTO_IP) {
				l3 = b + 2;
				l3_proto = ETH_P_IP;
			} else if (p2 == PPP_PROTO_IPV6) {
				l3 = b + 2;
				l3_proto = ETH_P_IPV6;
			} else if (p2 >= 0x8000) {
				out->is_ctrl = 1;
				return 0;
			} else if (b[0] == 0xff && b[1] == 0x03) {
				__u16 p4 = ((__u16)b[2] << 8) | b[3];
				if (p4 == PPP_PROTO_IP) {
					l3 = b + 4;
					l3_proto = ETH_P_IP;
				} else if (p4 == PPP_PROTO_IPV6) {
					l3 = b + 4;
					l3_proto = ETH_P_IPV6;
				} else {
					out->is_ctrl = 1;
					return 0;
				}
			}
		}
		goto dispatch_l3;
	}

	if (l2_mode == ARK_L2_AUTO) {
		__u8 *b = data;
		if ((void *)(b + sizeof(struct ethhdr)) > data_end) {
			if ((b[0] >> 4) == 4) {
				l3 = data;
				l3_proto = ETH_P_IP;
				goto dispatch_l3;
			}
			return -1;
		}
	}

	{
		struct ethhdr *eth = data;
		if ((void *)(eth + 1) > data_end)
			return -1;

		__u16 h_proto = bpf_ntohs(eth->h_proto);
		void *cursor = (void *)(eth + 1);

#pragma unroll
		for (int i = 0; i < 2; i++) {
			if (h_proto == ETH_P_8021Q || h_proto == ETH_P_8021AD) {
				struct vlan_hdr_min *vh = cursor;
				if ((void *)(vh + 1) > data_end)
					return -1;
				h_proto = bpf_ntohs(vh->h_vlan_encapsulated_proto);
				cursor = (void *)(vh + 1);
			}
		}

		/* L2 control frames: PPPoE Discovery, ARP, 802.1X EAPOL, LLDP */
		if (h_proto == ETH_P_PPP_DISC || h_proto == ETH_P_ARP ||
		    h_proto == ETH_P_PAE || h_proto == ETH_P_LLDP) {
			out->is_ctrl = 1;
			return 0;
		}

		if (h_proto == ETH_P_PPP_SES) {
			struct pppoe_ses_hdr_min *pppoe = cursor;
			if ((void *)(pppoe + 1) > data_end)
				return -1;
			out->is_pppoe_ses = 1;
			__u16 ppp_proto = bpf_ntohs(pppoe->ppp_proto);
			cursor = (void *)(pppoe + 1);
			if (ppp_proto == PPP_PROTO_IP) {
				l3 = cursor;
				l3_proto = ETH_P_IP;
			} else if (ppp_proto == PPP_PROTO_IPV6) {
				l3 = cursor;
				l3_proto = ETH_P_IPV6;
			} else {
				out->is_ctrl = 1;
				return 0;
			}
		} else if (h_proto == ETH_P_IP || h_proto == ETH_P_IPV6) {
			l3 = cursor;
			l3_proto = h_proto;
		} else if (l2_mode == ARK_L2_AUTO) {
			__u8 *b = data;
			__u8 ver = b[0] >> 4;
			if (ver == 4 && skb->protocol == bpf_htons(ETH_P_IP)) {
				l3 = data;
				l3_proto = ETH_P_IP;
			} else if (ver == 6 && skb->protocol == bpf_htons(ETH_P_IPV6)) {
				l3 = data;
				l3_proto = ETH_P_IPV6;
			}
		}
	}

dispatch_l3:
	if (!l3)
		return -1;
	if (l3_proto == ETH_P_IP)
		return parse_l3_ipv4(l3, data_end, pkt_len, gso_segs, out);
	if (l3_proto == ETH_P_IPV6)
		return parse_l3_ipv6(l3, data_end, pkt_len, gso_segs, out);
	return -1;
}

static __always_inline __u64 calc_edt_delay_ns(__u64 wire_bytes, __u64 ns_per_byte_q32)
{
	__u64 hi = ns_per_byte_q32 >> 16;
	__u64 lo = ns_per_byte_q32 & 0xFFFFULL;
	__u64 p_hi = wire_bytes * hi;
	__u64 p_lo = (wire_bytes * lo) >> 16;
	return (p_hi + p_lo + 0x8000ULL) >> 16;
}

static __always_inline __u64 codel_step_interval(__u64 base_interval_ns, __u16 count)
{
	if (count <= 1)
		return base_interval_ns;
	if (count <= 3)
		return (base_interval_ns * 3ULL) >> 2;
	if (count <= 7)
		return base_interval_ns >> 1;
	if (count <= 15)
		return base_interval_ns >> 2;
	if (count <= 31)
		return base_interval_ns >> 3;
	return base_interval_ns >> 4;
}

/* Detect BitTorrent uTP / DHT & high-fanout P2P source-port swarms */
static __always_inline int check_swarm_port(const struct parsed_pkt *pkt,
					    __u64 now, __u64 wire_bytes)
{
	__u8 proto = pkt->key.proto;
	if (proto != IPPROTO_UDP && proto != IPPROTO_TCP &&
	    proto != IPPROTO_UDPLITE && proto != IPPROTO_DCCP)
		return 0;
	if (pkt->key.src_port == 0)
		return 0;

	__u16 sp_host = bpf_ntohs(pkt->key.src_port);
	__u16 dp_host = bpf_ntohs(pkt->key.dst_port);
	if (is_exempt_service_port(sp_host) || is_exempt_service_port(dp_host))
		return 0;

	struct ark_swarm_key skey = {
		.src_port = pkt->key.src_port,
		.proto    = proto,
		.family   = pkt->key.family,
	};

	__u32 dst_tag = pkt->key.dst_ip[0] ^ pkt->key.dst_ip[1] ^
			pkt->key.dst_ip[2] ^ pkt->key.dst_ip[3] ^
			(((__u32)pkt->key.dst_port << 16) | (__u32)pkt->key.dst_port);
	if (dst_tag == 0)
		dst_tag = 1;

	struct ark_swarm_state *sw = bpf_map_lookup_elem(&ark_swarm_map, &skey);
	if (!sw) {
		struct ark_swarm_state init_sw = {
			.last_ns      = now,
			.port_credit  = ARK_SWARM_INIT_CREDIT - (__s32)wire_bytes,
			.last_dst_tag = dst_tag,
			.prev_dst_tag = 0,
			.fanout       = 1,
			.pad          = 0,
		};
		bpf_map_update_elem(&ark_swarm_map, &skey, &init_sw, BPF_ANY);
		return 0;
	}

	__u64 dt = now > sw->last_ns ? (now - sw->last_ns) : 0;
	sw->last_ns = now;

	/* Refill ~366 B/ms (~2.93 Mbps aggregate per local source port) */
	__u64 refill = (dt >> 11) - (dt >> 13);
	__s64 cred = (__s64)sw->port_credit + (__s64)refill;
	if (cred > ARK_SWARM_MAX_CREDIT)
		cred = ARK_SWARM_MAX_CREDIT;
	cred -= (__s64)wire_bytes;
	if (cred < -ARK_SWARM_MAX_CREDIT)
		cred = -ARK_SWARM_MAX_CREDIT;
	sw->port_credit = (__s32)cred;

	if (dt > (ARK_SWARM_WINDOW_NS << 2)) {
		sw->fanout = 1;
		sw->prev_dst_tag = 0;
		sw->last_dst_tag = dst_tag;
	} else {
		if (dt > ARK_SWARM_WINDOW_NS && sw->fanout > 1)
			sw->fanout = (sw->fanout >> 1) + 1;
		if (dst_tag != sw->last_dst_tag && dst_tag != sw->prev_dst_tag) {
			if (sw->fanout < 1024)
				sw->fanout += 1;
			sw->prev_dst_tag = sw->last_dst_tag;
			sw->last_dst_tag = dst_tag;
		}
	}

	if ((sw->fanout >= 6 && sw->port_credit < 0) || sw->fanout >= 12)
		return 1;
	return 0;
}

/* Atomic 4-iteration CAS fast-lane 25% link budget guard against SYN/new-flow floods */
static __always_inline __u8 try_claim_sparse_budget(struct ark_edt_state *st,
						    __u64 now, __u64 delay_ns)
{
	__u64 sp_floor = now > ARK_SPARSE_LANE_BURST_NS ?
			 (now - ARK_SPARSE_LANE_BURST_NS) : 0;
	__u64 sp_limit = now + ARK_SPARSE_LANE_LIMIT_NS;
	__u64 sp_cost = delay_ns << 2;

#pragma unroll
	for (int s = 0; s < 4; s++) {
		__u64 sp_cur = ARK_READ_ONCE(st->sparse_budget_ns);
		__u64 sp_base = sp_cur < sp_floor ? sp_floor : sp_cur;
		if (sp_base > sp_limit)
			return 0;
		__u64 sp_next = sp_base + sp_cost;
		if (__sync_val_compare_and_swap(&st->sparse_budget_ns,
						sp_cur, sp_next) == sp_cur) {
			ARK_WRITE_ONCE(st->last_sparse_ns, now);
			return 1;
		}
	}
	return 0;
}

SEC("tc")
int ark_shaper_egress(struct __sk_buff *skb)
{
	__u32 zero = 0;
	struct ark_shaper_cfg *cfg = bpf_map_lookup_elem(&ark_cfg_map, &zero);
	struct ark_edt_state *st = bpf_map_lookup_elem(&ark_state_map, &zero);
	struct ark_telemetry *stats = bpf_map_lookup_elem(&ark_stats_map, &zero);

	if (!cfg || !st || !stats)
		return TC_ACT_UNSPEC;

	if (cfg->ns_per_byte_q32 == 0 || cfg->rate_bps == 0) {
		skb->tstamp = 0;
		return TC_ACT_UNSPEC;
	}

	stats->pkts += 1;

	__u64 now = bpf_ktime_get_ns();
	__u32 segs = skb->gso_segs > 1 ? skb->gso_segs : 1U;
	__u32 base_len = skb->wire_len ? skb->wire_len : skb->len;

	__s64 adj = (__s64)base_len + (__s64)cfg->overhead_bytes * (__s64)segs;
	__u64 wire_bytes = adj > 64 ? (__u64)adj : 64ULL;

	struct parsed_pkt pkt = {};
	int parsed_ok = (parse_packet(skb, cfg->l2_mode, base_len, segs, &pkt) == 0);

	/* Critical L2/L3/PMTUD control frames never drop and bypass bulk queue */
	if (parsed_ok && pkt.is_ctrl) {
		skb->tstamp = now;
		skb->priority = ARK_PRIO_INTERACTIVE;
		stats->tx_pkts += 1;
		stats->wire_bytes += wire_bytes;
		stats->sparse_boosted += 1;
		stats->hist_lt_1ms += 1;
		return TC_ACT_UNSPEC;
	}

	__u64 delay_ns = calc_edt_delay_ns(wire_bytes, cfg->ns_per_byte_q32);
	__u64 target_ns = cfg->target_sojourn_ns ? cfg->target_sojourn_ns : 5000000ULL;
	__u64 max_ns = cfg->max_sojourn_ns ? cfg->max_sojourn_ns : 25000000ULL;
	__u64 interval_ns = cfg->interval_ns ? cfg->interval_ns : 20000000ULL;

	__u8 hi_dscp = (parsed_ok && is_high_prio_dscp(pkt.dscp)) ? 1 : 0;
	__u8 lo_dscp = (parsed_ok && is_bulk_dscp(pkt.dscp)) ? 1 : 0;
	__u8 is_swarm = (parsed_ok && !hi_dscp &&
			 (cfg->flags & ARK_CFG_F_SWARM_SHIELD) &&
			 check_swarm_port(&pkt, now, wire_bytes)) ? 1 : 0;
	__u8 is_sparse = 0;

	if (lo_dscp) {
		target_ns >>= 1; /* 2.5 ms scavenger target */
		max_ns >>= 1;    /* 12.5 ms scavenger ceiling */
	} else if (is_swarm) {
		target_ns = (target_ns * 3ULL) >> 2; /* 3.75 ms swarm target */
	}

	/* Peek current EDT backlog for per-flow COBALT-lite before committing horizon.
	 * Flows with positive sparse credit (sending < ~1.5 Mbps) NEVER receive AQM drops!
	 */
	__u64 snap_h = ARK_READ_ONCE(st->horizon_ns);
	__u64 est_sojourn = snap_h > now ? (snap_h - now) : 0;

	struct ark_flow_state *flow = NULL;
	struct ark_flow_state new_flow = {};
	__s32 flow_credit = 0;
	__u8 has_flow = 0;
	__u8 want_aqm_signal = 0;
	__u8 can_ecn = (parsed_ok && (pkt.ecn == 1 || pkt.ecn == 2) &&
			!pkt.is_pppoe_ses && (cfg->flags & ARK_CFG_F_ECN)) ? 1 : 0;

	if (parsed_ok && pkt.key.family != 0) {
		__u32 max_sparse_len = hi_dscp ? 1800U :
				       (cfg->sparse_max_pkt ? cfg->sparse_max_pkt : 1600U);

		flow = bpf_map_lookup_elem(&ark_flow_map, &pkt.key);
		if (!flow) {
			flow_credit = ARK_SPARSE_INIT_CREDIT - (__s32)wire_bytes;
			new_flow.last_seen_ns = now;
			new_flow.credit_bytes = flow_credit;
			new_flow.pkts = 1;

			if ((cfg->flags & ARK_CFG_F_SPARSE_BOOST) && !lo_dscp && !is_swarm &&
			    segs <= 1 && base_len <= max_sparse_len) {
				is_sparse = try_claim_sparse_budget(st, now, delay_ns);
			}

			if (!is_sparse && (flow_credit < 0 || is_swarm || lo_dscp) &&
			    est_sojourn > target_ns) {
				new_flow.above_target = 1;
				new_flow.next_mark_ns = now + codel_step_interval(interval_ns, 0);
			}

			if (bpf_map_update_elem(&ark_flow_map, &pkt.key, &new_flow, BPF_ANY) == 0)
				has_flow = 1;
		} else {
			has_flow = 1;
			__u64 dt = now > flow->last_seen_ns ? (now - flow->last_seen_ns) : 0;
			flow->last_seen_ns = now;
			flow->pkts += 1;

			/* Reset stale CoDel episode after an idle gap > interval_ns */
			if (dt > interval_ns) {
				flow->above_target = 0;
				flow->mark_count = 0;
			}

			__u64 refill = hi_dscp ? (dt >> 11) : ((dt >> 12) - (dt >> 14));
			__s32 max_cred = hi_dscp ? ARK_DSCP_MAX_CREDIT : ARK_SPARSE_MAX_CREDIT;
			__s64 cred = (__s64)flow->credit_bytes + (__s64)refill;
			if (cred > max_cred)
				cred = max_cred;

			cred -= (__s64)wire_bytes;
			if (cred < -max_cred)
				cred = -max_cred;
			flow_credit = (__s32)cred;
			flow->credit_bytes = flow_credit;

			if ((cfg->flags & ARK_CFG_F_SPARSE_BOOST) && !lo_dscp && !is_swarm &&
			    segs <= 1 && base_len <= max_sparse_len &&
			    (flow_credit >= 0 || (pkt.is_small_hint && flow_credit > -512))) {
				is_sparse = try_claim_sparse_budget(st, now, delay_ns);
			}

			if (!is_sparse && (flow_credit < 0 || is_swarm || lo_dscp)) {
				if (est_sojourn <= target_ns) {
					flow->above_target = 0;
					if (flow->mark_count > 0 && est_sojourn < (target_ns >> 1))
						flow->mark_count -= 1;
				} else {
					if (!flow->above_target) {
						flow->above_target = 1;
						__u64 step = codel_step_interval(interval_ns, flow->mark_count);
						flow->next_mark_ns = now + step;
					} else if (now >= flow->next_mark_ns) {
						if (flow->mark_count < 64)
							flow->mark_count += 1;
						__u64 step = codel_step_interval(interval_ns, flow->mark_count);
						flow->next_mark_ns = now + step;
						want_aqm_signal = 1;
					}
				}
			}
		}
	}

	if (!is_sparse && !has_flow && est_sojourn > ((target_ns + max_ns) >> 1))
		want_aqm_signal = 1;

	if (is_swarm)
		stats->swarm_demoted += 1;

	/* Unresponsive ECN CE flow protection near max_ns */
	if (parsed_ok && pkt.ecn == 3 && !is_sparse && (flow_credit < 0 || is_swarm) &&
	    est_sojourn > (target_ns + ((max_ns - target_ns) * 3ULL >> 2))) {
		stats->aqm_drops += 1;
		return TC_ACT_SHOT;
	}

	/* COBALT-lite drop for Not-ECT bulk packets BEFORE advancing EDT horizon */
	if (want_aqm_signal && !can_ecn) {
		stats->aqm_drops += 1;
		return TC_ACT_SHOT;
	}

	/* Lock-free virtual clock update via bounded 64-bit atomic CMPXCHG.
	 * Sparse flows depart immediately (skb->tstamp = now, Band 0) so they get
	 * 4x horizon headroom (100 ms) and never suffer bulk tail-drops at 25 ms!
	 */
	__u64 burst_ns = cfg->burst_ns;
	__u64 floor_ns = now > burst_ns ? (now - burst_ns) : 0;
	__u64 limit_ns = is_sparse ? (max_ns << 2) : max_ns;
	__u64 depart_ns = now;
	__u64 sojourn_ns = 0;
	__u8 placed = 0;
	__u8 horizon_drop = 0;

#pragma unroll
	for (int i = 0; i < 8; i++) {
		__u64 cur = ARK_READ_ONCE(st->horizon_ns);
		__u64 base = cur < floor_ns ? floor_ns : cur;
		__u64 cur_soj = base > now ? (base - now) : 0;

		if (cur_soj > limit_ns) {
			horizon_drop = 1;
			break;
		}

		__u64 next_h = base + delay_ns;
		if (__sync_val_compare_and_swap(&st->horizon_ns, cur, next_h) == cur) {
			depart_ns = base < now ? now : base;
			sojourn_ns = cur_soj;
			placed = 1;
			break;
		}
	}

	if (horizon_drop) {
		stats->aqm_drops += 1;
		stats->horizon_drops += 1;
		return TC_ACT_SHOT;
	}

	if (!placed) {
#pragma unroll
		for (int j = 0; j < 8; j++) {
			__u64 cur_f = ARK_READ_ONCE(st->horizon_ns);
			if (cur_f >= floor_ns)
				break;
			if (__sync_val_compare_and_swap(&st->horizon_ns, cur_f, floor_ns) == cur_f)
				break;
		}
		__u64 prev = __sync_fetch_and_add(&st->horizon_ns, delay_ns);
		__u64 base = prev < floor_ns ? floor_ns : prev;
		__u64 cur_soj = base > now ? (base - now) : 0;
		if (cur_soj > limit_ns) {
			__sync_fetch_and_add(&st->horizon_ns, (~delay_ns) + 1ULL);
			stats->aqm_drops += 1;
			stats->horizon_drops += 1;
			return TC_ACT_SHOT;
		}
		depart_ns = base < now ? now : base;
		sojourn_ns = cur_soj;
	}

	ARK_WRITE_ONCE(st->last_update_ns, now);

	if (want_aqm_signal && can_ecn) {
		if (bpf_skb_ecn_set_ce(skb) > 0)
			stats->ecn_marks += 1;
	}

	__u64 eff_sojourn_ns = sojourn_ns;
	if (is_sparse) {
		skb->tstamp = now;
		skb->priority = ARK_PRIO_INTERACTIVE;
		eff_sojourn_ns = 0;
		stats->sparse_boosted += 1;
	} else {
		skb->tstamp = depart_ns;
		skb->priority = (lo_dscp || is_swarm) ? ARK_PRIO_BULK : ARK_PRIO_BESTEFFORT;
	}

	stats->tx_pkts += 1;
	stats->wire_bytes += wire_bytes;
	stats->sum_sojourn_ns += eff_sojourn_ns;
	if (eff_sojourn_ns > stats->max_sojourn_ns)
		stats->max_sojourn_ns = eff_sojourn_ns;

	if (eff_sojourn_ns < 1000000ULL)
		stats->hist_lt_1ms += 1;
	else if (eff_sojourn_ns < 5000000ULL)
		stats->hist_1_5ms += 1;
	else if (eff_sojourn_ns < 15000000ULL)
		stats->hist_5_15ms += 1;
	else
		stats->hist_gt_15ms += 1;

	/* TC_ACT_UNSPEC (-1 == TCX_NEXT) chains cleanly to einat-ebpf / subsequent TC hooks */
	return TC_ACT_UNSPEC;
}

char _license[] SEC("license") = "GPL";
