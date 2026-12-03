-- Exercise the engine-facing admission callbacks at one unchanged game time.
local Permission = require("DreamPalaceAttackPermission")
local serial, gameplayThread = 0, true
local function object()
    serial = serial + 1
    local id = serial
    return {
        IsValid = function(self) return not self.invalid end,
        GetAddress = function() return id end,
        HasAnyFlags = function() return false end,
        IsActorBeingDestroyed = function(self) return self.destroying == true end,
    }
end
local function ref(value)
    return {get=function() return value end, set=function(_, new) value=new end}
end
local world, player = object(), object()
local currentPlayer = player
function player:GetWorld() return world end
function IsInGameThread() return gameplayThread end
function FName(text) return text end

local game, abilities, targeting = object(), object(), object()
function game:GetPlayerPawn() return currentPlayer end
function game:GetTimeSeconds() return 12 end
function abilities:GetAbilitySystemComponent(actor) return actor.AbilitySystemComponent end
function targeting:GetTargetActor(controller, out)
    out.Target = controller.target
    return out.Target ~= nil
end
local libraries = {
    ["/Script/Engine.Default__GameplayStatics"]=game,
    ["/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary"]=abilities,
    ["/Script/SGameAI.Default__SGameAIFunctionLibrary"]=targeting,
}
local hooks, functions, failHook = {}, {}, nil
function StaticFindObject(path)
    if libraries[path] then return libraries[path] end
    functions[path] = functions[path] or object()
    return functions[path]
end
function LoadAsset() end
function RegisterHook(path, callback)
    assert(not hooks[path])
    if path == failHook then error("simulated registration failure") end
    hooks[path] = callback
    return 13, 14
end
function UnregisterHook(path, pre, post)
    assert(hooks[path] and pre == 13 and post == 14)
    hooks[path] = nil
end
local function group()
    local meta = object()
    meta.pawns = {}
    function meta:GetLeaderAIController() return self.leader end
    function meta:GetMemberPawns() return self.pawns end
    return meta
end
local function enemy(meta)
    local actor, controller, asc = object(), object(), object()
    actor.world, actor.controller, actor.AbilitySystemComponent = world, controller, asc
    asc.tags = {["AI.State.Combat"]=true}
    function asc:HasMatchingGameplayTag(tag) return self.tags[tag.TagName] == true end
    function asc:GetGameplayTagCount(tag) return self.tags[tag.TagName] and 1 or 0 end
    function actor:GetController() return self.controller end
    function actor:GetWorld() return self.world end
    controller.target, controller.pawn, controller.meta = player, actor, meta
    function controller:K2_GetPawn() return self.pawn end
    function controller:GetMetaAI() return self.meta end
    if meta then
        table.insert(meta.pawns, actor)
        meta.leader = meta.leader or controller
    end
    return actor
end
local function callback(suffix)
    for path, fn in pairs(hooks) do
        if path:sub(-#suffix) == suffix then return fn end
    end
    error("Missing admission gate " .. suffix)
end

local meta, otherMeta = group(), group()
local actors, members = {}, {}
for i=1,5 do
    actors[i] = enemy(meta)
    members[i] = {id="unit-"..i, regularMob=i%2==1}
end
local outsider = enemy(otherMeta)
local run = assert(Permission.start(player, actors, members, 9))
assert(next(hooks) == nil)
assert(run:step(12,false) and next(hooks) == nil)
assert(run:step(12, true))
local isLeader = callback("Condition_IsLeaderAI_C:EvaluateCondition")
local decorator = callback("BTDecorator_IsLeaderAI_C:PerformConditionCheckAI")
local hasToken = callback("Condition_HasAttackToken_C:EvaluateCondition")
local request = callback("BP_MetaAIController_C:RequestToken")
local has = callback("BP_MetaAIController_C:HasToken")
local function leader(actor)
    return isLeader(ref(object()), ref(actor:GetController()))
end
local function token(fn, groupObject, actor, initial)
    local out = ref(initial)
    fn(ref(groupObject), ref(actor:GetController()), ref(1), out)
    return out:get()
end

-- All five requests arrive before anyone starts a montage. Repeat without
-- advancing the clock or issuing a single release/leader-change notification.
for round=1,2 do
    for _, actor in ipairs(actors) do
        assert(leader(actor) == true)
        assert(decorator(ref(object()),ref(actor.controller),ref(actor)) == true)
        assert(hasToken(ref({RequestTokenIfSucceed=false}),ref(actor.controller)) == true)
        assert(token(request,meta,actor,false) == true)
        assert(token(has,meta,actor,false) == true)
    end
    for _, actor in ipairs(actors) do actor.AbilitySystemComponent.tags["CharacterState.Action.Phase.Act"]=true end
end
local a = actors[2]
assert(hasToken(ref({RequestTokenIfSucceed=true}),ref(a.controller)) == nil)
assert(leader(outsider) == nil and not token(request,meta,outsider,false))
assert(not token(request,otherMeta,a,false))

gameplayThread = false
assert(leader(a) == nil)
gameplayThread = true
currentPlayer = outsider
assert(leader(a) == nil)
currentPlayer = player
a.world = object()
assert(leader(a) == nil)
a.world = world
a.controller.target = outsider
assert(leader(a) == nil)
a.controller.target = player

-- The group getter and the engine's separate registered-member list both
-- matter. An outside living actor can join while the wave is still running.
meta.pawns[#meta.pawns+1] = outsider
assert(leader(a) == nil)
table.remove(meta.pawns)
meta.MemberPawns = {ref(a),ref(outsider)}
assert(leader(a) == nil)
meta.MemberPawns = nil
assert(leader(a) == true)

local tags = a.AbilitySystemComponent.tags
for _, flag in ipairs({"CharacterState.Hitreact.State","CharacterState.Stand.Break","CharacterState.Dead","AI.DisableMetaAI"}) do
    tags[flag] = true
    assert(leader(a) ~= true and not token(request,meta,a,false),flag)
    tags[flag] = nil
end
tags["AI.State.Combat"] = nil
assert(leader(a) ~= true)
local component = object()
component.CurrentStateTag = {TagName={ToString=function() return "AI.State.Combat.Attack" end}}
a.controller.SGameAIComponent = component
assert(leader(a) == true)
a.controller.SGameAIComponent = nil
tags["AI.State.Combat"] = true
a.destroying = true
assert(leader(a) ~= true)
a.destroying = false

local old = a.controller
a.controller = outsider.controller
assert(isLeader(ref(object()),ref(old)) == nil)
a.controller = old
-- An independently spawned nonleader has no MetaAI object. Its own checks
-- can proceed without granting permission to a foreign group's token calls.
a.controller.meta = nil
assert(leader(a) == true)
assert(hasToken(ref({RequestTokenIfSucceed=true}),ref(a.controller)) == true)
assert(not token(request,meta,a,false))
assert(run:step(12,false) and leader(a) == nil)
assert(run:step(12,true) and leader(a) == true)
run:close()
run:close()
assert(next(hooks) == nil)
assert(leader(a) == nil and not token(request,meta,a,false))
failHook = "/SGameAI/MetaAI/Decorators/BTDecorator_IsLeaderAI.BTDecorator_IsLeaderAI_C:PerformConditionCheckAI"
local interrupted = assert(Permission.start(player,actors,members,9))
assert(not interrupted:step(12,true) and next(hooks) == nil)
print("Four-tier attack gates: five simultaneous requests, target and group isolation, native fallback and cleanup passed")
