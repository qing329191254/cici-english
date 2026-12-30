"""背诵版 / 知识清单的行解析：把中英对照的原文拆成词条。"""

from __future__ import annotations

import re
from dataclasses import dataclass

_CJK = re.compile(r"[\u4e00-\u9fff]")
_LATIN = re.compile(r"[A-Za-z]")
_NUM = re.compile(r"^\s*\*?\s*(\d{1,3})\s*[.、．)](?!\d)\s*")
_POS = r"(?:modal\s+v|phr|vt|vi|adj|adv|prep|pron|conj|interj|num|aux|art|n|v)"
_POS_DOT = rf"(?<![A-Za-z.]){_POS}\s*[.．](?![A-Za-z.])"
_POS_GROUP = re.compile(
    rf"(?:{_POS_DOT}|(?<![A-Za-z.]){_POS}(?=\s*[&/,，]\s*{_POS}\s*[.．]))"
    rf"(?:\s*[&/,，]\s*(?:{_POS_DOT}|{_POS}(?![A-Za-z])))*"
)
_IPA_CHARS = re.compile(r"[ˈˌːəɪʊɒʌæɑɔɜθðʃʒŋɡ:'’]")
_SLASH = re.compile(r"/([^/\n]{1,60})/")
_HEADERS = {"英文单词", "音标", "词性", "中文释义", "英文", "中文", "英语", "汉语", "释义", "意思"}
_SECTION = re.compile(
    r"^(?:[ⅠⅡⅢⅣⅤⅥⅦⅧⅨⅩ]+|[一二三四五六七八九十]+)\s*[.、．]"
    r"|^(?:必背|核心|重点|典型|单元)(?:单词|词汇|短语|句型|知识|核心)"
    r"|^(?:目录|语法精萃|语法点|词性转换)"
)
_FORM_NOTE = re.compile(r"(?:第三人称单数|复数|过去式|过去分词|比较级|最高级)(?:形式)?\s*[:：]\s*[A-Za-z ,/]+")
_DOC_LABEL = r"(?:答案版|背诵版|学习任务单|教师版|知识清单)"
_SKIP = re.compile(rf"{_DOC_LABEL}|满分")
_BRACKETED_LABEL = re.compile(rf"[（(【\[]\s*{_DOC_LABEL}\s*[）)】\]]")
_LABEL_CONTEXT = re.compile(
    r"(?:单元|年级|上册|下册|全一册|必背|核心|重点|复习|期中|期末|英语|单词|词汇|短语|句型|语法|知识点|考点|任务单)"
    rf"[\u4e00-\u9fffA-Za-z0-9\s（()）【】\[\]]{{0,12}}{_DOC_LABEL}"
)
_TITLE_PREFIX = re.compile(r"(?i)(?<![A-Za-z])(?:unit|lesson|module|book|grade|section)[\s+_\-.]*\d+")
_FOOTER = re.compile(r"第\s*\d+\s*页|共\s*\d+\s*页|页码|版权|学科网|组卷|仅供|转载")
_SCORE_NOTE = re.compile(r"满分\s*[:：]?\s*[（(]?\s*\d+")
# 后面直接跟编号的缩写：No. 1 / Vol. 2 / p. 5 / Jan. 1
_NUM_ABBR = re.compile(
    r"(?i)(?<![A-Za-z.])(?:nos?|vols?|pp?|ch|chap|fig|ex|rm|"
    r"jan|feb|mar|apr|jun|jul|aug|sept?|oct|nov|dec)\.$"
)


@dataclass
class ReciteItem:
    en: str
    zh: str
    ipa: str = ""


def _has_cjk(s: str) -> bool:
    return bool(_CJK.search(s))


def _has_latin(s: str) -> bool:
    return bool(_LATIN.search(s))


def _number(s: str) -> int | None:
    m = _NUM.match(s)
    return int(m.group(1)) if m else None


def _strip_num(s: str) -> str:
    return _NUM.sub("", s.strip(), count=1).lstrip("*").strip()


