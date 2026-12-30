from __future__ import annotations

import hashlib
import json
import logging
from datetime import datetime, timedelta, timezone
from pathlib import PurePosixPath

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, require_admin
from app.core import oss
from app.db.models import ContentImportBatch, Textbook, TextbookUnit, User, WordEntry
from app.db.session import get_db
from app.schemas.textbooks import (
    BookImportBatchOut,
    BookImportPreview,
    BookImportResult,
    BookImportUnitPreview,
    FillExamplesRequest,
    FillExamplesResult,
    TextbookCreate,
    TextbookOut,
    TextbookUnitCreate,
    TextbookUnitOut,
    TextbookUnitUpdate,
    TextbookUpdate,
)
from app.schemas.words import WordEntryCreate, WordEntryOut, WordEntryUpdate
from app.services import example_gen, volc_llm
from app.services.content_import import (
    ImportFormat,
    ParsedBookContent,
    entry_en_key,
    extract_lines_from_bytes,
    looks_like_flashcard_xlsx,
    parse_content,
    parse_flashcard_xlsx,
    unit_match_key,
)
from app.services.example_gen import ExampleNeed
from app.services import zh_enrich
from app.services.word_ipa import fill_parsed_ipa
from app.services.zh_enrich import enrich_parsed_units

logger = logging.getLogger(__name__)

UNDO_WINDOW = timedelta(minutes=30)


def _as_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)

router = APIRouter(tags=["textbooks"])
admin_router = APIRouter(prefix="/admin/books", tags=["admin-textbooks"])


async def _load_books(db: AsyncSession) -> list[TextbookOut]:
    books = list(
        (await db.execute(select(Textbook).order_by(Textbook.sort_order, Textbook.id))).scalars().all()
    )
    if not books:
        return []
    book_ids = [b.id for b in books]
    units = list(
        (
            await db.execute(
                select(TextbookUnit)
                .where(TextbookUnit.textbook_id.in_(book_ids))
                .order_by(TextbookUnit.sort_order, TextbookUnit.id)
            )
        ).scalars().all()
    )
    unit_ids = [u.id for u in units]
    entries_by_unit: dict[int, list[WordEntryOut]] = {uid: [] for uid in unit_ids}
    if unit_ids:
        entries = list(
            (
                await db.execute(
                    select(WordEntry)
                    .where(WordEntry.unit_id.in_(unit_ids))
                    .order_by(WordEntry.sort_order, WordEntry.id)
                )
            ).scalars().all()
        )
        for e in entries:
            entries_by_unit.setdefault(e.unit_id, []).append(WordEntryOut.model_validate(e))

    units_by_book: dict[int, list[TextbookUnitOut]] = {bid: [] for bid in book_ids}
    for u in units:
        units_by_book.setdefault(u.textbook_id, []).append(
            TextbookUnitOut(
                id=u.id,
                title=u.title,
                sort_order=u.sort_order,
                entries=entries_by_unit.get(u.id, []),
            )
        )

    return [
        TextbookOut(
            id=b.id,
            title=b.title,
            series=b.series or "",
            subtitle=b.subtitle or "",
            sort_order=b.sort_order,
            updated_at=b.updated_at,
            units=units_by_book.get(b.id, []),
        )
        for b in books
    ]


