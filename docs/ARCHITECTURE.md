# Architecture

ARK Router is composed of a LuCI JavaScript view, a scoped CSS file, an RPC ACL, a menu entry and small BusyBox shell helpers.

## Main components

- `src/core/` & `src/modules/`: modular frontend source files structured in clean, single-responsibility components (< 4,000 lines).
- `scripts/build_frontend_bundle.py`: deterministic build script assembling modular frontend sources into `overview.js`.
- `root/www/luci-static/resources/view/equipe-dashboard/overview.js`: generated LuCI SPA view bundle handling UI, polling, CBI components, and RPC orchestration. *(Note: `overview_v2.js` and `overview_v2.css` in the same directory are residual staging artifacts stripped by local APK/IPK builders and `install.sh`, pending exclusion/cleanup in `Makefile` — tracked in `docs/AUDIT_REPORT.md`.)*
- `root/www/luci-static/resources/view/equipe-dashboard/overview.css`: responsive presentation, dark theme variables, cards, and modal styles.
- `root/www/luci-static/ark/ark-theme.js`: visual injection, dynamic tables, modals, touch interactions, and hardware badges.
- `root/usr/sbin/equipe-dashboard-control`: primary RPC dispatcher, capability detection, and system operations.
- `root/usr/lib/ark/hw-tune.sh`: modular hardware calibration, NIC offload/RPS/NAPI, and latency tuning helper sourced by `ark-hardware-tune` and subsystem modules.
- `root/usr/lib/ark/modules/*.sh`: modular shell subsystem handlers (WAN, Wi-Fi, mesh, hardware detection, LED control) called by the dispatcher.
- `root/usr/sbin/ark-autowan-daemon`: continuous background auto-sensing daemon for port promotion/reversion.
- `root/etc/hotplug.d/iface/99-ark-led-wan`: dynamic interface-driven WAN/Planet LED status updater.
- `root/etc/hotplug.d/net/99-ark-led-wan`: dynamic device-driven WAN/Planet LED status updater.
- `root/usr/sbin/equipe-traffic-history`: lightweight traffic history collector.
- `root/etc/init.d/equipe-traffic-history`: collector service.
- `root/etc/config/equipe_dashboard`: dashboard preferences.
- `root/etc/config/equipe_devices`: administrator-assigned device names.
- `root/etc/init.d/ark-hardware-tune`: adaptive hardware calibration daemon that tunes buffer sizes, queue lengths, RPS masks, and RFS flow limits based on CPU cores and RAM size.
- `root/etc/nftables.d/15-ark-dscp-priority.nft`: pure nftables hook classifying latency-critical packets (ICMP, DNS, TCP handshake) with DSCP CS6/CS5 into the CAKE Voice tin for zero-drop performance.
- `root/usr/share/ark-router/VERSION`: installed version marker used by the dashboard updater.
- `scripts/install.sh`: SSH installer/updater for release, source and automatic fallback modes.
- `scripts/uninstall.sh`: conservative uninstaller with optional preference purge.

## Compatibility identifiers

The legacy `equipe-dashboard` route and `equipe_dashboard` UCI configuration are retained so pilot installations can upgrade without losing settings. A future major release may include an explicit migration to `ark-router` identifiers.

## Optional modules

The control helper reports each capability as installed, active, hidden and installable. The UI removes unsupported sections and offers a confirmed installation only for packages in the backend allowlist.

Installing an optional package makes its card available, but the package is not configured automatically. Network-impacting changes remain separate confirmed commands.

LuCI `luci-i18n-*` language packages are not part of ARK Router's dependency model. The ARK interface owns its runtime strings, always keeps English as a fallback and uses the administrator-selected language when available. This allows ARK Router to behave like a firmware-style front end while keeping OpenWrt/LuCI translations optional.

## Installation and update flow

The preferred public path is a GitHub Release package. The SSH installer detects `apk` or `opkg`, auto-selects the profile from router resources (or preserves an already-installed flavor) and restarts LuCI services. The automatic selector chooses Full when RAM is at least 480000 KB and `/overlay` has at least 35000 KB free; otherwise it chooses Lite. `ARK_ROUTER_PROFILE=lite`, `ARK_ROUTER_PROFILE=full`, or `ARK_ROUTER_PROFILE=ap` can force a profile. Lite uses `luci-app-ark-router.apk` / `.ipk`; Full uses `luci-app-ark-router-full.apk` / `.ipk`; AP Satellite (lean 16 MB SPI flash flavor without `mwan3`/`sqm`/`tc-full`/`upnp`/`nlbwmon`/`irqbalance`/`kmod-tun`) uses `luci-app-ark-router-ap.apk` / `.ipk`.

