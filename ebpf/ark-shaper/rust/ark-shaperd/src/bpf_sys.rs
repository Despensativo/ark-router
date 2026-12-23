// SPDX-License-Identifier: GPL-2.0-only
//! Direct Linux `bpf(2)` & POSIX musl libc wrappers (`#![no_std]` + `alloc`, zero `libstd` bloat).

use crate::abi::{ArkTelemetry, ARK_L2_AUTO, ARK_L2_ETHER, ARK_L2_NONE_PPP};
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
pub const BPF_PROG_LOAD: c_int = 5;
pub const BPF_OBJ_PIN: c_int = 6;
pub const BPF_OBJ_GET: c_int = 7;
pub const BPF_LINK_CREATE: c_int = 28;
pub const BPF_LINK_UPDATE: c_int = 29;

pub const BPF_MAP_TYPE_LRU_HASH: u32 = 9;
pub const BPF_PROG_TYPE_SCHED_CLS: u32 = 3;
pub const BPF_TCX_EGRESS: u32 = 47;

const BPF_ATTR_SIZE: usize = 152;
const O_RDONLY: c_int = 0;
const O_WRONLY: c_int = 1;
const O_TRUNC: c_int = 0x200;
const O_NONBLOCK: c_int = 0o4000;
const F_GETFL: c_int = 3;
const F_SETFL: c_int = 4;

const AF_INET: c_int = 2;
const SOCK_DGRAM: c_int = 2;
const SOCK_RAW: c_int = 3;
const IPPROTO_ICMP: c_int = 1;
const SOL_SOCKET: c_int = 1;
const SO_BINDTODEVICE: c_int = 25;
const POLLIN: i16 = 0x0001;
const POLLERR_HUP_NVAL: i16 = 0x0008 | 0x0010 | 0x0020;

const ICMP_ECHO_REQUEST: u8 = 8;
const ICMP_ECHO_REPLY: u8 = 0;
const ARK_ICMP_MAGIC: u32 = 0x4152_4B37; // "ARK7"
const ARK_ICMP_PACKET_LEN: usize = 24; // 8B ICMP header + 16B timestamped payload
pub const ICMP_ACTIVE_WINDOW_NS: u64 = 2_500_000_000; // 2.5s active consensus window

pub const DEFAULT_REFLECTORS_CSV: &str = "1.1.1.1,8.8.8.8,9.9.9.9,208.67.222.222";

#[repr(C)]
pub struct Timespec {
    pub tv_sec: i64,
    pub tv_nsec: i64,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct SockAddrIn {
    pub sin_family: u16,
    pub sin_port: u16,
    pub sin_addr: u32,
    pub sin_zero: [u8; 8],
}

#[repr(C)]
pub struct PollFd {
    pub fd: c_int,
    pub events: i16,
    pub revents: i16,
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
    fn fork() -> c_int;
    fn dup2(oldfd: c_int, newfd: c_int) -> c_int;
    fn execvp(file: *const c_char, argv: *const *const c_char) -> c_int;
    fn waitpid(pid: c_int, status: *mut c_int, options: c_int) -> c_int;
    fn socket(domain: c_int, ty: c_int, protocol: c_int) -> c_int;
    fn send(sockfd: c_int, buf: *const c_void, len: usize, flags: c_int) -> isize;
    fn recv(sockfd: c_int, buf: *mut c_void, len: usize, flags: c_int) -> isize;
    fn sendto(
        sockfd: c_int,
        buf: *const c_void,
        len: usize,
        flags: c_int,
        dest_addr: *const SockAddrIn,
        addrlen: u32,
    ) -> isize;
    fn recvfrom(
        sockfd: c_int,
        buf: *mut c_void,
        len: usize,
        flags: c_int,
        src_addr: *mut SockAddrIn,
        addrlen: *mut u32,
    ) -> isize;
    fn setsockopt(
        sockfd: c_int,
        level: c_int,
        optname: c_int,
        optval: *const c_void,
        optlen: u32,
    ) -> c_int;
    fn fcntl(fd: c_int, cmd: c_int, ...) -> c_int;
    fn poll(fds: *mut PollFd, nfds: c_ulong, timeout: c_int) -> c_int;
    fn getpid() -> c_int;
    pub fn _exit(status: c_int) -> !;
}

/// RAII file descriptor wrapper replacing `std::os::unix::io::OwnedFd`.
// Strict RAII file-descriptor owner (`#[must_use]`, private inner handle, auto `FD_CLOEXEC` + `close` on `Drop`).
const F_GETFD: c_int = 1;
const F_SETFD: c_int = 2;
const FD_CLOEXEC: c_int = 1;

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

pub fn read_file_bytes(path: &str) -> Result<Vec<u8>, String> {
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
    Ok(out)
}

pub fn read_file_string(path: &str) -> Result<String, String> {
    let b = read_file_bytes(path)?;
    Ok(String::from_utf8_lossy(&b).into_owned())
}

#[allow(dead_code)]
pub fn write_file_str(path: &str, content: &str) -> Result<(), String> {
    let cp = cstr_buf(path)?;
    let fd = unsafe { open(cp.as_ptr() as *const c_char, O_WRONLY | O_TRUNC) };
    if fd < 0 {
        return Err(format!("open('{path}'): {}", errno_str(last_errno())));
    }
    let guard = Fd::adopt(fd);
    let bytes = content.as_bytes();
    let n = unsafe { write(guard.raw(), bytes.as_ptr() as *const c_void, bytes.len()) };
    if n < 0 {
        return Err(format!("write('{path}'): {}", errno_str(last_errno())));
    }
    Ok(())
}

pub fn path_exists(path: &str) -> bool {
    if let Ok(cp) = cstr_buf(path) {
        unsafe { access(cp.as_ptr() as *const c_char, 0) == 0 }
    } else {
        false
    }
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
            continue;
        }
        cur.push('/');
        cur.push_str(seg);
        if !path_exists(&cur) {
            let cp = cstr_buf(&cur)?;
            let rc = unsafe { mkdir(cp.as_ptr() as *const c_char, 0o755) };
            if rc != 0 {
                let err = last_errno();
                if err != 17 {
                    return Err(format!("mkdir('{cur}'): {}", errno_str(err)));
                }
            }
        }
    }
    Ok(())
}

