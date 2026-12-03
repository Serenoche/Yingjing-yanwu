local Special = {}
Special.__index = Special

local PRIVATE = "/Game/PBZArenaLimits/GA_ArenaShortElectric.GA_ArenaShortElectric_C"
local COMMON = "/PBZCombatAsset/Prototypes/Abilities/GA_CommonUtilitiesPassive.GA_CommonUtilitiesPassive_C"
local SIGNAL = PRIVATE .. ":ArenaPoisonPassiveReady"
local PENDING_OR_CDO = 0x08023610
local function valid(o)
    return (type(o)=="userdata" or type(o)=="table") and type(o.IsValid)=="function" and o:IsValid()
end
local function instance(o)
    return valid(o) and type(o.HasAnyFlags)=="function" and not o:HasAnyFlags(PENDING_OR_CDO)
end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function required(path)
    local value=StaticFindObject(path)
    assert(valid(value),"霸体所需接口尚未就绪 "..path)
    return value
end
local function param(value)
    if (type(value)=="userdata" or type(value)=="table") and type(value.type)=="function" then
        local kind=value:type()
        if kind=="RemoteUnrealParam" or kind=="LocalUnrealParam" then return value:get() end
    end
    return value
end
local function hookId(value) return type(value)=="number" and value>=0 and value%1==0 end
local waiting={}
local signalHook

function Special.new(actor,log,onFault)
    return setmetatable({actor=actor,asc=actor.AbilitySystemComponent,log=log or print,onFault=onFault},Special)
end

