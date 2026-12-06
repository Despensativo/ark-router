# Auditoria Técnica Consolidada — LOTE 1 (Núcleo Compartilhado, Dispatcher CLI, Locks, Utilitários, Hotplugs e Defaults UCI)

- **Projeto:** ARK Router (`GitHub/luci-app-ark-router`)
- **Versão auditada:** `2.2.31` — verificada sem divergência em:
  - `VERSION`: `2.2.31`
  - `Makefile:L4`: `PKG_VERSION:=2.2.31`
  - `root/usr/lib/ark/common.sh:L8`: `ARK_ROUTER_VERSION="2.2.31"`
- **Modo:** Somente leitura do código-fonte (`git status` confirmado sem alterações em arquivos versionados).
- **Verificador designado:** `verifier-a`
- **Estrutura de entrega (índice + 3 partes):**
  - **`AUDIT_LOTE_1.md`** (este arquivo): Índice consolidado, matriz de cobertura 100%, síntese arquitetural transversal, tabela consolidada `## Achados do Lote` (`24 P0 | 42 P1 | 28 P2 = 94` achados) e referências consolidadas.
  - **`AUDIT_LOTE_1_parte1.md`**: Dispatcher CLI (`equipe-dashboard-control`), wrappers (`ark-doctor`, `ark-theme-ro`), bibliotecas (`logging.sh`, `validation.sh`, `serialized-job.sh`, `dhcp_fingerprint.sh`, `led.sh`, `fw4-upnp-resync.sh`, `fw3-resync.sh`), 4 hotplugs e 4 defaults UCI (`40/40` funções shell + `1/1` awk `fmt_proc` + scripts/blocos).
  - **`AUDIT_LOTE_1_parte2.md`**: `root/usr/lib/ark/common.sh` L1–L1830 (`66/66` funções shell + bloco top-level).
  - **`AUDIT_LOTE_1_parte3.md`**: `root/usr/lib/ark/common.sh` L1831–L3798 (`73/73` funções shell).

---

## Comando Oficial de Contagem e Matriz de Cobertura (19/19 Arquivos | 179/179 Funções Shell + 1/1 awk)

Comando executado na raiz de `GitHub/luci-app-ark-router`:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' <arquivo>
```

| # | Arquivo | Linhas | Funções encontradas | Funções auditadas | Parte |
|---:|---|---:|---:|---:|---|
| 1 | `root/usr/sbin/equipe-dashboard-control` | 347 | 0 (+1 awk `fmt_proc`) | 0/0 (+1/1 awk; 5 blocos + 13 ramos) | Parte 1 |
| 2 | `root/usr/sbin/ark-doctor` | 6 | 0 | 0/0 (script completo) | Parte 1 |
| 3 | `root/usr/libexec/ark-theme-ro` | 16 | 0 | 0/0 (script completo) | Parte 1 |
| 4 | `root/usr/lib/ark/common.sh` (L1–L1830) | 1830 | 66 | 66/66 (+ bloco top-level) | Parte 2 |
| 4b | `root/usr/lib/ark/common.sh` (L1831–L3798) | 1968 | 73 | 73/73 (`66+73 = 139/139` total) | Parte 3 |
| 5 | `root/usr/lib/ark/logging.sh` | 41 | 5 | 5/5 | Parte 1 |
| 6 | `root/usr/lib/ark/validation.sh` | 171 | 19 | 19/19 | Parte 1 |
| 7 | `root/usr/lib/ark/serialized-job.sh` | 40 | 1 | 1/1 | Parte 1 |
| 8 | `root/usr/lib/ark/dhcp_fingerprint.sh` | 48 | 0 | 0/0 (script + 2 ramos `case`) | Parte 1 |
| 9 | `root/usr/lib/ark/led.sh` | 777 | 12 | 12/12 | Parte 1 |
| 10 | `root/usr/lib/ark/fw4-upnp-resync.sh` | 58 | 2 | 2/2 (+ top-level) | Parte 1 |
| 11 | `root/usr/lib/ark/fw3-resync.sh` | 20 | 1 | 1/1 (+ guardas top-level) | Parte 1 |
| 12 | `root/etc/hotplug.d/iface/95-ark-cache-invalidate` | 14 | 0 | 0/0 (script + 2 blocos) | Parte 1 |
| 13 | `root/etc/hotplug.d/net/95-ark-cache-invalidate` | 4 | 0 | 0/0 (script completo) | Parte 1 |
| 14 | `root/etc/hotplug.d/iface/99-ark-led-wan` | 8 | 0 | 0/0 (script completo) | Parte 1 |
| 15 | `root/etc/hotplug.d/net/99-ark-led-wan` | 7 | 0 | 0/0 (script completo) | Parte 1 |
| 16 | `root/etc/config/equipe_dashboard` | 41 | 0 | 0/0 (3 seções, 27 opções) | Parte 1 |
| 17 | `root/etc/config/equipe_devices` | 1 | 0 | 0/0 (schema dinâmico) | Parte 1 |
| 18 | `root/etc/config/qos_equipe` | 5 | 0 | 0/0 (1 seção, 3 opções) | Parte 1 |
| 19 | `root/etc/config/starlink_telemetry` | 27 | 0 | 0/0 (2 seções, 22 opções) | Parte 1 |
| **Total** | **19 arquivos** | **5429** | **179 (+1 awk)** | **179/179 (+1/1 awk)** | **100%** |

---

## Síntese Arquitetural Transversal (Focos Especiais do LOTE 1)

1. **Semântica de locks (`flock` vs `mkdir`, stale locks, `ark_mutation.lock`):**
   - O OpenWrt compila `flock` habilitado por padrão no BusyBox desde `19.07` até `25.12` (`CONFIG_BUSYBOX_DEFAULT_FLOCK=y`), porém os 4 mecanismos de trava do núcleo (`ark_acquire_lock`, `ark_try_lock_dir`, `ark_serialized_job`, `ark_fw4_upnp_resync_hook`) implementam travas artesanais com `mkdir` + `pid`/`ts`, acumulando: deadlock permanente sem TTL se morrer antes de gravar `pid` (`L1-P0-202`, `L1-P0-305`), deadlock permanente pós-`SIGKILL` em `serialized-job.sh` apesar de `rpcd` matar comandos em timeout via `SIGKILL` (`L1-P0-106`), bug POSIX de `$$` dentro de subshells em `05-ark-pppoe-babyjumbo` gravando PID do pai morto (`L1-P0-305`), bypass de lock por subshells background herdando `ARK_MUTATION_LOCK_HELD=1` (`L1-P0-306`), e TOCTOU na remoção de locks expirados (`L1-P0-202`, `L1-P1-110`).
2. **Atomicidade em `/tmp` e `/etc`, symlink races e execução privilegiada:**
   - Scripts `/tmp/ark_*_fw3.sh` executados por `/bin/sh` como `root` (`fw3-resync.sh`) e `/tmp/ark_gaming_ports.nft` alimentado a `nft -f` (`fw4-upnp-resync.sh`) residem em `/tmp` (`1777`) sem checagem de proprietário ou symlink (`L1-P0-104`);
   - `ez_backup` (`L1-P0-204`), `cleanup_backup` (`L1-P1-307`) e `sync_adguard_ipv6` (`L1-P0-303`) expõem credenciais/chaves/hashes com permissão `0644` em `/tmp` ou `/etc`;
   - `ark-cpu-usage.prev` (`L1-P1-102`), `ark-ap-uplink` (`L1-P1-202`), `/etc/opkg/distfeeds.conf` (`L1-P1-203`), `adguardhome.yaml` (`L1-P1-309`) e `ark_http_download_strict` (`L1-P0-308`) fazem escrita direta não-atômica.
3. **Validação de entrada vinda do LuCI / `rpcd` e segurança TLS:**
   - `rpcd` bloqueia injeção de `env` em sessões autenticadas (`if (sid && env) return UBUS_STATUS_PERMISSION_DENIED` em `rpcd/file.c:L1052-L1053`), protegendo `ark-theme-ro` contra hijack remoto via `ARK_ROOT`. Contudo, argumentos `argv[]` aceitam `\n` livremente, e `validation.sh` (`valid_mac*`, `valid_ipv4`, `valid_ipv6`, `valid_ip`, `valid_cidr*`) é vulnerável a bypass por injeção de `\n` (`L1-P0-103`) + bypass octal `0177.0.0.1` + RFC 4291 inválido;
   - `dhcp_fingerprint.sh` não sanitiza `$mac` (`L1-P0-102`) e executa `exit 0` sendo `source`ado pelo `/usr/lib/dnsmasq/dhcp-script.sh:L3`, quebrando todos os hotplugs DHCP/neigh/TFTP do OpenWrt e falhando sob `procd-ujail` (`L1-P0-101`);
   - `ark_wget_tls` degrada silenciosamente para `--no-check-certificate` ao baixar binários/pacotes (`L1-P0-307`) e `ark_http_download_strict` aceita `http://` e redirects HTTPS->HTTP (`L1-P0-308`).
