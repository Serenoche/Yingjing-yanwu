local function object(fields)
    fields.IsValid = function(self) return not self.unloaded end
    fields.GetAddress = function(self) return self end
    return fields
end

local melodious = object({ GetFName = function() return "BP_MelodiousBell_C" end })
local broken = object({ GetFName = function() return "BP_BrokenBell_C" end })
function melodious:IsChildOf() return false end
broken.IsChildOf = melodious.IsChildOf
local helper = object({ DoesImplementInterface = function() return false end })
function StaticFindObject(path)
    if path:find("BP_MelodiousBell.BP_MelodiousBell_C", 1, true) then return melodious end
    return helper
end

local pre, post
function RegisterHook() return 1, 2 end
function RegisterBeginPlayPreHook(callback) pre = callback end
function RegisterBeginPlayPostHook(callback) post = callback end

local Events = require("MeiGuHuOriginalEvents")
local Arena = require("XiguBossArena")
local Scenes = require("ArenaScenes")
local scene = Scenes.get("lujia_biyuan")
assert(scene.retiredBellId == "Bell_SXC_02_04" and scene.bellSaveId == "BrokenBell_TheEnd01")

local function world()
    return object({ GetFullName = function() return "World " .. scene.originalPath .. "." .. scene.map end })
end
local previous, current = world(), world()
require("SceneArena").runtimeWorld = function() return previous end
-- Exercise the guard through the arena tick while preparations are still pending.
require("PangzhenWellFloor").ensure = function() return nil, "waiting for scene" end

local function actor(owner, class, id, actorName)
    local level = object({ OwningWorld = owner })
    return object({
        BellID = id, bHidden = false, collision = true, tick = true,
        GetClass = function() return class end,
        GetFName = function() return actorName end,
        GetLevel = function() return level end,
        HasAnyFlags = function() return false end,
        SetActorHiddenInGame = function(self, value) self.bHidden = value end,
        SetActorEnableCollision = function(self, value) self.collision = value end,
        SetActorTickEnabled = function(self, value) self.tick = value end,
        GetActorEnableCollision = function(self) return self.collision end,
        IsActorTickEnabled = function(self) return self.tick end,
        K2_GetComponentsByClass = function() return {} end,
    })
end

local function interaction()
    return object({
        mode = 1, overlaps = true,
        GetCollisionEnabled = function(self) return self.mode end,
        SetCollisionEnabled = function(self, mode) self.mode = mode end,
        SetGenerateOverlapEvents = function(self, enabled) self.overlaps = enabled end,
    })
end

local function original(owner, actorName)
    local bell = actor(owner, melodious, scene.retiredBellId, actorName)
    bell.ChildActor = object({ ChildActor = actor(owner) })
    bell.InteractionComp = interaction()
    return bell
end

local function muted(bell)
    local frame = bell.ChildActor.ChildActor
    assert(bell.bHidden and not bell.collision and not bell.tick)
    assert(frame.bHidden and not frame.collision and not frame.tick)
    assert(bell.InteractionComp.mode == 0 and not bell.InteractionComp.overlaps)
end

local old = original(previous, "MelodiousBell_PreviousWorld_2")
local entrance = actor(current, broken, scene.bellSaveId, "BP_BrokenBell_C_1")
entrance.InteractionComp = interaction()
local another = actor(current, melodious, "Bell_SXC_02_01", "MelodiousBell_UAID_74563C6BC2BDA7FC02_1963947543")
local story = original(current, "MelodiousBell_Runtime_2")
local pawn, listed, scans = object({}), { old, another, entrance, story }, 0
local gameplay = { GetAllActorsOfClass = function(_, context, class, out)
    assert(context == pawn and class == melodious)
    scans = scans + 1
    for _, candidate in ipairs(listed) do out[#out + 1] = { get = function() return candidate end } end
end }

Events.arm(nil, "blocked", scene.checkpointBell, scene)
Events.onMapPre()
assert(Events.arrive(current))
Events.allowCreatedBell(entrance)
pre(story)
assert(story.bHidden, "the authored BellID must work even without a UAID name")
post(story)
muted(story)
post(entrance)
post(another)

local function tick(now, expectedReason)
    local ready, reason = Arena.update(gameplay, nil, pawn, nil, current, now, scene, true)
    assert(not ready and reason == (expectedReason or "waiting for scene"))
    assert(not entrance.bHidden and entrance.collision and entrance.tick)
    assert(entrance.InteractionComp.mode == 1 and entrance.InteractionComp.overlaps)
    assert(not another.bHidden and not old.bHidden)
end

tick(0)
local frame = story.ChildActor.ChildActor
story.bHidden, story.collision, story.tick = false, true, true
frame.bHidden, frame.collision, frame.tick = false, true, true
story.InteractionComp.mode, story.InteractionComp.overlaps = 1, true
tick(0.25)
muted(story)
frame.bHidden = false
tick(0.5)
muted(story)
assert(scans == 0, "a cached bell must not scan the map again")

story.unloaded = true
local streamed = original(current, "MelodiousBell_Streamed_3")
listed = { old, another, entrance, streamed }
tick(0.75)
muted(streamed)
assert(scans == 1, "discover a streamed replacement even when no BeginPlay callback was seen")

Events.reset()
streamed.bHidden = false
tick(1, "等待溪谷战区的 NPC 隔离会话")
assert(not streamed.bHidden and scans == 1, "stop suppressing the bell outside the arena session")
print("PASS BiYuan BellID, re-hide, streaming rediscovery, scene exit and entrance bell isolation")
