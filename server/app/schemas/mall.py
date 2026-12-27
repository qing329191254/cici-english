from datetime import datetime

from pydantic import BaseModel, Field

from app.db.models import MallGiftKind, MallOrderStatus


class PointsLedgerOut(BaseModel):
    id: int
    delta: int
    title: str
    created_at: datetime
    actor_user_id: int | None = None

    model_config = {"from_attributes": True}


class PointsLedgerPageOut(BaseModel):
    items: list[PointsLedgerOut]
    has_more: bool
    offset: int
    limit: int


class AdminPointsLedgerOut(BaseModel):
    id: int
    user_id: int
    delta: int
    title: str
    created_at: datetime
    actor_user_id: int | None = None
    actor_username: str = ""
    actor_nickname: str = ""


class AdminPointsLedgerPageOut(BaseModel):
    items: list[AdminPointsLedgerOut]
    has_more: bool
    offset: int
    limit: int
    points: int = 0


class PointsAdjustRequest(BaseModel):
    username: str | None = Field(default=None, max_length=64)
    user_id: int | None = None
    delta: int = Field(..., description="非零整数，正数加分、负数扣分")
    title: str = Field(min_length=1, max_length=128)


class PointsSettingsOut(BaseModel):
    homework_submit_points: int


class PointsSettingsUpdate(BaseModel):
    homework_submit_points: int = Field(ge=0, le=100)


class TeacherPointsAdjustOut(BaseModel):
    id: int
    student_user_id: int
    student_username: str = ""
    student_nickname: str = ""
    delta: int
    title: str
    created_at: datetime


class TeacherPointsAdjustPageOut(BaseModel):
    items: list[TeacherPointsAdjustOut]
    has_more: bool
    offset: int
    limit: int


class MallGiftOut(BaseModel):
    id: int
    slug: str
    title: str
    cost: int
    kind: MallGiftKind
    description: str = ""
    stock: int
    enabled: bool = True
    sort_order: int = 0
    icon_url: str | None = None

    model_config = {"from_attributes": True}


class MallGiftCreate(BaseModel):
    """slug 可选：运营后台不展示，服务端自动生成。"""

    slug: str | None = Field(default=None, max_length=64)
    title: str = Field(min_length=1, max_length=128)
    cost: int = Field(ge=0)
    kind: MallGiftKind = MallGiftKind.offline
    description: str = ""
    stock: int = Field(default=99, ge=0)
    enabled: bool = True
    sort_order: int = 0


class MallGiftUpdate(BaseModel):
    slug: str | None = Field(default=None, min_length=1, max_length=64)
    title: str | None = Field(default=None, min_length=1, max_length=128)
    cost: int | None = Field(default=None, ge=0)
    kind: MallGiftKind | None = None
    description: str | None = None
    stock: int | None = Field(default=None, ge=0)
    enabled: bool | None = None
    sort_order: int | None = None
    clear_icon: bool | None = None


class MallRedeemRequest(BaseModel):
    gift_id: int


class MallOrderOut(BaseModel):
    id: int
    gift_id: int
    gift_slug: str = ""
    gift_title: str
    cost: int
    kind: MallGiftKind
    status: MallOrderStatus
    verify_code: str
    created_at: datetime
    verified_at: datetime | None = None
    user_id: int | None = None
    username: str = ""
    nickname: str = ""
    user_deleted: bool = False

    model_config = {"from_attributes": True}


class MallOrderPageOut(BaseModel):
    items: list[MallOrderOut]
    has_more: bool
    offset: int
    limit: int
    pending_count: int = 0