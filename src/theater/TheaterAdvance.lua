local Scene = require("SceneArena")
local Advance = {}
Advance.__index = Advance

local HOLD_SECONDS, HOLD_RATE = .25, .1
local MAX_STALLED_FRAMES = 5
local function valid(value) return value and value:IsValid() end
local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end
local function finite(n) return type(n) == "number" and n > -math.huge and n < math.huge end

function Advance.new(controller)
    local ok, result = pcall(function()
        assert(valid(controller), "剧院推进控制器未就绪")
        local world = Scene.runtimeWorld(controller)
        local settings = valid(world) and world:K2_GetWorldSettings()
        local game = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        local system = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        assert(valid(settings) and valid(game) and valid(system), "剧院推进场地或帧时钟未就绪")
        return setmetatable({ controller = controller, world = world, settings = settings,
            game = game, system = system, armed = false }, Advance)
    end)
    if ok then return result end
    return nil, tostring(result)
end

function Advance:isOpen() return self.window ~= nil end

local function currentWorld(self)
    return valid(self.controller) and valid(self.settings) and same(Scene.runtimeWorld(self.controller), self.world)
end

-- Only touch the reflected PlayerState property. Leave the GameMode's pause-owner/delegate list intact.
local function clearPauser(self, previous)
    local ok, reason = pcall(function() self.settings.PauserPlayerState = nil end)
    local readback = self.settings.PauserPlayerState
    if not valid(readback) then return end
    assert(same(previous, readback), "暂停已由其他对象接管")
    assert(type(CreateInvalidObject) == "function", tostring(reason or "引擎未接受空暂停者"))
    local null = CreateInvalidObject()
    assert(not valid(null), "无法创建空对象引用")
    self.settings.PauserPlayerState = null
    assert(not valid(self.settings.PauserPlayerState), ok and "未能暂放拍照暂停" or tostring(reason))
end

local function finish(self, sameSession)
    local w = self.window
    if not w then return end
    w.closing = true
    if w.pauseOwned and sameSession and currentWorld(self) and valid(w.pauser) then
        local current = self.settings.PauserPlayerState
        if not valid(current) then
            self.settings.PauserPlayerState = w.pauser
            assert(same(self.settings.PauserPlayerState, w.pauser), "未能归还拍照暂停者")
            assert(self.game:IsGamePaused(self.controller), "世界尚未重新暂停")
        end
    end
    w.pauseOwned = false
    assert(w.setRate(nil))
    self.window = nil
end

local function open(self, kind, frame, real, game, setRate)
    assert(currentWorld(self) and self.game:IsGamePaused(self.controller), "当前拍照尚未持有世界暂停")
    local pauser = self.settings.PauserPlayerState
    assert(same(pauser, self.controller.PlayerState), "当前暂停者不属于本地玩家")
    assert(type(setRate) == "function", "拍照推进倍率尚未就绪")
    local w = { kind = kind, frame = frame, real = real, game = game, pauser = pauser, setRate = setRate,
        lastFrame = frame, lastGame = game, advanced = 0, repauses = 0, stalled = 0,
        sampleReal = real, sampleGame = game }
    self.window = w
    assert(setRate(kind == "step" and 1 or HOLD_RATE))
    assert(same(self.settings.PauserPlayerState, pauser), "暂停所有者已切换")
    w.pauseOwned = true
    clearPauser(self, pauser)
    assert(not self.game:IsGamePaused(self.controller), "世界仍被其他系统暂停")
    print(("[PBZTheaterAdvance] %s begin frame=%d game=%.6f\n"):format(kind, frame, game))
end

local function report(w, event, frame, real, game)
    local elapsed, dt = real - w.sampleReal, game - w.sampleGame
    print(("[PBZTheaterAdvance] %s %s frames=%d realDelta=%.4f gameDelta=%.6f measured=%.4f advancedSamples=%d repauses=%d stalled=%d\n")
        :format(w.kind, event, frame - w.frame, real - w.real, game - w.game,
            elapsed > 0 and dt / elapsed or 0, w.advanced, w.repauses, w.stalled))
    w.sampleReal, w.sampleGame = real, game