4. **Detecção `ark_firewall_engine()` / `is_fw4()` / `is_fw3()`, `apk` vs `opkg` e forks no fast-path:**
   - Roteamento do dispatcher `equipe-dashboard-control` (13 ramos) está **100% livre de sombreamento** (`0` ações inalcançáveis);
   - Fast-path `system-perf-status` gera JSON corrompido se `MemAvailable:` ausente (`L1-P0-105`), e o dispatcher adquire `ark_mutation.lock` (invalidando caches) em polling read-only `*-stage`/`wan-probe-mtu` e comandos inválidos, enquanto deixa `led-calibrate-curves` e `update-wan-led` (modo `rainbow` com 2× `uci commit`) sem lock (`L1-P1-101`, `L1-P1-105`, `L1-P1-313`);
   - `ark_has_fw4`/`is_fw4`/`is_fw3`/`is_swconfig`/`installed`/`ark_is_satellite_or_ap`/`ark_get_drifted_features` disparam dezenas a centenas de forks sem cache e vazam `ARK_ROOT` para o host (`L1-P1-210`, `L1-P1-211`, `L1-P1-212`, `L1-P1-213`).
5. **Invalidação de caches:**
   - Fragmentada em 3 listas divergentes (`ark_invalidate_caches` em `common.sh:L3551`, `iface/95-ark-cache-invalidate` e `net/95-ark-cache-invalidate`), omitindo `ark-fp-cache` (TTL 120s), `ark-iw-info.cache` ou `ark-features.cache` conforme o gatilho (`L1-P1-111`, `L1-P1-314`).

---

## Achados do Lote

**Totais consolidados do LOTE 1:** **24 P0** | **42 P1** | **28 P2** — **94 achados** (Parte 1: `6 P0 / 13 P1 / 6 P2`; Parte 2: `10 P0 / 14 P1 / 12 P2`; Parte 3: `8 P0 / 15 P1 / 10 P2`).

