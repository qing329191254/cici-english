from pydantic import BaseModel, Field

from app.db.models import WordEntryKind


class WordEntryBase(BaseModel):
    en: str = Field(min_length=1, max_length=256)
    zh: str = Field(default="", max_length=256)
    ipa_uk: str = Field(default="", max_length=128)
    ipa_us: str = Field(default="", max_length=128)
    example_en: str = Field(default="", max_length=512)
    example_zh: str = Field(default="", max_length=512)
    kind: WordEntryKind = WordEntryKind.word
    sort_order: int = 0


class WordEntryOut(WordEntryBase):
    id: int

    model_config = {"from_attributes": True}


class WordEntryCreate(WordEntryBase):
    pass


class WordEntryUpdate(BaseModel):
    en: str | None = Field(default=None, min_length=1, max_length=256)
    zh: str | None = Field(default=None, max_length=256)
    ipa_uk: str | None = Field(default=None, max_length=128)
    ipa_us: str | None = Field(default=None, max_length=128)
    example_en: str | None = Field(default=None, max_length=512)
    example_zh: str | None = Field(default=None, max_length=512)
    kind: WordEntryKind | None = None
    sort_order: int | None = None