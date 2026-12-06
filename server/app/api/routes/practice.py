from __future__ import annotations

import secrets

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, require_admin
from app.db.models import (
    PracticeCategory,
    PracticeScene,
    PracticeSettings,
    PracticeTopic,
    User,
)
from app.db.session import get_db
from app.schemas.practice import (
    PracticeCatalogOut,
    PracticeCategoryCreate,
    PracticeCategoryOut,
    PracticeCategoryUpdate,
    PracticeEntryOut,
    PracticeSceneCreate,
    PracticeSceneOut,
    PracticeSceneUpdate,
    PracticeSettingsOut,
    PracticeSettingsUpdate,
    PracticeTopicCreate,
    PracticeTopicOut,
    PracticeTopicUpdate,
)

router = APIRouter(tags=["practice"])


def _new_slug(prefix: str) -> str:
    return f"{prefix}_{secrets.token_hex(4)}"


def _topic_system_prompt(*, title: str, focus: str) -> str:
    topic = (focus or title or "this topic").strip()
    return (
        "You are an English coach for Chinese learners. "
        f'The practice topic title is "{title.strip()}". '
        f'Focus/situation (may be Chinese): "{topic}". '
        "Discuss this topic in simple spoken English. "
        "Ask short follow-ups. Keep content age-appropriate."
    )


def _scene_system_prompt(
    *,
    title: str,
    focus: str,
    ai_role: str,
    learner_role: str,
) -> str:
    situation = (focus or title or "this situation").strip()
    ai = (ai_role or "partner").strip()
    learner = (learner_role or "learner").strip()
    return (
        "You are an English speaking coach for Chinese learners. "
        f'Role-play as "{ai}" (name may be Chinese). '
        f'The learner plays "{learner}". '
        f'Situation (may be Chinese): "{situation}". '
        "Stay in character, speak English, keep turns short, "
        "and help the learner use useful phrases. Keep content age-appropriate."
    )


async def _ensure_unique_topic_slug(db: AsyncSession, slug: str) -> str:
    candidate = slug.strip() or _new_slug("topic")
    while True:
        exists = (
            await db.execute(select(PracticeTopic.id).where(PracticeTopic.slug == candidate))
        ).scalar_one_or_none()
        if exists is None:
            return candidate
        candidate = _new_slug("topic")


async def _ensure_unique_scene_slug(db: AsyncSession, slug: str) -> str:
    candidate = slug.strip() or _new_slug("scene")
    while True:
        exists = (
            await db.execute(select(PracticeScene.id).where(PracticeScene.slug == candidate))
        ).scalar_one_or_none()
        if exists is None:
            return candidate
        candidate = _new_slug("scene")


async def _get_settings(db: AsyncSession) -> PracticeSettings:
    row = (await db.execute(select(PracticeSettings).limit(1))).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=500, detail="练习配置未初始化")
    return row


def _settings_out(row: PracticeSettings) -> PracticeSettingsOut:
    return PracticeSettingsOut(
        global_system_prompt=row.global_system_prompt or "",
        free_talk=PracticeEntryOut(
            enabled=row.free_talk_enabled,
            title=row.free_talk_title or "自由对话",
            subtitle=row.free_talk_subtitle or "",
            system_prompt=row.free_talk_system_prompt or "",
        ),
        word_set_talk=PracticeEntryOut(
            enabled=row.word_set_talk_enabled,
            title=row.word_set_talk_title or "带着词集聊",
            subtitle=row.word_set_talk_subtitle or "",
            system_prompt=row.word_set_talk_system_prompt or "",
        ),
    )


def _category_out(row: PracticeCategory) -> PracticeCategoryOut:
    return PracticeCategoryOut(
        id=row.id,
        name=row.name,
        sort_order=row.sort_order,
        is_active=row.is_active,
    )


def _topic_out(row: PracticeTopic, category_name: str = "") -> PracticeTopicOut:
    return PracticeTopicOut(
        id=row.id,
        slug=row.slug,
        category_id=row.category_id,
        category_name=category_name,
        title=row.title,
        focus_en=row.focus_en or "",
        subtitle=row.subtitle or "",
        system_prompt=row.system_prompt or "",
        sort_order=row.sort_order,
        is_active=row.is_active,
    )


def _scene_out(row: PracticeScene) -> PracticeSceneOut:
    return PracticeSceneOut(
        id=row.id,
        slug=row.slug,
        title=row.title,
        focus_en=row.focus_en or "",
        ai_role=row.ai_role or "",
        learner_role=row.learner_role or "",
        ai_role_en=row.ai_role_en or "",
        learner_role_en=row.learner_role_en or "",
        system_prompt=row.system_prompt or "",
        sort_order=row.sort_order,
        is_active=row.is_active,
    )


