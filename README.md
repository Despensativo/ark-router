<p align="center">
  <img src="docs/screenshots/ark-router-banner.jpg" alt="ARK Router v3.0.0 — Suíte de Otimização e Tema LuCI para OpenWrt" width="100%">
</p>

# ARK Router v3.0.0 — Motores Próprios eBPF/Rust, Controle de Bufferbloat e LuCI Turbo para OpenWrt

<p align="center">
  <a href="https://openwrt.org/"><img src="https://img.shields.io/badge/OpenWrt-19.07%20a%2025.12.7-00B5E2?logo=openwrt&logoColor=white" alt="OpenWrt 19.07 a 25.12.7"></a>
  <a href="https://github.com/Despensativo/ark-router/releases/tag/v3.0.0"><img src="https://img.shields.io/badge/release-v3.0.0-16A34A.svg" alt="Release v3.0.0"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT%20%2F%20GPL--2.0%20(eBPF)-green.svg" alt="MIT / GPL-2.0"></a>
  <img src="https://img.shields.io/badge/UI-PT--BR%20%2F%20EN%20%2F%20ES-blue" alt="Interface Trilingue PT-BR / EN / ES">
  <img src="https://img.shields.io/badge/eBPF-ARM64%20BTF%3Dn-7C3AED" alt="eBPF BTF=n">
</p>

<p align="center">
  <b>🌐 Idiomas / Languages / Idiomas:</b><br>
  <a href="README.md">🇧🇷 <b>Português (Brasil)</b></a> &nbsp;•&nbsp;
  <a href="README.en.md">🇺🇸 <b>English</b></a> &nbsp;•&nbsp;
  <a href="README.es.md">🇪🇸 <b>Español</b></a>
</p>

---

O **ARK Router v3.0.0** é uma suíte completa de otimização de rede, mitigação de bufferbloat, Full-Cone NAT1 blindado e um tema LuCI moderno ultra-rápido para **OpenWrt** (`19.07` a `25.12.7`, com suporte nativo a `fw4`/nftables e `fw3`/iptables).

