"""Derive player-facing warnings from the stock assets used by the selected move."""

import re
from collections import defaultdict
from functools import lru_cache


NEGATIVE = r"(?:无法|不能|不可以|不可|无视)\s*(?:被\s*)?"
DEFENSE_WARNINGS = {
    "unblockable": re.compile(NEGATIVE + r"(?:防御|格挡|防守|[防挡](?=$|[，。、；：:（）()\s/+_-]))"),
    "undodgeable": re.compile(NEGATIVE + r"(?:闪避|躲避|躲闪|回避|闪|躲)"),
    "unparryable": re.compile(NEGATIVE + r"(?:弹反|招架)"),
    "unstoppable": re.compile(r"(?:无法|不能|不可)\s*(?:被\s*)?阻挡"),
}
ULTIMATE = re.compile(r"大招|终结技|(?:^|[\s./_-])(?:Ultimate|CA)(?=$|[\s./_—:：-]|[\u3400-\u9fff])", re.I)


def authored_markers(comment, tags):
    result = [key for key, pattern in DEFENSE_WARNINGS.items() if pattern.search(comment)]
    if "CA" in tags or any(ULTIMATE.search(value) for value in [comment, *tags]):
        result.append("ultimate")
    return result


def asset(ref):
    if not isinstance(ref, dict):
        return ""
    return (ref.get("ObjectPath") or ref.get("AssetPathName") or "").rsplit(".", 1)[0]


def lookup(exports, ref):
    index = (ref or {}).get("ObjectPath", "").rsplit(".", 1)[-1]
    if index.isdecimal() and int(index) < len(exports):
        return exports[int(index)]
    return {}


EYE_ACTION = "GAAction_WeaponParticle_BlueRedEye_C"
POWER_ACTION = "GAAction_PowerAttackParticle_C"
GRAB_BASE = "/SGameExecution/GA/GA_ExecutionAbilityBase_Grab"


def export_key(action):
    return ((action.get("Outer") or {}).get("ObjectPath"), action.get("Name"))


def visual_color(effect):
    stem = effect.rsplit("/", 1)[-1]
    # The same universal telegraphs are also placed with generic particle actions.
    match = re.fullmatch(r"NS_AttackAlert(?:Hun)?_(Blue|Red)_\d+", stem, re.I)
    if match:
        return match.group(1).lower()
    if stem == "NS_AttackAlert_Post_001":
        return "black"


def action_gate(props, owned=()):
    requirements = props.get("ActivationRequirements") or {}
    required = requirements.get("RequireTags") or []
    ignored = requirements.get("IgnoreTags") or []
    # A required child also satisfies an exclusion on its parent. An ignore
    # condition alone can pass, including one on the broad Ability tag.
    def matches(held, queried):
        return held == queried or held.startswith(queried + ".")
    if any(matches(t, excluded) for t in (*required, *owned) for excluded in ignored):
        return None
    required = [t for t in required if not any(matches(held, t) for held in owned)]
    return frozenset([("require", t) for t in required] + [("ignore", t) for t in ignored])


# These are properties of the opponent/encounter. Resolve on that live actor
# when F2 opens. Attack-local tags below must be evaluated at the cue instead.
def encounter_tag(tag):
    return (tag == "ddsd" or tag.endswith((".FriendlyNPC", ".ZuoShang.Tutorial", ".ZuoShang.Ending"))
            or tag.startswith(("CharacterType.", "Difficulty.", "CharacterState.EditorDebug.")))


