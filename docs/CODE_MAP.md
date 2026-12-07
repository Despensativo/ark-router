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
| `adblock-blacklist-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1964` (`handle_adblock`) | `src/modules/adblock.js:631` (`openAdblockSetupModal`) |
| `adblock-sso-login` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1942` (`handle_adblock`) | `src/modules/adblock.js:191` (`openAdguardWithSSO`)<br>`src/modules/adblock.js:225` (`openAdguardSSOModal`) |
| `adblock-uninstall` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1981` (`handle_adblock`) | `src/modules/adblock.js:297` (`openAdguardUninstallModal`) |
| `adblock-whitelist-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1967` (`handle_adblock`) | `src/modules/adblock.js:688` (`openAdblockSetupModal`) |
| `appearance` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2747` (`handle_ezsetup`) | `src/modules/system.js:72` (`setAppearance`) |
| `asu-check-toggle` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2218` (`handle_system`) | `src/modules/system.js:652` (`selfUpdatePanel`) |
| `autowan-can-convert-wan` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:1960` (`handle_network`) | `src/modules/render.js:632` (`render`) |
| `autowan-policy-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1921` (`handle_network`) | `src/modules/network.js:273` (`setMwanMode`)<br>`src/modules/render.js:784` (`render`) |
| `autowan-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1768` (`handle_network`) | `src/modules/render.js:698` (`render`)<br>`src/modules/render.js:746` (`render`) |
| `autowan-wan-to-lan` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1963` (`handle_network`) | `src/modules/render.js:615` (`render`)<br>`src/modules/render.js:667` (`render`) |
| `cleanup-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3110` (`handle_ezsetup`) | `src/modules/ezsetup.js:847` (`showArkCleanup`) |
| `cleanup-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3107` (`handle_ezsetup`) | `src/modules/ezsetup.js:824` (`showArkCleanup`) |
| `country` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1737` (`handle_ezsetup`) | `src/modules/wifi.js:1940` (`changeCountry`) |
| `device-fingerprints` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:1872` (`handle_devices`) | `src/modules/lifecycle.js:290` (`fetchData`) |
| `device-reserve-quick` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2139` (`handle_devices`) | `src/modules/devices.js:991` (`quickReserveIot`) |
| `device-reserve-secondary` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2101` (`handle_devices`) | `src/modules/devices.js:966` (`quickReserveSecondary`) |
| `device-stations` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2592` (`handle_devices`) | `src/modules/lifecycle.js:291` (`fetchData`) |
| `device-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2171` (`handle_devices`) | `src/modules/devices.js:1113` (`configureDevice`) |
| `dmz-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2069` (`handle_system`) | `src/modules/system.js:1914` (`dmzCard`)<br>`src/modules/system.js:2038` (`updateDmzStatus`)<br>`src/modules/system.js:2280` (`showDmzModal`)<br>`src/modules/system.js:2310` (`showDmzModal`) |
| `dmz-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2066` (`handle_system`) | `src/modules/system.js:1983` (`updateDmzStatus`)<br>`src/modules/system.js:2073` (`showDmzModal`) |
| `dns-turbo-benchmark` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2147` (`handle_system`) | `src/modules/doctor_perf.js:277` (`openDnsTurboModal`)<br>`src/modules/doctor_perf.js:340` (`openDnsTurboModal`) |
| `dns-turbo-doh` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2142` (`handle_system`) | `src/modules/doctor_perf.js:390` (`openDnsTurboModal`) |
| `dns-turbo-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2134` (`handle_system`) | `src/modules/doctor_perf.js:93` (`openDnsTurboModal`) |
| `doctor-fix` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/doctor.sh:3402` (`handle_doctor`) | `src/modules/doctor_perf.js:1716` (`runDoctorFix`) |
| `doctor-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3394` (`handle_doctor`) | `src/modules/doctor_perf.js:1617` (`showDoctorModal`) |
| `doctor-run` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3398` (`handle_doctor`) | `src/modules/doctor_perf.js:1685` (`runDoctorAudit`) |
| `doctor-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3390` (`handle_doctor`) | `src/modules/lifecycle.js:414` (`fetchData`) |
| `ez-setup-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1816` (`handle_ezsetup`) | `src/modules/ezsetup.js:647` (`showEzSetup`) |
| `ez-setup-install-modules` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2124` (`handle_ezsetup`) | `src/modules/ezsetup.js:689` (`showEzSetup`) |
| `ez-setup-reset` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1715` (`handle_ezsetup`) | `src/modules/ezsetup.js:715` (`showEzSetup`) |
| `ez-setup-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:1712` (`handle_ezsetup`) | `src/modules/ezsetup.js:4` (`loadEzSetup`) |
| `fast-targets` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2174` (`handle_system`) | `src/modules/speedtest.js:161` (`showEmbedSpeedtest`) |
| `feature-dev-mode` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2775` (`handle_ezsetup`) | `src/modules/system.js:3471` (`toggleDevMode`) |
| `feature-install` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2812` (`handle_ezsetup`) | `src/modules/network.js:340` (`toggleMwan3`)<br>`src/modules/system.js:971` (`installFeature`) |
| `feature-install-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2993` (`handle_ezsetup`) | `src/modules/system.js:86` (`loadFeatureInstallLog`) |
| `feature-install-missing` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2997` (`handle_ezsetup`) | `src/modules/system.js:929` (`installMissingFeatures`) |
| `feature-install-missing-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3095` (`handle_ezsetup`) | `src/modules/system.js:907` (`loadMissingInstallLog`) |
| `feature-install-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2976` (`handle_ezsetup`) | `src/modules/system.js:741` (`pollFeatureInstall`) |
| `feature-menu-policy` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2790` (`handle_ezsetup`) | `src/modules/system.js:3507` (`toggleShowUninstalledMenus`) |
| `features` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2184` (`handle_ezsetup`) | `src/modules/lifecycle.js:34` (`fetchCapabilities`)<br>`src/modules/lifecycle.js:57` (`fetchCapabilities`) |
| `flush-stale-leases` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2589` (`handle_devices`) | `src/modules/devices.js:1083` (`flushStaleLeases`) |
| `https-redirect` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2201` (`handle_system`) | `src/modules/system.js:76` (`changeHttpsRedirect`) |
| `ipv6-disable-full` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3084` (`handle_network`) | `src/modules/network_modals.js:859` (`disableIpv6Full`) |
| `ipv6-mode-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3073` (`handle_network`) | `src/modules/network_modals.js:961` (`showIpv6Modal`) |
| `ipv6-relay-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3077` (`handle_network`) | `src/modules/network_modals.js:1087` (`showIpv6Modal`) |
| `ipv6-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:3070` (`handle_network`) | `src/modules/network_modals.js:879` (`showIpv6Modal`) |
| `irqbalance-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2398` (`handle_sqm`) | `src/modules/doctor_perf.js:998` (`systemPerfCard`)<br>`src/modules/doctor_perf.js:1025` (`systemPerfCard`) |
| `ksmbd-control` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:444` (`handle_storage_wol`) | `src/modules/storage_wol.js:74` (`ksmbdCard`)<br>`src/modules/storage_wol.js:415` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:429` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:443` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:458` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:489` (`openKsmbdModal`) |
| `ksmbd-disk-action` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:641` (`handle_storage_wol`) | `src/modules/storage_wol.js:266` (`openKsmbdFormatConfirmModal`)<br>`src/modules/storage_wol.js:534` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:549` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:565` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:586` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:621` (`openKsmbdModal`) |
| `ksmbd-interface-access` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:538` (`handle_storage_wol`) | `src/modules/storage_wol.js:664` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:679` (`openKsmbdModal`) |
| `ksmbd-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/storage_wol.sh:441` (`handle_storage_wol`) | `src/modules/storage_wol.js:122` (`refreshKsmbdCardSummary`)<br>`src/modules/storage_wol.js:359` (`openKsmbdModal`) |
| `ksmbd-user-action` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:574` (`handle_storage_wol`) | `src/modules/storage_wol.js:744` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:759` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:819` (`openKsmbdModal`) |
| `lan-igmp-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1314` (`handle_network`) | `src/modules/network.js:364` (`toggleIgmp`) |
| `lan-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:1311` (`handle_network`) | `src/modules/lifecycle.js:277` (`fetchData`) |
| `language` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1730` (`handle_ezsetup`) | `src/modules/system.js:13` (`setDashboardLanguage`) |
| `manual-update-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2647` (`handle_ezsetup`) | `src/modules/system.js:614` (`startManualPackageUpload`) |
| `mwan` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1443` (`handle_network`) | `src/modules/network.js:270` (`setMwanMode`) |
| `mwan-rule-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1610` (`handle_network`) | `src/modules/network_modals.js:1360` (`deleteMwanRule`) |
| `mwan-rule-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1623` (`handle_network`) | `src/modules/network_modals.js:1378` (`toggleMwanRule`) |
| `mwan-status-fast` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:628` (`handle_network`) | `src/modules/lifecycle.js:249` (`fetchData`) |
| `mwan-torrent-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1655` (`handle_network`) | `src/modules/network_modals.js:1401` (`toggleMwanTorrentPreset`)<br>`src/modules/network_modals.js:1588` (`showMwanTorrentModal`) |
| `mwan3-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1761` (`handle_network`) | `src/modules/network.js:315` (`toggleMwan3`) |
| `nat-fullcone-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2119` (`handle_system`) | `src/modules/system.js:1206` (`setNatFullconeMode`) |
| `nat-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2116` (`handle_system`) | `src/modules/system.js:1111` (`updateNatStatus`) |
| `nat-stun-probe` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2123` (`handle_system`) | `src/modules/system.js:1219` (`runNatStunProbe`) |
| `netwatch-clear` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2120` (`handle_netwatch`) | `src/modules/netwatch.js:2663` (`netwatchCard`) |
| `netwatch-config-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2107` (`handle_netwatch`) | `src/modules/netwatch.js:2585` (`netwatchCard`) |
| `netwatch-export` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2123` (`handle_netwatch`) | `src/modules/netwatch.js:2309` (`_netwatchExportCsv`) |
| `netwatch-history` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2104` (`handle_netwatch`) | `src/modules/netwatch.js:1676` (`refreshNetwatchSummary`) |
| `netwatch-probe-once` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2116` (`handle_netwatch`) | `src/modules/netwatch.js:1732` (`_netwatchProbeOnce`) |
| `netwatch-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2110` (`handle_netwatch`) | `src/modules/netwatch.js:1716` (`_netwatchToggleMonitoring`) |
| `netwatch-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/netwatch.sh:2101` (`handle_netwatch`) | `src/modules/netwatch.js:1673` (`refreshNetwatchSummary`) |
| `netwatch-stop` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2113` (`handle_netwatch`) | `src/modules/netwatch.js:1696` (`_netwatchToggleMonitoring`) |
| `network-capacity-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2151` (`handle_system`) | `src/modules/doctor_perf.js:533` (`openNetworkCapacityModal`) |
| `ntp-configure-smart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2296` (`handle_system`) | `src/modules/system.js:3788` (`showNtpModal`) |
| `ntp-intercept-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2299` (`handle_system`) | `src/modules/system.js:3714` (`showNtpModal`) |
| `ntp-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2290` (`handle_system`) | `src/modules/system.js:3662` (`showNtpModal`) |
| `ntp-sync-browser` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2293` (`handle_system`) | `src/modules/system.js:3769` (`showNtpModal`) |
| `ping-target-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3033` (`handle_network`) | `src/modules/network.js:2969` (`showLatencyTargetModal`) |
| `pppoe-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2916` (`handle_network`) | `src/modules/network.js:2582` (`showPppoeLogsModal`) |
| `pppoe-profile-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2904` (`handle_network`) | `src/modules/network.js:2018` (`editWan`) |
| `pppoe-profiles-list` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2796` (`handle_network`) | `src/modules/network.js:1732` (`editWan`) |
| `profile` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1728` (`handle_ezsetup`) | `src/modules/lifecycle.js:173` (`switchProfile`) |
| `reboot-confirm` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2576` (`handle_devices`) | `src/modules/system.js:1026` (`showRebootConfirmation`) |
| `reboot-prepare` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2567` (`handle_devices`) | `src/modules/system.js:1020` (`requestReboot`) |
| `self-update-check` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2498` (`handle_ezsetup`) | `src/modules/system.js:487` (`checkBackgroundUpdate`) |
| `self-update-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2527` (`handle_ezsetup`) | `src/modules/system.js:224` (`pollSelfUpdate`) |
| `self-update-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2524` (`handle_ezsetup`) | `src/modules/system.js:182` (`pollSelfUpdate`) |
| `speedify` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1231` (`handle_speedify`) | `src/modules/speedify.js:145` (`speedifyCommand`) |
| `speedify-adapter-priority` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1151` (`handle_speedify`) | `src/modules/speedify.js:183` (`saveSpeedifyAdapterPriority`) |
| `speedify-adapter-rate` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1157` (`handle_speedify`) | `src/modules/speedify.js:186` (`saveSpeedifyAdapterRate`) |
| `speedify-autostart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1213` (`handle_speedify`) | `src/modules/speedify.js:67` (`toggleSpeedifyAutostart`) |
| `speedify-bypass-master` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1143` (`handle_speedify`) | `src/modules/speedify.js:170` (`toggleSpeedifyBypassMaster`) |
| `speedify-bypass-service` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1134` (`handle_speedify`) | `src/modules/speedify.js:152` (`toggleSpeedifyBypass`) |
| `speedify-install-mode` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1191` (`handle_speedify`) | `src/modules/speedify.js:24` (`installSpeedifyMode`)<br>`src/modules/speedify.js:111` (`toggleSpeedifyPower`) |
| `speedify-pairing` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1225` (`handle_speedify`) | `src/modules/speedify.js:35` (`pairSpeedify`) |
| `speedify-power` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1216` (`handle_speedify`) | `src/modules/speedify.js:127` (`toggleSpeedifyPower`)<br>`src/modules/speedify.js:430` (`speedifyCard`) |
| `speedify-prepare` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1210` (`handle_speedify`) | `src/modules/speedify.js:9` (`prepareSpeedifyWans`)<br>`src/modules/speedify.js:109` (`toggleSpeedifyPower`) |
| `speedify-save-config` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1207` (`handle_speedify`) | `src/modules/speedify.js:29` (`saveSpeedifyConfig`) |
| `speedify-uninstall` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1219` (`handle_speedify`) | `src/modules/speedify.js:200` (`uninstallSpeedify`) |
| `speedify-user` | 🟢 Read-Only | `root/usr/lib/ark/modules/speedify.sh:1228` (`handle_speedify`) | `src/modules/speedify.js:49` (`checkSpeedifyUser`) |
| `speedtest-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2074` (`handle_devices`) | `src/modules/speedtest.js:445` (`applySpeedtestSuggestion`) |
| `speedtest-result` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2066` (`handle_devices`) | `src/modules/speedtest.js:434` (`loadSpeedtestResult`) |
| `speedtest-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:1882` (`handle_devices`) | `src/modules/speedtest.js:391` (`runSpeedtest`) |
| `speedtest-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2062` (`handle_devices`) | `src/modules/speedtest.js:425` (`pollSpeedtest`) |
| `sqm-engine-select` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2388` (`handle_sqm`) | `src/modules/network.js:634` (`selectSqmEngine`) |
| `sqm-gaming-ports` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2487` (`handle_sqm`) | `src/modules/network.js:735` (`toggleGamingPorts`) |
| `sqm-packet-steering` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2511` (`handle_sqm`) | `src/modules/network.js:769` (`togglePacketSteering`) |
| `sqm-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2299` (`handle_sqm`) | `src/modules/lifecycle.js:177` (`switchProfile`)<br>`src/modules/network.js:493` (`_executeGamerSqmToggle`) |
| `sqm-waveform-aplus` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2415` (`handle_sqm`) | `src/modules/network.js:699` (`toggleWaveformAplus`) |
| `starlink-active-wan-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:279` (`handle_starlink`) | `src/modules/starlink.js:63` (`starlinkCard`) |
| `starlink-always-show-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:317` (`handle_starlink`) | `src/modules/starlink.js:139` (`toggleStarlinkAlwaysShow`) |
| `starlink-public-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:282` (`handle_starlink`) | `src/modules/starlink.js:126` (`toggleStarlinkPublic`) |
| `starlink-telemetry` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:265` (`handle_starlink`) | `src/modules/starlink.js:775` (`readStarlinkTelemetry`) |
| `starlink-telemetry-flush` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:495` (`handle_starlink`) | `src/modules/starlink.js:267` (`flushStarlinkTelemetryRam`) |
| `starlink-telemetry-send-test` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:460` (`handle_starlink`) | `src/modules/starlink.js:216` (`triggerStarlinkTestEmail`) |
| `starlink-telemetry-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:289` (`handle_starlink`) | `src/modules/starlink.js:277` (`updateStarlinkTelemetryStatusBadge`) |
| `starlink-telemetry-test-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:488` (`handle_starlink`) | `src/modules/starlink.js:247` (`pollStarlinkTestEmail`) |
| `system-hardware-auto-tune` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2259` (`handle_system`) | `src/modules/doctor_perf.js:854` (`systemPerfCard`)<br>`src/modules/system.js:2969` (`showHardwareModal`) |
| `system-hardware-info` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2256` (`handle_system`) | `src/modules/lifecycle.js:288` (`fetchData`) |
| `system-hardware-sqm-audit` | 🟢 Read-Only | `root/usr/lib/ark/modules/sqm.sh:3005` (`handle_sqm`) | `src/modules/network.js:938` (`editSqmLimits`) |
| `system-memory-purge` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2161` (`handle_system`) | `src/modules/doctor_perf.js:807` (`systemPerfCard`) |
| `system-network-mode-get` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2179` (`handle_network`) | `src/modules/system.js:2386` (`showNetworkModeModal`) |
| `system-perf-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2050` (`handle_system`) | `src/modules/lifecycle.js:279` (`fetchData`) |
| `system-processes-telemetry` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2158` (`handle_system`) | `src/modules/system.js:3003` (`showHardwareModal`) |
| `system-storage-purge` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2165` (`handle_system`) | `src/modules/doctor_perf.js:829` (`systemPerfCard`)<br>`src/modules/system.js:353` (`showUpdateConfirmModal`) |
| `theme` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3114` (`handle_ezsetup`) | `src/modules/system.js:1005` (`useTheme`) |
| `title` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2712` (`handle_ezsetup`) | `src/modules/system.js:69` (`setDashboardTitle`) |
| `upnp-clear-leases` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2109` (`handle_system`) | `src/modules/system.js:1861` (`clearUpnpLeases`) |
| `upnp-delete-lease` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2105` (`handle_system`) | `src/modules/system.js:1849` (`deleteUpnpLease`) |
| `upnp-restart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2112` (`handle_system`) | `src/modules/system.js:1878` (`restartUpnpDaemon`) |
| `upnp-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2073` (`handle_system`) | `src/modules/system.js:1618` (`updateUpnpStatus`) |
| `upnp-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2076` (`handle_system`) | `src/modules/doctor_perf.js:1213` (`systemPerfCard`) |
| `wan-optimize-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2202` (`handle_network`) | `src/modules/network_modals.js:5` (`showWanOptimizationsModal`) |
| `wan-probe-mtu` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2189` (`handle_network`) | `src/modules/network_modals.js:181` (`showWanOptimizationsModal`) |
| `wan-save` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:631` (`handle_network`) | `src/modules/network.js:2406` (`editWan`) |
| `wifi` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1128` (`handle_wifi`) | `src/modules/wifi.js:171` (`changeWifiPassword`) |
| `wifi-add` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1471` (`handle_wifi`) | `src/modules/wifi.js:282` (`showAddWifiModal`) |
| `wifi-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1561` (`handle_wifi`) | `src/modules/wifi.js:967` (`editWifiNetwork`) |
| `wifi-dfs-optimize` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2069` (`handle_wifi`) | `src/modules/render.js:1720` (`render`)<br>`src/modules/wifi.js:1443` (`optimizeDfs`) |
| `wifi-enhancer-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:3557` (`handle_wifi`) | `src/modules/wifi.js:2618` (`updateWifiEnhancerUI`)<br>`src/modules/wifi.js:2669` (`showWifiEnhancerModal`)<br>`src/modules/wifi.js:2767` (`showWifiEnhancerModal`) |
| `wifi-enhancer-upgrade` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3560` (`handle_wifi`) | `src/modules/wifi.js:2765` (`showWifiEnhancerModal`) |
| `wifi-iot-optimize` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1954` (`handle_wifi`) | `src/modules/render.js:1670` (`render`)<br>`src/modules/wifi.js:1413` (`optimizeIot`) |
| `wifi-mesh-pair-open` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2611` (`handle_wifi`) | `src/modules/wifi.js:2534` (`showMeshModal`) |
| `wifi-mesh-satellite-discover` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:2725` (`handle_wifi`) | `src/modules/wifi.js:2840` (`showSatelliteWizardModal`) |
| `wifi-mesh-satellite-revert` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3230` (`handle_wifi`) | `src/modules/wifi.js:3660` (`showSatelliteWizardModal`) |
| `wifi-mesh-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2688` (`handle_wifi`) | `src/modules/wifi.js:2562` (`showMeshModal`)<br>`src/modules/wifi.js:2593` (`showMeshModal`) |
| `wifi-mlo-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3570` (`handle_wifi`) | `src/modules/wifi.js:2364` (`toggleWifiMlo`) |
| `wifi-roam-rebind-reset` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3652` (`handle_wifi`) | `src/modules/wifi.js:2318` (`resetRoamRebindQuarantine`) |
| `wifi-roam-rebind-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:3576` (`handle_wifi`) | `src/modules/wifi.js:2181` (`updateRoamRebindUI`) |
| `wifi-roam-rebind-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3604` (`handle_wifi`) | `src/modules/wifi.js:2270` (`toggleRoamRebind`) |
| `wifi-roam-rebind-trigger` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3636` (`handle_wifi`) | `src/modules/wifi.js:2295` (`triggerRoamRebind`) |
| `wifi-roaming-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2335` (`handle_wifi`) | `src/modules/wifi.js:2015` (`toggleRoaming`) |
| `wifi-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1144` (`handle_wifi`) | `src/modules/wifi.js:341` (`_executeWifiToggle`) |
| `wifi-txbalance-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2551` (`handle_wifi`) | `src/modules/wifi.js:2466` (`_applyTxBalance`) |
| `wifi-usteer-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2441` (`handle_wifi`) | `src/modules/wifi.js:2040` (`toggleUsteer`) |
| `wifi-wed-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2143` (`handle_wifi`) | `src/modules/render.js:1573` (`render`) |
| `wifi-wifi6-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3432` (`handle_wifi`) | `src/modules/wifi.js:2340` (`toggleWifi6Accel`) |
| `wifi-wps-pbc` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2273` (`handle_wifi`) | `src/modules/wifi.js:1983` (`triggerWpsPbc`) |
| `wifi-wps-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2241` (`handle_wifi`) | `src/modules/wifi.js:1959` (`toggleWps`) |
| `wireguard-autostart-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2045` (`handle_vpn`) | `src/modules/vpn.js:1080` (`wireguardCard`) |
| `wireguard-client-access-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2060` (`handle_vpn`) | `src/modules/vpn.js:552` (`showWireGuardClientModal`) |
| `wireguard-client-conf-get` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2063` (`handle_vpn`) | `src/modules/vpn.js:455` (`showWireGuardClientModal`) |
| `wireguard-client-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2072` (`handle_vpn`) | `src/modules/vpn.js:724` (`showWireGuardClientModal`) |
| `wireguard-client-import` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2057` (`handle_vpn`) | `src/modules/vpn.js:931` (`showWireGuardClientModal`) |
| `wireguard-client-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2066` (`handle_vpn`) | `src/modules/vpn.js:453` (`showWireGuardClientModal`) |
| `wireguard-client-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2069` (`handle_vpn`) | `src/modules/vpn.js:688` (`showWireGuardClientModal`) |
| `wireguard-disable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2042` (`handle_vpn`) | `src/modules/vpn.js:180` (`disableWireguard`) |
| `wireguard-enable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2039` (`handle_vpn`) | `src/modules/vpn.js:161` (`enableWireguard`) |
| `wireguard-peer-add` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2048` (`handle_vpn`) | `src/modules/vpn.js:329` (`showWireGuardModal`) |
| `wireguard-peer-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2051` (`handle_vpn`) | `src/modules/vpn.js:401` (`showWireGuardModal`) |
| `wireguard-peer-qr` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2054` (`handle_vpn`) | `src/modules/vpn.js:381` (`showWireGuardModal`) |
| `wireguard-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2033` (`handle_vpn`) | `src/modules/vpn.js:253` (`showWireGuardModal`) |
| `wol-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/storage_wol.sh:829` (`handle_storage_wol`) | `src/modules/storage_wol.js:993` (`refreshWolCardSummary`)<br>`src/modules/storage_wol.js:1081` (`openWolModal`) |
| `wol-target-save` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:861` (`handle_storage_wol`) | `src/modules/devices.js:1966` (`configureDevice`)<br>`src/modules/storage_wol.js:1163` (`openWolModal`) |
| `wol-wake` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:832` (`handle_storage_wol`) | `src/modules/storage_wol.js:1058` (`triggerWolWake`) |
| `zerotier-autostart-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2030` (`handle_vpn`) | `src/modules/vpn.js:113` (`zerotierCard`) |
| `zerotier-disable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2013` (`handle_vpn`) | `src/modules/vpn.js:24` (`disableZerotier`) |
| `zerotier-enable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2010` (`handle_vpn`) | `src/modules/vpn.js:6` (`enableZerotier`) |
| `zerotier-join` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2024` (`handle_vpn`) | `src/modules/vpn.js:48` (`joinZerotier`) |
| `zerotier-leave` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2027` (`handle_vpn`) | `src/modules/vpn.js:64` (`leaveZerotier`) |
| `zram-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2130` (`handle_system`) | `src/modules/doctor_perf.js:22` (`showHighRamZramConfirmModal`)<br>`src/modules/doctor_perf.js:60` (`showLowEndMipsZramConfirmModal`)<br>`src/modules/doctor_perf.js:1150` (`systemPerfCard`) |

