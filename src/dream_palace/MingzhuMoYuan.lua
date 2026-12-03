local MoYuan = {}
local Fight = {}
Fight.__index = Fight

local ROOT = "/PBZCombatAsset/ActorData/Mobs/067_MoTian/"
local function assetPath(folder, name, class)
    return ROOT .. folder .. "/" .. name .. "." .. name .. (class and "_C" or "")
end
local PURSUIT = assetPath("Ability", "GA_MoTian_Skill_12", true)
local HEAL = assetPath("Montage", "MoYuan_Skill_13_Montage")
local HEAL_CLASS = "GA_Mingzhu_MoYuan_ChargedHeal_R9"
local HEAL_GRANT = "GE_Mingzhu_MoYuan_HealGrant_R9"
local MAX_HEAL_GRANTS = 3
local HEAL_FRAME = 1.0433882
local MAX_HEAL_STARTS = 3
local COMMON = "/PBZCombatAsset/Prototypes/Abilities/GA_CommonUtilitiesPassive.GA_CommonUtilitiesPassive_C:OnTaken"
local FIELDS = { GeneralDamage=true, TrueDamage=true, AngerDamage=true, PoiseDamage=true }
local ART = "Ability.Action.Hun.CombatArt"
local P2 = "CharacterState.AbilityState.MoYuan.P2"
-- Registered leaf checked by the private Guard asset's TargetTagRequirements.
local OPENING_TAG = "BuyShop.Test"
local OPENING_SECONDS = 4
local BREAK = "CharacterState.Stand.Break"
local PENDING = 0x08023600
local RECOVERY_DELAY = require("MingzhuConfig").recoveryDelay
local function valid(v)
    return v and type(v.IsValid) == "function" and v:IsValid()
end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function log(s) print("[MingzhuMoYuan] " .. s .. "\n") end
local function tag(s) return {TagName=FName(s)} end
local function has(actor,t) return actor.AbilitySystemComponent:GetGameplayTagCount(t)>0 end
local function object(path)
    local o=StaticFindObject(path)
    if not valid(o) or o:HasAnyFlags(PENDING) then
        LoadAsset((path:gsub("_C$", "")))
        o=StaticFindObject(path)
    end
    assert(valid(o) and not o:HasAnyFlags(PENDING), "资源未就绪 " .. path)
    return o
end
local function set(actor, field, value)
    require("PracticeMode").setAttributeValue(actor,field,value)
end
local function clip(actor)
    local value=actor:GetCurrentMontage()
    if valid(value) then return value end
end
local function loadPrivateClass(system,name)
    local path="/Game/Mods/PBZMingzhu/"..name.."."..name.."_C"
    local ref=system:Conv_SoftClassPathToSoftClassRef(system:MakeSoftClassPath(path))
    local cls=system:LoadClassAsset_Blocking(ref)
    assert(valid(cls) and not cls:HasAnyFlags(PENDING) and cls:GetFName():ToString()==name.."_C",
        "冥主 PAK 资源未载入 "..name)
    return cls
end
local function specId(handle)
    return handle and handle.Handle
end
local function applyEffect(boss,cls)
    local handle=boss.AbilitySystemComponent:BP_ApplyGameplayEffectToSelf(cls,1,{})
    local id=specId(handle)
    if type(id)~="number" or id<0 then
        error(("引擎未授予效果 %s，句柄=%s"):format(cls:GetFName():ToString(),tostring(id)))
    end
    return {Handle=id,bPassedFiltersAndWasExecuted=handle.bPassedFiltersAndWasExecuted==true}
end
function Fight:releaseEffect(handle)
    if not handle then return end
    local owner=self.library:GetAbilitySystemComponentFromActiveGameplayEffectHandle(handle)
    if same(owner,self.boss.AbilitySystemComponent) and self.library:IsActiveGameplayEffectHandleActive(handle) then
        owner:RemoveActiveGameplayEffect(handle,-1)
    end
