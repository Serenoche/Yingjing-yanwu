-- Run with the checkpoint runtime on package.path.
local function noop() end

for _, name in ipairs({
    "ArenaLoadout", "ArenaLoadoutRestore", "AbilityChallenge", "ChallengeMedicine",
    "EncounterPlayerState", "XiguArena", "BloodyPalaceMenu", "StageFade", "BloodyPalacePortal",
    "BloodyPalaceGateScene", "PracticeMode", "BloodyPalaceMusic", "DreamPalaceProfile",
    "DreamPalaceCombatAwards", "DreamPalaceDefense", "DreamPalaceSettlement", "DreamPalacePreload",
    "CombatSpawn", "ChallengeMenu", "ChallengeVictory", "EncounterCatalog", "SpawnClass",
    "ArenaScenes", "LionArena", "XiguBossArena", "JingYeMount", "HuaShanSquad", "TieYuCombo",
    "GauntletTravel", "ChiLianArena", "BattleMusic", "GameplayDifficulty", "BloodyPalaceMechanics",
    "DreamPalaceFormation",
}) do
    package.loaded[name] = {}
end

package.loaded.BloodyPalaceProgress = {
    floor = function() return nil, 1, false end,
    sourceFloor = function(floor) return floor end,
    elapsed = function(startedAt, now) return (now - startedAt) * 1000 end,
}
package.loaded.DreamPalaceBalance = { recoveryTargets = noop }
package.loaded.RetryPreload = { beforeSpawn = function() return true end, close = noop }
package.loaded.CombatSpawn.clearStoryFlow = noop
package.loaded.PlayerProfile = { normalizeSkillLevel = function(_, level) return level end }
package.loaded.PlayerCustom = { groups = function() return 0 end }
package.loaded.ArenaBossMechanics = { new = noop, closeFor = noop }
package.loaded.LionOverheat = { clear = noop }
package.loaded.XiguBossRecovery = { update = noop }
package.loaded.PracticeBossInfo = { close = noop }

local Palace = require("BloodyPalace")
local Engage = require("EncounterEngage")

local address = 100
local function object(fields)
    address = address + 1
    fields.address = address
    function fields:GetAddress() return self.address end
    function fields:IsValid() return not self.invalid end
    return fields
end

local function list()
    local values = {}
    function values:ForEach(visitor)
        for index, value in ipairs(self) do visitor(index, value) end
    end
    return values
end

FName = function(name) return name end
local world, aiClass, hatredClass = object({}), object({}), object({})
function StaticFindObject(path)
    if path:match("SGameAIComponent$") then return aiClass end
    if path:match("HatredManagerComponent_C$") then return hatredClass end
    error("unexpected reflected object " .. path)
end

local function pawn()
    local actor = object({
        world = world, spawnAttempts = 0, starts = 0, forces = 0,
        hatred = object({ HatredList = list(), BeHatredList = list() }),
        AttributeSetBase = object({ Health = { CurrentValue = 100 } }),
    })
    actor.AbilitySystemComponent = object({ GetGameplayTagCount = function(_, tag)
        return tag.TagName == "CharacterState.Dead" and actor.dead and 1 or 0
    end })
    function actor:GetWorld() return self.world end
    function actor:K2_GetActorLocation() return { X = 3410.82, Y = 286462.21, Z = 1999306.1 } end
    function actor:IsActorBeingDestroyed() return self.destroying == true end
    function actor:K2_DestroyActor() self.destroying, self.invalid = true, true end
    function actor:GetController() return self.controller end
    function actor:GetComponentByClass(class) assert(class == hatredClass); return self.hatred end
    return actor
end

