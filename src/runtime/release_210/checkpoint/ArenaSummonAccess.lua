-- Private arena weapon permissions and level scaling for native summons.
local SceneArena = require("SceneArena")
local Access, Session = {}, {}
Session.__index = Session

local PERMISSIONS = {
    { name = "CharacterState.Summon.SummonAvailable", label = "summon", description = "召唤区域许可" },
    { name = "CharacterState.NiTouChe.Available", label = "war wagon", description = "泥头车专用许可" },
}
local TAG_LIBRARY = "/Script/ProjectPBZ.Default__PBZAbilityBlueprintLibrary"
local GAME_LIBRARY = "/Script/ProjectPBZ.Default__PBZBlueprintFunctionLibrary"
local SUMMON_ASSET = "/SGameAI/Core/AIScript/GA_SummonPassive"
local PRE_FINISH = SUMMON_ASSET .. ".GA_SummonPassive_C:OnSummonSpawnPreFinish"
local NPC_CLASS = "/Game/RenewalContent/Prototypes/Character/BP_RenewalNPC.BP_RenewalNPC_C"
local UNLOADED_FLAGS = 0x08023600
local NON_INSTANCE_FLAGS = 0x00018030
local LEVELS_PER_CYCLE = 25 -- BP_RenewalNPC:Init Level
local PLAYER_SUMMONS = {
    GA_KuYeSiZhuChuan_Summon_Passive_C = true,
    GA_KuYeSiZhuChuan_Evolution_Summon_Passive_C = true,
    GA_CaoOuSiXian_Summon_Passive_C = true,
    GA_CaoOuSiXian_Evolution_Summon_Passive_C = true,
    GA_JianKeZhaoJiLing_Summon_Passive_C = true,
    GA_JianKeZhaoJiLing_Evolution_Summon_Passive_C = true,
    GA_XueSeLingDang_Summon_Passive_C = true,
    GA_XueSeLingDang_Evolution_Summon_Passive_C = true,
}
local levelHookInstalled, activeSession

local function address(object)
    return object and object:IsValid() and object:GetAddress() or nil
end

local function tagLibrary()
    local library = StaticFindObject(TAG_LIBRARY)
    assert(address(library), "原生召唤许可接口不可用")
    return library
end

function Session:applySummonLevel(context, spawnParam)
    local ability = context:get()
    if not address(ability) or ability:HasAnyFlags(NON_INSTANCE_FLAGS) then return end
    local className = ability:GetClass():GetFName():ToString()
    local pawn = ability:GetAvatarActorFromActorInfo()
    local guard = require("MeiGuHuOriginalEvents")
    local encounterSummon = guard.ownsArenaPawn(pawn)
    if not encounterSummon and (not PLAYER_SUMMONS[className] or address(pawn) ~= self.pawnAddress
        or self.privateGate(pawn) ~= true) then return end

    local summon = spawnParam:get()
    if not address(summon) or summon:HasAnyFlags(NON_INSTANCE_FLAGS) or summon:IsActorBeingDestroyed()
        or address(SceneArena.runtimeWorld(summon)) ~= self.world then return end
    guard.allowArenaPawn(summon)
    if encounterSummon then return end
    local npcClass = StaticFindObject(NPC_CLASS)
    assert(address(npcClass) and summon:IsA(npcClass), "原版召唤单位类型无法确认")
    local library = StaticFindObject(GAME_LIBRARY)
    assert(address(library), "原生轮回接口不可用")
    local cycle = library:GetGameCycle(pawn)
    assert(type(cycle) == "number" and cycle % 1 == 0 and cycle >= 0 and cycle <= 6, "玩家原生轮回无效")

    -- OnDeferedSpawn has just written weapon level plus the native global
    -- offset. FinishSpawning will initialize the attributes from this Level.
    local nativeLevel = summon.Level
    assert(type(nativeLevel) == "number" and nativeLevel >= 1 and nativeLevel < math.huge, "原版召唤等级无效")
    local level = nativeLevel + cycle * LEVELS_PER_CYCLE
    if level ~= nativeLevel then
        summon.Level = level
        assert(summon.Level == level, "演武召唤等级回读失败")
    end
    print(("[PBZTestArenaNative] Private arena summon level: playerCycle=%d; nativeLevel=%g; level=%g\n")
        :format(cycle, nativeLevel, level))
