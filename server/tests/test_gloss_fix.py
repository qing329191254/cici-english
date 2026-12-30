"""背诵版导入的中英对照，以及已导入 6–9 年级词条的一次性修正。"""

from __future__ import annotations

import re

import pytest
from httpx import AsyncClient
from sqlalchemy import delete, select

from app.db import gloss_fix, ipa_backfill
from app.db.models import (
    Homework,
    HomeworkSpeakSubmission,
    HomeworkWord,
    HomeworkWordMastery,
    SeedRecord,
    TeacherWordEntry,
    TeacherWordSet,
    Textbook,
    TextbookUnit,
    UserWordFavorite,
    WordEntry,
    WordEntryKind,
)
from app.db.session import AsyncSessionLocal
from app.services import word_ipa
from app.services.content_import import entry_en_key
from tests.helpers import API, admin_login, auth_headers, login


async def test_recite_import_stores_aligned_glosses(client: AsyncClient) -> None:
    lines = [
        "UK 英国",
        "1.make use of 使用……2.take a shower 淋浴",
        "英语", "汉语",
        "get shocked", "遭受电击",
        "on fire", "着火",
        "Good afternoon. 下午好。",
    ]
    headers = auth_headers((await admin_login(client))["access_token"])
    resp = await client.post(
        f"{API}/admin/books/import/commit",
        headers=headers,
        data={"format": "recite_list", "destination": "new_book", "book_title": "pytest-gloss-import",
              "fill_examples": "false", "text": "\n".join(lines)},
    )
    assert resp.status_code == 200, resp.text
    book_id = resp.json()["book_id"]
    try:
        student = auth_headers((await login(client, "1001"))["access_token"])
        books = (await client.get(f"{API}/books", headers=student)).json()
        book = next(b for b in books if b["id"] == book_id)
        got = [(e["en"], e["zh"]) for u in book["units"] for e in u["entries"]]
        assert got == [
            ("UK", "英国"),
            ("make use of", "使用……"),
            ("take a shower", "淋浴"),
            ("get shocked", "遭受电击"),
            ("on fire", "着火"),
            ("Good afternoon.", "下午好。"),
        ]
    finally:
        await client.delete(f"{API}/admin/books/{book_id}", headers=headers)


def test_fix_data_is_clean() -> None:
    data = gloss_fix.load_fix_data()
    assert set(data) == {"6上", "6下", "7上", "7下", "8上", "8下", "9全一册"}
    counts = {"update": 0, "add": 0, "delete": 0}
    seen: dict[tuple[str, str], list[str]] = {}
    for units in data.values():
        for fix in units.values():
            for key in counts:
                counts[key] += len(fix.get(key, []))
            news = [item["new"] for item in fix.get("update", [])]
            news += [[item["en"], item["zh"]] for item in fix.get("add", [])]
            keys = [entry_en_key(en) for en, _ in news]
            assert len(keys) == len(set(keys))
            for en, zh in news:
                assert en and zh and len(en) <= 256 and len(zh) <= 256
                assert not re.search(r"[\u4e00-\u9fff]", en), en
                assert not re.match(r"^\d+[.、]", zh), zh
                assert zh.count("（") + zh.count("(") == zh.count("）") + zh.count(")"), zh
            for item in fix.get("update", []):
                old = tuple(item["old"])
                assert seen.setdefault(old, item["new"]) == item["new"], old
                if "kind" in item:
                    WordEntryKind(item["kind"])
                if item.get("ipa"):
                    assert word_ipa.normalize_ipa(item["ipa"], item["new"][0]) == item["ipa"]
                if "ipa" in item:
                    assert item["ipa_old"] and all(isinstance(v, str) for v in item["ipa_old"]), old
                if "example" in item:
                    assert len(item["example"]) == 3
            for item in fix.get("add", []):
                kind = WordEntryKind(item["kind"])
                assert item["after"]
                if kind == WordEntryKind.word:
                    assert word_ipa.normalize_ipa(item["ipa"], item["en"]) == item["ipa"]
                if kind != WordEntryKind.sentence:
                    assert all(item["example"])
    assert counts == {"update": 769, "add": 25, "delete": 6}
    assert seen[("in case", "宇宙飞船")] == ["in case", "以防万一"]
    assert seen[("UK", "国")] == ["UK", "英国"]
    assert seen[("sliver", "银，银器；银色的")][0] == "silver"


def test_fix_data_accepts_backfilled_ipa() -> None:
    backfill = ipa_backfill.load_backfill_data()
    checked = 0
    for book, units in gloss_fix.load_fix_data().items():
        for unit, fix in units.items():
            for item in fix.get("update", []):
                value = backfill.get(book, {}).get(unit, {}).get(item["old"][0])
                if "ipa" in item and value is not None:
                    before, after = ipa_backfill._pair(value)
                    assert {before, after} <= set(item["ipa_old"]), item["old"]
                    checked += 1
    assert checked == 5


