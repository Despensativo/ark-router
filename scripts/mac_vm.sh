#!/usr/bin/env bash
# ==============================================================================
# ARK Router — Gerenciador CLI da Máquina Virtual no macOS (UTM / QEMU Headless)
# ==============================================================================
# Uso:
#   ./scripts/mac_vm.sh start [modern|legacy]  - Inicia a VM em segundo plano (-snapshot)
#   ./scripts/mac_vm.sh stop                   - Encerra a VM limpa e seguramente
#   ./scripts/mac_vm.sh status                 - Exibe status do processo e portas
#   ./scripts/mac_vm.sh shell                  - Abre console serial interativo com a VM
#   ./scripts/mac_vm.sh deploy                 - Realiza deploy direto do código na VM
#   ./scripts/mac_vm.sh test                   - Executa bateria de testes canônica na VM
# ==============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

VM_DIR="${ARK_VM_DIR:-$HOME/Downloads/OpenWrt-ARK-UTM}"
PID_FILE="/tmp/ark_vm_qemu.pid"
SERIAL_SOCK="/tmp/qemu_serial.sock"
LOG_FILE="/tmp/ark_vm_qemu.log"
IMG_TYPE_FILE="/tmp/ark_vm_qemu.type"

HTTP_PORT="${ARK_VM_HTTP_PORT:-8085}"
SSH_PORT="${ARK_VM_SSH_PORT:-2225}"
VM_PASS="${ARK_ROUTER_TEST_PASSWORD:-password}"

PYTHON_BIN="/Users/user/.antigravity-tools-env/bin/python3"
if [ ! -x "$PYTHON_BIN" ]; then
    PYTHON_BIN="$(command -v python3 || echo python3)"
fi

find_qemu() {
    if [ -x "/opt/homebrew/bin/qemu-system-x86_64" ]; then
        echo "/opt/homebrew/bin/qemu-system-x86_64"
    elif command -v qemu-system-x86_64 >/dev/null 2>&1; then
        command -v qemu-system-x86_64
    else
        echo ""
    fi
}

find_qemu_aarch64() {
    if [ -x "/opt/homebrew/bin/qemu-system-aarch64" ]; then
        echo "/opt/homebrew/bin/qemu-system-aarch64"
    elif command -v qemu-system-aarch64 >/dev/null 2>&1; then
        command -v qemu-system-aarch64
    else
        echo ""
    fi
}

is_running() {
    if [ -f "$PID_FILE" ]; then
        local pid
        pid="$(cat "$PID_FILE" 2>/dev/null || true)"
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            return 0
        fi
    fi
    # Fallback checando ps por qemu-system-* com nossa porta
    local alt_pid
    alt_pid="$(pgrep -f "qemu-system-.*hostfwd=tcp::$HTTP_PORT" | head -n1 || true)"
    if [ -n "$alt_pid" ]; then
        echo "$alt_pid" > "$PID_FILE"
        return 0
    fi
    return 1
}

wait_serial() {
    printf "Aguardando inicializacao do console serial..."
    "$PYTHON_BIN" -c "
import socket, time, sys
s = None
for _ in range(30):
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.connect('$SERIAL_SOCK')
        break
    except Exception:
        if s is not None:
            try:
                s.close()
            except Exception:
                pass
            s = None
        time.sleep(0.2)
if s is None:
    sys.exit(1)
try:
    s.settimeout(0.5)
    start = time.time()
    buf_acc = ''
    sent_enter = False
    sent_enter_at = None
    while time.time() - start < 120:
        try:
            chunk = s.recv(4096).decode('utf-8', errors='ignore')
            if chunk:
                buf_acc = (buf_acc + chunk)[-8192:]
        except Exception:
            pass
        if ('Please press Enter' in buf_acc or 'procd: - init complete -' in buf_acc) and not sent_enter:
            s.sendall(b'\n')
            sent_enter = True
            sent_enter_at = time.time()
        elif 'Linux version' in buf_acc and (time.time() - start) > 60 and not sent_enter:
            s.sendall(b'\n')
            sent_enter = True
            sent_enter_at = time.time()
        if sent_enter and (
            'br-lan: link becomes ready' in buf_acc
            or 'procd: - init complete -' in buf_acc
            or 'root@' in buf_acc
            or (sent_enter_at is not None and (time.time() - sent_enter_at) >= 12.0)
        ):
            time.sleep(1.5)
            s.close()
            sys.exit(0)
        time.sleep(0.5)
    s.close()
    sys.exit(1)
except Exception:
    sys.exit(1)
" 2>/dev/null && echo " [OK]" || { echo " [TIMEOUT]"; return 1; }
}

