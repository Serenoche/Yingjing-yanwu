local Recovery = {}
Recovery.__index = Recovery
local ROOT = "/Game/PBZDreamRecovery/"
local EXEC = "/SGameExecution/GA/GA_ExecutionAbilityBase.GA_ExecutionAbilityBase_C:Play Execution"
local LISTENER = "BP_PalaceImpactListener"
local HOLD_EFFECT = "GE_PalaceHold"
local TAKEN = ROOT..LISTENER.."."..LISTENER.."_C:PalaceImpact"
local PERFECT = "/PBZDeflectSystem/Abilities/BP_PlayerPerfectDodge_Base.BP_PlayerPerfectDodge_Base_C:Do Perfect Dodge"
local COUNTER = {
    Hun_BieLiCanGou_GEx_01_Montage=true, Hun_BieLiCanGou_A_Pursue_Montage=true,
    Hun_BieLiCanGou_Special_Defence_Attack_01_Montage=true,
}
local function valid(o) return o and type(o.IsValid)=="function" and o:IsValid() end
local function classReady(cls) return valid(cls) and not cls:HasAnyFlags(0x08023600) end
local function address(o) return valid(o) and o:GetAddress() end
local function unwrap(o)
    if o and type(o.get)=="function" then return o:get() end
    return o
end
local function gameFloat(value)
    -- Seeds retain their doubles. GAS stores levels and native timers as floats.
    return (string.unpack("f",string.pack("f",math.min(value,3.4028234663852886e38))))
end
local function log(s) print("[DreamPalaceRecovery] "..s.."\n") end
local function release(owner,key)
    local handle=owner[key]
    if handle and valid(owner.asc) then owner.asc:RemoveActiveGameplayEffect(handle,-1) end
    owner[key]=nil
end
local function stopListener(owner)
    if valid(owner.listener) then
        pcall(function() owner.listener:StopListening() end)
        pcall(function() owner.listener:K2_DestroyComponent(owner.actor) end)
    end
    owner.listener=nil
end
local function bindListener(owner,cls,identity)
    local listener=unwrap(owner.actor:AddComponentByClass(cls,false,identity,false))
    owner.listener=listener
    assert(valid(listener) and address(listener:GetOwner())==address(owner.actor),"浊梦演出监听目标错误")
    listener:ListenForImpact()
    assert(valid(listener.Subscription),"浊梦演出命中订阅失败")
end
function Recovery:load(name)
    local cls=self.classes[name]
    if not classReady(cls) then
        local path=ROOT..name.."."..name.."_C"
        local ref=self.system:Conv_SoftClassPathToSoftClassRef(self.system:MakeSoftClassPath(path))
        cls=self.system:LoadClassAsset_Blocking(ref)
        assert(classReady(cls) and cls:GetFName():ToString()==name.."_C","浊梦回气 PAK 未挂载 "..name)
        self.classes[name]=cls
    end
    return cls
end
function Recovery:apply(owner,key,cls,level)
    local h=owner.asc:BP_ApplyGameplayEffectToSelf(cls,level,{})
    assert(h and type(h.Handle)=="number" and h.Handle>=0,"浊梦回气效果施加失败 GE_Palace"..key)
    local old=owner[key]
    owner[key]={Handle=h.Handle,bPassedFiltersAndWasExecuted=h.bPassedFiltersAndWasExecuted==true}
    if old then owner.asc:RemoveActiveGameplayEffect(old,-1) end
end
function Recovery:grace(owner)
    if owner.delay>0 then self:apply(owner,"Grace",self:load("GE_PalaceGrace"),owner.delay) end
end
local function art(ability)
    if not valid(ability) then return false end
    local tags=ability.AbilityTags.GameplayTags
    for i=1,#tags do
        local s=tags[i].TagName:ToString()
        if s=="Ability.Action.Hun.CombatArt" or s:match("^Ability%.Action%.Hun%.CombatArt%.") then return true end
    end
    return false
