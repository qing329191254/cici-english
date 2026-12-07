from pydantic import BaseModel, Field, model_validator

from app.db.models import WordEntryKind


class WordEntryBase(BaseModel):
    en: str = Field(min_length=1, max_length=256)
    zh: str = Field(default="", max_length=256)
    ipa_uk: str = Field(default="", max_length=128)
    ipa_us: str = Field(default="", max_length=128)
    example_en: str = Field(default="", max_length=512)
    example_zh: str = Field(default="", max_length=512)
    image_key: str | None = Field(default=None, max_length=512)
    kind: WordEntryKind = WordEntryKind.word
    sort_order: int = 0


class WordEntryOut(WordEntryBase):
    id: int
    image_url: str | None = None

    model_config = {"from_attributes": True}

    @model_validator(mode="after")
    def attach_image_url(self) -> "WordEntryOut":
        if self.image_url or not self.image_key:
            return self
        from app.core.oss import public_media_url

        self.image_url = public_media_url(self.image_key)
        return self


class WordEntryCreate(WordEntryBase):
    pass


class WordEntryUpdate(BaseModel):
    en: str | None = Field(default=None, min_length=1, max_length=256)
    zh: str | None = Field(default=None, max_length=256)
    ipa_uk: str | None = Field(default=None, max_length=128)
    ipa_us: str | None = Field(default=None, max_length=128)
    example_en: str | None = Field(default=None, max_length=512)
    example_zh: str | None = Field(default=None, max_length=512)
    image_key: str | None = None
    kind: WordEntryKind | None = None
    sort_order: int | None = None
