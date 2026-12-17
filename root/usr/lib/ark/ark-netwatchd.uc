#!/usr/bin/ucode
// /usr/lib/ark/ark-netwatchd.uc — ARK Router Native Zero-Fork NetWatch Daemon
// Persistent uloop + raw ICMP + non-blocking UDP multi-probe engine with in-RAM ring buffers.
// Keeps 100% file/JSON schema parity with netwatch.sh and netwatch.js.

let fs = require("fs");
let uloop = require("uloop");
let socket = require("socket");
let uci = require("uci");
let ubus = require("ubus");

const RAM_DIR = "/tmp/ark-netwatch";
const STATE_DIR = RAM_DIR + "/state";
const PID_FILE = "/var/run/ark-netwatchd.pid";
const DEFAULT_TARGETS = "1.1.1.1|Cloudflare|both|53;8.8.8.8|Google DNS|both|53";
const ANCHOR_HOSTS = {
	"1.1.1.1": true,
	"8.8.8.8": true,
	"9.9.9.9": true,
	"1.0.0.1": true,
	"8.8.4.4": true
};

let my_pid = int(split(fs.readfile("/proc/self/stat") || "0", " ")[0]) || 1;
let icmp_id = (my_pid & 0xffff) || 0x4152;
let ub_conn = null;
let last_wan_refresh_mono = 0;
let icmp_sock = null;
let icmp_bound_dev = "";
let icmp_bound_ifindex = 0;
let tick_count = 0;
let tick_timer = null;
let shutting_down = false;

let cfg = {
	enabled: "0",
	mode: "continuous",
	duration_value: 60,
	interval_sec: 1,
	probe_mode: "both",
	wan_iface: "auto",
	auto_gateway: "1",
	on_drop_traceroute: "1",
	storage_policy: "auto",
	started_at: 0,
	stop_at: 0,
	targets: DEFAULT_TARGETS
};

let tier = {
	tier: "compact",
	label: "RAM Circular (Compacto)",
	persist_dir: "",
	fine_max: 600,
	min_max: 1440,
	evt_max: 200,
	can_persist: 0,
	mem_kb: 131072,
	overlay_kb: 4096
};

let wan = {
	iface: "wan",
	l3_dev: "",
	phys_dev: "",
	wan_ip: "",
	wan_uptime: 0,
	gw_ip: "",
	wan_proto: "unknown",
	sqm_dl: 0,
	sqm_ul: 0
};

let prev_wan = null;
let fine_rows = [];
let minute_rows = [];
let cur_min = null;
let events_rows = [];
let closed_events_json = "";
let target_states = {};
let open_inc = null;
let global_stats = { worst_gap: 0, avg_jit: "0.0" };
let trace_hint_cache = "";
let last_trace_ts = 0;
let last_pmtud_ts = 0;
let ram_bytes_est = 0;
let dns_cache = {};
let dns_inflight = {};
let uloop_active = false;
let dirty_ram = false;
let dirty_events = false;

function to_num(v) {
	if (type(v) == "int" || type(v) == "double")
		return v * 1.0;
	if (type(v) == "string") {
		let s = trim(v);
		if (match(s, /^-?[0-9]+(\.[0-9]+)?$/))
			return +s;
	}
	return 0.0;
}

function to_int(v, def_v) {
	if (type(v) == "int")
		return v;
	if (type(v) == "double")
		return int(v);
	if (type(v) == "string") {
		let s = trim(v);
		if (match(s, /^-?[0-9]+$/))
			return int(s);
	}
	return def_v || 0;
}

function jstr(s) {
	return sprintf("%J", (s == null) ? "" : ("" + s));
}

function jbool(v) {
	return (v === true || v === 1 || v === "1" || v === "true" || v === "yes" || v === "on") ? "true" : "false";
}

function fmt_hms(epoch) {
	let lt = localtime(to_int(epoch, 0));
	if (!lt)
		return "00:00:00";
	return sprintf("%02d:%02d:%02d", lt.hour, lt.min, lt.sec);
}

function ensure_dir(p) {
	let lst = fs.lstat(p);
	if (lst && lst.type == "link")
		fs.unlink(p);
	if (!fs.stat(p))
		fs.mkdir(p, 0o700);
}

function atomic_write(path, content) {
	let tmp = path + ".tmp." + my_pid;
	if (fs.writefile(tmp, content) !== null)
		fs.rename(tmp, path);
}

function read_sys_int(path, def_v) {
	let raw = fs.readfile(path);
	if (raw == null)
		return def_v;
	return to_int(trim(raw), def_v);
}

function is_regular_file(p) {
	let lst = fs.lstat(p);
	return !!(lst && lst.type == "file");
}

function clock_ready(now_ts, sys_up) {
	if (now_ts < 1704067200)
		return false;
	if (fs.stat("/tmp/ark-ntp-synced") || fs.stat("/var/state/ntp_synced"))
		return true;
	if (sys_up < 120)
		return false;
	let saved_raw = fs.readfile("/etc/ark-clock.epoch");
	if (saved_raw) {
		let saved_ep = to_int(trim(saved_raw), 0);
		if (saved_ep > 0 && now_ts <= (saved_ep + 5))
			return false;
	}
	return true;
}

function valid_host(h) {
	if (!h || length(h) > 96)
		return false;
	if (index(h, ":") >= 0)
		return false;
	if (!match(h, /^[A-Za-z0-9._-]+$/))
		return false;
	if (substr(h, 0, 1) == "-" || index(h, "..") >= 0 || index(h, "__") >= 0 || index(h, ".") <= 0)
		return false;
	if (h == "0.0.0.0")
		return false;
	return true;
}

function target_key(host, port) {
	return substr(replace(host + "_" + port, /[^A-Za-z0-9_]/g, "_"), 0, 48);
}

function sev_rank(code) {
	if (code == "ISP_OUTAGE" || code == "ONT_GATEWAY_DOWN" || code == "LOCAL_LINK_FLAP" || code == "PPPOE_SESSION_RESET")
		return 3;
	if (code != "HEALTHY" && code != "IDLE" && code != "NO_DATA")
		return 2;
	return 1;
}

function icmp_checksum(pkt) {
	let sum = 0;
	let len = length(pkt);
	for (let i = 0; i + 1 < len; i += 2)
		sum += (ord(pkt, i) << 8) | ord(pkt, i + 1);
	if (len & 1)
		sum += ord(pkt, len - 1) << 8;
	while (sum >> 16)
		sum = (sum & 0xffff) + (sum >> 16);
	return (~sum) & 0xffff;
}

function format_incident_json(ev, ongoing) {
	return sprintf(
		'{"start_ts":%d,"end_ts":%d,"start_iso":%s,"end_iso":%s,"duration_sec":%d,"code":%s,"affected":%s,"proto":%s,"loss_pct":%s,"peak_ms":%s,"max_jitter_ms":%s,"wan_mbps":%s,"summary":%s,"trace_hint":%s,"ongoing":%s}',
		ev.start_ts, ev.end_ts,
		jstr(fmt_hms(ev.start_ts)), jstr(fmt_hms(ev.end_ts)),
		ev.dur, jstr(ev.code), jstr(ev.aff), jstr(ev.proto),
		"" + ev.loss, "" + ev.peak, "" + ev.jit,
		jstr(ev.wan), jstr(ev.sum), jstr(ev.tr),
		ongoing ? "true" : "false"
	);
}

function rebuild_closed_events_json() {
	let n = length(events_rows);
	if (n == 0) {
		closed_events_json = "";
		return;
	}
	let items = [];
	let lim = (n > 30) ? (n - 30) : 0;
	for (let i = n - 1; i >= lim; i--) {
		let f = split(events_rows[i], "\t");
		if (length(f) < 4 || !f[0])
			continue;
		push(items, format_incident_json({
			start_ts: to_int(f[0], 0),
			end_ts: to_int(f[1], 0),
			dur: to_int(f[2], 1),
			code: f[3] || "",
			aff: f[4] || "",
			proto: f[5] || "",
			loss: f[6] || "0",
			peak: f[7] || "0",
			jit: f[8] || "0",
			wan: f[9] || "",
			sum: f[10] || "",
			tr: f[11] || ""
		}, false));
	}
	closed_events_json = join(",", items);
}

function load_config() {
	let cur = uci.cursor();
	if (!cur)
		return;
	let s = cur.get_all("equipe_dashboard", "netwatch") || {};
	cfg.enabled = "" + (s.enabled ?? "0");
	cfg.mode = "" + (s.mode ?? "continuous");
	cfg.duration_value = to_int(s.duration_value, 60);
	cfg.interval_sec = 1;
	cfg.probe_mode = "" + (s.probe_mode ?? "both");
	cfg.wan_iface = "" + (s.wan_iface ?? "auto");
	cfg.auto_gateway = "" + (s.auto_gateway ?? "1");
	cfg.on_drop_traceroute = "" + (s.on_drop_traceroute ?? "1");
	cfg.storage_policy = "" + (s.storage_policy ?? "auto");
	cfg.started_at = to_int(s.started_at, 0);
	cfg.stop_at = to_int(s.stop_at, 0);
	cfg.targets = (s.targets && length("" + s.targets) > 0) ? ("" + s.targets) : DEFAULT_TARGETS;
}

