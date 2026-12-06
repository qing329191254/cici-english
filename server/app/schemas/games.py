from pydantic import BaseModel, Field


class GameCatalogOut(BaseModel):
    id: int
    key: str
    title: str
    cover_url: str | None = None
    is_published: bool = True
    sort_order: int = 0


class GameCatalogPublicOut(BaseModel):
    """App 目录：仅已上架项。"""

    key: str
    title: str
    cover_url: str | None = None
    sort_order: int = 0


class GameCatalogUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=64)
    is_published: bool | None = None
    sort_order: int | None = None
    clear_cover: bool | None = None
