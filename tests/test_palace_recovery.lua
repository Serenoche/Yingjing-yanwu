local Recovery=require("DreamPalaceRecovery")
local Combat=require("DreamBlueprintCombat")
local clock,seq,hooks,applications=0,0,{},{}
local loadedClasses, impactActive, loadsDuringImpact = {}, false, 0
local function object(fields)
    seq=seq+1
    local id=seq
    fields.GetAddress=function() return id end
    fields.IsValid=function() return true end
    return fields
end
local function named(s) return {ToString=function() return s end} end
local world=object({})
local function actor()
    local asc=object({effects={}})
    function asc:BP_ApplyGameplayEffectToSelf(cls,value)
        if self.reject==cls.name then return {Handle=-1} end
        seq=seq+1
        self.effects[seq]={key=cls.name,value=value}
        applications[#applications+1]={self,cls.name,value}
        return {Handle=seq,bPassedFiltersAndWasExecuted=true}
    end
    function asc:RemoveActiveGameplayEffect(h) self.effects[h.Handle]=nil end
    return object({AbilitySystemComponent=asc,GetWorld=function() return world end,
        AddComponentByClass=function(a,cls)
            assert(cls.name=="BP_PalaceImpactListener" and not a.observer)
            a.observer=object({GetOwner=function()return a end,
                ListenForImpact=function(l)l.Subscription=object({}) end,
                StopListening=function(l)l.Subscription=nil end,
                K2_DestroyComponent=function(l,actor)assert(actor==a and not l.Subscription);a.observer=nil end})
            return a.observer
        end,
        IsActorBeingDestroyed=function() return false end,GetCurrentMontage=function(a) return a.clip end})
end
local sys=object({MakeSoftClassPath=function(_,s)return s end,Conv_SoftClassPathToSoftClassRef=function(_,s)return s end})
function sys:LoadClassAsset_Blocking(path)
    if impactActive then loadsDuringImpact = loadsDuringImpact + 1 end
    local name=path:match("%.([%w_]+)_C$")
    local class = object({name=name,HasAnyFlags=function()return false end,GetFName=function()return named(name.."_C") end})
    loadedClasses[name] = class
    return class
end
StaticFindObject=function(path)
    if path:find("KismetSystem",1,true) then return sys end
    if path:find("KismetMath",1,true) then return object({MakeTransform=function()return {} end}) end
    if path:find("GameplayStatics",1,true) then return object({GetTimeSeconds=function()return clock end}) end
    if path:find("AbilitySystemBlueprintLibrary",1,true) then return object({IsGameplayAbilityActive=function(_,a)return a.active end}) end
    return object({})
end
RegisterHook=function(path,fn) assert(not hooks[path]);hooks[path]=fn;return 1,2 end
UnregisterHook=function(path) assert(hooks[path]);hooks[path]=nil end
local function ref(o) return {get=function() return o end} end
local function ability(hero,tag)
    return object({active=true,GetAvatarActorFromActorInfo=function()return hero end,
        AbilityTags={GameplayTags={{TagName=named(tag)}}}})
end
local function effects(actor,key)
    local result={}
    for _,e in pairs(actor.AbilitySystemComponent.effects) do
        if e.key=="GE_Palace"..key then result[#result+1]=e.value end
    end
    return result
end
local hero,a,b,untouched=actor(),actor(),actor(),actor()
local targets=Combat.recovery({members={{recovery={rate=18.5,delay=2.375}},
    {recovery={rate=137.5,delay=0}},{recovery={rate=0,delay=8}}}},{a,b,untouched})
assert(#targets==2)
local session=Recovery.start(hero,targets)
assert(math.abs(effects(a,"Rate")[1]-.185)<1e-6 and effects(a,"Delay")[1]==2.375)
assert(effects(b,"Rate")[1]==1.375 and effects(b,"Delay")[1]==0 and #effects(b,"Grace")==0)
assert(not next(untouched.AbilitySystemComponent.effects))
local first,second=ability(hero,"Ability.Action.Execution"),ability(hero,"Ability.Action.Hun.CombatArt.Test")
first["Execution Info"]={IsTarget=false,Executor=ref(hero),Target=ref(a)}
local function impact(actor,source)
    local mod=object({Bullet=object({BulletSourceAbility=source}),GetClass=function()
        return {GetFName=function()return named("PBZ_BulletAttackModule")end} end})
    local payload=object({DamageSource=mod,GetTargetActor=function()return actor end,GetDamageSourceOwner=function()return hero end})
    impactActive = true
    for path,hook in pairs(hooks) do
        if path:find(":PalaceImpact",1,true) then hook(ref(actor.observer),ref({OptionalObject=payload})) end
    end
    impactActive = false
    assert(loadsDuringImpact == 0, "A damage callback synchronously loaded an asset")
end
impact(a,second)
assert(#effects(a,"Hold")==1 and #effects(b,"Hold")==0)
for path,hook in pairs(hooks) do if path:find("Play Execution",1,true) then hook(ref(first)) end end
first.active=false;session:tickPerformances(1);assert(#effects(a,"Hold")==1)
second.active=false;session:tickPerformances(2)
assert(not next(session.watching) and #effects(a,"Hold")==0 and effects(a,"Grace")[1]==2.375)

-- Unreal can collect an effect class while it is unused between attacks.
loadedClasses.GE_PalaceHold.HasAnyFlags = function() return true end
local recovered = ability(hero, "Ability.Action.Hun.CombatArt.RecoveredClass")
impact(b, recovered)
assert(#effects(b,"Hold")==0 and next(session.watching))
session:tickPerformances(2.2)
assert(#effects(b,"Hold")==1)
recovered.active = false
session:tickPerformances(2.4)
assert(not next(session.watching) and #effects(b,"Hold")==0)

loadedClasses.GE_PalaceHold.HasAnyFlags = function() return true end
local instant = ability(hero, "Ability.Action.Hun.CombatArt.Instant")
local priorApplications = #applications
impact(a, instant)
instant.active = false
session:tickPerformances(2.6)
assert(#applications == priorApplications + 1 and applications[#applications][2] == "GE_PalaceGrace")
assert(not next(session.watching) and #effects(a,"Hold")==0 and effects(a,"Grace")[1]==2.375)

local before=#applications
session:performance(b,ability(hero,"Ability.Action.Hun.LightAttack"),"hit")
assert(#applications==before and not next(session.watching))
local counter=ability(hero,"Ability.Counter")
session:performance(b,counter,"counter");counter.active=false;session:tickPerformances(.2)
hero.clip=object({GetFName=function()return named("Hun_BieLiCanGou_A_Pursue_Montage") end})
session:tickPerformances(.4);assert(#effects(b,"Hold")==1)
hero.clip=nil;session:tickPerformances(.6);session:tickPerformances(2)
assert(not next(session.watching) and #effects(b,"Hold")==0 and #effects(b,"Grace")==0)
session:close();session:close()
assert(not next(hooks) and not next(a.AbilitySystemComponent.effects) and not next(b.AbilitySystemComponent.effects))
assert(not a.observer and not b.observer and not untouched.observer)
b.AbilitySystemComponent.reject="GE_PalaceRate"
assert(not pcall(Recovery.start,hero,targets) and not next(a.AbilitySystemComponent.effects) and not next(b.AbilitySystemComponent.effects))
print("PASS per-enemy blueprint rates, target-scoped overlapping performances, zero delay, cleanup and partial rollback")
