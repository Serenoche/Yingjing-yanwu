local Theater = {}
Theater.__index = Theater

local function valid(object)
    return object and type(object.IsValid) == "function" and object:IsValid()
end

function Theater.new(kind, controller, pawn)
    return setmetatable({ kind = kind, controller = controller, pawn = pawn:GetAddress(),
        world = pawn:GetWorld():GetAddress(), photo = require("TheaterPhoto").new(controller),
        medicine = require("ChallengeMedicine").new(pawn, true), execution = false }, Theater)
end

function Theater:owns(controller, pawn)
    if not valid(controller) or not valid(self.controller) or not valid(pawn) then return false end
    local world = pawn:GetWorld()
    return valid(world) and world:GetAddress() == self.world and pawn:GetAddress() == self.pawn
        and controller:GetAddress() == self.controller:GetAddress()
end

function Theater:update(pawn, actors, gameTime, realTime)
    if self.kind ~= "boss" then
        if not self.combat then self.combat = require("TheaterCombat").new(pawn) end
        local ok, reason = self.combat:update(pawn, actors, gameTime)
        if ok == false then return false, reason end
    end
    self.medicine:update(pawn, realTime, self.controller)
    return true
end

function Theater:toggleExecution()
    if not self.combat then return false, "杂兵尚未就位" end
    local requested = not self.execution
    local ok, reason = self.combat:setExecution(requested)
    if ok then self.execution = requested end
    return ok, reason
end

function Theater:notify(message)
    self.keyNotice = message
    self.keyNoticeUntil = self.gameplay:GetRealTimeSeconds(self.controller) + 3
end

function Theater:draw(run, notice, snapshot)
    local state = self.photo:status()
    state.kind, state.notice = self.kind, notice
    state.move = run and run.theaterSelectedMove
    state.execution = run and run.theaterExecution or self.execution
    local combat = run and run.practice and run.practice.theaterCombat
    state.interactionHint = combat and combat.opener and combat.opener.hint
    if state.interactionHint then
        state.move = combat.special and combat.special.playing and "处决演出中" or run.practice.moveStatus
    end
    state.exactExecution = state.execution and combat and combat:hasExactExecution()
    if self.kind == "mob" and snapshot then
        state.pending = snapshot.trainingTarget
        state.count, state.limit = #snapshot.targets, snapshot.maxTargets
        for _, target in ipairs(snapshot.targets) do
            if target.id == snapshot.selectedId then state.target = target; break end
        end
    end
    require("PracticeHud").update(self.controller, { theater = state })
end

function Theater:close()
    if self.theaterTargetMenu then require("TitleHome").closeTheaterTarget(self) end
    local photoOk, photo, photoError = pcall(self.photo.close, self.photo)
    local combatOk, combat, combatError = true, true
    if self.combat then combatOk, combat, combatError = pcall(self.combat.close, self.combat) end
    if not self.hudReleased then
        pcall(require("PracticeHud").close)
        self.hudReleased = true
    end
    if not photoOk or photo == false then return false, photoOk and photoError or photo end
    if not combatOk or combat == false then return false, combatOk and combatError or combat end
    return true
end

return Theater
