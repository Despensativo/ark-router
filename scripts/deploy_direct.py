import os
import sys
import time
import paramiko
import paramiko.rsakey
try:
    from cryptography.hazmat.primitives import hashes
    paramiko.rsakey.RSAKey.HASHES['ssh-rsa'] = hashes.SHA1
    paramiko.Transport._key_info['ssh-rsa'] = paramiko.RSAKey
    paramiko.Transport._preferred_keys = ('ssh-ed25519', 'ecdsa-sha2-nistp256', 'rsa-sha2-512', 'rsa-sha2-256', 'ssh-rsa')
except Exception:
    pass

ROUTER_IP = os.environ.get('ARK_ROUTER_IP', '192.168.1.1')
ROUTER_PORT = int(os.environ.get('ARK_ROUTER_PORT', '22'))
USERNAME = os.environ.get('ARK_ROUTER_USER', 'root')
PASSWORD = os.environ.get('ARK_ROUTER_TEST_PASSWORD') or os.environ.get('ARK_ROUTER_TEST_PASSWORD') or ''

if not PASSWORD:
    print("Set ARK_ROUTER_TEST_PASSWORD or ARK_ROUTER_TEST_PASSWORD before running direct deploy.", file=sys.stderr)
    sys.exit(2)

repo_dir = os.environ.get('ARK_ROUTER_REPO_DIR', os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))

# Run minification pipeline before deploy
try:
    from build_minified_assets import build_minified
    minified_map = build_minified()
except Exception as e:
    print(f"Aviso: Não foi possível minificar assets automaticamente ({e}). Usando originais.")
    minified_map = {}

