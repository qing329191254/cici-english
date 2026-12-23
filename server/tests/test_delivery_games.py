"""游戏 WebSocket：鉴权、房间、开局、计分、结算、离房。"""

from __future__ import annotations

import json
import socket
import threading
import time
import uuid
from typing import Any

import httpx
import pytest
import uvicorn
import websockets
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from app.main import app
from app.services.game_hub import BLAST_HIT, BLAST_INTRO_SECONDS, BLAST_MISS, game_hub
from tests.helpers import API, BLAST_WORDS, MATCH_WORDS, auth_headers


def _login(tc: TestClient, username: str, password: str = "123456") -> dict[str, Any]:
    resp = tc.post(f"{API}/auth/login", json={"username": username, "password": password})
    assert resp.status_code == 200, resp.text
    return resp.json()


def _create_student(tc: TestClient, nickname: str) -> dict[str, Any]:
    admin = _login(tc, "admin", "test-only-pass")
    username = f"1996{uuid.uuid4().hex[:8]}"
    created = tc.post(
        f"{API}/admin/users",
        headers=auth_headers(admin["access_token"]),
        json={
            "username": username,
            "password": "123456",
            "role": "student",
            "nickname": nickname,
        },
    )
    assert created.status_code == 201, created.text
    session = _login(tc, username)
    session["id"] = created.json()["id"]
    session["username"] = username
    beat = tc.post(
        f"{API}/presence/heartbeat",
        headers=auth_headers(session["access_token"]),
        json={"status": "idle"},
    )
    assert beat.status_code == 200, beat.text
    return session


def _recv_timeout(ws, timeout: float) -> dict[str, Any] | None:
    future = ws.portal.start_task_soon(ws._send_rx.receive)
    try:
        message = future.result(timeout)
    except TimeoutError:
        future.cancel()
        return None
    ws._raise_on_close(message)
    return json.loads(message["text"])


def _recv_until(
    ws,
    wanted: set[str],
    *,
    limit: int = 24,
    timeout: float = 12,
) -> dict[str, Any]:
    seen: list[dict[str, Any]] = []
    deadline = time.time() + timeout
    while len(seen) < limit and time.time() < deadline:
        msg = _recv_timeout(ws, max(0.1, deadline - time.time()))
        if msg is None:
            break
        seen.append(msg)
        if msg.get("type") in wanted:
            return msg
    raise AssertionError(f"未收到 {wanted}，已收到: {seen}")


def _free_port() -> int:
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    port = int(sock.getsockname()[1])
    sock.close()
    return port


def _drain_hello(ws) -> dict[str, Any]:
    return _recv_until(ws, {"hello"})


@pytest.fixture
def tc() -> TestClient:
    with TestClient(app) as client:
        yield client
    for task in list(game_hub._blast_timers.values()):
        task.cancel()
    game_hub._blast_timers.clear()
    game_hub._rooms.clear()
    game_hub._clients.clear()


def test_ws_rejects_missing_and_kicked_token(tc: TestClient) -> None:
    with pytest.raises((WebSocketDisconnect, Exception)):
        with tc.websocket_connect(f"{API}/ws/games"):
            pass

    student = _create_student(tc, "ws-kick-a")
    old = student["access_token"]
    _login(tc, student["username"])
    with pytest.raises((WebSocketDisconnect, Exception)):
        with tc.websocket_connect(f"{API}/ws/games?token={old}") as ws:
            ws.receive_json()


def test_ws_rejects_disabled_user(tc: TestClient) -> None:
    student = _create_student(tc, "ws-disabled")
    admin = _login(tc, "admin", "test-only-pass")
    disabled = tc.patch(
        f"{API}/admin/users/{student['id']}",
        headers=auth_headers(admin["access_token"]),
        json={"is_active": False},
    )
    assert disabled.status_code == 200, disabled.text
    with pytest.raises((WebSocketDisconnect, Exception)):
        with tc.websocket_connect(
            f"{API}/ws/games?token={student['access_token']}"
        ) as ws:
            ws.receive_json()


