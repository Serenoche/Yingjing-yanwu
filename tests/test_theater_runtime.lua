local function object(address, methods)
    methods = methods or {}
    methods.IsValid = function() return true end
    methods.GetAddress = function() return address end
    return methods
end

local world = object(1)
local pawn = object(2, { GetWorld = function() return world end })
local controller, enemy = object(3), object(4)
local combatCount, closeCount, hud = 0, 0, nil
local photo = { status = function() return { speed = "战斗速度 1×", photoReady = true } end,
    close = function() closeCount = closeCount + 1; return true end }
package.loaded.TheaterPhoto = { new = function(owner) assert(owner == controller); return photo end }
package.loaded.TheaterCombat = { new = function(ownPawn)
    assert(ownPawn == pawn)
    combatCount = combatCount + 1
    return {
        update = function(self, current, actors, now)
            assert(current == pawn and type(now) == "number")
            self.cast = actors[1]
            return true
        end,
        setExecution = function(self, value) self.execution = value; return true end,
        close = function() closeCount = closeCount + 1; return true end,
    }
end }
package.loaded.PracticeHud = { update = function(owner, state) assert(owner == controller); hud = state.theater end,
    close = function() hud = nil end }

function FName(name) return name end
local bottle = { CurrentTime = 3, DisplayTime = 3, CurrentLevel = 0, MaxTime = 3 }
local backpack = object(5, {
    GetMedicineByIndex = function(_, index) return index == 1 and "Medicine" or "None" end,
    MedicineInfos = { Find = function(_, id) assert(id == "Medicine"); return bottle end },
    GetMedicineTotalMaxUsage = function() return 3 end,
    AddMedicineAmount = function(_, _, amount) bottle.CurrentTime = bottle.CurrentTime + amount; return true end,
    AddMedicineDisplayNum = function(_, _, amount) bottle.DisplayTime = bottle.DisplayTime + amount end,
})
local backpackClass = object(6)
local subsystem = object(7, { GetWorldSubsystem = function(_, current, class)
    assert(current == pawn and class == backpackClass); return backpack
end })
function StaticFindObject(path)
    if path:match("SubsystemBlueprintLibrary$") then return subsystem end
    if path:match("PBZBackPackSubsystem$") then return backpackClass end
end

local Theater = require("TheaterRuntime")
local mob = Theater.new("mob", controller, pawn)
assert(mob:owns(controller, pawn) and not mob:owns(object(9), pawn))
assert(mob:update(pawn, { enemy }, 0, 0) and mob.combat.cast == enemy)
assert(mob:toggleExecution() and mob.combat.execution)
mob.gameplay = { GetRealTimeSeconds = function() return 10 end }
mob:notify("已选中")
assert(mob.keyNotice == "已选中" and mob.keyNoticeUntil == 13)
mob:draw(nil, mob.keyNotice, { trainingTarget = "男人偶", maxTargets = 6, selectedId = 3,
    targets = { { id = 2, name = "单刀兵" }, { id = 3, name = "投火匪", ai = true } } })
assert(hud.kind == "mob" and hud.execution and hud.photoReady)
assert(hud.pending == "男人偶" and hud.count == 2 and hud.limit == 6)
assert(hud.target.name == "投火匪" and hud.target.ai and hud.notice == "已选中")
bottle.CurrentTime, bottle.DisplayTime = 1, 1
assert(mob:update(pawn, { enemy }, .2, .2))
assert(bottle.CurrentTime == 3 and bottle.DisplayTime == 3)
bottle.CurrentTime, bottle.DisplayTime = 2, 2
assert(mob:update(pawn, { enemy }, .3, .3) and bottle.CurrentTime == 3 and bottle.DisplayTime == 3)
assert(mob:close() and not hud and closeCount == 2)

local moves = Theater.new("moves", controller, pawn)
assert(moves:update(pawn, {}, 0, 0) and not moves.combat.cast)
assert(moves:close() and combatCount == 2)
local boss = Theater.new("boss", controller, pawn)
assert(boss:update(pawn, { enemy }, 0, 0) and combatCount == 2)
boss:draw({ theaterSelectedMove = { name = "二连点头" }, theaterExecution = true,
    practice = { theaterCombat = { hasExactExecution = function() return true end } } })
assert(hud.kind == "boss" and hud.move.name == "二连点头" and hud.execution and hud.exactExecution)
boss:draw({ theaterExecution = true, practice = { theaterCombat = {
    opener = { hint = "按提示重击" }, hasExactExecution = function() return false end } } })
assert(hud.interactionHint == "按提示重击" and not hud.exactExecution)
assert(boss:close() and not hud and closeCount == 5)
print("Theater runtime protects only the owned cast and restocks native medicines across repeated spending.")
