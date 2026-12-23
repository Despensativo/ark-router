// SPDX-License-Identifier: GPL-2.0-only
//! `ark-shaperd v2.2.1` — Ultra-lean `#![no_std]` + `alloc` Rust controller & Dual-Signal Hybrid Autorate daemon (< 200 KiB static musl).

#![cfg_attr(not(test), no_std)]
#![cfg_attr(not(test), no_main)]

extern crate alloc;

mod abi;
mod bpf_sys;
mod elf_loader;

use abi::{
    fmt_x1000, parse_bool_flag, parse_scaled_u64, recommended_gso_max_bytes, ArkEdtState,
    ArkShaperCfg, ArkTelemetry, ARK_CFG_DEFAULT_FLAGS, ARK_CFG_F_ECN, ARK_CFG_F_SPARSE_BOOST,
    ARK_CFG_F_SWARM_SHIELD, ARK_CFG_F_V21_INIT, ARK_L2_ETHER, ARK_L2_NONE_PPP,
};
use alloc::format;
use alloc::string::String;
use alloc::vec::Vec;
use bpf_sys::{
    bpf_link_create_tcx, bpf_link_update, bpf_map_lookup_elem, bpf_map_lookup_percpu_telemetry,
    bpf_map_update_elem, bpf_obj_get, bpf_obj_pin, count_tx_queues, detect_l2_mode,
    ensure_bpffs_mounted, get_ifindex, mkdir_p, monotonic_now_ns, parse_reflectors_csv,
    read_file_bytes, read_iface_gso_max_size, remove_dir_quiet, remove_file_quiet, spawn_wait,
    spawn_wait_opts, validate_iface_name, write_fd, IcmpProber, DEFAULT_REFLECTORS_CSV,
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
use elf_loader::{
    create_swarm_map_standalone, load_ark_shaper_elf, reload_prog_with_existing_maps,
};

pub const ARK_SHAPERD_VERSION: &str = "2.2.1";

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
        let mut ptr: *mut c_void = ptr::null_mut();
        let align = layout.align().max(core::mem::size_of::<usize>());
        let sz = layout.size().max(1);
        if unsafe { posix_memalign(&mut ptr, align, sz) } == 0 {
            ptr as *mut u8
        } else {
            ptr::null_mut()
        }
    }

    unsafe fn dealloc(&self, ptr: *mut u8, _layout: Layout) {
        if !ptr.is_null() {
            unsafe {
                free(ptr as *mut c_void);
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
    write_fd(2, b"ark-shaperd: fatal panic\n");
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

static EMBEDDED_BPF_ELF: &[u8] = include_bytes!(concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../bpf/ark_shaper_tc.slim.bpf.o"
));

const PIN_FILES: &[&str] = &[
    "egress_link",
    "prog",
    "cfg",
    "state",
    "flows",
    "swarms",
    "stats",
];

fn pin_dir(iface: &str) -> String {
    format!("/sys/fs/bpf/ark_shaper/{iface}")
}

fn cleanup_pin_dir(iface: &str) {
    let dir = pin_dir(iface);
    for f in PIN_FILES {
        remove_file_quiet(&format!("{dir}/{f}"));
    }
    remove_dir_quiet(&dir);
}

fn run_tc(args: &[&str]) -> Result<(), String> {
    spawn_wait("tc", args)
}

fn setup_fq_qdisc(iface: &str) -> Result<&'static str, String> {
    let txq = count_tx_queues(iface);
    if txq > 1 && run_tc(&["qdisc", "replace", "dev", iface, "root", "handle", "1:", "mq"]).is_ok()
    {
        let mut all_ok = true;
        for q in 1..=txq {
            let parent = format!("1:{q:x}");
            if run_tc(&[
                "qdisc",
                "replace",
                "dev",
                iface,
                "parent",
                &parent,
                "fq",
                "quantum",
                "3028",
                "initial_quantum",
                "15140",
                "horizon",
                "1s",
                "nopacing",
            ])
            .is_err()
            {
                all_ok = false;
                break;
            }
        }
        if all_ok {
            return Ok("mq+fq");
        }
        let _ = run_tc(&["qdisc", "del", "dev", iface, "root"]);
    }

    run_tc(&[
        "qdisc",
        "replace",
        "dev",
        iface,
        "root",
        "fq",
        "quantum",
        "3028",
        "initial_quantum",
        "15140",
        "horizon",
        "1s",
        "nopacing",
    ])?;
    Ok("fq")
}

/// Parse `--gso-max <N|auto>`: `0` or `"auto"` selects automatic Multi-Gigabit tier (`None`).
fn parse_gso_opt(s: &str) -> Result<Option<u32>, &'static str> {
    let t = s.trim();
    if t.eq_ignore_ascii_case("auto") || t == "0" {
        return Ok(None);
    }
    let v: u32 = t.parse().map_err(|_| "invalid --gso-max")?;
    if !(1000..=65536).contains(&v) {
        return Err("--gso-max out of range (0|auto or 1000..65536)");
    }
    Ok(Some(v))
}

fn apply_gso_cap(iface: &str, rate_kbps: u64, custom_gso: Option<u32>) -> u32 {
    let target = custom_gso.unwrap_or_else(|| recommended_gso_max_bytes(rate_kbps));
    let t_str = format!("{target}");
    if spawn_wait_opts(
        "ip",
        &[
            "link",
            "set",
            "dev",
            iface,
            "gso_max_size",
            &t_str,
            "gso_ipv4_max_size",
            &t_str,
        ],
        true,
    )
    .is_ok()
    {
        return target;
    }
    if spawn_wait_opts("ip", &["link", "set", "dev", iface, "gso_max_size", &t_str], true).is_ok()
    {
        return target;
    }
    read_iface_gso_max_size(iface)
}

fn set_flag_bit(flags: &mut u32, bit: u32, enabled: bool) {
    if enabled {
        *flags |= bit;
    } else {
        *flags &= !bit;
    }
}

