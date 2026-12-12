local Terrain = require("ArenaTerrain")
local Scenes = require("ArenaScenes")
local Menu = require("ArenaMenuData")

local general, solo = 0, 0
for _, scene in ipairs(Scenes.list(true, "challenge")) do
    if not Menu.exclusiveScenes[scene.id] then
        local isSolo = Menu.soloScenes[scene.id] == true
        assert(scene.bossRecovery and scene.guardTerrainDefeat and scene.edgeProtection, scene.id)
        assert(scene.portableBossMechanics == (not isSolo), scene.id)
        assert(#scene.combatBoundary >= 3 and scene.combatHeight.min < scene.combatHeight.max, scene.id)
        local inBounds = 0
        for _, point in ipairs(scene.spawnPoints) do
            if Terrain.contains(point, scene.combatBoundary) then inBounds = inBounds + 1 end
        end
        assert(inBounds >= 3, scene.id .. " has fewer than three in-bounds spawn options")
        if isSolo then solo = solo + 1 else general = general + 1 end
    else
        assert(not scene.edgeProtection and not scene.portableBossMechanics, scene.id)
    end
end
if #Scenes.list(true, "challenge") == 52 then
    assert(general == 13 and solo == 27 and not Scenes.get("xigu", "bloody-palace").bossRecovery)
end
assert(Scenes.get("meiguhu", "challenge").edgeProtection)

local nextAddress = 0
local function object(properties)
    local value = properties or {}
    nextAddress = nextAddress + 1
    value.address = nextAddress
    function value:IsValid() return not self.destroyed end
    function value:GetAddress() return self.address end
    function value:GetFName() return "object_" .. self.address end
    return value
end

local world, foreignWorld = object(), object()
local function actor(point, currentWorld)
    local value = object({ location = point, world = currentWorld or world,
        angles = { Pitch = 0, Yaw = 0, Roll = 0 }, Tags = {}, Settings = {} })
    function value:HasAnyFlags() return false end
    function value:IsActorBeingDestroyed() return self.destroyed == true end
    function value:IsAlive() return not self.dead end
    function value:K2_GetActorLocation() return self.location end
    function value:K2_GetActorRotation() return self.angles end
    function value:K2_SetActorLocationAndRotation(at, angles) self.location, self.angles = at, angles; return true end
    function value:SetOwner(owner) self.owner = owner end
    function value:GetOwner() return self.owner end
    function value:SetActorEnableCollision(enabled) self.collision = enabled end
    function value:SetActorHiddenInGame(hidden) self.hidden = hidden end
    function value:K2_DestroyActor() self.destroyed = true end
    function value:ActorHasTag(tag)
        for _, item in ipairs(self.Tags) do if item == tag then return true end end
        return false
    end
    function value:GetAISpawner() return self.origin end
    function value:OnSpawnFromSpawner(origin) self.origin = origin end
    function value:GetCurrentMontage() return self.montage end
    value.Arrow = object()
    value.CharacterMovement = object({ MovementMode = 1, Velocity = { Z = 0 } })
    function value.CharacterMovement:StopMovementImmediately() self.Velocity.Z = 0 end
    function value.CharacterMovement:SetMovementMode(mode) self.MovementMode = mode end
    value.CapsuleComponent = object({
        GetScaledCapsuleHalfHeight = function() return 85 end,
        GetScaledCapsuleRadius = function() return 55 end,
    })
    value.AttributeSetBase = object({ Health = { CurrentValue = 100 } })
    value.AbilitySystemComponent = object({ GetGameplayTagCount = function() return 0 end })
    return value
end

package.loaded.SceneArena = {
    runtimeWorld = function(value) return value and value.world end,
    actorIsInWorld = function(value, expected)
        return value and value:IsValid() and value.world == expected
    end,
}
local engagementCalls, engagementAvailable = 0, true
package.loaded.EncounterEngage = { start = function()
    engagementCalls = engagementCalls + 1
    return engagementAvailable
end }
local classes, spawned, native = {}, {}, {}
package.loaded.SpawnClass = { resolve = function(path)
    classes[path] = classes[path] or object({ path = path })
    return classes[path]
end }

local scene = {
    id = "test_portable", name = "离线战区", rotation = { Yaw = 0 },
    combatHeight = { min = 80, max = 150 }, spawnTrace = { top = 300, bottom = 0 },
    combatBoundary = { {X=-2500,Y=-2000}, {X=2500,Y=-2000}, {X=2500,Y=2000}, {X=-2500,Y=2000} },
    phaseReturnPoints = { {X=0,Y=0,Z=100} },
    spawnPoints = { {X=-1000,Y=0,Z=100}, {X=1000,Y=0,Z=100}, {X=0,Y=900,Z=100} },
}
Terrain.protect(scene, true)

local mathLibrary = object({ MakeTransform = function(_, at, facing) return { at = at, facing = facing } end })
local actorLibrary = object({ SpawnActorDeferred = function(_, _, class, transform)
    local value = actor(transform.at)
    value.class = class
    spawned[#spawned+1] = value
    return value
end })
local navigation = object({
    K2_ProjectPointToNavigation = function(_, _, at, out)
        out.X, out.Y, out.Z = at.X, at.Y, at.Z
        return true
    end,
    FindPathToLocationSynchronously = function(_, _, from, to)
        return object({ PathPoints = { from, to }, IsPartial = function() return false end })
    end,
})
local nativeTeleport = object({ PBZActorTeleportTo = function(_, value, at)
    value.location, value.returns = at, (value.returns or 0)+1
    return true
end })
local api = {
    KismetMathLibrary = mathLibrary,
    SGameAIFunctionLibrary = actorLibrary,
    NavigationSystemV1 = navigation,
    PBZBlueprintFunctionLibrary = nativeTeleport,
    AbilityUtils = object({ CancelAbilitiesByTag = function() end }),
    PostProcessVolume = object(),
}
function StaticFindObject(path) return api[path:match("([%w_]+)$"):gsub("^Default__", "")] end
function FName(value) return value end

local system = {}
function system:LineTraceSingle(_, from, to, _, _, _, _, hit)
    if from.Z < 100 or to.Z > 100
        or (not self.outsideFloor and not Terrain.contains(from, scene.combatBoundary)) then return false end
    if self.gap and from.X > 900 then return false end
    hit.ImpactPoint = { X = from.X, Y = from.Y, Z = 100 }
    hit.ImpactNormal = { Z = 1 }
    return true
end
system.LineTraceSingleForObjects = system.LineTraceSingle
function system:CapsuleTraceSingleForObjects(_, _, _, _, _, objectTypes)
    assert(#objectTypes == 2 and objectTypes[1] == 0 and objectTypes[2] == 1,
        "landing sweep must query WorldStatic and WorldDynamic")
    return self.blocked == true
end
local gameplay = {}
function gameplay:FinishSpawningActor(value) return value end
function gameplay:IsGamePaused() return false end
function gameplay:GetActorOfClass(_, class)
    for _, list in ipairs({ native, spawned }) do
        for _, value in ipairs(list) do if value:IsValid() and value.class == class then return value end end
    end
end
function gameplay:GetAllActorsOfClass(_, class, out)
    for _, list in ipairs({ native, spawned }) do
        for _, value in ipairs(list) do if value:IsValid() and value.class == class then out[#out+1] = value end end
    end
end

local pawn = actor({ X = 0, Y = 550, Z = 185 })
local duyan = "BP_Monster_DuYanBoss"
local leiDang = "BP_Monster_LeiDang_P2"
local scavenger = "BP_Monster_Scavenger"
local centerClass = require("SpawnClass").resolve(
    "/PBZCombatAsset/ActorData/Mobs/059_DuYan/BP_DuYan_CA_Snap_Center.BP_DuYan_CA_Snap_Center_C")
local marker = actor({ X = 9400, Y = 100, Z = 120 })
marker.class = centerClass
native[1] = marker
local Props = require("ArenaBossMechanics")
local selected = { members = { {id=duyan}, {id=leiDang}, {id=scavenger} } }
local props = assert(Props.new(pawn, gameplay, system, scene, selected))
assert(Terrain.contains(marker.location, scene.combatBoundary) and #props.created == 6)
local lei = actor({ X = -950, Y = 0, Z = 185 })
local secondLei = actor({ X = 950, Y = 0, Z = 185 })
local function completeSpawn(value, finishedPawn)
    assert(value == finishedPawn and value.finished and value.origin.SpawnedAI == value)
    value.targetRegistrations = (value.targetRegistrations or 0) + 1
end
lei.CompleteSpawnAI_Event, secondLei.CompleteSpawnAI_Event = completeSpawn, completeSpawn
props:bind(lei, { id = leiDang }, { X = -950, Y = 0, Z = 100 }, scene.rotation)
props:bind(secondLei, { id = leiDang }, { X = 950, Y = 0, Z = 100 }, scene.rotation)
assert(lei.origin.SpawnedAI == lei and lei.origin.location.Z == 100 and not lei.origin.ShouldSpawn)
assert(lei.origin ~= secondLei.origin and not lei.targetRegistrations and not secondLei.targetRegistrations)
for _, value in ipairs({ lei, secondLei }) do
    gameplay:FinishSpawningActor(value)
    value.finished = true
    props:finishBoss(value)
    props:finishBoss(value)
    assert(value.targetRegistrations == 1 and value.origin.SpawnedAI == value)
end
props:finishBoss(marker)
assert(not Props.new(pawn, gameplay, system, Scenes.get("leidang", "challenge"), { members = {{ id = leiDang }} }))
props:close()
assert(marker:IsValid() and marker.location.X == 9400 and #props.created == 0)
for _, value in ipairs(spawned) do assert(not value:IsValid()) end

native[1] = actor({ X = 9400, Y = 100, Z = 120 }, foreignWorld)
native[1].class = centerClass
assert(not pcall(Props.new, pawn, gameplay, system, scene, selected))
assert(native[1]:IsValid() and native[1].location.X == 9400)

do
    local yanru = "BP_Monster_QiShu_Huo"
    local warpPath = "/Script/MotionWarping.MotionWarpingComponent:AddOrUpdateWarpTargetFromLocation"
    local hook
    RegisterHook = function(path, _, post)
        assert(path == warpPath and not hook)
        hook = post
        return 1, 2
    end
    UnregisterHook = function(path, pre, post)
        assert(path == warpPath and pre == 1 and post == 2 and hook)
        hook = nil
    end
    api.AddOrUpdateWarpTargetFromLocation = object()

    -- The palace can include Yanru in a mixed wave. Existing allies and story actors must be ignored.
    local session = assert(Props.new(pawn, gameplay, system, scene, { members = {{id=yanru}, {id=leiDang}} }, true))
    local boss, bystander = actor({ X = -1000, Y = 0, Z = 220 }), actor({ X = 0, Y = 0, Z = 220 })
    local function montage(name)
        return object({ ToString = function() return name end })
    end
    local clip = "LeiTing_Battle_QishuAssault_Air_Montage"
    boss.montage = object()
    function boss.montage:GetFName() return montage(clip) end
    bystander.montage = boss.montage
    boss.CompleteSpawnAI_Event = completeSpawn
    session:bind(boss, {id=yanru}, scene.spawnPoints[1], scene.rotation)
    session:bind(bystander, {id=leiDang}, scene.spawnPoints[2], scene.rotation)
    assert(not bystander.origin and boss.origin.SpawnedAI == boss and boss.origin:GetOwner() == boss)
    boss.finished = true
    session:finishBoss(boss)
    session:finishBoss(boss)
    assert(boss.targetRegistrations == 1 and boss.origin:IsValid())

    local warp = object({ GetOwner = function(self) return self.owner end })
    function warp:AddOrUpdateWarpTargetFromLocationAndRotation(name, point, rotation)
        assert(name and rotation.Yaw == 0)
        self.corrected = point
    end
    local function ref(value) return { get = function() return value end } end
    local function target(owner, name, x, z)
        warp.owner, warp.corrected = owner, nil
        hook(ref(warp), ref(montage(name)), ref({ X = x, Y = 0, Z = z or 100 }))
        return warp.corrected
    end
    assert(not target(boss, "Snap", 1500), "keep a safe native landing")
    assert(not target(boss, "Snap", 1500, 220), "keep a safe capsule-height native landing")
    assert(not target(bystander, "Snap", 2800), "only stage-owned Yanru actors are affected")
    assert(not target(boss, "Other", 2800))
    local corrected = assert(target(boss, "Snap", 2800))
    assert(corrected.X < 2500 - 380 and corrected.Z == 100)
    assert(target(boss, "snap", 2200) == corrected, "keep the correction stable through a warp")
    assert(not target(boss, "Snap", 1200))
    system.gap = true
    corrected = assert(target(boss, "Snap", 1200))
    assert(corrected.X <= 900, "avoid a gap inside the polygon")
    system.gap = false
    clip = "QiShu_Du_Skill_06_Montage"
    assert(not target(boss, "Snap", 2800), "only the dive's Snap is corrected")
    corrected = assert(target(boss, "EQS", 2700))
    assert(corrected.X < 2500 - 240 and corrected.Z == 100)
    session:close()
    assert(not hook and not boss.origin:IsValid())
end

do
    local menus = require("ArenaMenuCatalog")
    local custom = require("CustomChallenges")
    local encounters = require("EncounterCatalog")
    local yuBi = "BP_Monster_YuBi"
    local yuBiClass = require("SpawnClass").resolve(
        "/PBZCombatAsset/ActorData/Mobs/YuBi/BP_YuBi_SnapPoint.BP_YuBi_SnapPoint_C")
    local registered = true
    local targeting = object({ GetTargetsByTag = function(_, tag, exact, out)
        assert(tag.TagName == "Targeting.Target.YuBi.SnapPoint" and exact)
        for n = #out, 1, -1 do out[n] = nil end
        for _, value in ipairs(spawned) do
            if registered and value:IsValid() and value.class == yuBiClass then
                out[#out + 1] = { get = function() return value end }
            end
        end
    end })
    api.TargetingWorldSubsystem = object()
    api.SubsystemBlueprintLibrary = object({ GetWorldSubsystem = function(_, context, class)
        assert(context == pawn and class == api.TargetingWorldSubsystem)
        return targeting
    end })

    local place = Terrain.place
    local placementScene, placement
    Terrain.place = function(_, _, current, pattern, preferred)
        assert(current.edgeProtection and #pattern == 1 and pattern[1][1] == 0 and pattern[1][2] == 0)
        assert((preferred ~= nil) == (current.id == "night"))
        placementScene = current.id
        placement = preferred or { X = 1, Y = 2, Z = 100 }
        return { placement }
    end
    local function verifyMarker(current, stage)
        local count = #spawned
        local session = assert(Props.new(pawn, gameplay, system, current, stage), current.id)
        assert(#spawned == count + 1 and placementScene == current.id)
        local marker = spawned[#spawned]
        assert(marker.class == yuBiClass and marker.location == placement and marker:IsValid())
        assert(marker:GetOwner() == pawn)
        session:close()
        assert(not marker:IsValid())
    end

    local stage = encounters.resolve(yuBi).stages[1]
    local choices = {}
    for _, mode in ipairs({ "practice", "challenge" }) do
        local available = menus.sceneChoices(mode, yuBi)
        if #Scenes.list(true) == 52 then assert(#available == 41) end
        for _, current in ipairs(available) do
            choices[current.id] = true
            if current.id ~= "zhengdaodaying_yubi" then verifyMarker(current, stage) end
        end
    end
    for _, current in ipairs(Scenes.list(true)) do
        if not choices[current.id] or current.id == "zhengdaodaying_yubi" then
            local count = #spawned
            assert(not Props.new(pawn, gameplay, system, current, stage))
            assert(#spawned == count)
        end
    end

    local generic = "BP_Monster_MobMan_Elite_Sword"
    for _, category in ipairs({ "custom_gauntlet", "custom_group" }) do
        local entry = encounters.resolve(assert(custom.encode(category, { generic, yuBi })))
        local inBattle = entry.stages[#entry.stages]
        local available = menus.sceneChoices("challenge", entry.id)
        if #Scenes.list(true) == 52 then assert(#available == 13) end
        for _, current in ipairs(available) do
            if category == "custom_gauntlet" then
                assert(not Props.new(pawn, gameplay, system, current, entry.stages[1]))
            end
            verifyMarker(current, inBattle)
        end
    end
    Terrain.place = place

    registered = false
    local count = #spawned
    assert(not pcall(Props.new, pawn, gameplay, system, scene, stage))
    assert(#spawned == count + 1 and not spawned[#spawned]:IsValid())
    registered = true
    local ready = assert(Props.new(pawn, gameplay, system, scene, stage))
    assert(Terrain.contains(spawned[#spawned].location, scene.combatBoundary))
    ready:close()

    local palaceScene = Scenes.get("xigu", "bloody-palace")
    local floor = palaceScene.portalPoint
    local palace = require("BloodyPalaceMechanics")
    local progress = require("BloodyPalaceProgress")
    local yuBiStage = progress.floor(60).stages[1]
    assert(yuBiStage.members[1].id == yuBi)
    local xigu = package.loaded.XiguArena
    package.loaded.XiguArena = { mechanicGround = function(_, _, current, x, y)
        assert(current == palaceScene and x == floor.X and y == floor.Y)
        return floor.Z
    end }
    local palaceSystem = {}
    function palaceSystem:LineTraceSingle(_, from, _, _, _, _, _, hit)
        if self.noFloor then return false end
        hit.ImpactPoint = { X = from.X, Y = from.Y, Z = floor.Z }
        hit.ImpactNormal = { Z = 1 }
        return true
    end
    palaceSystem.LineTraceSingleForObjects = palaceSystem.LineTraceSingle

    count = #spawned
    for _, index in ipairs({ 59, 61 }) do
        assert(not palace.new(pawn, gameplay, palaceSystem, palaceScene, progress.floor(index).stages[1], false, false))
    end
    assert(#spawned == count)
    registered = false
    assert(not pcall(palace.new, pawn, gameplay, palaceSystem, palaceScene, yuBiStage, false, false))
    assert(#spawned == count + 1 and not spawned[#spawned]:IsValid(), "failed registration must clean up the marker")
    registered = true
    local session = assert(palace.new(pawn, gameplay, palaceSystem, palaceScene, yuBiStage, false, false))
    local palaceMarker = spawned[#spawned]
    assert(#spawned == count + 2 and palaceMarker.class == yuBiClass)
    assert(Terrain.contains(palaceMarker.location, palaceScene.combatBoundary) and palaceMarker.location.Z == floor.Z)

    local spawnGround = { X = floor.X, Y = floor.Y - 500, Z = floor.Z }
    local boss = actor({ X = floor.X, Y = floor.Y, Z = floor.Z + 5000 })
    session:bind(boss, yuBi, spawnGround)
    boss.CharacterMovement.MovementMode = 5
    session:update(0)
    session:update(7)
    assert(not boss.returns, "normal height within the arena must never cause a return")

    boss.location.X = 10000
    session:update(8)
    session:update(10.25)
    assert(not boss.returns, "a flying skill can briefly cross the arena boundary")
    boss.location.X = floor.X
    session:update(11)
    boss.location.X, boss.CharacterMovement.MovementMode = 10000, 1
    session:update(12)
    session:update(13.9)
    assert(not boss.returns, "recover only after a fresh and sustained exit")
    session:update(14.1)
    assert(boss.returns == 1 and boss.location.Y == spawnGround.Y and boss.location.Z == floor.Z + 91)

    boss.location.Z = floor.Z - 1300
    boss.CharacterMovement.MovementMode = 3
    palaceSystem.noFloor = true
    session:update(15.5)
    assert(boss.returns == 1, "a missing floor must prevent an unsafe teleport")
    palaceSystem.noFloor = false
    session:update(16.1)
    assert(boss.returns == 2 and boss.location.Z == floor.Z + 91, "a genuine fall must be rescued even during a skill")
    session:update(18)
    assert(boss.returns == 2, "a successful rescue must not loop")
    session:close()
    assert(not palaceMarker:IsValid())
    package.loaded.XiguArena = xigu
end

local Recovery = require("XiguBossRecovery")
local boss = actor({ X = -1000, Y = 0, Z = 185 })
local run = { scene = scene, entry = {id="boss"}, stageIndex = 1, encounterWorld = world:GetAddress(),
    ownedActors = { [boss:GetAddress()] = true }, status = "combat", bosses = { boss }, startedAt = 1 }
assert(not Recovery.update(run, gameplay, system, pawn, 1))
boss.location.Z = 4600
boss.CharacterMovement.MovementMode = 3
assert(not Recovery.update(run, gameplay, system, pawn, 1.15) and not boss.returns)
boss.location = { X = 2640, Y = 0, Z = 225 }
boss.CharacterMovement.Velocity.Z = -700
system.outsideFloor = true
assert(not Recovery.update(run, gameplay, system, pawn, 1.3) and not boss.returns,
    "descending slightly outside the boundary with ground below should not interrupt a jump")
system.outsideFloor = false
assert(not Recovery.update(run, gameplay, system, pawn, 1.45) and not boss.returns)
assert(Recovery.update(run, gameplay, system, pawn, 1.85) and boss.returns == 1)
assert(Terrain.contains(boss.location, scene.combatBoundary) and boss.CharacterMovement.MovementMode == 1)

boss.location = { X = 1100, Y = 0, Z = 225 }
boss.CharacterMovement.MovementMode, boss.CharacterMovement.Velocity.Z = 3, -700
assert(not Recovery.update(run, gameplay, system, pawn, 2.2) and boss.returns == 1)
system.gap = true
assert(not Recovery.update(run, gameplay, system, pawn, 2.35))
assert(Recovery.update(run, gameplay, system, pawn, 2.75) and boss.returns == 2)
system.gap = false

boss.dead, boss.location.Z = true, 185
local pending, reason = Recovery.update(run, gameplay, system, pawn, 2.9, true)
assert(not pending and not reason, "normal in-bounds defeat should count")
boss.location.Z = -300
pending, reason = Recovery.update(run, gameplay, system, pawn, 3.0, true)
assert(not pending and reason, "terrain death must be trapped before settlement")

do
    local wanderer = actor({ X = -1000, Y = 0, Z = 185 })
    local combat = { scene = scene, entry = { id = "BP_Monster_AHua_GuiTouDao" }, stageIndex = 1,
        encounterWorld = world:GetAddress(), ownedActors = { [wanderer:GetAddress()] = true },
        status = "combat", bosses = { wanderer }, startedAt = 7 }
    assert(not Recovery.update(combat, gameplay, system, pawn, 7))
    wanderer.location.X = 3100
    assert(not Recovery.update(combat, gameplay, system, pawn, 7.2) and not wanderer.returns)
    assert(not Recovery.update(combat, gameplay, system, pawn, 14) and not wanderer.returns,
        "a boss six meters beyond the edge should be observed without moving it")
    wanderer.location.X = 4100
    assert(not Recovery.update(combat, gameplay, system, pawn, 14.2))
    wanderer.location.X = 3950
    assert(not Recovery.update(combat, gameplay, system, pawn, 14.9))
    wanderer.location.X = 3850
    assert(not Recovery.update(combat, gameplay, system, pawn, 15.5) and not wanderer.returns,
        "a boss moving back toward the boundary can continue from beyond the ten-meter threshold")
    assert(Recovery.update(combat, gameplay, system, pawn, 16.6) and wanderer.returns == 1,
        "sustained exit should recover on a clear landing without a conversion UFunction")
    local priorEngagements, pawnHeight = engagementCalls, pawn.location.Z
    pawn.location.Z = 145
    pending, reason = Recovery.update(combat, gameplay, system, pawn, 16.8)
    pawn.location.Z = pawnHeight
    assert(not pending and not reason and engagementCalls == priorEngagements + 1,
        "a boss returned from a sustained exit should reengage")
    combat.theater, combat.practice = "boss", nil
    wanderer.location.Z = -300
    assert(Recovery.update(combat, gameplay, system, pawn, 18) and wanderer.returns == 2)
    pawn.location.Z = 145
    Recovery.update(combat, gameplay, system, pawn, 18.2)
    pawn.location.Z = pawnHeight
    assert(engagementCalls == priorEngagements + 1, "a theater controller reset cannot re-enable the boss AI")
end

do
    local dancer = actor({ X = -1000, Y = 0, Z = 185 })
    local combat = { scene = scene, entry = { id = "gauntlet_liondancer" }, stageIndex = 1,
        encounterWorld = world:GetAddress(), ownedActors = { [dancer:GetAddress()] = true },
        status = "combat", bosses = { dancer }, startedAt = 30 }
    assert(not Recovery.update(combat, gameplay, system, pawn, 30))
    local originalEdgeProtection = scene.edgeProtection
    scene.edgeProtection, dancer.location.Z, dancer.CharacterMovement.MovementMode = false, 4600, 5
    for time = 30.2, 31.2, .2 do
        assert(not Recovery.update(combat, gameplay, system, pawn, time) and not dancer.returns,
            "height alone must not trigger a return on a stage with vertical skills")
    end
    scene.edgeProtection, dancer.location.Z, dancer.CharacterMovement.MovementMode = originalEdgeProtection, 185, 1
    dancer.montage = object()
    dancer.location.X = 4300
    assert(not Recovery.update(combat, gameplay, system, pawn, 32))
    assert(not Recovery.update(combat, gameplay, system, pawn, 34.5) and not dancer.returns,
        "a long attack crossing even the old distant boundary can finish before recovery")
    dancer.location.X, dancer.montage = -1000, nil
    assert(not Recovery.update(combat, gameplay, system, pawn, 35) and not dancer.returns)

    dancer.location.X = 4300
    system.blocked = true
    assert(not Recovery.update(combat, gameplay, system, pawn, 35.2))
    pending, reason = Recovery.update(combat, gameplay, system, pawn, 36.3)
    assert(not pending and not reason, "no safe return outdoors should keep the fight running while retrying")
    pending, reason = Recovery.update(combat, gameplay, system, pawn, 41.5)
    assert(not pending and not reason and not dancer.returns,
        "a failed horizontal recovery must leave combat running after its full retry window")
    system.blocked = false
    assert(not Recovery.update(combat, gameplay, system, pawn, 42) and not dancer.returns,
        "after the retry window a horizontal recovery should give combat time before trying again")
    assert(Recovery.update(combat, gameplay, system, pawn, 46.6) and dancer.returns == 1,
        "horizontal recovery can resume when a safe landing becomes available")
    dancer.location.X = 4300
    dancer.dead = true
    pending, reason = Recovery.update(combat, gameplay, system, pawn, 46.8, true)
    assert(not pending and not reason, "a boss killed on solid ground beyond the horizontal boundary should count")
    system.blocked = false
end

do
    local returned = actor({ X = -1000, Y = 0, Z = -300 })
    local combat = { scene = scene, entry = { id = "boss" }, stageIndex = 1,
        encounterWorld = world:GetAddress(), ownedActors = { [returned:GetAddress()] = true },
        status = "combat", bosses = { returned }, startedAt = 40 }
    assert(Recovery.update(combat, gameplay, system, pawn, 40) and returned.returns == 1)
    local pawnHeight = pawn.location.Z
    pawn.location.Z, engagementAvailable = 145, false
    returned.CharacterMovement.MovementMode = 0
    assert(not Recovery.update(combat, gameplay, system, pawn, 41.5))
    pending, reason = Recovery.update(combat, gameplay, system, pawn, 42)
    assert(not pending and not reason, "a short post-return animation lock should not restart")
    returned.CharacterMovement.MovementMode = 1
    pending, reason = Recovery.update(combat, gameplay, system, pawn, 45.2)
    assert(not pending and not reason, "unconfirmed AI engagement alone should not restart a mobile boss")
    pawn.location.Z, engagementAvailable = pawnHeight, true

    returned.location.Z = -300
    assert(Recovery.update(combat, gameplay, system, pawn, 46) and returned.returns == 2)
    returned.CharacterMovement.MovementMode = 0
    assert(not Recovery.update(combat, gameplay, system, pawn, 46.15))
    pending, reason = Recovery.update(combat, gameplay, system, pawn, 48.8)
    assert(not pending and reason == "首领回位后移动状态持续未恢复",
        "a confirmed lasting movement lock should still trigger the last-resort restart")
end

do
    local first = actor({ X = -1000, Y = 0, Z = 185 })
    local second = actor({ X = 1000, Y = 0, Z = 185 })
    local third = actor({ X = 0, Y = 900, Z = 185 })
    local group = { scene = scene, entry = { id = "group_guichai" }, stageIndex = 1,
        encounterWorld = world:GetAddress(), status = "combat", bosses = { first, second, third },
        ownedActors = { [first:GetAddress()] = true, [second:GetAddress()] = true, [third:GetAddress()] = true } }

    first.dead = true
    local waiting, failure = Recovery.update(group, gameplay, system, pawn, 10)
    assert(not waiting and not failure, "an in-bounds group member defeat should count")
    first.location.Z = -300
    waiting, failure = Recovery.update(group, gameplay, system, pawn, 21)
    assert(not waiting and not failure, "a counted group member's corpse should not restart combat")
    first.dead = false
    waiting, failure = Recovery.update(group, gameplay, system, pawn, 21.25)
    assert(waiting and not failure and first.returns == 1, "a revived group member should be protected again")
    first.dead = true
    waiting, failure = Recovery.update(group, gameplay, system, pawn, 21.5)
    assert(not waiting and not failure, "a revived group member can be defeated in bounds")
    first.destroyed = true
    waiting, failure = Recovery.update(group, gameplay, system, pawn, 22)
    assert(not waiting and not failure, "a counted group member may be removed during combat")

    second.dead = true
    waiting, failure = Recovery.update(group, gameplay, system, pawn, 23)
    assert(not waiting and not failure, "the group should keep counting in-bounds defeats")
    local capsule = second.CapsuleComponent
    second.dead, second.CapsuleComponent = false, nil
    waiting, failure = Recovery.update(group, gameplay, system, pawn, 23.25)
    assert(not waiting and not failure, "a revived member without a capsule can still be observed alive")
    second.dead, second.CapsuleComponent, second.location.Z = true, capsule, -300
    waiting, failure = Recovery.update(group, gameplay, system, pawn, 23.5, true)
    assert(not waiting and failure == "首领因地形异常离场",
        "a member that revived without a capsule should still be checked on its next death")
    second.location.Z = 185

    third.dead, third.location.Z = true, -300
    waiting, failure = Recovery.update(group, gameplay, system, pawn, 24, true)
    assert(not waiting and failure == "首领因地形异常离场",
        "a group member first found dead below the arena should still block settlement")
end

boss.dead, boss.location.Z = false, -300
run.bossRecoveryState = nil
system.blocked = true
assert(Recovery.update(run, gameplay, system, pawn, 3))
pending, reason = Recovery.update(run, gameplay, system, pawn, 4.10)
assert(pending and not reason and boss.returns == 2, "unsafe recovery keeps trying beyond the old deadline")
pending, reason = Recovery.update(run, gameplay, system, pawn, 8.1)
assert(not pending and reason and boss.returns == 2, "persistent actual falls still restart after recovery times out")

system.blocked = false
Terrain.protect(scene)
assert(not Props.new(pawn, gameplay, system, scene, selected), "SOLO keeps its original scene mechanics")
local arriving = actor({ X = -1000, Y = 0, Z = -300 })
local address = arriving:GetAddress()
run.status, run.stageIndex, run.transitionStep = "transition", 2, "out"
run.bosses, run.ownedActors = { arriving }, { [address] = true }
run.restartAfterBossExit = function(self, cause) self.restartReason = cause end
assert(not Recovery.protectArrival(run, gameplay, system, pawn, 5))
assert(not arriving.returns and not run.restartReason)

run.transitionStep = "loading"
local callsBeforeArrival = engagementCalls
assert(Recovery.protectArrival(run, gameplay, system, pawn, 5.1) and arriving.returns == 1)
assert(not Recovery.protectArrival(run, gameplay, system, pawn, 6))
run.transitionStep = "engage"
run.engagePending, run.engageRequests = { [address] = true }, { [address] = {} }
arriving.location.Z = -300
assert(Recovery.protectArrival(run, gameplay, system, pawn, 6.1) and arriving.returns == 2)
assert(not run.engagePending[address] and not run.engageRequests[address])
assert(not Recovery.protectArrival(run, gameplay, system, pawn, 6.3) and engagementCalls == callsBeforeArrival)
assert(not run.restartReason, "recovery must leave engagement to the phase transition")

arriving.dead = true
assert(not Recovery.protectArrival(run, gameplay, system, pawn, 6.5))
arriving.destroyed = true
assert(not Recovery.protectArrival(run, gameplay, system, pawn, 6.7), "a defeated actor may retire normally")
local lost = actor({ X = -1000, Y = 0, Z = 185 })
run.bosses, run.ownedActors = { lost }, { [lost:GetAddress()] = true }
run.transitionStep, run.phaseTravel = nil, { restored = false }
lost.destroyed = true
assert(not Recovery.protectArrival(run, gameplay, system, pawn, 7))
run.phaseTravel.restored = true
assert(Recovery.protectArrival(run, gameplay, system, pawn, 7) and run.restartReason,
    "a newly spawned boss disappearing after map travel must restart")

local rider = actor({ X = -1000, Y = 0, Z = -300 })
run.bosses, run.ownedActors = { rider }, { [rider:GetAddress()] = true }
run.mountPreparation, run.mounts = {}, { { rider = rider } }
local handled, restarted = Recovery.protectArrival(run, gameplay, system, pawn, 8)
assert(handled and restarted and not rider.returns and run.restartReason:find("骑乘组合", 1, true),
    "an unfinished mounted pair must restart together")

local horse = actor({ X = -1000, Y = 0, Z = 185 })
rider.location.Z = 185
run.status, run.mountPreparation = "combat", nil
run.mounts[1].horse = horse
run.mounts[1].owns = function(_, value) return value == horse end
run.ownedActors[horse:GetAddress()] = true
assert(not Recovery.update(run, gameplay, system, pawn, 9), "a grounded mounted pair keeps fighting")
horse.location.X = 4300
assert(not Recovery.update(run, gameplay, system, pawn, 9.2))
pending, reason = Recovery.update(run, gameplay, system, pawn, 10.4)
assert(not pending and not reason and not rider.returns and not horse.returns,
    "horizontal distance alone must not reset or split a mounted pair")
horse.location.Z = -300
pending, reason = Recovery.update(run, gameplay, system, pawn, 10.6)
assert(not pending and reason and reason:find("骑乘组合", 1, true) and not rider.returns and not horse.returns,
    "when only the horse falls, restart the whole mounted pair without teleporting either actor")

print(("Arena protection passed for %d general and %d SOLO maps, including phase arrival"):format(general, solo))
