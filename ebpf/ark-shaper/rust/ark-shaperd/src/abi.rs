// SPDX-License-Identifier: GPL-2.0-only
//! Shared C <-> Rust binary ABI structs matching `bpf/ark_shaper_common.h` (`v2.1`).
//! Pure integer fixed-point math (`#![no_std]` + `alloc`, zero float tables).

use alloc::format;
use alloc::string::String;
use core::mem::size_of;

pub const ARK_L2_AUTO: u32 = 0;
pub const ARK_L2_ETHER: u32 = 1;
pub const ARK_L2_NONE_PPP: u32 = 2;

pub const ARK_CFG_F_ECN: u32 = 1 << 0;
pub const ARK_CFG_F_SPARSE_BOOST: u32 = 1 << 1;
pub const ARK_CFG_F_SWARM_SHIELD: u32 = 1 << 2;
pub const ARK_CFG_F_V21_INIT: u32 = 1 << 31;

pub const ARK_CFG_DEFAULT_FLAGS: u32 =
    ARK_CFG_F_ECN | ARK_CFG_F_SPARSE_BOOST | ARK_CFG_F_SWARM_SHIELD | ARK_CFG_F_V21_INIT;

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct ArkShaperCfg {
    pub rate_bps: u64,
    pub ns_per_byte_q32: u64,
    pub target_sojourn_ns: u64,
    pub max_sojourn_ns: u64,
    pub burst_ns: u64,
    pub interval_ns: u64,
    pub overhead_bytes: i32,
    pub l2_mode: u32,
    pub sparse_max_pkt: u32,
    pub flags: u32,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct ArkEdtState {
    pub horizon_ns: u64,
    pub last_update_ns: u64,
    pub sparse_budget_ns: u64,
    pub last_sparse_ns: u64,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct ArkFlowKey {
    pub src_ip: [u32; 4],
    pub dst_ip: [u32; 4],
    pub src_port: u16,
    pub dst_port: u16,
    pub proto: u8,
    pub family: u8,
    pub pad: u16,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct ArkFlowState {
    pub last_seen_ns: u64,
    pub next_mark_ns: u64,
    pub credit_bytes: i32,
    pub mark_count: u16,
    pub above_target: u16,
    pub pkts: u64,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct ArkTelemetry {
    pub pkts: u64,
    pub tx_pkts: u64,
    pub wire_bytes: u64,
    pub sparse_boosted: u64,
    pub ecn_marks: u64,
    pub aqm_drops: u64,
    pub horizon_drops: u64,
    pub max_sojourn_ns: u64,
    pub sum_sojourn_ns: u64,
    pub hist_lt_1ms: u64,
    pub hist_1_5ms: u64,
    pub hist_5_15ms: u64,
    pub hist_gt_15ms: u64,
    pub swarm_demoted: u64,
}

const _: () = assert!(size_of::<ArkShaperCfg>() == 64);
const _: () = assert!(size_of::<ArkEdtState>() == 32);
const _: () = assert!(size_of::<ArkFlowKey>() == 40);
const _: () = assert!(size_of::<ArkFlowState>() == 32);
const _: () = assert!(size_of::<ArkTelemetry>() == 112);

pub fn parse_scaled_u64(s: &str, scale: u64) -> Result<u64, &'static str> {
    let s = s.trim();
    if s.is_empty() {
        return Err("empty numeric value");
    }
    let (whole_s, frac_s) = match s.split_once('.') {
        Some((a, b)) => (a, b),
        None => (s, ""),
    };
    let whole: u64 = if whole_s.is_empty() {
        0
    } else {
        whole_s.parse().map_err(|_| "invalid numeric value")?
    };
    let mut base = whole.checked_mul(scale).ok_or("numeric overflow")?;
    if !frac_s.is_empty() {
        let mut div = 1u64;
        let mut frac_val = 0u64;
        for b in frac_s.bytes().take(6) {
            if !b.is_ascii_digit() {
                return Err("invalid fractional digit");
            }
            frac_val = frac_val * 10 + (b - b'0') as u64;
            div *= 10;
        }
        base = base.saturating_add((frac_val.saturating_mul(scale) + div / 2) / div);
    }
    Ok(base)
}

pub fn parse_bool_flag(s: &str) -> Result<bool, &'static str> {
    match s.trim() {
        "1" | "true" | "TRUE" | "yes" | "on" | "Y" => Ok(true),
        "0" | "false" | "FALSE" | "no" | "off" | "N" => Ok(false),
        _ => Err("expected 0|1 or false|true"),
    }
}

pub fn fmt_x1000(val_x1000: u64) -> String {
    let w = val_x1000 / 1000;
    let f = val_x1000 % 1000;
    format!("{w}.{f:03}")
}

/// Multi-Gigabit GSO ceiling scaling:
///   <= 1200 Mbps (100M / 1G) -> 16384 B
///   <= 3000 Mbps (2.5G)      -> 32768 B
///    > 3000 Mbps (5G/10G/25G)-> 65536 B
pub fn recommended_gso_max_bytes(rate_kbps: u64) -> u32 {
    if rate_kbps <= 1_200_000 {
        16384
    } else if rate_kbps <= 3_000_000 {
        32768
    } else {
        65536
    }
}

pub fn compute_burst_ns(rate_kbps: u64, ns_per_byte_q32: u64) -> u64 {
    let quantum_bytes = (2 * 1538u32).max(recommended_gso_max_bytes(rate_kbps)) as u128;
    let quantum_ns = ((quantum_bytes * ns_per_byte_q32 as u128) >> 32) as u64;
    quantum_ns.clamp(50_000, 250_000)
}

impl ArkShaperCfg {
    pub fn from_params(
        rate_kbps: u64,
        overhead_bytes: i32,
        target_us: u64,
        max_us: u64,
        l2_mode: u32,
        sparse_max_pkt: u32,
        flags: u32,
    ) -> Result<Self, &'static str> {
        let mut cfg = Self {
            rate_bps: 0,
            ns_per_byte_q32: 0,
            target_sojourn_ns: 0,
            max_sojourn_ns: 0,
            burst_ns: 0,
            interval_ns: 0,
            overhead_bytes,
            l2_mode,
            sparse_max_pkt,
            flags: flags | ARK_CFG_F_V21_INIT,
        };
        cfg.recompute_derived(rate_kbps, target_us, max_us)?;
        Ok(cfg)
    }

    pub fn recompute_derived(
        &mut self,
        rate_kbps: u64,
        target_us: u64,
        max_us: u64,
    ) -> Result<(), &'static str> {
        if !(100..=100_000_000).contains(&rate_kbps) {
            return Err("rate-mbps out of range (0.1..100000)");
        }
        if !(-64..=256).contains(&self.overhead_bytes) {
            return Err("overhead out of range (-64..256)");
        }
        if !(200..=500_000).contains(&target_us) || max_us < target_us || max_us > 2_000_000 {
            return Err("invalid target-ms / max-ms range");
        }
        if !(64..=9000).contains(&self.sparse_max_pkt) {
            return Err("sparse-max-pkt out of range (64..9000)");
        }

        let rate_bps = rate_kbps * 1000;
        let ns_per_byte_q32 = (((8_000_000_000u128) << 32) / (rate_bps as u128)) as u64;
        let target_sojourn_ns = target_us * 1000;
        let max_sojourn_ns = max_us * 1000;
        let burst_ns = compute_burst_ns(rate_kbps, ns_per_byte_q32);
        let interval_ns = (target_sojourn_ns.saturating_mul(4)).clamp(10_000_000, 100_000_000);

        self.rate_bps = rate_bps;
        self.ns_per_byte_q32 = ns_per_byte_q32;
        self.target_sojourn_ns = target_sojourn_ns;
        self.max_sojourn_ns = max_sojourn_ns;
        self.burst_ns = burst_ns;
        self.interval_ns = interval_ns;
        self.flags |= ARK_CFG_F_V21_INIT;
        Ok(())
    }

    pub fn with_updated_rate_kbps(&self, rate_kbps: u64) -> Result<Self, &'static str> {
        let mut updated = *self;
        if updated.sparse_max_pkt == 0 {
            updated.sparse_max_pkt = 1600;
        }
        let t_us = (updated.target_sojourn_ns / 1000).max(200);
        let m_us = (updated.max_sojourn_ns / 1000).max(t_us);
        updated.recompute_derived(rate_kbps, t_us, m_us)?;
        Ok(updated)
    }
}