@router.get("/practice/catalog", response_model=PracticeCatalogOut)
async def get_practice_catalog(
    _: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    settings = await _get_settings(db)
    cats = list(
        (
            await db.execute(
                select(PracticeCategory)
                .where(PracticeCategory.is_active.is_(True))
                .order_by(PracticeCategory.sort_order, PracticeCategory.id)
            )
        ).scalars()
    )
    cat_name = {c.id: c.name for c in cats}
    topics = list(
        (
            await db.execute(
                select(PracticeTopic)
                .where(PracticeTopic.is_active.is_(True))
                .order_by(PracticeTopic.sort_order, PracticeTopic.id)
            )
        ).scalars()
    )
    scenes = list(
        (
            await db.execute(
                select(PracticeScene)
                .where(PracticeScene.is_active.is_(True))
                .order_by(PracticeScene.sort_order, PracticeScene.id)
            )
        ).scalars()
    )
    return PracticeCatalogOut(
        settings=_settings_out(settings),
        categories=[_category_out(c) for c in cats],
        topics=[_topic_out(t, cat_name.get(t.category_id, "")) for t in topics],
        scenes=[_scene_out(s) for s in scenes],
    )


# ---- admin ----

admin_router = APIRouter(prefix="/admin/practice", tags=["admin-practice"])


@admin_router.get("/settings", response_model=PracticeSettingsOut)
async def admin_get_settings(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    return _settings_out(await _get_settings(db))


@admin_router.put("/settings", response_model=PracticeSettingsOut)
async def admin_update_settings(
    body: PracticeSettingsUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_settings(db)
    data = body.model_dump(exclude_unset=True)
    for key, value in data.items():
        setattr(row, key, value)
    await db.commit()
    await db.refresh(row)
    return _settings_out(row)


@admin_router.get("/categories", response_model=list[PracticeCategoryOut])
async def admin_list_categories(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    rows = list(
        (
            await db.execute(
                select(PracticeCategory).order_by(
                    PracticeCategory.sort_order, PracticeCategory.id
                )
            )
        ).scalars()
    )
    return [_category_out(r) for r in rows]


@admin_router.post(
    "/categories",
    response_model=PracticeCategoryOut,
    status_code=status.HTTP_201_CREATED,
)
async def admin_create_category(
    body: PracticeCategoryCreate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    name = body.name.strip()
    exists = (
        await db.execute(select(PracticeCategory).where(PracticeCategory.name == name))
    ).scalar_one_or_none()
    if exists is not None:
        raise HTTPException(status_code=400, detail="分类已存在")
    row = PracticeCategory(
        name=name, sort_order=body.sort_order, is_active=body.is_active
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return _category_out(row)


@admin_router.patch("/categories/{category_id}", response_model=PracticeCategoryOut)
async def admin_update_category(
    category_id: int,
    body: PracticeCategoryUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (
        await db.execute(
            select(PracticeCategory).where(PracticeCategory.id == category_id)
        )
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="分类不存在")
    data = body.model_dump(exclude_unset=True)
    if "name" in data and data["name"] is not None:
        name = data["name"].strip()
        clash = (
            await db.execute(
                select(PracticeCategory).where(
                    PracticeCategory.name == name,
                    PracticeCategory.id != category_id,
                )
            )
        ).scalar_one_or_none()
        if clash is not None:
            raise HTTPException(status_code=400, detail="分类名称已存在")
        row.name = name
        data.pop("name")
    for key, value in data.items():
        setattr(row, key, value)
    await db.commit()
    await db.refresh(row)
    return _category_out(row)


@admin_router.delete("/categories/{category_id}", status_code=status.HTTP_204_NO_CONTENT)
async def admin_delete_category(
    category_id: int,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (
        await db.execute(
            select(PracticeCategory).where(PracticeCategory.id == category_id)
        )
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="分类不存在")
    used = (
        await db.execute(
            select(PracticeTopic.id).where(PracticeTopic.category_id == category_id).limit(1)
        )
    ).scalar_one_or_none()
    if used is not None:
        raise HTTPException(status_code=400, detail="分类下仍有话题，请先移除或改分类")
    await db.delete(row)
    await db.commit()


@admin_router.get("/topics", response_model=list[PracticeTopicOut])
async def admin_list_topics(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    cats = {
        c.id: c.name
        for c in (
            await db.execute(select(PracticeCategory))
        ).scalars()
    }
    rows = list(
        (
            await db.execute(
                select(PracticeTopic).order_by(PracticeTopic.sort_order, PracticeTopic.id)
            )
        ).scalars()
    )
    return [_topic_out(r, cats.get(r.category_id, "")) for r in rows]


@admin_router.post(
    "/topics", response_model=PracticeTopicOut, status_code=status.HTTP_201_CREATED
)
async def admin_create_topic(
    body: PracticeTopicCreate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    cat = (
        await db.execute(
            select(PracticeCategory).where(PracticeCategory.id == body.category_id)
        )
    ).scalar_one_or_none()
    if cat is None:
        raise HTTPException(status_code=400, detail="分类不存在")
    title = body.title.strip()
    focus = (body.focus_en or "").strip() or title
    slug = await _ensure_unique_topic_slug(db, body.slug)
    row = PracticeTopic(
        slug=slug,
        category_id=body.category_id,
        title=title,
        focus_en=focus,
        subtitle=(body.subtitle or title).strip(),
        system_prompt=_topic_system_prompt(title=title, focus=focus),
        sort_order=body.sort_order,
        is_active=body.is_active,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return _topic_out(row, cat.name)


@admin_router.patch("/topics/{topic_id}", response_model=PracticeTopicOut)
async def admin_update_topic(
    topic_id: int,
    body: PracticeTopicUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (
        await db.execute(select(PracticeTopic).where(PracticeTopic.id == topic_id))
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="话题不存在")
    data = body.model_dump(exclude_unset=True)
    # 运营不改 slug；忽略客户端传来的 slug / system_prompt
    data.pop("slug", None)
    data.pop("system_prompt", None)
    if "category_id" in data and data["category_id"] is not None:
        cat = (
            await db.execute(
                select(PracticeCategory).where(
                    PracticeCategory.id == data["category_id"]
                )
            )
        ).scalar_one_or_none()
        if cat is None:
            raise HTTPException(status_code=400, detail="分类不存在")
        row.category_id = data.pop("category_id")
    for key, value in data.items():
        if isinstance(value, str) and key in {"title", "focus_en", "subtitle"}:
            value = value.strip()
        setattr(row, key, value)
    row.system_prompt = _topic_system_prompt(title=row.title, focus=row.focus_en or "")
    await db.commit()
    await db.refresh(row)
    cat_name = (
        await db.execute(
            select(PracticeCategory.name).where(PracticeCategory.id == row.category_id)
        )
    ).scalar_one_or_none() or ""
    return _topic_out(row, cat_name)


@admin_router.delete("/topics/{topic_id}", status_code=status.HTTP_204_NO_CONTENT)
async def admin_delete_topic(
    topic_id: int,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (
        await db.execute(select(PracticeTopic).where(PracticeTopic.id == topic_id))
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="话题不存在")
    await db.delete(row)
    await db.commit()


@admin_router.get("/scenes", response_model=list[PracticeSceneOut])
async def admin_list_scenes(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    rows = list(
        (
            await db.execute(
                select(PracticeScene).order_by(PracticeScene.sort_order, PracticeScene.id)
            )
        ).scalars()
    )
    return [_scene_out(r) for r in rows]


@admin_router.post(
    "/scenes", response_model=PracticeSceneOut, status_code=status.HTTP_201_CREATED
)
async def admin_create_scene(
    body: PracticeSceneCreate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    title = body.title.strip()
    focus = (body.focus_en or "").strip() or title
    ai_role = (body.ai_role or "").strip()
    learner_role = (body.learner_role or "").strip()
    slug = await _ensure_unique_scene_slug(db, body.slug)
    row = PracticeScene(
        slug=slug,
        title=title,
        focus_en=focus,
        ai_role=ai_role,
        learner_role=learner_role,
        # 兼容旧字段：无中文角色填充，提示词模板可直接读中文名
        ai_role_en=(body.ai_role_en or "").strip() or ai_role,
        learner_role_en=(body.learner_role_en or "").strip() or learner_role,
        system_prompt=_scene_system_prompt(
            title=title,
            focus=focus,
            ai_role=ai_role,
            learner_role=learner_role,
        ),
        sort_order=body.sort_order,
        is_active=body.is_active,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return _scene_out(row)


@admin_router.patch("/scenes/{scene_id}", response_model=PracticeSceneOut)
async def admin_update_scene(
    scene_id: int,
    body: PracticeSceneUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (
        await db.execute(select(PracticeScene).where(PracticeScene.id == scene_id))
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="场景不存在")
    data = body.model_dump(exclude_unset=True)
    data.pop("slug", None)
    data.pop("system_prompt", None)
    data.pop("ai_role_en", None)
    data.pop("learner_role_en", None)
    for key, value in data.items():
        if isinstance(value, str):
            value = value.strip()
        setattr(row, key, value)
    row.ai_role_en = row.ai_role or ""
    row.learner_role_en = row.learner_role or ""
    row.system_prompt = _scene_system_prompt(
        title=row.title,
        focus=row.focus_en or "",
        ai_role=row.ai_role or "",
        learner_role=row.learner_role or "",
    )
    await db.commit()
    await db.refresh(row)
    return _scene_out(row)


@admin_router.delete("/scenes/{scene_id}", status_code=status.HTTP_204_NO_CONTENT)
async def admin_delete_scene(
    scene_id: int,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (
        await db.execute(select(PracticeScene).where(PracticeScene.id == scene_id))
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="场景不存在")
    await db.delete(row)
    await db.commit()
