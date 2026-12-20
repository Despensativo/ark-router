#!/bin/sh
# Shared resource ceilings for ARK-owned CAKE and HFSC queues (BusyBox ash).
[ -z "${_ARK_QOS_RESOURCES_LOADED:-}" ] || return 0
_ARK_QOS_RESOURCES_LOADED=1

ark_qos_memory_kb() {
    local mem_kb
    mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' "${ARK_ROOT:-}/proc/meminfo" 2>/dev/null || true)"
    case "$mem_kb" in ''|*[!0-9]*|??????????*) mem_kb=131072 ;; esac
    [ "$mem_kb" -gt 0 ] 2>/dev/null || mem_kb=131072
    printf '%s\n' "$mem_kb"
}

ark_qos_total_budget_kb() {
    local mem_kb
    mem_kb="$(ark_qos_memory_kb)"
    if [ "$mem_kb" -gt 3670016 ]; then printf '524288\n'
    elif [ "$mem_kb" -gt 1835008 ]; then printf '262144\n'
    elif [ "$mem_kb" -gt 786432 ]; then printf '131072\n'
    elif [ "$mem_kb" -gt 393216 ]; then printf '65536\n'
    elif [ "$mem_kb" -gt 196608 ]; then printf '32768\n'
    else printf '8192\n'; fi
}

ark_qos_module_present() {
    local module="$1" path
    case "$module" in ''|*[!a-zA-Z0-9_]*) return 1 ;; esac
    [ ! -d "${ARK_ROOT:-}/sys/module/$module" ] || return 0
    for path in "${ARK_ROOT:-}/lib/modules/$(uname -r)/$module".ko*; do
        [ ! -f "$path" ] || return 0
    done
    return 1
}

ark_qos_mq_candidate() {
    local p
    [ ! -f "${ARK_ROOT:-}/sys/kernel/debug/cake_mq_capable" ] || return 0
    ark_qos_module_present sch_cake_mq && return 0
    grep -qw cake_mq "${ARK_ROOT:-}/proc/kallsyms" 2>/dev/null && return 0
    for p in "${ARK_ROOT:-}/lib/modules/$(uname -r)/sch_cake.ko"*; do
        [ -f "$p" ] || continue
        grep -qa "cake_mq" "$p" 2>/dev/null && return 0
    done
    if [ -z "${ARK_ROOT:-}" ] && command -v modinfo >/dev/null 2>&1; then
        modinfo sch_cake 2>/dev/null | grep -q "cake_mq" && return 0
    fi
    return 1
}

ark_kernel_accel_mode() {
    local mode
    mode="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.ark_kernel_accel 2>/dev/null || true)"
    case "$mode" in
        0|off) printf 'off\n' ;;
        *) printf 'auto\n' ;;
    esac
}

