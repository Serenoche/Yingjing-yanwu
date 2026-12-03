-- Run using Lua 5.4 with the assembled checkpoint Scripts folder in package.path.
local serial = 0
local function obj(values)
    serial=serial+1
    local x=values or {}
    x.id=serial
    function x:IsValid() return true end
    function x:GetAddress() return self.id end
    function x:HasAnyFlags() return false end
    return x
end
function FName(s) return {ToString=function() return s end} end
-- Exercise Lua's userdata dispatch, as UE4SS does for mapped struct members.
-- A closed temporary file supplies per-object userdata without a native addon.
local function typedUserdata(methods)
    local value = assert(io.tmpfile())
    value:close()
    return debug.setmetatable(value, methods)
end
local function mappedStruct(class, fields)
    local function missing(key)
        local unrealName = key:sub(1, 1):upper() .. key:sub(2)
        error(("[handle_unreal_property_value]: Was unable to retrieve property '%s' mapped to 'ScriptStruct %s'")
            :format(unrealName, class))
    end
    return typedUserdata({
        __index = function(_, key)
            if key == "type" then return function() return "UScriptStruct" end end
            if key == "IsValid" then return function() return true end end
            if fields[key] == nil then missing(key) end
            return fields[key]
        end,
        __newindex = function(_, key, value)
            if fields[key] == nil then missing(key) end
            fields[key] = value
        end,
    })
end
local function remoteParam(value)
    return typedUserdata({__index = {
        type = function() return "RemoteUnrealParam" end,
        get = function() return value end,
    }})
