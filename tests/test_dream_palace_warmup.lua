-- Run with an assembled checkpoint Scripts directory in package.path. The
-- game-facing dependencies below stand in for scene actors, input and saves.
local Palace = require("BloodyPalace")
local Challenge = require("Challenge")
local Profile = require("DreamPalaceProfile")
local Progress = require("BloodyPalaceProgress")
local Timer = require("DreamPalaceTimer")
local CombatHud = require("DreamPalaceCombatHud")
local base = assert(..., "supply a temporary account directory") .. "/PBZDreamPalace.tsv"
local noop = function() end
local yes = function() return true end
local now, paused, writes = 0, false, 0
local pawn = {IsValid=yes, GetAddress=function() return 17 end}
local gameplay = {
    IsGamePaused=function() return paused end,
    GetRealTimeSeconds=function() return now end,
    GetPlayerController=function() return nil end,
}
local function countWrite() writes = writes + 1; return true end
Profile.log, Profile.logReached, Progress.record, Progress.discard, Progress.save =
    countWrite, countWrite, countWrite, countWrite, countWrite

local function open(tier, floor, practice)
    local p = Palace.new(base, function() return false end, nil, nil, nil,
        {tier=tier.id, practice=practice and floor or nil, base=base})
    p.menu = {update=yes, holdPlayer=noop, releasePlayer=noop}
    p.prepared = true
    local q = setmetatable({palace=p, scene={}, updateMenuOnly=noop, clearStage=noop,
        closeTransition=noop, difficulty={update=yes}, updateMounts=noop}, Challenge)
    p:bellAction(q, "palace-start", 0)
    assert(p.state == "launching")
    if practice then assert(p.floor == floor) end
    p.floor, p.state, p.arenaEntered, p.pawn = floor, "combat", true, pawn
    q.entry, q.stageIndex, q.mode = Progress.floor(floor, tier.id), 1, "bloody-palace"
    q.status, q.awake, q.boss, q.bosses, q.pawnAddress = "ready", true, pawn, {pawn}, pawn:GetAddress()
    q.observer = {currentRecords={}, sample={engaged=true, damageTaken=0}, close=noop}
    function q.observer:read() return self.sample end
    return p, q
end

local function tick(q, time)
    now = time
    q:tick(gameplay, {}, pawn, time)
end

local function checkFloorCard(result)
    FText = function(value) return value end
    local card = {}
    for _, name in ipairs({"title", "rewardLabel", "reward", "spent", "totalLabel", "total"}) do
        card[name] = {
            text = "previous", SetText = function(self, text) self.text = text end,
            SetVisibility = function(self, visibility) self.visibility = visibility end,
        }
    end
    CombatHud.setFloorResult(card, result)
    assert(card.reward.text == "不限时" and card.spent.text == Timer.format(result.spent, true))
    for _, field in ipairs({card.totalLabel, card.total}) do
        assert(field.text == "" or field.visibility == 1, "warmup displayed a net time balance")
    end
end

for _, tier in ipairs(Profile.tiers) do
    writes = 0
    local p, q = open(tier, 1, true)
    tick(q, 10)
    assert(q.startedAt == 10)
    local initial = tier.initial or Timer.initial
    local expiry = 10 + initial / 1000
    local entry = q.entry
    q.entry = {stages={{regularMobs=true}}}
    q.observer.currentRecords = {{dead=true, killReward="killOrdinary", endedAt=11}}
    p.hasMobKillRewards = true
    p:creditDefense(q, "guard", 11, 11, "red", "guard", "fixture")
    p:creditKills(q, 11, 11)
    assert(#p.rewards == 0 and p.rewardMilliseconds == 0)
    q.entry, q.observer.currentRecords = entry, {}
    for _, at in ipairs({expiry - .01, expiry, expiry + 900, expiry + 86400}) do
        tick(q, at)
        assert(p.state == "combat" and not p.overtime, "warmup expired: " .. tier.id)
        assert(p:remaining(q, at) == 0)
        assert(p:hud(q, at).time == "不限时" and p:battleHud(q, at).unlimited)
    end
    assert(p:currentFloorTime(q, now) > initial)
    q.observer.sample.bossDead, q.observer.sample.endedAt = true, now
    tick(q, now)
    assert(p.state == "clearing" and p.floorResult.spent > initial)
    assert(p.floorResult.warmup and p.floorResult.reward == 0 and p.rewardMilliseconds == 0 and #p.rewards == 0)
    checkFloorCard(p.floorResult)
    tick(q, now + 1)
    assert(p.result == "success" and writes == 0, "warmup victory must stay out of formal records")

    p, q = open(tier, 1, true)
    tick(q, 10)
    q.observer.sample.playerDead = true
    tick(q, expiry + 350)
    assert(p.result == "failure" and p.settlement.failurePage.cause == "death")
    assert(p.settlement.report.remaining == "不限时" and writes == 0)

    -- The two timer entry points operate on different states. Defeat the first
    -- wave, then let its transition tick well past the original cutoff.
    local relay
    for floor = 1, tier.total or Progress.count do
        if #Progress.floor(floor, tier.id).stages > 1 then relay = floor; break end
    end
    p, q = open(tier, assert(relay), true)
    tick(q, 10)
    q.observer.sample.bossDead, q.observer.sample.endedAt = true, expiry - .01
    tick(q, expiry - .01)
    assert(p.state == "combat" and q.transitionStep == "waiting")
    paused = true
    tick(q, expiry + 300)
    assert(p.state == "combat" and q.transitionStep == "waiting")
    q.transitionStep, paused, q.stageIndex, q.observer.sample.bossDead = nil, false, 2, false
    tick(q, expiry + 315)
    assert(p.state == "combat" and not p.overtime and writes == 0)

    p, q = open(tier, 1, false)
    tick(q, 10)
    tick(q, expiry - .01)
    assert(p.state == "combat" and not p:battleHud(q, now).unlimited)
    tick(q, expiry + 1)
    if tier.assist then
        assert(p.state == "combat" and p.overtime and p:remaining(q, now) < 0)
    else
        assert(p.result == "failure" and p.settlement.failurePage.cause == "timeout")
    end
end
local mingzhu = Profile.tier("mingzhu") or (package.preload.MingzhuMoYuan and Profile.tiers[1])
if mingzhu then
    local p, q = open(mingzhu, 25, true)
    tick(q, 2)
    local observed = false
    p.mingzhuMoYuan = {defense=function(_, kind, at, color, route)
        assert(kind == "guard" and color == "red" and route == "perfect" and at == 3600)
        observed = true
    end}
    p:creditDefense(q, "guard", 3600, 3600, "red", "perfect", "fixture")
    assert(observed and #p.rewards == 0, "late MoYuan precision defense callback")
end
return #Profile.tiers
