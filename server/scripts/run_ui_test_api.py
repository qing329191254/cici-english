"""Start a local API for UI e2e tests on an isolated SQLite database.

Never point UI tests at production: student/teacher login bumps token_version
and kicks the live session.
"""

from __future__ import annotations

import asyncio
import os
import sys
from pathlib import Path

SERVER_ROOT = Path(__file__).resolve().parents[1]
TMP_DIR = SERVER_ROOT / "tests" / ".tmp"
TMP_DIR.mkdir(parents=True, exist_ok=True)
DB_PATH = (TMP_DIR / "ui_e2e.db").resolve()

if os.environ.get("UI_E2E_RESET_DB", "1") == "1" and DB_PATH.exists():
    DB_PATH.unlink()

os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{DB_PATH.as_posix()}"
os.environ.setdefault("OSS_USE_INTERNAL", "false")
os.environ.setdefault("SECRET_KEY", "ui-e2e-local-secret")
os.environ.setdefault("PUBLIC_BASE_URL", "http://127.0.0.1:8000")
os.environ["SEED_DEMO_ACCOUNTS"] = "true"
# 只用于本地隔离库的测试密码，不读本机 .env 里的值
os.environ["ADMIN_USERNAME"] = "admin"
os.environ["ADMIN_PASSWORD"] = os.environ.get("UI_E2E_ADMIN_PASS") or "test-only-pass"

# 默认安静：不跟 DEBUG 打开 SQL / 逐条访问日志。排障时设 UI_E2E_DEBUG=true。
_ui_debug = os.environ.get("UI_E2E_DEBUG", "").strip().lower() in {"1", "true", "yes"}
os.environ["DEBUG"] = "true" if _ui_debug else "false"

if str(SERVER_ROOT) not in sys.path:
    sys.path.insert(0, str(SERVER_ROOT))

from fastapi.responses import JSONResponse  # noqa: E402
from fastapi.staticfiles import StaticFiles  # noqa: E402

from app.main import app  # noqa: E402

# 生产由 Nginx 提供 /legal/*.html。Widget 测试的协议页会按这个地址加载正文，
# 隔离 API 补上同一目录，避免协议页只有标题、没有正文。
_legal_dir = (SERVER_ROOT.parent / "website" / "legal").resolve()
if not _legal_dir.is_dir():
    raise SystemExit(f"协议静态目录不存在: {_legal_dir}")
if not any(getattr(route, "name", None) == "ui-e2e-legal" for route in app.router.routes):
    app.mount(
        "/legal",
        StaticFiles(directory=str(_legal_dir)),
        name="ui-e2e-legal",
    )

# 仅测试用：让指定接口临时变慢，复现「请求还没返回」的窗口（如连点兑换）。
# 可同时拖慢多个接口（验证两个请求是并行还是串行）；ms=0 取消该接口的延迟。
# 也可让指定接口直接返回错误状态码（复现「刷新失败」），延迟照样先生效；status=0 取消。
# 默认不延迟、不失败；只存在于这个隔离脚本，不属于线上代码。
_slow: dict[str, int] = {}
_fail: dict[str, int] = {}


@app.middleware("http")
async def _ui_test_slow_api(request, call_next):  # type: ignore[no-untyped-def]
    path = request.url.path
    if path.endswith("/__ui_test__/slow"):
        suffix = request.query_params.get("path", "")
        ms = int(request.query_params.get("ms", "0") or 0)
        if suffix and ms > 0:
            _slow[suffix] = ms
        else:
            _slow.pop(suffix, None)
        return JSONResponse({"suffix": suffix, "ms": ms})
    if path.endswith("/__ui_test__/fail"):
        suffix = request.query_params.get("path", "")
        status = int(request.query_params.get("status", "0") or 0)
        if suffix and status > 0:
            _fail[suffix] = status
        else:
            _fail.pop(suffix, None)
        return JSONResponse({"suffix": suffix, "status": status})
    delay = max((ms for suffix, ms in _slow.items() if path.endswith(suffix)), default=0)
    if delay:
        await asyncio.sleep(delay / 1000)
    status = next((s for suffix, s in _fail.items() if path.endswith(suffix)), 0)
    if status:
        return JSONResponse({"detail": "UI 测试注入的失败"}, status_code=status)
    return await call_next(request)


import uvicorn  # noqa: E402

if __name__ == "__main__":
    uvicorn.run(
        "app.main:app",
        host="127.0.0.1",
        port=8000,
        reload=False,
        log_level="info" if _ui_debug else "warning",
        access_log=_ui_debug,
    )
