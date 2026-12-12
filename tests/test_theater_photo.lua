package.path = "src/theater/?.lua;" .. package.path
local controller = { IsValid = function() return true end }
local native = { IsValid = function() return true end, GetAddress = function() return 42 end }
local camera, speed, input, control, mouse

local function module(name, object)
    package.loaded[name] = { new = function(owner)
        assert(owner == controller)
        return object()
    end }
end
module("TheaterCamera", function() return camera, "no camera" end)
module("TheaterSpeed", function() return speed end)
module("TheaterPhotoInput", function() return input, "no input" end)
module("TheaterAdvance", function() return control end)
module("TheaterMouse", function() return mouse end)
local Photo = require("TheaterPhoto")

local function fixture()
    camera = {
        enable = function() return true end,
        isPhotoActive = function(self) return self.active == true end,
        configureAdvance = function(self) self.profile = true; return true end,
        configureMouseLook = function(self) self.drag = true; return true end,
        canDragRight = function(self) return self.drag == true end,
        freeze = function(self)
            assert(speed.pending and self.drag)
            return not self.reject, self.reject and "rejected" or "accepted"
        end,
        releaseAdvance = function(self) self.profile = nil; return true end,
        releaseMouseLook = function(self) self.drag = nil; return true end,
        advanceSession = function(self) return self.active and self.profile and native end,
        photoSession = function(self) return self.active and native end,
        cancel = function(self) self.cancelled = true; return true end,
        close = function(self) self.closed = true; return true end,
    }
    speed = {
        status = function(self) return self.rate or "1×" end,
        cycle = function(self) self.rate = "0.5×"; return true, self.rate end,
        beginPhotoFreeze = function(self, advance) self.pending, self.advance = true, advance; return true end,
        isPhotoFreezePending = function(self) return self.pending == true end,
        isAdvancePhoto = function(self) return self.advance and not self.pending end,
        cancelPhotoFreeze = function(self) self.pending, self.advance = nil, nil; return true end,
        update = function(self, active)
            if self.timeout then self.pending = nil; return false, "timeout", true end
            if active and self.paused then self.pending = nil end
            if not active and not self.pending then self.advance = nil end
            return true
        end,
        advanceFactor = function(self, rate) self.factor = rate; return true end,
        close = function(self) self.closed, self.pending, self.advance = true, nil, nil; return true end,
    }
    control = {
        update = function(self, held, stable, allow, rate)
            self.allow = allow
            assert(stable)
            return rate(held and allow and .1 or nil)
        end,
        close = function(self, same) self.finalSession = same; return true end,
    }
    input = {
        held = function(self) return self.down end,
        exitHeld = function(self) return self.escape end,
        close = function(self) self.closed = true; return not self.failRestore, "restore input" end,
    }
    mouse = { poll = function(self, session, right) self.session, self.right = session, right end }
    return assert(Photo.new(controller))
end

local p = fixture()
assert(not p:isBusy() and p:status().photoReady and p:status().speed == "1×")
assert(p:press("F3") and p:status().speed == "0.5×")
assert(not p:press("F5"))
camera.reject = true
assert(not p:press("F7") and not p:isBusy() and not camera.profile and not camera.drag and input.closed)
camera.reject = false
assert(p:press("F7") and p:isBusy() and p:service() and speed.advance)
assert(not p:press("F7") and not p:press("F3"))
camera.active = true
p:service(); p:readInput()
assert(not mouse.session and control.allow == nil)
speed.paused = true
p:service(); p:readInput()
assert(mouse.session == native and mouse.right and control.allow)
input.down = true
p:readInput(); assert(speed.factor == .1)
input.escape = true
p:readInput(); assert(not control.allow and not speed.factor)
camera.active = false
assert(not p:service() and not camera.drag and not camera.profile and p:status().speed == "0.5×")
p:readInput(); assert(not mouse.session)
assert(p:close() and p:close() and camera.closed and speed.closed)

p = fixture()
assert(p:press("F7", false) and not speed.advance and not camera.profile)
speed.timeout = true
assert(not p:service() and camera.cancelled)
assert(not p:service() and not camera.drag)
assert(p:close())

p = fixture()
assert(p:press("F7"))
camera.active, speed.paused = true, true
p:service(); p:readInput()
input.failRestore = true
assert(not p:close() and control.finalSession and camera.closed and speed.closed)
assert(not p:press("F3"))
input.failRestore = nil
assert(p:close())

p = fixture()
input = nil
assert(p:press("F7") and not speed.advance and not camera.profile and camera.drag)
assert(p:close())
local previous = camera
camera = nil
p = assert(Photo.new(controller))
assert(p:press("F3") and not p:press("F7") and not p:status().photoReady)
camera = previous
assert(p:press("F7", false) and p:status().photoReady and p:close())
print("theater photo keys, fallback, native handoff and retryable cleanup passed")
