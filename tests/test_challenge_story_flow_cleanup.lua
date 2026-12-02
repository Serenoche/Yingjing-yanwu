-- Run with the staged checkpoint runtime on package.path.
local Challenge = require("Challenge")
local CombatSpawn = require("CombatSpawn")
local function noop() end
local function isValid(self) return not self.invalid end
local function reference(value) return { get = function() return value end } end

local flowClass = { IsValid = isValid }
function StaticFindObject(path)
    assert(path == "/Script/ProjectPBZ.PBZFlowComponent")
    return flowClass
end

local function component(fields)
    fields.bAutoStartRootFlow = true
    fields.IsValid = isValid
    fields.HasAnyFlags = function(self, flags)
        assert(flags == 0x08023600)
        return self.pending == true
    end
    fields.GetRootFlowInstance = function(self) return self.instance end
    fields.FinishRootFlow = function(self, root, action)
        assert(root == (self.expectedRoot or self.RootFlow) and action == 1 and self.bAutoStartRootFlow == false)
        self.finished = true
    end
    fields.PBZUnregister = function(self) self.unregistered = true end
    return fields
end

local fieldReads, queries, nextAddress = 0, 0, 0
local function actor(components)
    nextAddress = nextAddress + 1
    local address = nextAddress
    return setmetatable({
        IsValid = isValid,
        GetAddress = function() return address end,
        IsActorBeingDestroyed = function(self) return self.destroying == true end,
        K2_GetComponentsByClass = function(_, class)
            assert(class == flowClass)
            queries = queries + 1
            return components
        end,
        K2_DestroyActor = function(self) self.destroyed = true end,
    }, { __index = function(_, key)
        if key == "BP_PBZFlowComponent" then
            fieldReads = fieldReads + 1
            error("unsafe Blueprint field read")
        end
    end })
end

local root = { IsValid = isValid }
local active = component({ RootFlow = reference(root), instance = reference({ IsValid = isValid }), expectedRoot = root })
local inactive, pending, invalid = component({}), component({ pending = true }), component({ invalid = true })
local boss, noFlow = actor({ reference(pending), reference(invalid), reference(active), inactive, reference(nil) }), actor(nil)
local destroying = actor({ active })
destroying.destroying = true
CombatSpawn.clearStoryFlow(destroying)
assert(queries == 0)

local spawnedFlow = component({})
local spawned = actor({ reference(spawnedFlow) })
CombatSpawn.clearStoryFlow(spawned)
assert(spawnedFlow.unregistered and spawnedFlow.bAutoStartRootFlow == false and not spawned.destroyed)

package.loaded.PracticeBossInfo = { close = noop }
function FindAllOf() return {} end
local challenge = setmetatable({
    entry = { stages = { {} } }, stageIndex = 1, bosses = { boss, noFlow },
    closeStagePressure = noop, closeMobPressure = noop, clearChiLianArena = noop, clearMounts = noop,
}, { __index = Challenge })
challenge:clearStage(false, true)

assert(fieldReads == 0, "cleanup accessed the unsafe Blueprint field")
assert(queries == 3, "setup and cleanup must query live actors by component class")
assert(active.finished and active.unregistered and active.bAutoStartRootFlow == false)
assert(inactive.unregistered and not inactive.finished and inactive.bAutoStartRootFlow == false)
assert(pending.bAutoStartRootFlow and not pending.unregistered)
assert(invalid.bAutoStartRootFlow and not invalid.unregistered)
assert(boss.destroyed and noFlow.destroyed and #challenge.bosses == 0)
print("PASS setup and cleanup unwrap native story flows without reading the Blueprint field")