ark_kernel_caps_load() {
    local rp="${ARK_ROOT:-}" krel kver f_rel="" f_ver="" tok k v _raw="" _cap_file=""
    local kmaj krest kmin _has_sfo_sysfs=0

    ARK_KCAP_RAW_CUSTOM=0
    ARK_KCAP_RAW_CAKE_MQ_SAFE=0
    ARK_KCAP_RAW_SFO_POST_IFB=0
    ARK_KCAP_RAW_SFO_BRIDGER_SAFE=0
    ARK_KCAP_RAW_MTK_WAN_TX_MQ=0
    ARK_KCAP_RAW_MTK_WAN_TX_QUEUES=0
    ARK_KCAP_RAW_PPPOE_RCU=0
    ARK_KCAP_RAW_PPPOE_GRO_GSO=0
    ARK_KCAP_RAW_MTK_DSA_GRO=0
    ARK_KCAP_RAW_BTF=0
    ARK_KCAP_REV=""
    ARK_KCAP_PROFILE="stock"

    ARK_KCAP_CAKE_MQ_SAFE=0
    ARK_KCAP_SFO_POST_IFB=0
    ARK_KCAP_SFO_BRIDGER_SAFE=0
    ARK_KCAP_MTK_WAN_TX_MQ=0
    ARK_KCAP_MTK_WAN_TX_QUEUES=0
    ARK_KCAP_PPPOE_RCU=0
    ARK_KCAP_PPPOE_GRO_GSO=0
    ARK_KCAP_MTK_DSA_GRO=0
    ARK_KCAP_BTF=0
    ARK_KCAP_ACCEL_MODE="$(ark_kernel_accel_mode)"

    krel="${ARK_TEST_KVER:-}"
    if [ -z "$krel" ]; then
        if [ -r "${rp}/proc/sys/kernel/osrelease" ]; then
            krel="$(cat "${rp}/proc/sys/kernel/osrelease" 2>/dev/null || echo 0.0)"
        elif [ -z "$rp" ] && [ "$(uname -s 2>/dev/null || true)" = "Linux" ]; then
            krel="$(uname -r 2>/dev/null || echo 0.0)"
        else
            krel="0.0"
        fi
    fi

    # Layer 1 (drift-proof live sysfs probe for pesa1234 999-714..717 SFO post-IFB)
    if [ -r "${rp}/sys/module/nf_flow_table/parameters/sqm_compat" ] && \
       [ -r "${rp}/sys/module/ifb/parameters/nf_ingress" ]; then
        _has_sfo_sysfs=1
        ARK_KCAP_RAW_CUSTOM=1
        ARK_KCAP_RAW_SFO_POST_IFB=1
        ARK_KCAP_RAW_SFO_BRIDGER_SAFE=1
        ARK_KCAP_PROFILE="ark-custom"
    fi

    # Layer 2 (kernel-exported /sys/kernel/ark_caps, zero drift on rollback)
    if [ -r "${rp}/sys/kernel/ark_caps" ]; then
        _raw="$(tr '\n' ' ' < "${rp}/sys/kernel/ark_caps" 2>/dev/null || true)"
        ARK_KCAP_RAW_CUSTOM=1
        ARK_KCAP_PROFILE="ark-custom"
    else
        # Layer 3 (fail-closed ROM manifest fallback bound strictly to running kernel)
        for _cap_file in "${rp}/usr/lib/ark-kernel/caps" "${rp}/etc/ark-kernel-caps"; do
            [ -r "$_cap_file" ] || continue
            f_rel="$(sed -n 's/^kernel_release=//p' "$_cap_file" 2>/dev/null | head -n 1)"
            f_ver="$(sed -n 's/^kernel_version=//p' "$_cap_file" 2>/dev/null | head -n 1)"
            kver=""
            [ -r "${rp}/proc/version" ] && kver="$(cat "${rp}/proc/version" 2>/dev/null || true)"
            if [ -n "$f_rel" ] && [ "$f_rel" = "$krel" ] && { [ -z "$f_ver" ] || [ "$f_ver" = "$kver" ]; }; then
                _raw="$(tr '\n' ' ' < "$_cap_file" 2>/dev/null || true)"
                ARK_KCAP_RAW_CUSTOM=1
                ARK_KCAP_PROFILE="ark-custom"
            fi
            break
        done
    fi

    for tok in $_raw; do
        k="${tok%%=*}"
        v="${tok#*=}"
        case "$k:$v" in
            cake_mq_701_03:1)      ARK_KCAP_RAW_CAKE_MQ_SAFE=1 ;;
            sfo_post_ifb:1)        ARK_KCAP_RAW_SFO_POST_IFB=1 ;;
            sfo_bridger_999_714:1) ARK_KCAP_RAW_SFO_BRIDGER_SAFE=1 ;;
            mtk_wan_tx_mq:1)       ARK_KCAP_RAW_MTK_WAN_TX_MQ=1 ;;
            pppoe_rcu:1)           ARK_KCAP_RAW_PPPOE_RCU=1 ;;
            pppoe_gro_gso:1)       ARK_KCAP_RAW_PPPOE_GRO_GSO=1 ;;
            mtk_dsa_gro:1)         ARK_KCAP_RAW_MTK_DSA_GRO=1 ;;
            btf:1)                 ARK_KCAP_RAW_BTF=1 ;;
            ark_rev:*)
                case "$v" in
                    ''|*[!a-zA-Z0-9._-]*) ;;
                    *) ARK_KCAP_REV="$v" ;;
                esac
                ;;
            mtk_wan_tx_queues:*)
                case "$v" in
                    ''|*[!0-9]*) ;;
                    *) [ "$v" -gt 0 ] 2>/dev/null && ARK_KCAP_RAW_MTK_WAN_TX_QUEUES="$v" ;;
                esac
                ;;
            profile:*)
                case "$v" in
                    ''|*[!a-zA-Z0-9._-]*) ;;
                    *) ARK_KCAP_PROFILE="$v" ;;
                esac
                ;;
        esac
    done

    # Layer 4 (upstream Linux >= 7.2 natively carries cake_mq fix 701-03)
    kmaj="${krel%%.*}"
    krest="${krel#*.}"
    kmin="${krest%%[!0-9]*}"
    case "$kmaj" in ''|*[!0-9]*) kmaj=0 ;; esac
    case "$kmin" in ''|*[!0-9]*) kmin=0 ;; esac
    if [ "$kmaj" -gt 7 ] 2>/dev/null || { [ "$kmaj" -eq 7 ] && [ "$kmin" -ge 2 ]; } 2>/dev/null; then
        ARK_KCAP_RAW_CAKE_MQ_SAFE=1
    fi

    # Layer 5 (fail-closed live cross-probes)
    ark_qos_mq_candidate || ARK_KCAP_RAW_CAKE_MQ_SAFE=0
    if [ "$ARK_KCAP_RAW_SFO_POST_IFB" = "1" ] && [ "$_has_sfo_sysfs" != "1" ]; then
        if [ ! -d "${rp}/sys/module/nf_flow_table" ] && ! grep -qw nf_flow_table "${rp}/proc/kallsyms" 2>/dev/null; then
            ARK_KCAP_RAW_SFO_POST_IFB=0
        fi
    fi

    if [ -r "${rp}/sys/kernel/btf/vmlinux" ]; then
        ARK_KCAP_RAW_BTF=1
    fi
    ARK_KCAP_BTF="$ARK_KCAP_RAW_BTF"

    # Layer 6 (explicit separation gate: ark_kernel_accel=off forces pure stock behavior for A/B testing)
    if [ "$ARK_KCAP_ACCEL_MODE" = "auto" ]; then
        ARK_KCAP_CAKE_MQ_SAFE="$ARK_KCAP_RAW_CAKE_MQ_SAFE"
        ARK_KCAP_SFO_POST_IFB="$ARK_KCAP_RAW_SFO_POST_IFB"
        ARK_KCAP_SFO_BRIDGER_SAFE="$ARK_KCAP_RAW_SFO_BRIDGER_SAFE"
        ARK_KCAP_MTK_WAN_TX_MQ="$ARK_KCAP_RAW_MTK_WAN_TX_MQ"
        ARK_KCAP_MTK_WAN_TX_QUEUES="$ARK_KCAP_RAW_MTK_WAN_TX_QUEUES"
        ARK_KCAP_PPPOE_RCU="$ARK_KCAP_RAW_PPPOE_RCU"
        ARK_KCAP_PPPOE_GRO_GSO="$ARK_KCAP_RAW_PPPOE_GRO_GSO"
        ARK_KCAP_MTK_DSA_GRO="$ARK_KCAP_RAW_MTK_DSA_GRO"
    fi
    return 0
}

