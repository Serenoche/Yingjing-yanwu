local Conduct = {}
local Session = {}
Session.__index = Session

local EFFECT = "/Game/PBZArenaLimits/GE_ArenaNoMedicine.GE_ArenaNoMedicine_C"
local LIBRARY = "/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary"
local SYSTEM = "/Script/Engine.Default__KismetSystemLibrary"
local function valid(o)
    return o ~= nil and type(o.IsValid) == "function" and o:IsValid()
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function required(path)
    local o = StaticFindObject(path)
    assert(valid(o), "难度限制所需接口尚未就绪 " .. path)
    return o
end

function Session:owns(actor)
    return same(actor, self.pawn) and same(actor:GetWorld(), self.world)
        and same(actor.AbilitySystemComponent, self.asc)
end

function Session:medicineActive()
    if not self.handle then return false end
    if not valid(self.library) then self.library = required(LIBRARY) end
    if self.library:IsActiveGameplayEffectHandleActive(self.handle) ~= true then return false end
    local owner = self.library:GetAbilitySystemComponentFromActiveGameplayEffectHandle(self.handle)
    assert(same(owner, self.asc), "封药效果所属角色暂不可核对")
    return true
end

function Session:applyMedicine()
    local system = required(SYSTEM)
    local ref = system:Conv_SoftClassPathToSoftClassRef(system:MakeSoftClassPath(EFFECT))
    local cls = system:LoadClassAsset_Blocking(ref)
    assert(valid(cls) and cls:GetFName():ToString() == "GE_ArenaNoMedicine_C"
        and not cls:HasAnyFlags(0x08023600), "无法载入封药 PAK 效果")
    self.library = required(LIBRARY)
    local handle = self.asc:BP_ApplyGameplayEffectToSelf(cls, 1, {})
    assert(handle and type(handle.Handle) == "number" and handle.Handle >= 0, "封药效果应用失败")
    self.handle = {Handle = handle.Handle, bPassedFiltersAndWasExecuted = handle.bPassedFiltersAndWasExecuted == true}
    assert(self:medicineActive(), "封药效果回读失败")
end

function Session:wasDamaged()
    return self.noHit and self.noHit:wasDamaged() or false
end

function Session:close()
    self.closed = true
    local errors = {}
    if self.noHit then
        local ok, why = pcall(self.noHit.close, self.noHit)
        if ok then self.noHit = nil else errors[#errors + 1] = tostring(why) end
    end
    if self.handle then
        local ok, why = pcall(function()
            if self:medicineActive() then
                assert(self.asc:RemoveActiveGameplayEffect(self.handle, -1) == true, "封药效果未能移除")
                assert(not self:medicineActive(), "退场后封药效果仍存在")
            end
            self.handle = nil
        end)
        if not ok then errors[#errors + 1] = tostring(why) end
    end
    assert(#errors == 0, table.concat(errors, " / "))
end

function Conduct.new(pawn, flags, log, isEnemy)
    assert(valid(pawn) and valid(pawn:GetWorld()) and valid(pawn.AbilitySystemComponent), "玩家尚未就绪")
    return setmetatable({ pawn = pawn, world = pawn:GetWorld(), asc = pawn.AbilitySystemComponent,
        flags = flags, log = log or print, isEnemy = isEnemy }, Session)
end

function Session:start()
    if self.flags.noHit then
        self.noHit = require("ArenaNoHit").new(self.pawn, self.log, self.isEnemy)
        self.noHit:start()
    end
    if self.flags.noMedicine then self:applyMedicine() end
end

return Conduct
