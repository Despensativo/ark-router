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
| `adblock-blacklist-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:2421` (`handle_adblock`) | `src/modules/adblock.js:652` (`openAdblockSetupModal`) |
| `adblock-sso-login` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:2399` (`handle_adblock`) | `src/modules/adblock.js:194` (`openAdguardWithSSO`)<br>`src/modules/adblock.js:228` (`openAdguardSSOModal`) |
| `adblock-uninstall` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:2438` (`handle_adblock`) | `src/modules/adblock.js:302` (`openAdguardUninstallModal`) |
| `adblock-whitelist-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:2424` (`handle_adblock`) | `src/modules/adblock.js:710` (`openAdblockSetupModal`) |
| `appearance` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3259` (`handle_ezsetup`) | `src/modules/system.js:74` (`setAppearance`) |
| `asu-check-toggle` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2534` (`handle_system`) | `src/modules/system.js:694` (`selfUpdatePanel`) |
| `autowan-can-convert-wan` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2308` (`handle_network`) | `src/modules/render.js:679` (`render`) |
| `autowan-policy-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2274` (`handle_network`) | `src/modules/network.js:274` (`setMwanMode`)<br>`src/modules/render.js:843` (`render`) |
| `autowan-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2120` (`handle_network`) | `src/modules/render.js:750` (`render`)<br>`src/modules/render.js:803` (`render`) |
| `autowan-wan-to-lan` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2311` (`handle_network`) | `src/modules/render.js:660` (`render`)<br>`src/modules/render.js:717` (`render`) |
| `cleanup-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3652` (`handle_ezsetup`) | `src/modules/ezsetup.js:966` (`showArkCleanup`) |
| `cleanup-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3649` (`handle_ezsetup`) | `src/modules/ezsetup.js:943` (`showArkCleanup`) |
| `cluster-reconnect` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2708` (`handle_rrm`) | `src/modules/rrm.js:192` (`reconnectRrmCluster`)<br>`src/modules/rrm.js:194` (`reconnectRrmCluster`) |
| `country` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2041` (`handle_ezsetup`) | `src/modules/wifi.js:2080` (`changeCountry`) |
| `device-fingerprints` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2329` (`handle_devices`) | `src/modules/lifecycle.js:399` (`fetchData`) |
| `device-reserve-quick` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2727` (`handle_devices`) | `src/modules/devices.js:971` (`quickReserveIot`) |
| `device-reserve-secondary` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2663` (`handle_devices`) | `src/modules/devices.js:946` (`quickReserveSecondary`) |
| `device-stations` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:3223` (`handle_devices`) | `src/modules/lifecycle.js:400` (`fetchData`) |
| `device-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2765` (`handle_devices`) | `src/modules/devices.js:1104` (`configureDevice`) |
| `dmz-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2357` (`handle_system`) | `src/modules/system.js:2005` (`dmzCard`)<br>`src/modules/system.js:2130` (`updateDmzStatus`)<br>`src/modules/system.js:2377` (`showDmzModal`)<br>`src/modules/system.js:2408` (`showDmzModal`) |
| `dmz-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2354` (`handle_system`) | `src/modules/system.js:2075` (`updateDmzStatus`)<br>`src/modules/system.js:2166` (`showDmzModal`) |
| `dns-turbo-benchmark` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2448` (`handle_system`) | `src/modules/doctor_perf.js:278` (`openDnsTurboModal`)<br>`src/modules/doctor_perf.js:341` (`openDnsTurboModal`) |
| `dns-turbo-doh` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2443` (`handle_system`) | `src/modules/doctor_perf.js:391` (`openDnsTurboModal`) |
| `dns-turbo-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2435` (`handle_system`) | `src/modules/doctor_perf.js:93` (`openDnsTurboModal`) |
| `doctor-fix` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/doctor.sh:3823` (`handle_doctor`) | `src/modules/doctor_perf.js:1735` (`runDoctorFix`) |
| `doctor-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3815` (`handle_doctor`) | `src/modules/doctor_perf.js:1636` (`showDoctorModal`) |
| `doctor-run` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3819` (`handle_doctor`) | `src/modules/doctor_perf.js:1704` (`runDoctorAudit`) |
| `doctor-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3811` (`handle_doctor`) | `src/modules/lifecycle.js:538` (`fetchData`) |
| `ez-setup-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2144` (`handle_ezsetup`) | `src/modules/ezsetup.js:755` (`showEzSetup`) |
| `ez-setup-install-modules` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2528` (`handle_ezsetup`) | `src/modules/ezsetup.js:801` (`showEzSetup`) |
| `ez-setup-reset` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2013` (`handle_ezsetup`) | `src/modules/ezsetup.js:827` (`showEzSetup`) |
| `ez-setup-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2010` (`handle_ezsetup`) | `src/modules/ezsetup.js:4` (`loadEzSetup`) |
| `fast-targets` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2475` (`handle_system`) | `src/modules/speedtest.js:171` (`showEmbedSpeedtest`) |
| `feature-dev-mode` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3287` (`handle_ezsetup`) | `src/modules/system.js:3647` (`toggleDevMode`) |
| `feature-install` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3324` (`handle_ezsetup`) | `src/modules/network.js:341` (`toggleMwan3`)<br>`src/modules/system.js:1028` (`installFeature`) |
| `feature-install-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3535` (`handle_ezsetup`) | `src/modules/system.js:88` (`loadFeatureInstallLog`) |
| `feature-install-missing` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3539` (`handle_ezsetup`) | `src/modules/system.js:982` (`installMissingFeatures`) |
| `feature-install-missing-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3637` (`handle_ezsetup`) | `src/modules/system.js:960` (`loadMissingInstallLog`) |
| `feature-install-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3518` (`handle_ezsetup`) | `src/modules/system.js:785` (`pollFeatureInstall`) |
| `feature-menu-policy` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3302` (`handle_ezsetup`) | `src/modules/system.js:3683` (`toggleShowUninstalledMenus`) |
| `features` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2600` (`handle_ezsetup`) | `src/modules/lifecycle.js:90` (`fetchCapabilities`) |
| `flush-stale-leases` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:3220` (`handle_devices`) | `src/modules/devices.js:1074` (`flushStaleLeases`) |
| `https-redirect` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2517` (`handle_system`) | `src/modules/system.js:78` (`changeHttpsRedirect`) |
| `ipv6-disable-full` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3558` (`handle_network`) | `src/modules/network_modals.js:928` (`disableIpv6Full`) |
| `ipv6-mode-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3547` (`handle_network`) | `src/modules/network_modals.js:1042` (`showIpv6Modal`)<br>`src/modules/render.js:3971` (`applyIpv6Mode`) |
| `ipv6-relay-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3551` (`handle_network`) | `src/modules/network_modals.js:1168` (`showIpv6Modal`) |
| `ipv6-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:3544` (`handle_network`) | `src/modules/network_modals.js:960` (`showIpv6Modal`) |
| `irqbalance-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:3018` (`handle_sqm`) | `src/modules/doctor_perf.js:1045` (`systemPerfCard`)<br>`src/modules/doctor_perf.js:1072` (`systemPerfCard`) |
| `kernel-ota-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/kernel_ota.sh:585` (`handle_kernel_ota`) | `src/modules/kernel_ota.js:366` (`pollKernelOta`) |
| `kernel-ota-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/kernel_ota.sh:582` (`handle_kernel_ota`) | `src/modules/kernel_ota.js:365` (`pollKernelOta`) |
| `ksmbd-control` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:810` (`handle_storage_wol`) | `src/modules/storage_wol.js:78` (`ksmbdCard`)<br>`src/modules/storage_wol.js:472` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:488` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:504` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:521` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:552` (`openKsmbdModal`) |
| `ksmbd-disk-action` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:1072` (`handle_storage_wol`) | `src/modules/storage_wol.js:309` (`openKsmbdFormatConfirmModal`)<br>`src/modules/storage_wol.js:597` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:612` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:628` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:649` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:684` (`openKsmbdModal`) |
| `ksmbd-interface-access` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:940` (`handle_storage_wol`) | `src/modules/storage_wol.js:727` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:742` (`openKsmbdModal`) |
| `ksmbd-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/storage_wol.sh:807` (`handle_storage_wol`) | `src/modules/storage_wol.js:190` (`refreshKsmbdCardSummary`)<br>`src/modules/storage_wol.js:410` (`openKsmbdModal`) |
| `ksmbd-user-action` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:980` (`handle_storage_wol`) | `src/modules/storage_wol.js:806` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:821` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:884` (`openKsmbdModal`) |
| `lan-igmp-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1628` (`handle_network`) | `src/modules/network.js:365` (`toggleIgmp`) |
| `lan-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:1625` (`handle_network`) | `src/modules/lifecycle.js:386` (`fetchData`) |
| `language` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2029` (`handle_ezsetup`) | `src/modules/system.js:15` (`setDashboardLanguage`) |
| `manual-update-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3145` (`handle_ezsetup`) | `src/modules/system.js:656` (`startManualPackageUpload`) |
| `mwan` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1795` (`handle_network`) | `src/modules/network.js:271` (`setMwanMode`) |
| `mwan-rule-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1962` (`handle_network`) | `src/modules/network_modals.js:1443` (`deleteMwanRule`) |
| `mwan-rule-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1975` (`handle_network`) | `src/modules/network_modals.js:1462` (`toggleMwanRule`) |
| `mwan-status-fast` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:811` (`handle_network`) | `src/modules/lifecycle.js:358` (`fetchData`) |
| `mwan-torrent-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2007` (`handle_network`) | `src/modules/network_modals.js:1490` (`toggleMwanTorrentPreset`)<br>`src/modules/network_modals.js:1677` (`showMwanTorrentModal`) |
| `mwan3-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2113` (`handle_network`) | `src/modules/network.js:316` (`toggleMwan3`) |
| `nat-fullcone-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2420` (`handle_system`) | `src/modules/system.js:1263` (`setNatFullconeMode`) |
| `nat-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2417` (`handle_system`) | `src/modules/system.js:1168` (`updateNatStatus`) |
| `nat-stun-probe` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2424` (`handle_system`) | `src/modules/system.js:1276` (`runNatStunProbe`) |
| `netwatch-clear` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2473` (`handle_netwatch`) | `src/modules/netwatch.js:2777` (`netwatchCard`) |
| `netwatch-config-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2456` (`handle_netwatch`) | `src/modules/netwatch.js:2676` (`netwatchCard`)<br>`src/modules/netwatch.js:2705` (`netwatchCard`) |
| `netwatch-export` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2476` (`handle_netwatch`) | `src/modules/netwatch.js:2392` (`_netwatchExportCsv`) |
| `netwatch-history` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2453` (`handle_netwatch`) | `src/modules/netwatch.js:1745` (`refreshNetwatchSummary`) |
| `netwatch-probe-once` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2465` (`handle_netwatch`) | `src/modules/netwatch.js:1806` (`_netwatchProbeOnce`) |
| `netwatch-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2459` (`handle_netwatch`) | `src/modules/netwatch.js:1790` (`_netwatchToggleMonitoring`) |
| `netwatch-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/netwatch.sh:2450` (`handle_netwatch`) | `src/modules/netwatch.js:1742` (`refreshNetwatchSummary`) |
| `netwatch-stop` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2462` (`handle_netwatch`) | `src/modules/netwatch.js:1765` (`_netwatchToggleMonitoring`) |
| `network-capacity-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2452` (`handle_system`) | `src/modules/doctor_perf.js:540` (`openNetworkCapacityModal`) |
| `ntp-configure-smart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2613` (`handle_system`) | `src/modules/system.js:3967` (`showNtpModal`) |
| `ntp-intercept-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2616` (`handle_system`) | `src/modules/system.js:3893` (`showNtpModal`) |
| `ntp-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2607` (`handle_system`) | `src/modules/system.js:3840` (`showNtpModal`) |
| `ntp-sync-browser` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2610` (`handle_system`) | `src/modules/system.js:3948` (`showNtpModal`) |
| `ping-target-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3499` (`handle_network`) | `src/modules/network.js:3647` (`showLatencyTargetModal`) |
| `pppoe-profile-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3370` (`handle_network`) | `src/modules/network.js:2646` (`editWan`) |
| `pppoe-profiles-list` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:3262` (`handle_network`) | `src/modules/network.js:2316` (`editWan`) |
| `profile` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2027` (`handle_ezsetup`) | `src/modules/lifecycle.js:276` (`switchProfile`) |
| `reboot-confirm` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:3207` (`handle_devices`) | `src/modules/system.js:1083` (`showRebootConfirmation`) |
| `reboot-prepare` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:3198` (`handle_devices`) | `src/modules/system.js:1077` (`requestReboot`) |
| `rrm-11k-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2710` (`handle_rrm`) | `src/modules/rrm_adv.js:249` (`toggleRrm11k`) |
| `rrm-adv-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/rrm.sh:2710` (`handle_rrm`) | `src/modules/rrm_adv.js:206` (`updateRrmAdvUI`) |
| `rrm-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2706` (`handle_rrm`) | `src/modules/rrm.js:206` (`applyRrmPlan`) |
| `rrm-ftsae-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2710` (`handle_rrm`) | `src/modules/rrm_adv.js:240` (`syncRrmFtSae`) |
| `rrm-ftsae-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2710` (`handle_rrm`) | `src/modules/rrm_adv.js:237` (`toggleRrmFtSae`) |
| `rrm-punct-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2710` (`handle_rrm`) | `src/modules/rrm_adv.js:245` (`saveRrmPuncturing`) |
| `rrm-simulate` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2705` (`handle_rrm`) | `src/modules/rrm.js:251` (`openRrmSimulateModal`) |
| `rrm-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/rrm.sh:2703` (`handle_rrm`) | `src/modules/rrm.js:152` (`updateRrmUI`) |
| `self-update-check` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2940` (`handle_ezsetup`) | `src/modules/system.js:530` (`checkBackgroundUpdate`) |
| `self-update-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2969` (`handle_ezsetup`) | `src/modules/system.js:237` (`pollSelfUpdate`) |
| `self-update-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2966` (`handle_ezsetup`) | `src/modules/system.js:193` (`pollSelfUpdate`) |
| `speedify` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1636` (`handle_speedify`) | `src/modules/speedify.js:191` (`speedifyCommand`) |
| `speedify-adapter-priority` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1499` (`handle_speedify`) | `src/modules/speedify.js:231` (`saveSpeedifyAdapterPriority`) |
| `speedify-adapter-rate` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1508` (`handle_speedify`) | `src/modules/speedify.js:234` (`saveSpeedifyAdapterRate`) |
| `speedify-autostart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1617` (`handle_speedify`) | `src/modules/speedify.js:68` (`toggleSpeedifyAutostart`) |
| `speedify-bypass-master` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1487` (`handle_speedify`) | `src/modules/speedify.js:217` (`toggleSpeedifyBypassMaster`) |
| `speedify-bypass-service` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1477` (`handle_speedify`) | `src/modules/speedify.js:198` (`toggleSpeedifyBypass`) |
| `speedify-install-mode` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1580` (`handle_speedify`) | `src/modules/speedify.js:24` (`installSpeedifyMode`)<br>`src/modules/speedify.js:152` (`toggleSpeedifyPower`) |
| `speedify-pairing` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1630` (`handle_speedify`) | `src/modules/speedify.js:35` (`pairSpeedify`) |
| `speedify-power` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1621` (`handle_speedify`) | `src/modules/speedify.js:168` (`toggleSpeedifyPower`)<br>`src/modules/speedify.js:480` (`speedifyCard`) |
| `speedify-power-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/speedify.sh:1524` (`handle_speedify`) | `src/modules/speedify.js:79` (`pollSpeedifyPower`) |
| `speedify-prepare` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1613` (`handle_speedify`) | `src/modules/speedify.js:9` (`prepareSpeedifyWans`)<br>`src/modules/speedify.js:150` (`toggleSpeedifyPower`) |
| `speedify-save-config` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1610` (`handle_speedify`) | `src/modules/speedify.js:29` (`saveSpeedifyConfig`) |
| `speedify-uninstall` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1624` (`handle_speedify`) | `src/modules/speedify.js:248` (`uninstallSpeedify`) |
| `speedify-user` | 🟢 Read-Only | `root/usr/lib/ark/modules/speedify.sh:1633` (`handle_speedify`) | `src/modules/speedify.js:50` (`checkSpeedifyUser`) |
| `speedtest-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2594` (`handle_devices`) | `src/modules/speedtest.js:519` (`applySpeedtestSuggestion`) |
| `speedtest-result` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2583` (`handle_devices`) | `src/modules/speedtest.js:494` (`loadSpeedtestResult`) |
| `speedtest-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2339` (`handle_devices`) | `src/modules/speedtest.js:445` (`runSpeedtest`) |
| `speedtest-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2576` (`handle_devices`) | `src/modules/speedtest.js:485` (`pollSpeedtest`) |
| `sqm-engine-select` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:3006` (`handle_sqm`) | `src/modules/network.js:652` (`selectSqmEngine`) |
| `sqm-gaming-ports` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:3125` (`handle_sqm`) | `src/modules/network.js:753` (`toggleGamingPorts`) |
| `sqm-packet-steering` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:3149` (`handle_sqm`) | `src/modules/network.js:787` (`togglePacketSteering`) |
| `sqm-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2898` (`handle_sqm`) | `src/modules/lifecycle.js:280` (`switchProfile`)<br>`src/modules/network.js:494` (`_executeGamerSqmToggle`) |
| `sqm-waveform-aplus` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:3039` (`handle_sqm`) | `src/modules/network.js:717` (`toggleWaveformAplus`) |
| `starlink-active-wan-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:328` (`handle_starlink`) | `src/modules/starlink.js:64` (`starlinkCard`) |
| `starlink-always-show-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:378` (`handle_starlink`) | `src/modules/starlink.js:166` (`toggleStarlinkAlwaysShow`) |
| `starlink-public-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:331` (`handle_starlink`) | `src/modules/starlink.js:152` (`toggleStarlinkPublic`) |
| `starlink-telemetry` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:314` (`handle_starlink`) | `src/modules/starlink.js:891` (`readStarlinkTelemetry`) |
| `starlink-telemetry-flush` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:592` (`handle_starlink`) | `src/modules/starlink.js:326` (`flushStarlinkTelemetryRam`) |
| `starlink-telemetry-send-test` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:542` (`handle_starlink`) | `src/modules/starlink.js:263` (`triggerStarlinkTestEmail`) |
| `starlink-telemetry-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:342` (`handle_starlink`) | `src/modules/starlink.js:336` (`updateStarlinkTelemetryStatusBadge`) |
| `starlink-telemetry-test-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:584` (`handle_starlink`) | `src/modules/starlink.js:302` (`pollStarlinkTestEmail`) |
| `starlink-telemetry-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:349` (`handle_starlink`) | `src/modules/starlink.js:839` (`renderStarlinkTelemetrySection`) |
| `system-hardware-auto-tune` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2575` (`handle_system`) | `src/modules/doctor_perf.js:901` (`systemPerfCard`)<br>`src/modules/system.js:3122` (`showHardwareModal`) |
| `system-hardware-info` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2572` (`handle_system`) | `src/modules/lifecycle.js:397` (`fetchData`) |
| `system-hardware-sqm-audit` | 🟢 Read-Only | `root/usr/lib/ark/modules/sqm.sh:3855` (`handle_sqm`) | `src/modules/network.js:1129` (`editSqmLimits`) |
| `system-memory-purge` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2462` (`handle_system`) | `src/modules/doctor_perf.js:854` (`systemPerfCard`) |
| `system-network-mode-get` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2527` (`handle_network`) | `src/modules/system.js:2485` (`showNetworkModeModal`) |
| `system-perf-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2338` (`handle_system`) | `src/modules/lifecycle.js:388` (`fetchData`) |
| `system-processes-telemetry` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2459` (`handle_system`) | `src/modules/system.js:3156` (`showHardwareModal`) |
| `system-storage-purge` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2466` (`handle_system`) | `src/modules/doctor_perf.js:876` (`systemPerfCard`)<br>`src/modules/system.js:391` (`showUpdateConfirmModal`) |
| `theme` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3656` (`handle_ezsetup`) | `src/modules/system.js:1062` (`useTheme`) |
| `title` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3219` (`handle_ezsetup`) | `src/modules/system.js:71` (`setDashboardTitle`) |
| `upnp-clear-leases` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2410` (`handle_system`) | `src/modules/system.js:1952` (`clearUpnpLeases`) |
| `upnp-delete-lease` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2406` (`handle_system`) | `src/modules/system.js:1940` (`deleteUpnpLease`) |
| `upnp-restart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2413` (`handle_system`) | `src/modules/system.js:1969` (`restartUpnpDaemon`) |
| `upnp-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2361` (`handle_system`) | `src/modules/system.js:1690` (`updateUpnpStatus`) |
| `upnp-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2364` (`handle_system`) | `src/modules/doctor_perf.js:1263` (`systemPerfCard`) |
| `wan-optimize-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2550` (`handle_network`) | `src/modules/network_modals.js:5` (`showWanOptimizationsModal`) |
| `wan-probe-mtu` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2537` (`handle_network`) | `src/modules/network_modals.js:198` (`showWanOptimizationsModal`) |
| `wan-save` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:814` (`handle_network`) | `src/modules/network.js:3073` (`editWan`) |
| `wifi` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1217` (`handle_wifi`) | `src/modules/wifi.js:233` (`changeWifiPassword`) |
| `wifi-add` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1583` (`handle_wifi`) | `src/modules/wifi.js:344` (`showAddWifiModal`) |
| `wifi-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1670` (`handle_wifi`) | `src/modules/wifi.js:1029` (`editWifiNetwork`) |
| `wifi-dfs-optimize` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2229` (`handle_wifi`) | `src/modules/render.js:1783` (`render`)<br>`src/modules/wifi.js:1578` (`optimizeDfs`) |
| `wifi-enhancer-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:3760` (`handle_wifi`) | `src/modules/wifi.js:2783` (`updateWifiEnhancerUI`)<br>`src/modules/wifi.js:2836` (`showWifiEnhancerModal`)<br>`src/modules/wifi.js:2940` (`showWifiEnhancerModal`) |
| `wifi-enhancer-upgrade` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3763` (`handle_wifi`) | `src/modules/wifi.js:2932` (`showWifiEnhancerModal`) |
| `wifi-iot-optimize` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2114` (`handle_wifi`) | `src/modules/render.js:1733` (`render`)<br>`src/modules/wifi.js:1548` (`optimizeIot`) |
| `wifi-mesh-pair-open` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2692` (`handle_wifi`) | `src/modules/wifi.js:2696` (`showMeshModal`) |
| `wifi-mesh-satellite-discover` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:2814` (`handle_wifi`) | `src/modules/wifi.js:3019` (`showSatelliteWizardModal`) |
| `wifi-mesh-satellite-revert` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3339` (`handle_wifi`) | `src/modules/wifi.js:3837` (`showSatelliteWizardModal`) |
| `wifi-mesh-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2753` (`handle_wifi`) | `src/modules/wifi.js:2727` (`showMeshModal`)<br>`src/modules/wifi.js:2758` (`showMeshModal`) |
| `wifi-mlo-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3775` (`handle_wifi`) | `src/modules/wifi.js:2514` (`toggleWifiMlo`) |
| `wifi-roam-rebind-reset` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3857` (`handle_wifi`) | `src/modules/wifi.js:2468` (`resetRoamRebindQuarantine`) |
| `wifi-roam-rebind-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:3781` (`handle_wifi`) | `src/modules/wifi.js:2331` (`updateRoamRebindUI`) |
| `wifi-roam-rebind-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3809` (`handle_wifi`) | `src/modules/wifi.js:2420` (`toggleRoamRebind`) |
| `wifi-roam-rebind-trigger` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3841` (`handle_wifi`) | `src/modules/wifi.js:2445` (`triggerRoamRebind`) |
| `wifi-roaming-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2513` (`handle_wifi`) | `src/modules/wifi.js:2158` (`toggleRoaming`) |
| `wifi-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1237` (`handle_wifi`) | `src/modules/wifi.js:403` (`_executeWifiToggle`) |
| `wifi-txbalance-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2679` (`handle_wifi`) | `src/modules/wifi.js:2616` (`_applyTxBalance`) |
| `wifi-usteer-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2569` (`handle_wifi`) | `src/modules/wifi.js:2183` (`toggleUsteer`) |
| `wifi-wed-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2313` (`handle_wifi`) | `src/modules/render.js:1635` (`render`) |
| `wifi-wifi6-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3539` (`handle_wifi`) | `src/modules/wifi.js:2490` (`toggleWifi6Accel`) |
| `wifi-wps-pbc` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2451` (`handle_wifi`) | `src/modules/wifi.js:2123` (`triggerWpsPbc`) |
| `wifi-wps-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2419` (`handle_wifi`) | `src/modules/wifi.js:2099` (`toggleWps`) |
| `wireguard-autostart-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2531` (`handle_vpn`) | `src/modules/vpn.js:1157` (`wireguardCard`) |
| `wireguard-client-access-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2546` (`handle_vpn`) | `src/modules/vpn.js:596` (`showWireGuardClientModal`) |
| `wireguard-client-conf-get` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2552` (`handle_vpn`) | `src/modules/vpn.js:479` (`showWireGuardClientModal`) |
| `wireguard-client-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2561` (`handle_vpn`) | `src/modules/vpn.js:800` (`showWireGuardClientModal`) |
| `wireguard-client-import` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2543` (`handle_vpn`) | `src/modules/vpn.js:1009` (`showWireGuardClientModal`) |
| `wireguard-client-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2555` (`handle_vpn`) | `src/modules/vpn.js:477` (`showWireGuardClientModal`) |
| `wireguard-client-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2558` (`handle_vpn`) | `src/modules/vpn.js:764` (`showWireGuardClientModal`) |
| `wireguard-disable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2528` (`handle_vpn`) | `src/modules/vpn.js:181` (`disableWireguard`) |
| `wireguard-enable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2525` (`handle_vpn`) | `src/modules/vpn.js:162` (`enableWireguard`) |
| `wireguard-peer-add` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2534` (`handle_vpn`) | `src/modules/vpn.js:353` (`showWireGuardModal`) |
| `wireguard-peer-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2537` (`handle_vpn`) | `src/modules/vpn.js:425` (`showWireGuardModal`) |
| `wireguard-peer-qr` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2540` (`handle_vpn`) | `src/modules/vpn.js:405` (`showWireGuardModal`) |
| `wireguard-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2519` (`handle_vpn`) | `src/modules/vpn.js:262` (`showWireGuardModal`) |
| `wol-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/storage_wol.sh:1331` (`handle_storage_wol`) | `src/modules/storage_wol.js:1117` (`refreshWolCardSummary`)<br>`src/modules/storage_wol.js:1155` (`openWolModal`) |
| `wol-target-save` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:1372` (`handle_storage_wol`) | `src/modules/devices.js:1362` (`configureDevice`)<br>`src/modules/devices.js:2028` (`configureDevice`)<br>`src/modules/storage_wol.js:1241` (`openWolModal`) |
| `wol-wake` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:1334` (`handle_storage_wol`) | `src/modules/storage_wol.js:1132` (`triggerWolWake`) |
| `zerotier-autostart-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2516` (`handle_vpn`) | `src/modules/vpn.js:114` (`zerotierCard`) |
| `zerotier-disable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2499` (`handle_vpn`) | `src/modules/vpn.js:24` (`disableZerotier`) |
| `zerotier-enable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2496` (`handle_vpn`) | `src/modules/vpn.js:6` (`enableZerotier`) |
| `zerotier-join` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2510` (`handle_vpn`) | `src/modules/vpn.js:48` (`joinZerotier`) |
| `zerotier-leave` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2513` (`handle_vpn`) | `src/modules/vpn.js:65` (`leaveZerotier`) |
| `zram-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2431` (`handle_system`) | `src/modules/doctor_perf.js:22` (`showHighRamZramConfirmModal`)<br>`src/modules/doctor_perf.js:60` (`showLowEndMipsZramConfirmModal`)<br>`src/modules/doctor_perf.js:1198` (`systemPerfCard`) |

