local Cannon = {}
local Session = {}
Session.__index = Session

local P1 = "BP_Monster_LeiDang"
local ROOT = "/PBZCombatAsset/ActorData/Mobs/047_LeiDang/"
local STRATEGY = ROOT .. "AIConfig/AIStrategyConfig_LeiDang.AIStrategyConfig_LeiDang"
local ABILITY = ROOT .. "Ability/Abilities/GA_LeiDang_CA.GA_LeiDang_CA_C"
local SETTLED = ABILITY .. ":Added_CC586AF9455AC2B7E2364DB3FB9328BF"
local CONDITION = "/SGameAI/Core/AICondition/Condition_Attribute.Condition_Attribute_C:EvaluateCondition"

local function valid(object)
    return object and object:IsValid()
end

local function log(message)
    print("[PBZLeiDangCannon] " .. message .. "\n")
end

function Session:record(actor)
    if not valid(actor) then return end
    local record = self.actors[actor:GetAddress()]
    if record and valid(record.actor) then return record end
end

function Session:settled(context)
    -- This native callback removes GE_LockHealth. An interrupted windup
    -- must still be eligible to reach it on a later attempt.
    local ability = context:get()
    if not valid(ability) then return end
    local record = self:record(ability:GetAvatarActorFromActorInfo())
    if record and not record.spent then
        record.spent = true
        self.hasSpent = true
        log("phase cannon settled actor=" .. tostring(record.actor:GetAddress()))
    end
end

function Session:eligible(context, owner)
    if not self.hasSpent then return end
    local node = context:get()
    if not valid(node) or node:GetFName():ToString() ~= "Condition_Attribute_C_14" then return end
    local outer = node:GetOuter()
    if not valid(outer) or outer:GetFullName():match("^%S+ (.+)$") ~= STRATEGY then return end
    local controller = owner:get()
    if not valid(controller) then return end
    local record = self:record(controller:K2_GetPawn())
    if record and record.spent then
        if not record.reported then
            record.reported = true
            log("repeat excluded actor=" .. tostring(record.actor:GetAddress()))
        end
        return false
    end
end

function Session:watch(path, method)
    if not valid(StaticFindObject(path)) then
        require("SpawnClass").resolve(path:match("^(.-):"))
    end
    assert(valid(StaticFindObject(path)), "missing " .. path)
    local pre, post = RegisterHook(path, function(...)
        if not self.active or not IsInGameThread() then return end
        local ok, result = pcall(method, self, ...)
        if ok then return result end
        self.active = false
        log("using stock AI after callback error: " .. tostring(result))
    end)
    assert(type(pre) == "number" and type(post) == "number", "could not register " .. path)
    self.hooks[#self.hooks + 1] = { path, pre, post }
end

function Session:close()
    self.active = false
    for _, hook in ipairs(self.hooks) do
        local ok, reason = pcall(UnregisterHook, hook[1], hook[2], hook[3])
        if not ok then log("hook cleanup: " .. tostring(reason)) end
    end
    self.hooks, self.actors = {}, {}
end

function Cannon.start(stage, actors)
    local records
    for index, member in ipairs(stage.members) do
        if member.id == P1 and valid(actors[index]) then
            local actor = actors[index]
            records = records or {}
            records[actor:GetAddress()] = { actor = actor }
        end
    end
    if not records then return end
    local self = setmetatable({ actors = records, hooks = {} }, Session)
    local ok, reason = pcall(function()
        assert(IsInGameThread() and type(UnregisterHook) == "function", "game thread and hook cleanup required")
        self:watch(SETTLED, self.settled)
        self:watch(CONDITION, self.eligible)
    end)
    if not ok then
        self:close()
        log("using stock AI: " .. tostring(reason))
        return
    end
    self.active = true
    return self
end

return Cannon
