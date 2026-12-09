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
| `adblock-blacklist-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1965` (`handle_adblock`) | `src/modules/adblock.js:639` (`openAdblockSetupModal`) |
| `adblock-sso-login` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1943` (`handle_adblock`) | `src/modules/adblock.js:191` (`openAdguardWithSSO`)<br>`src/modules/adblock.js:225` (`openAdguardSSOModal`) |
| `adblock-uninstall` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1982` (`handle_adblock`) | `src/modules/adblock.js:297` (`openAdguardUninstallModal`) |
| `adblock-whitelist-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:1968` (`handle_adblock`) | `src/modules/adblock.js:696` (`openAdblockSetupModal`) |
| `appearance` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2824` (`handle_ezsetup`) | `src/modules/system.js:72` (`setAppearance`) |
| `asu-check-toggle` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2218` (`handle_system`) | `src/modules/system.js:652` (`selfUpdatePanel`) |
| `autowan-can-convert-wan` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:1961` (`handle_network`) | `src/modules/render.js:632` (`render`) |
| `autowan-policy-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1922` (`handle_network`) | `src/modules/network.js:274` (`setMwanMode`)<br>`src/modules/render.js:784` (`render`) |
| `autowan-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1769` (`handle_network`) | `src/modules/render.js:698` (`render`)<br>`src/modules/render.js:746` (`render`) |
| `autowan-wan-to-lan` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1964` (`handle_network`) | `src/modules/render.js:615` (`render`)<br>`src/modules/render.js:667` (`render`) |
| `cleanup-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3187` (`handle_ezsetup`) | `src/modules/ezsetup.js:859` (`showArkCleanup`) |
| `cleanup-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3184` (`handle_ezsetup`) | `src/modules/ezsetup.js:836` (`showArkCleanup`) |
| `country` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1807` (`handle_ezsetup`) | `src/modules/wifi.js:1960` (`changeCountry`) |
| `device-fingerprints` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:1888` (`handle_devices`) | `src/modules/lifecycle.js:333` (`fetchData`) |
| `device-reserve-quick` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2155` (`handle_devices`) | `src/modules/devices.js:992` (`quickReserveIot`) |
| `device-reserve-secondary` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2117` (`handle_devices`) | `src/modules/devices.js:967` (`quickReserveSecondary`) |
| `device-stations` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2608` (`handle_devices`) | `src/modules/lifecycle.js:334` (`fetchData`) |
| `device-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2187` (`handle_devices`) | `src/modules/devices.js:1117` (`configureDevice`) |
| `dmz-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2069` (`handle_system`) | `src/modules/system.js:1919` (`dmzCard`)<br>`src/modules/system.js:2043` (`updateDmzStatus`)<br>`src/modules/system.js:2281` (`showDmzModal`)<br>`src/modules/system.js:2311` (`showDmzModal`) |
| `dmz-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2066` (`handle_system`) | `src/modules/system.js:1988` (`updateDmzStatus`)<br>`src/modules/system.js:2078` (`showDmzModal`) |
| `dns-turbo-benchmark` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2147` (`handle_system`) | `src/modules/doctor_perf.js:278` (`openDnsTurboModal`)<br>`src/modules/doctor_perf.js:341` (`openDnsTurboModal`) |
| `dns-turbo-doh` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2142` (`handle_system`) | `src/modules/doctor_perf.js:391` (`openDnsTurboModal`) |
| `dns-turbo-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2134` (`handle_system`) | `src/modules/doctor_perf.js:93` (`openDnsTurboModal`) |
| `doctor-fix` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/doctor.sh:3416` (`handle_doctor`) | `src/modules/doctor_perf.js:1719` (`runDoctorFix`) |
| `doctor-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3408` (`handle_doctor`) | `src/modules/doctor_perf.js:1620` (`showDoctorModal`) |
| `doctor-run` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3412` (`handle_doctor`) | `src/modules/doctor_perf.js:1688` (`runDoctorAudit`) |
| `doctor-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3404` (`handle_doctor`) | `src/modules/lifecycle.js:457` (`fetchData`) |
| `ez-setup-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1893` (`handle_ezsetup`) | `src/modules/ezsetup.js:655` (`showEzSetup`) |
| `ez-setup-install-modules` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2201` (`handle_ezsetup`) | `src/modules/ezsetup.js:701` (`showEzSetup`) |
| `ez-setup-reset` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1779` (`handle_ezsetup`) | `src/modules/ezsetup.js:727` (`showEzSetup`) |
| `ez-setup-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:1776` (`handle_ezsetup`) | `src/modules/ezsetup.js:4` (`loadEzSetup`) |
| `fast-targets` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2174` (`handle_system`) | `src/modules/speedtest.js:161` (`showEmbedSpeedtest`) |
| `feature-dev-mode` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2852` (`handle_ezsetup`) | `src/modules/system.js:3485` (`toggleDevMode`) |
| `feature-install` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2889` (`handle_ezsetup`) | `src/modules/network.js:341` (`toggleMwan3`)<br>`src/modules/system.js:971` (`installFeature`) |
| `feature-install-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3070` (`handle_ezsetup`) | `src/modules/system.js:86` (`loadFeatureInstallLog`) |
| `feature-install-missing` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3074` (`handle_ezsetup`) | `src/modules/system.js:929` (`installMissingFeatures`) |
| `feature-install-missing-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3172` (`handle_ezsetup`) | `src/modules/system.js:907` (`loadMissingInstallLog`) |
| `feature-install-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3053` (`handle_ezsetup`) | `src/modules/system.js:741` (`pollFeatureInstall`) |
| `feature-menu-policy` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2867` (`handle_ezsetup`) | `src/modules/system.js:3521` (`toggleShowUninstalledMenus`) |
| `features` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2261` (`handle_ezsetup`) | `src/modules/lifecycle.js:54` (`fetchCapabilities`)<br>`src/modules/lifecycle.js:94` (`fetchCapabilities`) |
| `flush-stale-leases` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2605` (`handle_devices`) | `src/modules/devices.js:1087` (`flushStaleLeases`) |
| `https-redirect` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2201` (`handle_system`) | `src/modules/system.js:76` (`changeHttpsRedirect`) |
| `ipv6-disable-full` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3085` (`handle_network`) | `src/modules/network_modals.js:859` (`disableIpv6Full`) |
| `ipv6-mode-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3074` (`handle_network`) | `src/modules/network_modals.js:961` (`showIpv6Modal`) |
| `ipv6-relay-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3078` (`handle_network`) | `src/modules/network_modals.js:1087` (`showIpv6Modal`) |
| `ipv6-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:3071` (`handle_network`) | `src/modules/network_modals.js:879` (`showIpv6Modal`) |
| `irqbalance-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2432` (`handle_sqm`) | `src/modules/doctor_perf.js:999` (`systemPerfCard`)<br>`src/modules/doctor_perf.js:1026` (`systemPerfCard`) |
| `ksmbd-control` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:444` (`handle_storage_wol`) | `src/modules/storage_wol.js:74` (`ksmbdCard`)<br>`src/modules/storage_wol.js:424` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:438` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:452` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:467` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:498` (`openKsmbdModal`) |
| `ksmbd-disk-action` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:641` (`handle_storage_wol`) | `src/modules/storage_wol.js:271` (`openKsmbdFormatConfirmModal`)<br>`src/modules/storage_wol.js:543` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:558` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:574` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:595` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:630` (`openKsmbdModal`) |
| `ksmbd-interface-access` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:538` (`handle_storage_wol`) | `src/modules/storage_wol.js:673` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:688` (`openKsmbdModal`) |
| `ksmbd-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/storage_wol.sh:441` (`handle_storage_wol`) | `src/modules/storage_wol.js:122` (`refreshKsmbdCardSummary`)<br>`src/modules/storage_wol.js:368` (`openKsmbdModal`) |
| `ksmbd-user-action` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:574` (`handle_storage_wol`) | `src/modules/storage_wol.js:753` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:768` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:829` (`openKsmbdModal`) |
| `lan-igmp-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1315` (`handle_network`) | `src/modules/network.js:365` (`toggleIgmp`) |
| `lan-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:1312` (`handle_network`) | `src/modules/lifecycle.js:320` (`fetchData`) |
| `language` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1795` (`handle_ezsetup`) | `src/modules/system.js:13` (`setDashboardLanguage`) |
| `manual-update-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2724` (`handle_ezsetup`) | `src/modules/system.js:614` (`startManualPackageUpload`) |
| `mwan` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1444` (`handle_network`) | `src/modules/network.js:271` (`setMwanMode`) |
| `mwan-rule-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1611` (`handle_network`) | `src/modules/network_modals.js:1360` (`deleteMwanRule`) |
| `mwan-rule-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1624` (`handle_network`) | `src/modules/network_modals.js:1378` (`toggleMwanRule`) |
| `mwan-status-fast` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:628` (`handle_network`) | `src/modules/lifecycle.js:292` (`fetchData`) |
| `mwan-torrent-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1656` (`handle_network`) | `src/modules/network_modals.js:1401` (`toggleMwanTorrentPreset`)<br>`src/modules/network_modals.js:1588` (`showMwanTorrentModal`) |
| `mwan3-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1762` (`handle_network`) | `src/modules/network.js:316` (`toggleMwan3`) |
| `nat-fullcone-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2119` (`handle_system`) | `src/modules/system.js:1206` (`setNatFullconeMode`) |
| `nat-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2116` (`handle_system`) | `src/modules/system.js:1111` (`updateNatStatus`) |
| `nat-stun-probe` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2123` (`handle_system`) | `src/modules/system.js:1219` (`runNatStunProbe`) |
| `netwatch-clear` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2120` (`handle_netwatch`) | `src/modules/netwatch.js:2702` (`netwatchCard`) |
| `netwatch-config-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2107` (`handle_netwatch`) | `src/modules/netwatch.js:2624` (`netwatchCard`) |
| `netwatch-export` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2123` (`handle_netwatch`) | `src/modules/netwatch.js:2348` (`_netwatchExportCsv`) |
| `netwatch-history` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2104` (`handle_netwatch`) | `src/modules/netwatch.js:1709` (`refreshNetwatchSummary`) |
| `netwatch-probe-once` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2116` (`handle_netwatch`) | `src/modules/netwatch.js:1765` (`_netwatchProbeOnce`) |
| `netwatch-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2110` (`handle_netwatch`) | `src/modules/netwatch.js:1749` (`_netwatchToggleMonitoring`) |
| `netwatch-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/netwatch.sh:2101` (`handle_netwatch`) | `src/modules/netwatch.js:1706` (`refreshNetwatchSummary`) |
| `netwatch-stop` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2113` (`handle_netwatch`) | `src/modules/netwatch.js:1729` (`_netwatchToggleMonitoring`) |
| `network-capacity-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2151` (`handle_system`) | `src/modules/doctor_perf.js:534` (`openNetworkCapacityModal`) |
| `ntp-configure-smart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2296` (`handle_system`) | `src/modules/system.js:3805` (`showNtpModal`) |
| `ntp-intercept-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2299` (`handle_system`) | `src/modules/system.js:3731` (`showNtpModal`) |
| `ntp-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2290` (`handle_system`) | `src/modules/system.js:3678` (`showNtpModal`) |
| `ntp-sync-browser` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2293` (`handle_system`) | `src/modules/system.js:3786` (`showNtpModal`) |
| `ping-target-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3034` (`handle_network`) | `src/modules/network.js:3143` (`showLatencyTargetModal`) |
| `pppoe-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2917` (`handle_network`) | `src/modules/network.js:2756` (`showPppoeLogsModal`) |
| `pppoe-profile-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2905` (`handle_network`) | `src/modules/network.js:2192` (`editWan`) |
| `pppoe-profiles-list` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2797` (`handle_network`) | `src/modules/network.js:1906` (`editWan`) |
| `profile` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1793` (`handle_ezsetup`) | `src/modules/lifecycle.js:216` (`switchProfile`) |
| `reboot-confirm` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2592` (`handle_devices`) | `src/modules/system.js:1026` (`showRebootConfirmation`) |
| `reboot-prepare` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2583` (`handle_devices`) | `src/modules/system.js:1020` (`requestReboot`) |
| `self-update-check` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2575` (`handle_ezsetup`) | `src/modules/system.js:487` (`checkBackgroundUpdate`) |
| `self-update-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2604` (`handle_ezsetup`) | `src/modules/system.js:224` (`pollSelfUpdate`) |
| `self-update-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2601` (`handle_ezsetup`) | `src/modules/system.js:182` (`pollSelfUpdate`) |
| `speedify` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1231` (`handle_speedify`) | `src/modules/speedify.js:145` (`speedifyCommand`) |
| `speedify-adapter-priority` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1151` (`handle_speedify`) | `src/modules/speedify.js:183` (`saveSpeedifyAdapterPriority`) |
| `speedify-adapter-rate` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1157` (`handle_speedify`) | `src/modules/speedify.js:186` (`saveSpeedifyAdapterRate`) |
| `speedify-autostart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1213` (`handle_speedify`) | `src/modules/speedify.js:67` (`toggleSpeedifyAutostart`) |
| `speedify-bypass-master` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1143` (`handle_speedify`) | `src/modules/speedify.js:170` (`toggleSpeedifyBypassMaster`) |
| `speedify-bypass-service` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1134` (`handle_speedify`) | `src/modules/speedify.js:152` (`toggleSpeedifyBypass`) |
| `speedify-install-mode` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1191` (`handle_speedify`) | `src/modules/speedify.js:24` (`installSpeedifyMode`)<br>`src/modules/speedify.js:111` (`toggleSpeedifyPower`) |
| `speedify-pairing` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1225` (`handle_speedify`) | `src/modules/speedify.js:35` (`pairSpeedify`) |
| `speedify-power` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1216` (`handle_speedify`) | `src/modules/speedify.js:127` (`toggleSpeedifyPower`)<br>`src/modules/speedify.js:434` (`speedifyCard`) |
| `speedify-prepare` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1210` (`handle_speedify`) | `src/modules/speedify.js:9` (`prepareSpeedifyWans`)<br>`src/modules/speedify.js:109` (`toggleSpeedifyPower`) |
| `speedify-save-config` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1207` (`handle_speedify`) | `src/modules/speedify.js:29` (`saveSpeedifyConfig`) |
| `speedify-uninstall` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1219` (`handle_speedify`) | `src/modules/speedify.js:200` (`uninstallSpeedify`) |
| `speedify-user` | 🟢 Read-Only | `root/usr/lib/ark/modules/speedify.sh:1228` (`handle_speedify`) | `src/modules/speedify.js:49` (`checkSpeedifyUser`) |
| `speedtest-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2090` (`handle_devices`) | `src/modules/speedtest.js:445` (`applySpeedtestSuggestion`) |
| `speedtest-result` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2082` (`handle_devices`) | `src/modules/speedtest.js:434` (`loadSpeedtestResult`) |
| `speedtest-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:1898` (`handle_devices`) | `src/modules/speedtest.js:391` (`runSpeedtest`) |
| `speedtest-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2078` (`handle_devices`) | `src/modules/speedtest.js:425` (`pollSpeedtest`) |
| `sqm-engine-select` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2422` (`handle_sqm`) | `src/modules/network.js:635` (`selectSqmEngine`) |
| `sqm-gaming-ports` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2521` (`handle_sqm`) | `src/modules/network.js:736` (`toggleGamingPorts`) |
| `sqm-packet-steering` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2545` (`handle_sqm`) | `src/modules/network.js:770` (`togglePacketSteering`) |
| `sqm-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2333` (`handle_sqm`) | `src/modules/lifecycle.js:220` (`switchProfile`)<br>`src/modules/network.js:494` (`_executeGamerSqmToggle`) |
| `sqm-waveform-aplus` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2449` (`handle_sqm`) | `src/modules/network.js:700` (`toggleWaveformAplus`) |
| `starlink-active-wan-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:279` (`handle_starlink`) | `src/modules/starlink.js:63` (`starlinkCard`) |
| `starlink-always-show-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:317` (`handle_starlink`) | `src/modules/starlink.js:139` (`toggleStarlinkAlwaysShow`) |
| `starlink-public-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:282` (`handle_starlink`) | `src/modules/starlink.js:126` (`toggleStarlinkPublic`) |
| `starlink-telemetry` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:265` (`handle_starlink`) | `src/modules/starlink.js:775` (`readStarlinkTelemetry`) |
| `starlink-telemetry-flush` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:495` (`handle_starlink`) | `src/modules/starlink.js:267` (`flushStarlinkTelemetryRam`) |
| `starlink-telemetry-send-test` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:460` (`handle_starlink`) | `src/modules/starlink.js:216` (`triggerStarlinkTestEmail`) |
| `starlink-telemetry-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:289` (`handle_starlink`) | `src/modules/starlink.js:277` (`updateStarlinkTelemetryStatusBadge`) |
| `starlink-telemetry-test-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:488` (`handle_starlink`) | `src/modules/starlink.js:247` (`pollStarlinkTestEmail`) |
| `system-hardware-auto-tune` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2259` (`handle_system`) | `src/modules/doctor_perf.js:855` (`systemPerfCard`)<br>`src/modules/system.js:2968` (`showHardwareModal`) |
| `system-hardware-info` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2256` (`handle_system`) | `src/modules/lifecycle.js:331` (`fetchData`) |
| `system-hardware-sqm-audit` | 🟢 Read-Only | `root/usr/lib/ark/modules/sqm.sh:3039` (`handle_sqm`) | `src/modules/network.js:1112` (`editSqmLimits`) |
| `system-memory-purge` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2161` (`handle_system`) | `src/modules/doctor_perf.js:808` (`systemPerfCard`) |
| `system-network-mode-get` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2180` (`handle_network`) | `src/modules/system.js:2387` (`showNetworkModeModal`) |
| `system-perf-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2050` (`handle_system`) | `src/modules/lifecycle.js:322` (`fetchData`) |
| `system-processes-telemetry` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2158` (`handle_system`) | `src/modules/system.js:3002` (`showHardwareModal`) |
| `system-storage-purge` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2165` (`handle_system`) | `src/modules/doctor_perf.js:830` (`systemPerfCard`)<br>`src/modules/system.js:353` (`showUpdateConfirmModal`) |
| `theme` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3191` (`handle_ezsetup`) | `src/modules/system.js:1005` (`useTheme`) |
| `title` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2789` (`handle_ezsetup`) | `src/modules/system.js:69` (`setDashboardTitle`) |
| `upnp-clear-leases` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2109` (`handle_system`) | `src/modules/system.js:1866` (`clearUpnpLeases`) |
| `upnp-delete-lease` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2105` (`handle_system`) | `src/modules/system.js:1854` (`deleteUpnpLease`) |
| `upnp-restart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2112` (`handle_system`) | `src/modules/system.js:1883` (`restartUpnpDaemon`) |
| `upnp-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2073` (`handle_system`) | `src/modules/system.js:1619` (`updateUpnpStatus`) |
| `upnp-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2076` (`handle_system`) | `src/modules/doctor_perf.js:1214` (`systemPerfCard`) |
| `wan-optimize-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2203` (`handle_network`) | `src/modules/network_modals.js:5` (`showWanOptimizationsModal`) |
| `wan-probe-mtu` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2190` (`handle_network`) | `src/modules/network_modals.js:181` (`showWanOptimizationsModal`) |
| `wan-save` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:631` (`handle_network`) | `src/modules/network.js:2580` (`editWan`) |
| `wifi` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1128` (`handle_wifi`) | `src/modules/wifi.js:186` (`changeWifiPassword`) |
| `wifi-add` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1471` (`handle_wifi`) | `src/modules/wifi.js:297` (`showAddWifiModal`) |
| `wifi-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1561` (`handle_wifi`) | `src/modules/wifi.js:982` (`editWifiNetwork`) |
| `wifi-dfs-optimize` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2069` (`handle_wifi`) | `src/modules/render.js:1722` (`render`)<br>`src/modules/wifi.js:1463` (`optimizeDfs`) |
| `wifi-enhancer-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:3557` (`handle_wifi`) | `src/modules/wifi.js:2638` (`updateWifiEnhancerUI`)<br>`src/modules/wifi.js:2691` (`showWifiEnhancerModal`)<br>`src/modules/wifi.js:2789` (`showWifiEnhancerModal`) |
| `wifi-enhancer-upgrade` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3560` (`handle_wifi`) | `src/modules/wifi.js:2787` (`showWifiEnhancerModal`) |
| `wifi-iot-optimize` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1954` (`handle_wifi`) | `src/modules/render.js:1672` (`render`)<br>`src/modules/wifi.js:1433` (`optimizeIot`) |
| `wifi-mesh-pair-open` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2611` (`handle_wifi`) | `src/modules/wifi.js:2554` (`showMeshModal`) |
| `wifi-mesh-satellite-discover` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:2725` (`handle_wifi`) | `src/modules/wifi.js:2862` (`showSatelliteWizardModal`) |
| `wifi-mesh-satellite-revert` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3230` (`handle_wifi`) | `src/modules/wifi.js:3684` (`showSatelliteWizardModal`) |
| `wifi-mesh-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2688` (`handle_wifi`) | `src/modules/wifi.js:2582` (`showMeshModal`)<br>`src/modules/wifi.js:2613` (`showMeshModal`) |
| `wifi-mlo-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3570` (`handle_wifi`) | `src/modules/wifi.js:2384` (`toggleWifiMlo`) |
| `wifi-roam-rebind-reset` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3652` (`handle_wifi`) | `src/modules/wifi.js:2338` (`resetRoamRebindQuarantine`) |
| `wifi-roam-rebind-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:3576` (`handle_wifi`) | `src/modules/wifi.js:2201` (`updateRoamRebindUI`) |
| `wifi-roam-rebind-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3604` (`handle_wifi`) | `src/modules/wifi.js:2290` (`toggleRoamRebind`) |
| `wifi-roam-rebind-trigger` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3636` (`handle_wifi`) | `src/modules/wifi.js:2315` (`triggerRoamRebind`) |
| `wifi-roaming-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2335` (`handle_wifi`) | `src/modules/wifi.js:2035` (`toggleRoaming`) |
| `wifi-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1144` (`handle_wifi`) | `src/modules/wifi.js:356` (`_executeWifiToggle`) |
| `wifi-txbalance-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2551` (`handle_wifi`) | `src/modules/wifi.js:2486` (`_applyTxBalance`) |
| `wifi-usteer-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2441` (`handle_wifi`) | `src/modules/wifi.js:2060` (`toggleUsteer`) |
| `wifi-wed-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2143` (`handle_wifi`) | `src/modules/render.js:1575` (`render`) |
| `wifi-wifi6-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3432` (`handle_wifi`) | `src/modules/wifi.js:2360` (`toggleWifi6Accel`) |
| `wifi-wps-pbc` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2273` (`handle_wifi`) | `src/modules/wifi.js:2003` (`triggerWpsPbc`) |
| `wifi-wps-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2241` (`handle_wifi`) | `src/modules/wifi.js:1979` (`toggleWps`) |
| `wireguard-autostart-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2045` (`handle_vpn`) | `src/modules/vpn.js:1081` (`wireguardCard`) |
| `wireguard-client-access-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2060` (`handle_vpn`) | `src/modules/vpn.js:553` (`showWireGuardClientModal`) |
| `wireguard-client-conf-get` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2063` (`handle_vpn`) | `src/modules/vpn.js:456` (`showWireGuardClientModal`) |
| `wireguard-client-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2072` (`handle_vpn`) | `src/modules/vpn.js:725` (`showWireGuardClientModal`) |
| `wireguard-client-import` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2057` (`handle_vpn`) | `src/modules/vpn.js:932` (`showWireGuardClientModal`) |
| `wireguard-client-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2066` (`handle_vpn`) | `src/modules/vpn.js:454` (`showWireGuardClientModal`) |
| `wireguard-client-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2069` (`handle_vpn`) | `src/modules/vpn.js:689` (`showWireGuardClientModal`) |
| `wireguard-disable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2042` (`handle_vpn`) | `src/modules/vpn.js:180` (`disableWireguard`) |
| `wireguard-enable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2039` (`handle_vpn`) | `src/modules/vpn.js:161` (`enableWireguard`) |
| `wireguard-peer-add` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2048` (`handle_vpn`) | `src/modules/vpn.js:330` (`showWireGuardModal`) |
| `wireguard-peer-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2051` (`handle_vpn`) | `src/modules/vpn.js:402` (`showWireGuardModal`) |
| `wireguard-peer-qr` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2054` (`handle_vpn`) | `src/modules/vpn.js:382` (`showWireGuardModal`) |
| `wireguard-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2033` (`handle_vpn`) | `src/modules/vpn.js:253` (`showWireGuardModal`) |
| `wol-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/storage_wol.sh:829` (`handle_storage_wol`) | `src/modules/storage_wol.js:1003` (`refreshWolCardSummary`)<br>`src/modules/storage_wol.js:1091` (`openWolModal`) |
| `wol-target-save` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:861` (`handle_storage_wol`) | `src/modules/devices.js:1962` (`configureDevice`)<br>`src/modules/storage_wol.js:1173` (`openWolModal`) |
| `wol-wake` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:832` (`handle_storage_wol`) | `src/modules/storage_wol.js:1068` (`triggerWolWake`) |
| `zerotier-autostart-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2030` (`handle_vpn`) | `src/modules/vpn.js:113` (`zerotierCard`) |
| `zerotier-disable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2013` (`handle_vpn`) | `src/modules/vpn.js:24` (`disableZerotier`) |
| `zerotier-enable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2010` (`handle_vpn`) | `src/modules/vpn.js:6` (`enableZerotier`) |
| `zerotier-join` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2024` (`handle_vpn`) | `src/modules/vpn.js:48` (`joinZerotier`) |
| `zerotier-leave` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2027` (`handle_vpn`) | `src/modules/vpn.js:64` (`leaveZerotier`) |
| `zram-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2130` (`handle_system`) | `src/modules/doctor_perf.js:22` (`showHighRamZramConfirmModal`)<br>`src/modules/doctor_perf.js:60` (`showLowEndMipsZramConfirmModal`)<br>`src/modules/doctor_perf.js:1151` (`systemPerfCard`) |

