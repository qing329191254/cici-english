"""单词英式音标：清洗教材原文音标，缺失或明显有误时用本地词典补。"""

from __future__ import annotations

import difflib
import re

from app.db.models import WordEntryKind
from app.services import ecdict
from app.services.content_import import ImportFormat, ParsedBookContent, ParsedEntry

_VOWELS = "aeiouəɪʊɒʌæɑɔɜɛɐ"
_ALLOWED = set("abdefhijklmnoprstuvwzɡəɪʊɒʌæɑɔɜθðʃʒŋːˈˌ() ")

# 词典里写错、或英美写法混用的常见词。
_FIXES = {
    "grandchildren": "ˈɡræntʃɪldrən",
    "grandparent": "ˈɡrænpeərənt",
    "yours": "jɔːz",
    "smog": "smɒɡ",
    "unfortunately": "ʌnˈfɔːtʃənətli",
    "uncrowded": "ʌnˈkraʊdɪd",
    "pronunciation": "prəˌnʌnsiˈeɪʃn",
    "mobile": "ˈməʊbaɪl",
    "plant": "plɑːnt",
    "bath": "bɑːθ",
    "chance": "tʃɑːns",
    "august": "ˈɔːɡəst",
    "compound": "ˈkɒmpaʊnd",
    "watermelon": "ˈwɔːtəmelən",
    "although": "ɔːlˈðəʊ",
    "thankfully": "ˈθæŋkfəli",
    "tsunami": "tsuːˈnɑːmi",
    "app": "æp",
    "online": "ˌɒnˈlaɪn",
    "offline": "ˌɒfˈlaɪn",
    "theatre": "ˈθɪətə(r)",
    "bored": "bɔːd",
    "importantly": "ɪmˈpɔːtntli",
    "surprisingly": "səˈpraɪzɪŋli",
    "bruised": "bruːzd",
    "nervously": "ˈnɜːvəsli",
    "located": "ləʊˈkeɪtɪd",
    "confusing": "kənˈfjuːzɪŋ",
    "shyly": "ˈʃaɪli",
    "including": "ɪnˈkluːdɪŋ",
    "sportspeople": "ˈspɔːtspiːpl",
    "mooncake": "ˈmuːnkeɪk",
    "firework": "ˈfaɪəwɜːk",
    "laptop": "ˈlæptɒp",
    "sunglasses": "ˈsʌnɡlɑːsɪz",
    "hundreds": "ˈhʌndrədz",
    "millions": "ˈmɪljənz",
    "download": "ˌdaʊnˈləʊd",
    "seahorse": "ˈsiːhɔːs",
    "dr": "ˈdɒktə(r)",
    "mrs": "ˈmɪsɪz",
    "km": "ˈkɪləmiːtə(r)",
    "kg": "ˈkɪləɡræm",
    "vs": "ˈvɜːsəs",
    "dialog": "ˈdaɪəlɒɡ",
    "france": "frɑːns",
    "attitude": "ˈætɪtjuːd",
    "popular": "ˈpɒpjələ(r)",
    "biology": "baɪˈɒlədʒi",
    "useful": "ˈjuːsfl",
    "kiwi": "ˈkiːwiː",
    "according": "əˈkɔːdɪŋ",
    "lisa": "ˈliːsə",
    "linda": "ˈlɪndə",
    "steve": "stiːv",
    "phuket": "puːˈket",
    "sit-up": "ˈsɪt ʌp",
    "push-up": "ˈpʊʃ ʌp",
    "pull-up": "ˈpʊl ʌp",
    "clean-up": "ˈkliːn ʌp",
    "hard-working": "ˌhɑːd ˈwɜːkɪŋ",
    "face-to-face": "ˌfeɪs tə ˈfeɪs",
    "well-known": "ˌwel ˈnəʊn",
    "well-used": "ˌwel ˈjuːzd",
    "world-famous": "ˌwɜːld ˈfeɪməs",
    "part-time": "ˌpɑːt ˈtaɪm",
    "full-time": "ˌfʊl ˈtaɪm",
    "mini-goal": "ˈmɪni ɡəʊl",
    "shot-put": "ˈʃɒt pʊt",
    "kukulkan": "ˌkuːkuːlˈkɑːn",
    "hauptschule": "ˈhaʊptʃuːlə",
    "shh": "ʃ",
    "advertisement": "ədˈvɜːtɪsmənt",
    "clerk": "klɑːk",
    "exoplanet": "ˈeksəʊplænɪt",
    "brushstroke": "ˈbrʌʃstrəʊk",
    "electric": "ɪˈlektrɪk",
    "shut": "ʃʌt",
    "measurement": "ˈmeʒəmənt",
    "foreign": "ˈfɒrən",
    "eraser": "ɪˈreɪzə(r)",
    "penguin": "ˈpeŋɡwɪn",
    "pajamas": "pəˈdʒɑːməz",
    "remains": "rɪˈmeɪnz",
    "cucumber": "ˈkjuːkʌmbə(r)",
    "teenage": "ˈtiːneɪdʒ",
    "teenager": "ˈtiːneɪdʒə(r)",
    "either": "ˈaɪðə(r)",
    "neither": "ˈnaɪðə(r)",
    "mayan": "ˈmaɪən",
    "pauline": "pɔːˈliːn",
    "restaurant": "ˈrestrɒnt",
    "weekend": "ˌwiːkˈend",
    "security": "sɪˈkjʊərəti",
    "per": "pə(r)",
    "poor": "pɔː(r)",
    "community": "kəˈmjuːnəti",
    "ancestor": "ˈænsestə(r)",
    "costume": "ˈkɒstjuːm",
    "pale": "peɪl",
    "shame": "ʃeɪm",
    "sofa": "ˈsəʊfə",
    "reunite": "ˌriːjuˈnaɪt",
    "midnight": "ˈmɪdnaɪt",
    "scottish": "ˈskɒtɪʃ",
    "throughout": "θruːˈaʊt",
    "background": "ˈbækɡraʊnd",
    "carnival": "ˈkɑːnɪvl",
    "perform": "pəˈfɔːm",
    "form": "fɔːm",
    "listener": "ˈlɪsənə(r)",
}

