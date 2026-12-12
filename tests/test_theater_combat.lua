local function object(fields)
    fields = fields or {}
    function fields:IsValid() return not self.removed end
    function fields:GetAddress() return self end
    function fields:HasAnyFlags() return false end
    return fields
end

local effects, floorByHandle, nextHandle = {}, {}, 1
local tagAPI, abilityAPI = object(), object()
function FName(name) return name end
function tagAPI:AddLooseGameplayTag(actor, tag)
    local counts = actor.AbilitySystemComponent.tags
    counts[tag.TagName] = (counts[tag.TagName] or 0) + 1
    return true
end
function tagAPI:RemoveLooseGameplayTag(actor, tag)
    local counts = actor.AbilitySystemComponent.tags
    assert((counts[tag.TagName] or 0) > 0)
    counts[tag.TagName] = counts[tag.TagName] - 1
    return true
end
function abilityAPI:GetAbilitySystemComponentFromActiveGameplayEffectHandle(handle) return effects[handle.Handle] end
function abilityAPI:IsActiveGameplayEffectHandleActive(handle) return effects[handle.Handle] ~= nil end
local floor = object({ GetCDO = function(self) return self end })
local shachiFloor = object({ GetCDO = function(self) return self end })
local regen = object()
local states = object({ IsBeingExecute = function(_, target) return target.executing == true end })
local input = object({ QueryKeysMappedToAction = function()
    return { {}, { get = function() return { KeyName = { ToString = function() return "X" end } } end } }
end })
function StaticFindObject(path)
    if path:find("PBZAbilityBlueprintLibrary", 1, true) then return tagAPI end
    if path:find("GameplayAbilities.Default__AbilitySystemBlueprintLibrary", 1, true) then return abilityAPI end
    if path:find("GE_LockHealthButCanExecuted", 1, true) then return floor end
    if path:find("GE_LockShachi", 1, true) then return shachiFloor end
    if path:find("GE_RegenFullHealth", 1, true) then return regen end
    if path:find("SGameAIStateUtils", 1, true) then return states end
    if path:find("SubsystemBlueprintLibrary", 1, true) then return object({ GetLocalPlayerSubsystem = function() return input end }) end
    if path:find("IA_Execution", 1, true) or path:find("EnhancedInput", 1, true) then return object() end
    if path:find("GA_Hun_BE", 1, true) then return object({ path = path }) end
    error(path)
end
function LoadAsset(path) return StaticFindObject(path), nil, true end

local world = object()
local function actor(className)
    local asc = object({ tags = {} })
    local a = object({ Health = { CurrentValue = 100 }, Health_Max = { CurrentValue = 100 },
        Health_Min = { CurrentValue = 0 }, Shachi = { CurrentValue = 80 },
        Shachi_Max = { CurrentValue = 80 }, Shachi_Min = { CurrentValue = 0 } })
    function asc:GetGameplayTagCount(tag) return self.tags[tag.TagName] or 0 end
    function asc:BP_ApplyGameplayEffectToSelf(effect, level)
        if effect == regen then a.Health.CurrentValue = a.Health_Max.CurrentValue; return end
        assert((effect == floor or effect == shachiFloor) and level == 100)
        local field = effect == floor and "Health" or "Shachi"
        assert(a[field .. "_Min"].CurrentValue == 0)
        local handle = nextHandle
        effects[handle], floorByHandle[handle], nextHandle = self, field, handle + 1
        a[field .. "_Min"].CurrentValue = self.stockFloor or a[field .. "_Max"].CurrentValue
        return { Handle = handle, bPassedFiltersAndWasExecuted = true }
    end
    function asc:RemoveActiveGameplayEffect(handle, stacks)
        assert(effects[handle.Handle] == self and stacks == -1)
        effects[handle.Handle], a[floorByHandle[handle.Handle] .. "_Min"].CurrentValue = nil, 0
        floorByHandle[handle.Handle] = nil
        return true
    end
    local class = object({ GetFName = function() return { ToString = function() return className or "Normal_C" end } end })
    return object({ GetWorld = function() return world end, GetClass = function() return class end,
        GetDistanceTo = function(self) return self.distance or 100 end,
        IsActorBeingDestroyed = function() return false end, IsAlive = function(self) return not self.dead end,
        AbilitySystemComponent = asc, AttributeSetBase = a })
