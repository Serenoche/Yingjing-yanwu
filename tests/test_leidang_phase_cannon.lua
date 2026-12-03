-- Run with the staged checkpoint runtime on package.path.
local p1, p2 = "BP_Monster_LeiDang", "BP_Monster_LeiDang_P2"
local root = "/PBZCombatAsset/ActorData/Mobs/047_LeiDang/"
local strategy = root .. "AIConfig/AIStrategyConfig_LeiDang.AIStrategyConfig_LeiDang"
local ability = root .. "Ability/Abilities/GA_LeiDang_CA.GA_LeiDang_CA_C"
local settled = ability .. ":Added_CC586AF9455AC2B7E2364DB3FB9328BF"
local ended = ability .. ":K2_OnEndAbility"
local condition = "/SGameAI/Core/AICondition/Condition_Attribute.Condition_Attribute_C:EvaluateCondition"
local function noop() end
local function param(value) return { get = function() return value end } end
local function object(fields)
    fields = fields or {}
    function fields:IsValid() return not self.destroyed end
    function fields:GetAddress() return self end
    return fields
end

local world = object()
local pawn = object({ GetWorld = function() return world end })
local function boss()
    return object({ GetWorld = pawn.GetWorld, K2_DestroyActor = function(self) self.destroyed = true end,
        AbilitySystemComponent = object({ GetGameplayTagCount = function() return 1 end }) })
end
local function gate(asset, index)
    local outer = object({ GetFullName = function() return "BP_PBZAIStrategyConfig_C " .. asset end })
    return object({ GetOuter = function() return outer end, GetFName = function()
        return { ToString = function() return "Condition_Attribute_C_" .. index end }
    end })
end
local lowHealth = gate(strategy, 14)

-- Multiple observers can listen to one native function. Floor 80 already
-- observes the cannon settlement to carry player HP into phase two.
local hooks, registrations, failAt = {}, 0, nil
function RegisterHook(path, callback)
    registrations = registrations + 1
    if registrations == failAt then error("simulated registration failure") end
    hooks[path] = hooks[path] or {}
    hooks[path][registrations] = callback
    return registrations, -registrations
end
function UnregisterHook(path, pre, post)
    assert(post == -pre and hooks[path] and hooks[path][pre])
    hooks[path][pre] = nil
    if not next(hooks[path]) then hooks[path] = nil end
end
local function fire(path, ...)
    local result
    for _, callback in pairs(assert(hooks[path], path)) do
        local value = callback(...)
        if value ~= nil then result = value end
    end
    return result
end
local function choose(actor, node)
    return fire(condition, param(node or lowHealth), param(object({ K2_GetPawn = function() return actor end })))
end
local function notify(actor, path)
    return fire(path or settled, param(object({ GetAvatarActorFromActorInfo = function() return actor end })))
end

StaticFindObject = function() return object() end
IsInGameThread = function() return true end
FName = function(name) return name end
FindAllOf = function() return {} end
package.loaded.SpawnClass = { resolve = StaticFindObject }
package.loaded.CombatSpawn = { clearStoryFlow = noop, enableBossDialogue = noop }
package.loaded.PracticeBossInfo = { close = noop }
package.loaded.RetryPreload = { close = noop }
package.loaded.HuaShanSquad = { select = noop, portable = noop }
package.loaded.TieYuCombo = { open = noop }
package.loaded.LionArena = { required = noop }
package.loaded.ArenaBossMechanics = { new = noop, closeFor = noop }
package.loaded.DreamPalaceFormation = { prepare = noop }
package.loaded.XiguArena = { mechanicGround = function() return 0 end }
package.loaded.SceneArena = { runtimeWorld = pawn.GetWorld,
    actorIsInWorld = function(actor, level) return actor:GetWorld() == level end }
package.loaded.DreamPalacePressure = {
    available = function() return true end,
    new = function(_, targets, floor) return { floor = floor, targets = targets, close = noop } end,
}

