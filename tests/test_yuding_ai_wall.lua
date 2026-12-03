local wallName = "BP_AIWall_C_UAID_BCFCE704F7254EEC02_1711908456"

local function object(fields)
    function fields:IsValid() return not self.unloaded end
    function fields:GetAddress() return self end
    return fields
end

local world, otherWorld = object({}), object({})
local function wall(name, owner, navBlock)
    local actor = object({ world = owner, collision = true, bEnforceNavWalkingBlock = navBlock })
    function actor:GetFName() return name end
    function actor:HasAnyFlags() return false end
    function actor:IsActorBeingDestroyed() return false end
    function actor:GetActorEnableCollision() return self.collision end
    function actor:SetActorEnableCollision(value) self.collision = value end
    return actor
end

local sameNameOutsideWorld = wall(wallName, otherWorld, true)
local otherWall = wall("BP_AIWall_C_AnotherWall", world, true)
local walls, scans = { sameNameOutsideWorld, otherWall }, 0
function FindAllOf(class)
    assert(class == "BP_AIWall_C")
    scans = scans + 1
    return walls
end

package.loaded.SceneArena = { runtimeWorld = function(actor) return actor.world end }
package.loaded.MeiGuHuOriginalEvents = { flushArenaPawns = function() return nil, "waiting for checkpoint actors" end }
package.loaded.PangzhenWellFloor = { reset = function() end }
package.loaded.XiguRoadFog = { reset = function() end }
package.loaded.SpawnClass = {}
package.loaded.StockBellArena = {}
package.loaded.ArenaTerrain = {}

local arena = require("XiguBossArena")
local yuding, qiufeng = { id = "ximeng_yuding", walkIn = true }, { id = "ximeng_qiufeng", walkIn = true }
local function tick(scene, now) arena.update(nil, nil, nil, nil, world, now, scene, false) end

tick(qiufeng, 0)
assert(scans == 0)
tick(yuding, 0.1)
assert(scans == 1)

local target = wall(wallName, world, true)
walls[#walls + 1] = target
tick(yuding, 0.4)
assert(not target.collision and not target.bEnforceNavWalkingBlock)
assert(otherWall.collision and otherWall.bEnforceNavWalkingBlock)
assert(sameNameOutsideWorld.collision and sameNameOutsideWorld.bEnforceNavWalkingBlock)

target.collision, target.bEnforceNavWalkingBlock = true, true
tick(yuding, 0.7)
assert(scans == 2 and not target.collision and not target.bEnforceNavWalkingBlock)
tick(qiufeng, 1)
assert(target.collision and target.bEnforceNavWalkingBlock)

tick(yuding, 1.3)
target.unloaded = true
local reloaded = wall(wallName, world, false)
walls[#walls + 1] = reloaded
tick(yuding, 1.6)
assert(not reloaded.collision and not reloaded.bEnforceNavWalkingBlock)
arena.reset()
assert(reloaded.collision and not reloaded.bEnforceNavWalkingBlock)
print("PASS YuDing wall is isolated by scene, world and actor and restores after streaming")
