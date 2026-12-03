-- Run MIE's original Attackers module on the living AI components supplied by
-- the current wave. Only hook ownership and discovery belong to this adapter.
local source = require("PBZRuntimePath").source(debug.getinfo(1, "S").source)
local directory = assert(source:match("^@(.+)[/\\][^/\\]+$"), "无法定位冥主群战模块")
local Permission = require("DreamPalaceAttackPermission")
local Slots = {}
local Session = {}
Session.__index = Session

local function flagsValid(object, mask)
    local ok, result = pcall(function()
        return object ~= nil and object:IsValid() and not object:HasAnyFlags(mask)
    end)
    return ok and result
end

local function valid(object) return flagsValid(object, 0x18010) end
local function objectValid(object) return flagsValid(object, 0x18000) end
local function address(object) return valid(object) and object:GetAddress() or nil end

local function message(self, text)
    text = tostring(text)
    if not self.messages[text] then
        self.messages[text] = true
        print(("[PBZMingzhuTeam] floor=%d originalAttack %s\n"):format(self.floor, text))
    end
end

local function groupInWave(self, group)
    local leader = group:GetLeaderAIController()
    if valid(leader) and not self.controllers[leader:GetAddress()] then return false end
    return Permission.ownsGroupPawns(self, group)
end

local function hookOwner(self, path, context, owner)
    if self.closed or not IsInGameThread() or not next(self.controllers) then return false end
    local controller
    if path:find("AIScript_MetaAIHandler_C:", 1, true) then
        controller = context:get().AIController
    else
        controller = owner:get()
    end
    local binding = self.controllers[address(controller)]
    if not binding or not binding.group or not valid(binding.pawn) then return false end
    if address(binding.pawn:GetController()) ~= binding.id
        or address(binding.pawn:GetWorld()) ~= self.world or address(self.pawn:GetWorld()) ~= self.world then
        return false
    end
    if address(self.gameplay:GetPlayerPawn(self.pawn, 0)) ~= self.playerId then return false end
    local meta = controller:GetMetaAI()
    if address(meta) ~= binding.group or not self.groups[binding.group] then return false end
    if path:find("BP_MetaAIController_C:", 1, true) and address(context:get()) ~= binding.group then
        return false
    end
    return groupInWave(self, meta)
end

local function scopedHook(self, path, original)
    return RegisterHook(path, function(...)
        local ok, owned = pcall(hookOwner, self, path, ...)
        if ok and owned then return original(...) end
        if not ok then message(self, "scope check: " .. tostring(owned)) end
    end)
end

function Slots.new(pawn, floor, policy)
    local self = setmetatable({ pawn = pawn, playerId = assert(address(pawn)), floor = floor,
        world = assert(address(pawn:GetWorld())),
        pawns = {}, controllers = {}, groups = {}, messages = {}, scopeMembers = 0,
        nativeMeta = 0, noMeta = 0, outsideMeta = 0 }, Session)
    self.dead = { TagName = FName("CharacterState.Dead") }
    self.gameplay = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    self.abilities = StaticFindObject("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
    assert(objectValid(self.gameplay) and objectValid(self.abilities), "MIE Attackers engine libraries unavailable")
    local env = setmetatable({
        RegisterHook = function(path, callback) return scopedHook(self, path, callback) end,
    }, { __index = _G })
    local runtime = assert(loadfile(directory .. "/MingzhuAttackRuntime.lua", "t", env))()
    policy = policy or require("MingzhuAggressionPolicy")
    self.attack = runtime.new(policy, valid, function(info)
        -- The upstream hook-registration line describes an older slot limit.
        if not info:find("hooks registered", 1, true) then message(self, info) end
    end, function(err) message(self, "runtime: " .. tostring(err)) end, objectValid)
    return self
end

local function discover(self, components)
    self.pawns, self.controllers, self.groups = {}, {}, {}
    self.scopeMembers, self.nativeMeta, self.noMeta, self.outsideMeta = 0, 0, 0, 0
    local groups, candidates = {}, {}
    for _, component in ipairs(components) do
        local pawn, controller = component.Pawn, component.AIController
        local pawnId, id = address(pawn), address(controller)
        if pawnId and id and not self.pawns[pawnId] and not self.controllers[id]
            and address(pawn:GetWorld()) == self.world and address(pawn:GetController()) == id then
            self.pawns[pawnId] = true
            local ok, meta = pcall(function() return controller:GetMetaAI() end)
            local groupId = ok and address(meta) or nil
            self.controllers[id] = { id = id, pawn = pawn, group = groupId }
            self.scopeMembers = self.scopeMembers + 1
            if groupId then
                groups[groupId] = meta
                candidates[#candidates + 1] = { group = groupId, component = component }
            else
                self.noMeta = self.noMeta + 1
            end
        end
    end
    for id, group in pairs(groups) do
        self.nativeMeta = self.nativeMeta + 1
        local ok, owned = pcall(groupInWave, self, group)
        if ok and owned then self.groups[id] = true
        else
            self.outsideMeta = self.outsideMeta + 1
            if not ok then message(self, "group check: " .. tostring(owned)) end
        end
    end
    local result = {}
    for _, entry in ipairs(candidates) do
        if self.groups[entry.group] then result[#result + 1] = entry.component end
    end
    return result
end

function Session:update(components)
    if self.closed then return end
    assert(IsInGameThread(), "MIE Attackers update must run on the game thread")
    if not valid(self.pawn) or address(self.pawn:GetWorld()) ~= self.world then
        self:close()
        return
    end
    -- Preload only the ten blueprint functions required by the original.
    -- install() itself still requires every function to exist before activation.
    if not self.preloaded then
        self.preloaded = true
        local requested = {}
        for _, definition in ipairs(self.attack.definitions) do
            local path = definition[1]
            local asset = path:match("^(.+)_C:")
            if asset and not requested[asset] and not valid(StaticFindObject(path)) then
                requested[asset] = true
                pcall(LoadAsset, asset)
            end
        end
    end
    self.attack:tick(true, discover(self, components), false)
end

function Session:status()
    local eligible, excluded, noLeader = 0, 0, 0
    for _, snapshot in pairs(self.attack.snapshots or {}) do
        if snapshot.eligible then eligible = eligible + 1
        elseif (snapshot.reason or ""):find("Excluded config", 1, true) then excluded = excluded + 1
        elseif (snapshot.reason or ""):find("Leader", 1, true) then noLeader = noLeader + 1 end
    end
    return ("originalAttack scopeMembers=%d nativeMeta=%d noMeta=%d outsideMeta=%d eligibleMeta=%d excludedMeta=%d noLeaderMeta=%d %s")
        :format(self.scopeMembers, self.nativeMeta, self.noMeta, self.outsideMeta, eligible, excluded, noLeader,
            self.attack:status():gsub("\n$", ""):gsub("\n", " "))
end

function Session:close()
    if self.closed then return end
    self.closed = true
    self.attack:shutdown()
    self.pawns, self.controllers, self.groups, self.pawn = {}, {}, {}, nil
end

return Slots
