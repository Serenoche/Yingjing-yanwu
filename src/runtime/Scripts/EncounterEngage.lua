-- Continue a multi-stage encounter against the same live player. This module
-- only starts enemy AI and invokes the game's native target/hatred transition.
-- No OffCombat, player tag/GE edits, resource writes or save/map reloads.
local Engage = {}

local AI_CLASS = "/Script/SGameAI.SGameAIComponent"
local HATRED_CLASS = "/SGameAI/Tools/Hatred/BP_SGameHatredManagerComponent.BP_SGameHatredManagerComponent_C"

local function valid(object)
    return object ~= nil and object:IsValid()
end

local function required(path)
    local object = StaticFindObject(path)
    assert(valid(object), "missing encounter combat interface: " .. path)
    return object
end

local function unwrapped(value)
    local ok, result = pcall(function() return value:get() end)
    if ok then return result end
    return value
end

local function text(value)
    return type(value) == "string" and value or value:ToString()
end

local function contains(list, target)
    local found, targetAddress = false, target:GetAddress()
    list:ForEach(function(_, parameter)
        local actor = unwrapped(parameter)
        if valid(actor) and actor:GetAddress() == targetAddress then found = true end
    end)
    return found
end

local function context(actor, pawn)
    assert(valid(actor) and valid(pawn) and actor:GetAddress() ~= pawn:GetAddress(), "encounter combat actors are unavailable")
    assert(not actor:IsActorBeingDestroyed() and not pawn:IsActorBeingDestroyed(), "encounter combat actor is being destroyed")
    local world, playerWorld = actor:GetWorld(), pawn:GetWorld()
    assert(valid(world) and valid(playerWorld) and world:GetAddress() == playerWorld:GetAddress(),
        "encounter combat actors belong to different worlds")
    local dead = { TagName = FName("CharacterState.Dead") }
    local playerAsc, enemyAsc = pawn.AbilitySystemComponent, actor.AbilitySystemComponent
    assert(valid(playerAsc), "encounter player ability component is unavailable")
    assert(playerAsc:GetGameplayTagCount(dead) == 0, "dead player cannot continue encounter combat")
    local playerAttributes, enemyAttributes = pawn.AttributeSetBase, actor.AttributeSetBase
    assert(valid(playerAttributes) and type(playerAttributes.Health.CurrentValue) == "number"
        and playerAttributes.Health.CurrentValue > 0, "encounter player health is unavailable")
    if valid(enemyAsc) and enemyAsc:GetGameplayTagCount(dead) > 0 then
        return nil, nil, nil, "already-dead"
    end
    local enemyHp = valid(enemyAttributes) and enemyAttributes.Health.CurrentValue or nil
    if type(enemyHp) == "number" and enemyHp <= 0 then return nil, nil, nil, "already-dead" end
    -- Death cleanup and initialization can remove components while the actor
    -- is still valid. Keep the encounter alive while its observer resolves it.
    if not valid(enemyAsc) or type(enemyHp) ~= "number" then
        return nil, nil, nil, "等待首领能力组件或生命值就绪"
    end
    local controller = actor:GetController()
    if not valid(controller) then return nil, nil, nil, "等待首领控制器初始化", nil, true end
    local ai = controller:GetComponentByClass(required(AI_CLASS))
    if not valid(ai) then return nil, nil, nil, "等待首领 AI 组件初始化", controller end
    if not valid(ai.Pawn) then return nil, nil, nil, "等待首领 AI 绑定角色", controller end
    assert(ai.Pawn:GetAddress() == actor:GetAddress(), "encounter AI component owns another pawn")
    local hatredClass = required(HATRED_CLASS)
    -- Both original RenewalPlayer and RenewalNPC own their hatred component on
    -- the pawn, rather than on the AI controller.
    local enemyHatred, playerHatred = actor:GetComponentByClass(hatredClass), pawn:GetComponentByClass(hatredClass)
    assert(valid(enemyHatred) and valid(playerHatred), "encounter hatred components are not ready")
    return ai, enemyHatred, playerHatred, nil, controller
