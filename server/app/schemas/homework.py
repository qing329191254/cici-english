from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel, Field, model_validator

from app.schemas.homework_modes import normalize_modes
from app.schemas.words import WordEntryCreate, WordEntryOut


class HomeworkWordOut(WordEntryOut):
    pass


class HomeworkWordMasteryOut(BaseModel):
    word: str
    cards_done: bool = False
    choice_passed: bool = False
    spell_passed: bool = False
    speak_score: float | None = None
    speak_waived: bool = False
    mastered: bool = False


class HomeworkRecipientOut(BaseModel):
    student_id: int
    username: str
    nickname: str
    done: bool = False
    avatar_id: str = "face_blue"
    avatar_url: str | None = None
    allowed_modes: list[str] = Field(default_factory=list)
    # 该生本作业跟读均分（0–100）；无录音则为 null
    speak_score: float | None = None
    # 该生选择、拼写的首次作答正确率（0–1）；没有记录则为 null
    accuracy: float | None = None
    recording_count: int = 0
    pending_review_count: int = 0
    mastered_count: int = 0
    mastery_word_count: int = 0
    speak_unpassed_count: int = 0


class HomeworkOut(BaseModel):
    id: int
    teacher_id: int
    title: str
    subtitle: str = ""
    class_name: str | None = None  # 兼容旧字段，不再用于布置
    created_at: datetime | None = None
    words: list[HomeworkWordOut] = Field(default_factory=list)
    done: bool | None = None
    recipients: list[HomeworkRecipientOut] = Field(default_factory=list)
    # 学生视角：本人被开放的模式；老师列表可能为空
    allowed_modes: list[str] = Field(default_factory=list)
    # 本次交作业新发放的积分；其它接口保持 0
    submit_points_delta: int = 0
    # 交作业后学生当前积分（便于 App 同步余额）
    points: int | None = None
    # 学生视角：是否已达到交作业门槛
    mastery_ready: bool | None = None
    mastered_count: int = 0
    mastery_word_count: int = 0
    word_mastery: list[HomeworkWordMasteryOut] = Field(default_factory=list)
    # 后台配置的跟读过关分
    speak_pass_score: int = 60

    model_config = {"from_attributes": True}


class HomeworkSettingsOut(BaseModel):
    speak_pass_score: int


class HomeworkSettingsUpdate(BaseModel):
    speak_pass_score: int = Field(ge=1, le=100, strict=True)


class HomeworkWordProgressIn(BaseModel):
    word: str = Field(min_length=1, max_length=256)
    kind: str = Field(min_length=1, max_length=32)
    correct: bool | None = None
    score: float | None = None


class HomeworkRecipientIn(BaseModel):
    student_id: int
    modes: list[str] = Field(min_length=1)

    @model_validator(mode="after")
    def _normalize(self) -> HomeworkRecipientIn:
        modes = normalize_modes(self.modes)
        return self.model_copy(update={"modes": modes})


class HomeworkCreate(BaseModel):
    title: str = Field(min_length=1, max_length=128)
    subtitle: str = Field(default="", max_length=256)
    words: list[WordEntryCreate] = Field(min_length=1)
    # 新：按人带模式；与 student_ids 二选一（优先 recipients）
    recipients: list[HomeworkRecipientIn] | None = None
    student_ids: list[int] | None = None

    @model_validator(mode="after")
    def _require_audience(self) -> HomeworkCreate:
        if self.recipients:
            return self
        if self.student_ids:
            return self
        raise ValueError("请至少选择一名学生")


class TeacherHomeworkCountsOut(BaseModel):
    active: int = 0
    done_recent: int = 0
    done_older: int = 0
    pending_review: int = 0


class TeacherHomeworkSummaryOut(BaseModel):
    id: int
    teacher_id: int
    title: str
    subtitle: str = ""
    class_name: str | None = None
    created_at: datetime | None = None
    word_count: int = 0
    recipient_count: int = 0
    completed_count: int = 0
    pending_review_count: int = 0
    # 有跟读录音的学生的均分再平均（0–100）；无人跟读则为 null
    avg_speak_score: float | None = None
    # 有作答记录的学生的正确率再平均（0–1）；无人作答则为 null
    avg_accuracy: float | None = None
    # 收件人开放模式的并集（列表卡片摘要）
    modes_summary: list[str] = Field(default_factory=list)


class TeacherHomeworkListOut(BaseModel):
    items: list[TeacherHomeworkSummaryOut] = Field(default_factory=list)
    total: int = 0
    has_more: bool = False
    counts: TeacherHomeworkCountsOut = Field(default_factory=TeacherHomeworkCountsOut)
