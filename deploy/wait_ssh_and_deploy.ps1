# 轮询 SSH，一旦密钥生效就自动上传并安装
$ErrorActionPreference = 'Continue'
$HostName = '120.27.15.145'
$Key = Join-Path $env:USERPROFILE '.ssh\id_ed25519'
$Root = Split-Path -Parent $PSScriptRoot
$Tar = Join-Path $PSScriptRoot 'cici-english-server.tar.gz'
$Deadline = (Get-Date).AddMinutes(20)

function Test-Ssh {
  ssh -i $Key -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new `
    "root@$HostName" "echo SSH_OK" 2>$null
  return ($LASTEXITCODE -eq 0)
}

Write-Host "Waiting for SSH to $HostName (inject key via Workbench first)..."
while ((Get-Date) -lt $Deadline) {
  if (Test-Ssh) {
    Write-Host "SSH ready. Deploying..."
    if (-not (Test-Path $Tar)) {
      powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'pack.ps1')
    }
    scp -i $Key -o StrictHostKeyChecking=accept-new $Tar "root@$($HostName):/root/cici-english-server.tar.gz"
    if ($LASTEXITCODE -ne 0) { Write-Host "scp failed"; exit 1 }
    ssh -i $Key -o StrictHostKeyChecking=accept-new "root@$HostName" @"
set -e
mkdir -p /opt
rm -rf /opt/cici-english
tar -xzf /root/cici-english-server.tar.gz -C /opt
chmod +x /opt/cici-english/deploy/setup.sh
PUBLIC_IP=$HostName bash /opt/cici-english/deploy/setup.sh
curl -fsS http://127.0.0.1/api/v1/health
echo
"@
    if ($LASTEXITCODE -ne 0) { Write-Host "remote setup failed"; exit 1 }
    try {
      $health = Invoke-RestMethod "http://$HostName/api/v1/health"
      Write-Host "PUBLIC_HEALTH $($health | ConvertTo-Json -Compress)"
    } catch {
      Write-Host "Public health check failed: $($_.Exception.Message)"
      exit 1
    }
    Write-Host "DEPLOY_OK"
    exit 0
  }
  Start-Sleep -Seconds 10
}
Write-Host "TIMEOUT waiting for SSH"
exit 1
