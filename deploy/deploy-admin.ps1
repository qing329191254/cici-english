# 打包运营后台并上传到 ECS：/opt/cici-english/admin/
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$AdminDir = Join-Path $Root 'admin'
$Key = Join-Path $env:USERPROFILE '.ssh\id_ed25519'
$HostName = '120.27.15.145'

Push-Location $AdminDir
npm run build
Pop-Location

$Dist = Join-Path $AdminDir 'dist'
if (-not (Test-Path (Join-Path $Dist 'index.html'))) {
  throw "build failed: missing dist/index.html"
}

ssh -i $Key -o StrictHostKeyChecking=accept-new "root@$HostName" "mkdir -p /opt/cici-english/admin && rm -rf /opt/cici-english/admin/*"
scp -i $Key -o StrictHostKeyChecking=accept-new -r "$Dist\*" "root@$($HostName):/opt/cici-english/admin/"
ssh -i $Key -o StrictHostKeyChecking=accept-new "root@$HostName" "nginx -t && systemctl reload nginx && ls -la /opt/cici-english/admin | head"

Write-Host "Done: http://$HostName/admin/"