pub fn sleep_ms(ms: u64) {
    let ts = Timespec {
        tv_sec: (ms / 1000) as i64,
        tv_nsec: ((ms % 1000) * 1_000_000) as i64,
    };
    unsafe {
        nanosleep(&ts, ptr::null_mut());
    }
}

pub fn spawn_wait_opts(prog: &str, args: &[&str], quiet: bool) -> Result<(), String> {
    let c_prog = cstr_buf(prog)?;
    let mut c_args = Vec::with_capacity(args.len() + 1);
    c_args.push(c_prog.clone());
    for a in args {
        c_args.push(cstr_buf(a)?);
    }
    let mut ptrs: Vec<*const c_char> = c_args.iter().map(|s| s.as_ptr() as *const c_char).collect();
    ptrs.push(ptr::null());

    let pid = unsafe { fork() };
    if pid < 0 {
        return Err(format!("fork: {}", errno_str(last_errno())));
    }
    if pid == 0 {
        unsafe {
            if quiet {
                let null_fd = open(b"/dev/null\0".as_ptr() as *const c_char, O_WRONLY);
                if null_fd >= 0 {
                    let _ = dup2(null_fd, 1);
                    let _ = dup2(null_fd, 2);
                    if null_fd > 2 {
                        let _ = close(null_fd);
                    }
                }
            }
            execvp(c_prog.as_ptr() as *const c_char, ptrs.as_ptr());
            _exit(127);
        }
    }
    let mut status: c_int = 0;
    let w = unsafe { waitpid(pid, &mut status, 0) };
    if w < 0 {
        return Err(format!("waitpid: {}", errno_str(last_errno())));
    }
    let exit_code = (status >> 8) & 0xff;
    let sig = status & 0x7f;
    if sig == 0 && exit_code == 0 {
        Ok(())
    } else {
        Err(format!("{prog} exited status={exit_code} sig={sig}"))
    }
}

pub fn spawn_wait(prog: &str, args: &[&str]) -> Result<(), String> {
    spawn_wait_opts(prog, args, false)
}

#[repr(C, align(8))]
struct BpfAttrBuf {
    bytes: [u8; BPF_ATTR_SIZE],
}

impl BpfAttrBuf {
    fn new() -> Self {
        Self {
            bytes: [0u8; BPF_ATTR_SIZE],
        }
    }

    fn put_u32(&mut self, offset: usize, val: u32) {
        self.bytes[offset..offset + 4].copy_from_slice(&val.to_le_bytes());
    }

    fn put_u64(&mut self, offset: usize, val: u64) {
        self.bytes[offset..offset + 8].copy_from_slice(&val.to_le_bytes());
    }

    fn put_obj_name(&mut self, offset: usize, name: &str) {
        let mut buf = [0u8; 16];
        let mut n = 0usize;
        for b in name.bytes() {
            if (b.is_ascii_alphanumeric() || b == b'_' || b == b'.') && n < 15 {
                buf[n] = b;
                n += 1;
            }
        }
        self.bytes[offset..offset + 16].copy_from_slice(&buf);
    }
}

fn sys_bpf(cmd: c_int, attr: &mut BpfAttrBuf, size: usize) -> Result<c_long, c_int> {
    let rc = unsafe { syscall(SYS_BPF, cmd, attr.bytes.as_mut_ptr(), size as c_uint) };
    if rc < 0 {
        Err(last_errno())
    } else {
        Ok(rc)
    }
}

pub fn monotonic_now_ns() -> u64 {
    const CLOCK_MONOTONIC: c_int = 1;
    let mut ts = Timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };
    let rc = unsafe { clock_gettime(CLOCK_MONOTONIC, &mut ts) };
    if rc == 0 && ts.tv_sec >= 0 {
        (ts.tv_sec as u64)
            .saturating_mul(1_000_000_000)
            .saturating_add(ts.tv_nsec.max(0) as u64)
    } else {
        0
    }
}

pub fn validate_iface_name(iface: &str) -> Result<(), String> {
    if iface.is_empty() || iface.len() > 15 {
        return Err(format!("invalid interface name length: '{iface}'"));
    }
    if !iface
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_' || b == b'.')
    {
        return Err(format!("invalid characters in interface name: '{iface}'"));
    }
    Ok(())
}

pub fn get_ifindex(iface: &str) -> Result<u32, String> {
    validate_iface_name(iface)?;
    let cp = cstr_buf(iface)?;
    let idx = unsafe { if_nametoindex(cp.as_ptr() as *const c_char) };
    if idx == 0 {
        Err(format!(
            "interface '{iface}' not found: {}",
            errno_str(last_errno())
        ))
    } else {
        Ok(idx)
    }
}

pub fn detect_l2_mode(iface: &str) -> u32 {
    let path = format!("/sys/class/net/{iface}/type");
    if let Ok(raw) = read_file_string(&path) {
        if let Ok(arp_type) = raw.trim().parse::<u32>() {
            return match arp_type {
                1 => ARK_L2_ETHER,
                512 | 65534 | 768 | 769 | 772 => ARK_L2_NONE_PPP,
                _ => ARK_L2_AUTO,
            };
        }
    }
    ARK_L2_AUTO
}

pub fn count_tx_queues(iface: &str) -> usize {
    let mut n = 0usize;
    for q in 0..64 {
        let p = format!("/sys/class/net/{iface}/queues/tx-{q}");
        if path_exists(&p) {
            n += 1;
        } else {
            break;
        }
    }
    n.max(1)
}