fn cmd_attach(args: &[String]) -> Result<(), String> {
    let mut iface = String::new();
    let mut rate_kbps: Option<u64> = None;
    let mut overhead: i32 = 0;
    let mut target_us: u64 = 5_000;
    let mut max_us: u64 = 25_000;
    let mut sparse_max_pkt: u32 = 1600;
    let mut flags: u32 = ARK_CFG_DEFAULT_FLAGS;
    let mut bpf_obj: Option<String> = None;
    let mut gso_max: Option<u32> = None;
    let mut json = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--iface" => {
                i += 1;
                iface = args.get(i).cloned().ok_or("missing --iface value")?;
            }
            "--rate-mbps" => {
                i += 1;
                let s = args.get(i).ok_or("missing --rate-mbps value")?;
                rate_kbps = Some(parse_scaled_u64(s, 1000)?);
            }
            "--overhead" => {
                i += 1;
                overhead = args
                    .get(i)
                    .ok_or("missing --overhead value")?
                    .parse()
                    .map_err(|_| "invalid --overhead")?;
            }
            "--target-ms" => {
                i += 1;
                let s = args.get(i).ok_or("missing --target-ms value")?;
                target_us = parse_scaled_u64(s, 1000)?;
            }
            "--max-ms" => {
                i += 1;
                let s = args.get(i).ok_or("missing --max-ms value")?;
                max_us = parse_scaled_u64(s, 1000)?;
            }
            "--sparse-max-pkt" => {
                i += 1;
                sparse_max_pkt = args
                    .get(i)
                    .ok_or("missing --sparse-max-pkt value")?
                    .parse()
                    .map_err(|_| "invalid --sparse-max-pkt")?;
            }
            "--gso-max" => {
                i += 1;
                gso_max = parse_gso_opt(args.get(i).ok_or("missing --gso-max value")?)?;
            }
            "--ecn" => {
                i += 1;
                let v = parse_bool_flag(args.get(i).ok_or("missing --ecn value")?)?;
                set_flag_bit(&mut flags, ARK_CFG_F_ECN, v);
            }
            "--sparse-boost" => {
                i += 1;
                let v = parse_bool_flag(args.get(i).ok_or("missing --sparse-boost value")?)?;
                set_flag_bit(&mut flags, ARK_CFG_F_SPARSE_BOOST, v);
            }
            "--swarm-shield" => {
                i += 1;
                let v = parse_bool_flag(args.get(i).ok_or("missing --swarm-shield value")?)?;
                set_flag_bit(&mut flags, ARK_CFG_F_SWARM_SHIELD, v);
            }
            "--bpf-obj" => {
                i += 1;
                bpf_obj = Some(args.get(i).cloned().ok_or("missing --bpf-obj path")?);
            }
            "--json" => json = true,
            other => return Err(format!("unknown attach flag: {other}")),
        }
        i += 1;
    }

    let rate_kbps = rate_kbps.ok_or("--rate-mbps <N> is required")?;
    let ifindex = get_ifindex(&iface)?;
    ensure_bpffs_mounted()?;

    cleanup_pin_dir(&iface);
    let pdir = pin_dir(&iface);
    mkdir_p(&pdir)?;

    let res = (|| -> Result<(&'static str, &'static str, u32, &'static str, ArkShaperCfg, usize, String), String> {
        let external_bytes;
        let elf_bytes: &[u8] = if let Some(ref path) = bpf_obj {
            external_bytes = read_file_bytes(path)?;
            &external_bytes
        } else {
            EMBEDDED_BPF_ELF
        };

        let loaded = load_ark_shaper_elf(elf_bytes)?;
        let l2_mode = detect_l2_mode(&iface);
        let cfg = ArkShaperCfg::from_params(
            rate_kbps,
            overhead,
            target_us,
            max_us,
            l2_mode,
            sparse_max_pkt,
            flags,
        )?;

        let key0: u32 = 0;
        bpf_map_update_elem(&loaded.cfg_map_fd, &key0, &cfg, 0)?;

        bpf_obj_pin(&loaded.prog_fd, &format!("{pdir}/prog"))?;
        bpf_obj_pin(&loaded.cfg_map_fd, &format!("{pdir}/cfg"))?;
        bpf_obj_pin(&loaded.state_map_fd, &format!("{pdir}/state"))?;
        bpf_obj_pin(&loaded.flow_map_fd, &format!("{pdir}/flows"))?;
        bpf_obj_pin(&loaded.swarm_map_fd, &format!("{pdir}/swarms"))?;
        bpf_obj_pin(&loaded.stats_map_fd, &format!("{pdir}/stats"))?;

        let attach_mode = match bpf_link_create_tcx(&loaded.prog_fd, ifindex) {
            Ok(link_fd) => {
                bpf_obj_pin(&link_fd, &format!("{pdir}/egress_link"))?;
                "tcx_egress"
            }
            Err(_) => {
                let _ = run_tc(&["qdisc", "replace", "dev", &iface, "clsact"]);
                let pin_prog = format!("{pdir}/prog");
                run_tc(&[
                    "filter", "replace", "dev", &iface, "egress", "bpf", "da", "pinned", &pin_prog,
                ])?;
                "clsact_bpf"
            }
        };

        let qdisc_mode = setup_fq_qdisc(&iface)?;
        let gso_applied = apply_gso_cap(&iface, rate_kbps, gso_max);

        let l2_str = match l2_mode {
            ARK_L2_ETHER => "ether",
            ARK_L2_NONE_PPP => "l3_ppp",
            _ => "auto",
        };

        Ok((
            attach_mode,
            qdisc_mode,
            gso_applied,
            l2_str,
            cfg,
            loaded.insn_count,
            loaded.verifier_log,
        ))
    })();

    let (attach_mode, qdisc_mode, gso_applied, l2_str, cfg, insn_count, verifier_log) = match res {
        Ok(ok) => ok,
        Err(e) => {
            cleanup_pin_dir(&iface);
            return Err(e);
        }
    };

    let rate_s = fmt_x1000(rate_kbps);
    let target_s = fmt_x1000(target_us);
    let max_s = fmt_x1000(max_us);
    let f_ecn = (cfg.flags & ARK_CFG_F_ECN) != 0;
    let f_sp = (cfg.flags & ARK_CFG_F_SPARSE_BOOST) != 0;
    let f_sw = (cfg.flags & ARK_CFG_F_SWARM_SHIELD) != 0;

    if json {
        outln!(
            "{{\"status\":\"attached\",\"iface\":\"{iface}\",\"ifindex\":{ifindex},\
             \"attach_mode\":\"{attach_mode}\",\"qdisc\":\"{qdisc_mode}\",\
             \"l2_mode\":\"{l2_str}\",\"insns\":{insn_count},\"rate_mbps\":{rate_s},\
             \"overhead_bytes\":{overhead},\"target_ms\":{target_s},\
             \"max_ms\":{max_s},\"sparse_max_pkt\":{sparse_max_pkt},\
             \"gso_max_size\":{gso_applied},\
             \"flags\":{{\"ecn\":{f_ecn},\"sparse_boost\":{f_sp},\"swarm_shield\":{f_sw}}}}}"
        );
    } else {
        outln!(
            "ark-shaperd: attached to {iface} (ifindex={ifindex}, mode={attach_mode}, qdisc={qdisc_mode}, l2={l2_str}, insns={insn_count}, rate={rate_s} Mbps, overhead={overhead} B, target={target_s} ms, max={max_s} ms, sparse_max={sparse_max_pkt} B, gso_max={gso_applied}, ecn={f_ecn}, sparse={f_sp}, swarm={f_sw})"
        );
        if let Some(last_line) = verifier_log
            .lines()
            .rev()
            .find(|l| l.contains("processed "))
        {
            outln!("verifier: {last_line}");
        }
    }
    Ok(())
}

