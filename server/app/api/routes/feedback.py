from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, require_admin
from app.db.models import Feedback, User
from app.db.session import get_db
from app.schemas.feedback import FeedbackCreate, FeedbackOut

router = APIRouter(prefix="/feedback", tags=["feedback"])
admin_router = APIRouter(prefix="/admin/feedback", tags=["admin-feedback"])


@router.post("", response_model=FeedbackOut, status_code=status.HTTP_201_CREATED)
async def submit_feedback(
    body: FeedbackCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    content = body.content.strip()
    if not content:
        raise HTTPException(status_code=400, detail="反馈内容不能为空")
    row = Feedback(user_id=user.id, content=content)
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return FeedbackOut(
        id=row.id,
        user_id=user.id,
        username=user.username,
        nickname=user.nickname or user.username,
        content=row.content,
        created_at=row.created_at,
    )


@admin_router.get("", response_model=list[FeedbackOut])
async def list_feedback(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    rows = list(
        (await db.execute(select(Feedback).order_by(Feedback.id.desc()))).scalars().all()
    )
    if not rows:
        return []
    user_ids = {r.user_id for r in rows}
    users = {
        u.id: u
        for u in (await db.execute(select(User).where(User.id.in_(user_ids)))).scalars().all()
    }
    out: list[FeedbackOut] = []
    for r in rows:
        u = users.get(r.user_id)
        out.append(
            FeedbackOut(
                id=r.id,
                user_id=r.user_id,
                username=u.username if u else "",
                nickname=(u.nickname or u.username) if u else "",
                content=r.content,
                created_at=r.created_at,
            )
        )
    return out