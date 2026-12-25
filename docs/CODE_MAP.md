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
| `adblock-blacklist-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:2587` (`handle_adblock`) | `src/modules/adblock.js:652` (`openAdblockSetupModal`) |
| `adblock-sso-login` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:2565` (`handle_adblock`) | `src/modules/adblock.js:194` (`openAdguardWithSSO`)<br>`src/modules/adblock.js:228` (`openAdguardSSOModal`) |
| `adblock-uninstall` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:2604` (`handle_adblock`) | `src/modules/adblock.js:302` (`openAdguardUninstallModal`) |
| `adblock-whitelist-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/adblock.sh:2590` (`handle_adblock`) | `src/modules/adblock.js:710` (`openAdblockSetupModal`) |
| `appearance` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3291` (`handle_ezsetup`) | `src/modules/system.js:74` (`setAppearance`) |
| `autowan-can-convert-wan` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2443` (`handle_network`) | `src/modules/render.js:693` (`render`) |
| `autowan-policy-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2409` (`handle_network`) | `src/modules/network.js:274` (`setMwanMode`)<br>`src/modules/render.js:857` (`render`) |
| `autowan-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2208` (`handle_network`) | `src/modules/render.js:764` (`render`)<br>`src/modules/render.js:817` (`render`) |
| `autowan-wan-to-lan` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2446` (`handle_network`) | `src/modules/render.js:674` (`render`)<br>`src/modules/render.js:731` (`render`) |
| `cleanup-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3699` (`handle_ezsetup`) | `src/modules/ezsetup.js:966` (`showArkCleanup`) |
| `cleanup-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3696` (`handle_ezsetup`) | `src/modules/ezsetup.js:943` (`showArkCleanup`) |
| `cluster-reconnect` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2967` (`handle_rrm`) | `src/modules/rrm.js:196` (`reconnectRrmCluster`)<br>`src/modules/rrm.js:198` (`reconnectRrmCluster`) |
| `country` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2019` (`handle_ezsetup`) | `src/modules/wifi.js:2084` (`changeCountry`) |
| `device-fingerprints` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2324` (`handle_devices`) | `src/modules/lifecycle.js:445` (`_scheduleDeferredHydration`)<br>`src/modules/lifecycle.js:660` (`fetchData`) |
| `device-reserve-quick` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2722` (`handle_devices`) | `src/modules/devices.js:971` (`quickReserveIot`) |
| `device-reserve-secondary` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2658` (`handle_devices`) | `src/modules/devices.js:946` (`quickReserveSecondary`) |
| `device-stations` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:3218` (`handle_devices`) | `src/modules/lifecycle.js:444` (`_scheduleDeferredHydration`)<br>`src/modules/lifecycle.js:661` (`fetchData`) |
| `device-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2760` (`handle_devices`) | `src/modules/devices.js:1104` (`configureDevice`) |
| `dmz-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2468` (`handle_system`) | `src/modules/system.js:1948` (`dmzCard`)<br>`src/modules/system.js:2073` (`updateDmzStatus`)<br>`src/modules/system.js:2320` (`showDmzModal`)<br>`src/modules/system.js:2351` (`showDmzModal`) |
| `dmz-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2465` (`handle_system`) | `src/modules/system.js:2018` (`updateDmzStatus`)<br>`src/modules/system.js:2109` (`showDmzModal`) |
| `dns-turbo-benchmark` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2559` (`handle_system`) | `src/modules/doctor_perf.js:278` (`openDnsTurboModal`)<br>`src/modules/doctor_perf.js:341` (`openDnsTurboModal`) |
| `dns-turbo-doh` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2554` (`handle_system`) | `src/modules/doctor_perf.js:391` (`openDnsTurboModal`) |
| `dns-turbo-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2546` (`handle_system`) | `src/modules/doctor_perf.js:93` (`openDnsTurboModal`) |
| `doctor-fix` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/doctor.sh:3807` (`handle_doctor`) | `src/modules/doctor_perf.js:1735` (`runDoctorFix`) |
| `doctor-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3799` (`handle_doctor`) | `src/modules/doctor_perf.js:1636` (`showDoctorModal`) |
| `doctor-run` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3803` (`handle_doctor`) | `src/modules/doctor_perf.js:1704` (`runDoctorAudit`) |
| `doctor-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/doctor.sh:3795` (`handle_doctor`) | `src/modules/lifecycle.js:824` (`fetchData`) |
| `ez-setup-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2122` (`handle_ezsetup`) | `src/modules/ezsetup.js:755` (`showEzSetup`) |
| `ez-setup-install-modules` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2519` (`handle_ezsetup`) | `src/modules/ezsetup.js:801` (`showEzSetup`) |
| `ez-setup-reset` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:1991` (`handle_ezsetup`) | `src/modules/ezsetup.js:827` (`showEzSetup`) |
| `ez-setup-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:1988` (`handle_ezsetup`) | `src/modules/ezsetup.js:4` (`loadEzSetup`) |
| `fast-targets` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2586` (`handle_system`) | `src/modules/speedtest.js:171` (`showEmbedSpeedtest`) |
| `feature-dev-mode` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3319` (`handle_ezsetup`) | `src/modules/system.js:3658` (`toggleDevMode`) |
| `feature-install` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3356` (`handle_ezsetup`) | `src/modules/network.js:341` (`toggleMwan3`)<br>`src/modules/system.js:971` (`installFeature`) |
| `feature-install-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3576` (`handle_ezsetup`) | `src/modules/system.js:88` (`loadFeatureInstallLog`) |
| `feature-install-missing` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3580` (`handle_ezsetup`) | `src/modules/system.js:925` (`installMissingFeatures`) |
| `feature-install-missing-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3684` (`handle_ezsetup`) | `src/modules/system.js:903` (`loadMissingInstallLog`) |
| `feature-install-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:3559` (`handle_ezsetup`) | `src/modules/system.js:728` (`pollFeatureInstall`) |
| `feature-menu-policy` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3334` (`handle_ezsetup`) | `src/modules/system.js:3694` (`toggleShowUninstalledMenus`) |
| `features` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2594` (`handle_ezsetup`) | `src/modules/lifecycle.js:130` (`fetchCapabilities`)<br>`src/modules/lifecycle.js:247` (`_scheduleCapabilitiesRetry`) |
| `flush-stale-leases` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:3215` (`handle_devices`) | `src/modules/devices.js:1074` (`flushStaleLeases`) |
| `https-redirect` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2628` (`handle_system`) | `src/modules/system.js:78` (`changeHttpsRedirect`) |
| `ipv6-disable-full` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3776` (`handle_network`) | `src/modules/network_modals.js:939` (`disableIpv6Full`) |
| `ipv6-mode-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3765` (`handle_network`) | `src/modules/network_modals.js:1053` (`showIpv6Modal`)<br>`src/modules/render.js:3662` (`applyIpv6Mode`) |
| `ipv6-relay-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3769` (`handle_network`) | `src/modules/network_modals.js:1179` (`showIpv6Modal`) |
| `ipv6-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:3762` (`handle_network`) | `src/modules/network_modals.js:971` (`showIpv6Modal`) |
| `irqbalance-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2844` (`handle_sqm`) | `src/modules/doctor_perf.js:1045` (`systemPerfCard`)<br>`src/modules/doctor_perf.js:1072` (`systemPerfCard`) |
| `kernel-ota-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/kernel_ota.sh:747` (`handle_kernel_ota`) | `src/modules/kernel_ota.js:406` (`pollKernelOta`) |
| `kernel-ota-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/kernel_ota.sh:744` (`handle_kernel_ota`) | `src/modules/kernel_ota.js:405` (`pollKernelOta`) |
| `ksmbd-control` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:810` (`handle_storage_wol`) | `src/modules/storage_wol.js:78` (`ksmbdCard`)<br>`src/modules/storage_wol.js:472` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:488` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:504` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:521` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:552` (`openKsmbdModal`) |
| `ksmbd-disk-action` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:1072` (`handle_storage_wol`) | `src/modules/storage_wol.js:309` (`openKsmbdFormatConfirmModal`)<br>`src/modules/storage_wol.js:597` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:612` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:628` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:649` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:684` (`openKsmbdModal`) |
| `ksmbd-interface-access` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:940` (`handle_storage_wol`) | `src/modules/storage_wol.js:727` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:742` (`openKsmbdModal`) |
| `ksmbd-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/storage_wol.sh:807` (`handle_storage_wol`) | `src/modules/storage_wol.js:190` (`refreshKsmbdCardSummary`)<br>`src/modules/storage_wol.js:410` (`openKsmbdModal`) |
| `ksmbd-user-action` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:980` (`handle_storage_wol`) | `src/modules/storage_wol.js:806` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:821` (`openKsmbdModal`)<br>`src/modules/storage_wol.js:884` (`openKsmbdModal`) |
| `lan-igmp-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1692` (`handle_network`) | `src/modules/network.js:365` (`toggleIgmp`) |
| `lan-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:1689` (`handle_network`) | `src/modules/lifecycle.js:446` (`_scheduleDeferredHydration`)<br>`src/modules/lifecycle.js:647` (`fetchData`) |
| `language` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2007` (`handle_ezsetup`) | `src/modules/system.js:15` (`setDashboardLanguage`) |
| `manual-update-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3165` (`handle_ezsetup`) | `src/modules/system.js:656` (`startManualPackageUpload`) |
| `mwan` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:1883` (`handle_network`) | `src/modules/network.js:271` (`setMwanMode`) |
| `mwan-rule-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2050` (`handle_network`) | `src/modules/network_modals.js:1454` (`deleteMwanRule`) |
| `mwan-rule-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2063` (`handle_network`) | `src/modules/network_modals.js:1473` (`toggleMwanRule`) |
| `mwan-status-fast` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:845` (`handle_network`) | `src/modules/lifecycle.js:585` (`fetchData`) |
| `mwan-torrent-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2095` (`handle_network`) | `src/modules/network_modals.js:1501` (`toggleMwanTorrentPreset`)<br>`src/modules/network_modals.js:1688` (`showMwanTorrentModal`) |
| `mwan3-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2201` (`handle_network`) | `src/modules/network.js:316` (`toggleMwan3`) |
| `nat-fullcone-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2531` (`handle_system`) | `src/modules/system.js:1202` (`setNatFullconeMode`) |
| `nat-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2528` (`handle_system`) | `src/modules/system.js:1113` (`updateNatStatus`) |
| `nat-stun-probe` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2535` (`handle_system`) | `src/modules/system.js:1215` (`runNatStunProbe`) |
| `netwatch-clear` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2473` (`handle_netwatch`) | `src/modules/netwatch.js:2777` (`netwatchCard`) |
| `netwatch-config-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2456` (`handle_netwatch`) | `src/modules/netwatch.js:2676` (`netwatchCard`)<br>`src/modules/netwatch.js:2705` (`netwatchCard`) |
| `netwatch-export` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2476` (`handle_netwatch`) | `src/modules/netwatch.js:2392` (`_netwatchExportCsv`) |
| `netwatch-history` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2453` (`handle_netwatch`) | `src/modules/netwatch.js:1745` (`refreshNetwatchSummary`) |
| `netwatch-probe-once` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2465` (`handle_netwatch`) | `src/modules/netwatch.js:1806` (`_netwatchProbeOnce`) |
| `netwatch-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2459` (`handle_netwatch`) | `src/modules/netwatch.js:1790` (`_netwatchToggleMonitoring`) |
| `netwatch-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/netwatch.sh:2450` (`handle_netwatch`) | `src/modules/netwatch.js:1742` (`refreshNetwatchSummary`) |
| `netwatch-stop` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/netwatch.sh:2462` (`handle_netwatch`) | `src/modules/netwatch.js:1765` (`_netwatchToggleMonitoring`) |
| `network-capacity-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2563` (`handle_system`) | `src/modules/doctor_perf.js:540` (`openNetworkCapacityModal`) |
| `ntp-configure-smart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2732` (`handle_system`) | `src/modules/render_tabs.js:700` (`showNtpModal`) |
| `ntp-intercept-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2735` (`handle_system`) | `src/modules/render_tabs.js:626` (`showNtpModal`) |
| `ntp-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2726` (`handle_system`) | `src/modules/render_tabs.js:573` (`showNtpModal`) |
| `ntp-sync-browser` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2729` (`handle_system`) | `src/modules/render_tabs.js:681` (`showNtpModal`) |
| `ping-target-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3717` (`handle_network`) | `src/modules/network.js:3737` (`showLatencyTargetModal`) |
| `pppoe-profile-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:3558` (`handle_network`) | `src/modules/network.js:2736` (`editWan`) |
| `pppoe-profiles-list` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:3450` (`handle_network`) | `src/modules/network.js:2406` (`editWan`) |
| `profile` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:2005` (`handle_ezsetup`) | `src/modules/lifecycle.js:355` (`switchProfile`) |
| `reboot-confirm` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:3202` (`handle_devices`) | `src/modules/system.js:1026` (`showRebootConfirmation`) |
| `reboot-prepare` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:3193` (`handle_devices`) | `src/modules/system.js:1020` (`requestReboot`) |
| `rrm-11k-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2969` (`handle_rrm`) | `src/modules/rrm_adv.js:249` (`toggleRrm11k`) |
| `rrm-adv-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/rrm.sh:2969` (`handle_rrm`) | `src/modules/rrm_adv.js:206` (`updateRrmAdvUI`) |
| `rrm-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2965` (`handle_rrm`) | `src/modules/rrm.js:210` (`applyRrmPlan`) |
| `rrm-ftsae-sync` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2969` (`handle_rrm`) | `src/modules/rrm_adv.js:240` (`syncRrmFtSae`) |
| `rrm-ftsae-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2969` (`handle_rrm`) | `src/modules/rrm_adv.js:237` (`toggleRrmFtSae`) |
| `rrm-punct-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2969` (`handle_rrm`) | `src/modules/rrm_adv.js:245` (`saveRrmPuncturing`) |
| `rrm-simulate` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/rrm.sh:2964` (`handle_rrm`) | `src/modules/rrm.js:255` (`openRrmSimulateModal`) |
| `rrm-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/rrm.sh:2962` (`handle_rrm`) | `src/modules/rrm.js:156` (`updateRrmUI`) |
| `self-update-check` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2960` (`handle_ezsetup`) | `src/modules/system.js:530` (`checkBackgroundUpdate`) |
| `self-update-log` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2989` (`handle_ezsetup`) | `src/modules/system.js:237` (`pollSelfUpdate`) |
| `self-update-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/ezsetup.sh:2986` (`handle_ezsetup`) | `src/modules/system.js:193` (`pollSelfUpdate`) |
| `speedify` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1696` (`handle_speedify`) | `src/modules/speedify.js:191` (`speedifyCommand`) |
| `speedify-adapter-priority` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1559` (`handle_speedify`) | `src/modules/speedify.js:231` (`saveSpeedifyAdapterPriority`) |
| `speedify-adapter-rate` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1568` (`handle_speedify`) | `src/modules/speedify.js:234` (`saveSpeedifyAdapterRate`) |
| `speedify-autostart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1677` (`handle_speedify`) | `src/modules/speedify.js:68` (`toggleSpeedifyAutostart`) |
| `speedify-bypass-master` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1547` (`handle_speedify`) | `src/modules/speedify.js:217` (`toggleSpeedifyBypassMaster`) |
| `speedify-bypass-service` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1537` (`handle_speedify`) | `src/modules/speedify.js:198` (`toggleSpeedifyBypass`) |
| `speedify-install-mode` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1640` (`handle_speedify`) | `src/modules/speedify.js:24` (`installSpeedifyMode`)<br>`src/modules/speedify.js:152` (`toggleSpeedifyPower`) |
| `speedify-pairing` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1690` (`handle_speedify`) | `src/modules/speedify.js:35` (`pairSpeedify`) |
| `speedify-power` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1681` (`handle_speedify`) | `src/modules/speedify.js:168` (`toggleSpeedifyPower`)<br>`src/modules/speedify.js:480` (`speedifyCard`) |
| `speedify-power-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/speedify.sh:1584` (`handle_speedify`) | `src/modules/speedify.js:79` (`pollSpeedifyPower`) |
| `speedify-prepare` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1673` (`handle_speedify`) | `src/modules/speedify.js:9` (`prepareSpeedifyWans`)<br>`src/modules/speedify.js:150` (`toggleSpeedifyPower`) |
| `speedify-save-config` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1670` (`handle_speedify`) | `src/modules/speedify.js:29` (`saveSpeedifyConfig`) |
| `speedify-uninstall` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/speedify.sh:1684` (`handle_speedify`) | `src/modules/speedify.js:248` (`uninstallSpeedify`) |
| `speedify-user` | 🟢 Read-Only | `root/usr/lib/ark/modules/speedify.sh:1693` (`handle_speedify`) | `src/modules/speedify.js:50` (`checkSpeedifyUser`) |
| `speedtest-apply` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2589` (`handle_devices`) | `src/modules/speedtest.js:519` (`applySpeedtestSuggestion`) |
| `speedtest-result` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2578` (`handle_devices`) | `src/modules/speedtest.js:494` (`loadSpeedtestResult`) |
| `speedtest-start` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/devices.sh:2334` (`handle_devices`) | `src/modules/speedtest.js:445` (`runSpeedtest`) |
| `speedtest-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/devices.sh:2571` (`handle_devices`) | `src/modules/speedtest.js:485` (`pollSpeedtest`) |
| `sqm-engine-select` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2832` (`handle_sqm`) | `src/modules/network.js:668` (`selectSqmEngine`) |
| `sqm-gaming-ports` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2951` (`handle_sqm`) | `src/modules/network.js:788` (`toggleGamingPorts`) |
| `sqm-packet-steering` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2975` (`handle_sqm`) | `src/modules/network.js:822` (`togglePacketSteering`) |
| `sqm-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2680` (`handle_sqm`) | `src/modules/lifecycle.js:359` (`switchProfile`)<br>`src/modules/network.js:503` (`_executeGamerSqmToggle`) |
| `sqm-waveform-aplus` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/sqm.sh:2865` (`handle_sqm`) | `src/modules/network.js:752` (`toggleWaveformAplus`) |
| `starlink-active-wan-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:332` (`handle_starlink`) | `src/modules/starlink.js:64` (`starlinkCard`) |
| `starlink-always-show-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:382` (`handle_starlink`) | `src/modules/starlink.js:166` (`toggleStarlinkAlwaysShow`) |
| `starlink-public-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:335` (`handle_starlink`) | `src/modules/starlink.js:152` (`toggleStarlinkPublic`) |
| `starlink-telemetry` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:318` (`handle_starlink`) | `src/modules/starlink.js:891` (`readStarlinkTelemetry`) |
| `starlink-telemetry-flush` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:596` (`handle_starlink`) | `src/modules/starlink.js:326` (`flushStarlinkTelemetryRam`) |
| `starlink-telemetry-send-test` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:546` (`handle_starlink`) | `src/modules/starlink.js:263` (`triggerStarlinkTestEmail`) |
| `starlink-telemetry-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:346` (`handle_starlink`) | `src/modules/starlink.js:336` (`updateStarlinkTelemetryStatusBadge`) |
| `starlink-telemetry-test-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/starlink.sh:588` (`handle_starlink`) | `src/modules/starlink.js:302` (`pollStarlinkTestEmail`) |
| `starlink-telemetry-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/starlink.sh:353` (`handle_starlink`) | `src/modules/starlink.js:839` (`renderStarlinkTelemetrySection`) |
| `system-hardware-auto-tune` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2694` (`handle_system`) | `src/modules/doctor_perf.js:901` (`systemPerfCard`)<br>`src/modules/system.js:3070` (`showHardwareModal`) |
| `system-hardware-info` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2691` (`handle_system`) | `src/modules/lifecycle.js:624` (`fetchData`) |
| `system-hardware-sqm-audit` | 🟢 Read-Only | `root/usr/lib/ark/modules/sqm.sh:3749` (`handle_sqm`) | `src/modules/network.js:1164` (`editSqmLimits`) |
| `system-memory-purge` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2573` (`handle_system`) | `src/modules/doctor_perf.js:854` (`systemPerfCard`) |
| `system-network-mode-get` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2666` (`handle_network`) | `src/modules/system.js:2428` (`showNetworkModeModal`) |
| `system-perf-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2449` (`handle_system`) | `src/modules/lifecycle.js:447` (`_scheduleDeferredHydration`)<br>`src/modules/lifecycle.js:649` (`fetchData`) |
| `system-processes-telemetry` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2570` (`handle_system`) | `src/modules/system.js:3104` (`showHardwareModal`) |
| `system-storage-purge` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2577` (`handle_system`) | `src/modules/doctor_perf.js:876` (`systemPerfCard`)<br>`src/modules/system.js:391` (`showUpdateConfirmModal`) |
| `theme` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3703` (`handle_ezsetup`) | `src/modules/system.js:1005` (`useTheme`) |
| `title` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/ezsetup.sh:3239` (`handle_ezsetup`) | `src/modules/system.js:71` (`setDashboardTitle`) |
| `upnp-clear-leases` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2521` (`handle_system`) | `src/modules/system.js:1895` (`clearUpnpLeases`) |
| `upnp-delete-lease` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2517` (`handle_system`) | `src/modules/system.js:1883` (`deleteUpnpLease`) |
| `upnp-restart` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2524` (`handle_system`) | `src/modules/system.js:1912` (`restartUpnpDaemon`) |
| `upnp-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/system.sh:2472` (`handle_system`) | `src/modules/system.js:1633` (`updateUpnpStatus`) |
| `upnp-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2475` (`handle_system`) | `src/modules/doctor_perf.js:1263` (`systemPerfCard`) |
| `wan-optimize-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/network.sh:2689` (`handle_network`) | `src/modules/network_modals.js:5` (`showWanOptimizationsModal`) |
| `wan-probe-mtu` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:2676` (`handle_network`) | `src/modules/network_modals.js:199` (`showWanOptimizationsModal`) |
| `wan-save` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/network.sh:848` (`handle_network`) | `src/modules/network.js:3163` (`editWan`) |
| `wifi` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1281` (`handle_wifi`) | `src/modules/wifi.js:233` (`changeWifiPassword`) |
| `wifi-add` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1648` (`handle_wifi`) | `src/modules/wifi.js:344` (`showAddWifiModal`) |
| `wifi-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1735` (`handle_wifi`) | `src/modules/wifi.js:1029` (`editWifiNetwork`) |
| `wifi-dfs-optimize` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2311` (`handle_wifi`) | `src/modules/render.js:1854` (`render`)<br>`src/modules/wifi.js:1582` (`optimizeDfs`) |
| `wifi-enhancer-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:3871` (`handle_wifi`) | `src/modules/wifi.js:2787` (`updateWifiEnhancerUI`)<br>`src/modules/wifi.js:2840` (`showWifiEnhancerModal`)<br>`src/modules/wifi.js:2944` (`showWifiEnhancerModal`) |
| `wifi-enhancer-upgrade` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3874` (`handle_wifi`) | `src/modules/wifi.js:2936` (`showWifiEnhancerModal`) |
| `wifi-iot-optimize` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2194` (`handle_wifi`) | `src/modules/render.js:1804` (`render`)<br>`src/modules/wifi.js:1552` (`optimizeIot`) |
| `wifi-mesh-pair-open` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2796` (`handle_wifi`) | `src/modules/wifi.js:2700` (`showMeshModal`) |
| `wifi-mesh-satellite-discover` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:2918` (`handle_wifi`) | `src/modules/wifi.js:3023` (`showSatelliteWizardModal`) |
| `wifi-mesh-satellite-revert` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3444` (`handle_wifi`) | `src/modules/wifi.js:3841` (`showSatelliteWizardModal`) |
| `wifi-mesh-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2857` (`handle_wifi`) | `src/modules/wifi.js:2731` (`showMeshModal`)<br>`src/modules/wifi.js:2762` (`showMeshModal`) |
| `wifi-mlo-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3886` (`handle_wifi`) | `src/modules/wifi.js:2518` (`toggleWifiMlo`) |
| `wifi-roam-rebind-reset` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3968` (`handle_wifi`) | `src/modules/wifi.js:2472` (`resetRoamRebindQuarantine`) |
| `wifi-roam-rebind-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/wifi.sh:3892` (`handle_wifi`) | `src/modules/wifi.js:2335` (`updateRoamRebindUI`) |
| `wifi-roam-rebind-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3920` (`handle_wifi`) | `src/modules/wifi.js:2424` (`toggleRoamRebind`) |
| `wifi-roam-rebind-trigger` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3952` (`handle_wifi`) | `src/modules/wifi.js:2449` (`triggerRoamRebind`) |
| `wifi-roaming-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2593` (`handle_wifi`) | `src/modules/wifi.js:2162` (`toggleRoaming`) |
| `wifi-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:1301` (`handle_wifi`) | `src/modules/wifi.js:403` (`_executeWifiToggle`) |
| `wifi-txbalance-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2783` (`handle_wifi`) | `src/modules/wifi.js:2620` (`_applyTxBalance`) |
| `wifi-usteer-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2666` (`handle_wifi`) | `src/modules/wifi.js:2187` (`toggleUsteer`) |
| `wifi-wed-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2395` (`handle_wifi`) | `src/modules/render.js:1707` (`render`) |
| `wifi-wifi6-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:3645` (`handle_wifi`) | `src/modules/wifi.js:2494` (`toggleWifi6Accel`) |
| `wifi-wps-pbc` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2531` (`handle_wifi`) | `src/modules/wifi.js:2127` (`triggerWpsPbc`) |
| `wifi-wps-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/wifi.sh:2499` (`handle_wifi`) | `src/modules/wifi.js:2103` (`toggleWps`) |
| `wireguard-autostart-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2540` (`handle_vpn`) | `src/modules/vpn.js:1157` (`wireguardCard`) |
| `wireguard-client-access-set` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2555` (`handle_vpn`) | `src/modules/vpn.js:596` (`showWireGuardClientModal`) |
| `wireguard-client-conf-get` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2561` (`handle_vpn`) | `src/modules/vpn.js:479` (`showWireGuardClientModal`) |
| `wireguard-client-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2570` (`handle_vpn`) | `src/modules/vpn.js:800` (`showWireGuardClientModal`) |
| `wireguard-client-import` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2552` (`handle_vpn`) | `src/modules/vpn.js:1009` (`showWireGuardClientModal`) |
| `wireguard-client-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2564` (`handle_vpn`) | `src/modules/vpn.js:477` (`showWireGuardClientModal`) |
| `wireguard-client-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2567` (`handle_vpn`) | `src/modules/vpn.js:764` (`showWireGuardClientModal`) |
| `wireguard-disable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2537` (`handle_vpn`) | `src/modules/vpn.js:181` (`disableWireguard`) |
| `wireguard-enable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2534` (`handle_vpn`) | `src/modules/vpn.js:162` (`enableWireguard`) |
| `wireguard-peer-add` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2543` (`handle_vpn`) | `src/modules/vpn.js:353` (`showWireGuardModal`) |
| `wireguard-peer-delete` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2546` (`handle_vpn`) | `src/modules/vpn.js:425` (`showWireGuardModal`) |
| `wireguard-peer-qr` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2549` (`handle_vpn`) | `src/modules/vpn.js:405` (`showWireGuardModal`) |
| `wireguard-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/vpn.sh:2528` (`handle_vpn`) | `src/modules/vpn.js:262` (`showWireGuardModal`) |
| `wol-status` | 🟢 Read-Only | `root/usr/lib/ark/modules/storage_wol.sh:1331` (`handle_storage_wol`) | `src/modules/storage_wol.js:1117` (`refreshWolCardSummary`)<br>`src/modules/storage_wol.js:1155` (`openWolModal`) |
| `wol-target-save` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:1372` (`handle_storage_wol`) | `src/modules/devices.js:1362` (`configureDevice`)<br>`src/modules/devices.js:2028` (`configureDevice`)<br>`src/modules/storage_wol.js:1241` (`openWolModal`) |
| `wol-wake` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/storage_wol.sh:1334` (`handle_storage_wol`) | `src/modules/storage_wol.js:1132` (`triggerWolWake`) |
| `zerotier-autostart-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2525` (`handle_vpn`) | `src/modules/vpn.js:114` (`zerotierCard`) |
| `zerotier-disable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2508` (`handle_vpn`) | `src/modules/vpn.js:24` (`disableZerotier`) |
| `zerotier-enable` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2505` (`handle_vpn`) | `src/modules/vpn.js:6` (`enableZerotier`) |
| `zerotier-join` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2519` (`handle_vpn`) | `src/modules/vpn.js:48` (`joinZerotier`) |
| `zerotier-leave` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/vpn.sh:2522` (`handle_vpn`) | `src/modules/vpn.js:65` (`leaveZerotier`) |
| `zram-toggle` | 🔒 Mutação (`ark_mutation.lock`) | `root/usr/lib/ark/modules/system.sh:2542` (`handle_system`) | `src/modules/doctor_perf.js:22` (`showHighRamZramConfirmModal`)<br>`src/modules/doctor_perf.js:60` (`showLowEndMipsZramConfirmModal`)<br>`src/modules/doctor_perf.js:1198` (`systemPerfCard`) |