def test_match_room_invite_start_settle_and_points_unchanged(tc: TestClient) -> None:
    host = _create_student(tc, "ws-match-host")
    guest = _create_student(tc, "ws-match-guest")
    host_points = tc.get(
        f"{API}/auth/me", headers=auth_headers(host["access_token"])
    ).json()["points"]

    with tc.websocket_connect(f"{API}/ws/games?token={host['access_token']}") as host_ws:
        _drain_hello(host_ws)
        host_ws.send_json(
            {
                "type": "room.create",
                "game_key": "match",
                "title": "pytest-match",
                "word_set_title": "验收词集",
                "words": MATCH_WORDS,
            }
        )
        created = _recv_until(host_ws, {"room.state", "error"})
        assert created["type"] == "room.state", created
        room_id = created["room"]["id"]
        assert created["room"]["status"] == "lobby"
        assert created["room"]["host_id"] == host["id"]

        with tc.websocket_connect(
            f"{API}/ws/games?token={guest['access_token']}"
        ) as guest_ws:
            _drain_hello(guest_ws)
            host_ws.send_json(
                {
                    "type": "room.invite",
                    "room_id": room_id,
                    "target_user_id": guest["id"],
                }
            )
            invite = _recv_until(guest_ws, {"room.invite", "error"})
            assert invite["type"] == "room.invite", invite
            assert invite["room_id"] == room_id
            sent = _recv_until(host_ws, {"room.invite_sent", "error"})
            assert sent["type"] == "room.invite_sent"

            guest_ws.send_json({"type": "room.accept", "room_id": room_id})
            host_state = _recv_until(host_ws, {"room.state"})
            guest_state = _recv_until(guest_ws, {"room.state"})
            assert len(host_state["room"]["members"]) == 2
            assert len(guest_state["room"]["members"]) == 2

            guest_ws.send_json({"type": "room.start", "room_id": room_id})
            denied = _recv_until(guest_ws, {"error", "room.start"})
            assert denied["type"] == "error"
            assert "仅房主可开局" in denied["detail"]

            host_ws.send_json({"type": "room.start", "room_id": room_id})
            host_start = _recv_until(host_ws, {"room.start"})
            guest_start = _recv_until(guest_ws, {"room.start"})
            assert host_start["room"]["status"] == "playing"
            assert guest_start["room"]["seed"] == host_start["room"]["seed"]

            host_ws.send_json(
                {
                    "type": "match.finish",
                    "room_id": room_id,
                    "elapsed_ms": 12000,
                    "moves": 18,
                }
            )
            progress_host = _recv_until(host_ws, {"match.progress"})
            progress_guest = _recv_until(guest_ws, {"match.progress"})
            assert host["id"] in progress_host["finished_user_ids"]
            assert progress_guest["finished_user_ids"] == progress_host["finished_user_ids"]

            guest_ws.send_json(
                {
                    "type": "match.finish",
                    "room_id": room_id,
                    "elapsed_ms": 8000,
                    "moves": 16,
                }
            )
            host_result = _recv_until(host_ws, {"room.result"})
            guest_result = _recv_until(guest_ws, {"room.result"})
            assert host_result["game_key"] == "match"
            ranks = {row["user_id"]: row["rank"] for row in host_result["results"]}
            assert ranks[guest["id"]] == 1
            assert ranks[host["id"]] == 2
            assert guest_result["results"][0]["user_id"] == guest["id"]
            assert host_result["room"]["status"] == "finished"

    after = tc.get(f"{API}/auth/me", headers=auth_headers(host["access_token"])).json()
    assert after["points"] == host_points
    ledger = tc.get(
        f"{API}/points/ledger", headers=auth_headers(host["access_token"])
    ).json()
    assert all("游戏" not in row["title"] for row in ledger["items"])


