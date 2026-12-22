#!/usr/bin/env bash
# 在 ECS 上执行：解压 CI 上传的发布包，同步 server/website/deploy，重启 API。
# 保留 server/.venv、server/.env、server/data/。admin 由 CI 另行覆盖。
set -euo pipefail

APP_ROOT="${APP_ROOT:-/opt/cici-english}"
TARBALL="${1:-/tmp/cici-release.tar.gz}"

if [ ! -f "$TARBALL" ]; then
  echo "missing tarball: $TARBALL" >&2
  exit 1
fi

rm -rf /tmp/cici-unpack
mkdir -p /tmp/cici-unpack
tar -xzf "$TARBALL" -C /tmp/cici-unpack

if [ -d /tmp/cici-unpack/server ]; then
  ROOT=/tmp/cici-unpack
elif [ -d /tmp/cici-unpack/cici-english/server ]; then
  ROOT=/tmp/cici-unpack/cici-english
else
  echo "server/ not found in tarball" >&2
  find /tmp/cici-unpack -maxdepth 2 -type d >&2 || true
  exit 1
fi

mkdir -p "$APP_ROOT/server" "$APP_ROOT/website" "$APP_ROOT/deploy"

if command -v rsync >/dev/null 2>&1; then
  rsync -a --delete \
    --exclude '.venv/' \
    --exclude '.env' \
    --exclude 'data/' \
    --exclude 'secrets/' \
    --exclude '__pycache__/' \
    --exclude '*.pyc' \
    "$ROOT/server/" "$APP_ROOT/server/"
  rsync -a --delete "$ROOT/website/" "$APP_ROOT/website/"
  rsync -a --delete "$ROOT/deploy/" "$APP_ROOT/deploy/"
else
  # 无 rsync 时：覆盖已有文件，不删服务器多余文件；仍跳过本地机密目录
  for item in "$ROOT/server"/*; do
    base=$(basename "$item")
    case "$base" in
      .venv|.env|data|secrets) continue ;;
    esac
    rm -rf "$APP_ROOT/server/$base"
    cp -a "$item" "$APP_ROOT/server/"
  done
  for item in "$ROOT/server"/.[!.]*; do
    [ -e "$item" ] || continue
    base=$(basename "$item")
    case "$base" in
      .venv|.env) continue ;;
    esac
    rm -rf "$APP_ROOT/server/$base"
    cp -a "$item" "$APP_ROOT/server/"
  done
  rm -rf "$APP_ROOT/website"
  cp -a "$ROOT/website" "$APP_ROOT/website"
  rm -rf "$APP_ROOT/deploy"
  cp -a "$ROOT/deploy" "$APP_ROOT/deploy"
fi

chmod +x "$APP_ROOT/deploy/"*.sh || true
bash "$APP_ROOT/deploy/update.sh"
echo "apply_release_tarball done"