---

## 3. Índice Cirúrgico de Funções Backend (`root/usr/lib/ark/**/*.sh`)

### `root/usr/lib/ark/ark-cone.sh` (318 linhas, 15 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_cone_uci()` | `9–15` | 7L |
| `ark_cone_is_router_mode()` | `17–24` | 8L |
| `ark_cone_wan_zone()` | `26–40` | 15L |
| `ark_cone_wan_l3_dev()` | `42–68` | 27L |
| `ark_cone_wan_scope_ok()` | `70–78` | 9L |
| `ark_cone_lan_cidrs_csv()` | `80–92` | 13L |
| `ark_cone_excluded_ips_nft()` | `94–108` | 15L |
| `ark_cone_collect_deny_ports_csv()` | `110–120` | 11L |
| `ark_cone_collect_reserve_ports_csv()` | `122–156` | 35L |
| `ark_cone_clean_fw4_dropins()` | `158–164` | 7L |
| `ark_cone_write_fw4_dropins()` | `166–204` | 39L |
| `ark_cone_sync_fw4_dropins_checked()` | `206–235` | 30L |
| `ark_cone_reload_fw4_safe()` | `237–244` | 8L |
| `ark_cone_running()` | `246–251` | 6L |
| `ark_cone_apply()` | `253–318` | 66L |

