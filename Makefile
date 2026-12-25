include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-ark-router
PKG_VERSION:=3.0.3
PKG_RELEASE:=1
PKG_MAINTAINER:=ARK Router contributors
PKG_LICENSE:=MIT

include $(INCLUDE_DIR)/package.mk

# Canonical QoS dependency lists; local packagers read these same declarations.
ARK_QOS_BASE_DEPENDS:=+tc-full +sqm-scripts +kmod-ifb +kmod-sched-core +kmod-sched-cake +kmod-sched
ARK_QOS_CTINFO_DEPENDS:=+kmod-sched-ctinfo
# Explicit reduced-feature build for targets without a trusted matching ctinfo package.
ARK_QOS_WITH_CTINFO?=1
ifneq ($(ARK_QOS_WITH_CTINFO),0)
  ifneq ($(ARK_QOS_WITH_CTINFO),1)
    $(error ARK_QOS_WITH_CTINFO must be 0 or 1)
  endif
endif
ARK_QOS_DEPENDS:=$(ARK_QOS_BASE_DEPENDS) $(if $(filter 1,$(ARK_QOS_WITH_CTINFO)),$(ARK_QOS_CTINFO_DEPENDS))

define Package/luci-app-ark-router
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=ARK Router Lite operational dashboard
  PKGARCH:=all
  CONFLICTS:=luci-app-ark-router-full luci-app-ark-router-ap
  DEPENDS:=+luci-base +rpcd +kmod-sched-act-police +luci-app-package-manager +luci-app-sqm +luci-app-upnp +miniupnpd-nftables +kmod-tun +iwinfo +ca-bundle +curl $(ARK_QOS_DEPENDS)
endef

define Package/luci-app-ark-router/description
  Lightweight ARK Router package for routers with less than 256 MB RAM.
  It includes the dashboard, per-device accounting and complete guest
  upload/download limiting, package management, OpenWrt update helpers
  and sub-1 MB operational modules such as SQM/CAKE, Multi-WAN, UPnP,
  Wi-Fi info, TLS CA bundle, curl and tunnel support.
  Heavier modules such as ZeroTier and speed testing remain installable
  from the panel.
endef

define Package/luci-app-ark-router-full
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=ARK Router Full operational dashboard
  PKGARCH:=all
  CONFLICTS:=luci-app-ark-router luci-app-ark-router-ap
  DEPENDS:=+luci-base +rpcd +nlbwmon +luci-app-nlbwmon +kmod-sched-act-police +irqbalance +luci-app-sqm +luci-app-mwan3 +luci-app-upnp +miniupnpd-nftables +zerotier +kmod-tun +kmod-jool-netfilter +jool-tools-netfilter +iwinfo +luci-app-package-manager +ca-bundle +curl $(ARK_QOS_DEPENDS)
endef

define Package/luci-app-ark-router-full/description
  Full ARK Router package for routers with 512 MB RAM or more. It pulls
  the dashboard plus the common operational modules used by ARK Router:
  traffic accounting, guest limiting, SQM/CAKE, Multi-WAN, UPnP,
  ZeroTier, speed testing and VPN tunnel support.
endef

define Package/luci-app-ark-router-ap
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=ARK Router AP Satellite operational dashboard (16 MB Flash)
  PKGARCH:=all
  CONFLICTS:=luci-app-ark-router luci-app-ark-router-full
  DEPENDS:=+luci-base +rpcd +iwinfo +luci-app-package-manager +luci-app-uhttpd +luci-i18n-uhttpd-pt-br
endef

define Package/luci-app-ark-router-ap/description
  Lean ARK Router package for Access Points and mesh satellites with
  constrained 16 MB SPI flash (such as Cudy WR3000 v1). It omits edge-router
  dependencies (mwan3, SQM, tc-full, UPnP, nlbwmon, irqbalance, kmod-tun)
  while preserving full Wi-Fi, roaming, LED and cluster dashboard features.
endef

define Package/luci-app-ark-router/conffiles
/etc/config/equipe_dashboard
/etc/config/equipe_devices
/etc/config/qos_equipe
/etc/config/equipe_perf
/etc/config/starlink_telemetry
/etc/config/ark_shaper
/etc/config/ark_cone
endef

define Package/luci-app-ark-router-full/conffiles
/etc/config/equipe_dashboard
/etc/config/equipe_devices
/etc/config/qos_equipe
/etc/config/equipe_perf
/etc/config/starlink_telemetry
/etc/config/ark_shaper
/etc/config/ark_cone
endef

define Package/luci-app-ark-router-ap/conffiles
/etc/config/equipe_dashboard
/etc/config/equipe_devices
/etc/config/qos_equipe
/etc/config/equipe_perf
/etc/config/starlink_telemetry
/etc/config/ark_shaper
/etc/config/ark_cone
endef

define Build/Compile
endef

