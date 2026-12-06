# Cici English

机构英语学习平台（Flutter App + FastAPI + Element Plus 运营后台）。

详细需求见 [REQUIREMENTS.md](./REQUIREMENTS.md)。

## 目录

```text
cici-english/
  app/       Flutter（学生 + 老师，按账号切换）
  server/    FastAPI 后端
  admin/     Vue3 + Element Plus 运营后台
```

## 本地启动

### 后端

要求 **Python 3.11**（`server/.python-version`）。

```bash
cd server
pip install -r requirements.txt
uvicorn app.main:app --reload --port 8000
```

打开 http://127.0.0.1:8000/docs  
默认管理员：`admin` / `admin123`

### 运营后台

```bash
cd admin
cp .env.example .env   # VITE_API_BASE_URL=http://120.27.15.145
npm install
npm run dev
```

### App

```bash
cd app
flutter pub get
flutter run
```

App 默认 API：`http://120.27.15.145`（见 `app/lib/config/api_config.dart`）。

### iOS TestFlight（GitHub Actions）

公开仓库可用 Actions 在云端 Mac 打 IPA 并上传 TestFlight：

1. 开通 Apple Developer，在 App Store Connect 创建 App（Bundle ID：`com.cici.english.ciciEnglishApp`）
2. 准备发布证书 `.p12`、App Store 描述文件、ASC API Key（`.p8`）
3. 在 GitHub → **Settings → Secrets and variables → Actions** 按 `.github/workflows/ios-testflight.yml` 顶部注释填 Secrets
4. **Actions → iOS TestFlight → Run workflow**，填写版本号与构建号（构建号必须递增）

未配置 Secrets 时 workflow 会失败，属正常；证书就绪后再跑。

## 生产部署（ECS，无 Docker）

见 [`deploy/README.md`](./deploy/README.md)。

**推荐：** push 到 `master` 且改动了 `server/` / `website/` / `admin/` / `deploy/` 时，GitHub Actions **Deploy ECS** 会自动：
在 CI 打包 → SCP 上传到服务器（**不依赖 ECS 访问 GitHub**）→ 同步代码（保留 `.env` / `.venv` / `data`）→ 重启 `cici-api` → 构建并上传运营后台。

需在仓库 Secrets 配置：`ECS_HOST`、`ECS_USER`、`ECS_SSH_PRIVATE_KEY`。也可在 Actions 里手动 Run workflow。

只改 Flutter（`app/`）不会触发服务器部署。安卓 APK / iOS TestFlight 仍需单独发版。

手动打包上传（备用）：

```powershell
powershell -File deploy/pack.ps1
```

## 技术选型

| 端 | 技术 |
|----|------|
| App | Flutter（仅 Android / iOS） |
| 后端 | FastAPI |
| 后台 | Vue 3 + Element Plus + Vite + Pinia |