### `root/usr/lib/ark/ark-shaper-lib.sh` (524 linhas, 9 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_sqm_uci()` | `11–17` | 7L |
| `ark_is_gaming_ports_enabled()` | `20–32` | 13L |
| `_ark_sqm_is_high_band()` | `34–47` | 14L |
| `_ark_sqm_apply_wifi_aql()` | `49–55` | 7L |
| `_ark_sqm_lan_iif_nft_expr()` | `57–106` | 50L |
| `ark_sync_gaming_ports_and_bql()` | `108–351` | 244L |
| `_ark_kbit_to_mbps_str()` | `465–477` | 13L |
| `ark_shaper_missing_deps()` | `479–519` | 41L |
| `ark_shaper_deps_ok()` | `521–523` | 3L |

### `root/usr/lib/ark/common.sh` (3964 linhas, 172 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `bool()` | `22–22` | 1L |
| `ez_bool()` | `23–23` | 1L |
| `json_escape()` | `30–39` | 10L |
| `json_bool_value()` | `41–43` | 3L |
| `ark_has_apk()` | `45–47` | 3L |
| `ark_has_opkg()` | `49–51` | 3L |
| `_ark_uci()` | `53–55` | 3L |
| `_ark_file_mtime()` | `57–63` | 7L |
| `ark_current_pid()` | `65–85` | 21L |
| `ark_doctor_lock_dir()` | `87–91` | 5L |
| `ark_adguard_config_path()` | `93–109` | 17L |
| `ark_is_legacy_owrt()` | `111–120` | 10L |
| `ark_has_qca_wifi()` | `122–128` | 7L |
| `ark_is_predator_t7()` | `130–140` | 11L |
| `ark_qca_coldboot_busy()` | `142–164` | 23L |
| `ark_hostapd_has_wnm()` | `166–184` | 19L |
| `ark_has_qualcomm_son()` | `186–192` | 7L |
| `ark_ensure_working_distfeeds()` | `194–238` | 45L |
| `ark_has_fw4()` | `240–242` | 3L |
| `ark_has_nftables()` | `244–246` | 3L |
| `ark_firewall_engine()` | `248–254` | 7L |
| `is_fw4()` | `256–258` | 3L |
| `is_fw3()` | `260–262` | 3L |
| `is_swconfig()` | `264–266` | 3L |
| `ark_cpu_cores()` | `268–277` | 10L |
| `ark_has_native_hw_queues()` | `279–302` | 24L |
| `ark_is_hub_mode()` | `304–310` | 7L |
| `ark_is_satellite_or_ap()` | `312–327` | 16L |
| `ark_ap_uplink_dev()` | `329–349` | 21L |
| `ark_language()` | `351–378` | 28L |
| `installed()` | `380–441` | 62L |
| `hidden()` | `443–445` | 3L |
| `_ark_init_status_running()` | `447–454` | 8L |
| `running()` | `456–471` | 16L |
| `ark_is_init_enabled()` | `473–483` | 11L |
| `ark_clear_feature_user_disabled()` | `485–494` | 10L |
| `ark_feature_policy_drifted()` | `496–528` | 33L |
| `ark_get_drifted_features()` | `530–536` | 7L |
| `ark_ensure_adguardhome_circuit_breaker()` | `538–565` | 28L |
| `_ark_feature_init_scripts()` | `567–581` | 15L |
| `ark_check_post_upgrade_drift()` | `583–618` | 36L |
| `ark_post_upgrade_hygiene()` | `620–703` | 84L |
| `ark_current_version()` | `705–713` | 9L |
| `ark_update_repo()` | `715–717` | 3L |
| `normalize_version()` | `719–721` | 3L |
| `ark_acquire_lock()` | `723–739` | 17L |
| `ark_release_lock()` | `741–756` | 16L |
| `ez_backup()` | `758–800` | 43L |
| `_ark_local_port_5335_listening()` | `802–810` | 9L |
| `detect_dns_blocker()` | `812–844` | 33L |
| `ark_calculate_rps_mask()` | `846–869` | 24L |
| `ark_sqm_owns_device()` | `871–883` | 13L |
| `ark_cake_memlimit()` | `885–888` | 4L |
| `ark_upnp_is_legacy_iptables()` | `890–917` | 28L |
| `ark_upnp_is_legacy_nftables_on_fw3()` | `919–940` | 22L |
| `ark_migrate_upnp_variant()` | `942–1017` | 76L |
| `ark_sanitize_upnp_config()` | `1019–1052` | 34L |
| `_ark_nat_uci()` | `1054–1060` | 7L |
| `ark_wan_ipv4_get()` | `1062–1071` | 10L |
| `ark_classify_ipv4_scope()` | `1073–1102` | 30L |
| `ark_has_kernel_btf()` | `1104–1107` | 4L |
| `ark_cone_missing_deps()` | `1109–1132` | 24L |
| `ark_has_ark_cone()` | `1134–1136` | 3L |
| `ark_ark_cone_configured()` | `1138–1140` | 3L |
| `ark_ark_cone_running()` | `1142–1147` | 6L |
| `ark_has_einat_ebpf()` | `1149–1157` | 9L |
| `ark_einat_configured()` | `1159–1161` | 3L |
| `ark_einat_running()` | `1162–1168` | 7L |
| `ark_einat_active()` | `1169–1169` | 1L |
| `ark_einat_mode()` | `1171–1179` | 9L |
| `ark_einat_sfo_compatible()` | `1181–1186` | 6L |
| `ark_has_fw4_fullcone_support()` | `1188–1215` | 28L |
| `ark_has_fw3_fullcone_support()` | `1217–1226` | 10L |
| `ark_nat_detect_capabilities()` | `1228–1386` | 159L |
| `ark_fw4_reload_preserving_upnp()` | `1388–1403` | 16L |
| `ark_optimize_nat_endpoint_independent()` | `1405–1443` | 39L |
| `ark_sync_clat_p2p_routes()` | `1445–1486` | 42L |
| `ark_graceful_pppoe_teardown()` | `1488–1514` | 27L |
| `ark_safe_storage_reboot()` | `1516–1606` | 91L |
| `ark_harden_transmission_config()` | `1608–1649` | 42L |
| `ark_cleanup_dhcpv6_orphans()` | `1651–1668` | 18L |
| `ark_sanitize_wan6_config()` | `1670–1742` | 73L |
| `ark_rfc9096_odhcpd_ok()` | `1744–1753` | 10L |
| `ark_sync_rfc9096_odhcpd()` | `1755–1764` | 10L |
| `ark_sanitize_lan_ipv6()` | `1766–1831` | 66L |
| `ark_ipv6_expand_prefix64()` | `1833–1863` | 31L |
| `ark_has_active_device_limits()` | `1865–1879` | 15L |
| `ark_ipv6_prefix_hygiene()` | `1881–2027` | 147L |
| `ark_auto_enable_factory_wifi()` | `2029–2058` | 30L |
| `ark_dev_supports_mtu()` | `2060–2091` | 32L |
| `_ark_set_single_device_mtu()` | `2093–2162` | 70L |
| `ark_ensure_phys_device_mtu()` | `2164–2192` | 29L |
| `ark_ensure_wan_mtu_fix()` | `2194–2214` | 21L |
| `ark_probe_path_mtu()` | `2216–2286` | 71L |
| `ark_get_min_wan_mtu()` | `2287–2339` | 53L |
| `ark_optimal_wg_mtu()` | `2340–2356` | 17L |
| `ark_sync_lan_ipv6_ra_mtu()` | `2357–2394` | 38L |
| `ark_ensure_phys_device_mac()` | `2396–2488` | 93L |
| `ez_get()` | `2493–2493` | 1L |
| `ez_set()` | `2495–2495` | 1L |
| `cleanup_backup()` | `2497–2510` | 14L |
| `ark_kill_package_fetchers()` | `2512–2517` | 6L |
| `ark_run_limited()` | `2519–2538` | 20L |
| `guest_l3_device()` | `2540–2545` | 6L |
| `active_wan_networks()` | `2547–2565` | 19L |
| `ark_wan_base_phys_dev()` | `2568–2591` | 24L |
| `ark_has_ppe_offload()` | `2594–2610` | 17L |
| `sqm_device_for_network()` | `2612–2653` | 42L |
| `find_dhcp_host()` | `2655–2664` | 10L |
| `sanitize_dhcp_hostnames()` | `2666–2679` | 14L |
| `apply_lan_dhcp_dns()` | `2681–2693` | 13L |
| `same_managed_subnet()` | `2695–2723` | 29L |
| `sync_adguard_ipv6()` | `2725–2787` | 63L |
| `firewall_wan_zone_section()` | `2789–2793` | 5L |
| `firewall_zone_has_network()` | `2795–2798` | 4L |
| `lan_bridge_section()` | `2800–2802` | 3L |
| `lan_bridge_port_count()` | `2804–2808` | 5L |
| `find_switch_vlan()` | `2810–2822` | 13L |
| `swconfig_remove_port_from_vlan()` | `2824–2837` | 14L |
| `swconfig_add_port_to_vlan()` | `2839–2860` | 22L |
| `ark_board_switch_role_ports()` | `2863–2879` | 17L |
| `ark_board_switch_wan_port()` | `2881–2898` | 18L |
| `ark_board_switch_cpu_tag()` | `2900–2908` | 9L |
| `ark_board_uses_legacy_ifname()` | `2910–2920` | 11L |
| `swconfig_port_num()` | `2922–2937` | 16L |
| `bridge_has_port()` | `2939–2942` | 4L |
| `add_lan_port()` | `2944–2958` | 15L |
| `remove_lan_port()` | `2960–2970` | 11L |
| `configure_uhttpd_listeners()` | `2972–2981` | 10L |
| `zerotier_ram_compress()` | `2983–3034` | 52L |
| `get_primary_wan_dev()` | `3036–3062` | 27L |
| `get_active_online_wan_dev()` | `3064–3104` | 41L |
| `get_internet_led_sysfs()` | `3106–3137` | 32L |
| `get_internet_alert_led_sysfs()` | `3139–3151` | 13L |
| `ark_has_qsdk_ecm()` | `3156–3166` | 11L |
| `ark_qsdk_ecm_owns_offload()` | `3170–3172` | 3L |
| `ark_has_doh_proxy()` | `3175–3182` | 8L |
| `ark_sync_doh_proxy()` | `3188–3343` | 156L |
| `ark_is_readonly_action()` | `3349–3391` | 43L |
| `ark_try_lock_dir()` | `3394–3435` | 42L |
| `ark_mutation_lock_is_held()` | `3437–3458` | 22L |
| `ark_acquire_mutation_lock()` | `3460–3480` | 21L |
| `ark_release_mutation_lock()` | `3482–3498` | 17L |
| `ark_invalidate_caches()` | `3500–3511` | 12L |
| `ark_restore_mutation_trap()` | `3513–3520` | 8L |
| `ark_tls_ca_available()` | `3530–3539` | 10L |
| `ark_tls_verify_ready()` | `3541–3548` | 8L |
| `ark_wget_tls()` | `3549–3549` | 1L |
| `ark_curl_tls()` | `3550–3550` | 1L |
| `ark_uclient_tls()` | `3551–3551` | 1L |
| `ark_fw_runtime_dir()` | `3553–3559` | 7L |
| `_ark_http_emit_err()` | `3560–3566` | 7L |
| `_ark_http_check_ready()` | `3567–3581` | 15L |
| `_ark_http_classify_failure()` | `3582–3611` | 30L |
| `_ark_http_should_retry_v4()` | `3612–3617` | 6L |
| `_ark_http_run_wget_like()` | `3618–3647` | 30L |
| `_ark_http_exec_strict()` | `3648–3691` | 44L |
| `ark_http_download_strict()` | `3693–3703` | 11L |
| `ark_http_get_strict()` | `3704–3712` | 9L |
| `ark_github_release_asset_api_url()` | `3713–3731` | 19L |
| `ark_jool_instance_running()` | `3733–3737` | 5L |
| `ark_wan_media_normalize()` | `3740–3754` | 15L |
| `ark_wan_get_media()` | `3756–3776` | 21L |
| `_ark_wg_iface_is_default_wan()` | `3778–3789` | 12L |
| `ark_wan_detect_tunnel()` | `3791–3821` | 31L |
| `ark_has_tunnel_wan()` | `3823–3838` | 16L |
| `ark_can_restore_fw4_offload()` | `3840–3853` | 14L |
| `ark_wan_has_vlan()` | `3855–3879` | 25L |
| `ark_wan_recommended_framing()` | `3881–3904` | 24L |
| `ark_wifi_acs5_channels_for_country()` | `3905–3910` | 6L |
| `ark_wifi_sync_5g_channels_for_country()` | `3911–3936` | 26L |
| `ark_set_igmp_snooping()` | `3937–3963` | 27L |