bootstrap_vm_auth() {
    local mode="${1:-legacy}"
    echo "Configurando credenciais padrao e acesso SSH no Dropbear..."
    "$PYTHON_BIN" - <<EOF 2>/dev/null || true
import socket, time
try:
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect("$SERIAL_SOCK")
    s.settimeout(2.0)
    for _ in range(3):
        s.sendall(b"\n")
        time.sleep(0.3)
    time.sleep(0.5)
    cmds = []
    if "$mode".startswith("arm64"):
        cmds.extend([
            b"uci set network.wan=interface\n",
            b"uci set network.wan.device='eth1'\n",
            b"uci set network.wan.proto='dhcp'\n",
            b"uci commit network\n",
            b"/etc/init.d/network reload 2>/dev/null || ifup wan 2>/dev/null || true\n",
        ])
    else:
        cmds.append(b"ip route add default via 192.168.1.2 dev br-lan 2>/dev/null || true\n")
    cmds.extend([
        b"(echo '$VM_PASS'; sleep 1; echo '$VM_PASS') | passwd root\n",
        b"uci set dropbear.@dropbear[0].RootPasswordAuth='on'\n",
        b"uci set dropbear.@dropbear[0].PasswordAuth='on'\n",
        b"uci commit dropbear\n",
        b"/etc/init.d/dropbear restart\n"
    ])
    for c in cmds:
        s.sendall(c)
        time.sleep(0.4)
    time.sleep(1.5)
    s.close()
except Exception:
    pass
EOF
    printf "Aguardando Dropbear aceitar conexoes SSH..."
    if "$PYTHON_BIN" -c "
import socket, time, sys
for _ in range(30):
    try:
        s = socket.create_connection(('127.0.0.1', int('$SSH_PORT')), timeout=1.5)
        s.settimeout(1.5)
        banner = s.recv(64)
        s.close()
        if banner.startswith(b'SSH-2.0-'):
            sys.exit(0)
    except Exception:
        pass
    time.sleep(1.0)
sys.exit(1)
" 2>/dev/null; then
        echo " [OK]"
        return 0
    fi
    echo " [TIMEOUT]"
    return 1
}

