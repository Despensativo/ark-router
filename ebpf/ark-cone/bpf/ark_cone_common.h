/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * ARK Cone v1.0 — Shared ABI between C eBPF TCX dataplane and #![no_std] Rust controller.
 * 100% BTF=n compatible (zero CO-RE, zero bpf_timer, zero bpf_spin_lock).
 */
#ifndef ARK_CONE_COMMON_H
#define ARK_CONE_COMMON_H

#ifdef __BPF__
#include <linux/types.h>
#else
#include <stdint.h>
typedef uint8_t  __u8;
typedef uint16_t __u16;
typedef uint32_t __u32;
typedef uint64_t __u64;
typedef uint16_t __be16;
typedef uint32_t __be32;
#endif

#define ARK_CONE_PORT_COUNT        65536U
#define ARK_CONE_PORT_MIN_DYNAMIC  1024U
#define ARK_CONE_PORT_MAX_FALLBACK 65023U
#define ARK_CONE_INT_MAP_ENTRIES   8192U
#define ARK_CONE_PEERS_ENTRIES     4096U
#define ARK_CONE_SCANNER_ENTRIES   1024U
#define ARK_CONE_FRAG_ENTRIES      256U
#define ARK_CONE_MAX_LAN_NETS      4U

/* L2 encapsulation mode */
#define ARK_CONE_L2_AUTO  0U
#define ARK_CONE_L2_ETHER 1U
#define ARK_CONE_L2_PPP   2U

/* Slot ownership flags (stored in low 16 bits of ark_port_slot.owner) */
#define ARK_SLOT_DYNAMIC       (1U << 0)
#define ARK_SLOT_UPNP_PIN      (1U << 1)
#define ARK_SLOT_RESERVED_HOST (1U << 2)
#define ARK_SLOT_DENY_CONE     (1U << 3)
#define ARK_SLOT_FLAG_MASK     0xFFFFULL

/* Sentinel timestamps for lock-free SMP claiming */
#define ARK_TS_FREE   0ULL
#define ARK_TS_LOCKED 1ULL
#define ARK_TS_PASSIVE_UPNP 2ULL

/* Helper packing/unpacking (host byte order for IPv4 u32 and port u16) */
static __inline __u64 ark_pack_owner(__u32 ip_h, __u16 port_h, __u16 flags)
{
	return (((__u64)ip_h) << 32) | (((__u64)port_h) << 16) | ((__u64)flags);
}

static __inline __u32 ark_owner_ip(__u64 owner)
{
	return (__u32)(owner >> 32);
}

static __inline __u16 ark_owner_port(__u64 owner)
{
	return (__u16)((owner >> 16) & 0xFFFFULL);
}

static __inline __u16 ark_owner_flags(__u64 owner)
{
	return (__u16)(owner & 0xFFFFULL);
}

struct ark_cone_cfg {
	__u32 enabled;
	__be32 wan_ipv4;
	__be32 lan_nets[ARK_CONE_MAX_LAN_NETS];
	__be32 lan_masks[ARK_CONE_MAX_LAN_NETS];
	__u32 lan_cnt;
	__u32 sweep_threshold;
	__u64 udp_ttl_ns;
	__u64 sweep_window_ns;
	__u64 sweep_ban_ns;
	__u64 peer_ttl_ns;
	__u32 anti_sweep;
	__u32 l2_mode;
};

struct ark_port_slot {
	__u64 last_seen_ns;
	__u64 owner;
};

struct ark_int_key {
	__u32 int_ip_h;
	__u16 int_port_h;
	__u16 pad;
};

struct ark_int_val {
	__u16 ext_port_h;
	__u16 flags;
	__u32 pad;
	__u64 last_seen_ns;
};

struct ark_scanner_val {
	__u64 window_start_ns;
	__u64 banned_until_ns;
	__u16 distinct_hits;
	__u16 last_p1;
	__u16 last_p2;
	__u16 last_p3;
};

struct ark_frag_key {
	__be32 saddr;
	__be32 daddr;
	__u16 ip_id;
	__u8 dir; /* 1 = egress, 0 = ingress */
	__u8 pad;
};

struct ark_frag_val {
	__be32 new_ip;
	__u32 pad;
	__u64 last_seen_ns;
};

struct ark_cone_stats {
	__u64 eg_nat_pkts;
	__u64 in_nat_pkts;
	__u64 port_preserved_1to1;
	__u64 port_remapped;
	__u64 local_router_passthru;
	__u64 upnp_pin_hits;
	__u64 scanner_quarantines;
	__u64 scanner_drops;
	__u64 spoof_drops;
	__u64 csum_zero_pkts;
	__u64 frag_pkts;
};

#endif /* ARK_CONE_COMMON_H */
