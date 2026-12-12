local Home = require("TitleHome")
local Flow = require("ArenaSetupFlow")
local Menu = require("ArenaSetupMenu")

local function upvalue(fn, key)
    for index = 1, math.huge do
        local name, value = debug.getupvalue(fn, index)
        assert(name, key)
        if name == key then return value, index end
    end
end

local function object(o)
    o = o or {}
    o.IsValid = function() return true end
    return o
end

local world = object({ address = 1, GetAddress = function(self) return self.address end })
local controller = object({ GetWorld = function() return world end })
local layout = object({ HasModal = function(self) return self.busy end, HasWidgetAboveLayer = function() return false end })
local pawn = object()
local gameplay = object({
    IsGamePaused = function(self) return self.paused end,
    SetGamePaused = function(self, pc, enabled)
        assert(pc == controller)
        self.paused = enabled
        return true
    end,
})
function FName(s) return s end
function StaticFindObject(path)
    if path:match("PBZBlueprintFunctionLibrary$") then return object({ GetUILayOut = function() return layout end }) end
end
package.loaded.SceneArena = { runtimeWorld = function() return world end }

-- Keep the actual in-world route, menu application, Back and CommonUI close ordering.
local view, session
local View = upvalue(Menu.open, "View")
function Menu.open(_, _, flow, start, leave, targetOnly)
    assert(targetOnly and (flow.theater == "mob" or flow.theater == "boss"))
    view = setmetatable({ flow = flow, start = start, leave = leave, targetOnly = targetOnly }, View)
end
local _, currentSlot = upvalue(Home.update, "current")
local openInWorld = upvalue(Home.toggleTheaterTarget, "openArenaSetupInWorld")
local _, pageSlot = upvalue(openInWorld, "openPage")
debug.setupvalue(openInWorld, pageSlot, function(active, show)
    session = active
    debug.setupvalue(Home.update, currentSlot, active)
    show()
    session.modal = object({
        IsActivated = function(self) return not self.closed end,
        CloseWindowByCancel = function(self) self.closed = true end,
    })
    session.page.mount()
    return true
end)

local owner, mob, applied = {}, "M010", 0
local function open()
    local flow = Flow.newTheater("mob", { trainingMobId = mob })
    return Home.toggleTheaterTarget(owner, gameplay, pawn, controller, flow, function(chosen)
        assert(not gameplay.paused and not Home.isOpen() and not owner.theaterTargetMenu)
        mob, applied = chosen.trainingMobId, applied + 1
    end)
end
layout.busy = true
assert(not open() and not gameplay.paused)
layout.busy, gameplay.paused = false, true
assert(not open() and gameplay.paused)
gameplay.paused = false
assert(open() and gameplay.paused and Home.isOpen())
assert(view.flow.picker:current().id == mob)
assert(not view.flow.picker:select("training-dummy") and not view.flow.picker:select("gold-mask"))
assert(view.flow.picker:select("M011"))
view:apply()
assert(session.starting and session.modal.closed and applied == 0)
assert(Home.updateTheaterTarget(owner) and mob == "M011" and applied == 1)
assert(not Home.updateTheaterTarget(owner))

assert(open() and view.flow.picker:current().id == mob)
assert(view.flow.picker:select("M010"))
view:back()
assert(Home.updateTheaterTarget(owner) and not gameplay.paused and not Home.isOpen())
assert(mob == "M011" and applied == 1)
assert(open() and Home.toggleTheaterTarget(owner) and not gameplay.paused and not Home.isOpen())
assert(open())
local modal = session.modal
session.modal = nil
assert(Home.toggleTheaterTarget(owner) and gameplay.paused)
session.modal = modal
assert(Home.updateTheaterTarget(owner) and not gameplay.paused and not Home.isOpen())
assert(open())
world.address = 2
assert(Home.updateTheaterTarget(owner) and not Home.isOpen() and gameplay.paused)
assert(not owner.theaterTargetMenu and applied == 1)
print("Theater target-only menu, preselection, pause ownership, confirmation, Back and cancellation passed.")

local Challenge = require("Challenge")
local TitleSession = require("TitleSession")
local Catalog = require("EncounterCatalog")
local Profile = require("PlayerProfile")
local first, second = "BP_Monster_GuiChai_Red_P2", "BP_Monster_LionDancer_P2"
local now = 0
gameplay.paused = false
function gameplay:GetRealTimeSeconds() return now end
function gameplay:GetPlayerController() return controller end
function pawn:GetWorld() return world end
function pawn:GetAddress() return 3 end
function FindAllOf() return {} end
local function theaterRun(sceneId, choice)
    local run = Challenge.new(Catalog.resolve(first), 0, "", 6, 30, {
        mode = "practice", theater = "boss", sceneId = sceneId, sceneChoice = choice,
    })
    run.status, run.pawnAddress = "combat", pawn:GetAddress()
    run.theaterSelectedMove, run.theaterFreeFight, run.theaterExecution = {}, true, true
    run.awake, run.practiceHudHidden = true, true
    return run
end