---

## 3. Índice Cirúrgico de Funções Backend (`root/usr/lib/ark/**/*.sh`)

### `root/usr/lib/ark/common.sh` (3976 linhas, 161 funções)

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
| `ark_ensure_working_distfeeds()` | `225–275` | 51L |
| `ark_has_fw4()` | `277–279` | 3L |
| `ark_has_nftables()` | `281–283` | 3L |
| `ark_firewall_engine()` | `285–291` | 7L |
| `is_fw4()` | `293–295` | 3L |
| `is_fw3()` | `297–299` | 3L |
| `is_swconfig()` | `301–303` | 3L |
| `ark_cpu_cores()` | `305–314` | 10L |
| `ark_has_native_hw_queues()` | `316–339` | 24L |
| `ark_is_hub_mode()` | `341–347` | 7L |
| `ark_is_satellite_or_ap()` | `349–364` | 16L |
| `ark_ap_uplink_dev()` | `366–386` | 21L |
| `ark_language()` | `388–415` | 28L |
| `installed()` | `418–479` | 62L |
| `hidden()` | `481–483` | 3L |
| `_ark_init_status_running()` | `485–492` | 8L |
| `running()` | `494–509` | 16L |
| `ark_is_init_enabled()` | `511–521` | 11L |
| `ark_clear_feature_user_disabled()` | `525–542` | 18L |
| `ark_feature_policy_drifted()` | `544–653` | 110L |
| `ark_get_drifted_features()` | `655–667` | 13L |
| `ark_ensure_adguardhome_circuit_breaker()` | `669–696` | 28L |
| `_ark_feature_init_scripts()` | `698–712` | 15L |
| `ark_check_post_upgrade_drift()` | `714–740` | 27L |
| `ark_post_upgrade_hygiene()` | `742–804` | 63L |
| `ark_current_version()` | `807–815` | 9L |
| `ark_update_repo()` | `817–819` | 3L |
| `normalize_version()` | `821–823` | 3L |
| `ark_acquire_lock()` | `826–842` | 17L |
| `ark_release_lock()` | `844–859` | 16L |
| `ez_backup()` | `861–903` | 43L |
| `_ark_local_port_5335_listening()` | `905–913` | 9L |
| `detect_dns_blocker()` | `915–947` | 33L |
| `ark_calculate_rps_mask()` | `949–972` | 24L |
| `ark_sqm_owns_device()` | `974–986` | 13L |
| `ark_cake_memlimit()` | `988–991` | 4L |
| `ark_upnp_is_legacy_iptables()` | `995–1022` | 28L |
| `ark_upnp_is_legacy_nftables_on_fw3()` | `1024–1045` | 22L |
| `ark_migrate_upnp_variant()` | `1047–1123` | 77L |
| `ark_sanitize_upnp_config()` | `1125–1158` | 34L |
| `_ark_nat_uci()` | `1161–1167` | 7L |
| `ark_wan_ipv4_get()` | `1170–1179` | 10L |
| `ark_classify_ipv4_scope()` | `1182–1211` | 30L |
| `ark_has_einat_ebpf()` | `1213–1220` | 8L |
| `ark_einat_active()` | `1222–1228` | 7L |
| `ark_has_fw4_fullcone_support()` | `1230–1257` | 28L |
| `ark_has_fw3_fullcone_support()` | `1259–1268` | 10L |
| `ark_nat_detect_capabilities()` | `1271–1392` | 122L |
| `ark_fw4_reload_preserving_upnp()` | `1395–1410` | 16L |
| `ark_optimize_nat_endpoint_independent()` | `1416–1454` | 39L |
| `ark_sync_clat_p2p_routes()` | `1459–1500` | 42L |
| `ark_graceful_pppoe_teardown()` | `1504–1530` | 27L |
| `ark_safe_storage_reboot()` | `1536–1632` | 97L |
| `ark_harden_transmission_config()` | `1635–1680` | 46L |
| `ark_cleanup_dhcpv6_orphans()` | `1683–1700` | 18L |
| `ark_sanitize_wan6_config()` | `1703–1775` | 73L |
| `ark_rfc9096_odhcpd_ok()` | `1777–1786` | 10L |
| `ark_sync_rfc9096_odhcpd()` | `1788–1797` | 10L |
| `ark_sanitize_lan_ipv6()` | `1800–1867` | 68L |
| `ark_ipv6_expand_prefix64()` | `1870–1900` | 31L |
| `ark_has_active_device_limits()` | `1902–1916` | 15L |
| `ark_ipv6_prefix_hygiene()` | `1919–2072` | 154L |
| `ark_auto_enable_factory_wifi()` | `2076–2105` | 30L |
| `ark_dev_supports_mtu()` | `2108–2139` | 32L |
| `_ark_set_single_device_mtu()` | `2143–2214` | 72L |
| `ark_ensure_phys_device_mtu()` | `2216–2245` | 30L |
| `ark_ensure_wan_mtu_fix()` | `2248–2268` | 21L |
| `ark_probe_path_mtu()` | `2272–2337` | 66L |
| `ark_get_min_wan_mtu()` | `2338–2390` | 53L |
| `ark_optimal_wg_mtu()` | `2391–2407` | 17L |
| `ark_sync_lan_ipv6_ra_mtu()` | `2408–2445` | 38L |
| `ark_ensure_phys_device_mac()` | `2450–2547` | 98L |
| `ez_get()` | `2555–2555` | 1L |
| `ez_set()` | `2557–2557` | 1L |
| `cleanup_backup()` | `2559–2572` | 14L |
| `ark_kill_package_fetchers()` | `2574–2579` | 6L |
| `ark_run_limited()` | `2581–2600` | 20L |
| `guest_l3_device()` | `2602–2607` | 6L |
| `active_wan_networks()` | `2609–2627` | 19L |
| `ark_wan_base_phys_dev()` | `2630–2653` | 24L |
| `ark_has_ppe_offload()` | `2656–2672` | 17L |
| `sqm_device_for_network()` | `2674–2715` | 42L |
| `find_dhcp_host()` | `2717–2726` | 10L |
| `sanitize_dhcp_hostnames()` | `2728–2741` | 14L |
| `apply_lan_dhcp_dns()` | `2743–2755` | 13L |
| `same_managed_subnet()` | `2757–2785` | 29L |
| `sync_adguard_ipv6()` | `2787–2834` | 48L |
| `firewall_wan_zone_section()` | `2836–2840` | 5L |
| `firewall_zone_has_network()` | `2842–2845` | 4L |
| `lan_bridge_section()` | `2847–2849` | 3L |
| `lan_bridge_port_count()` | `2851–2855` | 5L |
| `find_switch_vlan()` | `2857–2869` | 13L |
| `swconfig_remove_port_from_vlan()` | `2871–2884` | 14L |
| `swconfig_add_port_to_vlan()` | `2886–2907` | 22L |
| `ark_board_switch_role_ports()` | `2910–2926` | 17L |
| `ark_board_switch_wan_port()` | `2928–2945` | 18L |
| `ark_board_switch_cpu_tag()` | `2947–2955` | 9L |
| `ark_board_uses_legacy_ifname()` | `2957–2967` | 11L |
| `swconfig_port_num()` | `2969–2984` | 16L |
| `bridge_has_port()` | `2986–2989` | 4L |
| `add_lan_port()` | `2991–3005` | 15L |
| `remove_lan_port()` | `3007–3017` | 11L |
| `configure_uhttpd_listeners()` | `3019–3028` | 10L |
| `zerotier_ram_compress()` | `3030–3081` | 52L |
| `get_primary_wan_dev()` | `3083–3109` | 27L |
| `get_active_online_wan_dev()` | `3111–3151` | 41L |
| `get_internet_led_sysfs()` | `3153–3184` | 32L |
| `get_internet_alert_led_sysfs()` | `3186–3198` | 13L |
| `ark_has_qsdk_ecm()` | `3203–3213` | 11L |
| `ark_qsdk_ecm_owns_offload()` | `3217–3219` | 3L |
| `ark_has_doh_proxy()` | `3222–3229` | 8L |
| `ark_sync_doh_proxy()` | `3235–3390` | 156L |
| `ark_is_readonly_action()` | `3396–3438` | 43L |
| `ark_try_lock_dir()` | `3441–3482` | 42L |
| `ark_mutation_lock_is_held()` | `3484–3505` | 22L |
| `ark_acquire_mutation_lock()` | `3507–3527` | 21L |
| `ark_release_mutation_lock()` | `3529–3545` | 17L |
| `ark_invalidate_caches()` | `3547–3558` | 12L |
| `ark_restore_mutation_trap()` | `3560–3567` | 8L |
| `ark_tls_ca_available()` | `3577–3586` | 10L |
| `ark_tls_verify_ready()` | `3588–3595` | 8L |
| `ark_wget_tls()` | `3596–3596` | 1L |
| `ark_curl_tls()` | `3597–3597` | 1L |
| `ark_uclient_tls()` | `3598–3598` | 1L |
| `ark_fw_runtime_dir()` | `3600–3606` | 7L |
| `_ark_http_emit_err()` | `3607–3613` | 7L |
| `_ark_http_check_ready()` | `3614–3628` | 15L |
| `_ark_http_classify_failure()` | `3629–3658` | 30L |
| `_ark_http_should_retry_v4()` | `3659–3664` | 6L |
| `_ark_http_run_wget_like()` | `3665–3694` | 30L |
| `_ark_http_exec_strict()` | `3695–3738` | 44L |
| `ark_http_download_strict()` | `3740–3750` | 11L |
| `ark_http_get_strict()` | `3751–3759` | 9L |
| `ark_jool_instance_running()` | `3761–3765` | 5L |
| `ark_wan_media_normalize()` | `3768–3782` | 15L |
| `ark_wan_get_media()` | `3784–3804` | 21L |
| `_ark_wg_iface_is_default_wan()` | `3806–3817` | 12L |
| `ark_wan_detect_tunnel()` | `3819–3849` | 31L |
| `ark_has_tunnel_wan()` | `3851–3865` | 15L |
| `ark_wan_has_vlan()` | `3867–3891` | 25L |
| `ark_wan_recommended_framing()` | `3893–3916` | 24L |
| `ark_wifi_acs5_channels_for_country()` | `3917–3922` | 6L |
| `ark_wifi_sync_5g_channels_for_country()` | `3923–3948` | 26L |
| `ark_set_igmp_snooping()` | `3949–3975` | 27L |