ATTACK_STATES = {
    "Ability.Action.ShaqiReinforced": ("杀气强化", "Fury-enhanced"),
    "CharacterState.AbilityState.LionDancer.Overheat": ("首领过热", "the boss is overheated"),
    "CharacterState.AbilityState.YanQianSui.Buff.Red": ("红色强化生效", "the red buff is active"),
    "CharacterState.AbilityState.YanQianSui.Buff.Blue": ("蓝色强化生效", "the blue buff is active"),
    "CharacterState.AbilityState.WuLengShuang.Success": ("首领当身成功", "the boss successfully counters"),
    "CharacterState.AbilityState.YuDing.Grab.Kill": ("投技触发处决", "the grab triggers an execution"),
    "CharacterState.AbilityState.PowerMan.Atk.Far": ("使用远距离攻击", "using the ranged attack"),
    "CharacterState.AbilityState.ChangHong.P2.Synergy": ("与同伴合击", "performing a joint attack"),
    "CharacterState.AbilityState.Common.Hidden": ("首领隐身", "the boss is hidden"),
    "CharacterState.AIState.Special.CanSpecialInterrupt": ("可发动特殊打断", "a special interrupt is available"),
    "CharacterState.Combat.ComboPoint": ("进入连段衔接点", "a combo link opens"),
    "CharacterState.Combat.ComboPoint.ComboPoint_1": ("到达第一连段衔接点", "the first combo link opens"),
    "CharacterState.Combat.ComboPoint.ComboPoint_2": ("到达第二连段衔接点", "the second combo link opens"),
}
NEGATIVE_STATES = {
    "CharacterState.AbilityState.LionDancer.Overheat": ("首领未过热", "the boss is not overheated"),
    "CharacterState.AbilityState.PowerMan.Atk.Far": ("未使用远距离攻击", "not using the ranged attack"),
    "CharacterState.AbilityState.ChangHong.P2.Synergy": ("未与同伴合击", "not performing a joint attack"),
    "CharacterState.AbilityState.Common.Hidden": ("首领现身", "the boss is visible"),
}
HIT_RESULTS = {
    "DirectHit": ("命中", "hit"), "Deflect": ("被格挡", "blocked"), "PerfectDeflect": ("被弹反", "parried"),
    "Dodge": ("被闪避", "dodged"), "None": ("未命中", "missed"),
}
OPTIONAL = ("optional",)


def simplify(paths):
    """Drop redundant routes, including the union of both settings of one tag."""
    paths = set(paths)
    while True:
        reduced = {p for p in paths if not any(q < p for q in paths)}
        for path in tuple(reduced):
            for token in path:
                if token[0] not in ("require", "ignore"):
                    continue
                rest = path - {token}
                inverse = ("ignore" if token[0] == "require" else "require", token[1])
                if rest | {inverse} in reduced:
                    reduced.add(rest)
        if reduced == paths:
            return paths
        paths = reduced


def decorator_tests(decorators):
    tests = set()
    for node in decorators:
        kind, props = node.get("Type"), node.get("Properties", {})
        if kind == "BTDecorator_HasMatchingTags" and len(props.get("Tags", ())) == 1:
            tag = props["Tags"][0]
            tests.add(("ignore" if props.get("bInverseCondition") else "require", tag))
        elif kind == "BTDecorator_SwitchBulletHitResultCache_C" and not props.get("bInverseCondition"):
            matches = props.get("MatchRule", ())
            if len(matches) != 1: continue
            vals = next((v for k, v in matches[0].items() if k.startswith("RequiredTags_")), [])
            results = [HIT_RESULTS.get(v.rsplit(".", 1)[-1]) for v in vals]
            if results and all(results):
                tests.add(("test", "前一击" + "或".join(x[0] for x in results),
                           "previous strike " + " or ".join(x[1] for x in results)))
        elif (kind == "BTDecorator_Attribute" and not props.get("bInverseCondition")
              and props.get("Attribute", {}).get("AttributeName") == "Health"
              and props.get("SecondAttribute", {}).get("AttributeName") == "Health_Max"
              and props.get("CalculateMethod") == "ECharacterAttributeCalcMethod::Divide"
              and props.get("CompareMethod") == "ECharacterAttributeCompareMethod::LessOrEqual"
              and not props.get("ActorToCheck")):
            percent = f"{props['Value'] * 100:g}%"
            tests.add(("test", "首领血量不高于" + percent, "boss health at or below " + percent))
    return frozenset(tests)


