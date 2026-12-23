"""验收补齐：教材/商城/词集/目录等关键接口，以及登录积分越权。"""

from httpx import AsyncClient

from tests.helpers import API, auth_headers, login


async def test_unauthenticated_core_endpoints_require_login(client: AsyncClient) -> None:
    for path in (
        "/books",
        "/mall/gifts",
        "/mall/orders",
        "/points/ledger",
        "/games",
        "/practice/catalog",
        "/teacher/word-sets",
        "/admin/users",
        "/admin/books",
        "/admin/mall/gifts",
    ):
        resp = await client.get(f"{API}{path}")
        assert resp.status_code == 401, f"{path} -> {resp.status_code} {resp.text}"


async def test_student_lists_seed_textbooks_from_api(client: AsyncClient) -> None:
    student = await login(client, "1001")
    resp = await client.get(f"{API}/books", headers=auth_headers(student["access_token"]))
    assert resp.status_code == 200, resp.text
    books = resp.json()
    titles = {row["title"] for row in books}
    assert "鲁科版七上" in titles
    assert "新概念英语 1" in titles
    luke = next(row for row in books if row["title"] == "鲁科版七上")
    assert luke["units"]
    entries = luke["units"][0]["entries"]
    assert any(item["en"] == "music" for item in entries)


async def test_admin_creates_account_and_disabled_login_fails(client: AsyncClient) -> None:
    admin = await login(client, "admin", password="test-only-pass")
    headers = auth_headers(admin["access_token"])
    created = await client.post(
        f"{API}/admin/users",
        headers=headers,
        json={
            "username": "19001110003",
            "password": "123456",
            "role": "student",
            "nickname": "pytest-disable-me",
        },
    )
    assert created.status_code == 201, created.text
    user_id = created.json()["id"]

    listed = await client.get(f"{API}/admin/users", headers=headers, params={"keyword": "19001110003"})
    assert listed.status_code == 200, listed.text
    assert any(row["username"] == "19001110003" for row in listed.json())

    disabled = await client.patch(
        f"{API}/admin/users/{user_id}",
        headers=headers,
        json={"is_active": False},
    )
    assert disabled.status_code == 200, disabled.text
    assert disabled.json()["is_active"] is False

    login_resp = await client.post(
        f"{API}/auth/login",
        json={"username": "19001110003", "password": "123456"},
    )
    assert login_resp.status_code == 403, login_resp.text
    assert "禁用" in login_resp.json()["detail"]


async def test_role_overreach_is_forbidden(client: AsyncClient) -> None:
    student = await login(client, "1001")
    teacher = await login(client, "2001")
    student_headers = auth_headers(student["access_token"])
    teacher_headers = auth_headers(teacher["access_token"])

    student_admin = await client.get(f"{API}/admin/users", headers=student_headers)
    assert student_admin.status_code == 403, student_admin.text

    teacher_admin = await client.get(f"{API}/admin/users", headers=teacher_headers)
    assert teacher_admin.status_code == 403, teacher_admin.text

    student_create_hw = await client.post(
        f"{API}/teacher/homework",
        headers=student_headers,
        json={
            "title": "student-should-not-create",
            "words": [{"en": "cat", "zh": "猫"}],
            "recipients": [{"student_id": student["user_id"], "modes": ["cards"]}],
        },
    )
    assert student_create_hw.status_code == 403, student_create_hw.text

    teacher_student_hw = await client.get(f"{API}/homework", headers=teacher_headers)
    assert teacher_student_hw.status_code == 403, teacher_student_hw.text

    student_word_sets = await client.get(f"{API}/teacher/word-sets", headers=student_headers)
    assert student_word_sets.status_code == 403, student_word_sets.text

    student_adjust = await client.post(
        f"{API}/teacher/points/adjust",
        headers=student_headers,
        json={"user_id": student["user_id"], "delta": 9, "title": "self-bonus"},
    )
    assert student_adjust.status_code == 403, student_adjust.text