end

function Engage.openingStatus(actor, pawn)
    if not valid(actor) then return { reason = "敌人已离场", gone = "invalid" } end
    if actor:IsActorBeingDestroyed() then return { reason = "敌人已离场", gone = "destroying" } end
    local _, _, _, reason, controller, missingController = context(actor, pawn)
    return { ready = reason == nil, dead = reason == "already-dead", reason = reason,
        controller = controller and controller:GetAddress(), controllerActor = controller,
        missingController = missingController }
end

local function reattachController(actor, controller)
    if not valid(controller) or controller:IsActorBeingDestroyed() then return false end
    local world = controller:GetWorld()
    if not valid(world) or world:GetAddress() ~= actor:GetWorld():GetAddress()
        or valid(unwrapped(controller:K2_GetPawn())) then return false end
    controller:Possess(actor)
    return true
end

function Engage.recoverOpeningController(actor, pawn, previousController)
    local status = Engage.openingStatus(actor, pawn)
    if not status.missingController then return status end
    if previousController then
        local ok, attempted = pcall(reattachController, actor, previousController)
        -- Read back even if the reflected call raised after modifying the pawn.
        if not ok or attempted then
            status = Engage.openingStatus(actor, pawn)
            if not status.missingController then
                status.recovery = "reattach"
                return status
            end
        end
    end
    actor:SpawnDefaultController()
    status = Engage.openingStatus(actor, pawn)
    status.recovery = "spawn-default"
    return status
end

local function read(actor, pawn, ai, enemyHatred, playerHatred)
    local state = ai.CurrentStateTag
    local stateName = state and state.TagName and text(state.TagName) or ""
    assert(type(ai.bAIStarted) == "boolean", "encounter AI start state is unavailable")
    return {
        started = ai.bAIStarted,
        state = stateName,
        inCombat = stateName == "AI.State.Combat" or stateName:sub(1, 16) == "AI.State.Combat.",
        hasTarget = contains(enemyHatred.HatredList, pawn),
        playerThreatened = contains(playerHatred.BeHatredList, actor),
        playerInCombat = pawn.AbilitySystemComponent:GetGameplayTagCount({ TagName = FName("CharacterState.InCombat") }) > 0,
    }
end

local function confirmed(details)
    return details.started and details.inCombat and details.hasTarget and details.playerThreatened
end

function Engage.read(actor, pawn)
    local ai, enemyHatred, playerHatred, reason = context(actor, pawn)
    if reason then return { dead = reason == "already-dead", ready = false, reason = reason } end
    return read(actor, pawn, ai, enemyHatred, playerHatred)
end

-- Retry on subsequent game-thread ticks when initial-action/native setup has
-- not finished. A failed native target acquisition is never reported as success.
-- Starting AI is guarded by its real bAIStarted flag, so retries do not restart
-- the initial action or repeatedly stack AI started/stopped tags.
function Engage.start(actor, pawn, request, now)
    if request ~= nil then
        assert(type(request) == "table" and type(now) == "number" and now > -math.huge and now < math.huge,
            "invalid encounter engagement retry context")
    end
    local ai, enemyHatred, playerHatred, reason = context(actor, pawn)
    if reason == "already-dead" then return true, reason, { dead = true } end
    if reason then return false, reason end
    local before = read(actor, pawn, ai, enemyHatred, playerHatred)
    if confirmed(before) then return true, nil, before end
    if not before.started then ai:StartAI() end
    assert(type(ai.bAIStarted) == "boolean", "encounter AI start state is unavailable")
    if not ai.bAIStarted then return false, "等待首领 AI 初始化后继承仇恨", before end
    if request then
        local identity = actor:GetAddress() .. ":" .. pawn:GetAddress() .. ":" .. actor:GetWorld():GetAddress()
        if request.identity ~= identity then request.identity, request.nextAt = identity, nil end
        -- Read confirmation on every poll, but leave an asynchronous transition
        -- time to settle before issuing another native transition request.
        if request.nextAt and now < request.nextAt then return false, "等待原生战斗状态接续", before end
        request.nextAt = now + 1
        request.count = (request.count or 0) + 1
    end
    -- Exact original BP_SGameAIComponent function: requires bAIStarted,
    -- AddActorToHatredList succeeds, then Awareness=100 and ToCombat.
    ai:ForceIntoCombat(pawn)
    local after = read(actor, pawn, ai, enemyHatred, playerHatred)
    if confirmed(after) then return true, nil, after end
    return false, "原生首领仇恨或战斗状态尚未确认", after
