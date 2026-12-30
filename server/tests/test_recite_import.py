"""6–9 年级单元背诵版 / 知识清单导入解析。"""

from __future__ import annotations

import pytest

from app.services.content_import import ImportFormat, detect_format, parse_content


RECITE_LINES = [
    "Unit1 You and Me 学习任务单（背诵版）",
    "必背单词",
    "full /fʊl/ adj. 完整的；满的",
    "celebrate v. 庆祝；庆贺",
    "calligraphyn.书法",
    "yourself  pron. 你自己；您自己",
    "核心短语",
    "交朋友 make friends",
    "each other 互相;彼此",
    "中文",
    "英文",
    "辍学",
    "drop out of school",
    "必背句型",
    "How do you spell your name? 你的名字如何拼写？",
    "Nice to meet you, too.",
    "见到你我也很高兴。",
]


TABLE_LINES = [
    "Unit 2 Beyond Earth 单元必背知识（背诵版）",
    "英文单词",
    "音标",
    "词性",
    "中文释义",
    "beyond",
    "/bɪˈjɒnd/",
    "prep. & adv.",
    "超出；在更远处",
    "mini",
    "/ˈmɪni/",
    "prefix",
    "微型的；短的",
    "sing along to",
    "/sɪŋ əˈlɒŋ tuː/",
    "phr.",
    "随着唱",
]


def test_detect_recite_list_not_csv_when_sentence_has_comma() -> None:
    assert detect_format(RECITE_LINES) is ImportFormat.recite_list


def test_parse_recite_list_words_phrases_and_sentences() -> None:
    parsed = parse_content(RECITE_LINES, "auto", filename="Unit1 You and Me 学习任务单（背诵版）.docx")
    assert parsed.format is ImportFormat.recite_list
    assert parsed.units[0].title == "Unit 1"
    by_en = {e.en: e.zh for e in parsed.units[0].entries}
    assert by_en["full"] == "完整的；满的"
    assert by_en["celebrate"] == "庆祝；庆贺"
    assert by_en["calligraphy"] == "书法"
    assert by_en["yourself"] == "你自己；您自己"
    assert by_en["make friends"] == "交朋友"
    assert by_en["each other"] == "互相;彼此"
    assert by_en["drop out of school"] == "辍学"
    assert by_en["How do you spell your name?"] == "你的名字如何拼写？"
    assert by_en["Nice to meet you, too."] == "见到你我也很高兴。"
    assert parsed.units[0].entries[-1].kind.value == "sentence"
    assert "Unit1 You and Me" not in by_en


def test_parse_recite_table_rows() -> None:
    parsed = parse_content(TABLE_LINES, "auto", filename="Unit 2 Beyond Earth.docx")
    by_en = {e.en: e.zh for e in parsed.units[0].entries}
    assert by_en["beyond"] == "超出；在更远处"
    assert by_en["mini"] == "微型的；短的"
    assert by_en["sing along to"] == "随着唱"
    assert "phr" not in by_en
    assert "prefix" not in by_en


def test_missing_chinese_recite_file_is_rejected() -> None:
    lines = [
        "Unit 2 We're Family",
        "husband",
        "wife",
        "cousin",
        "grandparents",
        "relatives",
        "family tree",
    ]
    with pytest.raises(ValueError, match="缺少中文释义"):
        parse_content(lines, "auto", filename="Unit+2+We're+Family单词.docx")


EXAM_LINES = [
    "Unit 2 We're Family",
    "单元重点单词短语句型语法精练",
    "教材考点概览",
    "单",
    "词",
    "名词：meaning, husband, wife, ping‑pong bat",
    "动词：mean, spend, laugh, hike",
    "形容词meaningful, funny, different",
    "短  语",
    "play ping‑pong, every day, a lot of / lots of, have fun",
    "句",
    "型",
    "1.Teng Fei and his grandpa play ping‑pong every week.",
    "5.—Do you play the piano?",
    "—Yes, I do. / No, I don't.",
    "9.He is really funny, and he often makes us laugh.",
    "Sad movies make me cry.",
]


def test_parse_exam_list_without_chinese() -> None:
    assert detect_format(EXAM_LINES) is ImportFormat.exam_list
    parsed = parse_content(
        EXAM_LINES,
        "auto",
        filename="Unit+2+We're+Family单词短语句型语法（教材考点精练）（解析版）.docx",
    )
    assert parsed.format is ImportFormat.exam_list
    assert parsed.units[0].title == "Unit 2"
    ens = [e.en for e in parsed.units[0].entries]
    assert "husband" in ens
    assert "play ping-pong" in ens
    assert "a lot of / lots of" in ens
    assert "Teng Fei and his grandpa play ping-pong every week." in ens
    assert any(e.en.startswith("—Do you play the piano?") and "Yes, I do" in e.en for e in parsed.units[0].entries)
    assert "Sad movies make me cry." in ens
    assert all(not e.zh for e in parsed.units[0].entries)
    kinds = {e.en: e.kind.value for e in parsed.units[0].entries}
    assert kinds["play ping-pong"] == "phrase"


