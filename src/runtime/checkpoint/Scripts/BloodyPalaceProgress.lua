local Roster = require("BloodyPalaceRoster")
local Encounters = require("EncounterCatalog")
local PressurePolicy = require("DreamPalacePressurePolicy")
local Balance = require("DreamPalaceBalance")
local Signals = require("ChallengeSignals")
local Progress = { playerCycle = Roster.playerCycle, difficulty = require("DreamPalaceProfile").combatDifficulty,
    count = #Roster.waves, testRange = Roster.testRange, performanceTrace = Roster.performanceTrace == true }

local SAVE_NAME = "PBZDreamPalace"
local LOADOUT_NAME = SAVE_NAME .. "Loadout"
local HEADER = SAVE_NAME .. "/1"
local AID_RECORD = "#external-aid\t1"
local MEDICINE_RECORD = "_PBZDreamPalaceMedicineClean"
local PLAYER_HEALTH = "/Game/RenewalContent/Prototypes/Character/BP_RenewalPlayer.BP_RenewalPlayer_C:Health Post Func"
local GROUPS = { { "mainWeapons", 2 }, { "shadowWeapons", 2 }, { "accessories", 6 }, { "medicines", 2 } }
local LIMIT = 8192

local function killRewardKind(selection, sourceFloor)
    if PressurePolicy.namedElites[selection.id] then return "killNamedElite" end
    -- Some ordinary ranged profiles are promoted by the floor's placement.
    local eliteCycle = sourceFloor <= 10 and 1 or 2
    if selection.id:sub(1, 1) == "E" or selection.enemyCycle == eliteCycle then return "killElite" end
    return "killOrdinary"
end

function Progress.floor(index, tier)
    if tier == "mingzhu" then return require("MingzhuEncounters").floor(index) end
    local floor = assert(Roster.waves[index], "血宫场次无效")
    local id = "bloody_palace_floor_" .. index
    local sourceFloor = floor.sourceFloor or index
    local pressureFloor = sourceFloor >= PressurePolicy.firstFloor and (not floor.members or Progress.isNamedElite(sourceFloor))
        and sourceFloor or nil
    local entry = { id = id, name = floor.label, category = "bloody-palace", categoryName = "血宫",
        stages = {}, statCycles = floor.statCycles, pressureFloor = pressureFloor }
    if floor.members then
        local members = {}
        for _, selection in ipairs(floor.members) do
            local mob = assert(Roster.mobs[selection.id], "血宫杂兵不存在：" .. selection.id)
            members[#members + 1] = { id = selection.id, name = mob.name, classPath = mob.classPath,
                regularMob = true, enemyCycle = selection.enemyCycle,
                killReward = killRewardKind(selection, sourceFloor),
                applyPressure = pressureFloor and PressurePolicy.namedElites[selection.id],
                statCycles = Balance.mobStatCycles(sourceFloor, selection) }
        end
        entry.name = #members == 1 and members[1].name or ("%s · %d 人"):format(floor.label, #members)
        entry.stages[1] = { members = members, regularMobs = true }
        return entry, members[1].enemyCycle, false
    end
    for _, selection in ipairs(floor.stages) do
        local members, names = {}, {}
        for _, id in ipairs(selection.members or { selection.id }) do
            local source, reason = Encounters.resolve(id)
            assert(source and source.selectable and #source.stages == 1 and #source.stages[1].members == 1,
                reason or "血宫首领不可用：" .. id)
            members[#members + 1], names[#names + 1] = source.stages[1].members[1], source.name
        end
        entry.stages[#entry.stages + 1] = { members = members,
            name = table.concat(names, "＋"), enemyCycle = selection.enemyCycle }
    end
    if floor.preset then
        local preset, reason = Encounters.resolve(floor.preset)
        assert(preset and preset.selectable, reason or "血宫连战不可用：" .. floor.preset)
        entry.id, entry.name = preset.id, preset.name
    elseif #entry.stages == 1 and floor.stages[1].id then
        entry.id, entry.name = floor.stages[1].id, entry.stages[1].name
    end
    return entry, entry.stages[1].enemyCycle, floor.restore
end

local intervals = {
    nightmare = { save = 20, restore = 20 }, sunk = { save = 10, restore = 10 },
    deep = { save = 10, restore = 10 }, entry = { save = 1, restore = 10 },
}

function Progress.isCheckpoint(index, tier)
    if tier == "mingzhu" then
        local floor = require("MingzhuRoster").waves[index]
        return floor ~= nil and floor.checkpoint == true
    end
    if tier then
        return index > 0 and index < Progress.count and index % intervals[tier].save == 0
    end
    local floor = Roster.waves[index]
    return floor ~= nil and floor.checkpoint == true
end

function Progress.isRecoveryFloor(index, tier)
    if tier == "mingzhu" then return require("MingzhuRoster").waves[index].restore end
    return index > 0 and index <= Progress.count and index % intervals[tier].restore == 0
end

function Progress.isNamedElite(index)
    return Roster.namedEliteFloors and Roster.namedEliteFloors[index] == true
end

function Progress.sourceFloor(index)
    local floor = assert(Roster.waves[index], "血宫场次无效")
    return floor.sourceFloor or index
end

function Progress.elapsed(startedAt, endedAt)
    if not startedAt then return 0 end
    return math.floor(math.max(0, endedAt - startedAt) * 1000 + .5)
end

function Progress.format(milliseconds)
    local seconds = math.floor(milliseconds / 1000)
    return ("%02d:%02d.%03d"):format(math.floor(seconds / 60), seconds % 60, milliseconds % 1000)
end

function Progress.paths(profile, loadoutMemoryPath)
    local accountPreferences = loadoutMemoryPath and loadoutMemoryPath:match("^(.*[/\\])")
    return (accountPreferences or (profile .. "/")) .. SAVE_NAME .. ".tsv",
        accountPreferences and accountPreferences .. LOADOUT_NAME .. ".tsv"
end

local function read(path, allowDamaged)
    local file, reason, code = io.open(path, "rb")
    if not file then
        if code == 2 then return nil end
        error(reason or "无法读取血宫存档", 0)
    end
    local bytes, detail = file:read(LIMIT + 1)
    assert(file:close() and not detail, detail or "无法关闭血宫存档")
    bytes = bytes or ""
    assert(allowDamaged or #bytes <= LIMIT, "血宫存档长度无效")
    return bytes
end

local function decode(bytes, assist, blueprintTotal, tier, allowLegacy)
    assert(#bytes <= LIMIT, "血宫存档长度无效")
    assert(bytes:sub(-1) == "\n", "血宫存档未完整写入")
    local rows = {}
    for line in bytes:gmatch("([^\n]*)\n") do rows[#rows + 1] = line end
    local cleared = tonumber(rows[2])
    local mingzhu = tier == "mingzhu"
    local total = mingzhu and #require("MingzhuRoster").waves or blueprintTotal or Progress.count
    local validFloor = cleared and cleared % 1 == 0 and cleared >= 1 and cleared < total
        and (assist or Progress.isCheckpoint(cleared, tier)
            or allowLegacy and not mingzhu and Progress.isCheckpoint(cleared))
    assert(rows[1] == HEADER and rows[2] == tostring(cleared) and validFloor,
        "血宫存档版本或场次不匹配")
    local time = rows[3]
    assert(time and time:match("^%d+$") and #time <= (blueprintTotal and 16 or 10)
        and tonumber(time) <= 9007199254740991, "血宫存档用时无效")
    local externalAid = rows[#rows] == AID_RECORD
    local lastSkill = externalAid and #rows - 1 or #rows
    local reward = rows[lastSkill] and rows[lastSkill]:match("^#time%-rewards\t(%d+)$")
    if reward then
        assert(#reward <= 10, "浊梦存点奖励时间无效")
        lastSkill = lastSkill - 1
    end
    local rest
    if mingzhu or tier == "entry" then
        rest = require("MingzhuRestState").decode(rows[lastSkill], tier)
        assert(not mingzhu or rest, "冥主存点缺少资源记录")
        if rest then lastSkill = lastSkill - 1 end
    end
    local equipment, ability, cursor = { version = 1 }, {}, 4
    for _, group in ipairs(GROUPS) do
        local slots = {}
        for index = 1, group[2] do
            local id = assert(rows[cursor], "血宫存档缺少配装")
            assert(#id <= 160 and id:match("^[A-Za-z0-9_%-]+$"), "血宫存档配装无效")
            slots[index] = id ~= "-" and id or false
            cursor = cursor + 1
        end
        equipment[group[1]] = slots
    end
    assert(equipment.mainWeapons[1] or equipment.mainWeapons[2], "血宫存档缺少主武器")
    assert(lastSkill >= cursor, "血宫存档缺少技能配置")
    for index = cursor, lastSkill do
        local id, level = rows[index]:match("^([A-Za-z0-9_]+)\t(%d%d?)$")
        assert(id and not ability[id] and tonumber(level) <= 30, "血宫存档技能无效")
        ability[id] = tonumber(level)
    end
    local noMedicine
    if ability[MEDICINE_RECORD] ~= nil then
        assert(ability[MEDICINE_RECORD] == 0 or ability[MEDICINE_RECORD] == 1, "浊梦用药记录无效")
        noMedicine = ability[MEDICINE_RECORD] == 1
        ability[MEDICINE_RECORD] = nil
    end
    return { cleared = cleared, milliseconds = tonumber(rows[3]), equipment = equipment,
        mingzhuRest = mingzhu and rest or nil, mingzhuRevision = mingzhu and bytes or nil,
        assistRest = tier == "entry" and rest or nil,
        ability = ability, externalAid = externalAid, noMedicine = noMedicine, rewardMilliseconds = tonumber(reward) or 0 }
end

local function blueprintCopy(bytes, assist, total)
    if not bytes then return nil end
    local ok, result = pcall(decode, bytes, assist, total)
    if ok then return result end
    return nil, result
end

function Progress.load(path, assist, blueprintTotal, tier)
    if blueprintTotal and read(path .. ".ended", true) then return nil end
    local current = read(path, blueprintTotal)
    if blueprintTotal then
        local saved, problem = blueprintCopy(current, assist, blueprintTotal)
        if saved then return saved end
        local backup = read(path .. ".previous", true)
        if backup then return decode(backup, assist, blueprintTotal) end
        if problem then error(problem, 0) end
        return nil
    end
    local bytes = current or read(path .. ".previous")
    if bytes then return decode(bytes, assist, nil, tier, true) end
end

local function discardCopies(path, verifiedBlueprint)
    local copies = {}
    for _, candidate in ipairs({ path .. ".previous", path }) do
        local bytes = read(candidate, verifiedBlueprint)
        if bytes then
            -- Blueprint admission has already matched the complete .rules signature.
            assert(verifiedBlueprint or bytes:sub(1, #HEADER + 1) == HEADER .. "\n", "血宫存档标识无法识别")
            copies[#copies + 1] = candidate
        end
    end
    for _, candidate in ipairs(copies) do
        assert(os.remove(candidate), "无法清除血宫续打存档")
    end
end

function Progress.discard(path, verifiedBlueprint)
    if not verifiedBlueprint then return discardCopies(path, false) end
    -- A locked primary or backup must not make a finished run resumable.
    -- Keep the marker through cleanup and until a new run has saved its first floor.
    local marker = io.open(path .. ".ended", "ab")
    local marked = marker and marker:close()
    local ok, reason = pcall(discardCopies, path, true)
    if not ok then
        if not marked then error(reason, 0) end
        print("[PBZBloodyPalace] 蓝图已结束，存点清理将在下轮保存时重试：" .. tostring(reason) .. "\n")
    end
end

-- Health Post Func can run before the passive applies its action tag. A zero
-- crossing starts observation only. The normal settlement owns save cleanup.
-- Use game seconds so a pause or hit stop cannot exhaust the handoff window.
local DEATH_HANDOFF, ZERO_ONLY = 0.5, 1.5

local function pendingDeath(palace, pawn, dead, log)
    local pending = palace.pendingDeath or {}
    palace.pendingDeath = pending
    pending.dead = dead
    local tag = Signals.playerRebirth(pawn)
    if tag then
        if pending.tag ~= tag then
            log(("death deferred; floor=%s; tag=%s"):format(tostring(palace.floor), tag))
        end
        pending.tag, pending.since = tag, nil
    end
    return pending, tag
end

local function nativeDead(pawn)
    local asc = pawn.AbilitySystemComponent
    return asc and asc:IsValid() and asc:GetGameplayTagCount({ TagName = FName("CharacterState.Dead") }) > 0
end

-- Shared by the service tick and the last look at the old pawn on travel.
-- Never transfer an old pawn's zero HP or remaining grace to its replacement.
function Progress.playerState(palace, pawn, now, departing, log)
    local previous = palace.pendingDeath
    if not pawn or not pawn:IsValid() or (departing and pawn:IsActorBeingDestroyed()) then
        if departing and previous and previous.dead and not previous.tag then return "dead" end
        return "unavailable"
    end
    local dead = nativeDead(pawn)
    local attrs = pawn.AttributeSetBase
    local hp = attrs and attrs:IsValid() and attrs.Health.CurrentValue or nil
    if not dead and (not hp or hp > 0) then
        if previous and hp then
            palace.pendingDeath = nil
            log(("death cancelled; floor=%s; hp=%.2f"):format(tostring(palace.floor), hp))
        end
        return previous and not hp and "pending" or "alive"
    end
    local pending, active = pendingDeath(palace, pawn, dead, log)
    if active then return "pending" end
    -- A map exit may be the native death respawn. Zero HP alone is ambiguous
    -- on teardown, particularly during a handoff from action to recovery.
    if departing and dead and not pending.tag then return "dead" end
    pending.since = pending.since or now
    if now - pending.since < (dead and DEATH_HANDOFF or ZERO_ONLY) then return "pending" end
    return "dead"
end

function Progress.watchDeath(palace, pawn, log)
    if palace.practiceFloor or palace.testRange or (palace.tier and palace.tier.assist)
        or type(RegisterHook) ~= "function" then return end
    local address = pawn:GetAddress()
    local ok, pre, post = pcall(RegisterHook, PLAYER_HEALTH, function(context, after, before)
        if palace.closed or not palace.arenaEntered or palace.state == "result" then return end
        local observed, reason = pcall(function()
            local actor = context:get()
            if not actor:IsValid() or actor:GetAddress() ~= address or actor:IsActorBeingDestroyed() then return end
            if after:get() > 0 then
                -- A second lethal hit may arrive before the next service tick.
                if palace.pendingDeath and actor.AttributeSetBase.Health.CurrentValue > 0 then
                    palace.pendingDeath = nil
                    log(("death cancelled; floor=%s; hp=%.2f"):format(tostring(palace.floor), after:get()))
                end
            elseif before:get() > 0 and actor.AttributeSetBase.Health.CurrentValue <= 0 then
                pendingDeath(palace, actor, nativeDead(actor), log)
            end
        end)
        if not observed then log("checkpoint death notification: " .. tostring(reason)) end
    end)
    if ok and pre ~= nil and post ~= nil then
        return function() pcall(UnregisterHook, PLAYER_HEALTH, pre, post) end
    end
end

function Progress.save(path, cleared, milliseconds, equipment, ability, assist, externalAid, noMedicine, rewardMilliseconds, blueprintTotal, replaceBlueprint, station)
    local rows = { HEADER, tostring(cleared), tostring(milliseconds) }
    for _, group in ipairs(GROUPS) do
        for index = 1, group[2] do rows[#rows + 1] = equipment[group[1]][index] or "-" end
    end
    local skills = {}
    for id, level in pairs(ability) do skills[#skills + 1] = id .. "\t" .. level end
    table.sort(skills)
    for _, row in ipairs(skills) do rows[#rows + 1] = row end
    if noMedicine ~= nil then rows[#rows + 1] = MEDICINE_RECORD .. "\t" .. (noMedicine and "1" or "0") end
    if station and station.row then rows[#rows + 1] = station.row end
    if rewardMilliseconds then rows[#rows + 1] = ("#time-rewards\t%d"):format(rewardMilliseconds) end
    if externalAid then rows[#rows + 1] = AID_RECORD end
    local bytes = table.concat(rows, "\n") .. "\n"
    local tier = station and (station.tier or "mingzhu")
    decode(bytes, assist, blueprintTotal, tier)
    local backup = path .. ".previous"
    local restart = blueprintTotal and replaceBlueprint
    local ended = blueprintTotal and read(path .. ".ended", true)
    if ended then
        assert(restart, "本轮蓝图已结束，无法写入旧进度")
        discardCopies(path, true)
    end
    local current, previous = read(path, blueprintTotal), read(backup, blueprintTotal)
    local existing = current or previous
    if existing == bytes and not (restart and previous) then return bytes end
    local keepBackup = false
    if blueprintTotal and existing then
        local saved, problem = blueprintCopy(current, assist, blueprintTotal)
        if not saved then
            local fallback, backupProblem = blueprintCopy(previous, assist, blueprintTotal)
            saved, keepBackup = fallback, fallback ~= nil
            if not saved and not restart then error(backupProblem or problem, 0) end
            if keepBackup and previous == bytes and not restart then return end
        end
        assert(restart or (saved.cleared < cleared and saved.milliseconds <= milliseconds), "血宫续打存档已有更新的进度")
    elseif existing then
        local saved = decode(existing, assist, nil, tier, true)
        local sameStation = station and saved.mingzhuRest and existing == station.previousRevision
            and saved.cleared == cleared and saved.milliseconds == milliseconds
        assert(sameStation or saved.cleared < cleared and saved.milliseconds <= milliseconds, "血宫续打存档已有更新的进度")
        if previous and current then decode(previous, assist, nil, tier, true) end
    end
    local temporary = path .. ".tmp-" .. os.time() .. "-" .. tostring({}):gsub("[^%x]", "")
    local ok, failure = pcall(function()
        local file = assert(io.open(temporary, "wb"))
        local written, why = file:write(bytes)
        local flushed, closed = file:flush(), file:close()
        assert(written and flushed and closed, why or "无法写入血宫存档")
        assert(read(temporary) == bytes, "血宫存档写入回读不一致")
        assert(read(path, blueprintTotal) == current and read(backup, blueprintTotal) == previous, "血宫续打存档写入期间发生变化")
        if blueprintTotal then
            assert(read(path .. ".ended", true) == ended, "蓝图续打状态在写入期间发生变化")
        end
        -- Windows cannot rename over an existing file. Keep the last good
        -- checkpoint readable through either path if a write is interrupted.
        if restart and existing then
            -- Keep the old run readable until the new first floor is durable.
            -- Once it becomes authoritative, neither filename may expose the old run.
            if keepBackup then
                if current then assert(os.remove(path), "无法替换损坏的蓝图存点") end
                assert(os.rename(backup, path), "无法恢复蓝图续打备份")
                current, previous = true, nil
            end
            if previous then assert(os.remove(backup), "无法轮换蓝图续打备份") end
            assert(os.rename(temporary, backup), "无法写入新一轮蓝图存点")
            if current then assert(os.remove(path), "无法替换上一轮蓝图存点") end
            assert(os.rename(backup, path), "无法提交蓝图存点")
            return
        elseif current and keepBackup then
            assert(os.remove(path), "无法替换损坏的蓝图存点")
        elseif current then
            if previous then assert(os.remove(backup), "无法轮换血宫续打备份") end
            assert(os.rename(path, backup), "无法备份血宫续打存档")
        end
        assert(os.rename(temporary, path), "无法提交血宫存档")
        if ended then assert(os.remove(path .. ".ended"), "无法启用新一轮蓝图存点") end
    end)
    if not ok then os.remove(temporary); error(failure, 0) end
    return bytes
end

function Progress.record(path, cleared, milliseconds, result)
    local file = assert(io.open(path .. ".results", "ab"))
    local written = file:write(("%s\t%d\t%d\t%s\n"):format(os.date("!%Y-%m-%dT%H:%M:%SZ"), cleared, milliseconds, result))
    local flushed, closed = file:flush(), file:close()
    assert(written and flushed and closed, "无法记录血宫结果")
end

return Progress
