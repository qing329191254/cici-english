from datetime import datetime

from pydantic import BaseModel, Field

from app.schemas.words import WordEntryCreate, WordEntryOut


class TeacherWordSetOut(BaseModel):
    id: int
    teacher_id: int
    title: str
    subtitle: str = ""
    created_at: datetime | None = None
    updated_at: datetime | None = None
    entries: list[WordEntryOut] = Field(default_factory=list)

    model_config = {"from_attributes": True}


class TeacherWordSetCreate(BaseModel):
    title: str = Field(min_length=1, max_length=128)
    subtitle: str = Field(default="", max_length=256)


class TeacherWordSetUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=128)
    subtitle: str | None = Field(default=None, max_length=256)


class TeacherWordSetEntriesReplace(BaseModel):
    entries: list[WordEntryCreate] = Field(default_factory=list)