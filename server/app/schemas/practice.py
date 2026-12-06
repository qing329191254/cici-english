from pydantic import BaseModel, Field


class PracticeCategoryOut(BaseModel):
    id: int
    name: str
    sort_order: int = 0
    is_active: bool = True


class PracticeCategoryCreate(BaseModel):
    name: str = Field(min_length=1, max_length=64)
    sort_order: int = 0
    is_active: bool = True


class PracticeCategoryUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=64)
    sort_order: int | None = None
    is_active: bool | None = None


class PracticeTopicOut(BaseModel):
    id: int
    slug: str
    category_id: int
    category_name: str = ""
    title: str
    focus_en: str = ""
    subtitle: str = ""
    system_prompt: str = ""
    sort_order: int = 0
    is_active: bool = True


class PracticeTopicCreate(BaseModel):
    """运营只填中文；slug / system_prompt 可由服务端自动生成。"""

    slug: str = Field(default="", max_length=64)
    category_id: int
    title: str = Field(min_length=1, max_length=128)
    focus_en: str = Field(default="", max_length=256)  # 存中文「练习说明」亦可
    subtitle: str = Field(default="", max_length=128)
    system_prompt: str = ""
    sort_order: int = 0
    is_active: bool = True


class PracticeTopicUpdate(BaseModel):
    slug: str | None = Field(default=None, max_length=64)
    category_id: int | None = None
    title: str | None = Field(default=None, min_length=1, max_length=128)
    focus_en: str | None = Field(default=None, max_length=256)
    subtitle: str | None = Field(default=None, max_length=128)
    system_prompt: str | None = None
    sort_order: int | None = None
    is_active: bool | None = None


class PracticeSceneOut(BaseModel):
    id: int
    slug: str
    title: str
    focus_en: str = ""
    ai_role: str = ""
    learner_role: str = ""
    ai_role_en: str = ""
    learner_role_en: str = ""
    system_prompt: str = ""
    sort_order: int = 0
    is_active: bool = True


class PracticeSceneCreate(BaseModel):
    """运营只填中文标题/情境/角色；slug 与提示词服务端生成。"""

    slug: str = Field(default="", max_length=64)
    title: str = Field(min_length=1, max_length=128)
    focus_en: str = Field(default="", max_length=256)  # 中文情境说明
    ai_role: str = Field(default="", max_length=64)
    learner_role: str = Field(default="", max_length=64)
    ai_role_en: str = Field(default="", max_length=128)
    learner_role_en: str = Field(default="", max_length=128)
    system_prompt: str = ""
    sort_order: int = 0
    is_active: bool = True


class PracticeSceneUpdate(BaseModel):
    slug: str | None = Field(default=None, max_length=64)
    title: str | None = Field(default=None, min_length=1, max_length=128)
    focus_en: str | None = Field(default=None, max_length=256)
    ai_role: str | None = Field(default=None, max_length=64)
    learner_role: str | None = Field(default=None, max_length=64)
    ai_role_en: str | None = Field(default=None, max_length=128)
    learner_role_en: str | None = Field(default=None, max_length=128)
    system_prompt: str | None = None
    sort_order: int | None = None
    is_active: bool | None = None


class PracticeEntryOut(BaseModel):
    enabled: bool = True
    title: str
    subtitle: str = ""
    system_prompt: str = ""


class PracticeSettingsOut(BaseModel):
    global_system_prompt: str = ""
    free_talk: PracticeEntryOut
    word_set_talk: PracticeEntryOut


class PracticeSettingsUpdate(BaseModel):
    global_system_prompt: str | None = None
    free_talk_enabled: bool | None = None
    free_talk_title: str | None = Field(default=None, max_length=64)
    free_talk_subtitle: str | None = Field(default=None, max_length=128)
    free_talk_system_prompt: str | None = None
    word_set_talk_enabled: bool | None = None
    word_set_talk_title: str | None = Field(default=None, max_length=64)
    word_set_talk_subtitle: str | None = Field(default=None, max_length=128)
    word_set_talk_system_prompt: str | None = None


class PracticeCatalogOut(BaseModel):
    settings: PracticeSettingsOut
    categories: list[PracticeCategoryOut]
    topics: list[PracticeTopicOut]
    scenes: list[PracticeSceneOut]