def _is_ipa(body: str, before: str, after: str) -> bool:
    if _IPA_CHARS.search(body):
        return True
    if not re.fullmatch(r"\s*[a-z][a-z ]*\s*", body):
        return False
    rest = after.strip()
    if not rest or rest.startswith(("(", "（")) or _has_cjk(rest[:1]) or _POS_GROUP.match(rest):
        return before.endswith(" ") or bool(re.fullmatch(r"[A-Za-z\-]+", before.strip()))
    return False


def _find_ipa(s: str) -> re.Match[str] | None:
    for m in _SLASH.finditer(s):
        if _is_ipa(m.group(1), s[: m.start()], s[m.end() :]):
            return m
    return None


def _drop_ipa(s: str) -> str:
    out, pos = [], 0
    for m in _SLASH.finditer(s):
        if _is_ipa(m.group(1), s[: m.start()], s[m.end() :]):
            out.append(s[pos : m.start()] + " ")
            pos = m.end()
    out.append(s[pos:])
    return "".join(out)


def _is_pos_line(s: str) -> bool:
    compact = re.sub(r"[\s&/,.．]+", "", s)
    if compact in {"prefix", "suffix", "abbr", "pl"}:
        return True
    return bool(compact) and bool(re.fullmatch(rf"(?:{_POS})+", compact))


def _is_doc_heading(s: str) -> bool:
    """文档标题或分值说明；释义里恰好含这些词的中英对照不算。"""
    if not _SKIP.search(s):
        return False
    if not _has_latin(s) or _BRACKETED_LABEL.search(s):
        return True
    if _SCORE_NOTE.search(s) and not re.search(r"[。！？!?]$", s):
        return True
    labels = set(re.findall(_DOC_LABEL, s))
    if not labels:
        return False
    if len(labels) > 1 or _LABEL_CONTEXT.search(s) or _TITLE_PREFIX.search(s):
        return True
    return False


def is_heading(s: str) -> bool:
    s = s.strip()
    if not s or s in _HEADERS:
        return True
    if re.match(r"^(?:Bridging\s+|Starter\s+)?Unit\s*\d+\b", s, re.I):
        return True
    if _is_doc_heading(s):
        return True
    if re.fullmatch(r"[ⅠⅡⅢⅣⅤⅥⅦⅧⅨⅩ一二三四五六七八九十\d\.、．\s]+", s):
        return True
    if _SECTION.match(s) and not _has_latin(s) and len(s) <= 30:
        return True
    if _FORM_NOTE.search(s) and not _has_latin(_FORM_NOTE.sub("", s)):
        return True
    return False


def clean_en(text: str) -> str:
    s = _strip_num(text.replace("\xa0", " "))
    for _ in range(3):
        s = re.sub(r"\([^()]*\)|（[^（）]*）", " ", s)
    s = _drop_ipa(s)
    # 词性标记及其后面的变形说明都不要。
    s = s.strip()
    g = re.match(r"^([A-Za-z\-]+?)(interj|conj|pron|prep|adj|adv|n|v)\s*[.．](.*)$", s)
    if g and (not g.group(3).strip() or re.match(r"^\s*[&/]", g.group(3)) or _POS_GROUP.search(g.group(3))):
        s = g.group(1)
    else:
        b = re.match(r"^([A-Za-z\-]+)\s+(?:n|v|adj|adv|prep|pron|conj|vt|vi)(?:\s*,.*|\s+.*)?$", s)
        if b and (len(b.group(0).split()) == 2 or _POS_GROUP.search(s[len(b.group(1)):]) or "," in s):
            s = b.group(1)
        else:
            m = _POS_GROUP.search(s)
            if m and _has_latin(s[: m.start()]):
                s = s[: m.start()]
    s = re.sub(r"\s*\+\s*$", " ...", s.strip())
    s = re.sub(r"…{3,}$", "……", s)
    s = s.replace("．", ".").replace("。", ".")
    s = re.sub(r"[()（）]", " ", s)
    s = re.sub(r"\s+", " ", s).strip(" \t-–—:：;；,，&→")
    s = re.sub(r"(?<=[A-Za-z])\s+\.$", ".", s)
    s = re.sub(r"(?<=[A-Za-z])([’']) (?=(?:t|s|re|ve|ll|d|m)\b)", r"\1", s)
    s = re.sub(r"([?!])\.$", r"\1", s)
    if len(s.split()) > 3 and "..." not in s:
        s = re.sub(r"(?<=[A-Za-z])\.\.$", ".", s)
    return s