function is_safe_usb_partition(dev) {
	if (!dev || !match(dev, /^\/dev\/(sd[a-z][0-9]+|nvme[0-9]+n[0-9]+p[0-9]+|mmcblk[0-9]+p[0-9]+)$/))
		return false;
	let lst = fs.lstat(dev);
	if (!lst || lst.type == "link")
		return false;
	let bname = replace(dev, /^.*\//, "");
	let parent = "";
	let m_sd = match(bname, /^(sd[a-z])[0-9]+$/);
	let m_nv = match(bname, /^(nvme[0-9]+n[0-9]+)p[0-9]+$/);
	let m_mm = match(bname, /^(mmcblk[0-9]+)p[0-9]+$/);
	if (m_sd) parent = m_sd[1];
	else if (m_nv) parent = m_nv[1];
	else if (m_mm) parent = m_mm[1];
	else return false;

	let sp = fs.realpath("/sys/class/block/" + bname);
	if (!sp || match(sp, /(mtd|ubi|rom|boot|kernel|rootfs|zram|loop|dm-|md[0-9]|nbd|ram[0-9])/))
		return false;
	if (fs.stat("/sys/class/block/" + parent + "boot0") || fs.stat("/sys/class/block/" + parent + "boot1"))
		return false;
	let dtype = trim(fs.readfile("/sys/class/block/" + parent + "/device/type") || "");
	if (dtype == "MMC")
		return false;
	let uev = fs.readfile("/sys/class/block/" + bname + "/uevent") || "";
	for (let uln in split(uev, "\n")) {
		if (substr(uln, 0, 9) == "PARTNAME=") {
			let pn = lc(trim(substr(uln, 9)));
			if (match(pn, /(u-boot|uboot|bl2|fip|factory|art|kernel|rootfs|boot|efi|recovery|nvram|persist|reserved|sbl|tz|rpm|cdt|mibib|appsbl|qsee|devcfg|xbl|ddr|misc|caldata|firmware|overlay|swap)/))
				return false;
		}
	}
	let rem_s = trim(fs.readfile("/sys/class/block/" + parent + "/removable") || "");
	let dev_real = fs.realpath("/sys/class/block/" + parent + "/device") || "";
	let is_usb = (match(sp + " " + dev_real, /(\/usb[0-9]*\/|\/usb\/|usb-storage|uas)/) != null);
	if (!is_usb && rem_s != "1")
		return false;

	let cmdline = fs.readfile("/proc/cmdline") || "";
	if (index(cmdline, "root=/dev/" + parent) >= 0)
		return false;
	let mounts = fs.readfile("/proc/mounts") || "";
	let p_prefix = "/dev/" + parent;
	for (let line in split(mounts, "\n")) {
		let f = split(line, " ");
		if (length(f) < 2) continue;
		let mdev = f[0], mmp = f[1];
		if (mdev == dev) {
			if (mmp == "/" || mmp == "/rom" || mmp == "/overlay" || mmp == "/boot" || substr(mmp, 0, 6) == "/boot/" ||
			    mmp == "/etc" || mmp == "/usr" || mmp == "/var" || mmp == "/tmp")
				return false;
		}
		if (substr(mdev, 0, length(p_prefix)) == p_prefix) {
			let tail = substr(mdev, length(p_prefix));
			if (tail == "" || match(tail, /^p?[0-9]+$/)) {
				if (mmp == "/" || mmp == "/rom" || mmp == "/overlay" || mmp == "/boot" || substr(mmp, 0, 6) == "/boot/")
					return false;
			}
		}
	}
	let swaps = fs.readfile("/proc/swaps") || "";
	for (let line in split(swaps, "\n")) {
		let f = split(trim(line), /\s+/);
		if (length(f) >= 1 && f[0] == dev)
			return false;
	}
	let bdirs = fs.lsdir("/sys/block") || [];
	for (let bd in bdirs) {
		if (substr(bd, 0, 4) != "loop") continue;
		let bf = trim(fs.readfile("/sys/block/" + bd + "/loop/backing_file") || "");
		if (bf == dev || substr(bf, 0, length(p_prefix)) == p_prefix)
			return false;
	}
	return true;
}

function detect_storage_tier() {
	let mem_kb = 131072;
	let mi = fs.readfile("/proc/meminfo");
	if (mi) {
		let m = match(mi, /MemTotal:\s+([0-9]+)/);
		if (m)
			mem_kb = to_int(m[1], 131072);
	}
	let overlay_kb = 4096;
	let vfs = fs.statvfs("/overlay") || fs.statvfs("/");
	if (vfs && vfs.bavail != null && vfs.frsize != null)
		overlay_kb = int((vfs.bavail * vfs.frsize) / 1024);

	let usb_dir = "";
	let mounts = fs.readfile("/proc/mounts") || "";
	for (let line in split(mounts, "\n")) {
		let p = split(line, " ");
		if (length(p) < 2)
			continue;
		let dev = p[0], mp = p[1];
		if (substr(mp, 0, 5) == "/mnt/" && is_safe_usb_partition(dev) && fs.access(mp, "w")) {
			usb_dir = mp + "/ark-netwatch";
			break;
		}
	}

	tier.mem_kb = mem_kb;
	tier.overlay_kb = overlay_kb;
	tier.tier = "compact";
	tier.label = "RAM Circular (Compacto)";
	tier.persist_dir = "";
	tier.fine_max = 600;
	tier.min_max = 1440;
	tier.evt_max = 200;
	tier.can_persist = 0;

	if (cfg.storage_policy != "ram") {
		if (usb_dir != "") {
			tier.tier = "usb";
			tier.label = "RAM + USB Externo (30 dias)";
			tier.persist_dir = usb_dir;
			tier.fine_max = 3600;
			tier.min_max = 43200;
			tier.evt_max = 5000;
			tier.can_persist = 1;
		} else if (mem_kb >= 450000 && overlay_kb >= 10240) {
			tier.tier = "high";
			tier.label = "RAM + Flash Compactada (7 dias)";
			tier.persist_dir = "/etc/ark_netwatch";
			tier.fine_max = 3600;
			tier.min_max = 10080;
			tier.evt_max = 2000;
			tier.can_persist = 1;
		} else if (mem_kb >= 200000 && overlay_kb > 4096) {
			tier.tier = "mid";
			tier.label = "RAM + Snapshot Seguro (48h)";
			tier.persist_dir = "/etc/ark_netwatch";
			tier.fine_max = 1800;
			tier.min_max = 2880;
			tier.evt_max = 800;
			tier.can_persist = 1;
		} else if (cfg.storage_policy == "persist" && overlay_kb > 2048) {
			tier.tier = "mid";
			tier.label = "RAM + Snapshot Seguro (24h)";
			tier.persist_dir = "/etc/ark_netwatch";
			tier.fine_max = 600;
			tier.min_max = 1440;
			tier.evt_max = 200;
			tier.can_persist = 1;
		}
	}
}

function default_route_from_proc(dev_filter) {
	let raw = fs.readfile("/proc/net/route") || "";
	let lines = split(raw, "\n");
	let elf = fs.readfile("/proc/self/exe", 6) || fs.readfile("/bin/sh", 6);
	let is_be = (elf && length(elf) >= 6 && ord(elf, 5) == 2);
	let best = null;
	let best_metric = 0x7fffffff;
	for (let i = 1; i < length(lines); i++) {
		let f = split(trim(lines[i]), /\s+/);
		if (length(f) < 8)
			continue;
		if (f[1] != "00000000" || f[7] != "00000000")
			continue;
		let flags = hex(f[3]);
		if ((flags & 0x1) == 0)
			continue;
		let gw_hex = f[2];
		let has_gw = (length(gw_hex) == 8 && gw_hex != "00000000");
		if (has_gw && (flags & 0x3) != 0x3)
			continue;
		if (dev_filter && f[0] != dev_filter)
			continue;
		let metric = to_int(f[6], 0);
		if (metric >= best_metric)
			continue;
		let gw = "";
		if (has_gw) {
			if (is_be) {
				gw = sprintf("%d.%d.%d.%d",
					hex(substr(gw_hex, 0, 2)), hex(substr(gw_hex, 2, 2)),
					hex(substr(gw_hex, 4, 2)), hex(substr(gw_hex, 6, 2)));
			} else {
				gw = sprintf("%d.%d.%d.%d",
					hex(substr(gw_hex, 6, 2)), hex(substr(gw_hex, 4, 2)),
					hex(substr(gw_hex, 2, 2)), hex(substr(gw_hex, 0, 2)));
			}
		}
		best = { dev: f[0], gw: gw };
		best_metric = metric;
	}
	return best;
}

// L3-P1-103: Reconexao automatica do handle ubus em caso de queda/restart do ubusd
function ubus_reconnect() {
	if (ub_conn) {
		try { ub_conn.disconnect(); } catch(e) {}
		ub_conn = null;
	}
	try { ub_conn = ubus.connect(); } catch(e) { ub_conn = null; }
	return ub_conn;
}

function ubus_call_safe(obj, method, params) {
	if (!ub_conn)
		ubus_reconnect();
	if (!ub_conn)
		return null;
	let res = null;
	let conn_broken = false;
	try {
		res = (params != null) ? ub_conn.call(obj, method, params) : ub_conn.call(obj, method);
	} catch(e) {
		conn_broken = true;
	}
	if (res == null) {
		let err = null;
		try { err = ubus.error(true); } catch(e) {}
		let conn_failed = (ubus.STATUS_CONNECTION_FAILED != null) ? ubus.STATUS_CONNECTION_FAILED : 7;
		if (conn_broken || err == conn_failed) {
			if (ubus_reconnect()) {
				try {
					res = (params != null) ? ub_conn.call(obj, method, params) : ub_conn.call(obj, method);
				} catch(e) {
					res = null;
				}
			}
		}
	}
	return res;
}

function refresh_wan_and_sqm() {
	let req = cfg.wan_iface;
	let chosen = req;
	let st = null;

	if (!chosen || chosen == "auto") {
		let fallback_cand = null, fallback_st = null;
		for (let cand in ["wan", "wan2", "wan3", "wan4", "wan5"]) {
			let res = ubus_call_safe("network.interface." + cand, "status", null);
			if (res && res.up === true) {
				if (!fallback_cand) {
					fallback_cand = cand;
					fallback_st = res;
				}
				if (type(res["ipv4-address"]) == "array" && length(res["ipv4-address"]) > 0 && res["ipv4-address"][0].address) {
					chosen = cand;
					st = res;
					break;
				}
			}
		}
		if ((!chosen || chosen == "auto") && fallback_cand) {
			chosen = fallback_cand;
			st = fallback_st;
		}
		if (!chosen || chosen == "auto")
			chosen = "wan";
	} else {
		st = ubus_call_safe("network.interface." + chosen, "status", null);
	}

	let l3 = "", phys = "", wip = "", wup = 0, gw = "";
	let st_up = !!(st && st.up === true);
	if (st_up) {
		l3 = "" + (st.l3_device || st.device || "");
		if (type(st["ipv4-address"]) == "array" && length(st["ipv4-address"]) > 0)
			wip = "" + (st["ipv4-address"][0].address || "");
		wup = to_int(st.uptime, 0);
		if (type(st.route) == "array") {
			for (let r in st.route) {
				if (r && r.target == "0.0.0.0" && r.nexthop && r.nexthop != "0.0.0.0" && r.nexthop != "::") {
					gw = "" + r.nexthop;
					break;
				}
			}
		}
		if (!gw && type(st["ipv4-address"]) == "array" && length(st["ipv4-address"]) > 0 && st["ipv4-address"][0].ptpaddress)
			gw = "" + st["ipv4-address"][0].ptpaddress;
	}

	let cur = uci.cursor();
	let net_cfg = cur ? (cur.get_all("network", chosen) || {}) : {};
	let proto = "" + (net_cfg.proto || "unknown");
	let cfg_dev = "" + (net_cfg.device || net_cfg.ifname || "");
	if (st_up) {
		if (!l3)
			l3 = cfg_dev;
		phys = cfg_dev || l3;
		if (!gw) {
			let pr = (l3 ? default_route_from_proc(l3) : null) || default_route_from_proc(null);
			if (pr) {
				if (!l3) l3 = pr.dev;
				if (!phys) phys = pr.dev;
				gw = pr.gw;
			}
		}
	} else {
		let pr = default_route_from_proc(null);
		if (pr && pr.dev) {
			l3 = pr.dev;
			gw = pr.gw;
			let ap_up = trim(fs.readfile("/tmp/ark-ap-uplink") || "");
			if (ap_up != "" && fs.stat("/sys/class/net/" + ap_up) && read_sys_int("/sys/class/net/" + ap_up + "/carrier", 1) == 1)
				phys = ap_up;
			else
				phys = pr.dev;
			if (l3 == "br-lan") {
				chosen = "lan";
				cfg_dev = l3;
				let lan_cfg = cur ? (cur.get_all("network", "lan") || {}) : {};
				proto = "" + (lan_cfg.proto || proto);
				let lan_st = ubus_call_safe("network.interface.lan", "status", null);
				if (lan_st && lan_st.up === true) {
					if (type(lan_st["ipv4-address"]) == "array" && length(lan_st["ipv4-address"]) > 0)
						wip = "" + (lan_st["ipv4-address"][0].address || "");
					wup = to_int(lan_st.uptime, 0);
				}
				if (!gw && lan_cfg.gateway)
					gw = "" + lan_cfg.gateway;
			}
		} else {
			phys = cfg_dev;
		}
	}
	let dot_i = index(phys, ".");
	if (dot_i > 0) {
		let base = substr(phys, 0, dot_i);
		if (fs.stat("/sys/class/net/" + base))
			phys = base;
	}
	if (gw == "0.0.0.0" || gw == "::" || gw == "0:0:0:0:0:0:0:0")
		gw = "";

	let sdl = 0, sul = 0;
	let fallback_dl = 0, fallback_ul = 0, active_sqm_cnt = 0;
	if (cur) {
		cur.foreach("sqm", "queue", (q) => {
			if (("" + (q.enabled || "0")) != "1" || !q.interface)
				return;
			active_sqm_cnt++;
			let q_dl = to_int(q.download, 0);
			let q_ul = to_int(q.upload, 0);
			if (active_sqm_cnt == 1) {
				fallback_dl = q_dl;
				fallback_ul = q_ul;
			}
			// L3-P1-103: Casar q.interface com a WAN monitorada (evita falso LOCAL_BUFFERBLOAT em Multi-WAN)
			if (sdl == 0 && sul == 0 && (q.interface == l3 || q.interface == phys || q.interface == cfg_dev)) {
				sdl = q_dl;
				sul = q_ul;
			}
		});
		if (sdl == 0 && sul == 0 && active_sqm_cnt == 1 && !l3 && !phys && !cfg_dev) {
			sdl = fallback_dl;
			sul = fallback_ul;
		}
	}

	wan.iface = chosen;
	wan.l3_dev = l3;
	wan.phys_dev = phys;
	wan.cfg_dev = cfg_dev;
	wan.wan_ip = wip;
	wan.wan_uptime = wup;
	wan.gw_ip = gw;
	wan.wan_proto = proto;
	wan.sqm_dl = sdl;
	wan.sqm_ul = sul;
	last_wan_refresh_mono = clock(true)[0];
}

function estimate_ram_bytes() {
	let tot = 0;
	for (let dir in [RAM_DIR, STATE_DIR]) {
		let list = fs.lsdir(dir) || [];
		for (let name in list) {
			let st = fs.stat(dir + "/" + name);
			if (st && st.type == "file")
				tot += st.size;
		}
	}
	ram_bytes_est = tot;
}

function ensure_icmp_socket(dev) {
	let cur_idx = dev ? read_sys_int("/sys/class/net/" + dev + "/ifindex", 0) : 0;
	if (icmp_sock && icmp_bound_dev == dev && (!dev || (cur_idx > 0 && icmp_bound_ifindex == cur_idx)))
		return icmp_sock;
	if (icmp_sock) {
		try { icmp_sock.close(); } catch(e) {}
		icmp_sock = null;
		icmp_bound_dev = "";
		icmp_bound_ifindex = 0;
	}
	let s = socket.create(socket.AF_INET, socket.SOCK_RAW | socket.SOCK_NONBLOCK, 1);
	if (!s)
		return null;
	if (socket.SOL_SOCKET && socket.SO_RCVBUF) {
		try { s.setopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 262144); } catch(e) {}
	}
	if (dev) {
		let bound_ok = false;
		if (cur_idx > 0 && socket.SOL_SOCKET && socket.SO_BINDTODEVICE) {
			try { bound_ok = (s.setopt(socket.SOL_SOCKET, socket.SO_BINDTODEVICE, dev) === true); } catch(e) { bound_ok = false; }
		}
		if (!bound_ok) {
			try { s.close(); } catch(e) {}
			return null;
		}
	}
	icmp_sock = s;
	icmp_bound_dev = dev;
	icmp_bound_ifindex = cur_idx;
	return s;
}