end

-- Per-enemy instance settings for the closed Dream Palace arena.
local AWARENESS_TAG = "AI.NeverDecreaseAwareness"
local TAG_LIBRARY = "/Script/ProjectPBZ.Default__PBZAbilityBlueprintLibrary"
local SENSE_FIELDS = {
    "SightRadius", "LoseSightRadius", "HorizontalHalfAngle", "VerticalHalfAngle",
    "PointOfViewBackwardOffset", "NearClippingRadius", "HearingRange",
    "AwarenessDecreaseSpeed", "AwarenessCurve",
}

local function coverArena(ai, radius, request)
    local current = ai:GetCurrentSenseConfig()
    assert(type(current.SightRadius) == "number" and type(current.LoseSightRadius) == "number",
        "原生感知范围未就绪")
    request.originalRadius = request.originalRadius or current.LoseSightRadius
    if current.SightRadius >= radius and current.LoseSightRadius >= radius then
        return current.SightRadius, current.LoseSightRadius
    end
    local setting = {}
    for _, field in ipairs(SENSE_FIELDS) do setting[field] = current[field] end
    setting.SightRadius = math.max(setting.SightRadius, radius)
    setting.LoseSightRadius = math.max(setting.LoseSightRadius, setting.SightRadius)
    ai:ConfigureSense(setting)
    local applied = ai:GetCurrentSenseConfig()
    assert(applied.SightRadius >= radius and applied.LoseSightRadius >= radius, "原生感知范围读回不匹配")
    return applied.SightRadius, applied.LoseSightRadius
end

local function observeLoss(actor, pawn, request, details)
    if not request.hadTarget or request.reportedLoss then return end
    details.distance = actor:GetDistanceTo(pawn)
    request.reportedLoss = true
    return details
end

function Engage.keepArena(actor, pawn, radius, request, now)
    local ai, enemyHatred, playerHatred, unavailable = context(actor, pawn)
    if unavailable then return end
    if not ai.bAIStarted then
        if not request.hadTarget or request.reportedLoss then return end
        return nil, nil, nil, observeLoss(actor, pawn, request, read(actor, pawn, ai, enemyHatred, playerHatred))
    end
    local asc = actor.AbilitySystemComponent
    local awarenessTag = { TagName = FName(AWARENESS_TAG) }
    if asc:GetGameplayTagCount(awarenessTag) == 0 then
        assert(required(TAG_LIBRARY):AddLooseGameplayTag(actor, awarenessTag, false), "无法保持浊梦敌人的战斗警觉")
    end
    local sight, loseSight = coverArena(ai, radius, request)
    local details = read(actor, pawn, ai, enemyHatred, playerHatred)
    if confirmed(details) then
        request.hadTarget, request.nextRecovery, request.reportedLoss = true, nil, nil
        return sight, loseSight
    end

    local loss = observeLoss(actor, pawn, request, details)
    -- Recover a previously engaged enemy after a long-distance target loss.
    -- Intentional AI stops, scripted target changes and native hatred guards still apply.
    if not request.hadTarget or details.hasTarget or now < (request.nextRecovery or 0) then
        return sight, loseSight, nil, loss
    end
    local distance = loss and loss.distance or actor:GetDistanceTo(pawn)
    if distance <= request.originalRadius or distance > radius then return sight, loseSight, nil, loss end
    if asc:GetGameplayTagCount({ TagName = FName("AI.DisableCombatAI") }) > 0
        or asc:GetGameplayTagCount({ TagName = FName("AI.DisableTargetSelector") }) > 0
        or not enemyHatred:CheckCanHatredTarget(pawn) then return sight, loseSight, nil, loss end
    request.nextRecovery = now + 2
    request.recovery = request.recovery or {}
    if Engage.start(actor, pawn, request.recovery, now) then
        request.reportedLoss = nil
        return sight, loseSight, distance, loss
    end
    return sight, loseSight, nil, loss
