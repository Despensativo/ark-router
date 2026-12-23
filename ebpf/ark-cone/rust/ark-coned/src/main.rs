// SPDX-License-Identifier: GPL-2.0-only
//! `ark-coned v1.0.0` — Ultra-lean `#![no_std]` Rust controller for `ARK Cone` BTF=n eBPF Full Cone NAT1.

#![cfg_attr(not(test), no_std)]
#![cfg_attr(not(test), no_main)]
#![cfg_attr(test, allow(dead_code, unused_imports, unused_macros))]

extern crate alloc;

mod abi;
mod bpf_sys;
mod elf_loader;
mod parser;

use abi::{
    owner_flags, owner_ip, owner_port, pack_owner, ArkConeCfg, ArkIntKey, ArkIntVal, ArkPortSlot,
    ARK_CONE_MAX_LAN_NETS, ARK_CONE_PORT_COUNT, ARK_CONE_PORT_MIN_DYNAMIC, ARK_SLOT_DENY_CONE,
    ARK_SLOT_DYNAMIC, ARK_SLOT_RESERVED_HOST, ARK_SLOT_UPNP_PIN, ARK_TS_FREE, ARK_TS_PASSIVE_UPNP,
    DEFAULT_DENY_PORTS,
};
use alloc::format;
use alloc::string::String;
use alloc::vec::Vec;
use bpf_sys::{
    bpf_link_create_tcx, bpf_map_delete_elem, bpf_map_lookup_elem, bpf_map_lookup_percpu_stats,
    bpf_map_update_elem, bpf_obj_get, bpf_obj_pin, detect_l2_mode, ensure_bpffs_mounted,
    get_iface_ipv4_be, get_ifindex, mkdir_p, monotonic_now_ns, path_exists, read_file_string,
    realtime_now_sec, remove_dir_quiet, remove_file_quiet, sleep_ms, validate_iface_name, write_fd,
    Fd, BPF_TCX_EGRESS, BPF_TCX_INGRESS,
};
#[cfg(not(test))]
use bpf_sys::_exit;
#[cfg(not(test))]
use core::alloc::{GlobalAlloc, Layout};
#[cfg(not(test))]
use core::ffi::{c_char, c_int, c_void, CStr};
#[cfg(not(test))]
use core::panic::PanicInfo;
#[cfg(not(test))]
use core::ptr;
use elf_loader::load_ark_cone_elf;
use parser::{format_ipv4_host, parse_cidr_be, parse_ports_csv, parse_proc_net_udp_ports, parse_upnp_leases};

pub const ARK_CONED_VERSION: &str = "1.0.0";
const BPF_ROOT: &str = "/sys/fs/bpf/ark_cone";

#[cfg(not(test))]
static EMBEDDED_BPF_ELF: &[u8] = include_bytes!("../../../bpf/ark_cone_tc.slim.bpf.o");

#[cfg(not(test))]
#[link(name = "c")]
unsafe extern "C" {
    fn posix_memalign(memptr: *mut *mut c_void, alignment: usize, size: usize) -> c_int;
    fn free(ptr: *mut c_void);
}

#[cfg(not(test))]
struct MuslAlloc;

#[cfg(not(test))]
unsafe impl GlobalAlloc for MuslAlloc {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let mut p: *mut c_void = ptr::null_mut();
        let align = layout.align().max(core::mem::size_of::<usize>());
        let sz = layout.size().max(1);
        if unsafe { posix_memalign(&mut p, align, sz) } == 0 {
            p as *mut u8
        } else {
            ptr::null_mut()
        }
    }

    unsafe fn dealloc(&self, p: *mut u8, _layout: Layout) {
        if !p.is_null() {
            unsafe {
                free(p as *mut c_void);
            }
        }
    }
}

#[cfg(not(test))]
#[global_allocator]
static ALLOCATOR: MuslAlloc = MuslAlloc;

#[cfg(not(test))]
#[panic_handler]
fn on_panic(_info: &PanicInfo) -> ! {
    write_fd(2, b"ark-coned: fatal panic\n");
    unsafe { _exit(101) }
}

#[cfg(not(test))]
#[unsafe(no_mangle)]
pub extern "C" fn rust_eh_personality() {}

#[cfg(not(test))]
#[unsafe(no_mangle)]
pub extern "C" fn _Unwind_Resume() -> ! {
    unsafe { _exit(101) }
}

