#!/usr/bin/ucode
// ARK Router — Smooth Multi-Color Spectrum (Rainbow) Daemon for modern OpenWrt
// Native uloop event-driven engine: 0% CPU, 0 forks, analog color transitions

let fs = require("fs");
let uloop = require("uloop");
let uci = require("uci");

let rainbow_lut = [
	[255,0,0], [255,13,0], [255,25,0], [255,38,0], [255,51,0], [255,64,0], [255,77,0], [255,89,0], [255,102,0], [255,115,0],
	[255,128,0], [255,140,0], [255,153,0], [255,166,0], [255,178,0], [255,191,0], [255,204,0], [255,217,0], [255,229,0], [255,242,0],
	[255,255,0], [242,255,0], [230,255,0], [217,255,0], [204,255,0], [191,255,0], [178,255,0], [166,255,0], [153,255,0], [140,255,0],
	[128,255,0], [115,255,0], [102,255,0], [89,255,0], [77,255,0], [64,255,0], [51,255,0], [38,255,0], [26,255,0], [13,255,0],
	[0,255,0], [0,255,13], [0,255,25], [0,255,38], [0,255,51], [0,255,64], [0,255,77], [0,255,89], [0,255,102], [0,255,115],
	[0,255,128], [0,255,140], [0,255,153], [0,255,166], [0,255,179], [0,255,191], [0,255,204], [0,255,217], [0,255,229], [0,255,242],
	[0,255,255], [0,242,255], [0,229,255], [0,217,255], [0,204,255], [0,191,255], [0,178,255], [0,166,255], [0,153,255], [0,140,255],
	[0,128,255], [0,115,255], [0,102,255], [0,89,255], [0,76,255], [0,64,255], [0,51,255], [0,38,255], [0,25,255], [0,13,255],
	[0,0,255], [13,0,255], [25,0,255], [38,0,255], [51,0,255], [64,0,255], [76,0,255], [89,0,255], [102,0,255], [115,0,255],
	[128,0,255], [140,0,255], [153,0,255], [166,0,255], [179,0,255], [191,0,255], [204,0,255], [217,0,255], [230,0,255], [242,0,255],
	[255,0,255], [255,0,242], [255,0,230], [255,0,217], [255,0,204], [255,0,191], [255,0,179], [255,0,166], [255,0,153], [255,0,140],
	[255,0,128], [255,0,115], [255,0,102], [255,0,89], [255,0,77], [255,0,64], [255,0,51], [255,0,38], [255,0,26], [255,0,13]
];

let root_dir = getenv("ARK_ROOT") || "";
let led_base = (root_dir ? root_dir + "/sys/class/leds" : "/sys/class/leds");

// Detect AW21018 Matrix
let target_aw = null;
let aw_path = led_base + "/aw21018_led/led";
if (fs.stat(aw_path)) {
	target_aw = aw_path;
}

// Detect Multi-Color node
let target_multi = null;
let target_multi_dir = null;
let target_order = "rgb";
let target_max_br = 255;

let multi_candidates = [
	led_base + "/rgb:status",
	led_base + "/rgb_status"
];
let found_candidates = fs.glob(led_base + "/*/multi_intensity") || [];
for (let c in found_candidates) {
	push(multi_candidates, replace(c, "/multi_intensity", ""));
}

for (let dir in multi_candidates) {
	if (fs.stat(dir + "/multi_intensity")) {
		target_multi_dir = dir;
		target_multi = dir + "/multi_intensity";
		let idx_content = fs.readfile(dir + "/multi_index") || "";
		if (index(idx_content, "green") >= 0 && index(idx_content, "red") > index(idx_content, "green")) {
			target_order = "grb";
		} else if (index(idx_content, "blue") >= 0 && index(idx_content, "green") > index(idx_content, "blue")) {
			target_order = "bgr";
		} else {
			target_order = "rgb";
		}
		let mb = int(trim(fs.readfile(dir + "/max_brightness") || "255"));
		target_max_br = (mb > 0 && mb <= 65535) ? mb : 255;
		break;
	}
}

let step_count = length(rainbow_lut);
let current_interval = 40;

