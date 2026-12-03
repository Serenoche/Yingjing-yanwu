local Actions = {}
local Session = {}
Session.__index = Session

local DEFLECT = "/PBZDeflectSystem/Abilities/"
local DODGE = DEFLECT .. "BP_PlayerDodge_Base"
local STANCE = DEFLECT .. "BP_StanceAction_Base_Player"
local PASSIVE = DEFLECT .. "BP_PlayerDeflectPassive"
local DODGE_RATE, EPSILON = .05, .001
local CDO = 0x10

local function valid(value)
    return value and type(value.IsValid) == "function" and value:IsValid()
end

local function same(a,b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function finite(value)
    return type(value) == "number" and value > -math.huge and value < math.huge
end

local function required(path)
    local object = StaticFindObject(path)
    assert(valid(object), "未找到 " .. path)
    return object
end

local function classPath(package)
    return package .. "." .. package:match("([^/]+)$") .. "_C"
end

local function ensureClass(package)
    local path = classPath(package)
    if not valid(StaticFindObject(path)) then LoadAsset(path) end
    return required(path)
end

local function name(value)
    return type(value) == "string" and value or value:ToString()
end

function Session:current()
    return not self.closed and valid(self.pawn) and not self.pawn:IsActorBeingDestroyed()
        and same(self.pawn:GetWorld(),self.world) and same(self.pawn.AbilitySystemComponent,self.asc)
end

function Session:owned(ability)
    return valid(ability) and not ability:HasAnyFlags(CDO)
        and same(ability:GetAvatarActorFromActorInfo(),self.pawn)
end

function Session:note(key,message)
    local count = self.observed[key] or 0
    if count >= 3 then return end
    self.observed[key] = count + 1
    self.log(message)
end

function Session:bind(package,event,handler)
    ensureClass(package)
    local path = classPath(package) .. ":" .. event
    required(path)
    local function dispatch(context,...)
        if self:current() then return handler(self,context:get(),...) end
    end
    -- Blueprint functions run this first callback after their body. Returning
    -- nil preserves the game's return value, including a native refusal.
    local before,after = RegisterHook(path,function(context,...)
        if self.closed or self.error then return end
        local ok, result = pcall(dispatch,context,...)
        if ok then return result end
        self.error = path .. " · " .. tostring(result)
        self.log("动作限制失效 · " .. self.error)
        if self.onFault then self.onFault(self.error) end
    end)
    assert(type(before) == "number" and type(after) == "number", "未绑定 " .. path)
    self.hooks[#self.hooks + 1] = {path,before,after}
end

function Session:guard(ability,_,result)
    if not self:owned(ability) then return end
    local tag = name(result:get().DeflectResult.TagName)
    if tag == "Deflect.Result.Perfect" or tag == "Deflect.Result.PerfectCounter" then
        self:note("guard-pass","瞬格 · 放行 " .. tag)
    else
        if tag ~= "None" and tag ~= "" then self:note("guard-block","瞬格 · 拒绝 " .. tag) end
        return false
    end
end

function Session:guardWindow(passive)
    if not self:owned(passive) then return end
    -- Special hold-deflect bullets go through this permission check before their
    -- separate ability can consume the projectile. The stock passive already
    -- adjusts its deadline for equipment, difficulty and rapid repeat presses.
    local deadline = passive["Perfect Window"]
    assert(finite(deadline), "精准格挡窗口不可读")
    if deadline <= 0 then return false end
    local now = self.gameplay:GetTimeSeconds(self.pawn)
    assert(finite(now), "精准格挡窗口不可读")
    if now > deadline then return false end
end

function Session:canDodge(ability,info)
    -- GAS may evaluate CanActivate on a CDO. ActorInfo belongs to the evaluated
    -- grant even in that case. Never alter a class or a different pawn's query.
    local avatar = info:get().AvatarActor
    if avatar and type(avatar.IsValid) ~= "function" and type(avatar.Get) == "function" then
        avatar = avatar:Get()
    end
    if not same(avatar,self.pawn) then return end
    local stats = self.pawn.AttributeSetBase
    local current,maximum = stats.Shachi.CurrentValue,stats.Shachi_Max.CurrentValue
    assert(finite(current) and finite(maximum) and maximum > 0,"玩家杀气不可读")
    local nativeCost = ability["Shaqi Cost"]
    assert(finite(nativeCost), "闪避原版耗气值不可读")
    if current + EPSILON < math.max(maximum*DODGE_RATE,nativeCost) then
        self:note("dodge-empty","燃步 · 杀气不足，闪避未发动")
        return false
    end
end

function Session:close()
    self.closed = true
    local errors = {}
    for i=#self.hooks,1,-1 do
        local ok,reason = pcall(UnregisterHook,table.unpack(self.hooks[i]))
        if ok then table.remove(self.hooks,i) else errors[#errors+1] = tostring(reason) end
    end
    assert(#errors == 0,table.concat(errors," / "))
end

function Actions.new(pawn,flags,log,onFault)
    return setmetatable({pawn=pawn,world=pawn:GetWorld(),asc=pawn.AbilitySystemComponent,
        flags=flags,log=log or print,onFault=onFault,hooks={},observed={}},Session)
end

function Session:start()
    assert(self:current(),"动作限制未找到本场玩家")
    if self.flags.perfectGuard then
        self.gameplay = required("/Script/Engine.Default__GameplayStatics")
        self:bind(STANCE,"Try Get Result Data",self.guard)
        self:bind(PASSIVE,"Can Activate Ability On Frame",self.guardWindow)
    end
    if self.flags.dodgeCost then
        self:bind(DODGE,"K2_CanActivateAbility",self.canDodge)
    end
end

return Actions