def test_create_room_rejects_short_word_lists(tc: TestClient) -> None:
    host = _create_student(tc, "ws-short-words")
    with tc.websocket_connect(f"{API}/ws/games?token={host['access_token']}") as ws:
        _drain_hello(ws)
        ws.send_json(
            {
                "type": "room.create",
                "game_key": "match",
                "words": MATCH_WORDS[:5],
            }
        )
        err = _recv_until(ws, {"error", "room.state"})
        assert err["type"] == "error"
        assert "至少需要 6 个词" in err["detail"]

        ws.send_json(
            {
                "type": "room.create",
                "game_key": "blast",
                "words": BLAST_WORDS[:7],
            }
        )
        err2 = _recv_until(ws, {"error", "room.state"})
        assert err2["type"] == "error"
        assert "至少需要 8 个词" in err2["detail"]


def test_invite_offline_busy_and_host_leave_dissolves(tc: TestClient) -> None:
    host = _create_student(tc, "ws-invite-host")
    offline = _create_student(tc, "ws-invite-offline")
    busy = _create_student(tc, "ws-invite-busy")
    guest = _create_student(tc, "ws-invite-guest")

    with tc.websocket_connect(f"{API}/ws/games?token={host['access_token']}") as host_ws:
        _drain_hello(host_ws)
        host_ws.send_json(
            {
                "type": "room.create",
                "game_key": "match",
                "words": MATCH_WORDS,
                "title": "invite-rules",
            }
        )
        room_id = _recv_until(host_ws, {"room.state"})["room"]["id"]

        host_ws.send_json(
            {
                "type": "room.invite",
                "room_id": room_id,
                "target_user_id": offline["id"],
            }
        )
        offline_err = _recv_until(host_ws, {"error"})
        assert "对方不在线" in offline_err["detail"]

        with tc.websocket_connect(
            f"{API}/ws/games?token={busy['access_token']}"
        ) as busy_ws:
            _drain_hello(busy_ws)
            busy_ws.send_json(
                {
                    "type": "room.create",
                    "game_key": "match",
                    "words": MATCH_WORDS,
                    "title": "busy-room",
                }
            )
            _recv_until(busy_ws, {"room.state"})
            host_ws.send_json(
                {
                    "type": "room.invite",
                    "room_id": room_id,
                    "target_user_id": busy["id"],
                }
            )
            busy_err = _recv_until(host_ws, {"error"})
            assert "对方正在游戏中" in busy_err["detail"]

        with tc.websocket_connect(
            f"{API}/ws/games?token={guest['access_token']}"
        ) as guest_ws:
            _drain_hello(guest_ws)
            host_ws.send_json(
                {
                    "type": "room.invite",
                    "room_id": room_id,
                    "target_user_id": guest["id"],
                }
            )
            _recv_until(guest_ws, {"room.invite"})
            _recv_until(host_ws, {"room.invite_sent"})
            guest_ws.send_json({"type": "room.accept", "room_id": room_id})
            _recv_until(host_ws, {"room.state"})
            _recv_until(guest_ws, {"room.state"})
            host_ws.send_json({"type": "room.leave", "room_id": room_id})
            closed = _recv_until(guest_ws, {"room.closed"})
            assert closed["reason"] == "host_left"


