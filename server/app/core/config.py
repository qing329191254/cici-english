from pathlib import Path
from typing import Annotated

from pydantic import field_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict

DEFAULT_SECRET_KEY = "change-me-in-production"
# 仓库里公开出现过的密钥，生产环境一律不能用。
_PUBLIC_SECRET_KEYS = frozenset({
    "",
    DEFAULT_SECRET_KEY,
    "replace-with-a-long-random-string",
    "test-secret-for-pytest",
    "ui-e2e-local-secret",
})
# 生产由 systemd 服务 cici-api 拉起，按进程所在的 cgroup 判断，不依赖 .env 里的开关。
_CGROUP_FILE = Path("/proc/self/cgroup")
_PRODUCTION_UNIT = "cici-api.service"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8")

    app_name: str = "Cici English API"
    debug: bool = True
    api_prefix: str = "/api/v1"
    secret_key: str = DEFAULT_SECRET_KEY
    access_token_expire_minutes: int = 60 * 24 * 7
    database_url: str = "sqlite+aiosqlite:///./data/cici_english.db"
    # NoDecode: 允许 .env / systemd 用逗号分隔，而不是 JSON 数组
    cors_origins: Annotated[list[str], NoDecode] = [
        "http://localhost:5173",
        "http://127.0.0.1:5173",
        "http://120.27.15.145",
        "http://120.27.15.145:5173",
        "https://cicilongkou.cn",
        "https://www.cicilongkou.cn",
    ]
    admin_username: str = "admin"
    # 只在首次创建管理员时使用，代码里不带默认值；为空则不创建
    admin_password: str = ""
    # 启动时补建测试学生 1001 / 老师 2001 及其示例积分、作业、词集。
    # 只给本地开发和测试库用；生产保持 false，删掉的测试号和示例数据不会在重启后复活。
    seed_demo_accounts: bool = False

    # 阿里云 OSS（私有 Bucket；读写默认走同城内网，对外经 /api/v1/media 反代）
    oss_endpoint: str = "https://oss-cn-qingdao.aliyuncs.com"
    # 空则由 oss_endpoint 推导 *-internal.aliyuncs.com
    oss_internal_endpoint: str = ""
    # 生产 ECS 同城请保持 true；本机无内网时在 .env 设 OSS_USE_INTERNAL=false
    oss_use_internal: bool = True
    oss_bucket: str = "cici-english-media"
    oss_access_key_id: str = ""
    oss_access_key_secret: str = ""
    oss_prefix: str = "cici/"
    oss_region: str = "cn-qingdao"
    # 已绑定到 Bucket 的备案域名（如 https://dl.cicilongkou.cn），用于大文件（APK）下载分流；
    # 留空则一律由 ECS 出口下载。
    oss_download_domain: str = ""
    # App/Admin 媒体绝对地址前缀（不含 /api/v1）
    public_base_url: str = "https://cicilongkou.cn"

    # 阿里云智能科教 / 先声口语评测（AppSecret 仅服务端）
    aicontent_app_id: str = ""
    aicontent_app_secret: str = ""
    aicontent_auth_url: str = "https://api.cloud.ssapi.cn/auth/authorize"
    aicontent_eval_base_url: str = "https://api.cloud.ssapi.cn"
    aicontent_warrant_ttl_seconds: int = 7200

    # 火山方舟 / 豆包语音（密钥仅服务端）
    volc_ark_api_key: str = ""
    volc_ark_base_url: str = "https://ark.cn-beijing.volces.com/api/v3"
    # 模型 ID 或推理接入点 ID；默认 Seed-2.0-lite
    volc_ark_model_id: str = "doubao-seed-2-0-lite-260428"
    volc_speech_api_key: str = ""
    volc_tts_resource_id: str = "seed-tts-3.0"  # 兼容旧字段；3.0 实际用 model_id
    volc_tts_model_id: str = "doubao-seed-tts-3.0"
    # 教学向：女/男 × 美/英/全球
    volc_tts_voice_id: str = "multi_female_myra_v3_uranus_bigtts"  # Myra 美式女
    volc_tts_voice_id_male: str = "multi_male_kevin_v3_uranus_bigtts"  # Kevin 美式男
    volc_tts_voice_id_uk: str = "multi_female_stokie_v3_uranus_bigtts"  # Stokie 英式女
    volc_tts_voice_id_male_uk: str = "multi_male_benukaudiobook_v3_uranus_bigtts"  # Tobias 英式男
    volc_tts_voice_id_global: str = "multi_female_lisa_v3_uranus_bigtts"  # Lisa 全球女
    volc_tts_voice_id_male_global: str = "multi_male_tim_v3_uranus_bigtts"  # Tim 全球男
    # 中文释义播报（Seed TTS 3.0 音色；language_code=zh）
    volc_tts_voice_id_zh: str = "multi_female_shaoergushi_v3_uranus_bigtts"  # 少儿故事
    volc_tts_voice_id_zh_male: str = "multi_male_taocheng_v3_uranus_bigtts"  # 小天
    volc_asr_resource_id: str = "volc.seedasr.sauc.duration"
    volc_tts_base_url: str = "https://voice.cn-beijing.volces.com"

    # 用户协议 / 隐私政策静态站目录（含 content/*.json 与 *.html）
    # 生产：/opt/cici-english/website/legal ；本地默认相对 server 工作目录
    legal_dir: str = "../website/legal"

    # App Store Connect（TestFlight 自动同步；.p8 放服务器本地，勿入库）
    asc_issuer_id: str = ""
    asc_key_id: str = ""
    asc_private_key_path: str = ""
    asc_app_id: str = "6850539271"

    @field_validator("cors_origins", mode="before")
    @classmethod
    def parse_cors_origins(cls, value: object) -> object:
        if isinstance(value, str):
            raw = value.strip()
            if not raw:
                return []
            if raw.startswith("["):
                return value
            return [item.strip() for item in raw.split(",") if item.strip()]
        return value


settings = Settings()


def is_production() -> bool:
    try:
        lines = _CGROUP_FILE.read_text(encoding="utf-8").splitlines()
    except OSError:
        return False
    return any(_PRODUCTION_UNIT in line.split(":", 2)[-1].split("/") for line in lines)


def require_production_secret() -> None:
    """生产环境缺少自己的 SECRET_KEY 时拒绝启动，避免用公开密钥签发登录凭证。"""
    if is_production() and settings.secret_key.strip() in _PUBLIC_SECRET_KEYS:
        raise RuntimeError(
            "生产环境未配置 SECRET_KEY：请在 server/.env 里设置一段足够长的随机字符串，再重启 cici-api"
        )
