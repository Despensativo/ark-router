// SPDX-License-Identifier: GPL-2.0-only
//! Direct Linux `bpf(2)`, `ioctl(SIOCGIFADDR)`, and POSIX musl wrappers (`#![no_std]` + `alloc`).

use crate::abi::{ArkConeStats, ARK_CONE_L2_ETHER, ARK_CONE_L2_PPP};
use alloc::format;
use alloc::string::String;
use alloc::vec;
use alloc::vec::Vec;
use core::ffi::{c_char, c_int, c_long, c_uint, c_ulong, c_void};
use core::mem::size_of;
use core::ptr;

#[cfg(target_arch = "aarch64")]
const SYS_BPF: c_long = 280;
#[cfg(target_arch = "x86_64")]
const SYS_BPF: c_long = 321;

pub const BPF_MAP_CREATE: c_int = 0;
pub const BPF_MAP_LOOKUP_ELEM: c_int = 1;
pub const BPF_MAP_UPDATE_ELEM: c_int = 2;
pub const BPF_MAP_DELETE_ELEM: c_int = 3;
pub const BPF_PROG_LOAD: c_int = 5;
pub const BPF_OBJ_PIN: c_int = 6;
pub const BPF_OBJ_GET: c_int = 7;
pub const BPF_LINK_CREATE: c_int = 28;

pub const BPF_PROG_TYPE_SCHED_CLS: u32 = 3;
pub const BPF_TCX_INGRESS: u32 = 46;
pub const BPF_TCX_EGRESS: u32 = 47;
pub const BPF_F_APPEND: u32 = 8;

const BPF_ATTR_SIZE: usize = 152;
const O_RDONLY: c_int = 0;
const F_GETFD: c_int = 1;
const F_SETFD: c_int = 2;
const FD_CLOEXEC: c_int = 1;

const AF_INET: c_int = 2;
const SOCK_DGRAM: c_int = 2;
const SIOCGIFADDR: c_ulong = 0x8915;

#[repr(C)]
pub struct Timespec {
    pub tv_sec: i64,
    pub tv_nsec: i64,
}

#[repr(C)]
struct IfReqAddr {
    ifr_name: [u8; 16],
    sa_family: u16,
    sa_port: u16,
    sa_addr: [u8; 4],
    sa_zero: [u8; 16],
}

#[link(name = "c")]
unsafe extern "C" {
    fn syscall(num: c_long, ...) -> c_long;
    fn __errno_location() -> *mut c_int;
    fn strerror(errnum: c_int) -> *const c_char;
    fn strlen(s: *const c_char) -> usize;
    fn open(path: *const c_char, oflag: c_int, ...) -> c_int;
    fn read(fd: c_int, buf: *mut c_void, count: usize) -> isize;
    pub fn write(fd: c_int, buf: *const c_void, count: usize) -> isize;
    fn close(fd: c_int) -> c_int;
    fn unlink(path: *const c_char) -> c_int;
    fn mkdir(path: *const c_char, mode: c_uint) -> c_int;
    fn rmdir(path: *const c_char) -> c_int;
    fn access(path: *const c_char, mode: c_int) -> c_int;
    fn if_nametoindex(ifname: *const c_char) -> c_uint;
    fn mount(
        source: *const c_char,
        target: *const c_char,
        filesystemtype: *const c_char,
        mountflags: c_ulong,
        data: *const c_void,
    ) -> c_int;
    fn clock_gettime(clk_id: c_int, tp: *mut Timespec) -> c_int;
    fn nanosleep(req: *const Timespec, rem: *mut Timespec) -> c_int;
    fn socket(domain: c_int, ty: c_int, protocol: c_int) -> c_int;
    fn ioctl(fd: c_int, request: c_ulong, ...) -> c_int;
    fn fcntl(fd: c_int, cmd: c_int, ...) -> c_int;
    pub fn _exit(status: c_int) -> !;
}

#[must_use]
pub struct Fd(c_int);

impl Fd {
    pub fn adopt(raw: c_int) -> Self {
        if raw >= 0 {
            unsafe {
                let flags = fcntl(raw, F_GETFD, 0);
                if flags >= 0 && (flags & FD_CLOEXEC) == 0 {
                    let _ = fcntl(raw, F_SETFD, flags | FD_CLOEXEC);
                }
            }
        }
        Self(raw)
    }

    pub fn raw(&self) -> c_int {
        self.0
    }
}

impl Drop for Fd {
    fn drop(&mut self) {
        if self.0 >= 0 {
            unsafe {
                close(self.0);
            }
            self.0 = -1;
        }
    }
}