# 英音读 /ɑː/、词典里常写成美音 /æ/ 的词。
_BATH = {
    "after", "afternoon", "afterwards", "ask", "asked", "asking", "answer", "answered", "answers",
    "aunt", "aunts", "bath", "baths", "bathroom", "bathtub", "basket", "basketball", "branch",
    "branches", "can't", "castle", "castles", "chance", "chances", "class", "classes",
    "classroom", "classmate", "classmates", "craft", "spacecraft", "aircraft", "dance", "danced",
    "dancer", "dancing", "demand", "demanded", "demands", "example", "examples", "fast", "fasten",
    "glass", "glasses", "glassware", "glance", "grass", "grassland", "half", "halfway", "last",
    "lastly", "lasting", "laugh", "laughed", "laughing", "laughter", "mask", "masks", "master",
    "masterpiece", "pass", "passed", "passing", "passport", "password", "past", "path", "paths",
    "pathway", "plant", "planted", "plants", "rather", "sample", "samples", "staff", "task",
    "tasks", "vast", "advance", "advanced", "advantage", "advantages", "disadvantage", "command",
    "commander", "disaster", "draft", "grant", "granted", "nasty", "raft", "shaft", "surpass",
    "bypass", "overpass", "underpass", "broadcast", "forecast", "podcast", "trance", "grasp",
    "gasp", "clasp", "blast", "cast", "cask", "flask", "plaster", "replant", "implant", "slant",
    "chant", "enchant",
}

