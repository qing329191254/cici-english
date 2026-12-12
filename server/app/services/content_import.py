"""Parse textbook source files into unit/entry payloads for DB import.

Supported formats:
- word_list: 鲁科「单词正序答案（单词表）」`1.hello /h…/  1. 你好`
- lesson_dialog: 鲁科「课文翻译」`Name: EN` + `Name：ZH`
- csv: existing admin CSV rows
- flashcard_xlsx: 闪卡 Excel（嵌入图片 + 英文；可选「单元」列拆分；页码列忽略；中文可后补）
"""

from __future__ import annotations

import csv
import io
import logging
import re
import zipfile
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from enum import Enum

from app.db.models import WordEntryKind

logger = logging.getLogger(__name__)


class ImportFormat(str, Enum):
    auto = "auto"
    csv = "csv"
    word_list = "word_list"
    lesson_dialog = "lesson_dialog"
    flashcard_xlsx = "flashcard_xlsx"


@dataclass
class ParsedEntry:
    en: str
    zh: str
    kind: WordEntryKind = WordEntryKind.word
    ipa_uk: str = ""
    ipa_us: str = ""
    example_en: str = ""
    example_zh: str = ""
    sort_order: int = 0
    image_bytes: bytes | None = None


@dataclass
class ParsedUnit:
    title: str
    entries: list[ParsedEntry] = field(default_factory=list)


@dataclass
class ParsedBookContent:
    format: ImportFormat
    units: list[ParsedUnit] = field(default_factory=list)

    @property
    def entry_count(self) -> int:
        return sum(len(u.entries) for u in self.units)


_DOCX_NS = {"w": "http://schemas.openxmlformats.org/wordprocessingml/2006/main"}
_UNIT_RE = re.compile(r"^Unit\s+(\d+)\b(.*)$", re.I)
_CN_DIGITS = "零一二三四五六七八九十"
_UNIT_TOPIC_ZH = {
    "greetings": "问候",
    "friends": "朋友",
    "parts of the body": "身体部位",
    "school things": "学习用品",
    "colours around us": "身边的颜色",
    "colors around us": "身边的颜色",
    "numbers": "数字",
    "family": "家庭",
}
_WORD_ROW_RE = re.compile(
    r"^(\d+)\.\s*(.+?)\s{2,}(\d+)\.\s*(.+)$"
)
_WORD_ROW_LOOSE_RE = re.compile(
    r"^(\d+)\.\s*(.+?)\s+(\d+)\.\s*(.+)$"
)
_IPA_TAIL_RE = re.compile(r"^(.*?)\s+(/[^/\n]+/(?:\s*\([^)]*\))?)\s*$")
_SPEAKER_EN_RE = re.compile(r"^([^:：]{1,48}):\s*(.+)$")
_SPEAKER_ZH_RE = re.compile(r"^([^:：]{1,48})：\s*(.+)$")
_HAS_CJK_RE = re.compile(r"[\u4e00-\u9fff]")
_HAS_LATIN_RE = re.compile(r"[A-Za-z]")


def extract_lines_from_bytes(data: bytes, filename: str = "") -> list[str]:
    name = (filename or "").lower()
    if name.endswith(".docx") or data[:2] == b"PK":
        try:
            return _docx_lines(data)
        except Exception:
            if name.endswith(".docx"):
                raise
    text = _decode_text(data)
    return [ln.strip() for ln in text.splitlines() if ln.strip()]


def _decode_text(data: bytes) -> str:
    for enc in ("utf-8-sig", "utf-8", "gb18030", "gbk"):
        try:
            return data.decode(enc)
        except UnicodeDecodeError:
            continue
    return data.decode("utf-8", errors="replace")


def _docx_lines(data: bytes) -> list[str]:
    with zipfile.ZipFile(io.BytesIO(data)) as zf:
        xml = zf.read("word/document.xml")
    root = ET.fromstring(xml)
    lines: list[str] = []
    for p in root.findall(".//w:p", _DOCX_NS):
        texts = [t.text or "" for t in p.findall(".//w:t", _DOCX_NS)]
        line = "".join(texts).strip()
        if line:
            lines.append(line)
    return lines