pub fn last_errno() -> c_int {
    unsafe { *__errno_location() }
}

pub fn errno_str(err: c_int) -> String {
    unsafe {
        let p = strerror(err);
        if p.is_null() {
            return format!("errno {err}");
        }
        let len = strlen(p);
        let slice = core::slice::from_raw_parts(p as *const u8, len);
        String::from_utf8_lossy(slice).into_owned()
    }
}

fn cstr_buf(s: &str) -> Result<Vec<u8>, String> {
    if s.as_bytes().contains(&0) {
        return Err("unexpected NUL byte in string".into());
    }
    let mut v = Vec::with_capacity(s.len() + 1);
    v.extend_from_slice(s.as_bytes());
    v.push(0);
    Ok(v)
}

pub fn write_fd(fd: c_int, data: &[u8]) {
    let mut off = 0;
    while off < data.len() {
        let n = unsafe { write(fd, data[off..].as_ptr() as *const c_void, data.len() - off) };
        if n <= 0 {
            break;
        }
        off += n as usize;
    }
}

pub fn read_file_string(path: &str) -> Result<String, String> {
    let cp = cstr_buf(path)?;
    let fd = unsafe { open(cp.as_ptr() as *const c_char, O_RDONLY) };
    if fd < 0 {
        return Err(format!("open('{path}'): {}", errno_str(last_errno())));
    }
    let guard = Fd::adopt(fd);
    let mut out = Vec::new();
    let mut chunk = [0u8; 4096];
    loop {
        let n = unsafe { read(guard.raw(), chunk.as_mut_ptr() as *mut c_void, chunk.len()) };
        if n < 0 {
            return Err(format!("read('{path}'): {}", errno_str(last_errno())));
        }
        if n == 0 {
            break;
        }
        out.extend_from_slice(&chunk[..n as usize]);
    }
    Ok(String::from_utf8_lossy(&out).into_owned())
}

pub fn remove_file_quiet(path: &str) {
    if let Ok(cp) = cstr_buf(path) {
        unsafe {
            unlink(cp.as_ptr() as *const c_char);
        }
    }
}

pub fn remove_dir_quiet(path: &str) {
    if let Ok(cp) = cstr_buf(path) {
        unsafe {
            rmdir(cp.as_ptr() as *const c_char);
        }
    }
}

pub fn mkdir_p(path: &str) -> Result<(), String> {
    let mut cur = String::new();
    for seg in path.split('/') {
        if seg.is_empty() {
            cur.push('/');
            continue;
        }
        if !cur.ends_with('/') {
            cur.push('/');
        }
        cur.push_str(seg);
        let cp = cstr_buf(&cur)?;
        let rc = unsafe { mkdir(cp.as_ptr() as *const c_char, 0o755) };
        if rc < 0 {
            let e = last_errno();
            if e != 17 {
                // EEXIST
                return Err(format!("mkdir('{cur}'): {}", errno_str(e)));
            }
        }
    }
    Ok(())
}

pub fn path_exists(path: &str) -> bool {
    if let Ok(cp) = cstr_buf(path) {
        return unsafe { access(cp.as_ptr() as *const c_char, 0) } == 0;
    }
    false
}

pub fn ensure_bpffs_mounted() -> Result<(), String> {
    mkdir_p("/sys/fs/bpf")?;
    if path_exists("/sys/fs/bpf/ark_cone") || path_exists("/sys/fs/bpf/ark_shaper") {
        return Ok(());
    }
    let src = cstr_buf("bpf")?;
    let tgt = cstr_buf("/sys/fs/bpf")?;
    let fst = cstr_buf("bpf")?;
    let rc = unsafe {
        mount(
            src.as_ptr() as *const c_char,
            tgt.as_ptr() as *const c_char,
            fst.as_ptr() as *const c_char,
            0,
            ptr::null(),
        )
    };
    if rc < 0 {
        let e = last_errno();
        // EBUSY(16) means already mounted
        if e != 16 {
            return Err(format!("mount bpffs: {}", errno_str(e)));
        }
    }
    Ok(())
}

pub fn validate_iface_name(iface: &str) -> Result<(), String> {
    if iface.is_empty() || iface.len() > 15 {
        return Err(format!("invalid interface name '{iface}'"));
    }
    if !iface
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_' || b == b'.')
    {
        return Err(format!("illegal char in interface name '{iface}'"));
    }
    Ok(())
}

