from datetime import datetime

from pydantic import BaseModel, Field


class HomeworkSpeakSubmissionOut(BaseModel):
    id: int
    homework_id: int
    word: str
    word_zh: str = ""
    ai_score: float
    status: str
    created_at: datetime

    model_config = {"from_attributes": True}


class StudentSpeakReviewOut(BaseModel):
    id: int
    word: str
    word_zh: str = ""
    ai_score: int
    comment: str
    reviewed_at: datetime | None = None


class TeacherReviewOut(BaseModel):
    id: int
    batch_id: str
    batch_title: str
    student_id: int
    student_name: str
    student_avatar_id: str = "face_blue"
    student_avatar_url: str | None = None
    word: str
    word_zh: str = ""
    ai_score: int
    speak_pass_score: int = 60
    speak_passed: bool = False
    audio_url: str | None = None
    recording_version: str = ""
    submitted_at: datetime
    status: str
    homework_word_count: int
    spoken_count: int
    homework_completed: bool
    comment: str | None = None
    points_delta: int | None = None
    reviewed_at: datetime | None = None


class TeacherReviewSubmit(BaseModel):
    comment: str = ""
    points_delta: int = Field(default=0, ge=-100, le=100)
    # 老师打开时看到的录音版本；旧版 App 不传时不校验。
    recording_version: str | None = None