end
local function array(entries)
    return typedUserdata({
        __len = function() return #entries end,
        __index = function(_, i)
            -- Indexing returns the mapped element itself; it is not a hook parameter.
            assert(type(i) == "number" and i >= 1 and i <= #entries, "invalid native TArray access")
            return entries[i]
        end,
    })
end
local function gameplayTag(name)
    return mappedStruct("/Script/GameplayTags.GameplayTag", {TagName=FName(name)})
end
local now=0
local hooks={}
function RegisterHook(k,fn) hooks[k]=fn; return 4,5 end
function UnregisterHook(k,a,b) assert(a==4 and b==5); hooks[k]=nil end
local objects={}
function StaticFindObject(k) objects[k]=objects[k] or obj(); return objects[k] end
local function asset(s) return obj({GetFName=function() return FName(s) end}) end
local world=obj()
local function actor()
    local value=obj({tags={},stats={},ai=true})
    function value:GetWorld() return world end
    function value:IsAlive() return true end
    function value:HasAuthority() return true end
    function value:IsActorBeingDestroyed() return false end
    function value:GetCurrentMontage() return self.clip end
    local asc=obj()
    value.AbilitySystemComponent=asc
    function asc:GetGameplayTagCount(t) return value.tags[t.TagName:ToString()] or 0 end
    value.AttributeSetBase=obj()
    for k,v in pairs({Health=1000,Health_Max=1000,Shachi=75,Shachi_Max=100,ShachiRegen=8}) do
        value.AttributeSetBase[k]={CurrentValue=v,BaseValue=v}
    end
    return value
end
local hero,boss=actor(),actor()
local function put(actor,key,value)
    actor.AttributeSetBase[key]={CurrentValue=value,BaseValue=value}
end
package.preload.PracticeMode=function() return {setAttributeValue=put} end
package.preload.CombatSpawn=function() return {challengeAI=function() error("healing must keep the original AI running") end,
    ai=function(t) return {bAIStarted=t.ai} end} end
local asc=boss.AbilitySystemComponent
local prefix="Damage.Damage.Target."
local system=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
local guard=asset("GE_Mingzhu_MoYuan_Guard_R6_C")
local guardPath="/Game/Mods/PBZMingzhu/GE_Mingzhu_MoYuan_Guard_R6.GE_Mingzhu_MoYuan_Guard_R6_C"
local healName="GA_Mingzhu_MoYuan_ChargedHeal_R9"
local healClass=asset(healName.."_C")
local healDefaults=obj({active=false,GetClass=function() return healClass end,
    GetAvatarActorFromActorInfo=function() error("the class default object has no live avatar") end})
function healClass:GetCDO() return healDefaults end
local healPath="/Game/Mods/PBZMingzhu/"..healName.."."..healName.."_C"
local grantEffectName="GE_Mingzhu_MoYuan_HealGrant_R9"
local grantEffect=asset(grantEffectName.."_C")
local grantEffectPath="/Game/Mods/PBZMingzhu/"..grantEffectName.."."..grantEffectName.."_C"
local base="/PBZCombatAsset/ActorData/Mobs/067_MoTian/"
local healClip=StaticFindObject(base.."Montage/MoYuan_Skill_13_Montage.MoYuan_Skill_13_Montage")
local pursuitClass=StaticFindObject(base.."Ability/GA_MoTian_Skill_12.GA_MoTian_Skill_12_C")
local listenerClass=StaticFindObject("/PBZCombatAsset/Prototypes/Abilities/GA_CommonUtilitiesPassive.GA_CommonUtilitiesPassive_C")
local openingTag="BuyShop.Test"
local missingGuard, failAdd, addCalls, removeCalls, loadCalls
function system:MakeSoftClassPath(path) return {path=path} end
function system:Conv_SoftClassPathToSoftClassRef(value) return {soft=value.path} end
function system:LoadClassAsset_Blocking(ref)
    if ref.soft==healPath then return healClass end
    if ref.soft==grantEffectPath then return grantEffect end
    loadCalls=loadCalls+1
    assert(ref.soft==guardPath,"unexpected private class path "..ref.soft)
    if not missingGuard then return guard end
end
local tagLibrary=StaticFindObject("/Script/ProjectPBZ.Default__PBZAbilityBlueprintLibrary")
local function tagCount() return boss.tags[openingTag] or 0 end
function tagLibrary:AddLooseGameplayTag(target,tag,replicate)
    assert(target==boss and tag.TagName:ToString()==openingTag and replicate==false)
    addCalls=addCalls+1
    if failAdd then failAdd=false; return false end
    boss.tags[openingTag]=tagCount()+1
    return true
end
function tagLibrary:RemoveLooseGameplayTag(target,tag,replicate)
    assert(target==boss and tag.TagName:ToString()==openingTag and replicate==false and tagCount()>0)
    removeCalls=removeCalls+1
    boss.tags[openingTag]=tagCount()-1
    return true
end
local active={}
local applications,removals
local healGranted,healStarts,healRefusals,healCancels,healRemovals,healInstance
local cooldownUntil
local grantAttempts,grantFailures,invalidGrantResult,hideClassLookup
local specId,allowGrantEffect,pendingEffectSpec,effectAttempts,effectRemovals,healClearCalls
local executionInstanced
local pendingSpec
local nextHandle=100
local function beginFight()
    assert(next(active)==nil,"previous test encounter left a live native effect")
    assert(tagCount()==0,"previous test encounter left an opening tag")
    applications,removals,addCalls,removeCalls,loadCalls=0,0,0,0,0
    missingGuard,failAdd=false,false
    healGranted,healStarts,healRefusals,healCancels,healRemovals,healInstance=false,0,0,0,0,nil
    cooldownUntil=nil
    grantAttempts,grantFailures,invalidGrantResult,hideClassLookup=0,0,false,false
    specId,allowGrantEffect,pendingEffectSpec,effectAttempts,effectRemovals,healClearCalls=22,false,false,0,0,0
    executionInstanced=false
    pendingSpec=false
    boss.chases=0
    asc.ActivatableAbilities={Items={}}
end
local function installHealSpec()
    specId=specId+1
    healGranted=true
    asc.ActivatableAbilities.Items[1]={Handle={Handle=specId},Ability=healDefaults,
        NonReplicatedInstances={},ReplicatedInstances={}}
end
function asc:BP_ApplyGameplayEffectToSelf(cls,level,context)
    if cls==grantEffect then
        effectAttempts=effectAttempts+1
        if not allowGrantEffect then return {Handle=-1} end
        assert(not healGranted,"applying the fallback duplicates the native spec")
        nextHandle=nextHandle+1
        active[nextHandle]=cls
        if not pendingEffectSpec then installHealSpec() end
        return {Handle=nextHandle}
    end
    applications=applications+1
    assert(cls==guard and level==1 and type(context)=="table","unexpected effect grant")
    if applications>1 then return {Handle=-1} end
    nextHandle=nextHandle+1
    active[nextHandle]=cls
    return {Handle=nextHandle}
end
function asc:RemoveActiveGameplayEffect(h,stacks)
    if active[h.Handle]==grantEffect then
        active[h.Handle]=nil
        effectRemovals=effectRemovals+1
        healGranted=false
        asc.ActivatableAbilities.Items={}
        return true
    end
    assert(active[h.Handle]==guard and stacks==-1,"attempt to release an expired or unowned handle")
    removals=removals+1
    active[h.Handle]=nil
    return true
end
local function advance(t)
    assert(t>=now,"native clock moved backwards")
    now=t
end
function asc:K2_GiveAbilityAndActivateOnce(cls)
    assert(cls==pursuitClass);boss.chases=boss.chases+1;return {Handle=12}
end
function asc:K2_GiveAbility(cls)
    if cls==listenerClass then return {Handle=22} end
    assert(cls==healClass and not healGranted,"regrant or unexpected ability")
    grantAttempts=grantAttempts+1
    if grantFailures>0 then
        grantFailures=grantFailures-1
        return {Handle=-1}
    end
    installHealSpec()
    return {Handle=invalidGrantResult and -1 or specId}
end
function asc:TryActivateAbility(h)
    if h.Handle==22 then return true end
    if not healGranted or h.Handle~=specId then return false end
    assert(not (healInstance and healInstance.active))
    if cooldownUntil and now<cooldownUntil then return false end
    if healRefusals>0 then healRefusals=healRefusals-1;return false end
    healStarts=healStarts+1
    healInstance=obj({GetAvatarActorFromActorInfo=function() return boss end,GetClass=function() return healClass end,active=true})
    function healInstance:K2_CancelAbility()
        assert(self==healInstance and self.active,"foreign or inactive ability cancel")
        self.active=false
        if boss.clip==healClip then boss.clip=nil end
        healCancels=healCancels+1
    end
    local unrelated=obj({active=true,GetClass=function() return healClass end,
        GetAvatarActorFromActorInfo=function() return hero end})
    if not pendingSpec then asc.ActivatableAbilities.Items[1].NonReplicatedInstances={unrelated,healInstance} end
    return true
end
function asc:ClearAbility(h)
    if h.Handle==22 then boss.removed=true; return end
    healClearCalls=healClearCalls+1
    assert(h.Handle==specId and healGranted and not (healInstance and healInstance.active))
    healGranted=false;healRemovals=healRemovals+1
    asc.ActivatableAbilities.Items={}
end
local game=StaticFindObject("/Script/Engine.Default__GameplayStatics")
function game:GetTimeSeconds() return now end
local gas=StaticFindObject("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
function gas:IsGameplayAbilityActive(a) return a.active end
function gas:IsActiveGameplayEffectHandleActive(handle) return active[handle.Handle]~=nil end
function gas:GetAbilitySystemComponentFromActiveGameplayEffectHandle(handle)
    if self:IsActiveGameplayEffectHandleActive(handle) then return asc end
end
local receiver=obj({GetAvatarActorFromActorInfo=function() return boss end,active=true})
function gas:GetGameplayAbilityFromSpecHandle(target,spec)
    assert(target==asc)
    if healGranted and spec.Handle==specId then
        if pendingSpec then return nil end
        if executionInstanced or not healInstance then return healDefaults end
        return healInstance
    end
    assert(spec.Handle==22);return receiver
end
local utils=StaticFindObject("/Script/SGameUtils.Default__AbilityUtils")
function utils:FindAbilityByClass(target,cls)
    assert(target==asc)
    return {Handle=cls==healClass and healGranted and not hideClassLookup and specId or -1}
end
local anim=obj()
boss.Mesh=obj({GetAnimInstance=function() return anim end})
function anim:Montage_Play() error("bare montage playback bypasses the charged-heal skill") end
function anim:Montage_IsActive(c) return boss.clip==c end
function anim:Montage_Stop() error("cancel the owned skill so its gameplay timeline stops") end
function anim:Montage_GetPosition() return self.position end
local counterClip=asset("Hun_BieLiCanGou_GEx_01_Montage")
local counter=obj({GetAvatarActorFromActorInfo=function() return hero end,active=true})
local function tick(f,t) advance(t);f:tick(t) end
local function defense(f,kind,t,...)
    advance(t);f:defense(kind,t,...)
end
local function near(a,b) assert(math.abs(a-b)<.00001,tostring(a).." != "..tostring(b)) end
local function recorded(fn)
    local original,lines=print,{}
    print=function(line) lines[#lines+1]=line end
    local ok,err=pcall(fn)
    print=original
    assert(ok,err)
    return table.concat(lines,"\n")
end
local function hit(kind, nativeMap)
    local a=obj({GetAvatarActorFromActorInfo=function() return hero end,
        GetClass=function() return asset("TestPlayerAbility_C") end,
        AbilityTags={GameplayTags=array({gameplayTag(kind)})}})
    local mod=obj({GetClass=function() return asset("PBZ_BulletAttackModule") end,
        GetAttackSourceAbility=function() return a end})
    local payload=obj({GetTargetActor=function() return boss end,GetDamageSourceOwner=function() return hero end,
        GetDamageData=function()
            local key=gameplayTag(prefix.."GeneralDamage")
            if not nativeMap then return {[key]=50} end
            return typedUserdata({__index={ForEach=function(_, visit)
                visit(remoteParam(key),remoteParam(50))
            end}})
        end,DamageSource=mod})
    local _,onHit=next(hooks)
    onHit(remoteParam(receiver),remoteParam(mappedStruct("/Script/GameplayAbilities.GameplayEventData",
        {OptionalObject=payload})))
end
local native=require("MingzhuMoYuan")
local stage={members={{id="BP_Monster_MoTian"}}}
assert(not native.start(hero,{members={{id="other"}}},{boss}))
beginFight()
local f=assert(native.start(hero,stage,{boss}))
assert(healGranted and grantAttempts==1 and healStarts==0,"the boss must hold the native heal from encounter setup")
local signals={}
f.recovery={performance=function(_,actor,ability,route) assert(actor==boss); signals[#signals+1]={ability,route} end}
local guardHandle=f.filter.Handle
assert(active[guardHandle]==guard and applications==1 and loadCalls==1)
tick(f,0)
near(boss.AttributeSetBase.ShachiRegen.BaseValue,8)
advance(.02)
hit("Ability.Action.Hun.LightAttack",false)
assert(signals[#signals][2]=="hit")
defense(f,"guard",.1,"normal","guard")
defense(f,"guard",.12,"red","guard")
defense(f,"dodge",.14,"blue","evade")
assert(addCalls==0 and tagCount()==0 and active[guardHandle])
hero.clip=counterClip
defense(f,"dodge",.2,"red","counter",counter)
assert(tagCount()==1 and active[guardHandle])
assert(signals[#signals][2]=="evade")
tick(f,.3); tick(f,3)
tick(f,4.19);assert(tagCount()==1 and active[guardHandle])
tick(f,4.2);assert(tagCount()==0 and active[guardHandle])
tick(f,4.21)
assert(applications==1 and addCalls==1 and removeCalls==1 and removals==0)
near(boss.AttributeSetBase.Shachi.CurrentValue,75)
counter.active=false
hero.clip=asset("Hun_BieLiCanGou_A_Pursue_Montage")
tick(f,4.31); tick(f,5.4)
near(boss.AttributeSetBase.Shachi.CurrentValue,75)
hero.clip=nil
tick(f,5.5)
assert(#signals>=4)
tick(f,6.5)
near(boss.AttributeSetBase.Shachi.CurrentValue,75)
-- A new pursuit animation started after the one-second link window. It cannot
-- extend pressure during the second half of the two-second recovery delay.
hero.clip=asset("Hun_BieLiCanGou_A_Pursue_Montage")
tick(f,6.75)
assert(boss.AttributeSetBase.ShachiRegen.BaseValue==8)
tick(f,7.49)
near(boss.AttributeSetBase.Shachi.CurrentValue,75)
tick(f,7.5)
near(boss.AttributeSetBase.Shachi.CurrentValue,75)
tick(f,7.7)
near(boss.AttributeSetBase.Shachi.CurrentValue,75)
hero.clip=nil
put(boss,"Shachi",0);boss.tags["CharacterState.Stand.Break"]=1
tick(f,7.8)
near(boss.AttributeSetBase.Shachi.CurrentValue,0)
near(boss.AttributeSetBase.ShachiRegen.BaseValue,8)
boss.tags["CharacterState.Stand.Break"]=0
put(boss,"Shachi",50);tick(f,7.9)
near(boss.AttributeSetBase.ShachiRegen.BaseValue,8)
defense(f,"dodge",7.925,"blue","evade")
assert(tagCount()==0 and applications==1)
hero.clip=counterClip
defense(f,"guard",7.95,"blue","guard")
assert(tagCount()==1 and applications==1 and loadCalls==1)
boss.tags["CharacterState.AbilityState.MoYuan.P2"]=1
hero.tags["CharacterState.Stand.Break"]=1
boss.clip=asset("MoYuan_Attack_Montage")
boss.tags["CharacterState.Action.Phase.Start"]=1
tick(f,8);assert(boss.chases==0 and f.phase2)
boss.tags["CharacterState.Action.Phase.Start"]=0
boss.tags["CharacterState.Action.Phase.Combo"]=1
tick(f,8.5);assert(boss.chases==1)
boss.tags["CharacterState.Action.Phase.Combo"]=0
boss.tags["CharacterState.Action.Phase.Cancel"]=1
hero.clip=nil
tick(f,9)
boss.tags["CharacterState.Action.Phase.Cancel"]=0
boss.clip=nil
assert(f.phase2 and next(active)==nil and tagCount()==0 and removals==1 and removeCalls==2 and boss.chases==2)
near(boss.AttributeSetBase.ShachiRegen.BaseValue,8)
hero.tags["CharacterState.Stand.Break"]=0
tick(f,10.99);near(boss.AttributeSetBase.Shachi.CurrentValue,50)
tick(f,11.25);near(boss.AttributeSetBase.Shachi.CurrentValue,50)
defense(f,"dodge",11.3,"red","counter")
tick(f,13.29);near(boss.AttributeSetBase.Shachi.CurrentValue,50)
tick(f,13.55);near(boss.AttributeSetBase.Shachi.CurrentValue,50)
-- A refused activation does not consume this encounter's one heal. GAS may
-- acknowledge the retry before the boss's montage becomes visible on a tick.
assert(healStarts==0,"the ability must wait for low health after the phase change")
put(boss,"Health",350);healRefusals=1
tick(f,14);assert(healStarts==0)
tick(f,15);assert(healStarts==1 and boss.ai)
tick(f,15.1);assert(healInstance.active and not boss.clip)
boss.clip=healClip;anim.position=.25
tick(f,15.2)
hit("Ability.Action.Hun.LightAttack",true);tick(f,15.3);assert(healInstance.active)
local interrupted=recorded(function()
    hit("Ability.Action.Hun.CombatArt.Test",true);tick(f,15.4)
end)
assert(healCancels==1 and not healInstance.active and boss.ai and not boss.clip)
tick(f,16);assert(healStarts==1)
assert(interrupted:find("绝技",1,true) and interrupted:find("打断",1,true),
    "the log must identify an actual player combat-art interrupt")
near(boss.AttributeSetBase.Health.CurrentValue,350)
f:close();assert(next(hooks)==nil and boss.removed)
assert(applications==1 and removals==1 and removeCalls==2 and healRemovals==1)
beginFight()
executionInstanced=true
local second=assert(native.start(hero,stage,{boss}))
tick(second,20);assert(healStarts==1)
boss.clip=healClip;anim.position=.5
tick(second,20.1);near(boss.AttributeSetBase.Health.CurrentValue,350)
anim.position=1.05
-- The native action has passed its release frame between two service ticks.
hit("Ability.Action.Hun.CombatArt.Test",true)
tick(second,22)
near(boss.AttributeSetBase.Health.CurrentValue,500)
hit("Ability.Action.Hun.CombatArt.Test",true)
tick(second,22.5);assert(healCancels==0 and healInstance.active)
healInstance.active=false;boss.clip=nil
tick(second,24); near(boss.AttributeSetBase.Health.CurrentValue,500)
second:close()
assert(healRemovals==1 and healCancels==0)
beginFight()
put(boss,"Health",320)
local abandoned=assert(native.start(hero,stage,{boss}))
tick(abandoned,25)
assert(healInstance.active)
abandoned:close()
assert(healCancels==1 and healRemovals==1 and next(active)==nil)
beginFight()
pendingSpec=true
local pending=assert(native.start(hero,stage,{boss}))
tick(pending,26)
hit("Ability.Action.Hun.CombatArt.Test",true)
tick(pending,26.1);assert(pending.healing and healCancels==0)
pendingSpec=false;boss.clip=healClip;anim.position=.1
tick(pending,26.2);assert(not pending.healing and healCancels==1 and not healInstance.active)
near(boss.AttributeSetBase.Health.CurrentValue,320)
pending:close()
local originalRegister=RegisterHook
function RegisterHook() error("mock hook unavailable") end
boss.tags["CharacterState.AbilityState.MoYuan.P2"]=0
beginFight()
local degraded=assert(native.start(hero,stage,{boss}))
assert(degraded.notice and degraded.healUsed)
tick(degraded,30)
-- A foreign grant is already active on the same actor. Our windows own one
-- extra count; refreshes and cleanup must leave that foreign count alone.
boss.tags[openingTag]=1
failAdd=true
defense(degraded,"guard",30.1,"blue","guard")
assert(degraded.filterNotice and addCalls==1 and tagCount()==1 and removeCalls==0)
defense(degraded,"guard",30.9,"blue","guard")
assert(not degraded.filterNotice and tagCount()==2)
defense(degraded,"dodge",33,"red","evade")
assert(addCalls==2 and tagCount()==2 and removeCalls==0)
tick(degraded,34.9);assert(tagCount()==2)
tick(degraded,36.99);assert(tagCount()==2)
tick(degraded,37);assert(tagCount()==1 and active[degraded.filter.Handle])
assert(applications==1 and removeCalls==1)
defense(degraded,"dodge",37.1,"blue","counter");assert(tagCount()==2)
degraded:close()
assert(tagCount()==1 and next(active)==nil and removals==1 and removeCalls==2)
boss.tags[openingTag]=0
RegisterHook=originalRegister
beginFight()
local limited=assert(native.start(hero,stage,{boss}))
local openedAt=now+1
defense(limited,"guard",openedAt,"blue","guard")
limited.tickDisabled=true
limited:tick(nil)
assert(tagCount()==1)
tick(limited,openedAt+4)
assert(tagCount()==0 and active[limited.filter.Handle])
limited:close()
assert(next(active)==nil and removeCalls==1)
beginFight()
missingGuard=true
local missing=assert(native.start(hero,stage,{boss}))
assert(missing.filterNotice and not missing.closed and next(hooks)~=nil)
local start=now+1
put(boss,"Shachi",50);tick(missing,start)
defense(missing,"dodge",start+.25,"red","evade")
tick(missing,start+2.25);near(boss.AttributeSetBase.Shachi.CurrentValue,50)
tick(missing,start+2.75);near(boss.AttributeSetBase.Shachi.CurrentValue,50)
assert(applications==0 and addCalls==0)
missing:close()
assert(next(active)==nil and next(hooks)==nil)

-- GAS grant outcomes. The activation must always use a spec on this boss,
-- with the one per-encounter heal reserved for an actual low-health cast.
boss.tags["CharacterState.AbilityState.MoYuan.P2"]=1
put(boss,"Health",1000)
beginFight()
invalidGrantResult,hideClassLookup=true,true
local recovered=assert(native.start(hero,stage,{boss}))
assert(healGranted and grantAttempts==1 and healStarts==0)
tick(recovered,now+1)
put(boss,"Health",350);tick(recovered,now+1)
assert(healStarts==1 and grantAttempts==1,"recover the registered spec when the grant returned an invalid handle")
assert(effectAttempts==0,"a registered spec should not receive the fallback grant")
recovered:close()
assert(healRemovals==1 and not healGranted,"release the confirmed grant owned by this fight")

beginFight()
installHealSpec()
local borrowed=assert(native.start(hero,stage,{boss}))
tick(borrowed,now+1)
assert(healStarts==1 and grantAttempts==0)
borrowed:close()
assert(healRemovals==0 and healGranted,"a spec present before setup belongs to its original owner")

beginFight()
grantFailures=math.huge;allowGrantEffect=true
put(boss,"Health",1000)
local viaEffect=assert(native.start(hero,stage,{boss}))
assert(grantAttempts==1 and effectAttempts==1 and healGranted and healStarts==0)
local foreignClass=asset("UnrelatedGrant")
nextHandle=nextHandle+1
local foreignEffect=nextHandle
active[foreignEffect]=foreignClass
put(boss,"Health",350);tick(viaEffect,now+1)
assert(healStarts==1,"the fallback's spec must drive ordinary low-health activation")
viaEffect:close()
assert(effectRemovals==1 and not healGranted and healClearCalls==0 and active[foreignEffect]==foreignClass,
    "clean up only the fallback effect and let GAS remove its granted ability")
active[foreignEffect]=nil

beginFight()
grantFailures=math.huge;allowGrantEffect=true;pendingEffectSpec=true
local delayed=assert(native.start(hero,stage,{boss}))
assert(effectAttempts==1 and not healGranted)
tick(delayed,now+.5)
installHealSpec()
for _=1,16 do
    tick(delayed,now+.25)
    if healStarts>0 then break end
end
assert(healStarts==1 and effectAttempts==1,"recheck a pending effect grant without applying another effect")
delayed:close()
assert(effectRemovals==1 and healClearCalls==0)

beginFight()
boss.tags["CharacterState.AbilityState.MoYuan.P2"]=0
put(boss,"Health",1000)
local afterReset=assert(native.start(hero,stage,{boss}))
local beforePhase=specId
assert(healGranted)
tick(afterReset,now+.25)
healGranted=false;asc.ActivatableAbilities.Items={}
boss.tags["CharacterState.AbilityState.MoYuan.P2"]=1
put(boss,"Health",350)
for _=1,40 do
    tick(afterReset,now+.25)
    if healStarts>0 then break end
end
assert(healStarts==1 and grantAttempts==2 and specId~=beforePhase,
    "a native phase reset must reacquire the missing spec before the low-health cast")
afterReset:close()
assert(healClearCalls==1 and healRemovals==1)

beginFight()
grantFailures=1
put(boss,"Health",1000)
local retry=assert(native.start(hero,stage,{boss}))
assert(grantAttempts>=1 and healStarts==0)
put(boss,"Health",350)
for _=1,60 do
    tick(retry,now+.25)
    if healStarts>0 then break end
end
assert(healStarts==1 and grantAttempts==2,"a failed grant must leave the next eligible cast available")
retry:close()
assert(healRemovals==1)

beginFight()
grantFailures=math.huge
local realPrint,logLines=print,0
print=function(...) logLines=logLines+1 end
local refused=assert(native.start(hero,stage,{boss}))
for _=1,600 do tick(refused,now+.2) end
refused:close()
print=realPrint
assert(grantAttempts>=2 and grantAttempts<20 and logLines<24,"persistent rejection repeatedly tried or logged the same grant")
assert(healStarts==0 and healRemovals==0 and not healGranted,"a refused grant may never activate or clear an unrelated ability")
near(boss.AttributeSetBase.Health.CurrentValue,350)
-- Reproduce the live cast that played for 0.65 seconds and vanished before
-- its release frame. Both a native end and a replacement montage can cause it.
for _,nativeEnded in ipairs({true,false}) do
    beginFight()
    put(boss,"Health",320)
    local fight=assert(native.start(hero,stage,{boss}))
    local startedAt=now+1
    tick(fight,startedAt);assert(healStarts==1)
    boss.clip=healClip;anim.position=.12
    tick(fight,startedAt+.1)
    hit("Ability.Action.Hun.LightAttack",true)
    local replacement=asset("MoYuan_OrdinaryAttack_Montage")
    boss.clip=replacement
    if nativeEnded then healInstance.active=false end
    boss.tags["CharacterState.Action.Phase.Act"]=1
    local lost=recorded(function()
        tick(fight,startedAt+.65)
        for _=1,12 do tick(fight,now+.25) end
    end)
    assert(lost:find("提前结束",1,true) and lost:find("MoYuan_OrdinaryAttack_Montage",1,true),
        "an unexpected montage change must record the native early exit and replacement move")
    near(boss.AttributeSetBase.Health.CurrentValue,320)
    assert(healStarts==1 and boss.clip==replacement,"do not replace an attack that is still in its active phase")
    cooldownUntil=startedAt+20
    healRefusals=4
    boss.tags["CharacterState.Action.Phase.Act"]=0;boss.clip=nil
    while now+.25<cooldownUntil do tick(fight,now+.25) end
    assert(healStarts==1)
    for _=1,80 do
        tick(fight,now+.25)
        if healStarts==2 then break end
    end
    assert(healStarts==2 and healRefusals==0,"an early native end and cooldown refusals must preserve the next real cast")
    boss.clip=healClip;anim.position=.15
    tick(fight,now+.1);near(boss.AttributeSetBase.Health.CurrentValue,320)
    anim.position=1.1
    tick(fight,now+.7);tick(fight,now+.2)
    near(boss.AttributeSetBase.Health.CurrentValue,470)
    healInstance.active=false;boss.clip=nil;tick(fight,now+.2)
    put(boss,"Health",320)
    for _=1,24 do tick(fight,now+1) end
    assert(healStarts==2,"a successful retry must consume the encounter's heal")
    near(boss.AttributeSetBase.Health.CurrentValue,320)
    fight:close()
end
beginFight()
local repeatedLoss=assert(native.start(hero,stage,{boss}))
for _=1,120 do
    tick(repeatedLoss,now+.5)
    if healInstance and healInstance.active then
        boss.clip=healClip;anim.position=.1;tick(repeatedLoss,now+.1)
        healInstance.active=false;boss.clip=nil
    end
end
assert(healStarts==3,"limit the number of actual attempts when every native cast is lost")
near(boss.AttributeSetBase.Health.CurrentValue,320)
repeatedLoss:close()
print("MoYuan native-interface fixture passed")
