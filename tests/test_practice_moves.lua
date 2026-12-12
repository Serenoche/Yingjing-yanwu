local function object(methods)
    local value = methods or {}
    function value:IsValid() return not self.removed end
    function value:GetAddress() return self end
    function value:HasAnyFlags() return false end
    return value
end

function FName(name) return { name = name, ToString = function(self) return self.name end } end

local classes = {}
local function class(path)
    classes[path] = classes[path] or object({ path = path })
    return classes[path]
end
local world = object()
local otherTarget = object()
local pawn = object({
    GetWorld = function() return world end,
    AbilitySystemComponent = object({ GetGameplayTagCount = function() return 0 end }),
    AttributeSetBase = object({ Health = { CurrentValue = 100 } }),
})
pawn.Mesh = object({ GetOwner = function() return pawn end })
local previous = { Component = object({ GetOwner = function() return otherTarget end }), SocketName = FName("root") }
local skillInstance = object({ active = false })
local targeting = object({ lock = previous, reject = false })
function targeting:GetLockTarget(out)
    if self.lock then out.Component, out.SocketName = self.lock.Component, self.lock.SocketName end
end
function targeting:SetLockTarget(socket)
    if self.reject then return false end
    self.lock = socket
    return true
end
function targeting:StopLockTarget() self.lock = nil end

local asc = object({ busy = false, grants = 0, clears = 0, specs = {}, casts = {} })
function asc:K2_GiveAbility(class, level, input)
    assert(level == 1 and input == -1)
    self.grants = self.grants + 1
    local handle = 17 + self.grants
    self.specs[handle] = class
    return { Handle = handle }
