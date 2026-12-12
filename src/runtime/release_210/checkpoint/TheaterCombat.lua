-- Protection and resources for the current theater player and the supplied cast.
local Guard = require("PlayerDamageGuard")
local Execution = require("TheaterExecution")
local Theater = {}
Theater.__index = Theater

local TAG_LIBRARY = "/Script/ProjectPBZ.Default__PBZAbilityBlueprintLibrary"
local NO_EXECUTION = "CharacterState.CanNotBeExecuted"
-- Stock GE_CanLowHealthExecute grants this single tag. Loose ownership avoids
-- sharing its aggregate-by-target GE handle with the real combat system.
local LOW_HEALTH_EXECUTION = "CharacterState.CanWeakExecute.LowHealth"
local RESOURCES = { "shachiFloor", "shachi", "infiniteUltimate", "infiniteSpiritShadow" }

local function valid(object) return object ~= nil and object:IsValid() end
local function ownsCue(entry)
    return entry.cue and entry.guard:owns()
end
local function releaseCue(entry)
    if ownsCue(entry) then
        assert(StaticFindObject(TAG_LIBRARY):RemoveLooseGameplayTag(entry.guard.pawn, entry.cue, false) == true,
            "剧院处决标记释放失败")
    end
    entry.cue = nil
end
local function applyExecution(entry, enabled)
    if entry.opener and (entry.playing or entry.finished or entry.inFlight) then return end
    local guard = entry.guard
    guard:setExecutionAllowed(enabled)
    if not enabled then entry.keys = nil end
    if enabled and not entry.opener and not entry.pair and guard.asc:GetGameplayTagCount({ TagName = FName(NO_EXECUTION) }) == 0 then
        if not entry.cue then
            local tag = { TagName = FName(LOW_HEALTH_EXECUTION) }
            local before = guard.asc:GetGameplayTagCount(tag)
            assert(StaticFindObject(TAG_LIBRARY):AddLooseGameplayTag(guard.pawn, tag, false) == true,
                "剧院处决标记未生效")
            entry.cue = tag
            assert(guard.asc:GetGameplayTagCount(tag) == before + 1, "剧院处决标记校验失败")
        end
    else
        releaseCue(entry)
    end
end
local function closeEnemy(entry)
    releaseCue(entry)
    entry.guard:close()
end

function Theater.new(pawn, driver)
    local resources = driver or require("PracticeMode").new(pawn, nil, { damageMode = "off", enemyRegen = false })
    return setmetatable({ player = Guard.new(pawn), resources = resources, resourceFailures = {}, enemies = {},
        ownResources = not driver, execution = false }, Theater)
end

function Theater:setExecution(enabled, actor)
    if self.closed or not self.player:owns() then return false, "剧院演员已离场" end
    -- Input can arrive on the spawn frame before the first guard update.
    -- Never enable a boss whose native restrictions have not been checked.
    if enabled and actor and not self.enemies[actor:GetAddress()] then return false, "首领尚未就位" end
    if enabled and not self.ownResources and next(self.enemies) then
        local supported = false
        for _, entry in pairs(self.enemies) do
            local guard = entry.guard
            if guard:owns() and guard.pawn:IsAlive() then
                local blocked = guard.asc:GetGameplayTagCount({ TagName = FName(NO_EXECUTION) })
                if entry.opener or entry.pair or blocked <= (guard.executionOwned and 1 or 0) then supported = true end
            end
        end
        if not supported then return false, "该首领当前无法处决" end
    end
    local previous = self.execution
    self.execution = enabled == true
    for _, entry in pairs(self.enemies) do
        if entry.guard:owns() and entry.guard.pawn:IsAlive() then
            local ok, reason = pcall(applyExecution, entry, self.execution)
            if not ok then
                self.execution = previous
                for _, other in pairs(self.enemies) do
                    if other.guard:owns() and other.guard.pawn:IsAlive() then pcall(applyExecution, other, previous) end
                end
                return false, tostring(reason)
            end
        end
    end
    self.opener = self.execution and self.special and self.special.opener or nil
    return true
