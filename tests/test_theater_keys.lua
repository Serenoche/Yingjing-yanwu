-- Drive the installed main loop's key reader and the actual six-slot training
-- list. The mock world supplies native actors, floor traces and controller input.
local function upvalue(fn, key)
    for index = 1, math.huge do
        local name, value = debug.getupvalue(fn, index)
        assert(name, key)
        if name == key then return value, index end
    end
end
local function replace(fn, key, value)
    local _, index = upvalue(fn, key)
    debug.setupvalue(fn, index, value)
end
local function object(fields)
    fields = fields or {}
    fields.IsValid = function(self) return not self.removed end
    return fields
end
local function noop() end
local down, loop, now = {}, nil, 0
local controller = object({
    IsInputKeyDown = function(_, key) return down[key.KeyName] == true end,
    WasInputKeyJustPressed = function() return false end,
})
local layout = object({ HasModal = function(self) return self.covered end, HasWidgetAboveLayer = function(self) return self.overlay end })
local pawn = object({
    K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
    GetActorForwardVector = function() return { X = 1, Y = 0 } end,
})
local system = object({
    LineTraceSingle = function(_, _, start, _, _, _, _, _, hit)
        hit.ImpactPoint, hit.ImpactNormal = start, { Z = 1 }
        return true
    end,
})
local gameplay = object({
    GetTimeSeconds = function() return now end,
    GetRealTimeSeconds = function() return now end,
    GetPlayerPawn = function() return pawn end,
    IsGamePaused = function(self) return self.paused end,
})
local engine = object({
    GetUILayOut = function() return layout end,
    FindLookAtRotation = function() return { Yaw = 0 } end,
    MakeTransform = function(_, position) return position end,
    SpawnActorDeferred = function(_, _, _, position)
        return object({ K2_GetActorLocation = function() return position end,
            StopAI = function(self) self.bAIStarted = false end })
    end,
})
function StaticFindObject(path)
    if path:find("KismetSystemLibrary", 1, true) then return system end
    return engine
end
function FName(value) return value end
Key = { F2 = "F2" }
RegisterKeyBind, RegisterLoadMapPreHook = noop, noop
function LoopInGameThreadWithDelay(_, tick) loop = tick end
package.loaded.PBZRuntimePath = { configure = function() return true end, source = function(s) return s end }
package.loaded.UEHelpers = { GetPlayerController = function() return controller end }
package.loaded.ModLoaderSettingsWrite = { configure = noop }
package.loaded.Integration = { load = noop }
package.loaded.Health = { read = function(actor) return 10, 10, actor.dead end }
package.loaded.SpawnClass = { resolve = function() return object() end }
package.loaded.CombatSpawn = {
    finish = function(_, _, actor) return actor, 1 end,
    clearStoryFlow = noop,
    ai = function(actor) return actor end,
    challengeAI = function(actor, running) actor.bAIStarted = running end,
    destroyMobGroup = function(actors) actors[1].removed = true end,
}
package.loaded.BloodyPalaceMechanics = { prepareAppearance = noop, stabilizeAppearance = noop }
package.loaded.EncounterEngage = { start = function(actor) actor.bAIStarted = true; return true end }
package.loaded.DisplayPreferences = { statusHudEnabled = function() return false end }
package.loaded.TitleHome = {
    toggleTheaterTarget = function(owner, _, _, _, flow, apply)
        if owner.theaterTargetMenu then owner.theaterTargetMenu, gameplay.paused = nil, false
        else
            assert(flow.picker:current().id == "M010")
            owner.theaterTargetMenu, gameplay.paused = apply, true
        end
        return true
    end,
}
require("main")
local service = upvalue(loop, "service")
local sync = upvalue(service, "syncArenaKeys")
local handler = upvalue(sync, "arenaKeyHandler")
local dispatch = upvalue(handler, "theaterKey")
local cast, pressed
local session = {
    kind = "mob", gameplay = gameplay, owns = function() return true end,
    photo = { isBusy = function(self) return self.busy end, service = noop,
        press = function(_, key) pressed = key; return true end },
    update = function(_, _, actors) cast = actors; return true end,
    notify = function(self, message) self.message = message end,
    toggleExecution = function(self) self.execution = not self.execution; return true end,
}
replace(service, "playerController", controller)
replace(service, "theater", session)
replace(service, "theaterMode", "mob")
replace(service, "titleSession", { allowArena = function() return true end, tick = noop })
replace(service, "prepareSession", noop)
replace(service, "arenaContext", function() return gameplay, system, pawn, now, true end)
replace(service, "ensureTheater", function() return session end)
replace(dispatch, "privateServicesGate", function() return true end)
local mobKey = upvalue(dispatch, "theaterMobKey")
replace(mobKey, "trainingMob", assert(require("TrainingTarget").resolve("M010")))
local function press(key)
    down[key] = true
    sync(true)
    sync(true) -- a held key may not fire twice
    down[key] = false
    sync(true)
