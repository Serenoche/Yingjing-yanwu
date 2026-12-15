-- Run with the checkpoint runtime on package.path and an empty account directory.
local Palace, Progress = require("BloodyPalace"), require("BloodyPalaceProgress")
local Profile, Signals = require("DreamPalaceProfile"), require("ChallengeSignals")
local Blueprint, Model = require("DreamBlueprintCombat"), require("DreamBlueprintModel")
local Challenge = require("Challenge")
local root = assert(...)
local function yes() return true end
local function no() return false end
local function noop() end
local function param(v) return {get=function() return v end} end
FName=function(s) return s end
local actions = {
    "Ability.Action.Hun.HeiMoShang.Reborn", "Ability.Action.Hun.XuKongHuaShan.Reborn",
}
local effects = {
    "CharacterState.AbilityState.HeiMoShang.RebornRecovery",
    "CharacterState.AbilityState.XuKongHuaShan.RebornRecovery",
}
local dead="CharacterState.Dead"
local gear={mainWeapons={"tang"},shadowWeapons={"XuKongHuaShan"},accessories={},medicines={}}
local serial=0
local function read(path)
    local f=io.open(path,"rb")
    if not f then return end
    local bytes=f:read("*a"); f:close(); return bytes
end
local function start(mode)
    serial=serial+1
    local base=root.."/case"..serial..".tsv"
    local tier=mode=="assist" and "entry" or "mingzhu"
    local opts={base=base,tier=tier,practice=mode=="practice" and 8 or nil}
    local path=Profile.checkpoint(base,tier)
    if mode=="blueprint" then
        opts.blueprint=Model.demo()
        opts.blueprint.total=10
        path=Blueprint.runPath(base,opts.blueprint)
    end
    local p=Palace.new(path,yes,nil,nil,nil,opts)
    local hp,tags={CurrentValue=90},{}
    local world={IsValid=yes,GetAddress=function() return 10 end}
    local pawn={IsValid=yes,GetAddress=function() return 1 end,GetWorld=function()return world end,
        IsActorBeingDestroyed=no,AttributeSetBase={IsValid=yes,Health=hp,Health_Max={CurrentValue=100}},
        AbilitySystemComponent={IsValid=yes,GetGameplayTagCount=function(_,tag)return tags[tag.TagName] or 0 end}}
    local controller={IsValid=yes}
    local t={pawn=pawn,hp=hp,tags=tags,p=p,clears=0,pauses=0}
    local gameplay={IsValid=yes,IsGamePaused=no,GetPlayerController=function()return controller end,
        GetRealTimeSeconds=function()return t.real end,
        SetGamePaused=function(_,owner,flag)
            assert(owner==controller and flag); t.pauses=t.pauses+1;return true
        end}
    StaticFindObject=function(key)
        if key=="/Script/Engine.Default__GameplayStatics" then return gameplay end
    end
    p.menu={controller=controller,update=yes,releasePlayer=noop}
    p.pawn,p.pawnAddress,p.arenaEntered,p.state,p.floor,p.cleared,p.checkpointFloor=pawn,1,true,"combat",8,7,5
    p.combatSampledFloor=8
    local q=setmetatable({palace=p,entry=p:floorEntry(8),stageIndex=1,status="combat",startedAt=1,
        awake=true,pawnAddress=1,difficulty={update=yes},closeTransition=noop,scene={},
        clearStage=function()t.clears=t.clears+1 end,
        queueAction=function(_,action)t.exit=action end,updateMenuOnly=noop},Challenge)
    if opts.blueprint then q.entry.limit=0 end
    t.q=q
    if not opts.practice then
        local station=mode=="assist" and {tier="entry"} or {tier="mingzhu",
            row="#mingzhu-rest/1\t40|4|1|2|3|0|0|0|0|0|0|bottle:2:2"}
        for i=1,2 do
            local floor=opts.blueprint and i or mode=="assist" and i or 5
            if opts.blueprint or mode=="assist" or i==1 then
                Progress.save(path,floor,i*1000,gear,{HeiShi8=1},mode=="assist" or mode=="blueprint",false,nil,0,
                    opts.blueprint and opts.blueprint.total,nil,not opts.blueprint and station or nil)
            end
        end
        t.current,t.previous=assert(read(path)),read(path..".previous")
    end
    RegisterHook=function(name,fn)
        assert(name:match(":Health Post Func$"));t.callback=fn;return 1,1
    end
    UnregisterHook=noop
    if mode~="poll" then
        p.stopDeathWatch=Progress.watchDeath(p,pawn,function(msg)
            assert(not msg:find("notification:",1,true),msg)
        end)
    end
    function t:setHp(v)
        local old=hp.CurrentValue;hp.CurrentValue=v
        if self.callback then self.callback(param(pawn),param(v),param(old)) end
    end
    function t:step(now,replacement)
        self.real=(self.real or 0)+10
        q.lastPalaceTime=now
        return p:beforeTick(q,gameplay,{},replacement or pawn,now,self.real)
    end
    function t:preserved()
        assert(not p.result and not p.playerDied and not p.settlement and self.clears==0 and self.pauses==0)
        assert(p.checkpointFloor==5 and self.current==read(path) and self.previous==read(path..".previous"))
        assert(not read(path..".ended"))
    end
    function t:failed(reason,map)
        assert(p.result=="failure" and p.settlement.failurePage.cause==reason)
        assert(self.clears==1 and self.pauses==(map and 0 or 1))
        if mode=="assist" then assert(self.current==read(path))
        else assert(not read(path) and not read(path..".previous")) end
        if mode=="blueprint" then assert(read(path..".ended")) end
    end
    return t
