-- The stock GE snapshots its duration component on application. Keep the GE and
-- its clock, and distinguish a shadow weapon putting the blade away from a
-- normal sheathe. Only the latter can shorten an unengaged player's awakening.
local Session = {}
Session.__index = Session

local GE = "GE_Hun_HeiMoShang_Buff"
local CLASS = "/PBZCombatAsset/ActorData/Players/Hun/Weapon/HeiMoShang/" .. GE .. "." .. GE .. "_C"
local SET_ARMED = "/Script/SGameCombatSystem.CharacterWeaponsComponent:SetArmed"
local APPLY = "/Script/GameplayAbilities.AbilitySystemComponent:BP_ApplyGameplayEffectSpecToTarget"
local READER = "/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary"
local WRITER = "/Script/SGameUtils.Default__AbilityUtils"
local ARMED, COMBAT = "CharacterState.Armed", "CharacterState.InCombat"
local CAP = 3
local current

local function valid(o)
    return o and o:IsValid() and not o:HasAnyFlags(0x08023600)
end

local function name(o)
    return type(o) == "string" and o or o:ToString()
end

local function item(array, index)
    local v = array[index]
    local ok, value = pcall(function() return v:get() end)
    if ok then return value end
    return v
end

local function stockComponent(defaults)
    local entries = defaults.GEComponents
    for i = 1, #entries do
        local c = item(entries, i)
        if valid(c) and name(c:GetFName()) == "OffCombatUnarmedDuration"
            and name(c:GetClass():GetFName()) == "TagRequirementsDurationGameplayEffectComponent" then
            if c.bEnabled ~= true or c.Mode ~= 1 or c.RemainingTime ~= CAP then return end
            local requirements = c.TagRequirements
            if #requirements.RequireTags.GameplayTags ~= 0 or #requirements.TagQuery.QueryTokenStream ~= 0 then return end
            local ignore = requirements.IgnoreTags.GameplayTags
            if #ignore ~= 2 then return end
            local a, b = name(item(ignore, 1).TagName), name(item(ignore, 2).TagName)
            if (a == ARMED and b == COMBAT) or (a == COMBAT and b == ARMED) then return c end
        end
    end
end

