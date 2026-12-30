"""背诵版 / 考点精练导入时保留并补齐英式音标。"""

from __future__ import annotations

import pytest
from httpx import AsyncClient

from sqlalchemy import delete

from app.db import ipa_backfill
from app.db.models import (
    Homework,
    HomeworkWord,
    SeedRecord,
    TeacherWordEntry,
    TeacherWordSet,
    Textbook,
    TextbookUnit,
    WordEntry,
    WordEntryKind,
)
from app.db.session import AsyncSessionLocal
from app.services import ecdict, volc_llm, word_ipa
from app.services.content_import import ParsedEntry, parse_content
from app.services.zh_enrich import apply_ecdict
from tests.helpers import API, admin_login, auth_headers, login

_DICT = {
    "cat": "kæt",
    "member": "'membә",
    "information": ".infә'meiʃәn",
    "left": "left",
    "leave": "li:v",
    "pass": "pæs",
    "full": "ful",
    "helpful": "'helpful",
    "lotus": "'lәjtәs",
    "famous": "'feimәs",
    "curry": "'kʌri. 'kә:ri",
    "starter": "'stɑ:tә",
    "husband": "'hʌzbәnd",
    "wife": "waif",
    "hall": "hɒ:l",
    "argue": "'ɑ:gju",
}


@pytest.fixture
def fake_dict(monkeypatch: pytest.MonkeyPatch) -> None:
    def lookup(key: str):
        ph = _DICT.get(key)
        if ph is None:
            return None
        return ecdict.EcdictEntry(word=key, phonetic=f"/{ph}/", meaning="n. 词", pos="", tags="")

    monkeypatch.setattr(ecdict, "is_configured", lambda: True)
    monkeypatch.setattr(ecdict, "_lookup_exact", lookup)
    monkeypatch.setattr(volc_llm, "is_configured", lambda: False)


@pytest.mark.parametrize(
    ("en", "raw", "expected"),
    [
        ("classmate", "/ ' klɑːsmeɪt/", "/ˈklɑːsmeɪt/"),
        ("keyboard", "/ˈki ː bɔ ːd/", "/ˈkiːbɔːd/"),
        ("abroad", "/ə’brɔ:d/", "/əˈbrɔːd/"),
        ("southwest", "/,saʊθ’west/", "/ˌsaʊθˈwest/"),
        ("would", "/wʊd; wəd/", "/wʊd/"),
        ("parade", "/pə'reid/", "/pəˈreɪd/"),
        ("mix", "/miks/", "/mɪks/"),
        ("form", "/fɔrm/", "/fɔːm/"),
        ("listener", "/ˈlɪsənər/", "/ˈlɪsənə/"),
        ("go", "/ɡoʊ/", "/ɡəʊ/"),
        ("hard-working", "/ˌhɑːd ˈwɜːkɪŋ/", "/ˌhɑːd ˈwɜːkɪŋ/"),
        ("IT", "/'aɪ 'ti:/", "/ˌaɪ ˈtiː/"),
        ("x", "/Could/", ""),
        ("x", "/Tuesday/", ""),
        ("x", "", ""),
    ],
)
def test_normalize_source_ipa(en: str, raw: str, expected: str) -> None:
    assert word_ipa.normalize_ipa(raw, en) == expected


@pytest.mark.parametrize(
    ("en", "zh", "expected"),
    [
        ("member", "", "/ˈmembə/"),
        ("information", "", "/ˌɪnfəˈmeɪʃən/"),
        ("left", "左边", "/left/"),
        ("pass", "", "/pɑːs/"),
        ("full", "", "/fʊl/"),
        ("helpful", "", "/ˈhelpfl/"),
        ("lotus", "", "/ˈləʊtəs/"),
        ("curry", "", "/ˈkʌri/"),
        ("hall", "", "/hɔːl/"),
        ("argue", "", "/ˈɑːɡjuː/"),
        ("live", "居住", "/lɪv/"),
        ("live", "现场直播的", "/laɪv/"),
        ("record", "记录", "/ˈrekɔːd/"),
        ("record", "录音", "/rɪˈkɔːd/"),
        ("AI", "", "/ˌeɪ ˈaɪ/"),
        ("pull‑up", "", "/ˈpʊl ʌp/"),
        ("cats", "", ""),
        ("clean/cleaner", "", ""),
        ("", "", ""),
    ],
)
def test_dictionary_ipa(fake_dict: None, en: str, zh: str, expected: str) -> None:
    assert word_ipa.dictionary_ipa(en, zh) == expected


