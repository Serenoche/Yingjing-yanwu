import gzip
import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from make_move_catalog import build, describe, strategy_actions
from practice_move_markers import EYE_ACTION, POWER_ACTION


BASE = "/Test/ActorData/Mobs/Boss/"
POOL = BASE + "AbilityPool_Boss"
STRATEGY = BASE + "Strategy"
TREE = BASE + "AttackTree"
ATTACK = BASE + "Strike"


def configurations():
    return {"Boss": [
        {"Type": "PDA_PBZAIConfig_C", "Properties": {
            "StrategyConfig": {"ObjectPath": STRATEGY + ".0"}, "AbilityPool": {"ObjectPath": POOL + ".0"}}},
        {"Type": "Strategy", "Package": STRATEGY, "Properties": {
            "BehaviorDefinition": [{"Key": "attack", "Value": {"BehaviorTree": {"ObjectPath": TREE + ".0"}}}],
            "Config": [{"Key": {"TagName": "Test.Attack"}, "Value": {
                "RandomBehaviors": [{"bEnable": True, "Weight": 1, "BehaviorName": "attack"}]}}],
        }},
        {"Type": "SGameAIAbilityPool", "Name": "AbilityPool_Boss", "Package": POOL, "Properties": {
            "TacticActions": [{"Ability": {"AssetPathName": ATTACK + ".Strike_C"}, "Comment": "SP-突刺（无法闪避）",
                               "Weight": 1, "Tags": ["Ability.TacticAction.Category.Attack"]}],
        }},
    ]}


class PracticeCatalogInputsTest(unittest.TestCase):
    def test_missing_tree_file_preserves_previous_catalog(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "ai-configs.json").write_text("{}", encoding="utf-8")
            catalog = root / "PracticeMoveData.lua"
            catalog.write_bytes(b"previous catalog")
            with self.assertRaises(FileNotFoundError) as error:
                build(root, catalog)
            self.assertEqual(Path(error.exception.filename).name, "behavior-trees.json")
            self.assertEqual(catalog.read_bytes(), b"previous catalog")

    def test_missing_enabled_tree_is_reported(self):
        with self.assertRaisesRegex(ValueError, "AttackTree"):
            list(strategy_actions(configurations(), {}))

    def test_missing_enabled_ability_is_reported(self):
        action = {"Ability": {"AssetPathName": "/Test/Strike.Strike_C"}, "Weight": 1,
                  "Tags": ["Ability.TacticAction.Category.Attack"]}
        with self.assertRaisesRegex(ValueError, "Missing ability export"):
            describe(action, {}, None)
        with self.assertRaisesRegex(ValueError, "Missing generated ability class"):
            describe(action, {"/Test/Strike": [{"Name": "Other"}]}, None)

    def test_end_to_end_with_synthetic_exports(self):
        trees = {TREE: [
            {"Type": "BehaviorTree", "Properties": {"RootNode": {"ObjectPath": TREE + ".1"}}},
            {"Type": "BTTask_ActivateAbility", "Properties": {
                "AbilityToActivate": {"ObjectPath": ATTACK + ".0", "ObjectName": "Class'Strike_C'"}}},
        ]}
        abilities = {ATTACK: [
            {"Type": "LegoAbilityBlueprintGeneratedClass", "Name": "Strike_C"},
            {"Type": "LGAAction_PlayMontage", "Name": "Animation", "Properties": {
                "MontageToPlay": {"ObjectPath": "/Test/StrikeAnimation.0"}}},
            {"Type": "GAAction_ActionPhase_C", "Name": "Swing"},
        ], BASE + "Unused": [{"Type": "LegoAbilityBlueprintGeneratedClass", "Name": "Unused_C"}]}
        marker_defaults = {"/PBZCombatAsset/Prototypes/Actions/" + kind.removesuffix("_C"): [
            {"Type": kind, "Name": "Default__" + kind, "Properties": {"NiagaraEffect": {}}}]
            for kind in (EYE_ACTION, POWER_ACTION)}
        with TemporaryDirectory() as directory:
            root = Path(directory)
            for name, data in (("ai-configs", configurations()), ("behavior-trees", trees), ("abilities", abilities)):
                (root / (name + ".json")).write_text(json.dumps(data), encoding="utf-8")
            with gzip.open(root / "practice-marker-sources.json.gz", "wt", encoding="utf-8") as stream:
                json.dump(marker_defaults, stream)
            destination = root / "PracticeMoveData.lua"
            build(root, destination)
            lua = destination.read_text(encoding="utf-8")
        self.assertEqual(lua.count(ATTACK + ".Strike_C"), 1)
        self.assertNotIn("Unused", lua)
        self.assertIn('["name"]="突刺"', lua)
        self.assertIn('["markers"]={"undodgeable"}', lua)
        self.assertIn('["' + POOL + '.AbilityPool_Boss"] = {1}', lua)
        self.assertIn('["' + STRATEGY + '.Strategy"] = {1}', lua)
