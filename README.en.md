<p align="center">
  <img src="docs/screenshots/ark-router-banner.jpg" alt="ARK Router v3.0.0 — Optimization Suite and Modern LuCI Theme for OpenWrt" width="100%">
</p>

# ARK Router v3.0.0 — Custom eBPF/Rust Engines, Bufferbloat Control & Turbo LuCI for OpenWrt

<p align="center">
  <a href="https://openwrt.org/"><img src="https://img.shields.io/badge/OpenWrt-19.07%20to%2025.12.7-00B5E2?logo=openwrt&logoColor=white" alt="OpenWrt 19.07 to 25.12.7"></a>
  <a href="https://github.com/Despensativo/ark-router/releases/tag/v3.0.0"><img src="https://img.shields.io/badge/release-v3.0.0-16A34A.svg" alt="Release v3.0.0"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT%20%2F%20GPL--2.0%20(eBPF)-green.svg" alt="MIT / GPL-2.0"></a>
  <img src="https://img.shields.io/badge/UI-PT--BR%20%2F%20EN%20%2F%20ES-blue" alt="Trilingual Interface PT-BR / EN / ES">
  <img src="https://img.shields.io/badge/eBPF-ARM64%20BTF%3Dn-7C3AED" alt="eBPF BTF=n">
</p>

<p align="center">
  <b>🌐 Languages / Idiomas / Idiomas:</b><br>
  <a href="README.md">🇧🇷 <b>Português (Brasil)</b></a> &nbsp;•&nbsp;
  <a href="README.en.md">🇺🇸 <b>English</b></a> &nbsp;•&nbsp;
  <a href="README.es.md">🇪🇸 <b>Español</b></a>
</p>

---

**ARK Router v3.0.0** is an all-in-one network optimization suite, bufferbloat controller, hardened Full-Cone NAT1 engine, and ultra-fast mobile-first LuCI theme for **OpenWrt** (`19.07` through `25.12.7`, with native `fw4`/nftables and `fw3`/iptables support).

> **Active Official Release**: **`v3.0.0`** (see [`VERSION`](VERSION) and [Releases](https://github.com/Despensativo/ark-router/releases/tag/v3.0.0)).
>
> **Zero-to-Hero Setup Guide (PT-BR):** **[`docs/INSTALL_ZERO_TO_HERO_V3.md`](docs/INSTALL_ZERO_TO_HERO_V3.md)**
>
> **Companion Surgical Kernel (`25.12.7-ark7`):** unlock **4Q lockless PPPoE**, **multi-core `cake_mq` + post-`ifb` SFO**, **multi-gigabit DSA BQL**, and **`mt76 -r5` Wi-Fi** on `Acer Predator Connect W6x` or `Cudy WR3000 v1 (16 MB)` at **[`Despensativo/ark-router-kernel`](https://github.com/Despensativo/ark-router-kernel)**.

---

## What's New in `v3.0.0`

### 1. Tri-Engine QoS
- **⚡ Option 3 — `ARK Shaper v2` (C/eBPF TCX + `#![no_std]` Rust)**: custom engine in [`ebpf/ark-shaper/`](ebpf/ark-shaper/) (GPL-2.0) featuring microsecond **EDT pacing**, **VIP Full-MTU** protection for gaming/VoIP/ACKs (configurable up to `1600 B`), automatic **Anti-Torrent Swarm Shield**, **Hybrid Autorate**, and native **4-queue lockless PPPoE** support. Automatically shipped via **`ark-ebpf-engines-aarch64.apk`** on ARM64 Linux `>= 6.6` (and prebuilt in `/rom` on `ark7` images).
- **🛡️ Option 1 — `CAKE (Layer Cake / DiffServ4)`**: automatic per-host fairness (`dual-srchost` / `dual-dsthost`), `nat`, `wash`, and `no-split-gso`.
- **🚀 Option 2 — `HFSC + FQ-CoDel Turbo`**: hierarchical real-time curves (`1:10` `< 1 ms`) for low-latency gaming on every architecture (`x86_64`, `MIPS`, `ARMv7`, `ARM64`).

### 2. `ARK Cone v1.0` (Full-Cone NAT1 + Anti-Port-Sweep, `BTF=n`)
- Custom C/eBPF + Rust engine in [`ebpf/ark-cone/`](ebpf/ark-cone/) (GPL-2.0) requiring **no `CONFIG_DEBUG_INFO_BTF`** — runs even on **16 MB SPI-NOR** routers!
- Preserves `1:1` ports (`1024–65535`) for consoles (PSN/Xbox/Switch), WhatsApp, and Discord, syncs **UPnP/NAT-PMP** dynamically, and blocks reverse port scanning (**Anti-Port-Sweep**).

### 3. UI v3 Turbo & `ucode` Fast-Path RPC
- **Native AMD code-splitting**: lightweight eager `overview.js` + 4 on-demand lazy chunks (`system`, `wan-adv`, `wifi-adv`, `extras`).
- **Tree-shaken triple i18n** (`7,518` keys across PT-BR, EN, and ES).
- **Mobile-first 5-tab bottom nav** + `ucode` RPC (`ark.turbo`) + `uhttpd` turbo (`max_requests=16`, `http_keepalive=20`).

### 4. Kernel OTA Shield & Safe Fresh Installs
- **`owut` / `attendedsysupgrade*` removed** across all flavors (`full`, `lite`, `ap`) to protect custom ARK kernels from accidental overwrites.
- **Kernel OTA Center** with anti-brick preflight checks, hybrid local+remote feed detection, and anti-downgrade guard (`ahead_of_catalog`).
- **Safe `0/0/0` fresh-install defaults** (never throttles a 1G/2.5G link before you enter plan speeds) and **automatic `sqm.wan1` import** when upgrading from `v2.2.x`.
- **OpenWrt `25.12.7` (`apk 3.0.5`) fixes**: safe `mwan3` pre-stop, dropped `ksmbd-utils` (merged into `ksmbd-server`), bundled `kmod-sched` + `kmod-sched-bpf`, and fail-closed UI/backend dependency guards.

---

## Quick Installation

### Option A — Stock OpenWrt `25.12.7` (Panel v3.0 + ARM64 eBPF Companion)
```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | sh
```
- Auto-detects `apk` (`25.x`) or `opkg` (`19.07`–`24.10`).
- Automatically installs **`ark-ebpf-engines-aarch64.apk`** on **ARM64 (`aarch64`) Linux `>= 6.6`**.
- Manual profile overrides: `ARK_ROUTER_PROFILE=full`, `ARK_ROUTER_PROFILE=lite`, or `ARK_ROUTER_PROFILE=ap` (lean AP/Mesh satellite).

### Option B — Full `25.12.7-ark7` ROMs (Acer W6x `-stock` / Cudy WR3000 v1 `16 MB`)
Download validated hardware images at **[`Despensativo/ark-router-kernel/releases`](https://github.com/Despensativo/ark-router-kernel/releases)** and follow [`docs/INSTALL_ZERO_TO_HERO_V3.md`](docs/INSTALL_ZERO_TO_HERO_V3.md).

### Manual Assets
All `.apk`, `.ipk`, `ark-ebpf-engines-aarch64.apk`, and `sha256sums-v3.0.0.txt` artifacts live on the **[`v3.0.0` Release page](https://github.com/Despensativo/ark-router/releases/tag/v3.0.0)**.

---

## Licenses

- **LuCI panel, theme & shell scripts**: **MIT** ([`LICENSE`](LICENSE)).
- **eBPF/Rust engines (`ebpf/ark-shaper/`, `ebpf/ark-cone/`)**: **GPL-2.0-only**.
