-- Exercise the actual tier and stage routes with spies for the native group sessions.
local Palace = require("BloodyPalace")
local Challenge = require("Challenge")
local Blueprint = require("DreamBlueprintCombat")
local Model = require("DreamBlueprintModel")
local base = assert(...) .. "/PBZDreamPalace.tsv"
local starts, closed = 0, 0
local function start(mode, pawn, actors, members, floor)
    starts = starts + 1
    return {mode=mode, pawn=pawn, actors=actors, members=members, floor=floor,
        close=function() closed=closed+1 end}
end
package.loaded.DreamPalaceAttackPermission = {
    start=function(...) return start("open", ...) end,
}
package.loaded.MingzhuAggressionWave = {
    start=function(...) return start("mingzhu", ...) end,
}
package.loaded.DreamPalaceMobPressure = {start=function() error("legacy cap installed") end}
FName = function(name) return name end

local function makePalace(tier, floor, practice)
    local run = Palace.new(base, function() return true end, nil, nil, nil,
        {tier=tier, practice=practice and floor or nil})
    run.floor, run.pawn = floor, {}
    return run
end

local function checkStage(run, entry, index, expected)
    local stage = entry.stages[index]
    local actors, records = {}, {}
    for i = 1, #stage.members do
        actors[i] = {GetAddress=function() return i end}
        records[i] = {}
    end
    local challenge = setmetatable({entry=entry, stageIndex=index, bosses=actors, enemyCycle=0,
        observer={recordsByAddress=records}, fengXuePursuit={}}, Challenge)
    local before = starts
    run:onStageReady(challenge)
    local session = challenge.mobPressure
    if expected then
        assert(session.mode==expected and session.pawn==run.pawn and session.actors==actors
            and session.members==stage.members and session.floor==run.floor)
        run:onStageReady(challenge)
        assert(challenge.mobPressure==session and starts==before+1)
    else
        assert(session==nil and starts==before)
    end
    local anyMobs = false
    for i, member in ipairs(stage.members) do
        if member.regularMob then
            anyMobs = true
            assert(records[i].killReward==member.killReward)
        end
    end
    assert(run.hasMobKillRewards==anyMobs)
    local prior = closed
    run:onStageDefeated(challenge, {}, 0)
    if expected=="open" then assert(challenge.mobPressure==nil and closed==prior+1) end
    challenge:closeMobPressure()
    assert(closed==prior+(expected and 1 or 0))
end

for _, tier in ipairs({"nightmare","sunk","deep","entry"}) do
    for _, practice in ipairs({false,true}) do
        for _, floor in ipairs({1, 41, 71, 101}) do
            local run = makePalace(tier, floor, practice)
            local entry = run:floorEntry(floor)
            for index, stage in ipairs(entry.stages) do
                checkStage(run, entry, index, #stage.members>1 and "open" or nil)
            end
        end
    end
end

local mingzhu = makePalace("mingzhu", 1, false)
checkStage(mingzhu, mingzhu:floorEntry(1), 1, "mingzhu")
local mixed = {stages={{enemyCycle=1, members={
    {id="M001", regularMob=true, killReward="killOrdinary"}, {id="BP_Monster_Yuu"}}}}}
checkStage(makePalace("nightmare", 1, false), mixed, 1, "open")
local plan = Model.newPlan("test", 1)
local blueprint = Palace.new(Blueprint.runPath(base,plan), function() return true end,
    nil, nil, nil, {base=base,blueprint=plan})
checkStage(blueprint, mixed, 1, nil)
return true