async def test_gloss_fix_keeps_manual_ipa(client: AsyncClient) -> None:
    teacher_id = (await login(client, "2001"))["user_id"]
    student_id = (await login(client, "1001"))["user_id"]
    manual = "/mæn/"
    async with AsyncSessionLocal() as s:
        await s.execute(delete(SeedRecord).where(
            SeedRecord.name.in_([gloss_fix.FIX_NAME, ipa_backfill.BACKFILL_NAME])
        ))
        book = Textbook(title="pytest-gloss-ipa")
        hw = Homework(teacher_id=teacher_id, title="pytest-gloss-ipa")
        ws = TeacherWordSet(teacher_id=teacher_id, title="pytest-gloss-ipa")
        s.add_all([book, hw, ws])
        await s.flush()
        unit = TextbookUnit(textbook_id=book.id, title="U1")
        s.add(unit)
        await s.flush()

        def entry(en: str, uk: str = "", us: str = "") -> WordEntry:
            return WordEntry(unit_id=unit.id, en=en, zh="旧", ipa_uk=uk, ipa_us=us, kind=WordEntryKind.word)

        def homework(en: str, uk: str = "") -> HomeworkWord:
            return HomeworkWord(homework_id=hw.id, en=en, zh="旧", ipa_uk=uk, kind=WordEntryKind.word)

        def word_set(en: str, uk: str = "") -> TeacherWordEntry:
            return TeacherWordEntry(word_set_id=ws.id, en=en, zh="旧", ipa_uk=uk, kind=WordEntryKind.word)

        def favorite(en: str, ipa: str = "") -> UserWordFavorite:
            return UserWordFavorite(user_id=student_id, word_key=en, en=en, zh="旧", ipa=ipa)

        auto = entry("giauto")
        edited = entry("giedit", manual)
        with_us = entry("gius", "", "/juːs/")
        no_old = entry("ginone")
        hw_auto, hw_edit = homework("giauto"), homework("giedit", manual)
        hw_copy_edit = homework("giedit2", manual)
        edit2 = entry("giedit2")
        ws_auto, ws_edit = word_set("giauto"), word_set("giedit2", manual)
        fav_auto, fav_edit = favorite("giauto"), favorite("giedit2", manual)
        fav_filled = favorite("giedit", "/əʊld/")
        s.add_all([auto, edited, with_us, no_old, edit2, hw_auto, hw_edit, hw_copy_edit,
                   ws_auto, ws_edit, fav_auto, fav_edit, fav_filled])
        await s.commit()
        ids = (book.id, unit.id, hw.id, ws.id)
        fav_ids = [fav_auto.id, fav_edit.id, fav_filled.id]

        def fix(en: str, **extra) -> dict:
            return {"old": [en, "旧"], "new": [en, "新"], "ipa": "/njuː/", **extra}

        olds = ["", "/əʊld/"]
        data = {"pytest-gloss-ipa": {"U1": {"update": [
            *(fix(en, ipa_old=olds) for en in ("giauto", "giedit", "giedit2", "gius")),
            fix("ginone"),
        ]}}}
        try:
            names = {en: "/əʊld/" for en in ("giauto", "giedit", "giedit2", "gius")}
            assert await ipa_backfill.apply_ipa_backfill(s, {"pytest-gloss-ipa": {"U1": names}}) == 2
            assert auto.ipa_uk == hw_auto.ipa_uk == ws_auto.ipa_uk == "/əʊld/"
            assert await gloss_fix.apply_gloss_fix(s, data) == 5
            assert {r.zh for r in (auto, edited, edit2, with_us, no_old, hw_edit, ws_edit, fav_edit)} == {"新"}
            assert auto.ipa_uk == edit2.ipa_uk == hw_auto.ipa_uk == ws_auto.ipa_uk == "/njuː/"
            assert fav_auto.ipa == fav_filled.ipa == "/njuː/"
            assert edited.ipa_uk == hw_edit.ipa_uk == hw_copy_edit.ipa_uk == manual
            assert ws_edit.ipa_uk == fav_edit.ipa == manual
            assert (with_us.ipa_uk, with_us.ipa_us) == ("", "/juːs/")
            assert no_old.ipa_uk == ""
        finally:
            await s.rollback()
            book_id, unit_id, hw_id, ws_id = ids
            await s.execute(delete(WordEntry).where(WordEntry.unit_id == unit_id))
            await s.execute(delete(HomeworkWord).where(HomeworkWord.homework_id == hw_id))
            await s.execute(delete(TeacherWordEntry).where(TeacherWordEntry.word_set_id == ws_id))
            await s.execute(delete(UserWordFavorite).where(UserWordFavorite.id.in_(fav_ids)))
            await s.execute(delete(TextbookUnit).where(TextbookUnit.id == unit_id))
            await s.execute(delete(Textbook).where(Textbook.id == book_id))
            await s.execute(delete(Homework).where(Homework.id == hw_id))
            await s.execute(delete(TeacherWordSet).where(TeacherWordSet.id == ws_id))
            await s.commit()