---

## 3. Índice Cirúrgico de Funções Backend (`root/usr/lib/ark/**/*.sh`)

### `root/usr/lib/ark/common.sh` (3825 linhas, 145 funções)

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
| `ark_language()` | `412–436` | 25L |
| `installed()` | `439–498` | 60L |
| `hidden()` | `500–502` | 3L |
| `_ark_init_status_running()` | `504–511` | 8L |
| `running()` | `513–528` | 16L |
| `ark_is_init_enabled()` | `530–540` | 11L |
| `ark_clear_feature_user_disabled()` | `544–561` | 18L |
| `ark_feature_policy_drifted()` | `563–673` | 111L |
| `ark_get_drifted_features()` | `675–687` | 13L |
| `ark_ensure_adguardhome_circuit_breaker()` | `689–716` | 28L |
| `_ark_feature_init_scripts()` | `718–732` | 15L |
| `ark_check_post_upgrade_drift()` | `734–760` | 27L |
| `ark_post_upgrade_hygiene()` | `762–824` | 63L |
| `ark_current_version()` | `827–835` | 9L |
| `ark_update_repo()` | `837–839` | 3L |
| `normalize_version()` | `841–843` | 3L |
| `ark_acquire_lock()` | `846–862` | 17L |
| `ark_release_lock()` | `864–879` | 16L |
| `ez_backup()` | `881–923` | 43L |
| `_ark_local_port_5335_listening()` | `925–933` | 9L |
| `detect_dns_blocker()` | `935–967` | 33L |
| `ark_calculate_rps_mask()` | `969–992` | 24L |
| `ark_sqm_owns_device()` | `994–1006` | 13L |
| `ark_cake_memlimit()` | `1008–1011` | 4L |
| `ark_upnp_is_legacy_iptables()` | `1015–1042` | 28L |
| `ark_upnp_is_legacy_nftables_on_fw3()` | `1044–1065` | 22L |
| `ark_migrate_upnp_variant()` | `1067–1144` | 78L |
| `ark_sanitize_upnp_config()` | `1146–1190` | 45L |
| `_ark_nat_uci()` | `1193–1199` | 7L |
| `ark_wan_ipv4_get()` | `1202–1211` | 10L |
| `ark_classify_ipv4_scope()` | `1214–1243` | 30L |
| `ark_has_einat_ebpf()` | `1245–1252` | 8L |
| `ark_einat_active()` | `1254–1260` | 7L |
| `ark_has_fw4_fullcone_support()` | `1262–1289` | 28L |
| `ark_has_fw3_fullcone_support()` | `1291–1300` | 10L |
| `ark_nat_detect_capabilities()` | `1303–1435` | 133L |
| `ark_fw4_reload_preserving_upnp()` | `1438–1453` | 16L |
| `ark_optimize_nat_endpoint_independent()` | `1459–1499` | 41L |
| `ark_sync_clat_p2p_routes()` | `1504–1549` | 46L |
| `ark_graceful_pppoe_teardown()` | `1553–1579` | 27L |
| `ark_safe_storage_reboot()` | `1585–1679` | 95L |
| `ark_harden_transmission_config()` | `1682–1737` | 56L |
| `ark_cleanup_dhcpv6_orphans()` | `1740–1757` | 18L |
| `ark_sanitize_wan6_config()` | `1760–1818` | 59L |
| `ark_rfc9096_odhcpd_ok()` | `1820–1829` | 10L |
| `ark_sync_rfc9096_odhcpd()` | `1831–1840` | 10L |
| `ark_sanitize_lan_ipv6()` | `1843–1914` | 72L |
| `ark_ipv6_expand_prefix64()` | `1917–1947` | 31L |
| `ark_has_active_device_limits()` | `1949–1963` | 15L |
| `ark_ipv6_prefix_hygiene()` | `1966–2116` | 151L |
| `ark_auto_enable_factory_wifi()` | `2120–2154` | 35L |
| `ark_dev_supports_mtu()` | `2157–2188` | 32L |
| `_ark_set_single_device_mtu()` | `2192–2270` | 79L |
| `ark_ensure_phys_device_mtu()` | `2272–2305` | 34L |
| `ark_ensure_wan_mtu_fix()` | `2308–2328` | 21L |
| `ark_probe_path_mtu()` | `2332–2402` | 71L |
| `ark_get_min_wan_mtu()` | `2405–2474` | 70L |
| `ark_optimal_wg_mtu()` | `2480–2504` | 25L |
| `ark_sync_lan_ipv6_ra_mtu()` | `2508–2545` | 38L |
| `ark_ensure_phys_device_mac()` | `2550–2655` | 106L |
| `ez_get()` | `2663–2663` | 1L |
| `ez_set()` | `2665–2665` | 1L |
| `cleanup_backup()` | `2667–2680` | 14L |
| `ark_kill_package_fetchers()` | `2682–2687` | 6L |
| `ark_run_limited()` | `2689–2708` | 20L |
| `guest_l3_device()` | `2710–2715` | 6L |
| `active_wan_networks()` | `2717–2723` | 7L |
| `ark_wan_base_phys_dev()` | `2726–2749` | 24L |
| `ark_has_ppe_offload()` | `2752–2768` | 17L |
| `sqm_device_for_network()` | `2770–2784` | 15L |
| `find_dhcp_host()` | `2786–2795` | 10L |
| `sanitize_dhcp_hostnames()` | `2797–2810` | 14L |
| `apply_lan_dhcp_dns()` | `2812–2824` | 13L |
| `same_managed_subnet()` | `2826–2854` | 29L |
| `sync_adguard_ipv6()` | `2856–2908` | 53L |
| `firewall_wan_zone_section()` | `2910–2914` | 5L |
| `firewall_zone_has_network()` | `2916–2919` | 4L |
| `lan_bridge_section()` | `2921–2923` | 3L |
| `lan_bridge_port_count()` | `2925–2929` | 5L |
| `find_switch_vlan()` | `2931–2943` | 13L |
| `swconfig_remove_port_from_vlan()` | `2945–2958` | 14L |
| `swconfig_add_port_to_vlan()` | `2960–2981` | 22L |
| `ark_board_switch_role_ports()` | `2984–3000` | 17L |
| `ark_board_switch_wan_port()` | `3002–3019` | 18L |
| `ark_board_switch_cpu_tag()` | `3021–3029` | 9L |
| `ark_board_uses_legacy_ifname()` | `3031–3041` | 11L |
| `swconfig_port_num()` | `3043–3058` | 16L |
| `bridge_has_port()` | `3060–3063` | 4L |
| `add_lan_port()` | `3065–3079` | 15L |
| `remove_lan_port()` | `3081–3091` | 11L |
| `configure_uhttpd_listeners()` | `3093–3102` | 10L |
| `zerotier_ram_compress()` | `3104–3155` | 52L |
| `get_primary_wan_dev()` | `3157–3183` | 27L |
| `get_active_online_wan_dev()` | `3185–3225` | 41L |
| `get_internet_led_sysfs()` | `3227–3258` | 32L |
| `get_internet_alert_led_sysfs()` | `3260–3272` | 13L |
| `ark_has_qsdk_ecm()` | `3277–3287` | 11L |
| `ark_qsdk_ecm_owns_offload()` | `3291–3293` | 3L |
| `ark_has_doh_proxy()` | `3296–3303` | 8L |
| `ark_sync_doh_proxy()` | `3309–3460` | 152L |
| `ark_is_readonly_action()` | `3466–3508` | 43L |
| `ark_try_lock_dir()` | `3511–3552` | 42L |
| `ark_mutation_lock_is_held()` | `3554–3575` | 22L |
| `ark_acquire_mutation_lock()` | `3577–3600` | 24L |
| `ark_release_mutation_lock()` | `3602–3618` | 17L |
| `ark_invalidate_caches()` | `3620–3631` | 12L |
| `ark_restore_mutation_trap()` | `3633–3640` | 8L |
| `ark_tls_ca_available()` | `3650–3664` | 15L |
| `ark_tls_verify_ready()` | `3667–3676` | 10L |
| `ark_wget_tls()` | `3679–3685` | 7L |
| `ark_curl_tls()` | `3687–3693` | 7L |
| `ark_uclient_tls()` | `3695–3701` | 7L |
| `ark_fw_runtime_dir()` | `3704–3716` | 13L |
| `ark_http_download_strict()` | `3719–3776` | 58L |
| `ark_http_get_strict()` | `3779–3815` | 37L |
| `ark_jool_instance_running()` | `3818–3823` | 6L |