for _, case in ipairs({
    { "xigu", "xigu", "xigu", "xigu" },
    { "pangzhen_south_gate", "default", "pangzhen_lion", "default" },
    { "pangzhen_lion", "pangzhen_lion", "pangzhen_lion", "default" },
}) do
    local run = theaterRun(case[1], case[2])
    local title = setmetatable({ phase = "arena", barrier = { armed = true }, log = function() end,
        activeSettings = { theater = "boss", mode = "practice", bossId = first, sceneChoice = case[2] },
        lastSettings = { sceneId = "night" } }, TitleSession)
    local selectedMove = run.theaterSelectedMove
    assert(run:practiceKey("F6", gameplay, pawn) and gameplay.paused)
    assert(view.flow.page == "targetChoice" and view.flow.picker:current().id == first)
    assert(not run:practiceKey("F2", gameplay, pawn) and not run:practiceKey("F5", gameplay, pawn))
    assert(view.flow.picker:select(second))
    view:back()
    run:tick(gameplay, nil, pawn, now)
    assert(not run.theaterTargetMenu and not gameplay.paused and run.entry.id == first and not run.reloadAt)
    assert(run.theaterSelectedMove == selectedMove and run.theaterFreeFight and run.theaterExecution)
    run.status = "ready"
    assert(run:practiceKey("F6", gameplay, pawn) and run:practiceKey("F6", gameplay, pawn))
    assert(not run.theaterTargetMenu and not gameplay.paused)
    run.status = "combat"
    assert(run:practiceKey("F6", gameplay, pawn) and view.flow.picker:select(second))
    view:apply()
    assert(session.starting and session.starting.bossId == second and session.starting.sceneChoice == case[4])
    run:tick(gameplay, nil, pawn, now)
    assert(not gameplay.paused and not run.theaterTargetMenu and run.status == "resetting")
    assert(not run:practiceKey("F6", gameplay, pawn))
    assert(run.entry.id == first and run.pendingTheaterBoss.entry.id == second)
    assert(run.pendingScene.id == case[3] and run.pendingTheaterBoss.sceneChoice == case[4])
    local attempts, opened, released = 0, false, false
    function run.selectCheckpoint(slot, cycle)
        assert(slot == Profile.slot(6, run.cyclePrefix, case[3]) and cycle == 6)
        attempts = attempts + 1
        return attempts == 2
    end
    run.practice = { close = function() released = true end }
    function run.onSceneChange(...) title:changeArenaScene(...) end
    function gameplay:GetGameInstance()
        return object({ LoadGame = function(_, slot, result)
            assert(slot == run.slot and released and run.entry.id == second)
            result.ResultType, result.LevelName, result.GameModeOptions = 0, run.scene.map, run.scene.gameModeOptions or ""
        end })
    end
    package.loaded.StockCheckpoint = { open = function(_, context, scene)
        assert(context == pawn and scene.id == case[3] and title.phase == "loading")
        opened = true
    end }
    assert(run:updateMenuOnly(gameplay, nil, pawn, now) and not released and not opened)
    now = now + .3
    assert(run:updateMenuOnly(gameplay, nil, pawn, now) and opened and run.reloadRequested)
    assert(run.theater == "boss" and not run.theaterSelectedMove and not run.theaterFreeFight and not run.theaterExecution)
    assert(title.activeSettings.bossId == second and title.activeSettings.encounterId == second)
    assert(title.activeSettings.sceneChoice == case[4] and title.lastSettings.sceneId == "night")
end
print("F6 theater boss change, cancel, checkpoint retry, stage ownership and scene restrictions passed.")

-- A guard failure must not start proximity AI in the gap before recovery.
local run = theaterRun("night", "night")
local stopped, started = 0, 0
local spawn = require("CombatSpawn")
function spawn.challengeAI(_, enabled)
    if enabled then started = started + 1 else stopped = stopped + 1 end
end
local function location() return { X = 1, Y = 0, Z = 0 } end
pawn.K2_GetActorLocation = location
local enemy = object({ K2_GetActorLocation = location, IsAlive = function() return true end,
    GetAddress = function() return 301 end,
    IsActorBeingDestroyed = function() return false end })
run.bosses, run.boss = { enemy }, enemy
run.status, run.theaterFreeFight, run.awake = "ready", false, false
run.practice = { state = { ai = false }, update = function() error("guard failed") end, close = function() end }
run.difficulty = { update = function() return true end }
run.observer = { read = function() return { engaged = true } end }
run.practiceBossInfoRetryAt = math.huge
run:tick(gameplay, nil, pawn, now)
assert(not run.practice and stopped == 1 and started == 0 and not run.awake and not run.startedAt)
assert(run:practiceKey("F4", gameplay, pawn) and not run.theaterExecution)
assert(not run:practiceKey("F4", gameplay, pawn))
run:tick(gameplay, nil, pawn, now + .5)
assert(started == 0 and not run.awake and not run.startedAt)
print("Theater guard failure keeps nearby bosses idle and leaves F4 available for cancellation.")

-- A story boss can survive the paired animation. Wait out the last shot,
-- even when the end signal was only present for a single update.
local shot = object({ GetAddress = function() return 501 end })
function pawn:GetCurrentMontage() return shot end
function run.observer:close() self.closed = true end
local finished = true
run.practiceRetryAt = math.huge
run.practice = { state = { ai = false }, set = function(_, key, value) assert(key == "ai" and not value) end,
    theaterCombat = { finishedExecution = function(_, boss) return finished and boss == enemy end } }
run:tick(gameplay, nil, pawn, now + 1)
assert(run.theaterRetireAt and run.boss == enemy)
finished = false
run:tick(gameplay, nil, pawn, now + 2.2)
assert(run.boss == enemy and run.theaterRetireAt)
shot = nil
run:tick(gameplay, nil, pawn, now + 2.4)
assert(not run.boss and not run.theaterRetireAt and not run.observer and run.status == "waiting" and started == 0)
print("Theater waits for the player montage before resetting a surviving boss.")