---

## 3. Índice Cirúrgico de Funções Backend (`root/usr/lib/ark/**/*.sh`)

### `root/usr/lib/ark/common.sh` (3815 linhas, 145 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `bool()` | `32–37` | 6L |
| `ez_bool()` | `39–44` | 6L |
| `json_escape()` | `51–60` | 10L |
| `json_bool_value()` | `62–64` | 3L |
| `ark_has_apk()` | `67–69` | 3L |
| `ark_has_opkg()` | `71–73` | 3L |
| `_ark_uci()` | `75–77` | 3L |
| `_ark_file_mtime()` | `79–85` | 7L |
| `ark_current_pid()` | `87–107` | 21L |
| `ark_doctor_lock_dir()` | `109–113` | 5L |
| `ark_adguard_config_path()` | `115–131` | 17L |
| `ark_is_legacy_owrt()` | `133–142` | 10L |
| `ark_has_qca_wifi()` | `145–151` | 7L |
| `ark_is_predator_t7()` | `154–164` | 11L |
| `ark_qca_coldboot_busy()` | `168–190` | 23L |
| `ark_hostapd_has_wnm()` | `195–213` | 19L |
| `ark_has_qualcomm_son()` | `217–223` | 7L |
| `ark_ensure_working_distfeeds()` | `225–276` | 52L |
| `ark_has_fw4()` | `278–280` | 3L |
| `ark_has_nftables()` | `282–284` | 3L |
| `ark_firewall_engine()` | `286–292` | 7L |
| `is_fw4()` | `294–296` | 3L |
| `is_fw3()` | `298–300` | 3L |
| `is_swconfig()` | `302–304` | 3L |
| `ark_cpu_cores()` | `306–311` | 6L |
| `ark_has_native_hw_queues()` | `313–356` | 44L |
| `ark_is_hub_mode()` | `358–364` | 7L |
| `ark_is_satellite_or_ap()` | `366–382` | 17L |
| `ark_ap_uplink_dev()` | `384–410` | 27L |
| `ark_language()` | `412–432` | 21L |
| `installed()` | `435–494` | 60L |
| `hidden()` | `496–498` | 3L |
| `_ark_init_status_running()` | `500–507` | 8L |
| `running()` | `509–524` | 16L |
| `ark_is_init_enabled()` | `526–536` | 11L |
| `ark_clear_feature_user_disabled()` | `540–557` | 18L |
| `ark_feature_policy_drifted()` | `559–669` | 111L |
| `ark_get_drifted_features()` | `671–683` | 13L |
| `ark_ensure_adguardhome_circuit_breaker()` | `685–712` | 28L |
| `_ark_feature_init_scripts()` | `714–728` | 15L |
| `ark_check_post_upgrade_drift()` | `730–755` | 26L |
| `ark_post_upgrade_hygiene()` | `757–816` | 60L |
| `ark_current_version()` | `819–827` | 9L |
| `ark_update_repo()` | `829–831` | 3L |
| `normalize_version()` | `833–835` | 3L |
| `ark_acquire_lock()` | `838–854` | 17L |
| `ark_release_lock()` | `856–871` | 16L |
| `ez_backup()` | `873–915` | 43L |
| `_ark_local_port_5335_listening()` | `917–925` | 9L |
| `detect_dns_blocker()` | `927–959` | 33L |
| `ark_calculate_rps_mask()` | `961–984` | 24L |
| `ark_sqm_owns_device()` | `986–998` | 13L |
| `ark_cake_memlimit()` | `1000–1003` | 4L |
| `ark_upnp_is_legacy_iptables()` | `1007–1034` | 28L |
| `ark_upnp_is_legacy_nftables_on_fw3()` | `1036–1057` | 22L |
| `ark_migrate_upnp_variant()` | `1059–1136` | 78L |
| `ark_sanitize_upnp_config()` | `1138–1182` | 45L |
| `_ark_nat_uci()` | `1185–1191` | 7L |
| `ark_wan_ipv4_get()` | `1194–1203` | 10L |
| `ark_classify_ipv4_scope()` | `1206–1235` | 30L |
| `ark_has_einat_ebpf()` | `1237–1244` | 8L |
| `ark_einat_active()` | `1246–1252` | 7L |
| `ark_has_fw4_fullcone_support()` | `1254–1281` | 28L |
| `ark_has_fw3_fullcone_support()` | `1283–1292` | 10L |
| `ark_nat_detect_capabilities()` | `1295–1427` | 133L |
| `ark_fw4_reload_preserving_upnp()` | `1430–1445` | 16L |
| `ark_optimize_nat_endpoint_independent()` | `1451–1491` | 41L |
| `ark_sync_clat_p2p_routes()` | `1496–1541` | 46L |
| `ark_graceful_pppoe_teardown()` | `1545–1571` | 27L |
| `ark_safe_storage_reboot()` | `1577–1671` | 95L |
| `ark_harden_transmission_config()` | `1674–1729` | 56L |
| `ark_cleanup_dhcpv6_orphans()` | `1732–1749` | 18L |
| `ark_sanitize_wan6_config()` | `1752–1810` | 59L |
| `ark_rfc9096_odhcpd_ok()` | `1812–1821` | 10L |
| `ark_sync_rfc9096_odhcpd()` | `1823–1832` | 10L |
| `ark_sanitize_lan_ipv6()` | `1835–1906` | 72L |
| `ark_ipv6_expand_prefix64()` | `1909–1939` | 31L |
| `ark_has_active_device_limits()` | `1941–1955` | 15L |
| `ark_ipv6_prefix_hygiene()` | `1958–2108` | 151L |
| `ark_auto_enable_factory_wifi()` | `2112–2146` | 35L |
| `ark_dev_supports_mtu()` | `2149–2180` | 32L |
| `_ark_set_single_device_mtu()` | `2184–2262` | 79L |
| `ark_ensure_phys_device_mtu()` | `2264–2297` | 34L |
| `ark_ensure_wan_mtu_fix()` | `2300–2320` | 21L |
| `ark_probe_path_mtu()` | `2324–2394` | 71L |
| `ark_get_min_wan_mtu()` | `2397–2466` | 70L |
| `ark_optimal_wg_mtu()` | `2472–2496` | 25L |
| `ark_sync_lan_ipv6_ra_mtu()` | `2500–2537` | 38L |
| `ark_ensure_phys_device_mac()` | `2542–2647` | 106L |
| `ez_get()` | `2655–2655` | 1L |
| `ez_set()` | `2657–2657` | 1L |
| `cleanup_backup()` | `2659–2672` | 14L |
| `ark_kill_package_fetchers()` | `2674–2679` | 6L |
| `ark_run_limited()` | `2681–2700` | 20L |
| `guest_l3_device()` | `2702–2707` | 6L |
| `active_wan_networks()` | `2709–2715` | 7L |
| `ark_wan_base_phys_dev()` | `2718–2741` | 24L |
| `ark_has_ppe_offload()` | `2744–2760` | 17L |
| `sqm_device_for_network()` | `2762–2776` | 15L |
| `find_dhcp_host()` | `2778–2787` | 10L |
| `sanitize_dhcp_hostnames()` | `2789–2802` | 14L |
| `apply_lan_dhcp_dns()` | `2804–2816` | 13L |
| `same_managed_subnet()` | `2818–2846` | 29L |
| `sync_adguard_ipv6()` | `2848–2898` | 51L |
| `firewall_wan_zone_section()` | `2900–2904` | 5L |
| `firewall_zone_has_network()` | `2906–2909` | 4L |
| `lan_bridge_section()` | `2911–2913` | 3L |
| `lan_bridge_port_count()` | `2915–2919` | 5L |
| `find_switch_vlan()` | `2921–2933` | 13L |
| `swconfig_remove_port_from_vlan()` | `2935–2948` | 14L |
| `swconfig_add_port_to_vlan()` | `2950–2971` | 22L |
| `ark_board_switch_role_ports()` | `2974–2990` | 17L |
| `ark_board_switch_wan_port()` | `2992–3009` | 18L |
| `ark_board_switch_cpu_tag()` | `3011–3019` | 9L |
| `ark_board_uses_legacy_ifname()` | `3021–3031` | 11L |
| `swconfig_port_num()` | `3033–3048` | 16L |
| `bridge_has_port()` | `3050–3053` | 4L |
| `add_lan_port()` | `3055–3069` | 15L |
| `remove_lan_port()` | `3071–3081` | 11L |
| `configure_uhttpd_listeners()` | `3083–3092` | 10L |
| `zerotier_ram_compress()` | `3094–3145` | 52L |
| `get_primary_wan_dev()` | `3147–3173` | 27L |
| `get_active_online_wan_dev()` | `3175–3215` | 41L |
| `get_internet_led_sysfs()` | `3217–3248` | 32L |
| `get_internet_alert_led_sysfs()` | `3250–3262` | 13L |
| `ark_has_qsdk_ecm()` | `3267–3277` | 11L |
| `ark_qsdk_ecm_owns_offload()` | `3281–3283` | 3L |
| `ark_has_doh_proxy()` | `3286–3293` | 8L |
| `ark_sync_doh_proxy()` | `3299–3450` | 152L |
| `ark_is_readonly_action()` | `3456–3498` | 43L |
| `ark_try_lock_dir()` | `3501–3542` | 42L |
| `ark_mutation_lock_is_held()` | `3544–3565` | 22L |
| `ark_acquire_mutation_lock()` | `3567–3590` | 24L |
| `ark_release_mutation_lock()` | `3592–3608` | 17L |
| `ark_invalidate_caches()` | `3610–3621` | 12L |
| `ark_restore_mutation_trap()` | `3623–3630` | 8L |
| `ark_tls_ca_available()` | `3640–3654` | 15L |
| `ark_tls_verify_ready()` | `3657–3666` | 10L |
| `ark_wget_tls()` | `3669–3675` | 7L |
| `ark_curl_tls()` | `3677–3683` | 7L |
| `ark_uclient_tls()` | `3685–3691` | 7L |
| `ark_fw_runtime_dir()` | `3694–3706` | 13L |
| `ark_http_download_strict()` | `3709–3766` | 58L |
| `ark_http_get_strict()` | `3769–3805` | 37L |
| `ark_jool_instance_running()` | `3808–3813` | 6L |