end
-- A receipt identifies the affected enemy. Only actors with a live performance are sampled.
function Recovery:performance(actor,ability,route)
    local id=address(actor)
    local owner=self.owners[id]
    if not owner then return end
    if route=="hit" and not (art(ability) and address(ability:GetAvatarActorFromActorInfo())==self.player
        and self.lib:IsGameplayAbilityActive(ability)) then return end
    local montage=self.pawn:GetCurrentMontage()
    local namedCounter=valid(montage) and COUNTER[montage:GetFName():ToString()]
    if route~="execution" and route~="counter" and route~="hit" and not namedCounter then return end
    local playing=valid(ability) and address(ability:GetAvatarActorFromActorInfo())==self.player
        and self.lib:IsGameplayAbilityActive(ability)
    if not playing and not valid(montage) and route~="counter" then return end
    if not owner.Hold then
        local cls = self.classes[HOLD_EFFECT]
        if classReady(cls) then
            self:apply(owner,"Hold",cls,1)
        else
            -- A class collected between attacks can only be reloaded from the combat tick.
            owner.pendingHold = true
        end
    end
    if playing then owner.abilities[ability:GetAddress()]=ability end
    if valid(montage) then owner.clip=montage end
    if route=="counter" or namedCounter then owner.followUntil=self.clock:GetTimeSeconds(self.pawn)+1 end
    self.watching[id]=owner
end
function Recovery:updatePerformance(id,owner,now)
    if not valid(owner.actor) or owner.actor:IsActorBeingDestroyed() then
        self.watching[id]=nil
        return
    end
    local playing=false
    for key,ability in pairs(owner.abilities) do
        if valid(ability) and self.lib:IsGameplayAbilityActive(ability) then playing=true
        else owner.abilities[key]=nil end
    end
    local montage=self.pawn:GetCurrentMontage()
    if valid(montage) and (address(montage)==address(owner.clip)
        or owner.followUntil and now<=owner.followUntil and COUNTER[montage:GetFName():ToString()]) then
        playing=true
        owner.clip=montage
    else owner.clip=nil end
    if playing then
        if owner.followUntil then owner.followUntil=now+1 end
        if not owner.Hold then self:apply(owner,"Hold",self:load(HOLD_EFFECT),1) end
    else
        if owner.Hold or owner.pendingHold then
            self:grace(owner)
            release(owner,"Hold")
            if owner.followUntil then owner.followUntil=now+1 end
        end
        if not owner.followUntil or now>owner.followUntil then
            owner.followUntil=nil
            self.watching[id]=nil
        end
    end
    owner.pendingHold = nil
end
function Recovery:tickPerformances(now)
    for id,owner in pairs(self.watching) do
        local ok,why=pcall(self.updatePerformance,self,id,owner,now)
        if not ok then
            self.watching[id]=nil
            owner.clip,owner.followUntil,owner.abilities=nil,nil,{}
            owner.pendingHold = nil
            pcall(release,owner,"Hold")
            log("演出结束检测异常 "..tostring(why))
        end
    end
end
local function sourceAbility(self,payload)
    local mod=payload.DamageSource
    if mod and not valid(mod) then mod=self.system:Conv_InterfaceToObject(mod) end
    if not valid(mod) or mod:GetClass():GetFName():ToString()~="PBZ_BulletAttackModule" then return end
    local bullet=mod.Bullet
    if bullet and not valid(bullet) then bullet=self.system:Conv_InterfaceToObject(bullet) end
    local a=valid(bullet) and bullet.BulletSourceAbility
    if not valid(a) then a=mod:GetAttackSourceAbility() end
    if valid(a) and address(a:GetAvatarActorFromActorInfo())==self.player then return a end
end
function Recovery:watch(path,callback)
    local ok,why=pcall(self.register,self,path,callback)
    if not ok then
        self.notice="浊梦长演出监听不完整，请查看演武日志"
        log(self.notice.." "..path.." "..tostring(why))
    end
    return ok