pub fn num_possible_cpus() -> usize {
    if let Ok(raw) = read_file_string("/sys/devices/system/cpu/possible") {
        let mut total = 0usize;
        for part in raw.trim().split(',') {
            let part = part.trim();
            if let Some((a, b)) = part.split_once('-') {
                if let (Ok(start), Ok(end)) = (a.parse::<usize>(), b.parse::<usize>()) {
                    if end >= start {
                        total += end - start + 1;
                    }
                }
            } else if part.parse::<usize>().is_ok() {
                total += 1;
            }
        }
        if total > 0 {
            return total;
        }
    }
    4
}

pub fn ensure_bpffs_mounted() -> Result<(), String> {
    mkdir_p("/sys/fs/bpf")?;
    if let Ok(mounts) = read_file_string("/proc/mounts") {
        if mounts
            .lines()
            .any(|line| line.split_whitespace().nth(1) == Some("/sys/fs/bpf") && line.contains(" bpf "))
        {
            return Ok(());
        }
    }
    let src = b"bpffs\0";
    let dst = b"/sys/fs/bpf\0";
    let fstype = b"bpf\0";
    let rc = unsafe {
        mount(
            src.as_ptr() as *const c_char,
            dst.as_ptr() as *const c_char,
            fstype.as_ptr() as *const c_char,
            0,
            ptr::null(),
        )
    };
    if rc != 0 {
        let err = last_errno();
        if err != 16 {
            return Err(format!("mount bpffs failed: {}", errno_str(err)));
        }
    }
    Ok(())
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

pub fn bpf_map_update_elem<K: Copy, V: Copy>(
    map_fd: &Fd,
    key: &K,
    val: &V,
    flags: u64,
) -> Result<(), String> {
    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, map_fd.raw() as u32);
    attr.put_u64(8, (key as *const K) as usize as u64);
    attr.put_u64(16, (val as *const V) as usize as u64);
    attr.put_u64(24, flags);

    sys_bpf(BPF_MAP_UPDATE_ELEM, &mut attr, 32)
        .map(|_| ())
        .map_err(|e| format!("BPF_MAP_UPDATE_ELEM: {}", errno_str(e)))
}

pub fn bpf_map_lookup_elem<K: Copy, V: Copy + Default>(map_fd: &Fd, key: &K) -> Result<V, String> {
    let mut val = V::default();
    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, map_fd.raw() as u32);
    attr.put_u64(8, (key as *const K) as usize as u64);
    attr.put_u64(16, (&mut val as *mut V) as usize as u64);

    sys_bpf(BPF_MAP_LOOKUP_ELEM, &mut attr, 32)
        .map_err(|e| format!("BPF_MAP_LOOKUP_ELEM: {}", errno_str(e)))?;
    Ok(val)
}

pub fn bpf_map_lookup_percpu_telemetry(map_fd: &Fd) -> Result<ArkTelemetry, String> {
    let ncpus = num_possible_cpus();
    let slot_stride = (size_of::<ArkTelemetry>() + 7) & !7;
    let mut raw = vec![0u8; slot_stride * ncpus];
    let key: u32 = 0;

    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, map_fd.raw() as u32);
    attr.put_u64(8, (&key as *const u32) as usize as u64);
    attr.put_u64(16, raw.as_mut_ptr() as usize as u64);

    sys_bpf(BPF_MAP_LOOKUP_ELEM, &mut attr, 32)
        .map_err(|e| format!("BPF_MAP_LOOKUP_ELEM(percpu): {}", errno_str(e)))?;

    let mut total = ArkTelemetry::default();
    for cpu in 0..ncpus {
        let off = cpu * slot_stride;
        let slot: ArkTelemetry =
            unsafe { ptr::read_unaligned(raw[off..].as_ptr() as *const ArkTelemetry) };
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

    // Fast path: BPF_LOG_STATS (4) emits only the compact verifier summary (~120 B),
    // never overflowing log_buf (-ENOSPC) even on large multi-protocol programs.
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
        let log_str = String::from_utf8_lossy(&stats_buf[..end]).into_owned();
        return Ok((Fd::adopt(fd as c_int), log_str));
    }

    // Fallback without log buffer (log_level = 0), then diagnostic retry (512 KB, log_level = 1) on error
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

    let mut err_buf = vec![0u8; 524_288];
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
            let log_str = String::from_utf8_lossy(&err_buf[..end]).into_owned();
            Ok((Fd::adopt(fd as c_int), log_str))
        }
        Err(e) => {
            let end = err_buf
                .iter()
                .position(|&b| b == 0)
                .unwrap_or(err_buf.len());
            let log_str = String::from_utf8_lossy(&err_buf[..end]);
            Err(format!("BPF_PROG_LOAD failed ({}):\n{log_str}", errno_str(e)))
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

pub fn bpf_link_create_tcx(prog_fd: &Fd, ifindex: u32) -> Result<Fd, String> {
    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, prog_fd.raw() as u32);
    attr.put_u32(4, ifindex);
    attr.put_u32(8, BPF_TCX_EGRESS);

    let fd = sys_bpf(BPF_LINK_CREATE, &mut attr, 32)
        .map_err(|e| format!("BPF_LINK_CREATE(TCX_EGRESS): {}", errno_str(e)))?;
    Ok(Fd::adopt(fd as c_int))
}

pub fn bpf_link_update(link_fd: &Fd, new_prog_fd: &Fd) -> Result<(), String> {
    let mut attr = BpfAttrBuf::new();
    attr.put_u32(0, link_fd.raw() as u32);
    attr.put_u32(4, new_prog_fd.raw() as u32);
    attr.put_u32(8, 0);

    sys_bpf(BPF_LINK_UPDATE, &mut attr, 16)
        .map(|_| ())
        .map_err(|e| format!("BPF_LINK_UPDATE: {}", errno_str(e)))
}