### `root/usr/lib/ark/dhcp_fingerprint.sh` (65 linhas, 1 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_dhcp_fp_run()` | `8–63` | 56L |

### `root/usr/lib/ark/fw3-resync.sh` (37 linhas, 2 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_fw3_safe_file()` | `10–19` | 10L |
| `_ark_fw3_resync_run()` | `21–35` | 15L |

### `root/usr/lib/ark/fw4-upnp-resync.sh` (101 linhas, 3 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_fw4_upnp_resync_hook()` | `6–40` | 35L |
| `ark_fw4_gaming_ports_resync_hook()` | `42–69` | 28L |
| `ark_fw4_doctor_auto_hook()` | `71–97` | 27L |

### `root/usr/lib/ark/hw-tune.sh` (2347 linhas, 40 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_hw_cpu_bitmask()` | `10–24` | 15L |
| `ark_hw_cpus_to_bitmask()` | `27–55` | 29L |
| `_ark_hw_uci()` | `61–67` | 7L |
| `ark_hw_resolve_phys_dev()` | `70–102` | 33L |
| `ark_hw_list_wan_phys_devs()` | `105–131` | 27L |
| `ark_hw_netdev_rx_queues()` | `134–142` | 9L |
| `ark_hw_netdev_tx_queues()` | `145–153` | 9L |
| `ark_hw_is_pppoe_wan_dev()` | `156–175` | 20L |
| `ark_hw_ccd0_worker_cpus()` | `178–240` | 63L |
| `ark_hw_detect_wifi_active()` | `243–274` | 32L |
| `ark_hw_has_ingress_sqm()` | `281–291` | 11L |
| `ark_hw_latency_profile()` | `294–323` | 30L |
| `ark_hw_apply_budget_usecs()` | `327–345` | 19L |
| `ark_hw_apply_gaming_napi_budget()` | `349–371` | 23L |
| `ark_hw_apply_gso_gro_caps()` | `376–405` | 30L |
| `ark_hw_apply_iface_latency()` | `408–453` | 46L |
| `ark_hw_compute_rps_target()` | `460–665` | 206L |
| `_ark_hw_has_pppoe_or_sqm()` | `668–685` | 18L |
| `_ark_hw_is_ap_mode()` | `688–703` | 16L |
| `ark_hw_bridger_ensure_uplink()` | `706–723` | 18L |
| `ark_hw_tune_irq_affinity()` | `726–900` | 175L |
| `ark_hw_max_thermal_mc()` | `907–931` | 25L |
| `ark_hw_tune_usb_nic()` | `934–960` | 27L |
| `ark_hw_disable_power_saving()` | `964–1099` | 136L |
| `ark_hw_tune_cpufreq()` | `1102–1171` | 70L |
| `ark_hw_collect_offload_telemetry()` | `1184–1283` | 100L |
| `ark_is_packet_steering_enabled()` | `1286–1298` | 13L |
| `ark_hw_apply_xps_all()` | `1301–1372` | 72L |
| `ark_hw_apply_rps_all()` | `1375–1410` | 36L |
| `ark_hw_sync_pppoe_parent_rxhash()` | `1414–1493` | 80L |
| `ark_sync_packet_steering()` | `1496–1564` | 69L |
| `_ark_write_hybrid_ft_nft()` | `1566–1600` | 35L |
| `ark_sqm_hybrid_cutoff_kbps()` | `1605–1657` | 53L |
| `_ark_ensure_fw3_resync_include()` | `1660–1672` | 13L |
| `_ark_sync_hybrid_flow_offload_fw3()` | `1676–1775` | 100L |
| `_ark_sync_priority_devices_fw3()` | `1778–1841` | 64L |
| `ark_sync_hybrid_flow_offload()` | `1844–2060` | 217L |
| `ark_sync_priority_devices_nft()` | `2064–2118` | 55L |
| `_ark_hw_htmode_to_width()` | `2150–2159` | 10L |
| `ark_hw_apply_wifi_aql()` | `2161–2347` | 187L |