/// Atomic in-place configuration update (`set-config` & `set-rate`) with zero detach / zero packet drop.
fn cmd_set_config(args: &[String], require_rate: bool) -> Result<(), String> {
    let mut iface = String::new();
    let mut opt_rate_kbps: Option<u64> = None;
    let mut opt_overhead: Option<i32> = None;
    let mut opt_target_us: Option<u64> = None;
    let mut opt_max_us: Option<u64> = None;
    let mut opt_sparse_max: Option<u32> = None;
    let mut opt_gso: Option<Option<u32>> = None;
    let mut opt_ecn: Option<bool> = None;
    let mut opt_sparse_boost: Option<bool> = None;
    let mut opt_swarm_shield: Option<bool> = None;
    let mut json = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--iface" => {
                i += 1;
                iface = args.get(i).cloned().ok_or("missing --iface value")?;
            }
            "--rate-mbps" => {
                i += 1;
                opt_rate_kbps = Some(parse_scaled_u64(
                    args.get(i).ok_or("missing --rate-mbps value")?,
                    1000,
                )?);
            }
            "--overhead" => {
                i += 1;
                opt_overhead = Some(
                    args.get(i)
                        .ok_or("missing --overhead value")?
                        .parse()
                        .map_err(|_| "invalid --overhead")?,
                );
            }
            "--target-ms" => {
                i += 1;
                opt_target_us = Some(parse_scaled_u64(
                    args.get(i).ok_or("missing --target-ms value")?,
                    1000,
                )?);
            }
            "--max-ms" => {
                i += 1;
                opt_max_us = Some(parse_scaled_u64(
                    args.get(i).ok_or("missing --max-ms value")?,
                    1000,
                )?);
            }
            "--sparse-max-pkt" => {
                i += 1;
                opt_sparse_max = Some(
                    args.get(i)
                        .ok_or("missing --sparse-max-pkt value")?
                        .parse()
                        .map_err(|_| "invalid --sparse-max-pkt")?,
                );
            }
            "--gso-max" => {
                i += 1;
                opt_gso = Some(parse_gso_opt(args.get(i).ok_or("missing --gso-max value")?)?);
            }
            "--ecn" => {
                i += 1;
                opt_ecn = Some(parse_bool_flag(args.get(i).ok_or("missing --ecn value")?)?);
            }
            "--sparse-boost" => {
                i += 1;
                opt_sparse_boost = Some(parse_bool_flag(
                    args.get(i).ok_or("missing --sparse-boost value")?,
                )?);
            }
            "--swarm-shield" => {
                i += 1;
                opt_swarm_shield = Some(parse_bool_flag(
                    args.get(i).ok_or("missing --swarm-shield value")?,
                )?);
            }
            "--json" => json = true,
            other => return Err(format!("unknown config flag: {other}")),
        }
        i += 1;
    }

    validate_iface_name(&iface)?;
    if require_rate && opt_rate_kbps.is_none() {
        return Err(String::from("--rate-mbps <N> is required"));
    }

    let cfg_fd = bpf_obj_get(&format!("{}/cfg", pin_dir(&iface)))?;
    let key0: u32 = 0;
    let cur: ArkShaperCfg = bpf_map_lookup_elem(&cfg_fd, &key0)?;

    let mut next = cur;
    if (next.flags & ARK_CFG_F_V21_INIT) == 0 {
        next.flags |= ARK_CFG_F_SWARM_SHIELD | ARK_CFG_F_V21_INIT;
    }
    if next.sparse_max_pkt == 0 {
        next.sparse_max_pkt = 1600;
    }

    let rate_kbps = opt_rate_kbps.unwrap_or((cur.rate_bps / 1000).max(100));
    let target_us = opt_target_us.unwrap_or((cur.target_sojourn_ns / 1000).max(200));
    let max_us = opt_max_us.unwrap_or((cur.max_sojourn_ns / 1000).max(target_us));

    if let Some(ov) = opt_overhead {
        next.overhead_bytes = ov;
    }
    if let Some(sm) = opt_sparse_max {
        next.sparse_max_pkt = sm;
    }
    if let Some(v) = opt_ecn {
        set_flag_bit(&mut next.flags, ARK_CFG_F_ECN, v);
    }
    if let Some(v) = opt_sparse_boost {
        set_flag_bit(&mut next.flags, ARK_CFG_F_SPARSE_BOOST, v);
    }
    if let Some(v) = opt_swarm_shield {
        set_flag_bit(&mut next.flags, ARK_CFG_F_SWARM_SHIELD, v);
    }

    next.recompute_derived(rate_kbps, target_us, max_us)?;
    bpf_map_update_elem(&cfg_fd, &key0, &next, 0)?;

    let gso_applied = match opt_gso {
        Some(custom) => apply_gso_cap(&iface, rate_kbps, custom),
        None if opt_rate_kbps.is_some() => apply_gso_cap(&iface, rate_kbps, None),
        None => read_iface_gso_max_size(&iface),
    };

    let old_s = fmt_x1000(cur.rate_bps / 1000);
    let new_s = fmt_x1000(next.rate_bps / 1000);
    let target_s = fmt_x1000(next.target_sojourn_ns / 1000);
    let max_s = fmt_x1000(next.max_sojourn_ns / 1000);
    let f_ecn = (next.flags & ARK_CFG_F_ECN) != 0;
    let f_sp = (next.flags & ARK_CFG_F_SPARSE_BOOST) != 0;
    let f_sw = (next.flags & ARK_CFG_F_SWARM_SHIELD) != 0;

    if json {
        outln!(
            "{{\"status\":\"updated\",\"iface\":\"{iface}\",\"old_rate_mbps\":{old_s},\
             \"new_rate_mbps\":{new_s},\"ns_per_byte_q32\":{},\"overhead_bytes\":{},\
             \"target_ms\":{target_s},\"max_ms\":{max_s},\"sparse_max_pkt\":{},\
             \"gso_max_size\":{gso_applied},\
             \"flags\":{{\"ecn\":{f_ecn},\"sparse_boost\":{f_sp},\"swarm_shield\":{f_sw}}}}}",
            next.ns_per_byte_q32,
            next.overhead_bytes,
            next.sparse_max_pkt
        );
    } else {
        outln!(
            "ark-shaperd: {iface} updated rate {old_s} -> {new_s} Mbps (ov={} B, target={target_s} ms, max={max_s} ms, sparse_max={} B, gso_max={gso_applied}, ecn={f_ecn}, sparse={f_sp}, swarm={f_sw})",
            next.overhead_bytes,
            next.sparse_max_pkt
        );
    }
    Ok(())
}

