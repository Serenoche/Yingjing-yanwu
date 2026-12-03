local Policy = require("MingzhuAggressionPolicy")
local Params = {}
local Session = {}
Session.__index = Session

local maps = {"BoolParameters", "IntParameters", "FloatParameters", "VectorParameters",
    "RotatorParameters", "ObjectParameters", "InstancedObjectParameters", "ClassParameters",
    "EnumParameters", "StringParameters", "NameParameters"}
local names, keeper, scratch = {}
local function address(obj, mask)
    if obj and obj:IsValid() and not obj:HasAnyFlags(mask or 0x18010) then return obj:GetAddress() end
end
local function near(a, b) return math.abs(a-b) <= .00001 * math.max(1, math.abs(b)) end
local function key(name)
    if not names[name] then names[name] = FName(name) end
    return names[name]
end
local function log(self, message)
    print(("[PBZMingzhuAggression] floor=%d %s\n"):format(self.floor, message))
end
local function fault(self, reason)
    self.errors = self.errors + 1
    reason = tostring(reason)
    if self.lastError ~= reason then log(self, "parameter error=" .. reason) end
    self.lastError = reason
end
local function read(self, controller, name)
    local value = self.library:FindFloatParameter(controller, key(name))
    assert(type(value) == "number" and math.abs(value) < 1000000, "无效的 AI 参数 " .. name)
    return value
end

-- UE4SS exposes the actual native struct through a config's OverrideParameters.
-- Reuse one private duplicate across waves. Only Append writes to a live instance.
local function write(self, component, rows, field)
    if #rows == 0 then return end
    if not address(keeper, 0x18000) then
        keeper = StaticConstructObject(StaticFindObject("/Script/Engine.ObjectLibrary"),
            StaticFindObject("/Engine/Transient"), 0, 0, EInternalObjectFlags.RootSet, false, false, nil, nil, nil)
        assert(address(keeper, 0x18000), "无法建立实例参数缓冲")
        scratch = nil
    end
    if not address(scratch, 0x18000) then
        local config = component.AIConfig
        scratch = self.library:DuplicateObject(config, keeper)
        assert(address(scratch, 0x18000) and address(scratch, 0x18000) ~= address(config, 0x18000),
            "实例参数缓冲复制失败")
        keeper.Objects = {scratch}
    end
    local patch = scratch.OverrideParameters
    for _, name in ipairs(maps) do patch[name]:Empty() end
    for _, row in ipairs(rows) do patch.FloatParameters:Add(key(row.name), row[field]) end
    component:AppendToParameterCollection(patch)
end

-- Source IDs are resolved only for actors already supplied by the current wave.
local function binding(self, component, members)
    local id = address(component)
    if not id then return end
    local pawn, controller, config = component.Pawn, component.AIController, component.AIConfig
    local pawnID, controllerID, configID = address(pawn), address(controller), address(config, 0x18000)
    local member = members[pawnID]
    if not member or not controllerID or not configID or address(pawn:GetWorld()) ~= self.world
        or address(pawn:GetController()) ~= controllerID or address(controller.SGameAIComponent) ~= id then return end
    local configName = config:GetFullName()
    local role, source = Policy.classify(configName, member)
    return {component=component, id=id, componentName=component:GetFullName(),
        pawn=pawn, pawnID=pawnID, controller=controller,
        controllerID=controllerID, configID=configID, configName=configName, member=member, role=role, source=source}
end

local function groupFor(pawn)
    local ok, group = pcall(function() return pawn:GetMobGroup() end)
    if ok then return group end
end
local function ownedGroup(group, pawnBindings)
    local seen, count, allOwned = {}, 0, true
    local groupID = address(group)
    local function visit(pawn)
        local id = address(pawn)
        local candidate = pawnBindings[id]
        if not candidate or not candidate.role or candidate.groupID ~= groupID then
            allOwned = false
        elseif not seen[id] then
            seen[id], count = true, count + 1
        end
    end
    local members = group:GetAliveMemberPawns()
    if type(members) == "table" then
        for _, pawn in pairs(members) do visit(pawn) end
    else
        members:ForEach(function(_, reference) visit(reference:get()) end)
    end
    if allOwned and count >= 2 then return seen end
end