| ID | Sev | arquivo:linhas | resumo | referência |
|---|---|---|---|---|
| `L1-P0-101` | P0 | `root/usr/lib/ark/dhcp_fingerprint.sh:L13,L22,L25-L26,L48` (`devices.sh:L1712`) | `exit 0` em script `source`ado pelo `/usr/lib/dnsmasq/dhcp-script.sh:L3` aborta `ubus call hotplug.{dhcp,neigh,tftp}`, quebrando todos os hotplugs DHCP/neigh/TFTP; ademais falha sob `procd-ujail` do `dnsmasq` | OpenWrt `dnsmasq/files/dhcp-script.sh:L3`, `dnsmasq.init:L1277-L1282` (24.10/25.12), `procd/jail/jail.c:L6626-L6644` |
| `L1-P0-102` | P0 | `root/usr/lib/ark/dhcp_fingerprint.sh:L9,L15,L20,L27-L28,L43` | `clean_mac="$mac"` não sanitiza `$2`, permitindo path traversal em `rm -f`/`mv -f` sob `/tmp/ark_fp/` e inserção de chave JSON sem escape em `devices.sh:L1669` | `dnsmasq` `src/helper.c:L589-L641` |
| `L1-P0-103` | P0 | `root/usr/lib/ark/validation.sh:L8-L14,L20-L26,L90-L118,L132-L135` | Bypass de validação por injeção de `\n` em `valid_mac*`, `valid_ipv4`, `valid_ipv6`, `valid_ip`, `valid_cidr*`; `valid_ipv4` aceita octal (`0177.0.0.1` burla `^127\.`); `valid_ipv6` aceita `:::`, `1::2::3`, `1:2:3` | POSIX.1-2017 §2, `inet_aton(3)`, RFC 4291 §2.2 |
| `L1-P0-104` | P0 | `root/usr/lib/ark/fw3-resync.sh:L12-L16`, `root/usr/lib/ark/fw4-upnp-resync.sh:L43,L53` | Execução como `root` de `/bin/sh /tmp/ark_*_fw3.sh` e `nft -f /tmp/ark_gaming_ports.nft` direto de `/tmp` (`1777`) sem checar dono/symlink nem diretório `0700` — escalação para `root` (fw3) e injeção Netfilter (fw4) | OpenWrt `firewall3/includes.c:L180-L207`, `firewall4/main.uc:L117-L130` |
| `L1-P0-105` | P0 | `root/usr/sbin/equipe-dashboard-control:L233-L234` | Fast-path `system-perf-status` gera JSON inválido (`"mem_avail_kb":,`) se `MemAvailable:` ausente em `/proc/meminfo` (`awk` sai `0` impedindo fallback `MemFree:` e falta guarda numérica) | POSIX.1-2017 (`awk` exit status) |
| `L1-P0-106` | P0 | `root/usr/lib/ark/serialized-job.sh:L7-L20,L28-L39` | Deadlock permanente pós-`SIGKILL` (`rpcd` timeout 120s ou OOM): recusa recuperar trava órfã (`return 1`), sem checagem de `ENOSPC` em `printf > pid`, e `trap`/global quebram aninhamento apesar de `FLOCK=y` | `rpcd/file.c:L965-L973`, `rpcd/include/rpcd/exec.h:L27`, BusyBox `Config-defaults.in` (`FLOCK=y`), `flock.c` |
| `L1-P0-201` | P0 | `root/usr/lib/ark/common.sh:L435,L440` | `running()` casa `"not running"` e `"active with no instances"` como serviço rodando, gerando falso drift contínuo em `ark_feature_policy_drifted()` | `openwrt/openwrt` (`openwrt-24.10`) `package/system/procd/files/procd.sh:L572,L594` |
| `L1-P0-202` | P0 | `root/usr/lib/ark/common.sh:L809-L838` | `ark_acquire_lock()`/`ark_release_lock()` (código morto): deadlock sem `pid`, TOCTOU no `rm -rf` destruindo lock ativo, `release` sem checar `pid == $$`, `sleep 0.1 \|\| sleep 1` bloqueando 50s (`FLOAT_DURATION=n`), traversal em `$_lockname` | `openwrt/openwrt` `busybox/Config-defaults.in` (`FLOAT_DURATION=n`, `FLOCK=y`); `mirror/busybox` `libbb/duration.c:L84-L88` |
| `L1-P0-203` | P0 | `root/usr/lib/ark/common.sh:L710-L720,L732-L733,L745-L749` | `ark_post_upgrade_hygiene()` apaga `/etc/rc.d/*$_d_feat*` e `/tmp/luci-modulecache` no host sob `ARK_ROOT`; glob `*"$_d_feat"*` apaga vizinhos (`adblock` -> `adblock-fast`) e falha em 8 serviços com prefixo/hífen | `openwrt/openwrt` (`openwrt-24.10`) `package/base-files/files/etc/rc.common` L39–L43 |
| `L1-P0-204` | P0 | `root/usr/lib/ark/common.sh:L840-L869` | `ez_backup()` grava PSKs Wi-Fi, senhas PPPoE e chaves WireGuard em `/tmp/*.tar.gz` sem `umask 077` (`0644`/`0755` world-readable), sem atomicidade, vazando `$stage` em erro de `tar` e quebrando `xargs rm -f` com espaços em `ARK_ROOT` | OpenWrt `sysupgrade` / BusyBox `mktemp` (`BUSYBOX_DEFAULT_MKTEMP=y`) |
| `L1-P0-205` | P0 | `root/usr/lib/ark/common.sh:L924-L940` (`init.d/ark-hardware-tune:L22-L38`) | `ark_calculate_rps_mask()` gera hex contíguo sem vírgulas para `>32` cores (`ffffffffffffffff`), rejeitado pelo kernel com `-EOVERFLOW` em `bitmap_parse()`; duplicada verbatim em `ark-hardware-tune` | Linux `v6.12` `lib/bitmap-str.c:L466-L497`, `net/core/net-sysfs.c:L908-L921` |
| `L1-P0-206` | P0 | `root/usr/lib/ark/common.sh:L1693-L1711` | `ark_cleanup_dhcpv6_orphans()` usa `sleep 0.2` sem fallback (falha no BusyBox padrão com `FLOAT_DURATION=n`, enviando `SIGKILL` sem grace), ignora `ARK_ROOT` e retorna contagem `$cleaned` como exit code | `openwrt/openwrt` `busybox/Config-defaults.in`; `mirror/busybox` `libbb/duration.c:L84-L88` |
| `L1-P0-207` | P0 | `root/usr/lib/ark/common.sh:L1015-L1097` | `ark_migrate_upnp_variant()` desinstala `miniupnpd` antes de validar rede/feed e silencia `apk add`/`opkg install` com `\|\| true` (deixa sem UPnP e retorna `0`), descarta backup se default não-vazio, ignora `ARK_ROOT` e reativa serviço desabilitado | `openwrt/packages` (`openwrt-24.10`) `net/miniupnpd/Makefile:L29-L62` |
| `L1-P0-208` | P0 | `root/usr/lib/ark/common.sh:L1104,L1714-L1828` | `ark_sanitize_wan6_config()` deleta interfaces `proto=dhcpv6` legítimas não-WAN (`wwan6`, `mgmt6`), não commita `firewall`, injeta `ifname` deprecated em 24.10/25.12; `$uci_cmd` sem aspas quebra com espaços em `ARK_ROOT` | `openwrt/netifd` `interface.c:L52-L53,L1109-L1113`; `openwrt/openwrt` (`openwrt-24.10`) `dhcpv6.sh` |
| `L1-P0-209` | P0 | `root/usr/lib/ark/common.sh:L871-L922` | `detect_dns_blocker()` falha em detectar `adblock` (`status=enabled`) e `adblock-fast` (`is blocking N domains`) em 24.10/25.12; usa `nc -z` inexistente no BusyBox `nc`; executa init do host em L903 sob `ARK_ROOT`; falso positivo cloud | `openwrt/packages` (`openwrt-24.10`) `adblock.sh:L1181`, `adblock.init:L84`, `adblock-fast.uc:L2438`; `mirror/busybox` `nc.c:L136` |
| `L1-P0-210` | P0 | `root/usr/lib/ark/common.sh:L126-L142` | `ark_hostapd_has_wnm()` só rejeita `*basic*`, retornando falso positivo (`0`) em `wpad-mini` e `hostapd-mini` (compilados sem `CONFIG_WNM`), além de ignorar `ARK_ROOT` | `openwrt/openwrt` (`openwrt-24.10`) `package/network/services/hostapd/files/hostapd-mini.config:L162` |
| `L1-P0-301` | P0 | `root/usr/lib/ark/common.sh:L2064-L2096` | `ark_ipv6_prefix_hygiene` apaga `/tmp/odhcpd-piodir/*` antes de `odhcpd restart`, destruindo memória de prefixos obsoletos e impedindo RAs de deprecação (`Valid/Preferred Lifetime = 0`) da RFC 9096 §3.5 | `openwrt/odhcpd` `src/router.c:L872-L905`, `src/statefiles.c:L220-L340`, RFC 9096 |
| `L1-P0-302` | P0 | `root/usr/lib/ark/common.sh:L2380-L2399` | `ark_probe_path_mtu`: regex `^[[:space:]]*[12][[:space:]]` casa timeout ` 1  *` como sucesso retornando MTU inflado em PMTU blackhole; ademais BusyBox `traceroute -F` usa `#ifdef IP_DONTFRAG` (no-op no Linux) | BusyBox `networking/traceroute.c:L1022-L1025,L1132,L1152-L1155`; Linux `v6.12` `include/uapi/linux/in.h:L108,L133-L137` |
| `L1-P0-303` | P0 | `root/usr/lib/ark/common.sh:L2870,L2884,L2892` | `sync_adguard_ipv6` rebaixa permissão de `/etc/adguardhome/adguardhome.yaml` de `0600` (`adblock.sh:L1164`) para `0644` (expondo hashes bcrypt `users:`) e deixa `${yaml}.bak_ipv6` world-readable na flash | Linux `chmod(2)` (`man7.org`); `openwrt/packages` (`openwrt-24.10`) `adguardhome.init:L24`; `AdGuardHome` `options.go:L186-L190` |
| `L1-P0-304` | P0 | `root/usr/lib/ark/common.sh:L3116-L3126` | `zerotier_ram_compress` faz `rm -f "$usr_lib" /usr/bin/zerotier-one` sem checar erro de `tar`; chamado por `system.sh:L1710` mesmo sem ZeroTier ou sob `ENOSPC` em flash `<=16 MiB`, apaga `libstdc++.so.6.*` deixando symlinks quebrados | `root/usr/lib/ark/modules/system.sh:L1710`; `openwrt/packages` `net/zerotier/Makefile:L27` |
| `L1-P0-305` | P0 | `root/usr/lib/ark/common.sh:L3480-L3503` | `ark_try_lock_dir`: deadlock permanente sem TTL se morrer antes do `pid`; bug POSIX `$$` em subshell (`05-ark-pppoe-babyjumbo:L262,L293` grava PID do pai morto -> roubo de lock ativo); vulnerável a PID reuse apesar de `FLOCK=y` | POSIX.1-2017 `V3_chap02.html` (`$$`); Linux `flock(2)`; OpenWrt `Config-defaults.in` |
| `L1-P0-306` | P0 | `root/usr/lib/ark/common.sh:L3505-L3511` | `ark_mutation_lock_is_held`: subshells background (`network_ipv6_mwan.sh:L395`, `network.sh:L729,L1183`) herdam `ARK_MUTATION_LOCK_HELD=1`, pulam o lock e mutam UCI sem lock após o pai sair; falha aberto sem `ARK_MUTATION_LOCK_PID` | POSIX.1-2017 `V3_chap02.html` (herança de env em subshell `&`); Linux `flock(2)`; `equipe-dashboard-control:L271-L277` |
| `L1-P0-307` | P0 | `root/usr/lib/ark/common.sh:L3742-L3748` | `ark_wget_tls` degrada silenciosamente para `--no-check-certificate` quando falta CA/NTP e baixa scripts instaladores e pacotes `.apk`/`.ipk` executáveis (`speedify.sh`, `devices.sh`), gerando vetor MITM -> RCE | `mirror/busybox` `networking/wget.c:L129-L157`; `openwrt/uclient` `uclient-fetch.c:L657,L705-L707` |
| `L1-P0-308` | P0 | `root/usr/lib/ark/common.sh:L3767-L3788` | `ark_http_download_strict` não valida esquema `https://`, permite downgrade HTTPS->HTTP em redirect 301/302, omite `--` antes de `$url`, faz fallthrough pós-erro TLS e grava diretamente em `$dest` (não atômico) | `openwrt/uclient` `uclient-fetch.c:L196-L202`; `curl` `--proto`/`--proto-redir` |
| `L1-P1-101` | P1 | `root/usr/sbin/equipe-dashboard-control:L270-L278,L338-L346` (cruza `L1-P1-313`/`L1-P2-309`) | Polling read-only (`*-stage`, `wan-probe-mtu`, `adblock-{black,white}list` sem `$2`) adquire `ark_mutation.lock` e invalida caches; comando desconhecido (`*`) invalida caches; `led-calibrate-curves`/`update-wan-led` mutam Flash/UCI sem lock | `rpcd/file.c:L1050-L1224` |
| `L1-P1-102` | P1 | `root/usr/sbin/equipe-dashboard-control:L231-L252` | Escrita não-atômica em `/tmp/ark-cpu-usage.prev` + aritmética `$((...))` sem validação numérica (risco de crash em polling paralelo) + `/proc/*` ignorando `${ARK_ROOT}` | BusyBox `shell/ash.c`, POSIX.1-2017 §2.6.4 |
| `L1-P1-103` | P1 | `root/usr/lib/ark/led.sh:L228-L240` | `ark_led_stop_rainbow()` usa `pkill` (desabilitado no BusyBox OpenWrt 19.07–25.12: `DEFAULT_PKILL=n`) e `killall ark-rainbowd`, incapaz de encerrar fallback `/bin/sh /usr/sbin/ark-rainbowd` (`comm=sh`/`ucode`) | OpenWrt BusyBox `Config-defaults.in` (`PGREP=y`, `PKILL=n`) |
| `L1-P1-104` | P1 | `root/usr/lib/ark/led.sh:L254-L255,L432-L433,L455,L493-L494,L538,L541,L569,L583,L666-L679` | `ark_led_apply_preset()` emite 2–4 objetos JSON concatenados (não redireciona `stdout` interno) e interpola `$zone`, `$speed`, `$effect`, `$preset` sem `json_escape()` | RFC 8259 / `system_hardware_leds.sh:L706` |
| `L1-P1-105` | P1 | `root/usr/lib/ark/led.sh:L210-L231,L588-L632,L668-L683` | `ark_led_sync_runtime()` chama `ark_led_start_rainbow()` -> `uci commit system` na Flash no boot; `ark_led_update_wan_status()` no AW21018 em modo `rainbow` faz 2× `uci commit system` + 2× restart por hotplug WAN sem lock | OpenWrt UCI / JFFS2 Flash wear |
| `L1-P1-106` | P1 | `root/usr/lib/ark/led.sh:L477-L482,L561-L566,L677-L680,L708-L776` | Preset `night` sobrescreve `system.@led` sem `saved_*` e `default` deleta permanentemente LEDs de fábrica; `ark_led_update_wan_status()` ignora `night`/`enabled=0` em WS2812B/GPIO, erra cor `bgr` (azul em vez de vermelho) e força `breathe` sobre `solid` | Linux `sysfs-class-led-multicolor`, Governança ARK (`saved_*`) |
| `L1-P1-107` | P1 | `root/usr/lib/ark/led.sh:L105-L113,L266-L268,L392-L407` | `pca96*`/`pca95*`/`lp55*` viram `TOPOLOGY_I2C_MATRIX` mas `ark_led_set_effect()` só suporta `aw21018_led` (no-op); filtro `*multi_intensity*` em L394 nunca casa diretório, sobrescrevendo `rgb:status` | Linux `sysfs-class-led-multicolor`, `leds-class.rst` |
| `L1-P1-108` | P1 | `root/usr/lib/ark/logging.sh:L8-L41` (`equipe-dashboard-control:L264`) | Biblioteca `logging.sh` é código morto (0 chamadores) carregada em toda chamada não-fast-path; `ark_mask_sensitive()` falha em JSON e valores entre aspas; `ark_audit()` executa `shift` sem `$# > 0`; `logger` sem `--` | BusyBox `sed.c:L498`, `ash.c:L11531-L11542`, POSIX.1-2017 §2.8.1 |
| `L1-P1-109` | P1 | `root/usr/lib/ark/validation.sh:L44,L49,L58,L68,L141-L171` | Globbing desprotegido em `lan_dhcp_dns_values()`/`validate_dns_list()`; `valid_net_device()` aceita hífen inicial, ignora `IFNAMSIZ` (15B) e tem wildcards frouxos; `valid_lan_dhcp_range()` fixa `/24` e impede `.1` | Linux `include/uapi/linux/if.h:L33`, POSIX.1-2017 §2.6.6 |
| `L1-P1-110` | P1 | `root/usr/lib/ark/fw4-upnp-resync.sh:L21-L38,L49-L53` | TOCTOU no reap de lock >20s e remoção prematura antes do `miniupnpd restart`; flush/delete separados antes de `nft -f` geram janela não-atômica em `ark_gaming_ports` | OpenWrt `firewall4/main.uc`, `miniupnpd.init:L170-L176`, nftables wiki |
| `L1-P1-111` | P1 | `root/etc/hotplug.d/iface/95-ark-cache-invalidate:L4,L6-L12`, `net/95-ark-cache-invalidate:L4` | Invalidação divergente de `ark_invalidate_caches()` (omite `ark-features.cache`, `ark-router-features.json`; `net/` omite `ark-mwan-cache.*`) e roda em `loopback`/`free`; reload de `https-dns-proxy` duplica trigger procd nativo | OpenWrt `packages` `https-dns-proxy:L453-L474`, `netifd/interface-event.c:L34-L43`, `hotplug.json` |
| `L1-P1-112` | P1 | `root/etc/hotplug.d/iface/99-ark-led-wan:L3-L8`, `net/99-ark-led-wan:L3-L7` | Sem `</dev/null` nem debounce/`flock` (tempestade de forks carregando ~8.5k linhas no boot/flap); `net/99-ark-led-wan` espera `KOBJ_CHANGE` para carrier Ethernet (kernel emite `RTNETLINK`), e `iface/` descarta `iflink` | Linux `net/core/link_watch.c:L172-L178`, `net-sysfs.c:L2000-L2059`, `netifd/interface-event.c:L41` |
| `L1-P1-113` | P1 | `root/etc/config/starlink_telemetry:L1-L27` (`equipe_dashboard`, `luci-app-equipe-dashboard.json:L42`) | Credenciais em texto claro (`resend_api_key`, `smtp_pass`; runtime `mesh.cluster_token`, `ipv6.warp_privkey`) em arquivos `0644` expostos via `read.uci`; 4 opções órfãs (`ram_dir`, `flash_dir`, `send_daily`, `send_hour`) e `email_interval` ausente | OpenWrt UCI docs, ACL `rpcd` |
| `L1-P1-201` | P1 | `root/usr/lib/ark/common.sh:L51-L60` (`ark-mesh-export:L185-L196`) | `json_escape()` não escapa controles `U+0000`–`U+001F` além de `\r\n\t` (ex.: ANSI ESC `0x1B`), quebrando `JSON.parse()`; perde `\n` final; duplicada em `ark-mesh-export` | RFC 8259 §7 |
| `L1-P1-202` | P1 | `root/usr/lib/ark/common.sh:L313-L339` | `ark_ap_uplink_dev()` grava `/tmp/ark-ap-uplink` não-atomicamente (symlink race), sem TTL/invalidação, faz `grep "$gw_ip "` sem âncora e não filtra `self permanent` em `bridge fdb` | Linux `/proc/net/arp`, `iproute2` `bridge fdb` |
| `L1-P1-203` | P1 | `root/usr/lib/ark/common.sh:L154-L205` | `ark_ensure_working_distfeeds()` trunca `/etc/opkg/distfeeds.conf` in-place, faz append não-atômico sem lock em `/usr/lib/opkg/status`, usa `http://` em texto claro e `.tmp` sem `$$` | OpenWrt 19.07 EOL (`archive.openwrt.org`), `openwrt/opkg` |
| `L1-P1-204` | P1 | `root/usr/lib/ark/common.sh:L1538-L1632` | `ark_safe_storage_reboot()` expande `$t_auth` sem aspas (expõe senha em `cmdline` e quebra com espaços), não aguarda flush de `nlbwmon` pós-`SIGUSR1`, envia `killall -9` ao host sob `ARK_ROOT` e remonta `/mnt/*` sem ordem reversa | `transmission` `utils/remote.cc:L274,L2642`; `jow-/nlbwmon` `nlbwmon.c:L109-L125,L364` |
| `L1-P1-205` | P1 | `root/usr/lib/ark/common.sh:L1806-L1828` | `ark_rfc9096_odhcpd_ok()`/`ark_sync_rfc9096_odhcpd()` exigem/gravam `dhcp.lan.ra_useleasetime='0'`, opção removida do `odhcpd` em OpenWrt 24.10 e 25.12 (falso drift permanente) | `openwrt/odhcpd` `src/config.c` (24.10/25.12); `odhcpd.defaults`; RFC 9096 |
| `L1-P1-206` | P1 | `root/usr/lib/ark/common.sh:L1457-L1502` | `ark_sync_clat_p2p_routes()` remove só prioridade `900` no `else`, deixando regras `895` e `902` (`fwmark 0x1450`) órfãs; 4 forks `jsonfilter` redundantes | `mirror/busybox` `networking/libiproute/iprule.c:L38` |
| `L1-P1-207` | P1 | `root/usr/lib/ark/common.sh:L1412-L1452` | `ark_optimize_nat_endpoint_independent()` ativa `firewall.$z.fullcone=1` em `fw3` quando `pref_mode` está vazio (`!= "0"`), violando opt-in e preservação `saved_fullcone` | `openwrt/firewall4` `zone-masq.uc`, Governança `saved_*` |
| `L1-P1-208` | P1 | `root/usr/lib/ark/common.sh:L1391-L1406` | `ark_fw4_reload_preserving_upnp()` chama `fw4 reload` diretamente pulando `/etc/hotplug.d/firewall/*` (`mwan3`, `banip`, `99-ark-doctor`) e mascara erro com `\|\| true` | `openwrt/packages` (`openwrt-24.10`) `miniupnpd.init:L170-L210` |
| `L1-P1-209` | P1 | `root/usr/lib/ark/common.sh:L447-L457` | `ark_is_init_enabled()` usa `ls -1 /etc/rc.d/S*${svc}*` sem aspas, sofrendo colisões de substring (`adblock` casa `S95adblock-fast`) e forkando `ls` | `openwrt/openwrt` (`openwrt-24.10`) `rc.common:L45-L60` |
| `L1-P1-210` | P1 | `root/usr/lib/ark/common.sh:L364-L421` | `installed()` forka 16 subshells `(...)` (`SC2235`) em fast-path da UI `features`, vaza `ARK_ROOT` para o host e cai em `apk`/`opkg` para chaves virtuais (`custom_qos`) | `openwrt.org/docs/guide-user/additional-software/opkg-to-apk-cheatsheet` |
| `L1-P1-211` | P1 | `root/usr/lib/ark/common.sh:L207-L229` | `ark_has_fw4`/`ark_has_nftables`/`ark_firewall_engine`/`is_fw4`/`is_fw3` vazam `ARK_ROOT` e forkam subshell `$()` em 63 pontos de chamada sem cache | `openwrt/firewall4` `fw4.uc` |
| `L1-P1-212` | P1 | `root/usr/lib/ark/common.sh:L231-L233` | `is_swconfig()` executa `swconfig dev switch0 show` (dump MDIO completo) sem cache em 54 chamadas (11× por RPC) e fixa `switch0` | `openwrt/openwrt` (`openwrt-24.10`) `swconfig/src/cli.c:L271,L312` |
| `L1-P1-213` | P1 | `root/usr/lib/ark/common.sh:L76-L82,L287-L311,L480-L600` | Tempestade de forks em caminhos quentes: `ark_is_satellite_or_ap` (~112 forks em `doctor.sh`, ignora `ARK_ROOT`); `ark_get_drifted_features` (>=40 `uci` com 0 features desabilitadas); `ark_has_qca_wifi` redundante | `openwrt/uci` |
| `L1-P1-214` | P1 | `root/usr/lib/ark/common.sh:L1099-L1143,L1635-L1690` | `ark_harden_transmission_config()` e `ark_sanitize_upnp_config()` (morta) sem `saved_*`; `transmission` reescreve default válido `lpd_enabled='false'` -> `'0'` na flash, `-gt` sem guarda numérica, `system.sh:L2219` não reinicia daemon | `openwrt/packages` (`openwrt-24.10`) `transmission.init`/`transmission.config`; `transmission` `variant.h` |
| `L1-P1-301` | P1 | `root/usr/lib/ark/common.sh:L1839,2106,2182,2262,2294,2319,2414,2489,2517,2564,3288,3579,3616,3664,3687` | Padrão sistêmico `$uci_cmd` expandido sem aspas em 15 funções: quebra por word-splitting quando `ARK_ROOT` contém espaços | POSIX.1-2017 Field Splitting |
| `L1-P1-302` | P1 | `root/usr/lib/ark/common.sh:L1881,L1895` | `ark_sanitize_lan_ipv6`: prefixo WAN hardcoded `*feca:e2a2*`; `/etc/init.d/odhcpd reload` sem guarda `[ -z "$root_prefix" ]`; sobrescreve `ra_*` sem `saved_*` | `openwrt/odhcpd` `README.md:L102-L109`; RFC 4861 |
| `L1-P1-303` | P1 | `root/usr/lib/ark/common.sh:L1959-L2062` | `ark_ipv6_prefix_hygiene`: em multi-PPPoE sobrescreve tabela 253 e em PPPoE P2P sem `via` deleta `proto ra` sem popular tabela 253; debounce `/tmp/ark-ipv6-hygiene.ts` sem lock (TOCTOU); O(N) forks `awk` | Linux `v6.12` `net/ipv6/fib6_rules.c:L525-L531` |
| `L1-P1-304` | P1 | `root/usr/lib/ark/common.sh:L2163-L2168` | `ark_dev_supports_mtu` executa `ip link set mtu` + reversão em interface live mesmo quando `IFLA_MAX_MTU` já confirmou suporte, causando resets DMA e perda transitória | Linux `v6.12` `net/core/rtnetlink.c:L1145`; `ag71xx_main.c:L39-L42`; `fec_main.c:L4525` |
| `L1-P1-305` | P1 | `root/usr/lib/ark/common.sh:L2188-L2222` | `_ark_set_single_device_mtu` preserva só `macaddr` ao deletar seções `device` duplicadas (descartando `ports`/`ipv6`/`igmp_snooping`/`txqueuelen`) e em `swconfig` apaga todas `eth0*` perdendo `macaddr` | `openwrt/netifd` `device.c:L446-L464`, `vlandev.c:L32-L37` |
| `L1-P1-306` | P1 | `root/usr/lib/ark/common.sh:L2557-L2662` | `ark_ensure_phys_device_mac` não valida formato/unicast de `$target_mac`, deleta seção checando só 4 opções, ignora `-EBUSY` sem `IFF_LIVE_ADDR_CHANGE` e cruza fallback `wan`/`lan` em `board.json` | Linux `v6.12` `net/ethernet/eth.c:L275-L284`, `rtnetlink.c:L1962-L1964`, `net-sysfs.c:L164` |
| `L1-P1-307` | P1 | `root/usr/lib/ark/common.sh:L2674-L2687` | `cleanup_backup` invoca `sysupgrade -b` em `/tmp/ark-router-before-cleanup-*.tar.gz` sem `umask 077`/`chmod 600` (expondo `/etc/shadow` e chaves em `/tmp`) e nunca poda backups antigos em tmpfs | `openwrt/openwrt` (`openwrt-24.10`) `sbin/sysupgrade:L50,L96-L99` |
| `L1-P1-308` | P1 | `root/usr/lib/ark/common.sh:L2724-L2730` | `active_wan_networks` ignora `disabled=1`/`auto=0` e filtra só `dhcp\|pppoe\|static`, omitindo WANs 4G/5G (`qmi`/`mbim`/`ncm`/`wwan`/`3g`/`modemmanager`) e `dhcpv6` | `openwrt/openwrt` `netifd` protos WAN |
| `L1-P1-309` | P1 | `root/usr/lib/ark/common.sh:L2872-L2882` | `sync_adguard_ipv6` usa `sed -i` (não atômico e com `\n` não portátil) que corrompe YAML quando `bootstrap_dns: []`/`fallback_dns: []` está inline, além de ignorar `ARK_ROOT` e `/etc/adguardhome.yaml` | `openwrt/packages` (`openwrt-24.10`) `adguardhome.init:L24`; `AdGuardHome` `options.go:L186-L190` |
| `L1-P1-310` | P1 | `root/usr/lib/ark/common.sh:L3080-L3089` | `configure_uhttpd_listeners` desativa `uhttpd.main.rfc1918_filter=0` (removendo defesa anti-DNS-rebinding `-R`) e sobrescreve `listen_http`/`listen_https` sem `saved_*` | `openwrt/openwrt` (`openwrt-24.10`) `uhttpd.config:L18-L21`, `uhttpd.init:L172` |
| `L1-P1-311` | P1 | `root/usr/lib/ark/common.sh:L3166` | `get_active_online_wan_dev` usa `awk '/default/{print $5}'` que quebra em rotas PPPoE/P2P sem `via` (`$5="static"`), forçando fallback lento de múltiplos `ubus`, e ignora WAN IPv6-only | `iproute2` / BusyBox `ip route show` |
| `L1-P1-312` | P1 | `root/usr/lib/ark/common.sh:L3285-L3436` | `ark_sync_doh_proxy` define `dhcp.@dnsmasq[0].noresolv='1'` sem `saved_*` e em `disable` deixa `noresolv='1'` após remover `127.0.0.1#5053/#5054` (risco de blackout DNS); `bootstrap_dns` só IPv4 | `openwrt/packages` (`openwrt-24.10`/`25.12`) `https-dns-proxy.init:L260-L325`, RFC 8484 |
| `L1-P1-313` | P1 | `root/usr/lib/ark/common.sh:L3462` (cruza `L1-P1-101`) | `ark_is_readonly_action` classifica ações mutantes (`led-calibrate-curves`, `update-wan-led`, `update-led-alert`) como read-only sem lock, permitindo corrida com `set-led-*` e gravações em `/etc` | OpenWrt UCI (`openwrt.org/docs/guide-user/base-system/uci`); Linux `flock(2)`; `led.sh:L145-L180`; `system_hardware_leds.sh:L60-L66,L96-L97` |
| `L1-P1-314` | P1 | `root/usr/lib/ark/common.sh:L3513-L3562` | `ark_acquire_mutation_lock` trunca `$lock_dir/pid` 2× (janela vazia AL-ARK-021) e não encapsula traps; `ark_release_mutation_lock` limpa `trap -` antes de invalidar caches; `ark_invalidate_caches` omite `ark-fp-cache` (120s) e `ark-iw-info.cache` | POSIX.1-2017 `V3_chap02.html` (`trap`/subshells); Linux `flock(2)`; `equipe-dashboard-control:L29-L36,L195`; `05-ark-pppoe-babyjumbo:L149-L158` |
| `L1-P1-315` | P1 | `root/usr/lib/ark/common.sh:L3613-L3710` | `ark_usteer_*`: `max_retries='3'` inexistente no upstream (correto: `max_retry_band`), `local_mode='1'` sem `saved_*`, `ark_usteer_configured_ssids` quebra com `'` no SSID, e `exp_ssids` vazio deixa SSID banda-única preso em `ssid_list` (AL-ARK-004) | `openwrt/usteer` `master` `init.d/usteer:L60-L90`, `ubus.c:L157`, `local_node.c:L808-L820`, `policy.c:L157-L162` |
| `L1-P2-101` | P2 | `root/usr/sbin/equipe-dashboard-control:L123` | `rss_kb = fld[22] * 4` assume `PAGE_SIZE=4096` (subestima 4×/16× em kernels ARM64 16K/64K) | Linux `fs/proc/array.c:L614`, `proc_pid_stat(5)` |
| `L1-P2-102` | P2 | `root/usr/sbin/equipe-dashboard-control:L21-L42`, `root/usr/sbin/ark-doctor:L2-L6` | `case " $* "` frágil para `--auto` e wrapper `ark-doctor` ignora `${ARK_ROOT}` | POSIX.1-2017 §2.5.2 |
| `L1-P2-103` | P2 | `root/usr/libexec/ark-theme-ro:L6-L8` | Honra `${ARK_ROOT}` incondicionalmente mesmo como `root` e não exige `$# -eq 1` (defesa em profundidade; `rpcd/file.c:L1052-L1053` bloqueia `env` com `sid`) | `openwrt/rpcd` `file.c:L1052-L1053` |
| `L1-P2-104` | P2 | `root/usr/lib/ark/led.sh:L44-L89,L97,L452,L489-L490` | Sentinela não-UCI `/etc/config/ark_led_alert_mode` polui `/etc/config/` ignorando `ARK_ROOT`; L97 ignora `ARK_ROOT`; 5 globais sem prefixo `ARK_LED_`; >20 `SC2155` | OpenWrt UCI docs, ShellCheck `SC2155` |
| `L1-P2-105` | P2 | `root/etc/config/qos_equipe:L1-L5`, `root/etc/config/equipe_devices:L1` | `qos_equipe.guest.enabled='1'` ativo por padrão sem rede visitante; dualidade `device_<MAC>` vs legado `dev_<mac>` sem documentação em `equipe_devices` | OpenWrt UCI docs |
| `L1-P2-106` | P2 | `root/usr/lib/ark/validation.sh:L120-L130` | `valid_wifi_password()` aceita UTF-8 multi-byte em WPA2-PSK e rejeita PSK raw 64-hex (`wpa_psk`); `valid_ssid()` não força `LC_ALL=C` para octetos | `hostapd.conf:L86-L90,L1957-L1960` |
| `L1-P2-201` | P2 | `root/usr/lib/ark/common.sh:L62-L64` | `json_bool_value()` duplica integralmente `bool()` (`L32-L37`) | Governança `10-spec-driven-governance.md` |
| `L1-P2-202` | P2 | `root/usr/lib/ark/common.sh:L242-L285` | `ark_has_native_hw_queues()` tem fallback `ubus \| grep '"target":"...'` morto (ubus imprime espaço após `:`), UUOC `cat \| tr`, tier 4 sem filtrar virtuais e ignora `ARK_ROOT` | `openwrt/ubus` `cli.c:L93`; Linux `v6.12` `scaling.rst` |
| `L1-P2-203` | P2 | `root/usr/lib/ark/common.sh:L1155-L1388` | `ark_wan_ipv4_get`/`ark_nat_detect_capabilities` vazam `ARK_ROOT` e omitem `wan2`; `ark_einat_active` falso positivo por UCI com daemon morto; `ark_has_fw3_fullcone_support` não valida `/sbin/fw3`; `upnp_active` sem checar daemon | Linux `v6.12` `nf_nat_core.c:L548-L573`; RFC 4787 §4.1/§5 |
| `L1-P2-204` | P2 | `root/usr/lib/ark/common.sh:L1167-L1196` | `ark_classify_ipv4_scope()` classifica faixas RFC 6890 (`192.0.0.0/24` DS-Lite/CLAT, `224.0.0.0/4`, `240.0.0.0/4`) como `public` | RFC 6598, RFC 6890 §2.2.2 |
| `L1-P2-205` | P2 | `root/usr/lib/ark/common.sh:L602-L630` | `ark_ensure_adguardhome_circuit_breaker()` vaza `ARK_ROOT`, usa `.tmp` sem `$$`/cleanup e não confirma marcador antes do `mv` | `openwrt/packages` (`openwrt-24.10`) `adguardhome.init:L12-L21` |
| `L1-P2-206` | P2 | `root/usr/lib/ark/common.sh:L632-L691` | `ark_check_post_upgrade_drift()` usa `eval "$_out_var=..."` sem validar identificador, subshells `SC2235`, `-o` obsoleto `SC2166`, vaza `ARK_ROOT`; `ezsetup.sh:L2438` ignora exit code | POSIX Shell (`SC2235`, `SC2166`) |
| `L1-P2-207` | P2 | `root/usr/lib/ark/common.sh:L705` | `ark_post_upgrade_hygiene()` checa só `[ ! -d ark_mutation.lock ]` sem validar se PID está vivo (lock órfão bloqueia higiene) | Guardrail `AL-ARK-021` |
| `L1-P2-208` | P2 | `root/usr/lib/ark/common.sh:L341-L361,L423-L425` | `hidden()` usa `$1` sem aspas (`SC2086`) e ignora `ARK_ROOT`; `ark_language()` sem whitelist antes de `ezsetup.sh:L2065` interpolá-lo sem `json_escape` | RFC 8259 §7; POSIX quoting (`SC2086`) |
| `L1-P2-209` | P2 | `root/usr/lib/ark/common.sh:L99-L121,L146-L152` | `ark_qca_coldboot_busy()` forka `awk` em loop e usa `ps -w` em vez de `ps -ww`; `ark_has_qualcomm_son()` roda `lsmod \| grep` antes de `/sys/module/*` e ignora `ARK_ROOT` | `mirror/busybox` `procps/ps.c:L667-L678` |
| `L1-P2-210` | P2 | `root/usr/lib/ark/common.sh:L1506-L1532,L1567,L1584` | `usleep 500000` sempre falha no BusyBox padrão (`USLEEP=n`) dobrando timeouts; `pppoe-${w}` pode divergir sob `IFNAMSIZ` e `ifdown &` não tem `wait` | BusyBox `Config-defaults.in`; `ppp.sh:L200,L263`; RFC 2516 §5.5 |
| `L1-P2-211` | P2 | `root/usr/lib/ark/common.sh:L806-L808,L1146-L1152` | `ARK_LOCK_DIR` sobrescreve env pré-exportado; `_ark_nat_uci` merece promoção a `ark_uci()`; 31 ocorrências `SC2155` na faixa L1–L1830 | POSIX / ShellCheck `SC2155` |
| `L1-P2-212` | P2 | `root/usr/lib/ark/common.sh:L235-L240,L590,L787-L803,L942-L959` | Limpezas de forks/isolamento: `wol`/`htop` sem `case` em drift; `ark_sqm_owns_device` com `2+2N` forks sem `ARK_ROOT`; `ark_cake_memlimit` recarregando `qos-resources.sh`; `ark_cpu_cores` quirk `grep -c` | OpenWrt `sqm-scripts`; POSIX §2.6.2 |
| `L1-P2-301` | P2 | `root/usr/lib/ark/common.sh:L1911-L1934` | `ark_ipv6_expand_prefix64`: regex `^[23][0-9a-f]*:` aceita endereços não-GUA de hexteto curto (`200::1`) e não rejeita múltiplos `::` ou hextetos >4 hex | RFC 4861 / IANA `2000::/3` |
| `L1-P2-302` | P2 | `root/usr/lib/ark/common.sh:L1937-L1951` | `ark_has_active_device_limits` ignora `ARK_ROOT` e dispara `3*N + 1` forks `uci` em vez de único `uci show \| awk` | `root/usr/lib/ark/modules/doctor.sh:L539` |
| `L1-P2-303` | P2 | `root/usr/lib/ark/common.sh:L2322,L2348,L2361-L2362` | `ark_probe_path_mtu` vaza variável global `h`, gravação dupla não-atômica em `/tmp/ark-mtu-probed-$iface` sem validar `$iface`, bypass de mock falha em Linux | `root/usr/lib/ark/common.sh:L2315-L2409` |
| `L1-P2-304` | P2 | `root/usr/lib/ark/common.sh:L2417,L2518` | `ark_get_min_wan_mtu` considera WANs `disabled=1`/`auto=0`; `ark_sync_lan_ipv6_ra_mtu` vaza checagem para `/etc/config/dhcp` do host e não pula modo AP/satélite | `openwrt/odhcpd` `src/config.c:L1586-L1599` |
| `L1-P2-305` | P2 | `root/usr/lib/ark/common.sh:L2689-L2715` | `ark_run_limited` dispara `ark_kill_package_fetchers` globalmente mesmo em timeouts de `speedtest-go`/`speedify`, não valida `$seconds` numérico, `ark_kill_package_fetchers` não cobre `opkg` nem exclui `$$` | `modules/devices.sh:L1772-L1773`; `modules/speedify.sh:L690-L691` |
| `L1-P2-306` | P2 | `root/usr/lib/ark/common.sh:L2777-L2861` | Helpers rede/DHCP: `sqm_device_for_network` sem fallback `ifname`; `find_dhcp_host` sem `toupper` e quebra em `list mac`; `sanitize_dhcp_hostnames` altera `config domain`; `apply_lan_dhcp_dns` word-splitting; `same_managed_subnet` erra máscaras não-classful | `openwrt/openwrt` (`openwrt-24.10`) `dnsmasq.init:L262,L347-L365`, `ipcalc.sh:L1-L30` |
| `L1-P2-307` | P2 | `root/usr/lib/ark/common.sh:L2903-L3078` | Helpers firewall/bridge/swconfig: `grep -qx` sem `-F`; regex não ancorada em `lan_bridge_section`; `swconfig_add_port_to_vlan` fixa `0t`; `remove` não trata `${p}u`; `board.json` vaza `ARK_ROOT`; `add_lan_port` commita prematuramente | `openwrt/openwrt` (`openwrt-24.10`) `uci-defaults.sh:L138-L297`, `config_generate:L113-L150` |
| `L1-P2-308` | P2 | `root/usr/lib/ark/common.sh:L2771,L3253-L3269` | `ark_has_ppe_offload` vaza `/tmp/sysinfo/*` do host e assume PPE em MT7621 mesmo em 19.07/21.02; `ark_has_qsdk_ecm`/`owns_offload` caem no fallback amplo `ark_has_qca_wifi` sem checar módulo `qca_nss_ecm` | `root/usr/lib/ark/common.sh:L2759-L2775,L3253-L3269` |
| `L1-P2-309` | P2 | `root/usr/lib/ark/common.sh:L3468-L3474,L3564-L3571` (cruza `L1-P1-101`) | `ark_is_readonly_action` trata `profile`/`feature-dev-mode`/`feature-menu-policy`/`ksmbd-control` sem `$2` e `adblock-{black,white}list` sem `$2` como mutantes e lista `nlbwmon-action` inexistente no dispatcher; `ark_restore_mutation_trap` usa `130` para `TERM`/`HUP` | `modules/ezsetup.sh:L2353,L2406,L2421`; `storage_wol.sh:L445`; `adblock.sh:L1597,L1611` |
| `L1-P2-310` | P2 | `root/usr/lib/ark/common.sh:L3203-L3248,L3713-L3739` | `ark_tls_ca_available` retorna `0` com `.pem` isolado embora `uclient-fetch` só carregue `/etc/ssl/certs/*.crt`; piso `1704067200` (2024-01-01) em `ark_tls_verify_ready` defasado; `get_internet*_led_sysfs` ignoram `ARK_ROOT` | `openwrt/uclient` `uclient-fetch.c:L591-L600`; `ca-certificates/Makefile:L51-L67`; Linux `leds-class-multicolor.rst` |

