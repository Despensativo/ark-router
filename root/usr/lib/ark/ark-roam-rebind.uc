#!/usr/bin/ucode
// /usr/lib/ark/ark-roam-rebind.uc — ARK Router Unified Roaming Zombie Purge, 2.4G IoT Rebind & 5/6G Sticky Safety Net
// RAM-only state in /tmp/ark-roam-rebind/ (zero flash writes, zero steady-state forks).

let fs = require("fs");
function req(m) { try { return require(m); } catch (e) { return null; } }
let ubus = req("ubus"), uloop = req("uloop"), uci = req("uci"), rtnl = req("rtnl"), nl80211 = req("nl80211");

const C = {
	tick_ms: 3000, settle: 25, peer_cd: 600, sweep_cap: 20, quar_ttl: 86400, cd_ttl: 900,
	ver_min: 8, ver_abs: 45, ver_max: 180, bps: 25600, pps: 30, awake_ms: 15000,
	z_inact: 3000, z_conn: 5, cold_up: 360,
	s56_hits: 3, s56_btm_wait: 10, s56_btm_stale: 24, s56_ban_time: 5000, s56_btm_timer: 100,
	voip_pps: 30, voip_const_pps: 15, voip_max_pkt: 350, voip_inact_ms: 500
};
const S56_PROF = {
	residential: { local_max: -82, peer_min: -72, min_delta: 10 },
	dense: { local_max: -78, peer_min: -70, min_delta: 8 }
};
const ARK_ROOT = replace(getenv("ARK_ROOT") || "", /\/+$/, "");
const MOCK_PATH = getenv("ARK_REBIND_MOCK_JSON") || "";
const MY_PID = int(split(fs.readfile("/proc/self/stat") || "0", " ")[0]) || 1;
function rpath(p) { return ARK_ROOT ? (ARK_ROOT + p) : p; }
let STATE_DIR = getenv("ARK_REBIND_STATE_DIR") || rpath("/tmp/ark-roam-rebind");
function to_i(v, d) {
	if (type(v) == "int") return v;
	if (type(v) == "double") return int(v);
	return (type(v) == "string" && match(trim(v), /^-?[0-9]+$/)) ? int(trim(v)) : ((d != null) ? d : 0);
}
function valid_if(s) { return type(s) == "string" && !!match(s, /^[A-Za-z0-9._-]+$/); }
function valid_mac(s) { return type(s) == "string" && !!match(lc(s), /^[0-9a-f]{2}(:[0-9a-f]{2}){5}$/); }

function ensure_dir(d) {
	let lst = fs.lstat(d);
	if (lst && lst.type == "link") fs.unlink(d);
	if (fs.stat(d)) return;
	let cur = (substr(d, 0, 1) == "/") ? "" : ".";
	for (let p in split(d, "/")) { if (!p) continue; cur += "/" + p; if (!fs.stat(cur)) fs.mkdir(cur, 0o700); }
}

function awrite(path, txt, mode) {
	ensure_dir(STATE_DIR);
	let tmp = path + ".tmp." + MY_PID, fh = fs.open(tmp, "w", mode || 0o600);
	if (!fh) return false;
	fh.write(txt); fh.close();
	return fs.rename(tmp, path) === true;
}

function rjson(p) {
	let s = fs.readfile(p);
	if (!s) return null;
	try { return json(s); } catch (e) { return null; }
}

function read_boot_id(m) { return (m && m.boot_id) ? ("" + m.boot_id) : trim(fs.readfile(rpath("/proc/sys/kernel/random/boot_id")) || "unknown"); }
function read_uptime(m) {
	if (m && m.uptime != null) return to_i(m.uptime, 0);
	return to_i(split(split(trim(fs.readfile(rpath("/proc/uptime")) || "0"), " ")[0] || "0", ".")[0], 0);
}
function is_qsdk(m) {
	if (m && m.qsdk !== null) return !!m.qsdk;
	if (fs.stat(rpath("/sys/module/qca_nss_ecm")) || fs.stat(rpath("/sys/kernel/debug/ecm")) ||
		fs.stat(rpath("/usr/sbin/qca-hostapd")) || fs.stat(rpath("/var/run/hostapd-wifi0"))) return true;
	return index(fs.readfile(rpath("/etc/config/wireless")) || "", "qcawificfg80211") >= 0;
}
function has_mut_lock(m) { return (m && m.mutation_lock !== null) ? !!m.mutation_lock : !!(fs.stat(rpath("/tmp/ark_mutation.lock")) || fs.stat(rpath("/var/lock/ark_mutation.lock"))); }
function has_usteer_bin() {
	return !!(fs.stat(rpath("/sbin/usteerd")) || fs.stat(rpath("/usr/sbin/usteerd")) || fs.stat(rpath("/usr/sbin/usteer")) || fs.stat(rpath("/etc/init.d/usteer")));
}

// ---- Runtime & Mock-Aware Providers ----
let ub_conn = null, mock_actions = [], btm_cache = {}, traffic_prev = {}, scen_a_hits = {}, sticky56_hits = {};
let manual_sweep = null, usteer_miss = 0, state_dirty = false, shutting_down = false, tick_timer = null, last_profile = "residential";

function ub_reconn() {
	if (ub_conn) { try { ub_conn.disconnect(); } catch (e) {} ub_conn = null; }
	if (ubus) { try { ub_conn = ubus.connect(); } catch (e) { ub_conn = null; } }
	return ub_conn;
}

function ub_call(obj, method, params, m) {
	if (m) {
		if (obj == "usteer") return (m.usteer && m.usteer[method] != null) ? m.usteer[method] : null;
		if (substr(obj, 0, 8) == "hostapd.") {
			let dev = substr(obj, 8);
			if (method == "get_clients") return (m.hostapd && m.hostapd[dev]) ? m.hostapd[dev] : null;
			if (method == "del_client") {
				push(mock_actions, { ts: m.now || time(), iface: dev, addr: params.addr, reason: params.reason, deauth: !!params.deauth, ban_time: params.ban_time });
				return {};
			}
			if (method == "bss_transition_request") {
				push(mock_actions, {
					ts: m.now || time(), method: "bss_transition_request", iface: dev,
					addr: params.addr, disassociation_imminent: !!params.disassociation_imminent,
					abridged: !!params.abridged, disassociation_timer: params.disassociation_timer,
					neighbors: params.neighbors || []
				});
				return {};
			}
		}
		return null;
	}
	if (!ub_conn && !ub_reconn()) return null;
	let res = null, brk = false;
	try { res = (params != null) ? ub_conn.call(obj, method, params) : ub_conn.call(obj, method); } catch (e) { brk = true; }
	if (res == null) {
		let err = null; try { err = ubus.error(true); } catch (e) {}
		if ((brk || err == (ubus.STATUS_CONNECTION_FAILED ?? 7)) && ub_reconn()) {
			try { res = (params != null) ? ub_conn.call(obj, method, params) : ub_conn.call(obj, method); } catch (e) { res = null; }
		}
	}
	return res;
}

function ap_has_btm(L_if, m) {
	if (m) return !!(m.hostapd_btm && m.hostapd_btm[L_if]);
	if (btm_cache[L_if] != null) return btm_cache[L_if];
	let ok = false, got = false;
	if (ub_conn || ub_reconn()) {
		try {
			let sig = ub_conn.list("hostapd." + L_if);
			let obj = (type(sig) == "array" && length(sig) > 0 && type(sig[0]) == "object") ? sig[0] : ((type(sig) == "object") ? sig : null);
			if (obj) {
				got = true;
				ok = (obj.bss_transition_request != null);
			}
		} catch (e) {}
	}
	if (got) btm_cache[L_if] = ok;
	return ok;
}

