# ARK Router — Mapa Determinístico de Código e Execução (`CODE_MAP.md`)

> **Guia Rápido para IAs e Desenvolvedores (Anti-Amnésia & Token-Efficient)**:
> - **NUNCA** leia arquivos grandes (`common.sh`, `render.js`, `system.js`, `wifi.js`, `doctor.sh`) inteiros.
> - Use as tabelas abaixo para localizar o **arquivo e intervalo exato de linhas (`StartLine`–`EndLine`)** antes de chamar `view_file`.
> - Este documento é gerado deterministicamente por `python3 scripts/generate_code_map.py`.

---

## 1. Arquitetura de Execução, Fast-Path e Locks (`/usr/sbin/equipe-dashboard-control`)

| Camada | Mecanismo | Arquivos / Caches | Comportamento Exato |
| :--- | :--- | :--- | :--- |
| **0. Coalescência Hotplug** | Non-blocking Early Exit | `ark-doctor.lockdir/pid`, `ark_mutation.lock/pid` | Chamadas `ark-doctor --auto` encerram sem espera no topo de `equipe-dashboard-control` se já houver auditoria ou mutação viva (`kill -0`), evitando fila serial de hotplugs. |
| **1. Fast-Path (Sem Source)** | Resposta direta em RAM | `ark-fp-cache` (120s), `ark-stations-cache` (10s), `ark-perf-cache` (30s), `ark-hw-cache` (30s), `ark-mwan-cache` (3s), `ark-doctor-last.json` | Responde `device-fingerprints`, `device-stations`, `wifi-stations`, `system-perf-status`, `system-hardware-info`, `mwan-status-fast` e `doctor-status` **antes** de carregar `common.sh` (~10.000 linhas poupadas). |
| **2. Lock Global de Mutação** | `ark_acquire_mutation_lock` | `/tmp/ark_mutation.lock` (`pid`, `ts`, `cmd`) | Adquirido apenas quando `ark_is_readonly_action` retorna `1`. Leituras (`*-status`, `*-info`, etc.) e LEDs (`update-wan-led`, `update-led-alert`) passam livres sem bloqueio. |
| **3. Job Serializado** | `ark_serialized_job` | `root/usr/lib/ark/serialized-job.sh` | Garante execução única por recurso com reagendamento `.pending` automático se novo evento chegar durante a execução (código `75` para contendores). |

---

## 2. Matriz Ponta-a-Ponta: Frontend (`src/modules/*.js`) $\rightarrow$ RPC $\rightarrow$ Backend (`modules/*.sh`)