### `root/usr/lib/ark/dhcp_fingerprint.sh` (90 linhas, 1 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_dhcp_fp_run()` | `8–88` | 81L |

### `root/usr/lib/ark/einat.sh` (728 linhas, 14 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_einat_uci()` | `10–16` | 7L |
| `ark_einat_wan_zone_name()` | `18–30` | 13L |
| `ark_einat_list_wan_l3_devs()` | `32–67` | 36L |
| `_ark_einat_ipv4_mask_to_cidr()` | `69–88` | 20L |
| `_ark_einat_ipv4_cidr_normalize()` | `90–111` | 22L |
| `ark_einat_list_lan_cidrs()` | `113–168` | 56L |
| `ark_einat_collect_reserved_ports()` | `170–285` | 116L |
| `ark_einat_compute_port_ranges()` | `287–371` | 85L |
| `ark_einat_emit_dnat_srcnat_rules()` | `373–459` | 87L |
| `ark_einat_write_toml()` | `461–521` | 61L |
| `ark_einat_clean_fw4_dropins()` | `523–529` | 7L |
| `ark_einat_write_fw4_dropins()` | `531–579` | 49L |
| `ark_einat_sync_fw4_dropins_checked()` | `583–614` | 32L |
| `ark_einat_apply()` | `616–728` | 113L |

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

### `root/usr/lib/ark/hw-tune.sh` (3471 linhas, 59 funções)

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
| `ark_hw_latency_profile()` | `404–474` | 71L |
| `ark_hw_apply_budget_usecs()` | `478–496` | 19L |
| `ark_hw_apply_gaming_napi_budget()` | `500–522` | 23L |
| `ark_hw_apply_gso_gro_caps()` | `527–556` | 30L |
| `ark_hw_apply_iface_latency()` | `559–609` | 51L |
| `ark_hw_compute_rps_target()` | `616–889` | 274L |
| `_ark_hw_is_2c_router_sqm()` | `892–898` | 7L |
| `_ark_hw_is_2c_ipoe_sqm()` | `901–911` | 11L |
| `_ark_hw_is_2c_ipoe_cake_mq()` | `914–927` | 14L |
| `_ark_hw_has_pppoe_or_sqm()` | `930–947` | 18L |
| `_ark_hw_is_ap_mode()` | `950–967` | 18L |
| `ark_hw_compute_ram_tier_params()` | `970–1029` | 60L |
| `ark_hw_bridger_ensure_uplink()` | `1032–1049` | 18L |
| `ark_hw_tune_irq_affinity()` | `1052–1269` | 218L |
| `ark_hw_max_thermal_mc()` | `1276–1300` | 25L |
| `ark_hw_tune_usb_nic()` | `1303–1329` | 27L |
| `ark_hw_disable_power_saving()` | `1333–1473` | 141L |
| `ark_hw_tune_cpufreq()` | `1476–1545` | 70L |
| `ark_hw_is_mt7981_soc()` | `1553–1559` | 7L |
| `ark_hw_wed_set_disabled()` | `1563–1596` | 34L |
| `ark_hw_collect_offload_telemetry()` | `1606–1726` | 121L |
| `ark_hw_doctor_audit_wed()` | `1730–1790` | 61L |
| `ark_is_packet_steering_enabled()` | `1793–1805` | 13L |
| `ark_hw_apply_xps_all()` | `1808–1879` | 72L |
| `ark_hw_apply_rps_all()` | `1882–1934` | 53L |
| `ark_hw_sync_pppoe_parent_rxhash()` | `1938–2021` | 84L |
| `ark_sync_packet_steering()` | `2024–2092` | 69L |
| `_ark_write_hybrid_ft_nft()` | `2094–2140` | 47L |
| `_ark_write_egress_wash_nft()` | `2144–2159` | 16L |
| `_ark_clear_egress_wash_tc()` | `2163–2174` | 12L |
| `_ark_sync_egress_wash()` | `2176–2255` | 80L |
| `_ark_write_wifi_tag_nft()` | `2257–2271` | 15L |
| `_ark_sync_wifi_tag()` | `2275–2335` | 61L |
| `ark_sync_hybrid_wifi_cake_rate()` | `2340–2431` | 92L |
| `ark_sqm_hybrid_cutoff_kbps()` | `2434–2486` | 53L |
| `_ark_ensure_fw3_resync_include()` | `2489–2501` | 13L |
| `_ark_sync_hybrid_flow_offload_fw3()` | `2505–2621` | 117L |
| `_ark_sync_priority_devices_fw3()` | `2624–2687` | 64L |
| `_ark_hw_mark_ootb_done()` | `2689–2696` | 8L |
| `_ark_hw_mark_ootb_deferred()` | `2698–2704` | 7L |
| `ark_hw_maybe_enable_ootb_offload()` | `2708–2815` | 108L |
| `ark_sync_hybrid_flow_offload()` | `2818–3156` | 339L |
| `ark_sync_priority_devices_nft()` | `3160–3214` | 55L |
| `_ark_hw_htmode_to_width()` | `3246–3255` | 10L |
| `ark_hw_reset_wifi_aql_defaults()` | `3257–3278` | 22L |
| `ark_hw_apply_wifi_aql()` | `3280–3471` | 192L |