cmd_start() {
    local target_type="${1:-modern}"
    local img_path=""
    local is_arm64=0

    case "$target_type" in
        arm64|24-arm64|modern-arm64)
            img_path="$VM_DIR/OpenWrt-24-ARM64.img"
            target_type="arm64 (OpenWrt 24.10.1 ARM64)"
            is_arm64=1
            ;;
        modern|24|24.10)
            img_path="$VM_DIR/OpenWrt-24-Moderno.img"
            target_type="modern (OpenWrt 24)"
            ;;
        legacy|19|19.07)
            img_path="$VM_DIR/OpenWrt-19-Legado.img"
            target_type="legacy (OpenWrt 19)"
            ;;
        *)
            if [ -f "$target_type" ]; then
                img_path="$target_type"
                target_type="custom ($target_type)"
            else
                echo "Erro: Tipo de imagem desconhecido '$target_type'. Use 'arm64', 'modern' ou 'legacy'."
                exit 1
            fi
            ;;
    esac

    if is_running; then
        local pid
        pid="$(cat "$PID_FILE")"
        echo "A VM ARK Router ja esta em execucao (PID: $pid)."
        echo "Portas ativas: LuCI HTTP -> http://localhost:$HTTP_PORT | SSH -> localhost:$SSH_PORT"
        exit 0
    fi

    if [ "$is_arm64" = "1" ] && [ ! -f "$img_path" ]; then
        local gz_url="https://downloads.openwrt.org/releases/24.10.1/targets/armsr/armv8/openwrt-24.10.1-armsr-armv8-generic-ext4-combined-efi.img.gz"
        local gz_path="$VM_DIR/openwrt-24.10.1-armsr-armv8-generic-ext4-combined-efi.img.gz"
        mkdir -p "$VM_DIR"
        echo "Baixando imagem oficial OpenWrt 24.10.1 ARM64 EFI para $img_path..."
        curl -fL -# -o "$gz_path" "$gz_url"
        gunzip -c "$gz_path" > "${img_path}.tmp" || [ "$?" -eq 2 ]
        [ -s "${img_path}.tmp" ] || { echo "Erro: falha ao descompactar $gz_path"; exit 1; }
        rm -f "$gz_path"
        dd if=/dev/zero bs=1m count=256 >> "${img_path}.tmp" 2>/dev/null
        mv -f "${img_path}.tmp" "$img_path"
    fi

    if [ ! -f "$img_path" ]; then
        echo "Erro: Imagem de disco nao encontrada em:"
        echo "  $img_path"
        echo ""
        echo "Para preparar as imagens homologadas no Mac, execute:"
        echo "  $SCRIPT_DIR/prepare_mac_utm_image.sh"
        exit 1
    fi

    local qemu_bin
    if [ "$is_arm64" = "1" ]; then
        qemu_bin="$(find_qemu_aarch64)"
    else
        qemu_bin="$(find_qemu)"
    fi
    if [ -z "$qemu_bin" ]; then
        echo "Erro: QEMU nao encontrado. Instale via Homebrew:"
        echo "  brew install qemu"
        exit 1
    fi

    rm -f "$SERIAL_SOCK" "$LOG_FILE"
    echo "$target_type" > "$IMG_TYPE_FILE"

    echo "Iniciando VM ARK Router [$target_type] em segundo plano..."
    echo "  Imagem: $img_path"
    echo "  Modo de protecao: -snapshot (alteracoes descartadas ao desligar)"
    echo "  Portas: LuCI http://localhost:$HTTP_PORT | SSH porta $SSH_PORT"

    local ovmf_path=""
    local net_dev="virtio-net-pci"
    local accel_mode="tcg"
    if [ "$is_arm64" = "1" ]; then
        for cand_fw in /opt/homebrew/share/qemu/edk2-aarch64-code.fd /usr/local/share/qemu/edk2-aarch64-code.fd; do
            if [ -r "$cand_fw" ]; then
                ovmf_path="$cand_fw"
                break
            fi
        done
        if "$qemu_bin" -accel help 2>/dev/null | grep -qw "hvf"; then
            accel_mode="hvf"
        fi
    else
        case "$target_type" in
            modern*|*24*)
                for cand_fw in /opt/homebrew/share/qemu/edk2-x86_64-code.fd /usr/local/share/qemu/edk2-x86_64-code.fd; do
                    if [ -r "$cand_fw" ]; then
                        ovmf_path="$cand_fw"
                        break
                    fi
                done
                ;;
            legacy*|*19*)
                net_dev="e1000"
                ;;
        esac
    fi

    local vm_pid
    vm_pid="$("$PYTHON_BIN" -c '
import subprocess, sys
is_arm64 = ("'"$is_arm64"'" == "1")
ovmf = "'"$ovmf_path"'"
if is_arm64:
    accel = "'"$accel_mode"'"
    cpu = "host" if accel == "hvf" else "cortex-a57"
    cmd = ["'"$qemu_bin"'", "-M", "virt,highmem=on", "-accel", accel, "-cpu", cpu, "-m", "512M", "-smp", "2"]
    if ovmf:
        cmd.extend(["-drive", "if=pflash,format=raw,readonly=on,file=" + ovmf])
    cmd.extend([
        "-drive", "file='"$img_path"',format=raw,if=virtio",
        "-snapshot",
        "-display", "none",
        "-netdev", "user,id=net0,net=192.168.1.0/24,dhcpstart=192.168.1.50,host=192.168.1.2,hostfwd=tcp::'"$HTTP_PORT"'-192.168.1.1:80,hostfwd=tcp::'"$SSH_PORT"'-192.168.1.1:22",
        "-device", "virtio-net-pci,netdev=net0",
        "-netdev", "user,id=net1,net=10.0.2.0/24,host=10.0.2.2",
        "-device", "virtio-net-pci,netdev=net1",
        "-chardev", "socket,id=char0,path='"$SERIAL_SOCK"',server=on,wait=off",
        "-serial", "chardev:char0"
    ])
