from app.api.avatar_util import resolve_avatar_preset, signed_avatar_url
from app.db.models import User
from app.schemas.users import UserOut


def user_to_out(user: User, *, online: bool = False) -> UserOut:
    return UserOut(
        id=user.id,
        username=user.username,
        role=user.role,
        nickname=user.nickname or user.username,
        points=user.points,
        is_active=user.is_active,
        class_name=user.class_name,
        age=user.age,
        avatar_preset=resolve_avatar_preset(user),
        avatar_url=signed_avatar_url(user.avatar_key),
        online=online,
        created_at=user.created_at,
    )
