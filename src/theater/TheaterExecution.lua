-- Finishers owned by the boss skill must start with that skill. The native
-- timeline owns the prompt, the player's input and the transition to a pair.
local Execution = {}
local ROOT = "/PBZCombatAsset/ActorData/Mobs/"
local function opener(name, path, range, montages, hint)
    return { name = name, id = ROOT .. path .. "." .. path:match("[^/]+$") .. "_C",
        range = range, montages = montages, cooldown = 0, recoveryGap = .8, hint = hint }
end
-- These end-of-fight abilities normally have low-HP conditions in the AI
-- selection pool. Grant just the leaf ability, leaving health and free AI alone.
local OPENERS = {
    BP_Monster_GuiChai_Red_P2_C = opener("磷火意识 · 死亡处决",
        "075_GuiChai_Red_P2/Ability/GA_GuiChai_Red_P2_CA_04", 700,
        { "GuiChai_Red_P2_CriticalArt_01_Montage" }, "按提示闪避，再连按重击"),
    BP_Monster_PengMeng_Axe_C = opener("彭猛 · 击杀处决",
        "044_PengMeng/Ability/Axe/Abilities/CA/GA_PengMeng_Skill_BEd_Fail", 400,
        { "Hun_PengMeng_GEd_Fail_Montage" }, "按提示重击"),
    BP_Monster_GreatBladeMan_C = opener("毕峰 · 结束表演",
        "008_GreatBladeMan/Ability/Abilities/GA_GreatBladeMan_CA_01_Gex", 450,
        { "BladeMan_GEx_01_Miss_Montage", "BladeMan_GEx_01_Montage" }, "按提示重击"),
    BP_Monster_FemaleVessel_YuDing_C = opener("玉鼎 · 时停处决",
        "YuDing_00/Ability/Abilities/Grab/GA_YuDing_GEx_01_Execution", 600,
        { "YuDing_GEx_01_A_Montage", "YuDing_GEx_01_B_Montage", "YuDing_GEx_01_Miss_Montage" }, "红眼时完美闪避"),
}
-- ActorConfig also has pairs with no boss-initiated move. Keep these on
-- the mapped execution button, separate from the interactive openers.
local PAIRS = {
    BP_Monster_GuiChai_Yellow_MoDao_C = {
        folder = "060_GuiChai_Yellow/Ability/MoDao/Ability/",
        player = "GA_Hun_BEx_GuiChai_Yellow_MoDao_01", target = "GA_Hun_BEd_GuiChai_Yellow_MoDao_01",
    },
    BP_Monster_MoTian_C = {
        folder = "067_MoTian/Ability/ExE/",
        player = "GA_Hun_BEx_MoYuan", target = "GA_Hun_BEd_MoYuan",
    },
    BP_Monster_Zhuobi_C = {
        folder = "JiangJun/Ability/ZhuoBi/Abilities/",
        player = "GA_Hun_BEx_Common_ZhuoBi", target = "GA_Hun_BEd_Common_ZhuoBi",
    },
    BP_Monster_WuXuan_C = {
        folder = "JiangJun/Ability/ZhuoBi/Abilities/",
        player = "GA_Hun_BEx_Common_WuXuan", target = "GA_Hun_BEd_Common_WuXuan",
    },
}
local INPUT = "/PBZInput/InputActions/IA_Execution.IA_Execution"
local SUBSYSTEMS = "/Script/Engine.Default__SubsystemBlueprintLibrary"
local ENHANCED = "/Script/EnhancedInput.EnhancedInputLocalPlayerSubsystem"
local AI_STATES = "/Script/SGameAI.Default__SGameAIStateUtils"
local CLOSE_RANGE = 300 -- stock Execution.Volume.SmallSphere in GlobalConfig_Mechanic

local function valid(object) return object and object:IsValid() end
local function tagged(asc, name)
    return asc:GetGameplayTagCount({ TagName = FName(name) }) > 0
end
local function ability(folder, name)
    return require("CombatSpawn").class(ROOT .. folder .. name .. "." .. name .. "_C")
end

function Execution.resolve(actor)
    local name = actor:GetClass():GetFName():ToString()
    return OPENERS[name], PAIRS[name]
end