When a package asset is not available, source mode downloads the GitHub source archive, creates a temporary backup under `/tmp/ark-router-install-backup-*.tar.gz`, preserves existing ARK Router UCI config files and copies the project `root/` tree into place. Source mode is a fallback for early testing and emergency updates; it does not register an OpenWrt package.

The dashboard self-updater uses GitHub Releases only. It checks the latest tag, compares it with the installed version marker and installs only after administrator confirmation. It uses the same hardware selector: if **AP** (`luci-app-ark-router-ap`) is already installed, it strictly preserves AP (never repulling edge-router packages); if Full is already installed, it keeps Full; otherwise it chooses Lite or Full from current RAM/overlay resources.

## Ark - Setup

Ark - Setup is the guided first-configuration assistant. It stores its draft in `equipe_dashboard.setup`, validates every field in the shell helper and applies the final plan in numbered checkpoints.

The apply flow creates a backup in `/tmp`, then applies identity, Wi-Fi, guest network, WAN/Multi-WAN intent, SQM values, guest limit preferences and service reloads. The `applied_step` option lets the interface resume after a browser disconnect or Wi-Fi reload.

Optional module selections are stored as setup intent. The assistant can install the selected modules through a separate confirmed background operation, with status and logs in `/tmp/ark-ezsetup-modules.*`. Network configuration is still applied only by the final setup action.

## Link calibration

`speedtest-go` is too large for the flash of some target routers. ARK Router therefore supports refreshing the volatile APK indexes, fetching its official OpenWrt package into `/tmp`, extracting only the main executable and discarding the archive and auxiliary binaries. The runtime is recreated after reboot only when requested.

Each calibration binds to the selected WAN source address, temporarily disables the matching SQM section without committing that temporary state, performs three measurements, restores SQM and then writes a JSON result under `/tmp`. Applying a suggestion is a separate validated action.

The tested pilot SQM values were manually chosen for the local Starlink/event scenario. Public users should either run calibration or apply their own conservative limits.

When the helper detects a weak router or too little free `/tmp` space for the speed-test runtime, the UI keeps a manual Fast.com path available instead of forcing package installation. The administrator can run Fast.com from a client, enter the measured values manually and still apply conservative SQM suggestions.

## Speedify runtime recovery

Speedify is treated as an optional runtime, not a core ARK Router dependency. The helper supports three modes:

- internal official install, only when overlay space is sufficient and the administrator explicitly starts installation;
- external storage runtime, extracted under `<mount>/ark-router/speedify-root`;
- temporary RAM runtime under `/tmp/ark-speedify-root`.

Generic Speedify install actions use a safe automatic selector: internal only when the overlay has the configured minimum free space, then external storage when available, then RAM when `/tmp` has enough free space. They do not force the heavy internal installer on small-flash routers.

The `ark-speedify` init script is enabled only when `equipe_dashboard.speedify.autostart=1`. On boot it waits briefly, then calls `equipe-dashboard-control speedify-autostart-run`. The recovery path never runs the heavy official internal installer automatically. It either starts the existing official service, starts the already extracted external runtime, or reloads the RAM runtime if enough `/tmp` space and network access are available.

The helper persists the selected mode, saved-config flag and desired connection state in UCI. Runtime files in `/tmp` are intentionally disposable; configuration remains under `/etc/ark-router/speedify`.

Manual power control is separate from boot recovery. `speedify-power 1` attempts to recover the saved runtime mode if needed, then connects. `speedify-power 0` disconnects/stops the runtime but leaves saved configuration untouched.

The RAM/external installer first checks `/tmp/ark-speedify-cache/speedify.apk`. If the file exists and is not empty, it is used as the Speedify package source. This supports field installs where the router has no working Internet before bonding is ready. The helper only downloads from Speedify when that cache is missing.

Before the daemon starts, ARK Router verifies `/dev/net/tun` and attempts to install `kmod-tun` when a package manager is available. The runtime network preparation always sets the `speedify` firewall zone with `masq=1` and `mtu_fix=1`, keeps LAN-to-Speedify and Speedify-to-LAN forwarding present, and re-runs after daemon start to catch recreated `connectify*` tunnel devices.