def cn_unit_ordinal(num: int | str) -> str:
    try:
        n = int(num)
    except (TypeError, ValueError):
        return str(num)
    if 1 <= n <= 10:
        return _CN_DIGITS[n]
    return str(n)


def format_unit_title(num: int | str, rest: str = "") -> str:
    """Unit 1 Greetings -> 第一单元 · 问候"""
    topic = (rest or "").strip(" :-—\t")
    title = f"第{cn_unit_ordinal(num)}单元"
    if not topic:
        return title
    mapped = _UNIT_TOPIC_ZH.get(topic.lower())
    return f"{title} · {mapped or topic}"


def unit_match_key(title: str) -> str:
    """Match both 'Unit 1 …' and '第一单元 …'."""
    raw = (title or "").strip()
    m = re.match(r"^Unit\s+(\d+)\b", raw, re.I)
    if m:
        return f"unit:{int(m.group(1))}"
    m = re.match(r"^第([一二三四五六七八九十\d]+)单元", raw)
    if m:
        token = m.group(1)
        if token.isdigit():
            return f"unit:{int(token)}"
        if token in _CN_DIGITS:
            return f"unit:{_CN_DIGITS.index(token)}"
    return f"title:{raw.lower()}"


def infer_kind(en: str) -> WordEntryKind:
    """Classify entry. Standalone utterances with .!? count as sentences (e.g. Hi!)."""
    s = en.strip()
    if not s:
        return WordEntryKind.word
    if "..." in s or "…" in s:
        return WordEntryKind.sentence
    if re.search(r"[.!?！？]", s):
        return WordEntryKind.sentence
    core = re.sub(r"\([^)]*\)", "", s).strip()
    if " " in core:
        return WordEntryKind.phrase
    return WordEntryKind.word


def detect_format(lines: list[str]) -> ImportFormat:
    sample = lines[:80]
    dialog_hits = 0
    word_hits = 0
    for i, line in enumerate(sample):
        if _SPEAKER_EN_RE.match(line) and i + 1 < len(sample):
            nxt = sample[i + 1]
            m2 = _SPEAKER_ZH_RE.match(nxt)
            if m2:
                dialog_hits += 1
        if _WORD_ROW_RE.match(line) or _WORD_ROW_LOOSE_RE.match(line):
            if "/" in line or _HAS_CJK_RE.search(line):
                word_hits += 1
    if dialog_hits >= 2:
        return ImportFormat.lesson_dialog
    if word_hits >= 2:
        return ImportFormat.word_list
    # CSV-ish: commas on first non-unit line
    for line in sample:
        if "," in line and not line.lower().startswith("unit"):
            return ImportFormat.csv
    return ImportFormat.word_list


def entry_en_key(en: str) -> str:
    """Normalize English text for within-unit uniqueness."""
    return re.sub(r"\s+", " ", en.strip().lower())


def dedupe_parsed_units(units: list[ParsedUnit]) -> list[ParsedUnit]:
    """Keep first occurrence of each English text inside a unit."""
    for unit in units:
        seen: set[str] = set()
        kept: list[ParsedEntry] = []
        for entry in unit.entries:
            key = entry_en_key(entry.en)
            if not key or key in seen:
                continue
            seen.add(key)
            entry.sort_order = len(kept)
            kept.append(entry)
        unit.entries = kept
    return units


def looks_like_flashcard_xlsx(data: bytes, filename: str = "") -> bool:
    name = (filename or "").lower()
    if name.endswith(".xlsx"):
        return True
    # xlsx is a zip; sniff shared strings / sheet for 图片/英文 headers is heavier —
    # filename + PK magic is enough for admin uploads.
    return name.endswith(".xlsm") and data[:2] == b"PK"


def _image_blob(img) -> bytes | None:
    getter = getattr(img, "_data", None)
    if callable(getter):
        try:
            blob = getter()
            if isinstance(blob, (bytes, bytearray)) and blob:
                return bytes(blob)
        except Exception as exc:  # noqa: BLE001
            logger.warning("flashcard image _data failed: %s", exc)
    ref = getattr(img, "ref", None) or getattr(img, "path", None)
    if isinstance(ref, str):
        try:
            with open(ref, "rb") as f:
                data = f.read()
            return data or None
        except OSError:
            return None
    return None