async def test_mall_gifts_are_seeded_and_redeem_requires_points(client: AsyncClient) -> None:
    student = await login(client, "1001")
    teacher = await login(client, "2001")
    headers = auth_headers(student["access_token"])
    gifts = await client.get(f"{API}/mall/gifts", headers=headers)
    assert gifts.status_code == 200, gifts.text
    rows = gifts.json()
    stationery = next((row for row in rows if row["title"] == "文具套装"), None)
    assert stationery is not None
    assert stationery["cost"] > 0
    assert stationery["enabled"] is True

    me_before = await client.get(f"{API}/auth/me", headers=headers)
    assert me_before.status_code == 200
    current = int(me_before.json()["points"])
    if current >= stationery["cost"]:
        drain = await client.post(
            f"{API}/teacher/points/adjust",
            headers=auth_headers(teacher["access_token"]),
            json={
                "user_id": student["user_id"],
                "delta": -(current - stationery["cost"] + 1),
                "title": "pytest-drain-below-gift",
            },
        )
        assert drain.status_code == 200, drain.text
        current = int(drain.json()["points"])
    assert current < stationery["cost"]

    redeem = await client.post(
        f"{API}/mall/redeem",
        headers=headers,
        json={"gift_id": stationery["id"]},
    )
    assert redeem.status_code == 400, redeem.text
    assert "积分不足" in redeem.json()["detail"]

    me = await client.get(f"{API}/auth/me", headers=headers)
    assert me.status_code == 200
    assert me.json()["points"] == current


async def test_mall_redeem_deducts_points_and_writes_ledger(client: AsyncClient) -> None:
    student = await login(client, "1001")
    teacher = await login(client, "2001")
    headers = auth_headers(student["access_token"])
    gifts = await client.get(f"{API}/mall/gifts", headers=headers)
    notebook = next(row for row in gifts.json() if row["slug"] == "notebook")
    cost = int(notebook["cost"])

    adjust = await client.post(
        f"{API}/teacher/points/adjust",
        headers=auth_headers(teacher["access_token"]),
        json={"user_id": student["user_id"], "delta": cost, "title": "pytest-mall-fund"},
    )
    assert adjust.status_code == 200, adjust.text
    before = int(adjust.json()["points"])

    redeem = await client.post(
        f"{API}/mall/redeem",
        headers=headers,
        json={"gift_id": notebook["id"]},
    )
    assert redeem.status_code == 201, redeem.text
    order = redeem.json()
    assert order["gift_title"] == notebook["title"]
    assert order["cost"] == cost
    assert order["status"] == "pending"

    me = await client.get(f"{API}/auth/me", headers=headers)
    assert me.status_code == 200
    assert me.json()["points"] == before - cost

    orders = await client.get(f"{API}/mall/orders", headers=headers)
    assert orders.status_code == 200, orders.text
    assert any(row["id"] == order["id"] for row in orders.json()["items"])

    ledger = await client.get(f"{API}/points/ledger", headers=headers)
    assert ledger.status_code == 200, ledger.text
    assert any(
        row["title"] == f"兑换：{notebook['title']}" and row["delta"] == -cost
        for row in ledger.json()["items"]
    )


async def test_teacher_word_set_and_empty_homework_rejected(client: AsyncClient) -> None:
    teacher = await login(client, "2001")
    headers = auth_headers(teacher["access_token"])
    listed = await client.get(f"{API}/teacher/word-sets", headers=headers)
    assert listed.status_code == 200, listed.text
    assert any(row["title"] == "日常口语小词本" for row in listed.json())

    created = await client.post(
        f"{API}/teacher/word-sets",
        headers=headers,
        json={"title": "pytest-word-set", "subtitle": "验收"},
    )
    assert created.status_code == 201, created.text
    set_id = created.json()["id"]
    assert created.json()["title"] == "pytest-word-set"

    empty_hw = await client.post(
        f"{API}/teacher/homework",
        headers=headers,
        json={"title": "pytest-empty-recipients", "words": [{"en": "cat", "zh": "猫"}]},
    )
    assert empty_hw.status_code == 422, empty_hw.text
    assert "请至少选择一名学生" in empty_hw.text

    deleted = await client.delete(f"{API}/teacher/word-sets/{set_id}", headers=headers)
    assert deleted.status_code == 204, deleted.text