/// Atomic zero-packet-drop BPF bytecode upgrade via `BPF_LINK_UPDATE` preserving all pinned maps & counters.
fn cmd_reload_prog(args: &[String]) -> Result<(), String> {
    let mut iface = String::new();
    let mut bpf_obj: Option<String> = None;
    let mut json = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--iface" => {
                i += 1;
                iface = args.get(i).cloned().ok_or("missing --iface value")?;
            }
            "--bpf-obj" => {
                i += 1;
                bpf_obj = Some(args.get(i).cloned().ok_or("missing --bpf-obj path")?);
            }
            "--json" => json = true,
            other => return Err(format!("unknown reload-prog flag: {other}")),
        }
        i += 1;
    }

    validate_iface_name(&iface)?;
    let pdir = pin_dir(&iface);

    let cfg_fd = bpf_obj_get(&format!("{pdir}/cfg"))?;
    let state_fd = bpf_obj_get(&format!("{pdir}/state"))?;
    let flow_fd = bpf_obj_get(&format!("{pdir}/flows"))?;
    let swarm_fd = match bpf_obj_get(&format!("{pdir}/swarms")) {
        Ok(fd) => fd,
        Err(_) => {
            let fd = create_swarm_map_standalone()?;
            bpf_obj_pin(&fd, &format!("{pdir}/swarms"))?;
            fd
        }
    };
    let stats_fd = bpf_obj_get(&format!("{pdir}/stats"))?;
    let link_fd_opt = bpf_obj_get(&format!("{pdir}/egress_link")).ok();

    // Upgrade pre-v2.1 cfg flags seamlessly to enable ARK_CFG_F_SWARM_SHIELD
    let key0: u32 = 0;
    let mut cfg: ArkShaperCfg = bpf_map_lookup_elem(&cfg_fd, &key0)?;
    if (cfg.flags & ARK_CFG_F_V21_INIT) == 0 {
        cfg.flags |= ARK_CFG_F_SWARM_SHIELD | ARK_CFG_F_V21_INIT;
        if cfg.sparse_max_pkt == 0 {
            cfg.sparse_max_pkt = 1600;
        }
        bpf_map_update_elem(&cfg_fd, &key0, &cfg, 0)?;
    }

    let external_bytes;
    let elf_bytes: &[u8] = if let Some(ref path) = bpf_obj {
        external_bytes = read_file_bytes(path)?;
        &external_bytes
    } else {
        EMBEDDED_BPF_ELF
    };

    let existing = [
        ("ark_cfg_map", cfg_fd.raw()),
        ("ark_state_map", state_fd.raw()),
        ("ark_flow_map", flow_fd.raw()),
        ("ark_swarm_map", swarm_fd.raw()),
        ("ark_stats_map", stats_fd.raw()),
    ];

    let (new_prog_fd, insn_count, verifier_log) =
        reload_prog_with_existing_maps(elf_bytes, &existing)?;

    let pin_prog = format!("{pdir}/prog");
    if let Some(ref link_fd) = link_fd_opt {
        bpf_link_update(link_fd, &new_prog_fd)?;
        remove_file_quiet(&pin_prog);
        bpf_obj_pin(&new_prog_fd, &pin_prog)?;
    } else {
        remove_file_quiet(&pin_prog);
        bpf_obj_pin(&new_prog_fd, &pin_prog)?;
        run_tc(&[
            "filter", "replace", "dev", &iface, "egress", "bpf", "da", "pinned", &pin_prog,
        ])?;
    }

    let f_ecn = (cfg.flags & ARK_CFG_F_ECN) != 0;
    let f_sp = (cfg.flags & ARK_CFG_F_SPARSE_BOOST) != 0;
    let f_sw = (cfg.flags & ARK_CFG_F_SWARM_SHIELD) != 0;

    if json {
        outln!(
            "{{\"status\":\"reloaded\",\"iface\":\"{iface}\",\"insns\":{insn_count},\
             \"flags\":{{\"ecn\":{f_ecn},\"sparse_boost\":{f_sp},\"swarm_shield\":{f_sw}}}}}"
        );
    } else {
        outln!(
            "ark-shaperd: hot-reloaded BPF program on {iface} via BPF_LINK_UPDATE (insns={insn_count}, zero packet drop)"
        );
        if let Some(last_line) = verifier_log
            .lines()
            .rev()
            .find(|l| l.contains("processed "))
        {
            outln!("verifier: {last_line}");
        }
    }
    Ok(())
}

