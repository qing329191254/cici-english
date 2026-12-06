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

## 生产部署（ECS，无 Docker）

见 [`deploy/README.md`](./deploy/README.md)。打包上传：

```powershell
powershell -File deploy/pack.ps1
```

## 技术选型

| 端 | 技术 |
|----|------|
| App | Flutter（仅 Android / iOS） |
| 后端 | FastAPI |
| 后台 | Vue 3 + Element Plus + Vite + Pinia |