def clean_zh(text: str) -> str:
    s = _strip_num(text.replace("\xa0", " "))
    s = re.sub(r"[（(](?:美|英|口|俚|正式|非正式)[）)]", "", s)
    s = re.sub(r"^(?:介词|动词|名词|形容词)?短语\s*[.．:：]\s*", "", s)
    s = re.sub(rf"\s*→\s*(?={_POS_DOT})", "", s)
    s = re.split(r"\s*→\s*(?=[A-Za-z])", s)[0]
    s = re.sub(r"(?<=[\u4e00-\u9fff])\s*→\s*(?=[\u4e00-\u9fff])", "；", s)
    s = re.sub(r"\s*[（(]pl\.?[）)]\s*", "；", s)
    s = re.sub(r"\s*[（(](?:原级|反义词)[）)]\s*[；;]?\s*$", "", s)
    s = re.sub(r"\s+(?:第三人称单数|复数|过去式|过去分词)形式\s*[:：]\s*[A-Za-z]+\s*$", "", s)
    s = _drop_ipa(s)
    s = _POS_GROUP.sub("；", s)
    s = re.sub(r"\u3000+", "；", s.strip())
    s = re.sub(r"\s+", " ", s)
    s = re.sub(r"(?<![A-Za-z]) | (?![A-Za-z])", "", s)
    s = re.sub(r"[；;]+", lambda m: m.group(0)[0], s)
    s = s.strip("；;，,、:：/& _")
    s = re.sub(r"^[）)\]】]+", "", s)
    s = re.sub(r"\.{2,}", "……", s)
    if not re.search(r"[。！？!?]", s):
        s = re.sub(r"(?<=[\u4e00-\u9fff])：(?=[\u4e00-\u9fff])", "；", s)
    s = re.sub(r"^…(?!…)", "……", s)
    s = re.sub(r"\(([^()（）]*)）|（([^()（）]*)\)", lambda m: f"（{m.group(1) or m.group(2)}）", s)
    # 去掉重复的义项。
    parts = re.split(r"([；;])", s)
    if len(parts) > 1:
        sep = ";" if s.count(";") > s.count("；") else "；"
        seen: set[str] = set()
        kept: list[str] = []
        for i in range(0, len(parts), 2):
            p = parts[i]
            if p and p not in seen:
                seen.add(p)
                kept.append(p)
        s = sep.join(kept)
    return s