fn cmd_status(args: &[String]) -> Result<(), String> {
    let mut iface = String::new();
    let mut json = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--iface" => {
                i += 1;
                iface = args.get(i).cloned().ok_or("missing --iface value")?;
            }
            "--json" => json = true,
            other => return Err(format!("unknown status flag: {other}")),
        }
        i += 1;
    }

    validate_iface_name(&iface)?;
    let pdir = pin_dir(&iface);
    let cfg_fd = bpf_obj_get(&format!("{pdir}/cfg"))?;
    let state_fd = bpf_obj_get(&format!("{pdir}/state"))?;
    let stats_fd = bpf_obj_get(&format!("{pdir}/stats"))?;

    let key0: u32 = 0;
    let cfg: ArkShaperCfg = bpf_map_lookup_elem(&cfg_fd, &key0)?;
    let st: ArkEdtState = bpf_map_lookup_elem(&state_fd, &key0)?;
    let tel: ArkTelemetry = bpf_map_lookup_percpu_telemetry(&stats_fd)?;

    let now_ns = monotonic_now_ns();
    let backlog_us = if st.horizon_ns > now_ns && now_ns > 0 {
        (st.horizon_ns - now_ns) / 1000
    } else {
        0
    };
    let avg_sojourn_us = if tel.tx_pkts > 0 {
        (tel.sum_sojourn_ns / tel.tx_pkts) / 1000
    } else {
        0
    };
    let max_sojourn_us = tel.max_sojourn_ns / 1000;
    let rate_s = fmt_x1000(cfg.rate_bps / 1000);
    let target_s = fmt_x1000(cfg.target_sojourn_ns / 1000);
    let max_s = fmt_x1000(cfg.max_sojourn_ns / 1000);
    let backlog_s = fmt_x1000(backlog_us);
    let avg_s = fmt_x1000(avg_sojourn_us);
    let max_soj_s = fmt_x1000(max_sojourn_us);
    let sparse_max = if cfg.sparse_max_pkt > 0 {
        cfg.sparse_max_pkt
    } else {
        1600
    };
    let gso_max = read_iface_gso_max_size(&iface);
    let f_ecn = (cfg.flags & ARK_CFG_F_ECN) != 0;
    let f_sp = (cfg.flags & ARK_CFG_F_SPARSE_BOOST) != 0;
    let f_sw = if (cfg.flags & ARK_CFG_F_V21_INIT) == 0 {
        true
    } else {
        (cfg.flags & ARK_CFG_F_SWARM_SHIELD) != 0
    };

    let l2_str = match cfg.l2_mode {
        ARK_L2_ETHER => "ether",
        ARK_L2_NONE_PPP => "l3_ppp",
        _ => "auto",
    };

    if json {
        outln!(
            "{{\"iface\":\"{iface}\",\"rate_mbps\":{rate_s},\"rate_bps\":{},\
             \"overhead_bytes\":{},\"target_ms\":{target_s},\"max_ms\":{max_s},\
             \"sparse_max_pkt\":{sparse_max},\"gso_max_size\":{gso_max},\
             \"flags\":{{\"ecn\":{f_ecn},\"sparse_boost\":{f_sp},\"swarm_shield\":{f_sw}}},\
             \"l2_mode\":\"{l2_str}\",\"edt_backlog_ms\":{backlog_s},\
             \"pkts\":{},\"tx_pkts\":{},\"wire_bytes\":{},\"sparse_boosted\":{},\
             \"swarm_demoted\":{},\"ecn_marks\":{},\"aqm_drops\":{},\"horizon_drops\":{},\
             \"avg_sojourn_ms\":{avg_s},\"max_sojourn_ms\":{max_soj_s},\
             \"histogram\":{{\"lt_1ms\":{},\"ms_1_5\":{},\"ms_5_15\":{},\"gt_15ms\":{}}}}}",
            cfg.rate_bps,
            cfg.overhead_bytes,
            tel.pkts,
            tel.tx_pkts,
            tel.wire_bytes,
            tel.sparse_boosted,
            tel.swarm_demoted,
            tel.ecn_marks,
            tel.aqm_drops,
            tel.horizon_drops,
            tel.hist_lt_1ms,
            tel.hist_1_5ms,
            tel.hist_5_15ms,
            tel.hist_gt_15ms
        );
    } else {
        outln!("Interface       : {iface} (l2={l2_str}, gso_max={gso_max} B)");
        outln!(
            "Shaper Rate     : {rate_s} Mbps (overhead={} B, target={target_s} ms, max={max_s} ms, sparse_max={sparse_max} B)",
            cfg.overhead_bytes
        );
        outln!(
            "Active Flags    : ecn={f_ecn} | sparse_boost={f_sp} | swarm_shield={f_sw}"
        );
        outln!(
            "Packets / Bytes : {} seen, {} tx, {} wire bytes",
            tel.pkts, tel.tx_pkts, tel.wire_bytes
        );
        outln!(
            "Sparse / AQM    : {} sparse-boosted | {} swarm-demoted | {} ECN marks | {} AQM drops ({} horizon)",
            tel.sparse_boosted, tel.swarm_demoted, tel.ecn_marks, tel.aqm_drops, tel.horizon_drops
        );
        outln!(
            "EDT Sojourn     : avg={avg_s} ms | max={max_soj_s} ms | active_backlog={backlog_s} ms"
        );
        outln!(
            "Histogram       : <1ms={} | 1-5ms={} | 5-15ms={} | >=15ms={}",
            tel.hist_lt_1ms, tel.hist_1_5ms, tel.hist_5_15ms, tel.hist_gt_15ms
        );
    }
    Ok(())
}

#[derive(Clone, Copy, Debug)]
pub struct HybridTickInput {
    pub cur_kbps: u64,
    pub min_kbps: u64,
    pub base_kbps: u64,
    pub max_kbps: u64,
    pub target_us: u64,
    pub delta_thr_us: u64,
    pub has_rtt: bool,
    pub consensus_delta_us: u64,
    pub tick_soj_us: u64,
    pub hdrop_permille: u64,
    pub gt15_permille: u64,
    pub achieved_kbps: u64,
}

/// Closed-loop v2.2.1 Dual-Signal Hybrid Autorate decision engine combining:
/// - Sensor 1 (external ICMP Echo consensus delta above Dual-EWMA baseline, gated by real UL activity >= 12% or >= 5 Mbps)
/// - Sensor 2 (internal eBPF EDT sojourn, >=15ms tail histogram, and horizon drops)
pub fn decide_hybrid_rate(inp: &HybridTickInput) -> (&'static str, u64) {
    let cur = inp.cur_kbps;
    let ul_active = inp.achieved_kbps >= (cur * 12) / 100 || inp.achieved_kbps >= 5_000;
    let rtt_bloat = inp.has_rtt && ul_active && inp.consensus_delta_us > inp.delta_thr_us;
    let ebpf_bloat = inp.tick_soj_us > (inp.target_us * 155) / 100
        || inp.gt15_permille > 75
        || inp.hdrop_permille > 35;

    if rtt_bloat || ebpf_bloat {
        let next = ((cur * 88) / 100).max(inp.min_kbps);
        return ("step_down", next);
    }

    let rtt_clean = !inp.has_rtt || inp.consensus_delta_us <= (inp.delta_thr_us * 60) / 100;
    let ebpf_clean = inp.tick_soj_us <= (inp.target_us * 130) / 100 && inp.hdrop_permille < 20;

    if inp.achieved_kbps >= (cur * 70) / 100 && ebpf_clean && rtt_clean {
        let next = ((cur * 105) / 100 + 2500).min(inp.max_kbps);
        return ("probe_up", next);
    }

    if inp.achieved_kbps < (cur * 15) / 100
        && rtt_clean
        && cur.abs_diff(inp.base_kbps) > 1000
    {
        let next = if cur > inp.base_kbps {
            cur - ((cur - inp.base_kbps) / 5).max(1)
        } else {
            cur + ((inp.base_kbps - cur) / 5).max(1)
        };
        return ("decay_base", next.clamp(inp.min_kbps, inp.max_kbps));
    }

    ("hold", cur)
}

