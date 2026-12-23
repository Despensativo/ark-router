// SPDX-License-Identifier: GPL-2.0-only
//! Shared binary ABI matching `bpf/ark_cone_common.h` byte-for-byte.

pub const ARK_CONE_PORT_COUNT: usize = 65536;
pub const ARK_CONE_PORT_MIN_DYNAMIC: u16 = 1024;
pub const ARK_CONE_MAX_LAN_NETS: usize = 4;

pub const ARK_CONE_L2_AUTO: u32 = 0;
pub const ARK_CONE_L2_ETHER: u32 = 1;
pub const ARK_CONE_L2_PPP: u32 = 2;

pub const ARK_SLOT_DYNAMIC: u16 = 1 << 0;
pub const ARK_SLOT_UPNP_PIN: u16 = 1 << 1;
pub const ARK_SLOT_RESERVED_HOST: u16 = 1 << 2;
pub const ARK_SLOT_DENY_CONE: u16 = 1 << 3;

pub const ARK_TS_FREE: u64 = 0;
pub const ARK_TS_PASSIVE_UPNP: u64 = 2;

/// Default sensitive/camera UDP ports excluded from Full Cone NAT1 (kept in Port-Restricted NAT).
pub const DEFAULT_DENY_PORTS: &[u16] = &[
    1900,  // SSDP / UPnP discovery
    3702,  // ONVIF IP camera discovery
    4500,  // IPsec NAT-T
    5353,  // mDNS
    37777, // Dahua/Intelbras DVR/camera
];

#[inline]
pub const fn pack_owner(ip_h: u32, port_h: u16, flags: u16) -> u64 {
    ((ip_h as u64) << 32) | ((port_h as u64) << 16) | (flags as u64)
}

#[inline]
pub const fn owner_ip(owner: u64) -> u32 {
    (owner >> 32) as u32
}

#[inline]
pub const fn owner_port(owner: u64) -> u16 {
    ((owner >> 16) & 0xFFFF) as u16
}

#[inline]
pub const fn owner_flags(owner: u64) -> u16 {
    (owner & 0xFFFF) as u16
}

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct ArkConeCfg {
    pub enabled: u32,
    pub wan_ipv4_be: u32,
    pub lan_nets_be: [u32; ARK_CONE_MAX_LAN_NETS],
    pub lan_masks_be: [u32; ARK_CONE_MAX_LAN_NETS],
    pub lan_cnt: u32,
    pub sweep_threshold: u32,
    pub udp_ttl_ns: u64,
    pub sweep_window_ns: u64,
    pub sweep_ban_ns: u64,
    pub peer_ttl_ns: u64,
    pub anti_sweep: u32,
    pub l2_mode: u32,
}

impl Default for ArkConeCfg {
    fn default() -> Self {
        Self {
            enabled: 1,
            wan_ipv4_be: 0,
            lan_nets_be: [0; ARK_CONE_MAX_LAN_NETS],
            lan_masks_be: [0; ARK_CONE_MAX_LAN_NETS],
            lan_cnt: 0,
            sweep_threshold: 6,
            udp_ttl_ns: 300_000_000_000,    // 300s
            sweep_window_ns: 10_000_000_000, // 10s
            sweep_ban_ns: 60_000_000_000,   // 60s
            peer_ttl_ns: 600_000_000_000,   // 600s
            anti_sweep: 1,
            l2_mode: ARK_CONE_L2_AUTO,
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ArkPortSlot {
    pub last_seen_ns: u64,
    pub owner: u64,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ArkIntKey {
    pub int_ip_h: u32,
    pub int_port_h: u16,
    pub pad: u16,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ArkIntVal {
    pub ext_port_h: u16,
    pub flags: u16,
    pub pad: u32,
    pub last_seen_ns: u64,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default)]
pub struct ArkConeStats {
    pub eg_nat_pkts: u64,
    pub in_nat_pkts: u64,
    pub port_preserved_1to1: u64,
    pub port_remapped: u64,
    pub local_router_passthru: u64,
    pub upnp_pin_hits: u64,
    pub scanner_quarantines: u64,
    pub scanner_drops: u64,
    pub spoof_drops: u64,
    pub csum_zero_pkts: u64,
    pub frag_pkts: u64,
}

impl ArkConeStats {
    pub fn accumulate(&mut self, other: &Self) {
        self.eg_nat_pkts = self.eg_nat_pkts.wrapping_add(other.eg_nat_pkts);
        self.in_nat_pkts = self.in_nat_pkts.wrapping_add(other.in_nat_pkts);
        self.port_preserved_1to1 = self
            .port_preserved_1to1
            .wrapping_add(other.port_preserved_1to1);
        self.port_remapped = self.port_remapped.wrapping_add(other.port_remapped);
        self.local_router_passthru = self
            .local_router_passthru
            .wrapping_add(other.local_router_passthru);
        self.upnp_pin_hits = self.upnp_pin_hits.wrapping_add(other.upnp_pin_hits);
        self.scanner_quarantines = self
            .scanner_quarantines
            .wrapping_add(other.scanner_quarantines);
        self.scanner_drops = self.scanner_drops.wrapping_add(other.scanner_drops);
        self.spoof_drops = self.spoof_drops.wrapping_add(other.spoof_drops);
        self.csum_zero_pkts = self.csum_zero_pkts.wrapping_add(other.csum_zero_pkts);
        self.frag_pkts = self.frag_pkts.wrapping_add(other.frag_pkts);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use core::mem::size_of;

    #[test]
    fn abi_struct_sizes_match_c() {
        assert_eq!(size_of::<ArkConeCfg>(), 88);
        assert_eq!(size_of::<ArkPortSlot>(), 16);
        assert_eq!(size_of::<ArkIntKey>(), 8);
        assert_eq!(size_of::<ArkIntVal>(), 16);
        assert_eq!(size_of::<ArkConeStats>(), 88);
    }

    #[test]
    fn owner_pack_unpack_roundtrip() {
        let ip = u32::from_be_bytes([192, 168, 73, 204]);
        let port = 34602u16;
        let flags = ARK_SLOT_UPNP_PIN | ARK_SLOT_DYNAMIC;
        let packed = pack_owner(ip, port, flags);
        assert_eq!(owner_ip(packed), ip);
        assert_eq!(owner_port(packed), port);
        assert_eq!(owner_flags(packed), flags);
    }
}