def _to_jpeg_bytes(raw: bytes, *, max_edge: int = 800) -> bytes | None:
    try:
        from PIL import Image as PILImage
    except ImportError:
        return raw if raw[:3] == b"\xff\xd8\xff" else None
    try:
        with PILImage.open(io.BytesIO(raw)) as im:
            if im.mode not in ("RGB", "L"):
                im = im.convert("RGB")
            elif im.mode == "L":
                im = im.convert("RGB")
            im = im.copy()
            im.thumbnail((max_edge, max_edge), PILImage.Resampling.LANCZOS)
            buf = io.BytesIO()
            im.save(buf, format="JPEG", quality=85)
            return buf.getvalue()
    except Exception as exc:  # noqa: BLE001
        logger.warning("flashcard image convert failed: %s", exc)
        return None


def _flashcard_unit_title(raw: str, *, default_unit_title: str) -> str:
    """Normalize Excel unit cell: 'Unit 1' -> '第一单元'; blank -> default."""
    text = re.sub(r"\s+", " ", (raw or "").replace("\xa0", " ")).strip()
    if not text:
        return default_unit_title
    unit_m = _UNIT_RE.match(text)
    if unit_m:
        return format_unit_title(unit_m.group(1), unit_m.group(2) or "")
    # Already Chinese-style or custom title from client.
    cn_m = re.match(r"^第([一二三四五六七八九十\d]+)单元(.*)$", text)
    if cn_m:
        return format_unit_title(cn_m.group(1), (cn_m.group(2) or "").lstrip(" ··-—"))
    return text[:128]


def parse_flashcard_xlsx(
    data: bytes,
    *,
    default_unit_title: str = "导入内容",
) -> ParsedBookContent:
    """Parse Kids Box style flashcard workbook: image | English | page | unit."""
    try:
        from openpyxl import load_workbook
    except ImportError as exc:
        raise RuntimeError("缺少 openpyxl，无法解析闪卡 Excel") from exc

    wb = load_workbook(io.BytesIO(data), data_only=True)
    ws = wb.active

    header_map: dict[int, str] = {}
    for col in range(1, (ws.max_column or 1) + 1):
        raw = ws.cell(1, col).value
        h = str(raw or "").strip().lower().replace(" ", "")
        if h in {"英文", "english", "en", "word", "单词"}:
            header_map[col] = "en"
        elif h in {"中文", "chinese", "zh", "释义", "meaning"}:
            header_map[col] = "zh"
        elif h in {"图片", "image", "img", "picture"}:
            header_map[col] = "image"
        elif h in {"单元", "unit", "unitname", "单元名称"}:
            header_map[col] = "unit"
        # 教材页码 / page → ignore

    en_col = next((c for c, k in header_map.items() if k == "en"), None)
    zh_col = next((c for c, k in header_map.items() if k == "zh"), None)
    unit_col = next((c for c, k in header_map.items() if k == "unit"), None)
    if en_col is None:
        # Fallback: common layout 图片|英文|页码|单元
        en_col = 2
        zh_col = None

    images_by_row: dict[int, bytes] = {}
    for img in getattr(ws, "_images", []) or []:
        anchor = getattr(img, "anchor", None)
        row = None
        if anchor is not None and hasattr(anchor, "_from"):
            row = int(anchor._from.row) + 1
        if row is None:
            continue
        blob = _image_blob(img)
        if not blob:
            continue
        jpeg = _to_jpeg_bytes(blob)
        if jpeg:
            images_by_row[row] = jpeg

    units: list[ParsedUnit] = []
    units_by_key: dict[str, ParsedUnit] = {}

    def ensure_unit(title: str) -> ParsedUnit:
        key = unit_match_key(title) or f"title:{title}"
        existing = units_by_key.get(key)
        if existing is not None:
            return existing
        unit = ParsedUnit(title=title)
        units_by_key[key] = unit
        units.append(unit)
        return unit

    max_row = ws.max_row or 1
    for row in range(2, max_row + 1):
        en_raw = ws.cell(row, en_col).value
        en = re.sub(r"\s+", " ", str(en_raw or "").replace("\xa0", " ")).strip()
        if not en:
            continue
        zh = ""
        if zh_col is not None:
            zh = str(ws.cell(row, zh_col).value or "").strip()
        unit_raw = ""
        if unit_col is not None:
            unit_raw = str(ws.cell(row, unit_col).value or "")
        title = _flashcard_unit_title(unit_raw, default_unit_title=default_unit_title)
        unit = ensure_unit(title)
        unit.entries.append(
            ParsedEntry(
                en=en[:256],
                zh=zh[:256],
                kind=infer_kind(en),
                sort_order=len(unit.entries),
                image_bytes=images_by_row.get(row),
            )
        )

    dedupe_parsed_units(units)
    return ParsedBookContent(
        format=ImportFormat.flashcard_xlsx,
        units=units,
    )