async def test_gloss_fix_runs_once_and_follows_copies(client: AsyncClient) -> None:
    teacher_id = (await login(client, "2001"))["user_id"]
    student_id = (await login(client, "1001"))["user_id"]
    async with AsyncSessionLocal() as s:
        await s.execute(delete(SeedRecord).where(SeedRecord.name == gloss_fix.FIX_NAME))
        book = Textbook(title="pytest-gloss-fix")
        other = Textbook(title="pytest-gloss-other")
        s.add_all([book, other])
        await s.flush()
        unit = TextbookUnit(textbook_id=book.id, title="U1")
        unit2 = TextbookUnit(textbook_id=book.id, title="U2")
        unit3 = TextbookUnit(textbook_id=other.id, title="U1")
        hw = Homework(teacher_id=teacher_id, title="pytest-gloss-fix")
        hw_only = Homework(teacher_id=teacher_id, title="pytest-gloss-only")
        ws = TeacherWordSet(teacher_id=teacher_id, title="pytest-gloss-fix")
        s.add_all([unit, unit2, unit3, hw, hw_only, ws])
        await s.flush()
        P = WordEntryKind.phrase
        entries = [
            WordEntry(unit_id=unit.id, en="gfcat", zh="狗", example_en="A gfcat barks.", example_zh="狗叫。", sort_order=0),
            WordEntry(unit_id=unit.id, en="gfdog D", zh="狗", kind=P, example_en="Manual.", example_zh="手改。", sort_order=1),
            WordEntry(unit_id=unit.id, en="gfjunk", zh="标题", kind=P, sort_order=2),
            WordEntry(unit_id=unit.id, en="gfpig", zh="运营改过", sort_order=3),
            WordEntry(unit_id=unit.id, en="gfox", zh="牛", ipa_uk="/ɒks/", sort_order=4),
            WordEntry(unit_id=unit.id, en="gfhen", zh="鸡", sort_order=5),
        ]
        outside = [
            WordEntry(unit_id=unit2.id, en="gfcat", zh="狗"),
            WordEntry(unit_id=unit3.id, en="gfcat", zh="狗"),
        ]
        hw_cat = HomeworkWord(homework_id=hw.id, en="gfcat", zh="狗", example_en="A gfcat barks.", example_zh="狗叫。")
        hw_dog = HomeworkWord(homework_id=hw.id, en="gfdog D", zh="狗", kind=P)
        hw_junk = HomeworkWord(homework_id=hw.id, en="gfjunk", zh="标题", kind=P)
        hw_other = HomeworkWord(homework_id=hw.id, en="gfcat", zh="别的意思")
        hw_solo = HomeworkWord(homework_id=hw_only.id, en="gfjunk", zh="标题", kind=P)
        ws_dog = TeacherWordEntry(word_set_id=ws.id, en="gfdog D", zh="狗", kind=P)
        mastery = HomeworkWordMastery(homework_id=hw.id, student_id=student_id, word="gfdog D", choice_passed=True)
        speak = HomeworkSpeakSubmission(homework_id=hw.id, student_id=student_id, word="gfdog D", word_zh="狗", audio_key="k")
        fav = UserWordFavorite(user_id=student_id, word_key="gfdog d", en="gfdog D", zh="狗")
        s.add_all([*entries, *outside, hw_cat, hw_dog, hw_junk, hw_other, hw_solo, ws_dog, mastery, speak, fav])
        await s.commit()
        unit_ids = [unit.id, unit2.id, unit3.id]
        hw_ids = [hw.id, hw_only.id]
        book_ids = [book.id, other.id]
        ws_id, fav_id = ws.id, fav.id
        data = {"pytest-gloss-fix": {"U1": {
            "update": [
                {"old": ["gfcat", "狗"], "new": ["gfcat", "猫"], "example": ["A gfcat barks.", "A gfcat meows.", "猫叫。"]},
                {"old": ["gfdog D", "狗"], "new": ["gfdog", "D狗"], "kind": "word", "ipa": "/dɒɡ/", "ipa_old": [""],
                 "example": ["Old.", "New.", "新。"]},
                {"old": ["gfpig", "猪"], "new": ["gfpig", "小猪"]},
                {"old": ["gfox", "牛"], "new": ["gfox farm", "牛场"], "kind": "phrase", "ipa": "", "ipa_old": ["/ɒks/"]},
                {"old": ["gfhen", "鸡"], "new": ["gfcat", "冲突"]},
            ],
            "add": [
                {"after": "gfcat", "en": "gfnew", "zh": "新词", "kind": "word", "ipa": "/njuː/", "example": ["New one.", "新的。"]},
                {"after": "gfnew", "en": "gfnext one", "zh": "下一个", "kind": "phrase"},
                {"after": "missing", "en": "gflost", "zh": "丢了", "kind": "word"},
                {"after": "gfcat", "en": "gfpig", "zh": "重复", "kind": "word"},
            ],
            "delete": [["gfjunk", "标题"]],
        }}}
        try:
            assert await gloss_fix.apply_gloss_fix(s, data) == 6
            rows = (await s.execute(
                select(WordEntry).where(WordEntry.unit_id == unit.id).order_by(WordEntry.sort_order)
            )).scalars().all()
            assert [(r.en, r.zh) for r in rows] == [
                ("gfcat", "猫"), ("gfnew", "新词"), ("gfnext one", "下一个"), ("gfdog", "D狗"),
                ("gfpig", "运营改过"), ("gfox farm", "牛场"), ("gfhen", "鸡"),
            ]
            cat, new, nxt, dog, _, ox, _ = rows
            assert (cat.example_en, cat.example_zh) == ("A gfcat meows.", "猫叫。")
            assert (new.ipa_uk, new.example_en, new.kind) == ("/njuː/", "New one.", WordEntryKind.word)
            assert nxt.kind == P
            assert (dog.kind, dog.ipa_uk, dog.example_en) == (WordEntryKind.word, "/dɒɡ/", "Manual.")
            assert (ox.kind, ox.ipa_uk) == (P, "")
            assert [r.zh for r in outside] == ["狗", "狗"]

            hw_rows = (await s.execute(select(HomeworkWord).where(HomeworkWord.homework_id == hw.id))).scalars().all()
            assert sorted((r.en, r.zh) for r in hw_rows) == [("gfcat", "别的意思"), ("gfcat", "猫"), ("gfdog", "D狗")]
            assert hw_cat.example_en == "A gfcat meows."
            assert (hw_dog.kind, hw_dog.ipa_uk) == (WordEntryKind.word, "/dɒɡ/")
            assert await s.get(HomeworkWord, hw_solo.id) is not None
            assert (ws_dog.en, ws_dog.zh) == ("gfdog", "D狗")
            assert mastery.word == "gfdog" and mastery.choice_passed
            assert (speak.word, speak.word_zh) == ("gfdog", "D狗")
            assert (fav.word_key, fav.en, fav.zh, fav.ipa) == ("gfdog", "gfdog", "D狗", "/dɒɡ/")

            cat.zh = "狗"
            await s.commit()
            assert await gloss_fix.apply_gloss_fix(s, data) == 0
            assert cat.zh == "狗"
        finally:
            await s.rollback()
            await s.execute(delete(WordEntry).where(WordEntry.unit_id.in_(unit_ids)))
            await s.execute(delete(HomeworkWord).where(HomeworkWord.homework_id.in_(hw_ids)))
            await s.execute(delete(HomeworkWordMastery).where(HomeworkWordMastery.homework_id.in_(hw_ids)))
            await s.execute(delete(HomeworkSpeakSubmission).where(HomeworkSpeakSubmission.homework_id.in_(hw_ids)))
            await s.execute(delete(TeacherWordEntry).where(TeacherWordEntry.word_set_id == ws_id))
            await s.execute(delete(UserWordFavorite).where(UserWordFavorite.id == fav_id))
            await s.execute(delete(TextbookUnit).where(TextbookUnit.id.in_(unit_ids)))
            await s.execute(delete(Textbook).where(Textbook.id.in_(book_ids)))
            await s.execute(delete(Homework).where(Homework.id.in_(hw_ids)))
            await s.execute(delete(TeacherWordSet).where(TeacherWordSet.id == ws_id))
            await s.commit()


async def test_startup_runs_gloss_fix_after_ipa_backfill(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    from app.db import init_db as startup

    calls: list[str] = []

    async def ipa(session) -> int:
        calls.append("ipa")
        return 0

    async def gloss(session) -> int:
        calls.append("gloss")
        return 0

    monkeypatch.setattr(startup, "apply_ipa_backfill", ipa)
    monkeypatch.setattr(startup, "apply_gloss_fix", gloss)
    await startup.init_db()
    assert calls == ["ipa", "gloss"]