### `root/usr/lib/ark/led.sh` (840 linhas, 14 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_get_led_sys()` | `25–31` | 7L |
| `_get_net_sys()` | `33–39` | 7L |
| `ark_led_normalize_hex()` | `42–89` | 48L |
| `ark_led_detect_topology()` | `92–142` | 51L |
| `ark_led_calibrate_curves()` | `145–183` | 39L |
| `ark_led_set_speed()` | `186–207` | 22L |
| `_ark_led_find_rainbow_pids()` | `211–233` | 23L |
| `ark_led_ws2812b_rainbow_blocked()` | `236–245` | 10L |
| `ark_led_start_rainbow()` | `247–270` | 24L |
| `ark_led_stop_rainbow()` | `272–284` | 13L |
| `ark_led_set_effect()` | `287–479` | 193L |
| `ark_led_apply_preset()` | `482–637` | 156L |
| `ark_led_sync_runtime()` | `640–684` | 45L |
| `ark_led_update_wan_status()` | `687–840` | 154L |

### `root/usr/lib/ark/logging.sh` (41 linhas, 5 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_mask_sensitive()` | `8–13` | 6L |
| `ark_log()` | `15–19` | 5L |
| `ark_warn()` | `21–26` | 6L |
| `ark_err()` | `28–33` | 6L |
| `ark_audit()` | `35–41` | 7L |

### `root/usr/lib/ark/modules/adblock.sh` (2620 linhas, 33 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_adblock_pass_file()` | `13–15` | 3L |
| `_adblock_write_pass()` | `17–26` | 10L |
| `_adblock_scrub_legacy_pass()` | `28–38` | 11L |
| `_adblock_read_pass()` | `40–58` | 19L |
| `_adblock_basic_auth_b64()` | `60–71` | 12L |
| `_adblock_fix_yaml_perms()` | `73–85` | 13L |
| `_adblock_gen_random_pass()` | `87–99` | 13L |
| `_adblock_gen_bcrypt_hash()` | `101–171` | 71L |
| `_adblock_yaml_read_user_rules()` | `173–218` | 46L |
| `_adblock_yaml_write_user_rules()` | `220–341` | 122L |
| `_adblock_sync_cloud_wl_doh()` | `343–389` | 47L |
| `adblock_status_json()` | `391–612` | 222L |
| `_adblock_dnsmasq_supports_null_hash()` | `614–642` | 29L |
| `adblock_apply_rules()` | `644–808` | 165L |
| `adblock_apply_blacklist()` | `810–812` | 3L |
| `adblock_sync_blacklist()` | `814–860` | 47L |
| `adblock_sync_whitelist()` | `862–908` | 47L |
| `_adblock_fw3_clean_bypass_chains()` | `910–927` | 18L |
| `_adblock_sync_dns_bypass()` | `931–1035` | 105L |
| `sync_dns_intercept()` | `1037–1138` | 102L |
| `_adblock_http_bind_ip()` | `1140–1149` | 10L |
| `_adblock_yaml_path()` | `1151–1167` | 17L |
| `adblock_configure()` | `1169–1563` | 395L |
| `adblock_mark_enabled()` | `1565–1571` | 7L |
| `adblock_enable()` | `1573–2060` | 488L |
| `_adblock_proc_ipv6_has_default()` | `2062–2082` | 21L |
| `_adblock_has_global_ipv6_default_route()` | `2084–2110` | 27L |
| `adblock_restore_dns()` | `2112–2264` | 153L |
| `adblock_disable()` | `2266–2357` | 92L |
| `adblock_uninstall()` | `2359–2447` | 89L |
| `adblock_toggle()` | `2449–2460` | 12L |
| `adblock_sso_login()` | `2462–2559` | 98L |
| `handle_adblock()` | `2561–2616` | 56L |

### `root/usr/lib/ark/modules/devices.sh` (3222 linhas, 25 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `flush_stale_leases()` | `18–234` | 217L |
| `device_get_stations()` | `236–264` | 29L |
| `device_get_stations_raw()` | `266–755` | 490L |
| `speedtest_history_file()` | `757–761` | 5L |
| `speedtest_history_append()` | `763–777` | 15L |
| `speedtest_history_json()` | `779–810` | 32L |
| `speedtest_schedule_weak_cleanup()` | `812–825` | 14L |
| `_st_uptime_s()` | `827–835` | 9L |
| `speedtest_download_fallback_mbps()` | `837–1017` | 181L |
| `speedtest_upload_fallback_mbps()` | `1019–1139` | 121L |
| `device_limits_json()` | `1141–1161` | 21L |
| `_ark_lan_ipv6_gua_prefixes()` | `1163–1184` | 22L |
| `_ark_device_limits_sync_offload()` | `1188–1290` | 103L |
| `_ark_apply_device_limits_fw3()` | `1292–1326` | 35L |
| `apply_device_bandwidth_limits()` | `1502–1658` | 157L |
| `device_apply_parental()` | `1660–2008` | 349L |
| `_ark_sync_dns_intercept_bypass()` | `2011–2029` | 19L |
| `can_install_speedtest_flash()` | `2031–2046` | 16L |
| `speedtest_storage_json()` | `2048–2063` | 16L |
| `prepare_speedtest()` | `2065–2116` | 52L |
| `satellite_sync_master_leases_if_needed()` | `2118–2208` | 91L |
| `get_device_fingerprints_raw()` | `2210–2261` | 52L |
| `get_device_fingerprints()` | `2263–2286` | 24L |
| `setup_dhcp_fingerprint_hook()` | `2288–2320` | 33L |
| `handle_devices()` | `2322–3222` | 901L |

### `root/usr/lib/ark/modules/doctor.sh` (3937 linhas, 11 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_doc_uci()` | `21–23` | 3L |
| `_doc_has_token()` | `25–32` | 8L |
| `_doc_disable_offload_with_snapshot()` | `34–69` | 36L |
| `_doc_rfc9096_ok()` | `71–80` | 10L |
| `_doc_rfc9096_sync()` | `82–93` | 12L |
| `_ark_dns_probe_local_port()` | `95–108` | 14L |
| `ark_doctor_audit()` | `110–3745` | 3636L |
| `doctor_get_status()` | `3747–3761` | 15L |
| `doctor_get_log()` | `3763–3776` | 14L |
| `doctor_release_lock()` | `3778–3789` | 12L |
| `handle_doctor()` | `3791–3932` | 142L |

### `root/usr/lib/ark/modules/doctor_adv.sh` (474 linhas, 13 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_doc_adv_safe()` | `13–15` | 3L |
| `_doc_adv_logtail()` | `18–21` | 4L |
| `_doc_adv_band_label()` | `24–35` | 12L |
| `_doc_adv_pmf()` | `38–47` | 10L |
| `_doc_adv_fw_zones()` | `50–110` | 61L |
| `_doc_adv_wifi_crypto()` | `113–236` | 124L |
| `_doc_adv_wifi_hygiene()` | `239–273` | 35L |
| `_doc_adv_sqm_ingress()` | `276–297` | 22L |
| `_doc_adv_wan_mtu_ra()` | `300–349` | 50L |
| `_doc_adv_ipv6_pd()` | `352–371` | 20L |
| `_doc_adv_cpu_steering()` | `374–431` | 58L |
| `_doc_adv_rrmd_live()` | `434–456` | 23L |
| `_doc_adv_sysctl_dupes()` | `460–474` | 15L |

### `root/usr/lib/ark/modules/ezsetup.sh` (3832 linhas, 55 funções)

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
| `ark_apk_add_mwan3()` | `1000–1010` | 11L |
| `_ark_json_extract_tag()` | `1012–1023` | 12L |
| `ark_http_get()` | `1025–1030` | 6L |
| `ark_http_download()` | `1032–1038` | 7L |
| `ark_latest_release()` | `1040–1070` | 31L |
| `ark_latest_changelog()` | `1072–1084` | 13L |
| `ark_github_fetch_release_meta()` | `1086–1098` | 13L |
| `ark_github_download_release_asset()` | `1102–1143` | 42L |
| `ark_update_json()` | `1145–1204` | 60L |
| `ark_operation_profile()` | `1206–1206` | 1L |
| `apply_operation_profile()` | `1208–1334` | 127L |
| `ez_progress()` | `1336–1336` | 1L |
| `ez_default_country()` | `1338–1352` | 15L |
| `ez_normalize_media()` | `1354–1370` | 17L |
| `ez_json()` | `1372–1510` | 139L |
| `ez_resolve_qca_ap_section()` | `1512–1527` | 16L |
| `ez_apply_wifi_iface()` | `1529–1574` | 46L |
| `ez_is_legacy_network_schema()` | `1576–1592` | 17L |
| `ez_apply_guest_network()` | `1594–1670` | 77L |
| `ez_apply_guest_limit()` | `1672–1687` | 16L |
| `ez_resolve_wan_netdev()` | `1689–1716` | 28L |
| `feature_json()` | `1718–1984` | 267L |
| `handle_ezsetup()` | `1986–3832` | 1847L |

### `root/usr/lib/ark/modules/kernel_ota.sh` (825 linhas, 19 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_kota_feed_base()` | `9–12` | 4L |
| `_kota_fetch_file()` | `14–35` | 22L |
| `_kota_json_str()` | `37–56` | 20L |
| `_kota_json_array_from_file()` | `58–71` | 14L |
| `_kota_detect_board()` | `73–105` | 33L |
| `_kota_detect_local_kernel_meta()` | `107–204` | 98L |
| `_kota_compare_semver()` | `206–228` | 23L |
| `_kota_compare_ark_ver()` | `230–271` | 42L |
| `_kota_list_installed_kmods()` | `273–285` | 13L |
| `_kota_list_world_pkgs()` | `287–297` | 11L |
| `_kota_valid_sysupgrade_name()` | `299–312` | 14L |
| `_kota_detect_qsdk_or_oem()` | `314–323` | 10L |
| `_kota_mtd_firmware_bytes()` | `325–339` | 15L |
| `_kota_branch_prefix()` | `341–344` | 4L |
| `_kota_storage_mb()` | `346–366` | 21L |
| `ark_kernel_ota_check_json()` | `368–567` | 200L |
| `_kota_download_github_bin()` | `569–595` | 27L |
| `_kota_worker_run()` | `597–716` | 120L |
| `handle_kernel_ota()` | `718–825` | 108L |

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

### `root/usr/lib/ark/modules/network.sh` (3783 linhas, 15 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_check_lan_lockout()` | `20–58` | 39L |
| `_ark_pppoe_profiles_json()` | `60–82` | 23L |
| `_ark_sqm_set_ptm_opt()` | `84–104` | 21L |
| `_ark_apply_sqm_framing_to_section()` | `106–140` | 35L |
| `ark_encode_dhcp_clientid()` | `142–188` | 47L |
| `apply_wan_proto()` | `190–455` | 266L |
| `apply_wan_modem_access()` | `457–547` | 91L |
| `ark_cleanup_wan_vlan_device()` | `551–609` | 59L |
| `bind_uhttpd_to_lan_ip()` | `611–614` | 4L |
| `_ark_write_mwan_pbr_rule()` | `616–636` | 21L |
| `mwan3_toggle()` | `638–691` | 54L |
| `mwan_status_fast()` | `693–769` | 77L |
| `_ark_lan_status_raw()` | `771–822` | 52L |
| `lan_status_fast()` | `824–838` | 15L |
| `handle_network()` | `840–3783` | 2944L |