def test_legacy_word_list_still_detected() -> None:
    lines = [
        "Unit 1",
        "1.hello /həˈləʊ/  1. 你好",
        "2.world /wɜːld/  2. 世界",
    ]
    assert detect_format(lines) is ImportFormat.word_list
    parsed = parse_content(lines, "auto")
    assert parsed.entry_count == 2
    assert parsed.units[0].entries[0].en == "hello"


def _pairs(lines: list[str]) -> list[tuple[str, str]]:
    parsed = parse_content(["apple 苹果", "banana 香蕉", "pear 梨", *lines], "recite_list")
    return [(e.en, e.zh) for e in parsed.units[0].entries][3:]


@pytest.mark.parametrize(
    ("line", "en", "zh"),
    [
        ("UK 英国", "UK", "英国"),
        ("America n. 美国；美洲", "America", "美国；美洲"),
        ("mask n. 口罩", "mask", "口罩"),
        ("Good afternoon. 下午好。", "Good afternoon.", "下午好。"),
        ("We watch it on TV. 我们在电视上看。", "We watch it on TV.", "我们在电视上看。"),
        ("works of art 艺术作品", "works of art", "艺术作品"),
        ("have P.E./math/art/... 上体育/数学/美术/…课", "have P.E./math/art/...", "上体育/数学/美术/…课"),
        ("T-shirt n. T 恤衫", "T-shirt", "T恤衫"),
        ("16.X-rayn. X光照片；X射线", "X-ray", "X光照片；X射线"),
        ("It is 60 yuan. 60元。", "It is 60 yuan.", "60元。"),
        ("a 10-minute walk 10分钟的步行路程", "a 10-minute walk", "10分钟的步行路程"),
        ("the connection between A and B A和B之间的联系", "the connection between A and B", "A和B之间的联系"),
        ("Mona Lisa 《蒙娜丽莎》（油画）", "Mona Lisa", "《蒙娜丽莎》（油画）"),
        ("waiter n. （男）服务员", "waiter", "（男）服务员"),
        ("worse adj. (bad的比较级)更差的", "worse", "(bad的比较级)更差的"),
        ("litter /ˈlɪtə(r)/ v. 乱扔  n. 垃圾", "litter", "乱扔；垃圾"),
        ("enough adj. 足够的 adv. 足够地 pron. 足够", "enough", "足够的；足够地；足够"),
        ("15.achen. & v. 疼痛", "ache", "疼痛"),
        ("*everywhere  adv, pron.& conj.到处；所有地方", "everywhere", "到处；所有地方"),
        ("12.leaf   n（pl. leaves ）n.叶，叶子", "leaf", "叶，叶子"),
        ("chemist /'kemɪst/ n .化学家；药剂师", "chemist", "化学家；药剂师"),
        ("km (= kilometre /ˈkɪləmiːtə(r); kɪˈlɒmɪtə(r)/; kilometer)千米；公里", "km", "千米；公里"),
        ("snowman n. 雪人（复数：snowmen）", "snowman", "雪人（复数：snowmen）"),
        ("development n. 发展；壮大 → develop v. 发展；开发", "development", "发展；壮大"),
        ("first adj. 第一的；→ adv. 首先→ firstly adv. 第一", "first", "第一的；首先"),
        ("11. meet at +地点 在(某地)见面", "meet at ...", "在(某地)见面"),
        ("56. the number of ……的数量", "the number of ……", "……的数量"),
        ("---He wants to be ...他想成为……", "He wants to be ...", "他想成为……"),
        ("76.look forward to…期待；期望", "look forward to…", "期待；期望"),
        ("23. 100米赛跑  100-metre races", "100-metre races", "100米赛跑"),
        ("on a diet 介词短语.节食", "on a diet", "节食"),
        ("1.money (钱) We should learn to manage our money well.（我们应该学会好好管理自己的钱。）", "money", "钱"),
    ],
)
def test_recite_line_keeps_full_english_and_gloss(line: str, en: str, zh: str) -> None:
    assert _pairs([line]) == [(en, zh)]


def test_recite_splits_glued_entries() -> None:
    assert _pairs([
        "1.make use of 使用……；利用……2.take a shower 淋浴",
        "coin n.硬币sensen.感觉，感官",
        "1.save money 存钱 I save money to buy a new bike. 我存钱想买一辆新自行车。",
    ]) == [
        ("make use of", "使用……；利用……"),
        ("take a shower", "淋浴"),
        ("coin", "硬币"),
        ("sense", "感觉，感官"),
        ("save money", "存钱"),
        ("I save money to buy a new bike.", "我存钱想买一辆新自行车。"),
    ]