### `root/usr/lib/ark/dhcp_fingerprint.sh` (90 linhas, 1 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_dhcp_fp_run()` | `8–88` | 81L |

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

### `root/usr/lib/ark/hw-tune.sh` (3132 linhas, 52 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_hw_cpu_bitmask()` | `10–24` | 15L |
| `ark_hw_cpus_to_bitmask()` | `27–55` | 29L |
| `_ark_hw_uci()` | `61–67` | 7L |
| `ark_hw_resolve_phys_dev()` | `70–102` | 33L |
| `ark_hw_list_wan_phys_devs()` | `106–185` | 80L |
| `ark_hw_netdev_rx_queues()` | `188–196` | 9L |
| `ark_hw_netdev_tx_queues()` | `199–207` | 9L |
| `ark_hw_is_pppoe_wan_dev()` | `210–229` | 20L |
| `ark_hw_ccd0_worker_cpus()` | `232–294` | 63L |
| `ark_hw_detect_wifi_active()` | `297–328` | 32L |
| `ark_hw_has_ingress_sqm()` | `335–345` | 11L |
| `_ark_hw_singleq_ingress_slot()` | `348–378` | 31L |
| `_ark_hw_has_singleq_egress_sqm()` | `381–401` | 21L |
| `ark_hw_latency_profile()` | `404–446` | 43L |
| `ark_hw_apply_budget_usecs()` | `450–468` | 19L |
| `ark_hw_apply_gaming_napi_budget()` | `472–494` | 23L |
| `ark_hw_apply_gso_gro_caps()` | `499–528` | 30L |
| `ark_hw_apply_iface_latency()` | `531–576` | 46L |
| `ark_hw_compute_rps_target()` | `583–833` | 251L |
| `_ark_hw_has_pppoe_or_sqm()` | `836–853` | 18L |
| `_ark_hw_is_ap_mode()` | `856–873` | 18L |
| `ark_hw_compute_ram_tier_params()` | `876–935` | 60L |
| `ark_hw_bridger_ensure_uplink()` | `938–955` | 18L |
| `ark_hw_tune_irq_affinity()` | `958–1156` | 199L |
| `ark_hw_max_thermal_mc()` | `1163–1187` | 25L |
| `ark_hw_tune_usb_nic()` | `1190–1216` | 27L |
| `ark_hw_disable_power_saving()` | `1220–1360` | 141L |
| `ark_hw_tune_cpufreq()` | `1363–1432` | 70L |
| `ark_hw_collect_offload_telemetry()` | `1445–1544` | 100L |
| `ark_is_packet_steering_enabled()` | `1547–1559` | 13L |
| `ark_hw_apply_xps_all()` | `1562–1633` | 72L |
| `ark_hw_apply_rps_all()` | `1636–1671` | 36L |
| `ark_hw_sync_pppoe_parent_rxhash()` | `1675–1758` | 84L |
| `ark_sync_packet_steering()` | `1761–1829` | 69L |
| `_ark_write_hybrid_ft_nft()` | `1831–1876` | 46L |
| `_ark_write_egress_wash_nft()` | `1880–1895` | 16L |
| `_ark_clear_egress_wash_tc()` | `1899–1910` | 12L |
| `_ark_sync_egress_wash()` | `1912–1978` | 67L |
| `_ark_write_wifi_tag_nft()` | `1980–1994` | 15L |
| `_ark_sync_wifi_tag()` | `1998–2058` | 61L |
| `ark_sync_hybrid_wifi_cake_rate()` | `2063–2154` | 92L |
| `ark_sqm_hybrid_cutoff_kbps()` | `2157–2209` | 53L |
| `_ark_ensure_fw3_resync_include()` | `2212–2224` | 13L |
| `_ark_sync_hybrid_flow_offload_fw3()` | `2228–2344` | 117L |
| `_ark_sync_priority_devices_fw3()` | `2347–2410` | 64L |
| `_ark_hw_mark_ootb_done()` | `2412–2419` | 8L |
| `_ark_hw_mark_ootb_deferred()` | `2421–2427` | 7L |
| `ark_hw_maybe_enable_ootb_offload()` | `2431–2538` | 108L |
| `ark_sync_hybrid_flow_offload()` | `2541–2846` | 306L |
| `ark_sync_priority_devices_nft()` | `2850–2904` | 55L |
| `_ark_hw_htmode_to_width()` | `2936–2945` | 10L |
| `ark_hw_apply_wifi_aql()` | `2947–3132` | 186L |

