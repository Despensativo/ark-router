#!/usr/bin/ucode
// /usr/lib/ark/ark-pppoe-padt.uc
// ARK Router — Ledger de Sessao PPPoE Anti-Crash + Injetor Raw L2 PADT Pre-PADI (RFC 2516 §5.5)

let fs = require("fs");

const ETH_P_PPPOE_DISC = 0x8863;
const ETH_P_8021Q = 0x8100;
const PPPOE_VER_TYPE = 0x11;
const PPPOE_CODE_PADT = 0xA7;
const TAG_HOST_UNIQ = 0x0103;
const TAG_GENERIC_ERROR = 0x0203;

function root_path(p) {
	let r = getenv("ARK_ROOT") || "";
	if (r == "")
		return p;
	if (substr(r, -1) == "/")
		r = substr(r, 0, length(r) - 1);
	return r + p;
}

function mkdir_p(dir_path) {
	if (!dir_path || dir_path == "/")
		return true;
	if (fs.stat(dir_path))
		return true;
	let parts = split(dir_path, "/");
	let cur = (substr(dir_path, 0, 1) == "/") ? "" : ".";
	for (let p in parts) {
		if (p == "")
			continue;
		cur = cur + "/" + p;
		if (!fs.stat(cur))
			fs.mkdir(cur, 0o755);
	}
	return true;
}

function detect_byteorder() {
	let forced = getenv("ARK_PROC_BYTEORDER") || "";
	if (forced == "little" || forced == "big")
		return forced;
	let p = fs.popen("uname -m 2>/dev/null");
	let arch = p ? trim(p.read("all") || "") : "";
	if (p)
		p.close();
	if (match(arch, /^(mips(64)?|ppc|powerpc|m68k|s390)/) && !match(arch, /(el|le)$/))
		return "big";
	return "little";
}

function u16_be(val) {
	return chr((val >> 8) & 0xff, val & 0xff);
}

function u16_le(val) {
	return chr(val & 0xff, (val >> 8) & 0xff);
}

function proc_sid_to_u16(id_hex, byteorder) {
	let raw = hex("0x" + trim(id_hex)) & 0xffff;
	let wire = (byteorder == "little") ? u16_le(raw) : u16_be(raw);
	return ((ord(wire, 0) << 8) | ord(wire, 1)) & 0xffff;
}

function parse_mac(mac_str) {
	let parts = split(lc(trim(mac_str || "")), ":");
	if (length(parts) != 6)
		return null;
	let out = "";
	for (let p in parts) {
		if (!match(p, /^[0-9a-f]{2}$/))
			return null;
		out += chr(hex("0x" + p) & 0xff);
	}
	return out;
}

function hex_to_bytes(hex_str) {
	let clean = lc(replace(hex_str || "", /[^0-9a-fA-F]/g, ""));
	if (clean == "" || (length(clean) % 2) != 0)
		return "";
	let out = "";
	for (let i = 0; i < length(clean); i += 2)
		out += chr(hex("0x" + substr(clean, i, 2)) & 0xff);
	return out;
}

function bytes_to_hex(buf) {
	let out = "";
	for (let i = 0; i < length(buf); i++)
		out += sprintf("%02x", ord(buf, i));
	return out;
}

function split_vlan_device(dev) {
	let m = match(dev || "", /^(.+)\.([0-9]+)$/);
	if (m) {
		let vid = int(m[2]);
		if (vid >= 1 && vid <= 4094)
			return [m[1], vid];
	}
	return [dev, null];
}

function parse_proc_net_pppoe(content, byteorder) {
	let sessions = [];
	for (let raw_line in split(content || "", "\n")) {
		let line = trim(raw_line);
		if (line == "" || index(line, "Id ") == 0)
			continue;
		let fields = split(line, /\s+/);
		if (length(fields) < 3)
			continue;
		let sid = proc_sid_to_u16(fields[0], byteorder);
		if (sid == 0)
			continue;
		push(sessions, {
			proc_id_hex: uc(fields[0]),
			session_id: sid,
			session_id_hex: sprintf("0x%04x", sid),
			ac_mac: lc(fields[1]),
			device: fields[2]
		});
	}
	return sessions;
}