### `root/usr/lib/ark/dhcp_fingerprint.sh` (65 linhas, 1 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_dhcp_fp_run()` | `8–63` | 56L |

### `root/usr/lib/ark/fw3-resync.sh` (37 linhas, 2 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_fw3_safe_file()` | `10–19` | 10L |
| `_ark_fw3_resync_run()` | `21–35` | 15L |

### `root/usr/lib/ark/fw4-upnp-resync.sh` (108 linhas, 3 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_fw4_upnp_resync_hook()` | `6–40` | 35L |
| `ark_fw4_gaming_ports_resync_hook()` | `42–69` | 28L |
| `ark_fw4_doctor_auto_hook()` | `71–104` | 34L |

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

### `root/usr/lib/ark/modules/adblock.sh` (1998 linhas, 22 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_adblock_pass_file()` | `13–15` | 3L |
| `_adblock_write_pass()` | `17–26` | 10L |
| `_adblock_read_pass()` | `28–40` | 13L |
| `_adblock_basic_auth_b64()` | `42–53` | 12L |
| `adblock_status_json()` | `55–276` | 222L |
| `_adblock_dnsmasq_supports_null_hash()` | `278–306` | 29L |
| `adblock_apply_rules()` | `308–527` | 220L |
| `adblock_apply_blacklist()` | `529–531` | 3L |
| `adblock_sync_blacklist()` | `533–699` | 167L |
| `adblock_sync_whitelist()` | `701–891` | 191L |
| `sync_dns_intercept()` | `893–961` | 69L |
| `_adblock_http_bind_ip()` | `963–972` | 10L |
| `_adblock_yaml_path()` | `974–990` | 17L |
| `adblock_configure()` | `992–1268` | 277L |
| `adblock_mark_enabled()` | `1270–1276` | 7L |
| `adblock_enable()` | `1278–1611` | 334L |
| `adblock_restore_dns()` | `1613–1728` | 116L |
| `adblock_disable()` | `1730–1798` | 69L |
| `adblock_uninstall()` | `1800–1855` | 56L |
| `adblock_toggle()` | `1857–1868` | 12L |
| `adblock_sso_login()` | `1870–1937` | 68L |
| `handle_adblock()` | `1939–1994` | 56L |

