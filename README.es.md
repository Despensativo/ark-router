<p align="center">
  <img src="docs/screenshots/ark-router-banner.jpg" alt="ARK Router v3.0.0 — Suite de Optimización y Tema LuCI Moderno para OpenWrt" width="100%">
</p>

# ARK Router v3.0.0 — Motores Propios eBPF/Rust, Control de Bufferbloat y LuCI Turbo para OpenWrt

<p align="center">
  <a href="https://openwrt.org/"><img src="https://img.shields.io/badge/OpenWrt-19.07%20a%2025.12.7-00B5E2?logo=openwrt&logoColor=white" alt="OpenWrt 19.07 a 25.12.7"></a>
  <a href="https://github.com/Despensativo/ark-router/releases/tag/v3.0.0"><img src="https://img.shields.io/badge/release-v3.0.0-16A34A.svg" alt="Release v3.0.0"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT%20%2F%20GPL--2.0%20(eBPF)-green.svg" alt="MIT / GPL-2.0"></a>
  <img src="https://img.shields.io/badge/UI-PT--BR%20%2F%20EN%20%2F%20ES-blue" alt="Interfaz Trilingüe PT-BR / EN / ES">
  <img src="https://img.shields.io/badge/eBPF-ARM64%20BTF%3Dn-7C3AED" alt="eBPF BTF=n">
</p>

<p align="center">
  <b>🌐 Idiomas / Languages / Idiomas:</b><br>
  <a href="README.md">🇧🇷 <b>Português (Brasil)</b></a> &nbsp;•&nbsp;
  <a href="README.en.md">🇺🇸 <b>English</b></a> &nbsp;•&nbsp;
  <a href="README.es.md">🇪🇸 <b>Español</b></a>
</p>

---

**ARK Router v3.0.0** es una suite integral de optimización de red, control de bufferbloat, Full-Cone NAT1 blindado y un tema LuCI moderno ultra-rápido para **OpenWrt** (`19.07` a `25.12.7`, compatible con `fw4`/nftables y `fw3`/iptables).

