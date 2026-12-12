local Camera = require("TheaterCamera")
local Speed = require("TheaterSpeed")
local Advance = require("TheaterAdvance")
local Input = require("TheaterPhotoInput")
local Mouse = require("TheaterMouse")

local Photo = {}
Photo.__index = Photo

local function valid(object)
    return object and object:IsValid()
end

-- Release each resource even when another part of the session is already gone.
local function invoke(object, method, ...)
    if not object then return true end
    local ok, result, reason = pcall(object[method], object, ...)
    if not ok then return false, tostring(result) end
    return result ~= false, reason
end

local function report(self, channel, reason)
    if reason ~= self.errors[channel] then
        self.errors[channel] = reason
        if reason then print("[PBZTheaterPhoto] " .. channel .. " · " .. tostring(reason) .. "\n") end
    end
end

function Photo:attachCamera()
    if self.camera then return true end
    local restored, why = invoke(self.pendingCamera, "close")
    if not restored then return false, why end
    self.pendingCamera = nil
    local camera, failure = Camera.new(self.controller)
    if not camera then return false, failure end
    local enabled, reason = invoke(camera, "enable")
    if enabled then self.camera = camera; return true end
    if not invoke(camera, "close") then self.pendingCamera = camera end
    return false, reason
end

function Photo:attachSpeed()
    if self.speed then return true end
    local speed, failure = Speed.new(self.controller)
    self.speed = speed
    return speed ~= nil, failure
end

function Photo.new(controller)
    if not valid(controller) then return nil, "剧院玩家控制器未就绪" end
    local self = setmetatable({ controller = controller, errors = {}, photoActive = false }, Photo)
    local _, cameraReason = self:attachCamera()
    report(self, "拍照", cameraReason)
    local _, speedReason = self:attachSpeed()
    report(self, "调速", speedReason)
    return self
end

function Photo:status()
    return { speed = self.speed and self.speed:status() or "调速未就绪，按 F3 重试",
        photoReady = self.camera ~= nil and not self.closing }
end

local function freezePending(self)
    return self.speed and self.speed:isPhotoFreezePending() == true
end

function Photo:isBusy()
    if self.closing then return false end
    return (self.camera and self.camera:isPhotoActive() == true) or freezePending(self) or false
end

local function releaseAdvance(self, sameSession)
    local advance = self.advance
    if not advance then return true end
    local stopped, reason = invoke(advance.control, "close", sameSession)
    local unbound, inputReason = invoke(advance.input, "close")
    local cleared, cameraReason = invoke(self.camera, "releaseAdvance")
    if stopped and unbound and cleared then self.advance = nil; return true end
    return false, reason or inputReason or cameraReason
end

local function prepareAdvance(self)
    local control, failure = Advance.new(self.controller)
    if not control then return false, failure end
    local scope = { control = control }
    self.advance = scope
    scope.factor = function(rate) return self.speed:advanceFactor(rate) end
    local input, reason, pending = Input.new(self.controller)
    scope.input = input or pending
    if not input then return false, reason end
    return self.camera:configureAdvance()
end

local function releaseMouse(self)
    if not self.mouseScope then return true end
    local ok, reason = invoke(self.camera, "releaseMouseLook")
    if ok then self.mouseScope = nil end
    return ok, reason
end

local function freeze(self, canAdvance)
    if self:isBusy() then return false, "拍照转场已开始" end
    if self.advance or self.mouseScope then return false, "上一次拍照设置正在恢复" end
    local cameraReady, why = self:attachCamera()
    if not cameraReady then return false, why end
    local speedReady, reason = self:attachSpeed()
    if not speedReady then return false, reason end
    local prepared = false
    if canAdvance then
        local called, ready, failure = pcall(prepareAdvance, self)
        prepared = called and ready == true
        if not prepared then
            local cleared, clearReason = releaseAdvance(self, false)
            if not cleared then return false, clearReason end
            report(self, "本次使用普通拍照", called and failure or ready)
        end
    end
    local frozen, speedFailure = self.speed:beginPhotoFreeze(prepared)
    if not frozen then releaseAdvance(self, false); return false, speedFailure end
    self.mouseScope = true
    local mouseReady, mouseReason = invoke(self.camera, "configureMouseLook")
    report(self, "本次请按住 G 转镜头", not mouseReady and mouseReason or nil)
    local accepted, message = invoke(self.camera, "freeze")
    if accepted then return true, message end
    local restored, restoreReason = invoke(self.speed, "cancelPhotoFreeze")
    local released, releaseReason = releaseAdvance(self, false)
    local mouseCleared, clearReason = releaseMouse(self)
    if not (restored and released and mouseCleared) then
        message = tostring(message) .. " · 恢复中 " .. tostring(restoreReason or releaseReason or clearReason)
    end
    return false, message
