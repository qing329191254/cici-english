from pydantic import BaseModel, Field


class LegalDocOut(BaseModel):
    slug: str
    title: str
    updated_at: str
    body: str
    public_path: str


class LegalDocUpdate(BaseModel):
    title: str = Field(min_length=1, max_length=80)
    updated_at: str = Field(min_length=1, max_length=32)
    body: str = Field(min_length=1, max_length=100_000)