define ArkEnsureExecPerms
	chmod 0755 $(1)/usr/sbin/* $(1)/usr/libexec/* $(1)/www/cgi-bin/* $(1)/etc/init.d/* $(1)/etc/uci-defaults/* $(1)/etc/ppp/ip-up.d/* $(1)/etc/odhcp6c.user.d/* $(1)/lib/netifd/proto/*.sh $(1)/usr/lib/ark/ark-control $(1)/usr/lib/ark/*.sh $(1)/usr/lib/ark/*.uc $(1)/usr/lib/ark/modules/*.sh $(1)/usr/lib/sqm/*.qos 2>/dev/null || true
	chmod 0755 $(1)/etc/hotplug.d/iface/* $(1)/etc/hotplug.d/net/* $(1)/etc/hotplug.d/firewall/* 2>/dev/null || true
	chmod 0755 $(1)/usr/lib/ark/ark-rrmd.uc $(1)/usr/lib/ark/ark-rrmd-11k.uc $(1)/usr/lib/ark/ark-rrmd-btm.uc $(1)/etc/init.d/ark-rrmd $(1)/www/cgi-bin/ark-cluster-api 2>/dev/null || true
	chmod 0644 $(1)/usr/lib/ark/modules/rrm.sh $(1)/usr/lib/ark/modules/rrm_adv.sh $(1)/lib/upgrade/keep.d/luci-app-ark-router 2>/dev/null || true
endef

define Package/luci-app-ark-router/install
	$(CP) ./root/* $(1)/
	[ ! -d ./dist/minified ] || $(CP) ./dist/minified/* $(1)/
	rm -f $(1)/www/luci-static/resources/view/equipe-dashboard/overview_v2.*
	# Keep PKGARCH:=all packages strictly architecture-independent:
	# starlink-dish (aarch64 ELF) stays in Git/release assets and is fetched on demand on aarch64.
	rm -f $(1)/usr/bin/starlink-dish
	rmdir $(1)/usr/bin 2>/dev/null || true
	$(call ArkEnsureExecPerms,$(1))
endef

define Package/luci-app-ark-router-full/install
	$(CP) ./root/* $(1)/
	[ ! -d ./dist/minified ] || $(CP) ./dist/minified/* $(1)/
	rm -f $(1)/www/luci-static/resources/view/equipe-dashboard/overview_v2.*
	# Keep PKGARCH:=all packages strictly architecture-independent (L7-P0-03):
	# starlink-dish (aarch64 ELF) remains in Git/release assets and is downloaded on demand on aarch64
	# by /usr/libexec/ark-starlink-telemetry with strict TLS + SHA-256 verification.
	rm -f $(1)/usr/bin/starlink-dish
	rmdir $(1)/usr/bin 2>/dev/null || true
	$(call ArkEnsureExecPerms,$(1))
endef

define Package/luci-app-ark-router-ap/install
	$(CP) ./root/* $(1)/
	[ ! -d ./dist/minified ] || $(CP) ./dist/minified/* $(1)/
	rm -f $(1)/www/luci-static/resources/view/equipe-dashboard/overview_v2.*
	# Keep PKGARCH:=all packages strictly architecture-independent (L7-P0-03).
	rm -f $(1)/usr/bin/starlink-dish
	rmdir $(1)/usr/bin 2>/dev/null || true
	$(call ArkEnsureExecPerms,$(1))
endef

define Package/luci-app-ark-router/preinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
_ark_rp="$${ARK_ROOT:-}"
avail=$$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $$4; exit}')
if [ -n "$$avail" ] && [ "$$avail" -gt 0 ]; then
	if [ -f "$${_ark_rp}/usr/share/ark-router/VERSION" ]; then
		if [ "$$avail" -lt 650 ]; then
			echo "ARK Router (upgrade): Insufficient /overlay space ($$avail KB available, >= 650 KB required)." >&2
			echo "Installation aborted to prevent filesystem and LuCI corruption." >&2
			exit 1
		fi
	elif [ "$$avail" -lt 3500 ]; then
		echo "ARK Router: Insufficient /overlay space ($$((avail / 1024)) MB available, >= 3.5 MB required)." >&2
		echo "Installation aborted to prevent filesystem and LuCI corruption." >&2
		exit 1
	fi
fi
mkdir -p "$${_ark_rp}/tmp/ark-cfg-preserve" 2>/dev/null || true
for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry ark_shaper ark_cone; do
	[ -f "$${_ark_rp}/etc/config/$$cfg" ] && cp -af "$${_ark_rp}/etc/config/$$cfg" "$${_ark_rp}/tmp/ark-cfg-preserve/$$cfg" 2>/dev/null || true
done
exit 0
endef

define Package/luci-app-ark-router-full/preinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
_ark_rp="$${ARK_ROOT:-}"
avail=$$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $$4; exit}')
if [ -n "$$avail" ] && [ "$$avail" -gt 0 ]; then
	if [ -f "$${_ark_rp}/usr/share/ark-router/VERSION" ]; then
		if [ "$$avail" -lt 650 ]; then
			echo "ARK Router Full (upgrade): Insufficient /overlay space ($$avail KB available, >= 650 KB required)." >&2
			echo "Installation aborted to prevent filesystem and LuCI corruption." >&2
			exit 1
		fi
	elif [ "$$avail" -lt 35000 ]; then
		echo "ARK Router Full: Insufficient /overlay space ($$((avail / 1024)) MB available, >= 35 MB required)." >&2
		echo "ARK Router Full depends on heavier operational packages (like zerotier and jool)." >&2
		echo "Please install 'luci-app-ark-router' (Lite profile) instead." >&2
		exit 1
	fi
fi
mkdir -p "$${_ark_rp}/tmp/ark-cfg-preserve" 2>/dev/null || true
for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry ark_shaper ark_cone; do
	[ -f "$${_ark_rp}/etc/config/$$cfg" ] && cp -af "$${_ark_rp}/etc/config/$$cfg" "$${_ark_rp}/tmp/ark-cfg-preserve/$$cfg" 2>/dev/null || true
done
exit 0
endef

define Package/luci-app-ark-router-ap/preinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
_ark_rp="$${ARK_ROOT:-}"
avail=$$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $$4; exit}')
if [ -n "$$avail" ] && [ "$$avail" -gt 0 ]; then
	if [ -f "$${_ark_rp}/usr/share/ark-router/VERSION" ]; then
		if [ "$$avail" -lt 650 ]; then
			echo "ARK Router AP (upgrade): Insufficient /overlay space ($$avail KB available, >= 650 KB required)." >&2
			echo "Installation aborted to prevent filesystem and LuCI corruption." >&2
			exit 1
		fi
	elif [ "$$avail" -lt 1500 ]; then
		echo "ARK Router AP: Insufficient /overlay space ($$((avail / 1024)) MB available, >= 1.5 MB required)." >&2
		echo "Installation aborted to prevent filesystem and LuCI corruption." >&2
		exit 1
	fi
fi
mkdir -p "$${_ark_rp}/tmp/ark-cfg-preserve" 2>/dev/null || true
for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry ark_shaper ark_cone; do
	[ -f "$${_ark_rp}/etc/config/$$cfg" ] && cp -af "$${_ark_rp}/etc/config/$$cfg" "$${_ark_rp}/tmp/ark-cfg-preserve/$$cfg" 2>/dev/null || true
done
exit 0
endef

define Package/luci-app-ark-router/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	_ark_pi_rp="$${ARK_ROOT:-}"
	for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry ark_shaper ark_cone; do
		[ -f "$${_ark_pi_rp}/tmp/ark-cfg-preserve/$$cfg" ] && cp -af "$${_ark_pi_rp}/tmp/ark-cfg-preserve/$$cfg" "$${_ark_pi_rp}/etc/config/$$cfg" 2>/dev/null || true
		rm -f "$${_ark_pi_rp}/etc/config/$$cfg.apk-new" "$${_ark_pi_rp}/etc/config/$$cfg-opkg" 2>/dev/null || true
	done
	rm -rf "$${_ark_pi_rp}/tmp/ark-cfg-preserve" 2>/dev/null || true
	for apknew in \
		"$${_ark_pi_rp}/etc/init.d/"ark-*.apk-new \
		"$${_ark_pi_rp}/etc/init.d/"equipe-*.apk-new \
		"$${_ark_pi_rp}/etc/init.d/"starlink-*.apk-new \
		"$${_ark_pi_rp}/etc/hotplug.d/iface/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/hotplug.d/iface/30-wireguard-wan.apk-new" \
		"$${_ark_pi_rp}/etc/hotplug.d/net/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/hotplug.d/firewall/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/nftables.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/uci-defaults/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/ppp/ip-up.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/odhcp6c.user.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/sysctl.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/nginx/conf.d/"*ark*.apk-new; do
		[ -f "$$apknew" ] || continue
		target="$${apknew%.apk-new}"
		mv -f "$$apknew" "$$target" 2>/dev/null || true
	done
	chmod +x /usr/sbin/equipe-dashboard-control /usr/sbin/ark-doctor /usr/sbin/equipe-traffic-history /usr/sbin/ark-* /usr/sbin/starlink-* /usr/lib/ark/ark-control /usr/lib/ark/*.sh /usr/lib/ark/*.uc /usr/lib/ark/modules/*.sh /usr/lib/sqm/*.qos /etc/ppp/ip-up.d/* /etc/odhcp6c.user.d/* /lib/netifd/proto/*.sh /etc/init.d/equipe-traffic-history /etc/init.d/ark-* /etc/init.d/starlink-* /etc/hotplug.d/iface/* /etc/hotplug.d/net/* /etc/hotplug.d/firewall/* /usr/libexec/ark-starlink-telemetry /usr/libexec/ark-theme-ro /usr/libexec/ark-theme-led /www/cgi-bin/ark-starlink-telemetry /www/cgi-bin/ark-mesh-export /www/cgi-bin/ark-cluster-api 2>/dev/null || true
	chmod 0600 /etc/config/starlink_telemetry 2>/dev/null || true
	rm -f /etc/rc.d/K98ark-safe-shutdown /etc/rc.d/S22ark-firewall-guard 2>/dev/null || true
	for _ucid in 99-ark-cone-rom 99-ark-router-dhcp-sanitize 99-ark-router-doctor 99-ark-router-leds 99-ark-router-mwan3 99-ark-router-ntp-clock 99-ark-router-theme 99-ark-router-uhttpd 99-ark-router-upnp 99-ark-router-wifi 99-ark-shaper-rom 99-ark-uhttpd-turbo; do
		[ -f "/etc/uci-defaults/$$_ucid" ] && /bin/sh "/etc/uci-defaults/$$_ucid" >/dev/null 2>&1 && rm -f "/etc/uci-defaults/$$_ucid" 2>/dev/null || true
	done
	[ -x /etc/init.d/ark-clock-preserver ] && /etc/init.d/ark-clock-preserver enable 2>/dev/null || true
	[ -x /etc/init.d/ark-safe-shutdown ] && /etc/init.d/ark-safe-shutdown enable 2>/dev/null || true
	[ -x /etc/init.d/ark-zerotier-ram ] && /etc/init.d/ark-zerotier-ram enable 2>/dev/null || true
	[ -x /etc/init.d/ark-firewall-guard ] && /etc/init.d/ark-firewall-guard enable 2>/dev/null || true
	[ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune enable 2>/dev/null || true
	[ -x /etc/init.d/ark-pppoe-early ] && /etc/init.d/ark-pppoe-early enable 2>/dev/null || true
	[ -x /etc/init.d/ark-port-ledd ] && /etc/init.d/ark-port-ledd enable 2>/dev/null || true
	[ -x /etc/init.d/ark-netwatch ] && /etc/init.d/ark-netwatch enable 2>/dev/null || true
	[ -x /etc/init.d/ark-roam-rebind ] && /etc/init.d/ark-roam-rebind enable 2>/dev/null || true
	if [ "$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.nat.einat_enabled 2>/dev/null || echo 0)" = "1" ]; then
		[ -x "$${_ark_pi_rp}/etc/init.d/ark-einat" ] && "$${_ark_pi_rp}/etc/init.d/ark-einat" enable >/dev/null 2>&1 || true
		[ -x "$${_ark_pi_rp}/etc/init.d/ark-einat" ] && "$${_ark_pi_rp}/etc/init.d/ark-einat" restart >/dev/null 2>&1 || true
	fi
	_ark_pi_ap=0
	if [ -z "$$_ark_pi_rp" ] && [ -f /usr/lib/ark/common.sh ] && (. /usr/lib/ark/common.sh >/dev/null 2>&1 && { ark_is_satellite_or_ap || ark_is_hub_mode; }); then
		_ark_pi_ap=1
	else
		_pi_nm="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.main.network_mode 2>/dev/null || uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.general.network_mode 2>/dev/null || true)"
		_pi_rl="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.general.role 2>/dev/null || uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.mesh.role 2>/dev/null || true)"
		case "$${_pi_nm}:$${_pi_rl}" in
			ap:*|hub:*|satellite:*|secondary:*|*:ap|*:hub|*:satellite|*:secondary) _ark_pi_ap=1 ;;
			router:*|*:master|*:primary|*:gateway) _ark_pi_ap=0 ;;
			*)
				_pi_ign="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get dhcp.lan.ignore 2>/dev/null || echo 0)"
				_pi_gw="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get network.lan.gateway 2>/dev/null || true)"
				_pi_lp="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get network.lan.proto 2>/dev/null || true)"
				[ "$$_pi_ign" = "1" ] && { [ -n "$$_pi_gw" ] || [ "$$_pi_lp" = "dhcp" ]; } && _ark_pi_ap=1
				;;
		esac
	fi
	if [ -x "$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" ]; then
		if [ "$$_ark_pi_ap" = "1" ]; then
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" stop >/dev/null 2>&1 || true
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" disable >/dev/null 2>&1 || true
		else
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" enable >/dev/null 2>&1 || true
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" restart >/dev/null 2>&1 || true
		fi
	fi
	chmod 0755 /usr/lib/ark/roaming.sh /usr/lib/ark/ark-roam-rebind.uc /usr/sbin/ark-roam-rebind /etc/init.d/ark-roam-rebind /usr/lib/ark/ark-rrmd.uc /usr/lib/ark/ark-rrmd-11k.uc /usr/lib/ark/ark-rrmd-btm.uc /etc/init.d/ark-rrmd /www/cgi-bin/ark-cluster-api 2>/dev/null || true
	chmod 0644 /usr/lib/ark/modules/rrm.sh /usr/lib/ark/modules/rrm_adv.sh 2>/dev/null || true
	[ -x /etc/init.d/ark-roam-rebind ] && /etc/init.d/ark-roam-rebind restart >/dev/null 2>&1 || true
	_rrm_rp="$${ARK_ROOT:-}"
	if [ -x "$${_rrm_rp}/etc/init.d/ark-rrmd" ] && command -v ucode >/dev/null 2>&1; then
		_rrm_qca=0
		if [ -f "$${_rrm_rp}/usr/lib/ark/common.sh" ] && (. "$${_rrm_rp}/usr/lib/ark/common.sh" >/dev/null 2>&1 && ark_has_qca_wifi); then
			_rrm_qca=1
		elif [ -d "$${_rrm_rp}/sys/module/qca_nss_ecm" ] || [ -d "$${_rrm_rp}/sys/kernel/debug/ecm" ] || [ -x "$${_rrm_rp}/usr/sbin/cfg80211tool" ] || grep -q "qcawificfg80211" "$${_rrm_rp}/etc/config/wireless" 2>/dev/null; then
			_rrm_qca=1
		fi
		_rrm_mem_kb="$$(awk '/MemTotal:/ {print $$2; exit}' "$${_rrm_rp}/proc/meminfo" 2>/dev/null || echo 0)"
		case "$$_rrm_mem_kb" in ''|*[!0-9]*) _rrm_mem_kb=0 ;; esac
		if [ -n "$$_rrm_rp" ]; then
			_rrm_udis="$$(uci -q -c "$${_rrm_rp}/etc/config" get equipe_dashboard.rrm.user_disabled 2>/dev/null || echo 0)"
			_rrm_en="$$(uci -q -c "$${_rrm_rp}/etc/config" get equipe_dashboard.rrm.enabled 2>/dev/null || echo 1)"
		else
			_rrm_udis="$$(uci -q get equipe_dashboard.rrm.user_disabled 2>/dev/null || echo 0)"
			_rrm_en="$$(uci -q get equipe_dashboard.rrm.enabled 2>/dev/null || echo 1)"
		fi
		if [ "$$_rrm_qca" -eq 0 ] && [ "$$((_rrm_mem_kb / 1024))" -ge 192 ] && [ "$$_rrm_udis" != "1" ] && [ "$$_rrm_en" != "0" ]; then
			"$${_rrm_rp}/etc/init.d/ark-rrmd" enable >/dev/null 2>&1 || true
			"$${_rrm_rp}/etc/init.d/ark-rrmd" restart >/dev/null 2>&1 || true
		fi
	fi
	[ -x /usr/sbin/equipe-dashboard-control ] && /usr/sbin/equipe-dashboard-control feature-enforce-policies >/dev/null 2>&1 || true
	[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
	rm -f /tmp/luci-indexcache /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
	rm -rf /tmp/luci-modulecache/* 2>/dev/null || true
}
exit 0
endef

define Package/luci-app-ark-router-full/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	_ark_pi_rp="$${ARK_ROOT:-}"
	for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry ark_shaper ark_cone; do
		[ -f "$${_ark_pi_rp}/tmp/ark-cfg-preserve/$$cfg" ] && cp -af "$${_ark_pi_rp}/tmp/ark-cfg-preserve/$$cfg" "$${_ark_pi_rp}/etc/config/$$cfg" 2>/dev/null || true
		rm -f "$${_ark_pi_rp}/etc/config/$$cfg.apk-new" "$${_ark_pi_rp}/etc/config/$$cfg-opkg" 2>/dev/null || true
	done
	rm -rf "$${_ark_pi_rp}/tmp/ark-cfg-preserve" 2>/dev/null || true
	for apknew in \
		"$${_ark_pi_rp}/etc/init.d/"ark-*.apk-new \
		"$${_ark_pi_rp}/etc/init.d/"equipe-*.apk-new \
		"$${_ark_pi_rp}/etc/init.d/"starlink-*.apk-new \
		"$${_ark_pi_rp}/etc/hotplug.d/iface/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/hotplug.d/iface/30-wireguard-wan.apk-new" \
		"$${_ark_pi_rp}/etc/hotplug.d/net/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/hotplug.d/firewall/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/nftables.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/uci-defaults/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/ppp/ip-up.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/odhcp6c.user.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/sysctl.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/nginx/conf.d/"*ark*.apk-new; do
		[ -f "$$apknew" ] || continue
		target="$${apknew%.apk-new}"
		mv -f "$$apknew" "$$target" 2>/dev/null || true
	done
	chmod +x /usr/sbin/equipe-dashboard-control /usr/sbin/ark-doctor /usr/sbin/equipe-traffic-history /usr/sbin/ark-* /usr/sbin/starlink-* /usr/lib/ark/ark-control /usr/lib/ark/*.sh /usr/lib/ark/*.uc /usr/lib/ark/modules/*.sh /usr/lib/sqm/*.qos /etc/ppp/ip-up.d/* /etc/odhcp6c.user.d/* /lib/netifd/proto/*.sh /etc/init.d/equipe-traffic-history /etc/init.d/ark-* /etc/init.d/starlink-* /etc/hotplug.d/iface/* /etc/hotplug.d/net/* /etc/hotplug.d/firewall/* /usr/libexec/ark-starlink-telemetry /usr/libexec/ark-theme-ro /usr/libexec/ark-theme-led /www/cgi-bin/ark-starlink-telemetry /www/cgi-bin/ark-mesh-export /www/cgi-bin/ark-cluster-api 2>/dev/null || true
	chmod 0600 /etc/config/starlink_telemetry 2>/dev/null || true
	rm -f /etc/rc.d/K98ark-safe-shutdown /etc/rc.d/S22ark-firewall-guard 2>/dev/null || true
	for _ucid in 99-ark-cone-rom 99-ark-router-dhcp-sanitize 99-ark-router-doctor 99-ark-router-leds 99-ark-router-mwan3 99-ark-router-ntp-clock 99-ark-router-theme 99-ark-router-uhttpd 99-ark-router-upnp 99-ark-router-wifi 99-ark-shaper-rom 99-ark-uhttpd-turbo; do
		[ -f "/etc/uci-defaults/$$_ucid" ] && /bin/sh "/etc/uci-defaults/$$_ucid" >/dev/null 2>&1 && rm -f "/etc/uci-defaults/$$_ucid" 2>/dev/null || true
	done
	[ -x /etc/init.d/ark-clock-preserver ] && /etc/init.d/ark-clock-preserver enable 2>/dev/null || true
	[ -x /etc/init.d/ark-safe-shutdown ] && /etc/init.d/ark-safe-shutdown enable 2>/dev/null || true
	[ -x /etc/init.d/ark-zerotier-ram ] && /etc/init.d/ark-zerotier-ram enable 2>/dev/null || true
	[ -x /etc/init.d/ark-firewall-guard ] && /etc/init.d/ark-firewall-guard enable 2>/dev/null || true
	[ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune enable 2>/dev/null || true
	[ -x /etc/init.d/ark-pppoe-early ] && /etc/init.d/ark-pppoe-early enable 2>/dev/null || true
	[ -x /etc/init.d/ark-port-ledd ] && /etc/init.d/ark-port-ledd enable 2>/dev/null || true
	[ -x /etc/init.d/ark-netwatch ] && /etc/init.d/ark-netwatch enable 2>/dev/null || true
	[ -x /etc/init.d/ark-roam-rebind ] && /etc/init.d/ark-roam-rebind enable 2>/dev/null || true
	if [ "$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.nat.einat_enabled 2>/dev/null || echo 0)" = "1" ]; then
		[ -x "$${_ark_pi_rp}/etc/init.d/ark-einat" ] && "$${_ark_pi_rp}/etc/init.d/ark-einat" enable >/dev/null 2>&1 || true
		[ -x "$${_ark_pi_rp}/etc/init.d/ark-einat" ] && "$${_ark_pi_rp}/etc/init.d/ark-einat" restart >/dev/null 2>&1 || true
	fi
	_ark_pi_ap=0
	if [ -z "$$_ark_pi_rp" ] && [ -f /usr/lib/ark/common.sh ] && (. /usr/lib/ark/common.sh >/dev/null 2>&1 && { ark_is_satellite_or_ap || ark_is_hub_mode; }); then
		_ark_pi_ap=1
	else
		_pi_nm="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.main.network_mode 2>/dev/null || uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.general.network_mode 2>/dev/null || true)"
		_pi_rl="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.general.role 2>/dev/null || uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.mesh.role 2>/dev/null || true)"
		case "$${_pi_nm}:$${_pi_rl}" in
			ap:*|hub:*|satellite:*|secondary:*|*:ap|*:hub|*:satellite|*:secondary) _ark_pi_ap=1 ;;
			router:*|*:master|*:primary|*:gateway) _ark_pi_ap=0 ;;
			*)
				_pi_ign="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get dhcp.lan.ignore 2>/dev/null || echo 0)"
				_pi_gw="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get network.lan.gateway 2>/dev/null || true)"
				_pi_lp="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get network.lan.proto 2>/dev/null || true)"
				[ "$$_pi_ign" = "1" ] && { [ -n "$$_pi_gw" ] || [ "$$_pi_lp" = "dhcp" ]; } && _ark_pi_ap=1
				;;
		esac
	fi
	if [ -x "$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" ]; then
		if [ "$$_ark_pi_ap" = "1" ]; then
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" stop >/dev/null 2>&1 || true
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" disable >/dev/null 2>&1 || true
		else
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" enable >/dev/null 2>&1 || true
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" restart >/dev/null 2>&1 || true
		fi
	fi
	chmod 0755 /usr/lib/ark/roaming.sh /usr/lib/ark/ark-roam-rebind.uc /usr/sbin/ark-roam-rebind /etc/init.d/ark-roam-rebind /usr/lib/ark/ark-rrmd.uc /usr/lib/ark/ark-rrmd-11k.uc /usr/lib/ark/ark-rrmd-btm.uc /etc/init.d/ark-rrmd /www/cgi-bin/ark-cluster-api 2>/dev/null || true
	chmod 0644 /usr/lib/ark/modules/rrm.sh /usr/lib/ark/modules/rrm_adv.sh 2>/dev/null || true
	[ -x /etc/init.d/ark-roam-rebind ] && /etc/init.d/ark-roam-rebind restart >/dev/null 2>&1 || true
	_rrm_rp="$${ARK_ROOT:-}"
	if [ -x "$${_rrm_rp}/etc/init.d/ark-rrmd" ] && command -v ucode >/dev/null 2>&1; then
		_rrm_qca=0
		if [ -f "$${_rrm_rp}/usr/lib/ark/common.sh" ] && (. "$${_rrm_rp}/usr/lib/ark/common.sh" >/dev/null 2>&1 && ark_has_qca_wifi); then
			_rrm_qca=1
		elif [ -d "$${_rrm_rp}/sys/module/qca_nss_ecm" ] || [ -d "$${_rrm_rp}/sys/kernel/debug/ecm" ] || [ -x "$${_rrm_rp}/usr/sbin/cfg80211tool" ] || grep -q "qcawificfg80211" "$${_rrm_rp}/etc/config/wireless" 2>/dev/null; then
			_rrm_qca=1
		fi
		_rrm_mem_kb="$$(awk '/MemTotal:/ {print $$2; exit}' "$${_rrm_rp}/proc/meminfo" 2>/dev/null || echo 0)"
		case "$$_rrm_mem_kb" in ''|*[!0-9]*) _rrm_mem_kb=0 ;; esac
		if [ -n "$$_rrm_rp" ]; then
			_rrm_udis="$$(uci -q -c "$${_rrm_rp}/etc/config" get equipe_dashboard.rrm.user_disabled 2>/dev/null || echo 0)"
			_rrm_en="$$(uci -q -c "$${_rrm_rp}/etc/config" get equipe_dashboard.rrm.enabled 2>/dev/null || echo 1)"
		else
			_rrm_udis="$$(uci -q get equipe_dashboard.rrm.user_disabled 2>/dev/null || echo 0)"
			_rrm_en="$$(uci -q get equipe_dashboard.rrm.enabled 2>/dev/null || echo 1)"
		fi
		if [ "$$_rrm_qca" -eq 0 ] && [ "$$((_rrm_mem_kb / 1024))" -ge 192 ] && [ "$$_rrm_udis" != "1" ] && [ "$$_rrm_en" != "0" ]; then
			"$${_rrm_rp}/etc/init.d/ark-rrmd" enable >/dev/null 2>&1 || true
			"$${_rrm_rp}/etc/init.d/ark-rrmd" restart >/dev/null 2>&1 || true
		fi
	fi
	[ -x /usr/sbin/equipe-dashboard-control ] && /usr/sbin/equipe-dashboard-control feature-enforce-policies >/dev/null 2>&1 || true
	[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
	rm -f /tmp/luci-indexcache /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
	rm -rf /tmp/luci-modulecache/* 2>/dev/null || true
}
exit 0
endef

define Package/luci-app-ark-router-ap/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	_ark_pi_rp="$${ARK_ROOT:-}"
	for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry ark_shaper ark_cone; do
		[ -f "$${_ark_pi_rp}/tmp/ark-cfg-preserve/$$cfg" ] && cp -af "$${_ark_pi_rp}/tmp/ark-cfg-preserve/$$cfg" "$${_ark_pi_rp}/etc/config/$$cfg" 2>/dev/null || true
		rm -f "$${_ark_pi_rp}/etc/config/$$cfg.apk-new" "$${_ark_pi_rp}/etc/config/$$cfg-opkg" 2>/dev/null || true
	done
	rm -rf "$${_ark_pi_rp}/tmp/ark-cfg-preserve" 2>/dev/null || true
	for apknew in \
		"$${_ark_pi_rp}/etc/init.d/"ark-*.apk-new \
		"$${_ark_pi_rp}/etc/init.d/"equipe-*.apk-new \
		"$${_ark_pi_rp}/etc/init.d/"starlink-*.apk-new \
		"$${_ark_pi_rp}/etc/hotplug.d/iface/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/hotplug.d/iface/30-wireguard-wan.apk-new" \
		"$${_ark_pi_rp}/etc/hotplug.d/net/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/hotplug.d/firewall/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/nftables.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/uci-defaults/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/ppp/ip-up.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/odhcp6c.user.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/sysctl.d/"*ark*.apk-new \
		"$${_ark_pi_rp}/etc/nginx/conf.d/"*ark*.apk-new; do
		[ -f "$$apknew" ] || continue
		target="$${apknew%.apk-new}"
		mv -f "$$apknew" "$$target" 2>/dev/null || true
	done
	chmod +x /usr/sbin/equipe-dashboard-control /usr/sbin/ark-doctor /usr/sbin/equipe-traffic-history /usr/sbin/ark-* /usr/sbin/starlink-* /usr/lib/ark/ark-control /usr/lib/ark/*.sh /usr/lib/ark/*.uc /usr/lib/ark/modules/*.sh /usr/lib/sqm/*.qos /etc/ppp/ip-up.d/* /etc/odhcp6c.user.d/* /lib/netifd/proto/*.sh /etc/init.d/equipe-traffic-history /etc/init.d/ark-* /etc/init.d/starlink-* /etc/hotplug.d/iface/* /etc/hotplug.d/net/* /etc/hotplug.d/firewall/* /usr/libexec/ark-starlink-telemetry /usr/libexec/ark-theme-ro /usr/libexec/ark-theme-led /www/cgi-bin/ark-starlink-telemetry /www/cgi-bin/ark-mesh-export /www/cgi-bin/ark-cluster-api 2>/dev/null || true
	chmod 0600 /etc/config/starlink_telemetry 2>/dev/null || true
	rm -f /etc/rc.d/K98ark-safe-shutdown /etc/rc.d/S22ark-firewall-guard 2>/dev/null || true
	for _ucid in 99-ark-cone-rom 99-ark-router-dhcp-sanitize 99-ark-router-doctor 99-ark-router-leds 99-ark-router-mwan3 99-ark-router-ntp-clock 99-ark-router-theme 99-ark-router-uhttpd 99-ark-router-upnp 99-ark-router-wifi 99-ark-shaper-rom 99-ark-uhttpd-turbo; do
		[ -f "/etc/uci-defaults/$$_ucid" ] && /bin/sh "/etc/uci-defaults/$$_ucid" >/dev/null 2>&1 && rm -f "/etc/uci-defaults/$$_ucid" 2>/dev/null || true
	done
	[ -x /etc/init.d/ark-clock-preserver ] && /etc/init.d/ark-clock-preserver enable 2>/dev/null || true
	[ -x /etc/init.d/ark-safe-shutdown ] && /etc/init.d/ark-safe-shutdown enable 2>/dev/null || true
	[ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune enable 2>/dev/null || true
	[ -x /etc/init.d/ark-port-ledd ] && /etc/init.d/ark-port-ledd enable 2>/dev/null || true
	[ -x /etc/init.d/ark-netwatch ] && /etc/init.d/ark-netwatch enable 2>/dev/null || true
	[ -x /etc/init.d/ark-roam-rebind ] && /etc/init.d/ark-roam-rebind enable 2>/dev/null || true
	_ark_pi_ap=0
	if [ -z "$$_ark_pi_rp" ] && [ -f /usr/lib/ark/common.sh ] && (. /usr/lib/ark/common.sh >/dev/null 2>&1 && { ark_is_satellite_or_ap || ark_is_hub_mode; }); then
		_ark_pi_ap=1
	else
		_pi_nm="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.main.network_mode 2>/dev/null || uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.general.network_mode 2>/dev/null || true)"
		_pi_rl="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.general.role 2>/dev/null || uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get equipe_dashboard.mesh.role 2>/dev/null || true)"
		case "$${_pi_nm}:$${_pi_rl}" in
			ap:*|hub:*|satellite:*|secondary:*|*:ap|*:hub|*:satellite|*:secondary) _ark_pi_ap=1 ;;
			router:*|*:master|*:primary|*:gateway) _ark_pi_ap=0 ;;
			*)
				_pi_ign="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get dhcp.lan.ignore 2>/dev/null || echo 0)"
				_pi_gw="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get network.lan.gateway 2>/dev/null || true)"
				_pi_lp="$$(uci -q $${_ark_pi_rp:+-c "$${_ark_pi_rp}/etc/config"} get network.lan.proto 2>/dev/null || true)"
				[ "$$_pi_ign" = "1" ] && { [ -n "$$_pi_gw" ] || [ "$$_pi_lp" = "dhcp" ]; } && _ark_pi_ap=1
				;;
		esac
	fi
	if [ -x "$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" ]; then
		if [ "$$_ark_pi_ap" = "1" ]; then
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" stop >/dev/null 2>&1 || true
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" disable >/dev/null 2>&1 || true
		else
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" enable >/dev/null 2>&1 || true
			"$${_ark_pi_rp}/etc/init.d/equipe-traffic-history" restart >/dev/null 2>&1 || true
		fi
	fi
	chmod 0755 /usr/lib/ark/roaming.sh /usr/lib/ark/ark-roam-rebind.uc /usr/sbin/ark-roam-rebind /etc/init.d/ark-roam-rebind /usr/lib/ark/ark-rrmd.uc /usr/lib/ark/ark-rrmd-11k.uc /usr/lib/ark/ark-rrmd-btm.uc /etc/init.d/ark-rrmd /www/cgi-bin/ark-cluster-api 2>/dev/null || true
	chmod 0644 /usr/lib/ark/modules/rrm.sh /usr/lib/ark/modules/rrm_adv.sh 2>/dev/null || true
	[ -x /etc/init.d/ark-roam-rebind ] && /etc/init.d/ark-roam-rebind restart >/dev/null 2>&1 || true
	_rrm_rp="$${ARK_ROOT:-}"
	if [ -x "$${_rrm_rp}/etc/init.d/ark-rrmd" ] && command -v ucode >/dev/null 2>&1; then
		_rrm_qca=0
		if [ -f "$${_rrm_rp}/usr/lib/ark/common.sh" ] && (. "$${_rrm_rp}/usr/lib/ark/common.sh" >/dev/null 2>&1 && ark_has_qca_wifi); then
			_rrm_qca=1
		elif [ -d "$${_rrm_rp}/sys/module/qca_nss_ecm" ] || [ -d "$${_rrm_rp}/sys/kernel/debug/ecm" ] || [ -x "$${_rrm_rp}/usr/sbin/cfg80211tool" ] || grep -q "qcawificfg80211" "$${_rrm_rp}/etc/config/wireless" 2>/dev/null; then
			_rrm_qca=1
		fi
		_rrm_mem_kb="$$(awk '/MemTotal:/ {print $$2; exit}' "$${_rrm_rp}/proc/meminfo" 2>/dev/null || echo 0)"
		case "$$_rrm_mem_kb" in ''|*[!0-9]*) _rrm_mem_kb=0 ;; esac
		if [ -n "$$_rrm_rp" ]; then
			_rrm_udis="$$(uci -q -c "$${_rrm_rp}/etc/config" get equipe_dashboard.rrm.user_disabled 2>/dev/null || echo 0)"
			_rrm_en="$$(uci -q -c "$${_rrm_rp}/etc/config" get equipe_dashboard.rrm.enabled 2>/dev/null || echo 1)"
		else
			_rrm_udis="$$(uci -q get equipe_dashboard.rrm.user_disabled 2>/dev/null || echo 0)"
			_rrm_en="$$(uci -q get equipe_dashboard.rrm.enabled 2>/dev/null || echo 1)"
		fi
		if [ "$$_rrm_qca" -eq 0 ] && [ "$$((_rrm_mem_kb / 1024))" -ge 192 ] && [ "$$_rrm_udis" != "1" ] && [ "$$_rrm_en" != "0" ]; then
			"$${_rrm_rp}/etc/init.d/ark-rrmd" enable >/dev/null 2>&1 || true
			"$${_rrm_rp}/etc/init.d/ark-rrmd" restart >/dev/null 2>&1 || true
		fi
	fi
	[ -x /usr/sbin/equipe-dashboard-control ] && /usr/sbin/equipe-dashboard-control feature-enforce-policies >/dev/null 2>&1 || true
	[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
	rm -f /tmp/luci-indexcache /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
	rm -rf /tmp/luci-modulecache/* 2>/dev/null || true
}
exit 0
endef

define ArkCommonPrerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
case "$${1:-}:$${2:-}" in *upgrade*) exit 0 ;; esac
for svc in ark-cone ark-shaper ark-clock-preserver ark-port-ledd ark-rainbowd equipe-traffic-history ark-autowan ark-einat ark-firewall-guard ark-hardware-tune ark-pppoe-early ark-zerotier-ram ark-safe-shutdown starlink-telemetry ark-netwatch ark-roam-rebind ark-rrmd; do
	[ -x "/etc/init.d/$$svc" ] && "/etc/init.d/$$svc" stop >/dev/null 2>&1 || true
	[ -x "/etc/init.d/$$svc" ] && "/etc/init.d/$$svc" disable >/dev/null 2>&1 || true
done
if [ "$$(uci -q get luci.main.mediaurlbase 2>/dev/null)" = "/luci-static/ark" ]; then
	if [ -d /www/luci-static/bootstrap ]; then
		uci -q set luci.main.mediaurlbase='/luci-static/bootstrap'
	else
		uci -q delete luci.main.mediaurlbase
	fi
fi
uci -q delete luci.themes.ARK 2>/dev/null || true
uci -q commit luci 2>/dev/null || true
uci -q delete firewall.ark_upnp_resync 2>/dev/null || true
uci -q delete firewall.ark_fw3_resync 2>/dev/null || true
uci -q delete firewall.ark_ksmbd_wan 2>/dev/null || true
uci -q delete firewall.ark_ksmbd_guest 2>/dev/null || true
uci -q delete firewall.ark_ksmbd_iot 2>/dev/null || true
uci -q delete firewall.ark_starlink 2>/dev/null || true
uci -q commit firewall 2>/dev/null || true
rm -f /etc/ark/apply_starlink.sh /etc/ark/ark_starlink.nft /etc/msmtprc /tmp/ark-einat.toml /tmp/ark-einat.status /usr/share/nftables.d/chain-pre/*/10-ark-einat.nft /usr/share/nftables.d/chain-pre/*/10-ark-dns-bypass.nft 2>/dev/null || true
[ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
exit 0
endef

define ArkCommonPostrm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
rm -f /tmp/luci-indexcache /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
rm -rf /tmp/luci-modulecache/* 2>/dev/null || true
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
exit 0
endef

Package/luci-app-ark-router/prerm = $(ArkCommonPrerm)
Package/luci-app-ark-router-full/prerm = $(ArkCommonPrerm)
Package/luci-app-ark-router-ap/prerm = $(ArkCommonPrerm)
Package/luci-app-ark-router/postrm = $(ArkCommonPostrm)
Package/luci-app-ark-router-full/postrm = $(ArkCommonPostrm)
Package/luci-app-ark-router-ap/postrm = $(ArkCommonPostrm)

$(eval $(call BuildPackage,luci-app-ark-router))
$(eval $(call BuildPackage,luci-app-ark-router-full))
$(eval $(call BuildPackage,luci-app-ark-router-ap))