pub fn get_ifindex(iface: &str) -> Result<u32, String> {
    validate_iface_name(iface)?;
    let cp = cstr_buf(iface)?;
    let idx = unsafe { if_nametoindex(cp.as_ptr() as *const c_char) };
    if idx == 0 {
        return Err(format!("interface '{iface}' not found"));
    }
    Ok(idx)
}

pub fn get_iface_ipv4_be(iface: &str) -> Option<u32> {
    validate_iface_name(iface).ok()?;
    let sock = unsafe { socket(AF_INET, SOCK_DGRAM, 0) };
    if sock < 0 {
        return None;
    }
    let guard = Fd::adopt(sock);
    let mut ifr = IfReqAddr {
        ifr_name: [0; 16],
        sa_family: 0,
        sa_port: 0,
        sa_addr: [0; 4],
        sa_zero: [0; 16],
    };
    let bytes = iface.as_bytes();
    ifr.ifr_name[..bytes.len()].copy_from_slice(bytes);
    let rc = unsafe { ioctl(guard.raw(), SIOCGIFADDR, &mut ifr as *mut IfReqAddr) };
    if rc < 0 {
        return None;
    }
    let ip_h = u32::from_be_bytes(ifr.sa_addr);
    if ip_h == 0 {
        None
    } else {
        Some(ip_h.to_be())
    }
}

pub fn detect_l2_mode(iface: &str) -> u32 {
    let path = format!("/sys/class/net/{iface}/type");
    if let Ok(s) = read_file_string(&path) {
        if let Ok(t) = s.trim().parse::<u32>() {
            // ARPHRD_ETHER = 1, ARPHRD_PPP = 512
            if t == 512 {
                return ARK_CONE_L2_PPP;
            }
            if t == 1 {
                return ARK_CONE_L2_ETHER;
            }
        }
    }
    ARK_CONE_L2_ETHER
}

pub fn monotonic_now_ns() -> u64 {
    let mut ts = Timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };
    unsafe {
        clock_gettime(1, &mut ts); // CLOCK_MONOTONIC
    }
    (ts.tv_sec.max(0) as u64)
        .saturating_mul(1_000_000_000)
        .saturating_add(ts.tv_nsec.max(0) as u64)
}

pub fn realtime_now_sec() -> u64 {
    let mut ts = Timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };
    unsafe {
        clock_gettime(0, &mut ts); // CLOCK_REALTIME
    }
    ts.tv_sec.max(0) as u64
}

pub fn sleep_ms(ms: u64) {
    let req = Timespec {
        tv_sec: (ms / 1000) as i64,
        tv_nsec: ((ms % 1000) * 1_000_000) as i64,
    };
    unsafe {
        nanosleep(&req, ptr::null_mut());
    }
}

#[repr(C, align(8))]
struct BpfAttrBuf {
    data: [u8; BPF_ATTR_SIZE],
}

impl BpfAttrBuf {
    fn new() -> Self {
        Self {
            data: [0u8; BPF_ATTR_SIZE],
        }
    }

    fn put_u32(&mut self, off: usize, v: u32) {
        self.data[off..off + 4].copy_from_slice(&v.to_le_bytes());
    }

    fn put_u64(&mut self, off: usize, v: u64) {
        self.data[off..off + 8].copy_from_slice(&v.to_le_bytes());
    }

    fn put_obj_name(&mut self, off: usize, name: &str) {
        let bytes = name.as_bytes();
        let len = bytes.len().min(15);
        self.data[off..off + len].copy_from_slice(&bytes[..len]);
    }
}

fn sys_bpf(cmd: c_int, attr: &mut BpfAttrBuf, size: usize) -> Result<c_long, c_int> {
    let rc = unsafe { syscall(SYS_BPF, cmd, attr.data.as_mut_ptr(), size) };
    if rc < 0 {
        Err(last_errno())
    } else {
        Ok(rc)
    }
}

pub fn bpf_map_create(
    map_type: u32,
    key_size: u32,
    value_size: u32,
    max_entries: u32,
    map_flags: u32,
    name: &str,
) -> Result<Fd, String> {
    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, map_type);
    attr.put_u32(4, key_size);
    attr.put_u32(8, value_size);
    attr.put_u32(12, max_entries);
    attr.put_u32(16, map_flags);
    attr.put_obj_name(28, name);

    let fd = sys_bpf(BPF_MAP_CREATE, &mut attr, 64)
        .map_err(|e| format!("BPF_MAP_CREATE({name}, type={map_type}): {}", errno_str(e)))?;
    Ok(Fd::adopt(fd as c_int))
}

