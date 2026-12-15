# ARK Router package profiles

ARK Router is published in three mutually exclusive package profiles: **Lite** (`luci-app-ark-router`), **Full** (`luci-app-ark-router-full`), and **AP Satellite** (`luci-app-ark-router-ap`).

Automatic install/update profile selection:

| Router resources / installed package | Selected profile |
| --- | --- |
| `luci-app-ark-router-ap` already installed (or explicit `ARK_ROUTER_PROFILE=ap`) | AP (`luci-app-ark-router-ap`, preserved on auto-updates) |
| RAM >= 480000 KB and `/overlay` free >= 35000 KB (AArch64) | Full (`luci-app-ark-router-full`) |
| Anything below that | Lite (`luci-app-ark-router`) |

### Storage Guardrails (`install.sh` & package `preinst`)

To eliminate risks of flash exhaustion, filesystem write locks and LuCI corruption, strict pre-flight checks are enforced both in the shell installer and inside package `preinst` scripts:

- **Full Profile (`luci-app-ark-router-full`)**:
  - Hard cutoff: requires **>= 35 MB free `/overlay`** (`FULL_MIN_OVERLAY_KB=35000`).
  - If free space is below 35 MB, installation immediately aborts before downloading or unpacking. This prevents heavy Go/Rust binaries (notably `speedtest-go` ~24 MiB and `zerotier` ~3.5 MiB) from filling the flash.
- **Lite Profile (`luci-app-ark-router`)**:
  - Hard cutoff: requires **>= 3.5 MB free `/overlay`** (`LITE_MIN_OVERLAY_KB=3500`).
  - Warning zone (**3.5 MB to 6.0 MB free**): Designed for **16 MB SPI Flash** devices (e.g., Cudy WR3000 v1, D-Link DGL-5500, TP-Link Archer C6/C7) whose clean factory overlay space is typically ~4.0 MB to 5.2 MB. The installer displays an advisory warning and safely installs the ~1.8 MB package while preserving > 1.5 MB of critical overlay space for UCI configuration persistence.
  - Hard block (**< 3.5 MB free**): Installation is rejected with an error instructing the user to free space before proceeding.
- **AP Satellite Profile (`luci-app-ark-router-ap`)**:
  - Hard cutoff: requires **>= 1.5 MB free `/overlay`** (`AP_MIN_OVERLAY_KB=1500`, warning under `2500 KB`).
  - Purpose-built for Access Points and mesh satellites with constrained 16 MB SPI flash (such as Cudy WR3000 v1 running `wpad-mbedtls` + `usteer` + `bridger`). It omits ~3.3 MB unpacked of edge-router hard dependencies (`mwan3`, `sqm`, `tc-full`, `miniupnpd`, `nlbwmon`, `irqbalance`, `kmod-tun`), raising real JFFS2 free margin on 16 MB APs to ~2.7–3.0 MiB.
  - Mutual exclusion: `CONFLICTS` / `Replaces` / `!pkg` + `provides:luci-app-ark-router-any=1` across all three flavors (`luci-app-ark-router`, `luci-app-ark-router-full`, `luci-app-ark-router-ap`).
  - Lean `postinst`: does not enable edge-router daemons (`ark-pppoe-early`, `ark-zerotier-ram`, `ark-firewall-guard`).

### Module Evolution & Resource Budgeting Rules

When adding, removing, or refactoring ARK Router modules:
1. **Adding Modules to Lite**: Any new module must be lightweight (POSIX shell or minified JS < 150 KB). Compiled binaries MUST NOT be made mandatory flash dependencies in Lite; they must execute from volatile `/tmp` (RAM). If unpacked Lite footprint grows beyond 2.0 MB, the 3.5 MB cutoff must be adjusted upwards.
2. **Adding Modules to Full**: Modules must fit comfortably within the 35 MB overlay ceiling.
3. **Removing Modules**: When removing dependencies from `Makefile` (`DEPENDS`), update package size measurements, remove orphaned conffiles, and adjust thresholds if significant space is reclaimed.

