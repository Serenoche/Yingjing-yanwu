local closed = require("ClosedArena")
local anchor = { X = -192742.284, Y = -113848.174, Z = 4500046.15 }
local liveWorld = { IsValid = function() return true end, GetAddress = function() return 11 end }
local otherWorld = { IsValid = function() return true end, GetAddress = function() return 12 end }
local invalidWorld = {
    IsValid = function() return false end,
    GetAddress = function() error("invalid world was accessed") end,
}

local function volume(world, canMutate)
    return {
        enabled = true,
        IsValid = function() return true end,
        GetWorld = function() return world end,
        GetFName = function()
            assert(canMutate, "actor outside the active world was inspected")
            return { ToString = function() return "BP_AISpawnerTriggerVolume_C_UAID_E89C25A75120D0DD02_1115775492" end }
        end,
        IsEnabled = function(self) return self.enabled end,
        SetEnabled = function(self, enabled) self.enabled = enabled end,
    }
end

local validVolume = volume(liveWorld, true)
function FindAllOf(class)
    if class == "BP_AISpawnerTriggerVolume_C" then
        return { volume(nil), volume(invalidWorld), volume(otherWorld), validVolume }
    end
    return {}
end

function StaticFindObject(path)
    assert(path == "/Script/Engine.Default__KismetSystemLibrary", path)
    return {
        IsValid = function() return true end,
        LineTraceSingle = function(_, _, _, _, _, _, _, _, hit)
            hit.ImpactPoint, hit.ImpactNormal = { Z = anchor.Z - 100 }, { Z = 1 }
            return true
        end,
    }
end

local pawn = { GetAddress = function() return 55 end, K2_GetActorLocation = function() return anchor end }
assert(closed.update(pawn, nil, liveWorld:GetAddress(), 0, nil, true))
assert(validVolume.enabled == false)
closed.reset()
assert(validVolume.enabled == true)