ark_kernel_sfo_sysfs_set() {
    local want="${1:-0}" rp="${ARK_ROOT:-}" p f cur norm changed=0
    case "$want" in 0|1) ;; *) return 1 ;; esac
    for p in nf_flow_table/parameters/sqm_compat ifb/parameters/nf_ingress ifb/parameters/direct_xmit; do
        f="${rp}/sys/module/${p}"
        [ -w "$f" ] || continue
        cur="$(cat "$f" 2>/dev/null | tr -d ' \t\r\n' || true)"
        case "$cur" in
            1|Y|y) norm=1 ;;
            *) norm=0 ;;
        esac
        if [ "$norm" != "$want" ]; then
            printf '%s\n' "$want" > "$f" 2>/dev/null && changed=1 || true
        fi
    done
    [ "$changed" -eq 1 ] && rm -f "${rp}/tmp/ark-hw-cache.json" "${rp}/tmp/ark-hw-cache.ts" 2>/dev/null || true
    return 0
}

ark_kernel_mtk_sysfs_sync() {
    local rp="${ARK_ROOT:-}" mode _rx_dim=0 _dsa_want=1 f cur norm changed=0
    mode="$(ark_kernel_accel_mode)"
    if [ "$mode" = "off" ]; then
        _dsa_want=0
        _rx_dim=0
    else
        _rx_dim="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.hardware.ark_rx_dim_max_us 2>/dev/null || echo 0)"
        case "$_rx_dim" in ''|*[!0-9]*) _rx_dim=0 ;; esac
        [ "$_rx_dim" -gt 250 ] 2>/dev/null && _rx_dim=250
    fi
    f="${rp}/sys/module/mtk_eth/parameters/rx_dim_max_us"
    if [ -w "$f" ]; then
        cur="$(cat "$f" 2>/dev/null | tr -d ' \t\r\n' || true)"
        if [ "$cur" != "$_rx_dim" ]; then
            printf '%s\n' "$_rx_dim" > "$f" 2>/dev/null && changed=1 || true
        fi
    fi
    f="${rp}/sys/module/mtk_eth/parameters/dsa_gro"
    if [ -w "$f" ]; then
        cur="$(cat "$f" 2>/dev/null | tr -d ' \t\r\n' || true)"
        case "$cur" in 1|Y|y) norm=1 ;; *) norm=0 ;; esac
        if [ "$norm" != "$_dsa_want" ]; then
            printf '%s\n' "$_dsa_want" > "$f" 2>/dev/null && changed=1 || true
        fi
    fi
    [ "$changed" -eq 1 ] && rm -f "${rp}/tmp/ark-hw-cache.json" "${rp}/tmp/ark-hw-cache.ts" 2>/dev/null || true
    return 0
}