else:
    cmd = ["'"$qemu_bin"'", "-m", "512M", "-smp", "2"]
    if ovmf:
        cmd.extend(["-drive", "if=pflash,format=raw,readonly=on,file=" + ovmf])
    cmd.extend([
        "-drive", "file='"$img_path"',format=raw,if=virtio",
        "-snapshot",
        "-display", "none",
        "-netdev", "user,id=net0,net=192.168.1.0/24,dhcpstart=192.168.1.50,host=192.168.1.2,hostfwd=tcp::'"$HTTP_PORT"'-192.168.1.1:80,hostfwd=tcp::'"$SSH_PORT"'-192.168.1.1:22",
        "-device", "'"$net_dev"',netdev=net0",
        "-chardev", "socket,id=char0,path='"$SERIAL_SOCK"',server=on,wait=off",
        "-serial", "chardev:char0"
    ])
p = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=open("'"$LOG_FILE"'", "w"), stderr=subprocess.STDOUT, start_new_session=True)
with open("'"$PID_FILE"'", "w") as f:
    f.write(str(p.pid))
print(p.pid)
')"
    echo "Processo QEMU desacoplado com sucesso (PID: $vm_pid)."

    wait_serial
    bootstrap_vm_auth "$target_type"

    echo ""
    echo "============================================================"
    echo " VM ARK ROUTER PRONTA PARA TESTES!"
    echo "============================================================"
    echo "  LuCI Web UI : http://localhost:$HTTP_PORT"
    echo "  SSH Dropbear: ssh -p $SSH_PORT root@localhost (senha: $VM_PASS)"
    echo "  Serial CLI  : ./scripts/mac_vm.sh shell"
    echo "  Parar VM    : ./scripts/mac_vm.sh stop"
    echo "============================================================"
}

cmd_stop() {
    if ! is_running; then
        echo "Nenhuma VM ARK Router em execucao."
        rm -f "$PID_FILE" "$SERIAL_SOCK" "$IMG_TYPE_FILE"
        exit 0
    fi

    local pid
    pid="$(cat "$PID_FILE" 2>/dev/null || pgrep -f "qemu-system-.*hostfwd=tcp::$HTTP_PORT" | head -n1)"
    echo "Encerrando VM ARK Router (PID: $pid)..."

    kill "$pid" 2>/dev/null || true
    local count=0
    while kill -0 "$pid" 2>/dev/null && [ $count -lt 5 ]; do
        sleep 1
        count=$((count + 1))
    done

    if kill -0 "$pid" 2>/dev/null; then
        echo "Forcando encerramento com SIGKILL..."
        kill -9 "$pid" 2>/dev/null || true
    fi

    rm -f "$PID_FILE" "$SERIAL_SOCK" "$IMG_TYPE_FILE"
    echo "VM finalizada com sucesso."
}

cmd_status() {
    if is_running; then
        local pid
        pid="$(cat "$PID_FILE" 2>/dev/null || pgrep -f "qemu-system-.*hostfwd=tcp::$HTTP_PORT" | head -n1)"
        local itype="desconhecido"
        [ -f "$IMG_TYPE_FILE" ] && itype="$(cat "$IMG_TYPE_FILE")"

        echo "Status: EM EXECUCAO"
        echo "  PID: $pid"
        echo "  Imagem: $itype"
        echo "  Porta LuCI HTTP: $HTTP_PORT"
        echo "  Porta SSH: $SSH_PORT"
        echo "  Socket Serial: $SERIAL_SOCK"

        # Testa portas
        if nc -z 127.0.0.1 "$HTTP_PORT" 2>/dev/null; then
            echo "  Conectividade HTTP: [OK]"
        else
            echo "  Conectividade HTTP: [AGUARDANDO...]"
        fi

        if nc -z 127.0.0.1 "$SSH_PORT" 2>/dev/null; then
            echo "  Conectividade SSH : [OK]"
        else
            echo "  Conectividade SSH : [AGUARDANDO...]"
        fi
    else
        echo "Status: PARADA (Nenhuma VM em execucao)"
    fi
}

