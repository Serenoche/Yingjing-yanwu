-- Run against the staged checkpoint modules. No account or game objects needed.
local Palace = require("BloodyPalace")
local function noop() end
local function fight(tier, floor, practice)
    local p = Palace.new(".", noop, nil, nil, nil, {tier=tier, practice=practice and floor or nil})
    p.floor, p.state = floor, "combat"
    local q = {entry=p:floorEntry(floor), stageIndex=1, startedAt=0, observer={close=noop, currentRecords={}}}
    return p, q
end

local function checkCombat(tier, multiplier)
    local p, q = fight(tier, 1)
    local initial = p:remaining(q, 0)
    local total = 0
    for i, event in ipairs({
        {"guard", "normal", "guard", 1000 * multiplier},
        {"dodge", "normal", "dodge", 1000 * multiplier},
        {"guard", "blue", "precision", 3000 * multiplier},
        {"dodge", "red", "precision", 3000 * multiplier},
        {"execution", "normal", "execution", 10000},
    }) do
        local kind, color, category, amount = table.unpack(event)
        assert(p:creditDefense(q, kind, i, i, color, kind, "fixture"))
        local hud = p.rewards[#p.rewards]
        assert(hud.kind == category and hud.amount == amount, tier .. " " .. category)
        total = total + amount
        assert(p.combatBonus == total and p.rewardMilliseconds == total)
        assert(p:remaining(q, i) == initial + total - i * 1000)
    end
    q.observer.currentRecords = {
        {dead=true, killReward="killOrdinary", endedAt=6},
        {dead=true, killReward="killElite", endedAt=7},
        {dead=true, killReward="killNamedElite", endedAt=8},
    }
    p:creditKills(q, 8, 8)
    p:creditKills(q, 8, 8)
    total = total + 21000
    assert(p.rewardMilliseconds == total and p.combatBonus == total)
    p:clearRound(q, {endedAt=9, damageTaken=0}, 9, 9)
    local expected = total + 15000 + 30000 * multiplier
    assert(p.floorResult.reward == expected and p.rewardMilliseconds == expected)
    assert(p:remaining(q, 9) == initial + expected - 9000)
end

local function checkFloor(tier, floor, clear, clean)
    local p, q = fight(tier, floor)
    local initial = p:remaining(q, 0)
    local sample = {endedAt=2, damageTaken=clean and 0 or 1}
    -- Defeating a boss in a group, or clearing a non-final wave, pays nothing by itself.
    for i, stage in ipairs(q.entry.stages) do
        q.stageIndex = i
        q.observer.currentRecords = {}
        for index, member in ipairs(stage.members) do
            q.observer.currentRecords[index] = {dead=true, endedAt=1, killReward=member.killReward}
            p:creditKills(q, 1, 1)
            assert(p.rewardMilliseconds == 0)
        end
        if i < #q.entry.stages then
            p:onStageDefeated(q, sample, 1)
            assert(#p.rewards == 0 and p.rewardMilliseconds == 0)
        end
    end
    p:clearRound(q, sample, 2, 2)
    local expected = clear + (clean or 0)
    assert(#p.rewards == (clean and 2 or 1) and p.rewards[1].amount == clear)
    if clean then assert(p.rewards[2].kind == "clean" and p.rewards[2].amount == clean) end
    assert(p.rewardMilliseconds == expected and p.floorResult.reward == expected)
    assert(p:remaining(q, 2) == initial + expected - 2000)
end

checkCombat("mingzhu", 2)
checkFloor("mingzhu", 5, 45000)
checkFloor("mingzhu", 23, 45000, 60000)
checkFloor("mingzhu", 15, 60000, 60000)
checkFloor("mingzhu", 30, 60000)
for _, tier in ipairs({"nightmare", "sunk", "deep", "entry"}) do
    checkCombat(tier, 1)
    checkFloor(tier, 20, 35000, 30000)
    checkFloor(tier, 80, 50000)
    checkFloor(tier, 101, 75000, 30000)
end
checkCombat("mingzhu", 2)

local p, q = fight("mingzhu", 5, true)
assert(not p:creditDefense(q, "guard", 1, 1, "blue", "guard", "fixture"))
p:clearRound(q, {damageTaken=0, endedAt=2}, 2, 2)
assert(p.floorResult.reward == 0 and p.rewardMilliseconds == 0 and #p.rewards == 0)
print("Dream Palace combat, floor and no-hit rewards passed for all five tiers and warmup")