> **Versión Oficial Activa**: **`v3.0.0`** (consulte [`VERSION`](VERSION) y [Releases](https://github.com/Despensativo/ark-router/releases/tag/v3.0.0)).
>
> **Guía Completa desde Cero (PT-BR):** **[`docs/INSTALL_ZERO_TO_HERO_V3.md`](docs/INSTALL_ZERO_TO_HERO_V3.md)**
>
> **Kernel Quirúrgico Complementario (`25.12.7-ark7`):** desbloquea **PPPoE 4Q lockless**, **`cake_mq` multi-núcleo + SFO post-`ifb`**, **DSA BQL multi-gigabit** y **`mt76 -r5` Wi-Fi** en `Acer Predator Connect W6x` o `Cudy WR3000 v1 (16 MB)` en **[`Despensativo/ark-router-kernel`](https://github.com/Despensativo/ark-router-kernel)**.

---

## Novedades de la `v3.0.0`

### 1. QoS Tri-Engine
- **⚡ Opción 3 — `ARK Shaper v2` (C/eBPF TCX + Rust `#![no_std]`)**: motor propio en [`ebpf/ark-shaper/`](ebpf/ark-shaper/) (GPL-2.0) con pacing **EDT** en microsegundos, protección **VIP Full-MTU** para juegos/VoIP/ACKs (hasta `1600 B`), **Escudo Anti-Torrent Swarm** automático, **Hybrid Autorate** y soporte nativo para **PPPoE `4Q` lockless**. Distribuido mediante **`ark-ebpf-engines-aarch64.apk`** en ARM64 Linux `>= 6.6` (e integrado en `/rom` en las ROMs `ark7`).
- **🛡️ Opción 1 — `CAKE (Layer Cake / DiffServ4)`**: equidad por dispositivo (`dual-srchost` / `dual-dsthost`), `nat`, `wash` y `no-split-gso`.
- **🚀 Opción 2 — `HFSC + FQ-CoDel Turbo`**: curvas jerárquicas en tiempo real (`1:10` `< 1 ms`) para baja latencia en cualquier arquitectura (`x86_64`, `MIPS`, `ARMv7`, `ARM64`).

### 2. `ARK Cone v1.0` (Full-Cone NAT1 + Escudo Anti-Port-Sweep, `BTF=n`)
- Motor propio en [`ebpf/ark-cone/`](ebpf/ark-cone/) (C/eBPF + Rust, GPL-2.0) **sin requerir `CONFIG_DEBUG_INFO_BTF`** — compatible incluso con routers **16 MB SPI-NOR**.
- Preserva puertos `1:1` (`1024–65535`) para consolas (PSN/Xbox/Switch), WhatsApp y Discord, sincroniza **UPnP/NAT-PMP** en vivo y bloquea escaneos inversos (**Anti-Port-Sweep**).

### 3. UI v3 Turbo y RPC `ucode` Fast-Path
- **Code-splitting AMD nativo**: núcleo ligero (`overview.js`) + 4 chunks bajo demanda (`system`, `wan-adv`, `wifi-adv`, `extras`).
- **Tree-shaking i18n trilingüe** (`7.518` claves PT-BR, EN y ES).
- **Navegación mobile-first en 5 pestañas inferiores** + módulo `ucode` (`ark.turbo`) + `uhttpd` turbo (`max_requests=16`, `http_keepalive=20`).

### 4. Blindaje OTA e Instalación Segura
- **`owut` / `attendedsysupgrade*` eliminados** en todos los perfiles (`full`, `lite`, `ap`) para proteger los kernels ARK.
- **Central Kernel OTA** con pre-chequeo anti-brick, feeds híbridos local+remoto y bloqueo anti-downgrade (`ahead_of_catalog`).
- **Valores por defecto seguros `0/0/0`** en instalaciones nuevas e **importación automática de `sqm.wan1`** al actualizar desde `v2.2.x`.
- **Correcciones OpenWrt `25.12.7` (`apk 3.0.5`)**: pre-stop seguro de `mwan3`, eliminación de `ksmbd-utils` (fusionado en `ksmbd-server`), `kmod-sched` + `kmod-sched-bpf` integrados y guardas *fail-closed*.

---

## Instalación Rápida

### Opción A — OpenWrt `25.12.7` Oficial (Panel v3.0 + eBPF ARM64)
```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | sh
```
- Detecta automáticamente `apk` (`25.x`) u `opkg` (`19.07`–`24.10`).
- Instala **`ark-ebpf-engines-aarch64.apk`** automáticamente en **ARM64 (`aarch64`) Linux `>= 6.6`**.
- Perfiles manuales: `ARK_ROUTER_PROFILE=full`, `ARK_ROUTER_PROFILE=lite`, o `ARK_ROUTER_PROFILE=ap` (AP/Satélite Mesh).

### Opción B — ROMs Completas `25.12.7-ark7` (Acer W6x `-stock` / Cudy WR3000 v1 `16 MB`)
Descargue las imágenes validadas en **[`Despensativo/ark-router-kernel/releases`](https://github.com/Despensativo/ark-router-kernel/releases)** y siga [`docs/INSTALL_ZERO_TO_HERO_V3.md`](docs/INSTALL_ZERO_TO_HERO_V3.md).

### Descargas Manuales
Todos los paquetes `.apk`, `.ipk`, `ark-ebpf-engines-aarch64.apk` y `sha256sums-v3.0.0.txt` están en la release **[`v3.0.0`](https://github.com/Despensativo/ark-router/releases/tag/v3.0.0)**.

---

## Licencias

- **Panel LuCI, tema y scripts**: licencia **MIT** ([`LICENSE`](LICENSE)).
- **Motores eBPF/Rust (`ebpf/ark-shaper/`, `ebpf/ark-cone/`)**: licencia **GPL-2.0-only**.
