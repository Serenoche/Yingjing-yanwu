-- Run with the staged checkpoint runtime on package.path.
local CombatSpawn = require("CombatSpawn")
local bossId = "BP_Monster_LeiDang_P2"
local abilityPath = "/PBZCombatAsset/ActorData/Mobs/050_LeiDang_P2/Ability/Abilities/GA_LeiDang_P2_Subtitles.GA_LeiDang_P2_Subtitles_C"

local function valid() return true end
local class = { IsValid = valid }
local lookups = 0
local utils = { IsValid = valid }
function utils:FindAbilityByClass(asc, expected)
    assert(expected == class)
    return { Handle = asc.id }
end

local library = { IsValid = valid }
function library:GetGameplayAbilityFromSpecHandle(asc, spec)
    assert(spec.Handle == asc.id)
    return asc.ability
end
function library:IsGameplayAbilityActive(ability) return ability.active end

local missingAsset = false
function StaticFindObject(path)
    lookups = lookups + 1
    if path == abilityPath then return not missingAsset and class or nil end
    if path == "/Script/SGameUtils.Default__AbilityUtils" then return utils end
    if path == "/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary" then return library end
    error("Unexpected lookup " .. path)
end
function LoadAsset(path)
    assert(path == abilityPath or path == abilityPath:gsub("_C$", ""))
end

local function actor(id, active, canActivate, className)
    local asc = {
        IsValid = valid, id = id, ability = { IsValid = valid, active = active },
        grants = 0, activations = 0, clears = 0,
    }
    function asc:K2_GiveAbility(expected, level, input)
        assert(expected == class and self.id < 0 and level == 1 and input == -1)
        self.id, self.grants = 20, self.grants + 1
        return { Handle = self.id }
    end
    function asc:TryActivateAbility(spec, remote)
        assert(spec.Handle == self.id and remote == false)
        self.activations = self.activations + 1
        self.ability.active = canActivate
        return canActivate
    end
    function asc:ClearAbility(spec)
        assert(spec.Handle == self.id)
        self.id, self.clears = -1, self.clears + 1
    end
    return {
        IsValid = valid,
        IsActorBeingDestroyed = function() return false end,
        GetClass = function()
            return { GetFName = function()
                return { ToString = function() return className or bossId .. "_C" end }
            end }
        end,
        AbilitySystemComponent = asc,
    }, asc
end

CombatSpawn.enableBossDialogue(nil, "BP_Monster_LionDancer")
assert(lookups == 0, "an unaudited boss must not load subtitle assets")
local wrong = actor(-1, false, true, "BP_Monster_LeiDang_C")
CombatSpawn.enableBossDialogue(wrong, bossId)
assert(lookups == 0, "a mismatched phase must not load subtitle assets")

local fresh, freshAsc = actor(-1, false, true)
CombatSpawn.enableBossDialogue(fresh, bossId)
CombatSpawn.enableBossDialogue(fresh, bossId)
assert(freshAsc.grants == 1 and freshAsc.activations == 1 and freshAsc.clears == 0)

local authored, authoredAsc = actor(3, true, true)
CombatSpawn.enableBossDialogue(authored, bossId)
assert(authoredAsc.grants == 0 and authoredAsc.activations == 0 and authoredAsc.clears == 0)

local inactive, inactiveAsc = actor(3, false, true)
CombatSpawn.enableBossDialogue(inactive, bossId)
assert(inactiveAsc.grants == 0 and inactiveAsc.activations == 1 and inactiveAsc.clears == 0)

local rejected, rejectedAsc = actor(-1, false, false)
CombatSpawn.enableBossDialogue(rejected, bossId)
assert(rejectedAsc.grants == 1 and rejectedAsc.activations == 1 and rejectedAsc.clears == 1)

local authoredRejected, authoredRejectedAsc = actor(3, false, false)
CombatSpawn.enableBossDialogue(authoredRejected, bossId)
assert(authoredRejectedAsc.grants == 0 and authoredRejectedAsc.activations == 1 and authoredRejectedAsc.clears == 0)

missingAsset = true
local missing, missingAsc = actor(-1, false, true)
CombatSpawn.enableBossDialogue(missing, bossId)
assert(missingAsc.grants == 0 and missingAsc.activations == 0 and missingAsc.clears == 0)
print("PASS boss dialogue reuses native abilities and removes only failed arena grants")