### `root/usr/lib/ark/modules/devices.sh` (2612 linhas, 22 funções)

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
| `device_apply_parental()` | `1311–1639` | 329L |
| `can_install_speedtest_flash()` | `1641–1656` | 16L |
| `speedtest_storage_json()` | `1658–1673` | 16L |
| `prepare_speedtest()` | `1675–1726` | 52L |
| `satellite_sync_master_leases_if_needed()` | `1728–1776` | 49L |
| `get_device_fingerprints_raw()` | `1778–1825` | 48L |
| `get_device_fingerprints()` | `1827–1850` | 24L |
| `setup_dhcp_fingerprint_hook()` | `1852–1884` | 33L |
| `handle_devices()` | `1886–2612` | 727L |

### `root/usr/lib/ark/modules/doctor.sh` (3546 linhas, 11 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_doc_uci()` | `26–32` | 7L |
| `_doc_has_token()` | `34–41` | 8L |
| `_doc_disable_offload_with_snapshot()` | `43–78` | 36L |
| `_doc_rfc9096_ok()` | `80–89` | 10L |
| `_doc_rfc9096_sync()` | `91–102` | 12L |
| `_ark_dns_probe_local_port()` | `104–117` | 14L |
| `ark_doctor_audit()` | `119–3354` | 3236L |
| `doctor_get_status()` | `3356–3370` | 15L |
| `doctor_get_log()` | `3372–3385` | 14L |
| `doctor_release_lock()` | `3387–3398` | 12L |
| `handle_doctor()` | `3400–3541` | 142L |

