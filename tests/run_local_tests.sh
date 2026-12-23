#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# Limpa metadados do macOS em filesystem ExFAT (ignorando .git e dist) para evitar artefatos de teste
find "$REPO_DIR/root" "$REPO_DIR/src" "$REPO_DIR/scripts" "$REPO_DIR/tests" "$REPO_DIR/po" -name "._*" -delete 2>/dev/null || true

GREEN='\033[1;32m'
RED='\033[1;31m'
CYAN='\033[1;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

printf "${CYAN}============================================================${NC}\n"
printf "${CYAN}        ARK ROUTER: BATERIA DE TESTES LOCAIS (SEM ROTEADOR) ${NC}\n"
printf "${CYAN}============================================================${NC}\n\n"

NODE_CMD="node"
if ! command -v node >/dev/null 2>&1; then
	if command -v node.exe >/dev/null 2>&1; then
		NODE_CMD="node.exe"
	elif [ -x "/mnt/c/Program Files/nodejs/node.exe" ]; then
		NODE_CMD="/mnt/c/Program Files/nodejs/node.exe"
	fi
fi

if [ -z "${PYTHON_CMD:-}" ]; then
	if [ -n "${ARK_PYTHON_CMD:-}" ] && [ -x "$ARK_PYTHON_CMD" ]; then
		PYTHON_CMD="$ARK_PYTHON_CMD"
	elif [ -x "/Users/user/.antigravity-tools-env/bin/python3" ]; then
		PYTHON_CMD="/Users/user/.antigravity-tools-env/bin/python3"
	else
		PYTHON_CMD="python3"
		if ! "$PYTHON_CMD" -c "import sys" >/dev/null 2>&1; then
			if command -v python >/dev/null 2>&1 && python -c "import sys" >/dev/null 2>&1; then
				PYTHON_CMD="python"
			elif command -v py >/dev/null 2>&1 && py -c "import sys" >/dev/null 2>&1; then
				PYTHON_CMD="py"
			fi
		fi
	fi
fi
# Remove diretorios de ferramentas de dev (apk/speedtest do host) para nao vazar nos sandboxes ARK_ROOT
_sanitized_path=""
_old_ifs="$IFS"
IFS=":"
for _p in $PATH; do
	case "$_p" in
		"$HOME/.local/bin"|"$HOME/.local/bin/"|"$HOME/.antigravity-tools-env/bin"|"$HOME/.antigravity-tools-env/bin/") continue ;;
		"") continue ;;
		*) _sanitized_path="${_sanitized_path:+$_sanitized_path:}$_p" ;;
	esac
done
IFS="$_old_ifs"
export PATH="${_sanitized_path:-/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin}"

# Suítes extensas (ex.: test_wan_matrix.py com 47 casos) podem exceder 180s sob carga alta no Mac
export ANTIGRAVITY_PYTHON_TIMEOUT="${ANTIGRAVITY_PYTHON_TIMEOUT:-300}"

# 1. Validação de Sintaxe Shell e Auditoria Preventiva Anti-Colisão
printf "${YELLOW}[1/5] Verificando sintaxe BusyBox ash e colisões entre módulos (.sh)...${NC}\n"
"$PYTHON_CMD" "$REPO_DIR/scripts/audit_shell_scripts.py"
printf "${GREEN}✓ Scripts shell e módulos 100%% íntegros e sem colisões!${NC}\n\n"