def _split_point(s: str) -> int:
    """返回中文释义开始的位置。"""
    m = _CJK.search(s)
    if not m:
        return -1
    i = m.start()
    head = s[:i]
    # 释义以括号开头：（使）疼痛
    b = re.search(r"[（(][^（()）]*$", head)
    if b and not re.search(r"pl\.|=", b.group(0)):
        inner = b.group(0)[1:]
        if not _has_latin(inner) or re.fullmatch(r"\s*[A-Za-z]+\s*", inner) and re.search(r"的(?:比较级|最高级|过去|复数|现在|第三人称)", s[i : i + 6]):
            return b.start()
    # 释义以数字、引号、省略号或字母开头。
    t = re.search(r"(?<=[\s.?!])\s*(\d+(?:\.\d+)?|[“\"「《]|…+|\.{2,}|-{2,}|—+)\s*$", head)
    if t and _has_latin(head[: t.start()]):
        tok = t.group(1)
        if tok[0].isdigit():
            before = head[: t.start()].rstrip()
            if _NUM_ABBR.search(before):
                return i
            if re.search(r"[.?!]$", before) or (tok in before and not re.search(r"(?i)(unit|grade|no)\s*$", before)):
                return t.start(1)
        elif tok.startswith("..") or tok.startswith("…"):
            before = head[: t.start(1)]
            if before.endswith(" ") and not head.endswith(" ") and re.search(r"(?:\.\.|…)$", before.rstrip()):
                return t.start(1)
            # 词性或音标后面的省略号属于释义：of prep. ……的
            lead = before.rstrip()
            if _has_latin(lead) and (
                any(p.end() == len(lead) for p in _POS_GROUP.finditer(lead))
                or any(p.end() == len(lead) and _is_ipa(p.group(1), lead[: p.start()], "") for p in _SLASH.finditer(lead))
            ):
                return t.start(1)
        elif tok.startswith(("-", "—")):
            if head[: t.start()].rstrip().endswith((".", "?", "!")) and re.search(r"[-—]", s[i:]):
                return t.start(1)
        else:
            return t.start(1)
    # T-shirt n. T 恤衫 / X-ray n. X光 / A and B A和B
    w = re.search(r"(?:(?<=\s)|(?<=[.?!]))([A-Z][A-Za-z]*)\s*$", head)
    if w and _has_latin(head[: w.start()]):
        tok, before = w.group(1), head[: w.start()].rstrip()
        if re.search(rf"(?<![A-Za-z]){tok}(?![A-Za-z])", before) and (
            before.endswith((".", "?", "!", "．")) or len(tok) == 1
        ):
            return w.start(1)
    return i


def split_inline(line: str) -> ReciteItem | None:
    raw = _strip_num(line.replace("\xa0", " "))
    raw = re.sub(r"[（(](?:美|英|口|俚)[）)]", "", raw)
    if not _has_cjk(raw) or not _has_latin(raw):
        return None
    m = re.match(r"^([A-Za-z][A-Za-z0-9 \-/'’]*?)\s*[（(]([^）)]*[\u4e00-\u9fff][^）)]*)[）)]\s*(.*)$", raw)
    if m:
        after = m.group(3).strip()
        if not after or _has_latin(after):
            en, zh = clean_en(m.group(1)), clean_zh(m.group(2))
            if en and zh:
                return ReciteItem(en, zh)
    plus = re.match(r"^([A-Za-z][A-Za-z .'’]*?)\s*\+\s*(?:地点|价格|时间|颜色|名词|形容词|动词|复数)\s*(?=[\u4e00-\u9fff（(])", raw)
    if plus:
        en, zh = clean_en(plus.group(1) + "+"), clean_zh(raw[plus.end():])
        return ReciteItem(en, zh) if en and zh else None
    i = _split_point(raw)
    head = raw[:i]
    if not _has_latin(head):
        cut = _LATIN.search(raw).start()
        num = re.search(r"\d+[-]?$", raw[:cut])
        if num and cut - len(num.group(0)) > 0:
            cut = num.start()
        zh, en = clean_zh(raw[:cut]), clean_en(raw[cut:])
        return ReciteItem(en, zh) if en and zh else None
    ipa_m = _find_ipa(head)
    ipa = ""
    if ipa_m and not _POS_GROUP.search(head[: ipa_m.start()]) and "(" not in head[: ipa_m.start()]:
        ipa = ipa_m.group(0)
    en, zh = clean_en(head), clean_zh(raw[i:])
    if en and zh and _has_latin(en):
        if re.search(r"(?i)\b(?:of|to|about|for|with)\s*(?:…+|\.{2,})$", en) and zh.startswith(("的", "怎么样")):
            zh = "……" + zh
        return ReciteItem(en, zh, ipa)
    return None