The SSH installer accepts `ARK_ROUTER_PROFILE=auto|lite|full|ap`; `auto` is the default. The dashboard self-updater uses the same check: it preserves **AP** whenever `luci-app-ark-router-ap` is installed (so AP nodes never pull `mwan3`/`sqm` on update) and keeps **Full** when Full is already installed. Older pre-profile installs can move to Full automatically when the router meets the Full thresholds; otherwise they update to Lite.

## Lite: routers with less than 256 MB RAM

File aliases:

- `luci-app-ark-router.apk`
- `luci-app-ark-router-lite.apk`
- `luci-app-ark-router-<version>-r1.apk`
- `luci-app-ark-router-lite-<version>-r1.apk`

Internal package name: `luci-app-ark-router`.

Default dependencies:

| Package | Purpose | Measured installed size on tested APK firmware |
| --- | --- | ---: |
| `luci-base` | LuCI base UI/runtime | 725 KiB |
| `rpcd` | LuCI RPC backend | 61 KiB |
| `nlbwmon` | per-device traffic accounting | 46 KiB |
| `tc-full` | full traffic-control tool | 468 KiB |
| `kmod-sched-act-police` | upload policing action for guest limits | 13 KiB |
| `libbpf1` | dependency pulled by `tc-full` | 360 KiB |
| `libelf1` | dependency pulled by `tc-full` | 92 KiB |
| `luci-app-package-manager` | package manager UI | 33 KiB |
| `luci-app-attendedsysupgrade` | attended upgrade UI | 21 KiB |
| `attendedsysupgrade-common` | attended upgrade backend helper | 604 B |
| `owut` | OpenWrt upgrade helper | 86 KiB |
| `luci-app-nlbwmon` | original LuCI traffic report page | 36 KiB |
| `luci-app-sqm` | SQM LuCI UI | 9402 B |
| `sqm-scripts` | SQM backend scripts | 67 KiB |
| `kmod-ifb` | ingress shaping support | 11 KiB |
| `kmod-sched-cake` | CAKE qdisc | 36 KiB |
| `luci-app-mwan3` | Multi-WAN LuCI UI | 33 KiB |
| `mwan3` | Multi-WAN backend | 140 KiB |
| `luci-app-upnp` | UPnP LuCI UI | 13 KiB |
| `miniupnpd-nftables` | UPnP/NAT-PMP daemon | 185 KiB |
| `kmod-tun` | VPN/tunnel support | 64 KiB |
| `irqbalance` | distributes interrupts across CPU cores (in Makefile DEPENDS) | 114 KiB |
| `iwinfo` / `libiwinfo-data` | Wi-Fi analysis/status | 1 B / 17 KiB on tested firmware |
| `ca-bundle` | Mozilla root CA bundle for strict HTTPS self-updates & APIs | about 130 KiB |
| `curl` | HTTPS client for strict TLS downloads & telemetry | about 70 KiB |

Expected extra installed footprint beyond LuCI base: about 2.0 MB, depending on what is already present in the firmware.

Runtime notes:

- The dedicated multi-Starlink orchestration module is embedded in both profiles. Lite keeps the shell/UI footprint small and downloads the approximately 1.4 MB AArch64 telemetry client to `/tmp` only on first use. Full carries that client persistently at `/usr/bin/starlink-dish`, so telemetry survives reboot and does not need an initial Internet download.
- Starlink diagnostics and alignment visualization are part of that embedded module; no separate LuCI Starlink package or cloud account is required. The optional `/starlink/` page is LAN-only, read-only and disabled by default.
- Each dish is queried sequentially through a temporary `192.168.100.1/32` route bound to its selected WAN. A lock prevents two panels from changing that host route simultaneously, and the previous route is restored after success, failure or interruption.
- `nlbwmon` measured around 1 MB RSS on the tested router.
- Guest download limits use `tbf`.
- Guest upload limits use `tc police`, which requires `tc-full` and `kmod-sched-act-police`.
- AdBlock on Lite runs in Cloud Anycast mode: it leverages upstream specialized Anycast DNS providers (Cloudflare Family, Quad9 Security, OpenDNS, CleanBrowsing, Control D, NextDNS) combined with dnsmasq's 10,000-entry memory super-cache (~1.5 MB RAM) and a zero-overhead custom domain blacklist.
- Per-device bandwidth limits are managed via `nftables` in the `forward` chain, featuring an automated RFC 1918 private subnet bypass so local LAN transfers (NAS, Plex, printers) run unthrottled at full physical wire/Wi-Fi speed.
- The package manager, OpenWrt update helpers, SQM/CAKE, Multi-WAN, UPnP, uHTTPd management, Wi-Fi info, TLS CA bundle (`ca-bundle`), `curl` and tunnel support are included because each item is under 1 MB on the tested firmware. Optional PT-BR LuCI translation packages (`luci-i18n-*-pt-br`) are installed conditionally by `install.sh` only on Portuguese locales.
- ZeroTier and speed tests remain installable from the dashboard.

## Full: routers with 512 MB RAM or more

File aliases:

- `luci-app-ark-router-full.apk`
- `luci-app-ark-router-full-<version>-r1.apk`

Internal package name: `luci-app-ark-router-full`.

Default dependencies:

| Package | Purpose | Measured installed size on tested APK firmware |
| --- | --- | ---: |
| Lite profile dependencies | dashboard, traffic accounting, guest limits, package manager, updater and sub-1 MB operational modules | about 1.9 MB extra |
| `zerotier` | lightweight remote access | 1001 KiB |
| `speedtest-go` | local speed test/calibration binary | 24 MiB |

Runtime notes:

- `zerotier-one` measured around 8 MB RSS on the tested router.
- `mwan3` monitors measured several small shell processes, roughly 1.5 MB RSS each on the tested router.
- `irqbalance` is tiny and fits comfortably on multicore routers such as the Cudy WR3000 class.
- `miniupnpd` measured around 1.2 MB RSS.
- `speedtest-go` is large on flash and should be avoided in Lite.
- AdGuard Home runs locally entirely in volatile RAM (`/tmp/adguardhome`) on port 3000 with a 64 MB memory cache and >1M rules, eliminating flash write fatigue and providing comprehensive per-device parental and SafeSearch controls.
- Speedify is not bundled. It is a licensed external runtime and remains managed by ARK Router as an optional RAM/internal/external install.

## AP Satellite: 16 MB Flash Access Points & Mesh Nodes

File aliases:

- `luci-app-ark-router-ap.apk` / `luci-app-ark-router-ap.ipk`
- `luci-app-ark-router-ap-<version>-r1.apk` / `luci-app-ark-router-ap-<version>-r1.ipk`

Internal package name: `luci-app-ark-router-ap`.

Default dependencies (`Makefile` & APK):

- `luci-base`, `rpcd`, `iwinfo`, `luci-app-package-manager`, `luci-app-attendedsysupgrade`, `attendedsysupgrade-common`, `owut`, `luci-app-uhttpd`, `luci-i18n-uhttpd-pt-br`.
- Explicitly excludes edge-router/QoS dependencies (`mwan3`, `sqm-scripts`, `luci-app-sqm`, `tc-full`, `kmod-ifb`, `kmod-sched-*`, `miniupnpd-nftables`, `luci-app-upnp`, `nlbwmon`, `luci-app-nlbwmon`, `irqbalance`, `kmod-tun`, `zerotier`, `jool`).
- Uses the same ARK dashboard payload and Wi-Fi/roaming/LED/cluster helpers, while keeping `preinst` at `>= 1500 KB` free `/overlay` and omitting `ark-pppoe-early`, `ark-zerotier-ram`, and `ark-firewall-guard` enablement in `postinst`. See [`docs/ARK_SMART_RRM_AND_ROAMING_PLAN.md`](ARK_SMART_RRM_AND_ROAMING_PLAN.md) for JFFS2 measurements.

## Tested addon version baseline

