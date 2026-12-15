-- The resource row is committed in the same replacement as equipment and time.
local State = {}
local pools = { "Health", "Shachi", "UltimateChargeCount", "UltimateCharge", "SpiritShadow" }
local buildup = { "Frost_Accumulation", "Ignite_Accumulation", "Poison_Accumulation",
    "BloodBurst_Accumulation", "Bleed_Accumulation" }
local function rowPrefix(tier)
    return tier == "entry" and "#zhuoshi-rest/1\t" or "#mingzhu-rest/1\t"
end

local function amount(n)
    assert(type(n) == "number" and n >= 0 and n <= 2147483647, "浊梦存点资源读数无效")
    return n
end
local function count(n)
    assert(amount(n) % 1 == 0, "浊梦存点物品数量无效")
    return n
end
local function unpackValue(v)
    local ok, value = pcall(function() return v:get() end)
    return ok and value or v
end
local function itemName(value)
    value = unpackValue(value)
    local name = type(value) == "string" and value or value:ToString()
    assert(#name <= 160 and name:match("^[A-Za-z0-9_%-]+$") and name:lower() ~= "none", "浊梦药瓶标识无效")
    return name
end
function State.medicine(backpack, id)
    local item = unpackValue(backpack.MedicineInfos:Find(FName(id)))
    assert(item and item:IsValid(), "浊梦存点找不到药瓶：" .. id)
    return item
end

function State.capture(pawn, backpack, tier)
    local tokens = {}
    for _, fields in ipairs({pools, buildup}) do
        for _, field in ipairs(fields) do
            tokens[#tokens + 1] = ("%.9g"):format(amount(pawn.AttributeSetBase[field].CurrentValue))
        end
    end
    -- The current game reports zero for this legacy ammunition counter. The
    -- usable ranged resource is SpiritShadow. Do not call the full-rest path.
    tokens[#tokens + 1] = tostring(count(backpack:GetCurrentShaqiWeaponBulletNum()))
    local bottles = {}
    backpack.MedicineInfos:ForEach(function(key, entry)
        local id, info = itemName(key), unpackValue(entry)
        bottles[#bottles + 1] = ("%s:%d:%d"):format(id, count(info.CurrentTime), count(info.DisplayTime))
    end)
    table.sort(bottles)
    for _, record in ipairs(bottles) do tokens[#tokens + 1] = record end
    return rowPrefix(tier) .. table.concat(tokens, "|")
end

function State.decode(row, tier)
    local prefix = rowPrefix(tier)
    if not row or row:sub(1, #prefix) ~= prefix then return nil end
    local fields, saved = {}, { bottles = {} }
    for token in (row:sub(#prefix + 1) .. "|"):gmatch("([^|]*)|") do fields[#fields + 1] = token end
    local index = 1
    for _, names in ipairs({pools, buildup}) do
        for _, name in ipairs(names) do
            saved[name] = amount(tonumber(fields[index]))
            index = index + 1
        end
    end
    assert(saved.Health > 0, "浊梦存点角色已倒下")
    saved.ammo = count(tonumber(fields[index]))
    for n = index + 1, #fields do
        local id, current, display = fields[n]:match("^([A-Za-z0-9_%-]+):(%d+):(%d+)$")
        assert(id and itemName(id) and not saved.bottles[id], "浊梦存点药瓶记录无效")
        saved.bottles[id] = {count(tonumber(current)), count(tonumber(display))}
    end
    return saved
end

-- A decoded snapshot belongs to one resume. Skip a failed bar write across
-- retries without retaining the snapshot or changing the saved resources.
local skippedCharge = setmetatable({}, { __mode = "k" })
local function restoreCharge(pawn, stats, setter, saved)
    if skippedCharge[saved] then return end
    local target, actual, maximum
    local ok, reason = pcall(function()
        maximum = amount(stats.UltimateCharge_Max.CurrentValue)
        target = math.min(saved.UltimateCharge, maximum)
        if math.abs(stats.UltimateCharge.CurrentValue - target) > .01 then
            setter(pawn, "UltimateCharge", target)
        end
        actual = stats.UltimateCharge.CurrentValue
        assert(math.abs(actual - target) <= .05, "readback mismatch")
    end)
    if not ok then
        skippedCharge[saved] = true
        print(("[PBZBloodyPalace] resume skipped UltimateCharge saved=%s target=%s actual=%s max=%s reason=%s\n")
            :format(tostring(saved.UltimateCharge), tostring(target), tostring(actual), tostring(maximum), tostring(reason)))
    end
end

local function restoreRequired(pawn, stats, setter, field, target)
    if math.abs(stats[field].CurrentValue - target) > .01 then setter(pawn, field, target) end
    assert(math.abs(stats[field].CurrentValue - target) <= .05, "浊梦存点资源回读不符：" .. field)
end

function State.restore(pawn, session, controller, saved)
    local backpack = session:backpack(pawn)
    local stats = pawn.AttributeSetBase
    local setter = require("PracticeMode").setAttributeValue
    local countTarget
    for _, fields in ipairs({pools, buildup}) do
        for _, field in ipairs(fields) do
            if field == "UltimateCharge" then
                restoreCharge(pawn, stats, setter, saved)
                -- Native conversion can reset the bar and award a stock.
                -- Keep the original stock count subject to strict verification.
                if not (math.abs(stats.UltimateChargeCount.CurrentValue - countTarget) <= .05) then
                    restoreRequired(pawn, stats, setter, "UltimateChargeCount", countTarget)
                end
            else
                local target = saved[field]
                if fields == pools then target = math.min(target, amount(stats[field .. "_Max"].CurrentValue)) end
                assert(field ~= "Health" or target > 0, "等待浊梦角色生命上限")
                restoreRequired(pawn, stats, setter, field, target)
                if field == "UltimateChargeCount" then countTarget = target end
            end
        end
    end
    assert(backpack:GetCurrentShaqiWeaponBulletNum() == saved.ammo, "浊梦暗器弹量与存点不符")
    for id, counts in pairs(saved.bottles) do
        local info = State.medicine(backpack, id)
        info.CurrentTime, info.DisplayTime = counts[1], counts[2]
        info = State.medicine(backpack, id)
        assert(info.CurrentTime == counts[1] and info.DisplayTime == counts[2], "浊梦药瓶数量回读不符：" .. id)
    end
    pcall(session.refreshDisplay, session, pawn, controller, {})
end
return State
