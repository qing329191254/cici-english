from __future__ import annotations

import json

from fastapi import APIRouter, WebSocket, WebSocketDisconnect
from sqlalchemy import select

from app.api.avatar_util import resolve_avatar_preset, signed_avatar_url
from app.core.security import decode_access_token
from app.db.models import User
from app.db.session import AsyncSessionLocal
from app.services.game_hub import WsClient, game_hub

router = APIRouter(tags=["games-ws"])


@router.websocket("/ws/games")
async def games_ws(websocket: WebSocket) -> None:
    token = websocket.query_params.get("token") or ""
    payload = decode_access_token(token)
    if payload is None:
        await websocket.close(code=4401)
        return
    username = payload.get("sub")
    if not username:
        await websocket.close(code=4401)
        return

    token_ver = int(payload.get("ver", 0) or 0)
    async with AsyncSessionLocal() as db:
        user = (
            await db.execute(select(User).where(User.username == username))
        ).scalar_one_or_none()
        if user is None or not user.is_active:
            await websocket.close(code=4403)
            return
        if token_ver != int(user.token_version or 0):
            await websocket.close(code=4401)
            return
        client = WsClient(
            user_id=user.id,
            username=user.username,
            nickname=(user.nickname or user.username).strip() or user.username,
            role=user.role.value,
            avatar_id=resolve_avatar_preset(user),
            avatar_url=signed_avatar_url(user.avatar_key),
            ws=websocket,
        )

    await websocket.accept()
    await game_hub.connect(client)
    try:
        while True:
            raw = await websocket.receive_text()
            try:
                msg = json.loads(raw)
            except json.JSONDecodeError:
                await game_hub.send(
                    client.user_id, {"type": "error", "detail": "无效 JSON"}
                )
                continue
            if not isinstance(msg, dict):
                continue
            await game_hub.handle(client.user_id, msg)
    except WebSocketDisconnect:
        pass
    finally:
        await game_hub.disconnect(client.user_id, websocket)
