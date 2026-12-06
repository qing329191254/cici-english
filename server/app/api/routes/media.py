"""经 ECS 反代下发 OSS 对象，避免手机直连 OSS 外网下行计费。"""

from __future__ import annotations

from fastapi import APIRouter, HTTPException, Query, status
from fastapi.responses import StreamingResponse

from app.core import oss

router = APIRouter(tags=["media"])


@router.get("/media/{key:path}")
async def get_media(
    key: str,
    e: int = Query(..., description="签名过期 unix 时间戳"),
    s: str = Query(..., description="HMAC 签名"),
):
    key = oss.normalize_object_key(key)
    if not oss.is_allowed_media_key(key):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="资源不存在")
    if not oss.verify_media_sig(key, e, s):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="链接无效或已过期")
    if not oss.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="媒体存储未配置",
        )

    try:
        chunks, content_type, content_length = oss.iter_object(key)
    except oss.OssNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except Exception as exc:  # noqa: BLE001
        # 含 NoSuchKey / UserDisable 等
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="资源不可用",
        ) from exc

    headers: dict[str, str] = {
        # 头像/封面可缓存一天；签名 URL 本身也会过期
        "Cache-Control": "private, max-age=86400",
    }
    if content_length is not None:
        headers["Content-Length"] = str(content_length)

    return StreamingResponse(
        chunks,
        media_type=content_type or "application/octet-stream",
        headers=headers,
    )
