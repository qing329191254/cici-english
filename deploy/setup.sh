#!/usr/bin/env bash
# Cici English API — Alibaba Cloud Linux / CentOS 兼容安装脚本（无 Docker）
set -euo pipefail

APP_ROOT="${APP_ROOT:-/opt/cici-english}"
SERVER_DIR="$APP_ROOT/server"
REPO_URL="${REPO_URL:-}"
PUBLIC_IP="${PUBLIC_IP:-120.27.15.145}"

echo "==> 安装系统依赖（需要 Python ≥ 3.10，优先 3.11）"
if command -v dnf >/dev/null 2>&1; then
  dnf install -y python3.11 python3.11-pip python3.11-devel gcc nginx git curl || \
    dnf install -y python3 python3-pip python3-devel gcc nginx git curl
elif command -v yum >/dev/null 2>&1; then
  yum install -y python3.11 python3.11-pip python3.11-devel gcc nginx git curl || \
    yum install -y python3 python3-pip python3-devel gcc nginx git curl
else
  echo "未找到 dnf/yum，请手动安装 python3.11 / nginx / git"
  exit 1
fi

PYTHON_BIN=""
for candidate in python3.11 python3.12 python3.10 python3; do
  if command -v "$candidate" >/dev/null 2>&1; then
    ver="$("$candidate" -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')"
    major="${ver%%.*}"
    minor="${ver#*.}"
    if [[ "$major" -gt 3 || ( "$major" -eq 3 && "$minor" -ge 10 ) ]]; then
      PYTHON_BIN="$candidate"
      break
    fi
  fi
done
if [[ -z "$PYTHON_BIN" ]]; then
  echo "未找到 Python 3.10+，请先安装 python3.11"
  exit 1
fi
echo "==> 使用解释器: $PYTHON_BIN ($($PYTHON_BIN --version))"

echo "==> 准备目录 $APP_ROOT"
mkdir -p "$APP_ROOT"

if [[ -n "$REPO_URL" ]]; then
  if [[ -d "$APP_ROOT/.git" ]]; then
    git -C "$APP_ROOT" pull --ff-only
  else
    git clone "$REPO_URL" "$APP_ROOT"
  fi
elif [[ ! -d "$SERVER_DIR" ]]; then
  echo "未设置 REPO_URL，且 $SERVER_DIR 不存在。"
  echo "请先把代码放到 $APP_ROOT，或执行: REPO_URL=https://... bash deploy/setup.sh"
  exit 1
fi

cd "$SERVER_DIR"
mkdir -p data

# 系统 Python 升级后重建 venv，避免继续用 3.6 虚拟环境
if [[ -d .venv ]]; then
  current="$("$SERVER_DIR/.venv/bin/python" -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")' 2>/dev/null || true)"
  if [[ "$current" != "$($PYTHON_BIN -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')" ]]; then
    echo "==> 重建 venv（原 Python $current → $($PYTHON_BIN --version)）"
    rm -rf .venv
  fi
fi
if [[ ! -d .venv ]]; then
  "$PYTHON_BIN" -m venv .venv
fi
# shellcheck disable=SC1091
source .venv/bin/activate
pip install --upgrade pip
pip install -r requirements.txt

if [[ ! -f .env ]]; then
  SECRET="$(python3 -c 'import secrets; print(secrets.token_urlsafe(48))')"
  ADMIN_PASS="$("$PYTHON_BIN" -c 'import secrets; print(secrets.token_urlsafe(12))')"
  cat > .env <<EOF
APP_NAME=Cici English API
DEBUG=false
SECRET_KEY=$SECRET
DATABASE_URL=sqlite+aiosqlite:///./data/cici_english.db
CORS_ORIGINS=http://localhost:5173,http://127.0.0.1:5173,http://$PUBLIC_IP,http://$PUBLIC_IP:5173
ADMIN_USERNAME=admin
ADMIN_PASSWORD=$ADMIN_PASS
EOF
  chmod 600 .env
  echo "==> 已生成 $SERVER_DIR/.env （管理员 admin，随机密码见其中的 ADMIN_PASSWORD）"
fi

echo "==> 配置 systemd"
cp "$APP_ROOT/deploy/cici-api.service" /etc/systemd/system/cici-api.service
systemctl daemon-reload
systemctl enable --now cici-api

echo "==> 配置 Nginx"
mkdir -p /etc/nginx/conf.d
cp "$APP_ROOT/deploy/nginx.conf" /etc/nginx/conf.d/cici-api.conf
# 避免与默认站点抢 80
if [[ -f /etc/nginx/nginx.conf ]]; then
  sed -i 's/default_server//g' /etc/nginx/nginx.conf || true
fi
# 部分镜像把默认站点放在 conf.d
rm -f /etc/nginx/conf.d/default.conf || true
nginx -t
systemctl enable --now nginx
systemctl reload nginx

echo "==> 本机防火墙放行 80（安全组仍需在控制台放行）"
if command -v firewall-cmd >/dev/null 2>&1; then
  firewall-cmd --permanent --add-service=http || true
  firewall-cmd --reload || true
elif command -v iptables >/dev/null 2>&1; then
  iptables -C INPUT -p tcp --dport 80 -j ACCEPT 2>/dev/null || iptables -I INPUT -p tcp --dport 80 -j ACCEPT || true
fi

echo "==> 健康检查"
sleep 2
curl -fsS "http://127.0.0.1/api/v1/health" || curl -fsS "http://127.0.0.1:8000/api/v1/health"
echo
echo "部署完成："
echo "  Health: http://$PUBLIC_IP/api/v1/health"
echo "  Docs:   http://$PUBLIC_IP/docs"
echo "  Admin:  admin （密码见 $SERVER_DIR/.env 的 ADMIN_PASSWORD，仅首次建账号时生效）"
