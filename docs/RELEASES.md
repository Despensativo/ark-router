# Releases

ARK Router is a LuCI/OpenWrt package. It is not installed with an ISO image.

For the complete maintainer publishing checklist, see [PUBLISHING.md](PUBLISHING.md).

The easiest public distribution path is:

1. Push the source code to GitHub.
2. Create a version tag matching `VERSION`, for example `v2.0.0`.
3. Build the packages locally using `scripts/build-apk-mac.py` and `scripts/build-ipk-mac.py` (or `scripts/build-apk-manual-wsl.sh` and `scripts/build-ipk-wsl.sh` on WSL).
4. Upload the locally verified `.apk` and `.ipk` files directly as GitHub Release assets (`gh release create` / `gh release upload`).
5. Install or update from the router with the SSH one-liner in `scripts/install.sh`.

For public/stable releases, prefer the generated `.apk`/`.ipk` assets because they are installed by the OpenWrt package manager. For early testing, emergency updates or a moment when a release asset has not been uploaded yet, use source mode over SSH. Source mode backs up ARK Router configs, preserves existing dashboard/device/QoS config files and copies only the project files into place.

If a package asset exists, use release mode:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | sh
```

The default command auto-selects Lite or Full from RAM and free overlay space. Full is selected only when RAM is at least 480000 KB and `/overlay` has at least 35000 KB free. To force Lite:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_PROFILE=lite sh
```

To force Full from the same GitHub Release:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_PROFILE=full sh
```

To force the lean AP Satellite profile (16 MB SPI flash Access Points without `mwan3`/`sqm`/`tc-full`/`upnp`/`nlbwmon`/`irqbalance`/`kmod-tun`):

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_PROFILE=ap sh
```

If a pre-built package asset is not yet attached to the release, use source mode:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_INSTALL_MODE=source sh
```

For a beginner-friendly command that tries the package first and falls back to source:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | ARK_ROUTER_INSTALL_MODE=auto sh
```

The installer detects the router package manager:

- `apk` based OpenWrt releases download `luci-app-ark-router.apk` (Lite), `luci-app-ark-router-full.apk` (Full), or `luci-app-ark-router-ap.apk` (AP Satellite).
- `opkg` based OpenWrt releases download `luci-app-ark-router.ipk` (Lite), `luci-app-ark-router-full.ipk` (Full), or `luci-app-ark-router-ap.ipk` (AP Satellite) when those assets are published.

## Local Build Note

Release APK/IPK assets are kept under `dist/sdk/` for the tested build, while local intermediate artifacts remain ignored. For local package-based testing, run `scripts/build-apk-wsl.sh` or `scripts/build-ipk-wsl.sh`; they use the matching OpenWrt SDK tools to create a `noarch` LuCI package without compiling a full firmware target.

The pilot router uses OpenWrt with APK v3 packages, so a normal `.tar.gz` archive is not a valid installable package. Release assets must include real APK packages: `luci-app-ark-router.apk` (Lite), `luci-app-ark-router-full.apk` (Full), and `luci-app-ark-router-ap.apk` (AP Satellite).

## Tested Baseline

| Item | Value |
| --- | --- |
| Router | Cudy WR3000 v1; Acer Predator Connect W6x; D-Link DGL-5500 |
| Firmware | OpenWrt 25.12.5 r33051-f5dae5ece4; OpenWrt 24.10.x |
| Target | `mediatek/filogic`; `ath79/generic` |
| CPU/package arch | `aarch64_cortex-a53`; `mips_24kc` |
| Package manager | `apk` / `opkg` |
| Theme used in pilot | ARK Theme, Bootstrap and stock LuCI layout |

The package is expected to work on recent OpenWrt/LuCI versions, but public releases should collect test reports by device and firmware before calling it stable.

## Screenshot Checklist

Before a public announcement, capture sanitized screenshots without private IPs, MAC addresses, Wi-Fi passwords or customer/event names:

- dashboard overview;
- WAN editor;
- SQM editor;
- Ark - Setup;
- Wi-Fi controls;
- device dialog;
- mobile layout.