ark_qos_egress_mq_eligible() {
    local iface="$1" sec="${2:-}" tx1_dir uev_file drv_link drv_name devtype="" force=""
    case "$iface" in
        ''|lo|ifb*|pppoe*|ppp*|br-*|wg*|tailscale*|zt*|tun*|tap*|veth*|sit*|gre*|gretap*|ip6tnl*|ip6gre*|erspan*|teql*|wlan*|phy*|ath*|ra*|mld*|*.*|*@*|*[!a-zA-Z0-9_.:@-]*)
            return 1 ;;
    esac
    tx1_dir="${ARK_ROOT:-}/sys/class/net/${iface}/queues/tx-1"
    [ -n "${ARK_ROOT:-}" ] || [ -d "$tx1_dir" ] || tx1_dir="/sys/class/net/${iface}/queues/tx-1"
    [ -d "$tx1_dir" ] || return 1
    if [ -n "$sec" ]; then
        force="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.$sec.ark_egress_mq" 2>/dev/null || true)"
        case "$force" in
            0) return 1 ;;
            1) return 0 ;;
        esac
    fi
    # V-P0-6: Require 701-03 (ARK_KCAP_CAKE_MQ_SAFE=1) and honor ark_kernel_accel=off on real/kernel-declared systems.
    ark_kernel_caps_load
    if [ "${ARK_KCAP_CAKE_MQ_SAFE:-0}" != "1" ]; then
        if [ -z "${ARK_ROOT:-}" ] || [ "${ARK_KCAP_ACCEL_MODE:-auto}" = "off" ] || [ -n "${ARK_TEST_KVER:-}" ] || [ -r "${ARK_ROOT}/proc/sys/kernel/osrelease" ]; then
            return 1
        fi
    fi
    uev_file="${ARK_ROOT:-}/sys/class/net/${iface}/uevent"
    [ -n "${ARK_ROOT:-}" ] || [ -f "$uev_file" ] || uev_file="/sys/class/net/${iface}/uevent"
    if [ -f "$uev_file" ]; then
        devtype="$(sed -n 's/^DEVTYPE=//p' "$uev_file" 2>/dev/null | head -n 1)"
        case "$devtype" in
            vlan|bridge|dsa|wlan|ppp|wireguard|bond|team|macvlan|ipvlan|vxlan|geneve|tun|tap)
                return 1 ;;
        esac
    fi
    drv_link="${ARK_ROOT:-}/sys/class/net/${iface}/device/driver"
    [ -n "${ARK_ROOT:-}" ] || [ -L "$drv_link" ] || [ -e "$drv_link" ] || drv_link="/sys/class/net/${iface}/device/driver"
    if [ -L "$drv_link" ] || [ -e "$drv_link" ]; then
        drv_name="$(readlink "$drv_link" 2>/dev/null || true)"
        drv_name="${drv_name##*/}"
        case "$drv_name" in
            mtk_soc_eth)
                # [AL-ARK-024][AL-ARK-035] Stock mtk_soc_eth hardcodes queue=mac->id ignoring xps_cpus;
                # unlock automatically ONLY when ARK Custom Kernel advertises 999-9915 (mtk_wan_tx_mq=1).
                [ "${ARK_KCAP_MTK_WAN_TX_MQ:-0}" = "1" ] && return 0
                return 1 ;;
            mt7530*|ess_edma|qca*|ag71xx|ar933x*|*dwmac*|stmmac*|bcm4908*|bcm63xx*|bcmgenet*|bgmac*|b53*|mvneta|mvpp2|fec|r8152|ax88179*|cdc_*|rndis_*|smsc*)
                return 1 ;;
        esac
    fi
    return 0
}

