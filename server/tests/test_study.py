from httpx import AsyncClient

from tests.helpers import API, auth_headers, login


async def test_study_event_create_and_list(client: AsyncClient) -> None:
    student = await login(client, "1001")
    headers = auth_headers(student["access_token"])

    created = await client.post(
        f"{API}/study/events",
        headers=headers,
        json={
            "title": "pytest-study-event",
            "subtitle": "unit",
            "result": "ok",
            "kind": "cards",
        },
    )
    assert created.status_code == 201, created.text
    event = created.json()
    assert event["title"] == "pytest-study-event"
    assert event["id"] > 0

    listed = await client.get(f"{API}/study/events", headers=headers)
    assert listed.status_code == 200, listed.text
    items = listed.json()["items"]
    assert any(row["id"] == event["id"] for row in items)


async def test_favorite_upsert_list_delete(client: AsyncClient) -> None:
    student = await login(client, "1001")
    headers = auth_headers(student["access_token"])

    upsert = await client.put(
        f"{API}/study/favorites",
        headers=headers,
        json={
            "en": "Elephant",
            "zh": "大象",
            "source_type": "other",
            "source_title": "pytest",
        },
    )
    assert upsert.status_code == 200, upsert.text
    fav = upsert.json()
    assert fav["en"] == "Elephant"
    assert fav["word_key"] == "elephant"

    listed = await client.get(f"{API}/study/favorites", headers=headers)
    assert listed.status_code == 200, listed.text
    assert any(row["word_key"] == "elephant" for row in listed.json()["items"])

    deleted = await client.delete(
        f"{API}/study/favorites/elephant",
        headers=headers,
    )
    assert deleted.status_code == 204, deleted.text

    listed_after = await client.get(f"{API}/study/favorites", headers=headers)
    assert listed_after.status_code == 200
    assert all(row["word_key"] != "elephant" for row in listed_after.json()["items"])