### `root/usr/lib/ark/led.sh` (825 linhas, 13 funções)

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
| `ark_led_apply_preset()` | `467–622` | 156L |
| `ark_led_sync_runtime()` | `625–669` | 45L |
| `ark_led_update_wan_status()` | `672–825` | 154L |

### `root/usr/lib/ark/logging.sh` (41 linhas, 5 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_mask_sensitive()` | `8–13` | 6L |
| `ark_log()` | `15–19` | 5L |
| `ark_warn()` | `21–26` | 6L |
| `ark_err()` | `28–33` | 6L |
| `ark_audit()` | `35–41` | 7L |

### `root/usr/lib/ark/modules/adblock.sh` (2454 linhas, 30 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_adblock_pass_file()` | `13–15` | 3L |
| `_adblock_write_pass()` | `17–26` | 10L |
| `_adblock_read_pass()` | `28–40` | 13L |
| `_adblock_basic_auth_b64()` | `42–53` | 12L |
| `_adblock_fix_yaml_perms()` | `55–67` | 13L |
| `_adblock_gen_random_pass()` | `69–81` | 13L |
| `_adblock_gen_bcrypt_hash()` | `83–153` | 71L |
| `_adblock_yaml_read_user_rules()` | `155–200` | 46L |
| `_adblock_yaml_write_user_rules()` | `202–323` | 122L |
| `_adblock_sync_cloud_wl_doh()` | `325–371` | 47L |
| `adblock_status_json()` | `373–594` | 222L |
| `_adblock_dnsmasq_supports_null_hash()` | `596–624` | 29L |
| `adblock_apply_rules()` | `626–790` | 165L |
| `adblock_apply_blacklist()` | `792–794` | 3L |
| `adblock_sync_blacklist()` | `796–842` | 47L |
| `adblock_sync_whitelist()` | `844–890` | 47L |
| `_adblock_fw3_clean_bypass_chains()` | `892–909` | 18L |
| `_adblock_sync_dns_bypass()` | `913–1017` | 105L |
| `sync_dns_intercept()` | `1019–1120` | 102L |
| `_adblock_http_bind_ip()` | `1122–1131` | 10L |
| `_adblock_yaml_path()` | `1133–1149` | 17L |
| `adblock_configure()` | `1151–1520` | 370L |
| `adblock_mark_enabled()` | `1522–1528` | 7L |
| `adblock_enable()` | `1530–1981` | 452L |
| `adblock_restore_dns()` | `1983–2099` | 117L |
| `adblock_disable()` | `2101–2191` | 91L |
| `adblock_uninstall()` | `2193–2281` | 89L |
| `adblock_toggle()` | `2283–2294` | 12L |
| `adblock_sso_login()` | `2296–2393` | 98L |
| `handle_adblock()` | `2395–2450` | 56L |

### `root/usr/lib/ark/modules/devices.sh` (3227 linhas, 25 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `flush_stale_leases()` | `18–207` | 190L |
| `device_get_stations()` | `209–237` | 29L |
| `device_get_stations_raw()` | `239–762` | 524L |
| `speedtest_history_file()` | `764–768` | 5L |
| `speedtest_history_append()` | `770–784` | 15L |
| `speedtest_history_json()` | `786–817` | 32L |
| `speedtest_schedule_weak_cleanup()` | `819–832` | 14L |
| `_st_uptime_s()` | `834–842` | 9L |
| `speedtest_download_fallback_mbps()` | `844–1024` | 181L |
| `speedtest_upload_fallback_mbps()` | `1026–1146` | 121L |
| `device_limits_json()` | `1148–1168` | 21L |
| `_ark_lan_ipv6_gua_prefixes()` | `1170–1191` | 22L |
| `_ark_device_limits_sync_offload()` | `1195–1282` | 88L |
| `_ark_apply_device_limits_fw3()` | `1284–1318` | 35L |
| `apply_device_bandwidth_limits()` | `1494–1650` | 157L |
| `device_apply_parental()` | `1652–2000` | 349L |
| `_ark_sync_dns_intercept_bypass()` | `2003–2034` | 32L |
| `can_install_speedtest_flash()` | `2036–2051` | 16L |
| `speedtest_storage_json()` | `2053–2068` | 16L |
| `prepare_speedtest()` | `2070–2121` | 52L |
| `satellite_sync_master_leases_if_needed()` | `2123–2213` | 91L |
| `get_device_fingerprints_raw()` | `2215–2266` | 52L |
| `get_device_fingerprints()` | `2268–2291` | 24L |
| `setup_dhcp_fingerprint_hook()` | `2293–2325` | 33L |
| `handle_devices()` | `2327–3227` | 901L |

### `root/usr/lib/ark/modules/doctor.sh` (3953 linhas, 11 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_doc_uci()` | `29–35` | 7L |
| `_doc_has_token()` | `37–44` | 8L |
| `_doc_disable_offload_with_snapshot()` | `46–81` | 36L |
| `_doc_rfc9096_ok()` | `83–92` | 10L |
| `_doc_rfc9096_sync()` | `94–105` | 12L |
| `_ark_dns_probe_local_port()` | `107–120` | 14L |
| `ark_doctor_audit()` | `122–3761` | 3640L |
| `doctor_get_status()` | `3763–3777` | 15L |
| `doctor_get_log()` | `3779–3792` | 14L |
| `doctor_release_lock()` | `3794–3805` | 12L |
| `handle_doctor()` | `3807–3948` | 142L |

### `root/usr/lib/ark/modules/ezsetup.sh` (3785 linhas, 55 funções)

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
| `ark_feature_toggle_internal()` | `291–446` | 156L |
| `ark_feature_remove_internal()` | `448–540` | 93L |
| `ark_enforce_saved_feature_policies()` | `542–553` | 12L |
| `version_gt()` | `555–565` | 11L |
| `ark_package_manager()` | `567–572` | 6L |
| `ark_cpu_arch()` | `574–578` | 5L |
| `ark_can_run_aarch64()` | `580–585` | 6L |
| `ark_mem_total_kb()` | `587–591` | 5L |
| `ark_overlay_avail_kb()` | `593–597` | 5L |
| `ark_tmp_avail_kb()` | `599–603` | 5L |
| `ark_best_profile()` | `605–617` | 13L |
| `ark_actual_profile()` | `619–627` | 9L |
| `ark_installed_profile()` | `629–641` | 13L |
| `ark_update_asset_name()` | `643–655` | 13L |
| `_ark_pkg_detect_name()` | `657–679` | 23L |
| `ark_remove_opposite_profile()` | `681–726` | 46L |
| `ark_tar_archive_is_safe()` | `728–742` | 15L |
| `_ark_jffs2_headroom_restore()` | `744–754` | 11L |
| `ark_install_package_file()` | `756–998` | 243L |
| `_ark_json_extract_tag()` | `1000–1011` | 12L |
| `ark_http_get()` | `1013–1018` | 6L |
| `ark_http_download()` | `1020–1026` | 7L |
| `ark_latest_release()` | `1028–1058` | 31L |
| `ark_latest_changelog()` | `1060–1072` | 13L |
| `ark_github_fetch_release_meta()` | `1074–1086` | 13L |
| `ark_github_release_asset_api_url()` | `1088–1123` | 36L |
| `ark_github_download_release_asset()` | `1127–1168` | 42L |
| `ark_update_json()` | `1170–1229` | 60L |
| `ark_operation_profile()` | `1231–1231` | 1L |
| `apply_operation_profile()` | `1233–1356` | 124L |
| `ez_progress()` | `1358–1358` | 1L |
| `ez_default_country()` | `1360–1374` | 15L |
| `ez_normalize_media()` | `1376–1392` | 17L |
| `ez_json()` | `1394–1532` | 139L |
| `ez_resolve_qca_ap_section()` | `1534–1549` | 16L |
| `ez_apply_wifi_iface()` | `1551–1596` | 46L |
| `ez_is_legacy_network_schema()` | `1598–1614` | 17L |
| `ez_apply_guest_network()` | `1616–1692` | 77L |
| `ez_apply_guest_limit()` | `1694–1709` | 16L |
| `ez_resolve_wan_netdev()` | `1711–1738` | 28L |
| `feature_json()` | `1740–2006` | 267L |
| `handle_ezsetup()` | `2008–3785` | 1778L |

### `root/usr/lib/ark/modules/kernel_ota.sh` (659 linhas, 17 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_kota_feed_base()` | `9–12` | 4L |
| `_kota_fetch_file()` | `14–35` | 22L |
| `_kota_json_str()` | `37–48` | 12L |
| `_kota_json_array_from_file()` | `50–63` | 14L |
| `_kota_detect_board()` | `65–97` | 33L |
| `_kota_detect_local_kernel_meta()` | `99–150` | 52L |
| `_kota_list_installed_kmods()` | `152–164` | 13L |
| `_kota_list_world_pkgs()` | `166–176` | 11L |
| `_kota_valid_sysupgrade_name()` | `178–191` | 14L |
| `_kota_detect_qsdk_or_oem()` | `193–202` | 10L |
| `_kota_mtd_firmware_bytes()` | `204–218` | 15L |
| `_kota_branch_prefix()` | `220–223` | 4L |
| `_kota_storage_mb()` | `225–245` | 21L |
| `ark_kernel_ota_check_json()` | `247–406` | 160L |
| `_kota_download_github_bin()` | `408–439` | 32L |
| `_kota_worker_run()` | `441–554` | 114L |
| `handle_kernel_ota()` | `556–659` | 104L |

### `root/usr/lib/ark/modules/netwatch.sh` (2488 linhas, 42 funções)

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
| `_netwatch_clock_ready()` | `131–170` | 40L |
| `_netwatch_sev_rank()` | `172–178` | 7L |
| `_netwatch_is_safe_usb_partition()` | `180–303` | 124L |
| `_netwatch_find_usb_dir()` | `305–335` | 31L |
| `netwatch_detect_storage_tier()` | `337–407` | 71L |
| `_netwatch_valid_host()` | `409–422` | 14L |
| `_netwatch_sanitize_label()` | `424–429` | 6L |
| `_netwatch_validate_targets()` | `431–461` | 31L |
| `_netwatch_resolve_wan()` | `463–534` | 72L |
| `_netwatch_probe_icmp()` | `536–559` | 24L |
| `_netwatch_now_ms()` | `561–587` | 27L |
| `_netwatch_probe_udp()` | `589–758` | 170L |
| `_netwatch_read_wan_counters()` | `760–802` | 43L |
| `_netwatch_sqm_limits_kbps()` | `804–824` | 21L |
| `_netwatch_target_key()` | `826–828` | 3L |
| `_netwatch_update_p95()` | `830–842` | 13L |
| `_netwatch_run_ondrop_trace()` | `844–867` | 24L |
| `_netwatch_append_minute()` | `869–939` | 71L |
| `_netwatch_write_status_json()` | `941–1137` | 197L |
| `netwatch_collect_tick()` | `1142–1743` | 602L |
| `netwatch_flush_persist()` | `1745–1780` | 36L |
| `netwatch_restore_persist()` | `1782–1832` | 51L |
| `_netwatch_daemon_running()` | `1834–1844` | 11L |
| `_netwatch_sync_daemon_ram()` | `1846–1865` | 20L |
| `_netwatch_reconcile_status_running()` | `1867–1884` | 18L |
| `netwatch_status_json()` | `1886–1912` | 27L |
| `netwatch_history_json()` | `1914–2074` | 161L |
| `netwatch_config_set()` | `2076–2199` | 124L |
| `netwatch_start()` | `2201–2247` | 47L |
| `netwatch_stop()` | `2249–2277` | 29L |
| `netwatch_clear()` | `2279–2305` | 27L |
| `netwatch_export_csv()` | `2307–2444` | 138L |
| `handle_netwatch()` | `2446–2488` | 43L |

### `root/usr/lib/ark/modules/network.sh` (3565 linhas, 15 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_check_lan_lockout()` | `20–58` | 39L |
| `_ark_pppoe_profiles_json()` | `60–82` | 23L |
| `_ark_sqm_set_ptm_opt()` | `84–104` | 21L |
| `_ark_apply_sqm_framing_to_section()` | `106–140` | 35L |
| `ark_encode_dhcp_clientid()` | `142–188` | 47L |
| `apply_wan_proto()` | `190–455` | 266L |
| `apply_wan_modem_access()` | `457–517` | 61L |
| `ark_cleanup_wan_vlan_device()` | `521–579` | 59L |
| `bind_uhttpd_to_lan_ip()` | `581–584` | 4L |
| `_ark_write_mwan_pbr_rule()` | `586–606` | 21L |
| `mwan3_toggle()` | `608–661` | 54L |
| `mwan_status_fast()` | `663–735` | 73L |
| `_ark_lan_status_raw()` | `737–788` | 52L |
| `lan_status_fast()` | `790–804` | 15L |
| `handle_network()` | `806–3565` | 2760L |

