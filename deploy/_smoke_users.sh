#!/usr/bin/env bash
set -euo pipefail
TOKEN=$(curl -fsS -X POST http://127.0.0.1:8000/api/v1/auth/login \
  -H 'Content-Type: application/json' \
  -d "{\"username\":\"admin\",\"password\":\"${ADMIN_PASSWORD:?请先设置 ADMIN_PASSWORD}\"}" \
  | /opt/cici-english/server/.venv/bin/python -c 'import sys,json; print(json.load(sys.stdin)["access_token"])')
echo "token_ok=${#TOKEN}"
curl -fsS http://127.0.0.1:8000/api/v1/admin/users \
  -H "Authorization: Bearer $TOKEN" \
  | /opt/cici-english/server/.venv/bin/python -c 'import sys,json; d=json.load(sys.stdin); print("users",len(d)); print([(u["username"],u["role"]) for u in d[:8]])'
curl -fsS -X POST http://127.0.0.1:8000/api/v1/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"1001","password":"123456"}' \
  | /opt/cici-english/server/.venv/bin/python -c 'import sys,json; d=json.load(sys.stdin); print("login1001",d["role"],d["nickname"])'