def skipped_cue(row, name, jumps):
    """A forward seek can skip a cue entirely or land inside a live effect."""
    cue_time = row.get("StartTime", 0)
    extra = set()
    for jump_row, kind, props, gate in jumps:
        start, dest = jump_row.get("StartTime", 0), props.get("Start Time Seconds", 0)
        if props.get("Timeline", "").lower() != name or not start < cue_time < dest:
            continue
        if kind == "GAAction_JumpTimeline_C":
            if not gate:
                if dest >= cue_time + row.get("duration", 0):
                    return None
                extra.add(("unknownSeek",))
                continue
            if len(gate) == 1 and dest >= cue_time + row.get("duration", 0):
                (mode, tag), = gate
                extra.add(("ignore" if mode == "require" else "require", tag))
            else:
                extra.add(("unknownSeek",))
        elif kind == "GAA_JumpTimelineByDistance_C":
            if gate or props.get("Jump On End", True) or props.get("InverseCondition"):
                extra.add(("unknownSeek",))
                continue
            meters = f"{props.get('Distance', 300) / 100:g}"
            if dest < cue_time + row.get("duration", 0):
                extra.add(("distanceSeek", meters))
            else:
                extra.add(("when", f"前摇锁定距离始终超过{meters}米",
                           f"lock-on distance stays above {meters} m during startup"))
        else:
            extra.add(("unknownSeek",))
    return extra


