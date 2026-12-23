# Cici English API (FastAPI)

**运行时固定：Python 3.11**（见 `.python-version`）。不要用 3.6/3.8 等系统旧解释器。

## 本地启动

```bash
cd server
# 请使用 Python 3.11
python3.11 -m venv .venv   # Windows 若已装 3.11：py -3.11 -m venv .venv
# Windows
.venv\Scripts\activate
pip install -r requirements.txt
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

- 健康检查：http://127.0.0.1:8000/api/v1/health
- Swagger：http://127.0.0.1:8000/docs

首次启动会自动建表，并种子管理员账号（见 `.env` / `.env.example`）：

- 用户名：`admin`
- 密码：取 `.env` 里的 `ADMIN_PASSWORD`，没有默认值；留空则不创建管理员。账号建好后再改 `.env` 不会更新密码

## 主要接口

| 方法 | 路径 | 说明 |
|------|------|------|
| POST | `/api/v1/auth/login` | 登录，返回 JWT |
| GET | `/api/v1/auth/me` | 当前用户（需 Bearer） |
| GET/POST/PATCH | `/api/v1/admin/users` | 运营管理账号（需 admin） |

媒体（头像 / 封面 / 作业录音 / 商城图标）对客户端下发 **OSS 签名 URL**，App 直连 Bucket。上传仍可走同城内网（`OSS_USE_INTERNAL`）。

## 生产部署

见仓库 [`deploy/setup.sh`](../deploy/setup.sh)（venv + systemd + Nginx，无 Docker）。
