local Speed = dofile("src/theater/TheaterSpeed.lua")
local function object(value)
    value.IsValid = function(self) return not self.invalid end
    return value
end
local function fixture(baseline)
    local settings = object({
        CinematicTimeDilation = baseline, TimeDilation = 1, DemoPlayTimeDilation = 1,
        MinCinematicTimeDilation = .0001, MaxCinematicTimeDilation = 20,
        bAllowTimeDilation = true,
    })
    local world = object({ K2_GetWorldSettings = function() return settings end })
    local controller = object({})
    package.loaded.SceneArena = { runtimeWorld = function(who) assert(who == controller); return world end }
    local clock = object({
        game = 0, real = 0,
        GetRealTimeSeconds = function(self) return self.real end,
        GetTimeSeconds = function(self) return self.game end,
        IsGamePaused = function(self) return self.paused == true end,
    })
    StaticFindObject = function(path) assert(path == "/Script/Engine.Default__GameplayStatics"); return clock end
    return assert(Speed.new(controller)), settings, clock
end
local speed, settings, clock = fixture(.8)
assert(speed:status():find("1×"))
local log, originalPrint = {}, print
print = function(message) log[#log + 1] = message end
for _, rate in ipairs({ .5, .25, .1, 1, .5 }) do
    settings.TimeDilation = .5 -- independent native hit-stop/slow motion
    assert(speed:cycle() and settings.CinematicTimeDilation == .8 * rate)
    clock.real, clock.game = clock.real + 1, clock.game + .8 * rate * .5
    assert(speed:update(false))
    local sample = log[#log]
    assert(sample:find(("real=1.000 game=%.3f measured=%.3f expectedNow=%.3f"):format(
        .8 * rate * .5, .8 * rate * .5, .8 * rate * .5), 1, true), sample)
end
assert(speed:update(true) and settings.CinematicTimeDilation == .8)
assert(not speed:cycle())
settings.CinematicTimeDilation = 1.2 -- another sequence changed the base during photo mode
assert(speed:update(false) and settings.CinematicTimeDilation == .6)
assert(speed:close() and settings.CinematicTimeDilation == 1.2 and settings.TimeDilation == .5)
assert(not speed:cycle())

speed, settings, clock = fixture(1)
assert(speed:cycle() and settings.CinematicTimeDilation == .5)
settings.CinematicTimeDilation = .75
assert(speed:update(false) and speed:status():find("1×"))
assert(speed:close() and settings.CinematicTimeDilation == .75)
speed, settings, clock = fixture(1)
settings.bAllowTimeDilation = false
assert(not speed:cycle() and settings.CinematicTimeDilation == 1)
settings.bAllowTimeDilation = 0
assert(not speed:cycle() and settings.CinematicTimeDilation == 1)
settings.bAllowTimeDilation, settings.MinCinematicTimeDilation, settings.MaxCinematicTimeDilation = nil, nil, nil
settings.TimeDilation, settings.DemoPlayTimeDilation = nil, nil
assert(speed:cycle())
clock.real, clock.game = 2, 1
assert(speed:update(false))
assert(log[#log]:find("measured=0.500 expectedNow=? native=?", 1, true))
settings.invalid = true
assert(speed:close())
print = originalPrint
print("theater world speed, photo handoff, measured clock and ownership passed")

local function freezeNow(speed, settings)
    assert(not speed:isPhotoFreezePending())
    assert(speed:beginPhotoFreeze())
    assert(speed:isPhotoFreezePending())
    local epsilon = settings.CinematicTimeDilation
    assert(math.abs(epsilon - .0001) < 1e-8 and epsilon >= settings.MinCinematicTimeDilation,
        "F7 must apply the fixed positive freeze factor even when a combat speed is already selected")
    return epsilon
end

-- F7 at normal speed: an accepted entrance and its black fade can span many running world ticks.
speed, settings, clock = fixture(.8)
local epsilon = freezeNow(speed, settings)
assert(not speed:beginPhotoFreeze() and not speed:cycle() and settings.CinematicTimeDilation == epsilon)
clock.real, clock.game = .2, .2 * epsilon
assert(speed:update(false) and speed:isPhotoFreezePending() and settings.CinematicTimeDilation == epsilon)
clock.real, clock.paused = .3, true -- A pause without a native photo is not a handoff.
assert(speed:update(false) and speed:isPhotoFreezePending() and settings.CinematicTimeDilation == epsilon)
clock.real, clock.paused = 1, false
assert(speed:update(true) and speed:isPhotoFreezePending() and settings.CinematicTimeDilation == epsilon)
clock.real, clock.paused = 2, true
assert(speed:update(true) and not speed:isPhotoFreezePending() and settings.CinematicTimeDilation == .8)
clock.real, clock.paused = 8, false
assert(speed:update(false) and speed:status():find("1×") and settings.CinematicTimeDilation == .8)
assert(speed:close())

-- Compose F7 with the chosen F3 rate; rejection rolls back to that rate, not to the native base.
speed, settings, clock = fixture(.8)
assert(speed:cycle() and speed:cycle() and settings.CinematicTimeDilation == .2)
epsilon = freezeNow(speed, settings)
assert(speed:cancelPhotoFreeze() and not speed:isPhotoFreezePending() and settings.CinematicTimeDilation == .2)
assert(speed:status():find("0.25×", 1, true))
assert(speed:cancelPhotoFreeze() and settings.CinematicTimeDilation == .2)

-- A photo that exits before pausing must also relinquish its pre-freeze.
epsilon = freezeNow(speed, settings)
clock.real = .5
assert(speed:update(true) and speed:isPhotoFreezePending() and settings.CinematicTimeDilation == epsilon)
clock.real = 1
speed:update(false)
assert(not speed:isPhotoFreezePending() and settings.CinematicTimeDilation == .2)

-- Timeout is measured in real seconds even when the game clock has barely advanced.
freezeNow(speed, settings)
clock.real = 7.9
assert(speed:update(false) and speed:isPhotoFreezePending())
clock.real = 8.1
local accepted, reason, timedOut = speed:update(false)
assert(not accepted and type(reason) == "string" and #reason > 0 and timedOut == true)
assert(not speed:isPhotoFreezePending() and settings.CinematicTimeDilation == .2)

-- A successful handoff restores the native factor while paused, then the chosen rate on exit.
epsilon = freezeNow(speed, settings)
clock.real, clock.paused = 8.3, true
assert(speed:update(true) and not speed:isPhotoFreezePending() and settings.CinematicTimeDilation == .8)
clock.real, clock.paused = 12, false
assert(speed:update(false) and settings.CinematicTimeDilation == .2)
freezeNow(speed, settings)
assert(speed:close() and not speed:isPhotoFreezePending() and settings.CinematicTimeDilation == .8)
assert(speed:close() and not speed:beginPhotoFreeze())

-- External ownership changes during preparation must survive a rejection, handoff or map cleanup.
for _, exit in ipairs({ "cancel", "handoff", "close" }) do
    speed, settings, clock = fixture(1)
    assert(speed:cycle() and settings.CinematicTimeDilation == .5)
    freezeNow(speed, settings)
    settings.CinematicTimeDilation = .73
    if exit == "cancel" then speed:cancelPhotoFreeze()
    elseif exit == "handoff" then
        clock.paused = true
        speed:update(true)
        clock.paused = false
        speed:update(false)
    end
    assert(speed:close() and settings.CinematicTimeDilation == .73 and not speed:isPhotoFreezePending())
end
-- World settings may change after F3. A rejected F7 write cannot leave service() in a pending photo.
speed, settings = fixture(1)
assert(speed:cycle() and settings.CinematicTimeDilation == .5)
settings.bAllowTimeDilation = false
assert(not speed:beginPhotoFreeze() and settings.CinematicTimeDilation == .5)
assert(not speed:isPhotoFreezePending(), "F7 was rejected before any freeze write; arena ticks must continue")
assert(speed:close() and settings.CinematicTimeDilation == 1)

-- An advance-capable session keeps the fade factor after native pause. P can
-- borrow the normal or slow factor before restoring the freeze and F3 choice.
speed, settings, clock = fixture(.8)
assert(speed:cycle() and speed:cycle() and settings.CinematicTimeDilation == .2)
assert(speed:beginPhotoFreeze(true) and settings.CinematicTimeDilation == .0001)
clock.paused = true
assert(speed:update(true) and speed:isAdvancePhoto() and settings.CinematicTimeDilation == .0001)
assert(speed:advanceFactor(1) and settings.CinematicTimeDilation == .8)
assert(speed:update(true) and settings.CinematicTimeDilation == .8)
assert(speed:advanceFactor(.1) and math.abs(settings.CinematicTimeDilation - .08) < 1e-8)
assert(speed:advanceFactor(nil) and settings.CinematicTimeDilation == .0001)
clock.paused = false
assert(speed:update(false) and not speed:isAdvancePhoto() and settings.CinematicTimeDilation == .2)
assert(speed:close() and settings.CinematicTimeDilation == .8)

-- The lobby may disable new speed writes while the photo request is in flight.
-- Cancellation releases the exact F7 write even though a new F3 action would be rejected.
speed, settings = fixture(1)
assert(speed:cycle() and settings.CinematicTimeDilation == .5)
freezeNow(speed, settings)
settings.bAllowTimeDilation = false
assert(speed:cancelPhotoFreeze() and not speed:isPhotoFreezePending() and settings.CinematicTimeDilation == .5)
assert(speed:close() and settings.CinematicTimeDilation == 1)
print("theater immediate freeze, pause handoff, cancellation, timeout, rate preservation and cleanup passed")
