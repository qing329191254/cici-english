#!/usr/bin/env bash
# 在阿里云控制台「远程连接 / Workbench」中粘贴执行。
# 前置：已把 cici-english-server.tar.gz 上传到 /root/ 或 /tmp/
set -euo pipefail

ARCHIVE="${1:-/root/cici-english-server.tar.gz}"
if [[ ! -f "$ARCHIVE" ]]; then
  ARCHIVE="/tmp/cici-english-server.tar.gz"
fi
if [[ ! -f "$ARCHIVE" ]]; then
  echo "找不到压缩包。请先上传 cici-english-server.tar.gz 到 /root 或 /tmp"
  exit 1
fi

mkdir -p /opt
rm -rf /opt/cici-english
tar -xzf "$ARCHIVE" -C /opt
chmod +x /opt/cici-english/deploy/setup.sh
PUBLIC_IP=120.27.15.145 bash /opt/cici-english/deploy/setup.sh
curl -fsS http://127.0.0.1/api/v1/health
echo
echo "公网验证: http://120.27.15.145/api/v1/health"
