"""One-shot: rewrite seed focus_en to Chinese and optionally sync DB by slug."""

from __future__ import annotations

import argparse
import asyncio
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SEED = ROOT / "app" / "db" / "practice_seed_data.json"

TOPIC_FOCUS = {
    "hobby": "聊聊业余爱好",
    "fav_music": "聊聊喜欢的音乐",
    "fav_movie": "聊聊最爱的电影",
    "fav_book": "聊聊最爱的一本书",
    "fav_show": "聊聊喜欢的综艺",
    "fav_series": "聊聊喜欢的电视剧",
    "dream_city": "聊聊最想去的城市",
    "fav_activity": "聊聊最爱做的事情",
    "travel_memory": "聊聊一次难忘的旅行",
    "idol": "聊聊你的偶像",
    "fav_game": "聊聊喜欢的游戏",
    "good_at_sport": "聊聊擅长的运动",
    "instrument": "聊聊喜欢的乐器",
    "photo": "聊聊摄影",
    "diy": "聊聊 DIY 手工",
    "dance": "聊聊跳舞",
    "calligraphy": "聊聊书法",
    "ball_games": "聊聊球类运动",
    "cycling": "聊聊骑行",
    "board_games": "聊聊桌游和棋类",
    "fav_food": "聊聊最爱的美食",
    "fav_restaurant": "聊聊最喜欢的餐厅",
    "cooking": "聊聊做饭经历",
    "healthy_eat": "聊聊健康饮食",
    "food_culture": "聊聊饮食文化",
    "dining_out": "聊聊外出用餐体验",
    "street_food": "聊聊街边小吃",
    "local_food": "聊聊地方特产",
    "food_festival": "聊聊美食节日",
    "canteen": "聊聊学校食堂",
    "snacks": "聊聊零食甜品",
    "organic": "聊聊有机食品",
    "life_rant": "聊聊生活吐槽",
    "personal_story": "聊聊一次个人经历",
    "learning_story": "聊聊学习经历",
    "family_intro": "介绍自己的家人",
    "best_friend": "聊聊最好的朋友",
    "childhood": "聊聊童年回忆",
    "highlight": "聊聊一次高光时刻",
    "future_plan": "聊聊未来规划",
    "growth": "聊聊成长故事",
    "challenge": "聊聊挑战与突破",
    "gratitude": "聊聊值得感恩的事",
    "reflection": "聊聊失败与反思",
    "self_intro": "做个自我介绍",
    "life_insight": "聊聊人生感悟",
    "ai_human": "聊聊 AI 与人类",
    "gadgets": "聊聊电子产品",
    "future_world": "聊聊未来世界",
    "virtual_world": "聊聊虚拟世界",
    "space": "聊聊太空探索",
    "life_science": "聊聊生命科学",
    "cyber_security": "聊聊网络安全",
    "privacy": "聊聊网络隐私",
    "smart_home": "聊聊智能家居",
    "virtual_assistant": "聊聊虚拟助手",
    "eco_tech": "聊聊生态科技",
    "biotech": "聊聊生物技术",
    "china_history": "聊聊中国历史",
    "world_history": "聊聊世界历史",
    "meaning_life": "聊聊生命的意义",
    "china_culture": "聊聊中国文化",
    "east_west": "聊聊东西方差异",
    "ancient_thought": "聊聊古代哲学思想",
    "ancient_civ": "聊聊古代文明",
    "moral_phil": "聊聊道德哲学",
    "modern_history": "聊聊近现代史",
    "phil_think": "聊聊哲学思考",
    "culture_change": "聊聊文化变迁",
    "social_progress": "聊聊社会进步",
    "public_transport": "聊聊公共交通",
    "environment": "聊聊环境保护",
    "etiquette": "聊聊社交礼仪",
    "edu_fair": "聊聊教育公平",
    "charity": "聊聊慈善公益",
    "public_safety": "聊聊公共安全",
    "internet_impact": "聊聊互联网的影响",
    "ai_ethics": "聊聊人工智能伦理",
    "social_duty": "聊聊社会责任",
    "community": "聊聊社区建设",
    "cultural_diversity": "聊聊文化多样性",
    "urban_life": "聊聊城市化生活",
}

