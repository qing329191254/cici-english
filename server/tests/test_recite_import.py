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
