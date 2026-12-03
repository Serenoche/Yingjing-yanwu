-- Run with the assembled checkpoint modules and an empty temporary account directory.
local account = assert(...)
local Palace = require("BloodyPalace")
local Progress = require("BloodyPalaceProgress")
local Profile = require("DreamPalaceProfile")
local Station = require("MingzhuRest")
local base = account .. "/PBZDreamPalace.tsv"
local path = Profile.checkpoint(base, "mingzhu")
local ordinaryPath = Profile.checkpoint(base, "nightmare")
local function run(tier, practice)
    return Palace.new(Profile.checkpoint(base, tier), function() return true end, nil, nil, nil,
        {base=base, tier=tier, practice=practice})
end
local formal = run("mingzhu")
local stock = run("nightmare")
local challenge = {stageIndex=1, closeTransition=function() end, clearStage=function() end}
assert(formal.total == 30 and formal.playerCycle == 3 and formal:remaining(challenge, 0) == 300000)
assert(stock.total == 101 and stock.playerCycle == 2 and stock:remaining(challenge, 0) == 180000)
assert(path ~= ordinaryPath and Profile.available(base, "mingzhu"))
local count = 0
for floor = 1, formal.total do
    formal.floor = floor
    local entry = formal:floorEntry(floor)
    assert(entry.pressureFloor == 100 and #entry.stages > 0)
    for _, stage in ipairs(entry.stages) do
        assert(stage.mingzhu)
        for _, member in ipairs(stage.members) do
            assert(member.id and member.classPath and member.name)
            count = count + 1
        end
    end
    assert(Station.station(formal) == (floor % 5 == 0 and floor < 30))
end
assert(count == 82 and not pcall(formal.floorEntry, formal, 31))
assert(formal:floorEntry(5).stages[1].members[1].id == "BP_Monster_YuCong")
assert(formal:floorEntry(4).stages[1].members[4].classPath:find("MaleDoll_YuGu", 1, true))
assert(formal:floorEntry(25).stages[1].members[1].id == "BP_Monster_MoTian")
assert(#formal:floorEntry(30).stages == 2 and #stock:floorEntry(101).stages == 5)
local warmup = run("mingzhu", 25)
assert(warmup.playerCycle == formal.playerCycle and require("PlayerProfile").skillCap(warmup.playerCycle) == 15)
assert(warmup:remaining(challenge, 86400) == 0 and not warmup:checkTime(challenge, 86400, 86400))
warmup.floor = 25
assert(not Station.station(warmup))

local gear = {mainWeapons={"tang"}, shadowWeapons={}, accessories={}, medicines={}}
local skills = {HeiShi8=30}
local row = "#mingzhu-rest/1\t190|100|2|10|30|0|0|0|0|0|0|bottle:2:2"
local function save(floor, line, revision)
    return Progress.save(path, floor, 9000, gear, skills, false, false, true, 1000, nil, nil,
        {row=line, previousRevision=revision})
end
assert(not pcall(save, 3, row))
local revision = save(5, row)
local saved = formal:readCheckpoint()
assert(saved.cleared == 5 and saved.mingzhuRest.Health == 190 and saved.mingzhuRest.bottles.bottle[1] == 2)
local changed = row:gsub("190|", "180|")
assert(not pcall(save, 5, changed, "stale"))
save(5, changed, revision)
assert(formal:readCheckpoint().mingzhuRest.Health == 180)
assert(not Progress.load(ordinaryPath, false) and not pcall(Progress.load, path, false))
assert(not pcall(save, 30, row))

-- Execute a real floor clear and timed settlement, supplying only the external actor/menu interfaces.
local function simulateClear(floor)
    formal.floor, formal.cleared = floor, floor - 1
    local entry = formal:floorEntry(floor)
    challenge.entry, challenge.stageIndex = entry, #entry.stages
    challenge.observer = {close=function() end}
    formal:clearRound(challenge, {damageTaken=1, endedAt=2}, 2, 2)
end
simulateClear(9)
assert(formal.restored)
simulateClear(10)
assert(not formal.restored)
simulateClear(30)
require("ArenaLoadout").capture = function() return gear end
formal.menu = {releasePlayer=function() end, controller={IsValid=function() return false end}}
formal:finish(challenge, 3, "success", 3)
assert(formal.settlement.report.fullClear and formal.settlement.report.rank == "甲")
assert(Profile.read(base, "mingzhu").bestNormalClear == 30 and Profile.read(base, "nightmare").bestClear == 0)
assert(Profile.earned(base)["clear-mingzhu"] and not Profile.earned(base)["clear-nightmare"])
assert(not formal:readCheckpoint())
-- Restore a trial character's saved choices through the public battle entry.
local oldSkills = {}
for _, prefix in ipairs({"HeiShi", "ShaChiHuPo", "MemoryFlower", "TopRongShuZhiXin", "BottomRongShuZhiXin"}) do
    for i = 1, (prefix:find("RongShu") and 4 or 8) do
        oldSkills[prefix..i] = i == 8 and 30 or i % 2
    end
end
local resumed = run("mingzhu")
resumed.deadline, resumed.checkpoint = 10, {ability=oldSkills, equipment=gear}
resumed.cover = function() return true end
resumed.menu = {restrict=function() return true end, update=function() return true end}
resumed.checkpointRestore = {update=function() return true, "fixture" end}
local observed
StaticFindObject = function(path)
    assert(path == "/Script/ProjectPBZ.Default__PBZBlueprintFunctionLibrary")
    return {IsValid=function() return true end, GetGameCycle=function() return 3 end}
end
require("AbilityChallenge").restore = function(_, projected) observed = projected end
require("ArenaLoadout").capture = function() return nil, "awaiting equipment" end
resumed:launch({}, {IsGamePaused=function() return false end}, {}, {}, 1)
assert(resumed.checkpointApplied and observed.HeiShi8 == 15 and observed.ShaChiHuPo8 == 15 and observed.MemoryFlower8 == 15)
assert(oldSkills.HeiShi8 == 30 and observed.HeiShi1 == 1 and observed.HeiShi2 == 0)
local challengeClass = require("Challenge")
assert(not challengeClass.practiceKey({mode="bloody-palace",palace=resumed}, "F7"))
local presses = 0
local practice = {mode="practice",practice={cycleDamageMode=function() presses=presses+1; return true end}}
assert(challengeClass.practiceKey(practice, "F7") and presses == 1)
print("Mingzhu: distinct 30-floor run, 82 members, station snapshots, recovery, clock and final settlement passed")
