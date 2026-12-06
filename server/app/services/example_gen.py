"""Batch-generate example sentences for textbook word/phrase entries via LLM."""

from __future__ import annotations

import json
import logging
import re
from dataclasses import dataclass

from app.db.models import WordEntryKind
from app.services import volc_llm
from app.services.content_import import entry_en_key

logger = logging.getLogger(__name__)

_BATCH_SIZE = 16

_SYSTEM = (
    "你是小学英语教研助手。为给定英文单词或短语各生成一句简单例句，并给出中文翻译。\n"
    "硬性要求：\n"
    "1) 例句必须包含目标英文（可用合理词形变化）\n"
    "2) 例句简短、口语化，适合小学低年级（大约 5-12 个英文词）\n"
    "3) 内容积极、适龄\n"
    "4) 只返回 JSON 数组，不要 markdown，不要其它说明\n"
    '数组元素格式：{"en":"原词","example_en":"...","example_zh":"..."}\n'
    "必须为输入中的每一个 en 都返回一项。"
)


@dataclass(frozen=True)
class ExampleNeed:
    en: str
    zh: str = ""
    kind: WordEntryKind | str = WordEntryKind.word


@dataclass(frozen=True)
class ExamplePair:
    example_en: str
    example_zh: str


def needs_example(kind: WordEntryKind | str, en: str, example_en: str = "") -> bool:
    if (example_en or "").strip():
        return False
    kind_val = kind.value if isinstance(kind, WordEntryKind) else str(kind or "word")
    if kind_val == WordEntryKind.sentence.value:
        return False
    text = (en or "").strip()
    if not text:
        return False
    # Already a long clause — treat as sentence content, skip auto example.
    if len(text.split()) >= 6:
        return False
    return True


def _extract_json_array(raw: str) -> list[dict]:
    text = (raw or "").strip()
    if text.startswith("```"):
        lines = text.splitlines()
        if len(lines) >= 3:
            text = "\n".join(lines[1:-1]).strip()
            if text.lower().startswith("json"):
                text = text[4:].strip()
    try:
        data = json.loads(text)
        if isinstance(data, list):
            return [x for x in data if isinstance(x, dict)]
        if isinstance(data, dict) and isinstance(data.get("items"), list):
            return [x for x in data["items"] if isinstance(x, dict)]
    except json.JSONDecodeError:
        pass
    match = re.search(r"\[.*\]", text, flags=re.DOTALL)
    if not match:
        return []
    try:
        data = json.loads(match.group(0))
    except json.JSONDecodeError:
        return []
    if isinstance(data, list):
        return [x for x in data if isinstance(x, dict)]
    return []


async def _generate_batch(items: list[ExampleNeed]) -> dict[str, ExamplePair]:
    payload = [
        {
            "en": item.en.strip(),
            "zh": (item.zh or "").strip(),
            "kind": item.kind.value if isinstance(item.kind, WordEntryKind) else str(item.kind),
        }
        for item in items
        if item.en.strip()
    ]
    if not payload:
        return {}
    user = "请为下列词条生成例句：\n" + json.dumps(payload, ensure_ascii=False)
    raw = await volc_llm.chat(
        messages=[{"role": "user", "content": user}],
        system_prompt=_SYSTEM,
        temperature=0.3,
    )
    out: dict[str, ExamplePair] = {}
    for row in _extract_json_array(raw):
        en = str(row.get("en") or "").strip()
        example_en = str(row.get("example_en") or "").strip()
        example_zh = str(row.get("example_zh") or "").strip()
        if not en or not example_en:
            continue
        out[entry_en_key(en)] = ExamplePair(
            example_en=example_en[:512],
            example_zh=example_zh[:512],
        )
    return out


async def generate_examples(items: list[ExampleNeed]) -> dict[str, ExamplePair]:
    """Return map keyed by normalized English -> example pair."""
    if not volc_llm.is_configured():
        raise volc_llm.VolcLlmNotConfiguredError(
            "大模型未配置：请在 server/.env 填写 VOLC_ARK_API_KEY / VOLC_ARK_MODEL_ID"
        )
    targets = [i for i in items if needs_example(i.kind, i.en)]
    if not targets:
        return {}

    result: dict[str, ExamplePair] = {}
    for start in range(0, len(targets), _BATCH_SIZE):
        chunk = targets[start : start + _BATCH_SIZE]
        try:
            generated = await _generate_batch(chunk)
        except Exception as exc:  # noqa: BLE001
            logger.warning("example batch failed start=%s err=%s", start, exc)
            continue
        result.update(generated)
        # Fallback: if model ignored keys, retry missing one-by-one is too slow;
        # leave empty for admin to fill later.
    return result
