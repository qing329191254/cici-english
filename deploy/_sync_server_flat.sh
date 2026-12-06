#!/usr/bin/env bash
set -euo pipefail
rm -rf /tmp/cici-unpack
mkdir -p /tmp/cici-unpack
tar -xzf /tmp/cici-english-server.tar.gz -C /tmp/cici-unpack

if [ -d /tmp/cici-unpack/cici-english/server ]; then
  SRC=/tmp/cici-unpack/cici-english/server
elif [ -d /tmp/cici-unpack/server ]; then
  SRC=/tmp/cici-unpack/server
else
  echo "server/ not found in archive" >&2
  exit 1
fi

for item in "$SRC"/*; do
  base=$(basename "$item")
  case "$base" in
    .venv|.env|data) continue ;;
  esac
  rm -rf "/opt/cici-english/server/$base"
  cp -a "$item" /opt/cici-english/server/
done

# keep hidden markers like .python-version
for item in "$SRC"/.[!.]*; do
  [ -e "$item" ] || continue
  base=$(basename "$item")
  case "$base" in
    .venv|.env) continue ;;
  esac
  rm -rf "/opt/cici-english/server/$base"
  cp -a "$item" /opt/cici-english/server/
done

if [ -d /tmp/cici-unpack/deploy ]; then
  mkdir -p /opt/cici-english/deploy
  cp -a /tmp/cici-unpack/deploy/. /opt/cici-english/deploy/
elif [ -d /tmp/cici-unpack/cici-english/deploy ]; then
  mkdir -p /opt/cici-english/deploy
  cp -a /tmp/cici-unpack/cici-english/deploy/. /opt/cici-english/deploy/
fi

bash /opt/cici-english/deploy/update.sh