macro_rules! outln {
    ($($arg:tt)*) => {{
        let s = format!($($arg)*);
        write_fd(1, s.as_bytes());
        write_fd(1, b"\n");
    }};
}

macro_rules! errln {
    ($($arg:tt)*) => {{
        let s = format!($($arg)*);
        write_fd(2, s.as_bytes());
        write_fd(2, b"\n");
    }};
}

struct AttachOpts {
    iface: String,
    lan_cidrs: Vec<(u32, u32)>,
    deny_ports: Vec<u16>,
    reserve_ports: Vec<u16>,
    lease_file: String,
    udp_ttl_s: u64,
    anti_sweep: bool,
    sweep_threshold: u32,
    sweep_window_s: u64,
    sweep_ban_s: u64,
}

impl Default for AttachOpts {
    fn default() -> Self {
        let mut deny_ports = Vec::from(DEFAULT_DENY_PORTS);
        deny_ports.sort_unstable();
        Self {
            iface: String::new(),
            lan_cidrs: Vec::new(),
            deny_ports,
            reserve_ports: Vec::new(),
            lease_file: String::from("/var/run/miniupnpd.leases"),
            udp_ttl_s: 300,
            anti_sweep: true,
            sweep_threshold: 6,
            sweep_window_s: 10,
            sweep_ban_s: 60,
        }
    }
}

fn pin_dir(iface: &str) -> String {
    format!("{BPF_ROOT}/{iface}")
}

fn parse_attach_opts(args: &[String]) -> Result<AttachOpts, String> {
    let mut o = AttachOpts::default();
    let mut i = 0;
    while i < args.len() {
        let a = args[i].as_str();
        let next = |idx: usize| -> Result<&str, String> {
            args.get(idx)
                .map(|s| s.as_str())
                .ok_or_else(|| format!("missing value for {a}"))
        };
        match a {
            "--iface" => {
                o.iface = String::from(next(i + 1)?);
                i += 2;
            }
            "--lan-cidr" => {
                let raw = next(i + 1)?;
                for tok in raw.split([',', ' ']) {
                    let t = tok.trim();
                    if t.is_empty() {
                        continue;
                    }
                    let pair = parse_cidr_be(t)
                        .ok_or_else(|| format!("invalid CIDR '{t}'"))?;
                    if o.lan_cidrs.len() < ARK_CONE_MAX_LAN_NETS {
                        o.lan_cidrs.push(pair);
                    }
                }
                i += 2;
            }
            "--deny-ports" => {
                let extra = parse_ports_csv(next(i + 1)?);
                o.deny_ports.extend(extra);
                o.deny_ports.sort_unstable();
                o.deny_ports.dedup();
                i += 2;
            }
            "--reserve-ports" => {
                let extra = parse_ports_csv(next(i + 1)?);
                o.reserve_ports.extend(extra);
                o.reserve_ports.sort_unstable();
                o.reserve_ports.dedup();
                i += 2;
            }
            "--lease-file" => {
                o.lease_file = String::from(next(i + 1)?);
                i += 2;
            }
            "--udp-ttl" => {
                o.udp_ttl_s = next(i + 1)?
                    .parse::<u64>()
                    .map_err(|_| String::from("invalid --udp-ttl"))?
                    .clamp(30, 3600);
                i += 2;
            }
            "--anti-sweep" => {
                let v = next(i + 1)?;
                o.anti_sweep = v == "1" || v == "true" || v == "yes" || v == "on";
                i += 2;
            }
            "--sweep-threshold" => {
                o.sweep_threshold = next(i + 1)?
                    .parse::<u32>()
                    .map_err(|_| String::from("invalid --sweep-threshold"))?
                    .clamp(2, 128);
                i += 2;
            }
            "--sweep-window" => {
                o.sweep_window_s = next(i + 1)?
                    .parse::<u64>()
                    .map_err(|_| String::from("invalid --sweep-window"))?
                    .clamp(2, 120);
                i += 2;
            }
            "--sweep-ban" => {
                o.sweep_ban_s = next(i + 1)?
                    .parse::<u64>()
                    .map_err(|_| String::from("invalid --sweep-ban"))?
                    .clamp(5, 600);
                i += 2;
            }
            other => return Err(format!("unknown flag '{other}'")),
        }
    }
    validate_iface_name(&o.iface)?;
    if o.lan_cidrs.is_empty() {
        o.lan_cidrs.push(parse_cidr_be("192.168.0.0/16").unwrap());
        o.lan_cidrs.push(parse_cidr_be("10.0.0.0/8").unwrap());
        o.lan_cidrs.push(parse_cidr_be("172.16.0.0/12").unwrap());
    }
    Ok(o)
}

