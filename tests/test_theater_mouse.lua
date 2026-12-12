package.path = "src/theater/?.lua;" .. package.path
local address = 0
local function object(fields)
    address = address + 1
    local owned = address
    fields.IsValid = function() return true end
    fields.GetAddress = function() return owned end
    return fields
end

local cameraClass, componentClass = object({}), object({})
local session, pawn = object({}), object({})
local cursor, extent = { X = 100, Y = 100 }, { X = 800, Y = 450 }
local heldByUI, heldByController, rightHeld, view, widget
local axisX, axisY = 0, 0
local router = object({ IsUIKeyHeld = function(_, key)
    return key.KeyName == "G" and heldByUI or key.KeyName == "RightMouseButton" and rightHeld
end })
local library = object({ GetLocalPlayerSubsystem = function() return router end })
local controller = object({
    bShowMouseCursor = true,
    GetViewTarget = function() return view end,
    K2_GetPawn = function() return pawn end,
    IsInputKeyDown = function(_, key) return key.KeyName == "G" and heldByController end,
    GetInputAnalogKeyState = function(_, key) return key.KeyName == "MouseX" and axisX or axisY end,
})
local layout = object({
    GetViewportSize = function() return { X = 1600, Y = 900 } end,
    GetViewportWidgetGeometry = function() return extent end,
    GetMousePositionOnViewport = function() return cursor end,
})
local slate = object({ GetLocalSize = function(_, size) return size end })
function FName(name) return name end
function FindAllOf() return { widget } end
function StaticFindObject(path)
    return ({
        ["/Script/CinematicCamera.CineCameraActor"] = cameraClass,
        ["/Script/CinematicCamera.CineCameraComponent"] = componentClass,
        ["/Script/Engine.Default__SubsystemBlueprintLibrary"] = library,
        ["/Script/ProjectPBZ.PBZUIActionRouterBase"] = object({}),
        ["/Script/UMG.Default__WidgetLayoutLibrary"] = layout,
        ["/Script/UMG.Default__SlateBlueprintLibrary"] = slate,
    })[path]
end

local rotation, writes = { Pitch = 0, Yaw = 0, Roll = 17 }, 0
local camera = object({
    IsA = function(_, class) return class == cameraClass end,
    K2_GetActorRotation = function() return rotation end,
    K2_SetActorRotation = function(_, new) rotation, writes = new, writes + 1; return true end,
})
view = camera
local Mouse = require("TheaterMouse")
local mouse = assert(Mouse.new(controller))
heldByUI = true
mouse:poll(session)
cursor.X = 110
mouse:poll(session)
assert(writes == 0, "held during entry must wait for release")
heldByUI = false
mouse:poll(session)
heldByUI = true
mouse:poll(session)
cursor.X, cursor.Y = 120, 110
assert(mouse:poll(session) and writes == 1 and math.abs(rotation.Yaw - 1.8) < 1e-7)
assert(math.abs(rotation.Pitch + 1.8) < 1e-7 and rotation.Roll == 17)
-- Read the current rotation on the next input, including any gamepad movement.
rotation.Yaw = 45
cursor.X = 130
assert(mouse:poll(session) and math.abs(rotation.Yaw - 46.8) < 1e-7)
cursor.X = 799
mouse:poll(session)
assert(writes == 2, "cursor jump must not turn the camera")
cursor.X = 850
mouse:poll(session)
assert(writes == 2, "local geometry, rather than physical viewport bounds, determines edges")
cursor.X = 700
mouse:poll(session)
extent.X = 810
cursor.X = 705
mouse:poll(session)
assert(writes == 2, "viewport resize must reset the baseline")
heldByUI = false
mouse:poll(session)
heldByController, controller.bShowMouseCursor = true, false
mouse:poll(session)
axisX = 3
assert(mouse:poll(session) and writes == 3, "captured mouse can use the raw axis")
axisX = 0

local alternate = object({ IsA = function() return false end })
local lens = object({
    IsA = function(_, class) return class == componentClass end,
    GetOwner = function() return alternate end,
    K2_GetComponentRotation = function() return rotation end,
    K2_SetWorldRotation = function(_, new) rotation, writes = new, writes + 1 end,
})
widget = object({ CameraComponent = lens, GetOwningPlayer = function() return controller end,
    IsActivated = function() return true end })
view = alternate
mouse:poll(session)
cursor.Y = 115
assert(mouse:poll(session) and writes == 4 and rotation.Roll == 17)
view = pawn
assert(mouse:poll(session) == false and writes == 4)
mouse:poll(nil)
view, heldByController = camera, false
mouse:poll(session, true)
rightHeld = true
mouse:poll(session, false)
cursor.X = 710
mouse:poll(session, false)
assert(writes == 4, "right drag must be gated by native mouse-back configuration")
mouse:poll(session, true)
cursor.X = 720
assert(mouse:poll(session, true) and writes == 5)
rightHeld = false
mouse:poll(session, true)
print("Photo mouse only rotates the active native lens, with capture, resize and release guards.")