function schedule_async_dns(host, now) {
	if (!valid_host(host))
		return;
	let inf = dns_inflight[host];
	if (inf && (now - inf.ts) < 5)
		return;
	let key = replace(host, /[^A-Za-z0-9._-]/g, "_");
	let out_path = STATE_DIR + "/dns_" + key + ".res";
	fs.unlink(out_path);
	let helper = 'let s=require("socket"), f=require("fs"); let a=s.addrinfo(ARGV[0], null, {family:s.AF_INET}); let ip=(a && length(a)>0) ? ((a[0].addr && a[0].addr.address) ? a[0].addr.address : (a[0].address || "")) : ""; if (ip) f.writefile(ARGV[1], ip + "\\n");';
	let finished = false;
	let kill_tm = null;
	let proc = uloop.process("/usr/bin/ucode", ["-e", helper, host, out_path], null, () => {
		finished = true;
		if (kill_tm) { try { kill_tm.cancel(); } catch(e) {} kill_tm = null; }
		delete dns_inflight[host];
		let raw = is_regular_file(out_path) ? trim(fs.readfile(out_path) || "") : "";
		fs.unlink(out_path);
		let tnow = time();
		if (raw && match(raw, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/)) {
			dns_cache[host] = { ip: raw, ts: tnow };
		} else {
			let prev = dns_cache[host];
			if (prev && prev.ip)
				dns_cache[host] = { ip: prev.ip, ts: tnow - 285 };
			else
				dns_cache[host] = { ip: null, ts: tnow };
		}
	});
	if (proc) {
		dns_inflight[host] = { ts: now, proc: proc };
		kill_tm = uloop.timer(2500, () => {
			kill_tm = null;
			if (!finished) {
				try { proc.terminate(); } catch(e) {}
				delete dns_inflight[host];
				let prev = dns_cache[host];
				if (!prev || !prev.ip)
					dns_cache[host] = { ip: null, ts: time() };
			}
		});
	}
}

function resolve_ipv4(host, now) {
	if (match(host, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/))
		return host;
	let c = dns_cache[host];
	if (c && c.ip && (now - c.ts) < 300)
		return c.ip;
	if (c && !c.ip && (now - c.ts) < 30)
		return null;
	if (!wan.wan_ip && !wan.gw_ip) {
		if (c && c.ip)
			return c.ip;
		dns_cache[host] = { ip: null, ts: now };
		return null;
	}
	if (uloop_active) {
		schedule_async_dns(host, now);
		return (c && c.ip) ? c.ip : null;
	}
	let addrs = socket.addrinfo(host, null, { family: socket.AF_INET });
	let resolved = (addrs && length(addrs) > 0)
		? ((addrs[0].addr && addrs[0].addr.address) ? addrs[0].addr.address : (addrs[0].address || null))
		: null;
	if (resolved) {
		dns_cache[host] = { ip: resolved, ts: now };
		return resolved;
	}
	if (c && c.ip) {
		dns_cache[host] = { ip: c.ip, ts: now - 285 };
		return c.ip;
	}
	dns_cache[host] = { ip: null, ts: now };
	return null;
}

function build_icmp_payload(t0, tick, idx) {
	let sc = (t0 && length(t0) >= 1) ? (t0[0] & 0xffff) : 0;
	let ns = (t0 && length(t0) >= 2) ? (t0[1] & 0xffffffff) : 0;
	return sprintf("ARKNW%04x%08x%02x%01x", sc, ns, tick & 0xff, idx & 0x0f);
}

function build_udp_payload(port, t0) {
	if (port == 53) {
		let tx = (t0[1] >> 8) & 65535;
		return chr((tx >> 8) & 255) + chr(tx & 255) +
			"\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00" +
			"\x0acloudflare\x03com\x00\x00\x01\x00\x01";
	}
	if (port == 123) {
		let z = "";
		for (let i = 0; i < 47; i++) z += "\x00";
		return "\x1b" + z;
	}
	if (port == 3478 || port == 19302)
		return "\x00\x01\x00\x00\x21\x12\xa4\x42ARKNETWTCH01";
	return "ARK_PROBE|" + t0[0] + "|" + t0[1];
}

