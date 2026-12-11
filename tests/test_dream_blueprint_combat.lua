-- Pass an empty scratch directory as the first argument; see run_dream_blueprint.py.
local Combat=require("DreamBlueprintCombat")
local Model=require("DreamBlueprintModel")
local Progress=require("BloodyPalaceProgress")
local Palace=require("BloodyPalace")
local Pressure=require("DreamPalacePressure")
local scratch = assert(..., "missing temporary account directory")
local base = scratch .. "/PBZDreamPalace.tsv"
local function equal(a,b) assert(a==b,("%s ~= %s"):format(tostring(a),tostring(b))) end
local function exists(path) local f=io.open(path,"rb");if f then f:close();return true end end
local function slot(id,n,p,r) return {id=id,qty=n,pressure=p,recovery=r} end
local floor={limit=20,rest=false,enemyCycle=6,waves={
    {slot("BP_Monster_LeiDang",1,{mode="fixed",value=-27},{delay=1.25,rate=12.5}),
     slot("BP_Monster_LeiDang",1,{mode="minimum",value=80},{delay=2.5,rate=3.25}),
     slot("M012",6)}, {slot("M003",1)}}}
local plan=Model.newPlan("T",1002)
plan.playerCycle=0
plan.floors[999]=floor
plan.floors[1000]={limit=0,rest=false,enemyCycle=0,waves={{slot("M001",2)},{slot("E039",1)}}}
local ok
-- Imported legacy groups can carry pressure even when the unit is a mob or elite.
local fixed={mode="fixed",value=100}
local legacy=Model.newPlan("legacy",1)
legacy.floors[1]={limit=0,rest=false,enemyCycle=0,waves={{slot("M001",1,fixed),slot("E039",17,fixed)}}}
local seed=Model.encode(legacy)
legacy=Model.decode(seed)
Pressure.available=function()return false end
ok=Combat.preflight(plan);equal(ok,nil)
assert(Combat.preflight(legacy))
local legacyStage=Combat.entry(legacy,1).stages[1]
equal(#legacyStage.members,18)
equal(legacyStage.enemyCycle,0)
for _,member in ipairs(legacyStage.members) do equal(member.pressure,nil) end
equal(Model.encode(legacy),seed)
Pressure.available=function()return true end
local mixed=legacy.floors[1].waves[1]
mixed[3]=slot("BP_Monster_LeiDang",16,fixed)
assert(Combat.preflight(legacy))
mixed[3].qty=17
local excessive,reason=Combat.preflight(legacy)
assert(not excessive and reason:find("16",1,true))
assert(Combat.preflight(plan))
local entry,enemyCycle=Combat.entry(plan,999)
equal(enemyCycle,6)
equal(entry.stages[1].enemyCycle,6);equal(entry.stages[2].enemyCycle,6)
equal(#entry.stages,2);equal(#entry.stages[1].members,8);equal(entry.stages[1].regularMobs,false)
equal(entry.stages[1].members[3].regularMob,true);equal(entry.stages[2].regularMobs,true)
equal(entry.stages[1].members[2].pressure.value,80)
local oversized={name="cap",total=1,floors={[1]={limit=0,rest=false,waves={{slot("M001",9007199254740991)}}}}}
equal(Combat.preflight(oversized),nil)
local callbacks={}
local function bind(_,targets,rule)
    local handle={actor=targets[1].actor,rule=rule}
    callbacks[#callbacks+1]=handle
    return {sample=function()handle.sampled=true end,close=function()handle.closed=true end}
end
Pressure.new=bind
-- A stage supplied directly to the binder observes the same boss-only rule.
local direct={entry={stages={{members={slot("M001",1,fixed),slot("E039",1,fixed)}}}},
    stageIndex=1,bosses={21,22}}
equal(Combat.bindPressure(direct,{}),nil)
equal(#callbacks,0)
local challenge={palace={floor=999},stageIndex=1,entry=entry,bosses={11,12,13,14,15,16,17,18}}
local leases=Combat.bindPressure(challenge,{})
equal(callbacks[1].actor,11);equal(callbacks[2].rule.value,80)
leases:sample(4);leases:close();assert(callbacks[1].closed and callbacks[2].sampled)
callbacks={}
Pressure.new=function(_,targets,rule)
    if targets[1].actor==12 then error("missing native pressure profile") end
    return bind(nil,targets,rule)
end
local bound,reason=pcall(Combat.bindPressure,challenge,{})
assert(not bound and reason:find("999") and reason:find("压力") and callbacks[1].closed)
FName=function(n)return {ToString=function()return n end} end
local targets=Combat.recovery(entry.stages[1],challenge.bosses)
equal(#targets,2);equal(targets[2].rate,.0325);equal(targets[1].delay,1.25);equal(targets[2].actor,12)
local path=Combat.runPath(base,plan)
local palace=Palace.new(path,function()return true end,nil,nil,nil,{base=base,blueprint=plan})
equal(palace.playerCycle,0);equal(palace.profileBase,nil);equal(palace.tier,nil);equal(palace.total,1002)
local later,laterCycle=palace:floorEntry(1002)
equal(laterCycle,3);equal(later.stages[1].enemyCycle,3)
local nextFloor,nextCycle=palace:floorEntry(1000)
equal(nextCycle,0);equal(nextFloor.stages[1].enemyCycle,0);equal(nextFloor.stages[2].enemyCycle,0)
palace.floor=999;challenge.palace=palace;challenge.startedAt=0
palace.blueprintSince=10
equal(palace:remaining(challenge,14),16000)
palace:onStageDefeated(challenge,{endedAt=15},50)
equal(palace:remaining(challenge,100),15000)
equal(palace:checkTime(challenge,100,100),false)
palace.blueprintSince=110
equal(palace:remaining(challenge,123),2000)
local ms=palace.milliseconds;palace:creditKills(challenge,10,1);equal(palace.rewardMilliseconds,0)
local equipment={mainWeapons={"Weapon"},shadowWeapons={},accessories={},medicines={}}
Progress.save(path,999,11000,equipment,{Talent=1},true,false,nil,0,plan.total)
equal(Combat.load(base,plan).cleared,999)
local other=Model.decode(Model.encode(plan));other.total=1003
equal(Combat.load(base,other),nil)
for _,field in ipairs({"playerCycle","enemyCycle"}) do
    local modified=Model.decode(Model.encode(plan))
    if field=="playerCycle" then modified.playerCycle=3 else modified.floors[999].enemyCycle=3 end
    assert(Combat.runPath(base,modified)~=path)
    equal(Combat.load(base,modified),nil)
    assert(not pcall(Combat.identity,path,modified,false),"the same path accepted different cycles")
end
-- Observe the settings passed toward the native title transaction, including a
-- fresh launch following a resume using the same settings table.
local scenes=require("ArenaScenes")
local available,components=scenes.available,package.loaded.ArenaComponents
package.loaded.ArenaComponents={requireReady=function() end}
scenes.available=function() error("reached scene selection",0) end
local session={phase="title",options={integrated=true,palacePath=base},log=function() end}
local settings={mode="bloody-palace",palaceBlueprint=plan,palaceResume=true}
local enter=require("TitleSession").enter
for _,resume in ipairs({true,false}) do
    settings.palaceResume=resume
    local entered,message=pcall(enter,session,{},nil,settings)
    assert(not entered and message=="reached scene selection",tostring(message))
    equal(settings.enemyCycle,resume and 0 or 3)
    equal(settings.playerCycle,0)
    equal(settings.palaceCheckpoint and settings.palaceCheckpoint.cleared,resume and 999 or nil)
end
scenes.available,package.loaded.ArenaComponents=available,components
local renamed=Model.decode(Model.encode(plan));renamed.name="new"
equal(Combat.load(base,renamed).cleared,999)
assert(not exists(base))
-- A failed entry (e.g. a target rejects custom pressure) does not replace an
-- older checkpoint. The next successful new-run checkpoint replaces it atomically.
local restarted=Palace.new(path,function()return true end,nil,nil,nil,{base=base,blueprint=renamed})
equal(Combat.load(base,renamed).cleared,999)
local emptyChallenge={entry=Combat.entry(plan,1),stageIndex=1,clearStage=function()end,closeTransition=function()end}
restarted.menu={releasePlayer=function()end,controller={IsValid=function()return false end}}
restarted.state,restarted.arenaEntered,restarted.blueprintIssue="combat",true,"no pressure data"
restarted:finish(emptyChallenge,0,"invalid",0)
assert(restarted.settlement.body:find("no pressure data",1,true))
equal(Combat.load(base,renamed).cleared,999)
Progress.save(path,1,100,equipment,{Talent=1},true,false,nil,0,plan.total,restarted.replaceBlueprintCheckpoint)
equal(Combat.load(base,renamed).cleared,1)
palace.menu={releasePlayer=function()end,controller={IsValid=function()return false end}}
challenge.closeTransition,challenge.clearStage=function()end,function()end
challenge.stageIndex=2;palace.state="combat";palace.arenaEntered=true
palace.cleared=998
assert(palace:checkTime(challenge,125,126))
equal(palace.state,"result");equal(palace.result,"failure")
assert(not Combat.load(base,plan) and exists(path..".results") and not exists(base..".results"))
local victory=Palace.new(path,function()return true end,nil,nil,nil,{base=base,blueprint=plan})
victory.state,victory.arenaEntered,victory.floor,victory.cleared="clearing",true,1002,1002
victory.menu=palace.menu;victory.blueprintBank=1200;victory.milliseconds=3500
emptyChallenge.entry=Combat.entry(plan,1002);emptyChallenge.startedAt=0
equal(victory:checkTime(emptyChallenge,90000,90000),false)
equal(victory:hud(emptyChallenge,90000).count,1002)
equal(victory:hud(emptyChallenge,90000).time,"不限时")
victory:finish(emptyChallenge,90000,"success",90000)
equal(victory.settlement.report.cleared,1002);equal(victory.settlement.report.fullClear,true)
equal(victory.milliseconds,3500)
local scene=require("ArenaScenes").get("xigu","bloody-palace")
equal(scene.id,"xigu");assert(#Combat.positions(scene,true)>16)
RegisterHook=function()return 1,2 end
local challenge2=require("Challenge").new(Combat.entry(plan,1),6,".",0,0,{mode="bloody-palace",sceneId="xigu"})
equal(challenge2.scene.palacePlacement,scene.palacePlacement)
-- The encounter observer can report both first contact and defeat in one poll.
-- Use the event timestamp and count only the visible part of each wave.
local timed=Model.newPlan("timer",2)
timed.floors[1]={limit=.75,rest=false,waves={{slot("M001",1)},{slot("M002",1)}}}
equal(Combat.entry(timed,1).stages[2].enemyCycle,3)
local clock=Palace.new(Combat.runPath(base,timed),function()return true end,nil,nil,nil,{base=base,blueprint=timed})
clock.floor,clock.state,clock.arenaEntered,clock.clockReadyAt=1,"combat",true,10
clock.milliseconds=2000
local timedFight=require("Challenge").new(Combat.entry(timed,1),3,".",3,15,{mode="bloody-palace",sceneId="xigu"})
timedFight.palace,timedFight.awake,timedFight.startedAt=clock,true,10
assert(not clock:checkTime(timedFight,10.5,20))
equal(clock:currentFloorTime(timedFight,10.5),500)
clock:onStageDefeated(timedFight,{endedAt=10.5},20)
timedFight.stageIndex,timedFight.transitionStep=2,"in"
timedFight.observer={read=function()return {} end,close=function()end}
timedFight.stageFade={update=function()return "done" end,close=function()end}
assert(timedFight:updateTransition({IsGamePaused=function()return false end},nil,nil,15,25))
equal(clock.clockReadyAt,15)
assert(not clock:checkTime(timedFight,15.2,25.2))
equal(clock:currentFloorTime(timedFight,15.2),700)
clock:clearRound(timedFight,{endedAt=15.2},15.9,25.9)
equal(clock.floorResult.spent,700);equal(clock.floorResult.totalSpent,2700)
local function label() return {SetText=function(w,s) w.value=s end} end
local panel={title=label(),rewardLabel=label(),totalLabel=label(),reward=label(),spent=label(),total=label()}
FText=function(s)return s end
local hud=require("DreamPalaceCombatHud")
hud.setFloorResult(panel,clock.floorResult)
equal(panel.reward.value,"00:00:00.75");equal(panel.spent.value,"00:00:00.70")
equal(panel.totalLabel.value,"累计用时");equal(panel.total.value,"00:00:02.70")
clock.floorResult.limit=0;hud.setFloorResult(panel,clock.floorResult);equal(panel.reward.value,"不限时")
hud.setFloorResult(panel,{floor=1,reward=15000,spent=5000})
equal(panel.rewardLabel.value,"本层奖励时间");equal(panel.total.value,"+00:00:10")

clock.state,clock.blueprintSince,clock.blueprintBank,clock.clockReadyAt="combat",nil,0,10
timedFight.startedAt,timedFight.awake=9,true
clock.finish=function(_,_,_,result,_,timedOut) assert(result=="failure" and timedOut) end
assert(not clock:checkTime(timedFight,10.749,30))
assert(clock:checkTime(timedFight,10.75,30.2),"击杀落在限时边界时应按本层超时结算")
-- The stock ZuoShang grab looks up four world-singleton marker classes.
-- The duplicate must share all four, while each grab still matches its own actor.
do
    local function object()
        return {IsValid=function(self)return not self.gone end, GetAddress=function(self)return self end,
            IsActorBeingDestroyed=function()return false end, K2_DestroyActor=function(self)self.gone=true end,
            SetOwner=function(self,owner)self.owner=owner end, GetOwner=function(self)return self.owner end,
            SetActorHiddenInGame=function()end, SetActorEnableCollision=function()end}
    end
    local pawn, world = object(), object()
    local battleScene = {id="xigu", portalPoint={X=2000,Y=1000}}
    require("SceneArena").runtimeWorld = function(actor) return actor and actor:IsValid() and world or nil end
    local xigu = require("XiguArena")
    xigu.mechanicGround = function() return 10 end
    xigu.portalDestination = function() return {rotation={Yaw=0},frontX=1,frontY=0} end
    xigu.phaseDestination = function() return {position={X=1000,Y=2000,Z=10}} end
    local classes, markers, hooks = {}, {}, {}
    local library, spawned = object(), 0
    function library:MakeTransform(at) return at end
    function library:SpawnActorDeferred(_, class, at)
        local marker = object()
        marker.Arrow = {K2_GetComponentLocation=function()return at end, IsValid=function()return true end}
        spawned = spawned+1
        markers[class] = marker
        return marker
    end
    local game = {GetActorOfClass=function(_,_,cls)return markers[cls] end,FinishSpawningActor=function(_,a)return a end}
    RegisterHook = function(_,fn) hooks[#hooks+1]=fn; return #hooks,#hooks end
    UnregisterHook = function(_,i) hooks[i]=false end
    StaticFindObject = function() return library end
    require("SpawnClass").resolve = function(path)
        classes[path] = classes[path] or object()
        return classes[path]
    end
    local id = "BP_Monster_ZuoShang_Ending"
    local group, why = Combat.mechanics(pawn,game,{},battleScene,{members={{id=id},{id=id}}})
    assert(group,why)
    equal(spawned,4); equal(#hooks,2)
    local landing
    FName = function(s)return s end
    local function fighter()
        local actor, warp = object(),object()
        actor.GetComponentByClass = function()return warp end
        function warp:AddOrUpdateWarpTargetFromLocationAndRotation(key,at,rotation)
            assert(key=="LandingPoint" and rotation.Yaw~=nil)
            assert(not landing or landing==at)
            landing = at
            actor.grabs = (actor.grabs or 0)+1
        end
        return actor
    end
    local first, second = fighter(),fighter()
    group:bind(first,id,{})
    group:bind(second,id,{})
    for _,hook in ipairs(hooks) do
        for _,source in ipairs({first,second}) do
            hook({get=function() return {GetAvatarActorFromActorInfo=function()return source end} end})
        end
    end
    equal(first.grabs,1); equal(second.grabs,1)
    group:close()
    for _,marker in pairs(markers) do assert(not marker:IsValid()) end
    for _,hook in pairs(hooks) do assert(hook==false) end

    -- Overlapping P1 phases send separate cannon callbacks for one player HP event.
    local hpEvent = "/Game/RenewalContent/Prototypes/Character/BP_RenewalPlayer.BP_RenewalPlayer_C:Health Post Func"
    local phaseEvent = "/PBZCombatAsset/ActorData/Mobs/047_LeiDang/Ability/Abilities/GA_LeiDang_CA.GA_LeiDang_CA_C:K2_OnEndAbility"
    local registered = {}
    RegisterHook = function(path, fn)
        registered[path] = registered[path] or {}
        local list = registered[path]
        list[#list+1] = fn
        return #list, #list
    end
    UnregisterHook = function(path,i) registered[path][i]=false end
    local function fire(path, ...)
        for _,callback in ipairs(registered[path]) do if callback then callback(...) end end
    end
    local function param(v) return {get=function() return v end} end
    local p1 = "BP_Monster_LeiDang"
    local wave = {members={{id=p1},{id="M001",regularMob=true},{id=p1}}}
    local nextWave = {members={{id="BP_Monster_LeiDang_P2"}}}
    local timestamp = 10
    game.GetTimeSeconds = function() return timestamp end
    local pair = assert(Combat.mechanics(pawn,game,{},battleScene,wave,nextWave))
    pair:bind(first,p1,{})
    pair:bind(second,p1,{})
    pawn.AttributeSetBase = {Health={CurrentValue=100},Health_Max={CurrentValue=100}}
    local corrections = 0
    package.loaded.PracticeMode = {setAttributeValue=function(player,field,v)
        player.AttributeSetBase[field].CurrentValue = v
        corrections = corrections+1
    end}
    local function phase(actor)
        fire(phaseEvent, param({GetAvatarActorFromActorInfo=function() return actor end}))
    end
    for _,signals in ipairs({{first,second},{second}}) do
        timestamp = timestamp+1
        pawn.AttributeSetBase.Health.CurrentValue = 100
        fire(hpEvent,param(pawn),param(100),param(70))
        for _,actor in ipairs(signals) do phase(actor) end
        pawn.AttributeSetBase.Health.CurrentValue = 90
        pair:preserveLeiDangHealth()
        equal(pawn.AttributeSetBase.Health.CurrentValue,60)
    end
    equal(corrections,2)
    timestamp = timestamp+1
    pawn.AttributeSetBase.Health.CurrentValue = 100
    fire(hpEvent,param(pawn),param(100),param(70))
    phase(fighter())
    pair:preserveLeiDangHealth()
    equal(corrections,2)
    pair:close()
    for _,list in pairs(registered) do for _,hook in ipairs(list) do assert(hook==false) end end

    local center = object()
    package.loaded.ForestSnakeMarkers = {bind=function()
        return {center=center,position={X=0,Y=0,Z=0},spawners={}}
    end}
    local snakeArena = assert(require("ChiLianArena").new(pawn,game,{},{},{},
        {id="xigu",chiLianUltimate={},nativeSnake={}}))
    for _,boss in ipairs({first,second}) do
        function boss:DeactivateWires() self.released = (self.released or 0)+1 end
        snakeArena:bind(boss)
    end
    snakeArena:close()
    snakeArena:close()
    equal(first.released,1);equal(second.released,1)
    assert(center:IsValid(), "shared stock snake layout was destroyed on cleanup")
end
print("Blueprint battle integration: passed")