pub fn bpf_map_update_elem<K, V>(map_fd: &Fd, key: &K, val: &V, flags: u64) -> Result<(), String> {
    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, map_fd.raw() as u32);
    attr.put_u64(8, key as *const K as usize as u64);
    attr.put_u64(16, val as *const V as usize as u64);
    attr.put_u64(24, flags);

    sys_bpf(BPF_MAP_UPDATE_ELEM, &mut attr, 32)
        .map(|_| ())
        .map_err(|e| format!("BPF_MAP_UPDATE_ELEM: {}", errno_str(e)))
}

pub fn bpf_map_delete_elem<K>(map_fd: &Fd, key: &K) -> Result<(), String> {
    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, map_fd.raw() as u32);
    attr.put_u64(8, key as *const K as usize as u64);

    sys_bpf(BPF_MAP_DELETE_ELEM, &mut attr, 24)
        .map(|_| ())
        .map_err(|e| format!("BPF_MAP_DELETE_ELEM: {}", errno_str(e)))
}

pub fn bpf_map_lookup_elem<K, V: Default>(map_fd: &Fd, key: &K) -> Result<V, String> {
    let mut out = V::default();
    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, map_fd.raw() as u32);
    attr.put_u64(8, key as *const K as usize as u64);
    attr.put_u64(16, &mut out as *mut V as usize as u64);

    sys_bpf(BPF_MAP_LOOKUP_ELEM, &mut attr, 32)
        .map(|_| out)
        .map_err(|e| format!("BPF_MAP_LOOKUP_ELEM: {}", errno_str(e)))
}

pub fn count_possible_cpus() -> usize {
    if let Ok(s) = read_file_string("/sys/devices/system/cpu/possible") {
        let t = s.trim();
        if let Some((a_s, b_s)) = t.split_once('-') {
            if let (Ok(a), Ok(b)) = (a_s.parse::<usize>(), b_s.parse::<usize>()) {
                return (b.saturating_sub(a) + 1).clamp(1, 64);
            }
        }
    }
    4
}

pub fn bpf_map_lookup_percpu_stats(map_fd: &Fd) -> Result<ArkConeStats, String> {
    let ncpus = count_possible_cpus();
    let slot_stride = (size_of::<ArkConeStats>() + 7) & !7;
    let mut raw = vec![0u8; ncpus * slot_stride];
    let key: u32 = 0;

    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, map_fd.raw() as u32);
    attr.put_u64(8, &key as *const u32 as usize as u64);
    attr.put_u64(16, raw.as_mut_ptr() as usize as u64);

    sys_bpf(BPF_MAP_LOOKUP_ELEM, &mut attr, 32)
        .map_err(|e| format!("BPF_MAP_LOOKUP_ELEM(percpu): {}", errno_str(e)))?;

    let mut total = ArkConeStats::default();
    for cpu in 0..ncpus {
        let off = cpu * slot_stride;
        let slot: ArkConeStats =
            unsafe { ptr::read_unaligned(raw[off..].as_ptr() as *const ArkConeStats) };
        total.accumulate(&slot);
    }
    Ok(total)
}