fn build_cfg(opts: &AttachOpts, wan_ipv4_be: u32) -> ArkConeCfg {
    let mut cfg = ArkConeCfg {
        enabled: if wan_ipv4_be != 0 { 1 } else { 0 },
        wan_ipv4_be,
        lan_cnt: opts.lan_cidrs.len().min(ARK_CONE_MAX_LAN_NETS) as u32,
        sweep_threshold: opts.sweep_threshold,
        udp_ttl_ns: opts.udp_ttl_s.saturating_mul(1_000_000_000),
        sweep_window_ns: opts.sweep_window_s.saturating_mul(1_000_000_000),
        sweep_ban_ns: opts.sweep_ban_s.saturating_mul(1_000_000_000),
        peer_ttl_ns: 600_000_000_000,
        anti_sweep: if opts.anti_sweep { 1 } else { 0 },
        l2_mode: detect_l2_mode(&opts.iface),
        ..ArkConeCfg::default()
    };
    for (idx, (net, mask)) in opts.lan_cidrs.iter().take(ARK_CONE_MAX_LAN_NETS).enumerate() {
        cfg.lan_nets_be[idx] = *net;
        cfg.lan_masks_be[idx] = *mask;
    }
    cfg
}

fn seed_port_table(port_fd: &Fd, opts: &AttachOpts) -> Result<(), String> {
    let deny_slot = ArkPortSlot {
        last_seen_ns: ARK_TS_PASSIVE_UPNP,
        owner: pack_owner(0, 0, ARK_SLOT_DENY_CONE),
    };
    // Ports 0..1023 strictly denied from Full Cone
    for p in 0u32..(ARK_CONE_PORT_MIN_DYNAMIC as u32) {
        bpf_map_update_elem(port_fd, &p, &deny_slot, 0)?;
    }
    // Sensitive / Camera ports strictly denied from Full Cone
    for &p in &opts.deny_ports {
        let k = p as u32;
        bpf_map_update_elem(port_fd, &k, &deny_slot, 0)?;
    }
    // Static reserved host/DNAT/WireGuard ports
    let host_slot = ArkPortSlot {
        last_seen_ns: monotonic_now_ns() | 2,
        owner: pack_owner(0, 0, ARK_SLOT_RESERVED_HOST),
    };
    for &p in &opts.reserve_ports {
        if p >= ARK_CONE_PORT_MIN_DYNAMIC {
            let k = p as u32;
            bpf_map_update_elem(port_fd, &k, &host_slot, 0)?;
        }
    }
    Ok(())
}

fn clear_dynamic_slots(port_fd: &Fd) {
    let free_slot = ArkPortSlot {
        last_seen_ns: ARK_TS_FREE,
        owner: 0,
    };
    for p in (ARK_CONE_PORT_MIN_DYNAMIC as u32)..(ARK_CONE_PORT_COUNT as u32) {
        if let Ok(cur) = bpf_map_lookup_elem::<u32, ArkPortSlot>(port_fd, &p) {
            if (owner_flags(cur.owner) & (ARK_SLOT_DYNAMIC | ARK_SLOT_RESERVED_HOST)) != 0
                && (owner_flags(cur.owner) & (ARK_SLOT_DENY_CONE | ARK_SLOT_UPNP_PIN)) == 0
            {
                let _ = bpf_map_update_elem(port_fd, &p, &free_slot, 0);
            }
        }
    }
}

