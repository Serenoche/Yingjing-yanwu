-- One grant per selected actor. The game owns rates, cooldowns and GE durations.
local Effects = {}
Effects.__index = Effects
local SYSTEM = "/Script/Engine.Default__KismetSystemLibrary"
local LIB = "/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary"
local UTILS = "/Script/SGameUtils.Default__AbilityUtils"
local ROOT = "/Game/PBZArenaLimits/"
local function valid(obj) return obj and obj:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress() == b:GetAddress() end
local function required(path)
    local obj = StaticFindObject(path)
    assert(valid(obj), "原生难度接口暂不可用 " .. path)
    return obj
end

function Effects.new(pawn,flags,log,onFault)
    return setmetatable({pawn=pawn, world=pawn:GetWorld(), flags=flags, log=log, onFault=onFault, classes={}, enemies={}}, Effects)
end

function Effects:load(name)
    if not self.classes[name] then
        local path = ROOT .. name .. "." .. name .. "_C"
        local ref = self.system:Conv_SoftClassPathToSoftClassRef(self.system:MakeSoftClassPath(path))
        local cls = self.system:LoadClassAsset_Blocking(ref)
        assert(valid(cls) and not cls:HasAnyFlags(0x08023600) and cls:GetFName():ToString() == name .. "_C",
            "缺少难度 PAK 资源 " .. name)
        self.classes[name] = cls
    end
    return self.classes[name]
end

function Effects:owner(actor)
    assert(valid(actor) and same(actor:GetWorld(),self.world) and valid(actor.AbilitySystemComponent),
        "难度效果目标尚未就绪")
    return {actor=actor, asc=actor.AbilitySystemComponent, grants={}}
end

function Effects:apply(owner,name)
    local h = owner.asc:BP_ApplyGameplayEffectToSelf(self:load(name),1,{})
    assert(h and type(h.Handle) == "number" and h.Handle >= 0, "难度 PAK 效果施加失败 " .. name)
    local handle = {Handle=h.Handle, bPassedFiltersAndWasExecuted=h.bPassedFiltersAndWasExecuted == true}
    owner.grants[#owner.grants+1] = {effect=handle}
    assert(self.lib:IsActiveGameplayEffectHandleActive(handle)
        and same(self.lib:GetAbilitySystemComponentFromActiveGameplayEffectHandle(handle),owner.asc),
        "难度 PAK 效果归属回读失败 " .. name)
end

function Effects:grant(owner,name)
    local cls = self:load(name)
    self.utils = self.utils or required(UTILS)
    local prior = self.utils:FindAbilityByClass(owner.asc,cls)
    assert(prior and type(prior.Handle) == "number" and prior.Handle < 0, "目标已有同名难度能力 " .. name)
    local h = owner.asc:K2_GiveAbility(cls,1,-1)
    assert(h and type(h.Handle) == "number" and h.Handle >= 0, "难度 PAK 能力授予失败 " .. name)
    local handle = {Handle=h.Handle}
    owner.grants[#owner.grants+1] = {ability=handle}
    local function active()
        local ability = self.lib:GetGameplayAbilityFromSpecHandle(owner.asc,handle,{})
        return valid(ability) and not ability:HasAnyFlags(0x10) and ability:IsA(cls)
            and self.lib:IsGameplayAbilityActive(ability) and same(ability:GetAvatarActorFromActorInfo(),owner.actor)
    end
    if not active() then
        assert(owner.asc:TryActivateAbility(handle,false) and active(), "难度 PAK 能力启动失败 " .. name)
    end
end

function Effects:release(owner)
    if not owner then return end
    local errors = {}
    for i=#owner.grants,1,-1 do
        local entry = owner.grants[i]
        local ok, why = pcall(function()
            if entry.effect and self.lib:IsActiveGameplayEffectHandleActive(entry.effect) then
                local actual = self.lib:GetAbilitySystemComponentFromActiveGameplayEffectHandle(entry.effect)
                assert(same(actual,owner.asc), "难度效果归属暂不可核对")
                actual:RemoveActiveGameplayEffect(entry.effect,-1)
                assert(not self.lib:IsActiveGameplayEffectHandleActive(entry.effect), "难度效果未能移除")
            elseif entry.ability and valid(owner.asc) then
                owner.asc:ClearAbility(entry.ability)
            elseif entry.restore then
                entry.restore()
            end
        end)
        if ok then table.remove(owner.grants,i) else errors[#errors+1] = tostring(why) end
    end
    assert(#errors == 0,table.concat(errors," / "))
end

function Effects:start()
    self.system, self.lib = required(SYSTEM), required(LIB)
    self.player = self:owner(self.pawn)
    if self.flags.noRegen then
        self:apply(self.player,"GE_ArenaNoRegen")   -- Stock natural-regeneration block tag from the tested PAK.
        self:apply(self.player,"GE_ArenaNoRegenR3") -- GAS maintains the rate override through loadout changes.
    end
    if self.flags.perfectDodge then self:apply(self.player,"GE_ArenaPerfectDodgeR3") end
    if self.flags.dodgeCost then self:grant(self.player,"GA_ArenaDodgeCostR3") end
    if self.flags.attackCost then self:grant(self.player,"GA_ArenaLightCostR3") end
    if self.flags.enemyRegen then self:load("GE_ArenaEnemyRegenR3") end
    if self.flags.shortStatus then self:load("GE_ArenaShortStatusR3") end
end

function Effects:setEnemies(actors)
    if not (self.flags.enemyRegen or self.flags.shortStatus) then return end
    local live = {}
    for _,actor in ipairs(actors) do
        if valid(actor) and not actor:IsActorBeingDestroyed() and not same(actor,self.pawn) then
            assert(same(actor:GetWorld(),self.world), "难度效果目标场景已变更")
            local id = actor:GetAddress()
            live[id] = true
            local owner = self.enemies[id]
            if owner and (not owner.ready or not same(owner.asc,actor.AbilitySystemComponent)) then
                self:release(owner)
                owner = nil
            end
            if not owner then
                owner = self:owner(actor)
                self.enemies[id] = owner
                if self.flags.enemyRegen then self:apply(owner,"GE_ArenaEnemyRegenR3") end
                if self.flags.shortStatus then
                    self:apply(owner,"GE_ArenaShortStatusR3")
                    local special = require("ArenaStatusSpecial").new(actor,self.log,self.onFault)
                    owner.grants[#owner.grants+1] = {restore=function() special:close() end}
                    special:open()
                end
                owner.ready = true
            end
        end
    end
    for id,owner in pairs(self.enemies) do
        if not live[id] then self:release(owner); self.enemies[id] = nil end
    end
end

function Effects:close()
    local errors = {}
    for id,owner in pairs(self.enemies) do
        local ok, why = pcall(self.release,self,owner)
        if ok then self.enemies[id] = nil else errors[#errors+1] = tostring(why) end
    end
    local ok, why = pcall(self.release,self,self.player)
    if not ok then errors[#errors+1] = tostring(why) end
    assert(#errors == 0,table.concat(errors," / "))
end

return Effects
