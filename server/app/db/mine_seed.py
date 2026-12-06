from __future__ import annotations

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import (
    Homework,
    HomeworkProgress,
    HomeworkWord,
    MallGift,
    MallGiftKind,
    PointsLedger,
    TeacherWordEntry,
    TeacherWordSet,
    Textbook,
    TextbookUnit,
    User,
    UserRole,
    WordEntry,
    WordEntryKind,
)

_BASE_WORDS: list[dict] = [
    {
        "en": "apple",
        "zh": "苹果",
        "ipa_uk": "/ˈæpl/",
        "ipa_us": "/ˈæpl/",
        "example_en": "I eat an apple every day.",
        "example_zh": "我每天吃一个苹果。",
    },
    {
        "en": "book",
        "zh": "书",
        "ipa_uk": "/bʊk/",
        "ipa_us": "/bʊk/",
        "example_en": "This book is interesting.",
        "example_zh": "这本书很有趣。",
    },
    {
        "en": "cat",
        "zh": "猫",
        "ipa_uk": "/kæt/",
        "ipa_us": "/kæt/",
        "example_en": "The cat is sleeping.",
        "example_zh": "猫在睡觉。",
    },
    {
        "en": "dog",
        "zh": "狗",
        "ipa_uk": "/dɒɡ/",
        "ipa_us": "/dɔːɡ/",
        "example_en": "My dog likes running.",
        "example_zh": "我的狗喜欢跑步。",
    },
    {
        "en": "school",
        "zh": "学校",
        "ipa_uk": "/skuːl/",
        "ipa_us": "/skuːl/",
        "example_en": "We go to school at eight.",
        "example_zh": "我们八点去学校。",
    },
    {
        "en": "water",
        "zh": "水",
        "ipa_uk": "/ˈwɔːtə/",
        "ipa_us": "/ˈwɔːtər/",
        "example_en": "Please drink some water.",
        "example_zh": "请喝点水。",
    },
    {
        "en": "happy",
        "zh": "开心的",
        "ipa_uk": "/ˈhæpi/",
        "ipa_us": "/ˈhæpi/",
        "example_en": "She looks very happy today.",
        "example_zh": "她今天看起来很开心。",
    },
    {
        "en": "friend",
        "zh": "朋友",
        "ipa_uk": "/frend/",
        "ipa_us": "/frend/",
        "example_en": "He is my best friend.",
        "example_zh": "他是我最好的朋友。",
    },
    {
        "en": "music",
        "zh": "音乐",
        "ipa_uk": "/ˈmjuːzɪk/",
        "ipa_us": "/ˈmjuːzɪk/",
        "example_en": "I love listening to music.",
        "example_zh": "我喜欢听音乐。",
    },
    {
        "en": "orange",
        "zh": "橙子",
        "ipa_uk": "/ˈɒrɪndʒ/",
        "ipa_us": "/ˈɔːrɪndʒ/",
        "example_en": "Would you like an orange?",
        "example_zh": "你想吃个橙子吗？",
    },
    {
        "en": "run",
        "zh": "跑步",
        "ipa_uk": "/rʌn/",
        "ipa_us": "/rʌn/",
        "example_en": "They run in the park.",
        "example_zh": "他们在公园跑步。",
    },
    {
        "en": "jump",
        "zh": "跳",
        "ipa_uk": "/dʒʌmp/",
        "ipa_us": "/dʒʌmp/",
        "example_en": "Can you jump high?",
        "example_zh": "你能跳得高吗？",
    },
]

_BY_EN = {w["en"]: w for w in _BASE_WORDS}


def _word(en: str, **extra) -> dict:
    base = dict(_BY_EN.get(en, {"en": en, "zh": en}))
    base.update(extra)
    return base


def _add_entries(session: AsyncSession, unit_id: int, items: list[dict]) -> None:
    for i, item in enumerate(items):
        kind = item.get("kind", WordEntryKind.word)
        if isinstance(kind, str):
            kind = WordEntryKind(kind)
        session.add(
            WordEntry(
                unit_id=unit_id,
                en=item["en"],
                zh=item.get("zh", ""),
                ipa_uk=item.get("ipa_uk", ""),
                ipa_us=item.get("ipa_us", ""),
                example_en=item.get("example_en", ""),
                example_zh=item.get("example_zh", ""),
                kind=kind,
                sort_order=i,
            )
        )