local function installController(actor)
    local ai = object({ Pawn = actor, bAIStarted = false })
    function ai:StartAI()
        self.bAIStarted = true
        actor.starts = actor.starts + 1
    end
    function ai:ForceIntoCombat(player)
        actor.forces = actor.forces + 1
        if not actor.delayHatred then
            self.CurrentStateTag = { TagName = "AI.State.Combat" }
            actor.hatred.HatredList[#actor.hatred.HatredList + 1] = player
            player.hatred.BeHatredList[#player.hatred.BeHatredList + 1] = actor
        end
    end
    local controller = object({ pawn = actor, GetComponentByClass = function(_, class)
        assert(class == aiClass)
        return ai
    end })
    function controller:GetWorld() return actor.world end
    function controller:IsActorBeingDestroyed() return self.destroying == true end
    function controller:K2_GetPawn() return self.pawn end
    function controller:Possess(target)
        assert(not self.pawn and target == actor)
        self.pawn, target.controller = target, self
    end
    actor.controller = controller
    return controller
end

local function wave(count)
    local actors = {}
    for index = 1, count or 4 do
        local actor = pawn()
        installController(actor)
        function actor:SpawnDefaultController()
            self.spawnAttempts = self.spawnAttempts + 1
            if not self.cannotRecover then installController(self) end
        end
        actors[index] = actor
    end
    return actors
end

local function newObserver(_, actors)
    local observer = { recordsByAddress = {}, currentRecords = {}, reads = 0 }
    for _, actor in ipairs(actors) do
        local record = { dead = false }
        observer.recordsByAddress[actor.address] = record
        observer.currentRecords[#observer.currentRecords + 1] = record
    end
    function observer:read(now)
        self.reads = self.reads + 1
        -- A native combat observation from any individual living actor must not
        -- start the clock or reach the missing-actor assertion during opening.
        return { engaged = true, bossMissing = self.bossMissing, bossDead = self.bossDead,
            endedAt = self.bossDead and now or nil, damageTaken = 1 }
    end
    function observer:close() self.closed = true end
    return observer
end
package.loaded.ChallengeSignals = { newEncounter = newObserver }
local Challenge = require("Challenge")

local function newRun(floor)
    floor = floor or 13
    local player, actors = pawn(), wave(floor == 50 and 5 or 4)
    local ids = floor == 50 and { "E047", "M078", "M075", "M077", "M065" }
        or { "M036", "M041", "M012", "M029" }
    local members = {}
    for index, id in ipairs(ids) do members[index] = { id = id } end
    local fade = { reveal = function(self) self.revealed = true end, close = function(self) self.closed = true end }
    local menu = { releasePlayer = function(self) self.released = true end, update = function() return true end }
    local palace = setmetatable({ floor = floor, cleared = floor - 1, state = "combat", pawn = player,
        engagement = {}, fade = fade, menu = menu, milliseconds = 42000, rewardMilliseconds = 9000,
        combatBonus = 0, rewards = {},
        beforeTick = noop }, Palace)
    local challenge = setmetatable({ palace = palace, pawnAddress = player.address, stageIndex = 1, status = "ready",
        scene = {}, entry = { stages = { { members = members, regularMobs = true } } }, enemyCycle = 1,
        playerCycle = 2, skillLevel = 1, boss = actors[1], bosses = actors, observer = newObserver(player, actors),
        updateMenuOnly = noop, applyAbilityLoadout = noop,
    }, Challenge)
    palace:onStageReady(challenge)
    local realNow = 0
    local gameplay = { GetRealTimeSeconds = function() return realNow end,
        IsGamePaused = function() return false end }
    local function tick(now, real)
        realNow = real or now
        challenge:tick(gameplay, {}, player, now)
    end
    return challenge, palace, actors, player, tick, fade
end

local messages, originalPrint = {}, print
print = function(message) messages[#messages + 1] = message end
local function logged(...)
    for _, message in ipairs(messages) do
        local match = true
        for _, part in ipairs({ ... }) do
            if not message:find(part, 1, true) then match = false; break end
        end
        if match then return true end
    end
    return false
end

do
    local challenge, palace, actors, _, tick, fade = newRun()
    local lost = actors[4]
    local spawnController = lost.controller:GetAddress()
    lost.controller = nil
    tick(0)
    tick(.24)
    assert(challenge.observer.reads == 2 and not challenge.startedAt and not challenge.awake)
    for _, actor in ipairs(actors) do assert(actor.spawnAttempts == 0 and actor.starts == 0) end
    tick(.25)
    assert(lost.spawnAttempts == 1 and lost.controller:GetAddress() ~= spawnController)
    for index = 1, 3 do assert(actors[index].spawnAttempts == 0) end
    for _, actor in ipairs(actors) do assert(actor.starts == 1 and actor.forces == 1) end
    assert(challenge.startedAt == .25 and challenge.awake and not palace.engagement and fade.revealed)
    assert(logged("floor=13", "slot=4", "unit=M029", "event=spawned", "controller=" .. spawnController))
    assert(logged("floor=13", "unit=M029", "event=waiting", "controller=none"))
    assert(logged("floor=13", "unit=M029", "event=controller-retry", "attempt=1", "recovery=spawn-default"))
    for _, id in ipairs({ "M036", "M041", "M012", "M029" }) do assert(logged("unit=" .. id, "event=engaged")) end
end

do
    local challenge, palace, actors, _, tick = newRun()
    local lost = actors[1]
    local original = lost.controller
    original.pawn, lost.controller, lost.cannotRecover = nil, nil, true
    tick(0)
    assert(not challenge.startedAt)
    tick(.25)
    assert(lost.controller == original and original:K2_GetPawn() == lost and lost.spawnAttempts == 0)
    assert(challenge.awake and challenge.startedAt == .25 and not palace.engagement)
    assert(logged("floor=13", "unit=M036", "event=controller-retry", "recovery=reattach"))
end

do
    local challenge, palace, actors, _, tick = newRun()
    actors[4].delayHatred = true
    tick(0)
    assert(palace.engagement and not challenge.awake and not challenge.startedAt and actors[1].forces == 1)
    installController(actors[1])
    tick(.25)
    assert(actors[1].forces == 2 and actors[1].spawnAttempts == 0 and not challenge.startedAt)
    actors[4].delayHatred = false
    tick(1)
    assert(challenge.awake and challenge.startedAt == 1)
end

do
    local challenge, palace, actors, player, tick, fade = newRun()
    local originalObserver = challenge.observer
    actors[4].controller, actors[4].cannotRecover = nil, true
    for _, now in ipairs({ 0, .75, 2.75, 4.75, 6.75, 12 }) do tick(now) end
    assert(actors[4].spawnAttempts == 3 and fade.closed and palace.menu.released)
    assert(originalObserver.closed and challenge.retryingPalaceOpening and not challenge.boss)
    for _, actor in ipairs(actors) do assert(actor.destroying) end
    assert(not palace.closed and palace.floor == 13 and palace.cleared == 12 and not challenge.startedAt)
    assert(palace.milliseconds == 42000 and palace.rewardMilliseconds == 9000)

    local rebuilt = wave()
    local rebuilds = 0
    function challenge:spawnStage()
        rebuilds = rebuilds + 1
        self.boss, self.bosses = rebuilt[1], rebuilt
        return true
    end
    tick(13)
    rebuilt[4].controller, rebuilt[4].cannotRecover = nil, true
    for _, now in ipairs({ 13.25, 14, 16, 18, 25.25, 30 }) do tick(now) end
    assert(rebuilds == 1 and palace.engagement and palace.engagement.notice and not palace.fade)
    assert(not palace.closed and palace.floor == 13 and palace.cleared == 12 and not challenge.startedAt)
    assert(palace.milliseconds == 42000 and palace.rewardMilliseconds == 9000)
    for _, actor in ipairs(rebuilt) do assert(not actor.destroying) end
    assert(Engage.openingStatus(rebuilt[4], player).missingController)
    assert(logged("opening stage still recovering", "floor=13", "M029[4]"))

    rebuilt[4].cannotRecover = false
    tick(40)
    assert(challenge.awake and challenge.startedAt == 40 and not palace.engagement)
    assert(palace:currentFloorTime(challenge, 41) == 1000 and rebuilds == 1 and palace.floor == 13)
end

do
    local challenge, palace, actors, player, tick = newRun()
    local actor = actors[1]
    assert(Engage.recoverOpeningController(actor, player).ready and actor.spawnAttempts == 0)
    local previous = actor.controller
    previous.pawn, actor.controller = actors[2], nil
    assert(Engage.recoverOpeningController(actor, player, previous).ready and actor.spawnAttempts == 1)
    assert(previous:K2_GetPawn() == actors[2] and actor.controller ~= previous)
    actor.controller, actor.destroying = nil, true
    assert(Engage.recoverOpeningController(actor, player, previous).gone == "destroying" and actor.spawnAttempts == 1)
    actor.destroying, actor.dead = false, true
    assert(Engage.recoverOpeningController(actor, player, previous).dead and actor.spawnAttempts == 1)
    actor.dead, actor.world = false, object({})
    assert(not pcall(Engage.recoverOpeningController, actor, player, previous) and actor.spawnAttempts == 1)
end

do
    local callback, removed
    RegisterHook = function(path, fn)
        assert(path:match("BP_PBZAIController_C:ReceiveUnPossess$"))
        callback = fn
        return 31, 32
    end
    UnregisterHook = function(_, pre, post)
        assert(pre == 31 and post == 32)
        removed = true
    end
    local challenge, palace, actors, player, tick = newRun(50)
    local function argument(value) return { get = function() return value end } end
    callback(argument(actors[5].controller), argument(player))
    assert(not logged("floor=50", "event=native-unpossess"))
    callback(argument(actors[1].controller), argument(actors[1]))
    assert(logged("floor=50", "unit=E047", "event=native-unpossess", "position="))
    callback(argument(actors[5].controller), argument(actors[5]))
    assert(logged("floor=50", "unit=M065", "event=native-unpossess", "position="))
    actors[5].controller, actors[5].cannotRecover = nil, true
    local firstPoint, secondPoint = { X = 100, Y = 100 }, { X = 200, Y = 100 }
    challenge.palaceOpeningPoints = { [5] = firstPoint }
    for _, now in ipairs({ 0, .75, 2.75, 4.75, 12 }) do tick(now) end
    assert(removed and actors[5].spawnAttempts == 3 and challenge.retryingPalaceOpening.members[5])
    RegisterHook, UnregisterHook = nil, nil
    local spawned, rebuilds = nil, 0
    function challenge:spawnStage()
        rebuilds = rebuilds + 1
        assert(self.retryingPalaceOpening.attempt == rebuilds and self.retryingPalaceOpening.members[5])
        assert(not self.retryingPalaceOpening.members[1])
        local rejected = self.retryingPalaceOpening.rejectedPoints[5]
        assert(rejected[1] == firstPoint and rejected[2] == (rebuilds == 2 and secondPoint or nil))
        self.palaceOpeningPoints = { [5] = secondPoint }
        spawned = wave(5)
        self.boss, self.bosses = spawned[1], spawned
        return true
    end
    tick(13)
    spawned[5].controller, spawned[5].cannotRecover = nil, true
    spawned[5].CharacterMovement = object({ MovementMode = 3, Velocity = { Z = -550 } })
    tick(13.25)
    assert(logged("floor=50", "unit=M065", "controller=none", "movementMode=3", "vz=-550"))
    local observer = challenge.observer
    spawned[5].invalid = true
    assert(Engage.openingStatus(spawned[5], player).gone == "invalid")
    tick(13.50)
    assert(observer.closed and not observer.currentRecords[5].dead and not challenge.awake)
    assert(logged("floor=50", "unit=M065", "敌人已离场", "actorState=invalid", "last position="))
    tick(14)
    tick(14.25)
    assert(rebuilds == 2 and challenge.awake and challenge.startedAt == 14.25 and not palace.engagement)
    assert(palace.cleared == 49 and palace.milliseconds == 42000 and palace.rewardMilliseconds == 9000)
    challenge.observer.bossDead = true
    tick(15)
    assert(palace.cleared == 50 and palace.state == "clearing" and challenge.status == "gate")
    assert(palace.floorResult.spent == 750)
end

do
    local challenge, palace, actors, _, tick = newRun(50)
    actors[5].invalid = true
    local rebuilt, rebuilds = nil, 0
    function challenge:spawnStage()
        rebuilds = rebuilds + 1
        rebuilt = wave(5)
        self.boss, self.bosses = rebuilt[1], rebuilt
        return true
    end
    tick(0)
    for index = 1, 3 do
        tick(index)
        rebuilt[5].destroying = true
        tick(index + .25)
    end
    assert(rebuilds == 3 and palace.state == "opening-failed" and challenge.status == "opening-failed")
    assert(not challenge.observer and not challenge.boss and not challenge.retryingPalaceOpening and not challenge.startedAt)
    assert(palace.cleared == 49 and palace.milliseconds == 42000 and palace.menu.released)
    palace.beforeTick = nil
    tick(100)
    assert(rebuilds == 3 and logged("opening failed", "floor=50", "M065[5]"))
end

do
    local challenge, palace, actors, _, tick = newRun(50)
    actors[5].invalid = true
    function challenge:spawnStage()
        self.spawnWaitReason = "等待新生成敌人的 AI 控制器（M065）"
        return false
    end
    tick(0)
    tick(1)
    tick(3)
    assert(challenge.retryingPalaceOpening.spawnFailures == 2)
    tick(13)
    assert(palace.state == "opening-failed" and palace.cleared == 49 and not challenge.retryingPalaceOpening)
end

do
    local loadedFormation = package.loaded.DreamPalaceFormation
    package.loaded.DreamPalaceFormation = nil
    local formation = require("DreamPalaceFormation")
    local healthy = { X = 1000, Y = 1000 }
    local blocked = { X = 3000, Y = 1000 }
    local duplicate = { X = 3000, Y = 1000 }
    local free = { X = 4200, Y = 1000 }
    local nearbyHealthy = { X = 1250, Y = 1000 }
    local reserve = { X = 5500, Y = 1000 }
    local points = { healthy, blocked, free, nearbyHealthy }
    local scene = { spawnPoints = { duplicate, reserve } }
    local retry = { members = { [2] = true }, points = { healthy, blocked }, rejectedPoints = { [2] = { blocked } } }
    assert(formation.recoveryPoints(scene, retry, 1, points, 600)[1] == healthy)
    local recovery = formation.recoveryPoints(scene, retry, 2, points, 600)
    assert(#recovery == 5 and recovery[1] == free and recovery[2] == reserve and recovery[5] == blocked)
    retry.spawnFailures = 1
    assert(formation.recoveryPoints(scene, retry, 2, points, 600)[1] == reserve)
    retry.rejectedPoints[2][2] = free
    assert(formation.recoveryPoints(scene, retry, 2, points, 600)[1] == reserve)

    loadedFormation.recoveryPoints = formation.recoveryPoints
    loadedFormation.prepare = function() error("Recovery should not require recomputing the opening formation") end
    package.loaded.LionArena.required = function() return false end
    package.loaded.ChiLianArena.required = function() return false end
    package.loaded.JingYeMount.required = function() return false end
    package.loaded.TieYuCombo.open = noop
    package.loaded.BloodyPalaceMechanics.prepareAppearance = noop
    package.loaded.BloodyPalaceMechanics.stabilizeAppearance = noop
    package.loaded.SpawnClass.resolve = function() return object({}) end
    package.loaded.CombatSpawn.finish = function(_, _, actor) return actor, 1 end

    local player = pawn()
    function player:K2_GetActorLocation() return { X = 2000, Y = 2000, Z = 0 } end
    local healthyPoint, lostPoint = { X = 1000, Y = 4100 }, { X = 1000, Y = 1000 }
    local blockedByPlayer = { X = 2000, Y = 1950 }
    local reservePoint = { X = 4200, Y = 2000 }
    local run = setmetatable({ palace = {}, sceneId = "xigu", stageIndex = 1, enemyCycle = 1,
        scene = { palacePlacement = { spawnSeparation = 600, mobs = { healthyPoint, lostPoint, blockedByPlayer } },
            spawnPoints = { reservePoint }, spawnTrace = { top = 300, bottom = -300 } },
        palaceMechanics = { bind = noop, close = noop },
        entry = { id = "opening_test", stages = { { regularMobs = true, members = {
            { id = "M036", regularMob = true }, { id = "M029", regularMob = true },
        } } } },
        retryingPalaceOpening = { members = { [2] = true }, points = { healthyPoint, lostPoint },
            rejectedPoints = { [2] = { lostPoint } } },
    }, Challenge)
    local mathLibrary = object({ MakeTransform = function(_, location) return location end,
        FindLookAtRotation = function() return { Yaw = 0 } end })
    local spawner = object({ SpawnActorDeferred = function(_, _, _, location)
        local actor = pawn()
        function actor:K2_GetActorLocation() return location end
        return actor
    end })
    local findObject = StaticFindObject
    StaticFindObject = function(path)
        if path:match("KismetMathLibrary$") then return mathLibrary end
        if path:match("SGameAIFunctionLibrary$") then return spawner end
        return findObject(path)
    end
    local checked = {}
    local system = { LineTraceSingle = function(_, _, top, _, _, _, _, _, hit)
        checked[#checked + 1] = top
        hit.ImpactPoint, hit.ImpactNormal = { X = top.X, Y = top.Y, Z = 0 }, { Z = 1 }
        return true
    end }
    assert(run:spawnStage({}, system, player), run.spawnWaitReason)
    assert(#checked == 3 and checked[2].Y == blockedByPlayer.Y)
    assert(run.palaceOpeningPoints[1] == healthyPoint and run.palaceOpeningPoints[2] == reservePoint)
    assert(run.bosses[2]:K2_GetActorLocation().X == reservePoint.X)
end

print = originalPrint
print("PASS blood palace opening timing, displaced member recovery, bounded retries and preserved progress")