end

function Photo:press(key, canAdvance)
    if self.closing then return false, "剧院拍照已关闭" end
    if key == "F7" then return freeze(self, canAdvance ~= false) end
    if key == "F3" then
        if self:isBusy() then return false, "请先退出拍照" end
        local ready, reason = self:attachSpeed()
        if not ready then return false, reason end
        return self.speed:cycle()
    end
    return false
end

local function pollMouse(self)
    if not self.mouseScope or not self.photoActive or freezePending(self) then
        if self.mouse then self.mouse:poll(nil) end
        return
    end
    local native = self.camera:photoSession()
    if not valid(native) then
        if self.mouse then self.mouse:poll(nil) end
        return
    end
    if not self.mouse then
        local mouse, reason = Mouse.new(self.controller)
        if not mouse then return false, reason end
        self.mouse = mouse
    end
    return self.mouse:poll(native, self.camera:canDragRight())
end

-- Must run before the world tick. One tap releases the local pauser for one
-- observed gameplay tick. During a hold the native camera keeps its own input.
function Photo:readInput()
    if self.closing then return end
    if self.mouseScope or self.mouse then
        local called, updated, reason = pcall(pollMouse, self)
        report(self, "鼠标取景", not called and updated or (updated == false and reason or nil))
    end
    local advance = self.advance
    if not advance or advance.disabled or not self.speed:isAdvancePhoto() then return end
    local native = self.camera:advanceSession()
    local address = valid(native) and native:GetAddress()
    if not address or (advance.address and advance.address ~= address) then
        if advance.address then
            advance.disabled = true
            local ok, reason = invoke(advance.control, "close", false)
            if not ok then report(self, "推进恢复", reason) end
        end
        return
    end
    if not advance.address then
        advance.address = address
        print("[PBZTheaterPhoto] 相机就绪 · P 短按步进、长按慢放 · Esc 返回\n")
    end
    local ok, result, reason = pcall(function()
        local held, inputError = advance.input:held()
        local leaving, exitError = advance.input:exitHeld()
        local allowed = not (leaving or inputError or exitError)
        local updated, failure = advance.control:update(held, true, allowed, advance.factor)
        if inputError or exitError then return false, inputError or exitError end
        return updated, failure
    end)
    if not ok or not result then
        advance.disabled = true
        local restored, why = invoke(advance.control, "close", true)
        report(self, "推进已停止", tostring(ok and reason or result) .. (restored and "" or " · " .. tostring(why)))
    end
end

function Photo:service()
    if self.closing then return false end
    local active = self.camera and self.camera:isPhotoActive() == true or false
    if active ~= self.photoActive then
        self.photoActive = active
        print("[PBZTheaterPhoto] 原生拍照已" .. (active and "进入" or "退出") .. "\n")
    end
    -- Close any open stepping window before releasing the speed multiplier.
    if not active and not freezePending(self) then
        local released, reason = releaseAdvance(self, false)
        report(self, "推进恢复", not released and reason or nil)
        local mouseCleared, why = releaseMouse(self)
        report(self, "右键恢复", not mouseCleared and why or nil)
    end
    if self.speed then
        local ok, updated, reason, timeout = pcall(self.speed.update, self.speed, active)
        report(self, "调速", not ok and updated or (updated == false and reason or nil))
        if timeout then
            local cancelled, failure = invoke(self.camera, "cancel")
            if not cancelled then report(self, "取消拍照", failure) end
        end
    end
    return active or freezePending(self) or false
end

function Photo:close()
    self.closing = true
    local sameSession = false
    if self.advance and self.advance.address and self.camera then
        local ok, address = pcall(function()
            local native = self.camera:advanceSession()
            return valid(native) and native:GetAddress()
        end)
        sameSession = ok and address == self.advance.address
    end
    local stopped, advanceReason = releaseAdvance(self, sameSession)
    local mouseCleared, mouseReason = releaseMouse(self)
    local exited, cameraReason = invoke(self.camera or self.pendingCamera, "close")
    local restored, speedReason = invoke(self.speed, "close")
    if not (stopped and mouseCleared and exited and restored) then
        return false, advanceReason or mouseReason or cameraReason or speedReason
    end
    self.camera, self.pendingCamera, self.speed, self.mouse = nil, nil, nil, nil
    return true
end

return Photo
