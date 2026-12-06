from __future__ import annotations

from pathlib import Path

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core import oss
from app.db.models import GameCatalog

# 与 App GameLobbyKind / demoGames.id 对齐；禁止运营删除，仅可下架。
_DEFAULT_GAMES = (
    ("match", "Matchy 对对碰", 10),
    ("blast", "星词突击", 20),
)

_COVER_CANDIDATES = {
    "match": (
        "match.jpg",
        "match.jpeg",
        "match.png",
        "match.webp",
    ),
    "blast": (
        "blast.jpg",
        "blast.jpeg",
        "blast.png",
        "blast.webp",
    ),
}


def _cover_search_dirs() -> list[Path]:
    here = Path(__file__).resolve()
    # server/app/db -> repo root
    root = here.parents[3]
    return [
        root / "app" / "assets" / "games",
        root / "server" / "seed_assets" / "games",
        Path.cwd() / "seed_assets" / "games",
    ]


def _find_cover_file(key: str) -> Path | None:
    names = _COVER_CANDIDATES.get(key, ())
    for folder in _cover_search_dirs():
        if not folder.is_dir():
            continue
        for name in names:
            path = folder / name
            if path.is_file() and path.stat().st_size > 0:
                return path
    return None


def _content_type(path: Path) -> str:
    suffix = path.suffix.lower()
    return {
        ".jpg": "image/jpeg",
        ".jpeg": "image/jpeg",
        ".png": "image/png",
        ".webp": "image/webp",
        ".gif": "image/gif",
    }.get(suffix, "application/octet-stream")


def _try_upload_default_cover(key: str) -> str | None:
    if not oss.is_configured():
        return None
    path = _find_cover_file(key)
    if path is None:
        return None
    try:
        data = path.read_bytes()
        if not data:
            return None
        object_key = oss.object_key("games", "covers", f"{key}_default{path.suffix.lower()}")
        oss.upload_bytes(object_key, data, content_type=_content_type(path))
        return object_key
    except Exception:
        return None


async def ensure_game_catalog_seed(session: AsyncSession) -> None:
    for key, title, sort_order in _DEFAULT_GAMES:
        exists = (
            await session.execute(select(GameCatalog).where(GameCatalog.key == key))
        ).scalar_one_or_none()
        if exists is None:
            cover_key = _try_upload_default_cover(key)
            session.add(
                GameCatalog(
                    key=key,
                    title=title,
                    cover_key=cover_key,
                    is_published=True,
                    sort_order=sort_order,
                )
            )
        elif not exists.cover_key:
            cover_key = _try_upload_default_cover(key)
            if cover_key:
                exists.cover_key = cover_key
    await session.commit()
