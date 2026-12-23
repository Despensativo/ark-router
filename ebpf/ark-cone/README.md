# ARK Cone v1.0 — Zero-BTF eBPF Full Cone NAT1 & Anti-Port-Sweep Shield

**Status:** Built & VM-certified (`10/10` real-packet & security tests PASS, `tainted=0`). Isolated inside `ARK-Lab/07-ark-cone-ebpf-rust/` (canonical `GitHub/*` repositories untouched).

---

## 1. External Add-On Audit & Rust Rewrite Decision

| Component | Version (Baseline) | Latest Upstream | Decision | Reason |
| :--- | :--- | :--- | :--- | :--- |
| **`einat-ebpf`** | `v0.2.0` (`2.1 MiB`, `BTF=y`, `23,524` BPF insns) | `v0.2.0` | **Rewritten in `#![no_std]` Rust (`ARK Cone v1.0`)** | Eliminates `bpf_timer` / `BTF=y` requirement (`+765 KB` kernel flash + `+4.4 MB` RAM), shrinks binary **17×** (`129.3 KB`), shrinks eBPF **19.5×** (`1,209` insns), fixes live `UPnP/NAT-PMP` port drop bug, adds `1:1` port preservation + Anti-Port-Sweep Shield. |
| **`bridger`** | `2025.10.23~9fc2bc3e` | `2026.11.22~8c0806b7` (+40 commits) | **Curated `.apk` override** | Roaming FDB invalidation (`76dbaa80`), Netlink/VLAN leak fixes, BPF off-by-one fix, VLAN priority preservation, and `bridger-mat-bpf.o` client bridge. |
| **`sqm-scripts`** | `1.7.2-r1` (`+iptables`) | `1.8.0-r1` (`+nftables`) | **Curated `.apk` override** | Pure `nftables` marking (`77cf89e8`), removes legacy `iptables`/`iptables-mod-ipopt` dependency on 16 MB SPI-NOR. |
| **`usteer`** | `2026.12.16~e6549816` | `e6549816` | Keep official | Already at latest upstream. |
| **`miniupnpd-nftables`** | `2.3.9-r2` | `2.3.9` | Keep separate (synced live via BPF) | Keeping `miniupnpd` separate isolates XML/HTTP/NAT-PMP/PCP parsing while `ark-coned` reads `miniupnpd.leases` live at 1 Hz so zero ports collide. |
| **`wireguard-tools`** | `1.0.20260223-r1` | `1.0.20260223` | Keep official | Already at latest upstream. |
| **`https-dns-proxy`** | `2026.05.06-r1` | `2026.05.06` | Keep official | Lean DoH replacement for 16 MB targets. |
| **`irqbalance`** / **`nlbwmon`** | `1.9.5-r1` / `2025.06.02` | `1.9.5` / `29236be6` | Keep official (W6x only) | Already at latest upstream. |
| **`owut` / `attendedsysupgrade`** / **`iptables-nft`** | Stock packages | N/A | **Removed from 16 MB WR3000** | Prevents accidental revert to stock kernel and frees SquashFS flash. |

---

## 2. Global Non-Colliding Port Map (IPv4 UDP)

| Range / Category | Owner / Policy | Protection Mechanism |
| :--- | :--- | :--- |
| `0 – 1023` | System / DNS / DHCP / NTP / QUIC | `ARK_SLOT_DENY_CONE` (never enters Full Cone). |
| `1900, 3702, 4500, 5353, 37777` | Sensitive / Camera / IoT (SSDP, ONVIF, IPSec, mDNS, DVR) | `ARK_SLOT_DENY_CONE` + `fw4` strict Port-Restricted masquerade. |
| `excluded_ips` (UCI) | Cameras / IoT LAN IPs | `fw4` strict Port-Restricted masquerade + unsolicited inbound drop. |
| Dynamic Router Sockets (`/proc/net/udp` + WireGuard + Static DNAT) | Router (`dnsmasq`, `ntpd`, `wg*`, `miniupnpd` STUN) | `ARK_SLOT_RESERVED_HOST` synced live at 1 Hz (zero self-SNAT, zero collision without carving fixed `50000–65535` from Discord/WhatsApp!). |
| Live `miniupnpd.leases` | Active UPnP / Apple NAT-PMP leases | `ARK_SLOT_UPNP_PIN`: passive listeners (`ts == 2`) pass to `fw4 upnp_prerouting` DNAT; active sessions translate at `TCX_INGRESS`. |
| `1024 – 65535` (remaining) | LAN Consoles (`3074`, `3478–3480`, `3659`, `6672`), WhatsApp/Discord (`49152–65535`) | `ARK_SLOT_DYNAMIC` with **1:1 port preservation** and lock-free atomic CAS fallback. |

---

## 3. Built-In Security Shields

1. **Direct-to-LAN Wire Spoofing Guard (`TCX_INGRESS`)**: Any UDP packet arriving on WAN addressed directly to a LAN subnet IP is dropped (`TC_ACT_SHOT`, `spoof_drops++`).
2. **Anti-Port-Sweep Reverse-Scan Quarantine**: Any uncontacted remote IP probing `>= 6` distinct closed/unmapped UDP ports within `10 s` is quarantined for `60 s` — even if it subsequently guesses an active gaming port, `ark_cone_ingress` skips DNAT so `fw4 input_wan` drops silently (`scanner_drops++`). Outbound-contacted peers (game/STUN/VoIP servers) are whitelisted in `ark_outbound_peers_map` (`600 s` TTL).
3. **IPv6 Independence**: Full Cone NAT is strictly IPv4-only; IPv6 remains native End-to-End behind `fw4` + `PCP` pinholes.

---

## 4. Artifact Budget & Verification

- **eBPF Dataplane (`ark_cone_tc.slim.bpf.o`)**: `14,312 B` (`14.0 KB`), zero BTF, zero CO-RE, zero `bpf_timer`.
- **Verifier Instruction Count (Linux `6.12.122`)**: `561` ingress + `648` egress = **`1,209` total** (vs `23,524` in `einat-ebpf v0.2.0`).
- **Userspace Controller (`ark-coned`)**: `132,416 B` (`129.3 KB`) static `aarch64-unknown-linux-musl` (vs `2,234,488 B` in `einat-ebpf v0.2.0`).
- **Unit Tests**: `8/8` PASS (`RUSTFLAGS="-D warnings" cargo test`).
- **VM Real-Packet & Security Suite (`scripts/test_ark_cone_vm.sh`)**: `10/10` PASS, coupled with `ark-shaperd`, `kernel.tainted == 0`.