### `root/usr/lib/ark/led.sh` (806 linhas, 13 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_get_led_sys()` | `25–31` | 7L |
| `_get_net_sys()` | `33–39` | 7L |
| `ark_led_normalize_hex()` | `42–89` | 48L |
| `ark_led_detect_topology()` | `92–142` | 51L |
| `ark_led_calibrate_curves()` | `145–183` | 39L |
| `ark_led_set_speed()` | `186–207` | 22L |
| `_ark_led_find_rainbow_pids()` | `211–233` | 23L |
| `ark_led_start_rainbow()` | `236–255` | 20L |
| `ark_led_stop_rainbow()` | `257–269` | 13L |
| `ark_led_set_effect()` | `272–464` | 193L |
| `ark_led_apply_preset()` | `467–614` | 148L |
| `ark_led_sync_runtime()` | `617–661` | 45L |
| `ark_led_update_wan_status()` | `664–806` | 143L |

### `root/usr/lib/ark/logging.sh` (41 linhas, 5 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_mask_sensitive()` | `8–13` | 6L |
| `ark_log()` | `15–19` | 5L |
| `ark_warn()` | `21–26` | 6L |
| `ark_err()` | `28–33` | 6L |
| `ark_audit()` | `35–41` | 7L |

### `root/usr/lib/ark/modules/adblock.sh` (1997 linhas, 22 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_adblock_pass_file()` | `13–15` | 3L |
| `_adblock_write_pass()` | `17–26` | 10L |
| `_adblock_read_pass()` | `28–40` | 13L |
| `_adblock_basic_auth_b64()` | `42–53` | 12L |
| `adblock_status_json()` | `55–276` | 222L |
| `_adblock_dnsmasq_supports_null_hash()` | `278–306` | 29L |
| `adblock_apply_rules()` | `308–526` | 219L |
| `adblock_apply_blacklist()` | `528–530` | 3L |
| `adblock_sync_blacklist()` | `532–698` | 167L |
| `adblock_sync_whitelist()` | `700–890` | 191L |
| `sync_dns_intercept()` | `892–960` | 69L |
| `_adblock_http_bind_ip()` | `962–971` | 10L |
| `_adblock_yaml_path()` | `973–989` | 17L |
| `adblock_configure()` | `991–1267` | 277L |
| `adblock_mark_enabled()` | `1269–1275` | 7L |
| `adblock_enable()` | `1277–1610` | 334L |
| `adblock_restore_dns()` | `1612–1727` | 116L |
| `adblock_disable()` | `1729–1797` | 69L |
| `adblock_uninstall()` | `1799–1854` | 56L |
| `adblock_toggle()` | `1856–1867` | 12L |
| `adblock_sso_login()` | `1869–1936` | 68L |
| `handle_adblock()` | `1938–1993` | 56L |

### `root/usr/lib/ark/modules/devices.sh` (2596 linhas, 22 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `flush_stale_leases()` | `18–128` | 111L |
| `device_get_stations()` | `130–158` | 29L |
| `device_get_stations_raw()` | `160–625` | 466L |
| `speedtest_history_file()` | `627–631` | 5L |
| `speedtest_history_append()` | `633–647` | 15L |
| `speedtest_history_json()` | `649–680` | 32L |
| `speedtest_schedule_weak_cleanup()` | `682–695` | 14L |
| `_st_uptime_s()` | `697–705` | 9L |
| `speedtest_download_fallback_mbps()` | `707–812` | 106L |
| `speedtest_upload_fallback_mbps()` | `814–858` | 45L |
| `device_limits_json()` | `860–880` | 21L |
| `_ark_apply_device_limits_fw3()` | `882–915` | 34L |
| `apply_device_bandwidth_limits()` | `1118–1309` | 192L |
| `device_apply_parental()` | `1311–1623` | 313L |
| `can_install_speedtest_flash()` | `1625–1640` | 16L |
| `speedtest_storage_json()` | `1642–1657` | 16L |
| `prepare_speedtest()` | `1659–1710` | 52L |
| `satellite_sync_master_leases_if_needed()` | `1712–1760` | 49L |
| `get_device_fingerprints_raw()` | `1762–1809` | 48L |
| `get_device_fingerprints()` | `1811–1834` | 24L |
| `setup_dhcp_fingerprint_hook()` | `1836–1868` | 33L |
| `handle_devices()` | `1870–2596` | 727L |

