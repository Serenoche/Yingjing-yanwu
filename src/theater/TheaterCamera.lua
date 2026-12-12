-- Game-thread adapter for PBZ's photo mode. The stock session owns its camera,
-- freeze, character proxies, HUD, and capture UI.
local Camera = {}
Camera.__index = Camera

local CLASS = "/Script/ProjectPBZ.PBZPhotoModeSubsystem"
local ENABLE = "PBZ.PhotoMode.Enable"
local RIGHT_CLICK_BACK = "PBZ.UI.RightClickBack"
local ADVANCE_SETTINGS = {
    { "PBZ.PhotoMode.Proxy.Enable", 0 },
    { "PBZ.PhotoMode.FreezeTimeDilation", 1 },
    { "PBZ.PhotoMode.NiagaraSkipTickSeconds", 0 },
}
local RESOLVERS = {
    LocalPlayerSubsystem = "GetLocalPlayerSubsystem",
    WorldSubsystem = "GetWorldSubsystem",
    GameInstanceSubsystem = "GetGameInstanceSubsystem",
}

local function valid(object) return object and object:IsValid() end
local function required(path)
    local object = StaticFindObject(path)
    assert(valid(object), "缺少接口 " .. path)
    return object
end

local function resolvePhoto(controller)
    local class = required(CLASS)
    local ancestor = class:GetSuperStruct()
    while valid(ancestor) do
        local resolver = RESOLVERS[ancestor:GetFName():ToString()]
        if resolver then
            local library = required("/Script/Engine.Default__SubsystemBlueprintLibrary")
            local photo = library[resolver](library, controller, class)
            assert(valid(photo), "当前世界的原生拍照子系统尚未就绪")
            return photo
        end
        ancestor = ancestor:GetSuperStruct()
    end
    error("无法识别原生拍照子系统的所属范围")
end

local function read(self, name)
    local v = self.system:GetConsoleVariableFloatValue(name)
    assert(type(v) == "number" and v > -math.huge and v < math.huge, "无法读取 " .. name)
    return v
end

local function near(a, b) return math.abs(a - b) < .00001 end

local function openPhotoGate(self)
    -- The game's tagged CVar API owns priority history and rollback, including
    -- when a setting with higher priority changes during this session.
    self.hasWrites = true
    self.settings:SetConsoleVariableTagged(ENABLE, "1", self.tag)
    local actual = read(self, ENABLE)
    local tagged = self.settings:HasConsoleVariablesWithTag(self.tag)
    print(("[PBZTheaterCamera] native photo enable=%g tag=%s\n"):format(actual, tostring(tagged)))
    assert(tagged == true and near(actual, 1), ("原生拍照总开关未生效，实得 %g"):format(actual))
end

function Camera.new(controller)
    local ok, result = pcall(function()
        assert(valid(controller), "玩家控制器未就绪")
        local session = setmetatable({
            controller = controller,
            photo = resolvePhoto(controller),
            system = required("/Script/Engine.Default__KismetSystemLibrary"),
            settings = required("/Script/ProjectPBZ.Default__PBZBlueprintFunctionLibrary"),
            tag = FName("PBZTheaterPhoto"),
            advanceTag = FName("PBZTheaterAdvance"),
            mouseTag = FName("PBZTheaterMouseLook"),
        }, Camera)
        print("[PBZTheaterCamera] native subsystem " .. session.photo:GetFullName() .. "\n")
        return session
    end)
    if ok then return result end
    return nil, tostring(result)
end

function Camera:enable()
    if self.enabled then return true, self:status() end
    local ok, result = pcall(function()
        assert(valid(self.controller) and valid(self.photo), "剧院已离开当前世界")
        assert(self.photo:IsPhotoModeActive() == false, "请先退出已有的原生拍照会话")
        assert(not self.settings:HasConsoleVariablesWithTag(self.tag), "上一场剧院的拍照参数仍待还原")
        local enabled = read(self, ENABLE)
        local allow = read(self, "PBZ.PhotoMode.Allow")
        print(("[PBZTheaterCamera] starting enable=%g allow=%g combatBlock=%g bossBlock=%g\n")
            :format(enabled, allow, read(self, "PBZ.PhotoMode.Block.Combat"),
                read(self, "PBZ.PhotoMode.Block.Boss")))
        assert(allow ~= 0, "当前场景尚未开放原生拍照")
        if enabled == 0 then openPhotoGate(self) end
        self.enabled = true
        return self:status()
    end)
    if not ok then
        local restored, reason = self:close()
        if not restored then return false, tostring(result) .. "；还原中：" .. tostring(reason) end
    end
    return ok, tostring(result)
end

function Camera:isPhotoActive()
    if not self.enabled or not valid(self.photo) then return false end
    local active = self.photo:IsPhotoModeActive() == true
    if self.requested then
        if active then self.sawSession = true
        elseif self.sawSession then self.requested, self.sawSession = nil, nil end
    end
    return active
end

function Camera:status()
    if not self.enabled then return "剧院镜头已关闭" end
    return self:isPhotoActive() and "原生拍照中" or "原生拍照待命"
end

function Camera:canDragRight()
    if not self.mouseReady or not self.enabled then return false end
    local ok, value = pcall(read, self, RIGHT_CLICK_BACK)
    return ok and value == 0
end

function Camera:releaseMouseLook()
    self.mouseReady = false
    if not self.mouseOwned then return true end
    local ok, reason = pcall(function()
        self.settings:UnsetConsoleVariablesWithTag(self.mouseTag)
        assert(not self.settings:HasConsoleVariablesWithTag(self.mouseTag), "拍照右键参数尚未撤销")
        self.mouseOwned = false
        print("[PBZTheaterCamera] mouse look tag removed\n")
    end)
    return ok, reason
