"""上传图片压缩：限制边长并转 JPEG，减小存储与后续下行流量。"""

from __future__ import annotations

import io

from PIL import Image, ImageOps

# 头像 / 封面默认上限（压缩后仍可能略小于此）
DEFAULT_JPEG_QUALITY = 85


def compress_image(
    data: bytes,
    *,
    max_side: int,
    quality: int = DEFAULT_JPEG_QUALITY,
) -> tuple[bytes, str, str]:
    """
    返回 (bytes, content_type, ext)。
    动图 GIF 若帧数>1 则原样返回，避免破坏动画。
    """
    if not data:
        raise ValueError("空图片")

    img = Image.open(io.BytesIO(data))
    fmt = (img.format or "").upper()

    if fmt == "GIF":
        # 动图不重编码
        n_frames = getattr(img, "n_frames", 1) or 1
        if n_frames > 1:
            return data, "image/gif", ".gif"

    img = ImageOps.exif_transpose(img)
    if img.mode in ("RGBA", "LA") or (img.mode == "P" and "transparency" in img.info):
        background = Image.new("RGB", img.size, (255, 255, 255))
        rgba = img.convert("RGBA")
        background.paste(rgba, mask=rgba.split()[-1])
        img = background
    else:
        img = img.convert("RGB")

    w, h = img.size
    longest = max(w, h)
    if longest > max_side and longest > 0:
        scale = max_side / float(longest)
        img = img.resize(
            (max(1, int(w * scale)), max(1, int(h * scale))),
            Image.Resampling.LANCZOS,
        )

    out = io.BytesIO()
    img.save(out, format="JPEG", quality=quality, optimize=True)
    return out.getvalue(), "image/jpeg", ".jpg"
