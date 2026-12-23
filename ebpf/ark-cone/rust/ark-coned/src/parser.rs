// SPDX-License-Identifier: GPL-2.0-only
//! Pure `#![no_std]` parsers for IPv4, CIDR, port lists, `miniupnpd.leases`, and `/proc/net/udp`.

use alloc::vec::Vec;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct UpnpLease {
    pub ext_port: u16,
    pub int_ip_h: u32,
    pub int_port: u16,
    pub expiry: u64,
}

pub fn parse_ipv4_host(s: &str) -> Option<u32> {
    let mut octets = [0u8; 4];
    let mut count = 0usize;
    for part in s.trim().split('.') {
        if count >= 4 || part.is_empty() {
            return None;
        }
        let val = part.parse::<u16>().ok()?;
        if val > 255 {
            return None;
        }
        octets[count] = val as u8;
        count += 1;
    }
    if count != 4 {
        return None;
    }
    Some(u32::from_be_bytes(octets))
}

pub fn format_ipv4_host(ip_h: u32) -> alloc::string::String {
    let b = ip_h.to_be_bytes();
    alloc::format!("{}.{}.{}.{}", b[0], b[1], b[2], b[3])
}

/// Returns `(net_be, mask_be)` ready for `ark_cone_cfg`.
pub fn parse_cidr_be(s: &str) -> Option<(u32, u32)> {
    let (ip_s, plen_s) = s.trim().split_once('/')?;
    let ip_h = parse_ipv4_host(ip_s)?;
    let plen = plen_s.parse::<u32>().ok()?;
    if plen > 32 {
        return None;
    }
    let mask_h = if plen == 0 {
        0
    } else {
        (!0u32) << (32 - plen)
    };
    let net_h = ip_h & mask_h;
    Some((net_h.to_be(), mask_h.to_be()))
}

pub fn parse_ports_csv(csv: &str) -> Vec<u16> {
    let mut out = Vec::new();
    for tok in csv.split([',', ' ', '\t', '\n']) {
        let t = tok.trim();
        if t.is_empty() {
            continue;
        }
        if let Some((a_s, b_s)) = t.split_once('-').or_else(|| t.split_once(':')) {
            if let (Ok(mut a), Ok(mut b)) = (a_s.trim().parse::<u16>(), b_s.trim().parse::<u16>()) {
                if a > b {
                    core::mem::swap(&mut a, &mut b);
                }
                let capped_end = b.min(a.saturating_add(1024));
                for p in a..=capped_end {
                    out.push(p);
                }
            }
        } else if let Ok(p) = t.parse::<u16>() {
            out.push(p);
        }
    }
    out.sort_unstable();
    out.dedup();
    out
}

/// Parse `/var/run/miniupnpd.leases` lines of form:
/// `UDP:<ext_port>:<int_ip>:<int_port>:<expiry_epoch>:<desc>`
pub fn parse_upnp_leases(content: &str, now_epoch: u64) -> Vec<UpnpLease> {
    let mut leases = Vec::new();
    for line in content.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        let mut it = trimmed.split(':');
        let proto = match it.next() {
            Some(p) => p,
            None => continue,
        };
        if !proto.eq_ignore_ascii_case("udp") {
            continue;
        }
        let ext_port = match it.next().and_then(|v| v.parse::<u16>().ok()) {
            Some(p) if p > 0 => p,
            _ => continue,
        };
        let int_ip_h = match it.next().and_then(parse_ipv4_host) {
            Some(ip) if ip != 0 => ip,
            _ => continue,
        };
        let int_port = match it.next().and_then(|v| v.parse::<u16>().ok()) {
            Some(p) if p > 0 => p,
            _ => continue,
        };
        let expiry = match it.next().and_then(|v| v.parse::<u64>().ok()) {
            Some(e) => e,
            None => continue,
        };
        if expiry != 0 && now_epoch > 0 && expiry <= now_epoch {
            continue;
        }
        leases.push(UpnpLease {
            ext_port,
            int_ip_h,
            int_port,
            expiry,
        });
    }
    leases
}

