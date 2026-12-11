"""Generate practice choices from this client's authored AI pools and ability assets."""

import argparse
import gzip
import json
import re
from pathlib import Path

from practice_move_markers import LightCatalog, authored_markers
from practice_move_names import class_label, label

TACTIC = "Ability.TacticAction."
DRAFT = re.compile(r"^\s*//|废案|废弃|弃用|未使用|已删除|测试|placeholder|unused|deprecated|debug", re.I)
NON_COMBAT = re.compile(r"(?:转阶段|切阶段|进阶段|退场|开场|召唤|自爆|处决剧情|上桩|上马|骑乘|换形态|观战|死亡|复活|回血)")
COMBO = re.compile(r"(?:[二两三四五六七八九十\d]+连|连招|连段|乱舞|COMBO)", re.I)


def package_ref(value):
    if isinstance(value, dict):
        return value.get("ObjectPath", "").rsplit(".", 1)[0]
    return ""


def paths(configurations):
    pools, active = {}, set()
    for exports in configurations.values():
        for export in exports:
            props = export.get("Properties", {})
            if export["Type"] == "SGameAIAbilityPool" and export["Name"].startswith("AbilityPool_") and export.get("Package"):
                pools[export["Package"]] = props
            configured = package_ref(props.get("AbilityPool"))
            if configured:
                active.add(configured)
    return pools, active


def candidate(action):
    tags = [tag[len(TACTIC):] for tag in action.get("Tags", []) if tag.startswith(TACTIC)]
    name = action.get("Comment", "").strip()
    ability = action.get("Ability", {}).get("AssetPathName", "")
    if (not ability.endswith("_C") or action.get("Weight", 0) <= 0 or DRAFT.search(name)
        or DRAFT.search(ability.rsplit("/", 1)[-1]) or NON_COMBAT.search(name) or name.endswith("嘲讽")):
        return None
    if "Function.Taunt" in tags or "Category.Movement" in tags:
        return None
    attack = any(
        tag.startswith(("Attack.", "SP.Attack", "SP.DodgeAttack", "Skill.", "Grab."))
        or tag in {"Category.Attack", "Category.AutoCombo", "CA"}
        for tag in tags
    )
    explicit_ultimate = "Feature.Perform" in tags and re.search(r"^CA[-—:：]|大招", name, re.I)
    if not attack and not explicit_ultimate:
        return None
    return ability, name, tags


def reachable(pools, roots):
    pending = list(roots)
    seen = set()
    while pending:
        key = pending.pop()
        if key in seen or key not in pools:
            continue
        seen.add(key)
        pending.extend(package_ref(ref) for ref in pools[key].get("SubAbilityPools", ()))
    return sorted(seen)


def attack_strategies(configurations):
    """Read enabled attack branches and resolve their authored tree references."""
    strategies = {}
    active = set()
    for exports in configurations.values():
        for export in exports:
            props = export.get("Properties", {})
            if export["Type"] == "PDA_PBZAIConfig_C":
                active.add(package_ref(props.get("StrategyConfig")))
            package = export.get("Package")
            if package and "/ActorData/Mobs/" in package and "BehaviorDefinition" in props and "Config" in props:
                strategies[package] = props
    for key, props in strategies.items():
        if key not in active:
            continue
        chosen = set()
        definitions = {row["Key"]: row["Value"] for row in props["BehaviorDefinition"]}
        for group in props["Config"]:
            tag_name = group["Key"].get("TagName", "")
            if not re.search(r"\.(?:Attack|Counter|Punish|Preempt|Pressure|Pursuit)", tag_name, re.I):
                continue
            for row in group["Value"].get("RandomBehaviors", ()):
                if row.get("bEnable") is not True or row.get("Weight", 0) <= 0 or row.get("Probability", 100) <= 0:
                    continue
                name = row.get("BehaviorName", "")
                if DRAFT.search(name) or NON_COMBAT.search(name):
                    continue
                entry = row.get("SpecificBehaviorTree", {}) if row.get("bUseSpecificBehaviorTree") else definitions.get(name, {})
                tree = package_ref(entry.get("BehaviorTree"))
                if tree and not DRAFT.search(tree.rsplit("/", 1)[-1]):
                    chosen.add(tree)
        if chosen:
            yield key, chosen