| Comando RPC (`equipe-dashboard-control`) | Tipo / Lock | Handler Backend (`arquivo:linha`) | Chamadores Frontend (`arquivo:linha [método]`) |
| :--- | :--- | :--- | :--- |
| `adblock-blacklist-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1600` (`handle_adblock`) | `src/modules/adblock.js:623` (`openAdblockSetupModal`) |
| `adblock-sso-login` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1580` (`handle_adblock`) | `src/modules/adblock.js:184` (`openAdguardWithSSO`)<br>`src/modules/adblock.js:217` (`openAdguardSSOModal`) |
| `adblock-uninstall` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1617` (`handle_adblock`) | `src/modules/adblock.js:289` (`openAdguardUninstallModal`) |
| `adblock-whitelist-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1603` (`handle_adblock`) | `src/modules/adblock.js:680` (`openAdblockSetupModal`) |
| `appearance` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2250` (`handle_ezsetup`) | `src/modules/system.js:72` (`setAppearance`) |
| `asu-check-toggle` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2159` (`handle_system`) | `src/modules/system.js:652` (`selfUpdatePanel`) |
| `autowan-can-convert-wan` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:1370` (`handle_network`) | `src/modules/render.js:598` (`render`) |
| `autowan-policy-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1331` (`handle_network`) | `src/modules/network.js:240` (`setMwanMode`)<br>`src/modules/network.js:242` (`setMwanMode`)<br>`src/modules/render.js:750` (`render`) |
| `autowan-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1208` (`handle_network`) | `src/modules/render.js:664` (`render`)<br>`src/modules/render.js:712` (`render`) |
| `autowan-wan-to-lan` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1373` (`handle_network`) | `src/modules/render.js:334` (`render`)<br>`src/modules/render.js:581` (`render`)<br>`src/modules/render.js:633` (`render`) |
| `cleanup-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2597` (`handle_ezsetup`) | `src/modules/ezsetup.js:845` (`showArkCleanup`) |
| `cleanup-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2594` (`handle_ezsetup`) | `src/modules/ezsetup.js:822` (`showArkCleanup`) |
| `country` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1367` (`handle_ezsetup`) | `src/modules/wifi.js:1939` (`changeCountry`) |
| `device-fingerprints` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:1486` (`handle_devices`) | `src/modules/lifecycle.js:290` (`fetchData`) |
| `device-reserve-quick` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:1660` (`handle_devices`) | `src/modules/devices.js:991` (`quickReserveIot`) |
| `device-reserve-secondary` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:1623` (`handle_devices`) | `src/modules/devices.js:966` (`quickReserveSecondary`) |
| `device-stations` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2069` (`handle_devices`) | `src/modules/lifecycle.js:291` (`fetchData`) |
| `device-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:1692` (`handle_devices`) | `src/modules/devices.js:1113` (`configureDevice`) |
| `dmz-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2010` (`handle_system`) | `src/modules/system.js:1914` (`dmzCard`)<br>`src/modules/system.js:2038` (`updateDmzStatus`)<br>`src/modules/system.js:2280` (`showDmzModal`)<br>`src/modules/system.js:2310` (`showDmzModal`) |
| `dmz-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2007` (`handle_system`) | `src/modules/system.js:1983` (`updateDmzStatus`)<br>`src/modules/system.js:2073` (`showDmzModal`) |
| `dns-turbo-benchmark` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2088` (`handle_system`) | `src/modules/doctor_perf.js:277` (`openDnsTurboModal`)<br>`src/modules/doctor_perf.js:340` (`openDnsTurboModal`) |
| `dns-turbo-doh` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2083` (`handle_system`) | `src/modules/doctor_perf.js:390` (`openDnsTurboModal`) |
| `dns-turbo-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2075` (`handle_system`) | `src/modules/doctor_perf.js:93` (`openDnsTurboModal`) |
| `doctor-fix` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/doctor.sh:3029` (`handle_doctor`) | `src/modules/doctor_perf.js:1702` (`runDoctorFix`) |
| `doctor-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3021` (`handle_doctor`) | `src/modules/doctor_perf.js:1607` (`showDoctorModal`) |
| `doctor-run` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3025` (`handle_doctor`) | `src/modules/doctor_perf.js:1675` (`runDoctorAudit`) |
| `doctor-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3017` (`handle_doctor`) | `src/modules/lifecycle.js:413` (`fetchData`) |
| `ez-setup-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1445` (`handle_ezsetup`) | `src/modules/ezsetup.js:645` (`showEzSetup`) |
| `ez-setup-install-modules` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1669` (`handle_ezsetup`) | `src/modules/ezsetup.js:687` (`showEzSetup`) |
| `ez-setup-reset` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1345` (`handle_ezsetup`) | `src/modules/ezsetup.js:713` (`showEzSetup`) |
| `ez-setup-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:1342` (`handle_ezsetup`) | `src/modules/ezsetup.js:4` (`loadEzSetup`) |
| `fast-targets` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2115` (`handle_system`) | `src/modules/speedtest.js:161` (`showEmbedSpeedtest`) |
| `feature-dev-mode` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2278` (`handle_ezsetup`) | `src/modules/system.js:3470` (`toggleDevMode`) |
| `feature-install` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2315` (`handle_ezsetup`) | `src/modules/network.js:307` (`toggleMwan3`)<br>`src/modules/system.js:971` (`installFeature`) |
| `feature-install-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2487` (`handle_ezsetup`) | `src/modules/system.js:86` (`loadFeatureInstallLog`) |
| `feature-install-missing` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2491` (`handle_ezsetup`) | `src/modules/system.js:929` (`installMissingFeatures`) |
| `feature-install-missing-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2588` (`handle_ezsetup`) | `src/modules/system.js:907` (`loadMissingInstallLog`) |
| `feature-install-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2470` (`handle_ezsetup`) | `src/modules/system.js:741` (`pollFeatureInstall`) |
| `feature-menu-policy` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2293` (`handle_ezsetup`) | `src/modules/system.js:3506` (`toggleShowUninstalledMenus`) |
| `features` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:1728` (`handle_ezsetup`) | `src/modules/lifecycle.js:34` (`fetchCapabilities`)<br>`src/modules/lifecycle.js:57` (`fetchCapabilities`) |
| `flush-stale-leases` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2066` (`handle_devices`) | `src/modules/devices.js:1083` (`flushStaleLeases`) |
| `https-redirect` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2142` (`handle_system`) | `src/modules/system.js:76` (`changeHttpsRedirect`) |
| `ipv6-disable-full` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2284` (`handle_network`) | `src/modules/network_modals.js:858` (`disableIpv6Full`) |
| `ipv6-mode-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2273` (`handle_network`) | `src/modules/network_modals.js:960` (`showIpv6Modal`) |
| `ipv6-relay-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2277` (`handle_network`) | `src/modules/network_modals.js:1085` (`showIpv6Modal`) |
| `ipv6-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2270` (`handle_network`) | `src/modules/network_modals.js:878` (`showIpv6Modal`) |
| `irqbalance-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:1604` (`handle_sqm`) | `src/modules/doctor_perf.js:988` (`systemPerfCard`)<br>`src/modules/doctor_perf.js:1015` (`systemPerfCard`) |
| `ksmbd-control` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:444` (`handle_storage_wol`) | `src/modules/storage_wol.js:72` (`ksmbdCard`)<br>`src/modules/storage_wol.js:349` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:363` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:377` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:392` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:420` (`openKsmbdModal`) |
| `ksmbd-disk-action` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:623` (`handle_storage_wol`) | `src/modules/storage_wol.js:198` (`openKsmbdFormatConfirmModal`)<br>`src/modules/storage_wol.js:459` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:474` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:490` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:511` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:544` (`openKsmbdModal`) |
| `ksmbd-interface-access` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:527` (`handle_storage_wol`) | `src/modules/storage_wol.js:582` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:597` (`openKsmbdModal`) |
| `ksmbd-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/storage_wol.sh:441` (`handle_storage_wol`) | `src/modules/storage_wol.js:115` (`refreshKsmbdCardSummary`)<br>`src/modules/storage_wol.js:293` (`openKsmbdModal`) |
| `ksmbd-user-action` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:563` (`handle_storage_wol`) | `src/modules/storage_wol.js:662` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:677` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:737` (`openKsmbdModal`) |
| `lan-igmp-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:809` (`handle_network`) | `src/modules/network.js:331` (`toggleIgmp`) |
| `lan-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:806` (`handle_network`) | `src/modules/lifecycle.js:277` (`fetchData`) |
| `language` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1360` (`handle_ezsetup`) | `src/modules/system.js:13` (`setDashboardLanguage`) |
| `manual-update-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2151` (`handle_ezsetup`) | `src/modules/system.js:614` (`startManualPackageUpload`) |
| `mwan` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:938` (`handle_network`) | `src/modules/network.js:237` (`setMwanMode`) |
| `mwan-rule-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1081` (`handle_network`) | `src/modules/network_modals.js:1357` (`deleteMwanRule`) |
| `mwan-rule-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1094` (`handle_network`) | `src/modules/network_modals.js:1375` (`toggleMwanRule`) |
| `mwan-status-fast` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:431` (`handle_network`) | `src/modules/lifecycle.js:249` (`fetchData`) |
| `mwan-torrent-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1107` (`handle_network`) | `src/modules/network_modals.js:1398` (`toggleMwanTorrentPreset`)<br>`src/modules/network_modals.js:1585` (`showMwanTorrentModal`) |
| `mwan3-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1201` (`handle_network`) | `src/modules/network.js:282` (`toggleMwan3`) |
| `nat-fullcone-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2060` (`handle_system`) | `src/modules/system.js:1206` (`setNatFullconeMode`) |
| `nat-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2057` (`handle_system`) | `src/modules/system.js:1111` (`updateNatStatus`) |
| `nat-stun-probe` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2064` (`handle_system`) | `src/modules/system.js:1219` (`runNatStunProbe`) |
| `netwatch-clear` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:1953` (`handle_netwatch`) | `src/modules/netwatch.js:2646` (`netwatchCard`) |
| `netwatch-config-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:1940` (`handle_netwatch`) | `src/modules/netwatch.js:2575` (`netwatchCard`) |
| `netwatch-export` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:1956` (`handle_netwatch`) | `src/modules/netwatch.js:2300` (`_netwatchExportCsv`) |
| `netwatch-history` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:1937` (`handle_netwatch`) | `src/modules/netwatch.js:1676` (`refreshNetwatchSummary`) |
| `netwatch-probe-once` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:1949` (`handle_netwatch`) | `src/modules/netwatch.js:1726` (`_netwatchProbeOnce`) |
| `netwatch-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:1943` (`handle_netwatch`) | `src/modules/netwatch.js:1713` (`_netwatchToggleMonitoring`) |
| `netwatch-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/netwatch.sh:1934` (`handle_netwatch`) | `src/modules/netwatch.js:1673` (`refreshNetwatchSummary`) |
| `netwatch-stop` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:1946` (`handle_netwatch`) | `src/modules/netwatch.js:1696` (`_netwatchToggleMonitoring`) |
| `network-capacity-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2092` (`handle_system`) | `src/modules/doctor_perf.js:533` (`openNetworkCapacityModal`) |
| `ntp-configure-smart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2237` (`handle_system`) | `src/modules/system.js:3782` (`showNtpModal`) |
| `ntp-intercept-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2240` (`handle_system`) | `src/modules/system.js:3709` (`showNtpModal`) |
| `ntp-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2231` (`handle_system`) | `src/modules/system.js:3658` (`showNtpModal`) |
| `ntp-sync-browser` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2234` (`handle_system`) | `src/modules/system.js:3763` (`showNtpModal`) |
| `ping-target-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2233` (`handle_network`) | `src/modules/network.js:2461` (`showLatencyTargetModal`) |
| `pppoe-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2184` (`handle_network`) | `src/modules/network.js:2054` (`showPppoeLogsModal`) |
| `pppoe-profile-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2164` (`handle_network`) | `src/modules/network.js:1590` (`editWan`) |
| `pppoe-profiles-list` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2103` (`handle_network`) | `src/modules/network.js:1412` (`editWan`) |
| `profile` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1358` (`handle_ezsetup`) | `src/modules/lifecycle.js:173` (`switchProfile`) |
| `reboot-confirm` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2053` (`handle_devices`) | `src/modules/system.js:1026` (`showRebootConfirmation`) |
| `reboot-prepare` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2044` (`handle_devices`) | `src/modules/system.js:1020` (`requestReboot`) |
| `self-update-check` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2016` (`handle_ezsetup`) | `src/modules/system.js:487` (`checkBackgroundUpdate`) |
| `self-update-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2044` (`handle_ezsetup`) | `src/modules/system.js:224` (`pollSelfUpdate`) |
| `self-update-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2041` (`handle_ezsetup`) | `src/modules/system.js:182` (`pollSelfUpdate`) |
| `speedify` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1110` (`handle_speedify`) | `src/modules/speedify.js:145` (`speedifyCommand`) |
| `speedify-adapter-priority` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1034` (`handle_speedify`) | `src/modules/speedify.js:183` (`saveSpeedifyAdapterPriority`) |
| `speedify-adapter-rate` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1040` (`handle_speedify`) | `src/modules/speedify.js:186` (`saveSpeedifyAdapterRate`) |
| `speedify-autostart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1092` (`handle_speedify`) | `src/modules/speedify.js:67` (`toggleSpeedifyAutostart`) |
| `speedify-bypass-master` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1026` (`handle_speedify`) | `src/modules/speedify.js:170` (`toggleSpeedifyBypassMaster`) |
| `speedify-bypass-service` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1017` (`handle_speedify`) | `src/modules/speedify.js:152` (`toggleSpeedifyBypass`) |
| `speedify-install-mode` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1070` (`handle_speedify`) | `src/modules/speedify.js:24` (`installSpeedifyMode`)<br>`src/modules/speedify.js:111` (`toggleSpeedifyPower`) |
| `speedify-pairing` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1104` (`handle_speedify`) | `src/modules/speedify.js:35` (`pairSpeedify`) |
| `speedify-power` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1095` (`handle_speedify`) | `src/modules/speedify.js:127` (`toggleSpeedifyPower`)<br>`src/modules/speedify.js:430` (`speedifyCard`) |
| `speedify-prepare` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1089` (`handle_speedify`) | `src/modules/speedify.js:9` (`prepareSpeedifyWans`)<br>`src/modules/speedify.js:109` (`toggleSpeedifyPower`) |
| `speedify-save-config` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1086` (`handle_speedify`) | `src/modules/speedify.js:29` (`saveSpeedifyConfig`) |
| `speedify-uninstall` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1098` (`handle_speedify`) | `src/modules/speedify.js:200` (`uninstallSpeedify`) |
| `speedify-user` | 🟢 Read-Only | `root/usr/lib/ark/modules/speedify.sh:1107` (`handle_speedify`) | `src/modules/speedify.js:49` (`checkSpeedifyUser`) |
| `speedtest-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:1596` (`handle_devices`) | `src/modules/speedtest.js:445` (`applySpeedtestSuggestion`) |
| `speedtest-result` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:1588` (`handle_devices`) | `src/modules/speedtest.js:434` (`loadSpeedtestResult`) |
| `speedtest-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:1496` (`handle_devices`) | `src/modules/speedtest.js:391` (`runSpeedtest`) |
| `speedtest-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:1584` (`handle_devices`) | `src/modules/speedtest.js:425` (`pollSpeedtest`) |
| `sqm-engine-select` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:1599` (`handle_sqm`) | `src/modules/network.js:506` (`selectSqmEngine`) |
| `sqm-gaming-ports` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:1694` (`handle_sqm`) | `src/modules/network.js:607` (`toggleGamingPorts`) |
| `sqm-packet-steering` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:1718` (`handle_sqm`) | `src/modules/network.js:641` (`togglePacketSteering`) |
| `sqm-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:1560` (`handle_sqm`) | `src/modules/lifecycle.js:177` (`switchProfile`)<br>`src/modules/network.js:473` (`toggleSqm`) |
| `sqm-waveform-aplus` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:1621` (`handle_sqm`) | `src/modules/network.js:571` (`toggleWaveformAplus`) |
| `starlink-active-wan-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:222` (`handle_starlink`) | `src/modules/starlink.js:61` (`starlinkCard`) |
| `starlink-always-show-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:260` (`handle_starlink`) | `src/modules/starlink.js:137` (`toggleStarlinkAlwaysShow`) |
| `starlink-public-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:225` (`handle_starlink`) | `src/modules/starlink.js:124` (`toggleStarlinkPublic`) |
| `starlink-telemetry` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:208` (`handle_starlink`) | `src/modules/starlink.js:769` (`readStarlinkTelemetry`) |
| `starlink-telemetry-flush` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:417` (`handle_starlink`) | `src/modules/starlink.js:264` (`flushStarlinkTelemetryRam`) |
| `starlink-telemetry-send-test` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:382` (`handle_starlink`) | `src/modules/starlink.js:213` (`triggerStarlinkTestEmail`) |
| `starlink-telemetry-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:232` (`handle_starlink`) | `src/modules/starlink.js:274` (`updateStarlinkTelemetryStatusBadge`) |
| `starlink-telemetry-test-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:410` (`handle_starlink`) | `src/modules/starlink.js:244` (`pollStarlinkTestEmail`) |
| `system-hardware-auto-tune` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2200` (`handle_system`) | `src/modules/doctor_perf.js:854` (`systemPerfCard`)<br>`src/modules/system.js:2968` (`showHardwareModal`) |
| `system-hardware-info` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2197` (`handle_system`) | `src/modules/lifecycle.js:288` (`fetchData`) |
| `system-hardware-sqm-audit` | 🟢 Read-Only | `root/usr/lib/ark/modules/sqm.sh:2103` (`handle_sqm`) | `src/modules/network.js:687` (`editSqmLimits`) |
| `system-memory-purge` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2102` (`handle_system`) | `src/modules/doctor_perf.js:807` (`systemPerfCard`) |
| `system-network-mode-get` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:1541` (`handle_network`) | `src/modules/system.js:2386` (`showNetworkModeModal`) |
| `system-perf-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:1991` (`handle_system`) | `src/modules/lifecycle.js:279` (`fetchData`) |
| `system-processes-telemetry` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2099` (`handle_system`) | `src/modules/system.js:3002` (`showHardwareModal`) |
| `system-storage-purge` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2106` (`handle_system`) | `src/modules/doctor_perf.js:829` (`systemPerfCard`)<br>`src/modules/system.js:353` (`showUpdateConfirmModal`) |
| `theme` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2601` (`handle_ezsetup`) | `src/modules/system.js:1005` (`useTheme`) |
| `title` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2215` (`handle_ezsetup`) | `src/modules/system.js:69` (`setDashboardTitle`) |
| `upnp-clear-leases` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2050` (`handle_system`) | `src/modules/system.js:1861` (`clearUpnpLeases`) |
| `upnp-delete-lease` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2046` (`handle_system`) | `src/modules/system.js:1849` (`deleteUpnpLease`) |
| `upnp-restart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2053` (`handle_system`) | `src/modules/system.js:1878` (`restartUpnpDaemon`) |
| `upnp-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2014` (`handle_system`) | `src/modules/system.js:1618` (`updateUpnpStatus`) |
| `upnp-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2017` (`handle_system`) | `src/modules/doctor_perf.js:1203` (`systemPerfCard`) |
| `wan-optimize-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:1562` (`handle_network`) | `src/modules/network_modals.js:5` (`showWanOptimizationsModal`) |
| `wan-probe-mtu` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1549` (`handle_network`) | `src/modules/network_modals.js:180` (`showWanOptimizationsModal`) |
| `wifi` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:557` (`handle_wifi`) | `src/modules/wifi.js:170` (`changeWifiPassword`) |
| `wifi-add` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:880` (`handle_wifi`) | `src/modules/wifi.js:281` (`showAddWifiModal`) |
| `wifi-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:970` (`handle_wifi`) | `src/modules/wifi.js:966` (`editWifiNetwork`) |
| `wifi-dfs-optimize` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1412` (`handle_wifi`) | `src/modules/render.js:1643` (`render`)<br>`src/modules/wifi.js:1442` (`optimizeDfs`) |
| `wifi-enhancer-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:2535` (`handle_wifi`) | `src/modules/wifi.js:2358` (`updateWifiEnhancerUI`)<br>`src/modules/wifi.js:2409` (`showWifiEnhancerModal`)<br>`src/modules/wifi.js:2507` (`showWifiEnhancerModal`) |
| `wifi-enhancer-upgrade` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2538` (`handle_wifi`) | `src/modules/wifi.js:2505` (`showWifiEnhancerModal`) |
| `wifi-iot-optimize` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1348` (`handle_wifi`) | `src/modules/render.js:1593` (`render`)<br>`src/modules/wifi.js:1412` (`optimizeIot`) |
| `wifi-mesh-pair-open` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1858` (`handle_wifi`) | `src/modules/wifi.js:2275` (`showMeshModal`) |
| `wifi-mesh-satellite-discover` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:1903` (`handle_wifi`) | `src/modules/wifi.js:2580` (`showSatelliteWizardModal`) |
| `wifi-mesh-satellite-revert` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2266` (`handle_wifi`) | `src/modules/wifi.js:3341` (`showSatelliteWizardModal`) |
| `wifi-mesh-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1866` (`handle_wifi`) | `src/modules/wifi.js:2302` (`showMeshModal`)<br>`src/modules/wifi.js:2333` (`showMeshModal`) |
| `wifi-mlo-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2545` (`handle_wifi`) | `src/modules/wifi.js:2105` (`toggleWifiMlo`) |
| `wifi-roaming-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1608` (`handle_wifi`) | `src/modules/wifi.js:2014` (`toggleRoaming`) |
| `wifi-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:573` (`handle_wifi`) | `src/modules/wifi.js:340` (`_executeWifiToggle`) |
| `wifi-txbalance-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1798` (`handle_wifi`) | `src/modules/wifi.js:2207` (`_applyTxBalance`) |
| `wifi-usteer-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1697` (`handle_wifi`) | `src/modules/wifi.js:2039` (`toggleUsteer`) |
| `wifi-wed-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1450` (`handle_wifi`) | `src/modules/render.js:1498` (`render`) |
| `wifi-wifi6-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2415` (`handle_wifi`) | `src/modules/wifi.js:2081` (`toggleWifi6Accel`) |
| `wifi-wps-pbc` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1564` (`handle_wifi`) | `src/modules/wifi.js:1982` (`triggerWpsPbc`) |
| `wifi-wps-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1532` (`handle_wifi`) | `src/modules/wifi.js:1958` (`toggleWps`) |
| `wireguard-autostart-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1610` (`handle_vpn`) | `src/modules/vpn.js:1080` (`wireguardCard`) |
| `wireguard-client-access-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1625` (`handle_vpn`) | `src/modules/vpn.js:552` (`showWireGuardClientModal`) |
| `wireguard-client-conf-get` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:1628` (`handle_vpn`) | `src/modules/vpn.js:455` (`showWireGuardClientModal`) |
| `wireguard-client-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1637` (`handle_vpn`) | `src/modules/vpn.js:724` (`showWireGuardClientModal`) |
| `wireguard-client-import` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1622` (`handle_vpn`) | `src/modules/vpn.js:931` (`showWireGuardClientModal`) |
| `wireguard-client-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:1631` (`handle_vpn`) | `src/modules/vpn.js:453` (`showWireGuardClientModal`) |
| `wireguard-client-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1634` (`handle_vpn`) | `src/modules/vpn.js:688` (`showWireGuardClientModal`) |
| `wireguard-disable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1607` (`handle_vpn`) | `src/modules/vpn.js:180` (`disableWireguard`) |
| `wireguard-enable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1604` (`handle_vpn`) | `src/modules/vpn.js:161` (`enableWireguard`) |
| `wireguard-peer-add` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1613` (`handle_vpn`) | `src/modules/vpn.js:329` (`showWireGuardModal`) |
| `wireguard-peer-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1616` (`handle_vpn`) | `src/modules/vpn.js:401` (`showWireGuardModal`) |
| `wireguard-peer-qr` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:1619` (`handle_vpn`) | `src/modules/vpn.js:381` (`showWireGuardModal`) |
| `wireguard-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:1598` (`handle_vpn`) | `src/modules/vpn.js:253` (`showWireGuardModal`) |
| `wol-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/storage_wol.sh:796` (`handle_storage_wol`) | `src/modules/storage_wol.js:911` (`refreshWolCardSummary`)<br>`src/modules/storage_wol.js:997` (`openWolModal`) |
| `wol-target-save` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:828` (`handle_storage_wol`) | `src/modules/devices.js:1956` (`configureDevice`)<br>`src/modules/storage_wol.js:1079` (`openWolModal`) |
| `wol-wake` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:799` (`handle_storage_wol`) | `src/modules/storage_wol.js:974` (`triggerWolWake`) |
| `zerotier-autostart-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1595` (`handle_vpn`) | `src/modules/vpn.js:113` (`zerotierCard`) |
| `zerotier-disable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1578` (`handle_vpn`) | `src/modules/vpn.js:24` (`disableZerotier`) |
| `zerotier-enable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1575` (`handle_vpn`) | `src/modules/vpn.js:6` (`enableZerotier`) |
| `zerotier-join` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1589` (`handle_vpn`) | `src/modules/vpn.js:48` (`joinZerotier`) |
| `zerotier-leave` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:1592` (`handle_vpn`) | `src/modules/vpn.js:64` (`leaveZerotier`) |
| `zram-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2071` (`handle_system`) | `src/modules/doctor_perf.js:22` (`showHighRamZramConfirmModal`)<br>`src/modules/doctor_perf.js:60` (`showLowEndMipsZramConfirmModal`)<br>`src/modules/doctor_perf.js:1140` (`systemPerfCard`) |

---

## 3. Índice Cirúrgico de Funções Backend (`root/usr/lib/ark/**/*.sh`)

### `root/usr/lib/ark/common.sh` (3579 linhas, 131 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `bool()` | `32–37` | 6L |
| `ez_bool()` | `39–44` | 6L |
| `json_escape()` | `51–60` | 10L |
| `json_bool_value()` | `62–64` | 3L |
| `ark_has_apk()` | `67–69` | 3L |
| `ark_has_opkg()` | `71–73` | 3L |
| `ark_has_qca_wifi()` | `76–80` | 5L |
| `ark_hostapd_has_wnm()` | `85–101` | 17L |
| `ark_has_qualcomm_son()` | `105–111` | 7L |
| `ark_ensure_working_distfeeds()` | `113–140` | 28L |
| `ark_has_fw4()` | `142–144` | 3L |
| `ark_has_nftables()` | `146–148` | 3L |
| `ark_firewall_engine()` | `150–156` | 7L |
| `is_fw4()` | `158–160` | 3L |
| `is_fw3()` | `162–164` | 3L |
| `is_swconfig()` | `166–168` | 3L |
| `ark_cpu_cores()` | `170–175` | 6L |
| `ark_has_native_hw_queues()` | `177–220` | 44L |
| `ark_is_hub_mode()` | `222–228` | 7L |
| `ark_is_satellite_or_ap()` | `230–246` | 17L |
| `ark_ap_uplink_dev()` | `248–274` | 27L |
| `ark_language()` | `276–296` | 21L |
| `installed()` | `299–356` | 58L |
| `hidden()` | `358–360` | 3L |
| `running()` | `362–380` | 19L |
| `ark_is_init_enabled()` | `382–392` | 11L |
| `ark_clear_feature_user_disabled()` | `396–413` | 18L |
| `ark_feature_policy_drifted()` | `415–521` | 107L |
| `ark_get_drifted_features()` | `523–535` | 13L |
| `ark_ensure_adguardhome_circuit_breaker()` | `537–565` | 29L |
| `ark_check_post_upgrade_drift()` | `567–626` | 60L |
| `ark_post_upgrade_hygiene()` | `628–715` | 88L |
| `ark_current_version()` | `718–726` | 9L |
| `ark_update_repo()` | `728–730` | 3L |
| `normalize_version()` | `732–734` | 3L |
| `ark_acquire_lock()` | `740–762` | 23L |
| `ark_release_lock()` | `764–769` | 6L |
| `ez_backup()` | `771–800` | 30L |
| `detect_dns_blocker()` | `802–853` | 52L |
| `ark_calculate_rps_mask()` | `855–871` | 17L |
| `ark_sqm_owns_device()` | `873–885` | 13L |
| `ark_cake_memlimit()` | `887–890` | 4L |
| `ark_upnp_is_legacy_iptables()` | `894–921` | 28L |
| `ark_upnp_is_legacy_nftables_on_fw3()` | `923–944` | 22L |
| `ark_migrate_upnp_variant()` | `946–1028` | 83L |
| `ark_sanitize_upnp_config()` | `1030–1074` | 45L |
| `_ark_nat_uci()` | `1077–1083` | 7L |
| `ark_wan_ipv4_get()` | `1086–1095` | 10L |
| `ark_classify_ipv4_scope()` | `1098–1127` | 30L |
| `ark_has_einat_ebpf()` | `1129–1136` | 8L |
| `ark_einat_active()` | `1138–1144` | 7L |
| `ark_has_fw4_fullcone_support()` | `1146–1173` | 28L |
| `ark_has_fw3_fullcone_support()` | `1175–1184` | 10L |
| `ark_nat_detect_capabilities()` | `1187–1319` | 133L |
| `ark_fw4_reload_preserving_upnp()` | `1322–1337` | 16L |
| `ark_optimize_nat_endpoint_independent()` | `1343–1383` | 41L |
| `ark_sync_clat_p2p_routes()` | `1388–1433` | 46L |
| `ark_safe_storage_reboot()` | `1440–1533` | 94L |
| `ark_harden_transmission_config()` | `1536–1591` | 56L |
| `ark_cleanup_dhcpv6_orphans()` | `1594–1612` | 19L |
| `ark_sanitize_wan6_config()` | `1615–1705` | 91L |
| `ark_sanitize_lan_ipv6()` | `1708–1779` | 72L |
| `ark_ipv6_expand_prefix64()` | `1782–1812` | 31L |
| `ark_has_active_device_limits()` | `1814–1828` | 15L |
| `ark_ipv6_prefix_hygiene()` | `1831–1965` | 135L |
| `ark_auto_enable_factory_wifi()` | `1969–2003` | 35L |
| `ark_dev_supports_mtu()` | `2006–2033` | 28L |
| `_ark_set_single_device_mtu()` | `2037–2115` | 79L |
| `ark_ensure_phys_device_mtu()` | `2117–2150` | 34L |
| `ark_ensure_wan_mtu_fix()` | `2153–2172` | 20L |
| `ark_probe_path_mtu()` | `2176–2268` | 93L |
| `ark_get_min_wan_mtu()` | `2271–2340` | 70L |
| `ark_optimal_wg_mtu()` | `2346–2370` | 25L |
| `ark_sync_lan_ipv6_ra_mtu()` | `2374–2411` | 38L |
| `ark_ensure_phys_device_mac()` | `2416–2506` | 91L |
| `ez_get()` | `2514–2514` | 1L |
| `ez_set()` | `2516–2516` | 1L |
| `cleanup_backup()` | `2518–2531` | 14L |
| `ark_kill_package_fetchers()` | `2533–2538` | 6L |
| `ark_run_limited()` | `2540–2559` | 20L |
| `guest_l3_device()` | `2561–2566` | 6L |
| `active_wan_networks()` | `2568–2574` | 7L |
| `sqm_device_for_network()` | `2576–2590` | 15L |
| `find_dhcp_host()` | `2592–2601` | 10L |
| `sanitize_dhcp_hostnames()` | `2603–2616` | 14L |
| `apply_lan_dhcp_dns()` | `2618–2630` | 13L |
| `same_managed_subnet()` | `2632–2660` | 29L |
| `sync_adguard_ipv6()` | `2662–2694` | 33L |
| `firewall_wan_zone_section()` | `2696–2700` | 5L |
| `firewall_zone_has_network()` | `2702–2705` | 4L |
| `lan_bridge_section()` | `2707–2709` | 3L |
| `lan_bridge_port_count()` | `2711–2715` | 5L |
| `find_switch_vlan()` | `2717–2729` | 13L |
| `swconfig_remove_port_from_vlan()` | `2731–2744` | 14L |
| `swconfig_add_port_to_vlan()` | `2746–2767` | 22L |
| `ark_board_switch_role_ports()` | `2770–2786` | 17L |
| `ark_board_switch_wan_port()` | `2788–2805` | 18L |
| `ark_board_switch_cpu_tag()` | `2807–2815` | 9L |
| `ark_board_uses_legacy_ifname()` | `2817–2827` | 11L |
| `swconfig_port_num()` | `2829–2844` | 16L |
| `bridge_has_port()` | `2846–2849` | 4L |
| `add_lan_port()` | `2851–2863` | 13L |
| `remove_lan_port()` | `2865–2875` | 11L |
| `configure_uhttpd_listeners()` | `2877–2886` | 10L |
| `zerotier_ram_compress()` | `2888–2928` | 41L |
| `get_primary_wan_dev()` | `2930–2956` | 27L |
| `get_active_online_wan_dev()` | `2958–2995` | 38L |
| `get_internet_led_sysfs()` | `2997–3028` | 32L |
| `get_internet_alert_led_sysfs()` | `3030–3042` | 13L |
| `ark_has_qsdk_ecm()` | `3047–3055` | 9L |
| `ark_has_doh_proxy()` | `3058–3065` | 8L |
| `ark_sync_doh_proxy()` | `3071–3222` | 152L |
| `ark_is_readonly_action()` | `3228–3263` | 36L |
| `ark_try_lock_dir()` | `3266–3289` | 24L |
| `ark_mutation_lock_is_held()` | `3291–3297` | 7L |
| `ark_acquire_mutation_lock()` | `3299–3320` | 22L |
| `ark_release_mutation_lock()` | `3322–3335` | 14L |
| `ark_invalidate_caches()` | `3337–3348` | 12L |
| `ark_restore_mutation_trap()` | `3350–3357` | 8L |
| `ark_usteer_expected_ssids()` | `3362–3391` | 30L |
| `ark_usteer_configured_ssids()` | `3394–3429` | 36L |
| `ark_usteer_ssids_dirty()` | `3432–3438` | 7L |
| `ark_usteer_sync_ssids()` | `3441–3462` | 22L |
| `ark_usteer_apply_defaults()` | `3465–3491` | 27L |
| `ark_tls_ca_available()` | `3494–3508` | 15L |
| `ark_tls_verify_ready()` | `3511–3520` | 10L |
| `ark_wget_tls()` | `3523–3529` | 7L |
| `ark_curl_tls()` | `3531–3537` | 7L |
| `ark_uclient_tls()` | `3539–3545` | 7L |
| `ark_http_download_strict()` | `3548–3569` | 22L |
| `ark_jool_instance_running()` | `3572–3577` | 6L |

### `root/usr/lib/ark/dhcp_fingerprint.sh` (48 linhas, 0 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |

### `root/usr/lib/ark/hw-tune.sh` (1246 linhas, 25 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_hw_cpu_bitmask()` | `10–24` | 15L |
| `ark_hw_cpus_to_bitmask()` | `27–55` | 29L |
| `_ark_hw_uci()` | `61–67` | 7L |
| `ark_hw_resolve_phys_dev()` | `70–102` | 33L |
| `ark_hw_list_wan_phys_devs()` | `105–124` | 20L |
| `ark_hw_netdev_rx_queues()` | `127–135` | 9L |
| `ark_hw_netdev_tx_queues()` | `138–146` | 9L |
| `ark_hw_is_pppoe_wan_dev()` | `149–168` | 20L |
| `ark_hw_ccd0_worker_cpus()` | `171–233` | 63L |
| `ark_hw_detect_wifi_active()` | `236–267` | 32L |
| `ark_hw_has_ingress_sqm()` | `274–284` | 11L |
| `ark_hw_latency_profile()` | `287–316` | 30L |
| `ark_hw_apply_budget_usecs()` | `320–338` | 19L |
| `ark_hw_apply_iface_latency()` | `341–391` | 51L |
| `ark_hw_compute_rps_target()` | `398–595` | 198L |
| `ark_hw_tune_irq_affinity()` | `598–733` | 136L |
| `ark_hw_max_thermal_mc()` | `740–764` | 25L |
| `ark_hw_tune_usb_nic()` | `767–793` | 27L |
| `ark_hw_disable_power_saving()` | `797–902` | 106L |
| `ark_hw_tune_cpufreq()` | `905–974` | 70L |
| `ark_hw_collect_offload_telemetry()` | `986–1062` | 77L |
| `ark_is_packet_steering_enabled()` | `1065–1077` | 13L |
| `ark_hw_apply_xps_all()` | `1080–1151` | 72L |
| `ark_hw_apply_rps_all()` | `1154–1188` | 35L |
| `ark_sync_packet_steering()` | `1191–1246` | 56L |

