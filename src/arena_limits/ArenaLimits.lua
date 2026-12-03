local Limits = {}
Limits.rules = {
    {"noRegen", "断息", "玩家无法自然回气"},
    {"enemyRegen", "喘息", "敌人脱离压制满 2 秒，每秒恢复 10% 杀气"},
    {"perfectGuard", "瞬格", "只有精准格挡和精准反制生效"},
    {"perfectDodge", "瞬闪", "闪避仅在精准判定时获得保护"},
    {"dodgeCost", "燃步", "每次闪避消耗杀气上限的 5%"},
    {"attackCost", "燃刃", "每次普通轻攻击额外消耗杀气上限的 3%"},
    {"noMedicine", "封药", "两个药槽的所有药品均无法使用"},
    {"noHit", "无伤", "敌方造成生命损失即判负，自身技能耗血除外"},
    {"shortStatus", "霸体", "敌人受到的持续异常缩短 80%"},
}

function Limits.allowed(mode)
    return mode == "practice" or mode == "challenge"
end

function Limits.copy(flags, mode)
    local selected = {}
    if Limits.allowed(mode) then
        for _, rule in ipairs(Limits.rules) do
            if flags and flags[rule[1]] == true then selected[rule[1]] = true end
        end
    end
    return selected
end

function Limits.names(flags)
    local names = {}
    for _, rule in ipairs(Limits.rules) do
        if flags and flags[rule[1]] then names[#names+1] = rule[2] end
    end
    return table.concat(names, "、"), #names
end

local function log(message)
    print("[PBZArenaLimitsR3] " .. tostring(message) .. "\n")
end

local remainingCleanup = {}
local cleanupScheduled = false
function Limits.retryCleanup()
    for part in pairs(remainingCleanup) do
        if pcall(part.close, part) then remainingCleanup[part] = nil end
    end
    return not next(remainingCleanup)
end

local function scheduleCleanup()
    if cleanupScheduled or not next(remainingCleanup) or type(LoopInGameThreadWithDelay) ~= "function" then return end
    cleanupScheduled = true
    local ok = pcall(LoopInGameThreadWithDelay, 500, function()
        if Limits.retryCleanup() then cleanupScheduled = false; return true end
        return false
    end)
    if not ok then cleanupScheduled = false end
end

function Limits.close(run)
    local parts = run.arenaLimitParts
    if not parts then return end
    for i = #parts, 1, -1 do
        local ok, why = pcall(parts[i].close, parts[i])
        if not ok then
            remainingCleanup[parts[i]] = true
            log("关闭词条将重试 " .. tostring(why))
        end
    end
    run.arenaLimitParts, run.arenaConduct, run.arenaEffects = nil, nil, nil
    run.arenaLimitFault = nil
    scheduleCleanup()
end

function Limits.open(run, pawn)
    local flags = run.arenaLimits
    if run.palace or not Limits.allowed(run.mode) or not flags or not next(flags) or run.arenaLimitParts then return end
    assert(Limits.retryCleanup(), "上一场难度限制正在清理")
    local parts = {}
    run.arenaLimitParts = parts
    local function start(part)
        parts[#parts+1] = part
        part:start()
        return part
    end
    local function failRule(reason)
        run.arenaLimitFault = reason
    end
    local ok, why = pcall(function()
        if flags.noHit and run.practice and run.practice:getState().damageMode ~= "off" then
            assert(run.practice:setDamageMode("off"))
        end
        if flags.noHit or flags.noMedicine then
            run.arenaConduct = start(require("ArenaLimitConduct").new(pawn,flags,log,
                function(source) return run:ownsNoHitEnemy(source,pawn) end))
        end
        if flags.noRegen or flags.enemyRegen or flags.shortStatus or flags.perfectDodge or flags.dodgeCost or flags.attackCost then
            run.arenaEffects = start(require("ArenaLimitEffects").new(pawn,flags,log,failRule))
        end
        if flags.perfectGuard or flags.dodgeCost then
            start(require("ArenaLimitActions").new(pawn,flags,log,failRule))
        end
    end)
    if not ok then Limits.close(run); error("难度限制启动失败：" .. tostring(why), 0) end
    log(("已应用 %s，阶段 %d"):format(Limits.names(flags), run.stageIndex))
end

function Limits.bindEnemies(run)
    if not run.arenaEffects or not (run.arenaLimits.enemyRegen or run.arenaLimits.shortStatus) then return end
    if not run.nativeSquad then run.arenaEffects:setEnemies(run.bosses); return end
    local actors = {}
    for _, actor in ipairs(run.bosses) do actors[#actors+1] = actor end
    for _, actor in ipairs(run.nativeSquad:activeSupports()) do actors[#actors+1] = actor end
    run.arenaEffects:setEnemies(actors)
end

function Limits.damaged(run)
    return run.arenaConduct and run.arenaConduct:wasDamaged()
end

return Limits