def strategy_actions(configurations, assets):
    def children_of(tree, reference, visited):
        path = reference.get("ObjectPath", "") if reference else ""
        index = path.rsplit(".", 1)[-1]
        if not index.isdigit() or int(index) >= len(tree) or index in visited:
            return
        visited.add(index)
        export = tree[int(index)]
        yield export
        props = export.get("Properties", {})
        for child in props.get("Children", ()):
            yield from children_of(tree, child.get("ChildTask") or child.get("ChildComposite"), visited)
        yield from children_of(tree, props.get("MainTask"), visited)

    for config, trees in attack_strategies(configurations):
        mob = config.split("/ActorData/Mobs/", 1)[1].split("/", 1)[0]
        for path in sorted(trees):
            exports = assets.get(path, [])
            root = next((e.get("Properties", {}).get("RootNode") for e in exports if e["Type"] == "BehaviorTree"), None)
            if not root:
                raise ValueError(f"Missing behavior tree export or root node: {path}")
            for node in children_of(exports, root, set()):
                if node["Type"] != "BTTask_ActivateAbility":
                    continue
                props = node["Properties"]
                if props.get("AbilityActivationMethod", "").endswith("ByTactic"):
                    continue
                ref = props.get("AbilityToActivate")
                package = package_ref(ref)
                if f"/ActorData/Mobs/{mob}/" not in package or not ref.get("ObjectName", "").endswith("_C'"):
                    continue
                obj = ref["ObjectName"].split("'")[1]
                if re.search(r"Dodge|Walk|Sprint|Idle|Taunt|Move_?[FBLR]_|SwitchPhase|PhaseChange|Summon|Mount|Heal|Teleport_Only", obj, re.I):
                    continue
                yield config, {
                    "Ability": {"AssetPathName": package + "." + obj}, "Weight": 100,
                    "Tags": [TACTIC + "Category.Attack"], "Comment": props.get("NodeName", ""),
                }


def describe(action, exports, lights):
    move = candidate(action)
    if move is None:
        return None
    ability, comment, tags = move
    data = exports.get(ability.rsplit(".", 1)[0])
    if not data:
        raise ValueError(f"Missing ability export: {ability}")
    class_name = ability.rsplit(".", 1)[-1]
    cls = next((e for e in data if e["Name"] == class_name), None)
    cdo = next((e.get("Properties", {}) for e in data if e["Name"] == "Default__" + class_name), {})
    if cls is None:
        raise ValueError(f"Missing generated ability class: {ability}")

    parent = (cls.get("SuperStruct") or cls.get("Super") or {}).get("ObjectName", "")
    tree = package_ref(cdo.get("BehaviorAsset"))
    # Actual logical moves with their own hit/action timeline can be selected on
    # their own. A subtree wrapper must name one tree, so a random group of
    # trees never passes for one repeatable combo.
    montage = []
    phases = 0
    for e in data:
        kind, props = e["Type"], e.get("Properties", {})
        if kind == "LGAAction_PlayMontage":
            ref = package_ref(props.get("MontageToPlay"))
            if ref:
                montage.append(ref.rsplit("/", 1)[-1])
        if kind == "GAAction_ActionPhase_C":
            phases += 1
    has_attack = any(
        not e["Name"].startswith("Default__") and re.search("Bullet|AttackModule|ActionPhase", e["Type"], re.I)
        for e in data
    )
    if tree and "RunSubtreeAbility" in parent:
        kind = "combo"
        cooldown = max(0, cdo.get("Cooldown", 0))
    elif montage and has_attack:
        combo = COMBO.search(comment) or "Skill.Combo" in tags or ("Function.Combo" in tags and phases > 1)
        kind = "combo" if combo else "single"
        times = cdo.get("Cooldown Data", {})
        cooldown = max(0, next((v for k, v in times.items() if k.startswith("Cooldown_")), 0))
        tree = ""
    else:
        return None
    fixed, rules = lights.light_data(ability.rsplit(".", 1)[0])
    markers = fixed + authored_markers(comment, tags)
    range_cm = cdo.get("Focus Radius", 1200)
    if not isinstance(range_cm, (int, float)) or range_cm <= 0:
        range_cm = 1200
    return {
        "id": ability, "name": label(ability, comment), "kind": kind,
        "markers": markers, "montages": sorted(set(montage)), "range": range_cm,
        "lightRules": rules or None,
        "cooldown": cooldown, "cooldownOnEnd": cdo.get("CooldownMethod") == "ECooldownMethod::OnFinish",
        "tree": tree or None,
    }


