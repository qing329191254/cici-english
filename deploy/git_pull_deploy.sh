#!/usr/bin/env bash
# 在 ECS 上执行：从 GitHub 拉取指定提交，同步 server/website/deploy，重启 API。
# 保留 server/.venv、server/.env、server/data/；不覆盖 admin/（由 CI 单独上传构建产物）。
set -euo pipefail

APP_ROOT="${APP_ROOT:-/opt/cici-english}"
SRC="${SRC_DIR:-/opt/cici-english-git}"
REPO_URL="${REPO_URL:-https://github.com/qing329191254/cici-english.git}"
COMMIT_SHA="${COMMIT_SHA:-}"

if ! command -v rsync >/dev/null 2>&1; then
  if command -v dnf >/dev/null 2>&1; then
    dnf install -y rsync
  elif command -v yum >/dev/null 2>&1; then
    yum install -y rsync
  else
    echo "rsync is required" >&2
    exit 1
  fi
fi

if ! command -v git >/dev/null 2>&1; then
  echo "git is required" >&2
  exit 1
fi

mkdir -p "$APP_ROOT"

if [ ! -d "$SRC/.git" ]; then
  rm -rf "$SRC"
  git clone --depth 1 "$REPO_URL" "$SRC"
fi

cd "$SRC"
git remote set-url origin "$REPO_URL"
git fetch --prune origin

if [ -n "$COMMIT_SHA" ]; then
  git fetch --depth 1 origin "$COMMIT_SHA"
  git checkout --force --detach "$COMMIT_SHA"
else
  git fetch --depth 1 origin master
  git checkout --force --detach origin/master
fi

echo "Deploying commit: $(git rev-parse --short HEAD)"

mkdir -p "$APP_ROOT/server" "$APP_ROOT/website" "$APP_ROOT/deploy"

rsync -a --delete \
  --exclude '.venv/' \
  --exclude '.env' \
  --exclude 'data/' \
  --exclude '__pycache__/' \
  --exclude '*.pyc' \
  "$SRC/server/" "$APP_ROOT/server/"

rsync -a --delete \
  "$SRC/website/" "$APP_ROOT/website/"

rsync -a --delete \
  "$SRC/deploy/" "$APP_ROOT/deploy/"

chmod +x "$APP_ROOT/deploy/"*.sh || true
bash "$APP_ROOT/deploy/update.sh"

echo "git_pull_deploy done"
