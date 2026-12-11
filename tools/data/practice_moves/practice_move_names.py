"""Player-facing names from authored labels, with a localized asset fallback."""

import re

from practice_move_markers import DEFENSE_WARNINGS


HAN = re.compile(r"[\u3400-\u9fff]")
BRACKETS = "()（）[]［］【】"
OPEN = set(BRACKETS[::2])
CLOSE = set(BRACKETS[1::2])
DECORATION = " -—–:：_+/&=|，,。.！!、·★⭐️"

# These are cues in AI comments. The original, unmodified comments are passed
# separately to the marker extractor. Keep unrelated words such as 激光 intact.
COLOR_CUE = re.compile(r"(?:[红蓝黑](?:加|接|转)?)+(?:光|眼)|[红蓝]颜(?=连招|\d+连)")
SOURCE_NUMBER = re.compile(r"(?<![A-Za-z0-9])(?:Middle[_ ]*\d+|(?:p\d+)?[ash]\d+|p\d+)(?![A-Za-z0-9])", re.I)
ACTION_CODE = re.compile(
    r"(?<![A-Za-z])(?:ATK|AKT|SP|SKILL|SKIL|SKLL|CA|AUTO|NORMAL|NOMAL|TURNATK|ANTI|ALL|PERFORM|GRAB|GP(?=[_-])|S)"
    r"[\s_/&:：—-]+", re.I,
)
DISPLAY_WORDS = {
    "combo": "连招", "comboend": "连招收尾", "poke": "刺击", "mixup": "变招",
    "hitpunch": "连拳", "trap": "陷阱", "biubiubiu": "连射", "qte": "按键互动",
    "fast": "快速", "buff": "强化", "ca": "大招", "gp": "当身", "ult": "大招",
    "x": "交叉", "l": "左", "r": "右", "a": "甲", "b": "乙", "plus": "强化",
    "dodgeattack": "闪避攻击",
}
CLASS_TYPES = {
    "heavyattack": "重攻击", "heavy": "重攻击", "middleattack": "中攻击",
    "midattack": "中攻击", "lightattack": "轻攻击", "specialattack": "特殊攻击",
    "spcialattack": "特殊攻击", "special": "特殊攻击", "dodgeattack": "闪避攻击",
    "dogeattack": "闪避攻击", "rangeattack": "远程攻击", "rangeskill": "远程招式",
    "criticalart": "大招", "ca": "大招", "skill": "招式", "grab": "投技",
    "combomix": "组合连招", "holddeflectattack": "蓄力弹反攻击", "specialdeflect": "特殊弹反",
    "froststorm": "冰风暴", "dash": "冲刺", "roll": "翻滚", "hit": "打击",
}
CLASS_TYPE = re.compile(r"(?:^|_)(" + "|".join(CLASS_TYPES) + r")(?=_|\d|$)", re.I)


def without_annotations(text):
    # Some original labels mix full- and half-width parentheses, nest them or
    # omit the last closing character. A prefix note can precede the actual name.
    chars, depth = [], 0
    for char in text:
        if char in OPEN:
            depth += 1
        elif char in CLOSE:
            depth = max(0, depth - 1)
        elif depth == 0:
            chars.append(char)
    return "".join(chars)


def class_label(ability):
    stem = ability.rsplit(".", 1)[-1].removesuffix("_C")
    match = CLASS_TYPE.search(stem)
    name = CLASS_TYPES[match[1].lower()] if match else "招式"
    tail = stem[match.end():] if match else stem
    numbers = re.findall(r"(?:^|_|[A-Za-z])([0-9]+)(?=_|$)", tail)
    if numbers:
        name += " " + numbers[-1]
    tokens = tail.lower().strip("_").split("_")
    if match and match[1].lower() in {"dogeattack", "dodgeattack", "dash", "roll"}:
        direction = {"b": "后", "f": "前", "l": "左", "r": "右"}.get(tokens[-1])
        if direction:
            return direction + name
    variants = {"a": "甲", "b": "乙", "alt": "变式", "mad": "狂化", "short": "短式",
                "gun": "枪", "skipsecond": "省略第二段", "fast": "快速", "command": "指令"}
    return " · ".join([name] + [variants[t] for t in tokens if t in variants])


def label(ability, comment):
    text = without_annotations(comment).strip(DECORATION)
    if not text or text.upper().startswith("GA_"):
        return class_label(ability)
    if re.fullmatch(r"A{1,5}|B{1,4}", text, re.I):
        return f"{'甲' if text[0].upper() == 'A' else '乙'}式第{len(text)}段"
    if re.fullmatch(r"(?:DodgeAttack|DogeAttack)_[FBLR]", text, re.I):
        return class_label(text)
    for rule in DEFENSE_WARNINGS.values():
        text = rule.sub("", text)
    text = re.sub(r"接(?=[红蓝黑](?:光|眼)$)", "接后续攻击", text)
    text = COLOR_CUE.sub("", text)
    text = re.sub(r"(?:极难|困难)\s*ComboEnd", "", text, flags=re.I)
    text = SOURCE_NUMBER.sub("", text)
    text = ACTION_CODE.sub("", text)
    text = re.sub(r"换轴([LR])", lambda m: {"L": "左", "R": "右"}[m[1]] + "换轴", text)
    text = re.sub(r"(格挡|当身)GP", r"\1", text, flags=re.I)
    text = re.sub(r"GP\s+fast", "快速当身", text, flags=re.I)
    text = re.sub(r"^Dash-A$", "冲刺甲式", text, flags=re.I)
    text = re.sub(r"([甲乙]|[AB])接", lambda m: {"A": "甲", "B": "乙"}.get(m[1], m[1]) + "式接", text)
    text = re.sub(r"(?<=[\u3400-\u9fff\d])([AB])$", lambda m: " · " + {"A": "甲", "B": "乙"}[m[1]], text)
    text = re.sub(r"(\d+|[一二三四五六七八九十]+)连combo", r"\1连击", text, flags=re.I)
    text = re.sub(r"combo\s*(\d+连)", r"\1击", text, flags=re.I)
    text = re.sub(r"[A-Za-z]+", lambda m: DISPLAY_WORDS.get(m[0].lower(), ""), text)
    text = re.sub(r"[\s_]*=[=\s_]*", " · ", text)
    text = re.sub(r"\s*[_—–-]+\s*", " · ", text)
    text = re.sub(r"(?:\s*·\s*){2,}", " · ", text)
    text = re.sub(r"\s+", " ", text).strip(DECORATION)
    if text in {"投", "按键互动投"}:
        return text + "技"
    if not HAN.search(text) or re.fullmatch(r"[红蓝黑][加接转][红蓝黑]", text):
        return class_label(ability)
    return text