function ws2812b_rainbow_blocked(cursor) {
	if (root_dir != "" && getenv("ARK_TEST_WS2812B_GUARD") != "1") {
		return false;
	}
	let mod_dir = (root_dir ? root_dir + "/sys/module/leds_ws2812b" : "/sys/module/leds_ws2812b");
	if (!fs.stat(mod_dir)) {
		return false;
	}
	let allow_unsafe = cursor.get("system", "led_status", "allow_unsafe_ws2812b");
	if (allow_unsafe == "1") {
		return false;
	}
	let caps_path = (root_dir ? root_dir + "/sys/kernel/ark_caps" : "/sys/kernel/ark_caps");
	let caps_txt = fs.readfile(caps_path) || "";
	let caps_norm = " " + replace(replace(replace(caps_txt, "\n", " "), "\r", " "), "\t", " ") + " ";
	if (index(caps_norm, " spi_mt65xx_fix=1 ") >= 0) {
		return false;
	}
	system("logger -t ark-rainbowd 'Rainbow bloqueado por seguranca: leds_ws2812b sem spi_mt65xx_fix=1 (evita panic mtk_spi_interrupt_thread). Use system.led_status.allow_unsafe_ws2812b=1 para forcar.' >/dev/null 2>&1");
	return true;
}

function check_uci_config() {
	let uci_dir = getenv("UCI_CONFIG_DIR");
	let cursor = uci_dir ? uci.cursor(uci_dir) : uci.cursor();
	let enabled = cursor.get("system", "led_status", "enabled");
	let effect = cursor.get("system", "led_status", "effect");
	let speed = cursor.get("system", "led_status", "speed") || "normal";

	if (enabled == "0" || effect != "rainbow") {
		return false;
	}
	if (ws2812b_rainbow_blocked(cursor)) {
		return false;
	}

	if (speed == "fast") {
		current_interval = 20;
	} else if (speed == "slow") {
		current_interval = 70;
	} else {
		current_interval = 40;
	}
	return true;
}

if (!target_aw && !target_multi) {
	exit(0);
}

// Verify UCI enabled & rainbow effect BEFORE touching LED trigger/brightness (Night Mode safety)
if (!check_uci_config()) {
	exit(0);
}

// Initialize hardware node ONCE after confirming rainbow is enabled
if (target_multi_dir) {
	fs.writefile(target_multi_dir + "/trigger", "default-on\n");
	fs.writefile(target_multi_dir + "/brightness", target_max_br + "\n");
}

function write_step(step_idx) {
	let rgb = rainbow_lut[step_idx];
	let r = rgb[0], g = rgb[1], b = rgb[2];

	if (target_aw) {
		let hex = sprintf("%02x%02x%02x", r, g, b);
		let f = fs.open(target_aw, "a");
		if (f) {
			f.write("1 " + hex + " 1\n");
			f.flush();
			f.write("0 " + hex + " 1\n");
			f.flush();
			f.close();
		}
	}

	if (target_multi) {
		let payload = "";
		if (target_order == "grb") {
			payload = g + " " + r + " " + b + "\n";
		} else if (target_order == "bgr") {
			payload = b + " " + g + " " + r + "\n";
		} else {
			payload = r + " " + g + " " + b + "\n";
		}
		fs.writefile(target_multi, payload);
	}
}

// Fast test pass for sandbox test harness
if (getenv("ARK_TEST_SINGLE_PASS")) {
	for (let i = 0; i < step_count; i++) {
		write_step(i);
	}
	exit(0);
}

uloop.init();

let sigterm = uloop.signal(15, function() {
	uloop.end();
});
let sigint = uloop.signal(2, function() {
	uloop.end();
});

let current_step = 0;
let check_counter = 0;
let timer = null;

timer = uloop.timer(current_interval, function() {
	write_step(current_step);
	current_step = (current_step + 1) % step_count;

	// Check UCI every full cycle (120 steps)
	check_counter++;
	if (check_counter >= step_count) {
		check_counter = 0;
		if (!check_uci_config()) {
			uloop.end();
			return;
		}
	}

	timer.set(current_interval);
});

uloop.run();
exit(0);