end
function Recovery:register(path,callback)
    if not valid(StaticFindObject(path)) then
        local base=path:match("^(.+):")
        self.system:LoadClassAsset_Blocking(self.system:Conv_SoftClassPathToSoftClassRef(self.system:MakeSoftClassPath(base)))
    end
    local pre,post=RegisterHook(path,function(...)
        if self.closed then return end
        local ok,why=pcall(callback,...)
        if not ok and not self.warned[path] then self.warned[path]=true;log(path.." "..tostring(why)) end
    end)
    assert(type(pre)=="number" and type(post)=="number","浊梦演出监听失败 "..path)
    self.hooks[#self.hooks+1]={path,pre,post}
end
function Recovery:close()
    if self.closed then return end
    self.closed=true
    if self.defense and self.defense.performance==self.callback then self.defense.performance=nil end
    for _,h in ipairs(self.hooks) do pcall(UnregisterHook,table.unpack(h)) end
    for _,owner in pairs(self.owners) do
        stopListener(owner)
        for _,key in ipairs({"Rate","Delay","Hold","Grace"}) do
            local ok,why=pcall(release,owner,key)
            if not ok then log("清理 "..key.." "..tostring(why)) end
        end
    end
    self.watching={}
end
function Recovery.start(pawn,targets,special,defense)
    local self=setmetatable({pawn=pawn,player=address(pawn),owners={},watching={},classes={},hooks={},warned={}},Recovery)
    local ok,why=pcall(function()
        self.system=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        self.lib=StaticFindObject("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
        self.clock=StaticFindObject("/Script/Engine.Default__GameplayStatics")
        if #targets > 0 then self:load(HOLD_EFFECT) end
        for _,target in ipairs(targets) do
            local actor=target.actor
            local id=assert(address(actor),"浊梦回气目标失效")
            assert(not self.owners[id] and valid(actor.AbilitySystemComponent) and address(actor:GetWorld())==address(pawn:GetWorld()),"浊梦回气目标归属异常")
            local owner={actor=actor,asc=actor.AbilitySystemComponent,delay=gameFloat(target.delay),abilities={}}
            self.owners[id]=owner
            self:apply(owner,"Delay",self:load("GE_PalaceDelay"),owner.delay)
            self:grace(owner)
            self:apply(owner,"Rate",self:load("GE_PalaceRate"),gameFloat(target.rate))
        end
        if defense then
            self.defense=defense
            self.callback=function(...)
                local ok,issue=pcall(self.performance,self,...)
                if not ok and not self.warned.defense then self.warned.defense=true;log(tostring(issue)) end
            end
            defense.performance=self.callback
        end
        if not (defense and defense.executionPlaysReady) then self:watch(EXEC,function(context)
            local a=context:get()
            if address(a:GetAvatarActorFromActorInfo())~=self.player then return end
            local info=a["Execution Info"]
            if info and info.IsTarget==false and address(unwrap(info.Executor))==self.player then self:performance(unwrap(info.Target),a,"execution") end
        end) end
        if not (defense and defense.counterReady) then self:watch(PERFECT,function(context)
            local a=context:get()
            if address(a:GetAvatarActorFromActorInfo())~=self.player then return end
            local frame=a["Current Frame"]
            if frame then self:performance(unwrap(frame.SourceAvatar),a,"counter") end
        end) end
        if not special then
            local cls=self:load(LISTENER)
            local watching=self:watch(TAKEN,function(context,event)
                local listener=context:get()
                local target=listener:GetOwner()
                local owner=self.owners[address(target)]
                if not owner or address(owner.listener)~=address(listener) then return end
                local p=event:get().OptionalObject
                if valid(p) and address(p:GetTargetActor())==address(target) and address(p:GetDamageSourceOwner())==self.player then
                    self:performance(target,sourceAbility(self,p),"hit")
                end
            end)
            if watching then
                local mathLib=StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
                local identity=mathLib:MakeTransform({X=0,Y=0,Z=0},{Pitch=0,Yaw=0,Roll=0},{X=1,Y=1,Z=1})
                for _,owner in pairs(self.owners) do
                    local bound,err=pcall(bindListener,owner,cls,identity)
                    if not bound then
                        stopListener(owner)
                        self.notice="浊梦长演出监听不完整，请查看演武日志"
                        log(self.notice.." "..tostring(err))
                    end
                end
            end
        end
    end)
    if not ok then self:close();error(why,0) end
    log(("已为 %d 个敌人启用原生回气"):format(#targets))
    return self
end
return Recovery