---

## Referências consultadas (Consolidação das Partes 1, 2 e 3 — todas abertas e verificadas)

As listas detalhadas com linha/contexto residem em cada parte (`AUDIT_LOTE_1_parte1.md`, `AUDIT_LOTE_1_parte2.md`, `AUDIT_LOTE_1_parte3.md`). Abaixo a relação unificada das fontes primárias verificadas:

- **OpenWrt `rpcd`, `procd`, `netifd`, `ubus`, `uclient`, `firewall4`, `firewall3`, `odhcpd`, `usteer`:**
  - `https://raw.githubusercontent.com/openwrt/rpcd/master/file.c`
  - `https://raw.githubusercontent.com/openwrt/rpcd/master/include/rpcd/exec.h`
  - `https://raw.githubusercontent.com/openwrt/rpcd/master/main.c`
  - `https://raw.githubusercontent.com/openwrt/procd/master/jail/jail.c`
  - `https://raw.githubusercontent.com/openwrt/netifd/master/config.c`
  - `https://raw.githubusercontent.com/openwrt/netifd/master/device.c`
  - `https://raw.githubusercontent.com/openwrt/netifd/master/interface.c`
  - `https://raw.githubusercontent.com/openwrt/netifd/master/interface-event.c`
  - `https://raw.githubusercontent.com/openwrt/netifd/master/proto-shell.c`
  - `https://raw.githubusercontent.com/openwrt/netifd/master/vlandev.c`
  - `https://raw.githubusercontent.com/openwrt/ubus/master/cli.c`
  - `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c`
  - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/sbin/fw4`
  - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/main.uc`
  - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc`
  - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc`
  - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/zone-masq.uc`
  - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/zone-mssfix.uc`
  - `https://raw.githubusercontent.com/openwrt/firewall3/master/includes.c`
  - `https://raw.githubusercontent.com/openwrt/odhcpd/master/README.md`
  - `https://raw.githubusercontent.com/openwrt/odhcpd/master/src/config.c`
  - `https://raw.githubusercontent.com/openwrt/odhcpd/d8118f6e76e5519881f9a37137c3a06b3cb60fd2/src/config.c`
  - `https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/config.c`
  - `https://raw.githubusercontent.com/openwrt/odhcpd/5d7be43f8b9dec0eb47e245cfab81108bb131273/src/config.c`
  - `https://raw.githubusercontent.com/openwrt/odhcpd/master/src/router.c`
  - `https://raw.githubusercontent.com/openwrt/odhcpd/master/src/statefiles.c`
  - `https://raw.githubusercontent.com/openwrt/usteer/master/openwrt/usteer/files/etc/init.d/usteer`
  - `https://raw.githubusercontent.com/openwrt/usteer/master/local_node.c`
  - `https://raw.githubusercontent.com/openwrt/usteer/master/policy.c`
  - `https://raw.githubusercontent.com/openwrt/usteer/master/ubus.c`
  - `https://raw.githubusercontent.com/openwrt/usteer/master/usteer.h`
