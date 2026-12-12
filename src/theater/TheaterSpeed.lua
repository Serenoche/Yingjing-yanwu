-- The native combat system writes WorldSettings.TimeDilation. UE multiplies
-- that factor and CinematicTimeDilation when calculating the world tick.
local Speed = {}
Speed.__index = Speed
local RATES = { 1, .5, .25, .1 }
local PHOTO_FREEZE = .0001
local PHOTO_ENTRY_TIMEOUT = 7
local function valid(object) return object and object:IsValid() end
local function near(a, b) return math.abs(a - b) < .00001 end
local function finite(x) return type(x) == "number" and x > -math.huge and x < math.huge end
local function optional(settings, key)
    local ok, value = pcall(function() return settings[key] end)
    if ok then return value end
end
local function factorText(value)
    return finite(value) and ("%.3f"):format(value) or "?"
end

function Speed.new(controller)
    local ok, result = pcall(function()
        assert(valid(controller), "玩家控制器已失效")
        local world = require("SceneArena").runtimeWorld(controller)
        assert(valid(world), "场地世界尚未就绪")
        local settings = world:K2_GetWorldSettings()
        assert(valid(settings) and finite(settings.CinematicTimeDilation), "无法读取场地演出倍率")
        local gameplay = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        assert(valid(gameplay), "世界时钟尚未就绪")
        return setmetatable({ controller = controller, settings = settings, gameplay = gameplay, index = 1 }, Speed)
    end)
    if ok then return result end
    return nil, tostring(result)
end

local function relinquish(self)
    self.original, self.applied, self.sample = nil, nil, nil
end

local function checkOwnership(self)
    if self.applied ~= nil and not near(self.settings.CinematicTimeDilation, self.applied) then
        local current = self.settings.CinematicTimeDilation
        relinquish(self)
        self.index = 1
        print(("[PBZTheaterSpeed] preserved external cinematic factor=%g\n"):format(current))
        return false
    end
    return true
end

local function restore(self)
    if self.applied ~= nil and valid(self.settings) and checkOwnership(self) then
        self.settings.CinematicTimeDilation = self.original
        assert(near(self.settings.CinematicTimeDilation, self.original), "未能还原场地演出倍率")
    end
    relinquish(self)
end

local function startSample(self)
    local ok, real, game = pcall(function()
        return self.gameplay:GetRealTimeSeconds(self.controller), self.gameplay:GetTimeSeconds(self.controller)
    end)
    if ok and finite(real) and finite(game) then
        self.sample = { real = real, game = game }
    else
        self.sample = nil
        print("[PBZTheaterSpeed] world clock sample unavailable\n")
    end
end

local function writeFactor(self, nextValue)
    assert(valid(self.settings) and valid(self.controller), "当前场地已离开")
    assert(checkOwnership(self), "场景已接管镜头演出速度")
    local allowed = optional(self.settings, "bAllowTimeDilation")
    assert(allowed ~= false and allowed ~= 0, "当前世界暂不允许调速")
    local original = self.original or self.settings.CinematicTimeDilation
    assert(finite(original) and original > 0, "场景当前无法调速")
    local low, high = optional(self.settings, "MinCinematicTimeDilation"), optional(self.settings, "MaxCinematicTimeDilation")
    assert((not finite(low) or nextValue >= low) and (not finite(high) or nextValue <= high),
        ("所选速度超出场景支持范围 [%s,%s]"):format(factorText(low), factorText(high)))
    local previous = self.applied
    self.original, self.applied = original, nextValue
    local wrote, result = pcall(function()
        self.settings.CinematicTimeDilation = nextValue
        return self.settings.CinematicTimeDilation
    end)
    if not wrote or not finite(result) or not near(result, nextValue) then
        local current = optional(self.settings, "CinematicTimeDilation")
        if finite(current) and not near(current, nextValue) then
            self.applied = previous
            if not previous then self.original = nil end
        end
        error("场地演出倍率回读不符")
    end
end

local function apply(self, index)
    assert(valid(self.settings) and valid(self.controller), "当前场地已离开")
    assert(checkOwnership(self), "场景已接管镜头演出速度")
    if index == 1 then restore(self)
    else writeFactor(self, (self.original or self.settings.CinematicTimeDilation) * RATES[index]) end
    self.index = index
    startSample(self)
    print(("[PBZTheaterSpeed] applied rate=%g cinematic=%g native=%s\n"):format(
        RATES[index], self.settings.CinematicTimeDilation, factorText(optional(self.settings, "TimeDilation"))))
end

