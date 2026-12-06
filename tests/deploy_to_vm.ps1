# ==============================================================================
# ARK Router — Deploy Automatizado no Ambiente Virtual (VirtualBox localhost:2222)
# ==============================================================================
param (
    [string]$VmHost = "127.0.0.1",
    [int]$VmPort = 2222,
    [string]$VmUser = "root",
    [string]$DistDir = ""
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoDir = Split-Path -Parent $scriptDir
$distDir = if ([string]::IsNullOrWhiteSpace($DistDir)) { Join-Path $repoDir "dist" } else { $DistDir }
$version = (Get-Content (Join-Path $repoDir "VERSION") -Raw).Trim()
$payloadArchive = Join-Path $distDir "ark_payload_$version.tar.gz"
$rootDir = Join-Path $repoDir "root"

Write-Host "=== 1. Validando código e gerando bundle determinístico... ==="
& python (Join-Path $repoDir "scripts\build_frontend_bundle.py")
if ($LASTEXITCODE -ne 0) { throw "build_frontend_bundle.py falhou (exit $LASTEXITCODE)" }
& python (Join-Path $repoDir "scripts\build_minified_assets.py")
if ($LASTEXITCODE -ne 0) { throw "build_minified_assets.py falhou (exit $LASTEXITCODE)" }

Write-Host "=== 2. Empacotando arquivos de /root e /dist... ==="
if (-not (Test-Path $distDir)) {
    New-Item -ItemType Directory -Path $distDir -Force | Out-Null
}

& tar -czf $payloadArchive -C $rootDir "."
if ($LASTEXITCODE -ne 0) { throw "tar falhou ao empacotar payload (exit $LASTEXITCODE)" }

if (-not (Test-Path $payloadArchive)) {
    Write-Error "Falha ao gerar arquivo de payload: $payloadArchive"
}
$archiveSize = (Get-Item $payloadArchive).Length
Write-Host "Payload gerado com sucesso ($archiveSize bytes): $payloadArchive"

Write-Host "=== 3. Enviando para a VM VirtualBox ($VmHost`:$VmPort)... ==="
$sshOpts = @(
    "-o", "StrictHostKeyChecking=no",
    "-o", "UserKnownHostsFile=/dev/null",
    "-o", "HostKeyAlgorithms=+ssh-rsa",
    "-o", "PubkeyAcceptedAlgorithms=+ssh-rsa"
)
$remoteTarget = "${VmUser}@${VmHost}"
$scpArgs = @("-O", "-P", "$VmPort") + $sshOpts + @($payloadArchive, "${remoteTarget}:/tmp/ark_payload.tar.gz")
Write-Host "Executando: scp $($scpArgs -join ' ')"
& scp @scpArgs
if ($LASTEXITCODE -ne 0) { throw "scp falhou ao enviar payload para a VM (exit $LASTEXITCODE)" }

Write-Host "=== 4. Extraindo e reiniciando serviços no OpenWrt da VM... ==="
$remoteCommands = @"
tar -xzf /tmp/ark_payload.tar.gz -C /
rm -f /tmp/ark_payload.tar.gz
chmod +x /etc/init.d/* /etc/uci-defaults/* /etc/ppp/ip-up.d/* /etc/hotplug.d/*/* /lib/netifd/proto/*.sh /usr/sbin/* /usr/libexec/* /www/cgi-bin/* /usr/lib/ark/*.sh /usr/lib/ark/*.uc /usr/lib/ark/modules/*.sh /usr/lib/sqm/*.qos 2>/dev/null || true
chmod 0600 /etc/config/starlink_telemetry 2>/dev/null || true
/etc/init.d/rpcd restart 2>/dev/null || true
/etc/init.d/uhttpd restart 2>/dev/null || true
rm -rf /tmp/luci-indexcache /tmp/luci-modulecache
echo 'ARK Router implantado com sucesso na VM!'
"@

$sshArgs = @("-p", "$VmPort") + $sshOpts + @($remoteTarget, $remoteCommands)
& ssh @sshArgs
if ($LASTEXITCODE -ne 0) { throw "ssh falhou ao extrair payload na VM (exit $LASTEXITCODE)" }

Write-Host "================================================================"
Write-Host "  DEPLOY CONCLUIDO NO AMBIENTE VIRTUAL!"
Write-Host "  🌐 LuCI Interface: http://localhost:8080"
Write-Host "================================================================"