- **OpenWrt árvore principal (`openwrt-19.07`, `openwrt-23.05`, `openwrt-24.10`, `openwrt-25.12`):**
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/utils/busybox/Config-defaults.in`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/utils/busybox/Config-defaults.in`
  - `https://github.com/openwrt/openwrt/tree/openwrt-24.10/package/utils/busybox/patches`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/sbin/hotplug-call`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/hotplug.json`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/procd.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-23.05/package/base-files/files/bin/config_generate`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/config_generate`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/bin/config_generate`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions/uci-defaults.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/ipcalc.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/sysupgrade`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dhcp-script.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dhcp-script.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dnsmasq.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/Makefile`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-mini.config`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-basic.config`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd-full.config`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-23.05/package/network/services/odhcpd/Makefile`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/odhcpd/Makefile`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/odhcpd/Makefile`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/odhcpd/files/odhcpd.defaults`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/network/ipv6/odhcp6c/files/dhcpv6.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/ppp.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/swconfig/src/cli.c`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.config`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/ca-certificates/Makefile`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/target/linux/ath79/files/drivers/net/ethernet/atheros/ag71xx/ag71xx_main.c`
- **OpenWrt `packages` e upstream (`miniupnpd`, `https-dns-proxy`, `adguardhome`, `adblock`, `adblock-fast`, `transmission`, `zerotier`, `sqm-scripts`, `nlbwmon`, `jool`, `dnsmasq`, `hostap`):**
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-19.07/net/miniupnpd/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/master/net/miniupnpd/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/miniupnpd/files/miniupnpd.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.hotplug`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-23.05/net/https-dns-proxy/files/etc/init.d/https-dns-proxy`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/https-dns-proxy/files/etc/init.d/https-dns-proxy`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/https-dns-proxy/files/etc/config/https-dns-proxy`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/https-dns-proxy/files/etc/init.d/https-dns-proxy`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/https-dns-proxy/files/etc/config/https-dns-proxy`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock/files/adblock.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock/files/adblock.sh`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock-fast/files/etc/init.d/adblock-fast`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock-fast/files/lib/adblock-fast/cli.uc`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock-fast/files/lib/adblock-fast/adblock-fast.uc`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/transmission/files/transmission.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/transmission/files/transmission.config`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/sqm-scripts/Makefile`
  - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/platform/openwrt/sqm-init`
  - `https://raw.githubusercontent.com/transmission/transmission/main/libtransmission/variant.h`
  - `https://raw.githubusercontent.com/transmission/transmission/main/utils/remote.cc`
  - `https://raw.githubusercontent.com/jow-/nlbwmon/master/nlbwmon.c`
  - `https://raw.githubusercontent.com/NICMx/Jool/master/src/usr/argp/wargp/instance.c`
  - `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/internal/home/options.go`
  - `https://raw.githubusercontent.com/imp/dnsmasq/master/src/helper.c`
  - `https://w1.fi/cgit/hostap/plain/hostapd/hostapd.conf`