function Special:removePoison()
    local saved=self.poison
    if saved and instance(saved.ability) and
        (same(saved.ability:GetOuter(),self.asc) or same(saved.ability:GetOuter(),self.actor)) then
        local phases=saved.ability.PoisonInflictionPhases
        local errors={}
        for i,edit in pairs(saved.edits) do
            local ok,why=pcall(function()
                if i>#phases then return end
                local row=param(phases[i])
                if math.abs(row.DecrementRate-edit.applied)<0.0001 then
                    row.DecrementRate=edit.original
                    assert(math.abs(param(phases[i]).DecrementRate-edit.original)<0.0001,"霸体：毒衰减率未恢复")
                end
            end)
            if ok then saved.edits[i]=nil else errors[#errors+1]=tostring(why) end
        end
        assert(#errors==0,table.concat(errors," / "))
    end
    self.poison=nil
end

function Special:applyPoison(ability,cls)
    if not instance(ability) or not valid(cls) or type(ability.IsA)~="function" or not ability:IsA(cls) or
        not same(ability:GetAvatarActorFromActorInfo(),self.actor) or
        not (same(ability:GetOuter(),self.asc) or same(ability:GetOuter(),self.actor)) then return false end
    if self.poison and self.poison.ready and same(self.poison.ability,ability) then return true end
    self:removePoison()
    local phases=ability.PoisonInflictionPhases
    assert(#phases==4,"霸体：毒阶段配置数量有变")
    local plan={}
    for i=2,#phases do
        local row=param(phases[i])
        local original=row.DecrementRate
        assert(type(original)=="number" and original>0 and original<math.huge,"霸体：毒衰减率异常")
        plan[i]={original=original,applied=original*5}
    end
    local saved={ability=ability,edits={}}
    self.poison=saved
    for i=2,#phases do
        local edit=plan[i]
        saved.edits[i]=edit
        param(phases[i]).DecrementRate=edit.applied
        assert(math.abs(param(phases[i]).DecrementRate-edit.applied)<.0001,"霸体：毒衰减率回读失败")
    end
    saved.ready=true
    return true
end

function Special:unwatch()
    local address=self.signalAddress
    if not address or waiting[address]~=self then return end
    waiting[address]=nil
    if not next(waiting) and signalHook then
        local hook=signalHook
        hook.ready=false
        if hookId(hook.pre) or hookId(hook.post) then
            local ok,why=pcall(UnregisterHook,SIGNAL,hookId(hook.pre) and hook.pre or -1,
                hookId(hook.post) and hook.post or -1)
            if not ok then
                waiting[address]=self   -- Keep the last owner until its cleanup retry succeeds.
                error(why,0)
            end
        end
        signalHook=nil
    end
    self.signalAddress,self.commonClass=nil,nil
end

local function deliver(context,passive)
    context=param(context)
    if not instance(context) then return end
    local self=waiting[context:GetAddress()]
    if not self or self.closed or self.fault or not same(context,self.watchInstance) then return end
    local ok,reason=pcall(function()
        if not same(context:GetAvatarActorFromActorInfo(),self.actor) then return end
        local common=valid(self.commonClass) and self.commonClass or required(COMMON)
        assert(self:applyPoison(param(passive),common),"霸体：毒阶段就绪通知缺少本场敌人的被动实例")
        self:unwatch()
    end)
    if not ok then
        self.fault="霸体：迟到的毒阶段设置失败 "..tostring(reason)
        local restored,why=pcall(self.removePoison,self)
        if not restored then self.fault=self.fault.." / "..tostring(why) end
        self.log(self.fault)
        if self.onFault then self.onFault(self.fault) end
    end
end

function Special:poisonOnEntry(library,utils)
    local cls=StaticFindObject(COMMON)
    if valid(cls) then
        local found=utils:FindAbilityByClass(self.asc,cls)
        local id=found and found.Handle
        if type(id)=="number" and id>=0 then
            local primary=library:GetGameplayAbilityFromSpecHandle(self.asc,{Handle=id},{})
            if self:applyPoison(param(primary),cls) then return end
            local specs=self.asc.ActivatableAbilities.Items
            for i=1,#specs do
                local spec=specs[i]
                if spec.Handle.Handle==id then
                    for _,list in ipairs({spec.NonReplicatedInstances,spec.ReplicatedInstances}) do
                        for j=1,#list do if self:applyPoison(param(list[j]),cls) then return end end
                    end
                    break
                end
            end
        end
    end
    -- Some encounter actors grant their stock combat passive after spawning.
    -- The PAK emits this private signal only on that exact grant activating.
    local address=self.watchInstance:GetAddress()
    assert(not waiting[address],"霸体：特殊异常能力已在等待毒被动")
    assert(not signalHook or signalHook.ready,"霸体：毒阶段就绪通知仍在清理")
    self.signalAddress,self.commonClass=address,cls
    waiting[address]=self
    if signalHook then return end
    required(SIGNAL)
    local hook={}
    signalHook=hook
    hook.pre,hook.post=RegisterHook(SIGNAL,function(context,passive)
        if signalHook==hook and hook.ready then deliver(context,passive) end
    end)
    assert(type(hook.pre)=="number" and type(hook.post)=="number" and
        (hookId(hook.pre) or hookId(hook.post)),"霸体：毒阶段就绪通知未注册")
    hook.ready=true
end

local function start(self)
    assert(instance(self.actor) and instance(self.asc),"霸体：敌人能力系统不可用")
    local system=required("/Script/Engine.Default__KismetSystemLibrary")
    local utils=required("/Script/SGameUtils.Default__AbilityUtils")
    local library=required("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
    local cls=system:LoadClassAsset_Blocking(system:Conv_SoftClassPathToSoftClassRef(system:MakeSoftClassPath(PRIVATE)))
    assert(valid(cls) and not cls:HasAnyFlags(0x08023600) and cls:GetFName():ToString()=="GA_ArenaShortElectric_C",
        "霸体：无法载入特殊异常 PAK 能力")
    local prior=utils:FindAbilityByClass(self.asc,cls)
    assert(prior and type(prior.Handle)=="number" and prior.Handle<0,"霸体：目标已有特殊异常能力")
    local granted=self.asc:K2_GiveAbility(cls,1,-1)
    assert(granted and type(granted.Handle)=="number" and granted.Handle>=0,"霸体：特殊异常能力授予失败")
    self.handle={Handle=granted.Handle}
    assert(self.asc:TryActivateAbility(self.handle,false),"霸体：特殊异常能力激活失败")
    self.watchInstance=library:GetGameplayAbilityFromSpecHandle(self.asc,self.handle,{})
    assert(instance(self.watchInstance) and self.watchInstance:IsA(cls) and
        same(self.watchInstance:GetAvatarActorFromActorInfo(),self.actor) and
        library:IsGameplayAbilityActive(self.watchInstance),"霸体：特殊异常能力未绑定到本场目标")
    self:poisonOnEntry(library,utils)
end

function Special:open()
    local ok,reason=pcall(start,self)
    if ok then return end
    local closed,why=pcall(self.close,self)
    if not closed then reason=tostring(reason).." / "..tostring(why) end
    error(reason,0)
end

function Special:close()
    self.closed=true
    local problems={}
    for _,fn in ipairs({self.unwatch,self.removePoison,function(s)
        if s.handle and valid(s.asc) then s.asc:ClearAbility(s.handle) end
        s.handle,s.watchInstance=nil,nil
    end}) do
        local ok,why=pcall(fn,self)
        if not ok then problems[#problems+1]=tostring(why) end
    end
    assert(#problems==0,table.concat(problems," / "))
end

return Special