### `root/usr/lib/ark/modules/network_ipv6_mwan.sh` (2923 linhas, 39 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_net_has_active_wifi_ssid()` | `17–32` | 16L |
| `autowan_can_convert()` | `34–68` | 35L |
| `get_physical_wan_dev()` | `70–109` | 40L |
| `autowan_can_convert_wan_json()` | `111–178` | 68L |
| `system_network_mode_get()` | `180–234` | 55L |
| `_ark_rescue_ip_collides()` | `236–251` | 16L |
| `_ark_pick_safe_rescue_ip()` | `253–269` | 17L |
| `system_network_mode_set()` | `271–728` | 458L |
| `_ark_find_fw_rule_by_name()` | `730–747` | 18L |
| `_ark_ipv6_sync_rfc9096()` | `749–760` | 12L |
| `restore_ipv6_firewall_rules()` | `762–848` | 87L |
| `ark_ensure_ipv6_dhcpv6_client()` | `850–871` | 22L |
| `enable_ipv6_dual_stack()` | `873–1006` | 134L |
| `ark_reconcile_dhcp_v6only_devices()` | `1008–1039` | 32L |
| `ark_has_per_device_ipv6_only()` | `1041–1059` | 19L |
| `ark_sync_ipv6_doh_fastfail()` | `1061–1086` | 26L |
| `_ark_nat64_sync_offload()` | `1088–1130` | 43L |
| `ark_sync_nat64_jool()` | `1132–1186` | 55L |
| `ark_sync_lan_ipv6_dns()` | `1188–1315` | 128L |
| `ark_release_per_device_ipv6_only_dhcp()` | `1317–1350` | 34L |
| `clean_ipv6_selective_firewall()` | `1352–1388` | 37L |
| `sync_ipv6_selective_firewall()` | `1390–1629` | 240L |
| `ark_has_multi_wan()` | `1631–1645` | 15L |
| `sync_nptv6_firewall()` | `1647–1657` | 11L |
| `clean_nptv6_firewall()` | `1659–1665` | 7L |
| `save_pre_clat_state()` | `1667–1687` | 21L |
| `ark_register_cloudflare_warp_v6()` | `1689–1745` | 57L |
| `sync_ipv6_clat_tunnel()` | `1747–1881` | 135L |
| `clean_ipv6_clat_tunnel()` | `1883–1959` | 77L |
| `set_ipv6_mode()` | `1961–2121` | 161L |
| `set_ipv6_relay()` | `2123–2180` | 58L |
| `toggle_ipv6_device()` | `2182–2204` | 23L |
| `get_ipv6_status()` | `2206–2283` | 78L |
| `disable_ipv6_full()` | `2287–2372` | 86L |
| `mwan3_reorder_rules()` | `2374–2430` | 57L |
| `get_configured_ping_track_ips()` | `2432–2470` | 39L |
| `_ark_mwan3_active_wans()` | `2472–2497` | 26L |
| `ensure_mwan3_ark_config()` | `2499–2885` | 387L |
| `mwan3_sync_lifecycle()` | `2887–2922` | 36L |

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

### `root/usr/lib/ark/modules/rrm.sh` (2716 linhas, 73 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_rrm_uci()` | `16–30` | 15L |
| `_ark_rrm_reset_subshell_lock()` | `32–38` | 7L |
| `_ark_rrm_with_mut_lock()` | `40–55` | 16L |
| `_ark_cluster_resolve_master_ip()` | `57–63` | 7L |
| `_ark_rrm_protect_dashboard_cfg()` | `65–72` | 8L |
| `ark_cluster_commit_secret()` | `75–106` | 32L |
| `ark_rrm_normalize_htmode_stepdown()` | `109–132` | 24L |
| `ark_rrm_6g_is_lower_only_country()` | `135–151` | 17L |
| `ark_rrm_6g_psc_pool()` | `154–227` | 74L |
| `ark_rrm_apply_6g_auto()` | `230–270` | 41L |
| `_ark_rrm_parse_txpower_max()` | `273–286` | 14L |
| `ark_rrm_clamp_txpower()` | `289–347` | 59L |
| `ark_wifi_txpower_profile()` | `350–465` | 116L |
| `ark_ap_sanitize_dhcp_lan()` | `468–512` | 45L |
| `ark_ap_restore_dhcp_lan()` | `515–585` | 71L |
| `ark_ap_ensure_log_size()` | `588–614` | 27L |
| `ark_ap_restore_log_size()` | `617–629` | 13L |
| `_ark_cluster_sha256_stdin()` | `636–646` | 11L |
| `_ark_cluster_str_to_hex()` | `649–657` | 9L |
| `_ark_cluster_hex_to_oct()` | `660–678` | 19L |
| `ark_cluster_hmac_sha256()` | `683–743` | 61L |
| `ark_cluster_const_eq()` | `746–772` | 27L |
| `ark_cluster_node_id()` | `775–795` | 21L |
| `ark_cluster_sign_auth_header()` | `798–811` | 14L |
| `_ark_cluster_valid_ip()` | `814–824` | 11L |
| `_ark_rrm_json_get_str()` | `827–858` | 32L |
| `_ark_rrm_json_get_scalar()` | `861–886` | 26L |
| `_ark_cluster_ca_bundle()` | `888–900` | 13L |
| `ark_cluster_save_master_cert()` | `902–918` | 17L |
| `_ark_cluster_fetch_raw()` | `922–957` | 36L |
| `ark_cluster_http_call()` | `961–1035` | 75L |
| `_ark_rrm_radio_by_band()` | `1041–1052` | 12L |
| `_ark_rrm_width_from_htmode()` | `1054–1062` | 9L |
| `_ark_rrm_radio_ap_ifnames()` | `1064–1131` | 68L |
| `_ark_rrm_radio_ifname()` | `1133–1139` | 7L |
| `_ark_rrm_detect_backhaul()` | `1141–1154` | 14L |
| `_ark_cluster_peers_rebuild_locked()` | `1156–1199` | 44L |
| `ark_cluster_peer_upsert()` | `1202–1272` | 71L |
| `ark_cluster_peers_json()` | `1275–1290` | 16L |
| `_ark_rrm_wpad_caps_bool()` | `1292–1298` | 7L |
| `ark_cluster_send_heartbeat()` | `1301–1337` | 37L |
| `_ark_rrm_parse_iwinfo()` | `1344–1355` | 12L |
| `_ark_rrm_parse_stations_and_chd()` | `1358–1391` | 34L |
| `_ark_rrm_local_radios_compact_json()` | `1394–1446` | 53L |
| `ark_rrm_collect_local_telemetry()` | `1450–1553` | 104L |
| `ark_rrm_snap_tx()` | `1560–1581` | 22L |
| `ark_rrm_apply_live_txpower()` | `1585–1656` | 72L |
| `_ark_rrm_csa_center_freq()` | `1659–1685` | 27L |
| `ark_rrm_apply_csa()` | `1689–1775` | 87L |
| `ark_rrm_apply_plan_payload()` | `1778–1862` | 85L |
| `ark_rrm_save_rollback_snapshot()` | `1865–1892` | 28L |
| `_ark_rrm_restore_rollback_snapshot_unlocked()` | `1895–1948` | 54L |
| `ark_rrm_restore_rollback_snapshot()` | `1950–1952` | 3L |
| `_ark_rrm_dfs_cac_in_progress()` | `1955–1969` | 15L |
| `_ark_rrm_any_radio_channel_zero()` | `1972–1989` | 18L |
| `_ark_rrm_rollback_watchdog_loop()` | `1993–2036` | 44L |
| `ark_rrm_schedule_rollback()` | `2040–2064` | 25L |
| `ark_rrm_ack_plan()` | `2067–2092` | 26L |
| `_ark_rrm_sample_net_bytes()` | `2098–2113` | 16L |
| `ark_rrm_quiet_window_tick()` | `2116–2156` | 41L |
| `ark_rrm_posix_fallback_simulate()` | `2159–2271` | 113L |
| `ark_rrm_posix_fallback_apply()` | `2274–2336` | 63L |
| `_ark_rrm_normalize_quiet_hour()` | `2342–2367` | 26L |
| `_ark_rrm_sync_quiet_cron()` | `2369–2399` | 31L |
| `_ark_rrm_detect_role()` | `2401–2412` | 12L |
| `ark_rrm_rpc_status()` | `2415–2461` | 47L |
| `ark_rrm_rpc_config_set()` | `2464–2549` | 86L |
| `_ark_rrm_run_ucode()` | `2552–2574` | 23L |
| `ark_rrm_rpc_simulate()` | `2577–2582` | 6L |
| `ark_rrm_rpc_apply()` | `2585–2616` | 32L |
| `ark_cluster_rpc_reconnect()` | `2621–2690` | 70L |
| `ark_cluster_rpc_peers()` | `2693–2695` | 3L |
| `handle_rrm()` | `2698–2716` | 19L |

### `root/usr/lib/ark/modules/rrm_adv.sh` (941 linhas, 39 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_adv_is_qsdk()` | `18–21` | 4L |
| `_ark_adv_init_cfg()` | `23–27` | 5L |
| `_ark_adv_protect_secrets()` | `29–36` | 8L |
| `_ark_adv_wpad_bin()` | `38–48` | 11L |
| `_ark_adv_bin_strings()` | `50–54` | 5L |
| `_ark_adv_wpad_pkg_full()` | `57–70` | 14L |
| `ark_adv_wpad_caps()` | `73–113` | 41L |
| `_ark_adv_has_blocked_ftsae_driver()` | `115–121` | 7L |
| `_ark_adv_get_hostapd_opts()` | `123–125` | 3L |
| `_ark_adv_replace_hostapd_opts_filtered()` | `127–141` | 15L |
| `_ark_ftsae_ssid_has_isolate()` | `147–159` | 13L |
| `_ark_ftsae_eligible_ifaces()` | `161–179` | 19L |
| `_ark_ftsae_peer_summary()` | `181–198` | 18L |
| `ark_ftsae_probe()` | `200–244` | 45L |
| `ark_ftsae_iface_is_valid()` | `247–259` | 13L |
| `_ark_ftsae_ensure_key()` | `261–280` | 20L |
| `_ark_ftsae_ubus_ifname_for_sec()` | `282–316` | 35L |
| `_ark_ftsae_bssid_for_iface()` | `318–335` | 18L |
| `_ark_ftsae_parse_entries_json()` | `337–353` | 17L |
| `_ark_ftsae_local_entries_lines()` | `355–363` | 9L |
| `_ark_ftsae_entries_lines_to_json()` | `365–377` | 13L |
| `_ark_ftsae_usteer_remote_entries()` | `379–384` | 6L |
| `_ark_ftsae_write_vaps()` | `386–446` | 61L |
| `ark_ftsae_disable()` | `448–479` | 32L |
| `ark_ftsae_sync_cluster()` | `481–507` | 27L |
| `ark_ftsae_apply()` | `509–543` | 35L |
| `ark_ftsae_apply_remote_sync()` | `545–575` | 31L |
| `ark_punct_probe()` | `581–608` | 28L |
| `ark_punct_disable()` | `610–627` | 18L |
| `ark_punct_apply()` | `629–663` | 35L |
| `_ark_afc_country_policy()` | `669–676` | 8L |
| `ark_afc_probe()` | `678–720` | 43L |
| `ark_afc_disable()` | `722–750` | 29L |
| `ark_afc_apply()` | `752–819` | 68L |
| `ark_afc_watchdog()` | `821–838` | 18L |
| `ark_11k_probe()` | `844–860` | 17L |
| `ark_11k_toggle()` | `862–879` | 18L |
| `ark_rrm_adv_doctor_check()` | `885–917` | 33L |
| `handle_rrm_adv()` | `919–941` | 23L |