### `root/usr/lib/ark/modules/doctor.sh` (3532 linhas, 11 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_doc_uci()` | `26–32` | 7L |
| `_doc_has_token()` | `34–41` | 8L |
| `_doc_disable_offload_with_snapshot()` | `43–78` | 36L |
| `_doc_rfc9096_ok()` | `80–89` | 10L |
| `_doc_rfc9096_sync()` | `91–102` | 12L |
| `_ark_dns_probe_local_port()` | `104–117` | 14L |
| `ark_doctor_audit()` | `119–3340` | 3222L |
| `doctor_get_status()` | `3342–3356` | 15L |
| `doctor_get_log()` | `3358–3371` | 14L |
| `doctor_release_lock()` | `3373–3384` | 12L |
| `handle_doctor()` | `3386–3527` | 142L |

### `root/usr/lib/ark/modules/ezsetup.sh` (3243 linhas, 50 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `feature_package()` | `24–50` | 27L |
| `bulk_feature_keys()` | `52–54` | 3L |
| `feature_missing_installable()` | `56–81` | 26L |
| `cleanup_packages()` | `83–99` | 17L |
| `cleanup_label()` | `101–111` | 11L |
| `cleanup_desc()` | `113–123` | 11L |
| `cleanup_recommended()` | `125–131` | 7L |
| `cleanup_removable()` | `133–143` | 11L |
| `cleanup_installed_count()` | `145–161` | 17L |
| `cleanup_status_json()` | `163–182` | 20L |
| `cleanup_speedify_residue()` | `184–197` | 14L |
| `cleanup_apply_keys()` | `199–249` | 51L |
| `feature_active()` | `251–289` | 39L |
| `ark_feature_toggle_internal()` | `291–452` | 162L |
| `ark_feature_remove_internal()` | `454–523` | 70L |
| `ark_enforce_saved_feature_policies()` | `525–536` | 12L |
| `version_gt()` | `538–548` | 11L |
| `ark_package_manager()` | `550–555` | 6L |
| `ark_cpu_arch()` | `557–561` | 5L |
| `ark_can_run_aarch64()` | `563–568` | 6L |
| `ark_mem_total_kb()` | `570–574` | 5L |
| `ark_overlay_avail_kb()` | `576–580` | 5L |
| `ark_tmp_avail_kb()` | `582–586` | 5L |
| `ark_best_profile()` | `588–600` | 13L |
| `ark_actual_profile()` | `602–608` | 7L |
| `ark_installed_profile()` | `610–618` | 9L |
| `ark_update_asset_name()` | `620–630` | 11L |
| `ark_remove_opposite_profile()` | `632–663` | 32L |
| `ark_tar_archive_is_safe()` | `665–679` | 15L |
| `ark_install_package_file()` | `681–858` | 178L |
| `ark_http_get()` | `860–865` | 6L |
| `ark_http_download()` | `867–873` | 7L |
| `ark_latest_release()` | `875–891` | 17L |
| `ark_latest_changelog()` | `893–905` | 13L |
| `ark_github_fetch_release_meta()` | `907–919` | 13L |
| `ark_github_release_asset_api_url()` | `921–956` | 36L |
| `ark_github_download_release_asset()` | `960–1001` | 42L |
| `ark_update_json()` | `1003–1051` | 49L |
| `ark_operation_profile()` | `1053–1053` | 1L |
| `apply_operation_profile()` | `1055–1151` | 97L |
| `ez_progress()` | `1153–1153` | 1L |
| `ez_json()` | `1155–1252` | 98L |
| `ez_resolve_qca_ap_section()` | `1254–1269` | 16L |
| `ez_apply_wifi_iface()` | `1271–1316` | 46L |
| `ez_is_legacy_network_schema()` | `1318–1334` | 17L |
| `ez_apply_guest_network()` | `1336–1412` | 77L |
| `ez_apply_guest_limit()` | `1414–1429` | 16L |
| `ez_resolve_wan_netdev()` | `1431–1458` | 28L |
| `feature_json()` | `1460–1708` | 249L |
| `handle_ezsetup()` | `1710–3243` | 1534L |

### `root/usr/lib/ark/modules/netwatch.sh` (2135 linhas, 39 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_netwatch_now()` | `10–16` | 7L |
| `_netwatch_sys_uptime_sec()` | `18–29` | 12L |
| `_netwatch_fmt_ts()` | `31–39` | 9L |
| `_netwatch_tz_offset()` | `41–56` | 16L |
| `_netwatch_ram_dir()` | `58–60` | 3L |
| `_netwatch_invalidate_env_cache()` | `62–66` | 5L |
| `_netwatch_uci_get()` | `68–78` | 11L |
| `_netwatch_uci_set()` | `80–84` | 5L |
| `netwatch_ensure_config()` | `86–129` | 44L |
| `_netwatch_is_safe_usb_partition()` | `131–156` | 26L |
| `_netwatch_find_usb_dir()` | `158–188` | 31L |
| `netwatch_detect_storage_tier()` | `190–252` | 63L |
| `_netwatch_valid_host()` | `254–266` | 13L |
| `_netwatch_sanitize_label()` | `268–273` | 6L |
| `_netwatch_validate_targets()` | `275–305` | 31L |
| `_netwatch_resolve_wan()` | `307–370` | 64L |
| `_netwatch_probe_icmp()` | `372–395` | 24L |
| `_netwatch_now_ms()` | `397–423` | 27L |
| `_netwatch_probe_udp()` | `425–585` | 161L |
| `_netwatch_read_wan_counters()` | `587–629` | 43L |
| `_netwatch_sqm_limits_kbps()` | `631–651` | 21L |
| `_netwatch_target_key()` | `653–655` | 3L |
| `_netwatch_update_p95()` | `657–669` | 13L |
| `_netwatch_run_ondrop_trace()` | `671–694` | 24L |
| `_netwatch_append_minute()` | `696–766` | 71L |
| `_netwatch_write_status_json()` | `768–961` | 194L |
| `netwatch_collect_tick()` | `966–1552` | 587L |
| `netwatch_flush_persist()` | `1554–1578` | 25L |
| `netwatch_restore_persist()` | `1580–1592` | 13L |
| `_netwatch_daemon_running()` | `1594–1604` | 11L |
| `_netwatch_sync_daemon_ram()` | `1606–1624` | 19L |
| `netwatch_status_json()` | `1626–1650` | 25L |
| `netwatch_history_json()` | `1652–1812` | 161L |
| `netwatch_config_set()` | `1814–1896` | 83L |
| `netwatch_start()` | `1898–1939` | 42L |
| `netwatch_stop()` | `1941–1962` | 22L |
| `netwatch_clear()` | `1964–1982` | 19L |
| `netwatch_export_csv()` | `1984–2095` | 112L |
| `handle_netwatch()` | `2097–2135` | 39L |

### `root/usr/lib/ark/modules/network.sh` (3091 linhas, 12 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_check_lan_lockout()` | `20–58` | 39L |
| `_ark_pppoe_profiles_json()` | `60–82` | 23L |
| `apply_wan_proto()` | `84–274` | 191L |
| `apply_wan_modem_access()` | `276–336` | 61L |
| `ark_cleanup_wan_vlan_device()` | `340–398` | 59L |
| `bind_uhttpd_to_lan_ip()` | `400–403` | 4L |
| `_ark_write_mwan_pbr_rule()` | `405–425` | 21L |
| `mwan3_toggle()` | `427–480` | 54L |
| `mwan_status_fast()` | `482–554` | 73L |
| `_ark_lan_status_raw()` | `556–607` | 52L |
| `lan_status_fast()` | `609–623` | 15L |
| `handle_network()` | `625–3091` | 2467L |

### `root/usr/lib/ark/modules/network_ipv6_mwan.sh` (2569 linhas, 34 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `autowan_can_convert()` | `16–50` | 35L |
| `get_physical_wan_dev()` | `52–91` | 40L |
| `autowan_can_convert_wan_json()` | `93–160` | 68L |
| `system_network_mode_get()` | `162–216` | 55L |
| `system_network_mode_set()` | `218–526` | 309L |
| `_ark_find_fw_rule_by_name()` | `528–545` | 18L |
| `_ark_ipv6_sync_rfc9096()` | `547–558` | 12L |
| `restore_ipv6_firewall_rules()` | `560–646` | 87L |
| `ark_ensure_ipv6_dhcpv6_client()` | `648–669` | 22L |
| `enable_ipv6_dual_stack()` | `671–766` | 96L |
| `ark_reconcile_dhcp_v6only_devices()` | `768–799` | 32L |
| `ark_has_per_device_ipv6_only()` | `801–819` | 19L |
| `ark_sync_ipv6_doh_fastfail()` | `821–846` | 26L |
| `ark_sync_nat64_jool()` | `848–899` | 52L |
| `ark_sync_lan_ipv6_dns()` | `901–1024` | 124L |
| `ark_release_per_device_ipv6_only_dhcp()` | `1026–1059` | 34L |
| `clean_ipv6_selective_firewall()` | `1061–1097` | 37L |
| `sync_ipv6_selective_firewall()` | `1099–1338` | 240L |
| `ark_has_multi_wan()` | `1340–1354` | 15L |
| `sync_nptv6_firewall()` | `1356–1366` | 11L |
| `clean_nptv6_firewall()` | `1368–1374` | 7L |
| `save_pre_clat_state()` | `1376–1396` | 21L |
| `ark_register_cloudflare_warp_v6()` | `1398–1454` | 57L |
| `sync_ipv6_clat_tunnel()` | `1456–1590` | 135L |
| `clean_ipv6_clat_tunnel()` | `1592–1668` | 77L |
| `set_ipv6_mode()` | `1670–1811` | 142L |
| `set_ipv6_relay()` | `1813–1854` | 42L |
| `toggle_ipv6_device()` | `1856–1878` | 23L |
| `get_ipv6_status()` | `1880–1957` | 78L |
| `disable_ipv6_full()` | `1961–2046` | 86L |
| `mwan3_reorder_rules()` | `2048–2104` | 57L |
| `get_configured_ping_track_ips()` | `2106–2144` | 39L |
| `ensure_mwan3_ark_config()` | `2146–2526` | 381L |
| `mwan3_sync_lifecycle()` | `2528–2568` | 41L |

### `root/usr/lib/ark/modules/port_topology.sh` (732 linhas, 23 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_pt_board_file()` | `12–19` | 8L |
| `_ark_pt_sys_net_dir()` | `21–27` | 7L |
| `_ark_pt_strip_vlan()` | `29–35` | 7L |
| `_ark_pt_resolve_base_phys()` | `37–60` | 24L |
| `ark_port_format_max_speed_label()` | `62–86` | 25L |
| `ark_port_sanitize_speed_mbps()` | `88–98` | 11L |
| `ark_port_parse_max_speed_mbps()` | `100–135` | 36L |
| `_ark_pt_bridge_ports()` | `137–144` | 8L |
| `_ark_pt_list_contains()` | `146–152` | 7L |
| `ark_port_is_dsa_conduit()` | `154–194` | 41L |
| `ark_port_is_8021q_subdev()` | `196–233` | 38L |
| `ark_port_is_physical_candidate()` | `235–273` | 39L |
| `ark_port_detect_bus()` | `275–314` | 40L |
| `ark_port_native_wan_dev()` | `316–356` | 41L |
| `ark_port_native_wan_name()` | `358–366` | 9L |
| `ark_port_owner_wan()` | `368–410` | 43L |
| `ark_port_capture_baseline()` | `412–428` | 17L |
| `_ark_pt_nat_key()` | `430–441` | 12L |
| `ark_port_discover_all()` | `443–520` | 78L |
| `ark_port_order_list()` | `522–549` | 28L |
| `ark_port_label_for_dev()` | `551–584` | 34L |
| `_ark_pt_read_port_telemetry()` | `586–667` | 82L |
| `ark_port_emit_hardware_json()` | `669–732` | 64L |