local function restore(self, entry, rows, controller)
    if not rows or #rows == 0 then return end
    local owned = {}
    for _, row in ipairs(rows) do
        local current = read(self, controller, row.name)
        if near(current, row.after) then
            owned[#owned + 1] = row
        elseif not near(current, row.before) and not row.conflict then
            row.conflict = true
            self.conflicts = self.conflicts + 1
        end
    end
    write(self, entry.component, owned, "before")
    for _, row in ipairs(owned) do
        assert(near(read(self, controller, row.name), row.before), "参数恢复回读失败 " .. row.name)
    end
end

local function fill(self, entry, field)
    local group = field == "timing"
    local rows = {}
    entry[field] = rows -- retain rollback information before any native write
    local ok, reason = pcall(function()
        for _, rule in ipairs(group and Policy.groupRules or Policy.rules) do
            local name, kind = rule[1], rule[2]
            local before = read(self, entry.controller, name)
            local after
            if group then
                if before > 0 then after = before * kind end
            else
                after = Policy.target(kind, before, entry.role, rule[3])
            end
            if after and not near(before, after) then
                rows[#rows + 1] = {name=name, before=before, after=after}
            end
        end
        write(self, entry.component, rows, "after")
        for _, row in ipairs(rows) do
            assert(near(read(self, entry.controller, row.name), row.after), "参数未生效 " .. row.name)
        end
    end)
    if not ok then
        fault(self, reason)
        -- A native append can have written only a subset. Undo those exact
        -- values and suppress reapplication for this binding.
        rows.rollback = true
        restore(self, entry, rows, entry.controller)
        entry[field] = {}
        return
    end
    rows.verified = true
    if group then
        if #rows > 0 then self.groupModified = self.groupModified + 1 end
    else
        self.matched = self.matched + 1
        if #rows > 0 then self.modified = self.modified + 1 end
        local values = {}
        for _, row in ipairs(rows) do
            values[#values+1] = ("%s=%.3g→%.3g"):format(row.name, row.before, row.after)
        end
        log(self, ("instance=%s#%s role=%s source=%s verified=%d %s")
            :format(entry.member.id, tostring(entry.pawnID), entry.role, entry.source, #rows, table.concat(values, " ")))
    end
end

-- Reconcile old writes before using a new config/role on the same component.
-- A pawn outside this wave can never be used as a rollback target.
local function release(self, entry, current)
    if not address(entry.component) or entry.component:GetFullName() ~= entry.componentName then return true end
    local pawn, controller = entry.component.Pawn, entry.component.AIController
    local pawnID, controllerID = address(pawn), address(controller)
    if not controllerID or address(controller.SGameAIComponent) ~= entry.id then return false end
    if current then
        if pawnID ~= current.pawnID or controllerID ~= current.controllerID then return false end
    elseif controllerID ~= entry.controllerID or (pawnID and pawnID ~= entry.pawnID) then
        return false
    elseif not pawnID or address(pawn:GetController()) ~= controllerID then
        -- If the owner was just unpossessed the component can still retain its
        -- overrides. Restore through its original, provably unoccupied controller.
        local ok, vacant = pcall(function() return not address(controller:K2_GetPawn()) end)
        if not ok or not vacant then return false end
    elseif address(pawn:GetWorld()) ~= self.world then
        return false
    end
    restore(self, entry, entry.timing, controller)
    restore(self, entry, entry.rows, controller)
    return true
end

function Session:updateEntry(id, current, groupID)
    local entry = self.entries[id]
    if entry then
        entry.inScope = current and current.pawnID == entry.pawnID and current.configID == entry.configID
            and current.componentName == entry.componentName and current.configName == entry.configName
            and current.controllerID == entry.controllerID and current.role == entry.role
    end
    if entry and not entry.inScope then
        if not release(self, entry, current) then return end
        self.entries[id], entry = nil, nil
    end
    if not current or not current.role then return end
    if not entry then
        entry = current
        entry.inScope = true
        self.entries[id] = entry
        fill(self, entry, "rows")
    else
        -- A failed write followed by a failed undo keeps its values available
        -- for a conditional retry. Never reapply over a partially restored base.
        for _, field in ipairs({"rows", "timing"}) do
            local rows = entry[field]
            if rows and rows.rollback then
                restore(self, entry, rows, entry.controller)
                entry[field] = {}
            end
        end
    end
    if entry.activeGroup ~= groupID then
        restore(self, entry, entry.timing, entry.controller)
        entry.timing, entry.activeGroup = nil, groupID
        if groupID then fill(self, entry, "timing") end
    end
end

function Session:step(now, components, members)
    if self.closed then return end
    local present, pawns, groups, timing = {}, {}, {}, {}
    for _, component in ipairs(components) do
        local ok, entry = pcall(binding, self, component, members)
        if ok and entry then
            present[entry.id], pawns[entry.pawnID] = entry, entry
            if not entry.role then
                self.excluded[entry.member.id .. "|" .. entry.configName] = true
            else
                local group = groupFor(entry.pawn)
                entry.groupID = address(group)
                if entry.groupID then groups[entry.groupID] = group end
            end
        elseif not ok then fault(self, entry) end
    end
    for groupID, group in pairs(groups) do
        local ok, ids = pcall(ownedGroup, group, pawns)
        if ok and ids then
            for pawnID in pairs(ids) do timing[pawnID] = groupID end
        elseif not ok then fault(self, ids) end
    end
    for id in pairs(self.entries) do
        if not present[id] then
            local ok, why = pcall(self.updateEntry, self, id, nil, nil)
            if not ok then fault(self, why) end
        end
    end
    for id, entry in pairs(present) do
        local ok, why = pcall(self.updateEntry, self, id, entry, timing[entry.pawnID])
        if not ok then fault(self, why) end
    end
end

function Session:status()
    local active, timing, excluded = 0, 0, 0
    for _, entry in pairs(self.entries) do
        if entry.inScope and entry.rows and entry.rows.verified and #entry.rows > 0 then active = active + 1 end
        if entry.inScope and entry.timing and entry.timing.verified and #entry.timing > 0 then timing = timing + 1 end
    end
    for _ in pairs(self.excluded) do excluded = excluded + 1 end
    return {enabled=not self.closed, active=active, timing=timing, matched=self.matched, modified=self.modified,
        groupModified=self.groupModified, excluded=excluded, errors=self.errors, conflicts=self.conflicts,
        lastError=self.lastError}
end

function Session:close()
    if self.closed then return end
    for _, entry in pairs(self.entries) do
        local ok, why = pcall(release, self, entry)
        if not ok then
            ok, why = pcall(release, self, entry)
            if not ok then fault(self, why) end
        end
    end
    self.closed, self.entries = true, {}
end

function Params.start(pawn, floor)
    local library = StaticFindObject("/Script/SGameAI.Default__SGameAIFunctionLibrary")
    assert(address(library, 0x18000), "无法读取群战 AI 参数")
    return setmetatable({floor=floor, world=assert(address(pawn:GetWorld())), library=library,
        entries={}, excluded={}, matched=0, modified=0, groupModified=0, errors=0, conflicts=0}, Session)
end

return Params
