#!/usr/bin/env bash
set -euo pipefail
rm -rf /tmp/cici-unpack
mkdir -p /tmp/cici-unpack
tar -xzf /tmp/cici-english-server.tar.gz -C /tmp/cici-unpack
for item in /tmp/cici-unpack/cici-english/server/*; do
  base=$(basename "$item")
  case "$base" in
    .venv|.env|data) continue ;;
  esac
  rm -rf "/opt/cici-english/server/$base"
  cp -a "$item" /opt/cici-english/server/
done
bash /opt/cici-english/deploy/update.sh