### `root/usr/lib/ark/modules/speedify.sh` (1247 linhas, 55 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `speedify_detected_install_mode()` | `13–28` | 16L |
| `speedify_ipk_name()` | `30–46` | 17L |
| `speedify_extract_package()` | `48–70` | 23L |
| `install_speedify_official()` | `72–110` | 39L |
| `speedify_save_config()` | `112–130` | 19L |
| `speedify_loader_path()` | `132–149` | 18L |
| `speedify_library_path()` | `151–158` | 8L |
| `speedify_write_cli_wrapper()` | `160–176` | 17L |
| `speedify_package_url()` | `178–195` | 18L |
| `speedify_fetch_package()` | `197–213` | 17L |
| `speedify_ensure_tun()` | `215–233` | 19L |
| `speedify_tunnel_device()` | `235–239` | 5L |
| `speedify_firewall_zone_section()` | `241–245` | 5L |
| `speedify_firewall_forwarding_exists()` | `247–255` | 9L |
| `speedify_clean_zone_devices()` | `257–264` | 8L |
| `speedify_start_extracted()` | `266–306` | 41L |
| `speedify_install_external()` | `308–334` | 27L |
| `speedify_start_external_saved()` | `336–343` | 8L |
| `speedify_install_ram()` | `345–370` | 26L |
| `speedify_install_auto_safe()` | `372–393` | 22L |
| `speedify_clean_runtime_network()` | `395–444` | 50L |
| `speedify_restore_wans_state()` | `446–484` | 39L |
| `speedify_prepare_runtime_network()` | `486–543` | 58L |
| `speedify_auto_prepare_wan2()` | `545–563` | 19L |
| `speedify_prepare_wans()` | `565–621` | 57L |
| `speedify_status_json()` | `623–657` | 35L |
| `speedify_cli_action()` | `659–672` | 14L |
| `speedify_wait_tunnel()` | `674–682` | 9L |
| `speedify_route_ok()` | `684–690` | 7L |
| `speedify_wait_route()` | `692–700` | 9L |
| `mwan3_service_running()` | `702–704` | 3L |
| `speedify_pause_mwan3()` | `706–715` | 10L |
| `speedify_restore_mwan3()` | `717–728` | 12L |
| `speedify_configure_downstream_subnets()` | `730–744` | 15L |
| `speedify_safe_connect()` | `746–768` | 23L |
| `speedify_watchdog()` | `770–787` | 18L |
| `speedify_safe_disconnect()` | `789–809` | 21L |
| `speedify_stop_runtime()` | `811–843` | 33L |
| `speedify_start_ui_helper()` | `845–849` | 5L |
| `speedify_adapter_valid()` | `851–851` | 1L |
| `speedify_mask_email()` | `853–864` | 12L |
| `speedify_pairing_json()` | `866–875` | 10L |
| `speedify_user_json()` | `877–896` | 20L |
| `speedify_autostart_set()` | `898–911` | 14L |
| `speedify_recover_runtime()` | `913–941` | 29L |
| `speedify_power_set()` | `943–986` | 44L |
| `speedify_autostart_run()` | `988–994` | 7L |
| `speedify_cli_path()` | `996–1003` | 8L |
| `speedify_runtime_running()` | `1005–1005` | 1L |
| `speedify_supported()` | `1007–1018` | 12L |
| `speedify_external_target()` | `1020–1030` | 11L |
| `speedify_storage_json()` | `1032–1053` | 22L |
| `speedify_state_value()` | `1055–1063` | 9L |
| `speedify_uninstall()` | `1065–1126` | 62L |
| `handle_speedify()` | `1130–1243` | 114L |

### `root/usr/lib/ark/modules/sqm.sh` (3027 linhas, 54 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_has_cake_mq()` | `15–18` | 4L |
| `ark_has_auto_dscp()` | `20–28` | 9L |
| `ark_has_ctinfo()` | `30–34` | 5L |
| `ark_has_l4s_dscp()` | `36–44` | 9L |
| `_ark_sqm_uci()` | `46–52` | 7L |
| `_ark_opt_has()` | `54–56` | 3L |
| `ark_apply_ingress_voice_tin_filters()` | `58–89` | 32L |
| `ark_restore_sqm_gaming_dns()` | `91–141` | 51L |
| `ark_sync_sqm_gaming_dns()` | `143–219` | 77L |
| `ark_sqm_apply_link_caps()` | `221–246` | 26L |
| `ark_promote_cake_mq()` | `248–450` | 203L |
| `ark_is_gaming_ports_enabled()` | `452–464` | 13L |
| `_ark_sqm_is_high_band()` | `466–479` | 14L |
| `_ark_sqm_apply_wifi_aql()` | `481–487` | 7L |
| `_ark_sqm_lan_iif_nft_expr()` | `489–538` | 50L |
| `ark_sync_gaming_ports_and_bql()` | `540–739` | 200L |
| `ark_get_sqm_engine()` | `829–841` | 13L |
| `ark_apply_sqm_engine_to_section()` | `843–856` | 14L |
| `get_system_hardware_sqm_audit()` | `858–957` | 100L |
| `sqm_apply_upload_only()` | `959–991` | 33L |
| `ensure_qos_equipe()` | `993–1003` | 11L |
| `ark_sqm_ack_filter_opt()` | `1005–1015` | 11L |
| `ark_sqm_ingress_rtt_opt()` | `1017–1036` | 20L |
| `ark_sqm_ingress_mode_opt()` | `1038–1057` | 20L |
| `ark_sqm_ifb_cake_mq_min_kbps()` | `1059–1069` | 11L |
| `ark_get_cake_ingress_mode()` | `1071–1084` | 14L |
| `ark_sqm_ingress_diffserv_cutoff_kbps()` | `1086–1149` | 64L |
| `ark_cake_use_besteffort_ingress()` | `1151–1162` | 12L |
| `ark_qdisc_opt_swap()` | `1164–1190` | 27L |
| `ensure_sqm_section()` | `1192–1414` | 223L |
| `sqm_section_for_network()` | `1416–1418` | 3L |
| `ark_network_for_sqm_section()` | `1420–1422` | 3L |
| `ark_valid_margin_mode()` | `1424–1429` | 6L |
| `ark_sqm_calc_rate_with_margin()` | `1431–1457` | 27L |
| `ark_wan_sqm_sync_from_plan()` | `1459–1523` | 65L |
| `ark_wan_plan_sync_from_sqm()` | `1525–1547` | 23L |
| `apply_guest_tc_limit()` | `1549–1582` | 34L |
| `ark_sqm_save_offload_state()` | `1584–1636` | 53L |
| `sync_sqm_flow_offload()` | `1638–1721` | 84L |
| `ark_sqm_purge_dev_runtime()` | `1723–1740` | 18L |
| `ark_sync_lan_selective_offload()` | `1742–1809` | 68L |
| `ark_sqm_autorate_toggle()` | `1811–1829` | 19L |
| `ark_sqm_autorate_step()` | `1831–2053` | 223L |
| `ark_sqm_autorate_status()` | `2055–2070` | 16L |
| `ark_sqm_verify_device()` | `2072–2095` | 24L |
| `ark_sqm_verify_queues()` | `2097–2124` | 28L |
| `ark_sqm_sync_memory_limits()` | `2126–2154` | 29L |
| `get_sqm_resource_plan()` | `2156–2168` | 13L |
| `ark_sqm_restart_checked()` | `2170–2175` | 6L |
| `ark_sqm_select_engine()` | `2177–2224` | 48L |
| `ark_sqm_set_cake_ingress_mode()` | `2226–2273` | 48L |
| `ark_sqm_disable_stale_queues()` | `2275–2283` | 9L |
| `ark_sqm_sync_feature_state()` | `2285–2293` | 9L |
| `handle_sqm()` | `2295–3027` | 733L |

### `root/usr/lib/ark/modules/starlink.sh` (504 linhas, 8 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `starlink_cgnat_ipv4()` | `14–16` | 3L |
| `starlink_active_wan_get()` | `18–35` | 18L |
| `starlink_active_wan_set()` | `37–60` | 24L |
| `starlink_wan_port()` | `62–75` | 14L |
| `starlink_wan_table()` | `77–90` | 14L |
| `starlink_setup_policy_routing()` | `92–226` | 135L |
| `starlink_public_list_json()` | `228–261` | 34L |
| `handle_starlink()` | `263–504` | 242L |

### `root/usr/lib/ark/modules/storage_wol.sh` (917 linhas, 9 funções)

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
| `handle_storage_wol()` | `429–917` | 489L |

### `root/usr/lib/ark/modules/system.sh` (2315 linhas, 31 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `system_perf_status_json()` | `16–38` | 23L |
| `system_perf_status_raw()` | `40–134` | 95L |
| `dmz_status_json()` | `136–185` | 50L |
| `dmz_set()` | `187–273` | 87L |
| `upnp_status_json()` | `275–424` | 150L |
| `upnp_save()` | `426–527` | 102L |
| `upnp_delete_lease()` | `529–548` | 20L |
| `upnp_clear_leases()` | `550–568` | 19L |
| `nat_status_json()` | `570–643` | 74L |
| `nat_fullcone_set()` | `645–748` | 104L |
| `nat_stun_probe_json()` | `750–828` | 79L |
| `dns_turbo_status_json()` | `1022–1090` | 69L |
| `dns_turbo_save()` | `1092–1253` | 162L |
| `dns_turbo_doh_toggle()` | `1255–1300` | 46L |
| `_ark_dns_now_ms()` | `1302–1311` | 10L |
| `_ark_dns_probe_single()` | `1313–1354` | 42L |
| `dns_turbo_benchmark_json()` | `1356–1448` | 93L |
| `network_capacity_status_json()` | `1450–1467` | 18L |
| `network_capacity_save()` | `1469–1540` | 72L |
| `system_perf_save()` | `1542–1729` | 188L |
| `system_processes_telemetry()` | `1733–1745` | 13L |
| `system_memory_purge()` | `1747–1754` | 8L |
| `system_storage_purge()` | `1756–1771` | 16L |
| `zram_status_json()` | `1774–1821` | 48L |
| `zram_toggle()` | `1823–1868` | 46L |
| `get_ntp_status()` | `1874–1907` | 34L |
| `ntp_sync_browser()` | `1911–1974` | 64L |
| `ntp_configure_smart()` | `1976–2013` | 38L |
| `ntp_intercept_toggle()` | `2015–2030` | 16L |
| `time_save_clock()` | `2032–2044` | 13L |
| `handle_system()` | `2046–2311` | 266L |

