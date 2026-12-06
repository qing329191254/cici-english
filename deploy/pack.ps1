# 打包 server + deploy，便于上传到 ECS（Workbench / scp）
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$tmp = Join-Path $env:TEMP 'cici-pack-clean'
$finalTar = Join-Path $PSScriptRoot 'cici-english-server.tar.gz'

if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
New-Item -ItemType Directory -Force -Path "$tmp\cici-english\server" | Out-Null
New-Item -ItemType Directory -Force -Path "$tmp\cici-english\deploy" | Out-Null

Copy-Item -Recurse "$root\server\*" "$tmp\cici-english\server\"
Remove-Item -Recurse -Force "$tmp\cici-english\server\.venv" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "$tmp\cici-english\server\data" -ErrorAction SilentlyContinue
Remove-Item -Force "$tmp\cici-english\server\.env" -ErrorAction SilentlyContinue
Get-ChildItem "$tmp\cici-english\server" -Recurse -Directory -Filter '__pycache__' |
  Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

Copy-Item "$root\deploy\cici-api.service","$root\deploy\nginx.conf","$root\deploy\setup.sh", `
  "$root\deploy\update.sh","$root\deploy\env.production.example","$root\deploy\README.md", `
  "$root\deploy\workbench_bootstrap.sh" `
  "$tmp\cici-english\deploy\"

Push-Location $tmp
if (Test-Path $finalTar) { Remove-Item -Force $finalTar }
tar -czf $finalTar cici-english
Pop-Location
Remove-Item -Recurse -Force $tmp

Write-Host "Packed: $finalTar"
Write-Host "Size: $((Get-Item $finalTar).Length) bytes"
Write-Host "Workbench: 上传到 /root 后执行 bash /root/... 或见 workbench_bootstrap.sh"