/// Parse `/proc/net/udp` returning router-local bound UDP ports >= 1024 on `0.0.0.0` or `wan_ip_h`.
pub fn parse_proc_net_udp_ports(content: &str, wan_ip_h: u32) -> Vec<u16> {
    let mut ports = Vec::new();
    for (idx, line) in content.lines().enumerate() {
        if idx == 0 {
            continue; // skip header
        }
        let mut cols = line.split_whitespace();
        let _sl = cols.next();
        let local = match cols.next() {
            Some(l) => l,
            None => continue,
        };
        let (addr_hex, port_hex) = match local.split_once(':') {
            Some(pair) => pair,
            None => continue,
        };
        let raw_addr = match u32::from_str_radix(addr_hex, 16) {
            Ok(a) => a,
            Err(_) => continue,
        };
        // /proc/net/udp prints IPv4 in little-endian host representation on LE systems
        let local_ip_h = u32::from_be_bytes(raw_addr.to_le_bytes());
        let port = match u16::from_str_radix(port_hex, 16) {
            Ok(p) => p,
            Err(_) => continue,
        };
        if port < 1024 {
            continue;
        }
        if local_ip_h == 0 || (wan_ip_h != 0 && local_ip_h == wan_ip_h) {
            ports.push(port);
        }
    }
    ports.sort_unstable();
    ports.dedup();
    ports
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_ipv4_and_cidr() {
        let ip = parse_ipv4_host("192.168.73.1").unwrap();
        assert_eq!(ip, u32::from_be_bytes([192, 168, 73, 1]));
        assert_eq!(format_ipv4_host(ip), "192.168.73.1");
        assert!(parse_ipv4_host("999.1.1.1").is_none());

        let (net_be, mask_be) = parse_cidr_be("192.168.73.15/24").unwrap();
        assert_eq!(u32::from_be(net_be), u32::from_be_bytes([192, 168, 73, 0]));
        assert_eq!(u32::from_be(mask_be), 0xFFFF_FF00);
    }

    #[test]
    fn test_ports_csv() {
        let ps = parse_ports_csv("3702, 554, 1900-1902, 5353");
        assert_eq!(ps, alloc::vec![554, 1900, 1901, 1902, 3702, 5353]);
    }

    #[test]
    fn test_upnp_leases_parser() {
        let sample = "\
UDP:34602:192.168.73.204:34602:1797956493:NAT-PMP 34602 UDP
TCP:8080:192.168.73.204:8080:1797956493:HTTP
UDP:50001:192.168.73.100:50001:100:Expired
UDP:50002:192.168.73.101:50002:0:Permanent
";
        let out = parse_upnp_leases(sample, 1797950000);
        assert_eq!(out.len(), 2);
        assert_eq!(out[0].ext_port, 34602);
        assert_eq!(out[0].int_ip_h, u32::from_be_bytes([192, 168, 73, 204]));
        assert_eq!(out[0].int_port, 34602);
        assert_eq!(out[1].ext_port, 50002);
        assert_eq!(out[1].expiry, 0);
    }

    #[test]
    fn test_proc_net_udp_parser() {
        let wan_ip_h = u32::from_be_bytes([198, 51, 100, 1]);
        let wan_le_hex = alloc::format!("{:08X}", u32::from_le_bytes(wan_ip_h.to_be_bytes()));
        let sample = alloc::format!(
            "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode ref pointer drops\n\
               0: 00000000:CA6D 00000000:0000 07 00000000:00000000 00:00000000 00000000     0        0 123 2 0 0\n\
               1: 0149A8C0:14E7 00000000:0000 07 00000000:00000000 00:00000000 00000000     0        0 124 2 0 0\n\
               2: {}:C351 00000000:0000 07 00000000:00000000 00:00000000 00000000     0        0 125 2 0 0\n\
               3: 00000000:0035 00000000:0000 07 00000000:00000000 00:00000000 00000000     0        0 126 2 0 0\n",
            wan_le_hex
        );
        let ports = parse_proc_net_udp_ports(&sample, wan_ip_h);
        // 0xCA6D = 51821 (0.0.0.0 -> keep), 0x14E7 = 5351 (LAN IP -> skip), 0xC351 = 50001 (WAN IP -> keep), 0x0035 = 53 (<1024 -> skip)
        assert_eq!(ports, alloc::vec![50001, 51821]);
    }
}