fn cmd_autorate(args: &[String]) -> Result<(), String> {
    let mut iface = String::new();
    let mut min_kbps: Option<u64> = None;
    let mut base_kbps: Option<u64> = None;
    let mut max_kbps: Option<u64> = None;
    let mut ticks: Option<usize> = None;
    let mut interval_ms: u64 = 200;
    let mut delta_thr_us: u64 = 15_000;
    let mut reflectors_csv = String::from(DEFAULT_REFLECTORS_CSV);
    let mut json = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--iface" => {
                i += 1;
                iface = args.get(i).cloned().ok_or("missing --iface value")?;
            }
            "--min-mbps" => {
                i += 1;
                min_kbps = Some(parse_scaled_u64(args.get(i).ok_or("missing --min-mbps")?, 1000)?);
            }
            "--base-mbps" => {
                i += 1;
                base_kbps =
                    Some(parse_scaled_u64(args.get(i).ok_or("missing --base-mbps")?, 1000)?);
            }
            "--max-mbps" => {
                i += 1;
                max_kbps = Some(parse_scaled_u64(args.get(i).ok_or("missing --max-mbps")?, 1000)?);
            }
            "--ticks" => {
                i += 1;
                let s = args.get(i).ok_or("missing --ticks")?;
                let n: usize = s.parse().map_err(|_| "invalid --ticks")?;
                ticks = Some(n);
            }
            "--interval-ms" => {
                i += 1;
                interval_ms = args
                    .get(i)
                    .ok_or("missing --interval-ms")?
                    .parse()
                    .map_err(|_| "invalid --interval-ms")?;
            }
            "--delta-thr-ms" => {
                i += 1;
                let s = args.get(i).ok_or("missing --delta-thr-ms")?;
                delta_thr_us = parse_scaled_u64(s, 1000)?;
                if !(1_000..=500_000).contains(&delta_thr_us) {
                    return Err(String::from("--delta-thr-ms out of range (1.0..500.0)"));
                }
            }
            "--reflectors" => {
                i += 1;
                reflectors_csv = args.get(i).cloned().ok_or("missing --reflectors")?;
            }
            "--json" => json = true,
            other => return Err(format!("unknown autorate flag: {other}")),
        }
        i += 1;
    }

    validate_iface_name(&iface)?;
    let min_kbps = min_kbps.ok_or("--min-mbps is required")?;
    let base_kbps = base_kbps.ok_or("--base-mbps is required")?;
    let max_kbps = max_kbps.ok_or("--max-mbps is required")?;
    let reflector_ips = parse_reflectors_csv(&reflectors_csv)?;
    // Allow --ticks 0 for continuous background daemon mode (used by ark-shaper-ui-ctl)!
    let max_ticks = ticks.unwrap_or(0);
    let continuous = max_ticks == 0;

    if min_kbps < 100 || min_kbps > base_kbps || base_kbps > max_kbps {
        return Err(String::from("require 0.1 <= min-mbps <= base-mbps <= max-mbps"));
    }

    let pdir = pin_dir(&iface);
    let cfg_fd = bpf_obj_get(&format!("{pdir}/cfg"))?;
    let stats_fd = bpf_obj_get(&format!("{pdir}/stats"))?;
    let key0: u32 = 0;

    let mut cfg: ArkShaperCfg = bpf_map_lookup_elem(&cfg_fd, &key0)?;
    let initial_kbps = (cfg.rate_bps / 1000).clamp(min_kbps, max_kbps);
    let mut cur_kbps = initial_kbps;
    let mut target_us = (cfg.target_sojourn_ns / 1000).max(1000);

    let mut prober = IcmpProber::new(&iface, &reflector_ips);
    let mut prev_tel = bpf_map_lookup_percpu_telemetry(&stats_fd)?;
    let mut prev_ns = monotonic_now_ns();
    let mut history_json = Vec::with_capacity(if continuous { 0 } else { max_ticks });
    let mut last_sensor = "ebpf_only";

    let mut tick = 0usize;
    while continuous || tick < max_ticks {
        tick = tick.wrapping_add(1);
        prober.drain_replies();
        prober.send_next_probe();
        prober.poll_wait_ms(interval_ms.max(20));

        let now_ns = monotonic_now_ns();
        let dt_ns = now_ns.saturating_sub(prev_ns).max(1_000_000);
        let cur_tel = bpf_map_lookup_percpu_telemetry(&stats_fd)?;

        let d_pkts = cur_tel.pkts.saturating_sub(prev_tel.pkts);
        let d_tx = cur_tel.tx_pkts.saturating_sub(prev_tel.tx_pkts);
        let d_bytes = cur_tel.wire_bytes.saturating_sub(prev_tel.wire_bytes);
        let d_drops = cur_tel.aqm_drops.saturating_sub(prev_tel.aqm_drops);
        let d_hdrops = cur_tel.horizon_drops.saturating_sub(prev_tel.horizon_drops);
        let d_ecn = cur_tel.ecn_marks.saturating_sub(prev_tel.ecn_marks);
        let d_soj = cur_tel.sum_sojourn_ns.saturating_sub(prev_tel.sum_sojourn_ns);
        let d_gt15 = cur_tel.hist_gt_15ms.saturating_sub(prev_tel.hist_gt_15ms);

        let achieved_kbps = ((d_bytes as u128 * 8_000_000u128) / (dt_ns as u128)) as u64;
        let tick_soj_us = if d_tx > 0 { (d_soj / d_tx) / 1000 } else { 0 };
        let hdrop_permille = if d_pkts > 0 {
            (d_hdrops * 1000) / d_pkts
        } else {
            0
        };
        let gt15_permille = if d_tx > 0 { (d_gt15 * 1000) / d_tx } else { 0 };

        let (has_rtt, rtt_us, base_rtt_us, consensus_delta_us, sensor) =
            match prober.consensus(now_ns) {
                Some(c) => (
                    true,
                    c.rtt_us,
                    c.base_rtt_us,
                    c.delta_rtt_us,
                    "hybrid_icmp+ebpf",
                ),
                None => (false, 0, 0, 0, "ebpf_only"),
            };
        last_sensor = sensor;

        let (action, next_kbps) = decide_hybrid_rate(&HybridTickInput {
            cur_kbps,
            min_kbps,
            base_kbps,
            max_kbps,
            target_us,
            delta_thr_us,
            has_rtt,
            consensus_delta_us,
            tick_soj_us,
            hdrop_permille,
            gt15_permille,
            achieved_kbps,
        });

        if next_kbps.abs_diff(cur_kbps) >= 200 {
            // Re-read cfg so concurrent set-config edits to flags/overhead/target are preserved!
            if let Ok(latest) = bpf_map_lookup_elem::<u32, ArkShaperCfg>(&cfg_fd, &key0) {
                cfg = latest;
                target_us = (cfg.target_sojourn_ns / 1000).max(1000);
            }
            let prev_gso = recommended_gso_max_bytes(cur_kbps);
            let next_gso = recommended_gso_max_bytes(next_kbps);
            cfg = cfg.with_updated_rate_kbps(next_kbps)?;
            bpf_map_update_elem(&cfg_fd, &key0, &cfg, 0)?;
            if next_gso != prev_gso {
                let _ = apply_gso_cap(&iface, next_kbps, None);
            }
            cur_kbps = next_kbps;
        }

        if !continuous {
            let ach_s = fmt_x1000(achieved_kbps);
            let soj_s = fmt_x1000(tick_soj_us);
            let rtt_s = fmt_x1000(rtt_us);
            let base_rtt_s = fmt_x1000(base_rtt_us);
            let delta_rtt_s = fmt_x1000(consensus_delta_us);
            let rate_s = fmt_x1000(cur_kbps);

            if json {
                history_json.push(format!(
                    "{{\"tick\":{tick},\"achieved_mbps\":{ach_s},\
                     \"sojourn_ms\":{soj_s},\"rtt_ms\":{rtt_s},\
                     \"base_rtt_ms\":{base_rtt_s},\"delta_rtt_ms\":{delta_rtt_s},\
                     \"sensor\":\"{sensor}\",\"drops\":{d_drops},\"ecn\":{d_ecn},\
                     \"action\":\"{action}\",\"rate_mbps\":{rate_s}}}"
                ));
            } else {
                outln!(
                    "[tick {tick}/{max_ticks}] load={ach_s} Mbps | sojourn={soj_s} ms | rtt={rtt_s}/{base_rtt_s} (+{delta_rtt_s}) ms [{sensor}] | drops={d_drops} ecn={d_ecn} -> {action} (rate={rate_s} Mbps)"
                );
            }
        }

        prev_tel = cur_tel;
        prev_ns = now_ns;
    }

    if json && !continuous {
        outln!(
            "{{\"version\":\"{ARK_SHAPERD_VERSION}\",\"iface\":\"{iface}\",\"sensor\":\"{last_sensor}\",\
             \"delta_thr_ms\":{},\"reflectors\":{},\
             \"min_mbps\":{},\"base_mbps\":{},\
             \"max_mbps\":{},\"ticks\":{max_ticks},\
             \"initial_rate_mbps\":{},\"final_rate_mbps\":{},\
             \"history\":[{}]}}",
            fmt_x1000(delta_thr_us),
            reflector_ips.len(),
            fmt_x1000(min_kbps),
            fmt_x1000(base_kbps),
            fmt_x1000(max_kbps),
            fmt_x1000(initial_kbps),
            fmt_x1000(cur_kbps),
            history_json.join(",")
        );
    }
    Ok(())
}