fn sync_upnp_leases(
    port_fd: &Fd,
    int_fd: &Fd,
    lease_file: &str,
    prev_pins: &mut Vec<(u16, u32, u16)>,
) -> usize {
    let raw = match read_file_string(lease_file)
        .or_else(|_| read_file_string("/tmp/upnp.leases"))
    {
        Ok(s) => s,
        Err(_) => String::new(),
    };
    let now_epoch = realtime_now_sec();
    let active = parse_upnp_leases(&raw, now_epoch);

    let mut cur_pins: Vec<(u16, u32, u16)> = Vec::with_capacity(active.len());
    for l in &active {
        if l.ext_port < ARK_CONE_PORT_MIN_DYNAMIC {
            continue;
        }
        let k = l.ext_port as u32;
        let cur_slot = bpf_map_lookup_elem::<u32, ArkPortSlot>(port_fd, &k).unwrap_or_default();
        let cur_flags = owner_flags(cur_slot.owner);
        if (cur_flags & ARK_SLOT_DENY_CONE) != 0 {
            continue;
        }
        let same_owner = owner_ip(cur_slot.owner) == l.int_ip_h
            && owner_port(cur_slot.owner) == l.int_port
            && (cur_flags & ARK_SLOT_UPNP_PIN) != 0;
        let ts = if same_owner && cur_slot.last_seen_ns >= ARK_TS_PASSIVE_UPNP {
            cur_slot.last_seen_ns
        } else {
            ARK_TS_PASSIVE_UPNP
        };
        let slot = ArkPortSlot {
            last_seen_ns: ts,
            owner: pack_owner(l.int_ip_h, l.int_port, ARK_SLOT_UPNP_PIN),
        };
        let _ = bpf_map_update_elem(port_fd, &k, &slot, 0);
        let ik = ArkIntKey {
            int_ip_h: l.int_ip_h,
            int_port_h: l.int_port,
            pad: 0,
        };
        let iv = ArkIntVal {
            ext_port_h: l.ext_port,
            flags: ARK_SLOT_UPNP_PIN,
            pad: 0,
            last_seen_ns: ts,
        };
        let _ = bpf_map_update_elem(int_fd, &ik, &iv, 0);
        cur_pins.push((l.ext_port, l.int_ip_h, l.int_port));
    }

    // Clear removed/expired UPnP pins
    let free_slot = ArkPortSlot {
        last_seen_ns: ARK_TS_FREE,
        owner: 0,
    };
    for &(ext_p, ip_h, int_p) in prev_pins.iter() {
        if !cur_pins.iter().any(|&(ep, _, _)| ep == ext_p) {
            let k = ext_p as u32;
            if let Ok(cur_slot) = bpf_map_lookup_elem::<u32, ArkPortSlot>(port_fd, &k) {
                if (owner_flags(cur_slot.owner) & ARK_SLOT_UPNP_PIN) != 0 {
                    let _ = bpf_map_update_elem(port_fd, &k, &free_slot, 0);
                }
            }
            let ik = ArkIntKey {
                int_ip_h: ip_h,
                int_port_h: int_p,
                pad: 0,
            };
            let _ = bpf_map_delete_elem(int_fd, &ik);
        }
    }
    *prev_pins = cur_pins;
    prev_pins.len()
}

fn sync_local_router_udp_ports(port_fd: &Fd, wan_ipv4_be: u32, static_reserve: &[u16]) -> usize {
    let wan_ip_h = u32::from_be(wan_ipv4_be);
    let mut ports = match read_file_string("/proc/net/udp") {
        Ok(s) => parse_proc_net_udp_ports(&s, wan_ip_h),
        Err(_) => Vec::new(),
    };
    ports.extend_from_slice(static_reserve);
    ports.sort_unstable();
    ports.dedup();
    let stamp = monotonic_now_ns() | 2;
    let host_slot = ArkPortSlot {
        last_seen_ns: stamp,
        owner: pack_owner(0, 0, ARK_SLOT_RESERVED_HOST),
    };
    let mut count = 0usize;
    for p in ports {
        if p < ARK_CONE_PORT_MIN_DYNAMIC {
            continue;
        }
        let k = p as u32;
        if let Ok(cur) = bpf_map_lookup_elem::<u32, ArkPortSlot>(port_fd, &k) {
            let fl = owner_flags(cur.owner);
            if (fl & (ARK_SLOT_DENY_CONE | ARK_SLOT_UPNP_PIN)) != 0 {
                continue;
            }
            if cur.last_seen_ns == ARK_TS_FREE || (fl & ARK_SLOT_RESERVED_HOST) != 0 {
                let _ = bpf_map_update_elem(port_fd, &k, &host_slot, 0);
                count += 1;
            }
        }
    }
    count
}

fn cleanup_pins(iface: &str) {
    let dir = pin_dir(iface);
    for name in [
        "link_in",
        "link_eg",
        "prog_in",
        "prog_eg",
        "cfg",
        "ports",
        "int_map",
        "peers",
        "scanners",
        "frags",
        "stats",
    ] {
        remove_file_quiet(&format!("{dir}/{name}"));
    }
    remove_dir_quiet(&dir);
}