-- Scope the template change to the synchronous self-application in the retail
-- Q action. A nested call for another character sees the original component.
-- The opaque spec stays in the engine. Its returned handle identifies the GE.
function Session:beforeApply(context, target)
    if current ~= self or not valid(self.component) then return end
    local stack = self.calls
    local frame
    if #stack > 0 then
        frame = { previous = self.component.bEnabled }
        stack[#stack + 1] = frame
    end
    local source = context:get()
    local own = valid(source) and source:GetAddress() == self.ascAddress
    if own then
        local destination = target:get()
        own = valid(destination) and destination:GetAddress() == self.ascAddress
            and not self.failed and valid(self.pawn) and self.privateGate(self.pawn) == true
    end
    if not frame then
        if not own or self.component.bEnabled ~= true then return end
        frame = { previous = true }
        stack[1] = frame
    end
    frame.own = own
    if self.component.bEnabled ~= (not own) then self.component.bEnabled = not own end
end

function Session:afterApply(result)
    local stack = self.calls
    local frame = stack[#stack]
    if not frame then return end
    if self.component.bEnabled ~= frame.previous then self.component.bEnabled = frame.previous end
    stack[#stack] = nil
    if not frame.own or current ~= self or not valid(self.asc) or self.asc:GetGameplayTagCount(self.awake) == 0 then return end
    local value = result:get()
    local id = value.Handle
    if type(id) ~= "number" or id < 0 then return end
    local handle = { Handle = id, bPassedFiltersAndWasExecuted = value.bPassedFiltersAndWasExecuted == true }
    local effect = self.reader:GetGameplayEffectFromActiveEffectHandle(handle)
    if valid(effect) and effect:GetAddress() == self.defaults:GetAddress() then self.owned[id] = handle end
end

function Session.new(pawn, privateGate)
    return setmetatable({pawn = pawn, privateGate = privateGate, protected = {}, owned = {}, calls = {},
        armed = {TagName = FName(ARMED)}, combat = {TagName = FName(COMBAT)},
        shadow = {TagName = FName("Ability.Action.Hun.ShachiAbility")},
        awake = {TagName = FName("CharacterState.AbilityState.HeiMoShang.Buff")}}, Session)
end

function Session:beforeArmed(context, slot, armed)
    if current ~= self or not next(self.owned) then return end
    local weapons = context:get()
    if not valid(weapons) or name(slot:get().TagName) ~= "Weapon.Slot.Main" then return end
    local owner = weapons:GetOwner()
    if not valid(owner) or owner:GetAddress() ~= self.pawn:GetAddress()
        or self.privateGate(owner) ~= true then return end
    local asc = owner.AbilitySystemComponent
    if not valid(asc) or asc:GetAddress() ~= self.asc:GetAddress() then return end
    if armed:get() or asc:GetGameplayTagCount(self.shadow) == 0 or asc:GetGameplayTagCount(self.combat) > 0 then
        self.protected = {}
    elseif asc:GetGameplayTagCount(self.armed) > 0 and asc:GetGameplayTagCount(self.awake) > 0 then
        for id in pairs(self.owned) do self.protected[id] = true end
    end
end

function Session:sample()
    if current ~= self or not next(self.owned) then return end
    local pawn, asc = self.pawn, self.asc
    if not valid(pawn) or not valid(asc) or not valid(pawn.AbilitySystemComponent)
        or pawn.AbilitySystemComponent:GetAddress() ~= asc:GetAddress() then return end
    if self.privateGate(pawn) ~= true then self:close(); return end
    if asc:GetGameplayTagCount(self.awake) == 0 then
        self.owned, self.protected = {}, {}
        return
    end
    local shouldClip = asc:GetGameplayTagCount(self.armed) == 0 and asc:GetGameplayTagCount(self.combat) == 0
    if not shouldClip and next(self.protected) then self.protected = {} end
    for id, h in pairs(self.owned) do
        local remaining = self.reader:GetActiveGameplayEffectRemainingDuration(pawn, h)
        if type(remaining) ~= "number" or remaining <= 0 then
            self.owned[id], self.protected[id] = nil, nil
        elseif shouldClip and not self.protected[id] and remaining > CAP and remaining < math.huge then
            self.writer:ModifyActiveEffectStartTime(asc, h, CAP - remaining)
        end
    end
end

local function onFailure(self, failure)
    self.failed = true
    print("[PBZTestArenaNative] 黑魔伤觉醒修正已停用 " .. tostring(failure) .. "\n")
    self:close()
end

function Session:update()
    if self.closed or self.failed then return end
    if not valid(self.pawn) or self.privateGate(self.pawn) ~= true then
        if current == self then self:close() end
        return
    end
    if current == self then
        local asc = self.pawn.AbilitySystemComponent
        if valid(self.component) and valid(self.defaults) and valid(asc) and asc:GetAddress() == self.ascAddress then return end
        self:stop()
    end
    if current then return end
    local class = StaticFindObject(CLASS)
    if not valid(class) then return end -- The game loads this package with the equipped blade.
    local defaults = class:GetCDO()
    if not valid(defaults) or not valid(self.pawn.AbilitySystemComponent) then return end
    local component = stockComponent(defaults)
    if not component then return end
    local reader, writer = StaticFindObject(READER), StaticFindObject(WRITER)
    if not valid(reader) or not valid(writer) or not valid(StaticFindObject(SET_ARMED)) or not valid(StaticFindObject(APPLY))
        or type(LoopInGameThreadWithDelay) ~= "function" or type(CancelDelayedAction) ~= "function" then return end
    self.reader, self.writer, self.defaults = reader, writer, defaults
    self.asc, self.component = self.pawn.AbilitySystemComponent, component
    self.ascAddress = self.asc:GetAddress()
    local function checked(fn, ...)
        local ok, err = pcall(fn, self, ...)
        if not ok then self.failed = true; self.hookFailure = tostring(err) end
    end
    local ok, failure = pcall(function()
        self.pre, self.post = RegisterHook(SET_ARMED, function(context, slot, armed)
            checked(self.beforeArmed, context, slot, armed)
        end)
        assert(self.pre and self.post, "weapon state hook unavailable")
        self.applyPre, self.applyPost = RegisterHook(APPLY, function(context, _, target)
            checked(self.beforeApply, context, target)
        end, function(_, result)
            checked(self.afterApply, result)
        end)
        assert(self.applyPre and self.applyPost, "effect application hook unavailable")
        self.timer = LoopInGameThreadWithDelay(50, function()
            if current ~= self then return true end
            if self.failed then onFailure(self, self.hookFailure); return true end
            local good, err = pcall(self.sample, self)
            if not good then onFailure(self, err); return true end
            return current ~= self
        end)
        assert(self.timer, "game-thread timer unavailable")
        current = self
    end)
    if not ok then onFailure(self, failure) end
end

function Session:stop()
    if current == self then current = nil end
    if self.calls[1] and valid(self.component) then
        self.component.bEnabled = self.calls[1].previous
        self.calls = {}
    end
    if self.timer then CancelDelayedAction(self.timer); self.timer = nil end
    if self.pre and self.post then
        UnregisterHook(SET_ARMED, self.pre, self.post)
        self.pre, self.post = nil, nil
    end
    if self.applyPre and self.applyPost then
        UnregisterHook(APPLY, self.applyPre, self.applyPost)
        self.applyPre, self.applyPost = nil, nil
    end
    self.component, self.defaults, self.asc = nil, nil, nil
    self.protected, self.owned = {}, {}
    return true
end

function Session:close()
    self.closed = true
    self:stop()
    return true
end

return Session