def test_recite_joins_wrapped_glosses() -> None:
    assert _pairs([
        "rush hour /rʌʃ ˈaʊə(r)/ n. （上下班时的）交",
        "通高峰期",
        "*traffic  n.交通；运输",
        "v.（非法）进行交易",
        "5. They dream of going to the moon. 他们梦想去",
        "月球。",
        "6. Hold on to your dreams. 坚持你的梦想。",
    ]) == [
        ("rush hour", "（上下班时的）交通高峰期"),
        ("traffic", "交通；运输；（非法）进行交易"),
        ("They dream of going to the moon.", "他们梦想去月球。"),
        ("Hold on to your dreams.", "坚持你的梦想。"),
    ]


def test_recite_pairs_stay_aligned() -> None:
    assert _pairs([
        "god", "/ɡɒd/", "n.", "神",
        "spacecraft(pl.", "spacecraft)", "/ˈspeɪskrɑːft/", "n.", "宇宙飞船",
        "in case", "/ɪn keɪs/", "phr.", "以防万一",
        "英语", "汉语",
        "get shocked", "遭受电击",
        "on fire", "着火",
        "一、询问零花钱与消费习惯",
        "1.How much pocket money do you get?", "你有多少零花钱？",
        "2.Where do you keep your savings?", "你把存款存放在哪里？",
        "3.这是我表妹第一次来北京。",
        "4.Texting can make things worse.", "发短信可能会让事情变得更糟。",
    ]) == [
        ("god", "神"),
        ("spacecraft", "宇宙飞船"),
        ("in case", "以防万一"),
        ("get shocked", "遭受电击"),
        ("on fire", "着火"),
        ("How much pocket money do you get?", "你有多少零花钱？"),
        ("Where do you keep your savings?", "你把存款存放在哪里？"),
        ("Texting can make things worse.", "发短信可能会让事情变得更糟。"),
    ]


def test_recite_chinese_first_sentences() -> None:
    assert _pairs([
        "1.熟能生巧。", "Practice makes perfect.",
        "2.“这是你的棒球手套吗?”“是的，那是我的。”", "—Is this baseball glove yours?", "—Yes, that's mine.",
        "3.我最喜欢的保持健康的方式是用健身app去锻炼。", "My favourite way is to use an exercise app.",
        "4.我想你。", "I miss you.",
    ]) == [
        ("Practice makes perfect.", "熟能生巧。"),
        ("Is this baseball glove yours? —Yes, that's mine.", "“这是你的棒球手套吗?”“是的，那是我的。”"),
        ("My favourite way is to use an exercise app.", "我最喜欢的保持健康的方式是用健身app去锻炼。"),
        ("I miss you.", "我想你。"),
    ]


def test_recite_gloss_starting_with_name_and_plus_pattern() -> None:
    assert _pairs([
        "Chris began to play the piano.", "Chris开始弹钢琴。",
        "变成......颜色", "turn + 颜色",
        "Starter Unit 1 问候、姓名、自我介绍",
        "第三人称单数形式：brushes       复数形式：brushes",
        "3.tooth   n.牙齿     复数形式：teeth",
    ]) == [
        ("Chris began to play the piano.", "Chris开始弹钢琴。"),
        ("turn ...", "变成……颜色"),
        ("tooth", "牙齿"),
    ]


@pytest.mark.parametrize(
    ("line", "en", "zh"),
    [
        ("full marks 满分", "full marks", "满分"),
        ("1. get full marks 得满分", "get full marks", "得满分"),
        ("满分 full marks", "full marks", "满分"),
        ("perfect score n. 满分", "perfect score", "满分"),
        ("He got full marks. 他得了满分。", "He got full marks.", "他得了满分。"),
        ("knowledge list 知识清单", "knowledge list", "知识清单"),
        ("2. answer key 答案版", "answer key", "答案版"),
        ("teacher's edition 教师版", "teacher's edition", "教师版"),
        ("task sheet 学习任务单", "task sheet", "学习任务单"),
        ("recitation version 背诵版", "recitation version", "背诵版"),
    ],
)
def test_recite_keeps_entries_whose_gloss_has_heading_words(line: str, en: str, zh: str) -> None:
    assert _pairs([line]) == [(en, zh)]


