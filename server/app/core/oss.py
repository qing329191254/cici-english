"""阿里云 OSS 封装：上传 / 内网读取 / 站点媒体 URL。未配置 AK 时方法会抛出明确错误。"""

from __future__ import annotations

import hashlib
import hmac
import time
from collections.abc import Iterator
from urllib.parse import quote

import oss2

from app.core.config import settings

_MEDIA_ALLOWED_ROOTS = ("users/", "games/", "homework/", "mall/", "words/")


class OssNotConfiguredError(RuntimeError):
    pass


def _require_configured() -> None:
    if not settings.oss_access_key_id or not settings.oss_access_key_secret:
        raise OssNotConfiguredError(
            "OSS 未配置：请在 server/.env 填写 OSS_ACCESS_KEY_ID / OSS_ACCESS_KEY_SECRET"
        )


def _auth() -> oss2.AuthV4:
    _require_configured()
    return oss2.AuthV4(settings.oss_access_key_id, settings.oss_access_key_secret)


def _internal_endpoint() -> str:
    custom = (settings.oss_internal_endpoint or "").strip()
    if custom:
        return custom
    # https://oss-cn-qingdao.aliyuncs.com -> https://oss-cn-qingdao-internal.aliyuncs.com
    public = settings.oss_endpoint.rstrip("/")
    if "-internal.aliyuncs.com" in public:
        return public
    if ".aliyuncs.com" in public:
        return public.replace(".aliyuncs.com", "-internal.aliyuncs.com")
    return public


def get_bucket(*, internal: bool | None = None) -> oss2.Bucket:
    """internal=None 时跟随 settings.oss_use_internal（读路径建议内网）。"""
    use_internal = settings.oss_use_internal if internal is None else internal
    endpoint = _internal_endpoint() if use_internal else settings.oss_endpoint
    return oss2.Bucket(
        _auth(),
        endpoint,
        settings.oss_bucket,
        region=settings.oss_region,
    )


def object_key(*parts: str) -> str:
    prefix = settings.oss_prefix.strip("/")
    cleaned = "/".join(p.strip("/") for p in parts if p and p.strip("/"))
    if prefix:
        return f"{prefix}/{cleaned}" if cleaned else f"{prefix}/"
    return cleaned


def upload_bytes(key: str, data: bytes, content_type: str | None = None) -> str:
    # 上传也走内网（同城 ECS）；本地开发可把 OSS_USE_INTERNAL=false
    bucket = get_bucket()
    headers = {"Content-Type": content_type} if content_type else None
    bucket.put_object(key, data, headers=headers)
    return key


def upload_fileobj(key: str, fileobj, content_type: str | None = None) -> str:
    """大文件（如 APK）用文件对象上传，避免整包进内存。"""
    bucket = get_bucket()
    headers = {"Content-Type": content_type} if content_type else None
    bucket.put_object(key, fileobj, headers=headers)
    return key


def delete_object(key: str) -> None:
    key = normalize_object_key(key)
    if not key:
        return
    bucket = get_bucket()
    bucket.delete_object(key)


def sign_url(key: str, expires: int = 3600) -> str:
    """兼容旧调用；新业务请用 public_media_url，避免手机直连 OSS 外网下行。"""
    bucket = get_bucket(internal=False)
    return bucket.sign_url("GET", key, expires, slash_safe=True)


def download_domain_enabled() -> bool:
    return bool(is_configured() and (settings.oss_download_domain or "").strip())


def sign_download_url(
    key: str,
    *,
    filename: str,
    content_type: str,
    expires: int = 3600,
) -> str:
    """经已绑定到 Bucket 的备案域名签名下载链接（手机直连 OSS，不占 ECS 出口带宽）。"""
    _require_configured()
    domain = (settings.oss_download_domain or "").strip().rstrip("/")
    if not domain:
        raise OssNotConfiguredError("未配置 OSS_DOWNLOAD_DOMAIN")
    bucket = oss2.Bucket(
        _auth(),
        domain,
        settings.oss_bucket,
        is_cname=True,
        region=settings.oss_region,
    )
    # OSS 自定义域名下不允许用 response-content-type 覆写 Content-Type（会 400）；
    # 对象上传时已带 application/vnd.android.package-archive，仅保留下载文件名即可。
    _ = content_type
    params = {
        "response-content-disposition": f'attachment; filename="{filename}"',
    }
    return bucket.sign_url(
        "GET",
        normalize_object_key(key),
        expires,
        slash_safe=True,
        params=params,
    )


def object_exists(key: str) -> bool:
    key = normalize_object_key(key)
    if not key:
        return False
    return bool(get_bucket().object_exists(key))


def is_configured() -> bool:
    return bool(settings.oss_access_key_id and settings.oss_access_key_secret)


def normalize_object_key(key: str) -> str:
    return (key or "").strip().lstrip("/")


def is_allowed_media_key(key: str) -> bool:
    key = normalize_object_key(key)
    if not key or ".." in key.split("/"):
        return False
    prefix = settings.oss_prefix.strip("/")
    root = f"{prefix}/" if prefix else ""
    if root and not key.startswith(root):
        return False
    rest = key[len(root) :] if root else key
    return any(rest.startswith(r) for r in _MEDIA_ALLOWED_ROOTS)


def _media_sig(key: str, expires_at: int) -> str:
    payload = f"{normalize_object_key(key)}:{int(expires_at)}".encode()
    digest = hmac.new(
        settings.secret_key.encode(),
        payload,
        hashlib.sha256,
    ).hexdigest()
    return digest


def verify_media_sig(key: str, expires_at: int, sig: str) -> bool:
    if not sig or expires_at <= 0:
        return False
    if int(expires_at) < int(time.time()):
        return False
    expected = _media_sig(key, int(expires_at))
    return hmac.compare_digest(expected, sig.strip().lower())


def public_media_url(key: str | None, *, expires: int = 86400) -> str | None:
    """返回经 ECS/Nginx 反代的媒体 URL（带 HMAC），供 App/Admin 的 Image.network / <img> 使用。"""
    if not key:
        return None
    key = normalize_object_key(key)
    if not is_allowed_media_key(key):
        return None
    exp = int(time.time()) + max(60, int(expires))
    sig = _media_sig(key, exp)
    base = settings.public_base_url.rstrip("/")
    api = settings.api_prefix.rstrip("/")
    return f"{base}{api}/media/{quote(key, safe='/')}?e={exp}&s={sig}"


def iter_object(key: str, *, chunk_size: int = 64 * 1024) -> tuple[Iterator[bytes], str | None, int | None]:
    """内网读取对象，返回 (chunks, content_type, content_length)。"""
    key = normalize_object_key(key)
    bucket = get_bucket()
    result = bucket.get_object(key)
    content_type = None
    content_length = None
    headers = getattr(result, "headers", None) or {}
    content_type = headers.get("Content-Type") or headers.get("content-type")
    raw_len = headers.get("Content-Length") or headers.get("content-length")
    if raw_len is not None:
        try:
            content_length = int(raw_len)
        except (TypeError, ValueError):
            content_length = None

    def _chunks() -> Iterator[bytes]:
        try:
            while True:
                data = result.read(chunk_size)
                if not data:
                    break
                yield data
        finally:
            close = getattr(result, "close", None)
            if callable(close):
                close()

    return _chunks(), content_type, content_length