end

function Camera:configureMouseLook()
    if not self.enabled or self:isPhotoActive() then return false, "请在进入原生拍照前准备右键取景" end
    if self.mouseReady then
        if self:canDragRight() then return true end
        return false, "菜单右键返回已被重新开启"
    end
    local restored, failure = self:releaseMouseLook()
    if not restored then return false, failure end
    local ok, reason = pcall(function()
        local before = read(self, RIGHT_CLICK_BACK)
        if before ~= 0 then
            assert(not self.settings:HasConsoleVariablesWithTag(self.mouseTag), "当前已有一组拍照右键参数")
            -- The stock menu translates RMB into Escape before the camera can observe dragging.
            self.mouseOwned = true
            self.settings:SetConsoleVariableTagged(RIGHT_CLICK_BACK, "0", self.mouseTag)
            assert(self.settings:HasConsoleVariablesWithTag(self.mouseTag), "无法登记拍照右键参数")
        end
        local actual = read(self, RIGHT_CLICK_BACK)
        print(("[PBZTheaterCamera] mouse look %s before=%g wanted=0 actual=%g owned=%s\n")
            :format(RIGHT_CLICK_BACK, before, actual, tostring(self.mouseOwned == true)))
        assert(actual == 0, "原生菜单仍将右键作为返回键")
        self.mouseReady = true
    end)
    if ok then return true end
    local cleared, why = self:releaseMouseLook()
    return false, cleared and tostring(reason) or (tostring(reason) .. " · 还原中 " .. tostring(why))
end

function Camera:releaseAdvance()
    self.advanceReady = false
    if not self.advanceOwned then return true end
    local ok, reason = pcall(function()
        self.settings:UnsetConsoleVariablesWithTag(self.advanceTag)
        assert(not self.settings:HasConsoleVariablesWithTag(self.advanceTag), "拍照推进参数尚未撤销")
        self.advanceOwned = false
        print("[PBZTheaterCamera] advance tag removed\n")
    end)
    return ok, reason
end

function Camera:configureAdvance()
    if not self.enabled or self:isPhotoActive() then return false, "请在进入原生拍照前准备时间推进" end
    if self.advanceReady then return true end
    local restored, restoreReason = self:releaseAdvance()
    if not restored then return false, restoreReason end
    local ok, reason = pcall(function()
        assert(not self.settings:HasConsoleVariablesWithTag(self.advanceTag), "当前已有一组拍照推进参数")
        -- These CVars must be installed before the native session reads its
        -- entry settings. TheaterSpeed keeps the world still across the fade.
        self.advanceOwned = true
        for _, setting in ipairs(ADVANCE_SETTINGS) do
            local name, wanted = setting[1], setting[2]
            local before = read(self, name)
            self.settings:SetConsoleVariableTagged(name, tostring(wanted), self.advanceTag)
            local actual = read(self, name)
            print(("[PBZTheaterCamera] advance %s before=%g wanted=%g actual=%g\n"):format(name, before, wanted, actual))
            assert(near(actual, wanted), ("拍照推进参数未生效 %s，期望 %g，实得 %g"):format(name, wanted, actual))
        end
        assert(self.settings:HasConsoleVariablesWithTag(self.advanceTag), "无法登记拍照推进参数")
        self.advanceReady = true
    end)
    if ok then return true end
    local cleared, why = self:releaseAdvance()
    return false, cleared and tostring(reason) or (tostring(reason) .. " · 还原中 " .. tostring(why))
end

function Camera:photoSession()
    if not self.enabled or not valid(self.photo) then return nil end
    local ok, session = pcall(function()
        if not self.photo:IsPhotoModeActive() then return nil end
        local active = self.photo:GetSession()
        return valid(active) and active or nil
    end)
    if ok then return session end
    return nil, tostring(session)
end

function Camera:advanceSession()
    if not self.advanceReady then return nil end
    return self:photoSession()
end

function Camera:freeze()
    local ok, result = pcall(function()
        assert(self.enabled and valid(self.controller) and valid(self.photo), "原生拍照尚未就绪")
        assert(not self:isPhotoActive(), "当前已在原生拍照中")
        local accepted = self.photo:EnterPhotoModeDirect()
        if accepted == true then self.requested, self.sawSession = true, false end
        print("[PBZTheaterCamera] direct entry accepted=" .. tostring(accepted) .. "\n")
        assert(accepted == true, "游戏此刻未接受定格，请稍后再试")
        return "已提交原生定格请求"
    end)
    return ok, tostring(result)
end

function Camera:cancel()
    if not self.requested then return true end
    local ok, reason = pcall(function()
        if valid(self.photo) then self.photo:RequestExit() end
    end)
    if ok then self.requested, self.sawSession = nil, nil end
    return ok, reason
end

function Camera:close()
    local ok, result = self:cancel()
    if ok then self.enabled = false end
    local failures = {}
    if not ok then failures[#failures + 1] = tostring(result) end
    local cleared, why = self:releaseAdvance()
    if not cleared then failures[#failures + 1] = tostring(why) end
    local mouseCleared, mouseReason = self:releaseMouseLook()
    if not mouseCleared then failures[#failures + 1] = tostring(mouseReason) end
    if self.hasWrites then
        local restored, reason = pcall(function()
            self.settings:UnsetConsoleVariablesWithTag(self.tag)
            assert(not self.settings:HasConsoleVariablesWithTag(self.tag), "剧院的拍照参数尚未撤销")
            self.hasWrites = false
            print(("[PBZTheaterCamera] tag removed enable=%g\n"):format(read(self, ENABLE)))
        end)
        if not restored then failures[#failures + 1] = tostring(reason) end
    end
    return #failures == 0, table.concat(failures, "；")
end

return Camera
