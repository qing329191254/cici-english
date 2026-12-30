"""学习记录、口语报告、收藏搜索的结果断言。"""

from __future__ import annotations

from httpx import AsyncClient

from tests.helpers import API, admin_login, auth_headers, create_user


async def test_speak_score_appears_in_speech_report(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-speech-report")
    headers = auth_headers(student["access_token"])
    created = await client.post(
        f"{API}/study/speak-scores",
        headers=headers,
        json={
            "word": "planet",
            "score": 52,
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
    assert body["overall_avg"] == 52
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


async def test_speech_report_follows_pass_score(client: AsyncClient) -> None:
    student = auth_headers((await create_user(client, nickname="pytest-report-pass"))["access_token"])
    other = auth_headers((await create_user(client, nickname="pytest-report-other"))["access_token"])
    admin = auth_headers((await admin_login(client))["access_token"])
    url = f"{API}/study/speech-report"
    settings = f"{API}/admin/homework/settings"

    async def report(headers: dict = student, **params) -> dict:
        resp = await client.get(url, headers=headers, params=params)
        assert resp.status_code == 200, resp.text
        return resp.json()

    try:
        assert (await report())["speak_pass_score"] == 60
        for word, score in (("low", 59), ("edge", 60), ("mid", 70)):
            resp = await client.post(f"{API}/study/speak-scores", headers=student, json={"word": word, "score": score})
            assert resp.status_code == 201, resp.text
        body = await report()
        assert (body["speak_pass_score"], body["low_score_words"]) == (60, ["low"])
        # 旧版 App 固定传 85，服务端仍按过关分。
        assert (await report(low_threshold=85))["low_score_words"] == ["low"]
        assert (await report(other))["low_score_words"] == []

        assert (await client.put(settings, headers=admin, json={"speak_pass_score": 71})).status_code == 200
        body = await report()
        assert (body["speak_pass_score"], body["low_score_words"]) == (71, ["edge", "low", "mid"])
        assert (await report(other))["speak_pass_score"] == 71

        assert (await client.put(settings, headers=student, json={"speak_pass_score": 10})).status_code == 403
        assert (await client.put(settings, headers=admin, json={"speak_pass_score": 0})).status_code == 422
        assert (await client.get(url, headers=student, params={"days": 0})).status_code == 422
        assert (await report())["speak_pass_score"] == 71

        assert (await client.put(settings, headers=admin, json={"speak_pass_score": 50})).status_code == 200
        body = await report()
        assert (body["speak_pass_score"], body["low_score_words"]) == (50, [])
    finally:
        assert (await client.put(settings, headers=admin, json={"speak_pass_score": 60})).status_code == 200


async def test_study_endpoints_require_login(client: AsyncClient) -> None:
    for path in ("/study/events", "/study/favorites", "/study/speech-report"):
        resp = await client.get(f"{API}{path}")
        assert resp.status_code == 401, f"{path} -> {resp.status_code}"
