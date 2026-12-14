"""单机内存游戏房间枢纽：邀请 / 开局 / Matchy 完赛 / Blast 权威抢答。"""

from __future__ import annotations

import asyncio
import random
import secrets
import time
from dataclasses import dataclass, field
from typing import Any

from fastapi import WebSocket
from sqlalchemy import select

from app.api.routes.presence import effective_status
from app.db.models import PresenceStatus, User
from app.db.session import AsyncSessionLocal

MAX_MEMBERS = 4
BLAST_FIELD_SIZE = 4
BLAST_HIT = 5
BLAST_MISS = 2
BLAST_ROUND_SECONDS = 60
BLAST_INTRO_SECONDS = 3


@dataclass
class WsClient:
    user_id: int
    username: str
    nickname: str
    role: str
    avatar_id: str
    ws: WebSocket
    avatar_url: str | None = None
    room_id: str | None = None


@dataclass
class RoomMember:
    user_id: int
    nickname: str
    avatar_id: str
    is_host: bool
    seat_index: int
    avatar_url: str | None = None


@dataclass
class WordSnap:
    id: str
    en: str
    zh: str
    kind: str = "word"


@dataclass
class BlastActive:
    id: str
    en: str
    zh: str


@dataclass
class Room:
    id: str
    host_id: int
    game_key: str  # match | blast
    title: str
    word_set_title: str
    words: list[WordSnap]
    members: list[RoomMember | None] = field(
        default_factory=lambda: [None] * MAX_MEMBERS
    )
    status: str = "lobby"  # lobby | playing | finished | closed
    seed: int = 0
    blast_round_seconds: int = BLAST_ROUND_SECONDS
    # match
    match_results: dict[int, dict[str, Any]] = field(default_factory=dict)
    # blast
    blast_active: list[BlastActive] = field(default_factory=list)
    blast_prompt_id: str | None = None
    blast_scores: dict[int, dict[str, int]] = field(default_factory=dict)
    blast_ends_at: float | None = None
    blast_starts_at: float | None = None
    blast_spawn_seq: int = 0
    blast_pool: list[WordSnap] = field(default_factory=list)


