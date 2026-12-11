-- Drive the practice menu's actual catalog lookup with two independently
-- tagged bosses. The same data row belongs to both encounters.
local function object(fields)
    function fields:IsValid() return true end
    function fields:HasAnyFlags() return false end
    return fields
end

function FName(value) return value end

local pool = "/Test/Pool.Pool"
local tutorial = "CharacterState.AbilityState.ZuoShang.Tutorial"
local source = {
    id = "counter", name = "摊手", kind = "single", markers = { "unblockable" },
    lightRules = {
        { color = "black", ignoreTags = { tutorial } },
        { color = "blue", requireTags = { tutorial } },
        { color = "red", when = "抓取成功后", en = "After a successful grab" },
        { color = "red", ignoreTags = { tutorial }, when = "抓取成功后", en = "After a successful grab" },
        { color = "black", ignoreTags = { tutorial }, when = "击中后", en = "After a hit" },
    },
}
local followup = {
    id = "followup", name = "追击", kind = "combo", markers = { "ultimate" },
    lightRules = { { color = "black", ignoreTags = { tutorial } } },
}
local poolObject = object({ GetFullName = function() return "Pool " .. pool end })
local ai = object({ GetAbilityPool = function() return poolObject end, GetStrategyConfig = function() end })
package.loaded.CombatSpawn = { ai = function() return ai end }
package.loaded.PracticeMoveData = { pools = { [pool] = { 1, 2 } }, strategies = {}, moves = { source, followup } }

local function boss(initial)
    local actor = object({ state = initial, reads = 0, IsActorBeingDestroyed = function() return false end })
    actor.AbilitySystemComponent = object({ GetGameplayTagCount = function(_, tag)
        assert(tag.TagName == tutorial)
        actor.reads = actor.reads + 1
        if actor.state == "unreadable" then error("unavailable") end
        return actor.state
    end })
    return actor
end

local moves = require("PracticeMove")
local a, b = boss(0), boss(1)
local ordinary, lesson = moves.choices(a), moves.choices(b)
assert(a.reads == 1 and b.reads == 1)
assert(table.concat(ordinary.single[1].markers, ",") == "black,unblockable")
assert(table.concat(lesson.single[1].markers, ",") == "blue,unblockable")
assert(table.concat(ordinary.combo[1].markers, ",") == "black,ultimate")
assert(table.concat(lesson.combo[1].markers, ",") == "ultimate")
for _, result in ipairs({ ordinary, lesson }) do
    local hints = result.single[1].lightHints
    assert(#hints == 1 and hints[1].color == "red" and hints[1].text == "抓取成功后")
    assert(hints[1].en == "After a successful grab")
end
assert(source.lightHints == nil and #source.markers == 1)

a.state = "unreadable"
local unknown = moves.choices(a)
assert(a.reads == 2 and table.concat(unknown.single[1].markers, ",") == "unblockable,unverifiedLight")
assert(#unknown.single[1].lightHints == 1)
a.state = 1
assert(table.concat(moves.choices(a).single[1].markers, ",") == "blue,unblockable" and a.reads == 3)
assert(table.concat(ordinary.single[1].markers, ",") == "black,unblockable")

local missing = "CharacterState.Test.Unavailable"
function a.AbilitySystemComponent:GetGameplayTagCount(gameplayTag)
    if gameplayTag.TagName == missing then error("unavailable") end
    return 0
end
followup.markers = { "black" }
followup.lightRules = {
    { color = "black", ignoreTags = { missing } },
    { color = "red", requireTags = { missing, tutorial } },
    { color = "blue", requireTags = { tutorial }, ignoreTags = { missing } },
}
local certain = moves.choices(a).combo[1]
assert(table.concat(certain.markers, ",") == "black" and #certain.lightHints == 0)

local near = { color = "red", when = "近距离", en = "At close range", unverified = true, ignoreTags = { tutorial } }
local far = { color = "red", when = "远距离", en = "At long range", ignoreTags = { tutorial } }
followup.markers = {}
followup.lightRules = { near, near, far, far }
local distances = moves.choices(a).combo[1]
assert(#distances.markers == 0 and #distances.lightHints == 2)
assert(distances.lightHints[1].unverified and distances.lightHints[1].text == "近距离")
assert(not distances.lightHints[2].unverified and distances.lightHints[2].text == "远距离")
followup.lightRules[5] = { color = "red", when = near.when, en = near.en, ignoreTags = { tutorial } }
assert(#moves.choices(a).combo[1].lightHints == 3)
assert(#moves.choices(b).combo[1].lightHints == 0)
followup.lightRules[6] = { color = "red", ignoreTags = { tutorial } }
distances = moves.choices(a).combo[1]
assert(table.concat(distances.markers) == "red" and #distances.lightHints == 0)
b.state = "unreadable"
distances = moves.choices(b).combo[1]
assert(table.concat(distances.markers) == "unverifiedLight" and #distances.lightHints == 0)

-- The dragon form borrows the counter from the first form's ability package.
-- Resolve the shipped menu row through the dragon's real pool, as F2 does.
pool = "/PBZCombatAsset/ActorData/Mobs/076_ZuoShang_P2/AIConfig/AbilityPool_ZuoShang_P2.AbilityPool_ZuoShang_P2"
package.loaded.PracticeMoveData = nil
function a.AbilitySystemComponent:GetGameplayTagCount(gameplayTag)
    return gameplayTag.TagName == tutorial and a.state or 0
end
for _, state in ipairs({ 0, 1 }) do
    a.state = state
    local counter, slash
    for _, row in ipairs(moves.choices(a).single) do
        if row.id:match("%.GA_ZuoShang_SpecialAttack_11_C$") then counter = row end
        if row.id:match("%.GA_ZuoShang_P2_Skill_01_C$") then slash = row end
    end
    assert(counter and counter.name == "摊手" and #(counter.lightHints or {}) == 0)
    assert(table.concat(counter.markers, ",") == (state == 0 and "black" or ""))
    assert(slash and slash.name == "右拔刀斩" and #slash.markers == 0)
end
pool = "/PBZCombatAsset/ActorData/Mobs/003_MaleThug/AIConfig/AbilityPool_MaleThug_Spear_Normal.AbilityPool_MaleThug_Spear_Normal"
local spear
for _, row in ipairs(moves.choices(a).single) do
    if row.id:match("%.GA_MaleThug_Spear_SpecialAttack_02_C$") then spear = row end
end
assert(spear and #spear.lightHints == 2)
local nearRange, longRange
for _, hint in ipairs(spear.lightHints) do
    assert(hint.color == "red" and hint.text:find("3米", 1, true))
    if hint.unverified then nearRange = hint else longRange = hint end
end
assert(nearRange and nearRange.text:find("跳段", 1, true) and longRange and longRange.text:find("超过", 1, true))
print("Practice light conditions: dragon counter, normal slash, per-boss state, refresh and branches passed.")
