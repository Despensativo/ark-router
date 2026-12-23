# Installation Guide

> **Full Step-by-Step Zero-to-Hero Guide (PT-BR, v3.0.0 + `25.12.7-ark7`):** see [`docs/INSTALL_ZERO_TO_HERO_V3.md`](INSTALL_ZERO_TO_HERO_V3.md) covering OEM unlock, full ROMs, panel-only Stock OpenWrt, and AP Satellite/Mesh.

ARK Router is distributed as an OpenWrt LuCI package. It should be built with the OpenWrt SDK or buildroot that matches the target firmware.

## Requirements

- OpenWrt with LuCI.
- `rpcd`.
- `kmod-tun` for Speedify/VPN tunnel support. It is optional for the dashboard itself and is installed/verified only when Speedify/VPN tunneling is used.
- `nlbwmon` for per-device traffic accounting. Release package installs pull it as a dependency when the package manager can resolve it.
- `tc-full` and `kmod-sched-act-police` for complete guest/visitor bandwidth limits. They allow ARK Router to enforce both download and upload limits on the guest Wi-Fi interface.
- `iwinfo` is recommended for Wi-Fi intelligence features, but it is not a hard package dependency.
- BusyBox `ash`.
- Enough free RAM in `/tmp` if temporary speed-test calibration is used.

The pilot installation was tested on Cudy WR3000 v1 with OpenWrt 25.12.5 and standard LuCI / ARK Theme.

## Quick Install From GitHub Releases

When release packages are available, use:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | sh
```

This installs the automatically selected profile by default. The script defaults to `auto` mode: it detects `apk` or `opkg`, checks router RAM and free overlay space, tries the latest matching package from GitHub Releases and falls back to source installation if the package manager cannot resolve dependencies while offline. Re-running the same command updates ARK Router from the latest published release/source.

Automatic profile selection:

| Detected router resources / installed flavor | Selected profile | Storage Requirement |
| --- | --- | --- |
| `luci-app-ark-router-ap` already installed or `ARK_ROUTER_PROFILE=ap` | AP Satellite | >= 1.5 MB free `/overlay` (`1500 KB`) |
| AArch64 64-bit, RAM >= 480000 KB and /overlay free >= 35000 KB | Full | >= 35 MB free /overlay |
| Anything below that (or 32-bit `armv7l` / MIPS) | Lite | >= 3.5 MB free /overlay (warning under 6 MB) |

The installer and package preinst scripts enforce pre-flight storage safety checks:
- **Full**: Aborts if /overlay has less than 35 MB free (prevents speedtest-go from exhausting flash).
- **Lite**: Aborts if /overlay has less than 3.5 MB free. Displays an advisory warning when free space is between 3.5 MB and 6.0 MB (typical for 16 MB SPI flash devices like Cudy WR3000 v1).
- **AP Satellite**: Aborts if /overlay has less than 1.5 MB (`1500 KB`) free. Omits edge-router hard dependencies (`mwan3`, `sqm`, `tc-full`, `upnp`, `nlbwmon`, `irqbalance`, `kmod-tun`) for 16 MB SPI flash Access Points.

The thresholds can be overridden with `ARK_ROUTER_FULL_MIN_RAM_KB`, `ARK_ROUTER_FULL_MIN_OVERLAY_KB`, `ARK_ROUTER_LITE_MIN_OVERLAY_KB`, `ARK_ROUTER_LITE_WARN_OVERLAY_KB`, `ARK_ROUTER_AP_MIN_OVERLAY_KB`, and `ARK_ROUTER_AP_WARN_OVERLAY_KB`.

To force Lite:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_PROFILE=lite sh
```

To install the Full profile on a router with enough flash/RAM:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_PROFILE=full sh
```

To install the lean AP Satellite profile on a 16 MB flash Access Point / mesh satellite:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_PROFILE=ap sh
```

Release assets used by the installer:

| Profile | APK / IPK asset | Use case |
| --- | --- | --- |
| Lite | `luci-app-ark-router.apk` / `.ipk` | default router install; all sub-1 MB modules included; no ZeroTier/speedtest-go |
| Full | `luci-app-ark-router-full.apk` / `.ipk` | larger routers; Lite plus ZeroTier, Jool and speedtest-go |
| AP Satellite | `luci-app-ark-router-ap.apk` / `.ipk` | 16 MB SPI flash Access Points / mesh nodes; lean Wi-Fi/roaming deps without `mwan3`/`sqm`/`tc-full`/`upnp`/`nlbwmon`/`irqbalance`/`kmod-tun` |

If the release asset has not been generated yet, install or update from source:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_INSTALL_MODE=source sh
```

Or try release first and automatically fall back to source:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_INSTALL_MODE=auto sh
```