### `root/usr/lib/ark/led.sh` (777 linhas, 12 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_get_led_sys()` | `25–31` | 7L |
| `_get_net_sys()` | `33–39` | 7L |
| `ark_led_normalize_hex()` | `42–89` | 48L |
| `ark_led_detect_topology()` | `92–142` | 51L |
| `ark_led_calibrate_curves()` | `145–183` | 39L |
| `ark_led_set_speed()` | `186–207` | 22L |
| `ark_led_start_rainbow()` | `210–231` | 22L |
| `ark_led_stop_rainbow()` | `233–240` | 8L |
| `ark_led_set_effect()` | `243–435` | 193L |
| `ark_led_apply_preset()` | `438–585` | 148L |
| `ark_led_sync_runtime()` | `588–632` | 45L |
| `ark_led_update_wan_status()` | `635–777` | 143L |

### `root/usr/lib/ark/logging.sh` (41 linhas, 5 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_mask_sensitive()` | `8–13` | 6L |
| `ark_log()` | `15–19` | 5L |
| `ark_warn()` | `21–26` | 6L |
| `ark_err()` | `28–33` | 6L |
| `ark_audit()` | `35–41` | 7L |

### `root/usr/lib/ark/modules/adblock.sh` (1633 linhas, 15 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `adblock_status_json()` | `13–223` | 211L |
| `adblock_apply_rules()` | `225–407` | 183L |
| `adblock_apply_blacklist()` | `409–411` | 3L |
| `adblock_sync_blacklist()` | `413–579` | 167L |
| `adblock_sync_whitelist()` | `581–771` | 191L |
| `sync_dns_intercept()` | `773–819` | 47L |
| `adblock_configure()` | `821–1010` | 190L |
| `adblock_mark_enabled()` | `1012–1018` | 7L |
| `adblock_enable()` | `1020–1260` | 241L |
| `adblock_restore_dns()` | `1262–1367` | 106L |
| `adblock_disable()` | `1369–1434` | 66L |
| `adblock_uninstall()` | `1436–1490` | 55L |
| `adblock_toggle()` | `1492–1503` | 12L |
| `adblock_sso_login()` | `1505–1574` | 70L |
| `handle_adblock()` | `1576–1629` | 54L |