### `root/usr/lib/ark/modules/ezsetup.sh` (3320 linhas, 51 funções)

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
| `_ark_jffs2_headroom_restore()` | `681–691` | 11L |
| `ark_install_package_file()` | `693–922` | 230L |
| `ark_http_get()` | `924–929` | 6L |
| `ark_http_download()` | `931–937` | 7L |
| `ark_latest_release()` | `939–955` | 17L |
| `ark_latest_changelog()` | `957–969` | 13L |
| `ark_github_fetch_release_meta()` | `971–983` | 13L |
| `ark_github_release_asset_api_url()` | `985–1020` | 36L |
| `ark_github_download_release_asset()` | `1024–1065` | 42L |
| `ark_update_json()` | `1067–1115` | 49L |
| `ark_operation_profile()` | `1117–1117` | 1L |
| `apply_operation_profile()` | `1119–1215` | 97L |
| `ez_progress()` | `1217–1217` | 1L |
| `ez_json()` | `1219–1316` | 98L |
| `ez_resolve_qca_ap_section()` | `1318–1333` | 16L |
| `ez_apply_wifi_iface()` | `1335–1380` | 46L |
| `ez_is_legacy_network_schema()` | `1382–1398` | 17L |
| `ez_apply_guest_network()` | `1400–1476` | 77L |
| `ez_apply_guest_limit()` | `1478–1493` | 16L |
| `ez_resolve_wan_netdev()` | `1495–1522` | 28L |
| `feature_json()` | `1524–1772` | 249L |
| `handle_ezsetup()` | `1774–3320` | 1547L |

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