### `root/usr/lib/ark/modules/network_ipv6_mwan.sh` (3066 linhas, 39 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_net_has_active_wifi_ssid()` | `17–32` | 16L |
| `autowan_can_convert()` | `34–68` | 35L |
| `get_physical_wan_dev()` | `70–109` | 40L |
| `autowan_can_convert_wan_json()` | `111–178` | 68L |
| `system_network_mode_get()` | `180–234` | 55L |
| `_ark_rescue_ip_collides()` | `236–251` | 16L |
| `_ark_pick_safe_rescue_ip()` | `253–269` | 17L |
| `system_network_mode_set()` | `271–828` | 558L |
| `_ark_find_fw_rule_by_name()` | `830–847` | 18L |
| `_ark_ipv6_sync_rfc9096()` | `849–860` | 12L |
| `restore_ipv6_firewall_rules()` | `862–948` | 87L |
| `ark_ensure_ipv6_dhcpv6_client()` | `950–971` | 22L |
| `enable_ipv6_dual_stack()` | `973–1106` | 134L |
| `ark_reconcile_dhcp_v6only_devices()` | `1108–1139` | 32L |
| `ark_has_per_device_ipv6_only()` | `1141–1159` | 19L |
| `ark_sync_ipv6_doh_fastfail()` | `1161–1186` | 26L |
| `_ark_nat64_sync_offload()` | `1188–1246` | 59L |
| `ark_sync_nat64_jool()` | `1248–1306` | 59L |
| `ark_sync_lan_ipv6_dns()` | `1308–1435` | 128L |
| `ark_release_per_device_ipv6_only_dhcp()` | `1437–1470` | 34L |
| `clean_ipv6_selective_firewall()` | `1472–1508` | 37L |
| `sync_ipv6_selective_firewall()` | `1510–1749` | 240L |
| `ark_has_multi_wan()` | `1751–1765` | 15L |
| `sync_nptv6_firewall()` | `1767–1784` | 18L |
| `clean_nptv6_firewall()` | `1786–1808` | 23L |
| `save_pre_clat_state()` | `1810–1830` | 21L |
| `ark_register_cloudflare_warp_v6()` | `1832–1888` | 57L |
| `sync_ipv6_clat_tunnel()` | `1890–2024` | 135L |
| `clean_ipv6_clat_tunnel()` | `2026–2102` | 77L |
| `set_ipv6_mode()` | `2104–2264` | 161L |
| `set_ipv6_relay()` | `2266–2323` | 58L |
| `toggle_ipv6_device()` | `2325–2347` | 23L |
| `get_ipv6_status()` | `2349–2426` | 78L |
| `disable_ipv6_full()` | `2430–2515` | 86L |
| `mwan3_reorder_rules()` | `2517–2573` | 57L |
| `get_configured_ping_track_ips()` | `2575–2613` | 39L |
| `_ark_mwan3_active_wans()` | `2615–2640` | 26L |
| `ensure_mwan3_ark_config()` | `2642–3028` | 387L |
| `mwan3_sync_lifecycle()` | `3030–3065` | 36L |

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

### `root/usr/lib/ark/modules/rrm.sh` (2975 linhas, 76 funções)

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
| `ark_ap_restore_dhcp_lan()` | `515–587` | 73L |
| `ark_ap_suspend_l3_uci()` | `590–630` | 41L |
| `ark_ap_restore_l3_uci()` | `633–682` | 50L |
| `ark_ap_ensure_log_size()` | `685–711` | 27L |
| `ark_ap_restore_log_size()` | `714–726` | 13L |
| `_ark_cluster_sha256_stdin()` | `733–743` | 11L |
| `_ark_cluster_str_to_hex()` | `746–754` | 9L |
| `_ark_cluster_hex_to_oct()` | `757–775` | 19L |
| `ark_cluster_hmac_sha256()` | `780–840` | 61L |
| `ark_cluster_const_eq()` | `843–869` | 27L |
| `ark_cluster_node_id()` | `872–892` | 21L |
| `ark_cluster_sign_auth_header()` | `895–908` | 14L |
| `_ark_cluster_valid_ip()` | `911–921` | 11L |
| `_ark_rrm_json_get_str()` | `924–955` | 32L |
| `_ark_rrm_json_get_scalar()` | `958–983` | 26L |
| `_ark_cluster_ca_bundle()` | `985–997` | 13L |
| `ark_cluster_save_master_cert()` | `999–1015` | 17L |
| `_ark_cluster_fetch_raw()` | `1019–1054` | 36L |
| `ark_cluster_http_call()` | `1058–1132` | 75L |
| `_ark_rrm_radio_by_band()` | `1138–1149` | 12L |
| `_ark_rrm_width_from_htmode()` | `1151–1159` | 9L |
| `_ark_rrm_radio_ap_ifnames()` | `1161–1228` | 68L |
| `_ark_rrm_radio_ifname()` | `1230–1236` | 7L |
| `_ark_rrm_detect_backhaul()` | `1238–1251` | 14L |
| `_ark_cluster_peers_rebuild_locked()` | `1253–1296` | 44L |
| `ark_cluster_peer_upsert()` | `1299–1369` | 71L |
| `ark_cluster_peers_json()` | `1372–1387` | 16L |
| `_ark_rrm_wpad_caps_bool()` | `1389–1395` | 7L |
| `ark_cluster_send_heartbeat()` | `1398–1434` | 37L |
| `_ark_rrm_parse_iwinfo()` | `1441–1452` | 12L |
| `_ark_rrm_parse_stations_and_chd()` | `1455–1488` | 34L |
| `_ark_rrm_local_radios_compact_json()` | `1491–1543` | 53L |
| `ark_rrm_collect_local_telemetry()` | `1547–1650` | 104L |
| `ark_rrm_snap_tx()` | `1657–1678` | 22L |
| `ark_rrm_apply_live_txpower()` | `1682–1753` | 72L |
| `_ark_rrm_csa_center_freq()` | `1756–1782` | 27L |
| `ark_rrm_apply_csa()` | `1786–1872` | 87L |
| `ark_rrm_apply_plan_payload()` | `1875–1959` | 85L |
| `ark_rrm_save_rollback_snapshot()` | `1962–1989` | 28L |
| `_ark_rrm_restore_rollback_snapshot_unlocked()` | `1992–2045` | 54L |
| `ark_rrm_restore_rollback_snapshot()` | `2047–2049` | 3L |
| `_ark_rrm_dfs_cac_in_progress()` | `2052–2066` | 15L |
| `_ark_rrm_any_radio_channel_zero()` | `2069–2086` | 18L |
| `_ark_rrm_rollback_watchdog_loop()` | `2090–2133` | 44L |
| `ark_rrm_schedule_rollback()` | `2137–2161` | 25L |
| `ark_rrm_ack_plan()` | `2164–2189` | 26L |
| `_ark_rrm_sample_net_bytes()` | `2195–2210` | 16L |
| `ark_rrm_quiet_window_tick()` | `2213–2253` | 41L |
| `ark_rrm_posix_fallback_simulate()` | `2256–2398` | 143L |
| `ark_rrm_posix_fallback_apply()` | `2401–2463` | 63L |
| `_ark_rrm_normalize_quiet_hour()` | `2469–2494` | 26L |
| `_ark_rrm_sync_quiet_cron()` | `2496–2526` | 31L |
| `_ark_rrm_detect_role()` | `2528–2539` | 12L |
| `_ark_rrm_enrich_peers_rssi()` | `2542–2657` | 116L |
| `ark_rrm_rpc_status()` | `2660–2707` | 48L |
| `ark_rrm_rpc_config_set()` | `2710–2808` | 99L |
| `_ark_rrm_run_ucode()` | `2811–2833` | 23L |
| `ark_rrm_rpc_simulate()` | `2836–2841` | 6L |
| `ark_rrm_rpc_apply()` | `2844–2875` | 32L |
| `ark_cluster_rpc_reconnect()` | `2880–2949` | 70L |
| `ark_cluster_rpc_peers()` | `2952–2954` | 3L |
| `handle_rrm()` | `2957–2975` | 19L |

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

### `root/usr/lib/ark/modules/speedify.sh` (1718 linhas, 70 funções)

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
| `_speedify_wan_ifaces()` | `662–666` | 5L |
| `speedify_restore_wans_state()` | `668–706` | 39L |
| `speedify_prepare_runtime_network()` | `708–765` | 58L |
| `speedify_auto_prepare_wan2()` | `767–785` | 19L |
| `speedify_prepare_wans()` | `787–843` | 57L |
| `speedify_status_json()` | `845–879` | 35L |
| `speedify_cli_action()` | `881–904` | 24L |
| `speedify_wait_tunnel()` | `906–914` | 9L |
| `speedify_route_ok()` | `916–922` | 7L |
| `speedify_wait_route()` | `924–932` | 9L |
| `mwan3_service_running()` | `934–936` | 3L |
| `speedify_pause_mwan3()` | `938–947` | 10L |
| `speedify_restore_mwan3()` | `949–960` | 12L |
| `speedify_configure_downstream_subnets()` | `962–976` | 15L |
| `speedify_pause_offload()` | `978–998` | 21L |
| `speedify_restore_offload()` | `1000–1023` | 24L |
| `speedify_safe_connect()` | `1025–1058` | 34L |
| `speedify_watchdog()` | `1060–1077` | 18L |
| `speedify_safe_disconnect()` | `1079–1101` | 23L |
| `speedify_stop_runtime()` | `1103–1153` | 51L |
| `speedify_start_ui_helper()` | `1155–1159` | 5L |
| `speedify_adapter_valid()` | `1161–1161` | 1L |
| `speedify_mask_email()` | `1163–1174` | 12L |
| `speedify_pairing_json()` | `1176–1198` | 23L |
| `speedify_user_json()` | `1200–1219` | 20L |
| `speedify_autostart_set()` | `1221–1234` | 14L |
| `speedify_recover_runtime()` | `1236–1264` | 29L |
| `speedify_power_set()` | `1266–1347` | 82L |
| `speedify_autostart_run()` | `1349–1377` | 29L |
| `speedify_cli_path()` | `1379–1399` | 21L |
| `speedify_runtime_running()` | `1401–1401` | 1L |
| `speedify_supported()` | `1403–1416` | 14L |
| `speedify_external_target()` | `1418–1427` | 10L |
| `speedify_storage_json()` | `1429–1448` | 20L |
| `speedify_state_value()` | `1450–1458` | 9L |
| `speedify_uninstall()` | `1460–1529` | 70L |
| `handle_speedify()` | `1533–1714` | 182L |

### `root/usr/lib/ark/modules/sqm.sh` (3772 linhas, 58 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_has_cake_mq()` | `16–19` | 4L |
| `ark_has_auto_dscp()` | `21–29` | 9L |
| `ark_has_ctinfo()` | `31–35` | 5L |
| `ark_has_l4s_dscp()` | `37–45` | 9L |
| `_ark_opt_has()` | `47–49` | 3L |
| `ark_apply_ingress_voice_tin_filters()` | `51–132` | 82L |
| `ark_restore_sqm_gaming_dns()` | `134–184` | 51L |
| `ark_sync_sqm_gaming_dns()` | `186–262` | 77L |
| `ark_sqm_apply_link_caps()` | `264–289` | 26L |
| `ark_promote_cake_mq()` | `291–524` | 234L |
| `ark_get_sqm_engine()` | `526–550` | 25L |
| `ark_apply_sqm_engine_to_section()` | `552–569` | 18L |
| `get_system_hardware_sqm_audit()` | `571–744` | 174L |
| `sqm_apply_upload_only()` | `746–780` | 35L |
| `ensure_qos_equipe()` | `782–792` | 11L |
| `_ark_sqm_media_norm_fallback()` | `794–812` | 19L |
| `_ark_sqm_wan_media()` | `814–838` | 25L |
| `_ark_sqm_wan_framing()` | `840–904` | 65L |
| `ark_sqm_cpu_cake_ceiling_kbps()` | `906–946` | 41L |
| `ark_sqm_gso_opt()` | `948–960` | 13L |
| `ark_sqm_egress_wash_opt()` | `962–972` | 11L |
| `ark_sqm_ack_filter_opt()` | `974–997` | 24L |
| `ark_sqm_ingress_rtt_opt()` | `999–1030` | 32L |
| `ark_sqm_ingress_mode_opt()` | `1032–1060` | 29L |
| `ark_sqm_ifb_cake_mq_min_kbps()` | `1062–1101` | 40L |
| `ark_get_cake_ingress_mode()` | `1103–1116` | 14L |
| `ark_sqm_ingress_diffserv_cutoff_kbps()` | `1118–1181` | 64L |
| `ark_cake_use_besteffort_ingress()` | `1183–1197` | 15L |
| `ark_qdisc_opt_swap()` | `1199–1225` | 27L |
| `ensure_sqm_section()` | `1227–1520` | 294L |
| `sqm_section_for_network()` | `1522–1529` | 8L |
| `ark_network_for_sqm_section()` | `1531–1538` | 8L |
| `_ark_valid_margin_pct()` | `1540–1545` | 6L |
| `ark_valid_margin_mode()` | `1547–1565` | 19L |
| `ark_sqm_calc_rate_with_margin()` | `1567–1607` | 41L |
| `ark_wan_sqm_sync_from_plan()` | `1609–1685` | 77L |
| `ark_wan_plan_sync_from_sqm()` | `1687–1709` | 23L |
| `_ark_sync_guest_qos_enabled()` | `1711–1722` | 12L |
| `apply_guest_tc_limit()` | `1724–1763` | 40L |
| `ark_sqm_save_offload_state()` | `1765–1817` | 53L |
| `sync_sqm_flow_offload()` | `1819–1940` | 122L |
| `ark_sqm_purge_dev_runtime()` | `1942–1959` | 18L |
| `ark_sync_lan_selective_offload()` | `1961–2069` | 109L |
| `ark_sqm_autorate_toggle()` | `2071–2089` | 19L |
| `ark_sqm_autorate_step()` | `2091–2326` | 236L |
| `ark_sqm_autorate_status()` | `2328–2355` | 28L |
| `ark_sqm_verify_device()` | `2357–2380` | 24L |
| `ark_sqm_verify_queues()` | `2382–2409` | 28L |
| `ark_sqm_sync_memory_limits()` | `2411–2439` | 29L |
| `_ark_sqm_sync_memlimit_after_promote()` | `2441–2450` | 10L |
| `get_sqm_resource_plan()` | `2452–2464` | 13L |
| `ark_sqm_restart_checked()` | `2466–2471` | 6L |
| `_ark_sync_shaper_ctl_from_sqm_section()` | `2473–2507` | 35L |
| `ark_sqm_select_engine()` | `2509–2596` | 88L |
| `ark_sqm_set_cake_ingress_mode()` | `2598–2654` | 57L |
| `ark_sqm_disable_stale_queues()` | `2656–2664` | 9L |
| `ark_sqm_sync_feature_state()` | `2666–2674` | 9L |
| `handle_sqm()` | `2676–3772` | 1097L |

