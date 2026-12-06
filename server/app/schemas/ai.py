from pydantic import BaseModel, Field


class ChatMessageIn(BaseModel):
    role: str
    content: str


class ChatRequest(BaseModel):
    messages: list[ChatMessageIn] = Field(min_length=1)
    system_prompt: str | None = None
    focus_word: str | None = None
    temperature: float = 0.7


class ChatOut(BaseModel):
    reply: str
    model: str


class AiStatusOut(BaseModel):
    configured: bool
    model_id: str = ""


class TranslateRequest(BaseModel):
    text: str = Field(min_length=1, max_length=2000)


class TranslateOut(BaseModel):
    translation: str
    model: str = ""


class DefineRequest(BaseModel):
    word: str = Field(min_length=1, max_length=80)


class DefineOut(BaseModel):
    word: str
    meaning: str
    phonetic: str = ""
    phonetic_uk: str = ""
    phonetic_us: str = ""
    tags: str = ""
    model: str = ""
    source: str = ""  # ecdict | llm


class SuggestRequest(BaseModel):
    text: str = Field(min_length=1, max_length=2000)


class SuggestYours(BaseModel):
    en: str
    zh: str = ""
    native_comment: str = ""


class SuggestStyle(BaseModel):
    en: str
    zh: str = ""
    analysis: list[str] = Field(default_factory=list)


class SuggestPronunciation(BaseModel):
    tips: list[str] = Field(default_factory=list)
    highlight_words: list[str] = Field(default_factory=list)


class SuggestOut(BaseModel):
    yours: SuggestYours
    natural: SuggestStyle
    formal: SuggestStyle
    pronunciation: SuggestPronunciation = Field(default_factory=SuggestPronunciation)
    model: str = ""
