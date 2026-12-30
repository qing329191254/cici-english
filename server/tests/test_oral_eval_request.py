from __future__ import annotations

import json
from pathlib import Path

import httpx
import pytest
from httpx import AsyncClient

from app.core.config import settings
from app.services import oral_eval
from app.services.speak_text import speakable_text
from tests.helpers import API, auth_headers, create_user, login

_REAL_EVALUATE = oral_eval.evaluate_audio
_CASES = json.loads((Path(__file__).parent / "speak_text_cases.json").read_text(encoding="utf-8"))
_AUDIO = ("audio.wav", b"RIFF" + b"\x00" * 64, "audio/wav")


class _Engine:
    def __init__(self) -> None:
        self.calls: list[dict] = []
        self.reply: dict = {
            "recordId": "rec-1",
            "result": {
                "overall": 91.5,
                "pron": 91.5,
                "rank": 100,
                "details": [{"char": "x", "phone": [{"char": "æ", "score": 90, "pherr": 0}]}],
            },
        }


@pytest.fixture
def engine(monkeypatch: pytest.MonkeyPatch) -> _Engine:
    fake = _Engine()

    class _Client:
        def __init__(self, *args, **kwargs) -> None:
            pass

        async def __aenter__(self):
            return self

        async def __aexit__(self, *exc) -> None:
            return None

        async def post(self, url, files=None, headers=None, **kwargs):
            body = json.loads(files["text"][1])
            param = body["start"]["param"]
            assert param["app"]["signature"] == oral_eval.param_signature(param)
            fake.calls.append({"url": url, **param["request"]})
            return httpx.Response(200, json=fake.reply)

    async def _warrant(**kwargs):
        return "warrant", 0

    monkeypatch.setattr(settings, "aicontent_app_id", "test-app")
    monkeypatch.setattr(settings, "aicontent_app_secret", "test-secret")
    monkeypatch.setattr(oral_eval, "get_warrant", _warrant)
    monkeypatch.setattr(oral_eval.httpx, "AsyncClient", _Client)
    monkeypatch.setattr(oral_eval, "evaluate_audio", _REAL_EVALUATE)
    return fake


async def _homework(client: AsyncClient, student_id: int, word: str) -> dict:
    teacher = await login(client, "2001")
    created = await client.post(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        json={
            "title": "pytest-oral-eval",
            "words": [{"en": word, "zh": "释义"}],
            "recipients": [{"student_id": student_id, "modes": ["speak"]}],
        },
    )
    assert created.status_code == 201, created.text
    return created.json()


async def _mastered(client: AsyncClient, token: str, hw_id: int) -> int:
    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    return next(row for row in listed.json() if row["id"] == hw_id)["mastered_count"]


@pytest.mark.parametrize(("raw", "expected"), _CASES)
def test_speakable_text(raw: str, expected: str) -> None:
    assert speakable_text(raw) == expected


