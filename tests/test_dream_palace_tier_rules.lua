local Palace = require("BloodyPalace")
local Progress = require("BloodyPalaceProgress")
local Profile = require("DreamPalaceProfile")
local Resources = require("MingzhuRestState")
local base = assert(...) .. "/PBZDreamPalace.tsv"
local function noop() end
local function yes() return true end
local gear = {mainWeapons={"tang"}, shadowWeapons={}, accessories={}, medicines={}}
local skills = {HeiShi8=1}
local expected = {mingzhu={5,10}, nightmare={20,20}, sunk={10,10}, deep={10,10}, entry={1,10}}
local medicine = {IsValid=yes, CurrentTime=2, DisplayTime=2}
local bp = {GetCurrentShaqiWeaponBulletNum=function() return 0 end, MedicineInfos={
    Find=function() return medicine end, ForEach=function(_, visit) visit("bottle", medicine) end}}
local session = {backpack=function() return bp end, refreshDisplay=noop}
require("ChallengeMedicine").new = function() return session end
FName = function(value) return value end
local stats = {IsValid=yes}
for _, name in ipairs({"Health", "Shachi", "UltimateChargeCount", "UltimateCharge", "SpiritShadow",
        "Frost_Accumulation", "Ignite_Accumulation", "Poison_Accumulation", "BloodBurst_Accumulation", "Bleed_Accumulation"}) do
    stats[name], stats[name.."_Max"] = {CurrentValue=4}, {CurrentValue=100}
end
local pawn = {AttributeSetBase=stats, IsValid=yes, GetAddress=function() return 17 end}
require("PracticeMode").setAttributeValue = function(_, name, value) stats[name].CurrentValue = value end
local gameplay = {GetPlayerController=noop, IsGamePaused=function() return false end}
local function enter(tier)
    local path = Profile.checkpoint(base, tier)
    local p = Palace.new(path, yes, nil, nil, nil, {base=base,tier=tier})
    p.menu = {update=yes,releasePlayer=noop}
    p.equipment, p.skills, p.pawn = gear, skills, pawn
    p.openGate = noop
    local q = {difficulty={update=yes}, closeTransition=noop, clearStage=noop, bosses={}}
    return p, q
end

for tier, cadence in pairs(expected) do
    local p, q = enter(tier)
    for floor = 1, p.total do
        assert(Progress.isCheckpoint(floor, tier) == (floor < p.total and floor % cadence[1] == 0))
        p.floor, p.state = floor, "combat"
        q.entry = p:floorEntry(floor)
        q.stageIndex, q.observer = #q.entry.stages, {close=noop}
        p:clearRound(q, {damageTaken=1, endedAt=2}, 2, 2)
        assert(p.restored == (floor % cadence[2] ~= 0), tier .. " recovery floor " .. floor)
        if tier ~= "mingzhu" and floor < p.total then
            p.rest = function() return true end
            p.clearAt, p.deadline = nil, 20
            assert(p:beforeTick(q, gameplay, {}, pawn, 3, 3))
            if floor % cadence[1] == 0 then
                local saved = assert(p:readCheckpoint())
                assert(saved.cleared == floor)
                if tier == "entry" and floor % cadence[2] ~= 0 then
                    assert(saved.assistRest.Health == 4 and saved.assistRest.bottles.bottle[1] == 2)
                else assert(not saved.assistRest) end
            else assert(p.checkpointFloor ~= floor) end
        end
    end
end

local row = "#mingzhu-rest/1\t40|4|1|2|3|0|0|0|0|0|0|bottle:2:2"
for tier, cadence in pairs(expected) do
    for _, cause in ipairs({"death", "timeout"}) do
        local p, q = enter(tier)
        Progress.discard(p.path)
        for n = 1, 2 do
            local info = {tier=tier, row=tier == "mingzhu" and row or nil}
            Progress.save(p.path, cadence[1]*n, n, gear, skills, tier=="entry", nil, nil, 0, nil, nil, info)
        end
        p.floor, p.cleared, p.state = 2*cadence[1]+1, 2*cadence[1], "combat"
        q.entry, q.stageIndex, q.startedAt = p:floorEntry(p.floor), 1, 0
        if cause == "death" then p:finish(q, 2, "failure", 2)
        else assert(p:checkTime(q, 1000, 1000) == (tier ~= "entry")) end
        if tier == "entry" then
            assert(p:readCheckpoint().cleared == p.cleared)
            if cause == "timeout" then assert(p.state == "combat" and p.overtime) end
        else
            assert(p.settlement.failurePage.cause == cause and not p:readCheckpoint())
            assert(not io.open(p.path .. ".previous", "rb"))
        end
    end