Baseline collected from the active APK-based OpenWrt test router on 2026-08-24. Treat this as a tested reference, not as a pinned dependency lock. OpenWrt snapshot/package feeds may publish newer package revisions.

| Package | Profile | Version/revision tested | Source state |
| --- | --- | --- | --- |
| `luci-base` | Lite + Full | `26.133.20346~e9ebca7` | installed |
| `rpcd` | Lite + Full | `2025.12.03~ffb9961c-r1` | installed |
| `nlbwmon` | Lite + Full | `2025.06.02~29236be6-r1` | installed |
| `tc-full` | Lite + Full | `6.18.0-r2` | installed |
| `kmod-sched-act-police` | Lite + Full | `6.12.87-r1` | installed |
| `libbpf1` | Lite + Full, pulled by `tc-full` | `1.6.2-r1` | installed |
| `libelf1` | Lite + Full, pulled by `tc-full` | `0.192-r1` | installed |
| `luci-app-package-manager` | Lite + Full | `26.133.20346~e9ebca7` | installed |
| `luci-app-attendedsysupgrade` | Lite + Full | `26.133.20346~e9ebca7` | installed |
| `attendedsysupgrade-common` | Lite + Full | `10` | installed |
| `owut` | Lite + Full | `2026.04.09~5d6760b5-r1` | installed |
| `luci-app-nlbwmon` | Lite + Full | `26.234.21967~42d72f7` | installed |
| `luci-app-sqm` | Lite + Full | `26.234.21967~42d72f7` | installed |
| `sqm-scripts` | Lite + Full, pulled by SQM | `1.7.2-r1` | installed |
| `kmod-ifb` | Lite + Full | `6.12.87-r1` | installed |
| `kmod-sched-cake` | Lite + Full | `6.12.87-r1` | installed |
| `luci-app-mwan3` | Lite + Full | `26.234.21967~42d72f7` | installed |
| `mwan3` | Lite + Full, pulled by LuCI MWAN3 | `2.12.0-r3` | installed |
| `luci-app-upnp` | Lite + Full | `26.234.21967~42d72f7` | installed |
| `miniupnpd-nftables` | Lite + Full | `2.3.9-r1` | installed |
| `luci-app-uhttpd` | Lite + Full | `26.234.21967~42d72f7` | installed |
| `kmod-tun` | Lite + Full | `6.12.87-r1` | installed |
| `irqbalance` | Lite + Full | `1.9.5-r1` | installed |
| `iwinfo` | Lite + Full | `2026.01.14~f5dd57a8-r1` | available in feed |
| `libiwinfo-data` | Lite + Full, pulled by Wi-Fi info | `2026.01.14~f5dd57a8-r1` | installed |
| `ca-bundle` | Lite + Full | feed latest | installed |
| `curl` | Lite + Full | feed latest | installed |
| `luci-i18n-uhttpd-pt-br` | AP only | `26.234.21967~42d72f7` | available in feed |
| `zerotier` | Full only | `1.16.0-r1` | installed |
| `speedtest-go` | Full only | `1.7.10-r1` | installed |

Refresh command for maintainers:

```sh
for p in luci-base rpcd nlbwmon tc-full kmod-sched-act-police libbpf1 libelf1 luci-app-package-manager luci-app-attendedsysupgrade attendedsysupgrade-common owut luci-app-nlbwmon luci-app-sqm sqm-scripts kmod-ifb kmod-sched-cake luci-app-mwan3 mwan3 luci-app-upnp miniupnpd-nftables luci-app-uhttpd kmod-tun irqbalance iwinfo libiwinfo-data ca-bundle curl luci-i18n-uhttpd-pt-br zerotier speedtest-go; do
  line="$(apk list --installed "$p" 2>/dev/null | head -n1)"
  state=installed
  if [ -z "$line" ]; then state=available; line="$(apk list "$p" 2>/dev/null | head -n1)"; fi
  first="${line%% *}"
  printf '%s | %s | %s\n' "$p" "${first#$p-}" "$state"
done
```
