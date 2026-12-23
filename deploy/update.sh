#!/usr/bin/env bash
# 服务器上更新代码后执行：bash /opt/cici-english/deploy/update.sh
set -euo pipefail
APP_ROOT="${APP_ROOT:-/opt/cici-english}"
cd "$APP_ROOT/server"
# shellcheck disable=SC1091
source .venv/bin/activate
pip install -r requirements.txt
systemctl restart cici-api
systemctl --no-pager --full status cici-api | head -20
ok=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS http://127.0.0.1:8000/api/v1/health >/dev/null 2>&1 \
    || curl -fsS http://127.0.0.1/api/v1/health >/dev/null 2>&1; then
    ok=1
    break
  fi
  sleep 1
done
if [ "$ok" -ne 1 ]; then
  echo "health check failed" >&2
  exit 1
fi
curl -fsS http://127.0.0.1/api/v1/health || curl -fsS http://127.0.0.1:8000/api/v1/health
echo
# 第三方自检不在这里跑：要等后台页面和 nginx 也都更新完，由 Deploy ECS 最后一步执行
# server/scripts/selfcheck_third_party.py，免得自检失败时线上停在「后端新、后台旧」。