function load_cfg(m) {
	let cfg = { enabled: "1", ban_time: 6000, exclude: {}, uci_lm: null, roaming_profile: "residential", hub_wifi_off: false };
	let src = (m && m.config) ? m.config : null;
	let rsrc = (m && m.roaming) ? m.roaming : null;
	if (!src && uci) {
		try {
			let cur = ARK_ROOT ? uci.cursor(rpath("/etc/config")) : uci.cursor();
			if (cur) {
				src = cur.get_all("equipe_dashboard", "wifi") || {};
				if (!rsrc) rsrc = cur.get_all("equipe_dashboard", "roaming") || {};
				cur.foreach("usteer", "usteer", (s) => { if (cfg.uci_lm == null && s.local_mode != null) cfg.uci_lm = "" + s.local_mode; });
				let mn = cur.get_all("equipe_dashboard", "main") || {}, gn = cur.get_all("equipe_dashboard", "general") || {}, ms = cur.get_all("equipe_dashboard", "mesh") || {};
				let is_hub = (lc(trim("" + (mn.network_mode ?? gn.network_mode ?? ""))) == "hub" || lc(trim("" + (gn.role ?? ms.role ?? ""))) == "hub");
				if (is_hub) {
					let nr = 0, nd = 0;
					cur.foreach("wireless", "wifi-device", (s) => { nr++; if ("" + s.disabled == "1") nd++; });
					if ("" + mn.wifi_user_disabled == "1" || (nr > 0 && nd == nr)) cfg.hub_wifi_off = true;
				}
			}
		} catch (e) {}
	}
	if (src) {
		if (src.iot_rebind_enabled != null) cfg.enabled = "" + src.iot_rebind_enabled;
		if (src.iot_rebind_ban_time != null) cfg.ban_time = to_i(src.iot_rebind_ban_time, 6000);
		if (src.local_mode != null) cfg.uci_lm = "" + src.local_mode;
		if (src.roaming_profile != null) cfg.roaming_profile = "" + src.roaming_profile;
		if (src.hub_wifi_off === true || "" + src.hub_wifi_off == "1") cfg.hub_wifi_off = true;
		let ex = (type(src.iot_rebind_exclude) == "string") ? split(src.iot_rebind_exclude, /[[:space:],]+/) : (src.iot_rebind_exclude || []);
		for (let mac in ex) if (valid_mac(mac)) cfg.exclude[lc(mac)] = true;
	}
	if (rsrc && rsrc.profile != null) cfg.roaming_profile = "" + rsrc.profile;
	let rp = lc(trim("" + cfg.roaming_profile));
	cfg.roaming_profile = (rp == "conservative" || rp == "residential" || rp == "dense") ? rp : "residential";
	cfg.ban_time = (cfg.ban_time < 4000) ? 4000 : ((cfg.ban_time > 8000) ? 8000 : cfg.ban_time);
	return cfg;
}

