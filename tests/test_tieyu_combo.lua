-- Run with the staged checkpoint Scripts directory on package.path.
local Catalog = require("EncounterCatalog")
local Combo = require("TieYuCombo")

local function unexpectedActorAccess()
    error("Independent engagement must not bind a temporary group or a partner")
end

local function runStage(id, stageIndex, scene)
    local stage = assert(Catalog.resolve(id).stages[stageIndex])
    local actors = {}
    for index in ipairs(stage.members) do
        actors[index] = setmetatable({}, {
            __index = unexpectedActorAccess,
            __newindex = unexpectedActorAccess,
        })
    end
    assert(Combo.open(stage, actors, id, scene) == nil)
    return #actors
end

local logs, realPrint = {}, print
print = function(message) logs[#logs + 1] = message end

assert(runStage("gauntlet_muxiaokui", 3, "lake") == 2)
assert(runStage("group_forest_guardians", 1, "night") == 2)
assert(#logs == 2)
assert(logs[1]:find("target=gauntlet_muxiaokui scene=lake actors=2 mode=independent-ai", 1, true))
assert(logs[2]:find("target=group_forest_guardians scene=night actors=2 mode=independent-ai", 1, true))
for _, log in ipairs(logs) do
    assert(log:find("reason=no-verified-mob-domain", 1, true))
end

assert(runStage("gauntlet_muxiaokui", 1, "lake") == 1)
assert(runStage("gauntlet_muxiaokui", 2, "lake") == 1)
assert(runStage("BP_Monster_Yuu", 1, "lake") == 1)
assert(runStage("BP_Monster_TieGui", 1, "lake") == 1)
assert(#logs == 2)

print = realPrint
print("PASS TieYu independent engagement for the gauntlet and group, with single-actor controls")