SCENE_FOCUS = {
    "scene_greeting": "和新同学打招呼，开始简短对话",
    "scene_ask_way": "向路人问路",
    "scene_buy_clothes": "在服装店买衣服",
    "scene_hotel_checkin": "在酒店办理入住",
    "scene_hotel_book": "预定酒店房间",
    "scene_rent": "租房并询问房间情况",
    "scene_study_abroad": "讨论留学申请",
    "scene_ask_leave": "向老师请假",
    "scene_restaurant": "在餐厅点餐",
    "scene_convenience": "在便利店购物",
    "scene_haircut": "去理发店理发",
    "scene_doctor": "看医生描述病情",
    "scene_birthday": "参加生日派对",
    "scene_school_register": "开学第一天报到注册",
    "scene_new_roommate": "认识新舍友",
    "scene_library": "在图书馆借书",
    "scene_new_classmate": "认识新同学",
    "scene_speech": "做简短的课堂演讲",
    "scene_taxi": "打车出行",
    "scene_local_food": "品尝并讨论当地美食",
    "scene_canteen": "在学校食堂点餐",
    "scene_bank": "在银行办理简单业务",
    "scene_post_office": "在邮局寄快递",
    "scene_airport": "在机场求助问询",
    "scene_lost": "报丢失物",
    "scene_invite": "邀请同学参加活动",
    "scene_apology": "道歉并解释原因",
    "scene_phone": "进行简短电话沟通",
    "scene_return": "退换商品",
    "scene_club": "参加社团招新",
}


def rewrite_seed() -> dict:
    data = json.loads(SEED.read_text(encoding="utf-8"))
    missing_topics: list[str] = []
    missing_scenes: list[str] = []
    for item in data.get("topics") or []:
        slug = str(item.get("slug") or "")
        if slug in TOPIC_FOCUS:
            item["focus_en"] = TOPIC_FOCUS[slug]
        else:
            missing_topics.append(slug)
            item["focus_en"] = f"聊聊{item.get('title') or slug}"
    for item in data.get("scenes") or []:
        slug = str(item.get("slug") or "")
        if slug in SCENE_FOCUS:
            item["focus_en"] = SCENE_FOCUS[slug]
        else:
            missing_scenes.append(slug)
            item["focus_en"] = str(item.get("title") or slug)
    SEED.write_text(
        json.dumps(data, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    if missing_topics:
        print("missing topic slugs:", missing_topics)
    if missing_scenes:
        print("missing scene slugs:", missing_scenes)
    print(f"rewrote seed: {SEED}")
    return data


async def sync_db(data: dict) -> None:
    sys.path.insert(0, str(ROOT))
    from sqlalchemy import select

    from app.api.routes.practice import _scene_system_prompt, _topic_system_prompt
    from app.db.models import PracticeScene, PracticeTopic
    from app.db.session import AsyncSessionLocal

    topic_map = {
        str(i["slug"]): str(i["focus_en"])
        for i in (data.get("topics") or [])
        if i.get("slug")
    }
    scene_map = {
        str(i["slug"]): str(i["focus_en"])
        for i in (data.get("scenes") or [])
        if i.get("slug")
    }

    updated_topics = 0
    updated_scenes = 0
    async with AsyncSessionLocal() as session:
        topics = (await session.execute(select(PracticeTopic))).scalars().all()
        for row in topics:
            focus = topic_map.get(row.slug)
            if not focus:
                continue
            row.focus_en = focus
            row.system_prompt = _topic_system_prompt(title=row.title, focus=focus)
            updated_topics += 1

        scenes = (await session.execute(select(PracticeScene))).scalars().all()
        for row in scenes:
            focus = scene_map.get(row.slug)
            if not focus:
                continue
            row.focus_en = focus
            row.system_prompt = _scene_system_prompt(
                title=row.title,
                focus=focus,
                ai_role=row.ai_role or "",
                learner_role=row.learner_role or "",
            )
            updated_scenes += 1
        await session.commit()
    print(f"updated topics={updated_topics} scenes={updated_scenes}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--db", action="store_true", help="also update current database")
    args = parser.parse_args()
    data = rewrite_seed()
    if args.db:
        asyncio.run(sync_db(data))


if __name__ == "__main__":
    main()