#[cfg(not(test))]
fn cmd_self_test() -> Result<(), String> {
    let loaded = load_ark_cone_elf(EMBEDDED_BPF_ELF)?;
    let cfg = ArkConeCfg::default();
    let z: u32 = 0;
    bpf_map_update_elem(&loaded.cfg_map_fd, &z, &cfg, 0)?;
    let stats = bpf_map_lookup_percpu_stats(&loaded.stats_map_fd)?;
    outln!(
        "{{\"ok\":true,\"version\":\"{}\",\"btf_required\":false,\"insn_in\":{},\"insn_eg\":{},\"eg_nat_pkts\":{}}}",
        ARK_CONED_VERSION,
        loaded.insn_in,
        loaded.insn_eg,
        stats.eg_nat_pkts
    );
    Ok(())
}

#[cfg(not(test))]
fn cmd_attach(args: &[String], stay_daemon: bool) -> Result<(), String> {
    let opts = parse_attach_opts(args)?;
    let ifindex = get_ifindex(&opts.iface)?;
    ensure_bpffs_mounted()?;

    cleanup_pins(&opts.iface);
    let dir = pin_dir(&opts.iface);
    mkdir_p(&dir)?;

    let loaded = load_ark_cone_elf(EMBEDDED_BPF_ELF)?;
    let mut wan_be = get_iface_ipv4_be(&opts.iface).unwrap_or(0);
    let cfg = build_cfg(&opts, wan_be);
    let z: u32 = 0;
    bpf_map_update_elem(&loaded.cfg_map_fd, &z, &cfg, 0)?;
    seed_port_table(&loaded.port_table_fd, &opts)?;

    let mut prev_pins = Vec::new();
    let upnp_cnt = sync_upnp_leases(
        &loaded.port_table_fd,
        &loaded.int_map_fd,
        &opts.lease_file,
        &mut prev_pins,
    );
    let host_cnt = sync_local_router_udp_ports(&loaded.port_table_fd, wan_be, &opts.reserve_ports);

    let link_in = bpf_link_create_tcx(&loaded.prog_in_fd, ifindex, BPF_TCX_INGRESS, false)?;
    // Always append egress hook so ark_cone_egress runs AFTER ark_shaper_tc!
    let link_eg = bpf_link_create_tcx(&loaded.prog_eg_fd, ifindex, BPF_TCX_EGRESS, true)?;

    bpf_obj_pin(&loaded.cfg_map_fd, &format!("{dir}/cfg"))?;
    bpf_obj_pin(&loaded.port_table_fd, &format!("{dir}/ports"))?;
    bpf_obj_pin(&loaded.int_map_fd, &format!("{dir}/int_map"))?;
    bpf_obj_pin(&loaded.peers_map_fd, &format!("{dir}/peers"))?;
    bpf_obj_pin(&loaded.scanner_map_fd, &format!("{dir}/scanners"))?;
    bpf_obj_pin(&loaded.frag_map_fd, &format!("{dir}/frags"))?;
    bpf_obj_pin(&loaded.stats_map_fd, &format!("{dir}/stats"))?;
    bpf_obj_pin(&loaded.prog_in_fd, &format!("{dir}/prog_in"))?;
    bpf_obj_pin(&loaded.prog_eg_fd, &format!("{dir}/prog_eg"))?;
    bpf_obj_pin(&link_in, &format!("{dir}/link_in"))?;
    bpf_obj_pin(&link_eg, &format!("{dir}/link_eg"))?;

    let wan_str = if wan_be != 0 {
        format_ipv4_host(u32::from_be(wan_be))
    } else {
        String::from("none")
    };

    if !stay_daemon {
        outln!(
            "{{\"ok\":true,\"version\":\"{}\",\"iface\":\"{}\",\"ifindex\":{},\"wan_ipv4\":\"{}\",\"insn_in\":{},\"insn_eg\":{},\"upnp_pins\":{},\"reserved_host_ports\":{}}}",
            ARK_CONED_VERSION,
            opts.iface,
            ifindex,
            wan_str,
            loaded.insn_in,
            loaded.insn_eg,
            upnp_cnt,
            host_cnt
        );
        return Ok(());
    }

    // Long-running live sync loop (1 Hz): WAN IP drift, dynamic UPnP/NAT-PMP leases, local router sockets
    loop {
        sleep_ms(1000);
        if !path_exists(&format!("{dir}/cfg")) {
            break;
        }
        let cur_wan = get_iface_ipv4_be(&opts.iface).unwrap_or(0);
        if cur_wan != wan_be {
            if wan_be != 0 {
                clear_dynamic_slots(&loaded.port_table_fd);
            }
            wan_be = cur_wan;
            let new_cfg = build_cfg(&opts, wan_be);
            let _ = bpf_map_update_elem(&loaded.cfg_map_fd, &z, &new_cfg, 0);
        }
        let _ = sync_upnp_leases(
            &loaded.port_table_fd,
            &loaded.int_map_fd,
            &opts.lease_file,
            &mut prev_pins,
        );
        let _ = sync_local_router_udp_ports(&loaded.port_table_fd, wan_be, &opts.reserve_ports);
    }
    Ok(())
}