function br_master(dev, m) {
	if (!valid_if(dev)) return "";
	if (m && m.sysfs && m.sysfs[dev] && m.sysfs[dev].master) return "" + m.sysfs[dev].master;
	let b = replace(fs.readlink(rpath("/sys/class/net/" + dev + "/master")) || "", /^.*\//, "");
	return valid_if(b) ? b : "";
}
function dev_ifindex(dev, m) {
	if (!valid_if(dev)) return 0;
	if (m && m.sysfs && m.sysfs[dev] && m.sysfs[dev].ifindex != null) return to_i(m.sysfs[dev].ifindex, 0);
	return to_i(trim(fs.readfile(rpath("/sys/class/net/" + dev + "/ifindex")) || "0"), 0);
}
function br_port_no(dev, m) {
	if (!valid_if(dev)) return -1;
	if (m && m.sysfs && m.sysfs[dev] && m.sysfs[dev].port_no != null) return to_i(m.sysfs[dev].port_no, -1);
	let raw = trim(fs.readfile(rpath("/sys/class/net/" + dev + "/brport/port_no")) || "");
	return raw ? hex(raw) : -1;
}

function query_fdb(br, m) {
	let map = {};
	if (!valid_if(br)) return map;
	let raw_list = (m && m.fdb != null) ? m.fdb : null;
	let perm = (rtnl && rtnl.const && rtnl.const.NUD_PERMANENT) || 128;
	let nself = (rtnl && rtnl.const && rtnl.const.NTF_SELF) || 2;
	if (raw_list == null && rtnl && rtnl.request && rtnl.const) {
		try { raw_list = rtnl.request(rtnl.const.RTM_GETNEIGH, rtnl.const.NLM_F_DUMP, { family: rtnl.const.AF_BRIDGE }); } catch (e) {}
	}
	if (type(raw_list) == "array") {
		for (let e in raw_list) {
			let mac = e && (e.lladdr || e.mac);
			if (!valid_mac(mac) || (e.master && e.master != br)) continue;
			if (e.is_local || ((to_i(e.state, 0) & perm) != 0) || ((to_i(e.flags, 0) & nself) != 0)) continue;
			if (!m && !e.master && e.dev && br_master(e.dev, null) != br) continue;
			map[lc(mac)] = { dev: e.dev || "", ifindex: to_i(e.ifindex, 0) || (e.dev ? dev_ifindex(e.dev, m) : 0), port_no: e.port_no };
		}
		return map;
	}
	// Fallback 1: /sys/class/net/<br>/brforward 16-byte struct __fdb_entry (zero forks)
	let raw = fs.readfile(rpath("/sys/class/net/" + br + "/brforward"));
	if (raw && length(raw) >= 16) {
		for (let i = 0; i + 16 <= length(raw); i += 16) {
			if (ord(raw, i + 7) != 0) continue;
			let mac = sprintf("%02x:%02x:%02x:%02x:%02x:%02x", ord(raw, i), ord(raw, i+1), ord(raw, i+2), ord(raw, i+3), ord(raw, i+4), ord(raw, i+5));
			map[mac] = { dev: "", ifindex: 0, port_no: ord(raw, i + 6) | (ord(raw, i + 12) << 8) };
		}
		return map;
	}
	// Fallback 2: bridge fdb show (only if dual-connected & rtnl+brforward unavailable)
	let p = !m ? fs.popen("bridge fdb show br '" + br + "' 2>/dev/null") : null;
	if (p) {
		for (let ln in split(p.read("all") || "", "\n")) {
			if (index(ln, "permanent") >= 0 || index(ln, "self") >= 0) continue;
			let rx = match(trim(ln), /^([0-9a-fA-F:]{17})\s+dev\s+([A-Za-z0-9._-]+)/);
			if (rx && valid_mac(rx[1]) && valid_if(rx[2])) map[lc(rx[1])] = { dev: rx[2], ifindex: dev_ifindex(rx[2], null), port_no: null };
		}
		p.close();
	}
	return map;
}

function fdb_elsewhere(fdb, L_if, mac, m) {
	let e = fdb[mac];
	if (!e) return false;
	let l_idx = dev_ifindex(L_if, m);
	if (e.ifindex > 0 && l_idx > 0) return e.ifindex != l_idx;
	if (e.dev) return e.dev != L_if;
	let lp = (e.port_no != null) ? br_port_no(L_if, m) : -1;
	return (lp >= 0) ? (e.port_no != lp) : false;
}

function norm_nl_sta(si) {
	if (!si) return null;
	if (si.sta_info) si = si.sta_info;
	let br = si.tx_rate_kbps || ((si.tx_bitrate && (si.tx_bitrate.bitrate32 || si.tx_bitrate.bitrate)) ? ((si.tx_bitrate.bitrate32 || si.tx_bitrate.bitrate) * 100) : 0);
	return {
		inactive_time: si.inactive_time, connected_time: si.connected_time, signal: si.signal,
		rx_bytes: si.rx_bytes64 ?? si.rx_bytes, tx_bytes: si.tx_bytes64 ?? si.tx_bytes,
		rx_packets: si.rx_packets, tx_packets: si.tx_packets, tx_failed: si.tx_failed, tx_rate_kbps: br
	};
}

function query_nl_stas(L_if, m) {
	let out = {};
	if (!valid_if(L_if)) return out;
	if (m && m.nl80211 && m.nl80211[L_if]) {
		for (let k, v in m.nl80211[L_if]) out[lc(k)] = norm_nl_sta(v);
		return out;
	}
	if (!m && nl80211 && nl80211.request && nl80211.const) {
		try {
			let res = nl80211.request(nl80211.const.NL80211_CMD_GET_STATION, nl80211.const.NLM_F_DUMP, { dev: L_if });
			if (type(res) == "array") for (let s in res) if (s && valid_mac(s.mac) && s.sta_info) out[lc(s.mac)] = norm_nl_sta(s.sta_info);
		} catch (e) {}
	}
	return out;
}

function lazy_iw(L_if, mac, m) {
	if (m || !valid_if(L_if) || !valid_mac(mac)) return null;
	let p = fs.popen("iw dev '" + L_if + "' station get '" + mac + "' 2>/dev/null");
	if (!p) return null;
	let txt = p.read("all") || ""; p.close();
	if (!txt) return null;
	let st = {}, x;
	if ((x = match(txt, /inactive time:\s+([0-9]+)\s*ms/))) st.inactive_time = to_i(x[1], 0);
	if ((x = match(txt, /connected time:\s+([0-9]+)\s*seconds/))) st.connected_time = to_i(x[1], 0);
	if ((x = match(txt, /tx failed:\s+([0-9]+)/))) st.tx_failed = to_i(x[1], 0);
	if ((x = match(txt, /tx packets:\s+([0-9]+)/))) st.tx_packets = to_i(x[1], 0);
	if ((x = match(txt, /tx bitrate:[[:space:]]+([0-9]+(\.[0-9]+)?)[[:space:]]*MBit\/s/))) st.tx_rate_kbps = int((+x[1]) * 1000);
	return st;
}

// ---- RAM-Only State (keyed by boot_id) ----
let state = {
	boot_id: "", boot_seeded: false, coldstart_done: false, peers: {}, quarantine: {}, cooldown: {},
	verifying: {}, sticky56_pending: {}, last_peer_sweep: {},
	zombies_purged: 0, iot_rebinds: 0, sticky56_rebinds: 0, sticky56_btm_sent: 0, sticky56_btm_success: 0,
	recent_events: []
};

function log_ev(now, kind, detail) {
	push(state.recent_events, { ts: now, kind: kind, detail: detail });
	if (length(state.recent_events) > 20) state.recent_events = slice(state.recent_events, -20);
	state_dirty = true;
}

function load_state(bid) {
	state.boot_id = bid;
	let s = rjson(STATE_DIR + "/state.json");
	if (s && s.boot_id == bid)
		for (let k in ["boot_seeded", "coldstart_done", "peers", "quarantine", "cooldown", "verifying", "sticky56_pending", "last_peer_sweep", "zombies_purged", "iot_rebinds", "sticky56_rebinds", "sticky56_btm_sent", "sticky56_btm_success", "recent_events"])
			if (s[k] != null) state[k] = s[k];
	if (fs.stat(STATE_DIR + "/coldstart_done")) state.coldstart_done = true;
}

function save_state() { if (state_dirty) { awrite(STATE_DIR + "/state.json", sprintf("%J\n", state), 0o600); state_dirty = false; } }

function status_obj(now, run, en, lm, st, rsn) {
	let ps = {};
	for (let ip, p in state.peers) ps[ip] = { state: p.state, id: p.id || "", last_seen: p.last_seen || 0 };
	return {
		supported: true, running: run, enabled: en, local_mode: lm, state: st, reason: rsn || "",
		roaming_profile: last_profile,
		pid: MY_PID, ts: now, boot_id: state.boot_id, coldstart_done: !!state.coldstart_done,
		peers_count: length(keys(state.peers)), peers: ps,
		zombies_purged: state.zombies_purged || 0, iot_rebinds: state.iot_rebinds || 0,
		sticky56_rebinds: state.sticky56_rebinds || 0, sticky56_btm_sent: state.sticky56_btm_sent || 0,
		sticky56_btm_success: state.sticky56_btm_success || 0,
		sticky56_pending_count: length(keys(state.sticky56_pending || {})),
		quarantined_count: length(keys(state.quarantine)), cooldown_count: length(keys(state.cooldown)),
		verifying_count: length(keys(state.verifying)), quarantined: state.quarantine, recent_events: state.recent_events
	};
}
function write_status(now, run, en, lm, st, rsn) { awrite(STATE_DIR + "/status.json", sprintf("%J\n", status_obj(now, run, en, lm, st, rsn)), 0o600); }

function freq_to_ch(fq) {
	if (fq == 2484) return 14;
	if (fq >= 2412 && fq <= 2472) return int((fq - 2407) / 5);
	if (fq >= 5180 && fq <= 5900) return int((fq - 5000) / 5);
	if (fq >= 5955 && fq <= 7115) return int((fq - 5950) / 5);
	return 0;
}

function build_rrm_nr(rm) {
	if (!rm) return null;
	if (type(rm.rrm_nr) == "array" && length(rm.rrm_nr) >= 3 && type(rm.rrm_nr[2]) == "string" && match(rm.rrm_nr[2], /^[0-9a-fA-F]{26,}$/))
		return lc(rm.rrm_nr[2]);
	if (type(rm.rrm_nr) == "string" && match(rm.rrm_nr, /^[0-9a-fA-F]{26,}$/))
		return lc(rm.rrm_nr);
	if (!valid_mac(rm.bssid)) return null;
	let bhex = replace(lc(rm.bssid), /:/g, "");
	let fq = to_i(rm.freq, 0);
	let ch = to_i(rm.channel, 0) || freq_to_ch(fq);
	let oc = to_i(rm.op_class, 0);
	if (oc <= 0) {
		if (fq >= 5925) oc = 131;
		else if (fq >= 5745) oc = 124;
		else if (fq >= 5500) oc = 121;
		else if (fq >= 5260) oc = 118;
		else if (fq >= 5000) oc = 115;
		else oc = 81;
	}
	let phy = (fq >= 5925) ? 14 : ((fq >= 5000) ? 9 : 7);
	return sprintf("%s8f000000%02x%02x%02x", bhex, oc & 255, ch & 255, phy & 255);
}

function client_has_btm(hcs, conn_if, mac) {
	let ext = hcs && hcs.extended_capabilities;
	if (type(ext) == "array" && length(ext) >= 3 && ((to_i(ext[2], 0) & 8) != 0)) return true;
	if (hcs && hcs.bss_transition === true) return true;
	return !!(conn_if && conn_if[mac] && conn_if[mac]["bss-transition-management"]);
}

function sample_traffic(ckey, now, hcs, nl) {
	let rb = (hcs && hcs.bytes && hcs.bytes.rx != null) ? to_i(hcs.bytes.rx, 0) : ((nl && nl.rx_bytes != null) ? to_i(nl.rx_bytes, 0) : 0);
	let tb = (hcs && hcs.bytes && hcs.bytes.tx != null) ? to_i(hcs.bytes.tx, 0) : ((nl && nl.tx_bytes != null) ? to_i(nl.tx_bytes, 0) : 0);
	let cb = rb + tb;
	let cp = (hcs && hcs.packets && (hcs.packets.rx != null || hcs.packets.tx != null))
		? (to_i(hcs.packets.rx, 0) + to_i(hcs.packets.tx, 0))
		: ((nl && (nl.rx_packets != null || nl.tx_packets != null)) ? (to_i(nl.rx_packets, 0) + to_i(nl.tx_packets, 0)) : 0);
	let db = 0, dp = 0, bps = 0, rx_bps = 0, tx_bps = 0, pps = 0, avg_pkt = 0, tp = traffic_prev[ckey];
	if (tp && now > tp.ts && cb >= tp.b && cp >= tp.p) {
		let dt = now - tp.ts;
		db = cb - tp.b; dp = cp - tp.p;
		bps = db / dt; pps = dp / dt;
		if (tp.rb != null && rb >= tp.rb) rx_bps = (rb - tp.rb) / dt;
		if (tp.tb != null && tb >= tp.tb) tx_bps = (tb - tp.tb) / dt;
		if (dp > 0) avg_pkt = db / dp;
	}
	traffic_prev[ckey] = { ts: now, b: cb, rb: rb, tb: tb, p: cp };
	return { bps: bps, rx_bps: rx_bps, tx_bps: tx_bps, pps: pps, avg_pkt: avg_pkt, db: db, dp: dp };
}

function is_voip_burst(tr, inact) {
	if (tr.dp <= 0) return false;
	if (tr.pps >= C.voip_pps && tr.avg_pkt < C.voip_max_pkt) return true;
	if (inact >= 0 && inact < C.voip_inact_ms && tr.pps >= C.voip_const_pps && tr.avg_pkt < C.voip_max_pkt) return true;
	return false;
}

function peer_connected(gc, mac) {
	let mnodes = gc[mac] || {};
	for (let rk, rv in mnodes) {
		if (substr(rk, 0, 8) != "hostapd." && rv && rv.connected === true) return true;
	}
	return false;
}

function load_11k_cache(now, m) {
	let out = {}, raw = null;
	if (m && m.beacon_11k) raw = m.beacon_11k;
	else {
		let s = fs.readfile(rpath("/tmp/ark-rrm-state.json"));
		if (s) try { let j = json(s); raw = j && j.beacon_11k; } catch (e) {}
	}
	if (raw && type(raw.entries) == "array") {
		for (let e in raw.entries) {
			if (!e || !valid_mac(e.sta) || !valid_mac(e.bssid) || e.rssi_dbm == null) continue;
			if ((now - to_i(e.ts, 0)) > 120) continue;
			let rdbm = to_i(e.rssi_dbm, -999);
			if (rdbm > -15 || rdbm < -105) continue;
			out[lc(e.sta) + "|" + lc(e.bssid)] = rdbm;
		}
	}
	return out;
}

function best_sticky56_peer(mac, ssid, lrssi, thr, gc, ri, k11) {
	let best56 = null, mnodes = gc[mac] || {}, seen_rk = {};
	for (let rk, rv in mnodes) {
		if (substr(rk, 0, 8) == "hostapd." || !rv || rv.signal == null) continue;
		seen_rk[rk] = true;
		let rm = ri[rk], pip = split(rk, "#")[0];
		if (!rm || rm.ssid != ssid || to_i(rm.freq, 0) < 5000) continue;
		if (to_i(rm.max_assoc, 0) > 0 && to_i(rm.n_assoc, 0) >= to_i(rm.max_assoc, 0)) continue;
		if (!state.peers[pip] || state.peers[pip].state == "ABSENT" || state.peers[pip].state == "SETTLING") continue;
		let rs = to_i(rv.signal, -999);
		let kb = (k11 && rm.bssid) ? k11[lc(mac) + "|" + lc(rm.bssid)] : null;
		if (kb != null && kb <= -15 && kb >= -105 && kb > rs && (rs < -105 || (kb - rs) < 30)) rs = kb;
		if (rs < thr.peer_min || (rs - lrssi) < thr.min_delta) continue;
		let cand = { rk: rk, rm: rm, rs: rs, ip: pip };
		if (!best56 || rs > best56.rs) best56 = cand;
	}
	if (k11) {
		for (let rk, rm in ri) {
			if (seen_rk[rk] || !rm || rm.ssid != ssid || to_i(rm.freq, 0) < 5000 || !rm.bssid) continue;
			let pip = split(rk, "#")[0];
			if (to_i(rm.max_assoc, 0) > 0 && to_i(rm.n_assoc, 0) >= to_i(rm.max_assoc, 0)) continue;
			if (!state.peers[pip] || state.peers[pip].state == "ABSENT" || state.peers[pip].state == "SETTLING") continue;
			let kb = k11[lc(mac) + "|" + lc(rm.bssid)];
			if (kb == null || kb > -15 || kb < -105 || kb < thr.peer_min || (kb - lrssi) < thr.min_delta) continue;
			let cand = { rk: rk, rm: rm, rs: kb, ip: pip };
			if (!best56 || kb > best56.rs) best56 = cand;
		}
	}
	return best56;
}

function live_peer_ok(rk, ssid, ri) {
	let rm = ri && ri[rk];
	if (!rm || rm.ssid != ssid || to_i(rm.freq, 0) <= 0) return false;
	let ma = to_i(rm.max_assoc, 0);
	return (ma == 0 || to_i(rm.n_assoc, 0) < ma);
}

function peer_epoch(ip, rh, ri) {
	let objs = rh[ip] ? [rh[ip]] : [], pfx = ip + "#";
	for (let rk, rv in ri) if (substr(rk, 0, length(pfx)) == pfx && rv) push(objs, rv);
	for (let o in objs) {
		if (o.host_info && o.host_info.ark_wifi_epoch != null) return "" + o.host_info.ark_wifi_epoch;
		if (o.node_info && o.node_info.ark_wifi_epoch != null) return "" + o.node_info.ark_wifi_epoch;
		if (o.ark_wifi_epoch != null) return "" + o.ark_wifi_epoch;
	}
	return "";
}

function peer_2g_bss(ip, ri, l2g) {
	let a = [], pfx = ip + "#";
	for (let rk, rv in ri)
		if (substr(rk, 0, length(pfx)) == pfx && rv && to_i(rv.freq, 0) > 0 && to_i(rv.freq, 0) < 3000 && l2g[rv.ssid])
			push(a, rk + ":" + (rv.bssid || "") + ":" + rv.ssid);
	return sort(a);
}

function live_2g_peer(ssid, ri, only_ip) {
	for (let rk, rv in ri) {
		if (!rv || rv.ssid != ssid || (only_ip && split(rk, "#")[0] != only_ip)) continue;
		let fq = to_i(rv.freq, 0), ma = to_i(rv.max_assoc, 0);
		if (fq > 0 && fq < 3000 && (ma == 0 || to_i(rv.n_assoc, 0) < ma)) return true;
	}
	return false;
}

function has_new_bss(o, n) {
	let s = {}; for (let x in (o || [])) s[x] = true;
	for (let x in (n || [])) if (!s[x]) return true;
	return false;
}

// ---- Unified 3s Tick ----
function run_tick(now, m) {
	if (fs.stat(STATE_DIR + "/reset.req") || (m && m.reset_quarantine)) {
		fs.unlink(STATE_DIR + "/reset.req"); state.quarantine = {}; state_dirty = true;
	}
	if (fs.stat(STATE_DIR + "/trigger.req") || (m && m.trigger)) {
		fs.unlink(STATE_DIR + "/trigger.req"); manual_sweep = { active: true, started: now, kicks: 0, done: {}, samples: {} };
	}
	let cfg = load_cfg(m);
	last_profile = cfg.roaming_profile;
	if (has_mut_lock(m)) { write_status(now, true, cfg.enabled != "0", (cfg.uci_lm == "1") ? 1 : 0, "paused_mutation_lock", "mutation_lock"); return "ok"; }

	let u_cfg = ub_call("usteer", "get_config", null, m), local_info = ub_call("usteer", "local_info", null, m);
	let uci_lm = (cfg.uci_lm == "1") ? 1 : 0;
	if (!local_info) {
		usteer_miss++;
		if (!m && !has_usteer_bin()) { write_status(now, false, cfg.enabled != "0", uci_lm, "stopped", "usteer_not_active"); return "exit"; }
		write_status(now, true, cfg.enabled != "0", uci_lm, "waiting_usteer", "usteer_not_active"); return "ok";
	}
	usteer_miss = 0;

	if (cfg.hub_wifi_off) { write_status(now, true, false, 1, "disabled", "hub_wifi_off"); return "ok"; }
	let is_solo = (u_cfg && u_cfg.local_mode != null) ? !!u_cfg.local_mode : (cfg.uci_lm != null && cfg.uci_lm != "0");
	if (is_solo) { write_status(now, true, cfg.enabled != "0", 1, "solo_idle", "local_mode_1"); return "ok"; }
	if (cfg.enabled == "0") { write_status(now, true, false, 0, "disabled", "iot_rebind_disabled"); return "ok"; }

	let remote_hosts = ub_call("usteer", "remote_hosts", null, m) || {};
	let remote_info = ub_call("usteer", "remote_info", null, m) || {};
	let raw_gc = ub_call("usteer", "get_clients", null, m) || {};
	let conn_clients = ub_call("usteer", "connected_clients", null, m) || {};
	let gc = {}; for (let k, v in raw_gc) if (valid_mac(k) && type(v) == "object") gc[lc(k)] = v;

	// Sub-module 1: <6s Race-Free Dual-Connected Zombie Purge (All bands)
	let dual_macs = {}, fdb_c = {}, nl_c = {};
	for (let mac, nodes in gc) {
		for (let lk, lv in nodes) {
			if (substr(lk, 0, 8) != "hostapd." || !lv || lv.connected !== true) continue;
			let lm = local_info[lk]; if (!lm || !lm.ssid) continue;
			let other = false;
			for (let ok, ov in nodes) {
				if (ok == lk || !ov || ov.connected !== true) continue;
				let om = remote_info[ok] || local_info[ok];
				if (om && om.ssid == lm.ssid) { other = true; break; }
			}
			if (!other) continue;
			dual_macs[mac] = true;
			let L_if = substr(lk, 8), br = br_master(L_if, m); if (!br) continue;
			if (!fdb_c[br]) fdb_c[br] = query_fdb(br, m);
			if (!fdb_elsewhere(fdb_c[br], L_if, mac, m)) continue;
			if (!nl_c[L_if]) nl_c[L_if] = query_nl_stas(L_if, m);
			let st = nl_c[L_if][mac] || lazy_iw(L_if, mac, m);
			let inact = (st && st.inactive_time != null) ? to_i(st.inactive_time, -1) : -1;
			let csec = (st && st.connected_time != null) ? to_i(st.connected_time, -1) : ((conn_clients[lk] && conn_clients[lk][mac] && conn_clients[lk][mac].connected != null) ? int(to_i(conn_clients[lk][mac].connected, 0) / 1000) : -1);
			if (inact >= C.z_inact && csec >= C.z_conn) {
				ub_call("hostapd." + L_if, "del_client", { addr: mac, reason: 3, deauth: true }, m);
				state.zombies_purged = (state.zombies_purged || 0) + 1;
				log_ev(now, "zombie_purge", mac + "@" + L_if);
			}
		}
	}

	// Sub-module 2A: Startup Baseline & Per-Peer SM
	let l2g = {};
	for (let lk, lv in local_info)
		if (substr(lk, 0, 8) == "hostapd." && lv && to_i(lv.freq, 0) > 0 && to_i(lv.freq, 0) < 3000 && lv.ssid) l2g[lv.ssid] = true;
	let cur_p = {};
	for (let ip, hv in remote_hosts) cur_p[ip] = { id: (hv && hv.id != null) ? ("" + hv.id) : "" };
	for (let rk, rv in remote_info) {
		let ip = split(rk, "#")[0];
		if (!ip) continue;
		if (!cur_p[ip]) cur_p[ip] = { id: "" };
		if (rv && to_i(rv.freq, 0) >= 5000) cur_p[ip].has56 = true;
	}
	for (let ip, cp in cur_p) { cp.epoch = peer_epoch(ip, remote_hosts, remote_info); cp.bss2g = peer_2g_bss(ip, remote_info, l2g); }

	if (!state.boot_seeded) {
		let warm = (read_uptime(m) >= C.cold_up) || state.coldstart_done;
		for (let ip, cp in cur_p) {
			let cs = !warm && length(cp.bss2g) > 0;
			state.peers[ip] = { state: cs ? "SETTLING" : "ONLINE", id: cp.id, epoch: cp.epoch, bss2g: cp.bss2g, last_seen: now, down_since: 0, settle_since: now, outage_dur: 0, sweep_reason: cs ? "B-ColdStart" : "", sweep_started: 0, sweep_kicks: 0, sweep_done: {}, sweep_samples: {} };
		}
		if (warm) { state.coldstart_done = true; awrite(STATE_DIR + "/coldstart_done", state.boot_id + "\n", 0o600); }
		state.boot_seeded = true; state_dirty = true;
	} else {
		for (let ip, p in state.peers) {
			let cp = cur_p[ip];
			let lost2g = !!(cp && length(p.bss2g || []) > 0 && length(cp.bss2g) == 0);
			if (!cp || (lost2g && !cp.has56)) {
				if (p.state != "ABSENT") { p.state = "ABSENT"; p.down_since = now; p.sweep_reason = ""; p.sweep_done = {}; p.sweep_samples = {}; state_dirty = true; }
				continue;
			}
			if (lost2g) {
				p.down_since = now;
				if (p.state == "SETTLING" || p.state == "SWEEPING") { p.state = "ONLINE"; p.sweep_reason = ""; p.sweep_done = {}; p.sweep_samples = {}; state_dirty = true; }
			}
			let reap = (p.state == "ABSENT"), id_c = (p.id != "" && cp.id != "" && p.id != cp.id);
			let ep_c = (cp.epoch != "" && p.epoch != cp.epoch), bss_a = has_new_bss(p.bss2g, cp.bss2g);
			p.last_seen = now; if (cp.id != "") p.id = cp.id; p.epoch = cp.epoch; p.bss2g = cp.bss2g;
			if (reap || id_c || ep_c || bss_a) {
				let od = ((reap || bss_a) && p.down_since > 0) ? ((now - p.down_since > 0) ? (now - p.down_since) : 1) : 60;
				p.down_since = 0;
				let lsw = state.last_peer_sweep[ip] || 0;
				if (lsw > 0 && (now - lsw) < C.peer_cd) { if (p.state != "SETTLING") p.state = "ONLINE"; }
				else if (length(cp.bss2g) > 0) {
					let keep_cs = (p.state == "SETTLING" && p.sweep_reason == "B-ColdStart");
					p.state = "SETTLING"; p.settle_since = now; p.outage_dur = od;
					if (!keep_cs) p.sweep_reason = "B-Reboot";
				} else p.state = "ONLINE";
				state_dirty = true;
			}
			if (p.state == "SETTLING") {
				if (length(cp.bss2g) == 0) p.settle_since = now;
				else if ((now - p.settle_since) >= C.settle) {
					p.state = "SWEEPING"; p.sweep_started = now; p.sweep_kicks = 0; p.sweep_done = {}; p.sweep_samples = {};
					state.last_peer_sweep[ip] = now;
					if (p.sweep_reason == "B-ColdStart") { state.coldstart_done = true; awrite(STATE_DIR + "/coldstart_done", state.boot_id + "\n", 0o600); }
					state_dirty = true;
				}
			}
		}
		for (let ip, cp in cur_p) {
			if (state.peers[ip]) continue;
			let lsw = state.last_peer_sweep[ip] || 0, can = length(cp.bss2g) > 0 && !(lsw > 0 && (now - lsw) < C.peer_cd);
			state.peers[ip] = { state: can ? "SETTLING" : "ONLINE", id: cp.id, epoch: cp.epoch, bss2g: cp.bss2g, last_seen: now, down_since: 0, settle_since: now, outage_dur: 0, sweep_reason: can ? "B-ColdStart" : "", sweep_started: 0, sweep_kicks: 0, sweep_done: {}, sweep_samples: {} };
			state_dirty = true;
		}
	}

	// Sub-module 2B: TTL Expiry, Client Snapshot (2.4G + 5/6G) & Post-Kick Verification
	for (let k, u in state.quarantine) if (u <= now) { delete state.quarantine[k]; state_dirty = true; }
	for (let k, u in state.cooldown) if (u <= now) { delete state.cooldown[k]; state_dirty = true; }
	let ver_ifs = {};
	for (let ckey, v in state.verifying) if (v && v.iface) ver_ifs[v.iface] = true;
	let sp_map = state.sticky56_pending || {};
	for (let ckey, p in sp_map) if (p && p.iface) ver_ifs[p.iface] = true;
	let hc_map = {}, seen_sta = {};
	for (let lk, lv in local_info) {
		if (substr(lk, 0, 8) != "hostapd." || !lv) continue;
		let fq = to_i(lv.freq, 0), L_if = substr(lk, 8);
		let want_2g = (fq > 0 && fq < 3000);
		let want_56 = (fq >= 5000 && (cfg.roaming_profile != "conservative" || ver_ifs[L_if]));
		if (!want_2g && !want_56) continue;
		let hc = ub_call(lk, "get_clients", null, m), nc = {};
		if (hc && type(hc.clients) == "object") for (let cm, cv in hc.clients) { let ml = lc(cm); nc[ml] = cv; seen_sta[ml + "@" + L_if] = true; }
		hc_map[L_if] = nc;
		if (!nl_c[L_if]) nl_c[L_if] = query_nl_stas(L_if, m);
	}
	for (let ckey, v in state.verifying) {
		let el = now - v.kicked_at; if (el < C.ver_min) continue;
		let on_loc = !!(hc_map[v.iface] && hc_map[v.iface][v.mac]), on_peer = false;
		for (let nk, nv in (gc[v.mac] || {})) if (substr(nk, 0, 8) != "hostapd." && nv && nv.connected === true) { on_peer = true; break; }
		if (on_peer && !on_loc) { delete state.verifying[ckey]; state.cooldown[ckey] = now + C.cd_ttl; log_ev(now, "rebind_ok", ckey); }
		else if (on_loc) { delete state.verifying[ckey]; state.quarantine[ckey] = now + C.quar_ttl; log_ev(now, "quarantined_24h", ckey); }
		else if (el >= C.ver_abs || el >= C.ver_max) { delete state.verifying[ckey]; state.cooldown[ckey] = now + C.cd_ttl; log_ev(now, "rebind_ok_absent", ckey); }
	}

	// Sub-module 2C: 8-Gate Legacy 2.4 GHz IoT Rebind
	let kicked = false, sw_pend = {}, seen_2g = {};
	for (let lk, lv in local_info) {
		if (substr(lk, 0, 8) != "hostapd." || !lv || to_i(lv.freq, 0) <= 0 || to_i(lv.freq, 0) >= 3000) continue;
		let L_if = substr(lk, 8), ssid = lv.ssid || "";
		if (!ssid || !live_2g_peer(ssid, remote_info, null)) continue;
		let ap_btm = ap_has_btm(L_if, m);
		for (let mac, hcs in (hc_map[L_if] || {})) {
			if (!valid_mac(mac) || dual_macs[mac]) continue;
			let ckey = mac + "@" + L_if, nl = nl_c[L_if][mac] || null;
			seen_2g[ckey] = true;
			let cb = (hcs.bytes && hcs.bytes.rx != null) ? (to_i(hcs.bytes.rx, 0) + to_i(hcs.bytes.tx, 0)) : ((nl && nl.rx_bytes != null) ? (to_i(nl.rx_bytes, 0) + to_i(nl.tx_bytes, 0)) : 0);
			let cp = (hcs.packets && hcs.packets.rx != null) ? (to_i(hcs.packets.rx, 0) + to_i(hcs.packets.tx, 0)) : ((nl && nl.rx_packets != null) ? (to_i(nl.rx_packets, 0) + to_i(nl.tx_packets, 0)) : 0);
			let bps = 0, pps = 0, tp = traffic_prev[ckey];
			if (tp && now > tp.ts && cb >= tp.b && cp >= tp.p) { let dt = now - tp.ts; bps = (cb - tp.b) / dt; pps = (cp - tp.p) / dt; }
			traffic_prev[ckey] = { ts: now, b: cb, p: cp };

			if (cfg.exclude[mac] || state.quarantine[ckey] || state.cooldown[ckey] || state.verifying[ckey]) continue;
			let ext = hcs.extended_capabilities;
			let has_btm = (type(ext) == "array" && length(ext) >= 3 && ((to_i(ext[2], 0) & 8) != 0)) || !!(conn_clients[lk] && conn_clients[lk][mac] && conn_clients[lk][mac]["bss-transition-management"]);
			if (has_btm && ap_btm && (hcs.vht === true || hcs.he === true)) continue;
			if (bps >= C.bps || pps >= C.pps) { delete scen_a_hits[ckey]; continue; }
			let lrssi = (hcs.signal != null) ? to_i(hcs.signal, 0) : ((nl && nl.signal != null) ? to_i(nl.signal, 0) : 0);
			if (lrssi >= 0) continue;

			let mode = "", tpeer = null, best_r = -999;
			for (let rk, rv in (gc[mac] || {})) {
				if (substr(rk, 0, 8) == "hostapd." || !rv || rv.signal == null) continue;
				let rm = remote_info[rk], pip = split(rk, "#")[0];
				if (!rm || rm.ssid != ssid || to_i(rm.freq, 0) <= 0 || to_i(rm.freq, 0) >= 3000) continue;
				if (to_i(rm.max_assoc, 0) > 0 && to_i(rm.n_assoc, 0) >= to_i(rm.max_assoc, 0)) continue;
				if (!state.peers[pip] || state.peers[pip].state != "ONLINE") continue;
				let rs = to_i(rv.signal, -999); if (rs > best_r) best_r = rs;
			}
			let txp = (nl && nl.tx_packets) ? to_i(nl.tx_packets, 0) : ((hcs.packets && hcs.packets.tx) ? to_i(hcs.packets.tx, 0) : 0);
			let txf = (nl && nl.tx_failed != null) ? to_i(nl.tx_failed, 0) : 0;
			let sa_weak = (best_r >= -68 && lrssi <= -74 && (best_r - lrssi) >= 12);
			let sa_fail = (best_r >= -55 && lrssi <= -66 && (best_r - lrssi) >= 20 && txp >= 50 && txf * 100 >= txp * 10);
			if (sa_weak || sa_fail) {
				scen_a_hits[ckey] = (scen_a_hits[ckey] || 0) + 1;
				if (scen_a_hits[ckey] >= 3) mode = "Scenario-A";
			} else delete scen_a_hits[ckey];

			let csec = (nl && nl.connected_time != null) ? to_i(nl.connected_time, -1) : ((conn_clients[lk] && conn_clients[lk][mac] && conn_clients[lk][mac].connected != null) ? int(to_i(conn_clients[lk][mac].connected, 0) / 1000) : -1);
			if (!mode) {
				for (let ip, p in state.peers) {
					if (p.state != "SWEEPING" || p.sweep_kicks >= C.sweep_cap || (p.sweep_done && p.sweep_done[ckey]) || !live_2g_peer(ssid, remote_info, ip)) continue;
					p.sweep_samples = p.sweep_samples || {};
					let wk = false;
					if (p.sweep_reason == "B-Reboot") wk = (lrssi <= -76 && csec >= 0 && csec <= (p.outage_dur + 120));
					else if (p.sweep_reason == "B-ColdStart") {
						let rtx = (nl && nl.tx_rate_kbps > 0) ? nl.tx_rate_kbps : ((hcs.rate && hcs.rate.tx > 0) ? ((hcs.rate.tx > 100000) ? int(hcs.rate.tx / 100) : hcs.rate.tx) : 0);
						wk = (lrssi <= -78) || (lrssi <= -76 && ((txp > 0 && txf * 100 > txp * 5) || (rtx > 0 && rtx <= 13000)));
					}
					if (!wk) { delete p.sweep_samples[ckey]; continue; }
					sw_pend[ip] = true;
					if (p.sweep_samples[ckey] == null) { p.sweep_samples[ckey] = now; continue; }
					if ((now - p.sweep_samples[ckey]) >= 5) { mode = p.sweep_reason; tpeer = ip; break; }
				}
			}
			if (!mode && manual_sweep && manual_sweep.active && manual_sweep.kicks < C.sweep_cap && !manual_sweep.done[ckey]) {
				if (lrssi <= -76) {
					sw_pend["__m__"] = true;
					if (manual_sweep.samples[ckey] == null) manual_sweep.samples[ckey] = now;
					else if ((now - manual_sweep.samples[ckey]) >= 5) { mode = "B-Manual"; tpeer = "__m__"; }
				} else delete manual_sweep.samples[ckey];
			}
			if (!mode || kicked) continue;

			if (!nl || nl.inactive_time == null) nl = lazy_iw(L_if, mac, m) || nl;
			let inact = (nl && nl.inactive_time != null) ? to_i(nl.inactive_time, -1) : -1;
			if (inact < 0 || inact > C.awake_ms) continue;

			let live_ri = m ? remote_info : (ub_call("usteer", "remote_info", null, null) || {});
			if (!live_2g_peer(ssid, live_ri, (tpeer && tpeer != "__m__") ? tpeer : null)) {
				if (tpeer && tpeer != "__m__" && state.peers[tpeer]) { state.peers[tpeer].state = "ONLINE"; state_dirty = true; }
				continue;
			}
			ub_call("hostapd." + L_if, "del_client", { addr: mac, reason: 5, deauth: true, ban_time: cfg.ban_time }, m);
			state.verifying[ckey] = { mac: mac, iface: L_if, kicked_at: now, mode: mode, local_rssi: lrssi };
			state.iot_rebinds = (state.iot_rebinds || 0) + 1;
			delete scen_a_hits[ckey]; kicked = true;
			if (tpeer == "__m__" && manual_sweep) { manual_sweep.kicks++; manual_sweep.done[ckey] = true; }
			else if (tpeer && state.peers[tpeer]) { state.peers[tpeer].sweep_kicks++; state.peers[tpeer].sweep_done[ckey] = true; }
			log_ev(now, "iot_rebind:" + mode, mac + "@" + L_if + " rssi=" + lrssi);
		}
	}

	for (let ip, p in state.peers)
		if (p.state == "SWEEPING" && (p.sweep_kicks >= C.sweep_cap || (now - p.sweep_started) >= 120 || ((now - p.sweep_started) >= 9 && !sw_pend[ip]))) {
			p.state = "ONLINE"; p.sweep_reason = ""; p.sweep_done = {}; p.sweep_samples = {}; state_dirty = true;
		}
	if (manual_sweep && manual_sweep.active && (manual_sweep.kicks >= C.sweep_cap || (now - manual_sweep.started) >= 120 || ((now - manual_sweep.started) >= 9 && !sw_pend["__m__"])))
		manual_sweep = null;

	// Sub-module 3: Peer-Verified 5/6 GHz Sticky Client Safety Net
	let s56_thr = S56_PROF[cfg.roaming_profile] || null;
	if (!s56_thr) {
		if (length(keys(state.sticky56_pending || {})) > 0) { state.sticky56_pending = {}; state_dirty = true; }
		sticky56_hits = {};
	} else {
		let pend_keys = keys(state.sticky56_pending || {});
		for (let ckey in pend_keys) {
			let pend = state.sticky56_pending[ckey];
			if (!pend) continue;
			let on_loc = !!(hc_map[pend.iface] && hc_map[pend.iface][pend.mac]);
			if (!on_loc || peer_connected(gc, pend.mac)) {
				delete state.sticky56_pending[ckey];
				delete sticky56_hits[ckey];
				state.sticky56_btm_success = (state.sticky56_btm_success || 0) + 1;
				state.cooldown[ckey] = now + C.cd_ttl;
				log_ev(now, "sticky56_btm_ok", ckey);
				continue;
			}
			if ((now - pend.sent_at) >= C.s56_btm_stale) {
				delete state.sticky56_pending[ckey];
				state_dirty = true;
			}
		}

		let seen_s56 = {}, k11_cache = load_11k_cache(now, m);
		for (let lk, lv in local_info) {
			if (substr(lk, 0, 8) != "hostapd." || !lv || to_i(lv.freq, 0) < 5000) continue;
			let L_if = substr(lk, 8), ssid = lv.ssid || "";
			if (!ssid) continue;
			let ap_btm = ap_has_btm(L_if, m);
			let clients_if = hc_map[L_if] || {};
			for (let mac, hcs in clients_if) {
				if (!valid_mac(mac) || dual_macs[mac]) continue;
				let ckey = mac + "@" + L_if;
				seen_s56[ckey] = true;
				let nl = (nl_c[L_if] && nl_c[L_if][mac]) ? nl_c[L_if][mac] : null;
				let tr = sample_traffic(ckey, now, hcs, nl);
				if (cfg.exclude[mac] || state.quarantine[ckey] || state.cooldown[ckey] || state.verifying[ckey]) {
					sticky56_hits[ckey] = 0;
					if (state.sticky56_pending[ckey]) { delete state.sticky56_pending[ckey]; state_dirty = true; }
					continue;
				}
				let inact = (nl && nl.inactive_time != null) ? to_i(nl.inactive_time, -1) : ((hcs.inactive_time != null) ? to_i(hcs.inactive_time, -1) : -1);
				if (inact < 0 && !m && tr.pps >= C.voip_const_pps && tr.avg_pkt < C.voip_max_pkt) {
					let iw_st = lazy_iw(L_if, mac, m);
					if (iw_st && iw_st.inactive_time != null) inact = to_i(iw_st.inactive_time, -1);
				}
				let voip = is_voip_burst(tr, inact) || (tr.bps >= C.bps && tr.rx_bps >= 8192 && tr.tx_bps >= 8192);
				let high_bps = (tr.bps >= C.bps);
				let lrssi = (hcs.signal != null) ? to_i(hcs.signal, 0) : ((nl && nl.signal != null) ? to_i(nl.signal, 0) : ((gc[mac] && gc[mac][lk] && gc[mac][lk].signal != null) ? to_i(gc[mac][lk].signal, 0) : 0));
				let chosen = (lrssi < 0 && lrssi < s56_thr.local_max) ? best_sticky56_peer(mac, ssid, lrssi, s56_thr, gc, remote_info, k11_cache) : null;

				let pend = state.sticky56_pending[ckey];
				if (pend) {
					if (voip || high_bps) {
						delete state.sticky56_pending[ckey]; sticky56_hits[ckey] = 0; state_dirty = true;
						continue;
					}
					if ((now - pend.sent_at) < C.s56_btm_wait) continue;
					delete state.sticky56_pending[ckey]; state_dirty = true;
					if (!chosen) { sticky56_hits[ckey] = 0; continue; }
					let live_ri = m ? remote_info : (ub_call("usteer", "remote_info", null, null) || {});
					if (!live_peer_ok(chosen.rk, ssid, live_ri)) { sticky56_hits[ckey] = 0; continue; }
					ub_call("hostapd." + L_if, "del_client", { addr: mac, reason: 5, deauth: true, ban_time: C.s56_ban_time }, m);
					state.verifying[ckey] = { mac: mac, iface: L_if, kicked_at: now, mode: "Sticky56", local_rssi: lrssi };
					state.sticky56_rebinds = (state.sticky56_rebinds || 0) + 1;
					sticky56_hits[ckey] = 0;
					log_ev(now, "sticky56_rebind", mac + "@" + L_if + " rssi=" + lrssi + " peer=" + chosen.rs + " via=btm_fallback");
					continue;
				}

				if (voip || !chosen) { sticky56_hits[ckey] = 0; continue; }
				sticky56_hits[ckey] = (sticky56_hits[ckey] || 0) + 1;
				if (sticky56_hits[ckey] < C.s56_hits) continue;

				let live_ri = m ? remote_info : (ub_call("usteer", "remote_info", null, null) || {});
				if (!live_peer_ok(chosen.rk, ssid, live_ri)) { sticky56_hits[ckey] = 0; continue; }

				let c_btm = client_has_btm(hcs, conn_clients[lk], mac);
				if (ap_btm && c_btm) {
					let nr = build_rrm_nr(live_ri[chosen.rk] || chosen.rm);
					let btm_p = { addr: mac, disassociation_imminent: true, abridged: true, disassociation_timer: C.s56_btm_timer };
					if (nr) btm_p.neighbors = [ nr ];
					ub_call("hostapd." + L_if, "bss_transition_request", btm_p, m);
					state.sticky56_pending[ckey] = { mac: mac, iface: L_if, sent_at: now, target: chosen.rk, local_rssi: lrssi, peer_rssi: chosen.rs };
					state.sticky56_btm_sent = (state.sticky56_btm_sent || 0) + 1;
					sticky56_hits[ckey] = 0;
					log_ev(now, "sticky56_btm", mac + "@" + L_if + " rssi=" + lrssi + " peer=" + chosen.rs);
				} else if (!high_bps) {
					ub_call("hostapd." + L_if, "del_client", { addr: mac, reason: 5, deauth: true, ban_time: C.s56_ban_time }, m);
					state.verifying[ckey] = { mac: mac, iface: L_if, kicked_at: now, mode: "Sticky56", local_rssi: lrssi };
					state.sticky56_rebinds = (state.sticky56_rebinds || 0) + 1;
					sticky56_hits[ckey] = 0;
					log_ev(now, "sticky56_rebind", mac + "@" + L_if + " rssi=" + lrssi + " peer=" + chosen.rs + " via=direct");
				} else {
					sticky56_hits[ckey] = 0;
				}
			}
		}
		let hkeys = keys(sticky56_hits);
		for (let ck in hkeys) if (!seen_s56[ck]) delete sticky56_hits[ck];
	}

	for (let ck in keys(traffic_prev)) {
		let tp = traffic_prev[ck];
		if (!tp || !seen_sta[ck] || (now - tp.ts) > 60) delete traffic_prev[ck];
	}
	for (let ck in keys(scen_a_hits)) {
		if (!seen_2g[ck] || !scen_a_hits[ck]) delete scen_a_hits[ck];
	}

	save_state();
	write_status(now, true, true, 0, "active", "");
	return "ok";
}

// ---- CLI Actions & Selftest ----
function cmd_status() {
	if (is_qsdk(null)) { printf("%J\n", { supported: false, running: false, reason: "qsdk_unsupported" }); return 0; }
	let cfg = load_cfg(null), en = (cfg.enabled != "0"), lm = (cfg.uci_lm == "1") ? 1 : 0;
	last_profile = cfg.roaming_profile;
	let st = rjson(STATE_DIR + "/status.json");
	if (st) {
		if (st.running && st.pid && !fs.stat("/proc/" + st.pid + "/stat")) st.running = false;
		st.enabled = en;
		st.roaming_profile = cfg.roaming_profile;
		if (!st.running) {
			st.local_mode = lm;
			st.state = (lm == 1) ? "solo_idle" : (!en ? "disabled" : "stopped");
			st.reason = (lm == 1) ? "solo_mode" : (!en ? "iot_rebind_disabled" : (st.reason || "not_running"));
		} else if (!en) {
			st.state = "disabled";
			st.reason = "iot_rebind_disabled";
		}
		printf("%J\n", st);
		return 0;
	}
	printf("%J\n", status_obj(time(), false, en, lm, (lm == 1) ? "solo_idle" : (!en ? "disabled" : "stopped"), (lm == 1) ? "solo_mode" : (!en ? "iot_rebind_disabled" : "not_running")));
	return 0;
}

function cmd_trigger() {
	let ts = time();
	awrite(STATE_DIR + "/trigger.req", ts + "\n", 0o600);
	printf("%J\n", { status: "ok", action: "trigger", queued: true, ts: ts });
	return 0;
}

function cmd_reset_quarantine() {
	let cleared = 0, s = rjson(STATE_DIR + "/state.json");
	if (s && type(s.quarantine) == "object") { cleared = length(keys(s.quarantine)); s.quarantine = {}; awrite(STATE_DIR + "/state.json", sprintf("%J\n", s), 0o600); }
	let st = rjson(STATE_DIR + "/status.json");
	if (st) { st.quarantined = {}; st.quarantined_count = 0; awrite(STATE_DIR + "/status.json", sprintf("%J\n", st), 0o600); }
	awrite(STATE_DIR + "/reset.req", time() + "\n", 0o600);
	printf("%J\n", { status: "ok", action: "reset-quarantine", cleared: cleared });
	return 0;
}

function cmd_mock_run() {
	let m = rjson(MOCK_PATH);
	if (!m) { printf("%J\n", { ok: false, error: "invalid_mock_json" }); return 1; }
	let ticks = (type(m.ticks) == "array") ? m.ticks : [m];
	mock_actions = []; load_state(read_boot_id(ticks[0]));
	for (let tk in ticks) {
		if (is_qsdk(tk)) { write_status(tk.now || time(), false, false, 1, "stopped", "qsdk_unsupported"); break; }
		if (run_tick(tk.now != null ? to_i(tk.now, 0) : time(), tk) == "exit") break;
	}
	awrite(STATE_DIR + "/actions.json", sprintf("%J\n", mock_actions), 0o600);
	printf("%J\n", { ok: true, actions: mock_actions, status: rjson(STATE_DIR + "/status.json") });
	return 0;
}

function cmd_daemon() {
	if (MOCK_PATH != "") return cmd_mock_run();
	if (is_qsdk(null)) { awrite(STATE_DIR + "/status.json", sprintf("%J\n", { supported: false, running: false, reason: "qsdk_unsupported" }), 0o600); return 0; }
	if (!ubus || !uloop) { awrite(STATE_DIR + "/status.json", sprintf("%J\n", { supported: false, running: false, reason: "ucode_unavailable" }), 0o600); return 0; }
	ensure_dir(STATE_DIR); load_state(read_boot_id(null)); uloop.init();
	let shutdown = (rsn) => {
		if (shutting_down) return;
		shutting_down = true;
		save_state();
		let cfg = load_cfg(null), en = (cfg.enabled != "0"), lm = (cfg.uci_lm == "1") ? 1 : 0;
		let st_lbl = (lm == 1) ? "solo_idle" : (!en ? "disabled" : "stopped");
		let out_rsn = (type(rsn) == "string" && rsn != "") ? rsn : ((lm == 1) ? "solo_mode" : (!en ? "iot_rebind_disabled" : "stopped"));
		write_status(time(), false, en, lm, st_lbl, out_rsn);
		if (tick_timer) tick_timer.cancel();
		uloop.end();
	};
	let s1 = uloop.signal("SIGTERM", () => shutdown("")), s2 = uloop.signal("SIGINT", () => shutdown("")), loop_fn = null;
	loop_fn = () => { if (shutting_down) return; if (run_tick(time(), null) == "exit") { shutdown("usteer_not_active"); return; } tick_timer = uloop.timer(C.tick_ms, loop_fn); };
	tick_timer = uloop.timer(50, loop_fn); uloop.run();
	return 0;
}

function cmd_selftest() {
	let prev = STATE_DIR; STATE_DIR = rpath("/tmp/ark-roam-rebind-selftest." + MY_PID); ensure_dir(STATE_DIR);
	let checks = [], sys = { "phy1-ap0": { master: "br-lan", ifindex: 12 }, "lan3": { master: "br-lan", ifindex: 5 } };
	let li = { "hostapd.phy0-ap0": { ssid: "CASA_ARK", freq: 2412 }, "hostapd.phy1-ap0": { ssid: "Casa_5G", freq: 5180 } };
	let rh = { "192.168.73.1": { id: -1394428793 } };
	let ri = { "192.168.73.1#hostapd.phy0-ap0": { ssid: "CASA_ARK", freq: 2462, bssid: "aa:bb:cc:dd:ee:01", max_assoc: 0, n_assoc: 1 }, "192.168.73.1#hostapd.phy1-ap0": { ssid: "Casa_5G", freq: 5220, bssid: "aa:bb:cc:dd:ee:02", max_assoc: 0, n_assoc: 1 } };
	let mk = (t, gc, h, fdb, nl) => ({ now: t, uptime: 500, boot_id: "st", qsdk: false, mutation_lock: false, config: { iot_rebind_enabled: "1", local_mode: "0" }, usteer: { get_config: { local_mode: false }, local_info: li, remote_hosts: rh, remote_info: ri, get_clients: gc, connected_clients: {} }, hostapd: h, hostapd_btm: { "phy0-ap0": true }, sysfs: sys, fdb: fdb, nl80211: nl });
	load_state("st");
	let zgc = { "11:22:33:44:55:66": { "hostapd.phy1-ap0": { connected: true, signal: -75 }, "192.168.73.1#hostapd.phy1-ap0": { connected: true, signal: -52 } } };
	let znl = { "phy1-ap0": { "11:22:33:44:55:66": { inactive_time: 5000, connected_time: 60 } } };
	mock_actions = []; run_tick(1000, mk(1000, zgc, {}, [{ lladdr: "11:22:33:44:55:66", master: "br-lan", dev: "phy1-ap0", ifindex: 12, state: 2, flags: 32 }], znl));
	push(checks, { name: "zombie_apb_sleep_protected", ok: length(mock_actions) == 0 });
	mock_actions = []; run_tick(1003, mk(1003, zgc, {}, [{ lladdr: "11:22:33:44:55:66", master: "br-lan", dev: "lan3", ifindex: 5, state: 2, flags: 0 }], znl));
	push(checks, { name: "zombie_apa_fdb_purged", ok: length(mock_actions) == 1 && mock_actions[0].reason == 3 && mock_actions[0].ban_time == null });
	mock_actions = [];
	let sgc = { "aa:bb:cc:11:22:33": { "hostapd.phy0-ap0": { connected: true, signal: -76 }, "192.168.73.1#hostapd.phy0-ap0": { connected: false, signal: -60 } } };
	let sh = { "phy0-ap0": { clients: { "aa:bb:cc:11:22:33": { signal: -76, ht: true, vht: false, he: false, extended_capabilities: [], bytes: { rx: 100, tx: 100 }, packets: { rx: 2, tx: 2 } } } } };
	let snl = { "phy0-ap0": { "aa:bb:cc:11:22:33": { inactive_time: 1000, connected_time: 200 } } };
	for (let t in [1006, 1009, 1012]) run_tick(t, mk(t, sgc, sh, [], snl));
	push(checks, { name: "scenario_a_3ticks_ban6000", ok: length(mock_actions) == 1 && mock_actions[0].reason == 5 && mock_actions[0].ban_time == 6000 });
	run_tick(1022, mk(1022, sgc, sh, [], snl));
	push(checks, { name: "quarantine_24h_on_return", ok: state.quarantine["aa:bb:cc:11:22:33@phy0-ap0"] != null });
	// Sub-module 3 selftest: isolated 5G protected + Firm BTM -> fallback del_client(5000)
	mock_actions = [];
	let mk56 = (t, gc, h, btm, prof) => ({ now: t, uptime: 500, boot_id: "st", qsdk: false, mutation_lock: false, config: { iot_rebind_enabled: "1", local_mode: "0" }, roaming: { profile: prof || "residential" }, usteer: { get_config: { local_mode: false }, local_info: li, remote_hosts: rh, remote_info: ri, get_clients: gc, connected_clients: {} }, hostapd: h, hostapd_btm: btm, sysfs: sys, fdb: [], nl80211: {} });
	let iso5 = { "de:ad:be:ef:00:01": { "hostapd.phy1-ap0": { connected: true, signal: -85 } } };
	let isoh = { "phy1-ap0": { clients: { "de:ad:be:ef:00:01": { signal: -85, extended_capabilities: [0, 0, 8], bytes: { rx: 10, tx: 10 }, packets: { rx: 1, tx: 1 } } } } };
	for (let t in [1030, 1033, 1036]) run_tick(t, mk56(t, iso5, isoh, { "phy1-ap0": true }, "residential"));
	push(checks, { name: "sticky56_isolated_protected", ok: length(mock_actions) == 0 });
	mock_actions = [];
	let st5 = { "de:ad:be:ef:00:02": { "hostapd.phy1-ap0": { connected: true, signal: -84 }, "192.168.73.1#hostapd.phy1-ap0": { connected: false, signal: -66 } } };
	let sth = { "phy1-ap0": { clients: { "de:ad:be:ef:00:02": { signal: -84, extended_capabilities: [0, 0, 8], bytes: { rx: 10, tx: 10 }, packets: { rx: 1, tx: 1 } } } } };
	for (let t in [1040, 1043, 1046]) run_tick(t, mk56(t, st5, sth, { "phy1-ap0": true }, "residential"));
	let btm_ok = (length(mock_actions) == 1 && mock_actions[0].method == "bss_transition_request" && mock_actions[0].disassociation_imminent === true && mock_actions[0].disassociation_timer == 100 && length(mock_actions[0].neighbors) == 1);
	run_tick(1049, mk56(1049, st5, sth, { "phy1-ap0": true }, "residential"));
	let wait_ok = (length(mock_actions) == 1);
	run_tick(1056, mk56(1056, st5, sth, { "phy1-ap0": true }, "residential"));
	let fb_ok = (wait_ok && length(mock_actions) == 2 && mock_actions[1].reason == 5 && mock_actions[1].ban_time == 5000);
	push(checks, { name: "sticky56_btm_then_fallback", ok: btm_ok && fb_ok });
	let prune_ok = (traffic_prev["de:ad:be:ef:00:01@phy1-ap0"] == null && traffic_prev["aa:bb:cc:11:22:33@phy0-ap0"] == null && length(keys(scen_a_hits)) == 0);
	let ri_5only = { "192.168.73.1#hostapd.phy1-ap0": ri["192.168.73.1#hostapd.phy1-ap0"] };
	let st5_only = { "de:ad:be:ef:00:09": { "hostapd.phy1-ap0": { connected: true, signal: -84 }, "192.168.73.1#hostapd.phy1-ap0": { connected: false, signal: -65 } } };
	let sth_only = { "phy1-ap0": { clients: { "de:ad:be:ef:00:09": { signal: -84, extended_capabilities: [0, 0, 8], bytes: { rx: 10, tx: 10 }, packets: { rx: 1, tx: 1 } } } } };
	let tk_5only = mk56(1200, st5_only, sth_only, { "phy1-ap0": true }, "residential");
	tk_5only.usteer.remote_info = ri_5only;
	run_tick(1200, tk_5only);
	let p56_ok = (state.peers["192.168.73.1"].state == "ONLINE" && best_sticky56_peer("de:ad:be:ef:00:09", "Casa_5G", -84, S56_PROF.residential, st5_only, ri_5only) != null);
	push(checks, { name: "heap_prune_and_56only_peer", ok: prune_ok && p56_ok });
	let ok = true; for (let c in checks) if (!c.ok) ok = false;
	for (let f in (fs.lsdir(STATE_DIR) || [])) fs.unlink(STATE_DIR + "/" + f);
	fs.rmdir(STATE_DIR); STATE_DIR = prev;
	printf("%J\n", { ok: ok, passed: length(filter(checks, c => c.ok)), total: length(checks), checks: checks });
	return ok ? 0 : 1;
}

let action = ARGV[0] || "status";
if (action == "daemon") exit(cmd_daemon());
else if (action == "status") exit(cmd_status());
else if (action == "trigger") exit(cmd_trigger());
else if (action == "reset-quarantine") exit(cmd_reset_quarantine());
else if (action == "tick") exit(cmd_mock_run());
else if (action == "selftest") exit(cmd_selftest());
else { warn("Usage: ark-roam-rebind <daemon|status|trigger|reset-quarantine|tick|selftest>\n"); exit(2); }