end

-- A pre-update floor 90 checkpoint remains readable and rotates into the backup,
-- while a fresh run on this difficulty can no longer save there.
local legacy = Profile.checkpoint(base, "nightmare")
Progress.save(legacy, 90, 900, gear, skills, false)
assert(Progress.load(legacy, false, nil, "nightmare").cleared == 90)
assert(not pcall(Progress.save, legacy, 90, 901, gear, skills, false, nil, nil, nil, nil, nil, {tier="nightmare"}))
Progress.save(legacy, 100, 1000, gear, skills, false, nil, nil, nil, nil, nil, {tier="nightmare"})
assert(Progress.load(legacy, false, nil, "nightmare").cleared == 100)
assert(os.remove(legacy))
assert(Progress.load(legacy, false, nil, "nightmare").cleared == 90)

local assist = Profile.checkpoint(base, "entry")
Progress.discard(assist)
Progress.save(assist, 1, 10, gear, skills, true)
assert(not Progress.load(assist, true, nil, "entry").assistRest)
local partial = Resources.capture(pawn, bp, "entry")
Progress.save(assist, 2, 20, gear, skills, true, nil, nil, 0, nil, nil, {tier="entry",row=partial})
stats.Health.CurrentValue, medicine.CurrentTime = 100, 0
Resources.restore(pawn, session, nil, Progress.load(assist, true, nil, "entry").assistRest)
assert(stats.Health.CurrentValue == 4 and medicine.CurrentTime == 2)

-- Both types of partial rest share the same resource row. A native bar
-- write may round, fail, or convert a full bar into another usable charge.
local practice = require("PracticeMode")
local write = practice.setAttributeValue
for _, tier in ipairs({"mingzhu", "entry"}) do
    for _, mode in ipairs({"exact", "rounded", "converted", "rejected"}) do
        local charge = mode == "converted" and 100 or 45.375
        stats.UltimateChargeCount.CurrentValue, stats.UltimateCharge.CurrentValue = 1, charge
        local resourceRow = Resources.capture(pawn, bp, tier)
        local saved = Resources.decode(resourceRow, tier)
        stats.UltimateCharge.CurrentValue, stats.SpiritShadow.CurrentValue, medicine.CurrentTime = 0, 0, 0
        local writes, blocked = 0, true
        practice.setAttributeValue = function(player, field, value)
            if field == "SpiritShadow" and blocked then return end
            if field == "UltimateCharge" then
                writes = writes + 1
                if mode == "rejected" then error("native write failed") end
                if mode == "rounded" then value = math.floor(value) end
                if mode == "converted" then
                    stats.UltimateChargeCount.CurrentValue = stats.UltimateChargeCount.CurrentValue + 1
                    value = 0
                end
            end
            write(player, field, value)
        end
        local ok, why = pcall(Resources.restore, pawn, session, nil, saved)
        assert(not ok and why:find("SpiritShadow", 1, true), tostring(why))
        blocked = false
        Resources.restore(pawn, session, nil, saved)
        assert(writes == 1 and stats.UltimateChargeCount.CurrentValue == 1)
        assert(stats.SpiritShadow.CurrentValue == 4 and medicine.CurrentTime == 2)
        assert(stats.UltimateCharge.CurrentValue == (mode == "exact" and charge or mode == "rounded" and 45 or 0))
        assert(saved.UltimateCharge == charge)
        -- A fresh resume of the same file gets a fresh attempt.
        practice.setAttributeValue = write
        Resources.restore(pawn, session, nil, Resources.decode(resourceRow, tier))
        assert(stats.UltimateCharge.CurrentValue == charge)
    end
end
local required = Resources.decode(row, "mingzhu")
practice.setAttributeValue = noop
stats.Health.CurrentValue, stats.UltimateChargeCount.CurrentValue = required.Health, 0
local ok, why = pcall(Resources.restore, pawn, session, nil, required)
assert(not ok and why:find("UltimateChargeCount", 1, true), "usable charges must still be verified")
practice.setAttributeValue = write
print("PASS all tier floors, checkpoint writes, resource restores, death, overtime, and legacy checkpoint rotation")