### `root/usr/lib/ark/modules/devices.sh` (2073 linhas, 20 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `flush_stale_leases()` | `18–91` | 74L |
| `device_get_stations()` | `93–123` | 31L |
| `device_get_stations_raw()` | `125–587` | 463L |
| `speedtest_history_file()` | `589–593` | 5L |
| `speedtest_history_append()` | `595–609` | 15L |
| `speedtest_history_json()` | `611–642` | 32L |
| `speedtest_schedule_weak_cleanup()` | `644–657` | 14L |
| `speedtest_download_fallback_mbps()` | `659–750` | 92L |
| `speedtest_upload_fallback_mbps()` | `752–796` | 45L |
| `device_limits_json()` | `798–818` | 21L |
| `apply_device_bandwidth_limits()` | `820–1000` | 181L |
| `device_apply_parental()` | `1002–1269` | 268L |
| `can_install_speedtest_flash()` | `1271–1286` | 16L |
| `speedtest_storage_json()` | `1288–1303` | 16L |
| `prepare_speedtest()` | `1305–1356` | 52L |
| `satellite_sync_master_leases_if_needed()` | `1358–1396` | 39L |
| `get_device_fingerprints_raw()` | `1398–1439` | 42L |
| `get_device_fingerprints()` | `1441–1464` | 24L |
| `setup_dhcp_fingerprint_hook()` | `1466–1482` | 17L |
| `handle_devices()` | `1484–2073` | 590L |

### `root/usr/lib/ark/modules/doctor.sh` (3112 linhas, 6 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_dns_probe_local_port()` | `23–36` | 14L |
| `ark_doctor_audit()` | `38–2980` | 2943L |
| `doctor_get_status()` | `2982–2991` | 10L |
| `doctor_get_log()` | `2993–3002` | 10L |
| `doctor_release_lock()` | `3004–3009` | 6L |
| `handle_doctor()` | `3011–3107` | 97L |

### `root/usr/lib/ark/modules/ezsetup.sh` (2729 linhas, 43 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `feature_package()` | `24–49` | 26L |
| `bulk_feature_keys()` | `51–53` | 3L |
| `feature_missing_installable()` | `55–80` | 26L |
| `cleanup_packages()` | `82–98` | 17L |
| `cleanup_label()` | `100–110` | 11L |
| `cleanup_desc()` | `112–122` | 11L |
| `cleanup_recommended()` | `124–126` | 3L |
| `cleanup_removable()` | `128–138` | 11L |
| `cleanup_installed_count()` | `140–150` | 11L |
| `cleanup_status_json()` | `152–171` | 20L |
| `cleanup_speedify_residue()` | `173–190` | 18L |
| `cleanup_apply_keys()` | `192–216` | 25L |
| `feature_active()` | `218–255` | 38L |
| `ark_feature_toggle_internal()` | `257–446` | 190L |
| `ark_feature_remove_internal()` | `448–499` | 52L |
| `ark_enforce_saved_feature_policies()` | `501–512` | 12L |
| `version_gt()` | `514–524` | 11L |
| `ark_package_manager()` | `526–531` | 6L |
| `ark_cpu_arch()` | `533–537` | 5L |
| `ark_can_run_aarch64()` | `539–544` | 6L |
| `ark_mem_total_kb()` | `546–550` | 5L |
| `ark_overlay_avail_kb()` | `552–556` | 5L |
| `ark_tmp_avail_kb()` | `558–562` | 5L |
| `ark_best_profile()` | `564–576` | 13L |
| `ark_actual_profile()` | `578–584` | 7L |
| `ark_installed_profile()` | `586–594` | 9L |
| `ark_update_asset_name()` | `596–606` | 11L |
| `ark_remove_opposite_profile()` | `608–637` | 30L |
| `ark_install_package_file()` | `639–706` | 68L |
| `ark_http_get()` | `708–730` | 23L |
| `ark_http_download()` | `732–748` | 17L |
| `ark_latest_release()` | `750–766` | 17L |
| `ark_latest_changelog()` | `768–780` | 13L |
| `ark_update_json()` | `782–830` | 49L |
| `ark_operation_profile()` | `832–832` | 1L |
| `apply_operation_profile()` | `834–910` | 77L |
| `ez_progress()` | `912–912` | 1L |
| `ez_json()` | `914–1011` | 98L |
| `ez_apply_wifi_iface()` | `1013–1023` | 11L |
| `ez_apply_guest_network()` | `1025–1071` | 47L |
| `ez_apply_guest_limit()` | `1073–1088` | 16L |
| `feature_json()` | `1090–1338` | 249L |
| `handle_ezsetup()` | `1340–2729` | 1390L |