### `root/usr/lib/ark/modules/speedify.sh` (1658 linhas, 67 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `speedify_invalidate_cache()` | `13–15` | 3L |
| `speedify_has_http_client()` | `17–19` | 3L |
| `speedify_sanitize_uint()` | `21–27` | 7L |
| `speedify_df_col()` | `29–39` | 11L |
| `speedify_sanitize_json_array()` | `41–50` | 10L |
| `speedify_sanitize_json_object()` | `52–61` | 10L |
| `speedify_is_real_external_mount()` | `63–87` | 25L |
| `speedify_external_runtime_exists()` | `89–99` | 11L |
| `speedify_pid_is_speedify()` | `101–107` | 7L |
| `speedify_power_status_write()` | `109–118` | 10L |
| `speedify_power_status_json()` | `120–153` | 34L |
| `speedify_restore_saved_config()` | `155–172` | 18L |
| `speedify_detected_install_mode()` | `174–189` | 16L |
| `speedify_ipk_name()` | `191–207` | 17L |
| `speedify_extract_package()` | `209–231` | 23L |
| `install_speedify_official()` | `233–289` | 57L |
| `speedify_save_config()` | `291–324` | 34L |
| `speedify_loader_path()` | `326–343` | 18L |
| `speedify_library_path()` | `345–352` | 8L |
| `speedify_write_cli_wrapper()` | `354–370` | 17L |
| `speedify_package_url()` | `372–389` | 18L |
| `speedify_fetch_package()` | `391–407` | 17L |
| `speedify_ensure_tun()` | `409–427` | 19L |
| `speedify_tunnel_device()` | `429–433` | 5L |
| `speedify_firewall_zone_section()` | `435–439` | 5L |
| `speedify_firewall_forwarding_exists()` | `441–449` | 9L |
| `speedify_clean_zone_devices()` | `451–458` | 8L |
| `speedify_start_extracted()` | `460–500` | 41L |
| `speedify_install_external()` | `502–545` | 44L |
| `speedify_start_external_saved()` | `547–554` | 8L |
| `speedify_install_ram()` | `556–586` | 31L |
| `speedify_install_auto_safe()` | `588–609` | 22L |
| `speedify_clean_runtime_network()` | `611–660` | 50L |
| `speedify_restore_wans_state()` | `662–700` | 39L |
| `speedify_prepare_runtime_network()` | `702–759` | 58L |
| `speedify_auto_prepare_wan2()` | `761–779` | 19L |
| `speedify_prepare_wans()` | `781–837` | 57L |
| `speedify_status_json()` | `839–873` | 35L |
| `speedify_cli_action()` | `875–898` | 24L |
| `speedify_wait_tunnel()` | `900–908` | 9L |
| `speedify_route_ok()` | `910–916` | 7L |
| `speedify_wait_route()` | `918–926` | 9L |
| `mwan3_service_running()` | `928–930` | 3L |
| `speedify_pause_mwan3()` | `932–941` | 10L |
| `speedify_restore_mwan3()` | `943–954` | 12L |
| `speedify_configure_downstream_subnets()` | `956–970` | 15L |
| `speedify_safe_connect()` | `972–1003` | 32L |
| `speedify_watchdog()` | `1005–1022` | 18L |
| `speedify_safe_disconnect()` | `1024–1045` | 22L |
| `speedify_stop_runtime()` | `1047–1093` | 47L |
| `speedify_start_ui_helper()` | `1095–1099` | 5L |
| `speedify_adapter_valid()` | `1101–1101` | 1L |
| `speedify_mask_email()` | `1103–1114` | 12L |
| `speedify_pairing_json()` | `1116–1138` | 23L |
| `speedify_user_json()` | `1140–1159` | 20L |
| `speedify_autostart_set()` | `1161–1174` | 14L |
| `speedify_recover_runtime()` | `1176–1204` | 29L |
| `speedify_power_set()` | `1206–1287` | 82L |
| `speedify_autostart_run()` | `1289–1317` | 29L |
| `speedify_cli_path()` | `1319–1339` | 21L |
| `speedify_runtime_running()` | `1341–1341` | 1L |
| `speedify_supported()` | `1343–1356` | 14L |
| `speedify_external_target()` | `1358–1367` | 10L |
| `speedify_storage_json()` | `1369–1388` | 20L |
| `speedify_state_value()` | `1390–1398` | 9L |
| `speedify_uninstall()` | `1400–1469` | 70L |
| `handle_speedify()` | `1473–1654` | 182L |

### `root/usr/lib/ark/modules/sqm.sh` (3878 linhas, 61 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_has_cake_mq()` | `15–18` | 4L |
| `ark_has_auto_dscp()` | `20–28` | 9L |
| `ark_has_ctinfo()` | `30–34` | 5L |
| `ark_has_l4s_dscp()` | `36–44` | 9L |
| `_ark_sqm_uci()` | `46–52` | 7L |
| `_ark_opt_has()` | `54–56` | 3L |
| `ark_apply_ingress_voice_tin_filters()` | `58–136` | 79L |
| `ark_restore_sqm_gaming_dns()` | `138–188` | 51L |
| `ark_sync_sqm_gaming_dns()` | `190–266` | 77L |
| `ark_sqm_apply_link_caps()` | `268–293` | 26L |
| `ark_promote_cake_mq()` | `295–520` | 226L |
| `ark_is_gaming_ports_enabled()` | `522–534` | 13L |
| `_ark_sqm_is_high_band()` | `536–549` | 14L |
| `_ark_sqm_apply_wifi_aql()` | `551–557` | 7L |
| `_ark_sqm_lan_iif_nft_expr()` | `559–608` | 50L |
| `ark_sync_gaming_ports_and_bql()` | `610–828` | 219L |
| `ark_get_sqm_engine()` | `942–954` | 13L |
| `ark_apply_sqm_engine_to_section()` | `956–969` | 14L |
| `get_system_hardware_sqm_audit()` | `971–1138` | 168L |
| `sqm_apply_upload_only()` | `1140–1174` | 35L |
| `ensure_qos_equipe()` | `1176–1186` | 11L |
| `_ark_sqm_media_norm_fallback()` | `1188–1206` | 19L |
| `_ark_sqm_wan_media()` | `1208–1232` | 25L |
| `_ark_sqm_wan_framing()` | `1234–1298` | 65L |
| `ark_sqm_cpu_cake_ceiling_kbps()` | `1300–1340` | 41L |
| `ark_sqm_gso_opt()` | `1342–1354` | 13L |
| `ark_sqm_egress_wash_opt()` | `1356–1366` | 11L |
| `ark_sqm_ack_filter_opt()` | `1368–1391` | 24L |
| `ark_sqm_ingress_rtt_opt()` | `1393–1424` | 32L |
| `ark_sqm_ingress_mode_opt()` | `1426–1454` | 29L |
| `ark_sqm_ifb_cake_mq_min_kbps()` | `1456–1500` | 45L |
| `ark_get_cake_ingress_mode()` | `1502–1515` | 14L |
| `ark_sqm_ingress_diffserv_cutoff_kbps()` | `1517–1580` | 64L |
| `ark_cake_use_besteffort_ingress()` | `1582–1593` | 12L |
| `ark_qdisc_opt_swap()` | `1595–1621` | 27L |
| `ensure_sqm_section()` | `1623–1913` | 291L |
| `sqm_section_for_network()` | `1915–1922` | 8L |
| `ark_network_for_sqm_section()` | `1924–1931` | 8L |
| `_ark_valid_margin_pct()` | `1933–1938` | 6L |
| `ark_valid_margin_mode()` | `1940–1958` | 19L |
| `ark_sqm_calc_rate_with_margin()` | `1960–2000` | 41L |
| `ark_wan_sqm_sync_from_plan()` | `2002–2078` | 77L |
| `ark_wan_plan_sync_from_sqm()` | `2080–2102` | 23L |
| `apply_guest_tc_limit()` | `2104–2137` | 34L |
| `ark_sqm_save_offload_state()` | `2139–2191` | 53L |
| `sync_sqm_flow_offload()` | `2193–2295` | 103L |
| `ark_sqm_purge_dev_runtime()` | `2297–2314` | 18L |
| `ark_sync_lan_selective_offload()` | `2316–2383` | 68L |
| `ark_sqm_autorate_toggle()` | `2385–2403` | 19L |
| `ark_sqm_autorate_step()` | `2405–2640` | 236L |
| `ark_sqm_autorate_status()` | `2642–2669` | 28L |
| `ark_sqm_verify_device()` | `2671–2694` | 24L |
| `ark_sqm_verify_queues()` | `2696–2723` | 28L |
| `ark_sqm_sync_memory_limits()` | `2725–2753` | 29L |
| `get_sqm_resource_plan()` | `2755–2767` | 13L |
| `ark_sqm_restart_checked()` | `2769–2774` | 6L |
| `ark_sqm_select_engine()` | `2776–2823` | 48L |
| `ark_sqm_set_cake_ingress_mode()` | `2825–2872` | 48L |
| `ark_sqm_disable_stale_queues()` | `2874–2882` | 9L |
| `ark_sqm_sync_feature_state()` | `2884–2892` | 9L |
| `handle_sqm()` | `2894–3878` | 985L |

### `root/usr/lib/ark/modules/starlink.sh` (605 linhas, 8 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `starlink_cgnat_ipv4()` | `14–16` | 3L |
| `starlink_active_wan_get()` | `18–35` | 18L |
| `starlink_active_wan_set()` | `37–61` | 25L |
| `starlink_wan_port()` | `63–76` | 14L |
| `starlink_wan_table()` | `78–91` | 14L |
| `starlink_setup_policy_routing()` | `93–277` | 185L |
| `starlink_public_list_json()` | `279–310` | 32L |
| `handle_starlink()` | `312–605` | 294L |

### `root/usr/lib/ark/modules/storage_wol.sh` (1447 linhas, 17 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `is_safe_usb_partition()` | `12–172` | 161L |
| `_stg_now_ms()` | `174–179` | 6L |
| `_stg_ipv4_broadcast_from_prefix()` | `181–211` | 31L |
| `_stg_netmask_to_prefix()` | `213–228` | 16L |
| `_stg_runtime_lan_net()` | `230–266` | 37L |
| `ksmbd_ensure_config()` | `268–291` | 24L |
| `ksmbd_get_user_perm()` | `293–304` | 12L |
| `ksmbd_set_user_perm()` | `306–319` | 14L |
| `ksmbd_del_user_perm()` | `321–329` | 9L |
| `ksmbd_has_valid_users()` | `331–339` | 9L |
| `ksmbd_apply_conf_acls()` | `341–405` | 65L |
| `ksmbd_cleanup_firewall()` | `407–422` | 16L |
| `ksmbd_sync_shares()` | `424–499` | 76L |
| `ksmbd_sync_firewall()` | `501–525` | 25L |
| `ksmbd_status_json()` | `527–679` | 153L |
| `wol_status_json()` | `684–790` | 107L |
| `handle_storage_wol()` | `795–1447` | 653L |

### `root/usr/lib/ark/modules/system.sh` (2632 linhas, 35 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `system_perf_status_json()` | `16–38` | 23L |
| `_ark_sys_speedify_cli()` | `40–52` | 13L |
| `system_perf_status_raw()` | `54–149` | 96L |
| `dmz_status_json()` | `151–201` | 51L |
| `dmz_set()` | `203–319` | 117L |
| `upnp_status_json()` | `321–474` | 154L |
| `_ark_upnp_ensure_fw4_resync()` | `476–490` | 15L |
| `_ark_upnp_set_external_iface()` | `492–499` | 8L |
| `upnp_save()` | `501–606` | 106L |
| `upnp_delete_lease()` | `608–627` | 20L |
| `upnp_clear_leases()` | `629–647` | 19L |
| `nat_status_json()` | `649–722` | 74L |
| `_ark_nat_fullcone_sync_offload()` | `724–767` | 44L |
| `nat_fullcone_set()` | `769–879` | 111L |
| `nat_stun_probe_json()` | `881–959` | 79L |
| `dns_turbo_status_json()` | `1153–1223` | 71L |
| `dns_turbo_save()` | `1225–1391` | 167L |
| `dns_turbo_doh_toggle()` | `1393–1479` | 87L |
| `_ark_dns_now_ms()` | `1481–1490` | 10L |
| `_ark_dns_probe_single()` | `1492–1533` | 42L |
| `dns_turbo_benchmark_json()` | `1535–1627` | 93L |
| `network_capacity_status_json()` | `1629–1646` | 18L |
| `network_capacity_save()` | `1648–1758` | 111L |
| `system_perf_save()` | `1760–1972` | 213L |
| `system_processes_telemetry()` | `1976–1988` | 13L |
| `system_memory_purge()` | `1990–2002` | 13L |
| `system_storage_purge()` | `2004–2019` | 16L |
| `zram_status_json()` | `2022–2069` | 48L |
| `zram_toggle()` | `2071–2131` | 61L |
| `get_ntp_status()` | `2137–2170` | 34L |
| `ntp_sync_browser()` | `2174–2249` | 76L |
| `ntp_configure_smart()` | `2251–2288` | 38L |
| `ntp_intercept_toggle()` | `2290–2318` | 29L |
| `time_save_clock()` | `2320–2332` | 13L |
| `handle_system()` | `2334–2628` | 295L |

### `root/usr/lib/ark/modules/system_hardware_leds.sh` (2114 linhas, 15 funções)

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
| `ark_dnsmasq_sync_stale_cache()` | `1169–1191` | 23L |
| `system_hardware_auto_tune()` | `1193–1598` | 406L |
| `ark_hw_sample_cpu_stats()` | `1600–1641` | 42L |
| `get_system_hardware_info_raw()` | `1643–2089` | 447L |
| `get_system_hardware_info()` | `2091–2113` | 23L |

### `root/usr/lib/ark/modules/vpn.sh` (2574 linhas, 58 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `json_text_escape()` | `13–15` | 3L |
| `ark_vpn_lan_cidr()` | `17–53` | 37L |
| `zerotier_device_name()` | `55–69` | 15L |
| `zerotier_firewall_prepare()` | `71–111` | 41L |
| `zerotier_current_ip()` | `113–115` | 3L |
| `zerotier_configure_access()` | `117–128` | 12L |
| `zerotier_bind_uhttpd()` | `130–132` | 3L |
| `zerotier_late_bind_uhttpd()` | `134–160` | 27L |
| `zerotier_install()` | `162–172` | 11L |
| `zerotier_enable()` | `174–222` | 49L |
| `zerotier_disable()` | `224–263` | 40L |
| `valid_zerotier_network_id()` | `265–265` | 1L |
| `zerotier_join_network()` | `267–312` | 46L |
| `zerotier_leave_network()` | `314–335` | 22L |
| `zerotier_status_json()` | `337–393` | 57L |
| `zerotier_autostart_toggle()` | `395–418` | 24L |
| `_wg_is_cgnat_or_private()` | `420–427` | 8L |
| `_wg_reject_ap_or_hub()` | `429–435` | 7L |
| `_wg_ipv4_in_cidr()` | `437–454` | 18L |
| `_wg0_next_free_ip()` | `456–494` | 39L |
| `_wgclient_has_v4_default()` | `496–504` | 9L |
| `_wgclient_has_v6_default()` | `506–514` | 9L |
| `_wgclient_is_full_tunnel()` | `516–518` | 3L |
| `_wgclient_offload_guard_apply()` | `520–539` | 20L |
| `_wgclient_offload_guard_restore()` | `541–555` | 15L |
| `_wgclient_dns_apply()` | `557–589` | 33L |
| `_wgclient_dns_restore()` | `591–610` | 20L |
| `wireguard_status_json()` | `612–715` | 104L |
| `wireguard_firewall_setup()` | `717–880` | 164L |
| `wireguard_client_detect_admin_ports()` | `882–905` | 24L |
| `wireguard_client_firewall_setup()` | `907–1051` | 145L |
| `wireguard_firewall_cleanup()` | `1053–1152` | 100L |
| `wireguard_server_setup()` | `1154–1196` | 43L |
| `wireguard_enable()` | `1198–1218` | 21L |
| `wireguard_disable()` | `1220–1242` | 23L |
| `wireguard_autostart_toggle()` | `1244–1270` | 27L |
| `_wg_valid_endpoint()` | `1272–1308` | 37L |
| `wireguard_peer_add()` | `1310–1566` | 257L |
| `wireguard_peer_delete()` | `1568–1607` | 40L |
| `wireguard_peer_qr()` | `1609–1658` | 50L |
| `b64_decode_str()` | `1660–1691` | 32L |
| `b64_encode_file()` | `1693–1708` | 16L |
| `wireguard_client_validate_ranges()` | `1710–1723` | 14L |
| `wireguard_client_access_set()` | `1725–1757` | 33L |
| `wireguard_client_killswitch_set()` | `1759–1771` | 13L |
| `_wg_conf_get_val()` | `1773–1794` | 22L |
| `_wg_conf_get_all_vals()` | `1796–1820` | 25L |
| `_wg_valid_key()` | `1822–1827` | 6L |
| `_wg_valid_cidr()` | `1829–1849` | 21L |
| `_wg_valid_hostname()` | `1851–1866` | 16L |
| `_wg_valid_awg_h()` | `1868–1885` | 18L |
| `_wireguard_client_import_impl()` | `1887–2214` | 328L |
| `wireguard_client_import()` | `2216–2243` | 28L |
| `wireguard_client_conf_get_json()` | `2245–2251` | 7L |
| `wireguard_client_status_json()` | `2253–2354` | 102L |
| `wireguard_client_toggle()` | `2356–2432` | 77L |
| `wireguard_client_delete()` | `2434–2485` | 52L |
| `handle_vpn()` | `2489–2570` | 82L |