ark_qos_shaper_units() {
    # Reserve a common share per active direction and per potential cake_mq child.
    # Keep at least two shares so upload-only never doubles the old per-root cap.
    local mq_candidate=0 cores=0 tun_wan=0
    ark_qos_mq_candidate && mq_candidate=1
    ark_kernel_caps_load
    if command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan; then
        tun_wan=1
    fi
    if [ -r "${ARK_ROOT:-}/proc/cpuinfo" ]; then
        cores="$(grep -c '^processor' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null || echo 0)"
        case "$cores" in ''|*[!0-9]*) cores=0 ;; esac
    fi
    uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} show sqm 2>/dev/null | awk -F= '
        { split($1, p, "."); sec=p[2]; key=p[3]; val=$2;
          gsub(/\047/, "", val);
          if (key == "") type[sec]=val;
          else value[sec,key]=val; }
        END { for (sec in type) if (type[sec] == "queue" && value[sec,"enabled"] == "1") {
          dl=value[sec,"download"]; ul=value[sec,"upload"];
          iface=value[sec,"interface"]; qdisc=value[sec,"qdisc"];
          dl_k=(dl ~ /^[0-9]+$/ ? dl+0 : 0);
          if (iface ~ /^[a-zA-Z0-9_.:@-]+$/)
            print sec, iface, (dl_k > 0 ? 1 : 0),
              (ul ~ /^[0-9]+$/ && ul+0 > 0 ? 1 : 0), (qdisc == "cake_mq" ? 1 : (qdisc == "cake" ? 2 : 0)), dl_k;
        }}' | {
        local units=0 sec iface dl ul mq dl_k path children dl_children pred_min ov_min drv_link drv_name
        while read -r sec iface dl ul mq dl_k; do
            if [ "$dl" = 1 ]; then
                dl_children=1
                if [ -d "${ARK_ROOT:-}/sys/class/net/ifb4$iface/queues/tx-1" ] && {
                    [ "$mq" = 1 ] ||
                    { [ "$mq" = 2 ] && [ "$mq_candidate" = 1 ] && [ "$tun_wan" = "0" ] && { [ "${ARK_KCAP_CAKE_MQ_SAFE:-0}" = "1" ] || { [ "${ARK_KCAP_ACCEL_MODE:-auto}" != "off" ] && [ -z "${ARK_TEST_KVER:-}" ] && [ ! -r "${ARK_ROOT:-}/proc/sys/kernel/osrelease" ]; }; }; } ||
                    grep -Fqx "ifb4$iface" "${ARK_ROOT:-}/tmp/ark_sqm_cake_mq.state" 2>/dev/null
                }; then
                    dl_children=0
                    for path in "${ARK_ROOT:-}/sys/class/net/ifb4$iface"/queues/tx-*; do
                        [ ! -d "$path" ] || dl_children=$((dl_children + 1))
                    done
                    [ "$dl_children" -gt 0 ] || dl_children=1
                    if [ "$cores" -gt 1 ] && [ "$dl_children" -gt "$cores" ]; then
                        dl_children="$cores"
                    fi
                elif [ "$mq" = 2 ] && [ "${ARK_KCAP_CAKE_MQ_SAFE:-0}" = "1" ] && [ "$tun_wan" = "0" ] && [ "$cores" -ge 2 ] 2>/dev/null; then
                    # Predict multi-queue IFB sub-qdiscs before creation so UCI memlimit matches doctor.sh
                    pred_min=0
                    ov_min="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.$sec.ark_ifb_mq_min_kbps" 2>/dev/null || true)"
                    case "$ov_min" in
                        0) pred_min=0 ;;
                        ''|*[!0-9]*)
                            if [ "$cores" -ge 4 ] 2>/dev/null; then
                                case "$iface" in pppoe*|ppp*) pred_min=500000 ;; *) pred_min=1000000 ;; esac
                            elif [ "${ARK_KCAP_RAW_CUSTOM:-0}" = "1" ]; then
                                case "$iface" in pppoe*|ppp*) pred_min=250000 ;; *) pred_min=350000 ;; esac
                            fi
                            ;;
                        *) pred_min="$ov_min" ;;
                    esac
                    if [ "$pred_min" -gt 0 ] 2>/dev/null && [ "${dl_k:-0}" -ge "$pred_min" ] 2>/dev/null; then
                        dl_children="$cores"
                        [ "$dl_children" -gt 8 ] && dl_children=8
                    fi
                fi
                units=$((units + dl_children))
            fi
            [ "$ul" = 1 ] || continue
            children=1
            if [ "$mq" = 1 ] || grep -Fqx "$iface" "${ARK_ROOT:-}/tmp/ark_sqm_cake_mq.state" 2>/dev/null || { [ "$mq" = 2 ] && [ "$mq_candidate" = 1 ] && ark_qos_egress_mq_eligible "$iface" "$sec"; }; then
                children=0
                for path in "${ARK_ROOT:-}/sys/class/net/$iface"/queues/tx-*; do
                    [ ! -d "$path" ] || children=$((children + 1))
                done
                [ "$children" -gt 0 ] || children=1
                drv_name=""
                drv_link="${ARK_ROOT:-}/sys/class/net/${iface}/device/driver"
                [ -n "${ARK_ROOT:-}" ] || [ -L "$drv_link" ] || [ -e "$drv_link" ] || drv_link="/sys/class/net/${iface}/device/driver"
                if [ -L "$drv_link" ] || [ -e "$drv_link" ]; then
                    drv_name="$(readlink "$drv_link" 2>/dev/null || true)"
                    drv_name="${drv_name##*/}"
                fi
                if [ "$drv_name" = "mtk_soc_eth" ] && [ "${ARK_KCAP_MTK_WAN_TX_MQ:-0}" = "1" ]; then
                    # 999-9915 hashes across mac->txq_count queues (or all 16 exposed tx-* if unspecified),
                    # independent of CPU core count: never under-reserve memlimit by clamping to $cores.
                    if [ "${ARK_KCAP_MTK_WAN_TX_QUEUES:-0}" -gt 0 ] 2>/dev/null && [ "${ARK_KCAP_MTK_WAN_TX_QUEUES:-0}" -le "$children" ] 2>/dev/null; then
                        children="$ARK_KCAP_MTK_WAN_TX_QUEUES"
                    fi
                elif [ "$cores" -gt 1 ] && [ "$children" -gt "$cores" ]; then
                    children="$cores"
                fi
            fi
            units=$((units + children))
        done
        [ "$units" -ge 2 ] || units=2
        printf '%s\n' "$units"
    }
}

