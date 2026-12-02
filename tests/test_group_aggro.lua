-- Run with the staged 2.1.0 Scripts directory on package.path.
local Engage = require("EncounterEngage")

local world = { IsValid = function() return true end, GetAddress = function() return 1 end }
local function actor(address)
    return {
        IsValid = function(self) return not self.retired end,
        IsActorBeingDestroyed = function(self) return self.retired == true end,
        GetAddress = function() return address end,
        GetWorld = function() return world end,
        attempts = 0,
    }
end

FName = function(name) return name end
local pawn = actor(2)
pawn.AbilitySystemComponent = { IsValid = function() return true end, GetGameplayTagCount = function() return 0 end }
pawn.AttributeSetBase = { IsValid = function() return true end, Health = { CurrentValue = 100 } }

-- Mock native observations and cooldowns. The real group coordinator must
-- preserve each outstanding native request when the living roster shrinks.
function Engage.read(member, target)
    assert(target == pawn)
    return {
        started = member.aggro, inCombat = member.aggro,
        hasTarget = member.aggro, playerThreatened = member.aggro,
    }
end

function Engage.start(member, target, request, now)
    assert(target == pawn)
    if now < (request.nextAt or 0) then return false, "cooldown" end
    request.nextAt = now + 1
    member.attempts = member.attempts + 1
    if member.waitingForAI then return false, "AI initializing" end
    member.aggro = true
    return true
end

local function openGroup()
    local source, peer = actor(3), actor(4)
    source.aggro, peer.waitingForAI = true, true
    local state, complete = Engage.linkGroup(pawn, {source, peer}, nil, 10, true, true)
    assert(state.triggered and not complete and peer.attempts == 1)
    return source, peer, state
end

local source, survivor, state = openGroup()
local complete
state, complete = Engage.linkGroup(pawn, {survivor}, state, 10.25, true, true)
assert(state.triggered and not complete and survivor.attempts == 1, "retirement must preserve the native retry cooldown")
survivor.waitingForAI = false
state, complete = Engage.linkGroup(pawn, {survivor}, state, 11, true, true)
assert(complete and survivor.aggro and survivor.attempts == 2, "the last survivor must inherit the accepted pull")
survivor.aggro = false
state, complete = Engage.linkGroup(pawn, {survivor}, state, 12, true, true)
assert(not state.triggered and not complete and survivor.attempts == 2, "the handoff must end when the survivor joins")

source, survivor = actor(3), actor(4)
local other = actor(5)
source.aggro, survivor.waitingForAI, other.waitingForAI = true, true, true
state = Engage.linkGroup(pawn, {source, survivor, other}, nil, 10, true, true)
state = Engage.linkGroup(pawn, {survivor, other}, state, 10.25, true, true)
survivor.waitingForAI, other.waitingForAI = false, false
state, complete = Engage.linkGroup(pawn, {survivor, other}, state, 11, true, true)
assert(complete and survivor.aggro and other.aggro, "source defeat must allow all pending peers to join")

source, survivor, state = openGroup()
source.aggro = false
state = Engage.linkGroup(pawn, {source, survivor}, state, 10.25, true, true)
assert(not state.triggered and survivor.attempts == 1, "native disengagement with the same roster must remain passive")
state = Engage.linkGroup(pawn, {survivor}, state, 11, true, true)
assert(not state.triggered and survivor.attempts == 1, "a later retirement cannot reuse the old source")

source, survivor, state = openGroup()
state = Engage.linkGroup(pawn, {survivor}, state, 15, true, true)
assert(not state.triggered and survivor.attempts == 1, "an expired source observation cannot authorize a pull")

source, survivor, state = openGroup()
state = Engage.linkGroup(pawn, {survivor}, state, 10.25, false, true)
state = Engage.linkGroup(pawn, {survivor}, state, 11, true, true)
assert(not state.triggered and survivor.attempts == 1, "pausing practice must discard the pending handoff")

source, survivor, state = openGroup()
other = actor(5)
state = Engage.linkGroup(pawn, {survivor, other}, state, 11, true, true)
assert(not state.triggered and survivor.attempts == 1 and other.attempts == 0,
    "a new group member must invalidate the previous pull")

local Challenge = require("Challenge")
source, survivor = actor(3), actor(4)
source.aggro, survivor.waitingForAI = true, true
local roster = {source, survivor}
local living = roster
local run = setmetatable({
    mode = "challenge", status = "combat", pawnAddress = pawn:GetAddress(),
    startedAt = 9, awake = true, boss = source, bosses = roster, entry = {}, scene = {},
    updateMenuOnly = function() end, updateTransition = function() end,
    difficulty = { update = function() return true end },
    observer = { read = function() return { engaged = true } end, livingGroup = function() return living end },
}, Challenge)
local clock = 10
local gameplay = { GetRealTimeSeconds = function() return clock end }
run:tick(gameplay, {}, pawn, clock)
assert(run.groupAggro.triggered and survivor.attempts == 1)
source.retired, living, clock = true, {survivor}, 10.25
run:tick(gameplay, {}, pawn, clock)
assert(run.groupAggro and run.groupAggro.triggered, "Challenge must retain the handoff with a single living member")
survivor.waitingForAI, clock = false, 11
run:tick(gameplay, {}, pawn, clock)
assert(survivor.aggro and not run.groupAggro and run.startedAt == 9 and not run.reloadAt,
    "Challenge must resume the last member and keep the original attempt")

print("PASS group aggro handoff, native cooldown, scope and practice pause")