### `root/usr/lib/ark/modules/netwatch.sh` (1968 linhas, 38 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_netwatch_now()` | `10–16` | 7L |
| `_netwatch_sys_uptime_sec()` | `18–29` | 12L |
| `_netwatch_fmt_ts()` | `31–39` | 9L |
| `_netwatch_tz_offset()` | `41–56` | 16L |
| `_netwatch_ram_dir()` | `58–60` | 3L |
| `_netwatch_invalidate_env_cache()` | `62–64` | 3L |
| `_netwatch_uci_get()` | `66–76` | 11L |
| `_netwatch_uci_set()` | `78–82` | 5L |
| `netwatch_ensure_config()` | `84–123` | 40L |
| `_netwatch_is_safe_usb_partition()` | `125–150` | 26L |
| `_netwatch_find_usb_dir()` | `152–182` | 31L |
| `netwatch_detect_storage_tier()` | `184–246` | 63L |
| `_netwatch_valid_host()` | `248–260` | 13L |
| `_netwatch_sanitize_label()` | `262–267` | 6L |
| `_netwatch_validate_targets()` | `269–299` | 31L |
| `_netwatch_resolve_wan()` | `301–358` | 58L |
| `_netwatch_probe_icmp()` | `360–383` | 24L |
| `_netwatch_now_ms()` | `385–394` | 10L |
| `_netwatch_probe_udp()` | `396–555` | 160L |
| `_netwatch_read_wan_counters()` | `557–591` | 35L |
| `_netwatch_sqm_limits_kbps()` | `593–613` | 21L |
| `_netwatch_target_key()` | `615–617` | 3L |
| `_netwatch_update_p95()` | `619–631` | 13L |
| `_netwatch_run_ondrop_trace()` | `633–656` | 24L |
| `_netwatch_append_minute()` | `658–730` | 73L |
| `_netwatch_write_status_json()` | `732–870` | 139L |
| `netwatch_collect_tick()` | `875–1415` | 541L |
| `netwatch_flush_persist()` | `1417–1440` | 24L |
| `netwatch_restore_persist()` | `1442–1453` | 12L |
| `_netwatch_daemon_running()` | `1455–1465` | 11L |
| `netwatch_status_json()` | `1467–1491` | 25L |
| `netwatch_history_json()` | `1493–1651` | 159L |
| `netwatch_config_set()` | `1653–1735` | 83L |
| `netwatch_start()` | `1737–1778` | 42L |
| `netwatch_stop()` | `1780–1801` | 22L |
| `netwatch_clear()` | `1803–1816` | 14L |
| `netwatch_export_csv()` | `1818–1928` | 111L |
| `handle_netwatch()` | `1930–1968` | 39L |

### `root/usr/lib/ark/modules/network.sh` (2291 linhas, 10 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `apply_wan_proto()` | `18–107` | 90L |
| `apply_wan_modem_access()` | `109–154` | 46L |
| `ark_wan_base_phys_dev()` | `156–179` | 24L |
| `ark_cleanup_wan_vlan_device()` | `181–239` | 59L |
| `bind_uhttpd_to_lan_ip()` | `241–244` | 4L |
| `mwan3_toggle()` | `246–283` | 38L |
| `mwan_status_fast()` | `285–357` | 73L |
| `_ark_lan_status_raw()` | `359–410` | 52L |
| `lan_status_fast()` | `412–426` | 15L |
| `handle_network()` | `428–2291` | 1864L |

### `root/usr/lib/ark/modules/network_ipv6_mwan.sh` (2356 linhas, 32 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `autowan_can_convert()` | `15–49` | 35L |
| `get_physical_wan_dev()` | `51–86` | 36L |
| `autowan_can_convert_wan_json()` | `88–144` | 57L |
| `system_network_mode_get()` | `146–200` | 55L |
| `system_network_mode_set()` | `202–447` | 246L |
| `restore_ipv6_firewall_rules()` | `449–497` | 49L |
| `ark_ensure_ipv6_dhcpv6_client()` | `499–520` | 22L |
| `enable_ipv6_dual_stack()` | `522–617` | 96L |
| `ark_reconcile_dhcp_v6only_devices()` | `619–650` | 32L |
| `ark_has_per_device_ipv6_only()` | `652–670` | 19L |
| `ark_sync_ipv6_doh_fastfail()` | `672–697` | 26L |
| `ark_sync_nat64_jool()` | `699–750` | 52L |
| `ark_sync_lan_ipv6_dns()` | `752–875` | 124L |
| `ark_release_per_device_ipv6_only_dhcp()` | `877–910` | 34L |
| `clean_ipv6_selective_firewall()` | `912–948` | 37L |
| `sync_ipv6_selective_firewall()` | `950–1189` | 240L |
| `ark_has_multi_wan()` | `1191–1205` | 15L |
| `sync_nptv6_firewall()` | `1207–1217` | 11L |
| `clean_nptv6_firewall()` | `1219–1225` | 7L |
| `save_pre_clat_state()` | `1227–1247` | 21L |
| `ark_register_cloudflare_warp_v6()` | `1249–1305` | 57L |
| `sync_ipv6_clat_tunnel()` | `1307–1435` | 129L |
| `clean_ipv6_clat_tunnel()` | `1437–1513` | 77L |
| `set_ipv6_mode()` | `1515–1653` | 139L |
| `set_ipv6_relay()` | `1655–1696` | 42L |
| `toggle_ipv6_device()` | `1698–1720` | 23L |
| `get_ipv6_status()` | `1722–1799` | 78L |
| `disable_ipv6_full()` | `1803–1865` | 63L |
| `mwan3_reorder_rules()` | `1867–1913` | 47L |
| `get_configured_ping_track_ips()` | `1915–1953` | 39L |
| `ensure_mwan3_ark_config()` | `1955–2323` | 369L |
| `mwan3_sync_lifecycle()` | `2325–2355` | 31L |

### `root/usr/lib/ark/modules/speedify.sh` (1126 linhas, 54 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `speedify_detected_install_mode()` | `13–28` | 16L |
| `speedify_ipk_name()` | `30–46` | 17L |
| `speedify_extract_package()` | `48–65` | 18L |
| `install_speedify_official()` | `67–105` | 39L |
| `speedify_save_config()` | `107–121` | 15L |
| `speedify_loader_path()` | `123–140` | 18L |
| `speedify_library_path()` | `142–149` | 8L |
| `speedify_write_cli_wrapper()` | `151–163` | 13L |
| `speedify_package_url()` | `165–171` | 7L |
| `speedify_fetch_package()` | `173–189` | 17L |
| `speedify_ensure_tun()` | `191–209` | 19L |
| `speedify_tunnel_device()` | `211–215` | 5L |
| `speedify_firewall_zone_section()` | `217–221` | 5L |
| `speedify_firewall_forwarding_exists()` | `223–231` | 9L |
| `speedify_clean_zone_devices()` | `233–240` | 8L |
| `speedify_start_extracted()` | `242–280` | 39L |
| `speedify_install_external()` | `282–304` | 23L |
| `speedify_start_external_saved()` | `306–313` | 8L |
| `speedify_install_ram()` | `315–336` | 22L |
| `speedify_install_auto_safe()` | `338–359` | 22L |
| `speedify_clean_runtime_network()` | `361–389` | 29L |
| `speedify_prepare_runtime_network()` | `391–440` | 50L |
| `speedify_auto_prepare_wan2()` | `442–460` | 19L |
| `speedify_prepare_wans()` | `462–518` | 57L |
| `speedify_status_json()` | `520–554` | 35L |
| `speedify_cli_action()` | `556–569` | 14L |
| `speedify_wait_tunnel()` | `571–579` | 9L |
| `speedify_route_ok()` | `581–587` | 7L |
| `speedify_wait_route()` | `589–597` | 9L |
| `mwan3_service_running()` | `599–601` | 3L |
| `speedify_pause_mwan3()` | `603–612` | 10L |
| `speedify_restore_mwan3()` | `614–625` | 12L |
| `speedify_configure_downstream_subnets()` | `627–641` | 15L |
| `speedify_safe_connect()` | `643–665` | 23L |
| `speedify_watchdog()` | `667–684` | 18L |
| `speedify_safe_disconnect()` | `686–706` | 21L |
| `speedify_stop_runtime()` | `708–737` | 30L |
| `speedify_start_ui_helper()` | `739–743` | 5L |
| `speedify_adapter_valid()` | `745–745` | 1L |
| `speedify_mask_email()` | `747–758` | 12L |
| `speedify_pairing_json()` | `760–769` | 10L |
| `speedify_user_json()` | `771–784` | 14L |
| `speedify_autostart_set()` | `786–799` | 14L |
| `speedify_recover_runtime()` | `801–829` | 29L |
| `speedify_power_set()` | `831–874` | 44L |
| `speedify_autostart_run()` | `876–882` | 7L |
| `speedify_cli_path()` | `884–891` | 8L |
| `speedify_runtime_running()` | `893–893` | 1L |
| `speedify_supported()` | `895–906` | 12L |
| `speedify_external_target()` | `908–918` | 11L |
| `speedify_storage_json()` | `920–941` | 22L |
| `speedify_state_value()` | `943–951` | 9L |
| `speedify_uninstall()` | `953–1009` | 57L |
| `handle_speedify()` | `1013–1122` | 110L |

### `root/usr/lib/ark/modules/sqm.sh` (2125 linhas, 37 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_has_cake_mq()` | `14–17` | 4L |
| `ark_has_auto_dscp()` | `19–27` | 9L |
| `ark_has_ctinfo()` | `29–33` | 5L |
| `ark_has_l4s_dscp()` | `35–43` | 9L |
| `ark_apply_ingress_voice_tin_filters()` | `45–65` | 21L |
| `ark_sync_sqm_gaming_dns()` | `67–117` | 51L |
| `ark_promote_cake_mq()` | `119–305` | 187L |
| `ark_is_gaming_ports_enabled()` | `307–319` | 13L |
| `ark_sync_gaming_ports_and_bql()` | `321–517` | 197L |
| `ark_get_sqm_engine()` | `556–568` | 13L |
| `ark_apply_sqm_engine_to_section()` | `570–583` | 14L |
| `get_system_hardware_sqm_audit()` | `585–674` | 90L |
| `sqm_apply_upload_only()` | `676–707` | 32L |
| `ensure_qos_equipe()` | `709–719` | 11L |
| `ark_sqm_ack_filter_opt()` | `721–731` | 11L |
| `ark_sqm_ingress_rtt_opt()` | `733–752` | 20L |
| `ark_sqm_ingress_mode_opt()` | `754–773` | 20L |
| `ark_sqm_ifb_cake_mq_min_kbps()` | `775–789` | 15L |
| `ark_sqm_ingress_diffserv_cutoff_kbps()` | `791–801` | 11L |
| `ensure_sqm_section()` | `803–988` | 186L |
| `sqm_section_for_network()` | `990–992` | 3L |
| `apply_guest_tc_limit()` | `994–1020` | 27L |
| `ark_sqm_save_offload_state()` | `1022–1074` | 53L |
| `sync_sqm_flow_offload()` | `1076–1146` | 71L |
| `ark_sync_lan_selective_offload()` | `1148–1171` | 24L |
| `ark_sqm_autorate_toggle()` | `1173–1191` | 19L |
| `ark_sqm_autorate_step()` | `1193–1367` | 175L |
| `ark_sqm_autorate_status()` | `1369–1384` | 16L |
| `ark_sqm_verify_device()` | `1386–1409` | 24L |
| `ark_sqm_verify_queues()` | `1411–1435` | 25L |
| `ark_sqm_sync_memory_limits()` | `1437–1465` | 29L |
| `get_sqm_resource_plan()` | `1467–1479` | 13L |
| `ark_sqm_restart_checked()` | `1481–1486` | 6L |
| `ark_sqm_select_engine()` | `1488–1535` | 48L |
| `ark_sqm_disable_stale_queues()` | `1537–1545` | 9L |
| `ark_sqm_sync_feature_state()` | `1547–1554` | 8L |
| `handle_sqm()` | `1556–2125` | 570L |