function run_multi_probes(targets, bind_dev, now) {
	let n = length(targets);
	let results = [];
	for (let i = 0; i < n; i++) {
		push(results, {
			icmp_st: "SKIP", icmp_ms: 0.0, ttl: 0,
			udp_st: "SKIP", udp_ms: 0.0, udp_detail: "SKIP"
		});
	}

	let s_icmp = ensure_icmp_socket(bind_dev);
	if (s_icmp) {
		for (let k = 0; k < 512; k++) {
			let stale = s_icmp.recvmsg(512);
			if (!stale || !stale.data)
				break;
		}
	}

	let seq_stride = (n > 16) ? 32 : 16;
	let base_seq = (tick_count * seq_stride) & 0xffff;
	let icmp_pending = {};
	let icmp_wait = 0;
	let udp_socks = [];
	let udp_wait = 0;
	let t0 = clock(true);

	for (let i = 0; i < n; i++) {
		let t = targets[i];
		let ip = resolve_ipv4(t.host, now);
		let want_icmp = (t.eff_proto == "both" || t.eff_proto == "icmp");
		let want_udp = (t.eff_proto == "both" || t.eff_proto == "udp");

		if (want_icmp) {
			results[i].icmp_st = "DOWN";
			if (ip && s_icmp) {
				let seq = (base_seq + i) & 0xffff;
				let t_icmp_sent = clock(true);
				let h0 = chr(8) + chr(0) + chr(0) + chr(0) +
					chr((icmp_id >> 8) & 255) + chr(icmp_id & 255) +
					chr((seq >> 8) & 255) + chr(seq & 255) + build_icmp_payload(t_icmp_sent, tick_count, i);
				let ck = icmp_checksum(h0);
				let pkt = chr(8) + chr(0) + chr((ck >> 8) & 255) + chr(ck & 255) + substr(h0, 4);
				let sent = s_icmp.send(pkt, 0, { family: socket.AF_INET, address: ip, port: 0 });
				if (!sent || sent <= 0) {
					try { icmp_sock.close(); } catch(e) {}
					icmp_sock = null;
					icmp_bound_ifindex = 0;
					s_icmp = ensure_icmp_socket(bind_dev);
					if (s_icmp) {
						t_icmp_sent = clock(true);
						sent = s_icmp.send(pkt, 0, { family: socket.AF_INET, address: ip, port: 0 });
					}
				}
				if (sent && sent > 0) {
					icmp_pending[seq] = { idx: i, ip: ip, ts: t_icmp_sent };
					icmp_wait++;
				}
			}
		}

		if (want_udp) {
			results[i].udp_st = "DOWN";
			results[i].udp_detail = ip ? "TIMEOUT" : "DNS_ERR";
			if (ip) {
				let us = socket.create(socket.AF_INET, socket.SOCK_DGRAM | socket.SOCK_NONBLOCK);
				if (us) {
					if (bind_dev) {
						let u_bound = false;
						if (fs.stat("/sys/class/net/" + bind_dev) && socket.SOL_SOCKET && socket.SO_BINDTODEVICE) {
							try { u_bound = (us.setopt(socket.SOL_SOCKET, socket.SO_BINDTODEVICE, bind_dev) === true); } catch(e) { u_bound = false; }
						}
						if (!u_bound) {
							results[i].udp_detail = "BIND_ERR";
							try { us.close(); } catch(e) {}
							continue;
						}
					}
					if (us.connect({ family: socket.AF_INET, address: ip, port: t.port }) === true) {
						let t_udp_sent = clock(true);
						let sent = us.send(build_udp_payload(t.port, t_udp_sent));
						if (sent && sent > 0) {
							push(udp_socks, { idx: i, port: t.port, sock: us, done: false, t0: t_udp_sent });
							udp_wait++;
						} else {
							try { us.close(); } catch(e) {}
						}
					} else {
						results[i].udp_detail = "CONN_ERR";
						try { us.close(); } catch(e) {}
					}
				} else {
					results[i].udp_detail = "SOCK_ERR";
				}
			}
		}
	}

	while (icmp_wait > 0 || udp_wait > 0) {
		let now_c = clock(true);
		let el = ((now_c[0] - t0[0]) * 1000.0) + ((now_c[1] - t0[1]) / 1000000.0);
		if (el >= 900.0)
			break;
		let rem = int(900.0 - el);
		if (rem < 1)
			rem = 1;

		let specs = [];
		let spec_map = [];
		if (icmp_wait > 0 && s_icmp) {
			push(specs, [s_icmp, socket.POLLIN]);
			push(spec_map, { kind: "icmp" });
		}
		for (let u in udp_socks) {
			if (!u.done) {
				push(specs, [u.sock, socket.POLLIN | socket.POLLERR]);
				push(spec_map, { kind: "udp", u: u });
			}
		}
		if (length(specs) == 0)
			break;

		let evs = socket.poll(rem, ...specs);
		let tr = clock(true);
		let rtt = ((tr[0] - t0[0]) * 1000.0) + ((tr[1] - t0[1]) / 1000000.0);
		if (!evs) {
			let poll_err = socket.error(true);
			if (poll_err == 4 && rtt < 900.0)
				continue;
			break;
		}
		if (length(evs) == 0)
			break;

		let any_ready = false;
		for (let si = 0; si < length(evs); si++) {
			let rev = evs[si][1];
			if (!rev)
				continue;
			any_ready = true;
			let meta = spec_map[si];
			if (meta.kind == "icmp") {
				if (rev & (socket.POLLERR | socket.POLLHUP | socket.POLLNVAL)) {
					try { icmp_sock.close(); } catch(e) {}
					icmp_sock = null;
					icmp_bound_ifindex = 0;
					s_icmp = null;
					icmp_wait = 0;
					continue;
				}
				while (icmp_wait > 0) {
					let msg = s_icmp.recvmsg(512);
					if (!msg || !msg.data)
						break;
					let d = msg.data;
					if (length(d) < 28)
						continue;
					let ihl = (ord(d, 0) & 0x0f) * 4;
					if (length(d) < ihl + 8)
						continue;
					if (ord(d, ihl) != 0)
						continue;
					let rid = (ord(d, ihl + 4) << 8) | ord(d, ihl + 5);
					let rseq = (ord(d, ihl + 6) << 8) | ord(d, ihl + 7);
					if (rid == icmp_id && icmp_pending[rseq] != null) {
						let pe = icmp_pending[rseq];
						if (msg.address && msg.address.address && pe.ip && msg.address.address != pe.ip)
							continue;
						delete icmp_pending[rseq];
						icmp_wait--;
						let i_rtt = ((tr[0] - pe.ts[0]) * 1000.0) + ((tr[1] - pe.ts[1]) / 1000000.0);
						results[pe.idx].icmp_st = "OK";
						results[pe.idx].icmp_ms = (i_rtt < 0.1) ? 0.1 : i_rtt;
						results[pe.idx].ttl = ord(d, 8);
					}
				}
			} else {
				let u = meta.u;
				if (u.done)
					continue;
				// L3-P1-101: Tratar POLLNVAL imediatamente sem busy-spin em socket invalido
				if (rev & socket.POLLNVAL) {
					u.done = true;
					udp_wait--;
					try { u.sock.close(); } catch(e) {}
					continue;
				}
				let resp = u.sock.recv(512);
				let u_el = ((tr[0] - u.t0[0]) * 1000.0) + ((tr[1] - u.t0[1]) / 1000000.0);
				let u_rtt = (u_el < 0.2) ? 0.2 : u_el;
				if (resp && length(resp) > 0) {
					let det = "OK";
					if (u.port == 53 && length(resp) >= 4) {
						let rcode = ord(resp, 3) & 15;
						if (rcode == 2 || rcode == 5)
							det = "SERVER_ERR";
					}
					results[u.idx].udp_st = "OK";
					results[u.idx].udp_ms = u_rtt;
					results[u.idx].udp_detail = det;
					u.done = true;
					udp_wait--;
					try { u.sock.close(); } catch(e) {}
				} else {
					let err = u.sock.error();
					let err_s = err ? ("" + err) : "";
					if (index(err_s, "refused") >= 0 || index(err_s, "ECONNREFUSED") >= 0) {
						results[u.idx].udp_st = "OK";
						results[u.idx].udp_ms = u_rtt;
						results[u.idx].udp_detail = "ICMP_UNREACH";
						u.done = true;
						udp_wait--;
						try { u.sock.close(); } catch(e) {}
					} else if (rev & (socket.POLLERR | socket.POLLHUP | socket.POLLNVAL)) {
						u.done = true;
						udp_wait--;
						try { u.sock.close(); } catch(e) {}
					}
				}
			}
		}
		if (!any_ready)
			break;
	}

	for (let u in udp_socks) {
		if (!u.done) {
			u.done = true;
			try { u.sock.close(); } catch(e) {}
		}
	}
	return results;
}

function get_target_state(tkey) {
	if (target_states[tkey])
		return target_states[tkey];
	let st = {
		total: 0, icmp_ok: 0, icmp_fail: 0, udp_ok: 0, udp_fail: 0,
		streak: 0, max_streak: 0, last_rtt: 0.0, jit: 0.0,
		last_ttl: 0, ttl_shifts: 0, sum_rtt: 0.0, rwin: "", win: []
	};
	let raw = fs.readfile(STATE_DIR + "/t_" + tkey + ".state");
	if (raw) {
		let f = split(trim(raw), "|");
		if (length(f) >= 12) {
			st.total = to_int(f[0], 0);
			st.icmp_ok = to_int(f[1], 0);
			st.icmp_fail = to_int(f[2], 0);
			st.udp_ok = to_int(f[3], 0);
			st.udp_fail = to_int(f[4], 0);
			st.streak = to_int(f[5], 0);
			st.max_streak = to_int(f[6], 0);
			st.last_rtt = to_num(f[7]);
			st.jit = to_num(f[8]);
			st.last_ttl = to_int(f[9], 0);
			st.ttl_shifts = to_int(f[10], 0);
			st.sum_rtt = to_num(f[11]);
			let rw = (length(f) >= 13) ? f[12] : "";
			st.rwin = match(rw, /^[0123]*$/) ? rw : "";
		}
	}
	let wraw = fs.readfile(STATE_DIR + "/t_" + tkey + ".win");
	if (wraw) {
		for (let line in split(trim(wraw), "\n")) {
			if (line != "")
				push(st.win, to_num(line));
		}
		if (length(st.win) > 30)
			st.win = slice(st.win, -30);
	}
	target_states[tkey] = st;
	return st;
}

function calc_p95(win_arr, new_val) {
	push(win_arr, new_val);
	if (length(win_arr) > 30)
		shift(win_arr);
	let n = length(win_arr);
	if (n == 0)
		return "0.0";
	let cp = slice(win_arr, 0);
	sort(cp, (a, b) => (a < b ? -1 : (a > b ? 1 : 0)));
	let idx = int(n * 0.95);
	if (idx < 1) idx = 1;
	if (idx > n) idx = n;
	return sprintf("%.1f", cp[idx - 1]);
}