### `root/usr/lib/ark/modules/wifi.sh` (3873 linhas, 33 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_wifi_resync_aql()` | `17–24` | 8L |
| `ark_wifi_publish_usteer_epoch()` | `26–32` | 7L |
| `_wifi_radio_band_safe()` | `34–45` | 12L |
| `_wifi_target_max_inactivity()` | `47–62` | 16L |
| `_wifi_roam_rebind_bin()` | `64–83` | 20L |
| `wifi_radio_by_band()` | `85–140` | 56L |
| `wifi_radio_2g()` | `142–142` | 1L |
| `wifi_radio_5g()` | `144–144` | 1L |
| `wifi_radio_6g()` | `146–146` | 1L |
| `wifi_known_radios()` | `148–160` | 13L |
| `wifi_auto_enable_mesh_optimizations()` | `162–185` | 24L |
| `_ark_sat_apply_ap_iface()` | `187–253` | 67L |
| `_ark_sat_parse_lan_ssids()` | `255–325` | 71L |
| `wifi_cleanup_mesh_interfaces()` | `327–379` | 53L |
| `ark_wifi_supports_sae()` | `382–410` | 29L |
| `_ark_wifi_iot_save_opt()` | `413–419` | 7L |
| `_ark_wifi_iot_restore_opt()` | `421–432` | 12L |
| `wifi_get_ap_sections()` | `434–481` | 48L |
| `wifi_enhancer_status()` | `483–566` | 84L |
| `wifi_enhancer_update_status()` | `570–584` | 15L |
| `wifi_qca_apply_roaming_tuning()` | `588–624` | 37L |
| `wifi_enhancer_cleanup_lock()` | `626–645` | 20L |
| `wifi_enhancer_run_upgrade()` | `647–863` | 217L |
| `_wifi_save_and_set_rekey()` | `865–881` | 17L |
| `_wifi_restore_rekey()` | `883–894` | 12L |
| `_wifi_htmode_for_width()` | `896–898` | 3L |
| `_wifi_clear_11r_opts()` | `900–907` | 8L |
| `_wifi_sanitize_security_opts()` | `909–945` | 37L |
| `_wifi_primary_ap_for_radio()` | `947–967` | 21L |
| `_wifi_usteer_apply_wireless_kv()` | `969–1006` | 38L |
| `wifi_mlo_status()` | `1008–1052` | 45L |
| `wifi_mlo_toggle()` | `1054–1213` | 160L |
| `handle_wifi()` | `1215–3873` | 2659L |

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

### `root/usr/lib/ark/qos-resources.sh` (426 linhas, 14 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_qos_memory_kb()` | `6–12` | 7L |
| `ark_qos_total_budget_kb()` | `14–23` | 10L |
| `ark_qos_module_present()` | `25–33` | 9L |
| `ark_qos_mq_candidate()` | `35–48` | 14L |
| `ark_kernel_accel_mode()` | `50–57` | 8L |
| `ark_kernel_caps_load()` | `59–190` | 132L |
| `ark_kernel_sfo_sysfs_set()` | `192–209` | 18L |
| `ark_kernel_mtk_sysfs_sync()` | `211–237` | 27L |
| `ark_qos_egress_mq_eligible()` | `239–281` | 43L |
| `ark_qos_shaper_units()` | `283–377` | 95L |
| `ark_qos_direction_budget_bytes()` | `379–386` | 8L |
| `ark_qos_cake_memlimit()` | `388–396` | 9L |
| `ark_qos_ctinfo_fallback()` | `398–401` | 4L |
| `ark_qos_install_ctinfo()` | `403–426` | 24L |

### `root/usr/lib/ark/roaming.sh` (658 linhas, 21 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_roaming_uci()` | `16–30` | 15L |
| `_ark_roaming_radio_band()` | `32–76` | 45L |
| `ark_usteer_expected_local_mode()` | `79–90` | 12L |
| `ark_usteer_expected_ssids()` | `94–124` | 31L |
| `ark_usteer_configured_ssids()` | `127–172` | 46L |
| `ark_usteer_ssids_dirty()` | `175–180` | 6L |
| `ark_usteer_sync_ssids()` | `184–204` | 21L |
| `_ark_roaming_is_qsdk()` | `207–216` | 10L |
| `ark_roaming_profile()` | `219–226` | 8L |
| `ark_roaming_expected_beacon_report()` | `229–235` | 7L |
| `ark_roaming_target_rekey()` | `239–252` | 14L |
| `ark_roaming_iface_wants_11r()` | `257–300` | 44L |
| `ark_roaming_apply_6g_discovery()` | `303–319` | 17L |
| `ark_roaming_apply_11r_iface()` | `322–365` | 44L |
| `ark_usteer_expected_param()` | `368–418` | 51L |
| `ark_usteer_needs_calibration()` | `421–441` | 21L |
| `ark_usteer_apply_defaults()` | `444–469` | 26L |
| `ark_roaming_target_max_inactivity()` | `472–484` | 13L |
| `_ark_roaming_uci_set_if_diff()` | `486–495` | 10L |
| `_ark_roaming_uci_del_if_set()` | `497–506` | 10L |
| `ark_roaming_upgrade_migrate()` | `512–658` | 147L |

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

### `src/modules/adblock.js` (888 linhas, 6 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.adblockCard()` | `3–173` | 171L |
| `this._setAdguardSessionCookie()` | `174–183` | 10L |
| `this.openAdguardWithSSO()` | `184–208` | 25L |
| `this.openAdguardSSOModal()` | `209–282` | 74L |
| `this.openAdguardUninstallModal()` | `283–377` | 95L |
| `this.openAdblockSetupModal()` | `378–888` | 511L |

### `src/modules/devices.js` (2093 linhas, 10 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.renderDevices()` | `3–894` | 892L |
| `this.sortDevices()` | `895–910` | 16L |
| `this.setDeviceSort()` | `911–929` | 19L |
| `this.toggleDeviceSortDirection()` | `930–942` | 13L |
| `this.quickReserveSecondary()` | `943–958` | 16L |
| `this.quickReserveIot()` | `959–994` | 36L |
| `this.updateSecondaryBanner()` | `995–1061` | 67L |
| `this.flushStaleLeases()` | `1062–1100` | 39L |
| `this.togglePassword()` | `1101–1101` | 1L |
| `this.configureDevice()` | `1102–2093` | 992L |

### `src/modules/doctor_perf.js` (1757 linhas, 8 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.showHighRamZramConfirmModal()` | `3–54` | 52L |
| `this.showLowEndMipsZramConfirmModal()` | `55–89` | 35L |
| `this.openDnsTurboModal()` | `90–535` | 446L |
| `this.openNetworkCapacityModal()` | `536–785` | 250L |
| `this.systemPerfCard()` | `786–1501` | 716L |
| `this.showDoctorModal()` | `1502–1696` | 195L |
| `this.runDoctorAudit()` | `1697–1725` | 29L |
| `this.runDoctorFix()` | `1726–1757` | 32L |

### `src/modules/ezsetup.js` (991 linhas, 4 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.loadEzSetup()` | `3–5` | 3L |
| `this.ezField()` | `6–8` | 3L |
| `this.showEzSetup()` | `9–941` | 933L |
| `this.showArkCleanup()` | `942–991` | 50L |

### `src/modules/kernel_ota.js` (407 linhas, 6 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.kernelOtaPanel()` | `2–37` | 36L |
| `this.openKernelOtaModal()` | `38–49` | 12L |
| `this.checkKernelOta()` | `50–76` | 27L |
| `this.renderKernelOtaResult()` | `77–207` | 131L |
| `this.openKernelOtaConfirmModal()` | `208–359` | 152L |
| `this.pollKernelOta()` | `360–407` | 48L |

### `src/modules/lifecycle.js` (1362 linhas, 28 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this._mapLangToken()` | `5–12` | 8L |
| `this._resolveBrowserLang()` | `13–25` | 13L |
| `this._resolveEffectiveLang()` | `26–45` | 20L |
| `this.fetchCapabilities()` | `46–191` | 146L |
| `this.feature()` | `192–197` | 6L |
| `this.themeColor()` | `198–202` | 5L |
| `this.applyAppearance()` | `203–218` | 16L |
| `this.triggerImmediateRefresh()` | `219–248` | 30L |
| `this.switchProfile()` | `249–296` | 48L |
| `this.applyBrand()` | `297–301` | 5L |
| `this.load()` | `302–312` | 11L |
| `this._isDevicesPanelVisible()` | `313–317` | 5L |
| `this._isWifiPanelVisible()` | `318–322` | 5L |
| `this._getIdleMs()` | `323–326` | 4L |
| `this._stopLifecycleTimers()` | `327–337` | 11L |
| `this.fetchData()` | `338–578` | 241L |
| `this.fetchDataTimed()` | `579–589` | 11L |
| `this.calculateRates()` | `590–633` | 44L |
| `this.deviceRates()` | `634–714` | 81L |
| `this.devicesExpanded()` | `715–718` | 4L |
| `this.isEconomicHardware()` | `719–732` | 14L |
| `this.adaptiveRefreshSeconds()` | `733–745` | 13L |
| `this.updateRefreshSummary()` | `746–766` | 21L |
| `this.scheduleAdaptiveRefresh()` | `767–803` | 37L |
| `this.update()` | `804–1185` | 382L |
| `this.updateClockAndDate()` | `1186–1218` | 33L |
| `this.startClockTicker()` | `1219–1226` | 8L |
| `this.updateDoctorStatus()` | `1227–1362` | 136L |

### `src/modules/netwatch.js` (2893 linhas, 29 métodos)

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
| `this._netwatchRenderTimelineSvg()` | `367–759` | 393L |
| `this._netwatchRenderChartSvg()` | `760–1437` | 678L |
| `this._netwatchSyncLiveTimer()` | `1438–1458` | 21L |
| `this._netwatchRenderDashboardState()` | `1459–1727` | 269L |
| `this.refreshNetwatchSummary()` | `1728–1759` | 32L |
| `this._netwatchToggleMonitoring()` | `1760–1802` | 43L |
| `this._netwatchProbeOnce()` | `1803–1819` | 17L |
| `this._netwatchCopyIspReport()` | `1820–1850` | 31L |
| `this._netwatchParseCsvLine()` | `1851–1879` | 29L |
| `this._netwatchFmtDateTime()` | `1880–1888` | 9L |
| `this._netwatchXmlEsc()` | `1889–1897` | 9L |
| `this._netwatchUtf8Bytes()` | `1898–1916` | 19L |
| `this._netwatchZipStore()` | `1917–2001` | 85L |
| `this._netwatchBuildXlsx()` | `2002–2385` | 384L |
| `this._netwatchExportCsv()` | `2386–2419` | 34L |
| `this.openNetwatchConfigModal()` | `2420–2579` | 160L |
| `this.openNetwatchFullModal()` | `2580–2609` | 30L |
| `this.netwatchCard()` | `2610–2893` | 284L |

### `src/modules/network.js` (3700 linhas, 21 métodos)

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
| `this._executeGamerSqmToggle()` | `479–550` | 72L |
| `this.setGamerSqmState()` | `551–634` | 84L |
| `this.toggleSqm()` | `635–639` | 5L |
| `this.selectSqmEngine()` | `640–707` | 68L |
| `this.toggleWaveformAplus()` | `708–741` | 34L |
| `this.toggleGamingPorts()` | `742–777` | 36L |
| `this.togglePacketSteering()` | `778–811` | 34L |
| `this._buildMarginControlBar()` | `812–1107` | 296L |
| `this.editSqmLimits()` | `1108–2314` | 1207L |
| `this.editWan()` | `2315–3211` | 897L |
| `this.showPppoeLogsModal()` | `3212–3380` | 169L |
| `this.showLatencyTargetModal()` | `3381–3700` | 320L |