# 同形异读：按中文释义挑读音，都不匹配时用第一项。
_SENSES: dict[str, list[tuple[str, str]]] = {
    "record": [("", "ˈrekɔːd"), ("录制|录音|记下|录下", "rɪˈkɔːd")],
    "present": [("", "ˈpreznt"), ("呈现|颁发|赠送|介绍|提交|展示|提出", "prɪˈzent")],
    "live": [("", "lɪv"), ("现场|直播|实况|活的", "laɪv")],
    "read": [("", "riːd"), ("过去式|过去分词", "red")],
    "close": [("", "kləʊz"), ("近|亲密|密切|紧密", "kləʊs")],
    "use": [("", "juːz"), ("用途|用处", "juːs")],
    "object": [("", "ˈɒbdʒɪkt"), ("反对", "əbˈdʒekt")],
    "produce": [("", "prəˈdjuːs"), ("农产品|产品", "ˈprɒdjuːs")],
    "increase": [("", "ɪnˈkriːs")],
    "lead": [("", "liːd"), ("铅", "led")],
    "content": [("", "ˈkɒntent"), ("满意|满足", "kənˈtent")],
    "excuse": [("", "ɪkˈskjuːz"), ("借口|理由", "ɪkˈskjuːs")],
    "separate": [("", "ˈsepəreɪt"), ("单独|分开的|各自|独立", "ˈseprət")],
    "graduate": [("", "ˈɡrædʒueɪt"), ("毕业生", "ˈɡrædʒuət")],
    "desert": [("", "ˈdezət"), ("抛弃|遗弃|舍弃", "dɪˈzɜːt")],
    "tear": [("", "tɪə(r)"), ("撕|扯", "teə(r)")],
    "bow": [("", "baʊ"), ("^弓", "bəʊ")],
    "row": [("", "rəʊ"), ("争吵|吵架", "raʊ")],
    "wind": [("", "wɪnd"), ("缠绕|蜿蜒|上发条", "waɪnd")],
    "minute": [("", "ˈmɪnɪt"), ("微小|细微", "maɪˈnjuːt")],
    "polish": [("", "ˈpɒlɪʃ"), ("波兰", "ˈpəʊlɪʃ")],
    "essay": [("", "ˈeseɪ")],
    "progress": [("", "ˈprəʊɡres")],
    "project": [("", "ˈprɒdʒekt"), ("投射|投影|放映", "prəˈdʒekt")],
    "conduct": [("", "kənˈdʌkt"), ("行为|举止|品行", "ˈkɒndʌkt")],
    "transport": [("", "ˈtrænspɔːt")],
    "survey": [("", "ˈsɜːveɪ")],
    "refuse": [("", "rɪˈfjuːz"), ("垃圾|废物", "ˈrefjuːs")],
    "estimate": [("", "ˈestɪmeɪt"), ("估计值|估价", "ˈestɪmət")],
    "appropriate": [("", "əˈprəʊpriət")],
    "associate": [("", "əˈsəʊʃieɪt"), ("同事|伙伴", "əˈsəʊʃiət")],
    "wound": [("", "wuːnd")],
    "does": [("", "dʌz")],
    "resume": [("", "rɪˈzjuːm"), ("简历|履历", "ˈrezjumeɪ")],
    "entrance": [("", "ˈentrəns")],
    "console": [("", "kənˈsəʊl"), ("控制台|游戏机", "ˈkɒnsəʊl")],
    "upset": [("", "ʌpˈset")],
    "perfect": [("", "ˈpɜːfɪkt")],
    "address": [("", "əˈdres")],
    "research": [("", "rɪˈsɜːtʃ")],
    "relay": [("", "ˈriːleɪ")],
    "subject": [("", "ˈsʌbdʒɪkt")],
    "complex": [("", "ˈkɒmpleks")],
    "process": [("", "ˈprəʊses")],
    "detail": [("", "ˈdiːteɪl")],
    "concert": [("", "ˈkɒnsət")],
    "absent": [("", "ˈæbsənt")],
    "affect": [("", "əˈfekt")],
    "impress": [("", "ɪmˈpres")],
    "combine": [("", "kəmˈbaɪn")],
    "reform": [("", "rɪˈfɔːm")],
    "recreate": [("", "ˌriːkriˈeɪt")],
    "underground": [("", "ˌʌndəˈɡraʊnd")],
    "overnight": [("", "ˌəʊvəˈnaɪt")],
    "outside": [("", "ˌaʊtˈsaɪd")],
    "inside": [("", "ˌɪnˈsaɪd")],
    "princess": [("", "ˌprɪnˈses")],
    "housewife": [("", "ˈhaʊswaɪf")],
    "bamboo": [("", "ˌbæmˈbuː")],
    "routine": [("", "ruːˈtiːn")],
}

_LETTERS = {
    "a": "eɪ", "b": "biː", "c": "siː", "d": "diː", "e": "iː", "f": "ef", "g": "dʒiː",
    "h": "eɪtʃ", "i": "aɪ", "j": "dʒeɪ", "k": "keɪ", "l": "el", "m": "em", "n": "en",
    "o": "əʊ", "p": "piː", "q": "kjuː", "r": "ɑː(r)", "s": "es", "t": "tiː", "u": "juː",
    "v": "viː", "w": "ˈdʌbljuː", "x": "eks", "y": "waɪ", "z": "zed",
}
# 全大写但按单词读的缩写。
_ACRONYMS = {"nasa", "unesco", "nato", "aids", "covid", "radar", "laser", "scuba"}


