"""闪卡自动释义：查词、收短、不误伤普通括号。"""

from __future__ import annotations

import pytest

from app.services.ecdict import (
    EcdictEntry,
    entry_unsuitable_for_learner,
    is_configured,
    lookup,
    lookup_for_learner,
)
from app.db.models import WordEntryKind
from app.services.content_import import ParsedEntry
from app.services.zh_enrich import (
    apply_ecdict,
    clean_generated_zh,
    learner_short_zh,
    with_inflection_mark,
)


def test_clean_generated_zh_strips_labels_and_notes() -> None:
    assert (
        clean_generated_zh("（澳新口）必定的事物（尤指赛马时必赢的马）") == "必定的事物"
    )
    assert clean_generated_zh("眼睛（eye的复数）") == "眼睛"
    assert clean_generated_zh("汉堡包（等于hamburger）") == "汉堡包"
    assert (
        clean_generated_zh("电声额定系统（Electro-Acoustic Rating System）")
        == "电声额定系统"
    )
    assert clean_generated_zh("[医] 花") == "花"
    assert clean_generated_zh("(非正式)燕尾服") == "燕尾服"


def test_clean_generated_zh_keeps_meaningful_parentheses() -> None:
    assert clean_generated_zh("(贮存谷物等的)容器") == "(贮存谷物等的)容器"
    assert clean_generated_zh("（外）祖父") == "（外）祖父"
    assert clean_generated_zh("（带檐儿的）帽子") == "（带檐儿的）帽子"
    assert clean_generated_zh("(Meera)人名") == "(Meera)人名"


def test_unsuitable_learner_entries() -> None:
    assert entry_unsuitable_for_learner(
        EcdictEntry(
            word="ears",
            phonetic="",
            meaning="abbr. 电声额定系统（Electro-Acoustic Rating System）",
            pos="",
            tags="",
        )
    )
    assert entry_unsuitable_for_learner(
        EcdictEntry(word="ate", phonetic="", meaning="eat的过去式", pos="", tags="")
    )
    assert not entry_unsuitable_for_learner(
        EcdictEntry(word="ear", phonetic="", meaning="n. 耳朵, 倾听", pos="", tags="")
    )


def test_flashcard_character_names_do_not_use_dictionary_senses() -> None:
    entry = ParsedEntry(en="Monty", zh="", kind=WordEntryKind.word)
    assert apply_ecdict(entry)
    assert entry.zh == "蒙蒂"


def test_inflection_marks_keep_base_and_forms_apart() -> None:
    assert with_inflection_mark("ate", "吃", "eat") == "吃（过去式）"
    assert with_inflection_mark("was", "是", "be") == "是（过去式）"
    assert with_inflection_mark("were", "是", "be") == "是（过去式，复数）"
    assert with_inflection_mark("giraffes", "长颈鹿", "giraffe") == "长颈鹿（复数）"
    assert with_inflection_mark("swimming", "游泳", "swim") == "游泳（正在）"
    assert with_inflection_mark("glasses", "眼镜", "glasses") == "眼镜"
    assert with_inflection_mark("bed", "床", "bed") == "床"
    assert with_inflection_mark("help/helped", "帮助（过去式）", "") == "帮助（过去式）"
    assert with_inflection_mark("eat", "吃", "eat") == "吃"
    assert with_inflection_mark("ate", "吃（过去式）", "eat") == "吃（过去式）"


def test_learner_short_zh_from_dictionary_line() -> None:
    assert learner_short_zh("n. 耳朵, 倾听, 听觉, 穗") == "耳朵"
    assert learner_short_zh("n. （澳新口）必定的事物（尤指赛马时必赢的马）") == "必定的事物"


@pytest.mark.skipif(not is_configured(), reason="本机没有 ECDICT 词库")
def test_lookup_for_learner_prefers_textbook_senses() -> None:
    ears = lookup_for_learner("ears")
    assert ears is not None
    assert "耳朵" in ears.meaning
    assert lookup("ears") is not None
    assert "电声额定系统" in (lookup("ears").meaning if lookup("ears") else "")

    grapes = lookup_for_learner("grapes")
    assert grapes is not None
    assert "葡萄" in grapes.meaning
    assert "马体葡萄疮" not in grapes.meaning

    raining = lookup_for_learner("raining")
    assert raining is not None
    assert raining.word.lower() == "rain"
    assert "雨" in raining.meaning or "下雨" in raining.meaning

    glasses = lookup_for_learner("glasses")
    assert glasses is not None
    assert "眼镜" in glasses.meaning

    hands = lookup_for_learner("hands")
    assert hands is not None
    assert "手" in hands.meaning

    riding = lookup_for_learner("riding")
    assert riding is not None
    assert "骑" in riding.meaning
    assert "免除" not in riding.meaning

    hiding = lookup_for_learner("hiding")
    assert hiding is not None
    assert "隐" in hiding.meaning or "藏" in hiding.meaning
    assert "兽皮" not in hiding.meaning

    ate = lookup_for_learner("ate")
    assert ate is not None
    assert "吃" in ate.meaning
