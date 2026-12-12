local function object(data)
    data.IsValid = function(self) return not self.destroyed end
    data.GetAddress = function(self) return self end
    return data
end

local invalid = object({destroyed = true})
function CreateInvalidObject() return invalid end
local function fixture()
    local f = { frame = 0, real = 0, game = .5, rate = .25, framesRun = 0, changes = {} }
    local player, other = object({}), object({})
    local controller = object({PlayerState = player})
    f.player, f.other, f.pauser = player, other, player
    local settings = setmetatable(object({}), {
        __index = function(_, field)
            if field == "PauserPlayerState" then return f.pauser or invalid end
        end,
        __newindex = function(t, field, value)
            if field ~= "PauserPlayerState" then rawset(t, field, value); return end
            if f.nilRejected and value == nil then error("bridge expects an invalid object") end
            if f.blockRestore and value == player then error("busy") end
            f.pauser = value ~= invalid and value or nil
        end,
    })
    local world = object({ K2_GetWorldSettings = function() return settings end })
    f.world = world
    package.loaded.SceneArena = { runtimeWorld = function(c) assert(c == controller); return f.world end }
    local game = object({
        IsGamePaused = function() return f.pauser ~= nil or f.otherPause end,
        GetTimeSeconds = function() return f.game end,
        GetRealTimeSeconds = function() return f.real end,
    })
    local system = object({ GetFrameCount = function() return f.frame end })
    StaticFindObject = function(path)
        return path:find("KismetSystemLibrary", 1, true) and system or game
    end
    local Advance = dofile("src/theater/TheaterAdvance.lua")
    local a = assert(Advance.new(controller))
    local function setRate(rate)
        if rate == nil and f.blockFactorRestore then return false, "busy" end
        f.rate = rate or .25
        f.changes[#f.changes + 1] = f.rate
        if rate and f.blockRate then return false, "rejected" end
        return true
    end
    function f.poll(held, stable, allow) return a:update(held, stable ~= false, allow ~= false, setRate) end
    function f.next(held, seconds, stable, allow)
        local dt = seconds or 1 / 60
        if not f.pauser and (f.pauseBeforeTick or 0) > 0 then
            f.pauser, f.pauseBeforeTick = player, f.pauseBeforeTick - 1
        end
        if not game:IsGamePaused() then
            f.game, f.framesRun = f.game + dt * f.rate, f.framesRun + 1
            if f.pauseAfterTick then f.pauser = player end
        end
        f.frame, f.real = f.frame + 1, f.real + dt
        return f.poll(held, stable, allow)
    end
    function f.tap()
        assert(f.next(false) and f.next(true))
        return f.next(false)
    end
    return a, f
end

local a, f = fixture()
-- P held from entering the page must first be released. Its release is not a tap.
assert(f.poll(true) and f.next(true, .4) and f.next(false) and not a:isOpen())
assert(f.tap() and a:isOpen() and f.rate == 1 and not f.pauser and f.framesRun == 0)
assert(f.poll(false) and a:isOpen()) -- duplicate pre-tick for the same frame
assert(f.next(false) and not a:isOpen() and f.framesRun == 1 and f.pauser == f.player and f.rate == .25)
assert(math.abs(f.game - .5 - 1/60) < 1e-9)
assert(f.tap() and f.next(false) and f.framesRun == 2)

assert(f.next(true) and f.next(true, .15) and not a:isOpen())
assert(f.next(true, .11) and a:isOpen() and f.rate == .1 and not f.pauser)
local before = f.game
assert(f.next(true, .15) and f.next(true, .12) and f.next(false, .03))
assert(math.abs(f.game - before - .03) < 1e-9 and not a:isOpen())
assert(f.pauser == f.player and f.rate == .25 and f.framesRun == 5)
assert(f.next(false) and f.framesRun == 5) -- release of a hold adds no step

-- Blur/suspend returns native ownership; exiting this session never reapplies an expired pause.
assert(f.tap() and f.next(false, nil, true, false) and not a:isOpen() and f.pauser == f.player)
assert(f.tap() and f.next(false, nil, false) and not a:isOpen() and not f.pauser and f.rate == .25)
assert(a:close(false) and a:close(false))

a, f = fixture()
f.nilRejected = true
assert(f.tap() and a:isOpen() and not f.pauser)
f.pauser = f.other
assert(not f.next(false) and not a:isOpen() and f.pauser == f.other)
assert(not f.tap() and f.pauser == f.other and not a:isOpen())

a, f = fixture()
f.blockRate = true
assert(not f.tap() and not a:isOpen() and f.rate == .25 and f.pauser == f.player)
f.blockRate, f.otherPause = false, true
assert(not f.tap() and f.pauser == f.player and not a:isOpen())
f.otherPause = false
assert(f.tap())
f.blockRestore = true
assert(not f.next(false) and a:isOpen())
f.blockRestore, f.blockFactorRestore = false, true
assert(not f.poll(false) and a:isOpen() and f.pauser == f.player)
f.blockFactorRestore = false
assert(f.poll(false) and not a:isOpen() and f.rate == .25)

a, f = fixture()
assert(f.tap())
f.frame = f.frame + 1 -- Launcher failed to deliver one engine pre-tick.
local ok, reason = f.next(false)
assert(not ok and reason:find("单个世界帧") and not a:isOpen() and f.pauser == f.player)
assert(f.tap())
f.world = object({})
assert(not f.next(false) and not f.pauser and not a:isOpen() and f.rate == .25)

-- The game can restore its pauser before the next pre-tick. When the source
-- is the same local player and the world advanced, count it even if the native camera has re-paused.
a, f = fixture()
f.pauseAfterTick = true
assert(f.tap() and f.next(false) and f.framesRun == 1 and not a:isOpen() and f.pauser == f.player)
f.pauseBeforeTick = 2
assert(f.tap())
local previous = f.framesRun
assert(f.next(false) and a:isOpen() and f.framesRun == previous and not f.pauser)
assert(f.next(false) and a:isOpen() and f.framesRun == previous and not f.pauser)
assert(f.next(false) and not a:isOpen() and f.framesRun == previous + 1 and f.pauser == f.player)

assert(f.next(true) and f.next(true, .26))
local start = f.game
for _ = 1, 8 do
    assert(f.next(true, .1) and a:isOpen() and not f.pauser and f.rate == .1)
    assert(f.poll(true) and a:isOpen()) -- repeated callback within that pre-tick
end
assert(f.next(false, .1) and not a:isOpen() and f.pauser == f.player and f.rate == .25)
assert(math.abs(f.game - start - .09) < 1e-8)

-- Some builds can pause before simulation every frame. Restore the shot and
-- require a new physical P press, rather than claiming a zero-delta step/hold.
for _, hold in ipairs({false, true}) do
    a, f = fixture()
    f.pauseBeforeTick = 100
    if hold then assert(f.next(false) and f.next(true) and f.next(true, .26))
    else assert(f.tap()) end
    for _ = 1, 4 do assert(f.next(hold) and a:isOpen() and not f.pauser) end
    local accepted, why = f.next(hold)
    assert(not accepted and why:find("世界时间未推进") and not a:isOpen() and f.framesRun == 0)
    assert(f.pauser == f.player and f.rate == .25 and f.next(hold) and not a:isOpen())
end
print("theater native photo advance, exact single tick, hold/release and pause ownership passed")
