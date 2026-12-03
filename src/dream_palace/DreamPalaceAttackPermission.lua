local Permission = {}
local Session = {}
Session.__index = Session

local META = "/SGameAI/MetaAI/BP_MetaAIController.BP_MetaAIController_C:"
local GATES = {
    {META .. "RequestToken", "token"},
    {META .. "HasToken", "token"},
    {"/SGameAI/Core/AICondition/Condition_IsLeaderAI.Condition_IsLeaderAI_C:EvaluateCondition", "leader"},
    {"/SGameAI/Core/AICondition/Condition_HasAttackToken.Condition_HasAttackToken_C:EvaluateCondition", "condition"},
    {"/SGameAI/MetaAI/Decorators/BTDecorator_IsLeaderAI.BTDecorator_IsLeaderAI_C:PerformConditionCheckAI", "leader"},
}

local function valid(object, mask)
    return object and object:IsValid() and not object:HasAnyFlags(mask or 0x18010)
end
local function address(object)
    return valid(object) and object:GetAddress() or nil
end
local function library(path)
    local object = StaticFindObject(path)
    assert(valid(object, 0x18000), "浊梦攻击许可接口不可用 " .. path)
    return object
end

-- Some engine arrays expose RemoteUnrealParam values, others expose the objects.
local function ownsPawn(self, pawn)
    local ok, alive = pcall(valid, pawn)
    if not ok or not alive then
        local unwrapped, value = pcall(function() return pawn:get() end)
        if not unwrapped or not valid(value) then return true end
        pawn = value
    end
    if self.pawns[pawn:GetAddress()] then return true end
    local asc = self.abilities:GetAbilitySystemComponent(pawn)
    return valid(asc) and asc:HasMatchingGameplayTag(self.dead) == true
end

local function ownsList(self, list)
    if type(list) == "table" then
        for _, pawn in pairs(list) do
            if not ownsPawn(self, pawn) then return false end
        end
        return true
    end
    local owned = true
    list:ForEach(function(_, value)
        if owned and not ownsPawn(self, value:get()) then owned = false end
    end)
    return owned
end

-- Both the getter and registered property can supply members to the native gates.
function Permission.ownsGroupPawns(self, group)
    if not ownsList(self, group:GetMemberPawns()) then return false end
    local registered = group.MemberPawns
    return registered == nil or ownsList(self, registered)
end

function Session:ownsController(controller)
    if not valid(controller) then return end
    local actor = controller:K2_GetPawn()
    local original = self.pawns[address(actor)]
    if valid(original) and not original:IsActorBeingDestroyed() and address(original:GetWorld()) == self.world
        and address(original:GetController()) == controller:GetAddress() then return original end
end

function Session:canAttack(context, owner, kind)
    local controller = owner:get()
    local actor = self:ownsController(controller)
    if not actor or address(self.player) ~= self.playerId or address(self.player:GetWorld()) ~= self.world
        or address(self.gameplay:GetPlayerPawn(self.player, 0)) ~= self.playerId then return end
    local asc = self.abilities:GetAbilitySystemComponent(actor)
    if not valid(asc) then return end
    for _, tag in ipairs(self.blocked) do
        if asc:HasMatchingGameplayTag(tag) then return end
    end
    if not asc:HasMatchingGameplayTag(self.combat) then
        local ai = controller.SGameAIComponent
        if not valid(ai) then return end
        local state = ai.CurrentStateTag.TagName:ToString()
        if state ~= "AI.State.Combat" and state:sub(1,16) ~= "AI.State.Combat." then return end
    end
    local result = {}
    if not self.targeting:GetTargetActor(controller, result) or address(result.Target) ~= self.playerId then return end

    local group = controller:GetMetaAI()
    if valid(group) then
        if kind == "token" and address(context:get()) ~= group:GetAddress() then return end
        local leader = group:GetLeaderAIController()
        if valid(leader) and not self:ownsController(leader) then return end
        if not Permission.ownsGroupPawns(self, group) then return end
        -- Let this condition perform its own token acquisition. Its nested
        -- RequestToken/HasToken call receives the same wave-scoped permission.
        if kind == "condition" and context:get().RequestTokenIfSucceed ~= false then return end
    elseif kind == "token" then
        -- A solitary AI has no group token. Never write another group's out-parameter.
        return
    end
    return true
end

function Session:apply(kind, context, owner, count, result)
    if not self:canAttack(context, owner, kind) then return end
    if kind == "token" then
        if count:get() > 0 then result:set(true) end
    else
        return true
    end
end

function Session:install()
    for _, gate in ipairs(GATES) do
        local path = gate[1]
        if not valid(StaticFindObject(path)) then
            LoadAsset(assert(path:match("^(.+)_C:")))
            assert(valid(StaticFindObject(path)), "缺少攻击许可函数 " .. path)
        end
    end
    for _, gate in ipairs(GATES) do
        local path, kind = gate[1], gate[2]
        local pre, post = RegisterHook(path, function(...)
            if not self.active or not IsInGameThread() then return end
            local ok, permitted = pcall(self.apply, self, kind, ...)
            if ok then return permitted end
            if not self.errors[path] then
                self.errors[path] = true
                print(("[PBZDreamAttack] floor=%d %s: %s\n"):format(self.floor, path, tostring(permitted)))
            end
        end)
        assert(type(pre) == "number" and type(post) == "number", "攻击许可注册失败 " .. path)
        self.hooks[#self.hooks+1] = {path, pre, post}
    end
end

function Session:close()
    if self.closed then return end
    self.closed, self.active = true, false
    for _, hook in ipairs(self.hooks) do
        local ok, why = pcall(UnregisterHook, table.unpack(hook))
        if not ok then print("[PBZDreamAttack] 释放攻击许可失败 " .. tostring(why) .. "\n") end
    end
    self.hooks, self.pawns, self.player = {}, {}, nil
end

function Session:step(_, engaged)
    if self.closed then return false end
    if engaged and #self.hooks == 0 then
        local ok, why = pcall(self.install, self)
        if not ok then
            self:close()
            print(("[PBZDreamAttack] floor=%d 未能启用攻击许可 %s\n"):format(self.floor, tostring(why)))
            return false
        end
        print(("[PBZDreamAttack] floor=%d unrestricted wave ready\n"):format(self.floor))
    end
    self.active = engaged == true
    return true
end

function Permission.start(player, actors, members, floor)
    if #members < 2 or #actors ~= #members or not valid(player) then return end
    local world = address(player:GetWorld())
    if not world then return end
    local pawns = {}
    for _, actor in ipairs(actors) do
        local id = address(actor)
        if not id or pawns[id] or address(actor:GetWorld()) ~= world then return end
        pawns[id] = actor
    end
    local function new()
        local dead = {TagName=FName("CharacterState.Dead")}
        return setmetatable({player=player, playerId=player:GetAddress(), world=world, pawns=pawns, floor=floor,
            hooks={}, errors={}, dead=dead, combat={TagName=FName("AI.State.Combat")},
            blocked={dead, {TagName=FName("CharacterState.Stand.Break")}, {TagName=FName("CharacterState.Hitreact.State")},
                {TagName=FName("AI.DisableMetaAI")}},
            abilities=library("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary"),
            gameplay=library("/Script/Engine.Default__GameplayStatics"),
            targeting=library("/Script/SGameAI.Default__SGameAIFunctionLibrary")}, Session)
    end
    local ok, session = pcall(new)
    if ok then return session end
    print(("[PBZDreamAttack] floor=%d 未能启动攻击许可 %s\n"):format(floor, tostring(session)))
end

return Permission