end

local function updateWindow(self, w, held, frame, real)
    if w.closing then finish(self, true); return end
    assert(currentWorld(self), "拍照推进场地已改变")
    local game = self.game:GetTimeSeconds(self.controller)
    assert(finite(game) and game >= w.lastGame and frame >= w.lastFrame, "拍照推进时钟已改变")
    local current = self.settings.PauserPlayerState
    if valid(current) and not same(current, w.pauser) then
        report(w, "foreign pauser", frame, real, game)
        error("暂停已由其他对象接管")
    end
    assert(same(self.controller.PlayerState, w.pauser), "拍照暂停者已离开本地玩家")
    local frames, dt = frame - w.lastFrame, game - w.lastGame
    local releasing = w.kind == "hold" and not held
    if frames == 0 and not releasing then return end
    if frames > 0 then
        if w.kind == "step" and frames ~= 1 then
            report(w, "missed pre-tick", frame, real, game)
            error("本次步进未确认单个世界帧")
        end
        w.lastFrame, w.lastGame = frame, game
        if valid(current) then w.repauses = w.repauses + 1 end
        if dt > 0 then w.advanced, w.stalled = w.advanced + 1, 0
        else w.stalled = w.stalled + frames end
    end
    if releasing or (w.kind == "step" and w.advanced > 0) then
        finish(self, true)
        self.armed, self.pressedAt = not held, nil
        report(w, "end", frame, real, game)
        return
    end
    if w.stalled >= MAX_STALLED_FRAMES then
        report(w, "clock stalled", frame, real, game)
        error("连续五帧世界时间未推进，已停止本次操作")
    end
    if frame == w.frame + 1 or real - w.sampleReal >= .5 then
        report(w, "sample", frame, real, game)
    end
    -- Native photo mode may pause again between two pre-ticks. It is still our
    -- local PlayerState; only release it for the next tick if this command is continuing.
    if valid(current) then
        clearPauser(self, w.pauser)
        assert(not self.game:IsGamePaused(self.controller), "世界仍被其他系统暂停")
    end
end

local function tick(self, held, stable, allow, setRate)
    if not stable or not allow then
        self.armed, self.pressedAt = false, nil
        finish(self, stable)
        return
    end
    assert(valid(self.controller), "拍照玩家控制器已失效")
    local frame = tonumber(self.system:GetFrameCount())
    local real = self.game:GetRealTimeSeconds(self.controller)
    assert(finite(frame) and finite(real), "拍照帧时钟无效")
    local w = self.window
    if w then
        updateWindow(self, w, held, frame, real)
        return
    end
    if not self.armed then self.armed = not held; return end
    local pressedAt = self.pressedAt
    if held and not pressedAt then self.pressedAt = real; return end
    if not pressedAt or (held and real - pressedAt < HOLD_SECONDS) then return end
    self.pressedAt = nil
    local game = self.game:GetTimeSeconds(self.controller)
    assert(finite(game), "拍照游戏时钟无效")
    open(self, held and "hold" or "step", frame, real, game, setRate)
end

-- stable must remain true while this same native photo session is displaying its actors,
-- even when we have temporarily released its pauser. allow can be revoked independently.
function Advance:update(held, stable, allow, setRate)
    if self.closed then return false, "剧院帧推进已关闭" end
    local ok, reason = pcall(tick, self, held, stable, allow, setRate)
    if ok then return true end
    self.armed, self.pressedAt = false, nil
    local restored, why = pcall(finish, self, stable)
    return false, tostring(reason) .. (restored and "" or "；还原中 " .. tostring(why))
end

function Advance:close(sameSession)
    local ok, reason = pcall(finish, self, sameSession == true)
    if ok then self.closed, self.armed, self.pressedAt = true, false, nil end
    return ok, reason
end

return Advance