def word_key(en: str) -> str:
    s = (en or "").strip().lower()
    s = s.replace("’", "'").replace("‘", "'").replace("\u2011", "-").replace("\u2010", "-")
    return s.strip("+*").strip()


def _is_initialism(en: str) -> bool:
    raw = (en or "").strip()
    return bool(re.fullmatch(r"[A-Z]{2,5}", raw)) and raw.lower() not in _ACRONYMS


def _spell_out(en: str) -> str:
    parts = [_LETTERS[c] for c in en.strip().lower()]
    parts[0] = "ˌ" + parts[0].lstrip("ˈ")
    parts[-1] = "ˈ" + parts[-1].lstrip("ˈ")
    return " ".join(parts)


def _first_variant(text: str, *, legacy: bool) -> str:
    s = text.strip().strip("/[]").strip()
    s = re.split(r"[;；]", s)[0]
    if legacy:
        s = re.split(r"(?<=\S),\s+", s)[0]
        # ECDICT 用 ". " 或 "." 分隔两种读音，其余的 "." 是次重音。
        pieces = re.split(r"\.(?=\s)", s)
        if len(pieces) > 1:
            s = pieces[0]
        elif re.fullmatch(r"[^'.]+\.[^'.]+", s):
            s = s.split(".")[0]
    return s.strip()


def normalize_ipa(raw: str, en: str = "", *, legacy: bool | None = None) -> str:
    """整理成 /…/ 形式的英式音标；不像音标时返回空串。"""
    text = (raw or "").strip()
    if not text:
        return ""
    if legacy is None:
        legacy = "ә" in text or "є" in text or "^" in text
    s = _first_variant(text, legacy=legacy)
    s = s.translate(str.maketrans({
        "'": "ˈ", "’": "ˈ", "‘": "ˈ", "`": "ˈ", "´": "ˈ",
        ":": "ː", "：": "ː", "g": "ɡ", "ә": "ə", "є": "e", "ɛ": "e", "ɐ": "ə",
        "ɹ": "r", "^": "ɡ", "I": "l", "（": "(", "）": ")", "\xa0": " ",
    }))
    s = s.replace(",", "ˌ").replace(".", "ˌ")
    if legacy:
        s = re.sub(rf"əj(?![{_VOWELS}])", "əʊ", s)
        s = re.sub(r"fjl", "fəl", s)
        s = s.replace("hw", "w")
    s = re.sub(r"\s+", " ", s).strip()
    s = re.sub(r"([ˈˌ])\s+", r"\1", s)
    s = re.sub(r"\s+ː", "ː", s)
    key = word_key(en)
    keep_spaces = "-" in key or _is_initialism(en) or (legacy and " " in s)
    if not keep_spaces:
        s = s.replace(" ", "")
    if not s or any(ch not in _ALLOWED for ch in s):
        return ""

    s = s.replace("əː", "ɜː").replace("ɒː", "ɔː").replace("ɒi", "ɔɪ").replace("ɒɪ", "ɔɪ")
    # 美式卷舌改成英式。
    s = re.sub(rf"ɔr(?![{_VOWELS}])", "ɔː", s)
    s = re.sub(rf"([ɑɜɔ]ː)r(?![{_VOWELS}])", r"\1", s)
    s = re.sub(rf"ər(?![{_VOWELS}])", "ə", s)
    s = s.replace("ou", "əʊ").replace("oʊ", "əʊ").replace("əu", "əʊ")
    s = s.replace("ɑɪ", "aɪ").replace("ɑi", "aɪ").replace("ɑu", "aʊ").replace("ɑʊ", "aʊ")
    s = s.replace("o", "ɒ")
    s = re.sub(r"([aeɔ])i(?!ː)", r"\1ɪ", s)
    s = s.replace("au", "aʊ")
    s = re.sub(r"iə", "ɪə", s)
    s = re.sub(r"uə", "ʊə", s)
    s = re.sub(r"a(?![ɪʊ])", "ə", s)
    s = re.sub(r"([ɑɜ])(?!ː)", r"\1ː", s)
    s = re.sub(r"ɔ(?![ːɪ])", "ɒ", s)

    if legacy or not re.search("[ɪʊ]", text):
        s = re.sub(rf"i(?!ː|$)(?![{_VOWELS}])", "ɪ", s)
        s = re.sub(rf"(?<!j)u(?!ː|[{_VOWELS}])", "ʊ", s)
        if legacy:
            s = re.sub(r"(?<=.)fʊl(?=i?$)", "fl", s)
            s = re.sub(r"ju(?=(?:z|d|s|ɪŋ)?$)", "juː", s)
            if key in _BATH:
                s = s.replace("æ", "ɑː", 1)

    s = re.sub(r"ˈ(?=[^ˈˌ]*ˈ)", "ˌ", s)
    if not re.search(f"[{_VOWELS}]", s) and s not in {"ʃ", "hm", "m"}:
        return ""
    return f"/{s}/"