def test_blast_scoring_first_hit_and_timer_settle(tc: TestClient) -> None:
    host = _create_student(tc, "ws-blast-host")
    guest = _create_student(tc, "ws-blast-guest")
    with tc.websocket_connect(f"{API}/ws/games?token={host['access_token']}") as host_ws:
        _drain_hello(host_ws)
        host_ws.send_json(
            {
                "type": "room.create",
                "game_key": "blast",
                "title": "pytest-blast",
                "words": BLAST_WORDS,
                "blast_round_seconds": 10,
            }
        )
        room = _recv_until(host_ws, {"room.state"})["room"]
        room_id = room["id"]

        with tc.websocket_connect(
            f"{API}/ws/games?token={guest['access_token']}"
        ) as guest_ws:
            _drain_hello(guest_ws)
            host_ws.send_json(
                {
                    "type": "room.invite",
                    "room_id": room_id,
                    "target_user_id": guest["id"],
                }
            )
            _recv_until(guest_ws, {"room.invite"})
            _recv_until(host_ws, {"room.invite_sent"})
            guest_ws.send_json({"type": "room.accept", "room_id": room_id})
            _recv_until(host_ws, {"room.state"})
            _recv_until(guest_ws, {"room.state"})

            host_ws.send_json({"type": "room.start", "room_id": room_id})
            started = _recv_until(host_ws, {"room.start"})
            guest_started = _recv_until(guest_ws, {"room.start"})
            blast = started["blast"]
            prompt_id = blast["prompt_id"]
            wrong = next(item["id"] for item in blast["active"] if item["id"] != prompt_id)
            assert guest_started["blast"]["prompt_id"] == prompt_id

            host_ws.send_json(
                {"type": "blast.shot", "room_id": room_id, "word_id": prompt_id}
            )
            time.sleep(0.2)
            # 倒计时内射击被丢弃，分数保持 0
            assert game_hub._rooms[room_id].blast_scores[host["id"]]["points"] == 0

            time.sleep(BLAST_INTRO_SECONDS + 0.2)
            host_ws.send_json(
                {"type": "blast.shot", "room_id": room_id, "word_id": wrong}
            )
            miss = _recv_until(host_ws, {"blast.state"})
            _recv_until(guest_ws, {"blast.state"})
            assert miss["last_shot"]["correct"] is False
            assert miss["last_shot"]["delta"] == -BLAST_MISS
            assert miss["scores"][str(host["id"])]["points"] == -BLAST_MISS

            prompt_id = miss["prompt_id"]
            host_ws.send_json(
                {"type": "blast.shot", "room_id": room_id, "word_id": prompt_id}
            )
            hit = _recv_until(host_ws, {"blast.state"})
            _recv_until(guest_ws, {"blast.state"})
            assert hit["last_shot"]["correct"] is True
            assert hit["last_shot"]["delta"] == BLAST_HIT
            assert hit["scores"][str(host["id"])]["points"] == BLAST_HIT - BLAST_MISS
            assert hit["scores"][str(host["id"])]["hits"] == 1

            guest_ws.send_json(
                {"type": "blast.shot", "room_id": room_id, "word_id": prompt_id}
            )
            taken = _recv_until(guest_ws, {"blast.shot_reject", "blast.state"})
            assert taken["type"] == "blast.shot_reject", taken
            assert taken["reason"] == "taken"
            scores = game_hub._rooms[room_id].blast_scores
            assert scores[host["id"]]["hits"] == 1
            assert scores[guest["id"]]["hits"] == 0

            # TestClient 收不到计时任务的 broadcast；先证明倒计时把房间收成 finished
            wait_until = time.time() + 16
            while time.time() < wait_until:
                room_obj = game_hub._rooms.get(room_id)
                if room_obj is not None and room_obj.status == "finished":
                    break
                time.sleep(0.2)
            room_obj = game_hub._rooms.get(room_id)
            assert room_obj is not None
            assert room_obj.status == "finished"
            assert room_obj.blast_scores[host["id"]]["points"] == BLAST_HIT - BLAST_MISS
            assert room_obj.blast_scores[host["id"]]["hits"] == 1
            assert room_obj.blast_scores[guest["id"]]["hits"] == 0
            host_after = tc.get(
                f"{API}/auth/me", headers=auth_headers(host["access_token"])
            ).json()
            guest_after = tc.get(
                f"{API}/auth/me", headers=auth_headers(guest["access_token"])
            ).json()
            assert host_after["points"] == 0
            assert guest_after["points"] == 0