### `root/usr/lib/ark/modules/starlink.sh` (426 linhas, 8 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `starlink_cgnat_ipv4()` | `14–16` | 3L |
| `starlink_active_wan_get()` | `18–35` | 18L |
| `starlink_active_wan_set()` | `37–60` | 24L |
| `starlink_wan_port()` | `62–75` | 14L |
| `starlink_wan_table()` | `77–90` | 14L |
| `starlink_setup_policy_routing()` | `92–169` | 78L |
| `starlink_public_list_json()` | `171–204` | 34L |
| `handle_starlink()` | `206–426` | 221L |

### `root/usr/lib/ark/modules/storage_wol.sh` (875 linhas, 9 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `is_safe_usb_partition()` | `12–52` | 41L |
| `ksmbd_ensure_config()` | `54–77` | 24L |
| `ksmbd_get_user_perm()` | `79–90` | 12L |
| `ksmbd_set_user_perm()` | `92–105` | 14L |
| `ksmbd_sync_shares()` | `107–166` | 60L |
| `ksmbd_sync_firewall()` | `168–192` | 25L |
| `ksmbd_status_json()` | `194–321` | 128L |
| `wol_status_json()` | `326–424` | 99L |
| `handle_storage_wol()` | `429–875` | 447L |

### `root/usr/lib/ark/modules/system.sh` (2256 linhas, 31 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `system_perf_status_json()` | `16–38` | 23L |
| `system_perf_status_raw()` | `40–134` | 95L |
| `dmz_status_json()` | `136–185` | 50L |
| `dmz_set()` | `187–261` | 75L |
| `upnp_status_json()` | `263–412` | 150L |
| `upnp_save()` | `414–502` | 89L |
| `upnp_delete_lease()` | `504–523` | 20L |
| `upnp_clear_leases()` | `525–543` | 19L |
| `nat_status_json()` | `545–618` | 74L |
| `nat_fullcone_set()` | `620–723` | 104L |
| `nat_stun_probe_json()` | `725–803` | 79L |
| `dns_turbo_status_json()` | `997–1065` | 69L |
| `dns_turbo_save()` | `1067–1208` | 142L |
| `dns_turbo_doh_toggle()` | `1210–1255` | 46L |
| `_ark_dns_now_ms()` | `1257–1266` | 10L |
| `_ark_dns_probe_single()` | `1268–1309` | 42L |
| `dns_turbo_benchmark_json()` | `1311–1403` | 93L |
| `network_capacity_status_json()` | `1405–1422` | 18L |
| `network_capacity_save()` | `1424–1488` | 65L |
| `system_perf_save()` | `1490–1670` | 181L |
| `system_processes_telemetry()` | `1674–1686` | 13L |
| `system_memory_purge()` | `1688–1695` | 8L |
| `system_storage_purge()` | `1697–1712` | 16L |
| `zram_status_json()` | `1715–1762` | 48L |
| `zram_toggle()` | `1764–1809` | 46L |
| `get_ntp_status()` | `1815–1848` | 34L |
| `ntp_sync_browser()` | `1852–1915` | 64L |
| `ntp_configure_smart()` | `1917–1954` | 38L |
| `ntp_intercept_toggle()` | `1956–1971` | 16L |
| `time_save_clock()` | `1973–1985` | 13L |
| `handle_system()` | `1987–2252` | 266L |

### `root/usr/lib/ark/modules/system_hardware_leds.sh` (2109 linhas, 12 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `cleanup_orphan_leds()` | `14–43` | 30L |
| `update_wan_led()` | `45–179` | 135L |
| `get_led_hardware_info()` | `181–485` | 305L |
| `update_led_alert()` | `487–490` | 4L |
| `apply_aw21018_leds()` | `492–542` | 51L |
| `set_led_rgb_color()` | `544–697` | 154L |
| `set_led_preset()` | `699–954` | 256L |
| `get_led_status()` | `956–969` | 14L |
| `detect_hardware_silicon_profile()` | `971–1115` | 145L |
| `system_hardware_auto_tune()` | `1117–1542` | 426L |
| `get_system_hardware_info_raw()` | `1544–2070` | 527L |
| `get_system_hardware_info()` | `2072–2108` | 37L |

### `root/usr/lib/ark/modules/vpn.sh` (1650 linhas, 38 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `json_text_escape()` | `13–15` | 3L |
| `ark_vpn_lan_cidr()` | `17–42` | 26L |
| `zerotier_device_name()` | `44–58` | 15L |
| `zerotier_firewall_prepare()` | `60–100` | 41L |
| `zerotier_current_ip()` | `102–104` | 3L |
| `zerotier_configure_access()` | `106–115` | 10L |
| `zerotier_bind_uhttpd()` | `117–119` | 3L |
| `zerotier_late_bind_uhttpd()` | `121–129` | 9L |
| `zerotier_install()` | `131–141` | 11L |
| `zerotier_enable()` | `143–177` | 35L |
| `zerotier_disable()` | `179–195` | 17L |
| `valid_zerotier_network_id()` | `197–197` | 1L |
| `zerotier_join_network()` | `199–236` | 38L |
| `zerotier_leave_network()` | `238–254` | 17L |
| `zerotier_status_json()` | `256–312` | 57L |
| `zerotier_autostart_toggle()` | `314–337` | 24L |
| `wireguard_status_json()` | `339–433` | 95L |
| `wireguard_firewall_setup()` | `435–598` | 164L |
| `wireguard_client_detect_admin_ports()` | `600–618` | 19L |
| `wireguard_client_firewall_setup()` | `620–749` | 130L |
| `wireguard_firewall_cleanup()` | `751–850` | 100L |
| `wireguard_server_setup()` | `852–888` | 37L |
| `wireguard_enable()` | `890–905` | 16L |
| `wireguard_disable()` | `907–917` | 11L |
| `wireguard_autostart_toggle()` | `919–934` | 16L |
| `wireguard_peer_add()` | `936–1082` | 147L |
| `wireguard_peer_delete()` | `1084–1113` | 30L |
| `wireguard_peer_qr()` | `1115–1160` | 46L |
| `b64_decode_str()` | `1162–1192` | 31L |
| `b64_encode_file()` | `1194–1209` | 16L |
| `wireguard_client_validate_ranges()` | `1211–1224` | 14L |
| `wireguard_client_access_set()` | `1226–1252` | 27L |
| `wireguard_client_import()` | `1254–1436` | 183L |
| `wireguard_client_conf_get_json()` | `1438–1444` | 7L |
| `wireguard_client_status_json()` | `1446–1512` | 67L |
| `wireguard_client_toggle()` | `1514–1541` | 28L |
| `wireguard_client_delete()` | `1543–1564` | 22L |
| `handle_vpn()` | `1568–1646` | 79L |

### `root/usr/lib/ark/modules/wifi.sh` (2549 linhas, 16 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `wifi_radio_by_band()` | `15–70` | 56L |
| `wifi_radio_2g()` | `72–72` | 1L |
| `wifi_radio_5g()` | `74–74` | 1L |
| `wifi_radio_6g()` | `76–76` | 1L |
| `wifi_known_radios()` | `78–90` | 13L |
| `wifi_auto_enable_mesh_optimizations()` | `92–115` | 24L |
| `wifi_cleanup_mesh_interfaces()` | `117–147` | 31L |
| `wifi_get_ap_sections()` | `149–196` | 48L |
| `wifi_enhancer_status()` | `198–281` | 84L |
| `wifi_enhancer_update_status()` | `285–297` | 13L |
| `wifi_qca_apply_roaming_tuning()` | `301–337` | 37L |
| `wifi_enhancer_cleanup_lock()` | `339–346` | 8L |
| `wifi_enhancer_run_upgrade()` | `348–475` | 128L |
| `wifi_mlo_status()` | `477–504` | 28L |
| `wifi_mlo_toggle()` | `506–553` | 48L |
| `handle_wifi()` | `555–2549` | 1995L |

### `root/usr/lib/ark/qos-ingress.sh` (52 linhas, 1 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_qos_ingress_policy()` | `7–52` | 46L |

### `root/usr/lib/ark/qos-resources.sh` (146 linhas, 9 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_qos_memory_kb()` | `6–12` | 7L |
| `ark_qos_total_budget_kb()` | `14–23` | 10L |
| `ark_qos_module_present()` | `25–33` | 9L |
| `ark_qos_mq_candidate()` | `35–48` | 14L |
| `ark_qos_shaper_units()` | `50–97` | 48L |
| `ark_qos_direction_budget_bytes()` | `99–106` | 8L |
| `ark_qos_cake_memlimit()` | `108–116` | 9L |
| `ark_qos_ctinfo_fallback()` | `118–121` | 4L |
| `ark_qos_install_ctinfo()` | `123–146` | 24L |

### `root/usr/lib/ark/serialized-job.sh` (40 linhas, 1 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_serialized_job()` | `3–40` | 38L |

### `root/usr/lib/ark/validation.sh` (171 linhas, 19 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `valid_mac()` | `8–10` | 3L |
| `valid_mac_anycase()` | `12–14` | 3L |
| `device_suffix()` | `16–18` | 3L |
| `valid_ipv4()` | `20–22` | 3L |
| `valid_ipv6()` | `24–26` | 3L |
| `valid_ip()` | `28–30` | 3L |
| `ipv4_prefix24()` | `32–34` | 3L |
| `ipv4_host()` | `36–38` | 3L |
| `valid_lan_dhcp_range()` | `40–54` | 15L |
| `lan_dhcp_dns_values()` | `56–63` | 8L |
| `validate_dns_list()` | `65–74` | 10L |
| `valid_plain()` | `80–88` | 9L |
| `valid_cidr4_or_ipv4()` | `90–103` | 14L |
| `valid_cidr6_or_ipv6()` | `105–118` | 14L |
| `valid_wifi_password()` | `120–124` | 5L |
| `valid_ssid()` | `126–130` | 5L |
| `valid_uint_range()` | `132–135` | 4L |
| `valid_sqm_rate()` | `137–139` | 3L |
| `valid_net_device()` | `141–171` | 31L |

---

## 4. Índice Cirúrgico de Métodos Frontend (`src/modules/*.js`)