end
function asc:TryActivateAbility(spec, remote)
    assert(self.specs[spec.Handle] and remote == false)
    assert(targeting.lock and targeting.lock.Component:GetOwner() == pawn, "activation needs the practice target")
    self.casts[#self.casts + 1] = self.specs[spec.Handle].path
    if self.refuse then return false end
    skillInstance.active = not self.noMontage
    return true
end
function asc:ClearAbility(spec) assert(self.specs[spec.Handle]); self.specs[spec.Handle] = nil; self.clears = self.clears + 1 end
function asc:GetGameplayTagCount(tag)
    return tag.TagName:ToString() == "CharacterState.Action.Phase" and self.busy and 1 or 0
end

local root = "/PBZCombatAsset/ActorData/Mobs/FengXueDaoKe/AIConfig/"
local ai = object({
    bAIStarted = true,
    GetAbilityPool = function() return object({ GetFullName = function() return "SGameAIAbilityPool " .. root .. "AbilityPool_FengXueDaoKe.AbilityPool_FengXueDaoKe" end }) end,
    GetStrategyConfig = function() return object({ GetFullName = function() return "BP_DefaultStrategyConfig_C " .. root .. "StrategyConfig_FengXueDaoKe.StrategyConfig_FengXueDaoKe" end }) end,
})
local blackboard = object({ target = otherTarget })
local controller = object({ Blackboard = blackboard, GetWorld = function() return world end })
function controller:MoveToActor(target, radius)
    assert(target == pawn and radius > 0)
    self.approaching = true
    return 2
end
function controller:GetMoveStatus() return self.approaching and 3 or 0 end
function controller:StopMovement() self.approaching = false end
local boss = object({
    GetWorld = function() return world end,
    GetController = function() return controller end,
    IsActorBeingDestroyed = function() return false end,
    IsAlive = function() return true end,
    GetTargetingComponent = function() return targeting end,
    GetCurrentMontage = function(self) return self.montage end,
    GetDistanceTo = function(self, target) assert(target == pawn); return self.distance end,
    AbilitySystemComponent = asc, distance = 1300,
})
function skillInstance:GetOuter() return asc end
function skillInstance:GetClass() return self.class end
local methods = {
    ["/Script/SGameUtils.Default__AbilityUtils"] = object({
        FindAbilityByClass = function(_, source, class)
            assert(source == asc)
            for handle, path in pairs(asc.specs) do if path == class then return { Handle = handle } end end
            return { Handle = -1 }
        end,
    }),
    ["/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary"] = object({
        GetGameplayAbilityFromSpecHandle = function(_, source, spec)
            assert(source == asc and asc.specs[spec.Handle])
            skillInstance.class = asc.specs[spec.Handle]
            return asc.returnCDO or skillInstance
        end,
        IsGameplayAbilityActive = function(_, skill) return skill.active end,
    }),
    ["/Script/SGameCombatSystem.Default__TargetingUtils"] = object({
        GetPrimaryTargetingData = function(_, target, tag, out)
            assert(target == pawn and tag.TagName:ToString() == "Targeting.Target.Combat")
            out.Component, out.SocketName = pawn.Mesh, FName("target")
            return true
        end,
    }),
    ["/Script/SGameAI.Default__SGameAIFunctionLibrary"] = object({
        GetValueAsObjectByTag = function(_, board, tag)
            assert(board == blackboard and tag.TagName:ToString() == "AI.BlackboardKey.Object.TargetActor")
            return board.target
        end,
        SetValueAsObjectByTag = function(_, board, tag, target)
            assert(board == blackboard and tag.TagName:ToString() == "AI.BlackboardKey.Object.TargetActor")
            board.target = target
        end,
    }),
}
function StaticFindObject(path) return methods[path] end

local starts, stops, engagements = 0, 0, 0
local playerLock, enemyLock = false, false
local function guard(actor, expectation, apply)
    assert(actor == expectation)
    return { enable = function() apply(true) end, close = function() apply(false) end }
end
package.loaded.CombatSpawn = {
    ai = function(actor) assert(actor == boss); return ai end,
    class = class,
    challengeAI = function(actor, enabled)
        assert(actor == boss)
        if enabled then starts = starts + 1 else stops = stops + 1 end
        ai.bAIStarted = enabled
    end,
}
package.loaded.EncounterEngage = {
    start = function(actor, player)
        assert(actor == boss and player == pawn)
        engagements = engagements + 1
        return true
    end,
}
package.loaded.Health = { read = function(actor) assert(actor == boss); return 100, 100, false end }
package.loaded.EnemyHealthGuard = { new = function(actor) return guard(actor, boss, function(on) enemyLock = on end) end }
package.loaded.PlayerDamageGuard = { new = function(actor) return guard(actor, pawn, function(on) playerLock = on end) end }

local Move = require("PracticeMove")
local entry = { id = "BP_Monster_FengXueDaoKe", name = "风雪刀客", category = "duel", stages = { { members = { "boss" } } } }
assert(Move.available("practice", entry))
assert(not Move.available("challenge", entry) and not Move.available("training", entry))
assert(not Move.available("practice", { category = "group", stages = entry.stages }))
local choices = Move.choices(boss)
local dragonPillar
do
    local original = package.loaded.PracticeMoveData
    local pool = root .. "AbilityPool_FengXueDaoKe.AbilityPool_FengXueDaoKe"
    local strategy = root .. "StrategyConfig_FengXueDaoKe.StrategyConfig_FengXueDaoKe"
    local sample = {
        moves = {
            { id = "a", kind = "single", name = "挡刀跳斩" },
            { id = "b", kind = "single", name = "挡刀跳斩" },
            { id = "c", kind = "combo", name = "挡刀跳斩" },
        },
        pools = { [pool] = { 2, 3 } }, strategies = { [strategy] = { 1, 2 } },
    }
    package.loaded.PracticeMoveData = sample
    local indexed = Move.choices(boss)
    assert(#indexed.single == 2 and indexed.single[1].id == "a" and indexed.single[1].name == "挡刀跳斩 · 1")
    assert(indexed.single[2].id == "b" and indexed.single[2].name == "挡刀跳斩 · 2")
    assert(sample.moves[1].name == "挡刀跳斩" and indexed.combo[1].name == "挡刀跳斩")
    package.loaded.PracticeMoveData = original
end
local function find(rows, name)
    for _, row in ipairs(rows) do if row.name == name then return row end end
end
local function ability(rows, className)
    for _, row in ipairs(rows) do
        if row.id:match("[^.]+$") == className then return row end
    end
end
local blue = assert(ability(choices.single, "GA_FengXueDaoKe_Skill_01_C"))
local black = assert(ability(choices.combo, "GA_FengXueDaoKe_SpecialAttack_01_C"))
local headStrike = assert(ability(choices.combo, "GA_FengXueDaoKe_SpecialAttack_02_C"))
assert(headStrike.name == "二连点头" and table.concat(headStrike.markers):find("unblockable", 1, true))
do
    local saved = ai.GetAbilityPool
    ai.GetAbilityPool = function()
        return object({ GetFullName = function()
            return "SGameAIAbilityPool /PBZCombatAsset/ActorData/Mobs/076_ZuoShang_P2/AIConfig/AbilityPool_ZuoShang_P2.AbilityPool_ZuoShang_P2"
        end })
    end
    local dragon = Move.choices(boss)
    ai.GetAbilityPool = saved
    local slash = assert(ability(dragon.single, "GA_ZuoShang_P2_Skill_01_C"))
    assert(slash.name == "右拔刀斩")
    for _, badge in ipairs(slash.markers) do
        assert(badge ~= "black" and badge ~= "conditionalBlack", "regular right drawing slash has no black cue")
    end
    local pillar = assert(ability(dragon.combo, "GA_ZuoShang_P2_Skill_23_Combined_C"))
    assert(pillar.name == "龙柱" and pillar.cooldown == 150)
    dragonPillar = pillar
end
assert(blue.id:match("GA_FengXueDaoKe_Skill_01_C$") and blue.cooldown == 3 and blue.markers[1] == "blue")
assert(table.concat(black.markers):find("black", 1, true))
assert(not find(choices.single, "冰冻加帧嘲讽") and not find(choices.combo, "冰冻加帧嘲讽"))

local Practice = require("PracticeMode")
local mode = Practice.new(pawn)
mode.selectedMove = blue
local function frame(time, awake)
    assert(mode:update(pawn, { boss }, awake ~= false, time))
    return mode:getState().moveStatus
end
assert(frame(0, false) == "靠近首领后出招")
assert(playerLock and enemyLock and mode:getState().damageMode == "no_damage" and mode:getState().enemyRegen)
assert(stops == 1 and starts == 0 and #asc.casts == 0 and asc.grants == 0)
assert(frame(.5) == "正在靠近玩家" and controller.approaching)
assert(#asc.casts == 0 and asc.grants == 1)
boss.distance = 700
targeting.reject = true
assert(frame(1) == "等待锁定玩家" and #asc.casts == 0 and not controller.approaching)
targeting.reject = false
assert(frame(1.25) == "等待锁定玩家" and #asc.casts == 0)
assert(frame(1.5) == "正在出招" and asc.casts[1] == blue.id)
boss.montage = object({ GetFName = function() return FName(blue.montages[1]) end })
assert(frame(1.6) == "正在出招")
boss.montage, skillInstance.active = nil, false
asc.busy = true
assert(frame(3.0) == "正在出招" and #asc.casts == 1)
asc.busy = false
assert(frame(4.4) == "冷却中" and #asc.casts == 1)
assert(frame(4.5) == "正在出招" and asc.casts[2] == blue.id)
mode.selectedMove = black
assert(frame(4.6) == "等待收招" and #asc.casts == 2)
skillInstance.active = false
assert(frame(5.4) == "正在出招" and asc.casts[3] == black.id and asc.clears == 1)
mode.selectedMove = nil
assert(frame(5.6) == "等待收招" and engagements == 0)
skillInstance.active = false
assert(frame(6.3) == nil and engagements == 1 and #asc.casts == 3 and asc.clears == 2)
assert(mode:close() and not playerLock and not enemyLock and targeting.lock.Component == previous.Component)

-- A subtree wrapper gets the proper stock blackboard binding and clears its own spec.
local tree = assert(ability(choices.combo, "GA_FengXueDaoKe_Skill_Power_Slash_2_C"))
skillInstance.Cooldown = tree.cooldown
local combo = Move.open(tree, boss, pawn)
assert(combo:update(20, true) == "正在出招" and blackboard.target == pawn and skillInstance.Cooldown == 3)
assert(combo:update(20.2, true) == "正在出招")
skillInstance.active = false
combo:update(21, false)
combo:close()
assert(blackboard.target == otherTarget and #asc.casts == 4 and asc.casts[4] == tree.id and skillInstance.Cooldown == tree.cooldown)

-- The stock dragon pillar is OnStart; an accepted request can still be empty.
assert(dragonPillar.cooldownOnEnd == false)
local pending = Move.open(dragonPillar, boss, pawn)
asc.noMontage, skillInstance.Cooldown = true, 150
local before = #asc.casts
assert(pending:update(40, true) == "正在出招" and skillInstance.Cooldown == 3)
assert(pending:update(41.2, true) == "等待出招确认" and #asc.casts == before + 1)
assert(pending:update(41.5, true) == "正在重试招式")
assert(pending:update(42, true) == "正在出招" and #asc.casts == before + 2)
local cdo = object({ Cooldown = 150 })
function cdo:HasAnyFlags(flags) return flags & 0x10 ~= 0 end
asc.returnCDO = cdo
asc.ActivatableAbilities = { Items = { { Handle = pending.spec, ActiveCount = 1, NonReplicatedInstances = {},
    ReplicatedInstances = {} } } }
assert(pending:update(43.6, true) == "正在出招" and #asc.casts == before + 2)
assert(pending:update(49, true) == "正在出招" and #asc.casts == before + 2)
asc.ActivatableAbilities.Items[1].ActiveCount = 0
assert(pending:update(49.1, true) == "等待出招")
asc.refuse = true
assert(pending:update(49.36, true) == "等待首领可出招" and #asc.casts == before + 3)
assert(pending:update(49.6, true) == "等待首领可出招" and #asc.casts == before + 3)
asc.refuse = false
assert(pending:update(49.9, true) == "正在出招" and #asc.casts == before + 4)
pending:close()
assert(cdo.Cooldown == 150 and skillInstance.Cooldown == 150)
asc.returnCDO, asc.ActivatableAbilities, asc.noMontage = nil, nil, false

-- A 60-second blueprint stores its timer in a struct. Restore a scoped edit when
-- leaving and continue when the runtime exposes a different value on this actor.
local windmill = assert(ability(choices.single, "GA_FengXueDaoKe_Skill_08_C"))
assert(windmill.cooldown == 60)
local dataKey = "Cooldown_2_C711E94E40D3CE24089AD884023A69F9"
skillInstance["Cooldown Data"] = { [dataKey] = 60 }
local direct = Move.open(windmill, boss, pawn)
assert(direct:update(60, true) == "正在出招" and skillInstance["Cooldown Data"][dataKey] == 3)
direct:close()
assert(skillInstance["Cooldown Data"][dataKey] == 60)
skillInstance.active, skillInstance["Cooldown Data"][dataKey] = false, 57
local native = Move.open(windmill, boss, pawn)
assert(native:update(65, true) == "正在出招" and native.nativeCooldownOnly and skillInstance["Cooldown Data"][dataKey] == 57)
native:close()

local finish = { id = "test/on-finish", name = "按收招冷却", montages = {}, range = 900, cooldown = 5,
    tree = "BT", cooldownOnEnd = true }
skillInstance.active, skillInstance.Cooldown = false, 5
local afterEnd = Move.open(finish, boss, pawn)
assert(afterEnd:update(70, true) == "正在出招")
assert(afterEnd:update(70.2, true) == "正在出招")
skillInstance.active = false
assert(afterEnd:update(78, true) == "冷却中")
assert(afterEnd:update(80.9, true) == "冷却中")
assert(afterEnd:update(81, true) == "正在出招")
afterEnd:close()

-- A theater performance keeps a native multi-part attack until recovery and
-- releases its spec, cooldown and lock. Further updates cannot recast it.
local once = {}
for key, value in pairs(tree) do once[key] = value end
once.theaterOnce = true
local beforeTheater = #asc.casts
skillInstance.active, skillInstance.Cooldown = false, tree.cooldown
local performance = Move.open(once, boss, pawn)
assert(performance:update(100, true) == "正在出招")
assert(performance:update(100.1, true) == "正在出招")
skillInstance.active, asc.busy = false, true
assert(performance:update(105, true) == "正在出招")
asc.busy = false
assert(performance:update(106, true) == "演出完成" and performance.closed)
assert(performance:update(130, true) == "演出完成" and #asc.casts == beforeTheater + 1)
assert(blackboard.target == otherTarget and targeting.lock.Component == previous.Component)
assert(skillInstance.Cooldown == tree.cooldown and not asc.specs[performance.spec.Handle])

local restricted = Practice.new(pawn, nil, nil, true)
assert(restricted:update(pawn, {}, false, 30) and restricted:getState().damageMode == "off")
restricted:close()
local carried = Practice.new(pawn, nil, { damageMode = "off", enemyRegen = false })
assert(carried:update(pawn, {}, false, 30) and not carried:getState().enemyRegen and carried:getState().damageMode == "off")
carried:close()

-- Interactive theater moves run on the real drill with ordinary AI off.
-- A missed prompt leads to another cast. A live native execution owns the
-- actors, and switching F4 off while casting lets the last shot finish.
function boss:GetClass() return object({ GetFName = function() return FName("BP_Monster_GuiChai_Red_P2_C") end }) end
local opener = assert(require("TheaterExecution").resolve(boss))
local actorState = { guard = { pawnAddress = boss:GetAddress() }, opener = opener }
local combat = { update = function() return true end, close = function() end, special = actorState, opener = opener }
local theater = Practice.new(pawn, nil, { ai = false, damageMode = "off", enemyRegen = false })
theater.theaterCombat = combat
local function tick(now) assert(theater:update(pawn, { boss }, false, now)) end
local priorCasts, priorStarts, priorEngages = #asc.casts, starts, engagements
skillInstance.active, ai.bAIStarted, boss.distance = false, true, 2000
tick(200)
assert(controller.approaching and not ai.bAIStarted)
combat.opener = nil
tick(201)
assert(not controller.approaching and #asc.casts == priorCasts)
combat.opener, boss.distance = opener, 300
tick(202)
tick(202.1)
assert(actorState.inFlight and #asc.casts == priorCasts + 1 and asc.casts[#asc.casts] == opener.id)
skillInstance.active = false
tick(210)
tick(210.4)
assert(not actorState.inFlight and #asc.casts == priorCasts + 1)
tick(211)
tick(211.1)
assert(#asc.casts == priorCasts + 2 and asc.casts[#asc.casts] == opener.id)
skillInstance.active, actorState.playing = false, true
tick(213)
tick(220)
assert(#asc.casts == priorCasts + 2)
combat.opener, actorState.playing, skillInstance.active = nil, false, true
tick(221)
assert(theater.moveStatus == "等待收招")
skillInstance.active = false
tick(222)
tick(250)
assert(not actorState.inFlight and not theater.enemies[boss].move and not ai.bAIStarted and #asc.casts == priorCasts + 2)
assert(starts == priorStarts and engagements == priorEngages and not theater.state.ai)
theater:close()
print("Practice move scope, real catalog, 3 s cooldown, move replacement, AI resume, native locks and subtree target passed.")