end

local function installLevelHook()
    local entry = StaticFindObject(PRE_FINISH)
    if not address(entry) then
        LoadAsset(SUMMON_ASSET .. ".GA_SummonPassive_C")
        entry = StaticFindObject(PRE_FINISH)
        if not address(entry) then
            LoadAsset(SUMMON_ASSET)
            entry = StaticFindObject(PRE_FINISH)
        end
    end
    assert(address(entry) and not entry:HasAnyFlags(UNLOADED_FLAGS), "原版召唤生成入口未就绪")
    -- UE4SS matches script hooks by name. One POST survives map changes and
    -- remains inert whenever the private arena has no active session.
    local first, last = RegisterHook(PRE_FINISH, function(context, spawnParam)
        local session = activeSession
        if not session or session.closed then return end
        local ok, failure = pcall(session.applySummonLevel, session, context, spawnParam)
        if not ok and not session.levelError then
            session.levelError = tostring(failure)
            print("[PBZTestArenaNative] 演武召唤等级：" .. session.levelError .. "\n")
        end
    end)
    assert(first and last, "演武召唤等级回调未安装")
    levelHookInstalled = true
end

function Access.new(pawn, world, privateGate)
    local permissions = {}
    for _, definition in ipairs(PERMISSIONS) do
        permissions[#permissions + 1] = { definition = definition, tag = { TagName = FName(definition.name) } }
    end
    return setmetatable({ pawn = pawn, pawnAddress = pawn:GetAddress(), world = world,
        privateGate = privateGate, permissions = permissions }, Session)
end

function Session:update(pawn)
    if self.closed or address(pawn) ~= self.pawnAddress then return end
    local entering = not levelHookInstalled or activeSession ~= self
    if entering and self.privateGate(pawn) ~= true then return end
    if not levelHookInstalled then
        local ok, failure = pcall(installLevelHook)
        if not ok and not self.hookError then
            self.hookError = tostring(failure)
            print("[PBZTestArenaNative] 演武召唤等级：" .. self.hookError .. "\n")
        end
    end
    if entering and levelHookInstalled then activeSession = self end
    local asc = pawn.AbilitySystemComponent
    local ascAddress = address(asc)
    if not ascAddress then return end
    if not self.awakeningError then
        local ok, err = pcall(function()
            if not self.awakening then
                self.awakening = require("HeiMoShangAwakening").new(pawn, self.privateGate)
            end
            self.awakening:update()
        end)
        if not ok then
            self.awakeningError = true
            if self.awakening then self.awakening:close() end
            print("[PBZTestArenaNative] 黑魔伤觉醒修正未启用 " .. tostring(err) .. "\n")
        end
    end
    for _, permission in ipairs(self.permissions) do
        if permission.ownedAsc ~= ascAddress then permission.ownedAsc = nil end
        if asc:GetGameplayTagCount(permission.tag) == 0 then
            -- A native grant needs no additional loose count. Recheck the
            -- private scope before granting a missing tag.
            if self.privateGate(pawn) ~= true then return end
            permission.ownedAsc = nil
            local definition = permission.definition
            assert(tagLibrary():AddLooseGameplayTag(pawn, permission.tag, false) == true,
                "无法补齐" .. definition.description)
            permission.ownedAsc = ascAddress
            assert(asc:GetGameplayTagCount(permission.tag) > 0, definition.description .. "回读失败")
            print(("[PBZTestArenaNative] Private arena %s permission granted\n"):format(definition.label))
        end
    end
end

function Session:close()
    self.closed = true
    if self.awakening then self.awakening:close() end
    if activeSession == self then activeSession = nil end
    local pawn = self.pawn
    for _, permission in ipairs(self.permissions) do
        if permission.ownedAsc and address(pawn) == self.pawnAddress
            and address(SceneArena.runtimeWorld(pawn)) == self.world then
            local asc = pawn.AbilitySystemComponent
            if address(asc) == permission.ownedAsc and asc:GetGameplayTagCount(permission.tag) > 0 then
                assert(tagLibrary():RemoveLooseGameplayTag(pawn, permission.tag, false) == true,
                    "无法撤回演武" .. permission.definition.description)
            end
        end
        permission.ownedAsc = nil
    end
    return true
end

return Access