def test_blast_late_shot_settles_room_result_on_sockets(tc: TestClient) -> None:
    host = _create_student(tc, "ws-blast-late-host")
    guest = _create_student(tc, "ws-blast-late-guest")
    with tc.websocket_connect(f"{API}/ws/games?token={host['access_token']}") as host_ws:
        _drain_hello(host_ws)
        host_ws.send_json(
            {
                "type": "room.create",
                "game_key": "blast",
                "title": "pytest-blast-late",
                "words": BLAST_WORDS,
                "blast_round_seconds": 10,
            }
        )
        room_id = _recv_until(host_ws, {"room.state"})["room"]["id"]
        with tc.websocket_connect(
            f"{API}/ws/games?token={guest['access_token']}"
        ) as guest_ws:
            _drain_hello(guest_ws)
            host_ws.send_json(
                {
                    "type": "room.invite",
                    "room_id": room_id,
                    "target_user_id": guest["id"],
                }
            )
            _recv_until(guest_ws, {"room.invite"})
            _recv_until(host_ws, {"room.invite_sent"})
            guest_ws.send_json({"type": "room.accept", "room_id": room_id})
            _recv_until(host_ws, {"room.state"})
            _recv_until(guest_ws, {"room.state"})
            host_ws.send_json({"type": "room.start", "room_id": room_id})
            started = _recv_until(host_ws, {"room.start"})
            _recv_until(guest_ws, {"room.start"})
            time.sleep(BLAST_INTRO_SECONDS + 0.2)
            prompt_id = started["blast"]["prompt_id"]
            host_ws.send_json(
                {"type": "blast.shot", "room_id": room_id, "word_id": prompt_id}
            )
            hit = _recv_until(host_ws, {"blast.state"})
            _recv_until(guest_ws, {"blast.state"})
            assert hit["scores"][str(host["id"])]["points"] == BLAST_HIT

            # 取消计时，避免 TestClient 丢计时广播；到期射击走同一结算函数
            game_hub._cancel_blast_timer(room_id)
            ends_at = game_hub._rooms[room_id].blast_ends_at or time.time()
            while time.time() < ends_at + 0.05:
                time.sleep(0.1)
            assert game_hub._rooms[room_id].status == "playing"
            host_ws.send_json(
                {"type": "blast.shot", "room_id": room_id, "word_id": prompt_id}
            )
            host_result = _recv_until(host_ws, {"room.result"})
            guest_result = _recv_until(guest_ws, {"room.result"})
            assert host_result["game_key"] == "blast"
            assert guest_result["room"]["status"] == "finished"
            ranks = {row["user_id"]: row for row in host_result["results"]}
            assert ranks[host["id"]]["rank"] == 1
            assert ranks[host["id"]]["points"] == BLAST_HIT
            assert ranks[guest["id"]]["rank"] == 2
            assert guest_result["results"][0]["user_id"] == host["id"]


def _http_create_student(base: str, nickname: str) -> dict[str, Any]:
    admin = httpx.post(
        f"{base}{API}/auth/login",
        json={"username": "admin", "password": "test-only-pass"},
        timeout=10,
    )
    assert admin.status_code == 200, admin.text
    token = admin.json()["access_token"]
    username = f"1996{uuid.uuid4().hex[:8]}"
    created = httpx.post(
        f"{base}{API}/admin/users",
        headers=auth_headers(token),
        json={
            "username": username,
            "password": "123456",
            "role": "student",
            "nickname": nickname,
        },
        timeout=10,
    )
    assert created.status_code == 201, created.text
    session = httpx.post(
        f"{base}{API}/auth/login",
        json={"username": username, "password": "123456"},
        timeout=10,
    )
    assert session.status_code == 200, session.text
    body = session.json()
    body["id"] = created.json()["id"]
    beat = httpx.post(
        f"{base}{API}/presence/heartbeat",
        headers=auth_headers(body["access_token"]),
        json={"status": "idle"},
        timeout=10,
    )
    assert beat.status_code == 200, beat.text
    return body