Source mode creates a temporary backup under `/tmp/ark-router-install-backup-*.tar.gz`, preserves existing `/etc/config/equipe_dashboard`, `/etc/config/equipe_devices` and `/etc/config/qos_equipe`, copies the repository `root/` files into the router and restarts LuCI services. It is useful for development and early testing, but it does not register an `apk`/`opkg` package. For public/stable installs, prefer published package assets.

ARK Router is not installed with an `.iso`. The router downloads or receives a package file built for OpenWrt:

- `.apk` on newer APK-based OpenWrt builds.
- `.ipk` on older OPKG-based OpenWrt builds.

See [`RELEASES.md`](RELEASES.md) for the GitHub Actions release flow.
Maintainers should also read [`PUBLISHING.md`](PUBLISHING.md) before publishing a new GitHub Release.

## Build Local APK With OpenWrt SDK

ARK Router is a LuCI/files package, so the local tested path uses the OpenWrt SDK `apk mkpkg` tool and does not compile firmware or kernel modules.

```sh
scripts/build-apk-wsl.sh
```

The script creates Lite, Full, and AP Satellite APK assets in `dist/sdk/`, including `luci-app-ark-router.apk`, `luci-app-ark-router-lite.apk`, `luci-app-ark-router-full.apk`, and `luci-app-ark-router-ap.apk`. It uses `scripts/build-apk-manual-wsl.sh` internally and requires the matching OpenWrt SDK only for the `apk` packaging tool/signing key.

For public distribution, build the `.apk` and `.ipk` packages locally and upload the verified artifacts directly to the GitHub Release (see [`PUBLISHING.md`](PUBLISHING.md)). The GitHub Actions workflow is retained only as an optional fallback.

## Install On The Router

Install the generated package with the package manager used by the target release.

```sh
apk add ./luci-app-ark-router-*.apk
/etc/init.d/rpcd restart
```

For `opkg` based releases:

```sh
opkg install ./luci-app-ark-router_*.ipk
/etc/init.d/rpcd restart
```

On OpenWrt **19.07** builds, prefer `scripts/install.sh` (which handles legacy feeds and optional dependencies automatically) or run `opkg install --force-depends ./luci-app-ark-router.ipk` if a kernel module is built in.

## Update From The Dashboard

Open **ARK Router → Recursos → Atualização do ARK Router** and click **Verificar atualização**.
If the GitHub Release version is newer than the installed version, ARK Router offers **Atualizar agora**.

The updater downloads from:

- Lite APK: `https://github.com/Despensativo/ark-router/releases/latest/download/luci-app-ark-router.apk`
- Full APK: `https://github.com/Despensativo/ark-router/releases/latest/download/luci-app-ark-router-full.apk`
- AP Satellite APK: `https://github.com/Despensativo/ark-router/releases/latest/download/luci-app-ark-router-ap.apk`
- OPKG equivalents when published: `luci-app-ark-router.ipk`, `luci-app-ark-router-full.ipk`, or `luci-app-ark-router-ap.ipk`

The dashboard updater also checks RAM, free overlay space, and installed flavor. If **AP** (`luci-app-ark-router-ap`) is already installed, it always preserves AP (never pulling `mwan3`/`sqm` on upgrade). If **Full** is already installed, it keeps Full. Otherwise it chooses the best profile using the same thresholds and downloads the matching asset.

Older ARK Router installs from before the Lite/Full split are handled as automatic-profile installs. If the router meets the Full thresholds, the updater can offer an upgrade to the Full asset; if not, it stays on the Lite asset.

Before installing, it saves a temporary backup under `/tmp/ark-router-before-self-update-*.tar.gz`.
The update restarts `rpcd`/`uhttpd` and reloads the panel, but it does not alter router network configuration.

## After Installation

Open LuCI and choose ARK Router from the menu. Installing the package only adds its files and menu entry. It does not change WAN, LAN, Wi-Fi, firewall, DHCP, SQM or Multi-WAN settings automatically.

For a new router, use **Ark - Setup** from the dashboard or configure manually in this order:

1. Confirm that the router is reachable and LuCI is working normally.
2. Install only the optional modules needed for the scenario, such as SQM, Multi-WAN, or nlbwmon.
3. Configure WAN, LAN and Wi-Fi according to the site plan.
4. If SQM is used, run speed calibration or manually set conservative upload/download values.
5. Apply guest limits, device priority, Wi-Fi channel suggestions or Multi-WAN mode only after reviewing the confirmation prompts.

Ark - Setup stores a draft, applies changes only after confirmation and keeps a checkpoint of the last completed step. It also creates a safety backup before applying network changes:

```text
/tmp/ark-router-ezsetup-backup-YYYYMMDD-HHMMSS.tar.gz
```

Download that backup before rebooting if you want a local copy.

The dashboard can help apply common actions, but it is intentionally not a blind first-boot configurator.

## Optional Modules

