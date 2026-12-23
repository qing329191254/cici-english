from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import decode_access_token
from app.db.models import User, UserRole
from app.db.session import get_db

security = HTTPBearer(auto_error=False)

REVOKE_LOGIN = "login"
REVOKE_PASSWORD_CHANGED = "password_changed"
REVOKE_PASSWORD_RESET = "password_reset"
REVOKE_ACCOUNT_DELETED = "account_deleted"

_REVOKED_DETAILS = {
    REVOKE_PASSWORD_CHANGED: "密码已修改，请用新密码重新登录",
    REVOKE_PASSWORD_RESET: "密码已被重置，请用新密码重新登录",
}
# App 按「其他设备」「重新登录」原样展示 detail，新增文案需保留「重新登录」
_DEFAULT_REVOKED_DETAIL = "账号已在其他设备登录，请重新登录"


def revoke_sessions(user: User, reason: str) -> None:
    user.token_version = int(user.token_version or 0) + 1
    user.token_revoke_reason = reason


def _revoked_detail(user: User) -> str:
    return _REVOKED_DETAILS.get(user.token_revoke_reason or "", _DEFAULT_REVOKED_DETAIL)


async def get_current_user_optional(
    credentials: HTTPAuthorizationCredentials | None = Depends(security),
    db: AsyncSession = Depends(get_db),
) -> User | None:
    if credentials is None or not credentials.credentials:
        return None
    payload = decode_access_token(credentials.credentials)
    if payload is None:
        return None
    username = payload.get("sub")
    if not username:
        return None
    result = await db.execute(select(User).where(User.username == username))
    user = result.scalar_one_or_none()
    if user is None or not user.is_active:
        return None
    token_ver = int(payload.get("ver", 0) or 0)
    if token_ver != int(user.token_version or 0):
        return None
    return user


async def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(security),
    db: AsyncSession = Depends(get_db),
) -> User:
    if credentials is None or not credentials.credentials:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="未登录",
            headers={"WWW-Authenticate": "Bearer"},
        )
    payload = decode_access_token(credentials.credentials)
    if payload is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="登录已失效，请重新登录",
            headers={"WWW-Authenticate": "Bearer"},
        )
    username = payload.get("sub")
    if not username:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="登录已失效，请重新登录",
            headers={"WWW-Authenticate": "Bearer"},
        )
    result = await db.execute(select(User).where(User.username == username))
    user = result.scalar_one_or_none()
    if user is None or not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="登录已失效，请重新登录",
            headers={"WWW-Authenticate": "Bearer"},
        )
    token_ver = int(payload.get("ver", 0) or 0)
    if token_ver != int(user.token_version or 0):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=_revoked_detail(user),
            headers={"WWW-Authenticate": "Bearer"},
        )
    return user


async def require_admin(user: User = Depends(get_current_user)) -> User:
    if user.role != UserRole.admin:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="需要管理员权限")
    return user


async def require_teacher(user: User = Depends(get_current_user)) -> User:
    if user.role not in (UserRole.teacher, UserRole.admin):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="需要老师权限")
    return user