check_node_syntax() {
	local f="$1"
	[ -f "$f" ] || return 0
	case "$f" in
		/mnt/[a-zA-Z]/*)
			"$PYTHON_CMD" -c "import subprocess, sys; p = sys.argv[1]; p = p[5].upper() + ':/' + p[7:]; res = subprocess.run(['$NODE_CMD', '--check', p], capture_output=True, text=True); sys.stdout.write(res.stdout); sys.stderr.write(res.stderr); sys.exit(res.returncode)" "$f"
			;;
		*)
			"$NODE_CMD" --check "$f"
			;;
	esac
}

# 2. Validação de Sintaxe Frontend (Node.js)
printf "${YELLOW}[2/5] Verificando integridade do JavaScript (node --check)...${NC}\n"
for js_file in "$REPO_DIR"/src/core/*.js "$REPO_DIR"/src/core/i18n/*.js "$REPO_DIR"/src/modules/*.js "$REPO_DIR"/root/www/luci-static/resources/protocol/*.js; do
	[ -f "$js_file" ] || continue
	check_node_syntax "$js_file"
done
check_node_syntax "$REPO_DIR/root/www/luci-static/resources/view/equipe-dashboard/overview.js"
check_node_syntax "$REPO_DIR/root/www/luci-static/resources/view/equipe-dashboard/telemetry.js"
for i18n_js in "$REPO_DIR"/root/www/luci-static/resources/view/equipe-dashboard/i18n.*.js; do
	[ -f "$i18n_js" ] || continue
	check_node_syntax "$i18n_js"
done
check_node_syntax "$REPO_DIR/root/www/luci-static/ark/ark-theme.js"
check_node_syntax "$REPO_DIR/root/www/luci-static/ark/ark-guides.js"
"$PYTHON_CMD" "$REPO_DIR/scripts/build_frontend_bundle.py" --check
"$NODE_CMD" "$SCRIPT_DIR/test_ui_capability_sync.cjs"
"$NODE_CMD" "$SCRIPT_DIR/test_card_accordions.mjs"
"$NODE_CMD" "$SCRIPT_DIR/test_onda0_frontend_security.mjs"
"$NODE_CMD" "$SCRIPT_DIR/test_onda2_frontend_spa.mjs"
"$NODE_CMD" "$SCRIPT_DIR/test_onda3_sec_wifi_spa_p1.mjs"
"$NODE_CMD" "$SCRIPT_DIR/test_rrm_ui_module.mjs"
"$NODE_CMD" "$SCRIPT_DIR/test_rrm_adv_ui.mjs"
"$PYTHON_CMD" "$SCRIPT_DIR/test_feature_remove_failures.py"
printf "${GREEN}✓ Código JavaScript e sincronia do bundle válidos!${NC}\n\n"

# 3. Execução da Matriz de Testes Unitários e Integração (Python)
printf "${YELLOW}[3/5] Executando matriz de testes de WAN, SQM, MTU, ARK Doctor e Cenários Lite vs Full...${NC}\n"
"$PYTHON_CMD" "$SCRIPT_DIR/test_wan_matrix.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_wan_media_topology.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_sqm_reliability.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_qos_resources.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_qos_ingress.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_qos_benchmark.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_led_hal.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_led_service_lifecycle.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_hardware_tune.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_bridger_and_dualcore_ap.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_roaming_calibration_and_rebind.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_satellite_shield.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_wifi_hostapd_safety.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_device_stations.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_asu_toggle.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_multiwan_speedtest_prompt.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_qos_package_deps.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_installer_ipk_qsdk.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_self_update_uclient_api.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_kernel_ota.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_qsdk_t7_bootloop_guards.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_fw3_1907_parity.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_multicore_optimization.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_doctor_safety.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_firewall_engine.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_amneziawg_and_mlo.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_loop_prevention.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_lite_vs_full_scenarios.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_post_upgrade_safeguards.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_dns_optimization.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_audit_wave1_wave2.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_audit_wave3.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_super_manual_p0_fixes.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_super_manual_p1_fixes.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_senior_audit_fixes.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_offline_review.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_netwatch.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_realtime_telemetry.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda0_boot_dns_dhcp.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda0_tls_rce_mocks.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda0_validation_injection.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda0_secrets_acls_cgis.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda1_locks_concurrency_flash.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda1_ipv6_doctor_wifi.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda1_apps_vpn_compat.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda1_pkg_ui.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda2_datapath_sqm_nft.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda2_net_daemons_mwan.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda2_wifi_mesh_doctor.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda2_apps_devices.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda2_leds_storage_starlink.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_port_topology_remap.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda3_contracts_p1.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_onda3_boot_datapath_p1.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_ui_deep_audit_fixes.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_ap_package_flavor.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_smart_rrm_phase0.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_ipv6_hygiene_and_eee.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_ark_cluster_and_rrm_sh.py"
"$PYTHON_CMD" -m pytest -v "$SCRIPT_DIR/test_ark_rrmd_solver_and_tpc.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_roam_rebind_submod3.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_rrm_phase4_adv.py"
"$PYTHON_CMD" -m pytest -v "$SCRIPT_DIR/test_ark_rrmd_11k_e4.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_forensic_p0_init_pkg.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_forensic_p0_devices_adblock.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_forensic_p0_datapath_net.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_v2248_audit_p0_p1_regressions.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_kernel_ota_shield.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_turbo_rpc.py"
printf "${GREEN}✓ Todos os testes unitários e de cenários passaram com sucesso!${NC}\n\n"

# 4. Auditoria de Contratos Funcionais, Preservação de Estado, Documentação e i18n
printf "${YELLOW}[4/5] Verificando contratos, documentação, preservação de estado e i18n...${NC}\n"
"$PYTHON_CMD" "$SCRIPT_DIR/verify_feature_contracts.py"
"$PYTHON_CMD" "$SCRIPT_DIR/test_audit_documentation.py"
"$PYTHON_CMD" "$SCRIPT_DIR/lab/test_interference_matrix.py"
"$PYTHON_CMD" "$REPO_DIR/scripts/audit_state_preservation.py" --strict
"$PYTHON_CMD" "$REPO_DIR/scripts/audit_i18n.py" --strict
"$PYTHON_CMD" "$REPO_DIR/scripts/audit_docs.py" --strict
"$PYTHON_CMD" "$REPO_DIR/scripts/generate_code_map.py" --check
printf "${GREEN}✓ Contratos funcionais, documentação viva, CODE_MAP, i18n e preservação aprovados!${NC}\n\n"

# 5. Auditoria de Minificação
printf "${YELLOW}[5/5] Testando pipeline de minificação...${NC}\n"
"$PYTHON_CMD" "$REPO_DIR/scripts/build_minified_assets.py" >/dev/null
check_node_syntax "$REPO_DIR/dist/minified/www/luci-static/resources/view/equipe-dashboard/overview.js"
check_node_syntax "$REPO_DIR/dist/minified/www/luci-static/resources/view/equipe-dashboard/telemetry.js"
printf "${GREEN}✓ Assets minificados e validados com sucesso!${NC}\n\n"

printf "${GREEN}============================================================${NC}\n"
printf "${GREEN}  PARABÉNS: 100%% DOS TESTES LOCAIS PASSARAM COM SUCESSO!     ${NC}\n"
printf "${GREEN}  Validação operacional na VM e no hardware é separada.     ${NC}\n"
printf "${GREEN}============================================================${NC}\n"
