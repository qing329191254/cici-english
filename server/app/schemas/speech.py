from typing import Any

from pydantic import BaseModel, Field


class SpeechWarrantOut(BaseModel):
    warrant_id: str
    expire_at: int
    configured: bool = True


class SpeechPhonemeOut(BaseModel):
    symbol: str
    ipa: str
    score: int = Field(ge=0, le=100)
    error: bool = False


class SpeechEvalOut(BaseModel):
    overall: int = Field(ge=0, le=100)
    rank: int = 100
    accuracy: int | None = None
    fluency: int | None = None
    integrity: int | None = None
    pronunciation: int | None = None
    rhythm: int | None = None
    core_type: str
    ref_text: str
    warrant_id: str
    record_id: str | None = None
    details: Any | None = None
    phonemes: list[SpeechPhonemeOut] = Field(default_factory=list)
    speak_pass_score: int = 60
    recording_sync_error: str | None = None


class SpeechStatusOut(BaseModel):
    configured: bool
    oral_eval_configured: bool = False
    tts_configured: bool = False
    asr_configured: bool = False


class SpeechTtsRequest(BaseModel):
    text: str
    accent: str | None = None
    gender: str | None = None
    language_code: str | None = None
    voice_id: str | None = None
    speed: float = 1.0


class SpeechAsrOut(BaseModel):
    text: str
    language: str = "en-US"