function Speed:cycle()
    local ok, result = pcall(function()
        assert(not self.closed and not self.photo and not self.photoEntry, "请先退出拍照")
        apply(self, self.index % #RATES + 1)
        return self:status()
    end)
    return ok, tostring(result)
end

function Speed:status()
    return ("战斗速度 %g×"):format(RATES[self.index])
end

function Speed:isPhotoFreezePending()
    return self.photoEntry ~= nil
end

function Speed:beginPhotoFreeze(allowAdvance)
    local entry
    local ok, reason = pcall(function()
        assert(not self.closed and not self.photo and not self.photoEntry, "拍照转场已开始")
        local real, game = self.gameplay:GetRealTimeSeconds(self.controller), self.gameplay:GetTimeSeconds(self.controller)
        assert(finite(real) and finite(game), "无法读取转场时间")
        entry = { real = real, game = game, before = self.settings.CinematicTimeDilation,
            previousFactor = self.applied, allowAdvance = allowAdvance == true, cancelled = true }
        self.photoEntry = entry
        -- The native fade runs in real time. Keep world ticks available for
        -- proxy and camera preparation while practically stopping combat time.
        writeFactor(self, PHOTO_FREEZE)
        self.photoEntry.cancelled = false
        self.sample = nil
        print(("[PBZTheaterSpeed] photo freeze begin real=%.3f game=%.6f cinematic=%.6f\n")
            :format(real, game, self.settings.CinematicTimeDilation))
    end)
    if not ok and entry then
        local current = optional(self.settings, "CinematicTimeDilation")
        if finite(current) and finite(entry.before) and near(current, entry.before) then
            self.photoEntry = nil
        else
            self:cancelPhotoFreeze()
        end
    end
    return ok, reason
end

local function finishPhotoFreeze(self, nativePaused, outcome)
    local entry = self.photoEntry
    if nativePaused and entry.allowAdvance then
        -- Advance sessions keep this multiplier throughout the native camera.
        -- Native fade and UI time still use the real clock.
        self.advancePhoto = true
    elseif nativePaused or not entry.previousFactor or not valid(self.settings) then
        restore(self)
    elseif checkOwnership(self) then
        -- The prior value is already owned by the theater. Restore it even if
        -- the world stopped accepting new speed changes during the fade.
        self.settings.CinematicTimeDilation = entry.before
        assert(near(self.settings.CinematicTimeDilation, entry.before), "未能恢复转场前的场内速度")
        self.applied = entry.previousFactor
        startSample(self)
    end
    self.photoEntry, self.photo = nil, nativePaused
    local real = self.gameplay:GetRealTimeSeconds(self.controller) - entry.real
    local game = self.gameplay:GetTimeSeconds(self.controller) - entry.game
    print(("[PBZTheaterSpeed] photo freeze %s realDelta=%.3f gameDelta=%.6f\n"):format(outcome, real, game))
end

function Speed:isAdvancePhoto()
    return self.advancePhoto == true
end

function Speed:advanceFactor(rate)
    if rate == nil and (not self.advancePhoto or not valid(self.settings)) then return true end
    return pcall(function()
        assert(self.advancePhoto and (rate == nil or rate == 1 or rate == .1), "拍照推进尚未就绪")
        assert(self.applied ~= nil and checkOwnership(self), "场景已接管拍照倍率")
        local target = rate and self.original * rate or PHOTO_FREEZE
        if not near(self.applied, target) then writeFactor(self, target) end
        print(("[PBZTheaterSpeed] photo advance rate=%s cinematic=%g native=%s\n")
            :format(rate and tostring(rate) or "freeze", self.settings.CinematicTimeDilation,
                factorText(optional(self.settings, "TimeDilation"))))
    end)
end

function Speed:cancelPhotoFreeze()
    if not self.photoEntry then return true end
    self.photoEntry.cancelled = true
    return pcall(finishPhotoFreeze, self, false, "cancelled")
end

local function updatePhotoFreeze(self, photoActive)
    local entry = self.photoEntry
    if entry.cancelled then finishPhotoFreeze(self, false, "cancelled"); return end
    if not checkOwnership(self) then
        self.photoEntry = nil
        return "转场期间场景接管了时间倍率"
    end
    if photoActive then
        entry.sawPhoto = true
        if self.gameplay:IsGamePaused(self.controller) then
            finishPhotoFreeze(self, true, "handed off")
            return
        end
    elseif entry.sawPhoto then
        finishPhotoFreeze(self, false, "ended before pause")
        return
    end
    if self.gameplay:GetRealTimeSeconds(self.controller) - entry.real >= PHOTO_ENTRY_TIMEOUT then
        finishPhotoFreeze(self, false, "timed out")
        return "拍照转场超时，已恢复场内速度", true
    end
end

function Speed:update(photoActive)
    local ok, result, timedOut = pcall(function()
        if self.closed then return end
        if self.photoEntry then return updatePhotoFreeze(self, photoActive) end
        if photoActive and not self.photo then
            restore(self)
            self.photo = true
            return
        end
        if not photoActive and self.photo then
            self.photo, self.advancePhoto = false, nil
            if not checkOwnership(self) then return "退出拍照时场景接管了时间倍率" end
            if self.index ~= 1 then apply(self, self.index) else restore(self) end
        end
        if self.photo or (not self.applied and not self.sample) then return end
        assert(valid(self.settings) and valid(self.controller), "战斗调速场地已离开")
        if not checkOwnership(self) or not self.sample then return end
        if self.gameplay:IsGamePaused(self.controller) then startSample(self); return end
        local real = self.gameplay:GetRealTimeSeconds(self.controller) - self.sample.real
        if real < .75 then return end
        local game = self.gameplay:GetTimeSeconds(self.controller) - self.sample.game
        local native, replay = optional(self.settings, "TimeDilation"), optional(self.settings, "DemoPlayTimeDilation")
        local expected = finite(native) and finite(replay) and native * self.settings.CinematicTimeDilation * replay
        print(("[PBZTheaterSpeed] sample rate=%g real=%.3f game=%.3f measured=%.3f expectedNow=%s native=%s\n")
            :format(RATES[self.index], real, game, game / real, factorText(expected), factorText(native)))
        self.sample = nil
    end)
    return ok and not result, result, timedOut
end

function Speed:close()
    local ok, result = pcall(restore, self)
    if ok then self.closed, self.index, self.photoEntry, self.advancePhoto = true, 1, nil, nil end
    return ok, result
end

return Speed