### `root/usr/lib/ark/modules/starlink.sh` (609 linhas, 8 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `starlink_cgnat_ipv4()` | `14–16` | 3L |
| `starlink_active_wan_get()` | `18–35` | 18L |
| `starlink_active_wan_set()` | `37–61` | 25L |
| `starlink_wan_port()` | `63–76` | 14L |
| `starlink_wan_table()` | `78–91` | 14L |
| `starlink_setup_policy_routing()` | `93–281` | 189L |
| `starlink_public_list_json()` | `283–314` | 32L |
| `handle_starlink()` | `316–609` | 294L |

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

### `root/usr/lib/ark/modules/system.sh` (2751 linhas, 35 funções)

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
| `nat_status_json()` | `649–733` | 85L |
| `_ark_nat_fullcone_sync_offload()` | `735–780` | 46L |
| `nat_fullcone_set()` | `782–956` | 175L |
| `nat_stun_probe_json()` | `958–1036` | 79L |
| `dns_turbo_status_json()` | `1243–1313` | 71L |
| `dns_turbo_save()` | `1315–1481` | 167L |
| `dns_turbo_doh_toggle()` | `1483–1569` | 87L |
| `_ark_dns_now_ms()` | `1571–1580` | 10L |
| `_ark_dns_probe_single()` | `1582–1623` | 42L |
| `dns_turbo_benchmark_json()` | `1625–1717` | 93L |
| `network_capacity_status_json()` | `1719–1736` | 18L |
| `network_capacity_save()` | `1738–1859` | 122L |
| `system_perf_save()` | `1861–2083` | 223L |
| `system_processes_telemetry()` | `2087–2099` | 13L |
| `system_memory_purge()` | `2101–2113` | 13L |
| `system_storage_purge()` | `2115–2130` | 16L |
| `zram_status_json()` | `2133–2180` | 48L |
| `zram_toggle()` | `2182–2242` | 61L |
| `get_ntp_status()` | `2248–2281` | 34L |
| `ntp_sync_browser()` | `2285–2360` | 76L |
| `ntp_configure_smart()` | `2362–2399` | 38L |
| `ntp_intercept_toggle()` | `2401–2429` | 29L |
| `time_save_clock()` | `2431–2443` | 13L |
| `handle_system()` | `2445–2747` | 303L |

### `root/usr/lib/ark/modules/system_hardware_leds.sh` (2138 linhas, 15 funções)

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
| `get_system_hardware_info_raw()` | `1643–2113` | 471L |
| `get_system_hardware_info()` | `2115–2137` | 23L |

### `root/usr/lib/ark/modules/vpn.sh` (2583 linhas, 58 funções)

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
| `_wgclient_offload_guard_restore()` | `541–564` | 24L |
| `_wgclient_dns_apply()` | `566–598` | 33L |
| `_wgclient_dns_restore()` | `600–619` | 20L |
| `wireguard_status_json()` | `621–724` | 104L |
| `wireguard_firewall_setup()` | `726–889` | 164L |
| `wireguard_client_detect_admin_ports()` | `891–914` | 24L |
| `wireguard_client_firewall_setup()` | `916–1060` | 145L |
| `wireguard_firewall_cleanup()` | `1062–1161` | 100L |
| `wireguard_server_setup()` | `1163–1205` | 43L |
| `wireguard_enable()` | `1207–1227` | 21L |
| `wireguard_disable()` | `1229–1251` | 23L |
| `wireguard_autostart_toggle()` | `1253–1279` | 27L |
| `_wg_valid_endpoint()` | `1281–1317` | 37L |
| `wireguard_peer_add()` | `1319–1575` | 257L |
| `wireguard_peer_delete()` | `1577–1616` | 40L |
| `wireguard_peer_qr()` | `1618–1667` | 50L |
| `b64_decode_str()` | `1669–1700` | 32L |
| `b64_encode_file()` | `1702–1717` | 16L |
| `wireguard_client_validate_ranges()` | `1719–1732` | 14L |
| `wireguard_client_access_set()` | `1734–1766` | 33L |
| `wireguard_client_killswitch_set()` | `1768–1780` | 13L |
| `_wg_conf_get_val()` | `1782–1803` | 22L |
| `_wg_conf_get_all_vals()` | `1805–1829` | 25L |
| `_wg_valid_key()` | `1831–1836` | 6L |
| `_wg_valid_cidr()` | `1838–1858` | 21L |
| `_wg_valid_hostname()` | `1860–1875` | 16L |
| `_wg_valid_awg_h()` | `1877–1894` | 18L |
| `_wireguard_client_import_impl()` | `1896–2223` | 328L |
| `wireguard_client_import()` | `2225–2252` | 28L |
| `wireguard_client_conf_get_json()` | `2254–2260` | 7L |
| `wireguard_client_status_json()` | `2262–2363` | 102L |
| `wireguard_client_toggle()` | `2365–2441` | 77L |
| `wireguard_client_delete()` | `2443–2494` | 52L |
| `handle_vpn()` | `2498–2579` | 82L |

### `root/usr/lib/ark/modules/wifi.sh` (3984 linhas, 39 funções)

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
| `wifi_qca_apply_roaming_tuning()` | `588–625` | 38L |
| `wifi_enhancer_cleanup_lock()` | `627–646` | 20L |
| `wifi_enhancer_run_upgrade()` | `648–864` | 217L |
| `_wifi_save_and_set_rekey()` | `866–882` | 17L |
| `_wifi_restore_rekey()` | `884–895` | 12L |
| `_wifi_key_sfx()` | `897–899` | 3L |
| `_wifi_snap_save()` | `901–907` | 7L |
| `_wifi_snap_restore()` | `909–920` | 12L |
| `_wifi_supports_mu_edca_uci()` | `922–931` | 10L |
| `_wifi_mod_set_wed()` | `932–940` | 9L |
| `_wifi_sync_he_mu_edca_timers()` | `942–958` | 17L |
| `_wifi_htmode_for_width()` | `960–962` | 3L |
| `_wifi_clear_11r_opts()` | `964–971` | 8L |
| `_wifi_sanitize_security_opts()` | `973–1009` | 37L |
| `_wifi_primary_ap_for_radio()` | `1011–1031` | 21L |
| `_wifi_usteer_apply_wireless_kv()` | `1033–1070` | 38L |
| `wifi_mlo_status()` | `1072–1116` | 45L |
| `wifi_mlo_toggle()` | `1118–1277` | 160L |
| `handle_wifi()` | `1279–3984` | 2706L |

### `root/usr/lib/ark/pppoe-turbo.sh` (394 linhas, 5 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_pppoe_bras_vendor()` | `12–41` | 30L |
| `_ark_pppoe_sid_to_hex()` | `43–100` | 58L |
| `ark_pppoe_xray_json()` | `102–216` | 115L |
| `ark_pppoe_passive_mtu_heal()` | `218–352` | 135L |
| `ark_pppoe_classify_log()` | `354–394` | 41L |

### `root/usr/lib/ark/qos-ingress.sh` (52 linhas, 1 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_qos_ingress_policy()` | `7–52` | 46L |

### `root/usr/lib/ark/qos-resources.sh` (474 linhas, 15 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `ark_qos_memory_kb()` | `6–12` | 7L |
| `ark_qos_total_budget_kb()` | `14–23` | 10L |
| `ark_qos_module_present()` | `25–33` | 9L |
| `ark_qos_mq_candidate()` | `35–48` | 14L |
| `ark_kernel_accel_mode()` | `50–57` | 8L |
| `ark_kernel_caps_load()` | `59–200` | 142L |
| `ark_kernel_sfo_sysfs_set()` | `202–219` | 18L |
| `ark_kernel_mtk_sysfs_sync()` | `221–249` | 29L |
| `ark_qos_egress_mq_eligible()` | `251–299` | 49L |
| `ark_qos_shaper_units()` | `301–394` | 94L |
| `ark_qos_direction_budget_bytes()` | `396–403` | 8L |
| `ark_qos_cake_memlimit()` | `405–413` | 9L |
| `ark_qos_ctinfo_fallback()` | `415–418` | 4L |
| `ark_qos_install_ctinfo()` | `420–443` | 24L |
| `ark_sqm_restart_with_accel()` | `446–474` | 29L |

### `root/usr/lib/ark/roaming.sh` (694 linhas, 22 funções)

| Função | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `_ark_roaming_uci()` | `16–30` | 15L |
| `_ark_roaming_radio_band()` | `32–76` | 45L |
| `_ark_roaming_all_radios_disabled()` | `79–94` | 16L |
| `ark_usteer_expected_local_mode()` | `97–112` | 16L |
| `ark_usteer_expected_ssids()` | `119–154` | 36L |
| `ark_usteer_configured_ssids()` | `157–202` | 46L |
| `ark_usteer_ssids_dirty()` | `205–211` | 7L |
| `ark_usteer_sync_ssids()` | `216–238` | 23L |
| `_ark_roaming_is_qsdk()` | `241–250` | 10L |
| `ark_roaming_profile()` | `253–260` | 8L |
| `ark_roaming_expected_beacon_report()` | `263–269` | 7L |
| `ark_roaming_target_rekey()` | `273–286` | 14L |
| `ark_roaming_iface_wants_11r()` | `291–334` | 44L |
| `ark_roaming_apply_6g_discovery()` | `337–353` | 17L |
| `ark_roaming_apply_11r_iface()` | `356–399` | 44L |
| `ark_usteer_expected_param()` | `402–452` | 51L |
| `ark_usteer_needs_calibration()` | `455–475` | 21L |
| `ark_usteer_apply_defaults()` | `478–503` | 26L |
| `ark_roaming_target_max_inactivity()` | `506–518` | 13L |
| `_ark_roaming_uci_set_if_diff()` | `520–529` | 10L |
| `_ark_roaming_uci_del_if_set()` | `531–540` | 10L |
| `ark_roaming_upgrade_migrate()` | `546–694` | 149L |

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

### `src/modules/kernel_ota.js` (447 linhas, 6 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.kernelOtaPanel()` | `2–37` | 36L |
| `this.openKernelOtaModal()` | `38–49` | 12L |
| `this.checkKernelOta()` | `50–76` | 27L |
| `this.renderKernelOtaResult()` | `77–247` | 171L |
| `this.openKernelOtaConfirmModal()` | `248–399` | 152L |
| `this.pollKernelOta()` | `400–447` | 48L |