end
service()
assert(#cast == 0)
press("F5")
assert(session.message == "请先按 F8 召唤杂兵")
press("F8")
assert(#cast == 1, session.message)
local first = cast[1]
assert(not first.bAIStarted)
press("F5")
service()
assert(first.bAIStarted)
press("F6")
assert(gameplay.paused and session.theaterTargetMenu)
press("F10")
press("F8")
assert(#cast == 1 and not first.removed)
press("F6")
assert(not gameplay.paused)
press("F6")
local apply = session.theaterTargetMenu
press("F6")
apply({ trainingMobId = "M011" })
assert(upvalue(mobKey, "trainingMob").id == "M011" and #cast == 1)
press("F8")
local second = assert(cast[2])
assert(not second.bAIStarted and first.bAIStarted)
press("F9")
press("F5")
assert(not first.bAIStarted)
first.bAIStarted = true
service()
assert(not first.bAIStarted)
press("F4")
assert(session.execution and #cast == 2)
session.photo.busy = true
press("F10")
session.photo.busy, layout.covered = false, true
press("F10")
assert(#cast == 2 and not first.removed)
layout.covered = false
press("F10")
assert(first.removed and #cast == 1 and cast[1] == second)
second.dead = true
service()
now = 10
service()
assert(#cast == 0)
for _ = 1, 7 do press("F8") end
assert(#cast == 6 and session.message:find("已满"))
press("F3")
assert(pressed == "F3")
local boss = { practiceKey = function(_, key) pressed = key end }
replace(service, "challenge", boss)
replace(service, "theaterMode", "boss")
sync(true)
press("F6")
assert(pressed == "F6")
press("F5")
press("F8")
press("F9")
press("F10")
assert(pressed == "F5" and #cast == 6)
boss.theaterTargetMenu, gameplay.paused = {}, true
press("F6")
assert(pressed == "F6")
press("F5")
assert(pressed == "F6")
local reads = 0
boss.practice = { theaterCombat = {
    hasExactExecution = function() return true end,
    readExecutionInput = function(_, pc)
        assert(pc == controller)
        reads = reads + 1
        return true, "处决演出"
    end,
} }
boss.status, boss.theaterExecution = "combat", true
sync(true)
boss.theaterTargetMenu = nil
sync(true)
gameplay.paused, layout.covered = false, true
sync(true)
layout.covered, session.photo.busy = false, true
sync(true)
session.photo.busy, boss.practiceMenu = false, {}
sync(true)
boss.practiceMenu, boss.reloadAt = nil, 2
sync(true)
assert(reads == 0)
boss.reloadAt = nil
sync(true)
assert(reads == 1 and session.message == "处决演出")
boss.theaterExecution = false
sync(true)
assert(reads == 1)
boss.theaterExecution, boss.practice.theaterCombat.opener = true, {}
boss.practice.theaterCombat.hasExactExecution = function() return false end
layout.overlay, pressed = true, nil
press("F5")
assert(not pressed)
press("F4")
assert(pressed == "F4" and reads == 1)
layout.covered, pressed = true, nil
press("F4")
assert(not pressed)
layout.covered, layout.overlay = false, false
gameplay.paused = false
replace(service, "challenge", nil)
replace(service, "theaterMode", "moves")
sync(true)
local input = upvalue(sync, "arenaKeyInput")
assert(#input.keys == 2)
press("F3")
assert(pressed == "F3")
replace(service, "theaterMode", "mob")
sync(true)
assert(#upvalue(sync, "arenaKeyInput").keys == 8)
print("Theater keys support manual summoning, per-unit AI and selection, removal, and input isolation.")
