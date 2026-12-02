local SUMMON = "CharacterState.Summon.SummonAvailable"
local WAGON = "CharacterState.NiTouChe.Available"
local world = { IsValid = function() return true end, GetAddress = function() return 7 end }
local inside = false
local hooks = 0
local failAdd, failRemove
local grants, removals = {}, {}

package.loaded.SceneArena = { runtimeWorld = function(pawn) return pawn.world end }
local function actor(id)
    return {
        IsValid = function() return true end,
        GetAddress = function() return id end,
    }
end

local function abilityComponent(id, counts)
    local asc = actor(id)
    asc.counts = counts or {}
    asc.GetGameplayTagCount = function(self, tag) return self.counts[tag.TagName] or 0 end
    return asc
end

local library = actor(10)
function library:AddLooseGameplayTag(pawn, tag, replicated)
    assert(inside and replicated == false)
    local name = tag.TagName
    if failAdd == name then return false end
    local asc = pawn.AbilitySystemComponent
    asc.counts[name] = asc:GetGameplayTagCount(tag) + 1
    grants[name] = (grants[name] or 0) + 1
    return true
end

function library:RemoveLooseGameplayTag(pawn, tag, replicated)
    assert(replicated == false)
    local name = tag.TagName
    if failRemove == name then return false end
    local asc = pawn.AbilitySystemComponent
    asc.counts[name] = asc:GetGameplayTagCount(tag) - 1
    removals[name] = (removals[name] or 0) + 1
    return true
end

local entry = actor(11)
entry.HasAnyFlags = function() return false end
function StaticFindObject(path)
    if path:find("PBZAbilityBlueprintLibrary", 1, true) then return library end
    assert(path:find("OnSummonSpawnPreFinish", 1, true))
    return entry
end
function RegisterHook()
    hooks = hooks + 1
    return 1, 2
end
function FName(value) return value end

local pawn = actor(20)
pawn.world = world
local asc = abilityComponent(21, { [SUMMON] = 1 })
pawn.AbilitySystemComponent = asc
local Access = require("ArenaSummonAccess")
local function session()
    return Access.new(pawn, 7, function(candidate) return inside and candidate == pawn end)
end

local access = session()
access:update(pawn)
assert(not next(grants) and hooks == 0)
inside = true
access:update(actor(22))
assert(not next(grants) and hooks == 0)
access:update(pawn)
access:update(pawn)
assert(hooks == 1 and grants[WAGON] == 1 and grants[SUMMON] == nil)
inside = false
assert(access:close())
assert(asc.counts[SUMMON] == 1 and asc.counts[WAGON] == 0 and removals[SUMMON] == nil)

inside = true
asc.counts[SUMMON] = 0
access = session()
failAdd = WAGON
assert(not pcall(access.update, access, pawn))
assert(asc.counts[SUMMON] == 1 and asc.counts[WAGON] == 0)
failAdd = nil
access:update(pawn)
assert(asc.counts[SUMMON] == 1 and asc.counts[WAGON] == 1)
asc.counts[WAGON] = 0
inside = false
access:update(pawn)
assert(asc.counts[WAGON] == 0)
inside = true
access:update(pawn)
assert(asc.counts[WAGON] == 1)

failRemove = WAGON
assert(not pcall(access.close, access))
assert(asc.counts[SUMMON] == 0 and asc.counts[WAGON] == 1)
failRemove = nil
assert(access:close())
assert(asc.counts[SUMMON] == 0 and asc.counts[WAGON] == 0)

access = session()
access:update(pawn)
local replacement = abilityComponent(23, { [WAGON] = 1 })
pawn.AbilitySystemComponent = replacement
access:update(pawn)
assert(replacement.counts[SUMMON] == 1 and replacement.counts[WAGON] == 1)
assert(access:close())
assert(replacement.counts[SUMMON] == 0 and replacement.counts[WAGON] == 1)
assert(hooks == 1)
print("PASS wagon permission scope, native grants, retry, ASC replacement and cleanup")
