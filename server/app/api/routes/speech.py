from __future__ import annotations

from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile, status
from fastapi.responses import Response
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user
from app.db.models import Homework, HomeworkProgress, User, UserRole
from app.db.session import get_db
from app.schemas.homework import HomeworkSettingsOut
from app.schemas.homework_modes import modes_or_all
from app.schemas.speech import (
    SpeechAsrOut,
    SpeechEvalOut,
    SpeechPhonemeOut,
    SpeechStatusOut,
    SpeechTtsRequest,
    SpeechWarrantOut,
)
from app.services import homework_speak, oral_eval, volc_asr, volc_tts
from app.services.audio_quality import quality_issue
from app.services.homework_mastery import homework_words, record_speak_score, speak_pass_score

router = APIRouter(prefix="/speech", tags=["speech"])


def _client_ip(request: Request) -> str:
    forwarded = request.headers.get("x-forwarded-for")
    if forwarded:
        first = forwarded.split(",")[0].strip()
        if first:
            return first
    real_ip = request.headers.get("x-real-ip")
    if real_ip and real_ip.strip():
        return real_ip.strip()
    if request.client and request.client.host:
        return request.client.host
    return "127.0.0.1"


@router.get("/status", response_model=SpeechStatusOut)
async def speech_status(_: User = Depends(get_current_user)):
    oral = oral_eval.is_configured()
    tts = volc_tts.is_configured()
    asr = volc_asr.is_configured()
    return SpeechStatusOut(
        configured=oral,
        oral_eval_configured=oral,
        tts_configured=tts,
        asr_configured=asr,
    )


@router.get("/pass-score", response_model=HomeworkSettingsOut)
async def speech_pass_score(
    _: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """当前跟读过关分，供 App 判断薄弱词和评分颜色。"""
    return HomeworkSettingsOut(speak_pass_score=await speak_pass_score(db))


@router.post("/tts")
async def synthesize_tts(
    body: SpeechTtsRequest,
    _: User = Depends(get_current_user),
):
    if not volc_tts.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="TTS 未配置，请在服务端填写 VOLC_SPEECH_API_KEY",
        )
    try:
        audio, content_type, cache_hit = await volc_tts.synthesize(
            text=body.text,
            accent=body.accent,
            gender=body.gender,
            language_code=body.language_code,
            voice_id=body.voice_id,
            speed=body.speed,
        )
    except volc_tts.VolcTtsNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except volc_tts.VolcTtsError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    return Response(
        content=audio,
        media_type=content_type,
        headers={
            "Cache-Control": "private, max-age=86400",
            "X-TTS-Cache": "HIT" if cache_hit else "MISS",
        },
    )


@router.post("/asr", response_model=SpeechAsrOut)
async def recognize_speech(
    language: str = Form("en-US"),
    audio: UploadFile = File(...),
    user: User = Depends(get_current_user),
):
    if not volc_asr.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ASR 未配置，请在服务端填写 VOLC_SPEECH_API_KEY",
        )
    audio_bytes = await audio.read()
    try:
        text = await volc_asr.recognize_audio(
            audio_bytes=audio_bytes,
            language=language,
            user_id=str(user.id),
        )
    except volc_asr.VolcAsrNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except volc_asr.VolcAsrError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    return SpeechAsrOut(text=text, language=language or "en-US")


@router.post("/warrant", response_model=SpeechWarrantOut)
async def create_warrant(request: Request, user: User = Depends(get_current_user)):
    if not oral_eval.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="口语评测未配置，请在服务端填写 AICONTENT_APP_ID / AICONTENT_APP_SECRET",
        )
    try:
        warrant_id, expire_at = await oral_eval.get_warrant(
            user_id=str(user.id),
            user_client_ip=_client_ip(request),
        )
    except oral_eval.OralEvalError as exc:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail=str(exc)) from exc
    return SpeechWarrantOut(warrant_id=warrant_id, expire_at=expire_at)


def _norm_speak_text(text: str | None) -> str:
    return " ".join((text or "").split()).lower()