local Challenge = require("Challenge")
local level80 = require("BloodyPalaceProgress").floor(80)
assert(level80.stages[1].members[1].id == p1 and level80.stages[2].members[1].id == p2)
assert(level80.pressureFloor == 80)
local gameplay = { now = 7, GetTimeSeconds = function(self) return self.now end }
local function challenge(entry, palace)
    return setmetatable({ entry = entry, palace = palace, stageIndex = 1, bosses = {},
        scene = { bossRecovery = true, portalPoint = { X = 0, Y = 0 } } }, Challenge)
end

-- Replace only actor construction inside spawnStage. The real Challenge and
-- BloodyPalaceMechanics still register, dispatch, and retire stage observers.
local function spawn(member, _, _, _, _, _, _, _, _, _, mechanics)
    local actor = boss()
    if mechanics then mechanics:bind(actor, member.id, {}) end
    return actor, 1
end
for index = 1, math.huge do
    local name = assert(debug.getupvalue(Challenge.spawnStage, index), "missing native spawn helper")
    if name == "spawnBoss" then debug.setupvalue(Challenge.spawnStage, index, spawn); break end
end

local ordinary = challenge({ id = "group", stages = { { members = { { id = p2 }, { id = p1 }, { id = p1 } } } } })
assert(ordinary:spawnStage(gameplay, {}, pawn))
local unrelated, first, second = table.unpack(ordinary.bosses)
local story = boss()
notify(unrelated)
notify(story)
assert(choose(first) == nil and choose(second) == nil)
notify(first)
assert(choose(first) == false and choose(second) == nil, "P1 actors shared a cast")
assert(choose(unrelated) == nil and choose(story) == nil)
assert(choose(first, gate(strategy, 13)) == nil and choose(first, gate(strategy .. "_P2", 14)) == nil)
notify(first)
notify(second)
assert(choose(first) == false and choose(second) == false)
local _, oldSettlement = next(hooks[settled])
ordinary:clearStage()
assert(not next(hooks) and first.destroyed and second.destroyed)

local run = challenge(level80, { floor = 80 })
assert(run:spawnStage(gameplay, {}, pawn))
local actor = run.boss
assert(run.pressure.floor == 80 and run.pressure.targets[1].actor == actor)
oldSettlement(param(object({ GetAvatarActorFromActorInfo = function() return actor end })))
notify(actor, ended)
for _ = 1, 8 do assert(choose(actor) == nil, "an interrupted attempt or stale callback consumed the cast") end
gameplay.now = 8
notify(actor)
assert(choose(actor) == false and run.palaceMechanics.phaseSignalAt == 8, "floor 80 observers must coexist")
run:clearStage()
assert(not next(hooks) and actor.destroyed)
run.stageIndex = 2
assert(run:spawnStage(gameplay, {}, pawn))
assert(not next(hooks) and run.pressure.targets[1].id == p2, "P2 acquired the P1 cannon limit")
run:clearStage()

run.stageIndex = 1
assert(run:spawnStage(gameplay, {}, pawn))
assert(choose(run.boss) == nil, "floor restart inherited the cast")
notify(run.boss)
run:resetPalaceOpening(true)
assert(not next(hooks))
assert(run:spawnStage(gameplay, {}, pawn) and choose(run.boss) == nil, "opening retry inherited the cast")
run:clearStage()

for index = 1, 2 do
    failAt = registrations + index
    assert(ordinary:spawnStage(gameplay, {}, pawn), "missing hook blocked stock combat")
    assert(not next(hooks), "partial registration leaked")
    ordinary:clearStage()
end
failAt = nil
assert(ordinary:spawnStage(gameplay, {}, pawn) and choose(ordinary.bosses[2]) == nil)
ordinary:clearStage()
assert(not next(hooks))
print("PASS LeiDang P1 cannon actor scope, floor 80 phase transition and pressure, interruption, retry and cleanup")
