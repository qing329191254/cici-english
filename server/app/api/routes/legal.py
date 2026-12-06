from fastapi import APIRouter, Depends, HTTPException

from app.api.deps import require_admin
from app.db.models import User
from app.schemas.legal import LegalDocOut, LegalDocUpdate
from app.services.legal_docs import (
    ALLOWED_SLUGS,
    LegalDocsError,
    get_doc,
    list_docs,
    save_doc,
)

admin_router = APIRouter(prefix="/admin/legal", tags=["admin-legal"])


def _to_out(doc) -> LegalDocOut:
    return LegalDocOut(
        slug=doc.slug,
        title=doc.title,
        updated_at=doc.updated_at,
        body=doc.body,
        public_path=f"/legal/{doc.slug}.html",
    )


@admin_router.get("", response_model=list[LegalDocOut])
async def admin_list_legal(_: User = Depends(require_admin)):
    try:
        return [_to_out(doc) for doc in list_docs()]
    except LegalDocsError as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc


@admin_router.get("/{slug}", response_model=LegalDocOut)
async def admin_get_legal(slug: str, _: User = Depends(require_admin)):
    if slug not in ALLOWED_SLUGS:
        raise HTTPException(status_code=404, detail="未知协议")
    try:
        return _to_out(get_doc(slug))
    except LegalDocsError as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc


@admin_router.put("/{slug}", response_model=LegalDocOut)
async def admin_put_legal(
    slug: str,
    body: LegalDocUpdate,
    _: User = Depends(require_admin),
):
    if slug not in ALLOWED_SLUGS:
        raise HTTPException(status_code=404, detail="未知协议")
    try:
        doc = save_doc(
            slug=slug,
            title=body.title,
            updated_at=body.updated_at,
            body=body.body,
        )
    except LegalDocsError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except OSError as exc:
        raise HTTPException(status_code=500, detail=f"写入失败：{exc}") from exc
    return _to_out(doc)