async def _homework_speak_word(
    db: AsyncSession,
    *,
    user: User,
    homework_id: int,
    word: str | None,
    ref_text: str,
) -> str:
    """校验作业跟读请求，返回作业里的原词；评测文本必须就是这个词。"""
    speak_word = (word or ref_text or "").strip()
    if not speak_word:
        raise HTTPException(status_code=400, detail="单词不能为空")
    if _norm_speak_text(ref_text) != _norm_speak_text(speak_word):
        raise HTTPException(status_code=400, detail="评测文本与作业单词不一致")
    if user.role != UserRole.student:
        raise HTTPException(status_code=403, detail="仅学生可提交作业跟读")
    hw = (await db.execute(select(Homework).where(Homework.id == homework_id))).scalar_one_or_none()
    if hw is None:
        raise HTTPException(status_code=404, detail="作业不存在")
    prog = (
        await db.execute(
            select(HomeworkProgress).where(
                HomeworkProgress.homework_id == homework_id,
                HomeworkProgress.student_id == user.id,
            )
        )
    ).scalar_one_or_none()
    if prog is None:
        raise HTTPException(status_code=403, detail="该作业未布置给你")
    if "speak" not in modes_or_all(prog.allowed_modes):
        raise HTTPException(status_code=400, detail="老师未开放这项练习")
    words = await homework_words(db, homework_id)
    if speak_word not in {item.en for item in words}:
        raise HTTPException(status_code=400, detail="单词不在这份作业里")
    return speak_word


@router.post("/evaluate", response_model=SpeechEvalOut)
async def evaluate(
    request: Request,
    ref_text: str = Form(...),
    core_type: str | None = Form(None),
    sample_rate: int = Form(16000),
    homework_id: int | None = Form(None),
    word: str | None = Form(None),
    audio: UploadFile = File(...),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    if not oral_eval.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="口语评测未配置，请在服务端填写 AICONTENT_APP_ID / AICONTENT_APP_SECRET",
        )

    speak_word: str | None = None
    if homework_id is not None:
        speak_word = await _homework_speak_word(
            db,
            user=user,
            homework_id=int(homework_id),
            word=word,
            ref_text=ref_text,
        )
        ref_text = speak_word
        core_type = None

    audio_bytes = await audio.read()
    try:
        result = await oral_eval.evaluate_audio(
            user_id=str(user.id),
            user_client_ip=_client_ip(request),
            ref_text=ref_text,
            audio_bytes=audio_bytes,
            audio_filename=audio.filename or "audio.wav",
            audio_content_type=audio.content_type or "audio/wav",
            core_type=core_type,
            sample_rate=sample_rate,
        )
    except oral_eval.OralEvalNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except oral_eval.OralEvalError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    pass_score = await speak_pass_score(db)
    issue = quality_issue(result.raw, audio_bytes, overall=result.overall, pass_score=pass_score)
    if issue:
        raise HTTPException(status_code=422, detail=issue, headers={"X-Speech-Issue": "audio-quality"})

    details = None
    if isinstance(result.raw, dict):
        inner = result.raw.get("result")
        if isinstance(inner, dict):
            details = inner.get("details")

    sync_error: str | None = None
    if homework_id is not None and speak_word is not None:
        student_id = user.id
        await record_speak_score(
            db,
            homework_id=int(homework_id),
            student_id=student_id,
            word=speak_word,
            score=float(result.overall),
        )
        await db.commit()
        sync_error = await homework_speak.save_submission(
            db,
            homework_id=int(homework_id),
            student_id=student_id,
            word=speak_word,
            score=float(result.overall),
            audio=audio_bytes,
            content_type=audio.content_type or "audio/wav",
        )

    return SpeechEvalOut(
        overall=result.overall,
        rank=result.rank,
        accuracy=result.accuracy,
        fluency=result.fluency,
        integrity=result.integrity,
        pronunciation=result.pronunciation,
        rhythm=result.rhythm,
        core_type=result.core_type,
        ref_text=result.ref_text,
        warrant_id=result.warrant_id,
        record_id=result.record_id,
        details=details,
        speak_pass_score=pass_score,
        recording_sync_error=sync_error,
        phonemes=[
            SpeechPhonemeOut(
                symbol=p.symbol,
                ipa=p.ipa,
                score=p.score,
                error=p.error,
            )
            for p in result.phonemes
        ],
    )
