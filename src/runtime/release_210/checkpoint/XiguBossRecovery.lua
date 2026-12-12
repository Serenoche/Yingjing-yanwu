local Terrain = require("ArenaTerrain")
local Engage = require("EncounterEngage")
local SceneArena = require("SceneArena")
local Recovery = {}

local NATIVE = "/Script/ProjectPBZ.Default__PBZBlueprintFunctionLibrary"
local ACTIONS = "/Script/SGameUtils.Default__AbilityUtils"
local CLEAR = { R = 0, G = 0, B = 0, A = 0 }
-- EObjectTypeQuery values for WorldStatic and WorldDynamic in the default collision profile.
local LANDING_OBJECT_TYPES = { 0, 1 }
local PENDING = 0x08023600
local BOUNDARY_OBSERVE_DISTANCE = 450
local BOUNDARY_RETURN_DISTANCE = 1000
local BOUNDARY_GRACE = 1
local INWARD_PROGRESS_DISTANCE = 30
local SKILL_GRACE = 6
local FALL_CONFIRM = .35
local SKILL_FALL_CONFIRM = 1.25
local RECOVERY_TIMEOUT = 5
local RETRY_INTERVAL = .35
local REENGAGE_TIMEOUT = 5
local MOVEMENT_LOCK_TIMEOUT = 2.5

local function valid(object)
    return object and type(object.IsValid) == "function" and object:IsValid()
end

local function live(actor, world)
    if not valid(actor) or actor:HasAnyFlags(PENDING) or actor:IsActorBeingDestroyed() then return false end
    local owner = SceneArena.runtimeWorld(actor)
    return valid(owner) and owner:GetAddress() == world
end

local function finite(value)
    return type(value) == "number" and value > -math.huge and value < math.huge
end

local function threat(at, halfHeight, scene, movement, safeGround, pawn, system, actor)
    if not (finite(at.X) and finite(at.Y) and finite(at.Z)) then return "坐标失效", "invalid" end
    local foot = at.Z - halfHeight
    if foot < scene.combatHeight.min - 120 then return "跌出战区地面", "below" end
    local edge = Terrain.distanceToBoundarySquared(at, scene)
    if scene.edgeProtection and valid(movement) and movement.MovementMode == 3 then
        local velocity = movement.Velocity
        local safeFloor = safeGround and math.max(scene.combatHeight.min, safeGround.Z-280) or scene.combatHeight.min
        if velocity and finite(velocity.Z) and velocity.Z < -350 and foot + velocity.Z*.25 < safeFloor then
            local floor = Terrain.floorAt(pawn, system, at, foot+45, scene.combatHeight.min-50, { actor })
            if not floor or floor < scene.combatHeight.min then
                return edge > 120^2 and "越界后向下坠落" or "战区内失去落脚地面", "fall"
            end
        end
    end
    if edge >= BOUNDARY_RETURN_DISTANCE^2 then return "持续离开战区", "boundary", math.sqrt(edge) end
    if edge >= BOUNDARY_OBSERVE_DISTANCE^2 then return nil, nil, math.sqrt(edge) end
end

local function recoveryGrace(actor, movement, danger)
    if danger == "fall" then
        -- A skill may descend across a gap before reaching its intended landing.
        return valid(actor:GetCurrentMontage()) and SKILL_FALL_CONFIRM or FALL_CONFIRM
    end
    if danger == "boundary" then
        local mode = valid(movement) and movement.MovementMode
        if mode == 3 or mode == 5 or mode == 6 or valid(actor:GetCurrentMontage()) then return SKILL_GRACE end
        return BOUNDARY_GRACE
    end
    return 0
end

local function freeAt(position, pawn, actor, run, system, radius, halfHeight)
    local offset = pawn:K2_GetActorLocation()
    if (position.X-offset.X)^2 + (position.Y-offset.Y)^2 < (radius+175)^2
        and math.abs(position.Z-offset.Z) < halfHeight+160 then return false end
    for _, other in ipairs(run.bosses) do
        if other ~= actor and live(other, run.encounterWorld) and other:IsAlive() then
            local at = other:K2_GetActorLocation()
            if (position.X-at.X)^2 + (position.Y-at.Y)^2 < (radius+200)^2
                and math.abs(position.Z-at.Z) < halfHeight+250 then return false end
        end
    end
    local above = { X = position.X, Y = position.Y, Z = position.Z+2 }
    return not system:CapsuleTraceSingleForObjects(pawn, position, above, radius, halfHeight,
        LANDING_OBJECT_TYPES, false, { actor }, 0, {}, true, CLEAR, CLEAR, 0)
