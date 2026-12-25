"""ECDICT 本地英汉词典（SQLite）查询。"""

from __future__ import annotations

import logging
import re
import sqlite3
from dataclasses import dataclass
from pathlib import Path

logger = logging.getLogger(__name__)

_DB_CANDIDATES = (
    Path(__file__).resolve().parents[2] / "data" / "ecdict.db",
    Path(__file__).resolve().parents[2] / "data" / "stardict.db",
)

_TAG_LABELS = {
    "zk": "中考",
    "gk": "高考",
    "ky": "考研",
    "cet4": "四级",
    "cet6": "六级",
    "toefl": "托福",
    "ielts": "雅思",
    "gre": "GRE",
}


@dataclass(frozen=True)
class EcdictEntry:
    word: str
    phonetic: str
    meaning: str
    pos: str
    tags: str


_conn: sqlite3.Connection | None = None
_table: str | None = None
_db_path: Path | None = None


def _find_db() -> Path | None:
    for path in _DB_CANDIDATES:
        if path.is_file() and path.stat().st_size > 0:
            return path
    data_dir = Path(__file__).resolve().parents[2] / "data"
    if data_dir.is_dir():
        for path in sorted(data_dir.glob("*.db")):
            if path.name == "cici_english.db":
                continue
            if path.stat().st_size > 1_000_000:
                return path
    return None


def is_configured() -> bool:
    return _find_db() is not None


def _connect() -> tuple[sqlite3.Connection, str]:
    global _conn, _table, _db_path
    path = _find_db()
    if path is None:
        raise FileNotFoundError("ECDICT 词库未安装")
    if _conn is not None and _db_path == path and _table:
        return _conn, _table

    conn = sqlite3.connect(f"file:{path.as_posix()}?mode=ro", uri=True, check_same_thread=False)
    conn.row_factory = sqlite3.Row
    tables = [
        row[0]
        for row in conn.execute(
            "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name"
        ).fetchall()
    ]
    table = None
    for name in tables:
        cols = {r[1] for r in conn.execute(f"PRAGMA table_info({name})").fetchall()}
        if {"word", "translation"} <= cols or {"word", "definition"} <= cols:
            table = name
            break
    if not table:
        conn.close()
        raise RuntimeError(f"ECDICT 库结构无法识别: tables={tables}")

    _conn = conn
    _table = table
    _db_path = path
    logger.info("ecdict loaded path=%s table=%s", path, table)
    return conn, table


def _normalize_word(word: str) -> str:
    return word.strip().lower()


def _format_tags(raw: str | None) -> str:
    if not raw:
        return ""
    parts: list[str] = []
    for token in re.split(r"[\s,;/|]+", raw.strip()):
        if not token:
            continue
        parts.append(_TAG_LABELS.get(token.lower(), token))
    # 去重保序
    seen: set[str] = set()
    out: list[str] = []
    for p in parts:
        if p in seen:
            continue
        seen.add(p)
        out.append(p)
    return " / ".join(out)


def _format_meaning(translation: str | None, definition: str | None) -> str:
    text = (translation or "").strip()
    if not text:
        text = (definition or "").strip()
    if not text:
        return ""
    # ECDICT 常用 \n 分隔义项
    lines = [ln.strip() for ln in text.replace("\\n", "\n").splitlines() if ln.strip()]
    if not lines:
        return text
    # 弹层不宜过长：最多 8 条
    if len(lines) > 8:
        lines = lines[:8]
    return "\n".join(lines)


def _row_to_entry(row: sqlite3.Row) -> EcdictEntry | None:
    keys = set(row.keys())
    word = str(row["word"] if "word" in keys else "").strip()
    if not word:
        return None
    phonetic = str(row["phonetic"] if "phonetic" in keys and row["phonetic"] else "").strip()
    translation = str(row["translation"]) if "translation" in keys and row["translation"] else None
    definition = str(row["definition"]) if "definition" in keys and row["definition"] else None
    meaning = _format_meaning(translation, definition)
    if not meaning:
        return None
    pos = str(row["pos"] if "pos" in keys and row["pos"] else "").strip()
    tags = _format_tags(str(row["tag"]) if "tag" in keys and row["tag"] else "")
    if phonetic and not phonetic.startswith("/"):
        phonetic = f"/{phonetic}/"
    return EcdictEntry(word=word, phonetic=phonetic, meaning=meaning, pos=pos, tags=tags)