def _skeleton(ipa: str) -> str:
    s = ipa.replace("(r)", "")
    s = re.sub(r"[/ˈˌː() ]", "", s)
    s = re.sub(r"[iɪ]", "i", s)
    s = re.sub(r"[uʊ]", "u", s)
    s = re.sub(r"[ɒɔ]", "o", s)
    s = re.sub(r"ə(?=[lnm])", "", s)
    s = re.sub(r"j(?=u)", "", s)
    return s


def _similar(a: str, b: str) -> bool:
    x, y = _skeleton(a), _skeleton(b)
    return difflib.SequenceMatcher(None, x, y).ratio() >= 0.72


def _garbled(ipa: str) -> bool:
    """原文里识别错的音标常出现不可能的字母组合。"""
    s = ipa.strip("/").replace("(r)", "").replace("(ə)", "")
    if re.search(r"əː|əæ|əɒ|əʌ|æə|ʌə|ɒə", s):
        return True
    if re.search(rf"[eæʌɒ]r(?![{_VOWELS}])", s):
        return True
    return bool(re.search(rf"[^{_VOWELS}ːˈˌ ()]{{5,}}", s))


def _syllables(ipa: str) -> int:
    return len(re.findall(rf"[{_VOWELS}][ː]?(?:[ɪʊə])?", ipa))


def dictionary_ipa(en: str, zh: str = "") -> str:
    """只查单词本身，不借用原形的读音。"""
    key = word_key(en)
    if not key or not re.fullmatch(r"[a-z][a-z'\-]*", key):
        return ""
    if key in _SENSES:
        options = _SENSES[key]
        for pattern, ipa in options[1:]:
            if re.search(pattern, zh or ""):
                return f"/{ipa}/"
        return f"/{options[0][1]}/"
    if key in _FIXES:
        return f"/{_FIXES[key]}/"
    if _is_initialism(en):
        return f"/{_spell_out(en)}/"
    if not ecdict.is_configured():
        return ""
    hit = ecdict._lookup_exact(key)
    if hit is None or not hit.phonetic:
        return ""
    return normalize_ipa(hit.phonetic, en, legacy=True)


def resolve_ipa(en: str, source: str = "", zh: str = "") -> str:
    """原文音标优先；原文缺失、残缺或和词典差得太远时用词典。"""
    key = word_key(en)
    own = normalize_ipa(source, en)
    ref = dictionary_ipa(en, zh)
    if not own:
        return ref
    if not ref:
        return "" if _garbled(own) else own
    if key in _FIXES or _garbled(own):
        return ref
    if key in _SENSES:
        if any(_similar(own, f"/{ipa}/") for _, ipa in _SENSES[key]):
            return own
        return ref
    if not _similar(own, ref):
        return ref
    if "ˈ" not in own and "ˈ" in ref and _syllables(own) > 1:
        return ref
    return own


def fill_entry_ipa(entry: ParsedEntry) -> bool:
    if entry.kind != WordEntryKind.word:
        return False
    before = entry.ipa_uk
    entry.ipa_uk = resolve_ipa(entry.en, entry.ipa_uk, entry.zh)[:128]
    return entry.ipa_uk != before


def fill_parsed_ipa(parsed: ParsedBookContent) -> int:
    if parsed.format not in (ImportFormat.recite_list, ImportFormat.exam_list):
        return 0
    return sum(fill_entry_ipa(e) for u in parsed.units for e in u.entries)