end

local function chooseLanding(record, actor, pawn, system, run, radius, halfHeight)
    local points = {}
    if record.safeGround then points[1] = record.safeGround end
    for _, point in ipairs(run.scene.spawnPoints) do points[#points+1] = point end
    for _, point in ipairs(run.scene.phaseReturnPoints or {}) do points[#points+1] = point end
    local ignore = { actor }
    for _, point in ipairs(points) do
        local ground = Terrain.recoveryGround(pawn, system, run.scene, point, ignore)
        if ground then
            local at = { X = ground.X, Y = ground.Y, Z = ground.Z+halfHeight+10 }
            if freeAt(at, pawn, actor, run, system, radius, halfHeight) then return at end
        end
    end
end

local function stopAndReturn(actor, position)
    local movement, asc = actor.CharacterMovement, actor.AbilitySystemComponent
    local actions, native = StaticFindObject(ACTIONS), StaticFindObject(NATIVE)
    if not (valid(movement) and valid(asc) and valid(actions) and valid(native)) then return false end
    actions:CancelAbilitiesByTag(asc, { GameplayTags = { { TagName = FName("Ability.Action") } }, ParentTags = {} },
        { GameplayTags = {}, ParentTags = {} })
    if not valid(actor) or actor:IsActorBeingDestroyed() or not actor:IsAlive() then return false end
    local montage = actor:GetCurrentMontage()
    if valid(montage) then actor:StopAnimMontage(montage) end
    movement:StopMovementImmediately()
    local facing = { Pitch = 0, Yaw = actor:K2_GetActorRotation().Yaw, Roll = 0 }
    if not native:PBZActorTeleportTo(actor, position, facing, false, false) then return false end
    movement:StopMovementImmediately()
    if movement.MovementMode ~= 1 and movement.MovementMode ~= 2 then movement:SetMovementMode(1, 0) end
    local at = actor:K2_GetActorLocation()
    return (at.X-position.X)^2 + (at.Y-position.Y)^2 + (at.Z-position.Z)^2 <= 90^2
end

local function resumeCombat(run, record, actor, pawn, now)
    if not record.engageUntil then return end
    local at, height = pawn:K2_GetActorLocation(), run.scene.combatHeight
    if not run.startedAt or (run.practice and run.practice.state.ai == false)
        or (run.theater == "boss" and (not run.practice or not run.theaterFreeFight))
        or at.Z < height.min or at.Z > height.max
        or not Terrain.contains(at, run.scene.combatBoundary) then
        record.engageUntil, record.engage = nil, nil
        return
    end
    local ok, acquired = pcall(Engage.start, actor, pawn, record.engage, now)
    if ok and acquired then
        record.engageUntil, record.engage = nil, nil
    elseif now >= record.engageUntil then
        record.engageUntil, record.engage = nil, nil
        print(("[PBZXiguBossRecovery] scene=%s target=%s stage=%d reengage_unconfirmed\n")
            :format(run.scene.id, run.entry.id, run.stageIndex))
    end
end

local function watchBoss(record, actor, pawn, system, run, now, arriving)
    local present = live(actor, run.encounterWorld)
    -- The rest of a group can keep fighting after a member's defeat is accepted.
    -- Ignore that member's corpse, and resume protection if the actor revives.
    if record.defeated and #run.bosses > 1 then
        if not present or not actor:IsAlive() then return end
        record.defeated = nil
    end
    local recoveringFromFall = record.recoveryDeadline and record.danger ~= "boundary"
    if not present then
        if recoveringFromFall then return false, "首领在越界后离场" end
        if arriving and not record.defeated then return false, "首领在入场期间意外消失" end
        return
    end
    if not run.ownedActors[actor:GetAddress()] then return end
    local capsule = actor.CapsuleComponent
    if not valid(capsule) then return end
    local half = capsule:GetScaledCapsuleHalfHeight()
    local position = actor:K2_GetActorLocation()
    local at = { X = position.X, Y = position.Y, Z = position.Z }
    local movement = actor.CharacterMovement
    local reason, danger, distance = threat(at, half, run.scene, movement, record.safeGround, pawn, system, actor)
    if not actor:IsAlive() then
        if danger == "below" or (danger == "fall" and record.danger == "fall" and
            now-record.dangerAt >= recoveryGrace(actor, movement, danger))
            or (run.scene.guardTerrainDefeat and danger == "invalid") then
            return false, "首领因地形异常离场"
        end
        record.defeated = true
        return
    end
    record.defeated = nil
    local mounted
    for _, mount in ipairs(run.mounts or {}) do
        if valid(mount.rider) and mount.rider:GetAddress() == actor:GetAddress() then
            mounted = run.mountPreparation ~= nil
            if live(mount.horse, run.encounterWorld) and mount:owns(mount.horse) and mount.horse:IsAlive() then
                mounted = true
                local horseCapsule = mount.horse.CapsuleComponent
                if valid(horseCapsule) then
                    local horseReason, horseDanger, horseDistance = threat(mount.horse:K2_GetActorLocation(),
                        horseCapsule:GetScaledCapsuleHalfHeight(), run.scene, mount.horse.CharacterMovement, record.safeGround,
                        pawn, system, mount.horse)
                    if horseDanger and (not danger or danger == "boundary"
                        or (danger == "fall" and horseDanger ~= "boundary")) then
                        reason, danger, distance = horseReason, horseDanger, horseDistance
                    end
                end
            end
            break
        end
    end
    if distance and not record.outside then
        print(("[PBZXiguBossRecovery] scene=%s target=%s stage=%d outside_cm=%.0f\n")
            :format(run.scene.id, run.entry.id, run.stageIndex, distance))
    end
    record.outside = distance ~= nil
    if not reason then
        record.danger, record.dangerAt, record.recoveryDeadline = nil, nil, nil
        if record.checkMovementUntil then
            if valid(movement) and movement.MovementMode == 0 and not valid(actor:GetCurrentMontage()) then
                record.movementLockedAt = record.movementLockedAt or now
                if now-record.movementLockedAt >= MOVEMENT_LOCK_TIMEOUT then
                    return false, "首领回位后移动状态持续未恢复"
                end
            else
                record.movementLockedAt = nil
                if now >= record.checkMovementUntil then record.checkMovementUntil = nil end
            end
        end
        local foot = at.Z-half
        if foot >= run.scene.combatHeight.min and foot <= run.scene.combatHeight.max
            and valid(movement) and (movement.MovementMode == 1 or movement.MovementMode == 2)
            and Terrain.contains(at, run.scene.combatBoundary) then
            record.safeGround = { X = at.X, Y = at.Y, Z = foot }
        end
        if not arriving then resumeCombat(run, record, actor, pawn, now) end
        return
    end
    if record.danger ~= danger then
        record.danger, record.dangerAt, record.recoveryDeadline = danger, now, nil
        record.edgeDistance, record.inwardAt, record.boundaryRetryAt = distance, now, nil
    end
    record.movementLockedAt = nil
    local age = now-record.dangerAt
    local wait = recoveryGrace(actor, movement, danger)
    local blockCombat = danger ~= "boundary"
    if not blockCombat then
        -- Compare against the last meaningful position so slow inward movement
        -- counts even when each individual sample moves less than the tolerance.
        local change = distance-record.edgeDistance
        if math.abs(change) >= INWARD_PROGRESS_DISTANCE then
            record.edgeDistance = distance
            if change < 0 then record.inwardAt = now end
        end
        if now-record.inwardAt < BOUNDARY_GRACE then
            record.recoveryDeadline = nil
            return
        end
        if now < (record.boundaryRetryAt or 0) then return end
    end
    if age < wait then
        record.recoveryDeadline = nil
        return
    end
    -- Native mount attachment and damage redirection belong to the rider script.
    if mounted then
        if blockCombat then return false, "骑乘组合离场，需一起重置" end
        return
    end
    if not record.recoveryDeadline then
        record.recoveryDeadline = now+RECOVERY_TIMEOUT
        local edge = distance and (" outside_cm=%.0f"):format(distance) or ""
        print(("[PBZXiguBossRecovery] scene=%s target=%s stage=%d recovering reason=%s xyz=(%s,%s,%s) movement=%s observed=%.2fs%s\n")
            :format(run.scene.id, run.entry.id, run.stageIndex, reason, tostring(at.X), tostring(at.Y), tostring(at.Z),
                valid(movement) and tostring(movement.MovementMode) or "unknown", age, edge))
    end
    if now >= record.recoveryDeadline then
        if blockCombat then return false, "首领无法安全回位：" .. reason end
        record.recoveryDeadline, record.boundaryRetryAt = nil, now+RECOVERY_TIMEOUT
        print(("[PBZXiguBossRecovery] scene=%s target=%s stage=%d boundary_return_deferred outside_cm=%.0f\n")
            :format(run.scene.id, run.entry.id, run.stageIndex, distance))
        return
    end
    if not record.returnWindow or now-record.returnWindow > 10 then record.returnWindow, record.returns = now, 0 end
    if record.returns >= 3 or now < (record.nextRecoveryAt or 0) then return blockCombat end
    record.nextRecoveryAt = now+RETRY_INTERVAL

    local ok, returned = pcall(function()
        local radius = capsule:GetScaledCapsuleRadius()
        local position = chooseLanding(record, actor, pawn, system, run, radius, half)
        return position and stopAndReturn(actor, position)
    end)
    if ok and returned then
        record.danger, record.dangerAt, record.recoveryDeadline = nil, nil, nil
        record.returns = record.returns+1
        if arriving then
            local address = actor:GetAddress()
            if run.engagePending then run.engagePending[address] = nil end
            if run.engageRequests then run.engageRequests[address] = nil end
        else
            record.engageUntil, record.engage = now+REENGAGE_TIMEOUT, {}
        end
        record.checkMovementUntil, record.movementLockedAt = now+REENGAGE_TIMEOUT, nil
        print(("[PBZXiguBossRecovery] scene=%s target=%s stage=%d returned reason=%s\n")
            :format(run.scene.id, run.entry.id, run.stageIndex, reason))
        return true
    end
    if not ok and record.lastError ~= returned then
        record.lastError = returned
        print("[PBZXiguBossRecovery] retry " .. tostring(returned) .. "\n")
    end
    return blockCombat
end

local function sample(run, gameplay, system, pawn, now, terminalSample, arriving)
    if not run.scene.bossRecovery or not run.encounterWorld or not run.ownedActors or gameplay:IsGamePaused(pawn)
        or not live(pawn, run.encounterWorld) then return end
    local attributes, asc = pawn.AttributeSetBase, pawn.AbilitySystemComponent
    local hp = valid(attributes) and attributes.Health.CurrentValue
    if not finite(hp) or hp <= 0 or not valid(asc)
        or asc:GetGameplayTagCount({ TagName = FName("CharacterState.Dead") }) ~= 0 then return end
    local state = run.bossRecoveryState
    if not state or state.bosses ~= run.bosses then
        state = { bosses = run.bosses, records = {}, nextSample = 0 }
        run.bossRecoveryState = state
    end
    if not terminalSample and now < state.nextSample then return state.waiting end
    state.nextSample, state.waiting = now+.10, false
    for index, actor in ipairs(state.bosses) do
        local record = state.records[index] or {}
        state.records[index] = record
        local pending, reason = watchBoss(record, actor, pawn, system, run, now, arriving)
        if reason then return false, reason end
        if pending then state.waiting = true end
    end
    return state.waiting
end

function Recovery.update(run, gameplay, system, pawn, now, terminalSample)
    if run.status ~= "ready" and run.status ~= "combat" then return end
    return sample(run, gameplay, system, pawn, now, terminalSample)
end

function Recovery.protectArrival(run, gameplay, system, pawn, now)
    if run.palace or run.stageIndex <= 1 or not run.bosses[1] then return end
    local step = run.transitionStep
    if step ~= "loading" and step ~= "in" and step ~= "engage"
        and not (run.phaseTravel and run.phaseTravel.restored) then return end
    local pending, reason = sample(run, gameplay, system, pawn, now, run.mountPreparation ~= nil, true)
    if reason then
        run:restartAfterBossExit(reason, now)
        return true, true
    end
    return pending
end

return Recovery
