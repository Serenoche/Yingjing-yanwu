import unittest

from practice_move_names import class_label, label


class PracticeMoveNames(unittest.TestCase):
    def test_authored_comments_from_different_bosses(self):
        cases = {
            "SP/SKILL-突刺跳斩（加帧蓝眼)": "突刺跳斩",
            "SKILL-蓄力斩击波（P2（hard）": "蓄力斩击波",
            "SP-奇袭戳眼（不能防）(hard)": "奇袭戳眼",
            "(阶段2)powerattack中距离时停劈": "中距离时停劈",
            "PERFORM-衔接技能(阶段2)时停投技终结（Hard）": "衔接技能时停投技终结",
            "【地面only】起功SP长右绕攻击powerattack": "起功长右绕攻击",
            "==上柱==ATK/SP-右跳下砸（蓝眼": "上柱 · 右跳下砸",
            "Sp_蓄力攻击3": "蓄力攻击3",
            "原地装填_Skill": "原地装填",
            "SKILL-p1s06 四连蓝眼": "四连",
            "SKILL-近身激光（P2）": "近身激光",
            "转刀X斩-黑光": "转刀交叉斩",
            "Skill-GP fast (hard)": "快速当身",
            "Skill甩剑突刺-极难ComboEnd": "甩剑突刺",
            "往前丢2个雷B（hard）": "往前丢2个雷 · 乙",
            "S20 QTE投": "按键互动投技",
            "GP-摊手": "摊手",
            "SP-Power跳劈": "跳劈",
            "SKILL-p1投": "投技",
            "SP-s10加农炮": "加农炮",
            "CA-S23 龙柱": "龙柱",
            "换轴L": "左换轴",
            "挡刀跳斩-无法防御": "挡刀跳斩",
            "冲刺跳斩-无法闪避": "冲刺跳斩",
            "Skill左闪避攻击": "左闪避攻击",
        }
        for raw, expected in cases.items():
            with self.subTest(raw=raw):
                self.assertEqual(label("GA_Boss_Skill_02_C", raw), expected)

    def test_no_authored_name(self):
        self.assertEqual(label("GA_LeiDang_Skill_04_C", "GA_LeiDang_Skill_02"), "招式 04")
        self.assertEqual(class_label("GA_GreatBladeMan_Skill01_C"), "招式 01")
        self.assertEqual(class_label("GA_Scavenger_P2_SpecialAttack_07_Mad_C"), "特殊攻击 07 · 狂化")
        self.assertEqual(class_label("GA_AquaKiller_DogeAttack_L_C"), "左闪避攻击")
        self.assertEqual(label("GA_LeiDang_Skill_06_C", "DodgeAttack_B"), "后闪避攻击")
        self.assertEqual(label("GA_Hun_Double_AAAA_C", "AAAA"), "甲式第4段")


if __name__ == "__main__":
    unittest.main()