@pytest.mark.parametrize(
    ("en", "source", "expected"),
    [
        ("starter", "/ˈstɑːtə(r)/", "/ˈstɑːtə(r)/"),
        ("cat", "", "/kæt/"),
        ("cat", "/bənɑːnə/", "/kæt/"),
        ("cat", "/kerl/", "/kæt/"),
        ("famous", "/feɪməs/", "/ˈfeɪməs/"),
        ("live", "/laɪv/", "/laɪv/"),
        ("row", "/rəs/", "/rəʊ/"),
        ("zorb", "/zɔːb/", "/zɔːb/"),
        ("zorb", "/zerl/", ""),
        ("zorb", "", ""),
    ],
)
def test_resolve_prefers_sound_source(fake_dict: None, en: str, source: str, expected: str) -> None:
    assert word_ipa.resolve_ipa(en, source) == expected


def test_missing_dictionary_keeps_source(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(ecdict, "is_configured", lambda: False)
    assert word_ipa.resolve_ipa("cat", "/kæt/") == "/kæt/"
    assert word_ipa.resolve_ipa("cat") == ""


def test_flashcard_gloss_does_not_borrow_stem_ipa(fake_dict: None) -> None:
    entry = ParsedEntry(en="left", zh="", kind=WordEntryKind.word)
    assert apply_ecdict(entry)
    assert entry.ipa_uk == "/left/"


RECITE = [
    "Unit 1 Test 学习任务单（背诵版）",
    "starter /ˈstɑːtə(r)/ n. 入门",
    "*member/'membə(r)/ n. 成员",
    "goose /ɡuːs/ n. (pl. geese /ɡiːs/) 鹅",
    "cat n. 猫",
    "km (= kilometre /ˈkɪləmiːtə(r)/) 千米",
    "right now /raɪt naʊ/ 现在",
    "husband /ˈhʌzbənd/",
    "丈夫",
    "妻子",
    "wife /waɪf/",
    "How are you? 你好吗？",
]


def test_recite_parser_keeps_word_ipa_only() -> None:
    parsed = parse_content(RECITE, "recite_list", filename="Unit 1.docx")
    ipa = {e.en: e.ipa_uk for e in parsed.units[0].entries}
    assert ipa["starter"] == "/ˈstɑːtə(r)/"
    assert ipa["member"] == "/ˈmembə(r)/"
    assert ipa["goose"] == "/ɡuːs/"
    assert ipa["cat"] == ""
    assert ipa["km"] == ""
    assert ipa["right now"] == ""
    assert ipa["husband"] == "/ˈhʌzbənd/"
    assert ipa["wife"] == "/waɪf/"
    assert ipa["How are you?"] == ""
    assert all(e.ipa_us == "" for e in parsed.units[0].entries)


def test_table_with_split_bracket_keeps_rows_aligned() -> None:
    lines = [
        "英文单词", "音标", "词性", "中文释义",
        "poet", "/ˈpəʊɪt/", "n.", "诗人",
        "policewoman(pl.", "policewomen)", "/pəˈli ː swʊmən/", "n.", "女警察",
        "deaf", "/def/", "adj.", "聋的",
        "composer", "/kəmˈpəʊzə(r)/", "n.", "作曲家",
    ]
    parsed = parse_content(lines, "recite_list")
    rows = [(e.en, e.zh, e.ipa_uk) for e in parsed.units[0].entries]
    assert rows == [
        ("poet", "诗人", "/ˈpəʊɪt/"),
        ("policewoman", "女警察", "/pəˈliːswʊmən/"),
        ("deaf", "聋的", "/def/"),
        ("composer", "作曲家", "/kəmˈpəʊzə(r)/"),
    ]


async def _import(client: AsyncClient, fmt: str, lines: list[str]) -> dict[str, dict]:
    headers = auth_headers((await admin_login(client))["access_token"])
    resp = await client.post(
        f"{API}/admin/books/import/commit",
        headers=headers,
        data={"format": fmt, "destination": "new_book", "book_title": f"pytest-ipa-{fmt}",
              "fill_examples": "false", "text": "\n".join(lines)},
    )
    assert resp.status_code == 200, resp.text
    book_id = resp.json()["book_id"]
    student = auth_headers((await login(client, "1001"))["access_token"])
    books = (await client.get(f"{API}/books", headers=student)).json()
    book = next(b for b in books if b["id"] == book_id)
    await client.delete(f"{API}/admin/books/{book_id}", headers=headers)
    return {e["en"]: e for u in book["units"] for e in u["entries"]}


async def test_recite_import_stores_ipa(client: AsyncClient, fake_dict: None) -> None:
    rows = await _import(client, "recite_list", RECITE)
    assert rows["starter"]["ipa_uk"] == "/ˈstɑːtə(r)/"
    assert rows["cat"]["ipa_uk"] == "/kæt/"
    assert rows["km"]["ipa_uk"] == "/ˈkɪləmiːtə(r)/"
    assert rows["right now"]["ipa_uk"] == ""
    assert rows["cat"]["ipa_us"] == ""


async def test_exam_import_fills_ipa(client: AsyncClient, fake_dict: None) -> None:
    rows = await _import(client, "exam_list", ["考点精练", "名词：husband, wife, left, cat"])
    assert rows["husband"]["ipa_uk"] == "/ˈhʌzbənd/"
    assert rows["left"]["ipa_uk"] == "/left/"


async def test_recite_import_keeps_ellipsis_and_last_wrapped_gloss(client: AsyncClient, fake_dict: None) -> None:
    rows = await _import(client, "recite_list", ["cat n. 猫", "of prep. ……的", "rush hour n. 交通高", "峰期"])
    assert rows["of"]["zh"] == "……的"
    assert rows["rush hour"]["zh"] == "交通高峰期"


async def test_csv_import_leaves_ipa_alone(client: AsyncClient, fake_dict: None) -> None:
    rows = await _import(client, "csv", ["en,zh", "cat,猫"])
    assert rows["cat"]["ipa_uk"] == ""


async def test_recite_import_guards(client: AsyncClient, fake_dict: None) -> None:
    body = {"format": "recite_list", "destination": "new_book", "book_title": "pytest-ipa-guard",
            "fill_examples": "false", "text": "\n".join(RECITE)}
    url = f"{API}/admin/books/import/commit"
    teacher = auth_headers((await login(client, "2001"))["access_token"])
    assert (await client.post(url, headers=teacher, data=body)).status_code == 403
    assert (await client.post(url, data=body)).status_code == 401
    headers = auth_headers((await admin_login(client))["access_token"])
    bad = await client.post(url, headers=headers, data={**body, "text": "cat /kæt/\ndog /dɒɡ/"})
    assert bad.status_code == 400, bad.text
    books = (await client.get(f"{API}/admin/books", headers=headers)).json()
    assert all(b["title"] != "pytest-ipa-guard" for b in books)


def test_backfill_data_is_clean() -> None:
    data = ipa_backfill.load_backfill_data()
    assert set(data) == {"6上", "6下", "7上", "7下", "8上", "8下", "9全一册"}
    total = 0
    for units in data.values():
        for words in units.values():
            for en, value in words.items():
                _, new = ipa_backfill._pair(value)
                assert word_ipa.normalize_ipa(new, en) == new, en
                total += 1
    assert total == 2146
    six = [w["left"] for w in data["6上"].values() if "left" in w]
    assert six == [["/li:v/", "/left/"]]


async def test_backfill_runs_once_and_keeps_manual_edits(client: AsyncClient) -> None:
    teacher_id = (await login(client, "2001"))["user_id"]
    async with AsyncSessionLocal() as s:
        await s.execute(delete(SeedRecord).where(SeedRecord.name == ipa_backfill.BACKFILL_NAME))
        book = Textbook(title="pytest-ipa-backfill")
        other = Textbook(title="pytest-ipa-other")
        s.add_all([book, other])
        await s.flush()
        unit = TextbookUnit(textbook_id=book.id, title="U1")
        unit2 = TextbookUnit(textbook_id=book.id, title="U2")
        unit3 = TextbookUnit(textbook_id=other.id, title="U1")
        hw = Homework(teacher_id=teacher_id, title="pytest-ipa-backfill")
        ws = TeacherWordSet(teacher_id=teacher_id, title="pytest-ipa-backfill")
        s.add_all([unit, unit2, unit3, hw, ws])
        await s.flush()
        rows = {
            "empty": WordEntry(unit_id=unit.id, en="bfcat", zh="猫"),
            "legacy": WordEntry(unit_id=unit.id, en="bfleft", zh="左", ipa_uk="/li:v/"),
            "manual": WordEntry(unit_id=unit.id, en="bfdog", zh="狗", ipa_uk="/dɒɡɡ/"),
            "us": WordEntry(unit_id=unit.id, en="bfpig", zh="猪", ipa_us="/pɪɡ/"),
            "phrase": WordEntry(unit_id=unit.id, en="bfox", zh="牛", kind=WordEntryKind.phrase),
            "unit2": WordEntry(unit_id=unit2.id, en="bfcat", zh="猫"),
            "other": WordEntry(unit_id=unit3.id, en="bfcat", zh="猫"),
            "hw": HomeworkWord(homework_id=hw.id, en="bfcat", zh="猫"),
            "hw_legacy": HomeworkWord(homework_id=hw.id, en="bfleft", zh="左", ipa_uk="/li:v/"),
            "hw_other": HomeworkWord(homework_id=hw.id, en="bfcat", zh="别的意思"),
            "ws": TeacherWordEntry(word_set_id=ws.id, en="bfcat", zh="猫"),
        }
        s.add_all(rows.values())
        await s.commit()
        data = {"pytest-ipa-backfill": {"U1": {
            "bfcat": "/kæt/", "bfleft": ["/li:v/", "/left/"], "bfdog": "/dɒɡ/",
            "bfpig": "/pɪɡ/", "bfox": "/ɒks/",
        }}}
        try:
            assert await ipa_backfill.apply_ipa_backfill(s, data) == 2
            got = {k: r.ipa_uk for k, r in rows.items()}
            assert got == {
                "empty": "/kæt/", "legacy": "/left/", "manual": "/dɒɡɡ/", "us": "",
                "phrase": "", "unit2": "", "other": "", "hw": "/kæt/",
                "hw_legacy": "/left/", "hw_other": "", "ws": "/kæt/",
            }
            rows["empty"].ipa_uk = ""
            await s.commit()
            assert await ipa_backfill.apply_ipa_backfill(s, data) == 0
            assert rows["empty"].ipa_uk == ""
        finally:
            for r in rows.values():
                await s.delete(r)
            await s.flush()
            for r in (unit, unit2, unit3, hw, ws):
                await s.delete(r)
            await s.flush()
            await s.delete(book)
            await s.delete(other)
            await s.commit()


async def test_startup_records_backfill(client: AsyncClient) -> None:
    async with AsyncSessionLocal() as s:
        assert await s.get(SeedRecord, ipa_backfill.BACKFILL_NAME) is not None
