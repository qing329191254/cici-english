"""火山方舟 Chat Completions：口语陪练大模型。"""

from __future__ import annotations

import logging
from typing import Any

import httpx

from app.core.config import settings

logger = logging.getLogger(__name__)

DEFAULT_SYSTEM = (
    "You are a friendly English speaking coach for Chinese learners. "
    "Prefer short English replies and ask one gentle follow-up. "
    "Correct only key mistakes briefly. Keep content age-appropriate."
)


class VolcLlmNotConfiguredError(RuntimeError):
    pass


class VolcLlmError(RuntimeError):
    def __init__(self, message: str, *, detail: object = None):
        super().__init__(message)
        self.detail = detail


def is_configured() -> bool:
    return bool(settings.volc_ark_api_key and settings.volc_ark_model_id)


def _require_configured() -> None:
    if not is_configured():
        raise VolcLlmNotConfiguredError(
            "大模型未配置：请在 server/.env 填写 VOLC_ARK_API_KEY / VOLC_ARK_MODEL_ID"
        )


def _normalize_messages(
    messages: list[dict[str, str]],
    *,
    system_prompt: str | None,
    focus_word: str | None,
) -> list[dict[str, str]]:
    system = (system_prompt or "").strip() or DEFAULT_SYSTEM
    if focus_word and focus_word.strip():
        system = (
            f"{system}\n"
            f'Encourage the learner to naturally use the word "{focus_word.strip()}" '
            "when suitable; if unused after a few turns, gently remind them."
        )

    cleaned: list[dict[str, str]] = [{"role": "system", "content": system}]
    for item in messages:
        role = (item.get("role") or "").strip().lower()
        content = (item.get("content") or "").strip()
        if not content:
            continue
        if role in {"user", "learner", "student"}:
            cleaned.append({"role": "user", "content": content})
        elif role in {"assistant", "coach", "ai"}:
            cleaned.append({"role": "assistant", "content": content})
        elif role == "system":
            # 额外 system 拼到主 system
            cleaned[0]["content"] = f"{cleaned[0]['content']}\n{content}"
    if len(cleaned) < 2:
        raise VolcLlmError("消息列表不能为空")
    # 限制上下文长度，避免超长
    if len(cleaned) > 25:
        head = cleaned[:1]
        tail = cleaned[-(24):]
        cleaned = head + tail
    return cleaned


async def chat(
    *,
    messages: list[dict[str, str]],
    system_prompt: str | None = None,
    focus_word: str | None = None,
    temperature: float = 0.7,
) -> str:
    _require_configured()
    payload_messages = _normalize_messages(
        messages,
        system_prompt=system_prompt,
        focus_word=focus_word,
    )

    url = f"{settings.volc_ark_base_url.rstrip('/')}/chat/completions"
    headers = {
        "Authorization": f"Bearer {settings.volc_ark_api_key}",
        "Content-Type": "application/json",
    }
    body: dict[str, Any] = {
        "model": settings.volc_ark_model_id,
        "messages": payload_messages,
        "temperature": max(0.0, min(1.5, float(temperature))),
        # 少儿口语陪练优先短回复、低延迟，关闭深度思考
        "thinking": {"type": "disabled"},
    }

    async with httpx.AsyncClient(timeout=60.0) as client:
        resp = await client.post(url, headers=headers, json=body)

    try:
        data = resp.json()
    except Exception as exc:  # noqa: BLE001
        raise VolcLlmError(
            f"大模型返回非 JSON（HTTP {resp.status_code}）",
            detail=resp.text[:800],
        ) from exc

    if resp.status_code >= 400:
        err = data.get("error") if isinstance(data, dict) else None
        if isinstance(err, dict):
            msg = err.get("message") or err.get("code") or str(err)
        else:
            msg = data.get("message") if isinstance(data, dict) else None
        raise VolcLlmError(str(msg or f"大模型调用失败（HTTP {resp.status_code}）"), detail=data)

    try:
        content = data["choices"][0]["message"]["content"]
    except (KeyError, IndexError, TypeError) as exc:
        raise VolcLlmError("大模型返回格式异常", detail=data) from exc

    text = (content or "").strip()
    if not text:
        raise VolcLlmError("大模型未返回有效内容", detail=data)
    return text
