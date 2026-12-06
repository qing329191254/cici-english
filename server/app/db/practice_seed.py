from __future__ import annotations

import json
from pathlib import Path

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import (
    PracticeCategory,
    PracticeScene,
    PracticeSettings,
    PracticeTopic,
)
from app.services.volc_llm import DEFAULT_SYSTEM

CATEGORY_ORDER = (
    "兴趣爱好",
    "食物",
    "个人分享",
    "科技前沿",
    "历史与哲学",
    "社会",
)

_DEFAULT_FREE_TALK_PROMPT = """You are a friendly English speaking coach for Chinese learners.
Rules:
- Follow the user's topic; do not force school/food/travel themes.
- Prefer short English replies and ask one gentle follow-up question.
- Correct only key mistakes briefly; do not interrupt fluency.
- Keep content safe and age-appropriate.
- If the user is stuck, offer 1-2 simple sentence starters.
"""

_DEFAULT_WORD_SET_PROMPT = """You are a friendly English speaking coach for Chinese learners.
Rules:
- Follow the user's topic; do not force school/food/travel themes.
- Prefer short English replies and ask one gentle follow-up question.
- When a focus word is provided, gently encourage the learner to use it naturally.
- Correct only key mistakes briefly; do not interrupt fluency.
- Keep content safe and age-appropriate.
- If the user is stuck, offer 1-2 simple sentence starters that can include the focus word.
"""


def _seed_path() -> Path:
    return Path(__file__).with_name("practice_seed_data.json")


async def ensure_practice_seed(session: AsyncSession) -> None:
    settings = (
        await session.execute(select(PracticeSettings).limit(1))
    ).scalar_one_or_none()
    if settings is None:
        session.add(
            PracticeSettings(
                global_system_prompt=DEFAULT_SYSTEM,
                free_talk_enabled=True,
                free_talk_title="自由对话",
                free_talk_subtitle="想聊什么都可以",
                free_talk_system_prompt=_DEFAULT_FREE_TALK_PROMPT.strip(),
                word_set_talk_enabled=True,
                word_set_talk_title="带着词集聊",
                word_set_talk_subtitle="用这组词自由开口",
                word_set_talk_system_prompt=_DEFAULT_WORD_SET_PROMPT.strip(),
            )
        )

    cat_count = (
        await session.execute(select(func.count()).select_from(PracticeCategory))
    ).scalar_one()
    if int(cat_count or 0) > 0:
        await session.commit()
        return

    path = _seed_path()
    if not path.exists():
        await session.commit()
        return

    raw = json.loads(path.read_text(encoding="utf-8"))
    topics_raw = raw.get("topics") or []
    scenes_raw = raw.get("scenes") or []

    names: list[str] = []
    for name in CATEGORY_ORDER:
        names.append(name)
    for item in topics_raw:
        cat = str(item.get("category") or "").strip()
        if cat and cat not in names:
            names.append(cat)

    cat_by_name: dict[str, PracticeCategory] = {}
    for idx, name in enumerate(names):
        row = PracticeCategory(name=name, sort_order=idx * 10, is_active=True)
        session.add(row)
        cat_by_name[name] = row
    await session.flush()

    for idx, item in enumerate(topics_raw):
        cat_name = str(item.get("category") or "").strip()
        cat = cat_by_name.get(cat_name)
        if cat is None:
            continue
        focus = str(item.get("focus_en") or "").strip()
        title = str(item.get("title") or "").strip()
        slug = str(item.get("slug") or "").strip()
        if not slug or not title:
            continue
        session.add(
            PracticeTopic(
                slug=slug,
                category_id=cat.id,
                title=title,
                focus_en=focus,
                subtitle=title,
                system_prompt=(
                    "You are an English coach for Chinese learners. "
                    f'The practice topic title is "{title}". '
                    f'Focus/situation (may be Chinese): "{focus or title}". '
                    "Discuss this topic in simple spoken English. "
                    "Ask short follow-ups. Keep content age-appropriate."
                ),
                sort_order=idx * 10,
                is_active=True,
            )
        )

    for idx, item in enumerate(scenes_raw):
        slug = str(item.get("slug") or "").strip()
        title = str(item.get("title") or "").strip()
        if not slug or not title:
            continue
        focus = str(item.get("focus_en") or "").strip()
        ai_role = str(item.get("ai_role") or "").strip()
        learner_role = str(item.get("learner_role") or "").strip()
        ai_role_en = str(item.get("ai_role_en") or "").strip()
        learner_role_en = str(item.get("learner_role_en") or "").strip()
        session.add(
            PracticeScene(
                slug=slug,
                title=title,
                focus_en=focus,
                ai_role=ai_role,
                learner_role=learner_role,
                ai_role_en=ai_role_en,
                learner_role_en=learner_role_en,
                system_prompt=(
                    "You are an English speaking coach for Chinese learners. "
                    f'Role-play as "{ai_role or ai_role_en or "partner"}" (name may be Chinese). '
                    f'The learner plays "{learner_role or learner_role_en or "learner"}". '
                    f'Situation (may be Chinese): "{focus or title}". '
                    "Stay in character, speak English, keep turns short, "
                    "and help the learner use useful phrases. Keep content age-appropriate."
                ),
                sort_order=idx * 10,
                is_active=True,
            )
        )

    await session.commit()
