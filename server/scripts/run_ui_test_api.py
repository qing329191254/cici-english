"""Start a local API for UI e2e tests on an isolated SQLite database.

Never point UI tests at production: student/teacher login bumps token_version
and kicks the live session.
"""

from __future__ import annotations

import asyncio
import json
import os
import sys
from pathlib import Path

SERVER_ROOT = Path(__file__).resolve().parents[1]
TMP_DIR = SERVER_ROOT / "tests" / ".tmp"
TMP_DIR.mkdir(parents=True, exist_ok=True)
_ui_port_for_db = os.environ.get("UI_E2E_PORT", "8000")
DB_PATH = (
    TMP_DIR / ("ui_e2e.db" if _ui_port_for_db == "8000" else f"ui_e2e_{_ui_port_for_db}.db")
).resolve()

if os.environ.get("UI_E2E_RESET_DB", "1") == "1" and DB_PATH.exists():
    DB_PATH.unlink()

os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{DB_PATH.as_posix()}"
os.environ.setdefault("OSS_USE_INTERNAL", "false")
os.environ.setdefault("SECRET_KEY", "ui-e2e-local-secret")
_ui_port = os.environ.get("UI_E2E_PORT", "8000")
os.environ.setdefault("PUBLIC_BASE_URL", f"http://127.0.0.1:{_ui_port}")
os.environ["SEED_DEMO_ACCOUNTS"] = "true"
# 只用于本地隔离库的测试密码，不读本机 .env 里的值
os.environ["ADMIN_USERNAME"] = "admin"
os.environ["ADMIN_PASSWORD"] = os.environ.get("UI_E2E_ADMIN_PASS") or "test-only-pass"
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

# 默认安静：不跟 DEBUG 打开 SQL / 逐条访问日志。排障时设 UI_E2E_DEBUG=true。
_ui_debug = os.environ.get("UI_E2E_DEBUG", "").strip().lower() in {"1", "true", "yes"}
os.environ["DEBUG"] = "true" if _ui_debug else "false"

if str(SERVER_ROOT) not in sys.path:
    sys.path.insert(0, str(SERVER_ROOT))

from fastapi.responses import JSONResponse  # noqa: E402
from fastapi.staticfiles import StaticFiles  # noqa: E402

from app.main import app  # noqa: E402
from app.services import homework_speak, oral_eval, volc_tts  # noqa: E402

# 仅测试用：示范音返回一小段静音，不调用真实 TTS。
_silent_wav = (
    b"RIFF" + (36 + 320).to_bytes(4, "little") + b"WAVEfmt "
    + (16).to_bytes(4, "little") + (1).to_bytes(2, "little") + (1).to_bytes(2, "little")
    + (16000).to_bytes(4, "little") + (32000).to_bytes(4, "little")
    + (2).to_bytes(2, "little") + (16).to_bytes(2, "little")
    + b"data" + (320).to_bytes(4, "little") + bytes(320)
)


async def _fake_tts(**kwargs):  # type: ignore[no-untyped-def]
    return _silent_wav, "audio/wav", False


volc_tts.is_configured = lambda: True
volc_tts.synthesize = _fake_tts

# 仅测试用：作业跟读录音不传到真实对象存储，CI 没配 OSS 也能跑。
_speak_storage_fail = False


def _fake_store_audio(key: str, data: bytes, content_type: str) -> None:
    if _speak_storage_fail:
        raise RuntimeError("UI 测试注入的存储失败")


homework_speak.storage_ready = lambda: True
homework_speak.store_audio = _fake_store_audio

# 仅测试用：固定口语评测引擎的返回，接口里的鉴权和录音质量判断照常执行。
_real_eval = (oral_eval.is_configured, oral_eval.evaluate_audio)


def _stub_oral_eval(overall: int, tip: int, phones: str = "") -> None:
    # phones 形如 "t:70,k:69,s:90:1"，第三段为 1 表示读错。
    phone_rows = []
    for part in filter(None, phones.split(",")):
        bits = part.split(":")
        phone_rows.append(
            {"char": bits[0], "score": int(bits[1]), "pherr": 1 if bits[2:] == ["1"] else 0}
        )
    result = {"overall": overall, "pron": overall, "info": {"tipId": tip}}
    if phone_rows:
        result["details"] = [{"phone": phone_rows}]

    async def _fake(**kwargs):  # type: ignore[no-untyped-def]
        return oral_eval._parse_eval_payload(
            {"result": result},
            core_type="en.word.score",
            ref_text=kwargs["ref_text"],
            warrant_id="ui-test",
        )

    oral_eval.is_configured = lambda: True
    oral_eval.evaluate_audio = _fake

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
# 仅测试用：让指定列表接口返回空数组，复现空态。
_empty: set[str] = set()
# 仅测试用：记录 App 发出的 TTS 请求。开启期间直接回 503，App 不会缓存音频，每次播报都会发请求。
_tts_log: list[dict] = []
_tts_capture = False


@app.middleware("http")
async def _ui_test_slow_api(request, call_next):  # type: ignore[no-untyped-def]
    global _tts_capture, _speak_storage_fail
    path = request.url.path
    if path.endswith("/__ui_test__/speak_storage"):
        _speak_storage_fail = request.query_params.get("fail", "0") == "1"
        return JSONResponse({"fail": _speak_storage_fail})
    if path.endswith("/__ui_test__/tts_log"):
        mode = request.query_params.get("mode", "")
        if mode in {"on", "off"}:
            _tts_capture = mode == "on"
            _tts_log.clear()
        return JSONResponse({"items": list(_tts_log)})
    if path.endswith("/__ui_test__/oral"):
        overall = request.query_params.get("overall")
        if overall is None:
            oral_eval.is_configured, oral_eval.evaluate_audio = _real_eval
        else:
            _stub_oral_eval(
                int(overall),
                int(request.query_params.get("tip", "0")),
                request.query_params.get("phones", ""),
            )
        return JSONResponse({"stubbed": overall is not None})
    if path.endswith("/ai/define") and oral_eval.evaluate_audio is not _real_eval[1]:
        return JSONResponse({"word": "cat", "meaning": "猫"})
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
    if path.endswith("/__ui_test__/empty"):
        suffix = request.query_params.get("path", "")
        on = request.query_params.get("on", "0") == "1"
        if suffix and on:
            _empty.add(suffix)
        else:
            _empty.discard(suffix)
        return JSONResponse({"suffix": suffix, "on": on})
    delay = max((ms for suffix, ms in _slow.items() if path.endswith(suffix)), default=0)
    if _tts_capture and path.endswith("/speech/tts"):
        _tts_log.append(json.loads(await request.body()))
        if delay:
            await asyncio.sleep(delay / 1000)
        return JSONResponse({"detail": "UI 测试记录 TTS"}, status_code=503)
    if delay:
        await asyncio.sleep(delay / 1000)
    status = next((s for suffix, s in _fail.items() if path.endswith(suffix)), 0)
    if status:
        return JSONResponse({"detail": "UI 测试注入的失败"}, status_code=status)
    if request.method == "GET" and any(path.endswith(suffix) for suffix in _empty):
        return JSONResponse([])
    return await call_next(request)


import uvicorn  # noqa: E402

if __name__ == "__main__":
    _port = int(os.environ.get("UI_E2E_PORT", "8000"))
    uvicorn.run(
        "app.main:app",
        host="127.0.0.1",
        port=_port,
        reload=False,
        log_level="info" if _ui_debug else "warning",
        access_log=_ui_debug,
    )
