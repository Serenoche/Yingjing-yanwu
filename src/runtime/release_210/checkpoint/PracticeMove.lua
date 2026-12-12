local CombatSpawn = require("CombatSpawn")
local Move = { key = "F2" }
local Drill = {}
Drill.__index = Drill

local RETRY_DELAY, START_TIMEOUT = .5, 1.5
local PRACTICE_COOLDOWN, RECOVERY_GAP = 3, .25
local BLUEPRINT_COOLDOWN = "Cooldown_2_C711E94E40D3CE24089AD884023A69F9"
local PENDING = 0x08023600
local AI_LIBRARY = "/Script/SGameAI.Default__SGameAIFunctionLibrary"

local function valid(value)
    return value and type(value.IsValid) == "function" and value:IsValid() and not value:HasAnyFlags(PENDING)
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function required(path)
    local object = StaticFindObject(path)
    assert(valid(object), "练习招式接口未就绪 " .. path)
    return object
end

local function tag(name) return { TagName = FName(name) } end

function Move.available(mode, entry)
    return mode == "practice" and entry and entry.category == "duel" and #entry.stages == 1
        and #entry.stages[1].members == 1
end

local function assetPath(object)
    if not valid(object) then return end
    return object:GetFullName():match(" (/[^%s]+)$")
end

local function copyRow(row)
    local result = {}
    for key, value in pairs(row) do result[key] = value end
    return result
end

-- Read encounter flags on demand. An unavailable tag query gives no evidence
-- for either a required or an excluded tag.
local function bossTagReader(actor)
    local counts = {}
    return function(names, expected)
        local matched = true
        for _, name in ipairs(names or {}) do
            local count = counts[name]
            if count == nil then
                local ok, value = pcall(function()
                    return actor.AbilitySystemComponent:GetGameplayTagCount(tag(name))
                end)
                count = ok and type(value) == "number" and value >= 0 and value or false
                counts[name] = count
            end
            if count == false then
                matched = nil
            elseif (count > 0) ~= expected then
                return false
            end
        end
        return matched
    end
end

