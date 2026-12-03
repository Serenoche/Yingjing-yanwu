-- The private player ability emits this event only for a negative modification
-- to BasicAttributeSet.Health in the resolved damage payload.
local NoHit = {}
NoHit.__index = NoHit

local CLASS = "/Game/PBZArenaLimits/GA_ArenaNoHit.GA_ArenaNoHit_C"
local EVENT = CLASS .. ":ArenaDamageTaken"
local PAYLOAD = "/Script/SGameAttributes.DamageTakenPayload"
local SYSTEM = "/Script/Engine.Default__KismetSystemLibrary"
local ABILITIES = "/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary"
local UTILS = "/Script/SGameUtils.Default__AbilityUtils"

local function valid(object)
    return object and object:IsValid()
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function param(value)
    if value and type(value.type) == "function" then
        local kind = value:type()
        if kind == "RemoteUnrealParam" or kind == "LocalUnrealParam" then return value:get() end
    end
    return value
end

local function required(path)
    local obj = StaticFindObject(path)
    assert(valid(obj), "无伤接口暂不可用 " .. path)
    return obj
end

function NoHit.new(pawn, log, isEnemy)
    assert(type(isEnemy) == "function", "无伤需要本场敌人名单")
    return setmetatable({pawn = pawn, asc = pawn.AbilitySystemComponent, world = pawn:GetWorld(),
        log = log, isEnemy = isEnemy}, NoHit)
end

function NoHit:receive(context, incoming)
    local ability = param(context)
    if not same(ability, self.instance) then return end
    local event = param(incoming)
    local payload = event and param(event.OptionalObject)
    if not valid(payload) or not payload:IsA(self.payloadClass) then return end
    if not same(payload:GetTargetActor(), self.pawn) then return end

    local source = payload:GetDamageSourceOwner()
    if not valid(source) or same(source, self.pawn) or not same(source:GetWorld(), self.world) then return end
    if not self.isEnemy(source) then return end
    self.hit = true
    self.log("无伤判负，敌方造成生命损失，来源 " .. source:GetFName():ToString())
end

function NoHit:start()
    local system = required(SYSTEM)
    local ref = system:Conv_SoftClassPathToSoftClassRef(system:MakeSoftClassPath(CLASS))
    local cls = system:LoadClassAsset_Blocking(ref)
    assert(valid(cls) and not cls:HasAnyFlags(0x08023600) and cls:GetFName():ToString() == "GA_ArenaNoHit_C",
        "无法载入无伤 PAK 能力")
    required(EVENT)
    self.payloadClass = required(PAYLOAD)
    required(PAYLOAD .. ":GetDamageSourceOwner")
    local library, utils = required(ABILITIES), required(UTILS)
    local prior = utils:FindAbilityByClass(self.asc, cls)
    assert(prior and type(prior.Handle) == "number" and prior.Handle < 0, "玩家仍持有上场无伤能力")
    self.pre, self.post = RegisterHook(EVENT, function(context, event)
        if self.closed or self.hit or self.fault then return end
        local ok, why = pcall(self.receive, self, context, event)
        if not ok then
            self.fault = "无伤事件读取失败 " .. tostring(why)
            self.log(self.fault)
        end
    end)
    assert(type(self.pre) == "number" and type(self.post) == "number", "无伤 PAK 回调注册失败")
    local spec = self.asc:K2_GiveAbility(cls, 1, -1)
    assert(spec and type(spec.Handle) == "number" and spec.Handle >= 0, "无伤 PAK 能力授予失败")
    self.handle = {Handle = spec.Handle}
    local function instance()
        local obj = library:GetGameplayAbilityFromSpecHandle(self.asc, self.handle, {})
        if valid(obj) and not obj:HasAnyFlags(0x10) and obj:IsA(cls) and library:IsGameplayAbilityActive(obj)
            and same(obj:GetAvatarActorFromActorInfo(), self.pawn) then return obj end
    end
    self.instance = instance()
    if not self.instance then
        assert(self.asc:TryActivateAbility(self.handle, false) == true, "玩家无伤监听能力激活失败")
        self.instance = assert(instance(), "无伤能力未绑定到本场玩家")
    end
    self.log("无伤 PAK 就绪，监听本场玩家所受的敌方生命伤害")
end

function NoHit:wasDamaged()
    assert(not self.fault, self.fault)
    return self.hit == true
end

function NoHit:close()
    self.closed = true
    if self.pre ~= nil then
        UnregisterHook(EVENT, self.pre, self.post)
        self.pre, self.post = nil, nil
    end
    if self.handle and valid(self.asc) then self.asc:ClearAbility(self.handle) end
    self.handle, self.instance = nil, nil
end

return NoHit
