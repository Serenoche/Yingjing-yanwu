"""Offline regressions on the actual stock cue, grab and variant assets."""

import gzip
import json
import os
import unittest
from copy import deepcopy
from pathlib import Path

from practice_move_markers import LightCatalog, authored_markers, lookup, skipped_cue


@unittest.skipUnless(os.environ.get("PBZ_PRACTICE_INPUTS"), "Set PBZ_PRACTICE_INPUTS to run with local client exports")
class StockMoveMarkersTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        root = Path(os.environ["PBZ_PRACTICE_INPUTS"])
        with gzip.open(root / "practice-marker-sources.json.gz", "rt", encoding="utf8") as source:
            cls.catalog = LightCatalog(json.loads((root / "abilities.json").read_bytes()), json.load(source))

    def test_standard_and_hard_draw_slashes(self):
        normal = "/PBZCombatAsset/ActorData/Mobs/076_ZuoShang_P2/Ability/GA_ZuoShang_P2_Skill_01"
        self.assertEqual(self.catalog.markers(normal), [])
        self.assertEqual(self.catalog.markers(normal + "_Hard"), ["black"])

    def test_variant_swap_on_other_bosses(self):
        for stem in ("GA_HookMan_SpecialAttack_06_hard", "GA_YuCong_Wuli_Skill_04_Hard"):
            hard = next(path for path in self.catalog.assets if path.endswith("/" + stem))
            ordinary = self.catalog.markers(hard.rsplit("_", 1)[0])
            self.assertNotIn("black", ordinary)
            self.assertNotIn("conditionalBlack", ordinary)
            self.assertIn("black", self.catalog.markers(hard))

    def test_stock_warnings(self):
        base = "/PBZCombatAsset/ActorData/Mobs/FengXueDaoKe/Ability/Abilities/"
        self.assertEqual(self.catalog.markers(base + "GA_FengXueDaoKe_Skill_01"), ["blue"])
        self.assertEqual(self.catalog.markers(base + "GA_FengXueDaoKe_SpecialAttack_01"), ["black"])
        self.assertEqual(self.catalog.markers(base + "Grab/GA_FengXueDaoKe_GEx_01"), ["red"])

    def test_conditional_and_sequential_cues(self):
        base = "/PBZCombatAsset/ActorData/Mobs/"
        self.assertEqual(self.catalog.light_data(base + "054_ZuoShang/Ability/Abilities/GA_ZuoShang_SpecialAttack_11"),
                         ([], [{"color": "black", "ignoreTags": ["CharacterState.AbilityState.ZuoShang.Tutorial"]}]))
        path = next(path for path in self.catalog.assets if path.endswith("/GA_MBoss_Variants_SpecialAttack_C2"))
        self.assertEqual(self.catalog.markers(path), ["black", "blue"])

    def by_name(self, name):
        return next(p for p in self.catalog.assets if p.endswith("/" + name))

    def test_current_class_and_practice_states(self):
        for stem in ("GA_MuXiaoKui_SpecialAttack_01", "GA_GreatBladeMan_Skill_02"):
            path = self.by_name(stem)
            self.assertIn("Ability.Action", self.catalog.activation_tags(path))
            self.assertEqual(self.catalog.light_data(path), ([], []))
        charge, routes = self.catalog.light_data(self.by_name("GA_GreatBladeMan_Skill_02_Charge"))
        self.assertEqual(charge, [])
        self.assertEqual([r["color"] for r in routes], ["black", "black"])
        self.assertIn("超过4米", routes[0]["when"])
        self.assertTrue(routes[1]["unverified"])
        self.assertEqual(self.catalog.light_data(self.by_name("GA_GuWanYue_GEx_04")), (["red"], []))
        modes = self.catalog.light_data(self.by_name("GA_LionDancer_Skill_01"))[1]
        self.assertEqual({r["color"]: r["when"] for r in modes}, {"blue": "首领未过热时", "red": "首领过热时"})

    def test_tree_coverage(self):
        wrapper = self.by_name("GA_HookMan_P2_Skill_07_Combined")
        self.assertEqual(self.catalog.light_data(wrapper), (["blue"], []))
        self.assertEqual(self.catalog.light_data(self.by_name("GA_MuXiaoKui_Combo_02")), (["blue"], []))
        tree = self.by_name("BT_HookMan_P2_Skill_07")
        # Delete the native unconditional fallback in a private fixture. With the
        # sole remaining child gated, its blue cue cannot be promoted to fixed.
        catalog = LightCatalog.__new__(LightCatalog)
        catalog.__dict__.update(self.catalog.__dict__)
        catalog.assets = dict(catalog.assets)
        catalog.assets[tree] = exports = deepcopy(catalog.assets[tree])
        root = next(o["Properties"]["RootNode"] for o in exports if o["Type"] == "BehaviorTree")
        node = lookup(exports, root)
        del node["Properties"]["Children"][1:]
        fixed, rules = catalog.light_data(wrapper)
        self.assertNotIn("blue", fixed)
        self.assertTrue(any(row["color"] == "blue" and row.get("when") for row in rules))

    def test_combo_hit_context(self):
        rules = self.catalog.light_data(self.by_name("GA_LeiDang_P2_BackRecovery"))[1]
        self.assertTrue(any("前一击" in row["when"] for row in rules))
        self.assertTrue(all(row["when"].count("前一击") <= 1 for row in rules))

    def test_seek_past_or_into_visual_effect(self):
        for stem, color, distance in (("GA_MaleThug_Spear_SpecialAttack_02", "red", 3),
                                      ("GA_EMei_Sword_Special_03_R", "black", 6)):
            fixed, rules = self.catalog.light_data(self.by_name(stem))
            self.assertNotIn(color, fixed)
            self.assertEqual([r["color"] for r in rules], [color, color])
            self.assertNotIn("unverified", rules[0])
            self.assertTrue(rules[1]["unverified"])
            self.assertIn(f"超过{distance}米", rules[0]["when"])
            self.assertIn(f"进入{distance}米内", rules[1]["when"])
        self.assertEqual(self.catalog.light_data(self.by_name("GA_FemaleDoll_Sword_Skill_4HitShield")),
                         ([], [{"color": "blue", "ignoreTags": ["CharacterType.Stand"]}]))


class MoveMarkersTest(unittest.TestCase):
    def test_jump_past_or_into_a_cue(self):
        cue = {"StartTime": 1, "duration": 1}
        def direct_jump(to):
            return [({"StartTime": .5}, "GAAction_JumpTimeline_C",
                     {"Timeline": "main", "Start Time Seconds": to}, frozenset())]
        self.assertIsNone(skipped_cue(cue, "main", direct_jump(2.1)))
        self.assertEqual(skipped_cue(cue, "main", direct_jump(1.5)), {("unknownSeek",)})

    def test_defense_descriptions(self):
        self.assertEqual(authored_markers("SP-虚晃敲（不能防）", []), ["unblockable"])
        self.assertEqual(authored_markers("突刺（无法防御、无法闪避）", []), ["unblockable", "undodgeable"])
        self.assertEqual(authored_markers("突刺（不可招架）", []), ["unparryable"])
        self.assertEqual(authored_markers("长尖叫-不可阻挡", []), ["unstoppable"])
        self.assertEqual(authored_markers("左闪避攻击", []), [])
        self.assertEqual(authored_markers("红眼", ["Function.RedEye"]), [])


if __name__ == "__main__":
    unittest.main()