def _lookup_exact(key: str) -> EcdictEntry | None:
    try:
        conn, table = _connect()
    except Exception as exc:  # noqa: BLE001
        logger.warning("ecdict unavailable: %s", exc)
        return None
    row = conn.execute(
        f"SELECT * FROM {table} WHERE word = ? COLLATE NOCASE LIMIT 1",
        (key,),
    ).fetchone()
    if row is None:
        return None
    return _row_to_entry(row)


def lookup(word: str) -> EcdictEntry | None:
    key = _normalize_word(word)
    if not key:
        return None
    hit = _lookup_exact(key)
    if hit is not None:
        return hit

    # 简单变形兜底：去掉常见词尾再查
    for stem in _fallback_stems(key):
        hit = _lookup_exact(stem)
        if hit is not None:
            return hit
    return None


# 本身就是复数形态的常用词，不能回退到单数。
_PLURAL_ONLY = {
    "glasses",
    "clothes",
    "pants",
    "trousers",
    "jeans",
    "shorts",
    "goods",
    "scissors",
    "headphones",
    "thanks",
    "eggs",
}

_UNSUITABLE_HEAD_RE = re.compile(
    r"^(abbr\.|\[(?:计|医|化|网络|经|法|机|建)\])",
    re.I,
)
_GRAMMAR_ONLY_RE = re.compile(
    r"^[A-Za-z][A-Za-z\-']*(?:的过去式|的过去分词|的复数|的比较级|的最高级|的ing形式)"
)
_EXAM_TAGS = {"中考", "高考", "考研", "四级", "六级", "托福", "雅思", "GRE"}


def _fallback_stems(key: str) -> list[str]:
    stems: list[str] = []
    for suffix in ("'s", "s", "es", "ed", "ing", "ly", "er", "est"):
        if key.endswith(suffix) and len(key) > len(suffix) + 2:
            stems.append(key[: -len(suffix)])
    return stems


_IRREGULAR_STEMS = {
    "ate": "eat",
    "had": "have",
    "went": "go",
    "was": "be",
    "were": "be",
    "came": "come",
    "saw": "see",
    "gave": "give",
    "took": "take",
    "got": "get",
    "made": "make",
    "did": "do",
    "said": "say",
    "ran": "run",
    "swam": "swim",
    "flew": "fly",
    "drew": "draw",
    "knew": "know",
    "brought": "bring",
    "caught": "catch",
    "slept": "sleep",
    "wore": "wear",
    "drank": "drink",
    "wrote": "write",
    "rode": "ride",
    "sang": "sing",
    "sat": "sit",
    "stood": "stand",
    "bought": "buy",
    "thought": "think",
    "felt": "feel",
    "kept": "keep",
    "left": "leave",
    "met": "meet",
    "paid": "pay",
    "sent": "send",
    "spent": "spend",
    "told": "tell",
    "won": "win",
    "lost": "lose",
    "found": "find",
    "heard": "hear",
    "held": "hold",
    "began": "begin",
    "children": "child",
    "feet": "foot",
    "mice": "mouse",
    "men": "man",
    "women": "woman",
    "teeth": "tooth",
}


def learner_stems(key: str) -> list[str]:
    """小学词形还原：复数、过去式、比较级优先回到原形。"""
    raw = (key or "").strip().lower()
    out: list[str] = []

    def add(item: str) -> None:
        item = item.strip().lower()
        if item and item != raw and item not in out and len(item) >= 2:
            out.append(item)

    if raw in _IRREGULAR_STEMS:
        add(_IRREGULAR_STEMS[raw])
    if raw.endswith("ves") and len(raw) > 4:
        add(raw[:-3] + "f")
        add(raw[:-3] + "fe")
    if raw.endswith("ies") and len(raw) > 4:
        add(raw[:-3] + "y")
    if raw.endswith("ied") and len(raw) > 4:
        add(raw[:-3] + "y")
    if raw.endswith("es") and len(raw) > 4:
        add(raw[:-2])
        add(raw[:-1])
    if raw.endswith("s") and not raw.endswith("ss") and len(raw) > 3:
        add(raw[:-1])
    if raw.endswith("ing") and len(raw) > 5:
        stem = raw[:-3]
        add(stem + "e")
        add(stem)
        if len(stem) >= 2 and stem[-1] == stem[-2]:
            add(stem[:-1])
    if raw.endswith("ed") and len(raw) > 4:
        add(raw[:-2])
        add(raw[:-1])
    if raw.endswith("iest") and len(raw) > 5:
        add(raw[:-4] + "y")
    if raw.endswith("ier") and len(raw) > 4:
        add(raw[:-3] + "y")
    if raw.endswith("est") and len(raw) > 5:
        add(raw[:-3])
        add(raw[:-2])
    if raw.endswith("er") and len(raw) > 4 and not raw.endswith("ier"):
        add(raw[:-2])
        add(raw[:-1])
    return out