@router.get("/books", response_model=list[TextbookOut])
async def list_books(
    _: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await _load_books(db)


@admin_router.get("", response_model=list[TextbookOut])
async def admin_list_books(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    return await _load_books(db)


@admin_router.post("", response_model=TextbookOut, status_code=status.HTTP_201_CREATED)
async def create_book(
    body: TextbookCreate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = Textbook(
        title=body.title.strip(),
        series=(body.series or "").strip(),
        subtitle=(body.subtitle or "").strip(),
        sort_order=body.sort_order,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    books = await _load_books(db)
    for b in books:
        if b.id == row.id:
            return b
    return TextbookOut(
        id=row.id,
        title=row.title,
        series=row.series,
        subtitle=row.subtitle,
        sort_order=row.sort_order,
        updated_at=row.updated_at,
        units=[],
    )


async def _front_book_sort_order(db: AsyncSession) -> int:
    val = (
        await db.execute(select(func.coalesce(func.min(Textbook.sort_order), 0)))
    ).scalar_one()
    return int(val) - 10


async def _get_book(db: AsyncSession, book_id: int) -> Textbook:
    row = (await db.execute(select(Textbook).where(Textbook.id == book_id))).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="教材不存在")
    return row


@admin_router.patch("/{book_id}", response_model=TextbookOut)
async def update_book(
    book_id: int,
    body: TextbookUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_book(db, book_id)
    if body.title is not None:
        row.title = body.title.strip()
    if body.series is not None:
        row.series = body.series.strip()
    if body.subtitle is not None:
        row.subtitle = body.subtitle.strip()
    if body.sort_order is not None:
        row.sort_order = body.sort_order
    await db.commit()
    for b in await _load_books(db):
        if b.id == book_id:
            return b
    raise HTTPException(status_code=404, detail="教材不存在")


@admin_router.delete("/{book_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_book(
    book_id: int,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_book(db, book_id)
    # SQLite 可能未开启 FK cascade，显式清单元与词条。
    units = list(
        (
            await db.execute(
                select(TextbookUnit).where(TextbookUnit.textbook_id == book_id)
            )
        )
        .scalars()
        .all()
    )
    unit_ids = [u.id for u in units]
    if unit_ids:
        entries = list(
            (
                await db.execute(select(WordEntry).where(WordEntry.unit_id.in_(unit_ids)))
            )
            .scalars()
            .all()
        )
        for e in entries:
            await db.delete(e)
        for u in units:
            await db.delete(u)
    await db.delete(row)
    await db.commit()


async def _get_unit(db: AsyncSession, book_id: int, unit_id: int) -> TextbookUnit:
    row = (
        await db.execute(
            select(TextbookUnit).where(
                TextbookUnit.id == unit_id,
                TextbookUnit.textbook_id == book_id,
            )
        )
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="单元不存在")
    return row


@admin_router.post("/{book_id}/units", response_model=TextbookUnitOut, status_code=status.HTTP_201_CREATED)
async def create_unit(
    book_id: int,
    body: TextbookUnitCreate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    await _get_book(db, book_id)
    row = TextbookUnit(
        textbook_id=book_id,
        title=body.title.strip(),
        sort_order=body.sort_order,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return TextbookUnitOut(id=row.id, title=row.title, sort_order=row.sort_order, entries=[])


@admin_router.patch("/{book_id}/units/{unit_id}", response_model=TextbookUnitOut)
async def update_unit(
    book_id: int,
    unit_id: int,
    body: TextbookUnitUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_unit(db, book_id, unit_id)
    if body.title is not None:
        row.title = body.title.strip()
    if body.sort_order is not None:
        row.sort_order = body.sort_order
    await db.commit()
    await db.refresh(row)
    entries = list(
        (
            await db.execute(
                select(WordEntry)
                .where(WordEntry.unit_id == unit_id)
                .order_by(WordEntry.sort_order, WordEntry.id)
            )
        ).scalars().all()
    )
    return TextbookUnitOut(
        id=row.id,
        title=row.title,
        sort_order=row.sort_order,
        entries=[WordEntryOut.model_validate(e) for e in entries],
    )


@admin_router.delete("/{book_id}/units/{unit_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_unit(
    book_id: int,
    unit_id: int,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_unit(db, book_id, unit_id)
    await db.delete(row)
    await db.commit()


@admin_router.post(
    "/{book_id}/units/{unit_id}/entries",
    response_model=WordEntryOut,
    status_code=status.HTTP_201_CREATED,
)
async def create_entry(
    book_id: int,
    unit_id: int,
    body: WordEntryCreate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    await _get_unit(db, book_id, unit_id)
    en = body.en.strip()
    en_key = entry_en_key(en)
    if not en_key:
        raise HTTPException(status_code=400, detail="英文不能为空")
    existing = await _existing_ens(db, unit_id)
    if en_key in existing:
        raise HTTPException(status_code=400, detail="该单元已有相同英文词条")
    row = WordEntry(
        unit_id=unit_id,
        en=en,
        zh=(body.zh or "").strip(),
        ipa_uk=(body.ipa_uk or "").strip(),
        ipa_us=(body.ipa_us or "").strip(),
        example_en=(body.example_en or "").strip(),
        example_zh=(body.example_zh or "").strip(),
        image_key=(body.image_key or None),
        kind=body.kind,
        sort_order=body.sort_order,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return WordEntryOut.model_validate(row)


@admin_router.patch(
    "/{book_id}/units/{unit_id}/entries/{entry_id}",
    response_model=WordEntryOut,
)
async def update_entry(
    book_id: int,
    unit_id: int,
    entry_id: int,
    body: WordEntryUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    await _get_unit(db, book_id, unit_id)
    row = (
        await db.execute(
            select(WordEntry).where(WordEntry.id == entry_id, WordEntry.unit_id == unit_id)
        )
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="词条不存在")
    if body.en is not None:
        new_en = body.en.strip()
        new_key = entry_en_key(new_en)
        if not new_key:
            raise HTTPException(status_code=400, detail="英文不能为空")
        if new_key != entry_en_key(row.en):
            existing = await _existing_ens(db, unit_id)
            if new_key in existing:
                raise HTTPException(status_code=400, detail="该单元已有相同英文词条")
        row.en = new_en
    if body.zh is not None:
        row.zh = body.zh.strip()
    if body.ipa_uk is not None:
        row.ipa_uk = body.ipa_uk.strip()
    if body.ipa_us is not None:
        row.ipa_us = body.ipa_us.strip()
    if body.example_en is not None:
        row.example_en = body.example_en.strip()
    if body.example_zh is not None:
        row.example_zh = body.example_zh.strip()
    if body.image_key is not None:
        row.image_key = body.image_key.strip() or None
    if body.kind is not None:
        row.kind = body.kind
    if body.sort_order is not None:
        row.sort_order = body.sort_order
    await db.commit()
    await db.refresh(row)
    return WordEntryOut.model_validate(row)


@admin_router.delete(
    "/{book_id}/units/{unit_id}/entries/{entry_id}",
    status_code=status.HTTP_204_NO_CONTENT,
)
async def delete_entry(
    book_id: int,
    unit_id: int,
    entry_id: int,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    await _get_unit(db, book_id, unit_id)
    row = (
        await db.execute(
            select(WordEntry).where(WordEntry.id == entry_id, WordEntry.unit_id == unit_id)
        )
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="词条不存在")
    await db.delete(row)
    await db.commit()


def _suggested_title_from_filename(filename: str) -> str:
    name = PurePosixPath((filename or "").replace("\\", "/")).name
    stem = name.rsplit(".", 1)[0].strip() if name else ""
    return (stem or "未命名导入")[:128]


async def _read_import_payload(
    *,
    file: UploadFile | None,
    text: str,
) -> tuple[bytes, str]:
    raw = b""
    filename = ""
    if file is not None:
        filename = file.filename or ""
        raw = await file.read()
    if not raw and text.strip():
        raw = text.encode("utf-8")
        filename = filename or "paste.txt"
    if not raw:
        raise HTTPException(status_code=400, detail="请上传文件或粘贴文本")
    return raw, filename


def _parsed_needs_zh(parsed: ParsedBookContent) -> bool:
    if parsed.format is ImportFormat.flashcard_xlsx:
        return True
    return any(not (e.zh or "").strip() for unit in parsed.units for e in unit.entries)


def _parse_import_payload(
    raw: bytes,
    filename: str,
    format_raw: str,
    *,
    default_unit_title: str = "导入内容",
) -> ParsedBookContent:
    try:
        fmt = ImportFormat(format_raw)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="无效的导入格式") from exc

    use_flashcard = fmt is ImportFormat.flashcard_xlsx or (
        fmt is ImportFormat.auto and looks_like_flashcard_xlsx(raw, filename)
    )
    if use_flashcard:
        try:
            parsed = parse_flashcard_xlsx(raw, default_unit_title=default_unit_title)
        except Exception as exc:  # noqa: BLE001
            raise HTTPException(status_code=400, detail=f"无法解析闪卡 Excel: {exc}") from exc
        if not parsed.units or parsed.entry_count == 0:
            raise HTTPException(status_code=400, detail="没有解析到可导入词条")
        return parsed

    try:
        lines = extract_lines_from_bytes(raw, filename)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=400, detail=f"无法读取文件: {exc}") from exc
    if not lines:
        raise HTTPException(status_code=400, detail="文件没有可解析内容")
    try:
        parsed = parse_content(
            lines,
            fmt,
            default_unit_title=default_unit_title,
            filename=filename,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    if not parsed.units or parsed.entry_count == 0:
        raise HTTPException(status_code=400, detail="没有解析到可导入词条")
    return parsed


async def _unit_entry_count(db: AsyncSession, unit_id: int) -> int:
    return int(
        (
            await db.execute(
                select(func.count()).select_from(WordEntry).where(WordEntry.unit_id == unit_id)
            )
        ).scalar_one()
    )


async def _existing_ens(db: AsyncSession, unit_id: int) -> set[str]:
    rows = (
        await db.execute(select(WordEntry.en).where(WordEntry.unit_id == unit_id))
    ).scalars().all()
    return {entry_en_key(str(en)) for en in rows if entry_en_key(str(en))}


async def _fill_examples_on_rows(
    db: AsyncSession,
    rows: list[WordEntry],
    *,
    overwrite: bool = False,
) -> FillExamplesResult:
    targets: list[WordEntry] = []
    skipped = 0
    for row in rows:
        has_example = bool((row.example_en or "").strip())
        if has_example and not overwrite:
            skipped += 1
            continue
        if not example_gen.needs_example(row.kind, row.en, "" if overwrite else row.example_en):
            skipped += 1
            continue
        targets.append(row)
    if not targets:
        return FillExamplesResult(filled=0, skipped=skipped, failed=0)

    try:
        generated = await example_gen.generate_examples(
            [
                ExampleNeed(en=row.en, zh=row.zh or "", kind=row.kind)
                for row in targets
            ]
        )
    except volc_llm.VolcLlmNotConfiguredError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc
    except volc_llm.VolcLlmError as exc:
        raise HTTPException(status_code=502, detail=str(exc)) from exc

    filled = 0
    failed = 0
    for row in targets:
        pair = generated.get(entry_en_key(row.en))
        if pair is None:
            failed += 1
            continue
        row.example_en = pair.example_en
        row.example_zh = pair.example_zh
        filled += 1
    await db.flush()
    return FillExamplesResult(filled=filled, skipped=skipped, failed=failed)


@admin_router.post(
    "/{book_id}/units/{unit_id}/fill-examples",
    response_model=FillExamplesResult,
)
async def fill_unit_examples(
    book_id: int,
    unit_id: int,
    body: FillExamplesRequest,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    await _get_unit(db, book_id, unit_id)
    query = select(WordEntry).where(WordEntry.unit_id == unit_id)
    if body.entry_ids:
        query = query.where(WordEntry.id.in_(body.entry_ids))
    rows = list((await db.execute(query.order_by(WordEntry.sort_order, WordEntry.id))).scalars().all())
    result = await _fill_examples_on_rows(db, rows, overwrite=body.overwrite)
    await db.commit()
    return result


def _entry_snapshot(row: WordEntry) -> dict:
    return {
        "unit_id": row.unit_id,
        "en": row.en,
        "zh": row.zh,
        "ipa_uk": row.ipa_uk,
        "ipa_us": row.ipa_us,
        "example_en": row.example_en,
        "example_zh": row.example_zh,
        "image_key": row.image_key,
        "kind": row.kind.value if hasattr(row.kind, "value") else str(row.kind),
        "sort_order": row.sort_order,
    }


def _upload_entry_image(
    *,
    book_id: int,
    unit_id: int,
    image_bytes: bytes,
) -> str | None:
    try:
        digest = hashlib.sha1(image_bytes).hexdigest()[:16]
        key = oss.object_key("words", f"book_{book_id}", f"unit_{unit_id}", f"{digest}.jpg")
        oss.upload_bytes(key, image_bytes, content_type="image/jpeg")
        return key
    except oss.OssNotConfiguredError:
        logger.warning("OSS not configured; skip flashcard image upload")
        return None
    except Exception as exc:  # noqa: BLE001
        logger.warning("flashcard image upload failed: %s", exc)
        return None


@admin_router.post("/import/preview", response_model=BookImportPreview)
async def preview_book_import(
    format: str = Form("auto"),
    book_id: int | None = Form(None),
    text: str = Form(""),
    file: UploadFile | None = File(None),
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    raw, filename = await _read_import_payload(file=file, text=text)
    parsed = _parse_import_payload(raw, filename, format)
    if _parsed_needs_zh(parsed):
        try:
            await enrich_parsed_units(parsed.units)
        except Exception as exc:  # noqa: BLE001
            logger.warning("import preview enrich failed: %s", exc)
    existing_by_key: dict[str, TextbookUnit] = {}
    if book_id is not None:
        await _get_book(db, book_id)
        units = list(
            (
                await db.execute(
                    select(TextbookUnit).where(TextbookUnit.textbook_id == book_id)
                )
            )
            .scalars()
            .all()
        )
        existing_by_key = {unit_match_key(u.title): u for u in units}

    previews: list[BookImportUnitPreview] = []
    conflict_unit_count = 0
    for unit in parsed.units:
        existing = existing_by_key.get(unit_match_key(unit.title))
        existing_count = await _unit_entry_count(db, existing.id) if existing else 0
        will_conflict = existing_count > 0
        if will_conflict:
            conflict_unit_count += 1
        previews.append(
            BookImportUnitPreview(
                title=unit.title,
                entry_count=len(unit.entries),
                sample_ens=[e.en for e in unit.entries[:3]],
                sample_items=[
                    {"en": e.en, "zh": (e.zh or "").strip()}
                    for e in unit.entries[:6]
                ],
                existing_count=existing_count,
                incoming_count=len(unit.entries),
                will_conflict=will_conflict,
            )
        )

    missing_zh = [
        e.en
        for unit in parsed.units
        for e in unit.entries
        if not (e.zh or "").strip()
    ]
    warning = ""
    if missing_zh:
        sample = "、".join(missing_zh[:5])
        warning = f"仍有 {len(missing_zh)} 条缺少中文释义（如 {sample}）"
        if zh_enrich.last_error:
            warning += f"。{zh_enrich.last_error}"

    return BookImportPreview(
        format=parsed.format.value,
        suggested_title=_suggested_title_from_filename(filename),
        filename=filename,
        entry_count=parsed.entry_count,
        unit_count=len(parsed.units),
        units=previews,
        conflict_unit_count=conflict_unit_count,
        warning=warning,
    )


@admin_router.post("/import/commit", response_model=BookImportResult)
async def commit_book_import(
    format: str = Form("auto"),
    destination: str = Form("new_book"),
    strategy: str = Form("overwrite_units"),
    target: str = Form("split_units"),
    book_id: int | None = Form(None),
    book_title: str = Form(""),
    series: str = Form("鲁科版"),
    unit_id: int | None = Form(None),
    fill_examples: bool = Form(True),
    text: str = Form(""),
    file: UploadFile | None = File(None),
    admin: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    """Commit import with explicit destination + strategy; returns undo batch."""
    if destination not in {"new_book", "existing_book"}:
        raise HTTPException(status_code=400, detail="无效的导入目标")
    if strategy not in {"overwrite_units", "append", "skip_existing"}:
        raise HTTPException(status_code=400, detail="无效的写入策略")
    if target not in {"split_units", "current_unit"}:
        raise HTTPException(status_code=400, detail="无效的单元切分方式")

    raw, filename = await _read_import_payload(file=file, text=text)

    created_book = False
    book: Textbook
    if destination == "new_book":
        title = (book_title or _suggested_title_from_filename(filename)).strip()[:128]
        if not title:
            raise HTTPException(status_code=400, detail="请填写教材名称")
        book = Textbook(
            title=title,
            series=(series or "").strip()[:64] or "机构自编",
            subtitle=f"来源文件：{filename}" if filename else "",
            sort_order=await _front_book_sort_order(db),
        )
        db.add(book)
        await db.flush()
        created_book = True
    else:
        if book_id is None:
            raise HTTPException(status_code=400, detail="导入到已有教材需要 book_id")
        book = await _get_book(db, book_id)

    default_unit_title = "导入内容"
    if target == "current_unit":
        if destination == "new_book":
            raise HTTPException(status_code=400, detail="新建教材请使用按单元导入")
        if unit_id is None:
            raise HTTPException(status_code=400, detail="当前单元导入需要 unit_id")
        unit_row = await _get_unit(db, book.id, unit_id)
        default_unit_title = unit_row.title

    parsed = _parse_import_payload(
        raw, filename, format, default_unit_title=default_unit_title
    )
    if _parsed_needs_zh(parsed):
        all_entries = [e for u in parsed.units for e in u.entries]
        await enrich_parsed_units(parsed.units)
        missing_zh = [e.en for e in all_entries if not (e.zh or "").strip()]
        if missing_zh:
            sample = "、".join(missing_zh[:5])
            detail = f"仍有 {len(missing_zh)} 条缺少中文释义（如 {sample}）"
            if zh_enrich.last_error:
                detail += f"。{zh_enrich.last_error}"
            else:
                detail += "，请配置大模型或手工填写后重试"
            raise HTTPException(status_code=400, detail=detail)
    fill_parsed_ipa(parsed)

    existing_units = list(
        (
            await db.execute(
                select(TextbookUnit)
                .where(TextbookUnit.textbook_id == book.id)
                .order_by(TextbookUnit.sort_order, TextbookUnit.id)
            )
        )
        .scalars()
        .all()
    )
    by_key = {unit_match_key(u.title): u for u in existing_units}
    max_sort = max((u.sort_order for u in existing_units), default=-1)

    units_created = 0
    units_matched = 0
    entries_created = 0
    entries_skipped = 0
    entries_removed = 0
    touched_titles: list[str] = []
    created_entry_ids: list[int] = []
    created_unit_ids: list[int] = []
    removed_snapshots: list[dict] = []

    async def next_entry_sort(uid: int) -> int:
        val = (
            await db.execute(
                select(func.coalesce(func.max(WordEntry.sort_order), -1)).where(
                    WordEntry.unit_id == uid
                )
            )
        ).scalar_one()
        return int(val) + 1

    async def clear_unit_entries(uid: int) -> None:
        nonlocal entries_removed
        rows = list(
            (
                await db.execute(select(WordEntry).where(WordEntry.unit_id == uid))
            )
            .scalars()
            .all()
        )
        for row in rows:
            removed_snapshots.append(_entry_snapshot(row))
            await db.delete(row)
        entries_removed += len(rows)
        await db.flush()

    async def add_entries(uid: int, entries, *, skip_set: set[str]) -> tuple[int, int]:
        created = 0
        skipped = 0
        sort_base = await next_entry_sort(uid)
        for entry in entries:
            en_key = entry_en_key(entry.en)
            if not en_key or en_key in skip_set:
                skipped += 1
                continue
            image_key = None
            if entry.image_bytes:
                image_key = _upload_entry_image(
                    book_id=book.id,
                    unit_id=uid,
                    image_bytes=entry.image_bytes,
                )
            row = WordEntry(
                unit_id=uid,
                en=entry.en[:256],
                zh=entry.zh[:256],
                ipa_uk=entry.ipa_uk[:128],
                ipa_us=entry.ipa_us[:128],
                example_en=entry.example_en[:512],
                example_zh=entry.example_zh[:512],
                image_key=image_key,
                kind=entry.kind,
                sort_order=sort_base + created,
            )
            db.add(row)
            await db.flush()
            created_entry_ids.append(row.id)
            skip_set.add(en_key)
            created += 1
        return created, skipped

    if target == "current_unit":
        assert unit_id is not None
        unit_row = await _get_unit(db, book.id, unit_id)
        if strategy == "overwrite_units":
            await clear_unit_entries(unit_row.id)
            skip_set: set[str] = set()
        else:
            # append / skip_existing：同英文不重复写入
            skip_set = await _existing_ens(db, unit_row.id)
        for unit in parsed.units:
            c, s = await add_entries(unit_row.id, unit.entries, skip_set=skip_set)
            entries_created += c
            entries_skipped += s
        units_matched = 1
        touched_titles = [unit_row.title]
    else:
        for unit in parsed.units:
            key = unit_match_key(unit.title)
            row = by_key.get(key)
            if row is None:
                max_sort += 1
                row = TextbookUnit(
                    textbook_id=book.id,
                    title=unit.title[:128],
                    sort_order=max_sort,
                )
                db.add(row)
                await db.flush()
                by_key[key] = row
                created_unit_ids.append(row.id)
                units_created += 1
                skip_set = set()
            else:
                units_matched += 1
                if len(unit.title) > len(row.title):
                    row.title = unit.title[:128]
                if strategy == "overwrite_units":
                    await clear_unit_entries(row.id)
                    skip_set = set()
                else:
                    skip_set = await _existing_ens(db, row.id)
            c, s = await add_entries(row.id, unit.entries, skip_set=skip_set)
            entries_created += c
            entries_skipped += s
            touched_titles.append(row.title)

    examples_filled = 0
    if fill_examples and created_entry_ids and volc_llm.is_configured():
        created_rows = list(
            (
                await db.execute(
                    select(WordEntry).where(WordEntry.id.in_(created_entry_ids))
                )
            )
            .scalars()
            .all()
        )
        try:
            fill_result = await _fill_examples_on_rows(
                db, created_rows, overwrite=False
            )
            examples_filled = fill_result.filled
        except HTTPException:
            # 例句失败不阻断导入
            examples_filled = 0

    now = datetime.now(timezone.utc)
    batch = ContentImportBatch(
        book_id=book.id,
        created_book=created_book,
        format=parsed.format.value,
        strategy=strategy,
        destination=destination,
        filename=filename[:256],
        created_by=admin.id,
        undo_until=now + UNDO_WINDOW,
        entry_ids_json=json.dumps(created_entry_ids, ensure_ascii=False),
        unit_ids_created_json=json.dumps(created_unit_ids, ensure_ascii=False),
        removed_entries_json=json.dumps(removed_snapshots, ensure_ascii=False),
    )
    db.add(batch)
    await db.commit()
    await db.refresh(batch)
    await db.refresh(book)

    return BookImportResult(
        format=parsed.format.value,
        book_id=book.id,
        book_title=book.title,
        created_book=created_book,
        strategy=strategy,
        destination=destination,
        units_created=units_created,
        units_matched=units_matched,
        entries_created=entries_created,
        entries_skipped=entries_skipped,
        entries_removed=entries_removed,
        examples_filled=examples_filled,
        unit_titles=touched_titles,
        batch_id=batch.id,
        undo_until=batch.undo_until,
    )


@admin_router.get("/import/batches/recent", response_model=list[BookImportBatchOut])
async def list_recent_import_batches(
    limit: int = 8,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    rows = list(
        (
            await db.execute(
                select(ContentImportBatch)
                .order_by(ContentImportBatch.id.desc())
                .limit(max(1, min(limit, 30)))
            )
        )
        .scalars()
        .all()
    )
    book_ids = {r.book_id for r in rows}
    titles: dict[int, str] = {}
    if book_ids:
        books = list(
            (
                await db.execute(select(Textbook).where(Textbook.id.in_(book_ids)))
            )
            .scalars()
            .all()
        )
        titles = {b.id: b.title for b in books}
    now = datetime.now(timezone.utc)
    out: list[BookImportBatchOut] = []
    for r in rows:
        entry_ids = json.loads(r.entry_ids_json or "[]")
        undo_until = _as_utc(r.undo_until) if r.undo_until is not None else None
        can_undo = (
            r.undone_at is None
            and undo_until is not None
            and undo_until >= now
            and bool(entry_ids or json.loads(r.removed_entries_json or "[]") or r.created_book)
        )
        out.append(
            BookImportBatchOut(
                id=r.id,
                book_id=r.book_id,
                book_title=titles.get(r.book_id, ""),
                created_book=r.created_book,
                format=r.format,
                strategy=r.strategy,
                destination=r.destination,
                filename=r.filename,
                created_at=r.created_at,
                undo_until=r.undo_until,
                undone_at=r.undone_at,
                can_undo=can_undo,
                entries_created=len(entry_ids) if isinstance(entry_ids, list) else 0,
            )
        )
    return out


@admin_router.post("/import/batches/{batch_id}/undo", response_model=BookImportBatchOut)
async def undo_import_batch(
    batch_id: int,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    batch = (
        await db.execute(
            select(ContentImportBatch).where(ContentImportBatch.id == batch_id)
        )
    ).scalar_one_or_none()
    if batch is None:
        raise HTTPException(status_code=404, detail="导入批次不存在")
    if batch.undone_at is not None:
        raise HTTPException(status_code=400, detail="该批次已撤销")
    now = datetime.now(timezone.utc)
    undo_until = _as_utc(batch.undo_until) if batch.undo_until is not None else None
    if undo_until is None or undo_until < now:
        raise HTTPException(status_code=400, detail="已超过可撤销时限（30 分钟）")

    entry_ids = json.loads(batch.entry_ids_json or "[]")
    unit_ids_created = json.loads(batch.unit_ids_created_json or "[]")
    removed_snapshots = json.loads(batch.removed_entries_json or "[]")

    if isinstance(entry_ids, list) and entry_ids:
        rows = list(
            (
                await db.execute(select(WordEntry).where(WordEntry.id.in_(entry_ids)))
            )
            .scalars()
            .all()
        )
        for row in rows:
            await db.delete(row)

    if isinstance(removed_snapshots, list):
        for item in removed_snapshots:
            if not isinstance(item, dict):
                continue
            kind_raw = str(item.get("kind") or "word")
            try:
                from app.db.models import WordEntryKind

                kind = WordEntryKind(kind_raw)
            except ValueError:
                from app.db.models import WordEntryKind

                kind = WordEntryKind.word
            image_key = item.get("image_key")
            db.add(
                WordEntry(
                    unit_id=int(item["unit_id"]),
                    en=str(item.get("en") or "")[:256],
                    zh=str(item.get("zh") or "")[:256],
                    ipa_uk=str(item.get("ipa_uk") or "")[:128],
                    ipa_us=str(item.get("ipa_us") or "")[:128],
                    example_en=str(item.get("example_en") or "")[:512],
                    example_zh=str(item.get("example_zh") or "")[:512],
                    image_key=(str(image_key)[:512] if image_key else None),
                    kind=kind,
                    sort_order=int(item.get("sort_order") or 0),
                )
            )

    if isinstance(unit_ids_created, list):
        for uid in unit_ids_created:
            count = await _unit_entry_count(db, int(uid))
            if count == 0:
                unit = (
                    await db.execute(
                        select(TextbookUnit).where(TextbookUnit.id == int(uid))
                    )
                ).scalar_one_or_none()
                if unit is not None:
                    await db.delete(unit)

    book_title = ""
    book = (
        await db.execute(select(Textbook).where(Textbook.id == batch.book_id))
    ).scalar_one_or_none()
    if batch.created_book and book is not None:
        left = (
            await db.execute(
                select(func.count())
                .select_from(TextbookUnit)
                .where(TextbookUnit.textbook_id == book.id)
            )
        ).scalar_one()
        if int(left) == 0:
            book_title = book.title
            await db.delete(book)
            book = None
    if book is not None:
        book_title = book.title

    batch.undone_at = now
    await db.commit()
    await db.refresh(batch)

    entry_ids = json.loads(batch.entry_ids_json or "[]")
    return BookImportBatchOut(
        id=batch.id,
        book_id=batch.book_id,
        book_title=book_title,
        created_book=batch.created_book,
        format=batch.format,
        strategy=batch.strategy,
        destination=batch.destination,
        filename=batch.filename,
        created_at=batch.created_at,
        undo_until=batch.undo_until,
        undone_at=batch.undone_at,
        can_undo=False,
        entries_created=len(entry_ids) if isinstance(entry_ids, list) else 0,
    )


# Backward-compatible alias: append into an existing book.
@admin_router.post("/{book_id}/import", response_model=BookImportResult)
async def import_book_content_legacy(
    book_id: int,
    format: str = Form("auto"),
    target: str = Form("split_units"),
    unit_id: int | None = Form(None),
    text: str = Form(""),
    file: UploadFile | None = File(None),
    admin: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    return await commit_book_import(
        format=format,
        destination="existing_book",
        strategy="append",
        target=target,
        book_id=book_id,
        book_title="",
        series="",
        unit_id=unit_id,
        text=text,
        file=file,
        admin=admin,
        db=db,
    )