end
local player, mob, excluded, replacement = actor(), actor(), actor(), actor()
local forbidden, cue = "CharacterState.CanNotBeExecuted", "CharacterState.CanWeakExecute.LowHealth"
excluded.AbilitySystemComponent.tags[forbidden] = 2
mob.AbilitySystemComponent.tags[cue] = 1
local refills, failResource = {}, nil
local driver = { ownsPlayer = function(_, pawn) return pawn == player end,
    refillResource = function(_, name, now)
        if name == failResource then error("asset still loading") end
        refills[name] = now
    end }
local combat = require("TheaterCombat").new(player, driver)
assert(combat:update(player, {}, 1) and player.AttributeSetBase.Health_Min.CurrentValue == 100)
assert(player.AttributeSetBase.Shachi_Min.CurrentValue == 80)
assert(combat:update(player, { mob, excluded }, 2))
local m, e = mob.AbilitySystemComponent.tags, excluded.AbilitySystemComponent.tags
assert(mob.AttributeSetBase.Health_Min.CurrentValue == 100 and m[forbidden] == 1 and e[forbidden] == 3)
assert(mob.AttributeSetBase.Shachi_Min.CurrentValue == 0)
assert(refills.shachi == 2 and refills.infiniteUltimate == 2 and refills.infiniteSpiritShadow == 2)
assert(combat:setExecution(true) and m[forbidden] == 0 and m[cue] == 2 and e[forbidden] == 2 and not e[cue])
assert(combat:update(player, { mob, excluded }, 3) and m[cue] == 2)
failResource = "infiniteUltimate"
assert(combat:update(player, { mob, excluded }, 3.1))
assert(mob.AttributeSetBase.Health_Min.CurrentValue == 100 and player.AttributeSetBase.Health_Min.CurrentValue == 100)
assert(refills.infiniteUltimate == 3 and refills.infiniteSpiritShadow == 3.1)
failResource = nil
assert(combat:update(player, { mob, excluded }, 3.9) and refills.infiniteUltimate == 3.9)
assert(player.AbilitySystemComponent.tags[forbidden] == 1 and not player.AbilitySystemComponent.tags[cue])
assert(combat:setExecution(false) and m[forbidden] == 1 and m[cue] == 1 and e[forbidden] == 3)
assert(combat:setExecution(true))
mob.dead = true
assert(combat:update(player, { mob, replacement }, 4))
assert(m[cue] == 1 and m[forbidden] == 0 and e[forbidden] == 2 and not e[cue])
assert(replacement.AbilitySystemComponent.tags[cue] == 1 and replacement.AttributeSetBase.Health_Min.CurrentValue == 100)
assert(not combat:update(replacement, { player }, 5))
assert(combat:close() and combat:close() and not next(effects))
assert(player.AttributeSetBase.Shachi_Min.CurrentValue == 0)
assert(player.AbilitySystemComponent.tags[forbidden] == 0 and replacement.AbilitySystemComponent.tags[cue] == 0)

-- A special actor can have an existing story lock and an independent
-- CanNotBeExecuted tag. Its opener owns the native QTE and finisher.
local boss = actor("BP_Monster_GuiChai_Red_P2_C")
local tags = boss.AbilitySystemComponent.tags
tags[forbidden] = 2
tags["CharacterState.Space.Ground"], player.AbilitySystemComponent.tags["CharacterState.Space.Ground"] = 1, 1
boss.AbilitySystemComponent.stockFloor = 0.01
local controller = object({ K2_GetPawn = function() return player end,
    WasInputKeyJustPressed = function(self, key) return self.pressed == key.KeyName end })
local attempts = 0
local execution = object()
function execution:PlayExactExecution(pair, target, startTime)
    attempts = attempts + 1
    assert(target == boss and startTime == -1)
    assert(pair.ExecutionAbility.path:match("GA_Hun_BEx_MoYuan_C$"))
    assert(pair.ExecutedAbility.path:match("GA_Hun_BEd_MoYuan_C$"))
    if attempts == 1 then return false end
    if attempts == 2 then return end -- no native playback after submission
    target.executing = true
