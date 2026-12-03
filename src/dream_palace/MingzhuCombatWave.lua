local M = {}
local Wave = {}
Wave.__index = Wave

local function valid(object) return object and object:IsValid() end
local function address(object) return valid(object) and object:GetAddress() end
local function inWorld(actor, world)
    return valid(actor) and not actor:IsActorBeingDestroyed() and address(actor:GetWorld()) == world
end

local function log(settings, floor, message)
    print(("[%s] floor=%d %s\n"):format(settings.tag, floor, message))
end

local function isOffensive(name)
    return name:find("Attack", 1, true) or name:find("CriticalArt", 1, true)
        or name:find("_Skill_", 1, true) or name == "MaleThug_Elite_Sword_CA_Montage"
        or name:match("^SpearMan_SpecialSkill_%d+")
end

-- An arena pawn can lose and reacquire possession during a wave. Only forward
-- components for which both the controller and the component point back to it.
function Wave:component(record)
    local actor = record.actor
    if record.retired then return end
    if (record.observer and record.observer.dead) or not inWorld(actor, self.world) then
        record.retired = true
        return
    end
    local asc = actor.AbilitySystemComponent
    if valid(asc) and asc:GetGameplayTagCount(self.dead) > 0 then
        record.retired = true
        return
    end
    local attributes = actor.AttributeSetBase
    if valid(attributes) and attributes.Health.CurrentValue <= 0 then
        -- Health can be zero before a late pawn is initialized. Its death
        -- observer/tag above is authoritative for permanent retirement.
        return
    end
    local controller = actor:GetController()
    if not valid(controller) or address(controller:K2_GetPawn()) ~= record.address then return end
    local ai = controller.SGameAIComponent
    if valid(ai) and address(ai.Pawn) == record.address and address(ai.AIController) == controller:GetAddress() then
        return ai
    end
end

