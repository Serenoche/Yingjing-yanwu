local rows = require("MingzhuRoster")
local eliteCycles = rows.eliteCycles
local Encounters = require("EncounterCatalog")
local namedElites = require("DreamPalacePressurePolicy").namedElites
local bossNames = {MoTian = "超级叶师傅·魔渊", YuCong = "混沌魔偶·玉琮（三色）"}
local M = {}
local mobs = {}
for id, mob in pairs(require("BloodyPalaceRoster").mobs) do mobs[id] = mob end
for _, mob in ipairs(require("TrainingMobCatalog")) do mobs[mob.id] = mob end

local function mobMember(id)
    local mob = assert(mobs[id], "冥主杂兵不存在：" .. id)
    local kind = namedElites[id] and "killNamedElite" or id:sub(1, 1) == "E" and "killElite" or "killOrdinary"
    return { id = id, name = mob.name, classPath = mob.classPath, regularMob = true,
        enemyCycle = eliteCycles.shachi, statCycles = eliteCycles, killReward = kind, applyPressure = namedElites[id] == true }
end

local function bossMember(suffix)
    local id = "BP_Monster_" .. suffix
    local source, reason = Encounters.resolve(id)
    -- The duel menu hides the original three-form body in favour of its P1 variant.
    local allowed = source and (source.selectable or (suffix == "YuCong" and source.legacy))
    assert(allowed and #source.stages == 1 and #source.stages[1].members == 1,
        reason or "冥主首领不可用：" .. id)
    local member = source.stages[1].members[1]
    if not bossNames[suffix] then return member end
    local named = {}
    for key, value in pairs(member) do named[key] = value end
    named.name = bossNames[suffix]
    return named
end

function M.floor(index)
    local wave = assert(rows.waves[index], "冥主层数无效")
    local enemyCycle = wave.regular and 3 or 4
    local entry = { id = "bloody_palace_floor_" .. index, category = "bloody-palace", categoryName = "冥主",
        stages = {}, statCycles = wave.statCycles, pressureFloor = 100 }
    local stageNames = {}
    for _, group in ipairs(wave.groups) do
        local members, names = {}, {}
        local count = 0
        for slot, id in ipairs(group) do
            local member = mobs[id] and mobMember(id) or bossMember(id)
            members[slot] = member
            count = count + 1
            if group[slot + 1] ~= id then
                names[#names + 1] = count > 1 and ("%s×%d"):format(member.name, count) or member.name
                count = 0
            end
        end
        local name = table.concat(names, "＋")
        entry.stages[#entry.stages + 1] = {
            members = members, name = name, enemyCycle = enemyCycle, regularMobs = wave.regular, mingzhu = true,
        }
        stageNames[#stageNames + 1] = name
    end
    entry.name = table.concat(stageNames, " → ")
    if wave.preset then
        local source, reason = Encounters.resolve(wave.preset)
        assert(source and source.selectable, reason or "冥主连战不可用：" .. wave.preset)
        entry.id, entry.name = source.id, source.name
    elseif not wave.regular and #entry.stages == 1 and #entry.stages[1].members == 1 then
        entry.id = entry.stages[1].members[1].id
    end
    return entry, enemyCycle, not wave.regular
end

return M