end
function player:GetExecutionComponent() return execution end
combat = require("TheaterCombat").new(player, driver)
assert(not combat:setExecution(true, excluded) and not combat.execution)
assert(combat:update(player, { excluded }, 1))
assert(not combat:setExecution(true) and not combat.execution and e[forbidden] == 3)
assert(combat:update(player, { boss }, 2))
assert(tags[forbidden] == 3 and boss.AttributeSetBase.Health_Min.CurrentValue == 0.01)
boss.AttributeSetBase.Health.CurrentValue = 32
assert(combat:update(player, { boss }, 3) and boss.AttributeSetBase.Health.CurrentValue == 100)
assert(combat:setExecution(true, boss) and not combat:hasExactExecution() and not tags[cue])
assert(combat.opener.id:match("GA_GuiChai_Red_P2_CA_04_C$") and not combat.opener.theaterOnce)
controller.pressed = "X"
assert(not combat:readExecutionInput(controller) and attempts == 0)
assert(combat:update(player, { boss }, 4.4) and not combat:finishedExecution(boss))
combat.special.inFlight = true
assert(combat:setExecution(false, boss) and not combat.opener and tags[forbidden] == 2)
boss.executing = true
assert(combat:update(player, { boss }, 5) and combat.special.playing and not combat.special.requested)
assert(not combat.opener)
boss.executing = false
assert(combat:update(player, { boss }, 6) and combat:finishedExecution(boss))
assert(combat:close() and tags[forbidden] == 2 and not next(effects))

-- With F4 still on, respawning the same boss should resume the loop. Other
-- actors must not inherit a stale interactive opener.
combat = require("TheaterCombat").new(player, driver)
assert(combat:setExecution(true))
for className, leaf in pairs({
    BP_Monster_GuiChai_Red_P2_C = "GA_GuiChai_Red_P2_CA_04_C",
    BP_Monster_PengMeng_Axe_C = "GA_PengMeng_Skill_BEd_Fail_C",
    BP_Monster_GreatBladeMan_C = "GA_GreatBladeMan_CA_01_Gex_C",
    BP_Monster_FemaleVessel_YuDing_C = "GA_YuDing_GEx_01_Execution_C",
}) do
    local subject = actor(className)
    assert(combat:update(player, { subject }, 7) and combat.opener.id:match("[^.]+$") == leaf)
    assert(not combat:hasExactExecution() and not combat:readExecutionInput(controller))
    assert(not subject.AbilitySystemComponent.tags[cue] and attempts == 0)
    assert(combat:update(player, {}, 8) and not combat.opener and not combat.special)
end
assert(combat:close() and not next(effects))

-- A direct ActorConfig pair still accepts remapped inputs and default keys.
boss = actor("BP_Monster_MoTian_C")
tags = boss.AbilitySystemComponent.tags
tags[forbidden], tags["CharacterState.Space.Ground"] = 2, 1
combat = require("TheaterCombat").new(player, driver)
assert(combat:update(player, { boss }, 3) and not combat.opener)
assert(combat:setExecution(true) and combat:hasExactExecution() and tags[forbidden] == 2 and not tags[cue])
controller.pressed = "E"
assert(not combat:readExecutionInput(controller) and attempts == 0)
controller.pressed, boss.distance = "X", 301
assert(not combat:readExecutionInput(controller) and attempts == 0)
boss.distance = 100
assert(combat:readExecutionInput(controller) == false and attempts == 1)
assert(combat:setExecution(false) and tags[forbidden] == 3 and not combat:hasExactExecution())
assert(not combat:readExecutionInput(controller) and attempts == 1)
assert(combat:setExecution(true) and combat:readExecutionInput(controller) and attempts == 2)
assert(combat:update(player, { boss }, 4.1) and not combat:finishedExecution(boss))
assert(combat:readExecutionInput(controller) and attempts == 3)
assert(combat:update(player, { boss }, 4.2) and not combat:finishedExecution(boss))
assert(not combat:readExecutionInput(controller) and attempts == 3)
assert(combat:setExecution(false) and tags[forbidden] == 3)
boss.executing = false
assert(combat:update(player, { boss }, 5) and combat:finishedExecution(boss))
assert(not combat:finishedExecution(replacement))
assert(combat:update(player, { replacement }, 6) and not combat:finishedExecution(boss))
assert(combat:close() and tags[forbidden] == 2 and not next(effects))

-- The stock action context is absent on some story bosses. Both default
-- bindings must still work while the theater is the active input owner.
function input:QueryKeysMappedToAction() return {} end
combat = require("TheaterCombat").new(player, driver)
assert(combat:update(player, { boss }, 1) and combat:setExecution(true, boss))
for _, key in ipairs({ "E", "Gamepad_FaceButton_Right" }) do
    controller.pressed, attempts = key, 0
    assert(combat:readExecutionInput(controller) == false and attempts == 1)
end
assert(combat:close() and tags[forbidden] == 2 and not next(effects))
print("Theater combat health floors, native execution conditions, actor replacement and resource refill passed.")
