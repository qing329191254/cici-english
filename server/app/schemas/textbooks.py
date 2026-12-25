from datetime import datetime

from pydantic import BaseModel, Field

from app.schemas.words import WordEntryOut


class TextbookUnitOut(BaseModel):
    id: int
    title: str
    sort_order: int = 0
    entries: list[WordEntryOut] = Field(default_factory=list)


class TextbookOut(BaseModel):
    id: int
    title: str
    series: str = ""
    subtitle: str = ""
    sort_order: int = 0
    updated_at: datetime | None = None
    units: list[TextbookUnitOut] = Field(default_factory=list)

    model_config = {"from_attributes": True}


class TextbookCreate(BaseModel):
    title: str = Field(min_length=1, max_length=128)
    series: str = Field(default="", max_length=64)
    subtitle: str = Field(default="", max_length=256)
    sort_order: int = 0


class TextbookUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=128)
    series: str | None = Field(default=None, max_length=64)
    subtitle: str | None = Field(default=None, max_length=256)
    sort_order: int | None = None


class TextbookUnitCreate(BaseModel):
    title: str = Field(min_length=1, max_length=128)
    sort_order: int = 0


class TextbookUnitUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=128)
    sort_order: int | None = None


class BookImportSampleItem(BaseModel):
    en: str
    zh: str = ""


class BookImportUnitPreview(BaseModel):
    title: str
    entry_count: int
    sample_ens: list[str] = Field(default_factory=list)
    sample_items: list[BookImportSampleItem] = Field(default_factory=list)
    existing_count: int = 0
    incoming_count: int = 0
    will_conflict: bool = False


class BookImportPreview(BaseModel):
    format: str
    suggested_title: str
    filename: str = ""
    entry_count: int
    unit_count: int
    units: list[BookImportUnitPreview] = Field(default_factory=list)
    conflict_unit_count: int = 0
    warning: str = ""


class BookImportResult(BaseModel):
    format: str
    book_id: int
    book_title: str
    created_book: bool = False
    strategy: str
    destination: str
    units_created: int = 0
    units_matched: int = 0
    entries_created: int = 0
    entries_skipped: int = 0
    entries_removed: int = 0
    examples_filled: int = 0
    unit_titles: list[str] = Field(default_factory=list)
    batch_id: int | None = None
    undo_until: datetime | None = None


class FillExamplesRequest(BaseModel):
    entry_ids: list[int] | None = None
    overwrite: bool = False


class FillExamplesResult(BaseModel):
    filled: int = 0
    skipped: int = 0
    failed: int = 0


class BookImportBatchOut(BaseModel):
    id: int
    book_id: int
    book_title: str = ""
    created_book: bool = False
    format: str
    strategy: str
    destination: str
    filename: str = ""
    created_at: datetime | None = None
    undo_until: datetime | None = None
    undone_at: datetime | None = None
    can_undo: bool = False
    entries_created: int = 0