> **Versão Oficial Ativa**: **`v3.0.0`** (veja [`VERSION`](VERSION) e [Releases](https://github.com/Despensativo/ark-router/releases/tag/v3.0.0)).
>
> **Guia Completo do Zero (OEM → OpenWrt → ARK v3.0 / `ark7`):** **[`docs/INSTALL_ZERO_TO_HERO_V3.md`](docs/INSTALL_ZERO_TO_HERO_V3.md)**
>
> **Kernel Cirúrgico Complementar (`25.12.7-ark7`):** quer destravar **PPPoE 4Q lockless**, **`cake_mq` multi-núcleo + SFO pós-`ifb`**, **DSA BQL multi-gigabit** e **`mt76 -r5` Wi-Fi** em `Acer Predator Connect W6x` ou `Cudy WR3000 v1 (16 MB)`? Acesse **[`Despensativo/ark-router-kernel`](https://github.com/Despensativo/ark-router-kernel)**.

---

## Novidades Principais da `v3.0.0`

### 1. QoS Tri-Engine (Escolha o Melhor Motor para a Sua Linha)
- **⚡ Opção 3 — `ARK Shaper v2` (C/eBPF TCX + Rust `#![no_std]`)**: motor próprio em [`ebpf/ark-shaper/`](ebpf/ark-shaper/) (GPL-2.0) com pacing **EDT** em microssegundos, proteção **VIP Full-MTU** para jogos/VoIP/ACKs (configurável até `1600 B`), **Escudo Anti-Torrent Swarm** automático, **Hybrid Autorate** e suporte nativo a **PPPoE `4Q` lockless**. Distribuído no complemento automático **`ark-ebpf-engines-aarch64.apk`** para roteadores ARM64 com Linux `>= 6.6` (e embutido no `/rom` das ROMs `ark7`).
- **🛡️ Opção 1 — `CAKE (Layer Cake / DiffServ4)`**: isolamento justo por dispositivo (`dual-srchost` / `dual-dsthost`), `nat`, `wash` e `no-split-gso`.
- **🚀 Opção 2 — `HFSC + FQ-CoDel Turbo`**: curvas hierárquicas em tempo real (`1:10` `< 1 ms`), ideal para jogos e baixa latência em qualquer arquitetura (`x86_64`, `MIPS`, `ARMv7`, `ARM64`).

### 2. `ARK Cone v1.0` (Full-Cone NAT1 + Escudo Anti-Port-Sweep, `BTF=n`)
- Motor próprio em [`ebpf/ark-cone/`](ebpf/ark-cone/) (C/eBPF + Rust, GPL-2.0) que **não exige `CONFIG_DEBUG_INFO_BTF`** — compatível inclusive com roteadores **16 MB SPI-NOR**!
- Preserva portas `1:1` (`1024–65535`) para consoles (PSN/Xbox/Switch), WhatsApp e Discord, sincroniza mapeamentos **UPnP/NAT-PMP** em tempo real e bloqueia varreduras reversas (**Anti-Port-Sweep**).

### 3. Interface UI v3 Turbo & RPC `ucode` Fast-Path
- **Code-splitting AMD nativo**: carrega apenas o núcleo enxuto (`overview.js`) no primeiro acesso e baixa os 4 chunks avançados (`system`, `wan-adv`, `wifi-adv`, `extras`) sob demanda.
- **Tree-shaking i18n triplo** (`7.518` chaves em PT-BR, EN e ES).
- **Navegação mobile-first em 5 abas inferiores** + telemetria `ucode` (`ark.turbo`) + `uhttpd` turbo (`max_requests=16`, `http_keepalive=20`).

### 4. Blindagem OTA & Instalação Segura do Zero
- **`owut` / `attendedsysupgrade*` removidos** de todos os perfis (`full`, `lite`, `ap`) para impedir sobrescrita acidental do kernel customizado ARK.
- **Central Kernel OTA** com pré-check anti-brick, reconhecimento de feeds híbridos local+remoto e trava anti-downgrade (`ahead_of_catalog`).
- **Defaults seguros `0/0/0`** em instalações limpas (nunca limita uma conexão 1G/2.5G por acidente antes de você informar a velocidade) e **auto-importação de `sqm.wan1`** ao atualizar da `v2.2.x`.
- **Correções OpenWrt `25.12.7` (`apk 3.0.5`)**: proteção anti-sequestro `mwan3`, remoção de `ksmbd-utils` (fundido em `ksmbd-server`), `kmod-sched` + `kmod-sched-bpf` integrados e guardas *fail-closed* de dependência.

---

## Instalação Rápida

### Opção A — OpenWrt `25.12.7` Oficial (Só o Painel ARK v3.0 + eBPF em ARM64)
Conecte-se via SSH como `root` e execute:

```sh
wget -O- https://raw.githubusercontent.com/Despensativo/ark-router/main/scripts/install.sh | sh
```

- Detecta automaticamente `apk` (`25.x`) ou `opkg` (`19.07`–`24.10`).
- Em roteadores **ARM64 (`aarch64`) com Linux `>= 6.6`**, instala automaticamente **`ark-ebpf-engines-aarch64.apk`** (`ARK Shaper v2` + `ARK Cone v1.0`).
- Para forçar perfil manualmente:
  - Roteador completo (`>= 512 MB RAM`, `>= 35 MB` `/overlay`): `ARK_ROUTER_PROFILE=full sh`
  - Roteador compacto (`16 MB` Flash / `128–256 MB RAM`): `ARK_ROUTER_PROFILE=lite sh`
  - **AP / Satélite Mesh**: `ARK_ROUTER_PROFILE=ap sh`

### Opção B — ROM Completa `25.12.7-ark7` (Acer W6x `-stock` ou Cudy WR3000 v1 `16 MB`)
Para obter **PPPoE 4Q lockless**, **`cake_mq` + SFO pós-`ifb`**, **DSA BQL multi-gigabit** e **`mt76 -r5` Wi-Fi** pré-integrados no `/rom`:
- Baixe em **[`Despensativo/ark-router-kernel/releases`](https://github.com/Despensativo/ark-router-kernel/releases)**.
- Siga o passo a passo completo em **[`docs/INSTALL_ZERO_TO_HERO_V3.md`](docs/INSTALL_ZERO_TO_HERO_V3.md)**.

### Opção C — Atualização In-Place & Downloads Manuais
Todos os artefatos `.apk`, `.ipk`, `ark-ebpf-engines-aarch64.apk` e `sha256sums-v3.0.0.txt` estão disponíveis na página da release **[`v3.0.0`](https://github.com/Despensativo/ark-router/releases/tag/v3.0.0)**.

---

## Galeria (Painel ARK em Hardware Real)

| Visão Geral Cockpit | Desempenho & Blindagem |
| :---: | :---: |
| ![Visão Geral do Painel Cockpit](docs/screenshots/dashboard-overview.png) | ![Central de Desempenho](docs/screenshots/perf-hardening-card.png) |

| Assistente Ark - Setup | Mobile (390px) |
| :---: | :---: |
| ![Ark Setup](docs/screenshots/ark-setup.png) | ![Mobile Overview](docs/screenshots/mobile-overview.png) |

---

## Recursos Incluídos

- **Ark Doctor**: auditoria completa de firewall, Wi-Fi (`PMF`, `beacon_rate`, VAPs duplicadas), MTU WAN/RA, IRQ/RPS/NAPI, `ark-rrmd`, `ark-cone`, `ark-shaper` e saúde da flash.
- **Wi-Fi 6/7 & Mesh Roaming (`usteer` + `ark-rrmd`)**: `802.11k/v/r`, `HE160`, `AQL`, `bridger` eBPF JIT e `wed_enable=N` otimizado para `MT7981B`/`MT7986`.
- **Bloqueio de Anúncios Híbrido**: AdGuard Home em RAM (`/tmp`, perfil `Full`) ou DNS Anycast (`Lite`).
- **DNS Turbo & Dual-DoH**, **Multi-WAN & PBR**, **WireGuard / ZeroTier / AmneziaWG**, **USB SMB 3.1.1 (`ksmbd`)**, **ZRAM LZ4**, **Wake-on-LAN** e **Telemetria Starlink**.

---

## Licenças

- **Painel LuCI, tema e scripts**: licença **MIT** ([`LICENSE`](LICENSE)).
- **Motores eBPF/Rust (`ebpf/ark-shaper/`, `ebpf/ark-cone/`)**: licença **GPL-2.0-only**.
