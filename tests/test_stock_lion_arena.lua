local scenes = require("PangzhenScenes")
local scene
for _, candidate in ipairs(scenes) do
    if candidate.id == "pangzhen_lion" then scene = candidate end
end
assert(scene and scene.nativeLionArea and not scene.lionArena)

local nextAddress = 0
local function object(fields)
    fields = fields or {}
    nextAddress = nextAddress + 1
    local address = nextAddress
    function fields:GetAddress() return address end
    function fields:IsValid() return not self.destroyed end
    return fields
end

local world, oldWorld = object(), object()
local pawn = object({ world = world, CapsuleComponent = { GetScaledCapsuleHalfHeight = function() return 100 end } })
local class = object()
local engine = object()
local candidates, resolved = {}, {}
local gameplay = {}

package.loaded.SpawnClass = { resolve = function(path)
    resolved[#resolved+1] = path
    return class
end }
package.loaded.SceneArena = {
    runtimeWorld = function(actor) return actor.world end,
    actorIsInWorld = function(actor, expected) return actor:IsValid() and actor.world == expected end,
    actorsOfClass = function(context, player, current, requested)
        assert(context == gameplay and player == pawn and current == world and requested == class)
        return candidates
    end,
}
package.loaded.ArenaTerrain = {}
function StaticFindObject(path)
    assert(path == "/Script/Engine.Default__KismetMathLibrary", "stock path must never request a spawner")
    return engine
end

local LionArena = require("LionArena")
local function area(name, current)
    local value = object({ world = current, collision = true, DynamicMeshComponent = object(), points = {}, exits = 0 })
    function value:GetFName() return { ToString = function() return name end } end
    function value:GetActorEnableCollision() return self.collision end
    function value:CheckIfPointLiesInsideArea(point)
        self.points[#self.points+1] = point
        return #self.points ~= self.rejectPoint
    end
    function value:TryUpdateActorInTriggerState(player, inside)
        assert(player == pawn and not inside, "entry should be handled by the stock overlap")
        self.exits = self.exits + 1
    end
    return value
end

local stock = area(scene.nativeLionArea, world)
local stale = area(scene.nativeLionArea, oldWorld)
local other = area("OtherLionDanceArea", world)
candidates = { stale, other }
local session, reason = LionArena.new(pawn, scene, gameplay)
assert(not session and reason == "等待原版舞狮桩区加载")

candidates = { stale, other, stock }
stock.collision = false
session, reason = LionArena.new(pawn, scene, gameplay)
assert(not session and reason == "等待原版舞狮桩区的碰撞就绪")
stock.collision = true
stock.rejectPoint = 1
session, reason = LionArena.new(pawn, scene, gameplay)
assert(not session and reason == "原版舞狮桩区未覆盖转阶段落点")
stock.rejectPoint, stock.points = 2, {}
session, reason = LionArena.new(pawn, scene, gameplay)
assert(not session and reason == "原版舞狮桩区未覆盖首领站位")

stock.rejectPoint, stock.points, resolved = nil, {}, {}
session = assert(LionArena.new(pawn, scene, gameplay))
assert(session.area == stock and #other.points == 0 and #stale.points == 0)
assert(#resolved == 1 and resolved[1]:find("BP_LionDance_Area", 1, true))
assert(#stock.points == 1 + #scene.spawnPoints)
assert(stock.points[1].Z == scene.phaseReturnPoints[1].Z + 100)
assert(session:update(pawn, 0) and session:update(pawn, 10))
assert(stock.exits == 0 and #stock.points == 1 + #scene.spawnPoints)
session:close()
session:close()
assert(stock.exits == 1 and stock:IsValid() and stock.collision)

session = assert(LionArena.new(pawn, scene, gameplay))
assert(session:update(pawn, 0), "a new attempt should be able to reuse the same area")
pawn.world = oldWorld
assert(not pcall(session.update, session, pawn, 1))
session:close()
assert(stock.exits == 1, "closing after a world change must not call the old actor")
pawn.world = world

assert(not LionArena.required({members = {{id = "BP_Monster_LionDancer"}}}))
assert(LionArena.required({members = {{id = "BP_Monster_LionDancer_P2"}}}))
function other:GetActorBounds(_, origin, extent)
    origin.X, origin.Y, origin.Z = 0, 0, 1500
    extent.X, extent.Y, extent.Z = 100, 100, 100
end
candidates = { other }
session, reason = LionArena.new(pawn, {
    id = "night", anchor = {X=0,Y=0,Z=0}, spawnPoints = {{X=0,Y=0,Z=0}},
}, gameplay)
assert(not session and reason == "本场战斗范围与已有舞狮区域重叠")
print("Stock Lion area selection, retry, cleanup and portable conflict guard passed")