ark_qos_direction_budget_bytes() {
    local budget units share
    budget="$(ark_qos_total_budget_kb)"
    units="$(ark_qos_shaper_units)"
    share=$((budget / units))
    [ "$share" -gt 0 ] || { echo 'Orcamento QoS insuficiente' >&2; return 1; }
    printf '%s\n' "$((share * 1024))"
}

ark_qos_cake_memlimit() {
    local bytes
    bytes="$(ark_qos_direction_budget_bytes)" || return 1
    if [ "$((bytes % 1048576))" -eq 0 ]; then
        printf '%sM' "$((bytes / 1048576))"
    else
        printf '%sK' "$((bytes / 1024))"
    fi
}

ark_qos_ctinfo_fallback() {
    logger -t ARK-QoS 'ctinfo indisponivel: SQM continua sem restauracao DSCP bidirecional' 2>/dev/null || true
    return 1
}

ark_qos_install_ctinfo() {
    local dev="$1" ip_pref="$2" ip6_pref="$3" tc_cmd="${4:-tc}" small="${5:-0}" failed=0
    ark_qos_module_present act_ctinfo || { ark_qos_ctinfo_fallback; return 1; }
    if ! modprobe -q act_ctinfo 2>/dev/null; then
        [ -d "${ARK_ROOT:-}/sys/module/act_ctinfo" ] || \
            grep -qw act_ctinfo "${ARK_ROOT:-}/proc/modules" 2>/dev/null || {
                ark_qos_ctinfo_fallback; return 1
            }
    fi
    if [ "$small" = 1 ]; then
        "$tc_cmd" filter add dev "$dev" parent ffff: protocol ip pref "$ip_pref" u32 match u16 0x0000 0xfe00 at 2 action ctinfo dscp 0x0000003f 0x00000080 continue 2>/dev/null || failed=1
        "$tc_cmd" filter add dev "$dev" parent ffff: protocol ipv6 pref "$ip6_pref" u32 match u16 0x0000 0xfe00 at 4 action ctinfo dscp 0x0000003f 0x00000080 continue 2>/dev/null || failed=1
    else
        "$tc_cmd" filter add dev "$dev" parent ffff: protocol ip pref "$ip_pref" u32 match u32 0 0 action ctinfo dscp 0x0000003f 0x00000080 continue 2>/dev/null || failed=1
        "$tc_cmd" filter add dev "$dev" parent ffff: protocol ipv6 pref "$ip6_pref" u32 match u32 0 0 action ctinfo dscp 0x0000003f 0x00000080 continue 2>/dev/null || failed=1
    fi
    if [ "$failed" = 1 ]; then
        "$tc_cmd" filter del dev "$dev" parent ffff: pref "$ip_pref" 2>/dev/null || true
        "$tc_cmd" filter del dev "$dev" parent ffff: pref "$ip6_pref" 2>/dev/null || true
        ark_qos_ctinfo_fallback
        return 1
    fi
    return 0
}