function append_minute_ram(now, code, i1, ud, jt, ls, i2) {
	let bucket = int(now / 60) * 60;
	let i1_n = to_num(i1), ud_n = to_num(ud), jt_n = to_num(jt), ls_n = to_num(ls), i2_n = to_num(i2);

	if (cur_min && cur_min.bucket == bucket) {
		let pc = (cur_min.cnt > 0) ? cur_min.cnt : 1;
		let pd = cur_min.drp;
		let nc = pc + 1;
		let nd = pd + ((ls_n > 0) ? 1 : 0);
		let w_code = (sev_rank(code) >= sev_rank(cur_min.code)) ? code : cur_min.code;
		let ok_prev = (pc - pd > 0) ? (pc - pd) : 1;

		let ai1 = cur_min.i1;
		if (i1_n > 0)
			ai1 = (cur_min.i1 > 0) ? ((cur_min.i1 * ok_prev + i1_n) / (ok_prev + 1)) : i1_n;
		let ai2 = cur_min.i2;
		if (i2_n > 0)
			ai2 = (cur_min.i2 > 0) ? ((cur_min.i2 * ok_prev + i2_n) / (ok_prev + 1)) : i2_n;
		let aud = cur_min.ud;
		if (ud_n > 0)
			aud = (cur_min.ud > 0) ? ((cur_min.ud * ok_prev + ud_n) / (ok_prev + 1)) : ud_n;

		let mjt = (jt_n > cur_min.jt) ? jt_n : cur_min.jt;
		let als = (cur_min.ls * pc + ls_n) / nc;

		cur_min.code = w_code;
		cur_min.i1 = ai1;
		cur_min.ud = aud;
		cur_min.jt = mjt;
		cur_min.ls = als;
		cur_min.i2 = ai2;
		cur_min.cnt = nc;
		cur_min.drp = nd;

		let row = sprintf("%d,%s,%.1f,%.1f,%.1f,%.1f,%.1f,%d,%d",
			bucket, w_code, ai1, aud, mjt, als, ai2, nc, nd);
		if (length(minute_rows) > 0)
			minute_rows[length(minute_rows) - 1] = row;
		else
			push(minute_rows, row);
	} else {
		let drp = (ls_n > 0) ? 1 : 0;
		cur_min = {
			bucket: bucket, code: code, i1: i1_n, ud: ud_n,
			jt: jt_n, ls: ls_n, i2: i2_n, cnt: 1, drp: drp
		};
		push(minute_rows, sprintf("%d,%s,%.1f,%.1f,%.1f,%.1f,%.1f,1,%d",
			bucket, code, i1_n, ud_n, jt_n, ls_n, i2_n, drp));
		if (length(minute_rows) > tier.min_max)
			minute_rows = slice(minute_rows, -tier.min_max);
	}
}

function write_status_json(now, running, completed, verdict_code, verdict_text, wan_rx_s, wan_tx_s, targets_json, trace_hint) {
	let rem_sec = 0;
	if (running && cfg.stop_at > 0) {
		rem_sec = cfg.stop_at - now;
		if (rem_sec < 0) rem_sec = 0;
	}

	let total_incidents = length(events_rows);
	let open_ev_json = "";
	if (open_inc) {
		let odur = now - open_inc.start_ts + 1;
		open_ev_json = format_incident_json({
			start_ts: open_inc.start_ts,
			end_ts: now,
			dur: odur,
			code: open_inc.code,
			aff: open_inc.aff,
			proto: open_inc.proto,
			loss: open_inc.loss,
			peak: open_inc.peak,
			jit: open_inc.jit,
			wan: open_inc.wan,
			sum: open_inc.sum,
			tr: open_inc.tr
		}, true);
		total_incidents++;
	}

	let ev_combined = "";
	if (open_ev_json != "" && closed_events_json != "")
		ev_combined = open_ev_json + "," + closed_events_json;
	else
		ev_combined = open_ev_json + closed_events_json;

	let out =
		"{\n" +
		"  \"enabled\": " + jbool(cfg.enabled) + ",\n" +
		"  \"running\": " + (running ? "true" : "false") + ",\n" +
		"  \"completed\": " + (completed ? "true" : "false") + ",\n" +
		"  \"timestamp\": " + now + ",\n" +
		"  \"mode\": " + jstr(cfg.mode) + ",\n" +
		"  \"duration_value\": " + cfg.duration_value + ",\n" +
		"  \"interval_sec\": 1,\n" +
		"  \"probe_mode\": " + jstr(cfg.probe_mode) + ",\n" +
		"  \"wan_iface\": " + jstr(wan.iface) + ",\n" +
		"  \"auto_gateway\": " + jbool(cfg.auto_gateway) + ",\n" +
		"  \"on_drop_traceroute\": " + jbool(cfg.on_drop_traceroute) + ",\n" +
		"  \"storage_policy\": " + jstr(cfg.storage_policy) + ",\n" +
		"  \"started_at\": " + cfg.started_at + ",\n" +
		"  \"stop_at\": " + cfg.stop_at + ",\n" +
		"  \"remaining_sec\": " + rem_sec + ",\n" +
		"  \"targets_raw\": " + jstr(cfg.targets) + ",\n" +
		"  \"hardware\": {\n" +
		"    \"tier\": " + jstr(tier.tier) + ",\n" +
		"    \"label\": " + jstr(tier.label) + ",\n" +
		"    \"persist_dir\": " + jstr(tier.persist_dir) + ",\n" +
		"    \"can_persist\": " + jbool(tier.can_persist) + ",\n" +
		"    \"mem_kb\": " + tier.mem_kb + ",\n" +
		"    \"overlay_kb\": " + tier.overlay_kb + ",\n" +
		"    \"ram_bytes\": " + ram_bytes_est + ",\n" +
		"    \"fine_max\": " + tier.fine_max + ",\n" +
		"    \"minute_max\": " + tier.min_max + ",\n" +
		"    \"events_max\": " + tier.evt_max + "\n" +
		"  },\n" +
		"  \"verdict\": {\n" +
		"    \"code\": " + jstr(verdict_code) + ",\n" +
		"    \"text\": " + jstr(verdict_text) + ",\n" +
		"    \"wan_rx_mbps\": " + wan_rx_s + ",\n" +
		"    \"wan_tx_mbps\": " + wan_tx_s + ",\n" +
		"    \"trace_hint\": " + jstr(trace_hint) + "\n" +
		"  },\n" +
		"  \"summary\": {\n" +
		"    \"total_samples\": " + length(fine_rows) + ",\n" +
		"    \"total_incidents\": " + total_incidents + ",\n" +
		"    \"worst_gap_sec\": " + global_stats.worst_gap + ",\n" +
		"    \"avg_jitter_ms\": " + global_stats.avg_jit + "\n" +
		"  },\n" +
		"  \"targets\": [" + targets_json + "],\n" +
		"  \"incidents\": [" + ev_combined + "]\n" +
		"}\n";

	atomic_write(RAM_DIR + "/status.json", out);
}

function write_open_incident_file() {
	let p = STATE_DIR + "/open_incident.state";
	if (!open_inc) {
		fs.unlink(p);
		return;
	}
	let line = sprintf("%d|%d|%s|%s|%s|%s|%s|%s|%s|%s|%s\n",
		open_inc.start_ts, open_inc.last_ts, open_inc.code, open_inc.aff,
		open_inc.proto, "" + open_inc.loss, "" + open_inc.peak, "" + open_inc.jit,
		open_inc.wan, open_inc.sum, open_inc.tr);
	fs.writefile(p, line);
}

function flush_ram_to_tmpfs(write_stamp) {
	ensure_dir(RAM_DIR);
	ensure_dir(STATE_DIR);

	if (length(fine_rows) > 0)
		atomic_write(RAM_DIR + "/fine.csv", join("\n", fine_rows) + "\n");
	if (length(minute_rows) > 0)
		atomic_write(RAM_DIR + "/minute.csv", join("\n", minute_rows) + "\n");
	if (dirty_events || (length(events_rows) > 0 && !fs.stat(RAM_DIR + "/events.tsv"))) {
		if (length(events_rows) > 0)
			atomic_write(RAM_DIR + "/events.tsv", join("\n", events_rows) + "\n");
		dirty_events = false;
	}

	write_open_incident_file();
	fs.writefile(STATE_DIR + "/global.stats", sprintf("%d|%s\n", global_stats.worst_gap, global_stats.avg_jit));

	if (prev_wan) {
		fs.writefile(STATE_DIR + "/wan.prev", sprintf("%d|%d|%d|%s|%d|%d|%d\n",
			prev_wan.ts, prev_wan.rx, prev_wan.tx, prev_wan.ip,
			prev_wan.chg, prev_wan.crc, prev_wan.up));
	}

	for (let tkey in keys(target_states)) {
		let s = target_states[tkey];
		fs.writefile(STATE_DIR + "/t_" + tkey + ".state", sprintf(
			"%d|%d|%d|%d|%d|%d|%d|%.2f|%.2f|%d|%d|%.2f|%s\n",
			s.total, s.icmp_ok, s.icmp_fail, s.udp_ok, s.udp_fail,
			s.streak, s.max_streak, s.last_rtt, s.jit,
			s.last_ttl, s.ttl_shifts, s.sum_rtt, s.rwin
		));
		if (length(s.win) > 0) {
			let wl = [];
			for (let wv in s.win)
				push(wl, sprintf("%.1f", wv));
			fs.writefile(STATE_DIR + "/t_" + tkey + ".win", join("\n", wl) + "\n");
		}
	}

	dirty_ram = false;
	estimate_ram_bytes();
	if (write_stamp)
		fs.writefile(STATE_DIR + "/flush.stamp", "" + time() + "\n");
}

