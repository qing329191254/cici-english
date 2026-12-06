# Cici English 运营后台

Vue 3 + Element Plus + Vite + Pinia + Vue Router

```bash
cd admin
cp .env.example .env   # 本地按需改 VITE_API_BASE_URL
npm install
npm run dev
```

- 本地：http://127.0.0.1:5173
- 生产地址：http://120.27.15.145/admin/
- 生产目录（服务器）：`/opt/cici-english/admin/`（上传 `dist/*` 到这里）

## 打包并上传 ECS

```powershell
# 仓库根目录
powershell -File deploy/deploy-admin.ps1
```

或手动：

```bash
cd admin && npm run build
# 把 dist/* 覆盖到服务器 /opt/cici-english/admin/
```
