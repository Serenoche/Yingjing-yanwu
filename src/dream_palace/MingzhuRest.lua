local Config = require("MingzhuConfig")
local Medicine = require("ChallengeMedicine")
local State = require("MingzhuRestState")
local Rest = {}
local replace = "/Script/ProjectPBZ.PBZBackPackSubsystem:ReplaceMedicineByIndex"

function Rest.station(palace)
    return Config.isActive(palace) and not palace.practiceFloor and not palace.testRange
        and palace.floor >= 5 and palace.floor < palace.total and palace.floor % 5 == 0
end

function Rest.notice(palace)
    local supply = palace.floor % 10 == 0 and "已补给" or "已保存"
    return ("第 %d 层%s  ·  ESC／手柄菜单换装  ·  进入传送门确认配装"):format(palace.floor, supply)
end

local function name(id)
    return type(id) == "string" and id or id:ToString()
end
local function bottleFull(bp, id)
    if id == "" or id:lower() == "none" then return false end
    local maximum = bp:GetMedicineTotalMaxUsage(FName(id))
    local info = State.medicine(bp, id)
    return maximum > 0 and info.CurrentTime >= maximum and info.DisplayTime >= maximum
end

function Rest.enter(palace, pawn)
    if palace.mingzhuStation then return true end
    local ready = palace.menu:restrict(false)
    if not ready then return false end
    local session = Medicine.new(pawn)
    local bp = session:backpack(pawn)
    local station = { address = bp:GetAddress(), depth = 0 }
    station.pre, station.post = RegisterHook(replace, function(context, slot, incoming, refill)
        if palace.closed or palace.playerDied or palace.mingzhuStation ~= station
            or palace.state ~= "gate" or not palace.ownsArena() then return end
        local current = context:get()
        if not current:IsValid() or current:GetAddress() ~= station.address then return end
        station.depth = station.depth + 1
        if station.depth ~= 1 then return end
        local index = slot:get()
        if index ~= 0 and index ~= 1 then return end
        local old, new = name(current:GetMedicineByIndex(index)), name(incoming:get())
        if new == "" or new:lower() == "none" or new == old
            or new == name(current:GetMedicineByIndex(1 - index)) then return end
        if bottleFull(current, old) then refill:set(true) end
    end, function(context)
        if palace.mingzhuStation ~= station or station.depth == 0 then return end
        local current = context:get()
        if current:IsValid() and current:GetAddress() == station.address then station.depth = station.depth - 1 end
    end)
    assert(station.pre and station.post, "冥主换药接口未就绪")
    palace.mingzhuStation = station
    palace.menu.mingzhuMedicineConfirm = true
    return true
end

function Rest.close(palace)
    local station = palace.mingzhuStation
    palace.mingzhuStation = nil
    if palace.menu then palace.menu.mingzhuMedicineConfirm = nil end
    if station then pcall(UnregisterHook, replace, station.pre, station.post) end
end

function Rest.save(palace, pawn)
    local equipment, reason = require("ArenaLoadout").capture(pawn)
    if not equipment then return false, reason end
    local skills = require("AbilityChallenge").capture(pawn)
    local bp = Medicine.new(pawn):backpack(pawn)
    local row = State.capture(pawn, bp)
    local noMedicine
    if palace.profileBase and palace.floor >= 21 then noMedicine = palace:noMedicine() end
    palace.mingzhuRevision = require("BloodyPalaceProgress").save(palace.path, palace.floor,
        palace.milliseconds, equipment, skills, false, palace.externalAid, noMedicine, palace.rewardMilliseconds,
        nil, nil, {row = row, previousRevision = palace.mingzhuRevision})
    palace.checkpointFloor, palace.equipment, palace.skills = palace.floor, equipment, skills
    return true
end

function Rest.resume(palace, pawn)
    local saved = assert(palace.checkpoint.mingzhuRest, "冥主存点缺少资源记录")
    local ok, why = pcall(State.restore, pawn, Medicine.new(pawn), palace.menu.controller, saved)
    if ok then palace.mingzhuRevision = palace.checkpoint.mingzhuRevision end
    return ok, why
end

return Rest
