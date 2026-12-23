from __future__ import annotations

import os
import sys
from collections.abc import AsyncIterator
from pathlib import Path

import pytest_asyncio
from httpx import ASGITransport, AsyncClient

# 必须在 import app 之前固定测试环境，避免写到本机 data/。
_TEST_ROOT = Path(__file__).resolve().parent
_TMP_DIR = _TEST_ROOT / ".tmp"
_TMP_DIR.mkdir(parents=True, exist_ok=True)
_DB_PATH = (_TMP_DIR / "pytest_cici.db").resolve()

os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{_DB_PATH.as_posix()}"
os.environ["OSS_USE_INTERNAL"] = "false"
os.environ["SECRET_KEY"] = "test-secret-for-pytest"
os.environ["DEBUG"] = "false"
os.environ["SEED_DEMO_ACCOUNTS"] = "true"
# 只用于本地隔离库的测试密码，与生产无关
os.environ["ADMIN_USERNAME"] = "admin"
os.environ["ADMIN_PASSWORD"] = "test-only-pass"

_SERVER_ROOT = _TEST_ROOT.parent
if str(_SERVER_ROOT) not in sys.path:
    sys.path.insert(0, str(_SERVER_ROOT))

from app.db.init_db import init_db  # noqa: E402
from app.db.session import engine  # noqa: E402
from app.main import app  # noqa: E402

_db_ready = False


@pytest_asyncio.fixture
async def client() -> AsyncIterator[AsyncClient]:
    global _db_ready
    if not _db_ready:
        if _DB_PATH.exists():
            await engine.dispose()
            _DB_PATH.unlink()
        await init_db()
        _db_ready = True

    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as ac:
        yield ac
