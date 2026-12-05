local Locale = require("ArenaLocale")
local tag, calls, unavailable = "zh-Hans", 0, false
local library = {
    IsValid = function() return true end,
    GetCurrentLanguage = function()
        calls = calls + 1
        if unavailable then error("engine language temporarily unavailable") end
        return tag
    end,
}
function StaticFindObject(path)
    assert(path == "/Script/Engine.Default__KismetInternationalizationLibrary")
    return library
end
function FText(value) return value end
local now = 100
os.time = function() return now end

assert(Locale.refresh() == "zh")
assert(Locale.ftext("测试场") == "测试场")
assert(not package.loaded.ArenaLocaleEnglish)

tag = { ToString = function() return "en-US" end }
assert(Locale.refresh() == "zh" and calls == 1)
now = now + 1
assert(Locale.refresh() == "en" and calls == 2)
assert(Locale.ftext("测试场") == "Training Ground")
assert(Locale.ftext("影境演武") == "Yingjing Yanwu")
assert(Locale.text("浊梦") == "Dream Palace")
assert(Locale.text("造梦") == "Dream Workshop")
assert(Locale.text("浊梦蓝图") == "Dream Blueprint")
assert(Locale.text("浊梦之间") == "Dream Chamber")
assert(Locale.text("入阵者") == "Wayfarer" and Locale.text("破局者") == "Pathbreaker"
    and Locale.text("逆天者") == "Hellwalker")
assert(Locale.text("七星剑阵：大师兄") == "Chief Disciple of the Seven-Stars Formation")
assert(Locale.text("暗魔天堡之主：魔渊") == "Mó Yuan, Leader of the Bastion of Mó")
assert(Locale.text("影之武装") == "Phantom Edges")
local Catalog = require("ArenaMenuCatalog")
local Scenes = require("ArenaScenes")
local checkedScenes = 0
for _, scene in ipairs(Scenes.list(true)) do
    assert(Locale.text(scene.name) ~= scene.name, scene.id .. " has an untranslated scene name")
    if scene.bellName then
        assert(Locale.text(scene.bellName) ~= scene.bellName, scene.id .. " has an untranslated bell name")
    end
    checkedScenes = checkedScenes + 1
end
assert(checkedScenes >= 52)
assert(Locale.text(Scenes.get("night").name) == "Phantom of The Old House")
assert(Locale.text(Scenes.get("meiguhu").name) == "Meigu Songhouse Dock")
assert(Locale.text(Scenes.get("duanhun_menghua").name) == "Soulrend Cliff")
assert(Locale.text(Scenes.get("forest_silk_tree_yucong").name) == "Threadbound Great Tree (Snow)")
assert(Locale.text(Scenes.get("zhengdaodaying_wanjun").bellName) == "Beneath the Watchtower")
assert(Catalog.sceneLabel({ mode = "practice", sceneChoice = "default", sceneId = "meiguhu_huodao" })
    == "Default (Pangzhen Sha-Chi Tower Furnace)")
assert(Locale.format("F9  无限暗源　%s", Locale.text("开启")) == "F9  Unlimited Remnant Spark  ·  On")
assert(Locale.format("脱压回气率　%s%% / 秒",39) == "Sha-Chi Recovery Rate  ·  39% / sec")
assert(Locale.format("通关%s", Locale.format("第 %d 层", 30)) == "Floor 30 Cleared")
assert(Locale.format("目标（%d）", 11) == "Targets (11)")
assert(Locale.text("玩家自定名称") == "玩家自定名称")

unavailable = true
assert(Locale.refresh(true) == "en")
unavailable, tag = false, ""
assert(Locale.refresh(true) == "en")
tag = "en-GB"
assert(Locale.refresh(true) == "en")
tag = "zh-Hant-TW"
assert(Locale.refresh(true) == "zh" and Locale.text("造梦") == "造梦")
assert(Locale.text("浊梦之间") == "浊梦之间")
assert(Locale.text(Scenes.get("meiguhu").name) == "梅谷乐坊船坞")
tag = "EN"
assert(Locale.refresh(true) == "en")
tag = "ja-JP"
assert(Locale.refresh(true) == "zh" and Locale.text("造梦") == "造梦")