pub fn bpf_prog_load_sched_cls(
    insns: &[u8],
    license: &str,
    prog_name: &str,
    expected_attach_type: u32,
) -> Result<(Fd, String), String> {
    if insns.is_empty() || insns.len() % 8 != 0 {
        return Err("invalid BPF bytecode length".into());
    }
    let insn_cnt = (insns.len() / 8) as u32;
    let c_lic = cstr_buf(license)?;

    let mut stats_buf = [0u8; 4096];
    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, BPF_PROG_TYPE_SCHED_CLS);
    attr.put_u32(4, insn_cnt);
    attr.put_u64(8, insns.as_ptr() as usize as u64);
    attr.put_u64(16, c_lic.as_ptr() as usize as u64);
    attr.put_u32(24, 4); // BPF_LOG_STATS
    attr.put_u32(28, stats_buf.len() as u32);
    attr.put_u64(32, stats_buf.as_mut_ptr() as usize as u64);
    attr.put_obj_name(48, prog_name);
    attr.put_u32(68, expected_attach_type);

    if let Ok(fd) = sys_bpf(BPF_PROG_LOAD, &mut attr, 72) {
        let end = stats_buf
            .iter()
            .position(|&b| b == 0)
            .unwrap_or(stats_buf.len());
        return Ok((
            Fd::adopt(fd as c_int),
            String::from_utf8_lossy(&stats_buf[..end]).into_owned(),
        ));
    }

    let mut attr0 = BpfAttrBuf::new();
    attr0.put_u32(0, BPF_PROG_TYPE_SCHED_CLS);
    attr0.put_u32(4, insn_cnt);
    attr0.put_u64(8, insns.as_ptr() as usize as u64);
    attr0.put_u64(16, c_lic.as_ptr() as usize as u64);
    attr0.put_obj_name(48, prog_name);
    attr0.put_u32(68, expected_attach_type);

    if let Ok(fd) = sys_bpf(BPF_PROG_LOAD, &mut attr0, 72) {
        return Ok((Fd::adopt(fd as c_int), String::new()));
    }

    let mut err_buf = vec![0u8; 262_144];
    let mut attr_err = BpfAttrBuf::new();
    attr_err.put_u32(0, BPF_PROG_TYPE_SCHED_CLS);
    attr_err.put_u32(4, insn_cnt);
    attr_err.put_u64(8, insns.as_ptr() as usize as u64);
    attr_err.put_u64(16, c_lic.as_ptr() as usize as u64);
    attr_err.put_u32(24, 1);
    attr_err.put_u32(28, err_buf.len() as u32);
    attr_err.put_u64(32, err_buf.as_mut_ptr() as usize as u64);
    attr_err.put_obj_name(48, prog_name);
    attr_err.put_u32(68, expected_attach_type);

    match sys_bpf(BPF_PROG_LOAD, &mut attr_err, 72) {
        Ok(fd) => {
            let end = err_buf
                .iter()
                .position(|&b| b == 0)
                .unwrap_or(err_buf.len());
            Ok((
                Fd::adopt(fd as c_int),
                String::from_utf8_lossy(&err_buf[..end]).into_owned(),
            ))
        }
        Err(e) => {
            let end = err_buf
                .iter()
                .position(|&b| b == 0)
                .unwrap_or(err_buf.len());
            Err(format!(
                "BPF_PROG_LOAD({prog_name}) failed ({}):\n{}",
                errno_str(e),
                String::from_utf8_lossy(&err_buf[..end])
            ))
        }
    }
}

pub fn bpf_obj_pin(fd: &Fd, pin_path: &str) -> Result<(), String> {
    remove_file_quiet(pin_path);
    let cp = cstr_buf(pin_path)?;
    let mut attr = BpfAttrBuf::new();
    attr.put_u64(0, cp.as_ptr() as usize as u64);
    attr.put_u32(8, fd.raw() as u32);

    sys_bpf(BPF_OBJ_PIN, &mut attr, 16)
        .map(|_| ())
        .map_err(|e| format!("BPF_OBJ_PIN({pin_path}): {}", errno_str(e)))
}

pub fn bpf_obj_get(pin_path: &str) -> Result<Fd, String> {
    let cp = cstr_buf(pin_path)?;
    let mut attr = BpfAttrBuf::new();
    attr.put_u64(0, cp.as_ptr() as usize as u64);

    let fd = sys_bpf(BPF_OBJ_GET, &mut attr, 16)
        .map_err(|e| format!("BPF_OBJ_GET({pin_path}): {}", errno_str(e)))?;
    Ok(Fd::adopt(fd as c_int))
}

/// Attach `prog_fd` to `TCX_INGRESS` or `TCX_EGRESS`. Uses `BPF_F_APPEND` on egress
/// so `ark_cone_egress` always executes after `ark_shaper_tc`.
pub fn bpf_link_create_tcx(prog_fd: &Fd, ifindex: u32, attach_type: u32, append: bool) -> Result<Fd, String> {
    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, prog_fd.raw() as u32);
    attr.put_u32(4, ifindex);
    attr.put_u32(8, attach_type);
    if append {
        attr.put_u32(16, BPF_F_APPEND);
    }

    match sys_bpf(BPF_LINK_CREATE, &mut attr, 32) {
        Ok(fd) => Ok(Fd::adopt(fd as c_int)),
        Err(_) if append => {
            let mut attr0 = BpfAttrBuf::new();
            attr0.put_u32(0, prog_fd.raw() as u32);
            attr0.put_u32(4, ifindex);
            attr0.put_u32(8, attach_type);
            let fd = sys_bpf(BPF_LINK_CREATE, &mut attr0, 32)
                .map_err(|e| format!("BPF_LINK_CREATE(TCX {attach_type}): {}", errno_str(e)))?;
            Ok(Fd::adopt(fd as c_int))
        }
        Err(e) => Err(format!("BPF_LINK_CREATE(TCX {attach_type}): {}", errno_str(e))),
    }
}
