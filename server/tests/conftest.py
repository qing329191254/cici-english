from __future__ import annotations

import os
import sys
from collections.abc import AsyncIterator
from pathlib import Path

import pytest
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
from app.services.oral_eval import OralEvalResult  # noqa: E402

_db_ready = False


def _pytest_oral_score(audio_bytes: bytes) -> int:
    if audio_bytes.startswith(b"SCORE:"):
        raw = audio_bytes.split(b":", 1)[1][:3]
        try:
            return max(0, min(100, int(raw)))
        except ValueError:
            return 90
    return 90


@pytest_asyncio.fixture(autouse=True)
async def stub_oral_eval(monkeypatch: pytest.MonkeyPatch) -> None:
    async def _fake_evaluate(**kwargs):
        audio_bytes = kwargs.get("audio_bytes") or b""
        score = _pytest_oral_score(audio_bytes)
        ref_text = str(kwargs.get("ref_text") or "")
        return OralEvalResult(
            overall=score,
            rank=100,
            accuracy=score,
            fluency=score,
            integrity=score,
            pronunciation=score,
            rhythm=None,
            core_type="en.word.score",
            ref_text=ref_text,
            warrant_id="pytest",
            record_id="pytest",
            raw={},
        )

    monkeypatch.setattr("app.api.routes.speech.oral_eval.is_configured", lambda: True)
    monkeypatch.setattr("app.api.routes.speech.oral_eval.evaluate_audio", _fake_evaluate)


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
