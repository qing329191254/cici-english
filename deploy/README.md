# 部署说明（阿里云 ECS，无 Docker）

目标机器示例：`120.27.15.145`（Alibaba Cloud Linux）。

## 前置

1. 安全组放行 **TCP 22、80**
2. 能登录机器（本机 SSH 密钥，或控制台「远程连接 / Workbench」）

## 方式 A：Workbench 一键安装（推荐，无需本机已有密钥）

1. 本机执行 `powershell -File deploy/pack.ps1` 生成最新包（可选；仓库已带 `one_shot_install.sh`）
2. 打开 ECS 控制台 → **远程连接** → Workbench
3. 上传或粘贴执行 [`one_shot_install.sh`](./one_shot_install.sh)：

```bash
bash one_shot_install.sh
```

脚本会：写入本机 `id_ed25519` 公钥到 `authorized_keys`、解压代码、安装 Python/Nginx、启动 systemd。

## 方式 B：本机已有 SSH

```bash
scp deploy/cici-english-server.tar.gz root@120.27.15.145:/root/
ssh root@120.27.15.145 'bash -s' < deploy/workbench_bootstrap.sh
```

或代码已在 `/opt/cici-english` 时：

```bash
bash /opt/cici-english/deploy/setup.sh
```

## 验证

- http://120.27.15.145/api/v1/health
- http://120.27.15.145/docs
- http://120.27.15.145/admin/ （运营后台静态文件）

管理员账号 `admin`。密码在首次装机时随机生成，见服务器 `server/.env` 的 `ADMIN_PASSWORD`（仅首次建账号时生效）。

`cici-api` 服务启动时会检查 `SECRET_KEY`。`server/.env` 里没写、留空或仍是示例值时，服务拒绝启动，`journalctl -u cici-api` 会提示配置 `SECRET_KEY`。本地开发不受影响。

## 更新运营后台

服务器固定目录：`/opt/cici-english/admin/`

本机：

```powershell
powershell -File deploy/deploy-admin.ps1
```

会执行 `npm run build` 并把 `admin/dist/*` 上传覆盖到上述目录。

## 常用命令

```bash
systemctl status cici-api
journalctl -u cici-api -f
systemctl restart cici-api
```

更新代码后：

```bash
cd /opt/cici-english && git pull
cd server && source .venv/bin/activate && pip install -r requirements.txt
systemctl restart cici-api
```
