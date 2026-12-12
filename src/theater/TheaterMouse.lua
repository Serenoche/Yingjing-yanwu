-- Use the Slate pointer while CommonUI owns input. Move only the active photo view.
local Mouse = {}
Mouse.__index = Mouse
local DEGREES_PER_PIXEL = .18
local MAX_DELTA = 240

local function valid(value)
    return value and type(value.IsValid) == "function" and value:IsValid()
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function finite(value)
    return type(value) == "number" and value > -math.huge and value < math.huge
end

local function required(path)
    local object = StaticFindObject(path)
    assert(valid(object), "缺少拍照鼠标接口 " .. path)
    return object
end

local function inputRouter(controller)
    local library = required("/Script/Engine.Default__SubsystemBlueprintLibrary")
    return library:GetLocalPlayerSubsystem(controller, required("/Script/ProjectPBZ.PBZUIActionRouterBase"))
end

function Mouse.new(controller)
    local ok, object = pcall(function()
        assert(valid(controller), "玩家控制器尚未就绪")
        local hasRouter, router = pcall(inputRouter, controller)
        return setmetatable({ controller = controller, router = hasRouter and router or nil,
            layout = required("/Script/UMG.Default__WidgetLayoutLibrary"),
            slate = StaticFindObject("/Script/UMG.Default__SlateBlueprintLibrary"),
            cameraClass = required("/Script/CinematicCamera.CineCameraActor"),
            componentClass = required("/Script/CinematicCamera.CineCameraComponent"),
            dragKey = { KeyName = FName("G") },
            rightButton = { KeyName = FName("RightMouseButton") },
            mouseX = { KeyName = FName("MouseX") }, mouseY = { KeyName = FName("MouseY") },
        }, Mouse)
    end)
    if ok then return object end
    return nil, tostring(object)
end

function Mouse:reset()
    self.session, self.view, self.target, self.x, self.y = nil, nil, nil, nil, nil
    self.checkView = false
end

local function keyHeld(self, key)
    if valid(self.router) then
        local ok, down = pcall(self.router.IsUIKeyHeld, self.router, key)
        if ok and down then return true end
    end
    return self.controller:IsInputKeyDown(key) == true
end

local function widgetCamera(self, view)
    for _, widget in ipairs(FindAllOf("W_TakePhotoWidget_C") or {}) do
        if valid(widget) and same(widget:GetOwningPlayer(), self.controller) and widget:IsActivated() then
            local native = widget.CameraComponent
            if valid(native) and native:IsA(self.componentClass) and same(native:GetOwner(), view) then return native end
        end
    end
end

local function viewTarget(self, view)
    if not valid(view) or same(view, self.controller:K2_GetPawn()) then return end
    if view:IsA(self.cameraClass) then return view, view, false end
    local ok, native = pcall(widgetCamera, self, view)
    if ok and valid(native) then return view, native, true end
    local component = view:GetComponentByClass(self.componentClass)
    if valid(component) and same(component:GetOwner(), view) then return view, component, true end
end

local function extent(self)
    if valid(self.slate) then
        local ok, size = pcall(function()
            return self.slate:GetLocalSize(self.layout:GetViewportWidgetGeometry(self.controller))
        end)
        if ok and size and finite(size.X) and finite(size.Y) then return size end
    end
    return self.layout:GetViewportSize(self.controller)
end

local function point(self)
    local viewport = extent(self)
    local cursor = self.layout:GetMousePositionOnViewport(self.controller)
    local x, y = cursor.X, cursor.Y
    if not finite(viewport.X) or not finite(viewport.Y) or viewport.X <= 1 or viewport.Y <= 1
        or not finite(x) or not finite(y) or x < 0 or y < 0 or x > viewport.X or y > viewport.Y then return end
    return x, y, viewport.X, viewport.Y
end

local function rotate(target, component, dx, dy)
    local current = component and target:K2_GetComponentRotation() or target:K2_GetActorRotation()
    local moved = {
        Pitch = math.max(-89, math.min(89, current.Pitch - dy * DEGREES_PER_PIXEL)),
        Yaw = (current.Yaw + dx * DEGREES_PER_PIXEL + 180) % 360 - 180,
        Roll = current.Roll,
    }
    if component then target:K2_SetWorldRotation(moved, false, {}, true)
    else assert(target:K2_SetActorRotation(moved, true) ~= false, "原生镜头未接受鼠标旋转") end
    return moved
end

local function sampleRotation(self)
    local current = self.isComponent and self.target:K2_GetComponentRotation()
        or self.target:K2_GetActorRotation()
    local manager = self.controller.PlayerCameraManager
    if valid(manager) then
        local rendered = manager:GetCameraRotation()
        print(("[PBZTheaterMouse] camera readback actor=%.2f/%.2f view=%.2f/%.2f\n")
            :format(current.Pitch, current.Yaw, rendered.Pitch, rendered.Yaw))
    end
end

function Mouse:poll(session, allowRight)
    if not valid(session) or not valid(self.controller) then
        self:reset()
        self.armedSession, self.armed = nil, false
        return
    end
    if not same(session, self.armedSession) then
        self:reset()
        self.armedSession, self.armed = session, false
    end
    if not keyHeld(self, self.dragKey) and not (allowRight and keyHeld(self, self.rightButton)) then
        self:reset()
        self.armed = true
        return
    end
    if not self.armed then return end
    local x, y, width, height = point(self)
    if not x then self:reset(); return end
    local view = self.controller:GetViewTarget()
    if not same(session, self.session) or not same(view, self.view) or not valid(self.target)
        or width ~= self.width or height ~= self.height then
        self:reset()
        local found, target, isComponent = viewTarget(self, view)
        if not target then return false, "当前取景对象没有可用的独立相机" end
        self.session, self.view, self.target, self.isComponent = session, found, target, isComponent
        self.x, self.y, self.width, self.height, self.reported = x, y, width, height, false
        return
    end
    if self.checkView then
        self.checkView = false
        pcall(sampleRotation, self)
    end
    local dx, dy = x - self.x, y - self.y
    self.x, self.y = x, y
    if dx == 0 and dy == 0 and self.controller.bShowMouseCursor == false then
        local ok, mx, my = pcall(function()
            return self.controller:GetInputAnalogKeyState(self.mouseX), self.controller:GetInputAnalogKeyState(self.mouseY)
        end)
        if ok and finite(mx) and finite(my) then dx, dy = mx, -my end
    end
    if (dx == 0 and dy == 0) or math.abs(dx) > MAX_DELTA or math.abs(dy) > MAX_DELTA then return end
    local moved = rotate(self.target, self.isComponent, dx, dy)
    if not self.reported then
        print(("[PBZTheaterMouse] drag rotation pitch=%.2f yaw=%.2f roll=%.2f\n")
            :format(moved.Pitch, moved.Yaw, moved.Roll))
        self.reported, self.checkView = true, true
    end
    return true
end

return Mouse
