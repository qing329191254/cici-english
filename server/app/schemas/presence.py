from pydantic import BaseModel, Field

from app.db.models import PresenceStatus, UserRole


class PresenceHeartbeatIn(BaseModel):
    status: PresenceStatus = PresenceStatus.idle


class PresenceOut(BaseModel):
    status: PresenceStatus
    last_seen_at: str | None = None


class DirectoryUserOut(BaseModel):
    id: int
    username: str
    nickname: str
    role: UserRole
    status: PresenceStatus
    avatar_id: str = Field(
        default="face_blue",
        description="客户端预设头像 id",
    )
    avatar_url: str | None = None
    is_active: bool = True
    class_name: str | None = None
    points: int = 0