end
function Fight:closeOpening(now)
    if not self.openUntil then return end
    local ok,why=pcall(function()
        if has(self.boss,self.openingTag) then
            assert(self.tagLibrary:RemoveLooseGameplayTag(self.boss,self.openingTag,false),"破绽标记移除失败")
        end
    end)
    if ok then
        self.openUntil=nil
        self.filterNotice=nil
        log("破绽关闭")
    else
        if now then self.openUntil=now+1 end
        self.filterNotice="魔渊破绽标记清理异常，请查看演武日志"
        log(self.filterNotice.." "..tostring(why))
    end
end
function Fight:clearGuard()
    self:closeOpening()
    local ok,why=pcall(self.releaseEffect,self,self.filter)
    if ok then self.filter=nil else log("清理冥主 PAK 减伤 "..tostring(why)) end
end
function Fight:openGuard(now)
    if not self.filter then return end
    if not self.openUntil then
        local ok,added=pcall(function() return self.tagLibrary:AddLooseGameplayTag(self.boss,self.openingTag,false) end)
        if not ok or not added then
            self.filterNotice="本次魔渊破绽标记未添加，请查看演武日志"
            log(self.filterNotice.." "..tostring(added))
            return
        end
    end
    self.openUntil=now+OPENING_SECONDS
    self.filterNotice=nil
    log(("精准拆招，破绽截止游戏时间 %.3f"):format(self.openUntil))
end
function Fight:pressure(ability,route)
    if self.recovery then self.recovery:performance(self.boss,ability,route) end
end
function Fight:defense(kind,now,color,route,ability)
    if self.closed then return end
    -- Evade and the native "Do Perfect Dodge" counter have separate receipts.
    local preciseCounter = (color=="red" or color=="blue") and route=="counter" and kind=="dodge"
    local precise=preciseCounter or (color=="red" and kind=="dodge" and route=="evade")
        or (color=="blue" and kind=="guard" and route=="guard")
    if precise and not self.phase2 and not has(self.boss,self.phaseTag) then
        self:openGuard(now)
    end
    -- Counter and execution starts are routed to their actual target by the shared observer.
    if route~="counter" and route~="execution" then self:pressure(ability,route) end
end
local function positiveImpact(payload)
    local data=payload:GetDamageData()
    local found=false
    local function check(k,v)
        if type(v)~="number" or v<=0 then return end
        local name=type(k)=="string" and k or k.TagName:ToString()
        local group=name:match("^Damage%.Damage%.Target%.([%w]+)")
        if FIELDS[group] or group=="TrueShachiDamage" then found=true end
    end
    if type(data.ForEach)=="function" then
        data:ForEach(function(key, amount) check(key:get(), amount:get()) end)
    else for k,v in pairs(data) do check(k,v) end end
    return found
end
function Fight:sourceAbility(payload)
    local mod=payload.DamageSource
    if not valid(mod) then mod=self.system:Conv_InterfaceToObject(mod) end
    if not valid(mod) or mod:GetClass():GetFName():ToString()~="PBZ_BulletAttackModule" then return end
    local bullet=mod.Bullet
    if bullet and not valid(bullet) then bullet=self.system:Conv_InterfaceToObject(bullet) end
    local ability=valid(bullet) and bullet.BulletSourceAbility or nil
    if not valid(ability) then ability=mod:GetAttackSourceAbility() end
    if valid(ability) and same(ability:GetAvatarActorFromActorInfo(),self.pawn) then return ability end