### `root/usr/lib/ark/modules/network.sh` (3092 linhas, 12 funções)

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
| `handle_network()` | `625–3092` | 2468L |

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

### `root/usr/lib/ark/modules/sqm.sh` (3061 linhas, 55 funções)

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
| `_ark_valid_margin_pct()` | `1424–1429` | 6L |
| `ark_valid_margin_mode()` | `1431–1449` | 19L |
| `ark_sqm_calc_rate_with_margin()` | `1451–1491` | 41L |
| `ark_wan_sqm_sync_from_plan()` | `1493–1557` | 65L |
| `ark_wan_plan_sync_from_sqm()` | `1559–1581` | 23L |
| `apply_guest_tc_limit()` | `1583–1616` | 34L |
| `ark_sqm_save_offload_state()` | `1618–1670` | 53L |
| `sync_sqm_flow_offload()` | `1672–1755` | 84L |
| `ark_sqm_purge_dev_runtime()` | `1757–1774` | 18L |
| `ark_sync_lan_selective_offload()` | `1776–1843` | 68L |
| `ark_sqm_autorate_toggle()` | `1845–1863` | 19L |
| `ark_sqm_autorate_step()` | `1865–2087` | 223L |
| `ark_sqm_autorate_status()` | `2089–2104` | 16L |
| `ark_sqm_verify_device()` | `2106–2129` | 24L |
| `ark_sqm_verify_queues()` | `2131–2158` | 28L |
| `ark_sqm_sync_memory_limits()` | `2160–2188` | 29L |
| `get_sqm_resource_plan()` | `2190–2202` | 13L |
| `ark_sqm_restart_checked()` | `2204–2209` | 6L |
| `ark_sqm_select_engine()` | `2211–2258` | 48L |
| `ark_sqm_set_cake_ingress_mode()` | `2260–2307` | 48L |
| `ark_sqm_disable_stale_queues()` | `2309–2317` | 9L |
| `ark_sqm_sync_feature_state()` | `2319–2327` | 9L |
| `handle_sqm()` | `2329–3061` | 733L |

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