def parse_content(
    lines: list[str],
    fmt: ImportFormat | str = ImportFormat.auto,
    *,
    default_unit_title: str = "导入内容",
) -> ParsedBookContent:
    if isinstance(fmt, str):
        fmt = ImportFormat(fmt)
    if fmt is ImportFormat.flashcard_xlsx:
        raise ValueError("flashcard_xlsx 请使用 parse_flashcard_xlsx(bytes)")
    if fmt is ImportFormat.auto:
        fmt = detect_format(lines)
    if fmt is ImportFormat.csv:
        parsed = parse_csv_lines(lines, default_unit_title=default_unit_title)
    elif fmt is ImportFormat.lesson_dialog:
        parsed = parse_lesson_dialog(lines)
    else:
        parsed = parse_word_list(lines)
    dedupe_parsed_units(parsed.units)
    return parsed


def parse_word_list(lines: list[str]) -> ParsedBookContent:
    units: list[ParsedUnit] = []
    current: ParsedUnit | None = None

    def ensure_unit(title: str) -> ParsedUnit:
        nonlocal current
        current = ParsedUnit(title=title)
        units.append(current)
        return current

    for raw in lines:
        unit_m = _UNIT_RE.match(raw)
        if unit_m:
            ensure_unit(format_unit_title(unit_m.group(1), unit_m.group(2) or ""))
            continue

        row = _WORD_ROW_RE.match(raw) or _WORD_ROW_LOOSE_RE.match(raw)
        if not row:
            continue
        en_raw = row.group(2).strip()
        zh = row.group(4).strip()
        ipa = ""
        ipa_m = _IPA_TAIL_RE.match(en_raw)
        if ipa_m:
            en_raw = ipa_m.group(1).strip()
            ipa = ipa_m.group(2).strip()
        if not en_raw or not zh:
            continue
        if current is None:
            ensure_unit(format_unit_title(1))
        assert current is not None
        kind = infer_kind(en_raw)
        current.entries.append(
            ParsedEntry(
                en=en_raw,
                zh=zh,
                kind=kind,
                ipa_uk=ipa,
                ipa_us=ipa,
                sort_order=len(current.entries),
            )
        )

    return ParsedBookContent(format=ImportFormat.word_list, units=units)