- **Kernel Linux (`v6.12`) e BusyBox (`master` / `1_30_stable`):**
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/fs/proc/array.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/include/uapi/linux/if.h`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/include/uapi/linux/in.h`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/lib/bitmap-str.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/dev.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/link_watch.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/net-sysfs.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/rtnetlink.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/ethernet/eth.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/ipv6/fib6_rules.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/netfilter/nf_nat_core.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/drivers/net/wireguard/device.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/drivers/net/ethernet/freescale/fec_main.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/networking/scaling.rst`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/networking/ip-sysctl.rst`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/leds/leds-class.rst`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/leds/leds-class-multicolor.rst`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/ABI/testing/sysfs-class-led-multicolor`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/ABI/testing/sysfs-class-led-trigger-netdev`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/ABI/testing/sysfs-class-net`
  - `https://raw.githubusercontent.com/mirror/busybox/master/shell/ash.c`
  - `https://raw.githubusercontent.com/mirror/busybox/master/editors/sed.c`
  - `https://raw.githubusercontent.com/mirror/busybox/master/coreutils/test.c`
  - `https://raw.githubusercontent.com/mirror/busybox/master/coreutils/sleep.c`
  - `https://raw.githubusercontent.com/mirror/busybox/master/libbb/duration.c`
  - `https://raw.githubusercontent.com/mirror/busybox/master/util-linux/flock.c`
  - `https://raw.githubusercontent.com/mirror/busybox/master/procps/ps.c`
  - `https://raw.githubusercontent.com/mirror/busybox/master/networking/nc.c`
  - `https://raw.githubusercontent.com/mirror/busybox/master/networking/wget.c`
  - `https://raw.githubusercontent.com/mirror/busybox/master/networking/traceroute.c`
  - `https://raw.githubusercontent.com/mirror/busybox/master/networking/libiproute/iprule.c`
  - `https://raw.githubusercontent.com/mirror/busybox/1_30_stable/networking/libiproute/iprule.c`
