"""学习记录、口语报告、收藏搜索的结果断言。"""

from __future__ import annotations

from httpx import AsyncClient

from tests.helpers import API, auth_headers, create_user


async def test_speak_score_appears_in_speech_report(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-speech-report")
    headers = auth_headers(student["access_token"])
    created = await client.post(
        f"{API}/study/speak-scores",
        headers=headers,
        json={
            "word": "planet",
            "score": 62,
            "pronunciation": 60,
            "fluency": 64,
            "integrity": 61,
            "wrong_count": 1,
        },
    )
    assert created.status_code == 201, created.text

    report = await client.get(f"{API}/study/speech-report", headers=headers)
    assert report.status_code == 200, report.text
    body = report.json()
    assert body["sample_count"] == 1
    assert body["overall_avg"] == 62
    assert "planet" in body["low_score_words"]
    assert "planet" in body["wrong_words"]


async def test_favorite_search_empty_is_empty_not_full_list(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-fav-search")
    headers = auth_headers(student["access_token"])
    await client.put(
        f"{API}/study/favorites",
        headers=headers,
        json={"en": "Comet", "zh": "彗星", "source_type": "other", "source_title": "pytest"},
    )
    empty = await client.get(
        f"{API}/study/favorites",
        headers=headers,
        params={"q": "xyz-not-exist"},
    )
    assert empty.status_code == 200, empty.text
    assert empty.json()["items"] == []

    hit = await client.get(
        f"{API}/study/favorites",
        headers=headers,
        params={"q": "彗星"},
    )
    assert any(row["word_key"] == "comet" for row in hit.json()["items"])


async def test_study_endpoints_require_login(client: AsyncClient) -> None:
    for path in ("/study/events", "/study/favorites", "/study/speech-report"):
        resp = await client.get(f"{API}{path}")
        assert resp.status_code == 401, f"{path} -> {resp.status_code}"