def test_blast_timer_broadcasts_result_on_real_websocket(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # Windows 上 httpx / websockets 会读系统代理，本机连 127.0.0.1 也被转发出去。
    monkeypatch.setenv("NO_PROXY", "127.0.0.1,localhost")
    port = _free_port()
    base = f"http://127.0.0.1:{port}"
    config = uvicorn.Config(app, host="127.0.0.1", port=port, log_level="warning")
    server = uvicorn.Server(config)
    thread = threading.Thread(target=server.run, daemon=True)
    thread.start()
    try:
        ready = False
        for _ in range(50):
            try:
                health = httpx.get(f"{base}{API}/health", timeout=1)
                if health.status_code == 200:
                    ready = True
                    break
            except httpx.HTTPError:
                time.sleep(0.2)
        assert ready, "uvicorn 未就绪"
        host = _http_create_student(base, "ws-blast-uv-host")
        guest = _http_create_student(base, "ws-blast-uv-guest")

        async def _play() -> tuple[dict[str, Any], dict[str, Any]]:
            uri_host = f"ws://127.0.0.1:{port}{API}/ws/games?token={host['access_token']}"
            uri_guest = (
                f"ws://127.0.0.1:{port}{API}/ws/games?token={guest['access_token']}"
            )
            async with websockets.connect(uri_host) as host_ws, websockets.connect(
                uri_guest
            ) as guest_ws:

                async def recv_until(ws, wanted: set[str], timeout: float = 8):
                    deadline = time.time() + timeout
                    seen: list[str] = []
                    while time.time() < deadline:
                        raw = await asyncio_wait_recv(ws, deadline - time.time())
                        msg = json.loads(raw)
                        seen.append(str(msg.get("type")))
                        if msg.get("type") in wanted:
                            return msg
                    raise AssertionError(seen)

                async def asyncio_wait_recv(ws, timeout: float):
                    import asyncio

                    return await asyncio.wait_for(ws.recv(), timeout=max(0.1, timeout))

                await recv_until(host_ws, {"hello"})
                await recv_until(guest_ws, {"hello"})
                await host_ws.send(
                    json.dumps(
                        {
                            "type": "room.create",
                            "game_key": "blast",
                            "words": BLAST_WORDS,
                            "blast_round_seconds": 10,
                        }
                    )
                )
                room_id = (await recv_until(host_ws, {"room.state"}))["room"]["id"]
                await host_ws.send(
                    json.dumps(
                        {
                            "type": "room.invite",
                            "room_id": room_id,
                            "target_user_id": guest["id"],
                        }
                    )
                )
                await recv_until(guest_ws, {"room.invite"})
                await recv_until(host_ws, {"room.invite_sent"})
                await guest_ws.send(
                    json.dumps({"type": "room.accept", "room_id": room_id})
                )
                await recv_until(host_ws, {"room.state"})
                await recv_until(guest_ws, {"room.state"})
                await host_ws.send(
                    json.dumps({"type": "room.start", "room_id": room_id})
                )
                started = await recv_until(host_ws, {"room.start"})
                await recv_until(guest_ws, {"room.start"})
                import asyncio

                await asyncio.sleep(BLAST_INTRO_SECONDS + 0.2)
                prompt_id = started["blast"]["prompt_id"]
                await host_ws.send(
                    json.dumps(
                        {
                            "type": "blast.shot",
                            "room_id": room_id,
                            "word_id": prompt_id,
                        }
                    )
                )
                await recv_until(host_ws, {"blast.state"})
                await recv_until(guest_ws, {"blast.state"})
                host_result = await recv_until(host_ws, {"room.result"}, timeout=16)
                guest_result = await recv_until(guest_ws, {"room.result"}, timeout=8)
                return host_result, guest_result

        import asyncio

        host_result, guest_result = asyncio.run(_play())
        assert host_result["game_key"] == "blast"
        assert host_result["room"]["status"] == "finished"
        assert guest_result["results"][0]["user_id"] == host["id"]
        assert host_result["results"][0]["points"] == BLAST_HIT
        assert host_result["results"][0]["rank"] == 1
    finally:
        server.should_exit = True
        thread.join(timeout=10)


def test_non_host_leave_mid_match_lets_remaining_settle(tc: TestClient) -> None:
    host = _create_student(tc, "ws-leave-host")
    guest = _create_student(tc, "ws-leave-guest")
    with tc.websocket_connect(f"{API}/ws/games?token={host['access_token']}") as host_ws:
        _drain_hello(host_ws)
        host_ws.send_json(
            {"type": "room.create", "game_key": "match", "words": MATCH_WORDS}
        )
        room_id = _recv_until(host_ws, {"room.state"})["room"]["id"]
        with tc.websocket_connect(
            f"{API}/ws/games?token={guest['access_token']}"
        ) as guest_ws:
            _drain_hello(guest_ws)
            host_ws.send_json(
                {
                    "type": "room.invite",
                    "room_id": room_id,
                    "target_user_id": guest["id"],
                }
            )
            _recv_until(guest_ws, {"room.invite"})
            guest_ws.send_json({"type": "room.accept", "room_id": room_id})
            _recv_until(host_ws, {"room.state"})
            host_ws.send_json({"type": "room.start", "room_id": room_id})
            _recv_until(host_ws, {"room.start"})
            _recv_until(guest_ws, {"room.start"})
            guest_ws.send_json({"type": "room.leave", "room_id": room_id})
            left = _recv_until(host_ws, {"room.state"})
            assert all(m["user_id"] != guest["id"] for m in left["room"]["members"])
            host_ws.send_json(
                {
                    "type": "match.finish",
                    "room_id": room_id,
                    "elapsed_ms": 5000,
                    "moves": 12,
                }
            )
            result = _recv_until(host_ws, {"room.result", "match.progress"})
            if result["type"] == "match.progress":
                result = _recv_until(host_ws, {"room.result"})
            assert result["results"][0]["user_id"] == host["id"]
            assert result["room"]["status"] == "finished"


def test_host_kick_removes_guest_from_lobby(tc: TestClient) -> None:
    host = _create_student(tc, "ws-kick-host")
    guest = _create_student(tc, "ws-kick-guest")
    with tc.websocket_connect(f"{API}/ws/games?token={host['access_token']}") as host_ws:
        _drain_hello(host_ws)
        host_ws.send_json(
            {"type": "room.create", "game_key": "match", "words": MATCH_WORDS}
        )
        room_id = _recv_until(host_ws, {"room.state"})["room"]["id"]
        with tc.websocket_connect(
            f"{API}/ws/games?token={guest['access_token']}"
        ) as guest_ws:
            _drain_hello(guest_ws)
            host_ws.send_json(
                {
                    "type": "room.invite",
                    "room_id": room_id,
                    "target_user_id": guest["id"],
                }
            )
            _recv_until(guest_ws, {"room.invite"})
            guest_ws.send_json({"type": "room.accept", "room_id": room_id})
            _recv_until(host_ws, {"room.state"})
            _recv_until(guest_ws, {"room.state"})
            guest_ws.send_json(
                {
                    "type": "room.kick",
                    "room_id": room_id,
                    "target_user_id": host["id"],
                }
            )
            denied = _recv_until(guest_ws, {"error", "room.kicked"})
            assert denied["type"] == "error"
            assert "仅房主可踢人" in denied["detail"]
            host_ws.send_json(
                {
                    "type": "room.kick",
                    "room_id": room_id,
                    "target_user_id": guest["id"],
                }
            )
            kicked = _recv_until(guest_ws, {"room.kicked"})
            assert kicked["room_id"] == room_id
            state = _recv_until(host_ws, {"room.state"})
            assert [m["user_id"] for m in state["room"]["members"]] == [host["id"]]


def test_invite_studying_user_is_rejected(tc: TestClient) -> None:
    host = _create_student(tc, "ws-study-host")
    studying = _create_student(tc, "ws-study-target")
    beat = tc.post(
        f"{API}/presence/heartbeat",
        headers=auth_headers(studying["access_token"]),
        json={"status": "studying"},
    )
    assert beat.status_code == 200, beat.text
    with tc.websocket_connect(f"{API}/ws/games?token={host['access_token']}") as host_ws:
        _drain_hello(host_ws)
        host_ws.send_json(
            {"type": "room.create", "game_key": "match", "words": MATCH_WORDS}
        )
        room_id = _recv_until(host_ws, {"room.state"})["room"]["id"]
        with tc.websocket_connect(
            f"{API}/ws/games?token={studying['access_token']}"
        ) as study_ws:
            _drain_hello(study_ws)
            host_ws.send_json(
                {
                    "type": "room.invite",
                    "room_id": room_id,
                    "target_user_id": studying["id"],
                }
            )
            rejected = _recv_until(host_ws, {"error", "room.invite_sent"})
            assert rejected["type"] == "error", rejected
            assert "学习" in rejected["detail"]
            invite = _recv_timeout(study_ws, 1.5)
            assert invite is None or invite.get("type") != "room.invite"