cmd_shell() {
    if ! is_running; then
        echo "Erro: A VM nao esta em execucao. Inicie com: ./scripts/mac_vm.sh start"
        exit 1
    fi
    if [ ! -S "$SERIAL_SOCK" ]; then
        echo "Erro: Socket serial $SERIAL_SOCK nao encontrado."
        exit 1
    fi
    echo "Conectando ao console serial da VM (Pressione Ctrl+C para sair)..."
    nc -U "$SERIAL_SOCK"
}

cmd_deploy() {
    if ! is_running; then
        echo "A VM nao esta rodando. Iniciando VM primeiro..."
        cmd_start "${ARK_VM_DEFAULT_TYPE:-legacy}"
    fi
    echo "Executando deploy direto do ARK Router na VM..."
    ARK_ROUTER_IP="127.0.0.1" \
    ARK_ROUTER_PORT="$SSH_PORT" \
    ARK_ROUTER_USER="root" \
    ARK_ROUTER_TEST_PASSWORD="$VM_PASS" \
    "$PYTHON_BIN" "$SCRIPT_DIR/deploy_direct.py"
}

cmd_test() {
    if ! is_running; then
        echo "A VM nao esta rodando. Iniciando VM primeiro..."
        cmd_start "${ARK_VM_DEFAULT_TYPE:-legacy}"
    fi

    cmd_deploy

    echo ""
    echo "============================================================"
    echo " EXECUTANDO SUITE DE TESTES DENTRO DA VM OPENWRT"
    echo "============================================================"

    "$PYTHON_BIN" - <<EOF
import sys, paramiko
import paramiko.rsakey
from cryptography.hazmat.primitives import hashes
paramiko.rsakey.RSAKey.HASHES["ssh-rsa"] = hashes.SHA1
paramiko.Transport._key_info["ssh-rsa"] = paramiko.RSAKey
paramiko.Transport._preferred_keys = ("ssh-ed25519", "ecdsa-sha2-nistp256", "rsa-sha2-512", "rsa-sha2-256", "ssh-rsa")

client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
client.connect("127.0.0.1", port=int("$SSH_PORT"), username="root", password="$VM_PASS", timeout=10)

test_script = "$REPO_DIR/tests/lab/run_vm_all_tests.sh"
with open(test_script, "rb") as f:
    data = f.read()

stdin, stdout, stderr = client.exec_command("cat > /tmp/run_vm_all_tests.sh && chmod +x /tmp/run_vm_all_tests.sh")
stdin.write(data)
stdin.flush()
stdin.channel.shutdown_write()
stdout.channel.recv_exit_status()

print("Executando /tmp/run_vm_all_tests.sh...")
stdin, stdout, stderr = client.exec_command("sh /tmp/run_vm_all_tests.sh")
for line in iter(stdout.readline, ""):
    sys.stdout.write(line)
    sys.stdout.flush()

exit_status = stdout.channel.recv_exit_status()
err = stderr.read().decode(errors="replace")
if err:
    print("STDERR:\n", err, file=sys.stderr)

client.close()
sys.exit(exit_status)
EOF
}

case "$1" in
    start)
        shift
        cmd_start "$@"
        ;;
    stop)
        cmd_stop
        ;;
    status)
        cmd_status
        ;;
    shell)
        cmd_shell
        ;;
    deploy)
        cmd_deploy
        ;;
    test)
        cmd_test
        ;;
    *)
        echo "Uso: $0 {start [arm64|modern|legacy]|stop|status|shell|deploy|test}"
        exit 1
        ;;
esac
