local EFFECT = "GE_Hun_HeiMoShang_Buff_C"
local ARMED = "CharacterState.Armed"
local COMBAT = "CharacterState.InCombat"
local SHADOW = "Ability.Action.Hun.ShachiAbility.Default"
local AWAKE = "CharacterState.AbilityState.HeiMoShang.Buff"
local MAIN_SLOT = "Weapon.Slot.Main"
local SET_ARMED = "/Script/SGameCombatSystem.CharacterWeaponsComponent:SetArmed"
local APPLY = "/Script/GameplayAbilities.AbilitySystemComponent:BP_ApplyGameplayEffectSpecToTarget"

local function name(value) return { ToString = function() return value end } end
local function param(value) return { get = function() return value end } end
local function object(id, className)
    return { IsValid = function() return true end, GetAddress = function() return id end,
        GetFName = function() return name(className) end, HasAnyFlags = function() return false end }
end
local function near(actual, expected)
    assert(math.abs(actual - expected) < 0.0001, ("expected %s, got %s"):format(expected, actual))
end

local function fixture()
    local state = { now = 0, private = true, loaded = true, adjustments = {}, timers = {}, hooks = {} }
    local effects, tags = {}, { [ARMED] = true }
    local pawn, foreign = object(1, "Player"), object(2, "OtherPlayer")
    local asc = object(3, "AbilitySystemComponent")
    pawn.AbilitySystemComponent = asc
    local otherASC = object(13, "AbilitySystemComponent")
    foreign.AbilitySystemComponent = otherASC
    asc.GetOwner = function() return pawn end
    otherASC.GetOwner = function() return foreign end
    state.asc, state.otherASC = asc, otherASC
    state.pawn, state.tags = pawn, tags
    local component = object(4, "OffCombatUnarmedDuration")
    local componentClass = object(5, "TagRequirementsDurationGameplayEffectComponent")
    component.GetClass = function() return componentClass end
    component.bEnabled, component.Mode, component.RemainingTime = true, 1, 3
    component.TagRequirements = { RequireTags = { GameplayTags = {} }, TagQuery = { QueryTokenStream = {} },
        IgnoreTags = { GameplayTags = { { TagName = name(ARMED) }, { TagName = name(COMBAT) } } } }
    state.component = component
    local class, defaults = object(6, EFFECT), object(7, "Default__" .. EFFECT)
    defaults.GetClass = function() return class end
    defaults.GEComponents = { component }
    class.GetCDO = function() return defaults end
    local library = object(8, "AbilitySystemBlueprintLibrary")
    local writer = object(9, "AbilityUtils")
    local reflected = object(10, "SetArmed")
    local weapons = object(11, "CharacterWeaponsComponent")
    weapons.GetOwner = function() return pawn end
    local otherWeapons = object(12, "CharacterWeaponsComponent")
    otherWeapons.GetOwner = function() return foreign end
    pawn.CharacterWeaponsComponent = weapons
    function asc:GetGameplayTagCount(tag)
        local query = tag.TagName:ToString()
        for active, enabled in pairs(tags) do
            if enabled and (active == query or active:sub(1, #query + 1) == query .. ".") then return 1 end
        end
        return 0
    end
    function asc:GetActiveEffectsWithAllTags()
        error("the local Q result handle is sufficient; a full ASC effect scan is unexpected")
    end
    function library:GetGameplayEffectFromActiveEffectHandle(h)
        local effect = effects[h.Handle]
        return effect and effect.ends > state.now and effect.ge or nil
    end
    function library:GetActiveGameplayEffectRemainingDuration(actor, h)
        assert(actor == pawn)
        return state:remaining(h.Handle)
    end
    function library:GetActiveGameplayEffectTotalDuration(h) return effects[h.Handle].duration end
    function writer:ModifyActiveEffectStartTime(componentASC, h, diff)
        assert(componentASC == asc and state.private and diff < 0, "unexpected native duration change")
        local effect = assert(effects[h.Handle], "expired or removed effect")
        effect.ends = effect.ends + diff
        state.adjustments[#state.adjustments + 1] = h.Handle
    end
    FName = name
    function StaticFindObject(path)
        if path == SET_ARMED or path == APPLY then return reflected end
        if path == "/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary" then return library end
        if path == "/Script/SGameUtils.Default__AbilityUtils" then return writer end
        if path:find("GE_Hun_HeiMoShang_Buff", 1, true) and state.loaded then
            if path:find("OffCombatUnarmedDuration", 1, true) then return component end
            if path:find("Default__", 1, true) then return defaults end
            return class
        end
    end
    function RegisterHook(path, pre, post)
        assert((path == SET_ARMED or path == APPLY) and not state.hooks[path])
        if state.registrationFails == path then error("simulated registration failure") end
        local id = path == SET_ARMED and 21 or 23
        state.hooks[path] = { pre = pre, post = post, id = id }
        return id, id + 1
    end
    function UnregisterHook(path, a, b)
        local hook = assert(state.hooks[path])
        assert(a == hook.id and b == hook.id + 1)
        state.hooks[path] = nil
    end
    function LoopInGameThreadWithDelay(delay, callback)
        assert(delay > 0 and delay <= 50)
        state.timers[#state.timers + 1] = callback
        return #state.timers
    end
    function CancelDelayedAction(id)
        assert(state.timers[id], "invalid timer cancellation")
        state.timers[id] = nil
    end
    function state:nativeTimers()
        -- A tracker copies its component settings when the effect is applied.
        -- Toggling the template does not detach the tracker from an older Q.
        for _, effect in pairs(effects) do
            if effect.stockCap and effect.ends > self.now then
                local eligible = not tags[ARMED] and not tags[COMBAT]
                if eligible and not effect.eligible then
                    effect.ends = math.min(effect.ends, self.now + effect.stockCap)
                end
                effect.eligible = eligible
            end
        end
    end
    function state:apply(source, target, handle, body)
        local hook = self.hooks[APPLY]
        -- The engine owns the SpecHandle. This test catches an attempted read
        -- or forwarding of its opaque shared-pointer data from a Lua callback.
        local opaque = { get = function() error("opaque spec accessed from Lua") end }
        if hook and hook.pre then hook.pre(param(source), opaque, param(target)) end
        body()
        if hook and hook.post then
            hook.post(param(source), param({ Handle = handle, bPassedFiltersAndWasExecuted = true }), opaque, param(target))
        end
    end
    function state:add(handle, seconds, otherEffect, source)
        local ge = defaults
        if otherEffect then
            local otherClass = object(20 + handle, otherEffect)
            ge = object(100 + handle, "Default__" .. otherEffect)
            ge.GetClass = function() return otherClass end
        end
        self:apply(source or asc, asc, handle, function()
            if not otherEffect then tags[AWAKE] = true end
            effects[handle] = { ge = ge, duration = 10, ends = self.now + seconds,
                stockCap = not otherEffect and component.bEnabled and component.RemainingTime or nil }
            self:nativeTimers()
        end)
        assert(component.bEnabled, "the template must be restored when the call returns")
    end
    function state:remove(handle)
        effects[handle], tags[AWAKE] = nil, false
    end
    function state:reloadWeapon()
        local previous = component
        component = object(104, "OffCombatUnarmedDuration")
        component.GetClass = previous.GetClass
        component.Mode, component.bEnabled, component.RemainingTime = 1, true, 3
        component.TagRequirements = previous.TagRequirements
        defaults = object(107, "Default__" .. EFFECT)
        defaults.GetClass = function() return class end
        defaults.GEComponents = { component }
        self.component, self.loaded = component, true
    end
    function state:replaceASC()
        local previous = asc
        asc = object(103, "AbilitySystemComponent")
        asc.GetOwner, asc.GetGameplayTagCount = previous.GetOwner, previous.GetGameplayTagCount
        pawn.AbilitySystemComponent, self.asc = asc, asc
        effects, tags[AWAKE] = {}, false
    end
    function state:remaining(handle)
        return effects[handle] and math.max(0, effects[handle].ends - self.now) or 0
    end
    function state:arm(flag, slot, other)
        local target = other and otherWeapons or weapons
        local args = { param(target), param({ TagName = name(slot or MAIN_SLOT) }), param(flag) }
        local hook = self.hooks[SET_ARMED]
        if hook and hook.pre then hook.pre(table.unpack(args)) end
        if not other and (slot or MAIN_SLOT) == MAIN_SLOT then tags[ARMED] = flag end
        self:nativeTimers()
        if hook and hook.post then hook.post(table.unpack(args)) end
    end
    function state:tickTimers()
        for id, callback in pairs(self.timers) do
            if callback() == true then self.timers[id] = nil end
        end
    end
    function state:update(amount)
        self.now = self.now + (amount or 0)
        self:nativeTimers()
        self.session:update()
        self:tickTimers()
    end
    package.loaded.HeiMoShangAwakening = nil
    state.session = require("HeiMoShangAwakening").new(pawn, function(candidate)
        return state.private and candidate == pawn
    end)
    return state
end

do
    local f = fixture()
    f.loaded = false
    f:update()
    assert(f.component.bEnabled)
    f.loaded = true
    f:update()
    assert(f.component.bEnabled and f.hooks[SET_ARMED] and f.hooks[APPLY], "expected both scoped hooks")
    f:add(31, 10)
    f:update(2)
    f.tags[SHADOW] = true
    f:arm(false)
    f:update()
    near(f:remaining(31), 8)
    f:arm(false, "Weapon.Slot.ShaChi")
    f.tags[SHADOW] = false
    f:update(2)
    near(f:remaining(31), 6)
    assert(#f.adjustments == 0, "a completed shadow cast must keep the original deadline")
    f:arm(true)
    f:update()
    f:arm(false)
    f:update()
    near(f:remaining(31), 3)
    f:update(1)
    near(f:remaining(31), 2)
    assert(#f.adjustments == 1 and f.adjustments[1] == 31)
    f.session:close()
    assert(f.component.bEnabled)
end

do
    local f = fixture()
    f:update()
    f:add(41, 9)
    f:add(42, 9, "GE_Hun_HeiMoShang_Buff_Infinity_C")
    f.tags[COMBAT] = true
    f:update()
    f.tags[SHADOW] = true
    f:arm(false)
    f.tags[SHADOW] = false
    f:update(1)
    near(f:remaining(41), 8)
    f.tags[COMBAT] = false
    f:update()
    near(f:remaining(41), 3)
    near(f:remaining(42), 8)
    assert(#f.adjustments == 1 and f.adjustments[1] == 41)
    f.session:close()
end

do
    local f = fixture()
    f:update()
    f:add(51, 9)
    f:update()
    f.tags[SHADOW] = true
    f:arm(false)
    f:update()
    f:remove(51) -- A second Q explicitly ends the old awakening.
    f:update()
    f.tags[SHADOW] = false
    f:add(52, 10)
    f:update()
    near(f:remaining(52), 3)
    assert(#f.adjustments == 1 and f.adjustments[1] == 52, "protection may not transfer to a later Q")
    f:remove(52)
    f:update()
    f:arm(true)
    f:add(53, 1.5)
    f:update()
    f.tags[SHADOW] = true
    f:arm(false, MAIN_SLOT, true)
    f:arm(false, "Weapon.Slot.ShaChi")
    f.tags[SHADOW] = false
    f:arm(false)
    f:update()
    near(f:remaining(53), 1.5)
    f:update(2)
    assert(#f.adjustments == 1, "a short or expired Q should never be extended")
    f.session:close()
end

do
    local f = fixture()
    f.private = false
    f:update()
    assert(f.component.bEnabled)
    f.private = true
    f:update()
    f:add(61, 10)
    f:update()
    f.tags[SHADOW] = true
    f:arm(false, MAIN_SLOT, true)
    f:arm(false, "Weapon.Slot.ShaChi")
    f.tags[SHADOW] = false
    f:arm(false)
    f:update()
    near(f:remaining(61), 3)
    assert(#f.adjustments == 1, "unrelated actors and slots must not protect a manual sheathe")
    f.session:close()
    f:add(62, 10)
    f:arm(false)
    f:update()
    assert(f.component.bEnabled and #f.adjustments == 1 and not next(f.timers))
end

for _, change in ipairs({
    function(component) component.RemainingTime = 4 end,
    function(component) component.Mode = 0 end,
    function(component) component.TagRequirements.IgnoreTags.GameplayTags[2] = { TagName = name("Unrelated.Tag") } end,
    function(component) component.TagRequirements.RequireTags.GameplayTags = { { TagName = name("Unrelated.Tag") } } end,
    function(component) component.TagRequirements.TagQuery.QueryTokenStream = { 1 } end,
}) do
    local f = fixture()
    change(f.component)
    f:update()
    assert(f.component.bEnabled and not next(f.hooks), "unknown native clipping rules must keep their component")
    f.session:close()
    f:tickTimers()
    assert(f.component.bEnabled and #f.adjustments == 0 and not next(f.timers))
end

do
    local f = fixture()
    f:add(71, 8)
    f:update()
    near(f:remaining(71), 8)
    f.tags[SHADOW] = true
    f:arm(false)
    f:update()
    near(f:remaining(71), 3)
    assert(#f.adjustments == 0, "an existing Q still owns its native tracker")
    f:remove(71)
    f:arm(true)
    f:add(72, 9)
    f:update()
    f:arm(false)
    f:update()
    near(f:remaining(72), 9)
    assert(#f.adjustments == 0, "a later Q receives the scoped correction")
    f.tags[SHADOW] = false
    f:remove(72)
    f:update()
    f.session:close()
    f:tickTimers()
    assert(not next(f.timers))
end

do
    local f = fixture()
    f:update()
    f:add(81, 10)
    f.tags[SHADOW] = true
    f:arm(false) -- The Q and a shadow cast both land between observer ticks.
    f:update(0.04)
    near(f:remaining(81), 9.96)
    f:arm(false)
    f:update(0.04)
    near(f:remaining(81), 9.92)
    assert(#f.adjustments == 0, "repeated automatic calls must not restart or clip the timer")
    f.tags[SHADOW], f.tags[COMBAT] = false, true
    f:update(0.2)
    near(f:remaining(81), 9.72)
    f.tags[COMBAT] = false
    f:update(0.2)
    near(f:remaining(81), 3)
    assert(#f.adjustments == 1, "a real combat exit ends the automatic-sheathe exemption")
    f.session:close()
end

for _, active in ipairs({ false, true }) do
    local f = fixture()
    f:update()
    if active then f:add(91, 9) end
    f.private = false
    f:update()
    assert(f.component.bEnabled and not next(f.timers) and not next(f.hooks),
        "leaving the private scope must restore the component even with no Q running")
    if active then near(f:remaining(91), 9) end
    assert(#f.adjustments == 0)
end

do
    local f = fixture()
    f:update()
    assert(f.component.bEnabled)
    f:apply(f.asc, f.asc, -1, function()
        assert(not f.component.bEnabled, "local self application")
        f:apply(f.asc, f.otherASC, -1, function()
            assert(f.component.bEnabled, "a player application to another actor is stock")
            f:apply(f.asc, f.asc, -1, function()
                assert(not f.component.bEnabled, "re-entrant local self application")
            end)
            assert(f.component.bEnabled)
        end)
        assert(not f.component.bEnabled)
        f:apply(f.otherASC, f.asc, -1, function() assert(f.component.bEnabled, "NPC to player") end)
        f:apply(f.otherASC, f.otherASC, -1, function() assert(f.component.bEnabled, "NPC self") end)
        assert(not f.component.bEnabled)
    end)
    assert(f.component.bEnabled and #f.adjustments == 0)
    f:add(101, 10, nil, f.otherASC)
    f.tags[SHADOW] = true
    f:arm(false)
    f:update()
    near(f:remaining(101), 3)
    assert(#f.adjustments == 0, "a foreign source applying the same GE to the player retains the native tracker")
    f.session:close()
    assert(not next(f.hooks) and not next(f.timers))
end

do
    local f = fixture()
    f:update()
    f:apply(f.asc, f.asc, -1, function()
        assert(not f.component.bEnabled)
        f.session:close()
        assert(f.component.bEnabled and not next(f.timers) and not next(f.hooks))
    end)
    assert(f.component.bEnabled and #f.adjustments == 0, "a late post callback must leave a closed session alone")
end

do
    local f = fixture()
    f.registrationFails = APPLY
    f:update()
    assert(f.component.bEnabled and not next(f.hooks) and not next(f.timers),
        "partial registration must release the weapon hook")
end

do
    local f = fixture()
    f:update()
    local old = f.component
    old.IsValid = function() return false end
    f.loaded = false
    f:update()
    assert(not next(f.hooks) and not next(f.timers) and old.bEnabled)
    f:reloadWeapon()
    f:update()
    f:add(110, 9)
    f.tags[SHADOW] = true
    f:arm(false)
    f:update()
    near(f:remaining(110), 9)
    assert(old.bEnabled)
    local originalASC = f.asc
    f:replaceASC()
    f:update()
    f:apply(originalASC, originalASC, -1, function() assert(f.component.bEnabled) end)
    f:apply(f.asc, f.asc, -1, function() assert(not f.component.bEnabled) end)
    f.session:close()
    assert(f.component.bEnabled and #f.adjustments == 0 and not next(f.hooks) and not next(f.timers))
end

print("PASS scoped black blade awakening duration, shadow casts, manual sheathing, combat exit and independent handles")
