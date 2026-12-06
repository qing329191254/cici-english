"""用户头像：预设 id + OSS 自定义图签名 URL。"""

from __future__ import annotations

from app.core import oss
from app.db.models import User

_AVATARS = (
    "face_pink",
    "face_blue",
    "face_orange",
    "face_mint",
    "face_purple",
    "face_school",
)


def default_avatar_preset(user_id: int) -> str:
    return _AVATARS[user_id % len(_AVATARS)]


def resolve_avatar_preset(user: User) -> str:
    preset = (user.avatar_preset or "").strip()
    if preset:
        return preset
    return default_avatar_preset(user.id)


def signed_avatar_url(avatar_key: str | None) -> str | None:
    if not avatar_key:
        return None
    if not oss.is_configured():
        return None
    try:
        return oss.sign_url(avatar_key, expires=3600 * 24)
    except Exception:
        return None
