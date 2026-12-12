-- The two CommonUI action tables map CameraBack to P. Acquire before the F7
-- overlay builds its bindings and restore the keyboard rows on exit.
local Input = {}
Input.__index = Input

local TABLES = {
    "/Game/PBZContent/DataTable/UI/DT_PBZUniversalActions.DT_PBZUniversalActions",
    "/Game/PBZContent/DataTable/UI/DT_UniversalActions.DT_UniversalActions",
}
local active

local function valid(object)
    return object ~= nil and object:IsValid()
end

local function keyboardKey(asset)
    -- UE4SS 4.0.0 FindRow accepts a Lua string and returns a live struct.
    local row = assert(asset:FindRow("CameraBack"), "未找到相机返回键 CameraBack")
    return row.KeyboardInputTypeInfo.Key
end

local function keyName(asset)
    local name = keyboardKey(asset).KeyName:ToString()
    assert(type(name) == "string" and name ~= "", "无法读取相机返回键")
    return name
end

local function writeKey(asset, name)
    keyboardKey(asset).KeyName = FName(name)
    assert(keyName(asset) == name, "相机返回键回读不符 " .. name)
end

local function held(self, key)
    if self.closed or self.restorePending then return false end
    -- CommonUI can consume the key before gameplay input receives it.
    local uiOk, uiDown = pcall(function()
        if valid(self.router) then return self.router:IsUIKeyHeld(key) end
    end)
    if uiOk and uiDown == true then return true, nil, "ui" end
    local gameOk, gameDown = pcall(function()
        if valid(self.controller) then return self.controller:IsInputKeyDown(key) end
    end)
    if gameOk and type(gameDown) == "boolean" then return gameDown, nil, "controller" end
    if uiOk and type(uiDown) == "boolean" then return uiDown end
    return false, "相机界面暂时无法读取按键"
end

function Input:close()
    if self.closed then return true end
    local failures = {}
    for _, binding in ipairs(self.bindings) do
        if binding.owned then
            local ok, reason = pcall(function()
                -- A reloaded table or an external reassignment no longer
                -- contains our override.
                if valid(binding.asset) and keyName(binding.asset) == "Escape" then
                    writeKey(binding.asset, binding.previous)
                end
                binding.owned = false
            end)
            if not ok then failures[#failures + 1] = tostring(reason) end
        end
    end
    if #failures > 0 then
        self.restorePending = true
        return false, table.concat(failures, "；")
    end
    self.closed = true
    if active == self then active = nil end
    return true
end

function Input.new(controller)
    if active then
        if not active.restorePending then return nil, "剧院已接管相机返回键" end
        local restored, failure = active:close()
        if not restored then return nil, failure, active end
    end
    local input = setmetatable({ controller = controller, bindings = {} }, Input)
    local ok, errorText = pcall(function()
        assert(valid(controller), "相机输入控制器尚未就绪")
        local library = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
        local class = StaticFindObject("/Script/ProjectPBZ.PBZUIActionRouterBase")
        assert(valid(library) and valid(class), "缺少拍照界面输入路由")
        input.router = library:GetLocalPlayerSubsystem(controller, class)
        assert(valid(input.router), "未能取得拍照界面输入路由")
        input.p = { KeyName = FName("P") }
        input.escape = { KeyName = FName("Escape") }
        local _, keyError = held(input, input.p)
        assert(not keyError, keyError)
        for _, path in ipairs(TABLES) do
            local asset = StaticFindObject(path)
            if not valid(asset) then LoadAsset(path); asset = StaticFindObject(path) end
            assert(valid(asset), "未能载入输入表 " .. path)
            input.bindings[#input.bindings + 1] = { asset = asset, previous = keyName(asset) }
        end
        for _, binding in ipairs(input.bindings) do
            if binding.previous ~= "Escape" then
                binding.owned = true
                writeKey(binding.asset, "Escape")
            end
        end
    end)
    if not ok then
        local restored, failure = input:close()
        if not restored then
            active = input
            return nil, tostring(errorText) .. "；恢复中 " .. tostring(failure), input
        end
        return nil, tostring(errorText)
    end
    active = input
    return input
end

function Input:held()
    if self.closed or self.restorePending then return false end
    local down, failure, source = held(self, self.p)
    if failure then return false, failure end
    if down then
        self.pressSeen = true
    else
        -- A quick tap can begin and end between two engine ticks. The native
        -- event can remain visible during pause; consume it only once.
        local ok, pressed = pcall(function()
            return valid(self.controller) and self.controller:WasInputKeyJustPressed(self.p)
        end)
        if ok and pressed == true and not self.pressSeen then down, source = true, "justPressed" end
        self.pressSeen = ok and pressed == true
    end
    if down ~= (self.pDown == true) then
        print("[PBZTheaterInput] P " .. (down and ("down source=" .. source) or "up") .. "\n")
    end
    self.pDown = down
    return down
end

function Input:exitHeld()
    return held(self, self.escape)
end

return Input