### `src/modules/adblock.js` (848 linhas, 5 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.adblockCard()` | `3–173` | 171L |
| `this.openAdguardWithSSO()` | `174–198` | 25L |
| `this.openAdguardSSOModal()` | `199–269` | 71L |
| `this.openAdguardUninstallModal()` | `270–361` | 92L |
| `this.openAdblockSetupModal()` | `362–848` | 487L |

### `src/modules/devices.js` (2020 linhas, 10 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.renderDevices()` | `3–914` | 912L |
| `this.sortDevices()` | `915–930` | 16L |
| `this.setDeviceSort()` | `931–949` | 19L |
| `this.toggleDeviceSortDirection()` | `950–962` | 13L |
| `this.quickReserveSecondary()` | `963–978` | 16L |
| `this.quickReserveIot()` | `979–1014` | 36L |
| `this.updateSecondaryBanner()` | `1015–1076` | 62L |
| `this.flushStaleLeases()` | `1077–1109` | 33L |
| `this.togglePassword()` | `1110–1110` | 1L |
| `this.configureDevice()` | `1111–2020` | 910L |

### `src/modules/doctor_perf.js` (1720 linhas, 8 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.showHighRamZramConfirmModal()` | `3–54` | 52L |
| `this.showLowEndMipsZramConfirmModal()` | `55–89` | 35L |
| `this.openDnsTurboModal()` | `90–528` | 439L |
| `this.openNetworkCapacityModal()` | `529–739` | 211L |
| `this.systemPerfCard()` | `740–1472` | 733L |
| `this.showDoctorModal()` | `1473–1667` | 195L |
| `this.runDoctorAudit()` | `1668–1692` | 25L |
| `this.runDoctorFix()` | `1693–1720` | 28L |

### `src/modules/ezsetup.js` (870 linhas, 4 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.loadEzSetup()` | `3–5` | 3L |
| `this.ezField()` | `6–8` | 3L |
| `this.showEzSetup()` | `9–820` | 812L |
| `this.showArkCleanup()` | `821–870` | 50L |

### `src/modules/lifecycle.js` (1144 linhas, 25 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.fetchCapabilities()` | `4–93` | 90L |
| `this.feature()` | `94–99` | 6L |
| `this.themeColor()` | `100–104` | 5L |
| `this.applyAppearance()` | `105–119` | 15L |
| `this.triggerImmediateRefresh()` | `120–149` | 30L |
| `this.switchProfile()` | `150–192` | 43L |
| `this.applyBrand()` | `193–197` | 5L |
| `this.load()` | `198–208` | 11L |
| `this._isDevicesPanelVisible()` | `209–213` | 5L |
| `this._isWifiPanelVisible()` | `214–218` | 5L |
| `this._getIdleMs()` | `219–222` | 4L |
| `this._stopLifecycleTimers()` | `223–230` | 8L |
| `this.fetchData()` | `231–451` | 221L |
| `this.fetchDataTimed()` | `452–462` | 11L |
| `this.calculateRates()` | `463–506` | 44L |
| `this.deviceRates()` | `507–587` | 81L |
| `this.devicesExpanded()` | `588–591` | 4L |
| `this.isEconomicHardware()` | `592–605` | 14L |
| `this.adaptiveRefreshSeconds()` | `606–618` | 13L |
| `this.updateRefreshSummary()` | `619–635` | 17L |
| `this.scheduleAdaptiveRefresh()` | `636–672` | 37L |
| `this.update()` | `673–1001` | 329L |
| `this.updateClockAndDate()` | `1002–1034` | 33L |
| `this.startClockTicker()` | `1035–1042` | 8L |
| `this.updateDoctorStatus()` | `1043–1144` | 102L |

### `src/modules/netwatch.js` (2757 linhas, 29 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this._netwatchParseTargets()` | `3–17` | 15L |
| `this._netwatchSerializeTargets()` | `18–27` | 10L |
| `this._netwatchFmtSec()` | `28–37` | 10L |
| `this._netwatchVerdictMeta()` | `38–57` | 20L |
| `this._netwatchComputeAppProfiles()` | `58–158` | 101L |
| `this._netwatchAnalyzeDrops()` | `159–239` | 81L |
| `this._netwatchIsAggregated()` | `240–243` | 4L |
| `this._netwatchLossColor()` | `244–249` | 6L |
| `this._netwatchFmtClock()` | `250–257` | 8L |
| `this._netwatchAnalyzeCadence()` | `258–328` | 71L |
| `this._netwatchGetLoupeRange()` | `329–360` | 32L |
| `this._netwatchRenderTimelineSvg()` | `361–739` | 379L |
| `this._netwatchRenderChartSvg()` | `740–1408` | 669L |
| `this._netwatchSyncLiveTimer()` | `1409–1428` | 20L |
| `this._netwatchRenderDashboardState()` | `1429–1658` | 230L |
| `this.refreshNetwatchSummary()` | `1659–1690` | 32L |
| `this._netwatchToggleMonitoring()` | `1691–1722` | 32L |
| `this._netwatchProbeOnce()` | `1723–1736` | 14L |
| `this._netwatchCopyIspReport()` | `1737–1767` | 31L |
| `this._netwatchParseCsvLine()` | `1768–1796` | 29L |
| `this._netwatchFmtDateTime()` | `1797–1805` | 9L |
| `this._netwatchXmlEsc()` | `1806–1814` | 9L |
| `this._netwatchUtf8Bytes()` | `1815–1833` | 19L |
| `this._netwatchZipStore()` | `1834–1918` | 85L |
| `this._netwatchBuildXlsx()` | `1919–2296` | 378L |
| `this._netwatchExportCsv()` | `2297–2326` | 30L |
| `this.openNetwatchConfigModal()` | `2327–2486` | 160L |
| `this.openNetwatchFullModal()` | `2487–2516` | 30L |
| `this.netwatchCard()` | `2517–2757` | 241L |

### `src/modules/network.js` (2493 linhas, 16 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.updateWan()` | `3–73` | 71L |
| `this.updateLan()` | `74–81` | 8L |
| `this.updateMwanMode()` | `82–203` | 122L |
| `this.updateHistory()` | `204–231` | 28L |
| `this.setMwanMode()` | `232–254` | 23L |
| `this.toggleMwan3()` | `255–323` | 69L |
| `this.toggleIgmp()` | `324–372` | 49L |
| `this.toggleSqm()` | `373–493` | 121L |
| `this.selectSqmEngine()` | `494–561` | 68L |
| `this.toggleWaveformAplus()` | `562–595` | 34L |
| `this.toggleGamingPorts()` | `596–631` | 36L |
| `this.togglePacketSteering()` | `632–665` | 34L |
| `this.editSqmLimits()` | `666–1410` | 745L |
| `this.editWan()` | `1411–2013` | 603L |
| `this.showPppoeLogsModal()` | `2014–2177` | 164L |
| `this.showLatencyTargetModal()` | `2178–2493` | 316L |

### `src/modules/network_modals.js` (1612 linhas, 9 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.showWanOptimizationsModal()` | `3–594` | 592L |
| `this.editLan()` | `595–850` | 256L |
| `this.disableIpv6Full()` | `851–872` | 22L |
| `this.showIpv6Modal()` | `873–1158` | 286L |
| `this.showAddMwanRuleModal()` | `1159–1342` | 184L |
| `this.deleteMwanRule()` | `1343–1372` | 30L |
| `this.toggleMwanRule()` | `1373–1391` | 19L |
| `this.toggleMwanTorrentPreset()` | `1392–1417` | 26L |
| `this.showMwanTorrentModal()` | `1418–1612` | 195L |

### `src/modules/render.js` (3624 linhas, 16 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.render()` | `3–2231` | 2229L |
| `this.renderMwanRulesSection()` | `2232–2399` | 168L |
| `this.renderV2DoctorStrip()` | `2400–2430` | 31L |
| `this.renderV2QuickStatusStrip()` | `2431–2460` | 30L |
| `this.renderV2SwitchPortsCard()` | `2461–2479` | 19L |
| `this.renderV2CategoryTabs()` | `2480–2516` | 37L |
| `this.toggleV2MobileSidebar()` | `2517–2525` | 9L |
| `this.switchV2Panel()` | `2526–2618` | 93L |
| `this.renderV2CockpitStatusOverview()` | `2619–2690` | 72L |
| `this.setupV2CockpitLayout()` | `2691–3001` | 311L |
| `this.renderPluginLifecycleBar()` | `3002–3083` | 82L |
| `this.applyFeatureVisibilityAndLifecycle()` | `3084–3203` | 120L |
| `this.renderV2LuciDrawer()` | `3204–3322` | 119L |
| `this.toggleV2LuciDrawer()` | `3323–3339` | 17L |
| `this.filterV2LuciDrawer()` | `3340–3351` | 12L |
| `this.updateV2CockpitStatus()` | `3352–3624` | 273L |

### `src/modules/speedify.js` (566 linhas, 14 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.prepareSpeedifyWans()` | `3–12` | 10L |
| `this.installSpeedifyMode()` | `13–27` | 15L |
| `this.saveSpeedifyConfig()` | `28–30` | 3L |
| `this.pairSpeedify()` | `31–47` | 17L |
| `this.checkSpeedifyUser()` | `48–63` | 16L |
| `this.toggleSpeedifyAutostart()` | `64–75` | 12L |
| `this.toggleSpeedifyPower()` | `76–139` | 64L |
| `this.speedifyCommand()` | `140–148` | 9L |
| `this.toggleSpeedifyBypass()` | `149–162` | 14L |
| `this.toggleSpeedifyBypassMaster()` | `163–181` | 19L |
| `this.saveSpeedifyAdapterPriority()` | `182–184` | 3L |
| `this.saveSpeedifyAdapterRate()` | `185–187` | 3L |
| `this.uninstallSpeedify()` | `188–262` | 75L |
| `this.speedifyCard()` | `263–566` | 304L |

### `src/modules/speedtest.js` (447 linhas, 11 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.openFastCom()` | `3–18` | 16L |
| `this.promptSelectWanForSpeedtest()` | `19–87` | 69L |
| `this.showEmbedSpeedtest()` | `88–389` | 302L |
| `this.runSpeedtest()` | `390–397` | 8L |
| `this.renderSpeedtestProgress()` | `398–406` | 9L |
| `this.startSpeedtest()` | `407–410` | 4L |
| `this.startConnectedSpeedtests()` | `411–423` | 13L |
| `this.pollSpeedtest()` | `424–432` | 9L |
| `this.loadSpeedtestResult()` | `433–435` | 3L |
| `this.renderSpeedtestResult()` | `436–443` | 8L |
| `this.applySpeedtestSuggestion()` | `444–447` | 4L |

### `src/modules/starlink.js` (787 linhas, 14 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.starlinkCard()` | `3–118` | 116L |
| `this.activateStarlinkPanel()` | `119–121` | 3L |
| `this.toggleStarlinkPublic()` | `122–134` | 13L |
| `this.toggleStarlinkAlwaysShow()` | `135–171` | 37L |
| `this.saveStarlinkTelemetrySettings()` | `172–210` | 39L |
| `this.triggerStarlinkTestEmail()` | `211–232` | 22L |
| `this.pollStarlinkTestEmail()` | `233–261` | 29L |
| `this.flushStarlinkTelemetryRam()` | `262–272` | 11L |
| `this.updateStarlinkTelemetryStatusBadge()` | `273–296` | 24L |
| `this.renderStarlinkTelemetrySection()` | `297–755` | 459L |
| `this.stopStarlinkAlignment()` | `756–758` | 3L |
| `this.startStarlinkAlignment()` | `759–761` | 3L |
| `this.finishStarlinkAndNext()` | `762–764` | 3L |
| `this.readStarlinkTelemetry()` | `765–787` | 23L |