async def test_evaluate_accepts_both_accents_and_cleans_text(client: AsyncClient, engine: _Engine) -> None:
    student = await create_user(client, nickname="pytest-oral-clean")
    headers = auth_headers(student["access_token"])

    resp = await client.post(
        f"{API}/speech/evaluate",
        headers=headers,
        data={"ref_text": "I’m (I am)", "accent": "am"},
        files={"audio": _AUDIO},
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert body["overall"] == 92
    assert body["ref_text"] == "I'm"
    assert body["core_type"] == "en.word.score"
    assert body["phonemes"][0]["ipa"] == "æ"
    sent = engine.calls[-1]
    assert "accent" not in sent
    assert sent["refText"] == "I'm"
    assert sent["phdet"] == 1
    assert "/en.word.score?" in sent["url"]

    phrase = await client.post(
        f"{API}/speech/evaluate",
        headers=headers,
        data={"ref_text": "turn…into"},
        files={"audio": _AUDIO},
    )
    assert phrase.status_code == 200, phrase.text
    assert engine.calls[-1]["refText"] == "turn into"
    assert engine.calls[-1]["coreType"] == "en.sent.score"


async def test_homework_keeps_original_word_while_engine_gets_clean_text(
    client: AsyncClient, engine: _Engine
) -> None:
    word = "get dressed/put on"
    student = await create_user(client, nickname="pytest-oral-hw")
    outsider = await create_user(client, nickname="pytest-oral-outsider")
    hw = await _homework(client, student["id"], word)
    teacher = await login(client, "2001")
    token = student["access_token"]
    url = f"{API}/speech/evaluate"
    form = {"ref_text": word, "word": word, "homework_id": str(hw["id"]), "core_type": "en.word.score"}

    anon = await client.post(url, data=form, files={"audio": _AUDIO})
    assert anon.status_code == 401, anon.text
    for other in (outsider["access_token"], teacher["access_token"]):
        denied = await client.post(url, headers=auth_headers(other), data=form, files={"audio": _AUDIO})
        assert denied.status_code == 403, denied.text
    swapped = await client.post(
        url,
        headers=auth_headers(token),
        data={**form, "ref_text": "get dressed"},
        files={"audio": _AUDIO},
    )
    assert swapped.status_code == 400, swapped.text
    assert engine.calls == []

    empty = await client.post(
        url,
        headers=auth_headers(token),
        data=form,
        files={"audio": ("audio.wav", b"", "audio/wav")},
    )
    assert empty.status_code == 502, empty.text
    assert empty.json()["detail"] == "音频内容为空"

    good = engine.reply
    engine.reply = {"errId": 40092, "error": "engine down"}
    failed = await client.post(url, headers=auth_headers(token), data=form, files={"audio": _AUDIO})
    assert failed.status_code == 502, failed.text
    assert failed.json()["detail"] == "engine down"
    assert await _mastered(client, token, hw["id"]) == 0

    engine.reply = good
    ok = await client.post(url, headers=auth_headers(token), data=form, files={"audio": _AUDIO})
    assert ok.status_code == 200, ok.text
    assert engine.calls[-1]["refText"] == "get dressed"
    assert engine.calls[-1]["coreType"] == "en.sent.score"
    assert await _mastered(client, token, hw["id"]) == 1


async def test_blank_ref_text_is_rejected_before_engine(client: AsyncClient, engine: _Engine) -> None:
    student = await create_user(client, nickname="pytest-oral-blank")
    resp = await client.post(
        f"{API}/speech/evaluate",
        headers=auth_headers(student["access_token"]),
        data={"ref_text": "   "},
        files={"audio": _AUDIO},
    )
    assert resp.status_code == 502, resp.text
    assert resp.json()["detail"] == "参考文本不能为空"
    assert engine.calls == []


def _wav(amplitude: int) -> bytes:
    import io
    import math
    import wave
    from array import array

    pcm = array("h", (int(amplitude * math.sin(i / 8)) for i in range(8000))).tobytes()
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(16000)
        wf.writeframes(pcm)
    return buf.getvalue()


def _reply(overall: float, tip: int) -> dict:
    return {"result": {"overall": overall, "info": {"tipId": tip, "volume": 60, "snr": 10, "clip": 0}}}


_LOUD, _QUIET, _SILENT = _wav(12000), _wav(600), _wav(0)


@pytest.mark.parametrize(
    ("overall", "tip", "audio", "expected"),
    [
        (30, 10004, _QUIET, "声音太小，请靠近麦克风再读一次"),
        (0, 10004, _SILENT, "没听到声音，请再读一次"),
        (0, 0, _QUIET, "声音太小，请靠近麦克风再读一次"),
        (20, 10006, _LOUD, "周围有点吵，请换个安静的地方再读一次"),
        (59, 10005, _LOUD, "声音太大，请离麦克风远一点再读一次"),
        (10, 10008, _LOUD, "声音太大，请离麦克风远一点再读一次"),
        (0, 10000, _LOUD, "没听到声音，请再读一次"),
        (5, 10002, _LOUD, "没听到声音，请再读一次"),
        (5, 10003, _LOUD, "没听到声音，请再读一次"),
        (30, 10004, b"not-a-wav", "声音太小，请靠近麦克风再读一次"),
        (60, 10004, _QUIET, None),
        (95, 10006, _LOUD, None),
        (0, 10004, _LOUD, None),
        (40, 10001, _LOUD, None),
        (30, 0, _QUIET, None),
        (0, 0, _LOUD, None),
        (0, 0, b"not-a-wav", None),
        (30, 99999, _LOUD, None),
    ],
)
async def test_poor_audio_asks_for_retry_without_scoring(
    client: AsyncClient, engine: _Engine, overall: int, tip: int, audio: bytes, expected: str | None
) -> None:
    student = await create_user(client, nickname="pytest-oral-quality")
    hw = await _homework(client, student["id"], "cat")
    token = student["access_token"]
    engine.reply = _reply(overall, tip)
    resp = await client.post(
        f"{API}/speech/evaluate",
        headers=auth_headers(token),
        data={"ref_text": "cat", "word": "cat", "homework_id": str(hw["id"])},
        files={"audio": ("audio.wav", audio, "audio/wav")},
    )
    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    row = next(r for r in listed.json() if r["id"] == hw["id"])
    mastery = next((m for m in row.get("word_mastery") or [] if m["word"] == "cat"), {})
    if expected is None:
        assert resp.status_code == 200, resp.text
        assert resp.json()["overall"] == overall
        assert "x-speech-issue" not in resp.headers
        assert mastery.get("speak_score") == overall
    else:
        assert resp.status_code == 422, resp.text
        assert resp.json()["detail"] == expected
        assert resp.headers["x-speech-issue"] == "audio-quality"
        assert row["mastered_count"] == 0
        assert mastery.get("speak_score") is None