function parse_network_uci_pppoe() {
	let cfg = fs.readfile(root_path("/etc/config/network")) || "";
	let ifaces = {};
	let cur = null;
	for (let raw_line in split(cfg, "\n")) {
		let line = trim(raw_line);
		let m_if = match(line, /^config\s+interface\s+['"]?([a-zA-Z0-9_]+)['"]?/);
		if (m_if) {
			cur = m_if[1];
			ifaces[cur] = ifaces[cur] || {};
			continue;
		}
		if (match(line, /^config\s+/)) {
			cur = null;
			continue;
		}
		if (!cur)
			continue;
		let m_opt = match(line, /^option\s+([a-zA-Z0-9_]+)\s+['"]?([^'"]*)['"]?/);
		if (m_opt)
			ifaces[cur][m_opt[1]] = trim(m_opt[2]);
	}
	let out = {};
	for (let name, obj in ifaces) {
		if (obj.proto == "pppoe") {
			let dev = obj.device || obj.ifname || "";
			if (dev != "")
				out[name] = {
					device: dev,
					host_uniq: obj.host_uniq || ""
				};
		}
	}
	return out;
}

function read_mac_for_device(dev, parent_dev) {
	for (let cand in [dev, parent_dev]) {
		if (!cand)
			continue;
		let raw = trim(fs.readfile(root_path("/sys/class/net/" + cand + "/address")) || "");
		if (parse_mac(raw))
			return lc(raw);
	}
	return "";
}

function load_ledger(path) {
	let raw = fs.readfile(path);
	if (!raw)
		return {};
	try {
		let obj = json(raw);
		return (type(obj) == "object") ? obj : {};
	} catch (e) {
		return {};
	}
}

function same_identity(a, b) {
	if (type(a) != "object" || type(b) != "object")
		return false;
	for (let k in ["session_id", "ac_mac", "cpe_mac", "device", "parent_dev", "vlan_id", "host_uniq_hex"]) {
		if (a[k] != b[k])
			return false;
	}
	return true;
}

function update_ledger_if_changed(ledger_path, iface, entry) {
	let ledger = load_ledger(ledger_path);
	if (same_identity(ledger[iface], entry))
		return false;
	ledger[iface] = entry;
	let dir = replace(ledger_path, /\/[^\/]+$/, "");
	mkdir_p(dir);
	let tmp_path = ledger_path + ".tmp";
	let f = fs.open(tmp_path, "w", 0o600);
	if (!f)
		return false;
	f.write(sprintf("%J", ledger));
	f.flush();
	f.close();
	fs.rename(tmp_path, ledger_path);
	return true;
}

function build_pppoe_tlv(tag_type, val_bytes) {
	return u16_be(tag_type) + u16_be(length(val_bytes)) + val_bytes;
}

function build_padt_frame(ac_mac, cpe_mac, sid, vlan_id, host_uniq_hex, generic_error) {
	if (sid < 1 || sid > 0xffff)
		return null;
	let dst = parse_mac(ac_mac);
	let src = parse_mac(cpe_mac);
	if (!dst || !src)
		return null;

	let payload = "";
	let hu = hex_to_bytes(host_uniq_hex || "");
	if (length(hu) > 0)
		payload += build_pppoe_tlv(TAG_HOST_UNIQ, hu);
	if (generic_error && length(generic_error) > 0)
		payload += build_pppoe_tlv(TAG_GENERIC_ERROR, generic_error);

	let pppoe_hdr = chr(PPPOE_VER_TYPE, PPPOE_CODE_PADT) + u16_be(sid) + u16_be(length(payload));
	let eth_hdr = dst + src;
	if (vlan_id != null && vlan_id >= 1 && vlan_id <= 4094)
		eth_hdr += u16_be(ETH_P_8021Q) + u16_be(vlan_id & 0x0fff) + u16_be(ETH_P_PPPOE_DISC);
	else
		eth_hdr += u16_be(ETH_P_PPPOE_DISC);

	return eth_hdr + pppoe_hdr + payload;
}

function send_padt_raw(tx_dev, frame, cpe_mac, vlan_id) {
	let sockmod = null;
	try {
		sockmod = require("socket");
	} catch (e) {
		sockmod = null;
	}
	if (!sockmod || !sockmod.AF_PACKET || !sockmod.SOCK_RAW)
		return false;
	let sock = sockmod.create(sockmod.AF_PACKET, sockmod.SOCK_RAW, 0);
	if (!sock)
		return false;
	let eth_proto = (vlan_id != null && vlan_id >= 1 && vlan_id <= 4094) ? ETH_P_8021Q : ETH_P_PPPOE_DISC;
	if (!sock.bind({ family: sockmod.AF_PACKET, interface: tx_dev, address: cpe_mac, protocol: eth_proto })) {
		sock.close();
		return false;
	}
	let sent = sock.send(frame);
	sock.close();
	return (sent != null && sent > 0);
}

function wait_for_carrier(tx_dev, max_iters) {
	let cpath = root_path("/sys/class/net/" + tx_dev + "/carrier");
	for (let i = 0; i < max_iters; i++) {
		let val = trim(fs.readfile(cpath) || "");
		if (val == "1")
			return true;
		sleep(100);
	}
	return trim(fs.readfile(cpath) || "") == "1";
}

function cmd_record(target_iface) {
	let byteorder = detect_byteorder();
	let proc_txt = fs.readfile(root_path("/proc/net/pppoe")) || "";
	let sessions = parse_proc_net_pppoe(proc_txt, byteorder);
	let uci_map = parse_network_uci_pppoe();
	let ledger_path = root_path("/etc/ark-pppoe-ledger.json");
	let updated = 0;

	for (let s in sessions) {
		let matched_iface = null;
		let host_uniq_hex = "";
		for (let ifname, cfg in uci_map) {
			if (cfg.device == s.device) {
				matched_iface = ifname;
				host_uniq_hex = lc(replace(cfg.host_uniq || "", /[^0-9a-fA-F]/g, ""));
				break;
			}
		}
		if (!matched_iface)
			matched_iface = s.device;
		if (target_iface && target_iface != "" && matched_iface != target_iface)
			continue;

		let parts = split_vlan_device(s.device);
		let parent_dev = parts[0];
		let vlan_id = parts[1];
		let cpe_mac = read_mac_for_device(s.device, parent_dev);
		if (cpe_mac == "")
			continue;

		let entry = {
			session_id: s.session_id,
			session_id_hex: s.session_id_hex,
			ac_mac: s.ac_mac,
			cpe_mac: cpe_mac,
			device: s.device,
			parent_dev: parent_dev,
			vlan_id: vlan_id,
			host_uniq_hex: host_uniq_hex
		};
		if (update_ledger_if_changed(ledger_path, matched_iface, entry))
			updated++;
	}
	printf("%J\n", { status: "ok", updated: updated, ledger: ledger_path });
	return 0;
}

function is_session_active(ifname, entry, active_sessions) {
	if (fs.stat(root_path("/sys/class/net/pppoe-" + ifname)))
		return true;
	let want_sid = int(entry.session_id || 0);
	let want_ac = lc(entry.ac_mac || "");
	let want_ppp = "pppoe-" + ifname;
	for (let s in active_sessions) {
		if (s.device == want_ppp)
			return true;
		if (want_sid > 0 && s.session_id == want_sid && (want_ac == "" || lc(s.ac_mac) == want_ac))
			return true;
	}
	return false;
}

function cmd_flush(target_iface) {
	let ledger_path = root_path("/etc/ark-pppoe-ledger.json");
	let ledger = load_ledger(ledger_path);
	let dry_run = (getenv("ARK_PPPOE_PADT_DRY_RUN") == "1") || ((getenv("ARK_ROOT") || "") != "");
	let force = (getenv("ARK_PPPOE_PADT_FORCE") == "1");
	let test_guard = (getenv("ARK_PPPOE_PADT_TEST_GUARD") == "1");
	let byteorder = detect_byteorder();
	let active_sessions = parse_proc_net_pppoe(fs.readfile(root_path("/proc/net/pppoe")) || "", byteorder);
	let out_path = getenv("ARK_PPPOE_PADT_OUT") || "";
	let sent_list = [];
	let skipped_active = [];

	for (let ifname, entry in ledger) {
		if (target_iface && target_iface != "" && ifname != target_iface)
			continue;
		if ((!dry_run || test_guard) && !force && is_session_active(ifname, entry, active_sessions)) {
			push(skipped_active, {
				iface: ifname,
				session_id_hex: entry.session_id_hex,
				reason: "session_active"
			});
			continue;
		}
		let dev_exists = fs.stat(root_path("/sys/class/net/" + entry.device));
		let tx_dev = dev_exists ? entry.device : (entry.parent_dev || entry.device);
		let tag_vlan = dev_exists ? null : entry.vlan_id;
		let frame = build_padt_frame(entry.ac_mac, entry.cpe_mac, entry.session_id, tag_vlan, entry.host_uniq_hex, "");
		if (!frame)
			continue;

		let carrier_ok = wait_for_carrier(tx_dev, dry_run ? 1 : 20);
		if ((!dry_run || test_guard) && !force) {
			active_sessions = parse_proc_net_pppoe(fs.readfile(root_path("/proc/net/pppoe")) || "", byteorder);
			if (is_session_active(ifname, entry, active_sessions)) {
				push(skipped_active, {
					iface: ifname,
					session_id_hex: entry.session_id_hex,
					reason: "session_active_post_wait"
				});
				continue;
			}
		}
		let pulses = 0;
		if (dry_run || carrier_ok) {
			for (let i = 0; i < 2; i++) {
				if (dry_run) {
					pulses++;
				} else if (send_padt_raw(tx_dev, frame, entry.cpe_mac, tag_vlan)) {
					pulses++;
				}
				if (i == 0)
					sleep(150);
			}
		}
		push(sent_list, {
			iface: ifname,
			tx_dev: tx_dev,
			vlan_id: tag_vlan,
			session_id_hex: entry.session_id_hex,
			ac_mac: entry.ac_mac,
			cpe_mac: entry.cpe_mac,
			carrier_ok: carrier_ok,
			pulses: pulses,
			frame_hex: bytes_to_hex(frame)
		});
	}

	let res = { status: "ok", dry_run: dry_run, flushed: sent_list, skipped_active: skipped_active };
	if (out_path != "")
		fs.writefile(out_path, sprintf("%J\n", res));
	printf("%J\n", res);
	return 0;
}

function cmd_status(target_iface) {
	let ledger = load_ledger(root_path("/etc/ark-pppoe-ledger.json"));
	let active = parse_proc_net_pppoe(fs.readfile(root_path("/proc/net/pppoe")) || "", detect_byteorder());
	if (target_iface && target_iface != "") {
		let filtered = {};
		if (ledger[target_iface])
			filtered[target_iface] = ledger[target_iface];
		ledger = filtered;
	}
	printf("%J\n", { status: "ok", ledger: ledger, active_proc_pppoe: active });
	return 0;
}

function run_self_test() {
	let le = parse_proc_net_pppoe("Id Address Device\n00004200 70:72:cf:aa:bb:cc eth1.10\n", "little");
	if (length(le) != 1 || le[0].session_id != 0x0042)
		return 1;
	let be = parse_proc_net_pppoe("Id Address Device\n00000042 70:72:cf:aa:bb:cc eth0.10\n", "big");
	if (length(be) != 1 || be[0].session_id != 0x0042)
		return 1;

	let f1 = build_padt_frame("70:72:cf:aa:bb:cc", "00:11:22:33:44:55", 0x1234, null, "", "");
	if (bytes_to_hex(f1) != "7072cfaabbcc001122334455886311a712340000")
		return 1;

	let f2 = build_padt_frame("70:72:cf:aa:bb:cc", "00:11:22:33:44:55", 0x0042, 10, "deadbeef", "");
	if (bytes_to_hex(f2) != "7072cfaabbcc0011223344558100000a886311a70042000801030004deadbeef")
		return 1;

	print("OK\n");
	return 0;
}

let action = ARGV[0] || "status";
let arg1 = ARGV[1] || "";

if (action == "--self-test")
	exit(run_self_test());
else if (action == "record")
	exit(cmd_record(arg1));
else if (action == "flush")
	exit(cmd_flush(arg1));
else if (action == "status")
	exit(cmd_status(arg1));
else {
	warn("Usage: ark-pppoe-padt <record|flush|status|--self-test> [iface]\n");
	exit(2);
}