class LightCatalog:
    def __init__(self, abilities, supplemental, move_names=None):
        self.assets = {**supplemental, **abilities}
        self.move_names = move_names or {}
        self.defaults = {}
        for kind in (EYE_ACTION, POWER_ACTION):
            package = "/PBZCombatAsset/Prototypes/Actions/" + kind.removesuffix("_C")
            default = next(d for d in supplemental[package] if d["Name"] == "Default__" + kind)
            self.defaults[kind] = default["Properties"]["NiagaraEffect"]
        self.inactive_cues = self.variant_only_cues()

    def variant_only_cues(self):
        """Recognize the three-track normal/heavy swap used by stock variants."""
        result = set()
        muted = {"IgnoreTags": ["Ability"]}
        for exports in self.assets.values():
            cls = next((d for d in exports if d["Type"] == "LegoAbilityBlueprintGeneratedClass"), {})
            groups = cls.get("Properties", {}).get("ActionOverrides", ())
            if not groups:
                continue
            tracks, inherited, _ = self.ability_tracks(asset(cls.get("SuperStruct") or cls.get("Super")))
            for group in groups:
                name = group["TimelineName"].lower()
                if name not in tracks:
                    continue
                track, source = tracks[name]
                original = {row["Guid"]: row["Action"] for row in track["Properties"].get("Actions", ())}
                cues, heavy_enabled, normal_muted, upgraded_hit = set(), False, False, False
                for row in group.get("Overrides", ()):
                    guid, ref = row["Key"], row.get("Value")
                    old = inherited.get((name, guid), lookup(source, original.get(guid)))
                    new = lookup(self.assets.get(asset(ref), ()), ref)
                    if not old or old["Type"] != new.get("Type"):
                        continue
                    before, after = old.get("Properties", {}), new.get("Properties", {})
                    gates = before.get("ActivationRequirements") or {}, after.get("ActivationRequirements") or {}
                    if old["Type"] == POWER_ACTION and gates == (muted, {}):
                        cues.add(export_key(old))
                    if old["Type"] == "LGAAction_DurationBulletWithDeflect":
                        old_type, new_type = before.get("DeflectBulletType"), after.get("DeflectBulletType")
                        if old_type == new_type == "EDeflectBulletType::PowerAttack" and gates == (muted, {}):
                            heavy_enabled = True
                        if old_type == new_type and old_type in (None, "EDeflectBulletType::Normal") and gates == ({}, muted):
                            normal_muted = True
                        if (old_type in (None, "EDeflectBulletType::Normal") and new_type == "EDeflectBulletType::PowerAttack"
                                and gates == ({}, {})):
                            upgraded_hit = True
                # The same GUIDs replace a normal hit with an enabled heavy hit
                # and its cue. A generic IgnoreTags condition alone never proves it.
                if (heavy_enabled and normal_muted) or upgraded_hit:
                    result.update(cues)
        return result

    @lru_cache(maxsize=None)
    def activation_tags(self, path):
        exports = self.assets.get(path, ())
        cdo = next((d.get("Properties", {}) for d in exports if d["Name"].startswith("Default__")), {})
        if "ActivationOwnedTags" in cdo:
            return tuple(cdo["ActivationOwnedTags"])
        cls = next((d for d in exports if d["Name"] == path.rsplit("/", 1)[-1] + "_C"), {})
        parent = asset(cls.get("SuperStruct") or cls.get("Super"))
        return self.activation_tags(parent) if parent in self.assets and parent != path else ()

    @lru_cache(maxsize=None)
    def ability_tracks(self, path):
        """Resolve inherited timelines and each subclass's per-action GUID overrides."""
        cls = next((d for d in self.assets.get(path, ()) if d["Type"] == "LegoAbilityBlueprintGeneratedClass"), {})
        parent = asset(cls.get("SuperStruct") or cls.get("Super"))
        tracks, overrides, grab = {}, {}, path == GRAB_BASE or parent == GRAB_BASE
        if parent and parent in self.assets and parent != path:
            inherited_tracks, inherited_overrides, base_grab = self.ability_tracks(parent)
            tracks.update(inherited_tracks)
            overrides.update(inherited_overrides)
            grab |= base_grab
        for ref in cls.get("Properties", {}).get("AbilityTimelines", ()):
            exports = self.assets.get(asset(ref), ())
            track = lookup(exports, ref)
            if track.get("Type") == "LGATimeline":
                tracks[track["Name"].lower()] = (track, exports)
        for group in cls.get("Properties", {}).get("ActionOverrides", ()):
            for row in group.get("Overrides", ()):
                ref = row.get("Value")
                overrides[group["TimelineName"].lower(), row["Key"]] = lookup(self.assets.get(asset(ref), ()), ref)
        return tracks, overrides, grab

    @lru_cache(maxsize=None)
    def light_data(self, package):
        """An OR of execution paths for each cue. Tokens on one path are ANDed."""
        colors = defaultdict(set)

        def branch_name(path, comment):
            from practice_move_names import label
            cls = path.rsplit("/", 1)[-1] + "_C"
            if path in self.move_names:
                return self.move_names[path]
            if path.endswith("_Short") and path[:-6] in self.move_names:
                return self.move_names[path[:-6]] + "短式"
            names = {
                "GA_EMei_Sword_Top_SkillRound_C": "旋转攻击",
                "GA_EMei_Sword_Top_SkillRound_Close_C": "近身旋转攻击",
                "GA_EMei_Sword_Top_SlipRound_L_C": "左滑步回旋",
                "GA_EMei_Sword_Top_SlipRound_R_C": "右滑步回旋",
                "GA_YuBi_Attack_02_Charge_C": "蓄力第二击",
                "GA_YuBi_Attack_02_Charge_Red_C": "蓄力第二击",
            }
            return names.get(cls) or label(cls, comment)

        def walk_ability(path, optional, parents):
            if path in parents:
                return set()
            exports = self.assets.get(path, ())
            parents = parents | {path}
            timelines, overrides, grab = self.ability_tracks(path)
            cdo = next((d.get("Properties", {}) for d in exports if d["Name"].startswith("Default__")), {})
            always = set()
            if tree := asset(cdo.get("BehaviorAsset")):
                always.update(walk_tree(tree, optional, parents))
            visited = set()

            def walk_timeline(name, gated):
                if (name, gated) in visited or name not in timelines:
                    return
                visited.add((name, gated))
                timeline, source = timelines[name]
                actions = []
                jumps = []
                for row in timeline["Properties"].get("Actions", ()):
                    action = overrides.get((name, row["Guid"]))
                    if action is None:
                        action = lookup(source, row.get("Action"))
                    kind, props = action.get("Type", ""), action.get("Properties", {})
                    gate = action_gate(props, self.activation_tags(path))
                    if gate is None:
                        continue
                    actions.append((row, action, kind, props, gate))
                    if "JumpTimeline" in kind:
                        jumps.append((row, kind, props, gate))
                for row, action, kind, props, gate in actions:
                    # An explicit null/custom effect replaces the archetype too.
                    effect = asset(props.get("NiagaraEffect", self.defaults.get(kind)))
                    color = visual_color(effect)
                    if color and export_key(action) not in self.inactive_cues:
                        precursors = skipped_cue(row, name, jumps)
                        if precursors is not None:
                            route = gated | gate | precursors
                            # Opposite mutable tag tests only cover both outcomes
                            # when they guard the same part of this attack.
                            if any(mode in ("require", "ignore") and t in ATTACK_STATES for mode, t in gate):
                                route |= {("cueStep", path, name, round(30 * row.get("StartTime", 0)))}
                            colors[color].add(route)
                            if gated == optional and not gate and not precursors:
                                always.add(color)
                    if "JumpTimeline" in kind and props.get("Timeline"):
                        target = props["Timeline"].lower()
                        if target != name:
                            via = frozenset({("jump", kind)}) if "By" in kind else frozenset()
                            walk_timeline(target, gated | gate | via)

            for name, (timeline, source) in timelines.items():
                if timeline["Properties"].get("bAutoPlay"):
                    walk_timeline(name, optional)
            # The native grab base calls ExecutionTimeline explicitly on
            # activation. GrabSuccess and other result tracks depend on a hit.
            if grab:
                walk_timeline("executiontimeline", optional)
                for name in timelines:
                    if name.startswith("grabsuccess"):
                        walk_timeline(name, optional | {("when", "投技命中", "the grab connects")})
            return always

        def walk_tree(path, optional, parents):
            if path in parents:
                return set()
            exports = self.assets.get(path, ())
            root = next((d["Properties"].get("RootNode") for d in exports if d["Type"] == "BehaviorTree"), None)
            parents = parents | {path}
            visited = {}

            def walk_node(ref, gated):
                node = lookup(exports, ref)
                if not node:
                    return set()
                key = (node["Name"], gated)
                if key in visited:
                    return visited[key]
                always = set()
                visited[key] = always
                kind, props = node["Type"], node.get("Properties", {})
                if kind == "BTTask_ActivateAbility" and not props.get("AbilityActivationMethod", "").endswith("ByTactic"):
                    child = asset(props.get("AbilityToActivate"))
                    if child:
                        name = branch_name(child, props.get("NodeName", ""))
                        leaf = {("leaf", name)} if OPTIONAL in gated else set()
                        always.update(walk_ability(child, gated | leaf, parents))
                elif kind == "BTTask_RunBehavior":
                    always.update(walk_tree(asset(props.get("BehaviorAsset")), gated, parents))
                children = props.get("Children", ())
                variations = []
                has_fallback = False
                for i, child in enumerate(children):
                    guarded = ("Selector" in kind and len(children) > 1) or (kind == "BTComposite_SimpleParallel" and i > 0)
                    decorators = [lookup(exports, d) for d in child.get("Decorators", ())]
                    if any(d.get("Type") == "BTDecorator_Weight" and d.get("Properties", {}).get("Weight", 1) <= 0 for d in decorators):
                        continue
                    restricted = any(d.get("Type") not in ("BTDecorator_Weight", "BTDecorator_ForceSuccess") for d in decorators)
                    has_fallback |= not restricted
                    guarded |= restricted
                    ops = child.get("DecoratorOps", ())
                    conjunctive = all(op["Operation"].rsplit("::", 1)[-1] in ("And", "Test") for op in ops)
                    tests = decorator_tests(decorators) if conjunctive else frozenset()
                    context = gated
                    # Nested hit-result checks can concern different strikes; only
                    # the nearest check describes the hit preceding this follow-up.
                    if any(t[0] == "test" and t[1].startswith("前一击") for t in tests):
                        context = frozenset(t for t in context if not (t[0] == "test" and t[1].startswith("前一击")))
                    if "WeightedSelector" in kind and len(children) > 1:
                        context |= {("choice",)}
                    branch = walk_node(child.get("ChildTask") or child.get("ChildComposite"),
                                       context | tests | ({OPTIONAL} if guarded else set()))
                    variations.append(branch)
                    if not guarded:
                        always.update(branch)
                if props.get("MainTask"):
                    always.update(walk_node(props["MainTask"], gated))
                if "Selector" in kind and variations and has_fallback:
                    # The winning alternative can vary while its cue stays the
                    # same, as on HookMan's near and far airborne follow-ups.
                    always.update(set.intersection(*variations))
                return always

            always = walk_node(root, optional)
            if OPTIONAL not in optional:
                for color in always:
                    colors[color].add(optional)
            return always

        walk_ability(package, frozenset(), set())
        return self.describe_colors(colors)

    def describe_colors(self, colors):
        fixed, rules, unknown = [], [], set()
        for color, paths in sorted(colors.items()):
            normalized = set()
            for route in simplify(paths):
                if not any(t[0] in ("require", "ignore") and t[1] in ATTACK_STATES for t in route):
                    route = frozenset(t for t in route if t[0] != "cueStep")
                distance = next((t for t in route if t[0] == "distanceSeek"), None)
                if distance:
                    rest, meters = route - {distance}, distance[1]
                    normalized.add(rest | {("when", f"前摇锁定距离始终超过{meters}米",
                                             f"lock-on distance stays above {meters} m during startup")})
                    normalized.add(rest | {("unverified", f"前摇期间进入{meters}米内并跳段",
                                             f"startup skips ahead at {meters} m or closer")})
                else:
                    normalized.add(route)
            paths = simplify(normalized)
            if frozenset() in paths:
                fixed.append(color)
                continue
            groups = defaultdict(list)
            beat_times = defaultdict(set)
            for route in paths:
                step = next((t for t in route if t[0] == "cueStep"), None)
                if step:
                    for token in route:
                        if token[0] in ("require", "ignore") and token[1] in ATTACK_STATES:
                            beat_times[step[1], step[2], token[1], token[0]].add(step[3])
            for path in paths:
                stable, states, tests, leaves = [], [], set(), []
                uncertain = False
                step = next((t for t in path if t[0] == "cueStep"), None)
                for token in sorted(path):
                    kind = token[0]
                    if kind in ("require", "ignore"):
                        tag = token[1]
                        if encounter_tag(tag):
                            stable.append(token)
                        elif tag == "Ability":
                            break
                        else:
                            word = (ATTACK_STATES if kind == "require" else NEGATIVE_STATES).get(tag)
                            if not word: break
                            if step:
                                opposite = "ignore" if kind == "require" else "require"
                                times = beat_times[step[1], step[2], tag, opposite]
                                if times and step[3] < min(times):
                                    word = ("前段" + word[0], "early in the move, " + word[1])
                                elif times and step[3] > max(times):
                                    word = ("后段" + word[0], "late in the move, " + word[1])
                            states.append(word)
                    elif kind == "leaf":
                        leaves.append(token[1])
                    elif kind == "when":
                        states.append(token[1:])
                    elif kind == "test":
                        tests.add(token[1:])
                    elif kind == "choice":
                        tests.add(("随机", "random"))
                    elif kind == "unverified":
                        states.append(token[1:])
                        uncertain = True
                    elif kind in ("jump", "unknownSeek"):
                        break
                else:
                    groups[tuple(stable), tuple(states), tuple(leaves), uncertain].append(tests)
                    continue
                unknown.add(color)
            combined = defaultdict(set)
            for (stable, states, leaves, uncertain), tests in groups.items():
                # A named follow-up can be reached in several ways. Describe only
                # predicates shared by all routes to this attack and this cue.
                shared = set.intersection(*tests)
                combined[stable, states, tuple(sorted(shared)), uncertain].update(leaves)
            for (stable, states, tests, uncertain), leaves in sorted(combined.items()):
                rule = {"color": color}
                if uncertain:
                    rule["unverified"] = True
                for kind, tag in stable:
                    rule.setdefault("requireTags" if kind == "require" else "ignoreTags", []).append(tag)
                random = ("随机", "random") in tests
                texts = [*states, *(s for s in tests if s != ("随机", "random"))]
                if leaves:
                    names = "／".join(sorted(leaves))
                    texts.append((("随机接「" if random else "接「") + names + "」",
                                  ("random follow-up: " if random else "follow-up: ") + " / ".join(sorted(leaves))))
                if texts:
                    rule["when"] = "，".join(zh for zh, en in texts) + "时"
                    rule["en"] = ", ".join(en for zh, en in texts)
                if len(rule) == 1:
                    if any(OPTIONAL in path for path in paths):
                        unknown.add(color)
                    else:
                        fixed.append(color)
                    break
                rules.append(rule)
        if unknown - set(fixed):
            fixed.append("unverifiedLight")
        rules.sort(key=lambda row: (row["color"], row.get("unverified", False), row.get("when", "")))
        return fixed, rules

    def markers(self, package):
        return self.light_data(package)[0]