function Wave:components()
    local list = {}
    for _, record in ipairs(self.members) do
        local ok, ai = pcall(self.component, self, record)
        if not ok and not record.scopeError then
            record.scopeError = true
            log(self.settings, self.floor, "component actor=" .. record.label .. " error=" .. tostring(ai))
        end
        record.bound = ok and valid(ai) or false
        if record.bound then list[#list + 1] = ai end
    end
    return list
end

-- These observations never feed back into combat decisions. Count distinct
-- sampled offensive montages so the comparison can distinguish permits and swings.
function Wave:sample(now)
    local active = 0
    for _, record in ipairs(self.members) do
        local current
        if record.bound and not record.observationError and not (record.observer and record.observer.dead) then
            local ok, result = pcall(function()
                if not inWorld(record.actor, self.world) then return end
                local montage = record.actor:GetCurrentMontage()
                if not valid(montage) then return end
                local key = montage:GetAddress()
                if self.montages[key] == nil then
                    self.montages[key] = isOffensive(montage:GetFName():ToString()) and true or false
                end
                if self.montages[key] then return key end
            end)
            if ok then current = result
            else
                record.observationError = true
                log(self.settings, self.floor, "montage actor=" .. record.label .. " error=" .. tostring(result))
            end
        end
        if current then
            active = active + 1
            if current ~= record.previous then record.swings = record.swings + 1 end
        end
        record.previous = current
    end
    local dt = self.sampleAt and now - self.sampleAt or 0
    if dt > 0 and dt <= .5 and self.simultaneous >= 2 then self.overlap = self.overlap + dt end
    self.sampleAt, self.simultaneous, self.peak = now, active, math.max(self.peak, active)
end

function Wave:report(label)
    local rows = {}
    for _, record in ipairs(self.members) do rows[#rows + 1] = record.label .. "=" .. record.swings end
    log(self.settings, self.floor, ("%s montagePeak=%d overlapSeconds=%.2f swingsByActor=%s")
        :format(label, self.peak, self.overlap, table.concat(rows, ",")))
    if self.params then
        local s = self.params:status()
        log(self.settings, self.floor, ("parameters enabled=%s active=%s timing=%s modified=%s groupModified=%s excluded=%s errors=%s conflicts=%s")
            :format(tostring(s.enabled), tostring(s.active), tostring(s.timing), tostring(s.modified),
                tostring(s.groupModified), tostring(s.excluded), tostring(s.errors), tostring(s.conflicts)))
    end
    if self.slotError then log(self.settings, self.floor, "permissionError=" .. self.slotError)
    elseif self.slots then log(self.settings, self.floor, self.slots:status())
    else log(self.settings, self.floor, "nativeMeta=0 permissionHooks=0") end
end

local function hasNativeTeam(components)
    for _, component in ipairs(components) do
        local ok, meta = pcall(function() return component.AIController:GetMetaAI() end)
        if ok and valid(meta) then return true end
    end
    return false
end

function Wave:updateSlots(components)
    if not self.slots and (self.settings.eagerSlots or hasNativeTeam(components)) then
        self.slots = self.settings.openSlots(self.pawn, self.floor)
    end
    if self.slots then self.slots:update(components) end
end

function Wave:advance(now)
    assert(inWorld(self.pawn, self.world), "玩家已离开战场")
    if not self.entered then
        self.entered, self.nextReport = now, now + 10
        self.params = assert(self.settings.parameters.start(self.pawn, self.floor))
        log(self.settings, self.floor, "start members=" .. #self.members)
    end
    if not self.nextUpdate or now >= self.nextUpdate then
        self.nextUpdate = now + .5
        local currentPlayer = self.gameplay:GetPlayerPawn(self.pawn, 0)
        assert(address(currentPlayer) == self.playerId, "当前操控角色已更换")
        local list = self:components()
        self.params:step(now, list, self.membersByAddress)
        if not self.slotError then
            -- A missing optional team interface must not undo the individual
            -- parameters already read back for this wave.
            local ok, why = pcall(self.updateSlots, self, list)
            if not ok then
                self.slotError = tostring(why)
                log(self.settings, self.floor, "permissionError=" .. self.slotError)
                if self.slots then
                    local cleaned, reason = pcall(self.slots.close, self.slots)
                    if not cleaned then log(self.settings, self.floor, "permission cleanup error=" .. tostring(reason)) end
                end
            end
        end
    end
    if not self.sampleAt or now - self.sampleAt >= .1 then self:sample(now) end
    if now >= self.nextReport then
        self:report(("combat=%.1fs"):format(now - self.entered))
        self.nextReport = self.nextReport == self.entered + 10 and self.entered + 25 or math.huge
    end
end

function Wave:step(now, engaged)
    if self.closed then return false end
    if not engaged then return self.entered == nil end
    local ok, reason = pcall(self.advance, self, now)
    if not ok then log(self.settings, self.floor, "wave error=" .. tostring(reason)) end
    return ok
end

function Wave:close()
    if self.closed then return end
    self.closed = true
    if self.entered then
        local ok, why = pcall(self.report, self, "end")
        if not ok then log(self.settings, self.floor, "report error=" .. tostring(why)) end
    end
    for _, name in ipairs({"slots", "params"}) do
        local session = self[name]
        if session then
            local ok, why = pcall(session.close, session)
            if not ok then log(self.settings, self.floor, name .. " cleanup error=" .. tostring(why)) end
            self[name] = nil
        end
    end
    self.members, self.membersByAddress, self.pawn, self.montages = {}, {}, nil, nil
end

function M.start(settings, pawn, actors, members, floor, observers)
    if #members < 2 or not valid(pawn) then return end
    local world = address(pawn:GetWorld())
    if not world or #actors ~= #members then
        log(settings, floor, "跳过群战：玩家世界或本波人数不匹配")
        return
    end
    local records, membersByAddress = {}, {}
    for i, actor in ipairs(actors) do
        local id = address(actor)
        if not id or membersByAddress[id] or not inWorld(actor, world) then
            log(settings, floor, "跳过群战：本波敌人身份不匹配")
            return
        end
        membersByAddress[id] = members[i]
        records[i] = {actor=actor, address=id, label=members[i].id .. "#" .. i,
            observer=observers and observers[id], swings=0}
    end
    local gameplay = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    if not valid(gameplay) then
        log(settings, floor, "跳过群战：无法确认当前玩家")
        return
    end
    return setmetatable({floor=floor, pawn=pawn, playerId=pawn:GetAddress(), gameplay=gameplay,
        world=world, members=records, membersByAddress=membersByAddress, montages={}, settings=settings,
        simultaneous=0, peak=0, overlap=0, dead={TagName=FName("CharacterState.Dead")}}, Wave)
end

return M