end

function Theater:hasExactExecution()
    return not self.closed and self.execution and self.special ~= nil and self.special.pair ~= nil
end

function Theater:readExecutionInput(controller)
    if not self:hasExactExecution() then return end
    local ok, applied, reason = pcall(Execution.readInput, self.player, self.special, controller, self.now)
    if not ok then
        if self.inputError == applied then return end
        print("[PBZTheater] Execution input: " .. tostring(applied) .. "\n")
        self.inputError = applied
        return false, "专属处决暂不可用"
    end
    self.inputError = nil
    return applied, reason
end

function Theater:finishedExecution(actor)
    return self.special and self.special.finished and valid(actor)
        and actor:GetAddress() == self.special.guard.pawnAddress and self.special.guard:owns()
end

local function updateEnemy(entry, enabled, now)
    if entry.requested or entry.playing or entry.inFlight or (enabled and entry.opener) then Execution.update(entry, now) end
    if entry.playing or entry.finished then return end
    applyExecution(entry, enabled)
    entry.guard:enable(true)
end

function Theater:update(pawn, actors, now)
    if self.closed or not self.resources:ownsPlayer(pawn) or not self.player:owns() then
        return false, "剧院角色或场景已改变"
    end
    self.player:enable()
    self.now, self.special, self.opener = now, nil, nil
    local seen = {}
    for _, actor in ipairs(actors) do
        if valid(actor) and not actor:IsActorBeingDestroyed() and actor:IsAlive() then
            local address = actor:GetAddress()
            assert(actor:GetWorld():GetAddress() == self.player.world and address ~= self.player.pawnAddress,
                "剧院演员不属于当前场景")
            local entry = self.enemies[address]
            if entry and not entry.guard:owns() then closeEnemy(entry); entry = nil end
            if not entry then
                entry = { guard = Guard.new(actor) }
                if not self.ownResources then entry.opener, entry.pair = Execution.resolve(actor) end
                self.enemies[address] = entry
            end
            seen[address] = true
            if entry.opener or entry.pair then
                self.special = entry
                self.opener = self.execution and entry.opener or nil
            end
            -- A late native health override or unavailable execution cue must
            -- never tear down the practice driver and hand off to ordinary AI.
            local ok, failure = pcall(updateEnemy, entry, self.execution, now)
            if not ok and failure ~= entry.failure then
                print("[PBZTheater] Actor " .. tostring(address) .. ": " .. tostring(failure) .. "\n")
            end
            entry.failure = not ok and failure or nil
        end
    end
    for address, entry in pairs(self.enemies) do
        if not seen[address] then closeEnemy(entry); self.enemies[address] = nil end
    end
    for _, name in ipairs(RESOURCES) do
        local failure = self.resourceFailures[name]
        if not failure or now >= failure.retryAt then
            local ok, why
            if name == "shachiFloor" then ok, why = pcall(self.player.enableShachiFloor, self.player)
            else ok, why = pcall(self.resources.refillResource, self.resources, name, now) end
            if ok then self.resourceFailures[name] = nil
            else
                local reason = tostring(why)
                if not failure or failure.reason ~= reason then
                    print("[PBZTheater] Resource " .. name .. ": " .. reason .. "\n")
                end
                self.resourceFailures[name] = { reason = reason, retryAt = now + .5 }
            end
        end
    end
    return true
end

function Theater:close()
    if self.closed then return true end
    local errors = {}
    for address, entry in pairs(self.enemies) do
        local ok, why = pcall(closeEnemy, entry)
        if ok then self.enemies[address] = nil else errors[#errors + 1] = tostring(why) end
    end
    local ok, why = pcall(self.player.close, self.player)
    if not ok then errors[#errors + 1] = tostring(why) end
    if self.ownResources then
        ok, why = pcall(self.resources.close, self.resources)
        if not ok then errors[#errors + 1] = tostring(why) end
    end
    assert(#errors == 0, table.concat(errors, "; "))
    self.closed = true
    return true
end
return Theater