@pytest.mark.parametrize(
    "heading",
    [
        "Unit1 You and Me 学习任务单（背诵版）",
        "Unit+1+A+Day+in+the+Life（知识清单）(答案版）",
        "Unit+7+To+Spend+or+to+Save 知识清单",
        "Happy Birthday（教师版）",
        "Happy Birthday 单元知识清单",
        "Happy Birthday 单元核心知识背诵版",
        "七年级英语PEP知识清单",
        "Module 2 学习任务单",
        "Listening 满分20分",
        "Reading（满分：30分）",
    ],
)
def test_recite_still_skips_document_headings(heading: str) -> None:
    assert _pairs([heading, "orange 橙子"]) == [("orange", "橙子")]


@pytest.mark.parametrize("heading", ["知识清单", "（背诵版）", "答案版", "教师版", "学习任务单", "满分100分"])
def test_recite_does_not_pair_chinese_only_headings(heading: str) -> None:
    assert _pairs([heading, "orphan", "orange 橙子"]) == [("orange", "橙子")]


@pytest.mark.parametrize(
    ("line", "en", "zh"),
    [
        ("No. 1 第一", "No. 1", "第一"),
        ("No.1 第一", "No.1", "第一"),
        ("3. no. 2 第二", "no. 2", "第二"),
        ("Room No. 5 五号房间", "Room No. 5", "五号房间"),
        ("Vol. 2 第二卷", "Vol. 2", "第二卷"),
        ("p. 5 第五页", "p. 5", "第五页"),
        ("Ch. 3 第三章", "Ch. 3", "第三章"),
        ("Fig. 4 图四", "Fig. 4", "图四"),
        ("Jan. 1 一月一日", "Jan. 1", "一月一日"),
        ("Sept. 10 教师节", "Sept. 10", "教师节"),
        ("It is 60 yuan. 60元。", "It is 60 yuan.", "60元。"),
        ("decade n. 10年", "decade", "10年"),
        ("It's 8 p.m. 8点了。", "It's 8 p.m.", "8点了。"),
        ("Will we live here in 100 years?100年后我们还住在这里吗？", "Will we live here in 100 years?", "100年后我们还住在这里吗？"),
    ],
)
def test_recite_keeps_numbered_abbreviations_in_english(line: str, en: str, zh: str) -> None:
    assert _pairs([line]) == [(en, zh)]


@pytest.mark.parametrize(
    ("line", "en", "zh"),
    [
        ("of prep. ……的", "of", "……的"),
        ("of prep.……的", "of", "……的"),
        ("of prep. ...的", "of", "……的"),
        ("of prep. …的", "of", "……的"),
        ("of /əv/ prep. ……的", "of", "……的"),
        ("of /əv/ ……的", "of", "……的"),
        ("to prep. ……地", "to", "……地"),
        ("be good at ... 擅长", "be good at ...", "擅长"),
    ],
)
def test_recite_keeps_ellipsis_after_pos_or_ipa(line: str, en: str, zh: str) -> None:
    assert _pairs([line]) == [(en, zh)]


def test_recite_joins_wrapped_gloss_on_last_entry() -> None:
    assert _pairs(["1. cat n. 猫", "2. rush hour n. （上下班时的）交", "通高峰期"]) == [
        ("cat", "猫"),
        ("rush hour", "（上下班时的）交通高峰期"),
    ]
    assert _pairs(["cat /kæt/ 猫", "科动物"]) == [("cat", "猫科动物")]


@pytest.mark.parametrize("footer", ["第 3 页", "共 5 页", "学科网", "版权所有", "核心短语", "祝你学习愉快。"])
def test_recite_does_not_join_trailing_footer(footer: str) -> None:
    assert _pairs(["cat n. 猫", footer]) == [("cat", "猫")]


@pytest.mark.parametrize(
    ("lines", "ipa"),
    [
        (["cat", "n. 猫"], ""),
        (["1. cat", "n. 猫"], ""),
        (["cat /kæt/", "n. 猫"], "/kæt/"),
        (["cat", "/kæt/", "n. 猫"], "/kæt/"),
        (["cat", "n. /kæt/ 猫"], "/kæt/"),
        (["cat", "n. /kæt/", "猫"], "/kæt/"),
    ],
)
def test_recite_pairs_gloss_line_starting_with_pos(lines: list[str], ipa: str) -> None:
    parsed = parse_content(["apple 苹果", "banana 香蕉", "pear 梨", *lines], "recite_list")
    assert [(e.en, e.zh, e.ipa_uk) for e in parsed.units[0].entries[3:]] == [("cat", "猫", ipa)]


def test_recite_drops_orphan_gloss_line_starting_with_pos() -> None:
    assert _pairs(["核心短语", "n. 猫", "orange 橙子"]) == [("orange", "橙子")]


def test_recite_leaves_unmarked_inline_entries_together() -> None:
    assert len(_pairs(["cat 猫 dog 狗"])) == 1
