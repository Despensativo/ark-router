/* SPDX-License-Identifier: GPL-2.0 */
#ifndef ARK_SHAPER_COMMON_H
#define ARK_SHAPER_COMMON_H

#include <linux/types.h>

#define ARK_L2_AUTO     0U
#define ARK_L2_ETHER    1U
#define ARK_L2_NONE_PPP 2U

#define ARK_CFG_F_ECN          (1U << 0)
#define ARK_CFG_F_SPARSE_BOOST (1U << 1)
#define ARK_CFG_F_SWARM_SHIELD (1U << 2)
#define ARK_CFG_F_V21_INIT     (1U << 31)

#define ARK_FLOW_MAP_ENTRIES   4096U
#define ARK_SWARM_MAP_ENTRIES  512U

/* Read-mostly control plane configuration (1 cacheline = 64 bytes).
 * Kept separate from ark_edt_state so live set-rate / autorate updates
 * never clobber the active virtual clock horizon_ns.
 */
struct ark_shaper_cfg {
	__u64 rate_bps;            /* 0: Target rate in bits/s (0 = pass-through) */
	__u64 ns_per_byte_q32;     /* 8: Fixed-point Q32.32 ns per wire byte */
	__u64 target_sojourn_ns;   /* 16: CoDel/COBALT target sojourn (default 5 ms) */
	__u64 max_sojourn_ns;      /* 24: Hard EDT drop horizon (default 25 ms) */
	__u64 burst_ns;            /* 32: Micro-burst cushion (50..250 us) */
	__u64 interval_ns;         /* 40: Per-flow CoDel marking interval (default 20 ms) */
	__s32 overhead_bytes;      /* 48: Framing overhead added per GSO segment */
	__u32 l2_mode;             /* 52: ARK_L2_* */
	__u32 sparse_max_pkt;      /* 56: Max bytes for single-skb sparse boost (default 1600) */
	__u32 flags;               /* 60: ARK_CFG_F_* */
};

/* Lock-free EDT virtual clock + aggregate sparse fast-lane budget (32 bytes). */
struct ark_edt_state {
	__u64 horizon_ns;          /* 0: Monotonic earliest departure horizon */
	__u64 last_update_ns;      /* 8: Last packet monotonic timestamp */
	__u64 sparse_budget_ns;    /* 16: Aggregate sparse fast-lane clock (<= 25% link cap) */
	__u64 last_sparse_ns;      /* 24: Last sparse fast-lane packet timestamp */
};

/* Canonical L3/L4 5-tuple flow key (40 bytes, zero-padded). */
struct ark_flow_key {
	__u32 src_ip[4];
	__u32 dst_ip[4];
	__u16 src_port;
	__u16 dst_port;
	__u8  proto;
	__u8  family;
	__u16 pad;
};

/* Per-flow sparse credit & COBALT-lite AQM state (32 bytes). */
struct ark_flow_state {
	__u64 last_seen_ns;
	__u64 next_mark_ns;
	__s32 credit_bytes;
	__u16 mark_count;
	__u16 above_target;
	__u64 pkts;
};

/* Anti-Torrent / P2P uTP & DHT per-source-port swarm detector key (4 bytes). */
struct ark_swarm_key {
	__u16 src_port;
	__u8  proto;
	__u8  family;
};

/* Per-source-port fanout & aggregate credit state (24 bytes). */
struct ark_swarm_state {
	__u64 last_ns;
	__s32 port_credit;
	__u32 last_dst_tag;
	__u32 prev_dst_tag;
	__u16 fanout;
	__u16 pad;
};

/* Per-CPU lock-free telemetry (14 x u64 = 112 bytes). */
struct ark_telemetry {
	__u64 pkts;
	__u64 tx_pkts;
	__u64 wire_bytes;
	__u64 sparse_boosted;
	__u64 ecn_marks;
	__u64 aqm_drops;
	__u64 horizon_drops;
	__u64 max_sojourn_ns;
	__u64 sum_sojourn_ns;
	__u64 hist_lt_1ms;
	__u64 hist_1_5ms;
	__u64 hist_5_15ms;
	__u64 hist_gt_15ms;
	__u64 swarm_demoted;
};

#endif /* ARK_SHAPER_COMMON_H */
