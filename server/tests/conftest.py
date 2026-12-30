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
# 不使用本机 .env 里的第三方密钥，测试不会调用真实云服务。
for _name in (
    "OSS_ACCESS_KEY_ID",
    "OSS_ACCESS_KEY_SECRET",
    "AICONTENT_APP_ID",
    "AICONTENT_APP_SECRET",
    "VOLC_ARK_API_KEY",
    "VOLC_SPEECH_API_KEY",
    "ASC_ISSUER_ID",
    "ASC_KEY_ID",
    "ASC_PRIVATE_KEY_PATH",
):
    os.environ[_name] = ""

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


@pytest.fixture(autouse=True)
def speak_storage(monkeypatch: pytest.MonkeyPatch) -> dict[str, bytes]:
    stored: dict[str, bytes] = {}

    def _store(key: str, data: bytes, content_type: str) -> None:
        stored[key] = data

    monkeypatch.setattr("app.services.homework_speak.storage_ready", lambda: True)
    monkeypatch.setattr("app.services.homework_speak.store_audio", _store)
    return stored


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