# V-P1-13: Serialized SQM restart that restores cake_mq, voice-tin filters, gaming ports/BQL, and ark_hybrid_ft.
ark_sqm_restart_with_accel() {
    local _sqm_init="${ARK_ROOT:-}/etc/init.d/sqm"
    local _lib_dir="${ARK_LIB_DIR:-/usr/lib/ark}"
    local _rc=0 _s _if
    [ -x "$_sqm_init" ] || return 0
    "$_sqm_init" restart >/dev/null 2>&1 || _rc=$?
    [ "$_rc" -eq 0 ] || return "$_rc"
    if [ "${ARK_IN_SQM_RESTART_ACCEL:-0}" != "1" ]; then
        ARK_IN_SQM_RESTART_ACCEL=1
        if ! command -v ark_promote_cake_mq >/dev/null 2>&1 && [ -f "${_lib_dir}/modules/sqm.sh" ]; then
            . "${_lib_dir}/modules/sqm.sh" 2>/dev/null || true
        fi
        if [ "${ARK_IN_SQM_PROMOTE:-0}" != "1" ]; then
            command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq >/dev/null 2>&1 || true
        elif command -v ark_apply_ingress_voice_tin_filters >/dev/null 2>&1; then
            for _s in $(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
                [ "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.${_s}.enabled" 2>/dev/null || echo 0)" = "1" ] || continue
                _if="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.${_s}.interface" 2>/dev/null || true)"
                [ -n "$_if" ] && ark_apply_ingress_voice_tin_filters "$_if" >/dev/null 2>&1 || true
            done
        fi
        if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${_lib_dir}/hw-tune.sh" ]; then
            . "${_lib_dir}/hw-tune.sh" 2>/dev/null || true
        fi
        command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
        ARK_IN_SQM_RESTART_ACCEL=0
    fi
    return 0
}