### `src/modules/lifecycle.js` (1689 linhas, 35 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.isArkShaperCapable()` | `8–19` | 12L |
| `this.resolveSqmEngine()` | `20–43` | 24L |
| `this._mapLangToken()` | `44–51` | 8L |
| `this._resolveBrowserLang()` | `52–64` | 13L |
| `this._resolveEffectiveLang()` | `65–84` | 20L |
| `this.fetchCapabilities()` | `85–236` | 152L |
| `this._scheduleCapabilitiesRetry()` | `237–270` | 34L |
| `this.feature()` | `271–276` | 6L |
| `this.themeColor()` | `277–281` | 5L |
| `this.applyAppearance()` | `282–297` | 16L |
| `this.triggerImmediateRefresh()` | `298–327` | 30L |
| `this.switchProfile()` | `328–375` | 48L |
| `this.applyBrand()` | `376–380` | 5L |
| `this._hasValidCachedCaps()` | `381–395` | 15L |
| `this._safeTracked()` | `396–410` | 15L |
| `this._mergeDeviceStationsIntoAssoc()` | `411–435` | 25L |
| `this._scheduleDeferredHydration()` | `436–504` | 69L |
| `this.load()` | `505–534` | 30L |
| `this._isDevicesPanelVisible()` | `535–539` | 5L |
| `this._isWifiPanelVisible()` | `540–544` | 5L |
| `this._getIdleMs()` | `545–548` | 4L |
| `this._stopLifecycleTimers()` | `549–561` | 13L |
| `this.fetchData()` | `562–864` | 303L |
| `this.fetchDataTimed()` | `865–875` | 11L |
| `this.calculateRates()` | `876–919` | 44L |
| `this.deviceRates()` | `920–1000` | 81L |
| `this.devicesExpanded()` | `1001–1004` | 4L |
| `this.isEconomicHardware()` | `1005–1018` | 14L |
| `this.adaptiveRefreshSeconds()` | `1019–1031` | 13L |
| `this.updateRefreshSummary()` | `1032–1052` | 21L |
| `this.scheduleAdaptiveRefresh()` | `1053–1100` | 48L |
| `this.update()` | `1101–1502` | 402L |
| `this.updateClockAndDate()` | `1503–1535` | 33L |
| `this.startClockTicker()` | `1536–1543` | 8L |
| `this.updateDoctorStatus()` | `1544–1689` | 146L |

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

### `src/modules/network.js` (3790 linhas, 21 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.updateWan()` | `3–101` | 99L |
| `this.updateLan()` | `102–114` | 13L |
| `this.updateMwanMode()` | `115–236` | 122L |
| `this.updateHistory()` | `237–265` | 29L |
| `this.setMwanMode()` | `266–288` | 23L |
| `this.toggleMwan3()` | `289–357` | 69L |
| `this.toggleIgmp()` | `358–406` | 49L |
| `this.isGamerSqmEnabled()` | `407–419` | 13L |
| `this.syncGamerSqmUi()` | `420–487` | 68L |
| `this._executeGamerSqmToggle()` | `488–559` | 72L |
| `this.setGamerSqmState()` | `560–643` | 84L |
| `this.toggleSqm()` | `644–648` | 5L |
| `this.selectSqmEngine()` | `649–742` | 94L |
| `this.toggleWaveformAplus()` | `743–776` | 34L |
| `this.toggleGamingPorts()` | `777–812` | 36L |
| `this.togglePacketSteering()` | `813–846` | 34L |
| `this._buildMarginControlBar()` | `847–1142` | 296L |
| `this.editSqmLimits()` | `1143–2404` | 1262L |
| `this.editWan()` | `2405–3301` | 897L |
| `this.showPppoeLogsModal()` | `3302–3470` | 169L |
| `this.showLatencyTargetModal()` | `3471–3790` | 320L |

### `src/modules/network_modals.js` (1715 linhas, 9 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.showWanOptimizationsModal()` | `3–675` | 673L |
| `this.editLan()` | `676–931` | 256L |
| `this.disableIpv6Full()` | `932–953` | 22L |
| `this.showIpv6Modal()` | `954–1253` | 300L |
| `this.showAddMwanRuleModal()` | `1254–1439` | 186L |
| `this.deleteMwanRule()` | `1440–1469` | 30L |
| `this.toggleMwanRule()` | `1470–1494` | 25L |
| `this.toggleMwanTorrentPreset()` | `1495–1520` | 26L |
| `this.showMwanTorrentModal()` | `1521–1715` | 195L |

### `src/modules/render.js` (3677 linhas, 17 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.render()` | `3–2451` | 2449L |
| `this.renderMwanRulesSection()` | `2452–2619` | 168L |
| `this.renderV2DoctorStrip()` | `2620–2650` | 31L |
| `this.renderV2QuickStatusStrip()` | `2651–2681` | 31L |
| `this.renderV2SwitchPortsCard()` | `2682–2700` | 19L |
| `this.renderV3SystemHubCard()` | `2701–2738` | 38L |
| `this._resolveV3PrimaryTab()` | `2739–2744` | 6L |
| `this.renderV3BottomNav()` | `2745–2780` | 36L |
| `this.renderV2CategoryTabs()` | `2781–2820` | 40L |
| `this.toggleV2MobileSidebar()` | `2821–2829` | 9L |
| `this.switchV2Panel()` | `2830–2965` | 136L |
| `this.renderV2CockpitStatusOverview()` | `2966–3065` | 100L |
| `this.setupV2CockpitLayout()` | `3066–3419` | 354L |
| `this._pluginLifecycleSig()` | `3420–3436` | 17L |
| `this.renderPluginLifecycleBar()` | `3437–3521` | 85L |
| `this.applyFeatureVisibilityAndLifecycle()` | `3522–3652` | 131L |
| `this.applyIpv6Mode()` | `3653–3677` | 25L |

### `src/modules/render_tabs.js` (730 linhas, 6 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.hydrateLazyCardsIn()` | `5–13` | 9L |
| `this.renderV2LuciDrawer()` | `14–132` | 119L |
| `this.toggleV2LuciDrawer()` | `133–149` | 17L |
| `this.filterV2LuciDrawer()` | `150–161` | 12L |
| `this.updateV2CockpitStatus()` | `162–566` | 405L |
| `this.showNtpModal()` | `567–730` | 164L |

### `src/modules/rrm.js` (260 linhas, 9 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.rrmCard()` | `73–128` | 56L |
| `this._rrmDom()` | `129–149` | 21L |
| `this.updateRrmUI()` | `150–168` | 19L |
| `this._rrmRpc()` | `169–184` | 16L |
| `this.saveRrmConfig()` | `185–190` | 6L |
| `this.reconnectRrmCluster()` | `191–207` | 17L |
| `this.applyRrmPlan()` | `208–212` | 5L |
| `this._rrmSim()` | `213–245` | 33L |
| `this.openRrmSimulateModal()` | `246–260` | 15L |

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

### `src/modules/system.js` (3845 linhas, 55 métodos)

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
| `this.selfUpdatePanel()` | `671–725` | 55L |
| `this.pollFeatureInstall()` | `726–754` | 29L |
| `this.showPackageInstallProgressModal()` | `755–901` | 147L |
| `this.loadMissingInstallLog()` | `902–904` | 3L |
| `this.pollMissingInstall()` | `905–913` | 9L |
| `this.installMissingFeatures()` | `914–949` | 36L |
| `this.installFeature()` | `950–994` | 45L |
| `this.useTheme()` | `995–1017` | 23L |
| `this.requestReboot()` | `1018–1022` | 5L |
| `this.showRebootConfirmation()` | `1023–1032` | 10L |
| `this.natCard()` | `1033–1110` | 78L |
| `this.updateNatStatus()` | `1111–1199` | 89L |
| `this.setNatFullconeMode()` | `1200–1209` | 10L |
| `this.runNatStunProbe()` | `1210–1243` | 34L |
| `this.upnpCard()` | `1244–1630` | 387L |
| `this.updateUpnpStatus()` | `1631–1802` | 172L |
| `this.saveUpnpSettings()` | `1803–1880` | 78L |
| `this.deleteUpnpLease()` | `1881–1890` | 10L |
| `this.clearUpnpLeases()` | `1891–1904` | 14L |
| `this.restartUpnpDaemon()` | `1905–1927` | 23L |
| `this.dmzCard()` | `1928–2015` | 88L |
| `this.updateDmzStatus()` | `2016–2102` | 87L |
| `this.showDmzModal()` | `2103–2383` | 281L |
| `this.showThermalModal()` | `2384–2426` | 43L |
| `this.showNetworkModeModal()` | `2427–2806` | 380L |
| `this.showNetworkModeConfirmation()` | `2807–2924` | 118L |
| `this.showHardwareModal()` | `2925–3155` | 231L |
| `this.showFeatureCenter()` | `3156–3617` | 462L |
| `this.refreshFeatureCenterRows()` | `3618–3642` | 25L |
| `this.isDevMode()` | `3643–3648` | 6L |
| `this.isShowUninstalledMenus()` | `3649–3654` | 6L |
| `this.toggleDevMode()` | `3655–3690` | 36L |
| `this.toggleShowUninstalledMenus()` | `3691–3722` | 32L |
| `this.confirmFeatureChange()` | `3723–3747` | 25L |
| `this.refreshChangedFeatureCard()` | `3748–3762` | 15L |
| `this.runFeatureMutation()` | `3763–3779` | 17L |
| `this.toggleFeatureState()` | `3780–3814` | 35L |
| `this.removeFeature()` | `3815–3845` | 31L |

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

### `src/modules/wifi.js` (3953 linhas, 34 métodos)

| Método da View LuCI | Linhas (`StartLine`–`EndLine`) | Tamanho |
| :--- | :--- | :--- |
| `this.updateWifi()` | `3–196` | 194L |
| `this.currentWifiChannels()` | `197–214` | 18L |
| `this.changeWifiPassword()` | `215–245` | 31L |
| `this.showAddWifiModal()` | `246–358` | 113L |
| `this.toggleWifiNetwork()` | `359–394` | 36L |
| `this._executeWifiToggle()` | `395–426` | 32L |
| `this.editWifiNetwork()` | `427–1108` | 682L |
| `this.showManualChannelsModal()` | `1109–1440` | 332L |
| `this.analyzeChannels()` | `1441–1501` | 61L |
| `this.toggleAutoChannels()` | `1502–1510` | 9L |
| `this.changeChannels()` | `1511–1534` | 24L |
| `this.optimizeIot()` | `1535–1564` | 30L |
| `this.optimizeDfs()` | `1565–1594` | 30L |
| `this.changeWifiWidth()` | `1595–1808` | 214L |
| `this.showTxPowerModal()` | `1809–1983` | 175L |
| `this.changeCountry()` | `1984–2096` | 113L |
| `this.toggleWps()` | `2097–2122` | 26L |
| `this.triggerWpsPbc()` | `2123–2156` | 34L |
| `this.toggleRoaming()` | `2157–2178` | 22L |
| `this.toggleUsteer()` | `2179–2230` | 52L |
| `this.ensureRoamRebindSection()` | `2231–2324` | 94L |
| `this.updateRoamRebindUI()` | `2325–2415` | 91L |
| `this.toggleRoamRebind()` | `2416–2442` | 27L |
| `this.triggerRoamRebind()` | `2443–2465` | 23L |
| `this.resetRoamRebindQuarantine()` | `2466–2488` | 23L |
| `this.toggleWifi6Accel()` | `2489–2512` | 24L |
| `this.toggleWifiMlo()` | `2513–2535` | 23L |
| `this.confirmMultiRouterAction()` | `2536–2587` | 52L |
| `this.toggleTxBalance()` | `2588–2615` | 28L |
| `this._applyTxBalance()` | `2616–2640` | 25L |
| `this.showMeshModal()` | `2641–2780` | 140L |
| `this.updateWifiEnhancerUI()` | `2781–2823` | 43L |
| `this.showWifiEnhancerModal()` | `2824–3015` | 192L |
| `this.showSatelliteWizardModal()` | `3016–3953` | 938L |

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

