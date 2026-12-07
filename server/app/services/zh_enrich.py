"""Fill missing Chinese glosses for imported word entries (ECDICT then LLM)."""

from __future__ import annotations

import logging
import re

from app.db.models import WordEntryKind
from app.services import ecdict, volc_llm
from app.services.content_import import ParsedEntry

logger = logging.getLogger(__name__)

_BATCH = 20
_POS_PREFIX_RE = re.compile(r"^[a-z]+\.\s*", re.I)


def short_zh_from_ecdict(meaning: str) -> str:
    first = (meaning or "").split("\n")[0].strip()
    first = _POS_PREFIX_RE.sub("", first)
    for sep in (";", "；", ",", "，"):
        if sep in first:
            first = first.split(sep, 1)[0].strip()
            break
    return first[:256]


def apply_ecdict(entry: ParsedEntry) -> bool:
    """Try local dict for single-word entries. Returns True if zh filled."""
    if (entry.zh or "").strip():
        return True
    en = (entry.en or "").strip()
    if not en or " " in en or entry.kind == WordEntryKind.sentence:
        return False
    hit = ecdict.lookup(en)
    if hit is None:
        return False
    zh = short_zh_from_ecdict(hit.meaning)
    if not zh:
        return False
    entry.zh = zh
    if hit.phonetic and not (entry.ipa_uk or "").strip():
        ph = hit.phonetic.strip()
        entry.ipa_uk = ph if ph.startswith("/") else f"/{ph}/"
    return True


async def enrich_parsed_entries(entries: list[ParsedEntry]) -> int:
    """Fill blank zh via ECDICT then LLM. Returns how many were filled."""
    if not entries:
        return 0
    filled = 0
    for entry in entries:
        if (entry.zh or "").strip():
            continue
        if apply_ecdict(entry):
            filled += 1

    pending = [e for e in entries if not (e.zh or "").strip()]
    if not pending:
        return filled
    if not volc_llm.is_configured():
        logger.warning("zh enrich: %s entries still missing zh and LLM unset", len(pending))
        return filled

    for i in range(0, len(pending), _BATCH):
        chunk = pending[i : i + _BATCH]
        filled += await _llm_fill_chunk(chunk)
    return filled


async def _llm_fill_chunk(chunk: list[ParsedEntry]) -> int:
    lines = "\n".join(f"{idx + 1}. {e.en}" for idx, e in enumerate(chunk))
    prompt = (
        "将下列英文译为简体中文释义（适合小学英语闪卡，短、自然）。\n"
        "只返回 JSON 数组，元素格式 {\"i\":序号,\"zh\":\"中文\"}，不要 markdown。\n"
        f"{lines}"
    )
    try:
        raw = await volc_llm.chat(
            messages=[{"role": "user", "content": prompt}],
            system_prompt=(
                "You translate English into natural Simplified Chinese glosses "
                "for young learners. Output ONLY a JSON array."
            ),
            temperature=0.2,
        )
    except Exception as exc:  # noqa: BLE001
        logger.warning("zh enrich LLM failed: %s", exc)
        return 0

    mapping = _parse_zh_json(raw)
    done = 0
    for idx, entry in enumerate(chunk):
        zh = (mapping.get(idx + 1) or mapping.get(entry.en.strip().lower()) or "").strip()
        if not zh:
            # fallback: single-item translate
            try:
                zh = (
                    await volc_llm.chat(
                        messages=[{"role": "user", "content": entry.en}],
                        system_prompt=(
                            "Translate English into natural Simplified Chinese for learners. "
                            "Output ONLY the Chinese. No quotes."
                        ),
                        temperature=0.2,
                    )
                ).strip()
            except Exception as exc:  # noqa: BLE001
                logger.warning("zh enrich single failed en=%s: %s", entry.en, exc)
                continue
        if zh:
            entry.zh = zh[:256]
            done += 1
    return done


def _parse_zh_json(raw: str) -> dict[int | str, str]:
    import json

    text = (raw or "").strip()
    if text.startswith("```"):
        lines = text.splitlines()
        if len(lines) >= 3:
            text = "\n".join(lines[1:-1]).strip()
            if text.lower().startswith("json"):
                text = text[4:].strip()
    data = None
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        m = re.search(r"\[.*\]", text, flags=re.DOTALL)
        if m:
            try:
                data = json.loads(m.group(0))
            except json.JSONDecodeError:
                data = None
    out: dict[int | str, str] = {}
    if not isinstance(data, list):
        return out
    for item in data:
        if not isinstance(item, dict):
            continue
        zh = str(item.get("zh") or "").strip()
        if not zh:
            continue
        if "i" in item:
            try:
                out[int(item["i"])] = zh
            except (TypeError, ValueError):
                pass
        en = str(item.get("en") or "").strip().lower()
        if en:
            out[en] = zh
    return out
