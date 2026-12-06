# Referências Primárias Verificadas — Fase 0 (ARK Router v2.2.31)

**Data de verificação direta (`curl -sL`):** `2026-12-06`  
Todas as URLs abaixo foram efetivamente abertas e inspecionadas (nenhuma URL inferida ou não verificada).

---

## 1. OpenWrt Releases, Kernels e Build System

- OpenWrt Releases Index (`25.12.6`, `24.10.8`, `23.05.6`, `22.03.7`, `21.02.7`, `19.07.10`):  
  `https://downloads.openwrt.org/releases/`
- Linux Kernel Releases JSON (`mainline 7.4-rc5`, `stable 7.3.8`, `LTS 6.18.67 / 6.12.121 / 6.6.164 / 6.1.194`, `5.15/5.10 EOL`):  
  `https://www.kernel.org/releases.json`
- Kernel Patchver & Configs OpenWrt:
  - `openwrt-19.07` (`4.14.275`): `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/include/kernel-version.mk`
  - `openwrt-21.02` (`5.4.238`): `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-21.02/include/kernel-5.4`
  - `openwrt-22.03` (`5.10.221`): `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-22.03/include/kernel-5.10`
  - `openwrt-23.05` (`5.15.211`): `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-23.05/include/kernel-5.15`
  - `openwrt-24.10` (`6.6.159`, `CONFIG_HZ=100`):  
    `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/include/kernel-6.6`  
    `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/target/linux/generic/config-6.6`  
    `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/target/linux/mediatek/Makefile`  
    `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/target/linux/mediatek/filogic/target.mk`  
    `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/target/linux/qualcommax/Makefile`
  - `openwrt-25.12` (`6.12.120`, `CONFIG_HZ=100`):  
    `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/kernel-6.12`  
    `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/config-6.12`  
    `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/mediatek/Makefile`  
    `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/mediatek/filogic/target.mk`  
    `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/qualcommax/Makefile`
