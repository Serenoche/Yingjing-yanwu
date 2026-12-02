local function object(fields)
    function fields:IsValid() return not self.unloaded end
    function fields:GetAddress() return self end
    return fields
end

local world, bellClass = object({}), object({})
local anchor = { X = 0, Y = 0, Z = 100 }
local destination = { X = 400, Y = 0, Z = 100 }
local scene = {
    id = "duanhun_lizhe", name = "巨物盘踞处", walkIn = true, openStoryDoors = {}, anchor = anchor,
    checkpointBell = { classPath = "StockBellClass", id = "Bell_DH_003", name = "StockBell" },
}
local pawn = object({ K2_GetActorLocation = function() return anchor end })
function StaticFindObject(path)
    assert(path == scene.checkpointBell.classPath)
    return bellClass
end

package.loaded.SceneArena = { runtimeWorld = function() return world end }
package.loaded.MeiGuHuOriginalEvents = { flushArenaPawns = function() return true end, actor = function() end }
package.loaded.XiguRoadFog = { update = function() return true end }
package.loaded.PangzhenWellFloor = { ensure = function() return true end }
package.loaded.SpawnClass = {}
package.loaded.StockBellArena = {}
package.loaded.ArenaTerrain = {}

local function stockBell()
    local sphere = object({ mode = 1 })
    function sphere:GetCollisionEnabled() return self.mode end
    function sphere:SetCollisionEnabled(mode) self.mode = mode end
    local root = object({ Mobility = 0 })
    function root:SetMobility(mobility) self.Mobility = mobility end
    local bell = object({ BellID = scene.checkpointBell.id, FlowTagMap = {}, InteractionComp = sphere,
        RootComponent = root, location = anchor })
    function bell:GetFName() return scene.checkpointBell.name end
    function bell:HasAnyFlags() return false end
    function bell:IsActorBeingDestroyed() return false end
    function bell:K2_GetActorLocation() return self.location end
    function bell:K2_SetActorLocation(location) self.location = location; return true end
    return bell
end

local Arena = require("XiguBossArena")
local loadedBell, calibrationCalls, scans = nil, 0, 0
local function prepare(tx)
    calibrationCalls = calibrationCalls + 1
    if not loadedBell then return nil, "waiting for the entrance bell" end
    tx.bell, tx.bellDestination, tx.nextPlayer = loadedBell, destination, math.huge
    return true
end
-- The native ground and navigation are already verified when a late bell reload occurs.
for index = 1, debug.getinfo(Arena.update, "u").nups do
    if debug.getupvalue(Arena.update, index) == "prepare" then
        assert(debug.setupvalue(Arena.update, index, prepare))
        break
    end
end

local gameplay = {}
function gameplay:GetAllActorsOfClass(context, class, out)
    assert(context == pawn and class == bellClass)
    scans = scans + 1
    if loadedBell then out[1] = loadedBell end
end
local function tick(now, allowBell)
    return Arena.update(gameplay, nil, pawn, nil, world, now, scene, allowBell)
end

local ready, reason = tick(0, true)
assert(not ready and reason == "waiting for the entrance bell" and calibrationCalls == 1)
local original = stockBell()
loadedBell = original
assert(tick(1, true) and Arena.getBell() == original and calibrationCalls == 2)

original.unloaded, loadedBell = true, nil
assert(tick(2, false) and not Arena.getBell() and scans == 1 and calibrationCalls == 2)
assert(tick(2.2, false) and scans == 1, "the bell retry must keep its original cadence")
assert(tick(2.7, false) and not Arena.getBell() and scans == 2 and calibrationCalls == 2)

local streamed = stockBell()
loadedBell = streamed
assert(tick(3.4, false) and Arena.getBell() == streamed and scans == 3 and calibrationCalls == 2)
assert(streamed.location.X == destination.X and streamed.InteractionComp.mode == 0)
assert(tick(3.5, true) and streamed.InteractionComp.mode == 1 and scans == 3)
print("PASS checkpoint bell rebind preserves arena readiness and restores the streamed bell")