async def test_games_practice_and_cloud_ai_fail_closed_when_unconfigured(
    client: AsyncClient,
) -> None:
    student = await login(client, "1001")
    headers = auth_headers(student["access_token"])

    games = await client.get(f"{API}/games", headers=headers)
    assert games.status_code == 200, games.text
    titles = {row["title"] for row in games.json()}
    assert "Matchy 对对碰" in titles
    assert "星词突击" in titles

    catalog = await client.get(f"{API}/practice/catalog", headers=headers)
    assert catalog.status_code == 200, catalog.text
    body = catalog.json()
    assert isinstance(body.get("categories"), list), body
    assert isinstance(body.get("topics"), list), body
    assert isinstance(body.get("scenes"), list), body
    assert body["categories"], "陪练目录分类不能为空"
    assert body["topics"], "陪练话题不能为空"
    assert body["scenes"], "陪练场景不能为空"
    assert any(row.get("name") == "兴趣爱好" for row in body["categories"])
    assert any(row.get("title") == "业余爱好" for row in body["topics"])

    ai_status = await client.get(f"{API}/ai/status", headers=headers)
    assert ai_status.status_code == 200, ai_status.text
    speech_status = await client.get(f"{API}/speech/status", headers=headers)
    assert speech_status.status_code == 200, speech_status.text

    if not ai_status.json().get("configured"):
        chat = await client.post(
            f"{API}/ai/chat",
            headers=headers,
            json={"messages": [{"role": "user", "content": "hello"}]},
        )
        assert chat.status_code == 503, chat.text

    if not speech_status.json().get("tts_configured"):
        tts = await client.post(
            f"{API}/speech/tts",
            headers=headers,
            json={"text": "hello"},
        )
        assert tts.status_code == 503, tts.text


async def test_feedback_submit_visible_to_admin(client: AsyncClient) -> None:
    student = await login(client, "1001")
    admin = await login(client, "admin", password="test-only-pass")
    created = await client.post(
        f"{API}/feedback",
        headers=auth_headers(student["access_token"]),
        json={"content": "pytest-feedback-delivery"},
    )
    assert created.status_code == 201, created.text
    listed = await client.get(
        f"{API}/admin/feedback",
        headers=auth_headers(admin["access_token"]),
    )
    assert listed.status_code == 200, listed.text
    assert any(row["content"] == "pytest-feedback-delivery" for row in listed.json())


async def test_demo_student_points_match_ledger_sum(client: AsyncClient) -> None:
    student = await login(client, "1001")
    headers = auth_headers(student["access_token"])
    me = await client.get(f"{API}/auth/me", headers=headers)
    assert me.status_code == 200
    ledger = await client.get(f"{API}/points/ledger", headers=headers, params={"limit": 50})
    assert ledger.status_code == 200, ledger.text
    items = ledger.json()["items"]
    assert items, "种子学生应有积分流水"
    ledger_sum = sum(int(row["delta"]) for row in items)
    assert me.json()["points"] == ledger_sum, (
        f"积分余额 {me.json()['points']} 与流水合计 {ledger_sum} 不一致: {items}"
    )


async def test_change_password_wrong_old_password(client: AsyncClient) -> None:
    student = await login(client, "1001")
    resp = await client.post(
        f"{API}/auth/change-password",
        headers=auth_headers(student["access_token"]),
        json={"old_password": "wrong-old", "new_password": "654321"},
    )
    assert resp.status_code == 400, resp.text
    still = await client.get(f"{API}/auth/me", headers=auth_headers(student["access_token"]))
    assert still.status_code == 200
