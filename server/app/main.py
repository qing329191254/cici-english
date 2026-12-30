from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.routes import (
    admin_users,
    ai,
    app_release,
    auth,
    feedback,
    game_ws,
    games,
    health,
    homework,
    legal,
    media,
    points_mall,
    practice,
    presence,
    speech,
    study,
    teacher_groups,
    textbooks,
    word_sets,
)
from app.core.config import require_production_secret, settings
from app.db.init_db import init_db


def _ensure_sqlite_dir() -> None:
    url = settings.database_url
    if url.startswith("sqlite"):
        # sqlite+aiosqlite:///./data/foo.db -> ./data/foo.db
        raw = url.split(":///", 1)[-1]
        path = Path(raw)
        if not path.is_absolute():
            path = Path.cwd() / path
        path.parent.mkdir(parents=True, exist_ok=True)


@asynccontextmanager
async def lifespan(_: FastAPI):
    require_production_secret()
    _ensure_sqlite_dir()
    await init_db()
    yield


app = FastAPI(title=settings.app_name, lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(health.router, prefix=settings.api_prefix)
app.include_router(app_release.router, prefix=settings.api_prefix)
app.include_router(app_release.admin_router, prefix=settings.api_prefix)
app.include_router(media.router, prefix=settings.api_prefix)
app.include_router(auth.router, prefix=settings.api_prefix)
app.include_router(admin_users.router, prefix=settings.api_prefix)
app.include_router(practice.router, prefix=settings.api_prefix)
app.include_router(practice.admin_router, prefix=settings.api_prefix)
app.include_router(games.router, prefix=settings.api_prefix)
app.include_router(games.admin_router, prefix=settings.api_prefix)
app.include_router(presence.router, prefix=settings.api_prefix)
app.include_router(game_ws.router, prefix=settings.api_prefix)
app.include_router(speech.router, prefix=settings.api_prefix)
app.include_router(ai.router, prefix=settings.api_prefix)
app.include_router(textbooks.router, prefix=settings.api_prefix)
app.include_router(textbooks.admin_router, prefix=settings.api_prefix)
app.include_router(word_sets.router, prefix=settings.api_prefix)
app.include_router(word_sets.admin_router, prefix=settings.api_prefix)
app.include_router(homework.teacher_router, prefix=settings.api_prefix)
app.include_router(homework.student_router, prefix=settings.api_prefix)
app.include_router(homework.teacher_reviews_router, prefix=settings.api_prefix)
app.include_router(homework.admin_router, prefix=settings.api_prefix)
app.include_router(points_mall.points_router, prefix=settings.api_prefix)
app.include_router(points_mall.mall_router, prefix=settings.api_prefix)
app.include_router(points_mall.teacher_router, prefix=settings.api_prefix)
app.include_router(teacher_groups.router, prefix=settings.api_prefix)
app.include_router(points_mall.admin_mall_router, prefix=settings.api_prefix)
app.include_router(points_mall.admin_points_router, prefix=settings.api_prefix)
app.include_router(feedback.router, prefix=settings.api_prefix)
app.include_router(feedback.admin_router, prefix=settings.api_prefix)
app.include_router(legal.admin_router, prefix=settings.api_prefix)
app.include_router(study.router, prefix=settings.api_prefix)


@app.get("/")
async def root():
    return {"message": settings.app_name, "docs": "/docs"}