### `root/usr/lib/ark/modules/system_hardware_leds.sh` (2073 linhas, 13 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_led_list_contains()` | `15–24` | 10L |
| `cleanup_orphan_leds()` | `26–64` | 39L |
| `update_wan_led()` | `66–200` | 135L |
| `get_led_hardware_info()` | `202–505` | 304L |
| `update_led_alert()` | `507–510` | 4L |
| `apply_aw21018_leds()` | `512–562` | 51L |
| `set_led_rgb_color()` | `564–725` | 162L |
| `set_led_preset()` | `727–988` | 262L |
| `get_led_status()` | `990–1002` | 13L |
| `detect_hardware_silicon_profile()` | `1004–1166` | 163L |
| `system_hardware_auto_tune()` | `1168–1615` | 448L |
| `get_system_hardware_info_raw()` | `1617–2034` | 418L |
| `get_system_hardware_info()` | `2036–2072` | 37L |

### `root/usr/lib/ark/modules/vpn.sh` (2085 linhas, 46 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `json_text_escape()` | `13–15` | 3L |
| `ark_vpn_lan_cidr()` | `17–53` | 37L |
| `zerotier_device_name()` | `55–69` | 15L |
| `zerotier_firewall_prepare()` | `71–111` | 41L |
| `zerotier_current_ip()` | `113–115` | 3L |
| `zerotier_configure_access()` | `117–126` | 10L |
| `zerotier_bind_uhttpd()` | `128–130` | 3L |
| `zerotier_late_bind_uhttpd()` | `132–140` | 9L |
| `zerotier_install()` | `142–152` | 11L |
| `zerotier_enable()` | `154–202` | 49L |
| `zerotier_disable()` | `204–225` | 22L |
| `valid_zerotier_network_id()` | `227–227` | 1L |
| `zerotier_join_network()` | `229–270` | 42L |
| `zerotier_leave_network()` | `272–288` | 17L |
| `zerotier_status_json()` | `290–346` | 57L |
| `zerotier_autostart_toggle()` | `348–371` | 24L |
| `wireguard_status_json()` | `373–470` | 98L |
| `wireguard_firewall_setup()` | `472–635` | 164L |
| `wireguard_client_detect_admin_ports()` | `637–655` | 19L |
| `wireguard_client_firewall_setup()` | `657–786` | 130L |
| `wireguard_firewall_cleanup()` | `788–887` | 100L |
| `wireguard_server_setup()` | `889–925` | 37L |
| `wireguard_enable()` | `927–942` | 16L |
| `wireguard_disable()` | `944–954` | 11L |
| `wireguard_autostart_toggle()` | `956–971` | 16L |
| `_wg_valid_endpoint()` | `973–1009` | 37L |
| `wireguard_peer_add()` | `1011–1250` | 240L |
| `wireguard_peer_delete()` | `1252–1291` | 40L |
| `wireguard_peer_qr()` | `1293–1342` | 50L |
| `b64_decode_str()` | `1344–1374` | 31L |
| `b64_encode_file()` | `1376–1391` | 16L |
| `wireguard_client_validate_ranges()` | `1393–1406` | 14L |
| `wireguard_client_access_set()` | `1408–1434` | 27L |
| `_wg_conf_get_val()` | `1436–1457` | 22L |
| `_wg_conf_get_all_vals()` | `1459–1483` | 25L |
| `_wg_valid_key()` | `1485–1490` | 6L |
| `_wg_valid_cidr()` | `1492–1512` | 21L |
| `_wg_valid_hostname()` | `1514–1529` | 16L |
| `_wg_valid_awg_h()` | `1531–1548` | 18L |
| `_wireguard_client_import_impl()` | `1550–1842` | 293L |
| `wireguard_client_import()` | `1844–1871` | 28L |
| `wireguard_client_conf_get_json()` | `1873–1879` | 7L |
| `wireguard_client_status_json()` | `1881–1947` | 67L |
| `wireguard_client_toggle()` | `1949–1976` | 28L |
| `wireguard_client_delete()` | `1978–1999` | 22L |
| `handle_vpn()` | `2003–2081` | 79L |

### `root/usr/lib/ark/modules/wifi.sh` (3668 linhas, 29 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_wifi_resync_aql()` | `16–23` | 8L |
| `ark_wifi_publish_usteer_epoch()` | `25–31` | 7L |
| `_wifi_radio_band_safe()` | `33–44` | 12L |
| `_wifi_target_max_inactivity()` | `46–61` | 16L |
| `_wifi_roam_rebind_bin()` | `63–82` | 20L |
| `wifi_radio_by_band()` | `84–139` | 56L |
| `wifi_radio_2g()` | `141–141` | 1L |
| `wifi_radio_5g()` | `143–143` | 1L |
| `wifi_radio_6g()` | `145–145` | 1L |
| `wifi_known_radios()` | `147–159` | 13L |
| `wifi_auto_enable_mesh_optimizations()` | `161–184` | 24L |
| `_ark_sat_apply_ap_iface()` | `186–269` | 84L |
| `_ark_sat_parse_lan_ssids()` | `271–341` | 71L |
| `wifi_cleanup_mesh_interfaces()` | `343–395` | 53L |
| `ark_wifi_supports_sae()` | `398–426` | 29L |
| `_ark_wifi_iot_save_opt()` | `429–435` | 7L |
| `_ark_wifi_iot_restore_opt()` | `437–448` | 12L |
| `wifi_get_ap_sections()` | `450–497` | 48L |
| `wifi_enhancer_status()` | `499–582` | 84L |
| `wifi_enhancer_update_status()` | `586–600` | 15L |
| `wifi_qca_apply_roaming_tuning()` | `604–640` | 37L |
| `wifi_enhancer_cleanup_lock()` | `642–661` | 20L |
| `wifi_enhancer_run_upgrade()` | `663–879` | 217L |
| `_wifi_save_and_set_rekey()` | `881–896` | 16L |
| `_wifi_restore_rekey()` | `898–909` | 12L |
| `_wifi_usteer_apply_wireless_kv()` | `911–947` | 37L |
| `wifi_mlo_status()` | `949–993` | 45L |
| `wifi_mlo_toggle()` | `995–1124` | 130L |
| `handle_wifi()` | `1126–3668` | 2543L |

### `root/usr/lib/ark/pppoe-turbo.sh` (373 linhas, 5 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_pppoe_bras_vendor()` | `12–41` | 30L |
| `_ark_pppoe_sid_to_hex()` | `43–100` | 58L |
| `ark_pppoe_xray_json()` | `102–216` | 115L |
| `ark_pppoe_passive_mtu_heal()` | `218–331` | 114L |
| `ark_pppoe_classify_log()` | `333–373` | 41L |

### `root/usr/lib/ark/qos-ingress.sh` (52 linhas, 1 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_qos_ingress_policy()` | `7–52` | 46L |

### `root/usr/lib/ark/qos-resources.sh` (184 linhas, 10 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_qos_memory_kb()` | `6–12` | 7L |
| `ark_qos_total_budget_kb()` | `14–23` | 10L |
| `ark_qos_module_present()` | `25–33` | 9L |
| `ark_qos_mq_candidate()` | `35–48` | 14L |
| `ark_qos_egress_mq_eligible()` | `50–86` | 37L |
| `ark_qos_shaper_units()` | `88–135` | 48L |
| `ark_qos_direction_budget_bytes()` | `137–144` | 8L |
| `ark_qos_cake_memlimit()` | `146–154` | 9L |
| `ark_qos_ctinfo_fallback()` | `156–159` | 4L |
| `ark_qos_install_ctinfo()` | `161–184` | 24L |

### `root/usr/lib/ark/roaming.sh` (484 linhas, 14 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_roaming_uci()` | `16–22` | 7L |
| `_ark_roaming_radio_band()` | `24–68` | 45L |
| `ark_usteer_expected_local_mode()` | `71–82` | 12L |
| `ark_usteer_expected_ssids()` | `86–116` | 31L |
| `ark_usteer_configured_ssids()` | `119–151` | 33L |
| `ark_usteer_ssids_dirty()` | `154–160` | 7L |
| `ark_usteer_sync_ssids()` | `163–182` | 20L |
| `ark_usteer_expected_param()` | `185–220` | 36L |
| `ark_usteer_needs_calibration()` | `223–241` | 19L |
| `ark_usteer_apply_defaults()` | `244–268` | 25L |
| `ark_roaming_target_max_inactivity()` | `271–283` | 13L |
| `_ark_roaming_uci_set_if_diff()` | `285–294` | 10L |
| `_ark_roaming_uci_del_if_set()` | `296–305` | 10L |
| `ark_roaming_upgrade_migrate()` | `311–484` | 174L |

### `root/usr/lib/ark/serialized-job.sh` (138 linhas, 4 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_sj_pid()` | `3–18` | 16L |
| `_ark_sj_mtime()` | `20–30` | 11L |
| `_ark_sj_cleanup()` | `32–49` | 18L |
| `ark_serialized_job()` | `51–138` | 88L |

### `root/usr/lib/ark/validation.sh` (300 linhas, 24 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_val_no_crlf()` | `12–17` | 6L |
| `valid_mac()` | `19–22` | 4L |
| `valid_mac_anycase()` | `24–27` | 4L |
| `device_suffix()` | `29–31` | 3L |
| `valid_ipv4()` | `33–49` | 17L |
| `valid_ipv6()` | `51–112` | 62L |
| `valid_ip()` | `114–116` | 3L |
| `ipv4_prefix24()` | `118–120` | 3L |
| `ipv4_host()` | `122–124` | 3L |
| `valid_lan_dhcp_range()` | `126–140` | 15L |
| `lan_dhcp_dns_values()` | `142–149` | 8L |
| `validate_dns_list()` | `151–160` | 10L |
| `valid_plain()` | `162–168` | 7L |
| `valid_cidr4_or_ipv4()` | `170–185` | 16L |
| `valid_cidr6_or_ipv6()` | `187–202` | 16L |
| `valid_wifi_password()` | `204–208` | 5L |
| `valid_ssid()` | `210–214` | 5L |
| `valid_uint_range()` | `216–223` | 8L |
| `valid_int_range()` | `225–237` | 13L |
| `valid_theme_name()` | `239–245` | 7L |
| `valid_wan_port()` | `247–253` | 7L |
| `valid_sqm_opts()` | `255–263` | 9L |
| `valid_sqm_rate()` | `265–267` | 3L |
| `valid_net_device()` | `269–300` | 32L |

---

## 4. Índice Cirúrgico de Métodos Frontend (`src/modules/*.js`)

### `src/modules/adblock.js` (856 linhas, 6 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.adblockCard()` | `3–173` | 171L |
| `this._setAdguardSessionCookie()` | `174–180` | 7L |
| `this.openAdguardWithSSO()` | `181–205` | 25L |
| `this.openAdguardSSOModal()` | `206–277` | 72L |
| `this.openAdguardUninstallModal()` | `278–369` | 92L |
| `this.openAdblockSetupModal()` | `370–856` | 487L |

### `src/modules/devices.js` (2031 linhas, 10 métodos)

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
| `this.configureDevice()` | `1111–2031` | 921L |

