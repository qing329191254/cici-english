"""跟读用的朗读文本：把教材词条里的备选写法、注释和符号整理成一句能读的英文。

App 端 app/lib/services/speak_text.dart 有同一套规则，改这里要同步改那边。
"""

from __future__ import annotations

import re

_CHAR_MAP = {
    "’": "'",
    "‘": "'",
    "‑": "-",
    "‐": "-",
    "\u00a0": " ",
    "“": " ",
    "”": " ",
    '"': " ",
    "《": " ",
    "》": " ",
    "→": " ",
    "—": " ",
    "–": " ",
    "（": "(",
    "）": ")",
    "／": "/",
    "＝": "=",
    "é": "e",
    "è": "e",
    "ê": "e",
    "á": "a",
    "à": "a",
    "í": "i",
    "ó": "o",
    "ú": "u",
    "ü": "u",
    "ö": "o",
    "ñ": "n",
    "ç": "c",
}
_TRANS = str.maketrans(_CHAR_MAP)

_WORD = r"[A-Za-z0-9][A-Za-z0-9'\-]*"
_ABBR_END = re.compile(r"(?:^|\s)(?:sb|sth|Mr|Mrs|Ms|Dr|a\.m|p\.m|P\.E)\.$")
_KEEP_INNER = {"of", "to", "in", "on", "at", "for", "with", "be"}
_PHRASE_HEADS = {"take", "put", "keep", "give", "make", "set", "be", "lots", "would", "such", "of", "doing", "get", "have"}


def _squash(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip()


def _words(text: str) -> list[str]:
    return [w.lower() for w in re.findall(_WORD, text)]


def _strip_parentheses(text: str) -> str:
    def repl(m: re.Match[str]) -> str:
        inner = m.group(1).strip()
        before = text[: m.start()].strip()
        after = text[m.end() :].strip()
        if inner.startswith("="):
            return " "
        if not before or re.search(r"[A-Za-z0-9]", after) or inner.lower() in _KEEP_INNER:
            return f" {inner} "
        return " "

    return _squash(re.sub(r"\(([^()]*)\)", repl, text))


def _resolve_one_slash(text: str) -> str:
    idx = text.find("/")
    left = text[:idx].strip()
    right = text[idx + 1 :].strip()
    if not left:
        return right
    next_slash = right.find("/")
    alt = right if next_slash < 0 else right[:next_slash]
    tail = "" if next_slash < 0 else right[next_slash:]
    lw = _words(left)
    rw = _words(alt)
    if not rw:
        return left + tail
    if not lw:
        return right

    # 整句备选：Yes, I do. / No, I don't.
    if re.search(r"[.!?]$", left) and not _ABBR_END.search(left):
        return left
    if re.match(r"(?:Yes|No|Sure|Sorry)\b", alt) and len(lw) > 1:
        return left

    m = re.match(rf"({_WORD})([.!?,;:]*)(.*)$", alt, re.S)
    if not m:
        return f"{left} {right}"
    punct, remainder = m.group(2), m.group(3)

    body = re.sub(r"\b(?:sb|sth|Mr|Mrs|Ms|Dr|a\.m|p\.m|P\.E)\.", "", text).strip()
    sentence = bool(re.search(r"[.!?]$", body)) and len(lw) + len(rw) > 4
    if not sentence and len(rw) > 1:
        shared = (set(lw) & set(rw)) - {"sb", "sth"}
        if len(lw) == 1:
            whole = rw[0] == "the"
        else:
            whole = bool(shared) or rw[0] in _PHRASE_HEADS or (rw[0] == "to" and lw[-1].endswith("ing"))
        if whole:
            return left + tail
    return left + punct + remainder + tail


def _resolve_slashes(text: str) -> str:
    text = re.sub(r"(\d)/(\d)", "\\1\u0001\\2", text)
    for _ in range(10):
        if "/" not in text:
            break
        text = _squash(_resolve_one_slash(text))
    return text.replace("\u0001", "/")


def speakable_text(raw: str) -> str:
    original = _squash(raw or "")
    if not original:
        return original
    text = re.sub(r"-{2,}", " ", original.translate(_TRANS))
    text = _strip_parentheses(_squash(text))
    if "=" in text:
        head = text.split("=", 1)[0].strip()
        if head:
            text = head
    text = re.sub(r"(?:…|\.{2,})+\.?\s*ing\b", " ", text)
    text = re.sub(r"(?:…|\.{2,})+\.?", " ", text)
    text = _squash(text.replace("+", " "))
    if "/" in text:
        text = _resolve_slashes(text)
    text = re.sub(r"([,!?;:])(?=[A-Za-z])", r"\1 ", text)
    text = re.sub(r"([A-Za-z][a-z])\.(?=[A-Z])", r"\1. ", text)
    text = re.sub(r"\b(sb|sth)\.(?=[a-z])", r"\1. ", text)
    text = re.sub(r"\s+([,.!?;:])", r"\1", text)
    text = _squash(text).strip(" ,;:-")
    if not re.search(r"[A-Za-z0-9]", text):
        return original
    return text