### `src/modules/network_modals.js` (1704 linhas, 9 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.showWanOptimizationsModal()` | `3–664` | 662L |
| `this.editLan()` | `665–920` | 256L |
| `this.disableIpv6Full()` | `921–942` | 22L |
| `this.showIpv6Modal()` | `943–1242` | 300L |
| `this.showAddMwanRuleModal()` | `1243–1428` | 186L |
| `this.deleteMwanRule()` | `1429–1458` | 30L |
| `this.toggleMwanRule()` | `1459–1483` | 25L |
| `this.toggleMwanTorrentPreset()` | `1484–1509` | 26L |
| `this.showMwanTorrentModal()` | `1510–1704` | 195L |

### `src/modules/render.js` (3986 linhas, 18 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.render()` | `3–2376` | 2374L |
| `this.renderMwanRulesSection()` | `2377–2544` | 168L |
| `this.renderV2DoctorStrip()` | `2545–2575` | 31L |
| `this.renderV2QuickStatusStrip()` | `2576–2606` | 31L |
| `this.renderV2SwitchPortsCard()` | `2607–2625` | 19L |
| `this.renderV2CategoryTabs()` | `2626–2662` | 37L |
| `this.toggleV2MobileSidebar()` | `2663–2671` | 9L |
| `this.switchV2Panel()` | `2672–2764` | 93L |
| `this.renderV2CockpitStatusOverview()` | `2765–2864` | 100L |
| `this.setupV2CockpitLayout()` | `2865–3178` | 314L |
| `this._pluginLifecycleSig()` | `3179–3195` | 17L |
| `this.renderPluginLifecycleBar()` | `3196–3280` | 85L |
| `this.applyFeatureVisibilityAndLifecycle()` | `3281–3411` | 131L |
| `this.renderV2LuciDrawer()` | `3412–3530` | 119L |
| `this.toggleV2LuciDrawer()` | `3531–3547` | 17L |
| `this.filterV2LuciDrawer()` | `3548–3559` | 12L |
| `this.updateV2CockpitStatus()` | `3560–3961` | 402L |
| `this.applyIpv6Mode()` | `3962–3986` | 25L |

### `src/modules/rrm.js` (256 linhas, 9 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.rrmCard()` | `69–124` | 56L |
| `this._rrmDom()` | `125–145` | 21L |
| `this.updateRrmUI()` | `146–164` | 19L |
| `this._rrmRpc()` | `165–180` | 16L |
| `this.saveRrmConfig()` | `181–186` | 6L |
| `this.reconnectRrmCluster()` | `187–203` | 17L |
| `this.applyRrmPlan()` | `204–208` | 5L |
| `this._rrmSim()` | `209–241` | 33L |
| `this.openRrmSimulateModal()` | `242–256` | 15L |

### `src/modules/rrm_adv.js` (259 linhas, 9 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.rrmAdvSection()` | `89–150` | 62L |
| `this._rrmAdvApplyDom()` | `151–198` | 48L |
| `this.updateRrmAdvUI()` | `199–215` | 17L |
| `this._rrmAdvRun()` | `216–234` | 19L |
| `this.toggleRrmFtSae()` | `235–238` | 4L |
| `this.syncRrmFtSae()` | `239–241` | 3L |
| `this.saveRrmPuncturing()` | `242–246` | 5L |
| `this.toggleRrm11k()` | `247–250` | 4L |
| `this.saveRrmAfc()` | `251–259` | 9L |

### `src/modules/speedify.js` (618 linhas, 15 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.prepareSpeedifyWans()` | `3–12` | 10L |
| `this.installSpeedifyMode()` | `13–27` | 15L |
| `this.saveSpeedifyConfig()` | `28–30` | 3L |
| `this.pairSpeedify()` | `31–48` | 18L |
| `this.checkSpeedifyUser()` | `49–64` | 16L |
| `this.toggleSpeedifyAutostart()` | `65–77` | 13L |
| `this.pollSpeedifyPower()` | `78–116` | 39L |
| `this.toggleSpeedifyPower()` | `117–185` | 69L |
| `this.speedifyCommand()` | `186–194` | 9L |
| `this.toggleSpeedifyBypass()` | `195–209` | 15L |
| `this.toggleSpeedifyBypassMaster()` | `210–229` | 20L |
| `this.saveSpeedifyAdapterPriority()` | `230–232` | 3L |
| `this.saveSpeedifyAdapterRate()` | `233–235` | 3L |
| `this.uninstallSpeedify()` | `236–310` | 75L |
| `this.speedifyCard()` | `311–618` | 308L |

### `src/modules/speedtest.js` (521 linhas, 11 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.openFastCom()` | `3–18` | 16L |
| `this.promptSelectWanForSpeedtest()` | `19–89` | 71L |
| `this.showEmbedSpeedtest()` | `90–443` | 354L |
| `this.runSpeedtest()` | `444–451` | 8L |
| `this.renderSpeedtestProgress()` | `452–460` | 9L |
| `this.startSpeedtest()` | `461–464` | 4L |
| `this.startConnectedSpeedtests()` | `465–483` | 19L |
| `this.pollSpeedtest()` | `484–492` | 9L |
| `this.loadSpeedtestResult()` | `493–495` | 3L |
| `this.renderSpeedtestResult()` | `496–513` | 18L |
| `this.applySpeedtestSuggestion()` | `514–521` | 8L |

### `src/modules/starlink.js` (928 linhas, 14 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.starlinkCard()` | `3–146` | 144L |
| `this.activateStarlinkPanel()` | `147–149` | 3L |
| `this.toggleStarlinkPublic()` | `150–163` | 14L |
| `this.toggleStarlinkAlwaysShow()` | `164–204` | 41L |
| `this.saveStarlinkTelemetrySettings()` | `205–260` | 56L |
| `this.triggerStarlinkTestEmail()` | `261–290` | 30L |
| `this.pollStarlinkTestEmail()` | `291–323` | 33L |
| `this.flushStarlinkTelemetryRam()` | `324–334` | 11L |
| `this.updateStarlinkTelemetryStatusBadge()` | `335–358` | 24L |
| `this.renderStarlinkTelemetrySection()` | `359–878` | 520L |
| `this.stopStarlinkAlignment()` | `879–881` | 3L |
| `this.startStarlinkAlignment()` | `882–884` | 3L |
| `this.finishStarlinkAndNext()` | `885–887` | 3L |
| `this.readStarlinkTelemetry()` | `888–928` | 41L |

### `src/modules/storage_wol.js` (1378 linhas, 11 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.ksmbdCard()` | `8–123` | 116L |
| `this._applyKsmbdCardSummary()` | `124–183` | 60L |
| `this.refreshKsmbdCardSummary()` | `184–196` | 13L |
| `this.openKsmbdFormatConfirmModal()` | `197–368` | 172L |
| `this.openKsmbdWanWarningModal()` | `369–403` | 35L |
| `this.openKsmbdModal()` | `404–965` | 562L |
| `this.wolCard()` | `966–1054` | 89L |
| `this._applyWolCardSummary()` | `1055–1110` | 56L |
| `this.refreshWolCardSummary()` | `1111–1123` | 13L |
| `this.triggerWolWake()` | `1124–1148` | 25L |
| `this.openWolModal()` | `1149–1378` | 230L |

### `src/modules/system.js` (3997 linhas, 56 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.setDashboardLanguage()` | `3–22` | 20L |
| `this.showLanguageModal()` | `23–69` | 47L |
| `this.setDashboardTitle()` | `70–72` | 3L |
| `this.setAppearance()` | `73–75` | 3L |
| `this.changeHttpsRedirect()` | `76–79` | 4L |
| `this.showCertificateHelp()` | `80–83` | 4L |
| `this.setFeatureHidden()` | `84–86` | 3L |
| `this.loadFeatureInstallLog()` | `87–89` | 3L |
| `this.renderSelfUpdateResult()` | `90–142` | 53L |
| `this.checkSelfUpdate()` | `143–183` | 41L |
| `this.pollSelfUpdate()` | `184–307` | 124L |
| `this.showUpdateConfirmModal()` | `308–503` | 196L |
| `this.startSelfUpdate()` | `504–506` | 3L |
| `this.checkBackgroundUpdate()` | `507–555` | 49L |
| `this.renderUpdateBanner()` | `556–608` | 53L |
| `this.openManualUpdateModal()` | `609–642` | 34L |
| `this.startManualPackageUpload()` | `643–670` | 28L |
| `this.selfUpdatePanel()` | `671–782` | 112L |
| `this.pollFeatureInstall()` | `783–811` | 29L |
| `this.showPackageInstallProgressModal()` | `812–958` | 147L |
| `this.loadMissingInstallLog()` | `959–961` | 3L |
| `this.pollMissingInstall()` | `962–970` | 9L |
| `this.installMissingFeatures()` | `971–1006` | 36L |
| `this.installFeature()` | `1007–1051` | 45L |
| `this.useTheme()` | `1052–1074` | 23L |
| `this.requestReboot()` | `1075–1079` | 5L |
| `this.showRebootConfirmation()` | `1080–1089` | 10L |
| `this.natCard()` | `1090–1165` | 76L |
| `this.updateNatStatus()` | `1166–1260` | 95L |
| `this.setNatFullconeMode()` | `1261–1270` | 10L |
| `this.runNatStunProbe()` | `1271–1300` | 30L |
| `this.upnpCard()` | `1301–1687` | 387L |
| `this.updateUpnpStatus()` | `1688–1859` | 172L |
| `this.saveUpnpSettings()` | `1860–1937` | 78L |
| `this.deleteUpnpLease()` | `1938–1947` | 10L |
| `this.clearUpnpLeases()` | `1948–1961` | 14L |
| `this.restartUpnpDaemon()` | `1962–1984` | 23L |
| `this.dmzCard()` | `1985–2072` | 88L |
| `this.updateDmzStatus()` | `2073–2159` | 87L |
| `this.showDmzModal()` | `2160–2440` | 281L |
| `this.showThermalModal()` | `2441–2483` | 43L |
| `this.showNetworkModeModal()` | `2484–2863` | 380L |
| `this.showNetworkModeConfirmation()` | `2864–2981` | 118L |
| `this.showHardwareModal()` | `2982–3207` | 226L |
| `this.showFeatureCenter()` | `3208–3606` | 399L |
| `this.refreshFeatureCenterRows()` | `3607–3631` | 25L |
| `this.isDevMode()` | `3632–3637` | 6L |
| `this.isShowUninstalledMenus()` | `3638–3643` | 6L |
| `this.toggleDevMode()` | `3644–3679` | 36L |
| `this.toggleShowUninstalledMenus()` | `3680–3711` | 32L |
| `this.confirmFeatureChange()` | `3712–3736` | 25L |
| `this.refreshChangedFeatureCard()` | `3737–3751` | 15L |
| `this.runFeatureMutation()` | `3752–3768` | 17L |
| `this.toggleFeatureState()` | `3769–3803` | 35L |
| `this.removeFeature()` | `3804–3833` | 30L |
| `this.showNtpModal()` | `3834–3997` | 164L |

### `src/modules/vpn.js` (1220 linhas, 11 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.enableZerotier()` | `3–13` | 11L |
| `this.disableZerotier()` | `14–35` | 22L |
| `this.joinZerotier()` | `36–59` | 24L |
| `this.leaveZerotier()` | `60–74` | 15L |
| `this.zerotierCard()` | `75–158` | 84L |
| `this.enableWireguard()` | `159–170` | 12L |
| `this.disableWireguard()` | `171–193` | 23L |
| `this.showWireGuardQrModal()` | `194–257` | 64L |
| `this.showWireGuardModal()` | `258–472` | 215L |
| `this.showWireGuardClientModal()` | `473–1065` | 593L |
| `this.wireguardCard()` | `1066–1220` | 155L |

### `src/modules/wifi.js` (3949 linhas, 34 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.updateWifi()` | `3–196` | 194L |
| `this.currentWifiChannels()` | `197–214` | 18L |
| `this.changeWifiPassword()` | `215–245` | 31L |
| `this.showAddWifiModal()` | `246–358` | 113L |
| `this.toggleWifiNetwork()` | `359–394` | 36L |
| `this._executeWifiToggle()` | `395–426` | 32L |
| `this.editWifiNetwork()` | `427–1108` | 682L |
| `this.showManualChannelsModal()` | `1109–1436` | 328L |
| `this.analyzeChannels()` | `1437–1497` | 61L |
| `this.toggleAutoChannels()` | `1498–1506` | 9L |
| `this.changeChannels()` | `1507–1530` | 24L |
| `this.optimizeIot()` | `1531–1560` | 30L |
| `this.optimizeDfs()` | `1561–1590` | 30L |
| `this.changeWifiWidth()` | `1591–1804` | 214L |
| `this.showTxPowerModal()` | `1805–1979` | 175L |
| `this.changeCountry()` | `1980–2092` | 113L |
| `this.toggleWps()` | `2093–2118` | 26L |
| `this.triggerWpsPbc()` | `2119–2152` | 34L |
| `this.toggleRoaming()` | `2153–2174` | 22L |
| `this.toggleUsteer()` | `2175–2226` | 52L |
| `this.ensureRoamRebindSection()` | `2227–2320` | 94L |
| `this.updateRoamRebindUI()` | `2321–2411` | 91L |
| `this.toggleRoamRebind()` | `2412–2438` | 27L |
| `this.triggerRoamRebind()` | `2439–2461` | 23L |
| `this.resetRoamRebindQuarantine()` | `2462–2484` | 23L |
| `this.toggleWifi6Accel()` | `2485–2508` | 24L |
| `this.toggleWifiMlo()` | `2509–2531` | 23L |
| `this.confirmMultiRouterAction()` | `2532–2583` | 52L |
| `this.toggleTxBalance()` | `2584–2611` | 28L |
| `this._applyTxBalance()` | `2612–2636` | 25L |
| `this.showMeshModal()` | `2637–2776` | 140L |
| `this.updateWifiEnhancerUI()` | `2777–2819` | 43L |
| `this.showWifiEnhancerModal()` | `2820–3011` | 192L |
| `this.showSatelliteWizardModal()` | `3012–3949` | 938L |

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