end

-- Reproduce the report even if the recovery callback arrives before the first poll.
local t=start()
t:setHp(0);t:preserved()
t.tags[effects[1]]=1;t:setHp(85)
assert(not t:step(1.05));t:preserved()
assert(not t.p.pendingDeath)
-- A later non-revivable hit still settles exactly once.
t.tags[effects[1]]=nil
t.tags["CharacterState.AbilityState.HeiMoShang.Buff"]=1
t.tags["CharacterState.AbilityState.XuKongHuaShan.FiledBuff"]=1
t:setHp(0);t.tags[dead]=1
assert(t:step(3));t:preserved()
assert(t:step(3.6));t:failed("death")
t.p:onMapPre(t.q);t:failed("death")

for _,mode in ipairs({"normal","poll","practice","assist","blueprint"}) do
    for i=1,2 do
        t=start(mode)
        t:setHp(0)
        assert(t:step(1));t:preserved()
        -- A tag can arrive a frame later, coexist with Dead, and remain for
        -- longer than the zero-only fallback. These are game-time seconds.
        t.tags[dead],t.tags[actions[i]]=1,1
        assert(t:step(1.1) and t:step(8.3));t:preserved()
        t.tags[actions[i]]=nil
        assert(t:step(8.4));t:preserved()
        t.tags[effects[i]]=1
        assert(t:step(8.5) and t:step(10.2));t:preserved()
        t:setHp(85);assert(t:step(10.3));t:preserved()
        t.tags[dead]=nil
        assert(not t:step(10.4));t:preserved()
        t.tags[effects[i]]=nil
        t:setHp(0);assert(t:step(12));t:preserved()
        t.tags[dead]=1;assert(t:step(13));t:failed("death")
    end
end

-- An early tag-free tick cannot force an observer or transition to settle.
t=start()
t:setHp(0)
t.p:finish(t.q,1,"failure",1);t:preserved()
assert(t:step(1) and t:step(1) and t:step(1.4));t:preserved()
t:setHp(20);assert(not t:step(1.5));t:preserved()
t:setHp(0);assert(t:step(2));t:preserved()
assert(t:step(3.6));t:failed("death")

-- Death observer checks apply to the player only, even if a native death tag
-- briefly overlaps an action. The underlying damage and enemy paths are intact.
t=start("poll")
local boss={IsValid=yes,GetAddress=function()return 9 end,GetWorld=t.pawn.GetWorld,
    GetFName=function()return {ToString=function()return "enemy" end} end}
local ob=Signals.newEncounter(t.pawn,{boss})
t.tags[dead]=1
assert(ob:playerDead())
for _,name in ipairs({actions[1],actions[2],effects[1],effects[2]}) do
    t.tags[name]=1;assert(not ob:playerDead());t.tags[name]=nil
end
assert(ob:playerDead())

for _,mode in ipairs({"normal","blueprint"}) do
    t=start(mode);t.tags[actions[1]]=1;t.tags[dead]=1;t:setHp(0)
    t.p:onMapPre(t.q);t:preserved()
    t=start(mode);t:setHp(0);t.p:onMapPre(t.q);t:preserved()
    t=start(mode);t.tags[dead]=1;t:setHp(0);t.p:onMapPre(t.q);t:failed("death",true)
    t=start(mode);t.tags[effects[2]]=1;t:setHp(0)
    assert(t:step(2,{GetAddress=function()return 3 end}) and t.exit=="palace-exit");t:preserved()
end
t=start();t.tags[actions[1]]=1;t:setHp(0)
assert(t:step(302));t:failed("timeout")
t=start("assist");t.tags[effects[2]]=1;t:setHp(0)
assert(t:step(900) and t.p.overtime);t:preserved()
print("PASS player rebirth, delayed tags, recovery, second death, travel, timer and checkpoint ownership")
return serial