- Default Firewall (`fw3` -> `fw4`) & Packaging (`postinst`, `apk-tools 3.0.5`):
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-21.02/include/target.mk`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-22.03/include/target.mk`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/target.mk`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/apk/Makefile`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/system/apk/Makefile`

---

## 2. Boot, `procd`, `base-files`, `uci-defaults`, `sysctl.d` e `hotplug`

- `procd` (`STATE_UBUS`, `rcS` ordem lexicográfica, `hotplug.json`):
  - `https://raw.githubusercontent.com/openwrt/procd/58eb263d5abe03f8c1280bdfa65a3b052614215d/state.c`
  - `https://raw.githubusercontent.com/openwrt/procd/58eb263d5abe03f8c1280bdfa65a3b052614215d/rcS.c`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/hotplug.json`
- `base-files` (`inittab`, `rc.common`, `functions.sh`, `boot`, `sysfixtime`, `system`, `sysctl`, `done`, `led`, `gpio_switch`, `umount`, `hotplug-call`, `net/00-sysctl`, `config_generate`):
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/inittab`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/rc.common`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/functions.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/base-files/files/etc/init.d/boot`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/boot`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/boot`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/preinit/82_config_generate`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/config_generate`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysfixtime`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/sysfixtime`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysctl`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/sysctl`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/hotplug.d/net/00-sysctl`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/hotplug.d/net/00-sysctl`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/sbin/hotplug-call`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/system`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/done`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/led`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/gpio_switch`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/umount`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/functions/uci-defaults.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/system/urngd/files/urngd.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/system/ubox/files/log.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/system/rpcd/files/rpcd.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/utils/busybox/files/cron`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/utils/busybox/files/sysntpd`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/utils/busybox/files/ntpd-hotplug`
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/themes/luci-theme-bootstrap/root/etc/uci-defaults/30_luci-theme-bootstrap`
- `sysctl.d` stock:
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/sysctl.d/10-default.conf`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/sysctl.d/10-default.conf`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/linux/files/sysctl-nf-conntrack.conf`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/kernel/linux/files/sysctl-nf-conntrack.conf`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/kernel/linux/files/sysctl-br-netfilter.conf`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/kernel/linux/files/sysctl-tcp-bbr.conf`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.sysctl`

---

## 3. Networking (`netifd`, `packet_steering`, `ppp`, `firewall4`/`firewall3`, `odhcp6c`, `odhcpd`, `dnsmasq`)

- `netifd` e `packet_steering`:
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/etc/init.d/network`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/netifd/files/etc/init.d/network`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/etc/hotplug.d/iface/00-netstate`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/network/config/netifd/files/etc/hotplug.d/net/20-smp-tune`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-22.03/package/network/config/netifd/files/etc/hotplug.d/net/20-smp-packet-steering`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-23.05/package/network/config/netifd/files/etc/init.d/packet_steering`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/etc/init.d/packet_steering`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/netifd/files/etc/init.d/packet_steering`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/usr/libexec/network/packet-steering.uc`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/netifd/files/usr/libexec/network/packet-steering.uc`
- `ppp` (`pppd` -> `/lib/netifd/ppp-up`, `ppp6-up`, `/etc/ppp/ip-up.d/*`):
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/ppp.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp6-up`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/ppp/files/lib/netifd/ppp-up`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/ppp/files/lib/netifd/ppp-down`
- `firewall4` (`fw4`) & `firewall3` (`fw3`):
  - `https://raw.githubusercontent.com/openwrt/firewall4/18fc0ead19faf06b8ce7ec5be84957278e942dfa/root/etc/init.d/firewall` (`24.10`)
  - `https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/etc/init.d/firewall` (`25.12`)
  - `https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/sbin/fw4`
  - `https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/usr/share/firewall4/main.uc`
  - `https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/usr/share/ucode/fw4.uc`
  - `https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/usr/share/firewall4/templates/ruleset.uc`
  - `https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/etc/hotplug.d/iface/20-firewall`
  - `https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/etc/nftables.d/10-custom-filter-chains.nft`
  - `https://raw.githubusercontent.com/openwrt/firewall3/4cd7d4f36bea731bf901cb067456f1d460294926/main.c`
  - `https://raw.githubusercontent.com/openwrt/firewall3/4cd7d4f36bea731bf901cb067456f1d460294926/zones.c`
  - `https://raw.githubusercontent.com/openwrt/firewall3/4cd7d4f36bea731bf901cb067456f1d460294926/utils.c`
- `odhcp6c`, `odhcpd`, `dnsmasq`, `uhttpd`:
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/ipv6/odhcp6c/files/dhcpv6.script`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-21.02/package/network/ipv6/odhcp6c/files/dhcpv6.script`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/odhcpd/files/odhcpd.defaults`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/odhcpd/files/odhcpd.defaults`
  - `https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/config.c` (`24.10` — `piofolder`)
  - `https://raw.githubusercontent.com/openwrt/odhcpd/5d7be43f8b9dec0eb47e245cfab81108bb131273/src/config.c` (`25.12` — `piodir`)
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dnsmasq.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/network/services/dnsmasq/files/dnsmasq.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/uhttpd/files/uhttpd.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/uhttpd/files/ubus.default`

---

## 4. Wi-Fi (`hostapd`/`wpad`, `wifi-scripts`, `mac80211`, `mt76`, `usteer`)

- `hostapd` / `wpad` / `wifi-scripts`:
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/wpad.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/hostapd/files/wpad.init`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/hostapd.uc`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/hostapd/files/hostapd.uc`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/sbin/wifi`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files/sbin/wifi`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files/lib/netifd/wireless.uc`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files/lib/netifd/wireless-device.uc`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/hostapd.uc`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/ap.uc`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-device.json`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-iface.json`
  - `https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/wireless.c` (`24.10`)
- Drivers (`mac80211` backports, `mt76`) e `usteer`:
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/mac80211/Makefile`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/kernel/mac80211/Makefile`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/mt76/Makefile`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/kernel/mt76/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/usteer/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/usteer/Makefile`
  - `https://raw.githubusercontent.com/openwrt/usteer/1d6524c6e6b58853f053c7816249a8f68ad9b0e8/openwrt/usteer/files/etc/init.d/usteer`

---

## 5. Kernel Networking (`sch_cake`, `cake_mq`, `fq_codel`, `net_rx_action`, `nf_conntrack`, `mac80211`)

- Linux Kernel (`torvalds/linux`):
  - `https://raw.githubusercontent.com/torvalds/linux/v6.6/net/sched/sch_cake.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/sched/sch_cake.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v7.0/net/sched/sch_cake.c` (`cake_mq` upstream, L3334-3366)
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/sched/sch_fq_codel.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.6/net/core/dev.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/dev.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.6/net/core/sysctl_net_core.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/sysctl_net_core.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/netfilter/nf_conntrack_standalone.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/mac80211/cfg.c`
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/mac80211/debugfs.c`
- Backport `cake_mq` no `openwrt-25.12`:
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/700-03-v7.0-net-sched-sch_cake-Add-cake_mq-qdisc-for-using-cake-.patch`
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/utils/iproute2/patches/001-1-tc-cake-add-cake_mq-support.patch`

---

## 6. Pacotes de Rede (`sqm-scripts`, `miniupnpd`, `mwan3`, `jool`, `adguardhome`, `https-dns-proxy`, `irqbalance`, `nlbwmon`, `zerotier`)

- `sqm-scripts`:
  - `https://raw.githubusercontent.com/tohojo/sqm-scripts/20ba92639546075d8e39346dcb88a3cdfe8ee903/platform/openwrt/sqm-init`
  - `https://raw.githubusercontent.com/tohojo/sqm-scripts/20ba92639546075d8e39346dcb88a3cdfe8ee903/platform/openwrt/sqm-hotplug`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/sqm-scripts/Makefile`
- `miniupnpd`:
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/miniupnpd/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/miniupnpd/files/miniupnpd.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/miniupnpd/files/miniupnpd.hotplug`
- `mwan3`:
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/mwan3/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/mwan3/files/etc/init.d/mwan3`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/mwan3/files/etc/hotplug.d/iface/15-mwan3`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/mwan3/files/etc/hotplug.d/iface/16-mwan3-user`
- `jool`, `adguardhome`, `https-dns-proxy`, `irqbalance`, `nlbwmon`, `zerotier`, `nginx`, `ntpd`:
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/jool/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/jool/files/jool.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/https-dns-proxy/Makefile`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/https-dns-proxy/files/etc/init.d/https-dns-proxy`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/utils/irqbalance/files/irqbalance.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/utils/irqbalance/files/irqbalance.config`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/nlbwmon/files/nlbwmon.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/zerotier/files/etc/init.d/zerotier`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/nginx/files/nginx.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/ntpd/files/ntpd.init`
  - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/ntpd/files/ntpd.hotplug`