fn cmd_sync(args: &[String]) -> Result<(), String> {
    let opts = parse_attach_opts(args)?;
    let dir = pin_dir(&opts.iface);
    let cfg_fd = bpf_obj_get(&format!("{dir}/cfg"))?;
    let port_fd = bpf_obj_get(&format!("{dir}/ports"))?;
    let int_fd = bpf_obj_get(&format!("{dir}/int_map"))?;

    let wan_be = get_iface_ipv4_be(&opts.iface).unwrap_or(0);
    let cfg = build_cfg(&opts, wan_be);
    let z: u32 = 0;
    bpf_map_update_elem(&cfg_fd, &z, &cfg, 0)?;

    let mut prev_pins = Vec::new();
    let upnp_cnt = sync_upnp_leases(&port_fd, &int_fd, &opts.lease_file, &mut prev_pins);
    let host_cnt = sync_local_router_udp_ports(&port_fd, wan_be, &opts.reserve_ports);
    outln!(
        "{{\"ok\":true,\"iface\":\"{}\",\"upnp_pins\":{},\"reserved_host_ports\":{}}}",
        opts.iface,
        upnp_cnt,
        host_cnt
    );
    Ok(())
}

fn cmd_detach(args: &[String]) -> Result<(), String> {
    let mut iface = String::new();
    let mut i = 0;
    while i < args.len() {
        if args[i] == "--iface" {
            iface = args
                .get(i + 1)
                .cloned()
                .ok_or_else(|| String::from("missing --iface value"))?;
            i += 2;
        } else {
            return Err(format!("unknown flag '{}'", args[i]));
        }
    }
    validate_iface_name(&iface)?;
    cleanup_pins(&iface);
    outln!("{{\"ok\":true,\"iface\":\"{iface}\",\"detached\":true}}");
    Ok(())
}