async def ensure_textbook_seed(session: AsyncSession) -> None:
    count = (await session.execute(select(func.count()).select_from(Textbook))).scalar_one()
    if int(count or 0) > 0:
        return

    luke = Textbook(
        title="鲁科版七上",
        series="鲁科版",
        subtitle="七年级上册教材词库",
        sort_order=0,
    )
    session.add(luke)
    await session.flush()

    u2 = TextbookUnit(textbook_id=luke.id, title="Unit 2", sort_order=0)
    session.add(u2)
    await session.flush()
    _add_entries(
        session,
        u2.id,
        [
            _word(x)
            for x in (
                "music",
                "orange",
                "run",
                "jump",
                "apple",
                "book",
                "cat",
                "dog",
                "school",
                "water",
            )
        ],
    )

    nce = Textbook(
        title="新概念英语 1",
        series="新概念",
        subtitle="基础问候与日常用语",
        sort_order=1,
    )
    session.add(nce)
    await session.flush()
    lesson1 = TextbookUnit(textbook_id=nce.id, title="Lesson 1", sort_order=0)
    session.add(lesson1)
    await session.flush()
    nce_entries = [
        {
            "en": "excuse me",
            "zh": "打扰一下",
            "ipa_uk": "/ɪkˈskjuːz miː/",
            "ipa_us": "/ɪkˈskjuːz miː/",
            "example_en": "Excuse me, is this your bag?",
            "example_zh": "打扰一下，这是你的包吗？",
            "kind": WordEntryKind.phrase,
        },
        _word("yes"),
        {
            "en": "thank you",
            "zh": "谢谢",
            "ipa_uk": "/ˈθæŋk juː/",
            "ipa_us": "/ˈθæŋk juː/",
            "example_en": "Thank you very much.",
            "example_zh": "非常感谢。",
            "kind": WordEntryKind.phrase,
        },
        {
            "en": "goodbye",
            "zh": "再见",
            "ipa_uk": "/ˌɡʊdˈbaɪ/",
            "ipa_us": "/ˌɡʊdˈbaɪ/",
            "example_en": "Goodbye, see you tomorrow.",
            "example_zh": "再见，明天见。",
        },
        {
            "en": "This is my bag.",
            "zh": "这是我的包。",
            "kind": WordEntryKind.sentence,
        },
        _word("friend"),
        _word("school"),
    ]
    _add_entries(session, lesson1.id, nce_entries)

    demo = Textbook(
        title="练习词表",
        series="机构自编",
        subtitle="通用练习兜底词库",
        sort_order=2,
    )
    session.add(demo)
    await session.flush()
    demo_unit = TextbookUnit(textbook_id=demo.id, title="基础词汇", sort_order=0)
    session.add(demo_unit)
    await session.flush()
    _add_entries(session, demo_unit.id, _BASE_WORDS)


_GIFTS = [
    (
        "avatar_frame",
        "学习达人头像框",
        180,
        MallGiftKind.virtual,
        "兑换后立即生效，可在个人资料展示。不邮寄。",
        99,
        0,
    ),
    (
        "title_star",
        "称号：进步之星",
        220,
        MallGiftKind.virtual,
        "虚拟称号即时到账，展示在个人页。不邮寄。",
        99,
        1,
    ),
    (
        "sticker_pack",
        "英语贴纸包",
        120,
        MallGiftKind.offline,
        "线下小奖品。兑换后生成核销码，找老师领取，不邮寄。",
        40,
        2,
    ),
    (
        "notebook",
        "定制笔记本",
        300,
        MallGiftKind.offline,
        "机构周边。兑换成功后待核销，前台/老师处领取，不邮寄。",
        20,
        3,
    ),
    (
        "game_boost",
        "额外游戏次数 ×3",
        150,
        MallGiftKind.virtual,
        "虚拟道具即时到账，可用于游戏模式。不邮寄。",
        99,
        4,
    ),
    (
        "stationery",
        "文具套装",
        500,
        MallGiftKind.offline,
        "线下领取礼品。兑换后状态为待核销，找老师确认领取。",
        15,
        5,
    ),
]


async def ensure_mall_seed(session: AsyncSession) -> None:
    count = (await session.execute(select(func.count()).select_from(MallGift))).scalar_one()
    if int(count or 0) > 0:
        return
    for slug, title, cost, kind, desc, stock, sort_order in _GIFTS:
        session.add(
            MallGift(
                slug=slug,
                title=title,
                cost=cost,
                kind=kind,
                description=desc,
                stock=stock,
                enabled=True,
                sort_order=sort_order,
            )
        )


_DEMO_CLASS = "七年级1班"