def ability_paths(configurations, trees):
    pools, active = paths(configurations)
    used = reachable(pools, active)
    refs = {
        record[0].rsplit(".", 1)[0]
        for key in used for action in pools[key].get("TacticActions", ())
        if (record := candidate(action))
    }
    refs.update(row["Ability"]["AssetPathName"].rsplit(".", 1)[0] for _, row in strategy_actions(configurations, trees))
    return sorted(refs)


def lua(value):
    if value is None:
        return "nil"
    if value is True or value is False:
        return str(value).lower()
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, list):
        return "{" + ", ".join(map(lua, value)) + "}"
    return "{" + ", ".join(f"[{lua(k)}]={lua(v)}" for k, v in value.items() if v is not None) + "}"


def build(input_dir, destination):
    configurations = json.loads((input_dir / "ai-configs.json").read_bytes())
    trees = json.loads((input_dir / "behavior-trees.json").read_bytes())
    abilities = json.loads((input_dir / "abilities.json").read_bytes())
    pools, active = paths(configurations)
    move_names = {}
    for key in reachable(pools, active):
        for action in pools[key].get("TacticActions", ()):
            if row := candidate(action):
                cls, comment, _ = row
                path = cls.rsplit(".", 1)[0]
                if comment and (path not in move_names or move_names[path] == class_label(cls)):
                    move_names[path] = label(cls, comment)
    with gzip.open(input_dir / "practice-marker-sources.json.gz", "rt", encoding="utf8") as source:
        lights = LightCatalog(abilities, json.load(source), move_names)
    moves_by_id, lists, branches = {}, {}, {}

    def add(action, output, pool):
        row = describe(action, abilities, lights)
        if row is not None:
            existing = moves_by_id.setdefault(row["id"], row)
            if existing["name"] == class_label(row["id"]):
                existing["name"] = row["name"]
            existing["markers"] = sorted(set(existing["markers"] + row["markers"]))
            if row["kind"] == "combo":
                existing["kind"] = "combo"
            output.setdefault(pool + "." + pool.rsplit("/", 1)[-1], set()).add(row["id"])

    for root in reachable(pools, active):
        for pool in reachable(pools, (root,)):
            for action in pools[pool].get("TacticActions", ()):
                add(action, lists, root)
    for strategy, action in strategy_actions(configurations, trees):
        add(action, branches, strategy)
    if not lists or not branches:
        raise ValueError("The inputs must provide moves from both configured AI pools and enabled attack strategies")
    for mapping in (lists, branches):
        for key, listed in mapping.items():
            mapping[key] = sorted(listed, key=lambda move: (moves_by_id[move]["name"], move))

    output = ["-- Generated from the original client's configured tactical actions.", "local moves = {"]
    index = {}
    for number, (key, row) in enumerate(sorted(moves_by_id.items()), 1):
        index[key] = number
        output.append("    " + lua(row) + ",")
    output.append("}")
    output.append("return { moves = moves,")
    for name, group in (("pools", lists), ("strategies", branches)):
        output.append(name + " = {")
        for key, values in sorted(group.items()):
            output.append("    [" + lua(key) + "] = " + lua([index[value] for value in values]) + ",")
        output.append("},")
    output.append("}\n")
    destination.write_text("\n".join(output), encoding="utf-8", newline="\n")
    print(f"{len(moves_by_id)} original moves from {len(lists)} configured pools and {len(branches)} enabled strategies")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input-dir", type=Path, required=True, help="Directory containing the local client exports")
    parser.add_argument("--output", type=Path, required=True, help="Destination for the selected output")
    parser.add_argument("--format", choices=("catalog", "behavior-paths", "ability-paths"), default="catalog")
    args = parser.parse_args()
    try:
        if args.format == "catalog":
            build(args.input_dir, args.output)
        else:
            configs = json.loads((args.input_dir / "ai-configs.json").read_bytes())
            if args.format == "behavior-paths":
                refs = sorted({tree for _, trees in attack_strategies(configs) for tree in trees})
            else:
                trees = json.loads((args.input_dir / "behavior-trees.json").read_bytes())
                refs = ability_paths(configs, trees)
            args.output.write_text(json.dumps(refs), encoding="utf-8")
            print(f"{len(refs)} references written to {args.output}")
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