def _explode(line: str) -> list[str]:
    """一行里写了多条时拆开。"""
    s = line.replace("\xa0", " ").strip()
    if not _has_cjk(s) or not _has_latin(s):
        return [s]
    n = _number(s)
    if n is not None:
        nxt = re.search(rf"(?<=[\u4e00-\u9fff）)…；;。！？])\s*(?={n + 1}\s*[.、．]\s*[A-Za-z])", s)
        if nxt:
            return _explode(s[: nxt.start()]) + _explode(s[nxt.end() :])
    if re.match(r"^[A-Za-z][A-Za-z0-9 \-/'’]*?\s*[（(][^）)]*[\u4e00-\u9fff][^）)]*[）)]", _strip_num(s)):
        return [s]
    m = _CJK.search(s)
    tail = s[m.start() :]
    g = re.search(rf"(?<=[\u4e00-\u9fff）)])\s*([a-z][a-z\-]{{2,}})\s*(?:/[^/]+/\s*)?(?:n|v|adj|adv)\.\s*(?=[\u4e00-\u9fff（(])", tail)
    word = re.match(r"[a-z\-]+", tail[g.start(1):]).group(0) if g else ""
    if g and not _is_pos_line(word):
        cut = m.start() + g.start(1)
        return _explode(s[:cut]) + _explode(s[cut:])
    e = re.search(r"(?<=[\u4e00-\u9fff）)])\s+([A-Z][A-Za-z’']*(?:\s+[A-Za-z’',]+){3,}[.?!])", tail)
    if e:
        cut = m.start() + e.start(1)
        return [s[:cut].strip(), s[cut:].strip()]
    return [s]


def _prepare(lines: list[str]) -> list[str]:
    out: list[str] = []
    i = 0
    src = [ln.replace("\xa0", " ").strip() for ln in lines if ln.strip()]
    while i < len(src):
        s = src[i]
        nxt = src[i + 1] if i + 1 < len(src) else ""
        if s.count("(") > s.count(")") and nxt.endswith(")") and "(" not in nxt and not _has_cjk(s + nxt):
            s = f"{s} {nxt}"
            i += 1
        out.extend(_explode(s))
        i += 1
    # 释义换行：上一行是中英对照，下一行是一小段中文，再下一行又是新的一条。
    merged: list[str] = []
    for j, s in enumerate(out):
        prev = merged[-1] if merged else ""
        nxt = out[j + 1] if j + 1 < len(out) else ""
        # 句子译文换行。
        if (
            prev
            and re.fullmatch(r"[\u4e00-\u9fff，、]{1,12}[。！？!?]", s)
            and _number(prev) is not None
            and _has_latin(prev)
            and re.search(r"[\u4e00-\u9fff，、]$", prev)
            and re.search(r"[.?!]\s*[\u4e00-\u9fff“]", prev)
            and (not nxt or is_heading(nxt) or (_has_cjk(nxt) and _has_latin(nxt) and _LATIN.match(_strip_num(nxt))))
        ):
            merged[-1] = prev + s
            continue
        # 单独一行的第二个词性释义。
        if prev and _POS_GROUP.match(s) and _has_cjk(s) and _has_cjk(prev) and _has_latin(prev) and not is_heading(prev):
            merged[-1] = f"{prev} {s}"
            continue
        if (
            prev
            and _has_cjk(s)
            and not _has_latin(s)
            and not is_heading(s)
            and _number(s) is None
            and len(s) <= 14
            and _has_cjk(prev)
            and _has_latin(prev)
            and not is_heading(prev)
            and (_find_ipa(prev) or _POS_GROUP.search(prev))
            and (
                (not nxt and not _FOOTER.search(s))
                or (nxt and (is_heading(nxt) or (_has_cjk(nxt) and _has_latin(nxt) and _LATIN.match(_strip_num(nxt)))))
            )
            and not re.search(r"[。！？!?]$", s)
        ):
            merged[-1] = prev + s
            continue
        merged.append(s)
    return merged


def _kind(s: str) -> str:
    if is_heading(s):
        return "H"
    if s.startswith("/") or _is_pos_line(s):
        return "P"
    c, l = _has_cjk(s), _has_latin(s)
    if not c and _POS_GROUP.match(s):
        return "P"
    if c and l:
        return "M"
    if c:
        return "C"
    if l:
        return "E"
    return "O"