local function practiceLights(row, matchesTags)
    if not row.lightRules then return row end
    local result = copyRow(row)
    result.markers, result.lightHints = {}, {}
    local fixed, optional, unknown = {}, {}, {}
    for _, marker in ipairs(row.markers) do fixed[marker] = true end
    for _, rule in ipairs(row.lightRules) do
        local required = matchesTags(rule.requireTags, true)
        local allowed = matchesTags(rule.ignoreTags, false)
        if required ~= false and allowed ~= false then
            if required == nil or allowed == nil then
                unknown[rule.color] = true
            elseif rule.when then
                optional[#optional + 1] = rule
            else
                fixed[rule.color] = true
            end
        end
    end
    for color in pairs(unknown) do
        if not fixed[color] then fixed.unverifiedLight = true end
    end
    for marker in pairs(fixed) do result.markers[#result.markers + 1] = marker end
    table.sort(result.markers)
    local seenHints = {}
    for _, rule in ipairs(optional) do
        local key = rule.color .. ":" .. tostring(rule.unverified == true) .. ":" .. rule.when
        if not fixed[rule.color] and not seenHints[key] then
            result.lightHints[#result.lightHints + 1] = {
                color = rule.color, text = rule.when, en = rule.en, unverified = rule.unverified,
            }
            seenHints[key] = true
        end
    end
    return result
end

function Move.choices(actor)
    local result = { single = {}, combo = {} }
    if not valid(actor) or actor:IsActorBeingDestroyed() then return result end
    local ok, ai = pcall(CombatSpawn.ai, actor)
    if not ok or not valid(ai) then return result end
    local data = require("PracticeMoveData")
    local pool = assetPath(ai:GetAbilityPool())
    local strategy = assetPath(ai:GetStrategyConfig())
    local seen = {}
    local matchesTags = bossTagReader(actor)
    for _, rows in ipairs({ data.pools[pool] or {}, data.strategies[strategy] or {} }) do
        for _, index in ipairs(rows) do
            if not seen[index] then
                local row = practiceLights(data.moves[index], matchesTags)
                result[row.kind][#result[row.kind] + 1] = row
                seen[index] = true
            end
        end
    end
    for _, rows in pairs(result) do
        table.sort(rows, function(a, b) return a.name == b.name and a.id < b.id or a.name < b.name end)
        local first = 1
        while first <= #rows do
            local name, last = rows[first].name, first
            while rows[last + 1] and rows[last + 1].name == name do last = last + 1 end
            if last > first then
                for i = first, last do
                    local variant = copyRow(rows[i])
                    variant.name = ("%s · %d"):format(name, i - first + 1)
                    rows[i] = variant
                end
            end
            first = last + 1
        end
    end
    print(("[PBZPracticeMove] 读取原版招式 %s | %s，单招 %d，连招 %d\n")
        :format(tostring(pool), tostring(strategy), #result.single, #result.combo))
    return result
end

local function specId(spec)
    local handle = spec and spec.Handle
    return type(handle) == "number" and handle % 1 == 0 and handle >= 0 and handle or nil
end

local function copiedSocket(socket)
    local component = socket and socket.Component
    if not valid(component) or not socket.SocketName then return nil end
    return { Component = component, SocketName = FName(socket.SocketName:ToString()) }
end

local function ownerOf(socket)
    return socket and valid(socket.Component) and socket.Component:GetOwner() or nil
end

function Move.open(row, boss, pawn)
    assert(row and valid(boss) and valid(pawn) and same(boss:GetWorld(), pawn:GetWorld()), "练习招式首领或场地不符")
    local asc, targeting = boss.AbilitySystemComponent, boss:GetTargetingComponent()
    assert(valid(asc) and valid(targeting), "首领技能或锁定组件未就绪")
    local class = CombatSpawn.class(row.id)
    local utils = required("/Script/SGameUtils.Default__AbilityUtils")
    local drill = setmetatable({
        row = row, class = class, boss = boss, pawn = pawn, world = boss:GetWorld(), asc = asc, targeting = targeting,
        library = required("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary"),
        targetingUtils = required("/Script/SGameCombatSystem.Default__TargetingUtils"),
        combatTarget = tag("Targeting.Target.Combat"), action = tag("CharacterState.Action.Phase"),
        broken = tag("CharacterState.Stand.Break"),
        nextAttempt = 0, cooldownUntil = 0, cooldown = math.min(row.cooldown, PRACTICE_COOLDOWN),
        count = 0, montages = {},
    }, Drill)
    if row.tree then
        drill.aiLibrary = required(AI_LIBRARY)
        drill.treeTarget = tag("AI.BlackboardKey.Object.TargetActor")
    end
    for _, montage in ipairs(row.montages) do drill.montages[montage] = true end
    local id = specId(utils:FindAbilityByClass(asc, class))
    if id == nil then
        id = assert(specId(asc:K2_GiveAbility(class, 1, -1)), "未能登记首领原版技能")
        drill.ownedAbility = true
    end
    drill.spec = { Handle = id }
    return drill
end

function Drill:isCurrent()
    return valid(self.boss) and same(self.boss:GetWorld(), self.world)
        and same(self.boss.AbilitySystemComponent, self.asc) and not self.boss:IsActorBeingDestroyed()
end

function Drill:currentLock()
    local socket = {}
    self.targeting:GetLockTarget(socket)
    return copiedSocket(socket)
end

function Drill:restoreLock(previous)
    if valid(ownerOf(previous)) then self.targeting:SetLockTarget(previous)
    else self.targeting:StopLockTarget() end
end

function Drill:lockPlayer()
    local previous = self:currentLock()
    if same(ownerOf(previous), self.pawn) then return true end
    local output = {}
    local found = self.targetingUtils:GetPrimaryTargetingData(self.pawn, self.combatTarget, output)
    local socket = found == true and copiedSocket(output) or nil
    if not socket and valid(self.pawn.Mesh) then
        socket = { Component = self.pawn.Mesh, SocketName = FName("None") }
    end
    if not same(ownerOf(socket), self.pawn) then return false end
    local applied = self.targeting:SetLockTarget(socket) == true
    if same(ownerOf(self:currentLock()), self.pawn) then
        if not self.ownsLock then self.previousLock = previous end
        self.ownsLock = true
        return true
    end
    if applied then self:restoreLock(previous) end
    return false
end

function Drill:prepareBehaviorTarget()
    if not self.aiLibrary then return true end
    local controller = self.boss:GetController()
    local blackboard = valid(controller) and controller.Blackboard
    if not valid(blackboard) or (self.blackboard and not same(blackboard, self.blackboard)) then return false end
    local previous = self.aiLibrary:GetValueAsObjectByTag(blackboard, self.treeTarget)
    if same(previous, self.pawn) then return true end
    if not self.blackboard then
        self.blackboard, self.previousBehaviorTarget = blackboard, valid(previous) and previous or nil
    end
    self.aiLibrary:SetValueAsObjectByTag(blackboard, self.treeTarget, self.pawn)
    return same(self.aiLibrary:GetValueAsObjectByTag(blackboard, self.treeTarget), self.pawn)
end

local function instancesOnSpec(self, primary)
    local abilities = self.asc.ActivatableAbilities
    local items = abilities and abilities.Items
    if not items then return false, primary end
    local index = self.specIndex
    if not index or index > #items or items[index].Handle.Handle ~= self.spec.Handle then
        index = nil
        for i = 1, #items do
            if items[i].Handle.Handle == self.spec.Handle then index = i; break end
        end
        self.specIndex = index
    end
    if not index then return false, primary end
    local spec = items[index]
    for _, instances in ipairs({ spec.NonReplicatedInstances, spec.ReplicatedInstances }) do
        for i = 1, #instances do
            local instance = instances[i]
            if valid(instance) and not instance:HasAnyFlags(0x30) then
                if self.library:IsGameplayAbilityActive(instance) then return true, instance end
                primary = primary or instance
            end
        end
    end
    return (spec.ActiveCount or 0) > 0, primary
end

-- Per-execution abilities may return their class default from GetGameplayAbilityFromSpecHandle.
-- The spec's instance arrays and ActiveCount also cover startup before the first montage.
function Drill:castState()
    local primary = self.library:GetGameplayAbilityFromSpecHandle(self.asc, self.spec, {})
    if valid(primary) and not primary:HasAnyFlags(0x30) then
        if self.library:IsGameplayAbilityActive(primary) then return true, primary end
    else primary = nil end
    if not self.noSpecInspection then
        local ok, active, instance = pcall(instancesOnSpec, self, primary)
        if ok then return active, instance end
        self.noSpecInspection = true
        print("[PBZPracticeMove] 仅按技能实例与动作跟踪出招 " .. self.row.id .. " " .. tostring(active) .. "\n")
    end
    return false, primary
end

local function cooldownField(instance, tree)
    if tree then return instance, "Cooldown" end
    return instance["Cooldown Data"], BLUEPRINT_COOLDOWN
end

function Drill:restoreCooldown()
    local edit = self.cooldownEdit
    self.cooldownEdit = nil
    if not edit then return end
    local ok, why = pcall(function()
        if valid(edit.instance) then
            local field, key = cooldownField(edit.instance, self.row.tree)
            if field and field[key] == self.cooldown then
                field[key] = edit.original
                local restored, name = cooldownField(edit.instance, self.row.tree)
                assert(restored[name] == edit.original, "技能实例冷却回读不符")
            end
        end
    end)
    if not ok then print("[PBZPracticeMove] 恢复本场招式冷却失败 " .. self.row.id .. " " .. tostring(why) .. "\n") end
end

function Drill:prepareCooldown(instance)
    if self.nativeCooldownOnly or self.row.cooldown <= self.cooldown or not valid(instance)
        or instance:HasAnyFlags(0x30) then return end
    if self.cooldownEdit and same(self.cooldownEdit.instance, instance) then return end
    local ok, why = pcall(function()
        local outer = instance:GetOuter()
        if not same(instance:GetClass(), self.class) or not (same(outer, self.boss) or same(outer, self.asc)) then return end
        self:restoreCooldown()
        local field, key = cooldownField(instance, self.row.tree)
        assert(field and field[key] == self.row.cooldown, "实例与原版招式配置不同")
        self.cooldownEdit = { instance = instance, original = field[key] }
        field[key] = self.cooldown
        local readback, name = cooldownField(instance, self.row.tree)
        assert(readback[name] == self.cooldown, "本场首领的招式冷却未生效")
    end)
    if not ok then
        self:restoreCooldown()
        self.nativeCooldownOnly = true
        print("[PBZPracticeMove] 保留首领原生冷却 " .. self.row.id .. " " .. tostring(why) .. "\n")
    elseif self.cooldownEdit and not self.loggedCooldown then
        self.loggedCooldown = true
        print(("[PBZPracticeMove] 已应用本场技能冷却 %.1f → %.1f 秒 %s\n"):format(self.row.cooldown, self.cooldown, self.row.id))
    end
end

function Drill:stopApproach()
    if valid(self.approachController) and valid(self.boss) and same(self.boss:GetController(), self.approachController) then
        local ok, why = pcall(function() self.approachController:StopMovement() end)
        if not ok then print("[PBZPracticeMove] 结束靠近玩家时 " .. tostring(why) .. "\n") end
    end
    self.approachController, self.approachRetry = nil, nil
end

function Drill:approach(now)
    if not self.noNavigation and now >= (self.approachRetry or 0) then
        self.approachRetry = now + 1
        local ok, why = pcall(function()
            local controller = self.boss:GetController()
            if valid(controller) and not self.approachController then
                -- MoveToActor follows its target; the shorter radius leaves room for path tolerances.
                local result = controller:MoveToActor(self.pawn, self.row.range * .8, false, true, true, nil, true)
                if result == 2 then self.approachController = controller end -- EPathFollowingRequestResult::RequestSuccessful
            elseif not valid(self.approachController) or self.approachController:GetMoveStatus() == 0 then
                self.approachController = nil -- The path finished outside of the skill radius.
            end
        end)
        if not ok then
            self.noNavigation = true
            print("[PBZPracticeMove] 首领需玩家进入出招距离 " .. self.row.id .. " " .. tostring(why) .. "\n")
        end
    end
    return self.approachController and "正在靠近玩家" or "靠近首领后出招"
end

function Drill:update(now, running)
    if self.finished then self:close(); return "演出完成", false end
    if self.closed or not self:isCurrent() or not valid(self.targeting)
        or not valid(self.pawn) or not same(self.pawn:GetWorld(), self.world) or not self.boss:IsAlive() then
        return "等待首领就位", false
    end
    local active, instance = self:castState()
    if running then self:prepareCooldown(instance) end
    local montage = self.boss:GetCurrentMontage()
    local playing = valid(montage) and self.montages[montage:GetFName():ToString()]
    local action = self.asc:GetGameplayTagCount(self.action) > 0

    if self.requestedAt then
        local executing = active or playing or ((self.observed or self.row.tree) and action)
        if executing and not self.observed then
            self.observed, self.count = true, self.count + 1
            self.loggedWait = nil
            if not self.row.cooldownOnEnd then self.cooldownUntil = self.requestedAt + self.cooldown end
            print(("[PBZPracticeMove] %s 开始 #%d 游戏时间 %.2f\n"):format(self.row.name, self.count, now))
        end
        if executing then return "正在出招", true end
        if not self.observed and now < self.requestedAt + START_TIMEOUT then return "等待出招确认", true end
        self.requestedAt = nil
        if self.observed then
            if self.row.theaterOnce then
                self.finished = true
                self:close()
                print(("[PBZTheater] %s 收招 游戏时间 %.2f\n"):format(self.row.name, now))
                return "演出完成", false
            end
            if self.row.cooldownOnEnd then self.cooldownUntil = now + self.cooldown end
            self.nextAttempt = self.cooldownUntil > now and self.cooldownUntil or now + (self.row.recoveryGap or RECOVERY_GAP)
            self.waitStatus = "等待出招"
            print(("[PBZPracticeMove] %s 收招 #%d 游戏时间 %.2f\n"):format(self.row.name, self.count, now))
        else
            self.nextAttempt, self.waitStatus = now + RETRY_DELAY, "正在重试招式"
            if self.loggedWait ~= self.waitStatus then
                self.loggedWait = self.waitStatus
                print(("[PBZPracticeMove] 未观察到执行，%.1f 秒后重试 %s 游戏时间 %.2f\n"):format(RETRY_DELAY, self.row.id, now))
            end
        end
    end

    if not running then
        self:stopApproach()
        if active or playing then return "等待收招", true end
        return "已暂停", false
    end
    if active or playing or action or self.asc:GetGameplayTagCount(self.broken) > 0 then
        self:stopApproach()
        return "等待收招"
    end
    if self.boss:GetDistanceTo(self.pawn) > self.row.range then return self:approach(now) end
    self:stopApproach()
    if now < self.cooldownUntil then return "冷却中" end
    if now < self.nextAttempt then return self.waitStatus or "等待出招" end

    self.nextAttempt = now + RETRY_DELAY
    if not self:lockPlayer() or not self:prepareBehaviorTarget() then
        self.waitStatus = "等待锁定玩家"
    elseif self.asc:TryActivateAbility(self.spec, false) ~= true then
        self.waitStatus = "等待首领可出招"
    else
        self.requestedAt, self.observed = now, false
        self.waitStatus = nil
        return "正在出招", true
    end
    if self.loggedWait ~= self.waitStatus then
        self.loggedWait = self.waitStatus
        print(("[PBZPracticeMove] %s %s 游戏时间 %.2f\n"):format(self.waitStatus, self.row.id, now))
    end
    return self.waitStatus
end

function Drill:close()
    if self.closed then return end
    self:stopApproach()
    self:restoreCooldown()
    if self:isCurrent() then
        if valid(self.blackboard) and same(self.aiLibrary:GetValueAsObjectByTag(self.blackboard, self.treeTarget), self.pawn) then
            local previous = valid(self.previousBehaviorTarget) and self.previousBehaviorTarget or nil
            self.aiLibrary:SetValueAsObjectByTag(self.blackboard, self.treeTarget, previous)
        end
        self.blackboard = nil
        if self.ownsLock and valid(self.targeting) and same(ownerOf(self:currentLock()), self.pawn) then
            self:restoreLock(self.previousLock)
        end
        self.ownsLock = nil
        if self.ownedAbility then self.asc:ClearAbility(self.spec); self.ownedAbility = nil end
    end
    self.closed = true
end

return Move