### `src/modules/adblock.js` (866 linhas, 6 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.adblockCard()` | `3–173` | 171L |
| `this._setAdguardSessionCookie()` | `174–180` | 7L |
| `this.openAdguardWithSSO()` | `181–205` | 25L |
| `this.openAdguardSSOModal()` | `206–277` | 72L |
| `this.openAdguardUninstallModal()` | `278–372` | 95L |
| `this.openAdblockSetupModal()` | `373–866` | 494L |

### `src/modules/devices.js` (2027 linhas, 10 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.renderDevices()` | `3–915` | 913L |
| `this.sortDevices()` | `916–931` | 16L |
| `this.setDeviceSort()` | `932–950` | 19L |
| `this.toggleDeviceSortDirection()` | `951–963` | 13L |
| `this.quickReserveSecondary()` | `964–979` | 16L |
| `this.quickReserveIot()` | `980–1015` | 36L |
| `this.updateSecondaryBanner()` | `1016–1080` | 65L |
| `this.flushStaleLeases()` | `1081–1113` | 33L |
| `this.togglePassword()` | `1114–1114` | 1L |
| `this.configureDevice()` | `1115–2027` | 913L |

### `src/modules/doctor_perf.js` (1741 linhas, 8 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.showHighRamZramConfirmModal()` | `3–54` | 52L |
| `this.showLowEndMipsZramConfirmModal()` | `55–89` | 35L |
| `this.openDnsTurboModal()` | `90–529` | 440L |
| `this.openNetworkCapacityModal()` | `530–740` | 211L |
| `this.systemPerfCard()` | `741–1485` | 745L |
| `this.showDoctorModal()` | `1486–1680` | 195L |
| `this.runDoctorAudit()` | `1681–1709` | 29L |
| `this.runDoctorFix()` | `1710–1741` | 32L |

### `src/modules/ezsetup.js` (884 linhas, 4 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.loadEzSetup()` | `3–5` | 3L |
| `this.ezField()` | `6–8` | 3L |
| `this.showEzSetup()` | `9–834` | 826L |
| `this.showArkCleanup()` | `835–884` | 50L |

### `src/modules/lifecycle.js` (1197 linhas, 26 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this._resolveEffectiveLang()` | `5–15` | 11L |
| `this.fetchCapabilities()` | `16–136` | 121L |
| `this.feature()` | `137–142` | 6L |
| `this.themeColor()` | `143–147` | 5L |
| `this.applyAppearance()` | `148–162` | 15L |
| `this.triggerImmediateRefresh()` | `163–192` | 30L |
| `this.switchProfile()` | `193–235` | 43L |
| `this.applyBrand()` | `236–240` | 5L |
| `this.load()` | `241–251` | 11L |
| `this._isDevicesPanelVisible()` | `252–256` | 5L |
| `this._isWifiPanelVisible()` | `257–261` | 5L |
| `this._getIdleMs()` | `262–265` | 4L |
| `this._stopLifecycleTimers()` | `266–273` | 8L |
| `this.fetchData()` | `274–495` | 222L |
| `this.fetchDataTimed()` | `496–506` | 11L |
| `this.calculateRates()` | `507–550` | 44L |
| `this.deviceRates()` | `551–631` | 81L |
| `this.devicesExpanded()` | `632–635` | 4L |
| `this.isEconomicHardware()` | `636–649` | 14L |
| `this.adaptiveRefreshSeconds()` | `650–662` | 13L |
| `this.updateRefreshSummary()` | `663–683` | 21L |
| `this.scheduleAdaptiveRefresh()` | `684–720` | 37L |
| `this.update()` | `721–1054` | 334L |
| `this.updateClockAndDate()` | `1055–1087` | 33L |
| `this.startClockTicker()` | `1088–1095` | 8L |
| `this.updateDoctorStatus()` | `1096–1197` | 102L |

### `src/modules/netwatch.js` (2818 linhas, 29 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this._netwatchParseTargets()` | `3–17` | 15L |
| `this._netwatchSerializeTargets()` | `18–27` | 10L |
| `this._netwatchFmtSec()` | `28–37` | 10L |
| `this._netwatchVerdictMeta()` | `38–60` | 23L |
| `this._netwatchComputeAppProfiles()` | `61–164` | 104L |
| `this._netwatchAnalyzeDrops()` | `165–245` | 81L |
| `this._netwatchIsAggregated()` | `246–249` | 4L |
| `this._netwatchLossColor()` | `250–255` | 6L |
| `this._netwatchFmtClock()` | `256–263` | 8L |
| `this._netwatchAnalyzeCadence()` | `264–334` | 71L |
| `this._netwatchGetLoupeRange()` | `335–366` | 32L |
| `this._netwatchRenderTimelineSvg()` | `367–753` | 387L |
| `this._netwatchRenderChartSvg()` | `754–1425` | 672L |
| `this._netwatchSyncLiveTimer()` | `1426–1445` | 20L |
| `this._netwatchRenderDashboardState()` | `1446–1691` | 246L |
| `this.refreshNetwatchSummary()` | `1692–1723` | 32L |
| `this._netwatchToggleMonitoring()` | `1724–1761` | 38L |
| `this._netwatchProbeOnce()` | `1762–1778` | 17L |
| `this._netwatchCopyIspReport()` | `1779–1809` | 31L |
| `this._netwatchParseCsvLine()` | `1810–1838` | 29L |
| `this._netwatchFmtDateTime()` | `1839–1847` | 9L |
| `this._netwatchXmlEsc()` | `1848–1856` | 9L |
| `this._netwatchUtf8Bytes()` | `1857–1875` | 19L |
| `this._netwatchZipStore()` | `1876–1960` | 85L |
| `this._netwatchBuildXlsx()` | `1961–2341` | 381L |
| `this._netwatchExportCsv()` | `2342–2374` | 33L |
| `this.openNetwatchConfigModal()` | `2375–2534` | 160L |
| `this.openNetwatchFullModal()` | `2535–2564` | 30L |
| `this.netwatchCard()` | `2565–2818` | 254L |

### `src/modules/network.js` (3196 linhas, 21 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.updateWan()` | `3–101` | 99L |
| `this.updateLan()` | `102–114` | 13L |
| `this.updateMwanMode()` | `115–236` | 122L |
| `this.updateHistory()` | `237–265` | 29L |
| `this.setMwanMode()` | `266–288` | 23L |
| `this.toggleMwan3()` | `289–357` | 69L |
| `this.toggleIgmp()` | `358–406` | 49L |
| `this.isGamerSqmEnabled()` | `407–417` | 11L |
| `this.syncGamerSqmUi()` | `418–478` | 61L |
| `this._executeGamerSqmToggle()` | `479–533` | 55L |
| `this.setGamerSqmState()` | `534–617` | 84L |
| `this.toggleSqm()` | `618–622` | 5L |
| `this.selectSqmEngine()` | `623–690` | 68L |
| `this.toggleWaveformAplus()` | `691–724` | 34L |
| `this.toggleGamingPorts()` | `725–760` | 36L |
| `this.togglePacketSteering()` | `761–794` | 34L |
| `this._buildMarginControlBar()` | `795–1090` | 296L |
| `this.editSqmLimits()` | `1091–1904` | 814L |
| `this.editWan()` | `1905–2715` | 811L |
| `this.showPppoeLogsModal()` | `2716–2879` | 164L |
| `this.showLatencyTargetModal()` | `2880–3196` | 317L |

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