### `src/modules/doctor_perf.js` (1738 linhas, 8 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.showHighRamZramConfirmModal()` | `3–54` | 52L |
| `this.showLowEndMipsZramConfirmModal()` | `55–89` | 35L |
| `this.openDnsTurboModal()` | `90–528` | 439L |
| `this.openNetworkCapacityModal()` | `529–739` | 211L |
| `this.systemPerfCard()` | `740–1482` | 743L |
| `this.showDoctorModal()` | `1483–1677` | 195L |
| `this.runDoctorAudit()` | `1678–1706` | 29L |
| `this.runDoctorFix()` | `1707–1738` | 32L |

### `src/modules/ezsetup.js` (872 linhas, 4 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.loadEzSetup()` | `3–5` | 3L |
| `this.ezField()` | `6–8` | 3L |
| `this.showEzSetup()` | `9–822` | 814L |
| `this.showArkCleanup()` | `823–872` | 50L |

### `src/modules/lifecycle.js` (1148 linhas, 25 métodos)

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
| `this.fetchData()` | `231–452` | 222L |
| `this.fetchDataTimed()` | `453–463` | 11L |
| `this.calculateRates()` | `464–507` | 44L |
| `this.deviceRates()` | `508–588` | 81L |
| `this.devicesExpanded()` | `589–592` | 4L |
| `this.isEconomicHardware()` | `593–606` | 14L |
| `this.adaptiveRefreshSeconds()` | `607–619` | 13L |
| `this.updateRefreshSummary()` | `620–636` | 17L |
| `this.scheduleAdaptiveRefresh()` | `637–673` | 37L |
| `this.update()` | `674–1005` | 332L |
| `this.updateClockAndDate()` | `1006–1038` | 33L |
| `this.startClockTicker()` | `1039–1046` | 8L |
| `this.updateDoctorStatus()` | `1047–1148` | 102L |

### `src/modules/netwatch.js` (2779 linhas, 29 métodos)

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
| `this._netwatchToggleMonitoring()` | `1691–1728` | 38L |
| `this._netwatchProbeOnce()` | `1729–1745` | 17L |
| `this._netwatchCopyIspReport()` | `1746–1776` | 31L |
| `this._netwatchParseCsvLine()` | `1777–1805` | 29L |
| `this._netwatchFmtDateTime()` | `1806–1814` | 9L |
| `this._netwatchXmlEsc()` | `1815–1823` | 9L |
| `this._netwatchUtf8Bytes()` | `1824–1842` | 19L |
| `this._netwatchZipStore()` | `1843–1927` | 85L |
| `this._netwatchBuildXlsx()` | `1928–2305` | 378L |
| `this._netwatchExportCsv()` | `2306–2335` | 30L |
| `this.openNetwatchConfigModal()` | `2336–2495` | 160L |
| `this.openNetwatchFullModal()` | `2496–2525` | 30L |
| `this.netwatchCard()` | `2526–2779` | 254L |

### `src/modules/network.js` (3022 linhas, 21 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.updateWan()` | `3–101` | 99L |
| `this.updateLan()` | `102–114` | 13L |
| `this.updateMwanMode()` | `115–236` | 122L |
| `this.updateHistory()` | `237–264` | 28L |
| `this.setMwanMode()` | `265–287` | 23L |
| `this.toggleMwan3()` | `288–356` | 69L |
| `this.toggleIgmp()` | `357–405` | 49L |
| `this.isGamerSqmEnabled()` | `406–416` | 11L |
| `this.syncGamerSqmUi()` | `417–477` | 61L |
| `this._executeGamerSqmToggle()` | `478–532` | 55L |
| `this.setGamerSqmState()` | `533–616` | 84L |
| `this.toggleSqm()` | `617–621` | 5L |
| `this.selectSqmEngine()` | `622–689` | 68L |
| `this.toggleWaveformAplus()` | `690–723` | 34L |
| `this.toggleGamingPorts()` | `724–759` | 36L |
| `this.togglePacketSteering()` | `760–793` | 34L |
| `this._buildMarginControlBar()` | `794–916` | 123L |
| `this.editSqmLimits()` | `917–1730` | 814L |
| `this.editWan()` | `1731–2541` | 811L |
| `this.showPppoeLogsModal()` | `2542–2705` | 164L |
| `this.showLatencyTargetModal()` | `2706–3022` | 317L |

### `src/modules/network_modals.js` (1615 linhas, 9 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.showWanOptimizationsModal()` | `3–595` | 593L |
| `this.editLan()` | `596–851` | 256L |
| `this.disableIpv6Full()` | `852–873` | 22L |
| `this.showIpv6Modal()` | `874–1161` | 288L |
| `this.showAddMwanRuleModal()` | `1162–1345` | 184L |
| `this.deleteMwanRule()` | `1346–1375` | 30L |
| `this.toggleMwanRule()` | `1376–1394` | 19L |
| `this.toggleMwanTorrentPreset()` | `1395–1420` | 26L |
| `this.showMwanTorrentModal()` | `1421–1615` | 195L |

### `src/modules/render.js` (3782 linhas, 16 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.render()` | `3–2308` | 2306L |
| `this.renderMwanRulesSection()` | `2309–2476` | 168L |
| `this.renderV2DoctorStrip()` | `2477–2507` | 31L |
| `this.renderV2QuickStatusStrip()` | `2508–2537` | 30L |
| `this.renderV2SwitchPortsCard()` | `2538–2556` | 19L |
| `this.renderV2CategoryTabs()` | `2557–2593` | 37L |
| `this.toggleV2MobileSidebar()` | `2594–2602` | 9L |
| `this.switchV2Panel()` | `2603–2695` | 93L |
| `this.renderV2CockpitStatusOverview()` | `2696–2767` | 72L |
| `this.setupV2CockpitLayout()` | `2768–3078` | 311L |
| `this.renderPluginLifecycleBar()` | `3079–3160` | 82L |
| `this.applyFeatureVisibilityAndLifecycle()` | `3161–3284` | 124L |
| `this.renderV2LuciDrawer()` | `3285–3403` | 119L |
| `this.toggleV2LuciDrawer()` | `3404–3420` | 17L |
| `this.filterV2LuciDrawer()` | `3421–3432` | 12L |
| `this.updateV2CockpitStatus()` | `3433–3782` | 350L |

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

### `src/modules/starlink.js` (793 linhas, 14 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.starlinkCard()` | `3–120` | 118L |
| `this.activateStarlinkPanel()` | `121–123` | 3L |
| `this.toggleStarlinkPublic()` | `124–136` | 13L |
| `this.toggleStarlinkAlwaysShow()` | `137–173` | 37L |
| `this.saveStarlinkTelemetrySettings()` | `174–213` | 40L |
| `this.triggerStarlinkTestEmail()` | `214–235` | 22L |
| `this.pollStarlinkTestEmail()` | `236–264` | 29L |
| `this.flushStarlinkTelemetryRam()` | `265–275` | 11L |
| `this.updateStarlinkTelemetryStatusBadge()` | `276–299` | 24L |
| `this.renderStarlinkTelemetrySection()` | `300–761` | 462L |
| `this.stopStarlinkAlignment()` | `762–764` | 3L |
| `this.startStarlinkAlignment()` | `765–767` | 3L |
| `this.finishStarlinkAndNext()` | `768–770` | 3L |
| `this.readStarlinkTelemetry()` | `771–793` | 23L |

### `src/modules/storage_wol.js` (1300 linhas, 9 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.ksmbdCard()` | `8–119` | 112L |
| `this.refreshKsmbdCardSummary()` | `120–182` | 63L |
| `this.openKsmbdFormatConfirmModal()` | `183–321` | 139L |
| `this.openKsmbdWanWarningModal()` | `322–352` | 31L |
| `this.openKsmbdModal()` | `353–904` | 552L |
| `this.wolCard()` | `905–990` | 86L |
| `this.refreshWolCardSummary()` | `991–1049` | 59L |
| `this.triggerWolWake()` | `1050–1074` | 25L |
| `this.openWolModal()` | `1075–1300` | 226L |

### `src/modules/system.js` (3817 linhas, 56 métodos)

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
| `this.showHardwareModal()` | `2838–3046` | 209L |
| `this.showFeatureCenter()` | `3047–3430` | 384L |
| `this.refreshFeatureCenterRows()` | `3431–3455` | 25L |
| `this.isDevMode()` | `3456–3461` | 6L |
| `this.isShowUninstalledMenus()` | `3462–3467` | 6L |
| `this.toggleDevMode()` | `3468–3503` | 36L |
| `this.toggleShowUninstalledMenus()` | `3504–3535` | 32L |
| `this.confirmFeatureChange()` | `3536–3560` | 25L |
| `this.refreshChangedFeatureCard()` | `3561–3575` | 15L |
| `this.runFeatureMutation()` | `3576–3592` | 17L |
| `this.toggleFeatureState()` | `3593–3626` | 34L |
| `this.removeFeature()` | `3627–3655` | 29L |
| `this.showNtpModal()` | `3656–3817` | 162L |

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

### `src/modules/wifi.js` (3760 linhas, 34 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.updateWifi()` | `3–135` | 133L |
| `this.currentWifiChannels()` | `136–152` | 17L |
| `this.changeWifiPassword()` | `153–183` | 31L |
| `this.showAddWifiModal()` | `184–296` | 113L |
| `this.toggleWifiNetwork()` | `297–332` | 36L |
| `this._executeWifiToggle()` | `333–364` | 32L |
| `this.editWifiNetwork()` | `365–1044` | 680L |
| `this.showManualChannelsModal()` | `1045–1326` | 282L |
| `this.analyzeChannels()` | `1327–1364` | 38L |
| `this.toggleAutoChannels()` | `1365–1372` | 8L |
| `this.changeChannels()` | `1373–1395` | 23L |
| `this.optimizeIot()` | `1396–1425` | 30L |
| `this.optimizeDfs()` | `1426–1455` | 30L |
| `this.changeWifiWidth()` | `1456–1669` | 214L |
| `this.showTxPowerModal()` | `1670–1840` | 171L |
| `this.changeCountry()` | `1841–1952` | 112L |
| `this.toggleWps()` | `1953–1978` | 26L |
| `this.triggerWpsPbc()` | `1979–2009` | 31L |
| `this.toggleRoaming()` | `2010–2031` | 22L |
| `this.toggleUsteer()` | `2032–2076` | 45L |
| `this.ensureRoamRebindSection()` | `2077–2170` | 94L |
| `this.updateRoamRebindUI()` | `2171–2261` | 91L |
| `this.toggleRoamRebind()` | `2262–2288` | 27L |
| `this.triggerRoamRebind()` | `2289–2311` | 23L |
| `this.resetRoamRebindQuarantine()` | `2312–2334` | 23L |
| `this.toggleWifi6Accel()` | `2335–2358` | 24L |
| `this.toggleWifiMlo()` | `2359–2381` | 23L |
| `this.confirmMultiRouterAction()` | `2382–2433` | 52L |
| `this.toggleTxBalance()` | `2434–2461` | 28L |
| `this._applyTxBalance()` | `2462–2482` | 21L |
| `this.showMeshModal()` | `2483–2611` | 129L |
| `this.updateWifiEnhancerUI()` | `2612–2652` | 41L |
| `this.showWifiEnhancerModal()` | `2653–2832` | 180L |
| `this.showSatelliteWizardModal()` | `2833–3760` | 928L |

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