end
local function combatArt(ability)
    if not valid(ability) then return false end
    local entries=ability.AbilityTags.GameplayTags
    for i=1,#entries do
        local s=entries[i].TagName:ToString()
        if s==ART or s:sub(1,#ART+1)==ART.."." then return true end
    end
    return false
end
function Fight:taken(receiver,event)
    if not valid(receiver) or receiver:GetAddress()~=self.receiverAddress then return end
    local payload=event.OptionalObject
    if not valid(payload) or not same(payload:GetTargetActor(),self.boss)
        or not same(payload:GetDamageSourceOwner(),self.pawn) or not positiveImpact(payload) then return end
    local ability=self:sourceAbility(payload)
    local cast=self.healing
    if cast and not cast.committed and not cast.interrupted and not cast.lost and combatArt(ability) then
        local anim=self.boss.Mesh:GetAnimInstance()
        local position=anim:Montage_IsActive(self.healClip) and anim:Montage_GetPosition(self.healClip)
        if (position and position<HEAL_FRAME) or (not position and not cast.started) then
            cast.interrupted=true
            self.healUsed=true
            log(("玩家绝技命中打断蓄力，招式=%s，动作位置=%.3f，本场不再回血"):format(
                ability:GetClass():GetFName():ToString(),position or cast.position or 0))
        end
    end
    local ok,why=pcall(self.pressure,self,ability,"hit")
    if not ok then log("魔渊演出识别异常 "..tostring(why)) end
end
function Fight:healInstance()
    local asc=self.boss.AbilitySystemComponent
    local function matches(instance)
        return valid(instance) and same(instance:GetClass(),self.healClass)
            and not instance:HasAnyFlags(0x10) and self.library:IsGameplayAbilityActive(instance)
            and same(instance:GetAvatarActorFromActorInfo(),self.boss)
    end
    local primary=self.library:GetGameplayAbilityFromSpecHandle(asc,self.healHandle,{})
    if matches(primary) then return primary end
    -- GetPrimaryInstance may return the CDO for a per-execution ability.
    local specs=asc.ActivatableAbilities.Items
    for i=1,#specs do
        local spec=specs[i]
        if spec.Handle.Handle==self.healHandle.Handle then
            for _,instances in ipairs({spec.NonReplicatedInstances,spec.ReplicatedInstances}) do
                for j=1,#instances do
                    local instance=instances[j]
                    if matches(instance) then return instance end
                end
            end
            break
        end
    end
end
function Fight:endHeal(now)
    local cast=self.healing
    if not cast then return end
    local instance=self:healInstance()
    -- GAS can acknowledge activation before the instance appears on the spec.
    if now and not instance and not cast.instance and now-cast.requested<1.5 then return end
    if instance and not cast.cancelSent then
        instance:K2_CancelAbility()
        cast.cancelSent=true
    end
    if not instance or not self.library:IsGameplayAbilityActive(instance) then
        self.healing=nil
    end
end
local function findInGrantedSpecs(asc,cls)
    local specs=asc.ActivatableAbilities.Items
    for i=1,#specs do
        local spec=specs[i]
        local id=specId(spec.Handle)
        local ability=spec.Ability
        if type(id)=="number" and id>=0 and valid(ability) and same(ability:GetClass(),cls) then return id end
    end
end
function Fight:registeredHeal(asc,cls)
    local id=specId(self.utils:FindAbilityByClass(asc,cls))
    if type(id)=="number" and id>=0 then return id end
    -- The spec array also includes inactive abilities awaiting their first use.
    if not self.specListUnavailable then
        local readable,found=pcall(findInGrantedSpecs,asc,cls)
        if readable and found then return found end
        self.specListUnavailable=not readable
    end
    return id
end
function Fight:bindHeal()
    local cls=loadPrivateClass(self.system,HEAL_CLASS)
    local asc=self.boss.AbilitySystemComponent
    local id=self:registeredHeal(asc,cls)
    assert(type(id)=="number","查询魔渊的蓄力技能列表失败")
    local route=self.healGrantEffect and "原生授予效果" or "已有技能"
    if id<0 then
        if self.healHandle then
            -- A previously confirmed spec was removed during the fight.
            self:releaseEffect(self.healGrantEffect)
            self.healGrantEffect,self.healGrant,self.healHandle=nil,nil,nil
        end
        route="直接授予"
        local granted=self.healGrant and self.healGrant.Handle
        if not granted and not self.healGrantEffect then
            granted=specId(asc:K2_GiveAbility(cls,1,-1))
            if type(granted)=="number" and granted>=0 then self.healGrant={Handle=granted} end
        end
        id=self:registeredHeal(asc,cls)
        if type(id)=="number" and id>=0 and not self.healGrant and not self.healGrantEffect then
            self.healGrant={Handle=id}
        end
        if type(id)=="number" and id<0 and not self.healGrant and not self.healGrantEffect then
            log(("直接授予返回 %s、回查 %d，改用原生授予效果"):format(tostring(granted),id))
            self.healGrantEffect=applyEffect(self.boss,loadPrivateClass(self.system,HEAL_GRANT))
            id=self:registeredHeal(asc,cls)
        end
        if self.healGrantEffect then route="原生授予效果" end
        if type(id)~="number" or id<0 then
            local ok,authority=pcall(function() return self.boss:HasAuthority() end)
            error(("技能未登记：直接授予=%s，效果=%s，回查=%s，角色权限=%s"):format(
                tostring(granted),tostring(specId(self.healGrantEffect)),tostring(id),ok and tostring(authority) or "未知"))
        end
    end
    self.healClass,self.healHandle=cls,{Handle=id}
    log(("专属蓄力技能已在魔渊身上就绪，%s，句柄=%d"):format(route,id))
end
function Fight:prepareHeal()
    local ok,why=pcall(self.bindHeal,self)
    if ok then self.healGrantAttempts=0; return true end
    self.healGrantAttempts=(self.healGrantAttempts or 0)+1
    log(("蓄力技能登记第%d次失败，%s"):format(self.healGrantAttempts,tostring(why)))
    if self.healGrantAttempts>=MAX_HEAL_GRANTS then
        self.healUnavailable=true
        self.healNotice="魔渊蓄力技能登记失败，请查看演武日志"
    end
    return false
end
function Fight:beginHeal(now)
    self.nextHealTry=now+.5
    local asc=self.boss.AbilitySystemComponent
    local registered=self.healHandle and valid(self.healClass)
        and self:registeredHeal(asc,self.healClass)==self.healHandle.Handle
    if not registered and not self:prepareHeal() then return end
    if asc:TryActivateAbility(self.healHandle,false) then
        self.healStarts=(self.healStarts or 0)+1
        self.healing={requested=now}
        log(("专属蓄力技能已启动，第%d次，等待原生动作"):format(self.healStarts))
    elseif not self.healWaitLogged then
        self.healWaitLogged=true
        log("原生动作暂未接受蓄力，将在下一个可出招窗口重试")
    end
end
function Fight:updateHeal(now)
    local cast=self.healing
    if cast.interrupted or cast.lost then self:endHeal(now); return end
    local instance=cast.instance
    if not instance then
        instance=self:healInstance()
        cast.instance=instance
    end
    local anim=self.boss.Mesh:GetAnimInstance()
    local playing=valid(anim) and anim:Montage_IsActive(self.healClip)
    local active=valid(instance) and self.library:IsGameplayAbilityActive(instance)
    if active and now-cast.requested<12 then
        if playing then
            if not cast.started then
                cast.started=true
                log("原生蓄力动作已播放，可用绝技命中打断")
            end
            cast.position=anim:Montage_GetPosition(self.healClip)
            if not cast.committed and cast.position>=HEAL_FRAME then
                cast.committed,self.healUsed=true,true
                local a=self.boss.AttributeSetBase
                local before,maximum=a.Health.CurrentValue,a.Health_Max.CurrentValue
                local amount=math.max(0,math.min(maximum*.15,maximum-before))
                if amount>0 then set(self.boss,"Health",a.Health.BaseValue+amount) end
                log(("蓄力释放，生命 %.1f → %.1f / %.1f"):format(before,a.Health.CurrentValue,maximum))
            end
            return
        elseif cast.committed then
            cast.recoveryEnd=cast.recoveryEnd or now+.5
            if now<cast.recoveryEnd then return end
        end
    end
    if not cast.started and now-cast.requested<1.5 then return end
    if not cast.committed then
        cast.lost=true
        local current=clip(self.boss)
        local other=current and current:GetFName():ToString() or "无"
        self.nextHealTry=now+1
        self.healUnavailable=self.healStarts>=MAX_HEAL_STARTS
        local outcome=self.healUnavailable and "已达到本场补放上限" or "等待收招后补放"
        log(("原生蓄力提前结束，动作位置=%.3f，当前动作=%s，实例活跃=%s，%s"):format(
            cast.position or 0,other,tostring(active==true),outcome))
    end
    self:endHeal()
end

function Fight:driveHeal(now)
    local ok,why=pcall(function()
        if not self.healing then self:beginHeal(now) end
        if self.healing then self:updateHeal(now) end
    end)
    if not ok then
        self.healUsed=true
        self.healNotice="魔渊蓄力技能异常，请查看演武日志"
        log(self.healNotice.." "..tostring(why))
        local cleared,issue=pcall(self.endHeal,self)
        if not cleared then log("终止蓄力 "..tostring(issue)) end
        self.healing=nil
    end
end
function Fight:phaseTwo(now,health,maxHealth)
    local playerBroken=has(self.pawn,self.breakTag)
    if not playerBroken then self.pursuits=0 end
    if self.healing then self:driveHeal(now); return end
    local wantsHeal=not self.healUsed and not self.healUnavailable and health<=.35*maxHealth
    if wantsHeal and not self.healThresholdLogged then
        self.healThresholdLogged=true
        log(("二阶段已到蓄力血线，生命 %.1f / %.1f，等待可出招窗口"):format(health,maxHealth))
    end
    if has(self.boss,self.breakTag) then return end
    if not wantsHeal and (not playerBroken or self.pursuits>=2) then return end
    if has(self.boss,self.startTag) or has(self.boss,self.actTag) then
        if not has(self.boss,self.comboTag) and not has(self.boss,self.cancelTag) then return end
    end
    if wantsHeal and now>=(self.nextHealTry or 0)
        and (not self.healStarts or has(self.boss,self.cancelTag) or not clip(self.boss)) then
        self:driveHeal(now)
        if self.healing then return end
    end
    if not playerBroken or self.pursuits>=2 or now<(self.tryAt or 0) then return end
    self.tryAt=now+.35
    local asc=self.boss.AbilitySystemComponent
    local handle=self.utils:FindAbilityByClass(asc,self.pursuitClass)
    local activated
    if handle and type(handle.Handle)=="number" and handle.Handle>=0 then
        activated=asc:TryActivateAbility({Handle=handle.Handle},false)
    else
        local granted=asc:K2_GiveAbilityAndActivateOnce(self.pursuitClass,1,-1)
        activated=granted and granted.Handle>=0
    end
    if activated then
        self.pursuits=self.pursuits+1
        log(("原生破气追击已启动，第%d次"):format(self.pursuits))
    end
end
function Fight:tick(now)
    if self.tickDisabled and not self.openUntil then return end
    if not now then return end
    if not valid(self.boss) or self.boss:IsActorBeingDestroyed() or not self.boss:IsAlive()
        or not valid(self.pawn) then return end
    if self.openUntil and now>=self.openUntil then self:closeOpening(now) end
    if not self.phase2 and has(self.boss,self.phaseTag) then
        self.phase2=true
        self.filterNotice=nil
        self:clearGuard()
        log("进入原版二阶段")
    end
    if self.tickDisabled then return end
    if self.phase2 and not self.phaseActionsDisabled then
        local stats=self.boss.AttributeSetBase
        self:phaseTwo(now,stats.Health.CurrentValue,stats.Health_Max.CurrentValue)
    end
end
function Fight:tickIssue(why)
    -- A fault in a scripted mechanic must not remove the independent PAK effects.
    if self.phase2 then
        self.tickDisabled=self.phaseActionsDisabled
        self.phaseActionsDisabled=true
        self.notice="魔渊二阶段行动异常，请查看演武日志"
        local ok,err=pcall(self.endHeal,self)
        if not ok then log("恢复二阶段行动 "..tostring(err)) end
    else
        self.tickDisabled=true
        self.notice="魔渊行动异常，请查看演武日志"
    end
    log(self.notice.." "..tostring(why))
end
function Fight:close()
    if self.closed then return end
    self.closed=true
    if self.hook then pcall(UnregisterHook,COMMON,table.unpack(self.hook)); self.hook=nil end
    if valid(self.boss) and not self.boss:IsActorBeingDestroyed() then
        for _,fn in ipairs({function() self:endHeal() end,function()
                    if self.healGrant then self.boss.AbilitySystemComponent:ClearAbility(self.healGrant) end
                end,function() self:releaseEffect(self.healGrantEffect) end,function() self:clearGuard() end,
                function()
                    if self.receiverGrant then self.boss.AbilitySystemComponent:ClearAbility(self.receiverGrant) end
                end}) do
            local ok,why=pcall(fn); if not ok then log("清理 " .. tostring(why)) end
        end
    end
end
function Fight:missedHits(why)
    if self.hitError then return end
    self.hitError,self.healUsed=true,true
    if self.healing and not self.healing.committed then self.healing.interrupted=true end
    self.notice="魔渊命中回执异常，本场停用蓄力回血"
    log("命中回执异常，保留减伤、压制和追击 " .. tostring(why))
end
function Fight:watchHits()
    local passive=object(COMMON:match("^(.+):OnTaken$"))
    local asc=self.boss.AbilitySystemComponent
    local spec=self.utils:FindAbilityByClass(asc,passive)
    assert(spec and type(spec.Handle)=="number","命中回执技能查询失败")
    if spec.Handle<0 then
        spec=asc:K2_GiveAbility(passive,1,-1)
        assert(spec and spec.Handle>=0,"命中回执技能未授予")
        self.receiverGrant={Handle=spec.Handle}
    end
    local handle={Handle=spec.Handle}
    local receiver=self.library:GetGameplayAbilityFromSpecHandle(asc,handle,{})
    if not valid(receiver) or not self.library:IsGameplayAbilityActive(receiver) then
        assert(asc:TryActivateAbility(handle,false),"命中回执技能未启动")
        receiver=self.library:GetGameplayAbilityFromSpecHandle(asc,handle,{})
    end
    assert(valid(receiver) and same(receiver:GetAvatarActorFromActorInfo(),self.boss),"命中回执技能属于其他单位")
    self.receiverAddress=receiver:GetAddress()
    assert(valid(StaticFindObject(COMMON)),"未找到原生命中回执")
    local pre,post=RegisterHook(COMMON,function(context,event)
        if self.closed or self.hitError then return end
        local good,err=pcall(function() self:taken(context:get(),event:get()) end)
        if not good then self:missedHits(err) end
    end)
    assert(type(pre)=="number" and type(post)=="number","命中回执注册失败")
    self.hook={pre,post}
end
function MoYuan.start(pawn,stage,actors)
    if #stage.members~=1 or stage.members[1].id~="BP_Monster_MoTian" then return end
    local boss=actors[1]
    local self=setmetatable({boss=boss,pawn=pawn,pursuits=0},Fight)
    local ok,why=pcall(function()
        assert(valid(boss) and valid(pawn) and same(boss:GetWorld(),pawn:GetWorld()),"角色场景不匹配")
        self.gameplay=object("/Script/Engine.Default__GameplayStatics")
        self.system=object("/Script/Engine.Default__KismetSystemLibrary")
        self.library=object("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
        self.utils=object("/Script/SGameUtils.Default__AbilityUtils")
        self.phaseTag,self.breakTag=tag(P2),tag(BREAK)
        self.startTag,self.actTag=tag("CharacterState.Action.Phase.Start"),tag("CharacterState.Action.Phase.Act")
        self.comboTag,self.cancelTag=tag("CharacterState.Action.Phase.Combo"),tag("CharacterState.Action.Phase.Cancel")
        self.pursuitClass,self.healClip=object(PURSUIT),object(HEAL)
    end)
    if not ok then self:close(); log("本场强化未能启用 " .. tostring(why)); return end
    local armed,problem=pcall(function()
        self.tagLibrary=object("/Script/ProjectPBZ.Default__PBZAbilityBlueprintLibrary")
        self.openingTag=tag(OPENING_TAG)
        local guard=loadPrivateClass(self.system,"GE_Mingzhu_MoYuan_Guard_R6")
        self.filter=applyEffect(boss,guard)
        log(("常驻减伤已授予，魔渊=%s 句柄=%d"):format(tostring(boss:GetAddress()),self.filter.Handle))
    end)
    if not armed then
        self.filterNotice="魔渊 PAK 减伤未启用，请查看演武日志"
        log(self.filterNotice.." "..tostring(problem))
    end
    local watching,issue=pcall(self.watchHits,self)
    if watching then self:prepareHeal() else self:missedHits(issue) end
    log(("25层强化启用，PAK减伤=%s，脱压回气延迟=%d秒"):format(armed and "0.60" or "未启用",RECOVERY_DELAY))
    return self
end
return MoYuan