async def ensure_demo_user_extras(session: AsyncSession) -> None:
    student = (
        await session.execute(select(User).where(User.username == "1001"))
    ).scalar_one_or_none()
    if student is None:
        return
    if not student.class_name:
        student.class_name = _DEMO_CLASS
    if student.points == 0:
        student.points = 500
        session.add(PointsLedger(user_id=student.id, delta=500, title="新用户奖励", actor_user_id=None))
        session.add(PointsLedger(user_id=student.id, delta=80, title="完成单元练习", actor_user_id=None))
        session.add(PointsLedger(user_id=student.id, delta=-50, title="兑换小礼品", actor_user_id=None))


_SEED_HOMEWORK_SPECS: tuple[tuple[str, str, tuple[str, ...]], ...] = (
    ("Unit 2 词汇巩固", "请完成跟读与拼写", ("music", "orange", "run", "jump", "apple")),
    ("周末趣味词汇", "趣味练习", ("happy", "friend", "cat", "dog")),
)


async def _ensure_homework_progress(
    session: AsyncSession, *, homework_id: int, student_id: int
) -> None:
    exists = (
        await session.execute(
            select(HomeworkProgress.id).where(
                HomeworkProgress.homework_id == homework_id,
                HomeworkProgress.student_id == student_id,
            )
        )
    ).scalar_one_or_none()
    if exists is None:
        session.add(
            HomeworkProgress(homework_id=homework_id, student_id=student_id, done=False)
        )


async def ensure_homework_seed(session: AsyncSession) -> None:
    """确保测试老师 2001 的示例作业存在，且始终挂给测试学生 1001。"""
    teacher = (
        await session.execute(
            select(User).where(User.username == "2001", User.role == UserRole.teacher)
        )
    ).scalar_one_or_none()
    student = (
        await session.execute(
            select(User).where(User.username == "1001", User.role == UserRole.student)
        )
    ).scalar_one_or_none()
    if teacher is None or student is None:
        return

    for title, subtitle, words in _SEED_HOMEWORK_SPECS:
        row = (
            await session.execute(
                select(Homework).where(
                    Homework.teacher_id == teacher.id,
                    Homework.title == title,
                )
            )
        ).scalar_one_or_none()
        if row is None:
            row = Homework(
                teacher_id=teacher.id,
                title=title,
                subtitle=subtitle,
                class_name=None,
            )
            session.add(row)
            await session.flush()
            for i, en in enumerate(words):
                w = _word(en)
                session.add(
                    HomeworkWord(
                        homework_id=row.id,
                        en=w["en"],
                        zh=w["zh"],
                        ipa_uk=w.get("ipa_uk", ""),
                        ipa_us=w.get("ipa_us", ""),
                        example_en=w.get("example_en", ""),
                        example_zh=w.get("example_zh", ""),
                        sort_order=i,
                    )
                )
        await _ensure_homework_progress(
            session, homework_id=row.id, student_id=student.id
        )


async def ensure_teacher_word_set_seed(session: AsyncSession) -> None:
    """测试老师 2001 的示例词集（替代客户端本地 sampleMineWordSet）。"""
    teacher = (
        await session.execute(
            select(User).where(User.username == "2001", User.role == UserRole.teacher)
        )
    ).scalar_one_or_none()
    if teacher is None:
        return
    exists = (
        await session.execute(
            select(TeacherWordSet.id).where(
                TeacherWordSet.teacher_id == teacher.id,
                TeacherWordSet.title == "日常口语小词本",
            )
        )
    ).scalar_one_or_none()
    if exists is not None:
        return

    row = TeacherWordSet(
        teacher_id=teacher.id,
        title="日常口语小词本",
        subtitle="示例我的词集（测试种子）",
    )
    session.add(row)
    await session.flush()
    entries = (
        ("hello", "你好", WordEntryKind.word, "Hello, my friend!", "你好，我的朋友！"),
        (
            "thank you",
            "谢谢",
            WordEntryKind.phrase,
            "Thank you very much.",
            "非常感谢。",
        ),
        (
            "Nice to meet you.",
            "很高兴认识你。",
            WordEntryKind.sentence,
            "",
            "",
        ),
    )
    for i, (en, zh, kind, example_en, example_zh) in enumerate(entries):
        session.add(
            TeacherWordEntry(
                word_set_id=row.id,
                en=en,
                zh=zh,
                kind=kind,
                example_en=example_en,
                example_zh=example_zh,
                sort_order=i,
            )
        )


async def ensure_mine_seed(session: AsyncSession) -> None:
    await ensure_textbook_seed(session)
    await ensure_mall_seed(session)
    await ensure_demo_user_extras(session)
    await ensure_homework_seed(session)
    await ensure_teacher_word_set_seed(session)
    await session.commit()