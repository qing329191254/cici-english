#!/usr/bin/env bash
# 在 ECS 上签发 LiteSSL 证书并安装到 Nginx（DNS-01 / 阿里云）。
# 域名暂停解析时通常仍可签发（靠 API 写 TXT）；公网用域名访问要等解析恢复。
#
# 用法：
#   1) 复制本目录 secrets.litessl.env.example 为 /root/.secrets.litessl.env 并填入真实值
#   2) bash /opt/cici-english/deploy/issue_litessl.sh
set -euo pipefail

SECRETS_FILE="${SECRETS_FILE:-/root/.secrets.litessl.env}"
DOMAIN="${DOMAIN:-cicilongkou.cn}"
# 额外域名（空格分隔），默认带上 www
EXTRA_DOMAINS="${EXTRA_DOMAINS:-www.cicilongkou.cn}"
ACME_HOME="${ACME_HOME:-/root/.acme.sh}"
ACME_SH="${ACME_HOME}/acme.sh"
SERVER_URL="${SERVER_URL:-https://acme.litessl.com/acme/v2/directory}"
SSL_DIR="${SSL_DIR:-/etc/nginx/ssl}"
NGINX_CONF="${NGINX_CONF:-/etc/nginx/conf.d/cici-api.conf}"
REPO_NGINX_SSL="${REPO_NGINX_SSL:-/opt/cici-english/deploy/nginx-ssl.conf}"

if [[ ! -x "$ACME_SH" ]]; then
  echo "acme.sh 未安装：$ACME_SH"
  exit 1
fi

if [[ ! -f "$SECRETS_FILE" ]]; then
  echo "缺少密钥文件：$SECRETS_FILE"
  echo "请先按 secrets.litessl.env.example 创建并 chmod 600"
  exit 1
fi

# shellcheck disable=SC1090
source "$SECRETS_FILE"

: "${Ali_Key:?请在密钥文件中设置 Ali_Key}"
: "${Ali_Secret:?请在密钥文件中设置 Ali_Secret}"
: "${EAB_KID:?请在密钥文件中设置 EAB_KID}"
: "${EAB_HMAC_KEY:?请在密钥文件中设置 EAB_HMAC_KEY}"

export Ali_Key Ali_Secret

echo "==> 注册 / 确认 ACME 账户"
"$ACME_SH" --register-account \
  --server "$SERVER_URL" \
  --eab-kid "$EAB_KID" \
  --eab-hmac-key "$EAB_HMAC_KEY" || true

DOMAIN_ARGS=(-d "$DOMAIN")
for extra in $EXTRA_DOMAINS; do
  [[ -n "$extra" ]] && DOMAIN_ARGS+=(-d "$extra")
done

echo "==> 申请证书：${DOMAIN_ARGS[*]}"
"$ACME_SH" --issue \
  --server "$SERVER_URL" \
  --dns dns_ali \
  "${DOMAIN_ARGS[@]}" \
  --keylength ec-256 \
  --force

mkdir -p "$SSL_DIR"

echo "==> 安装证书到 $SSL_DIR 并配置续签重载"
"$ACME_SH" --install-cert -d "$DOMAIN" \
  --ecc \
  --key-file       "$SSL_DIR/${DOMAIN}.key" \
  --fullchain-file "$SSL_DIR/${DOMAIN}.fullchain.cer" \
  --reloadcmd      "nginx -t && systemctl reload nginx"

if [[ -f "$REPO_NGINX_SSL" ]]; then
  echo "==> 写入 Nginx HTTPS 配置"
  cp -a "$REPO_NGINX_SSL" "$NGINX_CONF"
  nginx -t
  systemctl reload nginx
  echo "已启用 HTTPS（443）。HTTP(80) 仍保留，便于 IP 访问。"
else
  echo "未找到 $REPO_NGINX_SSL，证书已装好，请手动改 Nginx。"
fi

echo "完成。域名解析恢复后用 https://$DOMAIN/ 验证。"
echo "提醒：若 AccessKey 曾泄露，请在阿里云轮换。"