def _zh_with_latin(s: str) -> bool:
    """以中文为主、夹着少量英文的句子。"""
    body = _strip_num(s)
    cjk = len(_CJK.findall(body))
    words = re.findall(r"[A-Za-z]+", body)
    return cjk >= 6 and len(words) <= 2 and bool(re.search(r"[。！？!?]$", body))


def parse_recite_items(lines: list[str]) -> list[ReciteItem]:
    rows = _prepare(lines)
    kinds = [_kind(r) for r in rows]
    items: list[ReciteItem] = []
    i = 0
    n = len(rows)

    def add(item: ReciteItem | None) -> None:
        if item and item.en and item.zh and _has_cjk(item.zh) and _has_latin(item.en):
            items.append(item)

    def pair(en_raw: str, zh_raw: str, ipa: str = "") -> None:
        if not ipa:
            m = _find_ipa(en_raw)
            if m and "(" not in en_raw[: m.start()]:
                ipa = m.group(0)
        add(ReciteItem(clean_en(en_raw), clean_zh(zh_raw), ipa))

    def compatible(a: str, b: str) -> bool:
        x, y = _number(a), _number(b)
        return x is None or y is None or x == y

    while i < n:
        s, k = rows[i], kinds[i]
        if k in "HPO":
            i += 1
            continue
        if k == "C" and re.fullmatch(r"[\u4e00-\u9fff]", s):
            i += 1
            continue
        if k == "M":
            # 以词性开头的行只是释义，前面没有可配对的英文时丢弃。
            if _POS_GROUP.match(_strip_num(s)):
                i += 1
                continue
            nxt = rows[i + 1] if i + 1 < n else ""
            nk = kinds[i + 1] if i + 1 < n else ""
            if nk == "E" and _zh_with_latin(s) and compatible(s, nxt):
                pair(nxt, s)
                i += 2
                continue
            add(split_inline(s))
            i += 1
            continue
        if k == "E":
            j = i + 1
            ipa = ""
            while j < n and kinds[j] == "P":
                if rows[j].startswith("/") and not ipa:
                    m = _SLASH.match(rows[j])
                    ipa = m.group(0) if m else ""
                elif not ipa and _POS_GROUP.match(rows[j]):
                    m = _find_ipa(rows[j])
                    ipa = m.group(0) if m else ""
                j += 1
            if j < n and compatible(s, rows[j]):
                t = rows[j]
                if kinds[j] == "C":
                    pair(s, t, ipa)
                    i = j + 1
                    continue
                if kinds[j] == "M":
                    body = _strip_num(t)
                    if _POS_GROUP.match(body):
                        m = None if ipa or _find_ipa(s) else _find_ipa(body)
                        pair(s, body, m.group(0) if m else ipa)
                        i = j + 1
                        continue
                    lead = re.match(r"^([A-Z][A-Za-z]*(?: [A-Z][A-Za-z]*)?)\s*(?=[\u4e00-\u9fff])", body)
                    if (lead and lead.group(1) in s) or (_zh_with_latin(t) and _CJK.match(body)):
                        pair(s, t, ipa)
                        i = j + 1
                        continue
            i += 1
            continue
        # k == "C"
        nxt = rows[i + 1] if i + 1 < n else ""
        nk = kinds[i + 1] if i + 1 < n else ""
        if nk == "E" and compatible(s, nxt):
            en_raw = nxt
            j = i + 2
            while j < n and kinds[j] == "E" and _number(rows[j]) is None and re.match(r"^[—–-]", rows[j]) and re.match(r"^[—–-]", nxt):
                en_raw = f"{en_raw} {rows[j]}"
                j += 1
            pair(en_raw, s)
            i = j
            continue
        if nk == "M" and re.fullmatch(r"[A-Za-z' ]+\+\s*(?:n\.\s*)?[\u4e00-\u9fff]{1,4}", nxt):
            pair(nxt.split("+")[0] + "+", s)
            i += 2
            continue
        i += 1
    return items