For uninstallation and anti-brick storage safeguards, see [LIFECYCLE_INSTALL_AND_UNINSTALL_GUIDE.md](LIFECYCLE_INSTALL_AND_UNINSTALL_GUIDE.md).

## SQM controls

The dashboard exposes a confirmed SQM/CAKE toggle and a small limit editor. It enumerates every currently configured IPv4 WAN and keeps a separate queue, enable state and download/upload rates for each interface; a rate of `0` means unlimited for that direction. Guest download/upload policing is independent of WAN SQM. Flow Offloading is offered only when no SQM queue is active, because Fastpath would bypass CAKE classification.

## Per-WAN optimization profiles

Each WAN has its own automatic profile (PPPoE, PPPoE+VLAN, DHCP/IPoE, mobile/Starlink or static). Applying a profile changes only that WAN's overhead, MTU/link-layer settings and SQM queue, after confirmation. It does not overwrite another WAN's profile or the router's default route. TCP tuning, Flow Offloading and IRQ Balance are explicitly global controls and are shown separately; Flow Offloading and active SQM are mutually exclusive. WAN names and physical ports are discovered from UCI/network status rather than hard-coded to `wan1`/`wan2`.

## WAN controls

The dashboard exposes confirmed WAN editors for common internet settings. Any existing WAN can edit DHCP, PPPoE or static IPv4, DNS and optional MAC clone. A free LAN port can be promoted to a WAN and a WAN can be returned to the LAN bridge; the available ports are read dynamically, including WAN3/WAN4 on hardware that exposes them. The backend creates a `/tmp/ark-router-ezsetup-backup-*.tar.gz` backup before changing network UCI and reloads network services afterward.

## Dedicated multi-Starlink telemetry

Lite and Full contain the same ARK telemetry orchestrator. The dashboard identifies every eligible Starlink WAN dynamically and creates an independent collapsible card for it. Only one live alignment session can run at a time. When the operator finishes an antenna, the panel closes it and advances to the next unverified antenna.

The Starlink card also has an optional **Visualização sem login** switch. When enabled, `/starlink/` serves a standalone read-only alignment page for devices on the active LAN subnet. The CGI validates the source subnet, permits only GET/list/query operations and never exposes UCI changes, credentials or Speedify controls. It is disabled by default and is independent of the authenticated LuCI session.

The dish management address is shared (`192.168.100.1`), so the backend serializes requests with a lock. For each read it resolves the chosen logical WAN and physical device, saves any existing host route, installs a temporary `192.168.100.1/32` route through that WAN, performs the telemetry call and restores the prior route under a shell trap. It never changes the default route and therefore does not reconfigure MWAN3, Speedify or normal Internet forwarding.

Telemetry is read-only and reports the fields exposed by the dish: obstruction percentage, current obstruction state, packet loss, latency, uptime, average obstruction duration, SNR, Ethernet link, GPS/satellite count, firmware, alerts, azimuth, elevation, inclination and alignment status. The authenticated dashboard and the optional LAN-only `/starlink/` viewer use the same backend. A one-second live session expires after five minutes without interaction and is stopped when the page is left.

## Device controls and prioritization

The device dialog stores friendly names in `equipe_devices`, creates or updates a DHCP host reservation keyed by MAC address, and can create a deterministic `firewall.ark_priority_*` DSCP rule. In standard mode, priority uses `AF41` so CAKE `diffserv4` places that device's uploads in its video class. In Gamer mode, priority uses `EF` (Expedited Forwarding) so gaming UDP packets (such as PUBG Mobile, Free Fire, CoD) jump directly to the real-time queue.

## Per-device bandwidth limits and LAN bypass (RFC 1918)

ARK Router manages per-device bandwidth rates directly via `nftables` in the `forward` chain (`table inet ark_device_limits`). Rate limiting is strictly applied to Internet ingress and egress, with explicit automatic bypass for local network communication:

- **LAN Bypass Rules**: Packets where both source and destination belong to private subnets (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16` and IPv6 ULA/link-local) are matched at the top of the chain and accepted immediately. Internal transfers (NAS, local Plex/Emby media servers, network printers, AirPlay/Chromecast, PC file sharing) run at full wire and Wi-Fi speed (Gigabit / 2.5G / Wi-Fi 6).
- **Internet Rate Limiting**: Traffic to or from public IP addresses falls through the bypass rule and is rate-limited according to the administrator's chosen upload and download caps (`limit_down` and `limit_up` in Mbps), dropping excess packets cleanly.

## AdBlock and Parental Control (AdGuard Home RAM engine & Cloud Anycast)

The ad blocking and parental subsystem uses a dual-engine architecture:

- **Full Profile (AdGuard Home in RAM)**: On routers with 512 MB+ RAM, AdGuard Home runs with its binary, database, and working directory mounted entirely in volatile RAM (`/tmp/adguardhome`) listening on port 3000. It supports over 1,000,000 rules, parent-level blocking, per-device rules, SafeSearch enforcement, and query logging with zero flash memory wear.
- **Lite Profile (Cloud Anycast with Super-Cache)**: On routers with 128 MB to 256 MB RAM, blocking is offloaded to upstream Anycast DNS servers with ultra-low latency in Brazil, backed by an optimized 10,000-entry `dnsmasq` memory cache:
  - *Cloudflare Security (1.1.1.2)* & *Cloudflare Family (1.1.1.3)* (~6ms);
  - *Quad9 Security (9.9.9.9)* (~8ms);
  - *OpenDNS FamilyShield (208.67.222.123)* (~12ms);
  - *CleanBrowsing Adult & Family Filters* (~18ms);
  - *Control D Full Blocker* (~15ms);
  - *NextDNS with dynamic profile ID* (~12ms).
- **Per-Device Parental Filters**: When AdGuard Home is active, individual client profiles can enforce or exempt parental control, adult blocking, SafeSearch, and quick blocking chips for high-bandwidth apps (TikTok, YouTube, Instagram, Netflix, Roblox, etc.).
- **DNS Recovery on Uninstall**: Removing AdGuard Home automatically restores `dnsmasq` to parallel DNS Turbo (`allservers=1`) and standard upstreams (`1.1.1.1`, `8.8.8.8`), preventing DNS blackholes. See [LIFECYCLE_INSTALL_AND_UNINSTALL_GUIDE.md](LIFECYCLE_INSTALL_AND_UNINSTALL_GUIDE.md).

## Custom domain blacklist ("X or Y")

The custom blacklist feature allows administrators to block arbitrary domain names (gambling, betting, custom distractions) network-wide with zero extra memory overhead:
- Input strings are sanitized to strip protocols (`https://`), paths, and ports.
- In `dnsmasq`, domains are registered as native address overrides (`address=/domain.com/0.0.0.0`), resolving both the domain and all subdomains to `0.0.0.0` in 0ms.
- In AdGuard Home, corresponding `||domain.com^` rules are synchronized into `user_rules:` in `adguardhome.yaml`.

## Operational profiles and Gamer mode

ARK Router supports switching between two operational profiles:
- **Standard / Controlled mode**: Balances traffic fairly across devices, applies moderate SQM queues and preserves the theme chosen in LuCI.
- **Gamer mode**: Focuses on lowest latency, minimal jitter and zero bufferbloat. It enables `ack-filter` in CAKE queues, applies DSCP `EF` for prioritized gamer devices, and activates the dynamic **Gamer Red** theme (`#ef4444` / `#dc2626`) across the dashboard.

## HTTPS

The capability response reports whether uHTTPd has an HTTPS listener, readable certificate and key, plus the current redirect state. Changing HTTP redirection is a separate validated command. The UI never enables redirection during installation and warns about the browser transition before applying it.

When the LAN editor changes the router IP, the helper rewrites uHTTPd `listen_http` and `listen_https` to the new LAN IP before restarting the web server. This keeps LuCI limited to LAN while avoiding a hardcoded pilot address.

## Restart safety

The restart flow has two UI confirmations. After the first confirmation, the backend creates a private, short-lived token under `/tmp`. The final action is rejected until two seconds have elapsed and expires after 60 seconds, so the delay cannot be bypassed by an accidental repeated click.

## UI Design System and Cross-Browser QA Automation

To guarantee visual containment, zero layout breaking, and cross-browser stability across all devices:
- **Design System Standards**: Codified in [`docs/UI_DESIGN_SYSTEM_AND_QA.md`](UI_DESIGN_SYSTEM_AND_QA.md), enforcing strict box-sizing, fluid min/max containment, 40px minimum touch targets, and LuCI-specific scroll container isolation (`.main-right` scroll locking during mobile menu and modal states).
- **Automated QA Matrix (`scripts/qa_visual_matrix.py`)**: Runs automated headless test runs across 8 environments and viewports:
  1. Google Chrome (Blink) Desktop Full HD (1920×1080);
  2. Google Chrome Laptop (1366×768);
  3. Mozilla Firefox (Gecko) Desktop Full HD (1920×1080);
  4. Microsoft Edge (Chromium) Desktop Full HD (1920×1080);
  5. Chrome Mobile iPhone Viewport (390×844) with mobile touch emulation;
  6. Chrome Mobile Android Galaxy Viewport (412×915);
  7. Compact Mobile Viewport (360×740);
  8. Tablet Viewport (768×1024).
- **Automated Assertions**: Validates horizontal overflow absence (`hasDocOverflow == false`), element containment, scroll fluidity, side-menu background locking/unlocking, and saves high-resolution audit screenshots under `docs/qa_screenshots/`.

## 16 MB Flash SPI Budget and OverlayFS Dynamics

On 16 MB embedded targets (such as Cudy WR3000 v1 and D-Link DGL-5500), physical flash space is constrained:
$$\text{Overlay Space} = 16\text{ MB} - (\text{Bootloader} + \text{Kernel} + \text{SquashFS / ROM})$$

1. **SquashFS vs. Overlay Partitioning**:
   - Compiling packages and views directly into the firmware image stores them in compressed read-only SquashFS (`/rom`), which achieves ~3:1 to 4:1 compression.
   - The remaining unallocated space at the end of the 16 MB SPI chip becomes the writable JFFS2 partition mounted at `/overlay` (`rootfs_data`).
2. **Duplication Penalty on Direct Deploys**:
   - If files already baked in `/rom` are pushed to `/www/...` or `/usr/...` on a running router, OverlayFS writes them to `/overlay/upper`, consuming uncompressed flash in the writable partition.
   - Unminified JavaScript files (such as raw `overview.js` at 550+ KB) quickly exhaust a 3.1 MB overlay partition.
3. **Minification Pipeline (`scripts/build_minified_assets.py`)**:
   - Development code remains fully formatted and commented in `root/www/...`.
   - Direct deployments and package builds pass through an automated minification pass (via `esbuild`/`terser`), shrinking assets by ~60-70% and validating syntax with `node --check`.
4. **AP Satellite Flavor (`luci-app-ark-router-ap`)**:
   - On 16 MB SPI flash Access Points / mesh satellites (such as Cudy WR3000 v1), `luci-app-ark-router-ap` removes ~3.3 MB unpacked of unused edge-router dependencies (`mwan3`, `sqm`, `tc-full`, `miniupnpd`, `nlbwmon`, `irqbalance`, `kmod-tun`), enforces a `>= 1500 KB` `/overlay` preinst guardrail, and omits edge-router daemon enablement (`ark-pppoe-early`, `ark-zerotier-ram`, `ark-firewall-guard`) in `postinst`. See [`docs/PACKAGE_PROFILES.md`](PACKAGE_PROFILES.md) and [`docs/ARK_SMART_RRM_AND_ROAMING_PLAN.md`](ARK_SMART_RRM_AND_ROAMING_PLAN.md).

## ZeroTier Resource Tuning (`local.conf`)

ZeroTier One is a C++ multi-threaded mesh daemon. To minimize resource consumption on 128 MB to 256 MB routers:
- Virtual memory (VSZ ~32 MB) represents pre-allocated thread stack space, while actual physical resident RAM (RSS) is ~8 MB.
- Tuning via `/var/lib/zerotier-one/local.conf` (configured through `/etc/config/zerotier` `local_conf_path`):
  - `"portMappingEnabled": false`: Disables continuous UPnP/NAT-PMP probing loops, saving CPU and thread overhead.
  - `"interfacePrefixBlacklist": ["br-lan", "lan", "eth", "wlan"]`: Prevents ZeroTier from scanning and broadcasting across the internal LAN, cutting socket buffers and neighbor table tracking.
  - `"allowTcpFallbackRelay": false`: Avoids keeping fallback TLS sockets open when direct UDP connectivity is healthy.
