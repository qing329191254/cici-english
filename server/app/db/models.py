import enum
from datetime import datetime

from sqlalchemy import (
    Boolean,
    DateTime,
    Enum,
    Float,
    ForeignKey,
    Integer,
    JSON,
    String,
    Text,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base


class UserRole(str, enum.Enum):
    student = "student"
    teacher = "teacher"
    admin = "admin"


class PresenceStatus(str, enum.Enum):
    idle = "idle"
    studying = "studying"
    gaming = "gaming"
    offline = "offline"


class User(Base):
    __tablename__ = "users"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    username: Mapped[str] = mapped_column(String(64), unique=True, index=True)
    password_hash: Mapped[str] = mapped_column(String(255))
    role: Mapped[UserRole] = mapped_column(
        Enum(UserRole, name="user_role"),
        default=UserRole.student,
    )
    nickname: Mapped[str] = mapped_column(String(64), default="")
    points: Mapped[int] = mapped_column(Integer, default=0)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    class_name: Mapped[str | None] = mapped_column(String(64), nullable=True)
    age: Mapped[int | None] = mapped_column(Integer, nullable=True)
    avatar_preset: Mapped[str] = mapped_column(String(32), default="")
    avatar_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    # 单设备登录：每次登录 +1，JWT 携带 ver，鉴权时必须一致
    token_version: Mapped[int] = mapped_column(Integer, default=0)
    # 最近一次作废旧会话的原因，决定旧设备 401 时的提示
    token_revoke_reason: Mapped[str | None] = mapped_column(String(32), nullable=True)
    presence_status: Mapped[str] = mapped_column(
        String(16), default=PresenceStatus.offline.value
    )
    last_seen_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class PracticeSettings(Base):
    """单行配置：全局教练提示词 + 自由聊/词集聊入口。"""

    __tablename__ = "practice_settings"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    global_system_prompt: Mapped[str] = mapped_column(Text, default="")
    free_talk_enabled: Mapped[bool] = mapped_column(Boolean, default=True)
    free_talk_title: Mapped[str] = mapped_column(String(64), default="自由对话")
    free_talk_subtitle: Mapped[str] = mapped_column(String(128), default="想聊什么都可以")
    free_talk_system_prompt: Mapped[str] = mapped_column(Text, default="")
    word_set_talk_enabled: Mapped[bool] = mapped_column(Boolean, default=True)
    word_set_talk_title: Mapped[str] = mapped_column(String(64), default="带着词集聊")
    word_set_talk_subtitle: Mapped[str] = mapped_column(
        String(128), default="用这组词自由开口"
    )
    word_set_talk_system_prompt: Mapped[str] = mapped_column(Text, default="")
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class PointsSettings(Base):
    """单行配置：积分规则。"""

    __tablename__ = "points_settings"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    homework_submit_points: Mapped[int] = mapped_column(Integer, default=5)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class HomeworkSettings(Base):
    """单行配置：作业过关规则。"""

    __tablename__ = "homework_settings"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    speak_pass_score: Mapped[int] = mapped_column(Integer, default=60)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class PracticeCategory(Base):
    __tablename__ = "practice_categories"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    name: Mapped[str] = mapped_column(String(64), unique=True, index=True)
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class PracticeTopic(Base):
    __tablename__ = "practice_topics"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    slug: Mapped[str] = mapped_column(String(64), unique=True, index=True)
    category_id: Mapped[int] = mapped_column(
        ForeignKey("practice_categories.id", ondelete="RESTRICT"),
        index=True,
    )
    title: Mapped[str] = mapped_column(String(128))
    focus_en: Mapped[str] = mapped_column(String(256), default="")
    subtitle: Mapped[str] = mapped_column(String(128), default="")
    system_prompt: Mapped[str] = mapped_column(Text, default="")
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class PracticeScene(Base):
    __tablename__ = "practice_scenes"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    slug: Mapped[str] = mapped_column(String(64), unique=True, index=True)
    title: Mapped[str] = mapped_column(String(128))
    focus_en: Mapped[str] = mapped_column(String(256), default="")
    ai_role: Mapped[str] = mapped_column(String(64), default="")
    learner_role: Mapped[str] = mapped_column(String(64), default="")
    ai_role_en: Mapped[str] = mapped_column(String(128), default="")
    learner_role_en: Mapped[str] = mapped_column(String(128), default="")
    system_prompt: Mapped[str] = mapped_column(Text, default="")
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class GameCatalog(Base):
    """固定玩法 key 上的运营元数据（名称 / 封面 / 上架 / 排序）。"""

    __tablename__ = "game_catalog"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    key: Mapped[str] = mapped_column(String(32), unique=True, index=True)
    title: Mapped[str] = mapped_column(String(64))
    cover_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    is_published: Mapped[bool] = mapped_column(Boolean, default=True)
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class WordEntryKind(str, enum.Enum):
    word = "word"
    phrase = "phrase"
    sentence = "sentence"


class MallGiftKind(str, enum.Enum):
    virtual = "virtual"
    offline = "offline"


class MallOrderStatus(str, enum.Enum):
    pending = "pending"
    verified = "verified"


class Textbook(Base):
    __tablename__ = "textbooks"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    title: Mapped[str] = mapped_column(String(128))
    series: Mapped[str] = mapped_column(String(64), default="")
    subtitle: Mapped[str] = mapped_column(String(256), default="")
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class TextbookUnit(Base):
    __tablename__ = "textbook_units"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    textbook_id: Mapped[int] = mapped_column(
        ForeignKey("textbooks.id", ondelete="CASCADE"),
        index=True,
    )
    title: Mapped[str] = mapped_column(String(128))
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class WordEntry(Base):
    __tablename__ = "word_entries"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    unit_id: Mapped[int] = mapped_column(
        ForeignKey("textbook_units.id", ondelete="CASCADE"),
        index=True,
    )
    en: Mapped[str] = mapped_column(String(256))
    zh: Mapped[str] = mapped_column(String(256), default="")
    ipa_uk: Mapped[str] = mapped_column(String(128), default="")
    ipa_us: Mapped[str] = mapped_column(String(128), default="")
    example_en: Mapped[str] = mapped_column(String(512), default="")
    example_zh: Mapped[str] = mapped_column(String(512), default="")
    image_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    kind: Mapped[WordEntryKind] = mapped_column(
        Enum(WordEntryKind, name="word_entry_kind"),
        default=WordEntryKind.word,
    )
    sort_order: Mapped[int] = mapped_column(Integer, default=0)


class ContentImportBatch(Base):
    """教材导入批次，用于预览确认后的写入与限时撤销。"""

    __tablename__ = "content_import_batches"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    book_id: Mapped[int] = mapped_column(
        ForeignKey("textbooks.id", ondelete="CASCADE"),
        index=True,
    )
    created_book: Mapped[bool] = mapped_column(Boolean, default=False)
    format: Mapped[str] = mapped_column(String(32), default="auto")
    strategy: Mapped[str] = mapped_column(String(32), default="append")
    destination: Mapped[str] = mapped_column(String(32), default="existing_book")
    filename: Mapped[str] = mapped_column(String(256), default="")
    created_by: Mapped[int | None] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    undo_until: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    undone_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    entry_ids_json: Mapped[str] = mapped_column(Text, default="[]")
    unit_ids_created_json: Mapped[str] = mapped_column(Text, default="[]")
    removed_entries_json: Mapped[str] = mapped_column(Text, default="[]")


class TeacherWordSet(Base):
    __tablename__ = "teacher_word_sets"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    teacher_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    title: Mapped[str] = mapped_column(String(128))
    subtitle: Mapped[str] = mapped_column(String(256), default="")
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class TeacherWordEntry(Base):
    __tablename__ = "teacher_word_entries"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    word_set_id: Mapped[int] = mapped_column(
        ForeignKey("teacher_word_sets.id", ondelete="CASCADE"),
        index=True,
    )
    en: Mapped[str] = mapped_column(String(256))
    zh: Mapped[str] = mapped_column(String(256), default="")
    ipa_uk: Mapped[str] = mapped_column(String(128), default="")
    ipa_us: Mapped[str] = mapped_column(String(128), default="")
    example_en: Mapped[str] = mapped_column(String(512), default="")
    example_zh: Mapped[str] = mapped_column(String(512), default="")
    image_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    kind: Mapped[WordEntryKind] = mapped_column(
        Enum(WordEntryKind, name="teacher_word_entry_kind"),
        default=WordEntryKind.word,
    )
    sort_order: Mapped[int] = mapped_column(Integer, default=0)


class Homework(Base):
    __tablename__ = "homework"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    teacher_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    title: Mapped[str] = mapped_column(String(128))
    subtitle: Mapped[str] = mapped_column(String(256), default="")
    class_name: Mapped[str | None] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )


class HomeworkWord(Base):
    __tablename__ = "homework_words"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    homework_id: Mapped[int] = mapped_column(
        ForeignKey("homework.id", ondelete="CASCADE"),
        index=True,
    )
    en: Mapped[str] = mapped_column(String(256))
    zh: Mapped[str] = mapped_column(String(256), default="")
    ipa_uk: Mapped[str] = mapped_column(String(128), default="")
    ipa_us: Mapped[str] = mapped_column(String(128), default="")
    example_en: Mapped[str] = mapped_column(String(512), default="")
    example_zh: Mapped[str] = mapped_column(String(512), default="")
    image_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    kind: Mapped[WordEntryKind] = mapped_column(
        Enum(WordEntryKind, name="homework_word_kind"),
        default=WordEntryKind.word,
    )
    sort_order: Mapped[int] = mapped_column(Integer, default=0)


class HomeworkProgress(Base):
    __tablename__ = "homework_progress"
    __table_args__ = (UniqueConstraint("homework_id", "student_id", name="uq_hw_student"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    homework_id: Mapped[int] = mapped_column(
        ForeignKey("homework.id", ondelete="CASCADE"),
        index=True,
    )
    student_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    done: Mapped[bool] = mapped_column(Boolean, default=False)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    # 该生开放的练习模式 key 列表；None/空 = 全开放（兼容旧作业）
    allowed_modes: Mapped[list | None] = mapped_column(JSON, nullable=True)
    # 交作业默认积分是否已发放（终身一次；撤回不重置）
    submit_points_awarded: Mapped[bool] = mapped_column(Boolean, default=False)


class HomeworkWordMastery(Base):
    """学生在一份作业里每个词的过关记录，交作业前由系统核对。"""

    __tablename__ = "homework_word_mastery"
    __table_args__ = (
        UniqueConstraint(
            "homework_id",
            "student_id",
            "word",
            name="uq_hw_student_word_mastery",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    homework_id: Mapped[int] = mapped_column(
        ForeignKey("homework.id", ondelete="CASCADE"),
        index=True,
    )
    student_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"),
        index=True,
    )
    word: Mapped[str] = mapped_column(String(256))
    cards_done: Mapped[bool] = mapped_column(Boolean, default=False)
    choice_passed: Mapped[bool] = mapped_column(Boolean, default=False)
    spell_passed: Mapped[bool] = mapped_column(Boolean, default=False)
    speak_score: Mapped[float | None] = mapped_column(Float, nullable=True)
    speak_waived: Mapped[bool] = mapped_column(Boolean, default=False)
    # 选择、拼写第一次作答是否答对；null 表示还没有记录
    choice_first_correct: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    spell_first_correct: Mapped[bool | None] = mapped_column(Boolean, nullable=True)


class HomeworkSpeakReviewStatus(str, enum.Enum):
    pending = "pending"
    done = "done"


class HomeworkSpeakSubmission(Base):
    """作业跟读录音：仅作业链路保存，供老师回听点评。"""

    __tablename__ = "homework_speak_submissions"
    __table_args__ = (
        UniqueConstraint(
            "homework_id",
            "student_id",
            "word",
            name="uq_hw_speak_student_word",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    homework_id: Mapped[int] = mapped_column(
        ForeignKey("homework.id", ondelete="CASCADE"),
        index=True,
    )
    student_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"),
        index=True,
    )
    word: Mapped[str] = mapped_column(String(256))
    word_zh: Mapped[str] = mapped_column(String(256), default="")
    audio_key: Mapped[str] = mapped_column(String(512))
    ai_score: Mapped[float] = mapped_column(Float, default=0)
    status: Mapped[HomeworkSpeakReviewStatus] = mapped_column(
        Enum(HomeworkSpeakReviewStatus, name="homework_speak_review_status"),
        default=HomeworkSpeakReviewStatus.pending,
    )
    comment: Mapped[str] = mapped_column(Text, default="")
    points_delta: Mapped[int | None] = mapped_column(Integer, nullable=True)
    reviewed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class PointsLedger(Base):
    __tablename__ = "points_ledger"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    delta: Mapped[int] = mapped_column(Integer)
    title: Mapped[str] = mapped_column(String(128))
    actor_user_id: Mapped[int | None] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )


class MallGift(Base):
    __tablename__ = "mall_gifts"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    slug: Mapped[str] = mapped_column(String(64), unique=True, index=True)
    title: Mapped[str] = mapped_column(String(128))
    cost: Mapped[int] = mapped_column(Integer)
    kind: Mapped[MallGiftKind] = mapped_column(
        Enum(MallGiftKind, name="mall_gift_kind"),
        default=MallGiftKind.offline,
    )
    description: Mapped[str] = mapped_column(Text, default="")
    stock: Mapped[int] = mapped_column(Integer, default=99)
    enabled: Mapped[bool] = mapped_column(Boolean, default=True)
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    icon_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class MallOrder(Base):
    __tablename__ = "mall_orders"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    # 学生被删后订单保留，user_id 置空，靠下面的快照识别兑换人
    user_id: Mapped[int | None] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    user_username: Mapped[str] = mapped_column(String(64), default="", server_default="")
    user_nickname: Mapped[str] = mapped_column(String(64), default="", server_default="")
    gift_id: Mapped[int] = mapped_column(ForeignKey("mall_gifts.id", ondelete="RESTRICT"), index=True)
    gift_title: Mapped[str] = mapped_column(String(128))
    cost: Mapped[int] = mapped_column(Integer)
    kind: Mapped[MallGiftKind] = mapped_column(Enum(MallGiftKind, name="mall_order_kind"))
    status: Mapped[MallOrderStatus] = mapped_column(
        Enum(MallOrderStatus, name="mall_order_status"),
        default=MallOrderStatus.pending,
    )
    verify_code: Mapped[str] = mapped_column(String(32), default="")
    verified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    verified_by_user_id: Mapped[int | None] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )


class TeacherGroup(Base):
    """老师自建学生分组（按老师隔离）。"""

    __tablename__ = "teacher_groups"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    teacher_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"),
        index=True,
    )
    name: Mapped[str] = mapped_column(String(64))
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class TeacherGroupMember(Base):
    __tablename__ = "teacher_group_members"
    __table_args__ = (
        UniqueConstraint("group_id", "student_id", name="uq_teacher_group_member"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    group_id: Mapped[int] = mapped_column(
        ForeignKey("teacher_groups.id", ondelete="CASCADE"),
        index=True,
    )
    student_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"),
        index=True,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )


class Feedback(Base):
    __tablename__ = "feedback"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    content: Mapped[str] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )


class StudyEvent(Base):
    __tablename__ = "study_events"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    title: Mapped[str] = mapped_column(String(128))
    subtitle: Mapped[str] = mapped_column(String(256), default="")
    result: Mapped[str] = mapped_column(String(256), default="")
    kind: Mapped[str] = mapped_column(String(32), default="")
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )


class SpeakScore(Base):
    __tablename__ = "speak_scores"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    word_set_id: Mapped[int | None] = mapped_column(Integer, nullable=True, index=True)
    word: Mapped[str] = mapped_column(String(256))
    score: Mapped[float] = mapped_column(Float)
    pronunciation: Mapped[float | None] = mapped_column(Float, nullable=True)
    fluency: Mapped[float | None] = mapped_column(Float, nullable=True)
    integrity: Mapped[float | None] = mapped_column(Float, nullable=True)
    wrong_count: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )


class UserWordFavorite(Base):
    """用户收藏词（换手机可同步）；来源标题快照用于分组展示。"""

    __tablename__ = "user_word_favorites"
    __table_args__ = (
        UniqueConstraint("user_id", "word_key", name="uq_user_word_favorite"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    word_key: Mapped[str] = mapped_column(String(256))
    en: Mapped[str] = mapped_column(String(256))
    zh: Mapped[str] = mapped_column(String(512), default="")
    ipa: Mapped[str] = mapped_column(String(128), default="")
    source_type: Mapped[str] = mapped_column(String(32), default="other")
    source_title: Mapped[str] = mapped_column(String(256), default="其它")
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )


class AppReleaseConfig(Base):
    """按平台一条：安卓 APK 直链 / iOS TestFlight 公测链接。"""

    __tablename__ = "app_release_configs"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    platform: Mapped[str] = mapped_column(String(16), unique=True, index=True)
    latest_version: Mapped[str] = mapped_column(String(32), default="1.0.0")
    min_version: Mapped[str] = mapped_column(String(32), default="1.0.0")
    download_url: Mapped[str] = mapped_column(String(1024), default="")
    # 安卓后台上传到 OSS 后的对象键；对外用稳定的 /app/android-apk 跳转
    apk_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    title: Mapped[str] = mapped_column(String(64), default="发现新版本")
    changelog: Mapped[str] = mapped_column(Text, default="")
    enabled: Mapped[bool] = mapped_column(Boolean, default=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
    )


class SeedRecord(Base):
    """内置内容只在首次启动写入一次；运营删光后重启不再补回。"""

    __tablename__ = "seed_records"

    name: Mapped[str] = mapped_column(String(64), primary_key=True)
    applied_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
