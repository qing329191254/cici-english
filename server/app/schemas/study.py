from datetime import datetime

from pydantic import BaseModel, Field


class StudyEventCreate(BaseModel):
    title: str = Field(min_length=1, max_length=128)
    subtitle: str = Field(default="", max_length=256)
    result: str = Field(default="", max_length=256)
    kind: str = Field(default="", max_length=32)


class StudyEventOut(BaseModel):
    id: int
    title: str
    subtitle: str = ""
    result: str = ""
    kind: str = ""
    created_at: datetime

    model_config = {"from_attributes": True}


class StudyEventPageOut(BaseModel):
    items: list[StudyEventOut]
    has_more: bool
    offset: int
    limit: int


class SpeakScoreCreate(BaseModel):
    word_set_id: int | None = None
    word: str = Field(min_length=1, max_length=256)
    score: float = Field(ge=0, le=100)
    pronunciation: float | None = Field(default=None, ge=0, le=100)
    fluency: float | None = Field(default=None, ge=0, le=100)
    integrity: float | None = Field(default=None, ge=0, le=100)
    wrong_count: int = Field(default=0, ge=0)


class SpeakScoreOut(BaseModel):
    id: int
    word_set_id: int | None = None
    word: str
    score: float
    pronunciation: float | None = None
    fluency: float | None = None
    integrity: float | None = None
    wrong_count: int = 0
    created_at: datetime

    model_config = {"from_attributes": True}


class SpeakScoreEventOut(BaseModel):
    id: int
    word: str
    word_set_id: int | None = None
    score: float
    pronunciation: float | None = None
    fluency: float | None = None
    integrity: float | None = None
    created_at: datetime

    model_config = {"from_attributes": True}


class SpeechReportOut(BaseModel):
    overall_avg: float
    pronunciation_avg: float | None = None
    fluency_avg: float | None = None
    integrity_avg: float | None = None
    sample_count: int
    dimension_sample_count: int = 0
    period_days: int = 7
    speak_pass_score: int = 60
    low_score_words: list[str]
    wrong_words: list[str]
    recent_events: list[SpeakScoreEventOut] = Field(default_factory=list)


class WordFavoriteCreate(BaseModel):
    en: str = Field(min_length=1, max_length=256)
    zh: str = Field(default="", max_length=512)
    ipa: str = Field(default="", max_length=128)
    source_type: str = Field(default="other", max_length=32)
    source_title: str = Field(default="其它", max_length=256)


class WordFavoriteOut(BaseModel):
    id: int
    word_key: str
    en: str
    zh: str = ""
    ipa: str = ""
    source_type: str = "other"
    source_title: str = "其它"
    created_at: datetime

    model_config = {"from_attributes": True}


class WordFavoritePageOut(BaseModel):
    items: list[WordFavoriteOut]
    has_more: bool
    offset: int
    limit: int
    total: int