### `src/modules/render.js` (3787 linhas, 16 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.render()` | `3–2310` | 2308L |
| `this.renderMwanRulesSection()` | `2311–2478` | 168L |
| `this.renderV2DoctorStrip()` | `2479–2509` | 31L |
| `this.renderV2QuickStatusStrip()` | `2510–2539` | 30L |
| `this.renderV2SwitchPortsCard()` | `2540–2558` | 19L |
| `this.renderV2CategoryTabs()` | `2559–2595` | 37L |
| `this.toggleV2MobileSidebar()` | `2596–2604` | 9L |
| `this.switchV2Panel()` | `2605–2697` | 93L |
| `this.renderV2CockpitStatusOverview()` | `2698–2769` | 72L |
| `this.setupV2CockpitLayout()` | `2770–3080` | 311L |
| `this.renderPluginLifecycleBar()` | `3081–3162` | 82L |
| `this.applyFeatureVisibilityAndLifecycle()` | `3163–3286` | 124L |
| `this.renderV2LuciDrawer()` | `3287–3405` | 119L |
| `this.toggleV2LuciDrawer()` | `3406–3422` | 17L |
| `this.filterV2LuciDrawer()` | `3423–3434` | 12L |
| `this.updateV2CockpitStatus()` | `3435–3787` | 353L |

### `src/modules/speedify.js` (570 linhas, 14 métodos)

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
| `this.uninstallSpeedify()` | `188–264` | 77L |
| `this.speedifyCard()` | `265–570` | 306L |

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

### `src/modules/starlink.js` (795 linhas, 14 métodos)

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
| `this.readStarlinkTelemetry()` | `771–795` | 25L |

### `src/modules/storage_wol.js` (1310 linhas, 9 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.ksmbdCard()` | `8–119` | 112L |
| `this.refreshKsmbdCardSummary()` | `120–182` | 63L |
| `this.openKsmbdFormatConfirmModal()` | `183–326` | 144L |
| `this.openKsmbdWanWarningModal()` | `327–361` | 35L |
| `this.openKsmbdModal()` | `362–914` | 553L |
| `this.wolCard()` | `915–1000` | 86L |
| `this.refreshWolCardSummary()` | `1001–1059` | 59L |
| `this.triggerWolWake()` | `1060–1084` | 25L |
| `this.openWolModal()` | `1085–1310` | 226L |

### `src/modules/system.js` (3834 linhas, 56 métodos)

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
| `this.runNatStunProbe()` | `1214–1243` | 30L |
| `this.upnpCard()` | `1244–1616` | 373L |
| `this.updateUpnpStatus()` | `1617–1778` | 162L |
| `this.saveUpnpSettings()` | `1779–1851` | 73L |
| `this.deleteUpnpLease()` | `1852–1861` | 10L |
| `this.clearUpnpLeases()` | `1862–1875` | 14L |
| `this.restartUpnpDaemon()` | `1876–1898` | 23L |
| `this.dmzCard()` | `1899–1985` | 87L |
| `this.updateDmzStatus()` | `1986–2071` | 86L |
| `this.showDmzModal()` | `2072–2342` | 271L |
| `this.showThermalModal()` | `2343–2385` | 43L |
| `this.showNetworkModeModal()` | `2386–2721` | 336L |
| `this.showNetworkModeConfirmation()` | `2722–2836` | 115L |
| `this.showHardwareModal()` | `2837–3045` | 209L |
| `this.showFeatureCenter()` | `3046–3444` | 399L |
| `this.refreshFeatureCenterRows()` | `3445–3469` | 25L |
| `this.isDevMode()` | `3470–3475` | 6L |
| `this.isShowUninstalledMenus()` | `3476–3481` | 6L |
| `this.toggleDevMode()` | `3482–3517` | 36L |
| `this.toggleShowUninstalledMenus()` | `3518–3549` | 32L |
| `this.confirmFeatureChange()` | `3550–3574` | 25L |
| `this.refreshChangedFeatureCard()` | `3575–3589` | 15L |
| `this.runFeatureMutation()` | `3590–3606` | 17L |
| `this.toggleFeatureState()` | `3607–3641` | 35L |
| `this.removeFeature()` | `3642–3671` | 30L |
| `this.showNtpModal()` | `3672–3834` | 163L |

### `src/modules/vpn.js` (1141 linhas, 11 métodos)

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
| `this.showWireGuardModal()` | `249–449` | 201L |
| `this.showWireGuardClientModal()` | `450–988` | 539L |
| `this.wireguardCard()` | `989–1141` | 153L |

### `src/modules/wifi.js` (3784 linhas, 34 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.updateWifi()` | `3–150` | 148L |
| `this.currentWifiChannels()` | `151–167` | 17L |
| `this.changeWifiPassword()` | `168–198` | 31L |
| `this.showAddWifiModal()` | `199–311` | 113L |
| `this.toggleWifiNetwork()` | `312–347` | 36L |
| `this._executeWifiToggle()` | `348–379` | 32L |
| `this.editWifiNetwork()` | `380–1059` | 680L |
| `this.showManualChannelsModal()` | `1060–1343` | 284L |
| `this.analyzeChannels()` | `1344–1384` | 41L |
| `this.toggleAutoChannels()` | `1385–1392` | 8L |
| `this.changeChannels()` | `1393–1415` | 23L |
| `this.optimizeIot()` | `1416–1445` | 30L |
| `this.optimizeDfs()` | `1446–1475` | 30L |
| `this.changeWifiWidth()` | `1476–1689` | 214L |
| `this.showTxPowerModal()` | `1690–1860` | 171L |
| `this.changeCountry()` | `1861–1972` | 112L |
| `this.toggleWps()` | `1973–1998` | 26L |
| `this.triggerWpsPbc()` | `1999–2029` | 31L |
| `this.toggleRoaming()` | `2030–2051` | 22L |
| `this.toggleUsteer()` | `2052–2096` | 45L |
| `this.ensureRoamRebindSection()` | `2097–2190` | 94L |
| `this.updateRoamRebindUI()` | `2191–2281` | 91L |
| `this.toggleRoamRebind()` | `2282–2308` | 27L |
| `this.triggerRoamRebind()` | `2309–2331` | 23L |
| `this.resetRoamRebindQuarantine()` | `2332–2354` | 23L |
| `this.toggleWifi6Accel()` | `2355–2378` | 24L |
| `this.toggleWifiMlo()` | `2379–2401` | 23L |
| `this.confirmMultiRouterAction()` | `2402–2453` | 52L |
| `this.toggleTxBalance()` | `2454–2481` | 28L |
| `this._applyTxBalance()` | `2482–2502` | 21L |
| `this.showMeshModal()` | `2503–2631` | 129L |
| `this.updateWifiEnhancerUI()` | `2632–2674` | 43L |
| `this.showWifiEnhancerModal()` | `2675–2854` | 180L |
| `this.showSatelliteWizardModal()` | `2855–3784` | 930L |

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