fn cmd_detach(args: &[String]) -> Result<(), String> {
    let mut iface = String::new();
    let mut json = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--iface" => {
                i += 1;
                iface = args.get(i).cloned().ok_or("missing --iface value")?;
            }
            "--json" => json = true,
            other => return Err(format!("unknown detach flag: {other}")),
        }
        i += 1;
    }

    validate_iface_name(&iface)?;
    cleanup_pin_dir(&iface);
    let _ = spawn_wait_opts("tc", &["qdisc", "del", "dev", &iface, "clsact"], true);
    let _ = spawn_wait_opts("tc", &["qdisc", "del", "dev", &iface, "root"], true);
    let _ = apply_gso_cap(&iface, 10_000_000, Some(65536));

    if json {
        outln!("{{\"status\":\"detached\",\"iface\":\"{iface}\"}}");
    } else {
        outln!("ark-shaperd: detached from {iface}");
    }
    Ok(())
}

fn print_usage() {
    errln!(
        "ark-shaperd v{ARK_SHAPERD_VERSION} — eBPF EDT + Sparse-Boost + Swarm-Shield & Dual-Signal Hybrid Autorate\n\
         Usage:\n  \
         ark-shaperd attach      --iface <dev> --rate-mbps <N> --overhead <B> [--target-ms 5] [--max-ms 25] [--sparse-max-pkt 1600] [--gso-max N|auto] [--ecn 0|1] [--sparse-boost 0|1] [--swarm-shield 0|1] [--bpf-obj <path>] [--json]\n  \
         ark-shaperd set-config  --iface <dev> [--rate-mbps <F>] [--target-ms <F>] [--max-ms <F>] [--overhead <N>] [--sparse-max-pkt <N>] [--gso-max <N|auto>] [--ecn 0|1] [--sparse-boost 0|1] [--swarm-shield 0|1] [--json]\n  \
         ark-shaperd set-rate    --iface <dev> --rate-mbps <N> [--json]\n  \
         ark-shaperd reload-prog --iface <dev> [--bpf-obj <path>] [--json]\n  \
         ark-shaperd status      --iface <dev> [--json]\n  \
         ark-shaperd autorate    --iface <dev> --min-mbps <A> --base-mbps <B> --max-mbps <C> [--ticks <N|0>] [--interval-ms 200] [--delta-thr-ms 15.0] [--reflectors <csv|none>] [--json]\n  \
         ark-shaperd detach      --iface <dev> [--json]"
    );
}

pub fn run_cli(args: &[String]) -> Result<(), String> {
    if args.len() < 2 {
        print_usage();
        return Err(String::from("missing subcommand"));
    }

    match args[1].as_str() {
        "attach" => cmd_attach(&args[2..]),
        "set-config" => cmd_set_config(&args[2..], false),
        "set-rate" => cmd_set_config(&args[2..], true),
        "reload-prog" => cmd_reload_prog(&args[2..]),
        "status" => cmd_status(&args[2..]),
        "autorate" => cmd_autorate(&args[2..]),
        "detach" => cmd_detach(&args[2..]),
        "-V" | "--version" | "version" => {
            outln!("ark-shaperd v{ARK_SHAPERD_VERSION}");
            Ok(())
        }
        "-h" | "--help" | "help" => {
            print_usage();
            Ok(())
        }
        other => Err(format!("unknown subcommand '{other}'")),
    }
}