function bootstrap_from_tmpfs() {
	ensure_dir(RAM_DIR);
	ensure_dir(STATE_DIR);

	if (!fs.stat(RAM_DIR + "/minute.csv")) {
		system('/bin/sh -c ". /usr/lib/ark/common.sh; . /usr/lib/ark/logging.sh; . /usr/lib/ark/validation.sh; . /usr/lib/ark/modules/netwatch.sh; netwatch_restore_persist >/dev/null 2>&1 || true"');
	}

	let fraw = is_regular_file(RAM_DIR + "/fine.csv") ? fs.readfile(RAM_DIR + "/fine.csv") : null;
	if (fraw) {
		fine_rows = filter(split(trim(fraw), "\n"), (l) => length(l) > 0);
		if (length(fine_rows) > tier.fine_max)
			fine_rows = slice(fine_rows, -tier.fine_max);
	}

	let mraw = is_regular_file(RAM_DIR + "/minute.csv") ? fs.readfile(RAM_DIR + "/minute.csv") : null;
	if (mraw) {
		minute_rows = filter(split(trim(mraw), "\n"), (l) => length(l) > 0);
		if (length(minute_rows) > tier.min_max)
			minute_rows = slice(minute_rows, -tier.min_max);
		if (length(minute_rows) > 0) {
			let lf = split(minute_rows[length(minute_rows) - 1], ",");
			if (length(lf) >= 7) {
				let cnt = (length(lf) >= 8 && to_int(lf[7], 0) > 0) ? to_int(lf[7], 1) : 1;
				let drp = (length(lf) >= 9) ? to_int(lf[8], 0) : ((to_num(lf[5]) > 0) ? 1 : 0);
				cur_min = {
					bucket: to_int(lf[0], 0), code: lf[1] || "HEALTHY",
					i1: to_num(lf[2]), ud: to_num(lf[3]), jt: to_num(lf[4]),
					ls: to_num(lf[5]), i2: to_num(lf[6]), cnt: cnt, drp: drp
				};
			}
		}
	}

	let eraw = is_regular_file(RAM_DIR + "/events.tsv") ? fs.readfile(RAM_DIR + "/events.tsv") : null;
	if (eraw) {
		events_rows = filter(split(trim(eraw), "\n"), (l) => length(l) > 0);
		if (length(events_rows) > tier.evt_max)
			events_rows = slice(events_rows, -tier.evt_max);
		rebuild_closed_events_json();
	}

	let gs = fs.readfile(STATE_DIR + "/global.stats");
	if (gs) {
		let gf = split(trim(gs), "|");
		if (length(gf) >= 2) {
			global_stats.worst_gap = to_int(gf[0], 0);
			global_stats.avg_jit = gf[1] || "0.0";
		}
	}

	let wp = fs.readfile(STATE_DIR + "/wan.prev");
	if (wp) {
		let wf = split(trim(wp), "|");
		if (length(wf) >= 7) {
			prev_wan = {
				ts: to_int(wf[0], 0), rx: to_int(wf[1], 0), tx: to_int(wf[2], 0),
				ip: wf[3] || "", chg: to_int(wf[4], 0), crc: to_int(wf[5], 0), up: to_int(wf[6], 0)
			};
		}
	}

	let oi = fs.readfile(STATE_DIR + "/open_incident.state");
	if (oi) {
		let of = split(trim(oi), "|");
		if (length(of) >= 10) {
			open_inc = {
				start_ts: to_int(of[0], 0), last_ts: to_int(of[1], 0),
				code: of[2] || "", aff: of[3] || "", proto: of[4] || "",
				loss: to_int(of[5], 0), peak: to_num(of[6]), jit: to_num(of[7]),
				wan: of[8] || "", sum: of[9] || "", tr: (length(of) >= 11 ? of[10] : "")
			};
		}
	}

	let lt_raw = fs.readfile(RAM_DIR + "/last_trace.txt");
	if (lt_raw)
		trace_hint_cache = trim(lt_raw);
	let lt_ts = fs.readfile(STATE_DIR + "/last_trace.ts");
	if (lt_ts)
		last_trace_ts = to_int(trim(lt_ts), 0);
	estimate_ram_bytes();
}

