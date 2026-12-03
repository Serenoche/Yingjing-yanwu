local Slots = require("MingzhuMieSlots")
local now, serial = 2, 0
local function object(name)
    serial = serial + 1
    local id = serial
    return {
        GetAddress = function() return id end,
        GetFullName = function() return name or "Mock " .. id end,
        IsValid = function(self) return not self.invalid end,
        HasAnyFlags = function() return false end,
    }
end
function IsInGameThread() return true end
function FName(name) return name end
local world, player = object(), object()
local currentPlayer = player
function player:GetWorld() return world end
local game, abilities, ai = object(), object(), object()
function game:GetTimeSeconds() return now end
function game:GetPlayerPawn() return currentPlayer end
function abilities:GetAbilitySystemComponent(pawn) return pawn.asc end
function ai:GetTargetActor(controller, out)
    out.Target = controller.target
    return out.Target ~= nil
end
local libraries = {
    ["/Script/Engine.Default__GameplayStatics"] = game,
    ["/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary"] = abilities,
    ["/Script/SGameAI.Default__SGameAIFunctionLibrary"] = ai,
}
local hooks, loaded = {}, {}
function StaticFindObject(path)
    if libraries[path] then return libraries[path] end
    if loaded[path:match("^(.+)_C:")] then return object(path) end
end
function LoadAsset(path) loaded[path] = true end
function RegisterHook(path, callback)
    assert(not hooks[path])
    hooks[path] = callback
    return 32, 43
end
function UnregisterHook(path, pre, post)
    assert(pre == 32 and post == 43 and hooks[path])
    hooks[path] = nil
end
local function ref(value)
    return { get = function() return value end, set = function(_, v) value = v end }
end
local cfg = object("AIConfig /PBZCombatAsset/ActorData/Mobs/001_ArrowMan/AIConfig/AIConfig_ArrowMan_Sword.AIConfig_ArrowMan_Sword")
local function group()
    local meta = object()
    meta.pawns = {}
    function meta:GetLeaderAIController() return self.leader end
    function meta:GetMemberPawns() return self.pawns end
    return meta
end
local function actor(meta)
    local p, c, comp = object(), object(), object()
    p.asc = object()
    p.asc.tags = { ["AI.State.Combat"] = true }
    function p.asc:HasMatchingGameplayTag(tag) return self.tags[tag.TagName] == true end
    function p:GetController() return self.controller end
    function p:GetWorld() return world end
    function p:GetSGameAIConfig() return self.config end
    function c:GetMetaAI() return self.meta end
    p.config, p.controller, c.meta, c.target = cfg, c, meta, player
    comp.AIController, comp.Pawn = c, p
    if meta then
        meta.pawns[#meta.pawns + 1] = p
        meta.leader = meta.leader or c
    end
    return comp
end
local function handler(fragment)
    for path, cb in pairs(hooks) do
        if path:find(fragment, 1, true) then return cb end
    end
    error("Missing hook " .. fragment)
end
local function contains(s, token) assert(s:find(token, 1, true), s .. " missing " .. token) end
local g1, g2, outsiderGroup = group(), group(), group()
local a, b, c, d = actor(g1), actor(g1), actor(g2), actor(g1)
local outsider, solitary = actor(outsiderGroup), actor(nil)
local wave = { a, b, c, d, solitary }
local session = Slots.new(player, 1)
session:update(wave)
local report = session:status()
contains(report, "nativeMeta=2 noMeta=1 outsideMeta=0 eligibleMeta=2")
contains(report, "AttackHooks=10 ")
assert(next(loaded))
local permit = handler("Condition_IsLeaderAI_C:EvaluateCondition")
local token = handler("BP_MetaAIController_C:RequestToken")
local tokenCheck = handler("Condition_HasAttackToken_C:EvaluateCondition")
local function check(comp) return permit(ref(object()), ref(comp.AIController)) end
local function request(meta, comp, initial)
    local out = ref(initial)
    token(ref(meta), ref(comp.AIController), ref(1), out)
    return out:get()
end
assert(check(outsider) == nil and check(solitary) == nil)
currentPlayer = outsider.Pawn
assert(check(b) == nil)
currentPlayer = player
assert(request(g2, a, "unchanged") == "unchanged") -- mismatched Meta/owner
assert(tokenCheck(ref({RequestTokenIfSucceed=true}),ref(a.AIController)) == nil)
assert(request(g1, a, false) == true)
assert(check(b) == false) -- first admission is pending, four contenders
a.Pawn.asc.tags["CharacterState.Action.Phase.Act"] = true
assert(check(b) == true) -- nonleader can cooperate before the leader finishes
assert(check(c) == true) -- independent real Meta joins the same player pool
assert(request(g1, d, true) == false) -- fourth applicant sees original three-slot cap
b.Pawn.asc.tags["CharacterState.Action.Phase.Start"] = true
c.Pawn.asc.tags["CharacterState.Action.Phase.Combo"] = true
assert(check(b) == true)
report = session:status()
contains(report, "AttackPermitGrants=3 ")
contains(report, "MaxGrantedSlots=3 ")
contains(report, "MaxActiveSlotMembers=3 ")
contains(report, "SceneMembers=4 ")
local g3 = group()
local newcomer = actor(g3)
local previousOwner = b.Pawn.controller
b.Pawn.controller = newcomer.AIController
assert(permit(ref(object()), ref(previousOwner)) == nil) -- late hook on unpossessed owner
b.Pawn.controller = previousOwner
g1.MemberPawns = {ref(outsider.Pawn)}
assert(check(b) == nil and check(outsider) == nil) -- membership changed between samples
session:update(wave)
contains(session:status(), "outsideMeta=1 eligibleMeta=1")
assert(check(c) == nil) -- remaining single player-targeting member
g1.MemberPawns = nil
g1.leader = nil
session:update(wave)
contains(session:status(), "noLeaderMeta=1")
assert(check(a) == nil)
g1.leader = a.AIController
d.Pawn.config = object("AIConfig /Unsupported/Boss.Boss")
session:update(wave)
contains(session:status(), "excludedMeta=1")
assert(check(b) == nil)
d.Pawn.config = cfg
session:update(wave)
-- Empty native member getter is supplemented by real components sharing this Meta.
g1.pawns = {}
session:update({a,b})
assert(check(b) == true)
b.AIController.target = outsider.Pawn
assert(check(a) == nil)
b.AIController.target = player
-- Out-param predicates and tree/death/stop cleanup use their original callbacks.
local treeDone = handler("AIScript_MetaAIHandler_C:OnTreeFinished")
local stopped = handler("AIScript_MetaAIHandler_C:OnAIStopped")
local dead = handler("AIScript_MetaAIHandler_C:OnDead")
local release = handler("BP_MetaAIController_C:ReleaseToken")
local unreg = handler("BP_MetaAIController_C:UnregisterMember")
treeDone(ref({AIController=b.AIController}))
release(ref(g1), ref(b.AIController), ref(1))
stopped(ref({AIController=b.AIController}))
assert(check(b) == true)
dead(ref({AIController=b.AIController}))
unreg(ref(g1), ref(b.AIController))
session:close()
session:close()
assert(not next(hooks))
assert(check(b) == nil) -- retained engine callback after cleanup
print("MIE original permission fixture passed")