raw_files_to_upload = [
    (os.path.join(repo_dir, 'root', 'usr', 'sbin', 'equipe-dashboard-control'), '/usr/sbin/equipe-dashboard-control'),
    (os.path.join(repo_dir, 'root', 'usr', 'sbin', 'ark-doctor'), '/usr/sbin/ark-doctor'),
    (os.path.join(repo_dir, 'root', 'usr', 'sbin', 'equipe-traffic-history'), '/usr/sbin/equipe-traffic-history'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'resources', 'view', 'equipe-dashboard', 'overview.js'), '/www/luci-static/resources/view/equipe-dashboard/overview.js'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'resources', 'view', 'equipe-dashboard', 'overview.css'), '/www/luci-static/resources/view/equipe-dashboard/overview.css'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'resources', 'view', 'equipe-dashboard', 'telemetry.js'), '/www/luci-static/resources/view/equipe-dashboard/telemetry.js'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'resources', 'view', 'equipe-dashboard', 'telemetry.css'), '/www/luci-static/resources/view/equipe-dashboard/telemetry.css'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'resources', 'view', 'equipe-dashboard', 'i18n.en.js'), '/www/luci-static/resources/view/equipe-dashboard/i18n.en.js'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'resources', 'view', 'equipe-dashboard', 'i18n.es.js'), '/www/luci-static/resources/view/equipe-dashboard/i18n.es.js'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'resources', 'view', 'equipe-dashboard', 'i18n.pt-br.js'), '/www/luci-static/resources/view/equipe-dashboard/i18n.pt-br.js'),
    (os.path.join(repo_dir, 'root', 'usr', 'share', 'rpcd', 'acl.d', 'luci-app-equipe-dashboard.json'), '/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json'),
    (os.path.join(repo_dir, 'root', 'usr', 'share', 'rpcd', 'acl.d', 'ark-theme.json'), '/usr/share/rpcd/acl.d/ark-theme.json'),
    (os.path.join(repo_dir, 'root', 'usr', 'share', 'luci', 'menu.d', 'luci-app-equipe-dashboard.json'), '/usr/share/luci/menu.d/luci-app-equipe-dashboard.json'),
    (os.path.join(repo_dir, 'root', 'usr', 'share', 'ark-router', 'VERSION'), '/usr/share/ark-router/VERSION'),
    (os.path.join(repo_dir, 'root', 'usr', 'libexec', 'ark-starlink-telemetry'), '/usr/libexec/ark-starlink-telemetry'),
    (os.path.join(repo_dir, 'root', 'usr', 'libexec', 'ark-theme-ro'), '/usr/libexec/ark-theme-ro'),
    (os.path.join(repo_dir, 'root', 'usr', 'libexec', 'ark-theme-led'), '/usr/libexec/ark-theme-led'),
    (os.path.join(repo_dir, 'root', 'www', 'cgi-bin', 'ark-starlink-telemetry'), '/www/cgi-bin/ark-starlink-telemetry'),
    (os.path.join(repo_dir, 'root', 'www', 'cgi-bin', 'ark-mesh-export'), '/www/cgi-bin/ark-mesh-export'),
    (os.path.join(repo_dir, 'root', 'www', 'starlink', 'index.html'), '/www/starlink/index.html'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'ark', 'ark-theme.js'), '/www/luci-static/ark/ark-theme.js'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'ark', 'ark-guides.js'), '/www/luci-static/ark/ark-guides.js'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'ark', 'cascade.css'), '/www/luci-static/ark/cascade.css'),
    (os.path.join(repo_dir, 'root', 'www', 'luci-static', 'ark', 'mobile.css'), '/www/luci-static/ark/mobile.css'),
    (os.path.join(repo_dir, 'root', 'usr', 'share', 'ucode', 'luci', 'template', 'themes', 'ark', 'header.ut'), '/usr/share/ucode/luci/template/themes/ark/header.ut'),
    (os.path.join(repo_dir, 'root', 'usr', 'share', 'ucode', 'luci', 'template', 'themes', 'ark', 'footer.ut'), '/usr/share/ucode/luci/template/themes/ark/footer.ut'),
    (os.path.join(repo_dir, 'root', 'usr', 'lib', 'lua', 'luci', 'view', 'themes', 'ark', 'header.htm'), '/usr/lib/lua/luci/view/themes/ark/header.htm'),
    (os.path.join(repo_dir, 'root', 'usr', 'lib', 'lua', 'luci', 'view', 'themes', 'ark', 'footer.htm'), '/usr/lib/lua/luci/view/themes/ark/footer.htm'),
    (os.path.join(repo_dir, 'root', 'etc', 'init.d', 'ark-zerotier-ram'), '/etc/init.d/ark-zerotier-ram'),
    (os.path.join(repo_dir, 'root', 'usr', 'sbin', 'starlink-telemetry-daemon'), '/usr/sbin/starlink-telemetry-daemon'),
    (os.path.join(repo_dir, 'root', 'etc', 'init.d', 'starlink-telemetry'), '/etc/init.d/starlink-telemetry'),
    (os.path.join(repo_dir, 'root', 'etc', 'init.d', 'ark-hardware-tune'), '/etc/init.d/ark-hardware-tune'),
    (os.path.join(repo_dir, 'root', 'etc', 'init.d', 'ark-firewall-guard'), '/etc/init.d/ark-firewall-guard'),
    (os.path.join(repo_dir, 'root', 'etc', 'init.d', 'ark-safe-shutdown'), '/etc/init.d/ark-safe-shutdown'),
    (os.path.join(repo_dir, 'root', 'usr', 'sbin', 'ark-port-ledd'), '/usr/sbin/ark-port-ledd'),
    (os.path.join(repo_dir, 'root', 'etc', 'init.d', 'ark-port-ledd'), '/etc/init.d/ark-port-ledd'),
    (os.path.join(repo_dir, 'root', 'usr', 'sbin', 'ark-rainbowd'), '/usr/sbin/ark-rainbowd'),
    (os.path.join(repo_dir, 'root', 'etc', 'init.d', 'ark-rainbowd'), '/etc/init.d/ark-rainbowd'),
    (os.path.join(repo_dir, 'root', 'etc', 'uci-defaults', '99-ark-router-leds'), '/etc/uci-defaults/99-ark-router-leds'),
    (os.path.join(repo_dir, 'root', 'etc', 'uci-defaults', '99-ark-router-dhcp-sanitize'), '/etc/uci-defaults/99-ark-router-dhcp-sanitize'),
    (os.path.join(repo_dir, 'root', 'etc', 'nftables.d', '15-ark-dscp-priority.nft'), '/etc/nftables.d/15-ark-dscp-priority.nft'),
    (os.path.join(repo_dir, 'root', 'etc', 'hotplug.d', 'net', '90-ark-rps-tune'), '/etc/hotplug.d/net/90-ark-rps-tune'),
    (os.path.join(repo_dir, 'root', 'etc', 'hotplug.d', 'net', '95-ark-cache-invalidate'), '/etc/hotplug.d/net/95-ark-cache-invalidate'),
    (os.path.join(repo_dir, 'root', 'etc', 'hotplug.d', 'iface', '95-ark-cache-invalidate'), '/etc/hotplug.d/iface/95-ark-cache-invalidate'),
]

for auto_dir in ['etc/hotplug.d', 'etc/uci-defaults', 'etc/init.d', 'etc/ppp', 'lib/netifd/proto', 'usr/sbin', 'usr/lib/ark', 'usr/lib/lua', 'usr/lib/sqm', 'www/luci-static/resources/protocol']:
    full_d = os.path.join(repo_dir, 'root', auto_dir)
    if os.path.isdir(full_d):
        for root_path, _, fnames in os.walk(full_d):
            for fname in fnames:
                if fname.startswith('.') or fname.startswith('._'):
                    continue
                local_f = os.path.join(root_path, fname)
                rel = os.path.relpath(local_f, os.path.join(repo_dir, 'root'))
                remote_f = '/' + rel.replace('\\', '/')
                if (local_f, remote_f) not in raw_files_to_upload:
                    raw_files_to_upload.append((local_f, remote_f))

files_to_upload = [
    (minified_map.get(local_path, local_path), remote_path)
    for local_path, remote_path in raw_files_to_upload
]

print(f"Conectando ao roteador {ROUTER_IP} via SSH...")
try:
    import paramiko.rsakey
    from cryptography.hazmat.primitives import hashes
    paramiko.rsakey.RSAKey.HASHES["ssh-rsa"] = hashes.SHA1
    paramiko.Transport._key_info["ssh-rsa"] = paramiko.RSAKey
    paramiko.Transport._preferred_keys = ("ssh-ed25519", "ecdsa-sha2-nistp256", "rsa-sha2-512", "rsa-sha2-256", "ssh-rsa")
