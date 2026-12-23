from datetime import datetime

from pydantic import BaseModel, Field

from app.db.models import UserRole


class LoginRequest(BaseModel):
    username: str = Field(min_length=1, max_length=64)
    password: str = Field(min_length=1, max_length=128)


class ResetPasswordRequest(BaseModel):
    """运营重置密码：新密码由后台页面生成或填写，服务端不带默认值。"""

    password: str = Field(min_length=4, max_length=128)


class ChangePasswordRequest(BaseModel):
    old_password: str = Field(min_length=1, max_length=128)
    new_password: str = Field(min_length=4, max_length=128)


class DeleteAccountRequest(BaseModel):
    password: str = Field(min_length=1, max_length=128)


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    role: str
    user_id: int
    nickname: str
    points: int = 0
    class_name: str | None = None
    age: int | None = None
    avatar_preset: str = ""
    avatar_url: str | None = None


class UserOut(BaseModel):
    id: int
    username: str
    role: UserRole
    nickname: str
    points: int
    is_active: bool
    class_name: str | None = None
    age: int | None = None
    avatar_preset: str = ""
    avatar_url: str | None = None
    online: bool = False
    created_at: datetime | None = None

    model_config = {"from_attributes": True}


class ProfilePatch(BaseModel):
    nickname: str | None = Field(default=None, max_length=64)
    class_name: str | None = Field(default=None, max_length=64)
    age: int | None = Field(default=None, ge=1, le=120)
    avatar_preset: str | None = Field(default=None, max_length=32)
    clear_avatar: bool | None = None


class UserCreate(BaseModel):
    username: str = Field(min_length=1, max_length=64)
    password: str = Field(min_length=4, max_length=128)
    role: UserRole = UserRole.student
    nickname: str = Field(default="", max_length=64)
    class_name: str | None = Field(default=None, max_length=64)


class UserUpdate(BaseModel):
    nickname: str | None = Field(default=None, max_length=64)
    role: UserRole | None = None
    class_name: str | None = Field(default=None, max_length=64)
    is_active: bool | None = None
    password: str | None = Field(default=None, min_length=4, max_length=128)