/// Query live interface `gso_max_size` (sysfs first, then RTNETLINK `RTM_GETLINK` `IFLA_GSO_MAX_SIZE=41`).
pub fn read_iface_gso_max_size(iface: &str) -> u32 {
    let sysfs_path = format!("/sys/class/net/{iface}/gso_max_size");
    if let Ok(s) = read_file_string(&sysfs_path) {
        if let Ok(v) = s.trim().parse::<u32>() {
            if v > 0 {
                return v;
            }
        }
    }

    let ifindex = match get_ifindex(iface) {
        Ok(idx) => idx as i32,
        Err(_) => return 65536,
    };

    const AF_NETLINK: c_int = 16;
    const SOCK_DGRAM: c_int = 2;
    const NETLINK_ROUTE: c_int = 0;
    const RTM_GETLINK: u16 = 18;
    const NLM_F_REQUEST: u16 = 1;
    const IFLA_GSO_MAX_SIZE: u16 = 41;

    let fd = unsafe { socket(AF_NETLINK, SOCK_DGRAM, NETLINK_ROUTE) };
    if fd < 0 {
        return 65536;
    }
    let guard = Fd::adopt(fd);

    // 16-byte nlmsghdr + 16-byte ifinfomsg = 32 bytes
    let mut req = [0u8; 32];
    req[0..4].copy_from_slice(&32u32.to_le_bytes()); // nlmsg_len
    req[4..6].copy_from_slice(&RTM_GETLINK.to_le_bytes()); // nlmsg_type
    req[6..8].copy_from_slice(&NLM_F_REQUEST.to_le_bytes()); // nlmsg_flags
    req[8..12].copy_from_slice(&1u32.to_le_bytes()); // nlmsg_seq
    req[20..24].copy_from_slice(&ifindex.to_le_bytes()); // ifi_index

    if unsafe { send(guard.raw(), req.as_ptr() as *const c_void, req.len(), 0) } != 32 {
        return 65536;
    }

    let mut resp = [0u8; 8192];
    let n = unsafe { recv(guard.raw(), resp.as_mut_ptr() as *mut c_void, resp.len(), 0) };
    if n < 36 {
        return 65536;
    }
    let total = n as usize;
    let nlmsg_type = u16::from_le_bytes([resp[4], resp[5]]);
    if nlmsg_type != 16 {
        // RTM_NEWLINK == 16
        return 65536;
    }

    let mut off = 32usize;
    while off + 4 <= total {
        let rta_len = u16::from_le_bytes([resp[off], resp[off + 1]]) as usize;
        let rta_type = u16::from_le_bytes([resp[off + 2], resp[off + 3]]) & 0x3fff;
        if rta_len < 4 || off + rta_len > total {
            break;
        }
        if rta_type == IFLA_GSO_MAX_SIZE && rta_len >= 8 {
            return u32::from_le_bytes([
                resp[off + 4],
                resp[off + 5],
                resp[off + 6],
                resp[off + 7],
            ]);
        }
        off += (rta_len + 3) & !3;
    }
    65536
}

// ============================================================================
// v2.2 External ICMP Echo Reflector Prober (RFC 1071, Dual-EWMA, Consensus)
// ============================================================================

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IcmpSockKind {
    Dgram,
    Raw,
}

#[derive(Clone, Copy, Debug)]
pub struct ReflectorState {
    pub ip: [u8; 4],
    pub base_rtt_us: u64,
    pub last_rtt_us: u64,
    pub last_recv_ns: u64,
    pub sent: u64,
    pub rcvd: u64,
}

impl ReflectorState {
    pub const fn new(ip: [u8; 4]) -> Self {
        Self {
            ip,
            base_rtt_us: 0,
            last_rtt_us: 0,
            last_recv_ns: 0,
            sent: 0,
            rcvd: 0,
        }
    }