- **RFCs IETF, POSIX, Man Pages e Documentação OpenWrt/nftables:**
  - `https://www.rfc-editor.org/rfc/rfc2516.txt`
  - `https://www.rfc-editor.org/rfc/rfc4291.txt`
  - `https://www.rfc-editor.org/rfc/rfc4638`
  - `https://www.rfc-editor.org/rfc/rfc4787.txt`
  - `https://www.rfc-editor.org/rfc/rfc4861`
  - `https://www.rfc-editor.org/rfc/rfc6598.txt`
  - `https://www.rfc-editor.org/rfc/rfc6890.txt`
  - `https://www.rfc-editor.org/rfc/rfc8259.txt`
  - `https://www.rfc-editor.org/rfc/rfc8484`
  - `https://www.rfc-editor.org/rfc/rfc9096.txt`
  - `https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`
  - `https://man7.org/linux/man-pages/man2/chmod.2.html`
  - `https://man7.org/linux/man-pages/man2/flock.2.html`
  - `https://man7.org/linux/man-pages/man3/inet_aton.3.html`
  - `https://man7.org/linux/man-pages/man5/proc_pid_stat.5.html`
  - `https://man7.org/linux/man-pages/man8/ethtool.8.html`
  - `https://openwrt.org/docs/guide-user/base-system/hotplug`
  - `https://openwrt.org/docs/guide-user/base-system/uci`
  - `https://openwrt.org/docs/guide-user/additional-software/opkg-to-apk-cheatsheet`
  - `https://wiki.nftables.org/wiki-nftables/index.php/Setting_packet_metainformation`