Optional cards appear when the corresponding module is available. The dashboard can suggest supported optional packages, but every installation requires confirmation.

When a supported module is already installed, Ark - Setup and the feature center show it as installed instead of offering a checkbox to install it again.

### Optional ZeroTier remote access

Use **ARK Router → Recursos → ZeroTier remoto** when remote administration is needed from iOS, Windows or another network behind NAT/CGNAT or Starlink without exposing LuCI/SSH to the WAN:

1. Install ZeroTier from the dashboard.
2. Enter your 16-character Network ID and join.
3. Authorize the router node in ZeroTier Central.
4. Add a managed route for your router LAN subnet in ZeroTier Central.

WireGuard is also available for point-to-point and site-to-site VPN tunnels; ZeroTier and WireGuard are the official remote access solutions.

OpenWrt `luci-i18n-*` language packages are optional. ARK Router ships an English fallback and uses its own selected runtime language, so the dashboard does not depend on LuCI translation packages. On space-constrained routers, keeping only the selected ARK language plus English is the recommended model; original LuCI module pages may remain in English when their `luci-i18n-*` packages are not installed.

### Optional Speedify recovery

If Speedify is used, enable **auto recovery after reboot** only after choosing and testing a supported mode. On small routers the usual safe mode is RAM, which does not occupy flash but must be reloaded after every reboot. With auto recovery enabled, ARK Router enables `/etc/init.d/ark-speedify` and tries to reload the saved mode during boot.

When the administrator uses a generic Speedify install action, ARK Router chooses a safe mode automatically: internal only if the overlay has enough free space, otherwise external storage if available, otherwise RAM if `/tmp` has enough free space. It does not force the large internal install on routers where it does not fit.

Recovery behavior:

- internal mode starts the existing official Speedify service only; it does not run the official installer automatically;
- external mode starts the extracted runtime from the saved external mount;
- RAM mode downloads/extracts the runtime again into `/tmp` when there is enough free RAM and the router has network access.

If Speedify is not logged in or licensed, recovery can start the daemon but the state may remain `LOGGED_OUT`.

For offline-assisted setup, preload the official Speedify package at `/tmp/ark-speedify-cache/speedify.apk`. ARK Router reuses that file if present instead of deleting it before download. The runtime start also checks `/dev/net/tun`; when possible it installs `kmod-tun`, otherwise it reports a clear error. The Speedify firewall zone is always reinforced with masquerading and MTU fix so LAN clients can navigate through the tunnel.

The dashboard also has a live **Speedify active now** switch. It starts or stops the current Speedify runtime without changing the auto-recovery choice. If the runtime disappeared after reboot and a saved mode exists, turning the switch on attempts to recover that mode first.

To sign in, use the dashboard button **Parear / login**. It generates the official Speedify router activation URL through `speedify_cli activationcode`. Open that URL in a browser, sign in on Speedify's portal and then return to ARK Router to use **Verificar conta**. Do not enter Speedify account passwords in ARK Router; the dashboard intentionally does not store them.

## Uninstall

Use the conservative uninstaller:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/uninstall.sh | sh
```

This removes ARK Router files, menu entries, helper scripts and temporary runtime files. It does not remove optional packages such as:

- `luci-app-sqm`
- `luci-app-mwan3`
- `luci-app-nlbwmon`
- `luci-app-upnp`
- `luci-app-uhttpd`
- `speedtest-go`

Before removing files, the script creates a small backup in `/tmp`:

```text
/tmp/ark-router-config-backup-YYYYMMDD-HHMMSS.tar.gz
```

It includes:

- `/etc/config/equipe_dashboard`
- `/etc/config/equipe_devices`
- backup metadata and restore notes

Download it before rebooting if you want a local copy:

```sh
scp root@ROUTER_IP:/tmp/ark-router-config-backup-*.tar.gz .
```

Saved dashboard preferences and friendly device names are preserved:

- `/etc/config/equipe_dashboard`
- `/etc/config/equipe_devices`

To remove those saved ARK Router preferences too:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/uninstall.sh | PURGE=1 sh
```

To restore a backup:

```sh
tar -xzf /tmp/ark-router-config-backup-YYYYMMDD-HHMMSS.tar.gz -C /
/etc/init.d/rpcd restart
```

To preview what would happen without changing the router:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/uninstall.sh | DRY_RUN=1 sh
```

## Optional Package Lifecycle & Safe Uninstall Guide

For in-depth details on how optional heavy components (such as **Speedify** and **AdGuard Home**) are installed, how flash memory exhaustion is prevented, how LuCI RPC drops are mitigated, and how DNS and network states are cleanly restored upon removal, refer to:
👉 [Guia de Ciclo de Vida: Instalação e Desinstalação Segura](LIFECYCLE_INSTALL_AND_UNINSTALL_GUIDE.md)