except Exception:
    pass

ssh = paramiko.SSHClient()
ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
ssh.connect(ROUTER_IP, port=ROUTER_PORT, username=USERNAME, password=PASSWORD, timeout=10)

for local_path, remote_path in files_to_upload:
    print(f"Transferindo {os.path.basename(local_path)} ({os.path.getsize(local_path)} bytes) para {remote_path}...")
    with open(local_path, 'rb') as f:
        data = f.read()
    
    remote_dir = os.path.dirname(remote_path).replace('\\', '/')
    stdin, stdout, stderr = ssh.exec_command(f"mkdir -p '{remote_dir}' && cat > '{remote_path}'")
    stdin.write(data)
    stdin.flush()
    stdin.channel.shutdown_write()
    status = stdout.channel.recv_exit_status()
    if status != 0:
        err = stderr.read().decode()
        print(f"Erro ao salvar {remote_path}: {err}")
    else:
        print(f"  -> {os.path.basename(local_path)} gravado com sucesso.")

cmds = [
    'chmod +x /usr/sbin/equipe-dashboard-control /usr/sbin/ark-* /usr/sbin/equipe-* /usr/libexec/ark-starlink-telemetry /usr/libexec/ark-theme-ro /usr/libexec/ark-theme-led /www/cgi-bin/ark-starlink-telemetry /www/cgi-bin/ark-mesh-export /etc/init.d/ark-* /etc/init.d/starlink-telemetry /etc/uci-defaults/99-ark-router-* /usr/sbin/starlink-telemetry-* /usr/lib/ark/*.sh /usr/lib/ark/*.uc /usr/lib/ark/modules/*.sh /usr/lib/sqm/*.qos /etc/ppp/ip-up.d/* /lib/netifd/proto/*.sh /etc/hotplug.d/*/* 2>/dev/null || true',
    'chmod 0600 /etc/config/starlink_telemetry 2>/dev/null || true',
    'chmod -R a+r /www /usr/share/rpcd/acl.d /usr/share/luci/menu.d 2>/dev/null || true',
    'find /www /usr/share /etc -name "._*" -delete 2>/dev/null || true',
    'touch /etc/config/starlink_telemetry /etc/config/equipe_dashboard 2>/dev/null || true',
    'rm -f /etc/rc.d/S99ark-qdisc-tune /etc/init.d/ark-qdisc-tune /tmp/ark-status-cache.* /tmp/ark-hw-cache.* /tmp/ark-perf-cache.* /tmp/ark-features.cache /tmp/ark-mwan-cache.json 2>/dev/null || true',
    'killall equipe-traffic-history 2>/dev/null || true',
    'rm -f /tmp/equipe-traffic-history.state',
    '/usr/sbin/equipe-traffic-history &',
    'uci -q get equipe_dashboard.main >/dev/null || uci set equipe_dashboard.main="dashboard"',
    'uci -q get equipe_dashboard.main.operation_profile >/dev/null || uci set equipe_dashboard.main.operation_profile="standard"',
    'uci -q delete network.globals.packet_steering 2>/dev/null && uci commit network 2>/dev/null || true',
    'uci commit equipe_dashboard',
    '/etc/init.d/ark-hardware-tune enable 2>/dev/null || true',
    '/etc/init.d/ark-hardware-tune start 2>/dev/null || true',
    '/etc/init.d/ark-port-ledd enable 2>/dev/null || true',
    '/etc/init.d/ark-port-ledd restart 2>/dev/null || true',
    '/usr/sbin/equipe-dashboard-control led-calibrate-curves 2>/dev/null || true',
    '/etc/init.d/ark-safe-shutdown enable 2>/dev/null || true',
    '/etc/init.d/ark-netwatch enable 2>/dev/null || true',
    '/usr/sbin/equipe-dashboard-control netwatch-status >/dev/null 2>&1 || true',
    '/etc/init.d/firewall reload 2>/dev/null || /sbin/fw4 reload 2>/dev/null || true',
    '[ -x /etc/uci-defaults/99-ark-router-theme ] && /etc/uci-defaults/99-ark-router-theme 2>/dev/null || true',
    'rm -rf /tmp/luci-*',
    '/etc/init.d/rpcd restart',
    '/etc/init.d/uhttpd restart',
    '/usr/sbin/equipe-dashboard-control features',
    '/usr/sbin/equipe-dashboard-control profile status'
]

print("\nAplicando permissões, limpando cache e reiniciando LuCI...")
for cmd in cmds:
    stdin, stdout, stderr = ssh.exec_command(cmd)
    stdout.channel.recv_exit_status()
    out = stdout.read().decode().strip()
    err = stderr.read().decode().strip()
    if out:
        print(out)
    if err and 'syntax error' in err:
        print(f"Erro no comando '{cmd}': {err}")

ssh.close()
print("\n[OK] DEPLOY REALIZADO COM SUCESSO NO ROTEADOR!")