def parse_lesson_dialog(lines: list[str]) -> ParsedBookContent:
    units: list[ParsedUnit] = []
    current: ParsedUnit | None = None

    def ensure_unit(title: str) -> ParsedUnit:
        nonlocal current
        current = ParsedUnit(title=title)
        units.append(current)
        return current

    def add_sentence(en: str, zh: str) -> None:
        nonlocal current
        en = en.strip()
        zh = zh.strip()
        if not en or not zh:
            return
        if current is None:
            ensure_unit(format_unit_title(1))
        assert current is not None
        current.entries.append(
            ParsedEntry(
                en=en,
                zh=zh,
                kind=infer_kind(en),
                sort_order=len(current.entries),
            )
        )

    i = 0
    while i < len(lines):
        line = lines[i]
        unit_m = _UNIT_RE.match(line)
        if unit_m:
            ensure_unit(format_unit_title(unit_m.group(1), unit_m.group(2) or ""))
            i += 1
            continue

        # Skip lesson / section titles
        if re.match(r"^Lesson\s+\d+\b", line, re.I) or re.match(
            r"^Read and enjoy\b", line, re.I
        ):
            i += 1
            continue

        en_m = _SPEAKER_EN_RE.match(line)
        if en_m and i + 1 < len(lines):
            zh_m = _SPEAKER_ZH_RE.match(lines[i + 1])
            if zh_m and en_m.group(1).strip() == zh_m.group(1).strip():
                add_sentence(en_m.group(2), zh_m.group(2))
                i += 2
                continue

        # Section title then EN/ZH (e.g. "Lovely animals" / EN / ZH)
        if (
            i + 2 < len(lines)
            and _HAS_LATIN_RE.search(line)
            and not _HAS_CJK_RE.search(line)
            and not _SPEAKER_EN_RE.match(line)
            and _HAS_LATIN_RE.search(lines[i + 1])
            and not _HAS_CJK_RE.search(lines[i + 1])
            and not _SPEAKER_EN_RE.match(lines[i + 1])
            and _HAS_CJK_RE.search(lines[i + 2])
            and not _SPEAKER_ZH_RE.match(lines[i + 2])
        ):
            i += 1
            continue

        # Plain EN + ZH pair (Read and enjoy paragraphs)
        if (
            i + 1 < len(lines)
            and _HAS_LATIN_RE.search(line)
            and not _HAS_CJK_RE.search(line)
            and _HAS_CJK_RE.search(lines[i + 1])
            and not _SPEAKER_EN_RE.match(line)
            and not _SPEAKER_ZH_RE.match(lines[i + 1])
            and not _UNIT_RE.match(lines[i + 1])
            and not re.match(r"^Lesson\s+\d+\b", lines[i + 1], re.I)
        ):
            add_sentence(line, lines[i + 1])
            i += 2
            continue

        i += 1

    return ParsedBookContent(format=ImportFormat.lesson_dialog, units=units)


def parse_csv_lines(
    lines: list[str],
    *,
    default_unit_title: str = "导入内容",
) -> ParsedBookContent:
    text = "\n".join(lines)
    reader = csv.reader(io.StringIO(text))
    rows = [row for row in reader if any(c.strip() for c in row)]
    if not rows:
        return ParsedBookContent(format=ImportFormat.csv, units=[])

    header = [c.strip().lower().replace(" ", "_") for c in rows[0]]
    header_map = {
        "en": "en",
        "english": "en",
        "word": "en",
        "zh": "zh",
        "chinese": "zh",
        "meaning": "zh",
        "ipauk": "ipa_uk",
        "ipa_uk": "ipa_uk",
        "ipaus": "ipa_us",
        "ipa_us": "ipa_us",
        "exampleen": "example_en",
        "example_en": "example_en",
        "examplezh": "example_zh",
        "example_zh": "example_zh",
        "kind": "kind",
        "type": "kind",
    }
    mapped = [header_map.get(h) for h in header]
    has_header = any(mapped)
    data_rows = rows[1:] if has_header else rows
    keys = (
        mapped
        if has_header
        else ["en", "zh", "ipa_uk", "ipa_us", "example_en", "example_zh", "kind"]
    )

    unit = ParsedUnit(title=default_unit_title)
    for cols in data_rows:
        item: dict[str, str] = {}
        for i, val in enumerate(cols):
            if i >= len(keys) or not keys[i]:
                continue
            v = val.strip()
            if v:
                item[keys[i]] = v  # type: ignore[index]
        en = (item.get("en") or "").strip()
        zh = (item.get("zh") or "").strip()
        if not en or not zh:
            continue
        kind_raw = (item.get("kind") or "").strip().lower()
        try:
            kind = WordEntryKind(kind_raw) if kind_raw else infer_kind(en)
        except ValueError:
            kind = infer_kind(en)
        unit.entries.append(
            ParsedEntry(
                en=en,
                zh=zh,
                kind=kind,
                ipa_uk=item.get("ipa_uk", ""),
                ipa_us=item.get("ipa_us", ""),
                example_en=item.get("example_en", ""),
                example_zh=item.get("example_zh", ""),
                sort_order=len(unit.entries),
            )
        )
    return ParsedBookContent(
        format=ImportFormat.csv,
        units=[unit] if unit.entries else [],
    )
