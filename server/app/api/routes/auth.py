from __future__ import annotations

import uuid
from pathlib import PurePosixPath

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.avatar_util import resolve_avatar_preset, signed_avatar_url
from app.api.deps import (
    REVOKE_ACCOUNT_DELETED,
    REVOKE_LOGIN,
    REVOKE_PASSWORD_CHANGED,
    get_current_user,
    revoke_sessions,
)
from app.api.user_out import user_to_out
from app.core import oss
from app.core.media_process import compress_image
from app.core.security import create_access_token, hash_password, verify_password
from app.db.cascade import delete_cascade
from app.db.models import User, UserRole
from app.db.session import get_db
from app.schemas.users import (
    ChangePasswordRequest,
    DeleteAccountRequest,
    LoginRequest,
    ProfilePatch,
    TokenResponse,
    UserOut,
)

router = APIRouter(prefix="/auth", tags=["auth"])

_ALLOWED_AVATAR_TYPES = {
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
    "image/gif": ".gif",
}
_MAX_AVATAR_BYTES = 2 * 1024 * 1024
_AVATAR_MAX_SIDE = 512


def _token_response(user: User, token: str) -> TokenResponse:
    return TokenResponse(
        access_token=token,
        role=user.role.value,
        user_id=user.id,
        nickname=user.nickname or user.username,
        points=user.points,
        class_name=user.class_name,
        age=user.age,
        avatar_preset=resolve_avatar_preset(user),
        avatar_url=signed_avatar_url(user.avatar_key),
    )


@router.post("/login", response_model=TokenResponse)
async def login(body: LoginRequest, db: AsyncSession = Depends(get_db)):
    result = await db.execute(select(User).where(User.username == body.username.strip()))
    user = result.scalar_one_or_none()
    if user is None or not verify_password(body.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="手机号或密码错误",
        )
    if not user.is_active:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="账号已禁用")

    # App（学生/老师）单设备登录：递增版本，旧设备 JWT 立即失效。
    # 运营后台管理员允许多端同时在线，登录不 bump。
    if user.role != UserRole.admin:
        revoke_sessions(user, REVOKE_LOGIN)
        await db.commit()
        await db.refresh(user)

    token = create_access_token(
        subject=user.username,
        role=user.role.value,
        token_version=int(user.token_version or 0),
    )
    return _token_response(user, token)


@router.post("/change-password")
async def change_password(
    body: ChangePasswordRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    if not verify_password(body.old_password, user.password_hash):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="原密码不正确")
    new_password = body.new_password.strip()
    if len(new_password) < 4:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="新密码至少 4 位")
    if verify_password(new_password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="新密码不能与原密码相同",
        )
    user.password_hash = hash_password(new_password)
    # 改密后作废其他设备会话；当前设备需重新登录（App 改密成功后会退出）
    revoke_sessions(user, REVOKE_PASSWORD_CHANGED)
    await db.commit()
    return {"ok": True}


@router.post("/delete-account")
async def delete_account(
    body: DeleteAccountRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """用户自助注销：校验密码后删除账号及级联个人数据。"""
    if user.role == UserRole.admin:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="管理员账号请联系系统维护人员处理",
        )
    if not verify_password(body.password, user.password_hash):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="密码不正确")

    avatar_key = (user.avatar_key or "").strip() or None
    revoke_sessions(user, REVOKE_ACCOUNT_DELETED)
    await db.flush()
    await delete_cascade(db, User.__table__, User.id == user.id)
    await db.commit()

    if avatar_key and oss.is_configured():
        try:
            oss.delete_object(avatar_key)
        except Exception:
            pass

    return {"ok": True}


@router.get("/me", response_model=UserOut)
async def me(user: User = Depends(get_current_user)):
    return user_to_out(user, online=True)


@router.patch("/me", response_model=UserOut)
async def patch_me(
    body: ProfilePatch,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    fields_set = body.model_fields_set
    if "nickname" in fields_set:
        if body.nickname is None:
            user.nickname = user.username
        else:
            nick = body.nickname.strip()
            user.nickname = nick or user.username
    if "class_name" in fields_set:
        if body.class_name is None:
            user.class_name = None
        else:
            user.class_name = body.class_name.strip() or None
    if "age" in fields_set:
        user.age = body.age
    if "avatar_preset" in fields_set and body.avatar_preset is not None:
        user.avatar_preset = body.avatar_preset.strip()
    if body.clear_avatar:
        user.avatar_key = None
    await db.commit()
    await db.refresh(user)
    return user_to_out(user, online=True)


@router.post("/avatar", response_model=UserOut)
async def upload_avatar(
    file: UploadFile = File(...),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    if not oss.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="OSS 未配置，无法上传头像",
        )

    content_type = (file.content_type or "").split(";")[0].strip().lower()
    ext = _ALLOWED_AVATAR_TYPES.get(content_type)
    if ext is None:
        suffix = PurePosixPath(file.filename or "").suffix.lower()
        if suffix in {".jpg", ".jpeg"}:
            ext = ".jpg"
            content_type = "image/jpeg"
        elif suffix == ".png":
            ext = ".png"
            content_type = "image/png"
        elif suffix == ".webp":
            ext = ".webp"
            content_type = "image/webp"
        elif suffix == ".gif":
            ext = ".gif"
            content_type = "image/gif"
        else:
            raise HTTPException(status_code=400, detail="仅支持 jpg / png / webp / gif 头像")

    data = await file.read()
    if not data:
        raise HTTPException(status_code=400, detail="空文件")
    if len(data) > _MAX_AVATAR_BYTES:
        raise HTTPException(status_code=400, detail="头像不能超过 2MB")

    try:
        data, content_type, ext = compress_image(data, max_side=_AVATAR_MAX_SIDE)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=400, detail=f"头像无法解析: {exc}") from exc

    key = oss.object_key("users", "avatars", f"{user.id}_{uuid.uuid4().hex}{ext}")
    try:
        oss.upload_bytes(key, data, content_type=content_type)
    except oss.OssNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"头像上传失败: {exc}",
        ) from exc

    user.avatar_key = key
    await db.commit()
    await db.refresh(user)
    return user_to_out(user, online=True)


@router.delete("/avatar", response_model=UserOut)
async def clear_avatar(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    user.avatar_key = None
    await db.commit()
    await db.refresh(user)
    return user_to_out(user, online=True)