end

-- Observation only. Every optional diagnostic getter is isolated from combat.
function Engage.diagnose(actor, pawn)
    local ai, enemyHatred, playerHatred, reason = context(actor, pawn)
    if reason then return "ready=false reason=" .. tostring(reason) end
    local details = read(actor, pawn, ai, enemyHatred, playerHatred)
    local fields = {}
    for _, key in ipairs({ "started", "state", "inCombat", "hasTarget", "playerThreatened", "playerInCombat" }) do
        fields[#fields + 1] = key .. "=" .. tostring(details[key])
    end
    local function add(key, fn)
        local ok, value = pcall(fn)
        fields[#fields + 1] = key .. "=" .. (ok and tostring(value) or "unavailable")
    end
    add("canSenseEnemy", function() return required("/Script/SGameAI.Default__SGameAIStateUtils"):CanSense(actor) end)
    add("canAcquirePlayer", function() return enemyHatred:CheckCanHatredTarget(pawn) end)
    add("playerCanBeHatred", function() return playerHatred:CheckActorCanBeHatred(pawn) end)
    add("attitude", function() return actor:GetController():BlueprintGetTeamAttitudeTowards(pawn) end)
    for _, tagName in ipairs({ "AI.EnableState.Stopped", "AI.InitialActionNotExecuted", "AI.DisableCombatAI",
        "AI.Hatred.CanNotHatredOthers", "AI.Hatred.CanNotBeHatred", "AI.Hatred.IgnoreByNPC" }) do
        add("enemy." .. tagName, function() return actor.AbilitySystemComponent:GetGameplayTagCount({ TagName = FName(tagName) }) end)
        add("player." .. tagName, function() return pawn.AbilitySystemComponent:GetGameplayTagCount({ TagName = FName(tagName) }) end)
    end
    return table.concat(fields, " ")
end

-- Link only the actors explicitly supplied by the current MOD stage. Native
-- AI startup/proximity alone is not a player-aggro signal: first verify that
-- one actor's original hatred lists actually name this same player both ways.
-- The returned state contains identities/counters only and is discarded by
-- Challenge.clearStage. It does not retain actors from another stage/world.
function Engage.linkGroup(pawn, actors, state, now, enabled, engagedSignal)
    assert(type(actors) == "table" and #actors > 0 and type(now) == "number" and now > -math.huge and now < math.huge,
        "encounter group linkage input is unavailable")
    if not valid(pawn) or pawn:IsActorBeingDestroyed() then return nil, false, "player-unavailable" end
    local playerWorld = pawn:GetWorld()
    local asc, attributes = pawn.AbilitySystemComponent, pawn.AttributeSetBase
    if not valid(playerWorld) or not valid(asc) or not valid(attributes)
        or type(attributes.Health.CurrentValue) ~= "number" or not (attributes.Health.CurrentValue > 0)
        or asc:GetGameplayTagCount({ TagName = FName("CharacterState.Dead") }) > 0 then
        return nil, false, "player-unavailable"
    end
    local owner = pawn:GetAddress() .. ":" .. playerWorld:GetAddress()
    local keys, live, used = { owner }, {}, {}
    for _, actor in ipairs(actors) do
        if valid(actor) and not actor:IsActorBeingDestroyed() then
            local world = actor:GetWorld()
            -- Validate every surviving identity before mutating any member.
            assert(valid(world) and world:GetAddress() == playerWorld:GetAddress(),
                "encounter group actor belongs to another world")
            assert(actor:GetAddress() ~= pawn:GetAddress(), "encounter group cannot target itself")
            assert(not used[actor:GetAddress()], "encounter group contains duplicate actor identities")
            used[actor:GetAddress()] = true
            keys[#keys + 1], live[#live + 1] = tostring(actor:GetAddress()), actor
        end
    end
    local identity = table.concat(keys, ":")
    local sameGroup = state and state.owner == owner
    if sameGroup and state.identity ~= identity then
        for address in pairs(used) do
            if not state.members[address] then sameGroup = false; break end
        end
    end
    if not sameGroup then
        state = { owner = owner, identity = identity, members = used, sources = {}, requests = {} }
    elseif state.identity ~= identity then
        -- Challenge removes defeated members from the living roster. If the
        -- last verified source died during acquisition, finish the accepted
        -- pull on the survivors while that native observation is still recent.
        for address in pairs(state.members) do
            if not used[address] then
                local observedAt = state.sources[address]
                if observedAt then state.handoffUntil = observedAt + 5 end
                state.requests[address] = nil
            end
        end
        state.identity, state.members, state.nextAt = identity, used, nil
    end
    if enabled ~= true then
        state.enabled, state.nextAt, state.deadline, state.complete = false, nil, nil, false
        state.sources, state.requests, state.handoffUntil, state.nextLogAt = {}, {}, nil, nil
        state.triggered = false
        return state, false, "paused"
    end
    if state.enabled == false then state.nextAt, state.deadline = nil, nil end
    state.enabled = true
    local firstCombatSignal = engagedSignal == true and state.engagedSignal ~= true
    state.engagedSignal = engagedSignal == true
    -- Hatred can be established just before the native Combat state changes.
    -- Poll that read-only proof at a bounded rate; a first Combat signal may
    -- request an immediate check but can never authorize mutation by itself.
    if state.nextAt and now < state.nextAt and not firstCombatSignal then return state, state.complete == true, "waiting-for-native-retry" end
    state.nextAt = now + 0.25
    local pending, sources = {}, {}
    for _, actor in ipairs(live) do
        local details = Engage.read(actor, pawn)
        if not details.dead then
            if details.hasTarget and details.playerThreatened then sources[actor:GetAddress()] = now end
            if not confirmed(details) then pending[#pending + 1] = actor end
        end
    end
    state.sources = sources
    local hasPlayerHatred = next(sources) ~= nil
    if hasPlayerHatred then state.handoffUntil = nil end
    -- Leashes and native transitions can drop a relationship later in the
    -- same stage. Outside a just-observed death handoff, wait for a fresh pull.
    if not hasPlayerHatred and not (state.handoffUntil and now < state.handoffUntil) then
        state.triggered, state.complete, state.deadline = false, false, nil
        state.requests, state.handoffUntil, state.nextLogAt = {}, nil, nil
        return state, false, "waiting-for-player-hatred"
    end
    state.triggered = true
    state.deadline = state.deadline or now + 5
    local complete, reason = true, nil
    for _, actor in ipairs(pending) do
        local address = actor:GetAddress()
        local request = state.requests[address] or {}
        state.requests[address] = request
        local acquired, failure = Engage.start(actor, pawn, request, now)
        if not acquired then complete, reason = false, failure end
    end
    -- Native initial actions can outlive the advisory deadline. A living peer
    -- must never be deleted through Challenge.fail merely for taking longer.
    -- Keep reads bounded to 250ms and each native request to once per second.
    if not complete and now >= state.deadline and now >= (state.nextLogAt or 0) then
        state.nextLogAt = now + 5
        print("[PBZTestArenaNative] Group engagement pending; reason=" .. tostring(reason) .. "\n")
    end
    state.complete = complete
    if complete then state.deadline, state.requests, state.handoffUntil, state.nextLogAt = nil, {}, nil, nil end
    return state, complete, reason
end

return Engage