class GameHub:
    def __init__(self) -> None:
        self._clients: dict[int, WsClient] = {}
        self._rooms: dict[str, Room] = {}
        self._lock = asyncio.Lock()
        self._blast_timers: dict[str, asyncio.Task] = {}

    # ---- connection ----

    async def connect(self, client: WsClient) -> None:
        async with self._lock:
            old = self._clients.get(client.user_id)
            # 重连时继承原房间归属，避免旧连接 finally 把新连接踢出房间
            if old is not None:
                client.room_id = old.room_id
                try:
                    await old.ws.close()
                except Exception:
                    pass
            self._clients[client.user_id] = client
        await self.send(
            client.user_id,
            {"type": "hello", "user_id": client.user_id, "nickname": client.nickname},
        )
        # 仍在房间里则补发快照，方便客户端对齐
        if client.room_id:
            room = self._rooms.get(client.room_id)
            if room is not None and self._find_member(room, client.user_id):
                await self.send(
                    client.user_id,
                    {"type": "room.state", "room": self._room_public(room)},
                )

    async def disconnect(self, user_id: int, ws: WebSocket | None = None) -> None:
        async with self._lock:
            client = self._clients.get(user_id)
            if client is None:
                return
            # 仅当断开的正是当前登记的 socket，才真正离线/退房
            if ws is not None and client.ws is not ws:
                return
            self._clients.pop(user_id, None)
            room_id = client.room_id
        if room_id:
            await self.handle(user_id, {"type": "room.leave", "room_id": room_id})

    def get_client(self, user_id: int) -> WsClient | None:
        return self._clients.get(user_id)

    async def send(self, user_id: int, payload: dict[str, Any]) -> None:
        client = self._clients.get(user_id)
        if client is None:
            return
        try:
            await client.ws.send_json(payload)
        except Exception:
            pass

    async def broadcast_room(self, room: Room, payload: dict[str, Any]) -> None:
        for m in room.members:
            if m is None:
                continue
            await self.send(m.user_id, payload)

    # ---- helpers ----

    def _room_public(self, room: Room) -> dict[str, Any]:
        members = []
        for m in room.members:
            if m is None:
                continue
            members.append(
                {
                    "user_id": m.user_id,
                    "nickname": m.nickname,
                    "avatar_id": m.avatar_id,
                    "avatar_url": m.avatar_url,
                    "is_host": m.is_host,
                    "seat_index": m.seat_index,
                }
            )
        return {
            "id": room.id,
            "host_id": room.host_id,
            "game_key": room.game_key,
            "title": room.title,
            "word_set_title": room.word_set_title,
            "status": room.status,
            "seed": room.seed,
            "words": [
                {"id": w.id, "en": w.en, "zh": w.zh, "kind": w.kind}
                for w in room.words
            ],
            "members": members,
            "blast_round_seconds": room.blast_round_seconds,
        }

    def _blast_state(self, room: Room) -> dict[str, Any]:
        prompt = next(
            (a for a in room.blast_active if a.id == room.blast_prompt_id), None
        )
        return {
            "type": "blast.state",
            "room_id": room.id,
            "starts_at": room.blast_starts_at,
            "ends_at": room.blast_ends_at,
            "prompt_zh": prompt.zh if prompt else "",
            "prompt_id": room.blast_prompt_id,
            "active": [
                {"id": a.id, "en": a.en, "zh": a.zh} for a in room.blast_active
            ],
            "scores": {
                str(uid): scores for uid, scores in room.blast_scores.items()
            },
        }

    def _find_member(
        self, room: Room, user_id: int
    ) -> tuple[int, RoomMember] | None:
        for i, m in enumerate(room.members):
            if m is not None and m.user_id == user_id:
                return i, m
        return None

    def _empty_seat(self, room: Room) -> int | None:
        for i, m in enumerate(room.members):
            if m is None:
                return i
        return None

    # ---- dispatch ----

    async def handle(self, user_id: int, msg: dict[str, Any]) -> None:
        typ = str(msg.get("type") or "")
        if typ == "room.create":
            await self._room_create(user_id, msg)
        elif typ == "room.invite":
            await self._room_invite(user_id, msg)
        elif typ == "room.accept":
            await self._room_accept(user_id, msg)
        elif typ == "room.decline":
            await self._room_decline(user_id, msg)
        elif typ == "room.kick":
            await self._room_kick(user_id, msg)
        elif typ == "room.leave":
            await self._room_leave(user_id, msg)
        elif typ == "room.start":
            await self._room_start(user_id, msg)
        elif typ == "room.return_lobby":
            await self._room_return_lobby(user_id, msg)
        elif typ == "match.finish":
            await self._match_finish(user_id, msg)
        elif typ == "blast.shot":
            await self._blast_shot(user_id, msg)
        elif typ == "ping":
            await self.send(user_id, {"type": "pong"})
        else:
            await self.send(user_id, {"type": "error", "detail": f"未知事件: {typ}"})

    async def _room_create(self, user_id: int, msg: dict[str, Any]) -> None:
        client = self._clients.get(user_id)
        if client is None:
            return
        if client.room_id:
            await self.send(user_id, {"type": "error", "detail": "已在房间中"})
            return
        game_key = str(msg.get("game_key") or "").strip()
        if game_key not in {"match", "blast"}:
            await self.send(user_id, {"type": "error", "detail": "无效玩法"})
            return
        raw_words = msg.get("words") or []
        words: list[WordSnap] = []
        for i, w in enumerate(raw_words):
            if not isinstance(w, dict):
                continue
            en = str(w.get("en") or "").strip()
            zh = str(w.get("zh") or "").strip()
            if not en or not zh:
                continue
            wid = str(w.get("id") or f"w{i}_{en}")
            kind = str(w.get("kind") or "word").strip() or "word"
            words.append(WordSnap(id=wid, en=en, zh=zh, kind=kind))
        if game_key == "match" and len(words) < 6:
            await self.send(user_id, {"type": "error", "detail": "Matchy 至少需要 6 个词"})
            return
        if game_key == "blast" and len(words) < 8:
            await self.send(user_id, {"type": "error", "detail": "星词突击至少需要 8 个词"})
            return

        room_id = secrets.token_hex(4)
        member = RoomMember(
            user_id=user_id,
            nickname=client.nickname,
            avatar_id=client.avatar_id or "face_blue",
            avatar_url=client.avatar_url,
            is_host=True,
            seat_index=0,
        )
        room = Room(
            id=room_id,
            host_id=user_id,
            game_key=game_key,
            title=str(msg.get("title") or game_key),
            word_set_title=str(msg.get("word_set_title") or "词集"),
            words=words,
            seed=int(msg.get("seed") or random.randint(1, 2_000_000_000)),
            blast_round_seconds=int(
                msg.get("blast_round_seconds") or BLAST_ROUND_SECONDS
            ),
        )
        room.members[0] = member
        async with self._lock:
            self._rooms[room_id] = room
            client.room_id = room_id
        await self.send(
            user_id,
            {"type": "room.state", "room": self._room_public(room)},
        )

    async def _room_invite(self, user_id: int, msg: dict[str, Any]) -> None:
        room_id = str(msg.get("room_id") or "")
        target_id = int(msg.get("target_user_id") or 0)
        room = self._rooms.get(room_id)
        if room is None or room.status != "lobby":
            await self.send(user_id, {"type": "error", "detail": "房间不可用"})
            return
        if room.host_id != user_id:
            await self.send(user_id, {"type": "error", "detail": "仅房主可邀请"})
            return
        if self._empty_seat(room) is None:
            await self.send(user_id, {"type": "error", "detail": "房间已满"})
            return
        if self._find_member(room, target_id):
            await self.send(user_id, {"type": "error", "detail": "已在房间中"})
            return
        target = self._clients.get(target_id)
        if target is None:
            await self.send(user_id, {"type": "error", "detail": "对方不在线"})
            return
        if target.room_id:
            await self.send(user_id, {"type": "error", "detail": "对方正在游戏中"})
            return
        async with AsyncSessionLocal() as db:
            target_user = (
                await db.execute(select(User).where(User.id == target_id))
            ).scalar_one_or_none()
        if target_user is None:
            await self.send(user_id, {"type": "error", "detail": "对方不在线"})
            return
        presence = effective_status(target_user)
        if presence == PresenceStatus.studying:
            await self.send(user_id, {"type": "error", "detail": "对方正在学习中"})
            return
        if presence == PresenceStatus.gaming:
            await self.send(user_id, {"type": "error", "detail": "对方正在游戏中"})
            return
        if presence != PresenceStatus.idle:
            await self.send(user_id, {"type": "error", "detail": "对方不在线"})
            return
        host = self._find_member(room, user_id)
        await self.send(
            target_id,
            {
                "type": "room.invite",
                "room_id": room.id,
                "game_key": room.game_key,
                "title": room.title,
                "word_set_title": room.word_set_title,
                "from_user_id": user_id,
                "from_nickname": host[1].nickname if host else "房主",
            },
        )
        await self.send(
            user_id,
            {
                "type": "room.invite_sent",
                "room_id": room.id,
                "target_user_id": target_id,
            },
        )

    async def _room_accept(self, user_id: int, msg: dict[str, Any]) -> None:
        client = self._clients.get(user_id)
        if client is None:
            return
        room_id = str(msg.get("room_id") or "")
        room = self._rooms.get(room_id)
        if room is None or room.status != "lobby":
            await self.send(user_id, {"type": "error", "detail": "邀请已失效"})
            return
        if client.room_id:
            await self.send(user_id, {"type": "error", "detail": "已在房间中"})
            return
        seat = self._empty_seat(room)
        if seat is None:
            await self.send(user_id, {"type": "error", "detail": "房间已满"})
            return
        member = RoomMember(
            user_id=user_id,
            nickname=client.nickname,
            avatar_id=client.avatar_id or "face_blue",
            avatar_url=client.avatar_url,
            is_host=False,
            seat_index=seat,
        )
        room.members[seat] = member
        client.room_id = room_id
        await self.broadcast_room(
            room, {"type": "room.state", "room": self._room_public(room)}
        )

    async def _room_decline(self, user_id: int, msg: dict[str, Any]) -> None:
        room_id = str(msg.get("room_id") or "")
        room = self._rooms.get(room_id)
        if room is None:
            return
        await self.send(
            room.host_id,
            {
                "type": "room.declined",
                "room_id": room_id,
                "user_id": user_id,
                "nickname": (self._clients.get(user_id).nickname
                             if self._clients.get(user_id)
                             else str(user_id)),
            },
        )

    async def _room_kick(self, user_id: int, msg: dict[str, Any]) -> None:
        room_id = str(msg.get("room_id") or "")
        target_id = int(msg.get("target_user_id") or 0)
        room = self._rooms.get(room_id)
        if room is None or room.status != "lobby":
            await self.send(user_id, {"type": "error", "detail": "房间不可用"})
            return
        if room.host_id != user_id:
            await self.send(user_id, {"type": "error", "detail": "仅房主可踢人"})
            return
        if target_id == room.host_id:
            await self.send(user_id, {"type": "error", "detail": "不能踢房主"})
            return
        found = self._find_member(room, target_id)
        if not found:
            return
        idx, _ = found
        room.members[idx] = None
        target = self._clients.get(target_id)
        if target and target.room_id == room_id:
            target.room_id = None
        await self.send(
            target_id,
            {"type": "room.kicked", "room_id": room_id},
        )
        await self.broadcast_room(
            room, {"type": "room.state", "room": self._room_public(room)}
        )

    async def _room_leave(self, user_id: int, msg: dict[str, Any]) -> None:
        room_id = str(msg.get("room_id") or "")
        room = self._rooms.get(room_id)
        client = self._clients.get(user_id)
        if client and client.room_id == room_id:
            client.room_id = None
        if room is None:
            return
        if room.host_id == user_id:
            await self._dissolve(room, reason="host_left")
            return
        found = self._find_member(room, user_id)
        if found:
            room.members[found[0]] = None
            await self.broadcast_room(
                room, {"type": "room.state", "room": self._room_public(room)}
            )
            # 有人中途离开后，重新判定 Match 是否可以完赛
            if room.game_key == "match" and room.status == "playing":
                await self._maybe_finish_match(room)

    async def _dissolve(self, room: Room, *, reason: str) -> None:
        self._cancel_blast_timer(room.id)
        for m in room.members:
            if m is None:
                continue
            c = self._clients.get(m.user_id)
            if c and c.room_id == room.id:
                c.room_id = None
            await self.send(
                m.user_id,
                {"type": "room.closed", "room_id": room.id, "reason": reason},
            )
        self._rooms.pop(room.id, None)

    def _reset_round_state(self, room: Room) -> None:
        """清掉上一局进行中/已结束的局内状态，便于回大厅或再开一局。"""
        self._cancel_blast_timer(room.id)
        room.match_results = {}
        room.blast_active = []
        room.blast_prompt_id = None
        room.blast_scores = {}
        room.blast_ends_at = None
        room.blast_starts_at = None
        room.blast_spawn_seq = 0
        room.blast_pool = []

    async def _room_return_lobby(self, user_id: int, msg: dict[str, Any]) -> None:
        room_id = str(msg.get("room_id") or "")
        room = self._rooms.get(room_id)
        if room is None:
            return
        if room.host_id != user_id:
            await self.send(user_id, {"type": "error", "detail": "仅房主可回大厅"})
            return
        if not self._find_member(room, user_id):
            return
        # 对局进行中禁止整桌回大厅，避免队友被清局卡死
        if room.status == "lobby":
            return
        if room.status == "playing":
            await self.send(
                user_id, {"type": "error", "detail": "对局进行中，请先结束或再开一局"}
            )
            return
        self._reset_round_state(room)
        room.status = "lobby"
        await self.broadcast_room(
            room, {"type": "room.state", "room": self._room_public(room)}
        )

    async def _room_start(self, user_id: int, msg: dict[str, Any]) -> None:
        room_id = str(msg.get("room_id") or "")
        room = self._rooms.get(room_id)
        # lobby / finished / playing 都可开局：支持「再来一局」与中途退出后再开始
        if room is None or room.status not in {"lobby", "finished", "playing"}:
            await self.send(user_id, {"type": "error", "detail": "房间不可用"})
            return
        if room.host_id != user_id:
            await self.send(user_id, {"type": "error", "detail": "仅房主可开局"})
            return
        self._reset_round_state(room)
        room.status = "playing"
        room.seed = random.randint(1, 2_000_000_000)
        payload: dict[str, Any] = {
            "type": "room.start",
            "room": self._room_public(room),
        }
        if room.game_key == "match":
            room.match_results = {}
        elif room.game_key == "blast":
            self._init_blast(room)
            payload["blast"] = self._blast_state(room)
            self._schedule_blast_end(room)
        await self.broadcast_room(room, payload)

    # ---- match ----

    async def _match_finish(self, user_id: int, msg: dict[str, Any]) -> None:
        room_id = str(msg.get("room_id") or "")
        room = self._rooms.get(room_id)
        if room is None or room.game_key != "match" or room.status != "playing":
            return
        if not self._find_member(room, user_id):
            return
        elapsed_ms = max(0, int(msg.get("elapsed_ms") or 0))
        moves = max(0, int(msg.get("moves") or 0))
        room.match_results[user_id] = {
            "user_id": user_id,
            "elapsed_ms": elapsed_ms,
            "moves": moves,
        }
        await self.broadcast_room(
            room,
            {
                "type": "match.progress",
                "room_id": room.id,
                "finished_user_ids": list(room.match_results.keys()),
                "results": list(room.match_results.values()),
            },
        )
        await self._maybe_finish_match(room)

    async def _maybe_finish_match(self, room: Room) -> None:
        if room.game_key != "match" or room.status != "playing":
            return
        active_ids = {m.user_id for m in room.members if m is not None}
        if not active_ids:
            return
        if active_ids.issubset(room.match_results.keys()):
            await self._finish_match(room)

    async def _finish_match(self, room: Room) -> None:
        room.status = "finished"
        ranking = sorted(
            room.match_results.values(),
            key=lambda r: (r["elapsed_ms"], r["moves"], r["user_id"]),
        )
        named = []
        for i, row in enumerate(ranking):
            member = self._find_member(room, row["user_id"])
            named.append(
                {
                    **row,
                    "rank": i + 1,
                    "nickname": member[1].nickname if member else str(row["user_id"]),
                    "avatar_id": member[1].avatar_id if member else "face_blue",
                    "avatar_url": member[1].avatar_url if member else None,
                }
            )
        await self.broadcast_room(
            room,
            {
                "type": "room.result",
                "room_id": room.id,
                "game_key": "match",
                "results": named,
                "room": self._room_public(room),
            },
        )

    # ---- blast ----

    def _init_blast(self, room: Room) -> None:
        room.blast_pool = list(room.words)
        room.blast_scores = {
            m.user_id: {"points": 0, "hits": 0, "misses": 0}
            for m in room.members
            if m is not None
        }
        # 与客户端 3 秒开局倒计时对齐，倒计时期间不计时、不接受射击
        now = time.time()
        room.blast_starts_at = now + BLAST_INTRO_SECONDS
        room.blast_ends_at = room.blast_starts_at + max(10, room.blast_round_seconds)
        room.blast_active = []
        room.blast_spawn_seq = 0
        rnd = random.Random(room.seed)
        pool = list(room.blast_pool)
        rnd.shuffle(pool)
        for w in pool[:BLAST_FIELD_SIZE]:
            room.blast_spawn_seq += 1
            room.blast_active.append(
                BlastActive(
                    id=f"{room.id}_{room.blast_spawn_seq}",
                    en=w.en,
                    zh=w.zh,
                )
            )
        if room.blast_active:
            prompt = rnd.choice(room.blast_active)
            room.blast_prompt_id = prompt.id
        else:
            room.blast_prompt_id = None

    def _cancel_blast_timer(self, room_id: str) -> None:
        task = self._blast_timers.pop(room_id, None)
        if task and not task.done():
            task.cancel()

    def _schedule_blast_end(self, room: Room) -> None:
        self._cancel_blast_timer(room.id)

        async def _wait() -> None:
            delay = max(0.0, (room.blast_ends_at or time.time()) - time.time())
            try:
                await asyncio.sleep(delay)
            except asyncio.CancelledError:
                return
            await self._finish_blast(room.id)

        self._blast_timers[room.id] = asyncio.create_task(_wait())

    async def _blast_shot(self, user_id: int, msg: dict[str, Any]) -> None:
        room_id = str(msg.get("room_id") or "")
        word_id = str(msg.get("word_id") or "")
        room = self._rooms.get(room_id)
        if room is None or room.game_key != "blast" or room.status != "playing":
            return
        if not self._find_member(room, user_id):
            return
        now = time.time()
        if room.blast_starts_at and now < room.blast_starts_at:
            return
        if room.blast_ends_at and now >= room.blast_ends_at:
            await self._finish_blast(room.id)
            return
        score = room.blast_scores.setdefault(
            user_id, {"points": 0, "hits": 0, "misses": 0}
        )
        target = next((a for a in room.blast_active if a.id == word_id), None)
        if target is None:
            # 多半是别人先点中正确答案，目标已被清掉——给射击者明确反馈
            await self.send(
                user_id,
                {
                    "type": "blast.shot_reject",
                    "room_id": room.id,
                    "word_id": word_id,
                    "reason": "taken",
                },
            )
            return
        if word_id == room.blast_prompt_id:
            score["points"] += BLAST_HIT
            score["hits"] += 1
            room.blast_active = [a for a in room.blast_active if a.id != word_id]
            # 补一个新词
            rnd = random.Random(room.seed ^ room.blast_spawn_seq ^ int(time.time()))
            candidates = [w for w in room.blast_pool if w.en not in {a.en for a in room.blast_active}]
            if not candidates:
                candidates = list(room.blast_pool)
            if candidates:
                pick = rnd.choice(candidates)
                room.blast_spawn_seq += 1
                room.blast_active.append(
                    BlastActive(
                        id=f"{room.id}_{room.blast_spawn_seq}",
                        en=pick.en,
                        zh=pick.zh,
                    )
                )
            if room.blast_active:
                room.blast_prompt_id = rnd.choice(room.blast_active).id
            else:
                room.blast_prompt_id = None
            await self.broadcast_room(
                room,
                {
                    **self._blast_state(room),
                    "last_shot": {
                        "user_id": user_id,
                        "word_id": word_id,
                        "correct": True,
                        "delta": BLAST_HIT,
                    },
                },
            )
        else:
            score["points"] -= BLAST_MISS
            score["misses"] += 1
            await self.broadcast_room(
                room,
                {
                    **self._blast_state(room),
                    "last_shot": {
                        "user_id": user_id,
                        "word_id": word_id,
                        "correct": False,
                        "delta": -BLAST_MISS,
                    },
                },
            )

    async def _finish_blast(self, room_id: str) -> None:
        room = self._rooms.get(room_id)
        if room is None or room.status != "playing" or room.game_key != "blast":
            return
        room.status = "finished"
        self._cancel_blast_timer(room_id)
        ranking = sorted(
            (
                {
                    "user_id": uid,
                    "points": s.get("points", 0),
                    "hits": s.get("hits", 0),
                    "misses": s.get("misses", 0),
                }
                for uid, s in room.blast_scores.items()
            ),
            key=lambda r: (-r["points"], -r["hits"], r["user_id"]),
        )
        named = []
        for i, row in enumerate(ranking):
            member = self._find_member(room, row["user_id"])
            named.append(
                {
                    **row,
                    "rank": i + 1,
                    "nickname": member[1].nickname if member else str(row["user_id"]),
                    "avatar_id": member[1].avatar_id if member else "face_blue",
                    "avatar_url": member[1].avatar_url if member else None,
                }
            )
        await self.broadcast_room(
            room,
            {
                "type": "room.result",
                "room_id": room.id,
                "game_key": "blast",
                "results": named,
                "room": self._room_public(room),
            },
        )


game_hub = GameHub()
