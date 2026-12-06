# -*- coding: utf-8 -*-
"""Build flashcard Excel files: image in col A, English/page blank for filling."""
from pathlib import Path
import io

from openpyxl import Workbook
from openpyxl.drawing.image import Image as XLImage
from openpyxl.styles import Alignment, Font
from PIL import Image as PILImage

BASE = Path(r"D:\微信\xwechat_files\wxid_jk78p2hr84ri22_e55d\msg\file\2026-12")
OUT_DIR = BASE / "闪卡待填表"
OUT_DIR.mkdir(exist_ok=True)

# Display size close to existing KB0 workbook, slightly larger for filling
DISP_W = 140
DISP_H = 177  # 691:875 ≈ 0.79
ROW_HEIGHT = 140

FOLDERS = [
    ("闪卡-K1", BASE / r"07 闪卡K1\07 闪卡K1"),
    ("闪卡-KB2", BASE / r"07 闪卡KB2\07 闪卡KB2"),
    ("闪卡-K3", BASE / r"07 闪卡K3\07 闪卡K3"),
    (
        "闪卡-KB4-Hello_There",
        BASE
        / r"KB 4-Hello There\kids\剑桥少儿英语kidsbox第二版\04 KB4剑桥国际少儿英语四级\07 闪卡K4\Hello_There",
    ),
    (
        "闪卡-KB4-Unit_1",
        BASE
        / r"KB 4-unit 1\kids\剑桥少儿英语kidsbox第二版\04 KB4剑桥国际少儿英语四级\07 闪卡K4\Unit_1",
    ),
    (
        "闪卡-KB4-Unit_2",
        BASE
        / r"KB 4-unit 2\kids\剑桥少儿英语kidsbox第二版\04 KB4剑桥国际少儿英语四级\07 闪卡K4\Unit_2",
    ),
    (
        "闪卡-KB4-Unit_3",
        BASE
        / r"KB 4-unit 3\kids\剑桥少儿英语kidsbox第二版\04 KB4剑桥国际少儿英语四级\07 闪卡K4\Unit_3",
    ),
    (
        "闪卡-KB4-Unit_4",
        BASE
        / r"KB 4-unit 4\kids\剑桥少儿英语kidsbox第二版\04 KB4剑桥国际少儿英语四级\07 闪卡K4\Unit_4",
    ),
    (
        "闪卡-KB4-Unit_5",
        BASE
        / r"KB 4-unit 5\kids\剑桥少儿英语kidsbox第二版\04 KB4剑桥国际少儿英语四级\07 闪卡K4\Unit_5",
    ),
    (
        "闪卡-KB4-Unit_6",
        BASE
        / r"KB 4-unit 6\kids\剑桥少儿英语kidsbox第二版\04 KB4剑桥国际少儿英语四级\07 闪卡K4\Unit_6",
    ),
    (
        "闪卡-KB4-Unit_7",
        BASE
        / r"KB 4-unit 7\kids\剑桥少儿英语kidsbox第二版\04 KB4剑桥国际少儿英语四级\07 闪卡K4\Unit_7",
    ),
    (
        "闪卡-KB4-Unit_8",
        BASE
        / r"KB 4-unit 8\kids\剑桥少儿英语kidsbox第二版\04 KB4剑桥国际少儿英语四级\07 闪卡K4\Unit_8",
    ),
]

IMG_EXTS = {".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif"}


def list_images(folder: Path):
    files = []
    for f in folder.iterdir():
        if not f.is_file():
            continue
        if f.suffix.lower() not in IMG_EXTS:
            continue
        # skip thumbnails like xxx_th.png / xxx_th.jpg
        if f.stem.lower().endswith("_th"):
            continue
        files.append(f)
    return sorted(files, key=lambda p: p.name.lower())


def make_workbook(name: str, folder: Path):
    if not folder.exists():
        raise FileNotFoundError(folder)

    images = list_images(folder)
    wb = Workbook()
    ws = wb.active
    ws.title = "Sheet1"
    ws.append(["图片", "英文", "教材页码"])
    for col in ("A", "B", "C"):
        ws[f"{col}1"].font = Font(bold=True)
    ws.column_dimensions["A"].width = 37.5
    ws.column_dimensions["B"].width = 23.125
    ws.column_dimensions["C"].width = 20.375
    ws.row_dimensions[1].height = 18

    for i, img_path in enumerate(images, start=2):
        ws.cell(row=i, column=2).alignment = Alignment(vertical="center")
        ws.cell(row=i, column=3).alignment = Alignment(vertical="center")
        ws.row_dimensions[i].height = ROW_HEIGHT

        with PILImage.open(img_path) as im:
            if im.mode not in ("RGB", "L"):
                im = im.convert("RGB")
            elif im.mode == "L":
                im = im.convert("RGB")
            im = im.copy()
            im.thumbnail((DISP_W, DISP_H), PILImage.Resampling.LANCZOS)
            buf = io.BytesIO()
            im.save(buf, format="JPEG", quality=85)
            buf.seek(0)
            w, h = im.size

        xl_img = XLImage(buf)
        xl_img.width = w
        xl_img.height = h
        xl_img.anchor = f"A{i}"
        ws.add_image(xl_img)

    out = OUT_DIR / f"{name}.xlsx"
    wb.save(out)
    return out, len(images)


def main():
    results = []
    for name, folder in FOLDERS:
        out, n = make_workbook(name, folder)
        size_mb = out.stat().st_size / 1024 / 1024
        print(f"OK {name}: {n} images -> {out.name} ({size_mb:.2f} MB)")
        results.append((name, n, out))

    print("\nDone. Output dir:", OUT_DIR)
    print("Total files:", len(results), "Total images:", sum(r[1] for r in results))


if __name__ == "__main__":
    main()