impl ArkTelemetry {
    pub fn accumulate(&mut self, cpu_slot: &ArkTelemetry) {
        self.pkts = self.pkts.saturating_add(cpu_slot.pkts);
        self.tx_pkts = self.tx_pkts.saturating_add(cpu_slot.tx_pkts);
        self.wire_bytes = self.wire_bytes.saturating_add(cpu_slot.wire_bytes);
        self.sparse_boosted = self.sparse_boosted.saturating_add(cpu_slot.sparse_boosted);
        self.ecn_marks = self.ecn_marks.saturating_add(cpu_slot.ecn_marks);
        self.aqm_drops = self.aqm_drops.saturating_add(cpu_slot.aqm_drops);
        self.horizon_drops = self.horizon_drops.saturating_add(cpu_slot.horizon_drops);
        if cpu_slot.max_sojourn_ns > self.max_sojourn_ns {
            self.max_sojourn_ns = cpu_slot.max_sojourn_ns;
        }
        self.sum_sojourn_ns = self.sum_sojourn_ns.saturating_add(cpu_slot.sum_sojourn_ns);
        self.hist_lt_1ms = self.hist_lt_1ms.saturating_add(cpu_slot.hist_lt_1ms);
        self.hist_1_5ms = self.hist_1_5ms.saturating_add(cpu_slot.hist_1_5ms);
        self.hist_5_15ms = self.hist_5_15ms.saturating_add(cpu_slot.hist_5_15ms);
        self.hist_gt_15ms = self.hist_gt_15ms.saturating_add(cpu_slot.hist_gt_15ms);
        self.swarm_demoted = self.swarm_demoted.saturating_add(cpu_slot.swarm_demoted);
    }
}