### `src/modules/storage_wol.js` (1209 linhas, 9 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.ksmbdCard()` | `8–112` | 105L |
| `this.refreshKsmbdCardSummary()` | `113–175` | 63L |
| `this.openKsmbdFormatConfirmModal()` | `176–255` | 80L |
| `this.openKsmbdWanWarningModal()` | `256–286` | 31L |
| `this.openKsmbdModal()` | `287–822` | 536L |
| `this.wolCard()` | `823–908` | 86L |
| `this.refreshWolCardSummary()` | `909–967` | 59L |
| `this.triggerWolWake()` | `968–990` | 23L |
| `this.openWolModal()` | `991–1209` | 219L |

### `src/modules/system.js` (3811 linhas, 56 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.setDashboardLanguage()` | `3–20` | 18L |
| `this.showLanguageModal()` | `21–67` | 47L |
| `this.setDashboardTitle()` | `68–70` | 3L |
| `this.setAppearance()` | `71–73` | 3L |
| `this.changeHttpsRedirect()` | `74–77` | 4L |
| `this.showCertificateHelp()` | `78–81` | 4L |
| `this.setFeatureHidden()` | `82–84` | 3L |
| `this.loadFeatureInstallLog()` | `85–87` | 3L |
| `this.renderSelfUpdateResult()` | `88–139` | 52L |
| `this.checkSelfUpdate()` | `140–180` | 41L |
| `this.pollSelfUpdate()` | `181–270` | 90L |
| `this.showUpdateConfirmModal()` | `271–460` | 190L |
| `this.startSelfUpdate()` | `461–463` | 3L |
| `this.checkBackgroundUpdate()` | `464–512` | 49L |
| `this.renderUpdateBanner()` | `513–565` | 53L |
| `this.openManualUpdateModal()` | `566–600` | 35L |
| `this.startManualPackageUpload()` | `601–628` | 28L |
| `this.selfUpdatePanel()` | `629–739` | 111L |
| `this.pollFeatureInstall()` | `740–758` | 19L |
| `this.showPackageInstallProgressModal()` | `759–905` | 147L |
| `this.loadMissingInstallLog()` | `906–908` | 3L |
| `this.pollMissingInstall()` | `909–917` | 9L |
| `this.installMissingFeatures()` | `918–953` | 36L |
| `this.installFeature()` | `954–994` | 41L |
| `this.useTheme()` | `995–1017` | 23L |
| `this.requestReboot()` | `1018–1022` | 5L |
| `this.showRebootConfirmation()` | `1023–1032` | 10L |
| `this.natCard()` | `1033–1108` | 76L |
| `this.updateNatStatus()` | `1109–1203` | 95L |
| `this.setNatFullconeMode()` | `1204–1213` | 10L |
| `this.runNatStunProbe()` | `1214–1242` | 29L |
| `this.upnpCard()` | `1243–1615` | 373L |
| `this.updateUpnpStatus()` | `1616–1773` | 158L |
| `this.saveUpnpSettings()` | `1774–1846` | 73L |
| `this.deleteUpnpLease()` | `1847–1856` | 10L |
| `this.clearUpnpLeases()` | `1857–1870` | 14L |
| `this.restartUpnpDaemon()` | `1871–1893` | 23L |
| `this.dmzCard()` | `1894–1980` | 87L |
| `this.updateDmzStatus()` | `1981–2066` | 86L |
| `this.showDmzModal()` | `2067–2341` | 275L |
| `this.showThermalModal()` | `2342–2384` | 43L |
| `this.showNetworkModeModal()` | `2385–2722` | 338L |
| `this.showNetworkModeConfirmation()` | `2723–2837` | 115L |
| `this.showHardwareModal()` | `2838–3045` | 208L |
| `this.showFeatureCenter()` | `3046–3429` | 384L |
| `this.refreshFeatureCenterRows()` | `3430–3454` | 25L |
| `this.isDevMode()` | `3455–3460` | 6L |
| `this.isShowUninstalledMenus()` | `3461–3466` | 6L |
| `this.toggleDevMode()` | `3467–3502` | 36L |
| `this.toggleShowUninstalledMenus()` | `3503–3534` | 32L |
| `this.confirmFeatureChange()` | `3535–3559` | 25L |
| `this.refreshChangedFeatureCard()` | `3560–3574` | 15L |
| `this.runFeatureMutation()` | `3575–3591` | 17L |
| `this.toggleFeatureState()` | `3592–3622` | 31L |
| `this.removeFeature()` | `3623–3651` | 29L |
| `this.showNtpModal()` | `3652–3811` | 160L |

### `src/modules/vpn.js` (1140 linhas, 11 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.enableZerotier()` | `3–13` | 11L |
| `this.disableZerotier()` | `14–35` | 22L |
| `this.joinZerotier()` | `36–58` | 23L |
| `this.leaveZerotier()` | `59–73` | 15L |
| `this.zerotierCard()` | `74–157` | 84L |
| `this.enableWireguard()` | `158–169` | 12L |
| `this.disableWireguard()` | `170–192` | 23L |
| `this.showWireGuardQrModal()` | `193–248` | 56L |
| `this.showWireGuardModal()` | `249–448` | 200L |
| `this.showWireGuardClientModal()` | `449–987` | 539L |
| `this.wireguardCard()` | `988–1140` | 153L |

### `src/modules/wifi.js` (3435 linhas, 29 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.updateWifi()` | `3–134` | 132L |
| `this.currentWifiChannels()` | `135–151` | 17L |
| `this.changeWifiPassword()` | `152–182` | 31L |
| `this.showAddWifiModal()` | `183–295` | 113L |
| `this.toggleWifiNetwork()` | `296–331` | 36L |
| `this._executeWifiToggle()` | `332–363` | 32L |
| `this.editWifiNetwork()` | `364–1043` | 680L |
| `this.showManualChannelsModal()` | `1044–1325` | 282L |
| `this.analyzeChannels()` | `1326–1363` | 38L |
| `this.toggleAutoChannels()` | `1364–1371` | 8L |
| `this.changeChannels()` | `1372–1394` | 23L |
| `this.optimizeIot()` | `1395–1424` | 30L |
| `this.optimizeDfs()` | `1425–1454` | 30L |
| `this.changeWifiWidth()` | `1455–1668` | 214L |
| `this.showTxPowerModal()` | `1669–1839` | 171L |
| `this.changeCountry()` | `1840–1951` | 112L |
| `this.toggleWps()` | `1952–1977` | 26L |
| `this.triggerWpsPbc()` | `1978–2008` | 31L |
| `this.toggleRoaming()` | `2009–2030` | 22L |
| `this.toggleUsteer()` | `2031–2075` | 45L |
| `this.toggleWifi6Accel()` | `2076–2099` | 24L |
| `this.toggleWifiMlo()` | `2100–2122` | 23L |
| `this.confirmMultiRouterAction()` | `2123–2174` | 52L |
| `this.toggleTxBalance()` | `2175–2202` | 28L |
| `this._applyTxBalance()` | `2203–2223` | 21L |
| `this.showMeshModal()` | `2224–2351` | 128L |
| `this.updateWifiEnhancerUI()` | `2352–2392` | 41L |
| `this.showWifiEnhancerModal()` | `2393–2572` | 180L |
| `this.showSatelliteWizardModal()` | `2573–3435` | 863L |

---

## 5. Mapa de Daemons, Init Scripts (`procd`) e Hotplugs (`root/etc/hotplug.d/`)

| Categoria | Caminho no Repositório | Papel Operacional |
| :--- | :--- | :--- |
| **Dispatcher** | `root/usr/sbin/equipe-dashboard-control` | Controlador unificado CLI/RPC com Fast-Path de cache e lock de mutação |
| **Wrapper CLI** | `root/usr/sbin/ark-doctor` | Atalho CLI para `equipe-dashboard-control ark-doctor` |
| **Daemon** | `root/usr/sbin/ark-autowan-daemon` | Monitoramento contínuo de portas físicas e conversão automática WAN/LAN |
| **Daemon** | `root/usr/sbin/ark-port-ledd` | Sincronização em tempo real dos LEDs físicos de portas de rede |
| **Daemon** | `root/usr/sbin/ark-rainbowd` | Motor de efeitos RGB e animações de LEDs (GPIO / I2C AW21018) |
| **Daemon** | `root/usr/sbin/ark-web-watchdog` | Sonda HTTP local observacional; não reinicia serviços |
| **Daemon** | `root/usr/sbin/equipe-traffic-history` | Coletor leve de histórico de tráfego em `/tmp/equipe-traffic-history.csv` |
| **Daemon** | `root/usr/sbin/starlink-telemetry-daemon` | Coletor gRPC de telemetria da antena Starlink |
| **Hotplug (`iface`)** | `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo` | Sondagem e ajuste automático de MTU 1508 (RFC 4638 Baby Jumbo) no PPPoE |
| **Hotplug (`iface`)** | `root/etc/hotplug.d/iface/15-ark-ipv6-hygiene` | Expurgo de prefixos IPv6 órfãos e sincronia de rotas CLAT a cada `ifup`/`ifupdate` |
| **Hotplug (`iface`)** | `root/etc/hotplug.d/iface/30-wireguard-wan` | Ressincronização de endpoint e MTU do WireGuard em transições WAN |
| **Hotplug (`iface`)** | `root/etc/hotplug.d/iface/95-ark-cache-invalidate` | Invalidação de caches `/tmp/ark-*-cache.ts` e reload seguro de DoH |
| **Hotplug (`iface`)** | `root/etc/hotplug.d/iface/98-ark-hardware-tune` | Reaplicação de sintonia de hardware em eventos `ifup` de interfaces físicas |
| **Hotplug (`iface`)** | `root/etc/hotplug.d/iface/99-ark-doctor` | Diagnóstico observacional (`ark-doctor --auto`) pós-conexão |
| **Hotplug (`iface`)** | `root/etc/hotplug.d/iface/99-ark-led-wan` | Atualização dinâmica do LED de Internet/WAN em `ifup`/`ifdown` |
| **Hotplug (`net`)** | `root/etc/hotplug.d/net/90-ark-rps-tune` | Atribuição multicore de máscaras RPS e limites GRO/GSO para interfaces recém-criadas |
| **Hotplug (`net`)** | `root/etc/hotplug.d/net/95-ark-cache-invalidate` | Invalidação de caches em eventos físicos de link de rede |
| **Hotplug (`net`)** | `root/etc/hotplug.d/net/98-ark-mlo-bridge` | Vinculação automática de interfaces MLD (Wi-Fi 7 MLO) à `br-lan` |
| **Hotplug (`net`)** | `root/etc/hotplug.d/net/99-ark-doctor` | Diagnóstico sem reparos ao recriar interfaces de rádio Wi-Fi ou bridge |
| **Hotplug (`net`)** | `root/etc/hotplug.d/net/99-ark-led-wan` | Atualização imediata de LED WAN em eventos de cabo físico (ignora interfaces virtuais/Wi-Fi) |
| **Hotplug (`firewall`)** | `root/etc/hotplug.d/firewall/99-ark-doctor` | Revalidação de conflitos Flow Offloading vs SQM após reload do firewall |