local function mappedName(key)
    -- Depending on UE4SS, a TArray element can be a wrapped FKey.
    if type(key.get) == "function" then key = key:get() end
    local name = key.KeyName
    if type(name) == "string" then return name end
    if name then return name:ToString() end
end

local function mappedKeys(controller)
    local action = StaticFindObject(INPUT)
    if not valid(action) then LoadAsset(INPUT); action = StaticFindObject(INPUT) end
    local input = StaticFindObject(SUBSYSTEMS):GetLocalPlayerSubsystem(controller, StaticFindObject(ENHANCED))
    local keys = {}
    if valid(input) and valid(action) then
        local mapped = input:QueryKeysMappedToAction(action)
        for index = 1, #mapped do
            local ok, name = pcall(mappedName, mapped[index])
            if ok and name and name ~= "None" and name ~= "" then keys[#keys + 1] = { KeyName = FName(name) } end
        end
    end
    return keys
end

local function isExecuting(entry)
    return StaticFindObject(AI_STATES):IsBeingExecute(entry.guard.pawn)
        or tagged(entry.guard.asc, "Ability.Executed")
end

function Execution.update(entry, now)
    if entry.finished then return end
    local label = entry.opener and entry.opener.name or entry.pair.target
    if isExecuting(entry) then
        if not entry.playing then print("[PBZTheater] " .. label .. " started\n") end
        entry.playing = true
    elseif entry.playing then
        entry.playing, entry.finished = false, true
        print("[PBZTheater] " .. label .. " finished\n")
    elseif entry.requested and now >= entry.requested + 1 then
        entry.requested = nil
        print("[PBZTheater] " .. label .. " activation not observed\n")
    end
end

function Execution.readInput(player, entry, controller, now)
    if entry.requested or not valid(controller) or not player:owns() or not entry.guard:owns() then return end
    local pawn, boss = player.pawn, entry.guard.pawn
    local controlled = controller:K2_GetPawn()
    if not valid(controlled) or controlled:GetAddress() ~= player.pawnAddress then return end
    if boss:IsActorBeingDestroyed() or not boss:IsAlive() then return end
    if not entry.keys then
        local ok, keys = pcall(mappedKeys, controller)
        -- IMC_Execution can be inactive while story bosses hide the normal prompt.
        if not ok or #keys == 0 then
            if not ok then print("[PBZTheater] Execution mapping unavailable: " .. tostring(keys) .. "\n") end
            keys = { { KeyName = FName("E") }, { KeyName = FName("Gamepad_FaceButton_Right") } }
        end
        entry.keys = keys
    end
    local pressed = false
    for _, key in ipairs(entry.keys) do
        if controller:WasInputKeyJustPressed(key) then pressed = true; break end
    end
    if not pressed then return end
    if boss:GetDistanceTo(pawn) > CLOSE_RANGE then return false, "靠近首领后按处决键" end
    if isExecuting(entry) or tagged(player.asc, "Ability.Action.Execution") then return end
    for _, asc in ipairs({ player.asc, entry.guard.asc }) do
        if not tagged(asc, "CharacterState.Space.Ground") or tagged(asc, "CharacterState.Dead") then return end
    end
    if tagged(entry.guard.asc, "CharacterState.Stand.Invulnerable") or tagged(entry.guard.asc, "CharacterState.Unselectable") then
        return false, "当前动作无法处决"
    end
    local pair = entry.pair
    local anim = { ExecutionAbility = ability(pair.folder, pair.player), ExecutedAbility = ability(pair.folder, pair.target) }
    local component = pawn:GetExecutionComponent()
    assert(valid(component) and valid(anim.ExecutionAbility) and valid(anim.ExecutedAbility), "首领处决资源尚未就绪")
    -- GA_ExactExecution supplies this struct, the live target, and a default
    -- StartTime of -1. The native pair owns motion warping, QTE and camera.
    local result = component:PlayExactExecution(anim, boss, -1.0)
    print(("[PBZTheater] PlayExactExecution %s -> %s result=%s\n"):format(pair.player, pair.target, tostring(result)))
    if result == false then return false, "当前动作无法处决" end
    entry.requested = now
    Execution.update(entry, now)
    return true
end

return Execution
