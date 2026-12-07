from datetime import datetime

from pydantic import BaseModel, Field


class TeacherGroupMemberOut(BaseModel):
    student_id: int
    username: str = ""
    nickname: str = ""
    points: int = 0
    avatar_id: str = "face_blue"
    avatar_url: str | None = None


class TeacherGroupOut(BaseModel):
    id: int
    name: str
    sort_order: int = 0
    member_ids: list[int] = Field(default_factory=list)
    members: list[TeacherGroupMemberOut] = Field(default_factory=list)
    created_at: datetime | None = None

    model_config = {"from_attributes": True}


class TeacherGroupCreate(BaseModel):
    name: str = Field(min_length=1, max_length=64)
    sort_order: int = 0
    member_ids: list[int] = Field(default_factory=list)


class TeacherGroupUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=64)
    sort_order: int | None = None


class TeacherGroupMembersPut(BaseModel):
    member_ids: list[int] = Field(default_factory=list)