    /// Dual-EWMA baseline tracker:
    /// - Fast downward decay (`alpha = 1/4`) tracks lower-latency paths / closer LEO satellite handovers.
    /// - Ultra-slow upward drift (`alpha = 1/256`) prevents sustained bufferbloat from contaminating baseline.
    pub fn record_sample(&mut self, rtt_us: u64, now_ns: u64) {
        let rtt = rtt_us.max(1);
        if self.base_rtt_us == 0 {
            self.base_rtt_us = rtt;
        } else if rtt <= self.base_rtt_us {
            self.base_rtt_us -= (self.base_rtt_us - rtt) / 4;
        } else {
            self.base_rtt_us += (rtt - self.base_rtt_us) / 256;
        }
        self.last_rtt_us = rtt;
        self.last_recv_ns = now_ns;
        self.rcvd = self.rcvd.saturating_add(1);
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ConsensusRtt {
    pub rtt_us: u64,
    pub base_rtt_us: u64,
    pub delta_rtt_us: u64,
    pub active_reflectors: usize,
}

/// RFC 1071 16-bit ones'-complement internet checksum (big-endian return value).
pub fn rfc1071_checksum(data: &[u8]) -> u16 {
    let mut sum: u32 = 0;
    let mut i = 0usize;
    while i + 1 < data.len() {
        let word = u16::from_be_bytes([data[i], data[i + 1]]) as u32;
        sum += word;
        i += 2;
    }
    if i < data.len() {
        let word = u16::from_be_bytes([data[i], 0]) as u32;
        sum += word;
    }
    while (sum >> 16) != 0 {
        sum = (sum & 0xffff) + (sum >> 16);
    }
    !(sum as u16)
}

pub fn parse_ipv4_octets(s: &str) -> Result<[u8; 4], &'static str> {
    let t = s.trim();
    let mut octets = [0u8; 4];
    let mut idx = 0usize;
    for part in t.split('.') {
        if idx >= 4 || part.is_empty() {
            return Err("invalid IPv4 address");
        }
        let val: u8 = part.parse().map_err(|_| "invalid IPv4 octet")?;
        octets[idx] = val;
        idx += 1;
    }
    if idx != 4 || octets == [0, 0, 0, 0] || octets == [255, 255, 255, 255] {
        return Err("invalid IPv4 address");
    }
    Ok(octets)
}

/// Parse `--reflectors <csv>` (`"none"` / `"off"` / `"0"` disables ICMP probing -> `Ok(Vec::new())`).
pub fn parse_reflectors_csv(csv: &str) -> Result<Vec<[u8; 4]>, String> {
    let trimmed = csv.trim();
    if trimmed.is_empty()
        || trimmed.eq_ignore_ascii_case("none")
        || trimmed.eq_ignore_ascii_case("off")
        || trimmed == "0"
    {
        return Ok(Vec::new());
    }
    let mut out = Vec::new();
    for raw in trimmed.split(',') {
        let tok = raw.trim();
        if tok.is_empty() {
            continue;
        }
        let ip = parse_ipv4_octets(tok).map_err(|e| format!("reflector '{tok}': {e}"))?;
        if !out.contains(&ip) && out.len() < 16 {
            out.push(ip);
        }
    }
    if out.is_empty() {
        return Err(String::from("at least one valid IPv4 reflector required"));
    }
    Ok(out)
}

/// Build a 24-byte ICMP Echo Request packet (8-byte header + 16-byte ARK7 payload).
pub fn build_icmp_echo_request(
    ident: u16,
    seq: u16,
    ref_idx: u16,
    send_ns: u64,
) -> [u8; ARK_ICMP_PACKET_LEN] {
    let mut pkt = [0u8; ARK_ICMP_PACKET_LEN];
    pkt[0] = ICMP_ECHO_REQUEST;
    pkt[1] = 0;
    pkt[4..6].copy_from_slice(&ident.to_be_bytes());
    pkt[6..8].copy_from_slice(&seq.to_be_bytes());
    pkt[8..12].copy_from_slice(&ARK_ICMP_MAGIC.to_be_bytes());
    pkt[12..14].copy_from_slice(&ref_idx.to_be_bytes());
    pkt[14..16].copy_from_slice(&seq.to_be_bytes());
    pkt[16..24].copy_from_slice(&send_ns.to_be_bytes());
    let csum = rfc1071_checksum(&pkt);
    pkt[2..4].copy_from_slice(&csum.to_be_bytes());
    pkt
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ParsedIcmpReply {
    pub ref_idx: usize,
    pub seq: u16,
    pub send_ns: u64,
    pub rtt_us: u64,
}

/// Strictly validate an incoming ICMP Echo Reply from either `SOCK_DGRAM` (direct ICMP payload)
/// or `SOCK_RAW` (outer IPv4 header `IHL * 4` + ICMP payload).
pub fn parse_icmp_echo_reply(
    buf: &[u8],
    sock_src_ip: [u8; 4],
    kind: IcmpSockKind,
    expected_ident: u16,
    reflectors: &[ReflectorState],
    now_ns: u64,
) -> Option<ParsedIcmpReply> {
    let (icmp, src_ip) = match kind {
        IcmpSockKind::Raw => {
            if buf.len() < 20 + ARK_ICMP_PACKET_LEN {
                return None;
            }
            if (buf[0] >> 4) != 4 || buf[9] != (IPPROTO_ICMP as u8) {
                return None;
            }
            let ihl = ((buf[0] & 0x0f) as usize) * 4;
            if ihl < 20 || buf.len() < ihl + ARK_ICMP_PACKET_LEN {
                return None;
            }
            let ip = [buf[12], buf[13], buf[14], buf[15]];
            let frame = &buf[ihl..];
            if rfc1071_checksum(frame) != 0 {
                return None;
            }
            if u16::from_be_bytes([frame[4], frame[5]]) != expected_ident {
                return None;
            }
            (frame, ip)
        }
        IcmpSockKind::Dgram => {
            if buf.len() < ARK_ICMP_PACKET_LEN {
                return None;
            }
            (buf, sock_src_ip)
        }
    };

    if icmp[0] != ICMP_ECHO_REPLY || icmp[1] != 0 {
        return None;
    }
    let seq = u16::from_be_bytes([icmp[6], icmp[7]]);
    let magic = u32::from_be_bytes([icmp[8], icmp[9], icmp[10], icmp[11]]);
    if magic != ARK_ICMP_MAGIC {
        return None;
    }
    let ref_idx = u16::from_be_bytes([icmp[12], icmp[13]]) as usize;
    let seq_copy = u16::from_be_bytes([icmp[14], icmp[15]]);
    if seq_copy != seq || ref_idx >= reflectors.len() {
        return None;
    }
    if reflectors[ref_idx].ip != src_ip {
        return None;
    }
    let send_ns = u64::from_be_bytes([
        icmp[16], icmp[17], icmp[18], icmp[19], icmp[20], icmp[21], icmp[22], icmp[23],
    ]);
    if send_ns == 0 || now_ns < send_ns {
        return None;
    }
    let rtt_ns = now_ns - send_ns;
    if rtt_ns > ICMP_ACTIVE_WINDOW_NS {
        return None;
    }
    Some(ParsedIcmpReply {
        ref_idx,
        seq,
        send_ns,
        rtt_us: (rtt_ns / 1000).max(1),
    })
}

/// Outlier-resistant consensus across reflectors active within the last `2.5 s`:
/// - `>= 2` active: 2nd smallest `delta_rtt_us` (rejects single-anycast spikes AND single stale baselines).
/// - `1` active: sole active reflector.
/// - `0` active: `None` (graceful fallback to `sensor = "ebpf_only"`).
pub fn compute_consensus_rtt(reflectors: &[ReflectorState], now_ns: u64) -> Option<ConsensusRtt> {
    let mut active: Vec<(u64, u64, u64)> = Vec::with_capacity(reflectors.len());
    for r in reflectors {
        if r.base_rtt_us > 0
            && r.last_recv_ns > 0
            && now_ns >= r.last_recv_ns
            && (now_ns - r.last_recv_ns) <= ICMP_ACTIVE_WINDOW_NS
        {
            let delta = r.last_rtt_us.saturating_sub(r.base_rtt_us);
            active.push((delta, r.last_rtt_us, r.base_rtt_us));
        }
    }
    if active.is_empty() {
        return None;
    }
    active.sort_unstable_by_key(|&(delta, rtt, _)| (delta, rtt));
    let pick_idx = if active.len() >= 2 { 1 } else { 0 };
    let (delta_rtt_us, rtt_us, base_rtt_us) = active[pick_idx];
    Some(ConsensusRtt {
        rtt_us,
        base_rtt_us,
        delta_rtt_us,
        active_reflectors: active.len(),
    })
}

pub struct IcmpProber {
    sock: Option<(Fd, IcmpSockKind)>,
    iface: String,
    bound_ifindex: u32,
    ident: u16,
    seq: u16,
    rr_idx: usize,
    pub reflectors: Vec<ReflectorState>,
}

impl IcmpProber {
    pub fn new(iface: &str, ips: &[[u8; 4]]) -> Self {
        let pid = (unsafe { getpid() } as u16) ^ 0xA722;
        let ident = if pid == 0 { 0xA722 } else { pid };
        let reflectors: Vec<ReflectorState> = ips.iter().copied().map(ReflectorState::new).collect();
        let mut prober = Self {
            sock: None,
            iface: String::from(iface),
            bound_ifindex: 0,
            ident,
            seq: 0,
            rr_idx: 0,
            reflectors,
        };
        if !prober.reflectors.is_empty() {
            prober.reopen_socket();
        }
        prober
    }

    fn reopen_socket(&mut self) {
        self.sock = None;
        if self.reflectors.is_empty() {
            return;
        }
        let mut kind = IcmpSockKind::Dgram;
        let mut fd = unsafe { socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP) };
        if fd < 0 {
            kind = IcmpSockKind::Raw;
            fd = unsafe { socket(AF_INET, SOCK_RAW, IPPROTO_ICMP) };
        }
        if fd < 0 {
            return;
        }
        let guard = Fd::adopt(fd);
        let fl = unsafe { fcntl(guard.raw(), F_GETFL, 0) };
        if fl >= 0 {
            let _ = unsafe { fcntl(guard.raw(), F_SETFL, fl | O_NONBLOCK) };
        }
        if !self.iface.is_empty() {
            if let Ok(cp) = cstr_buf(&self.iface) {
                let _ = unsafe {
                    setsockopt(
                        guard.raw(),
                        SOL_SOCKET,
                        SO_BINDTODEVICE,
                        cp.as_ptr() as *const c_void,
                        cp.len() as u32,
                    )
                };
            }
            self.bound_ifindex = get_ifindex(&self.iface).unwrap_or(0);
        }
        self.sock = Some((guard, kind));
    }

    /// Re-check PPPoE `ifindex` (`[AL-ARK-017]`) and send 1 staggered round-robin ICMP Echo probe.
    pub fn send_next_probe(&mut self) {
        if self.reflectors.is_empty() {
            return;
        }
        if !self.iface.is_empty() {
            let cur_idx = get_ifindex(&self.iface).unwrap_or(0);
            if self.sock.is_none() || (cur_idx != 0 && cur_idx != self.bound_ifindex) {
                self.reopen_socket();
            }
        } else if self.sock.is_none() {
            self.reopen_socket();
        }

        let fd_raw = match self.sock {
            Some((ref fd, _)) => fd.raw(),
            None => return,
        };

        let ref_idx = self.rr_idx % self.reflectors.len();
        self.rr_idx = (ref_idx + 1) % self.reflectors.len();
        self.seq = self.seq.wrapping_add(1);

        let ip = self.reflectors[ref_idx].ip;
        let dst = SockAddrIn {
            sin_family: AF_INET as u16,
            sin_port: 0,
            sin_addr: u32::from_ne_bytes(ip),
            sin_zero: [0u8; 8],
        };
        let now_ns = monotonic_now_ns();
        let pkt = build_icmp_echo_request(self.ident, self.seq, ref_idx as u16, now_ns);
        let rc = unsafe {
            sendto(
                fd_raw,
                pkt.as_ptr() as *const c_void,
                pkt.len(),
                0,
                &dst,
                size_of::<SockAddrIn>() as u32,
            )
        };
        if rc <= 0 {
            let err = last_errno();
            // EAGAIN/EWOULDBLOCK = 11; reopen on ENODEV(19) / ENETDOWN(100) / ENXIO(6) / EBADF(9)
            if err != 11 {
                self.reopen_socket();
            }
        } else {
            self.reflectors[ref_idx].sent = self.reflectors[ref_idx].sent.saturating_add(1);
        }
    }

    /// Drain all queued non-blocking ICMP replies and stamp arrival time immediately.
    pub fn drain_replies(&mut self) {
        let (fd_raw, kind) = match self.sock {
            Some((ref fd, k)) => (fd.raw(), k),
            None => return,
        };
        let mut buf = [0u8; 512];
        for _ in 0..64 {
            let mut src = SockAddrIn {
                sin_family: 0,
                sin_port: 0,
                sin_addr: 0,
                sin_zero: [0u8; 8],
            };
            let mut addrlen = size_of::<SockAddrIn>() as u32;
            let n = unsafe {
                recvfrom(
                    fd_raw,
                    buf.as_mut_ptr() as *mut c_void,
                    buf.len(),
                    0,
                    &mut src,
                    &mut addrlen,
                )
            };
            if n <= 0 {
                break;
            }
            let now_ns = monotonic_now_ns();
            let src_ip = src.sin_addr.to_ne_bytes();
            if let Some(parsed) = parse_icmp_echo_reply(
                &buf[..n as usize],
                src_ip,
                kind,
                self.ident,
                &self.reflectors,
                now_ns,
            ) {
                self.reflectors[parsed.ref_idx].record_sample(parsed.rtt_us, now_ns);
            }
        }
    }

    /// Wait for `duration_ms` while waking immediately via `poll(2)` whenever an ICMP Echo Reply
    /// arrives so RTT timestamps retain microsecond precision without extra threads or busy-waiting.
    pub fn poll_wait_ms(&mut self, duration_ms: u64) {
        let dur_ns = duration_ms.max(20).saturating_mul(1_000_000);
        let start_ns = monotonic_now_ns();
        if start_ns == 0 || self.sock.is_none() {
            sleep_ms(duration_ms.max(20));
            self.drain_replies();
            return;
        }
        let deadline_ns = start_ns.saturating_add(dur_ns);
        loop {
            self.drain_replies();
            let now_ns = monotonic_now_ns();
            if now_ns >= deadline_ns {
                break;
            }
            let rem_ns = deadline_ns - now_ns;
            let rem_ms = ((rem_ns + 999_999) / 1_000_000).min(i32::MAX as u64) as c_int;
            let fd_raw = match self.sock {
                Some((ref fd, _)) => fd.raw(),
                None => {
                    sleep_ms(rem_ms.max(1) as u64);
                    break;
                }
            };
            let mut pfd = PollFd {
                fd: fd_raw,
                events: POLLIN,
                revents: 0,
            };
            let rc = unsafe { poll(&mut pfd, 1, rem_ms) };
            if rc > 0 {
                if (pfd.revents & POLLIN) != 0 {
                    self.drain_replies();
                } else if (pfd.revents & POLLERR_HUP_NVAL) != 0 {
                    self.sock = None;
                    let after = monotonic_now_ns();
                    if after < deadline_ns {
                        sleep_ms(((deadline_ns - after) / 1_000_000).max(1));
                    }
                    break;
                }
            } else if rc < 0 && last_errno() != 4 {
                // Non-EINTR poll failure: fall back to nanosleep for remainder of tick
                let after = monotonic_now_ns();
                if after < deadline_ns {
                    sleep_ms(((deadline_ns - after) / 1_000_000).max(1));
                }
                break;
            }
        }
        self.drain_replies();
    }

    pub fn consensus(&self, now_ns: u64) -> Option<ConsensusRtt> {
        compute_consensus_rtt(&self.reflectors, now_ns)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_rfc1071_checksum_vectors_and_icmp_frame() {
        // RFC 1071 Section 3 vector: 00 01 f2 03 f4 f5 f6 f7 -> sum = 0xddf2 -> ~sum = 0x220d
        let vec1 = [0x00u8, 0x01, 0xf2, 0x03, 0xf4, 0xf5, 0xf6, 0xf7];
        assert_eq!(rfc1071_checksum(&vec1), 0x220d);

        // Odd-length slice check
        let odd = [0x45u8, 0x00, 0x00, 0x3c, 0x1c];
        let csum = rfc1071_checksum(&odd);
        let mut padded = alloc::vec::Vec::from(odd);
        padded.push(0x00);
        padded.extend_from_slice(&csum.to_be_bytes());
        assert_eq!(rfc1071_checksum(&padded), 0);

        // Built ICMP Echo Request frame must verify to 0 checksum and fail on 1-bit flip
        let pkt = build_icmp_echo_request(0x4242, 7, 2, 123_456_789_000);
        assert_eq!(rfc1071_checksum(&pkt), 0);
        let mut corrupted = pkt;
        corrupted[19] ^= 0x01;
        assert_ne!(rfc1071_checksum(&corrupted), 0);
    }

    #[test]
    fn test_parse_ipv4_and_reflectors_csv() {
        let def = parse_reflectors_csv(DEFAULT_REFLECTORS_CSV).unwrap();
        assert_eq!(
            def,
            alloc::vec![[1, 1, 1, 1], [8, 8, 8, 8], [9, 9, 9, 9], [208, 67, 222, 222]]
        );
        assert!(parse_reflectors_csv("none").unwrap().is_empty());
        assert!(parse_reflectors_csv("1.1.1.1, 1.1.1.1 , 8.8.4.4").unwrap().len() == 2);
        assert!(parse_reflectors_csv("999.1.1.1").is_err());
        assert!(parse_reflectors_csv("0.0.0.0").is_err());
    }

    #[test]
    fn test_parse_icmp_echo_reply_dgram_and_raw_ihl() {
        let refs = [
            ReflectorState::new([1, 1, 1, 1]),
            ReflectorState::new([8, 8, 8, 8]),
        ];
        let send_ns = 10_000_000_000u64;
        let now_ns = 10_012_345_000u64; // 12,345 us RTT

        // Build reply template from Echo Request
        let mut reply = build_icmp_echo_request(0x1337, 42, 1, send_ns);
        reply[0] = ICMP_ECHO_REPLY;
        reply[2..4].copy_from_slice(&[0, 0]);
        let csum = rfc1071_checksum(&reply);
        reply[2..4].copy_from_slice(&csum.to_be_bytes());

        // 1. SOCK_DGRAM: kernel may rewrite ident (e.g. 0x9999) before delivering payload
        let mut dgram_reply = reply;
        dgram_reply[4..6].copy_from_slice(&0x9999u16.to_be_bytes());
        let parsed_dg = parse_icmp_echo_reply(
            &dgram_reply,
            [8, 8, 8, 8],
            IcmpSockKind::Dgram,
            0x1337,
            &refs,
            now_ns,
        )
        .expect("SOCK_DGRAM reply must parse");
        assert_eq!(parsed_dg.ref_idx, 1);
        assert_eq!(parsed_dg.seq, 42);
        assert_eq!(parsed_dg.rtt_us, 12_345);

        // Wrong source IP must be rejected
        assert!(parse_icmp_echo_reply(
            &dgram_reply,
            [1, 1, 1, 1],
            IcmpSockKind::Dgram,
            0x1337,
            &refs,
            now_ns
        )
        .is_none());

        // 2. SOCK_RAW with 24-byte IPv4 header (IHL = 6, IP options present)
        let mut raw_pkt = [0u8; 24 + ARK_ICMP_PACKET_LEN];
        raw_pkt[0] = 0x46; // IPv4, IHL = 6 (24 bytes)
        raw_pkt[9] = IPPROTO_ICMP as u8;
        raw_pkt[12..16].copy_from_slice(&[8, 8, 8, 8]);
        raw_pkt[24..].copy_from_slice(&reply);

        let parsed_raw = parse_icmp_echo_reply(
            &raw_pkt,
            [0, 0, 0, 0],
            IcmpSockKind::Raw,
            0x1337,
            &refs,
            now_ns,
        )
        .expect("SOCK_RAW IHL=6 reply must parse");
        assert_eq!(parsed_raw.rtt_us, 12_345);

        // Wrong ident on SOCK_RAW must be rejected
        assert!(parse_icmp_echo_reply(
            &raw_pkt,
            [0, 0, 0, 0],
            IcmpSockKind::Raw,
            0x2222,
            &refs,
            now_ns
        )
        .is_none());

        // Stale reply (> 2.5s) must be rejected
        assert!(parse_icmp_echo_reply(
            &raw_pkt,
            [0, 0, 0, 0],
            IcmpSockKind::Raw,
            0x1337,
            &refs,
            send_ns + ICMP_ACTIVE_WINDOW_NS + 1_000
        )
        .is_none());
    }

    #[test]
    fn test_dual_ewma_fast_down_and_bloat_resistant_up() {
        let mut r = ReflectorState::new([1, 1, 1, 1]);
        r.record_sample(20_000, 1_000_000_000); // 20.0 ms initial seed
        assert_eq!(r.base_rtt_us, 20_000);

        // Starlink handover drops true RTT to 10.0 ms -> fast alpha=1/4 decay
        for step in 1..=6 {
            r.record_sample(10_000, 1_000_000_000 + step * 200_000_000);
        }
        assert!(
            r.base_rtt_us < 12_000,
            "fast downward decay expected <12ms, got {}us",
            r.base_rtt_us
        );
        let clean_base = r.base_rtt_us;

        // Sustained +50 ms bufferbloat (62 ms total) for 20 ticks (4 seconds) -> ultra-slow alpha=1/256
        for step in 7..=26 {
            r.record_sample(clean_base + 50_000, 1_000_000_000 + step * 200_000_000);
        }
        let drift = r.base_rtt_us - clean_base;
        assert!(
            drift < 4_500,
            "baseline must resist bufferbloat contamination (<4.5ms drift), got {}us",
            drift
        );
    }

    #[test]
    fn test_consensus_outlier_rejection_and_stale_expiry() {
        let t0 = 5_000_000_000u64;
        let mut refs = [
            ReflectorState::new([1, 1, 1, 1]),
            ReflectorState::new([8, 8, 8, 8]),
            ReflectorState::new([9, 9, 9, 9]),
            ReflectorState::new([208, 67, 222, 222]),
        ];

        // 0 active -> None (ebpf_only fallback)
        assert!(compute_consensus_rtt(&refs, t0).is_none());

        // Seed clean 5.0 ms baselines
        for r in &mut refs {
            r.record_sample(5_000, t0);
        }
        // Single reflector [3] has a +90ms anycast spike; others are +1ms, +2ms, +3ms
        refs[0].record_sample(6_000, t0 + 100_000_000);
        refs[1].record_sample(7_000, t0 + 120_000_000);
        refs[2].record_sample(8_000, t0 + 140_000_000);
        refs[3].record_sample(95_000, t0 + 160_000_000);

        let c = compute_consensus_rtt(&refs, t0 + 200_000_000).unwrap();
        assert_eq!(c.active_reflectors, 4);
        // 2nd smallest delta is reflector[1] (~2000 us), rejecting the +90ms outlier
        assert!(c.delta_rtt_us >= 1_900 && c.delta_rtt_us <= 2_100);

        // Real WAN bufferbloat hits all reflectors (+22ms, +25ms, +27ms, +80ms)
        refs[0].record_sample(27_000, t0 + 300_000_000);
        refs[1].record_sample(30_000, t0 + 320_000_000);
        refs[2].record_sample(32_000, t0 + 340_000_000);
        refs[3].record_sample(85_000, t0 + 360_000_000);
        let c_bloat = compute_consensus_rtt(&refs, t0 + 400_000_000).unwrap();
        assert!(c_bloat.delta_rtt_us > 24_000);

        // After > 2.5s of silence, all expire -> None (ebpf_only)
        assert!(compute_consensus_rtt(&refs, t0 + 400_000_000 + ICMP_ACTIVE_WINDOW_NS + 1).is_none());
    }

    #[test]
    fn test_live_kernel_loopback_icmp_prober_poll_rtt() {
        let mut prober = IcmpProber::new("lo", &[[127, 0, 0, 1]]);
        if prober.sock.is_none() {
            // Unprivileged sandbox without ping_group_range or CAP_NET_RAW: verify graceful ebpf_only fallback
            assert!(prober.consensus(monotonic_now_ns()).is_none());
            return;
        }
        prober.send_next_probe();
        prober.poll_wait_ms(40);
        let c = prober
            .consensus(monotonic_now_ns())
            .expect("live Linux kernel 127.0.0.1 ICMP Echo Reply must be captured");
        assert_eq!(c.active_reflectors, 1);
        // poll(2) must wake immediately on reply (< 10 ms), never waiting the full 40 ms tick!
        assert!(
            c.rtt_us < 10_000,
            "expected sub-10ms loopback RTT via poll(), got {}us",
            c.rtt_us
        );
        assert_eq!(c.delta_rtt_us, 0);
    }

    #[test]
    fn test_fd_raii_drop_closes_and_sets_cloexec() {
        let raw = unsafe { open(b"/dev/null\0".as_ptr() as *const c_char, O_RDONLY) };
        assert!(raw >= 0, "open(/dev/null) must succeed");
        {
            let guard = Fd::adopt(raw);
            let flags = unsafe { fcntl(guard.raw(), F_GETFD, 0) };
            assert!(
                flags >= 0 && (flags & FD_CLOEXEC) != 0,
                "Fd::adopt must enforce FD_CLOEXEC, got flags={flags}"
            );
        }
        let after = unsafe { fcntl(raw, F_GETFD, 0) };
        assert_eq!(after, -1, "dropped Fd must immediately close descriptor");
        assert_eq!(last_errno(), 9, "expected EBADF (9) after Fd Drop");
    }
}
