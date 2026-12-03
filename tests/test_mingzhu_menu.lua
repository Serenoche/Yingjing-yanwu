-- Exercise the production tier list, warmup route, portraits and per-stage music.
local UI = require("DreamPalaceUI")
local Profile = require("DreamPalaceProfile")
local Progress = require("BloodyPalaceProgress")
local Warmup = require("DreamPalaceWarmup")
local Music = require("BloodyPalaceMusic")
local musicData = require("BattleMusicData")
local View
for i = 1, 20 do
    local name, value = debug.getupvalue(UI.open, i)
    if name == "View" then View = value; break end
end
assert(View)
local function noop() end
function FText(s) return s end
package.loaded.ArtAssets = {texture = noop}
local widget = {SetJustification = noop, SetText = function(self, s) self.value = s end,
    SetAutoWrapText = function(self, wrap) self.wrap = wrap end,
    OverrideTextColor = function(self, color) self.color = color.SpecifiedColor end,
    SetVisibility = function(self, value) self.visibility = value end}
local screen = { panels = {} }
function screen:make() return setmetatable({texts = {}}, {__index = widget}) end
function screen:place(panel) table.insert(self.panels, panel); return panel end
function screen:text(value, x, y, w, h, heading, panel)
    local text = setmetatable({value = value}, {__index = widget})
    if panel then table.insert(panel.texts, text) end
    return text
end
local view = setmetatable({header = noop, warmupPageButton = noop, screen = screen, options = {}}, View)
function view:rail(label, index, run) self.options[index] = {label = label, action = run} end
function view:option(label, x, y, width, height, run) self:rail(label, #self.options + 1, run) end
function view:go(page) self.page = page end
function view:dialog(_, buttons) buttons[1][2]() end
function view.start(settings) view.started = settings end
local unlocked = true
Profile.zhuoshiUnlocked = function() return unlocked end
view.tier = "deep"
view:difficulty()
local rules, custom = table.unpack(screen.panels)
assert(#view.options == 6 and view.options[6].label == "造梦" and view.initialIndex == 4)
local headings = {"层数", "敌人强度", "存档", "回复"}
for i, label in ipairs(headings) do
    local heading = rules.texts[i * 2 - 1]
    assert(heading.value == label and heading.color.R > heading.color.G and heading.color.G > heading.color.B)
    assert(rules.texts[i * 2].wrap)
end
local failure = rules.texts[9]
assert(failure.color.R > 3 * failure.color.G and failure.color.R > 3 * failure.color.B)
for i, id in ipairs({"mingzhu", "nightmare", "sunk", "deep", "entry"}) do
    assert(view.options[i].label == Profile.tier(id).name)
    view.options[i].details()
    assert(rules.visibility == 3 and custom.visibility == 2)
    assert(rules.texts[2].value == (i == 1 and "三十层。" or "一百零一层。"))
    assert(rules.texts[4].value == (i == 1 and "拥有强烈的进攻欲望，脱离压制后会逐渐回复杀气。"
        or "随着挑战进度攻击欲望逐渐变强，脱离压制后会逐渐回复杀气。"))
    local saves = {"每五层可保存进度并更换装备。", "每二十层可保存进度。", "每十层可保存进度。", "每十层可保存进度。", "每层可保存进度。"}
    assert(rules.texts[6].value == saves[i])
    assert(rules.texts[8].value == (i == 2 and "每二十层可回复所有资源。" or "每十层可回复所有资源。"))
    assert(failure.value == (i == 5 and "阵亡可从存档点续打，超时仍可继续挑战。" or "阵亡或超时判负，清空进度，无法续打。"))
    view.options[i].action()
    assert(view.tier == id and view.page == "prep")
end
view.options[6].details()
assert(rules.visibility == 2 and custom.visibility == 3 and custom.texts[1].value:find("挑战种子", 1, true))
view.options[6].action()
assert(view.page == "blueprint")
unlocked, view.options, view.tier, view.initialIndex = false, {}, nil, 1
view:difficulty()
assert(#view.options == 5 and view.options[5].label == "造梦")
assert(view.options[view.initialIndex].label == "冥主")
view.options[1].action()
local read = Profile.read
Profile.read = function() return {bestReached = 101} end
view.options, view.gridPage = {}, 20
view:warmup()
assert(view.gridPage == 3 and #view.options == 10 and view.options[10].label == "第 30 层")
view.options[10].action()
assert(view.started.palaceTier == "mingzhu" and view.started.palacePractice == 30)
local Palace = require("BloodyPalace")
local encounters = require("EncounterCatalog")
for _, target in ipairs({{5, "BP_Monster_YuCong", "混沌魔偶·玉琮（三色）"}, {25, "BP_Monster_MoTian", "超级叶师傅·魔渊"}}) do
    local floor, id, label = table.unpack(target)
    local entry = Progress.floor(floor, "mingzhu")
    assert(entry.name == label and Warmup.members(floor, "mingzhu")[1].name == label)
    local practice = setmetatable({arenaEntered=true, practiceFloor=floor, floor=floor, total=30}, Palace)
    assert(practice:hud({entry=entry, stageIndex=1}, 0).target == "练习 · " .. label)
    assert(encounters.resolve(id).stages[1].members[1].name ~= label)
end
view.tier, view.options, view.gridPage = "nightmare", {}, 20
view:warmup()
assert(view.gridPage == 11 and #view.options == 1 and view.options[1].label == "第 101 层")
Profile.read = read
local account = assert(..., "supply a temporary account directory") .. "/PBZDreamPalace.tsv"
local function result(tier, floor)
    local file = assert(io.open(Profile.checkpoint(account, tier) .. ".results", "wb"))
    assert(file:write(("%d\t1000\twin\tu\n"):format(floor)))
    assert(file:close())
end
result("mingzhu", 30)
local earned = Profile.earned(account)
assert(earned["clear-mingzhu"] and not earned.untouched and not earned["clear-nightmare"] and not earned["clear-deep"])
result("nightmare", 101)
earned = Profile.earned(account)
assert(earned.untouched and earned["clear-nightmare"] and earned["clear-sunk"] and earned["clear-deep"])

local player, bossWaves, randomWaves = {}, 0, 0
local tracks = {}
for _, binding in pairs(musicData.combat) do tracks[binding[1] .. "/" .. binding[2]] = true end
for floor = 1, Profile.floorCount("mingzhu") do
    local entry = Progress.floor(floor, "mingzhu")
    for _, stage in ipairs(entry.stages) do
        local cue = Music.cue(floor, stage, player)
        assert(Music.cue(floor, stage, player) == cue)
        local bossCue
        for _, member in ipairs(stage.members) do
            if not member.regularMob then bossCue = assert(musicData.bosses[member.id]); break end
        end
        if bossCue then
            assert(cue.region == bossCue[1] and cue.state == bossCue[2])
            bossWaves = bossWaves + 1
        else
            assert(tracks[cue.region .. "/" .. cue.state])
            randomWaves = randomWaves + 1
        end
    end
end
assert(bossWaves == 26 and randomWaves == 12)
assert(Music.cue(1, Progress.floor(1, "nightmare").stages[1]).state == "YanQianSui_Engage")
print("Mingzhu menu, warmup roster, 26 boss cues and 12 random combat cues passed")