fn cmd_status(args: &[String]) -> Result<(), String> {
    let mut iface = String::new();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--iface" => {
                iface = args
                    .get(i + 1)
                    .cloned()
                    .ok_or_else(|| String::from("missing --iface value"))?;
                i += 2;
            }
            "--json" => i += 1,
            other => return Err(format!("unknown flag '{other}'")),
        }
    }
    validate_iface_name(&iface)?;
    let dir = pin_dir(&iface);
    if !path_exists(&format!("{dir}/cfg")) {
        outln!(
            "{{\"ok\":true,\"active\":false,\"version\":\"{}\",\"iface\":\"{}\"}}",
            ARK_CONED_VERSION,
            iface
        );
        return Ok(());
    }

    let cfg_fd = bpf_obj_get(&format!("{dir}/cfg"))?;
    let port_fd = bpf_obj_get(&format!("{dir}/ports"))?;
    let stats_fd = bpf_obj_get(&format!("{dir}/stats"))?;
    let z: u32 = 0;
    let cfg: ArkConeCfg = bpf_map_lookup_elem(&cfg_fd, &z)?;
    let st = bpf_map_lookup_percpu_stats(&stats_fd)?;

    let mut active_dyn = 0u32;
    let mut active_upnp = 0u32;
    let mut reserved_host = 0u32;
    let now = monotonic_now_ns();
    for p in (ARK_CONE_PORT_MIN_DYNAMIC as u32)..(ARK_CONE_PORT_COUNT as u32) {
        if let Ok(slot) = bpf_map_lookup_elem::<u32, ArkPortSlot>(&port_fd, &p) {
            if slot.last_seen_ns < ARK_TS_PASSIVE_UPNP {
                continue;
            }
            let fl = owner_flags(slot.owner);
            if (fl & ARK_SLOT_UPNP_PIN) != 0 {
                active_upnp += 1;
            } else if (fl & ARK_SLOT_RESERVED_HOST) != 0 {
                if now >= slot.last_seen_ns && (now - slot.last_seen_ns) <= cfg.udp_ttl_ns {
                    reserved_host += 1;
                }
            } else if (fl & ARK_SLOT_DYNAMIC) != 0 {
                if now >= slot.last_seen_ns && (now - slot.last_seen_ns) <= cfg.udp_ttl_ns {
                    active_dyn += 1;
                }
            }
        }
    }

    let wan_str = if cfg.wan_ipv4_be != 0 {
        format_ipv4_host(u32::from_be(cfg.wan_ipv4_be))
    } else {
        String::from("none")
    };

    outln!(
        "{{\"ok\":true,\"active\":true,\"version\":\"{}\",\"iface\":\"{}\",\"enabled\":{},\"btf_required\":false,\"anti_sweep\":{},\"sweep_threshold\":{},\"l2_mode\":{},\"wan_ipv4\":\"{}\",\"active_dynamic_ports\":{},\"active_upnp_pins\":{},\"reserved_host_ports\":{},\"eg_nat_pkts\":{},\"in_nat_pkts\":{},\"port_preserved_1to1\":{},\"port_remapped\":{},\"local_router_passthru\":{},\"upnp_pin_hits\":{},\"scanner_quarantines\":{},\"scanner_drops\":{},\"spoof_drops\":{},\"csum_zero_pkts\":{},\"frag_pkts\":{}}}",
        ARK_CONED_VERSION,
        iface,
        if cfg.enabled != 0 { "true" } else { "false" },
        if cfg.anti_sweep != 0 { "true" } else { "false" },
        cfg.sweep_threshold,
        cfg.l2_mode,
        wan_str,
        active_dyn,
        active_upnp,
        reserved_host,
        st.eg_nat_pkts,
        st.in_nat_pkts,
        st.port_preserved_1to1,
        st.port_remapped,
        st.local_router_passthru,
        st.upnp_pin_hits,
        st.scanner_quarantines,
        st.scanner_drops,
        st.spoof_drops,
        st.csum_zero_pkts,
        st.frag_pkts
    );
    Ok(())
}

#[cfg(not(test))]
fn run_cli(args: &[String]) -> Result<(), String> {
    let cmd = args.first().map(|s| s.as_str()).unwrap_or("help");
    let rest = if args.len() > 1 { &args[1..] } else { &[] };
    match cmd {
        "self-test" => cmd_self_test(),
        "attach" => cmd_attach(rest, false),
        "daemon" => cmd_attach(rest, true),
        "sync" => cmd_sync(rest),
        "detach" => cmd_detach(rest),
        "status" => cmd_status(rest),
        "--version" | "version" => {
            outln!("ark-coned {}", ARK_CONED_VERSION);
            Ok(())
        }
        _ => {
            errln!(
                "Usage: ark-coned <self-test|attach|daemon|sync|detach|status|version> [--iface IF] ..."
            );
            Ok(())
        }
    }
}

#[cfg(not(test))]
#[unsafe(no_mangle)]
pub extern "C" fn main(argc: c_int, argv: *const *const c_char) -> c_int {
    let mut args = Vec::new();
    for i in 1..(argc.max(0) as usize) {
        let ptr = unsafe { *argv.add(i) };
        if !ptr.is_null() {
            let s = unsafe { CStr::from_ptr(ptr) };
            args.push(s.to_string_lossy().into_owned());
        }
    }
    match run_cli(&args) {
        Ok(()) => 0,
        Err(e) => {
            errln!("ark-coned error: {e}");
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_opts_defaults_and_overrides() {
        let args = alloc::vec![
            String::from("--iface"),
            String::from("pppoe-wan"),
            String::from("--lan-cidr"),
            String::from("192.168.73.0/24"),
            String::from("--reserve-ports"),
            String::from("51821"),
            String::from("--sweep-threshold"),
            String::from("5"),
        ];
        let o = parse_attach_opts(&args).unwrap();
        assert_eq!(o.iface, "pppoe-wan");
        assert_eq!(o.lan_cidrs.len(), 1);
        assert_eq!(o.reserve_ports, alloc::vec![51821]);
        assert!(o.deny_ports.contains(&3702));
        assert_eq!(o.sweep_threshold, 5);
    }
}