def entry_unsuitable_for_learner(entry: EcdictEntry | None) -> bool:
    if entry is None:
        return True
    meaning = (entry.meaning or "").strip()
    if not meaning:
        return True
    first = meaning.split("\n")[0].strip()
    if _UNSUITABLE_HEAD_RE.match(first):
        return True
    stripped = re.sub(r"^[a-z]+\.\s*", "", first, flags=re.I).strip()
    if _GRAMMAR_ONLY_RE.match(stripped):
        return True
    if not re.search(r"[\u4e00-\u9fff]", meaning):
        return True
    return False


def _has_exam_tag(entry: EcdictEntry) -> bool:
    tags = {part.strip() for part in (entry.tags or "").split("/") if part.strip()}
    return bool(tags & _EXAM_TAGS)


def learner_stem_entry(word: str) -> EcdictEntry | None:
    key = _normalize_word(word)
    if not key:
        return None
    return _best_learner_stem(key)


def stem_looks_like_verb(entry: EcdictEntry | None) -> bool:
    """Plural check: only treat the stem as a verb when the main sense is verbal."""
    if entry is None:
        return False
    pos = (entry.pos or "").strip().lower()
    if pos.startswith("v") and "n:" not in pos:
        return True
    first = (entry.meaning or "").split("\n")[0].strip().lower()
    return first.startswith(("v.", "vt.", "vi."))


def entry_has_verb_sense(entry: EcdictEntry | None) -> bool:
    if entry is None:
        return False
    if stem_looks_like_verb(entry):
        return True
    return any(
        line.strip().lower().startswith(("v.", "vt.", "vi."))
        for line in (entry.meaning or "").splitlines()
    )


def lookup_for_learner(word: str) -> EcdictEntry | None:
    """闪卡补释义用：避开缩写/术语，复数优先回到小学原形。"""
    key = _normalize_word(word)
    if not key:
        return None
    exact = _lookup_exact(key)
    stem_hit = _best_learner_stem(key)

    if (
        key in _IRREGULAR_STEMS
        and key not in {"children", "feet", "mice", "men", "women", "teeth"}
        and stem_hit is not None
    ):
        return stem_hit

    if exact is not None and not entry_unsuitable_for_learner(exact):
        plural = key.endswith(("s", "es", "ies")) and not key.endswith("ss")
        inflected_note = "的变形" in (exact.meaning or "")
        if stem_hit is not None and inflected_note:
            return stem_hit
        if (
            stem_hit is not None
            and plural
            and key not in _PLURAL_ONLY
            and not _has_exam_tag(exact)
            and _has_exam_tag(stem_hit)
            and not _glosses_overlap(exact, stem_hit)
        ):
            return stem_hit
        return exact
    if stem_hit is not None:
        return stem_hit
    return exact


def _best_learner_stem(key: str) -> EcdictEntry | None:
    hits: list[EcdictEntry] = []
    for stem in learner_stems(key):
        hit = _lookup_exact(stem)
        if hit is None or entry_unsuitable_for_learner(hit):
            continue
        hits.append(hit)
    if not hits:
        return None
    tagged = [hit for hit in hits if _has_exam_tag(hit)]
    pool = tagged or hits

    def by_word(name: str) -> EcdictEntry | None:
        for hit in pool:
            if (hit.word or "").strip().lower() == name:
                return hit
        return None

    if key.endswith("ing") and len(key) > 5:
        plus_e = by_word(key[:-3] + "e")
        if plus_e is not None:
            return plus_e
        bare = by_word(key[:-3])
        if bare is not None:
            return bare
    if key.endswith("ves") and len(key) > 4:
        leaf = by_word(key[:-3] + "f") or by_word(key[:-3] + "fe")
        if leaf is not None:
            return leaf
    return pool[0]


def _first_gloss_text(entry: EcdictEntry) -> str:
    first = (entry.meaning or "").split("\n")[0]
    first = re.sub(r"^[a-z]+\.\s*", "", first, flags=re.I)
    for sep in (";", "；", ",", "，"):
        if sep in first:
            first = first.split(sep, 1)[0]
            break
    return "".join(re.findall(r"[\u4e00-\u9fff]", first))


def _glosses_overlap(left: EcdictEntry, right: EcdictEntry) -> bool:
    a = _first_gloss_text(left)
    b = _first_gloss_text(right)
    return bool(a and b and (a == b or a in b or b in a))