function spawn_ondrop_trace(host, bind_dev) {
	if (!valid_host(host))
		return;
	let cmd = sprintf(
		'. /usr/lib/ark/common.sh; . /usr/lib/ark/logging.sh; . /usr/lib/ark/validation.sh; . /usr/lib/ark/modules/netwatch.sh; _netwatch_run_ondrop_trace %s %s %s >/dev/null 2>&1 || true',
		"'" + replace(host, /'/g, "") + "'",
		"'" + replace(bind_dev || "", /'/g, "") + "'",
		"'" + RAM_DIR + "'"
	);
	uloop.process("/bin/sh", ["-c", cmd], null, () => {
		let tr = fs.readfile(RAM_DIR + "/last_trace.txt");
		if (tr)
			trace_hint_cache = trim(tr);
	});
}

function spawn_persist_flush_async() {
	flush_ram_to_tmpfs(false);
	uloop.process("/bin/sh", ["-c",
		'ARK_NETWATCH_SKIP_SYNC=1; export ARK_NETWATCH_SKIP_SYNC; . /usr/lib/ark/common.sh; . /usr/lib/ark/logging.sh; . /usr/lib/ark/validation.sh; . /usr/lib/ark/modules/netwatch.sh; netwatch_flush_persist --no-sync >/dev/null 2>&1 || true'
	], null, () => {});
}

function graceful_shutdown() {
	if (shutting_down)
		return;
	shutting_down = true;
	if (tick_timer) {
		try { tick_timer.cancel(); } catch(e) {}
		tick_timer = null;
	}
	flush_ram_to_tmpfs(false);
	system('/bin/sh -c "ARK_NETWATCH_SKIP_SYNC=1; export ARK_NETWATCH_SKIP_SYNC; . /usr/lib/ark/common.sh; . /usr/lib/ark/logging.sh; . /usr/lib/ark/validation.sh; . /usr/lib/ark/modules/netwatch.sh; netwatch_flush_persist --no-sync >/dev/null 2>&1 || true"');
	if (icmp_sock) {
		try { icmp_sock.close(); } catch(e) {}
		icmp_sock = null;
	}
	if (ub_conn) {
		try { ub_conn.disconnect(); } catch(e) {}
		ub_conn = null;
	}
	fs.unlink(PID_FILE);
	uloop.end();
}

function apply_pending_clear(now_ts) {
	fs.unlink(STATE_DIR + "/clear.req");
	fine_rows = [];
	minute_rows = [];
	cur_min = null;
	events_rows = [];
	closed_events_json = "";
	target_states = {};
	open_inc = null;
	global_stats = { worst_gap: 0, avg_jit: "0.0" };
	trace_hint_cache = "";
	dirty_ram = false;
	dirty_events = false;
	for (let fn in ["fine.csv", "minute.csv", "events.tsv", "last_trace.txt"])
		fs.unlink(RAM_DIR + "/" + fn);
	for (let sn in (fs.lsdir(STATE_DIR) || [])) {
		if (sn == "." || sn == ".." || sn == "clear.req") continue;
		fs.unlink(STATE_DIR + "/" + sn);
	}
	estimate_ram_bytes();
	write_status_json(now_ts, true, false, "IDLE", "Aguardando início ou primeira sonda", "0.00", "0.00", "", "");
}

let collect_tick = null;

function schedule_next_tick(t_start) {
	if (shutting_down)
		return;
	let t_end = clock(true);
	let el_ms = int(((t_end[0] - t_start[0]) * 1000.0) + ((t_end[1] - t_start[1]) / 1000000.0));
	let wait_ms = 1000 - el_ms;
	if (wait_ms < 50)
		wait_ms = 50;
	if (!tick_timer)
		tick_timer = uloop.timer(wait_ms, collect_tick);
	else
		tick_timer.set(wait_ms);
}

collect_tick = function() {
	if (shutting_down)
		return;
	let t_start = clock(true);
	let now = time();

	if (fs.stat(STATE_DIR + "/clear.req"))
		apply_pending_clear(now);

	if ((tick_count % 5) == 0) {
		load_config();
		if (cfg.enabled != "1") {
			graceful_shutdown();
			return;
		}
	}
	if ((tick_count % 10) == 0 || !wan.l3_dev || (!wan.wan_ip && !wan.gw_ip)) {
		detect_storage_tier();
		refresh_wan_and_sqm();
		estimate_ram_bytes();
	}

	let sys_up = t_start[0];
	if ((!wan.l3_dev || (!wan.wan_ip && !wan.gw_ip)) && sys_up < 90 && length(fine_rows) == 0 && !prev_wan) {
		if (!fs.stat(RAM_DIR + "/status.json")) {
			write_status_json(now, true, false, "IDLE",
				"Aguardando conexão inicial da WAN (PPPoE/DHCP) pós-boot...",
				"0.00", "0.00", "", trace_hint_cache);
		}
		tick_count++;
		schedule_next_tick(t_start);
		return;
	}

	// Read WAN counters directly from sysfs (0 forks).
	// When ark_hybrid_ft is active, offloaded ingress flows bypass pppoe-wan/eth1.100 RX counters,
	// so compensate using the underlying L2 root device rx_bytes minus PPPoE/VLAN framing overhead.
	let l3_rx = read_sys_int("/sys/class/net/" + wan.l3_dev + "/statistics/rx_bytes", 0);
	let rx_bytes = l3_rx;
	let rx_src = "l3";
	let is_pppoe_wan = (wan.wan_proto == "pppoe" || substr(wan.l3_dev, 0, 6) == "pppoe-");
	if (wan.phys_dev && wan.phys_dev != wan.l3_dev && fs.stat("/tmp/ark-hybrid-offload.nft") &&
	    !fs.stat("/tmp/ark-hybrid-sfo-post-ifb.active") &&
	    fs.stat("/sys/class/net/" + wan.phys_dev + "/statistics/rx_bytes")) {
		let p_rx = read_sys_int("/sys/class/net/" + wan.phys_dev + "/statistics/rx_bytes", 0);
		let p_pkts = read_sys_int("/sys/class/net/" + wan.phys_dev + "/statistics/rx_packets", 0);
		let ovh = (is_pppoe_wan ? 8 : 0) + (index("" + (wan.cfg_dev || ""), ".") > 0 ? 4 : 0);
		let adj_rx = p_rx - (p_pkts * ovh);
		if (adj_rx < 0) adj_rx = 0;
		rx_bytes = (adj_rx > l3_rx) ? adj_rx : l3_rx;
		rx_src = "phys";
	}
	let tx_bytes = read_sys_int("/sys/class/net/" + wan.l3_dev + "/statistics/tx_bytes", 0);
	let car = read_sys_int("/sys/class/net/" + wan.phys_dev + "/carrier", 1);
	let car_chg = read_sys_int("/sys/class/net/" + wan.phys_dev + "/carrier_changes", 0);
	let crc_err = read_sys_int("/sys/class/net/" + wan.phys_dev + "/statistics/rx_crc_errors", 0);

	let drx = 0, dtx = 0, wdt = 0;
	let pppoe_reset = false, phy_flap = false;
	if (prev_wan) {
		let dt = now - prev_wan.ts;
		if (dt >= 1 && dt <= 60 && tx_bytes >= prev_wan.tx) {
			wdt = dt;
			dtx = tx_bytes - prev_wan.tx;
			if ((prev_wan.rx_src || "l3") == rx_src && rx_bytes >= prev_wan.rx)
				drx = rx_bytes - prev_wan.rx;
		}
		let is_pppoe = is_pppoe_wan;
		if (is_pppoe) {
			if (prev_wan.ip != "" && wan.wan_ip != "" && prev_wan.ip != wan.wan_ip)
				pppoe_reset = true;
			if (prev_wan.up >= 30 && wan.wan_uptime < 15)
				pppoe_reset = true;
		}
		if (car_chg > prev_wan.chg || crc_err > prev_wan.crc)
			phy_flap = true;
	}
	if (car == 0)
		phy_flap = true;
	prev_wan = {
		ts: now, rx: rx_bytes, tx: tx_bytes, rx_src: rx_src, ip: wan.wan_ip,
		chg: car_chg, crc: crc_err, up: wan.wan_uptime
	};

	let rx_mbps = (wdt > 0) ? ((drx * 8.0) / (wdt * 1000000.0)) : 0.0;
	let tx_mbps = (wdt > 0) ? ((dtx * 8.0) / (wdt * 1000000.0)) : 0.0;
	let wan_rx_s = sprintf("%.2f", rx_mbps);
	let wan_tx_s = sprintf("%.2f", tx_mbps);
	let wan_sat = false;
	if (wan.sqm_dl > 0 && (rx_mbps * 1000.0) >= (wan.sqm_dl * 0.80)) wan_sat = true;
	else if (wan.sqm_ul > 0 && (tx_mbps * 1000.0) >= (wan.sqm_ul * 0.80)) wan_sat = true;
	else if (wan.sqm_dl == 0 && (rx_mbps >= 150.0 || tx_mbps >= 150.0)) wan_sat = true;

	// Build target list
	let targets = [];
	let seen_gw = false;
	for (let entry in split(cfg.targets, ";")) {
		if (!entry) continue;
		let p = split(entry, "|");
		let h = trim(p[0] || "");
		if (!valid_host(h)) continue;
		let lbl = p[1] || h;
		let proto = p[2] || "both";
		let port = to_int(p[3], 53);
		if (port < 1 || port > 65535) port = 53;
		let eff = (cfg.probe_mode == "icmp") ? "icmp" : proto;
		if (wan.gw_ip != "" && h == wan.gw_ip) seen_gw = true;
		push(targets, { host: h, label: lbl, proto: proto, eff_proto: eff, port: port });
	}
	if (cfg.auto_gateway == "1" && wan.gw_ip != "" && valid_host(wan.gw_ip) && !seen_gw) {
		push(targets, { host: wan.gw_ip, label: "Gateway / ONT", proto: "icmp", eff_proto: "icmp", port: 53 });
	}

	let probes;
	if (!wan.l3_dev && !wan.wan_ip && !wan.gw_ip) {
		probes = [];
		for (let i = 0; i < length(targets); i++) {
			let eff = targets[i].eff_proto;
			push(probes, {
				icmp_st: (eff == "both" || eff == "icmp") ? "DOWN" : "SKIP",
				icmp_ms: 0.0,
				ttl: 0,
				udp_st: (eff == "both" || eff == "udp") ? "DOWN" : "SKIP",
				udp_ms: 0.0,
				udp_detail: (eff == "both" || eff == "udp") ? "WAN_DOWN" : "SKIP"
			});
		}
	} else {
		probes = run_multi_probes(targets, wan.l3_dev, now);
	}

	let any_issue = false, gw_down = false, udp_only_issue = false, route_shift_tick = false;
	let anchor_total = 0, anchor_down = 0, custom_down = 0;
	let ext_count = 0, ext_loss_sum = 0, t_count = 0, t_loss_sum = 0;
	let t_jit_sum = 0.0, tick_peak_ms = 0.0, tick_max_jit = 0.0;
	let affected_arr = [], proto_affected = "";
	let udp_affected_arr = [], udp_proto_affected = "";
	let primary_icmp = "0.0", secondary_icmp = "0.0", primary_udp = "0.0", primary_jit = "0.0";
	let t_items = [];

	for (let i = 0; i < length(targets); i++) {
		let t = targets[i];
		let pr = probes[i];
		let is_gw = (wan.gw_ip != "" && t.host == wan.gw_ip);
		let is_anchor = (!is_gw && ANCHOR_HOSTS[t.host] === true);
		let tkey = target_key(t.host, t.port);
		let st = get_target_state(tkey);
		st.total++;

		let tick_failed = false;
		if (t.eff_proto == "both" || t.eff_proto == "icmp") {
			if (pr.icmp_st == "OK") {
				st.icmp_ok++;
				if (pr.ttl > 0 && st.last_ttl > 0) {
					let td = pr.ttl - st.last_ttl;
					if (td < 0) td = -td;
					if (td >= 2) {
						st.ttl_shifts++;
						route_shift_tick = true;
					}
				}
				if (pr.ttl > 0) st.last_ttl = pr.ttl;
			} else {
				st.icmp_fail++;
				tick_failed = true;
			}
		}

		if (t.eff_proto == "both" || t.eff_proto == "udp") {
			if (pr.udp_st == "OK") {
				st.udp_ok++;
			} else {
				st.udp_fail++;
				if (t.eff_proto == "udp") {
					tick_failed = true;
				} else if (pr.icmp_st == "OK") {
					udp_only_issue = true;
					any_issue = true;
					push(udp_affected_arr, t.label);
					if (udp_proto_affected == "")
						udp_proto_affected = "UDP:" + t.port;
				}
			}
		}

		if (tick_failed) {
			st.streak++;
			if (st.streak > st.max_streak) st.max_streak = st.streak;
			any_issue = true;
			push(affected_arr, t.label);
			if (proto_affected == "")
				proto_affected = uc(t.eff_proto);
			if (is_gw) gw_down = true;
			if (is_anchor) { anchor_total++; anchor_down++; }
			else if (!is_gw) custom_down++;
		} else {
			st.streak = 0;
			if (is_anchor) anchor_total++;
		}

		let ref_ms = (t.eff_proto == "udp") ? pr.udp_ms : pr.icmp_ms;
		if (t.eff_proto != "udp" && pr.icmp_st == "OK") {
			if (st.icmp_ok > 1) {
				let d = pr.icmp_ms - st.last_rtt;
				if (d < 0) d = -d;
				st.jit = st.jit + (d - st.jit) / 16.0;
			}
			st.last_rtt = pr.icmp_ms;
			st.sum_rtt += pr.icmp_ms;
		} else if (t.eff_proto == "udp" && pr.udp_st == "OK") {
			if (st.udp_ok > 1) {
				let d = pr.udp_ms - st.last_rtt;
				if (d < 0) d = -d;
				st.jit = st.jit + (d - st.jit) / 16.0;
			}
			st.last_rtt = pr.udp_ms;
			st.sum_rtt += pr.udp_ms;
		}

		let itot = st.icmp_ok + st.icmp_fail;
		let icmp_loss_s = (itot > 0) ? sprintf("%.1f", (st.icmp_fail * 100.0) / itot) : "0";
		let utot = st.udp_ok + st.udp_fail;
		let udp_loss_s = (utot > 0) ? sprintf("%.1f", (st.udp_fail * 100.0) / utot) : "0";
		let is_high_lat = (!tick_failed && (ref_ms >= 120.0 || st.jit >= 25.0));

		if (ref_ms > tick_peak_ms) tick_peak_ms = ref_ms;
		if (pr.udp_ms > tick_peak_ms) tick_peak_ms = pr.udp_ms;
		if (st.jit > tick_max_jit) tick_max_jit = st.jit;
		t_jit_sum += st.jit;

		let r_ch = "0";
		if (tick_failed && pr.udp_st == "DOWN") r_ch = "3";
		else if (tick_failed) r_ch = "1";
		else if (pr.udp_st == "DOWN") r_ch = "2";
		st.rwin += r_ch;
		if (length(st.rwin) > 60)
			st.rwin = substr(st.rwin, length(st.rwin) - 60);
		let r_n = length(st.rwin);
		let r_drops = 0;
		for (let ri = 0; ri < r_n; ri++) {
			if (substr(st.rwin, ri, 1) != "0")
				r_drops++;
		}
		let r_pct_s = (r_n > 0) ? sprintf("%.1f", (r_drops * 100.0) / r_n) : "0.0";

		let p95_s = "0.0";
		if (!tick_failed && ref_ms > 0.0)
			p95_s = calc_p95(st.win, ref_ms);
		else if (length(st.win) > 0)
			p95_s = calc_p95(st.win, 0.0);

		if (is_high_lat) {
			any_issue = true;
			if (length(affected_arr) == 0) push(affected_arr, t.label);
			if (proto_affected == "") proto_affected = uc(t.eff_proto);
		}

		let icmp_s = (pr.icmp_st == "OK") ? sprintf("%.2f", pr.icmp_ms) : "0";
		let udp_s = (pr.udp_st == "OK") ? sprintf("%.1f", pr.udp_ms) : "0";
		let jit_s = sprintf("%.2f", st.jit);

		if (!is_gw) {
			ext_count++;
			if (tick_failed) ext_loss_sum += 100;
			else if (pr.udp_st == "DOWN") ext_loss_sum += 50;
			if (ext_count == 1) {
				primary_icmp = icmp_s;
				primary_udp = udp_s;
				primary_jit = jit_s;
			} else if (ext_count == 2) {
				secondary_icmp = icmp_s;
			}
		} else if (length(t_items) == 0) {
			primary_icmp = icmp_s;
			primary_udp = udp_s;
			primary_jit = jit_s;
		}

		t_count++;
		if (tick_failed) t_loss_sum += 100;

		let t_state = tick_failed ? "down" : ((pr.udp_st == "DOWN" || is_high_lat) ? "degraded" : "online");
		push(t_items, sprintf(
			'{"host":%s,"label":%s,"proto":%s,"port":%d,"is_gateway":%s,"is_anchor":%s,"state":"%s","icmp_ms":%s,"udp_ms":%s,"udp_detail":%s,"jitter_ms":%s,"p95_ms":%s,"icmp_loss_pct":%s,"udp_loss_pct":%s,"ttl":%d,"ttl_shifts":%d,"max_gap_sec":%d,"samples":%d,"recent_loss_pct":%s,"recent_drops":%d,"recent_samples":%d,"streak":%d}',
			jstr(t.host), jstr(t.label), jstr(t.eff_proto), t.port,
			is_gw ? "true" : "false", is_anchor ? "true" : "false", t_state,
			icmp_s, udp_s, jstr(pr.udp_detail), jit_s, p95_s,
			icmp_loss_s, udp_loss_s, pr.ttl, st.ttl_shifts, st.max_streak, st.total,
			r_pct_s, r_drops, r_n, st.streak
		));
	}

	let tick_loss_pct = 0;
	if (ext_count > 0) tick_loss_pct = int(ext_loss_sum / ext_count);
	else if (t_count > 0) tick_loss_pct = int(t_loss_sum / t_count);
	if (gw_down && anchor_down > 0) tick_loss_pct = 100;

	global_stats.avg_jit = (t_count > 0) ? sprintf("%.1f", t_jit_sum / t_count) : "0.0";

	let affected_list = join(", ", affected_arr);
	let udp_affected_list = join(", ", udp_affected_arr);
	let verdict_code = "HEALTHY";
	let verdict_text = "Internet Estável • Sem quedas ou oscilações relevantes";

	if (phy_flap) {
		verdict_code = "LOCAL_LINK_FLAP";
		verdict_text = sprintf("Queda Física na Porta WAN/Cabo (link oscilou ou erro CRC=%d)", crc_err);
	} else if (pppoe_reset) {
		verdict_code = "PPPOE_SESSION_RESET";
		verdict_text = sprintf("Operadora derrubou ou renovou sessão WAN/PPPoE (IP atual: %s)", wan.wan_ip || "—");
	} else if (gw_down && anchor_down > 0) {
		verdict_code = "ONT_GATEWAY_DOWN";
		verdict_text = sprintf("Queda Local / ONT / Modem (%s e internet externa indisponíveis juntos)", wan.gw_ip);
	} else if (anchor_total > 0 && anchor_down == anchor_total) {
		verdict_code = "ISP_OUTAGE";
		verdict_text = "Queda ou Perda na Operadora (ISP) — múltiplos alvos externos falharam juntos";
	} else if (udp_only_issue && anchor_down == 0 && !wan_sat) {
		verdict_code = "UDP_THROTTLE_CGNAT";
		verdict_text = "Gargalo ou Bloqueio UDP/CGNAT (ICMP passou, mas UDP sofreu perda)";
		affected_list = udp_affected_list;
		proto_affected = udp_proto_affected || "UDP";
	} else if (any_issue && wan_sat) {
		verdict_code = "LOCAL_BUFFERBLOAT";
		verdict_text = sprintf("Oscilação por Saturação Local de Banda (RX %s / TX %s Mbps)", wan_rx_s, wan_tx_s);
		if (affected_list == "") affected_list = udp_affected_list;
		if (proto_affected == "") proto_affected = udp_proto_affected;
	} else if (any_issue && route_shift_tick) {
		verdict_code = "ROUTE_SHIFT";
		verdict_text = "Desvio de Rota na Operadora detectado (alteração de saltos TTL durante oscilação)";
	} else if (custom_down > 0 && anchor_down == 0) {
		verdict_code = "TARGET_ONLY";
		verdict_text = sprintf("Sua Internet está OK • Perda isolada apenas no servidor (%s)", affected_list);
	} else if (any_issue) {
		verdict_code = "DEGRADED";
		if (affected_list == "") affected_list = udp_affected_list;
		if (proto_affected == "") proto_affected = udp_proto_affected;
		verdict_text = sprintf("Oscilação ou perda parcial detectada (%s)", affected_list || "latência elevada");
	}

	if (verdict_code == "ISP_OUTAGE" && open_inc && open_inc.code == "PPPOE_SESSION_RESET" && (!wan.wan_ip || wan.wan_uptime == 0)) {
		verdict_code = "PPPOE_SESSION_RESET";
		if (open_inc.sum) verdict_text = open_inc.sum;
	}

	// Update fine & minute in RAM
	push(fine_rows, sprintf("%d,%s,%s,%s,%s,%d,%s",
		now, verdict_code, primary_icmp, primary_udp, primary_jit, tick_loss_pct, secondary_icmp));
	if (length(fine_rows) > tier.fine_max)
		fine_rows = slice(fine_rows, -tier.fine_max);

	append_minute_ram(now, verdict_code, primary_icmp, primary_udp, primary_jit, tick_loss_pct, secondary_icmp);
	dirty_ram = true;

	// Incident state machine
	if (verdict_code != "HEALTHY") {
		let mono_now = clock(true)[0];
		if (!open_inc || (mono_now - last_wan_refresh_mono) >= 5)
			refresh_wan_and_sqm();
		let wan_snap = sprintf("↓%s / ↑%s Mbps", wan_rx_s, wan_tx_s);
		if (open_inc) {
			let cur_dur = now - open_inc.start_ts + 1;
			if (cur_dur > global_stats.worst_gap) global_stats.worst_gap = cur_dur;
			if (tick_peak_ms > open_inc.peak) open_inc.peak = tick_peak_ms;
			if (tick_max_jit > open_inc.jit) open_inc.jit = tick_max_jit;
			if (tick_loss_pct > open_inc.loss) open_inc.loss = tick_loss_pct;
			open_inc.last_ts = now;
			if (sev_rank(verdict_code) >= sev_rank(open_inc.code)) {
				open_inc.code = verdict_code;
				open_inc.sum = verdict_text;
			}
			if (affected_list != "") open_inc.aff = affected_list;
			if (proto_affected != "") open_inc.proto = proto_affected;
			open_inc.wan = wan_snap;
			if (trace_hint_cache != "") open_inc.tr = trace_hint_cache;

			if (cfg.on_drop_traceroute == "1" && cur_dur >= 2 && (now - last_trace_ts) >= 600 &&
				(verdict_code == "ISP_OUTAGE" || verdict_code == "TARGET_ONLY" || verdict_code == "UDP_THROTTLE_CGNAT" || verdict_code == "ROUTE_SHIFT" || verdict_code == "DEGRADED")) {
				last_trace_ts = now;
				fs.writefile(STATE_DIR + "/last_trace.ts", "" + now + "\n");
				if (length(targets) > 0)
					spawn_ondrop_trace(targets[0].host, wan.l3_dev);
			}
		} else {
			if (1 > global_stats.worst_gap) global_stats.worst_gap = 1;
			open_inc = {
				start_ts: now, last_ts: now, code: verdict_code,
				aff: affected_list || "—", proto: proto_affected || "ICMP",
				loss: tick_loss_pct, peak: tick_peak_ms, jit: tick_max_jit,
				wan: wan_snap, sum: verdict_text, tr: trace_hint_cache
			};
		}
		write_open_incident_file();
	} else if (open_inc) {
		let dur = now - open_inc.start_ts;
		if (dur < 1) dur = 1;
		if (dur > global_stats.worst_gap) global_stats.worst_gap = dur;
		let tr_val = open_inc.tr || trace_hint_cache;
		push(events_rows, sprintf("%d\t%d\t%d\t%s\t%s\t%s\t%d\t%.1f\t%.1f\t%s\t%s\t%s",
			open_inc.start_ts, now, dur, open_inc.code, open_inc.aff, open_inc.proto,
			open_inc.loss, open_inc.peak, open_inc.jit, open_inc.wan, open_inc.sum, tr_val));
		if (length(events_rows) > tier.evt_max)
			events_rows = slice(events_rows, -tier.evt_max);
		open_inc = null;
		dirty_events = true;
		rebuild_closed_events_json();
		write_open_incident_file();
		atomic_write(RAM_DIR + "/events.tsv", join("\n", events_rows) + "\n");
		dirty_events = false;
	}

	// Passive PPPoE Baby Jumbo MTU heal (zero-fork check when MTU <= 1492)
	if (substr(wan.l3_dev, 0, 6) == "pppoe-" && (now - last_pmtud_ts) >= 15) {
		last_pmtud_ts = now;
		let cur_mtu = read_sys_int("/sys/class/net/" + wan.l3_dev + "/mtu", 1492);
		if (cur_mtu > 1492) {
			let safe_if = replace(wan.iface, /[^A-Za-z0-9_.-]/g, "");
			uloop.process("/bin/sh", ["-c",
				". /usr/lib/ark/pppoe-turbo.sh 2>/dev/null && ark_pppoe_passive_mtu_heal '" + safe_if + "' >/dev/null 2>&1 || true"
			], null, () => {});
		}
	}

	// Timed expiration check (NW-01: guarded against pre-NTP clock jump)
	let running = true;
	let completed = false;
	if (cfg.enabled == "1" && cfg.stop_at > 0 && now >= cfg.stop_at && clock_ready(now, sys_up)) {
		let cur = uci.cursor();
		if (cur) {
			cur.set("equipe_dashboard", "netwatch", "enabled", "0");
			cur.set("equipe_dashboard", "netwatch", "stop_at", "0");
			cur.commit("equipe_dashboard");
		}
		cfg.enabled = "0";
		cfg.stop_at = 0;
		running = false;
		completed = true;
		if (open_inc) {
			let dur = now - open_inc.start_ts + 1;
			push(events_rows, sprintf("%d\t%d\t%d\t%s\t%s\t%s\t%d\t%.1f\t%.1f\t%s\t%s\t%s",
				open_inc.start_ts, now, dur, open_inc.code, open_inc.aff, open_inc.proto,
				open_inc.loss, open_inc.peak, open_inc.jit, open_inc.wan, open_inc.sum, open_inc.tr || trace_hint_cache));
			open_inc = null;
			dirty_events = true;
			rebuild_closed_events_json();
		}
	}

	write_status_json(now, running, completed, verdict_code, verdict_text, wan_rx_s, wan_tx_s, join(",", t_items), trace_hint_cache);
	tick_count++;

	if (completed) {
		graceful_shutdown();
		return;
	}

	if (dirty_ram && ((open_inc && (tick_count % 5) == 0) || (tick_count % 30) == 0))
		flush_ram_to_tmpfs(false);
	if (tier.can_persist == 1) {
		let persist_iv = (tier.tier == "usb") ? 300 : 21600;
		if ((tick_count % persist_iv) == 0)
			spawn_persist_flush_async();
	}

	schedule_next_tick(t_start);
};

// ---- Main Entrypoint ----
load_config();
if (cfg.enabled != "1")
	exit(0);

ensure_dir(RAM_DIR);
ensure_dir(STATE_DIR);

let old_pid_raw = fs.readfile(PID_FILE);
if (old_pid_raw) {
	let old_pid = to_int(trim(old_pid_raw), 0);
	if (old_pid > 0 && old_pid != my_pid && fs.stat("/proc/" + old_pid + "/stat"))
		exit(0);
}
fs.writefile(PID_FILE, my_pid + "\n");

detect_storage_tier();
bootstrap_from_tmpfs();
refresh_wan_and_sqm();

uloop.init();
uloop_active = true;

let sig_usr1 = uloop.signal("SIGUSR1", () => {
	flush_ram_to_tmpfs(true);
});

let sig_hup = uloop.signal("SIGHUP", () => {
	load_config();
	detect_storage_tier();
	refresh_wan_and_sqm();
	if (fs.stat(STATE_DIR + "/clear.req") || (!fs.stat(RAM_DIR + "/fine.csv") && !fs.stat(RAM_DIR + "/events.tsv"))) {
		apply_pending_clear(time());
	}
});

let sig_term = uloop.signal("SIGTERM", graceful_shutdown);
let sig_int = uloop.signal("SIGINT", graceful_shutdown);

tick_timer = uloop.timer(10, collect_tick);
uloop.run();