#[cfg(not(test))]
#[unsafe(no_mangle)]
pub extern "C" fn main(argc: c_int, argv: *const *const c_char) -> c_int {
    let mut args = Vec::new();
    if argc > 0 && !argv.is_null() {
        for idx in 0..(argc as usize) {
            let p = unsafe { *argv.add(idx) };
            if !p.is_null() {
                let s = unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned();
                args.push(s);
            }
        }
    }

    if args.len() < 2 {
        print_usage();
        return 1;
    }

    match run_cli(&args) {
        Ok(()) => 0,
        Err(e) => {
            errln!("ark-shaperd error: {e}");
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn base_input() -> HybridTickInput {
        HybridTickInput {
            cur_kbps: 500_000,
            min_kbps: 100_000,
            base_kbps: 500_000,
            max_kbps: 800_000,
            target_us: 5_000,
            delta_thr_us: 15_000,
            has_rtt: true,
            consensus_delta_us: 2_000,
            tick_soj_us: 1_500,
            hdrop_permille: 0,
            gt15_permille: 0,
            achieved_kbps: 200_000,
        }
    }

    #[test]
    fn test_hybrid_step_down_on_external_rtt_bloat_starlink_case() {
        // Starlink / 5G bottleneck drops below shaper rate: internal eBPF queue is empty (1.0 ms),
        // but external ICMP consensus delta spikes to +22 ms (> 15 ms) with real Upload traffic.
        let mut inp = base_input();
        inp.tick_soj_us = 1_000;
        inp.achieved_kbps = 150_000; // 30% of 500M (>= 12% and >= 5 Mbps)
        inp.consensus_delta_us = 22_000;

        let (act, next) = decide_hybrid_rate(&inp);
        assert_eq!(act, "step_down");
        assert_eq!(next, 440_000); // 500_000 * 88 / 100

        // Real Upload traffic >= 5 Mbps (e.g. 5.5 Mbps = 1.1% of 500M) steps down immediately on external bloat
        inp.achieved_kbps = 5_500;
        inp.consensus_delta_us = 18_000;
        let (act2, next2) = decide_hybrid_rate(&inp);
        assert_eq!(act2, "step_down");
        assert_eq!(next2, 440_000);

        // Real Upload traffic >= 12% on a low-rate 25 Mbps Starlink UL link (3.2 Mbps < 5 Mbps, >= 12%) also steps down
        inp.cur_kbps = 25_000;
        inp.min_kbps = 5_000;
        inp.base_kbps = 25_000;
        inp.achieved_kbps = 3_200; // 12.8% of 25M
        inp.consensus_delta_us = 19_000;
        let (act3, next3) = decide_hybrid_rate(&inp);
        assert_eq!(act3, "step_down");
        assert_eq!(next3, 22_000);
    }

    #[test]
    fn test_hybrid_idle_upload_ignores_pure_download_icmp_spike() {
        // Pure Download saturation spike: external ICMP delta = +48 ms, while Upload only carries
        // light TCP ACKs (< 12% of shaper rate AND < 5 Mbps). Must NOT falsely step down Upload!
        let mut inp = base_input();
        inp.cur_kbps = 500_000;
        inp.tick_soj_us = 900;
        inp.achieved_kbps = 2_400; // 2.4 Mbps (< 5 Mbps and 0.48% < 12%)
        inp.consensus_delta_us = 48_000;

        let (act, next) = decide_hybrid_rate(&inp);
        assert_eq!(act, "hold");
        assert_eq!(next, 500_000);

        // Same idle-Upload guard on a 25 Mbps asymmetric UL link (1.5 Mbps < 3.0 Mbps [12%] and < 5 Mbps)
        inp.cur_kbps = 25_000;
        inp.min_kbps = 5_000;
        inp.base_kbps = 25_000;
        inp.achieved_kbps = 1_500;
        inp.consensus_delta_us = 65_000;
        let (act_low, next_low) = decide_hybrid_rate(&inp);
        assert_eq!(act_low, "hold");
        assert_eq!(next_low, 25_000);

        // Internal eBPF sojourn bloat STILL protects Upload even at low achieved_kbps!
        inp.tick_soj_us = 8_500; // > 5000 * 1.55 (7750)
        let (act_ebpf, next_ebpf) = decide_hybrid_rate(&inp);
        assert_eq!(act_ebpf, "step_down");
        assert_eq!(next_ebpf, 22_000);
    }

    #[test]
    fn test_hybrid_step_down_on_internal_ebpf_signals_and_floor_clamp() {
        let mut inp = base_input();
        inp.has_rtt = false; // ebpf_only offline fallback
        inp.tick_soj_us = 8_000; // > 5000 * 1.55 (7750)
        let (act, next) = decide_hybrid_rate(&inp);
        assert_eq!(act, "step_down");
        assert_eq!(next, 440_000);

        // Clamp at min_kbps
        inp.cur_kbps = 105_000;
        let (act_min, next_min) = decide_hybrid_rate(&inp);
        assert_eq!(act_min, "step_down");
        assert_eq!(next_min, 100_000);
    }

    #[test]
    fn test_hybrid_probe_up_requires_both_sensors_clean_and_70pct_load() {
        let mut inp = base_input();
        inp.achieved_kbps = 400_000; // 80% of 500M (>= 70%)
        inp.tick_soj_us = 4_000; // <= 6.5 ms (1.3 * 5ms)
        inp.consensus_delta_us = 6_000; // <= 9.0 ms (60% of 15ms)

        let (act, next) = decide_hybrid_rate(&inp);
        assert_eq!(act, "probe_up");
        assert_eq!(next, 527_500); // 500_000 * 105 / 100 + 2500

        // Blocked if external RTT is elevated (> 60% of delta_thr_us, e.g. 11 ms)
        inp.consensus_delta_us = 11_000;
        let (act_blk, next_blk) = decide_hybrid_rate(&inp);
        assert_eq!(act_blk, "hold");
        assert_eq!(next_blk, 500_000);

        // Works in ebpf_only mode (!has_rtt) and clamps at max_kbps
        inp.has_rtt = false;
        inp.cur_kbps = 790_000;
        inp.achieved_kbps = 600_000;
        let (act_max, next_max) = decide_hybrid_rate(&inp);
        assert_eq!(act_max, "probe_up");
        assert_eq!(next_max, 800_000);
    }

    #[test]
    fn test_hybrid_decay_base_when_idle_and_rtt_clean() {
        let mut inp = base_input();
        inp.cur_kbps = 700_000;
        inp.base_kbps = 500_000;
        inp.achieved_kbps = 50_000; // < 15% of 700M (105M)
        inp.consensus_delta_us = 3_000; // clean

        let (act, next) = decide_hybrid_rate(&inp);
        assert_eq!(act, "decay_base");
        assert_eq!(next, 660_000); // 700_000 - (200_000 / 5)

        // Upward relaxation from below base_kbps back toward base_kbps
        inp.cur_kbps = 300_000;
        inp.achieved_kbps = 10_000;
        let (act_up, next_up) = decide_hybrid_rate(&inp);
        assert_eq!(act_up, "decay_base");
        assert_eq!(next_up, 340_000); // 300_000 + (200_000 / 5)

        // Blocked if external RTT is bloated (> 60% of threshold)
        inp.consensus_delta_us = 12_000;
        let (act_hold, _) = decide_hybrid_rate(&inp);
        assert_eq!(act_hold, "hold");
    }

    #[test]
    fn test_cli_version_subcommand() {
        assert!(run_cli(&[String::from("ark-shaperd"), String::from("--version")]).is_ok());
    }
}
