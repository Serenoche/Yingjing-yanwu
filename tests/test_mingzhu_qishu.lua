-- Replay a lost death sample, cancellation and an address reused in the next wave.
local Signals = require("ChallengeSignals")
local Palace = require("BloodyPalace")
local hooks = {}
local function valid() return true end
local world = {IsValid=valid, GetAddress=function() return 100 end}
function FName(value) return {ToString=function() return value end} end
function StaticFindObject(path)
    if path:find("BP_RenewalNPC_C:On Dead", 1, true) then return {IsValid=valid} end
end
function RegisterHook(path, callback)
    local event = path:match(":(.+)$")
    assert(not hooks[event])
    hooks[event] = callback
    return 11, 12
end
function UnregisterHook(path, pre, post)
    assert(pre == 11 and post == 12)
    hooks[path:match(":(.+)$")] = nil
end
local function actor(id, name)
    return {
        IsValid=function(self) return not self.gone end,
        GetWorld=function() return world end,
        GetAddress=function() return id end,
        GetFName=function() return FName(name) end,
        AttributeSetBase={IsValid=valid, Health={CurrentValue=100}, Health_Max={CurrentValue=100}},
        AbilitySystemComponent={IsValid=valid, GetGameplayTagCount=function(_, tag)
            return tag.TagName:ToString() == "CharacterState.InCombat" and 1 or 0
        end},
    }
end
local function noop() end
for _, first in ipairs({1, 2}) do
    local other = 3 - first
    local pair = {actor(1, "A"), actor(2, "B")}
    local o = Signals.newEncounter(actor(3, "Player"), pair, nil, false)
    assert(next(hooks) == nil)
    o:watchQiShu()
    assert(o:read(0).engaged)
    hooks["On Dead"](pair[first])
    pair[first].gone = true
    local sample = o:read(1)
    assert(not sample.bossDead and not sample.bossMissing)
    assert(#o:livingGroup() == 1 and o:livingGroup()[1] == pair[other])
    pair[other].AttributeSetBase.Health.CurrentValue = 0
    assert(not o:read(2).bossDead)
    pair[other].gone = true
    assert(o:read(3).bossDead)

    local wave = {actor(1, "C"), actor(2, "D")}
    o:setBosses(wave, true)
    o:watchQiShu()
    pair[first].gone = false
    hooks["On Dead"](pair[first])
    assert(not o.currentRecords[first].deathHint)
    hooks["On Dead"](wave[first])
    hooks["On Dead Cancel"](wave[first])
    wave[first].AttributeSetBase.Health.CurrentValue = 0
    o:read(4)
    wave[first].gone = true
    sample = o:read(5)
    assert(sample.bossMissing and not sample.bossDead)
    local palace = Palace.new(".", noop, nil, nil, nil, {tier="mingzhu"})
    palace.floor, palace.state = 15, "combat"
    local run = {observer=o, entry=palace:floorEntry(15), stageIndex=2, startedAt=0}
    local stage = run.entry.stages[2]
    function run:resetPalaceOpening(retry)
        assert(retry.attempt == 1)
        self.reset = true
        o:close()
    end
    assert(palace:recoverQiShu(run, sample, 5) and not run.reset)
    hooks["On Dead"](wave[other])
    wave[other].gone = true
    sample = o:read(6)
    sample.damageTaken = 10
    assert(palace:recoverQiShu(run, sample, 6) and run.reset)
    local retry = run.entry.stages[2]
    assert(#stage.members == 2 and #retry.members == 1 and retry.members[1] == stage.members[first])
    assert(palace.qiShuDamaged and palace:currentFloorTime(run, 7) == 6000)
    assert(next(hooks) == nil)
end
print("Mingzhu floor 15 partner and wave recovery tests passed")
