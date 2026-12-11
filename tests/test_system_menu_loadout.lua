-- Dispatch the stock system-screen events through the policy's registered hooks.
local systemClass = "/Script/ProjectPBZ.PBZSystemScreenWidget"
local tabsClass = "/Script/ProjectPBZ.PBZTabListWidgetBase"
local closeEvent = "/Game/PBZContent/UI/UINew/System/W_Systembase.W_Systembase_C:Destruct"
local init, open, selectTab = systemClass .. ":InitWidget", systemClass .. ":OpenByTabID", systemClass .. ":SelectTab"
local registerTabs = tabsClass .. ":RegisterTabs"
local objects, hooks, queued, roots = {}, {}, {}, {}
local nextId = 0

local function object(label)
    nextId = nextId + 1
    local id = nextId
    return {
        GetAddress = function() return id end,
        GetFullName = function() return label .. " " .. id end,
        GetFName = function() return label end,
        IsValid = function() return true end,
        HasAnyFlags = function() return false end,
    }
end

function StaticFindObject(path)
    objects[path] = objects[path] or object(path)
    return objects[path]
end
function FindAllOf(className)
    assert(className == "PBZSystemScreenWidget")
    return roots
end
function FName(name) return name end
function RegisterHook(path, pre, post)
    assert(not hooks[path], "duplicate hook: " .. path)
    nextId = nextId + 2
    hooks[path] = { pre = pre, post = post, id = nextId }
    return nextId, nextId + 1
end
function UnregisterHook(path, pre, post)
    assert(hooks[path].id == pre and pre + 1 == post)
    hooks[path] = nil
end
function ExecuteInGameThread(fn) queued[#queued + 1] = fn end
local function flush()
    while #queued > 0 do table.remove(queued, 1)() end
end
local function invoke(hook, widget, tab)
    local context = { get = function() return widget end }
    local argument = tab and { get = function() return tab end }
    if hook.pre then hook.pre(context, argument) end
    if hook.post then hook.post(context, argument) end
    flush()
end
local function event(path, widget, tab)
    invoke(assert(hooks[path], "expected hook: " .. path), widget, tab)
end

local world, controller, pawn = object("World"), object("Controller"), object("Pawn")
function pawn:GetWorld() return world end
function controller:K2_GetPawn() return pawn end
package.loaded.SceneArena = { runtimeWorld = function(actor) return actor:GetWorld() end }
local function widget(owner, owningWorld, kind)
    local root = object(kind)
    local class = object(kind)
    function root:GetClass() return class end
    function root:IsA(base) return base == objects[systemClass] end
    function root:GetWorld() return owningWorld end
    function root:GetOwningPlayer() return owner end
    function root:IsActivated() return self.active == true end
    root.bBindDefaultBackKey = false
    function root:ClearBackKey() end
    function root:BindBackKey() end
    local tabs = object("Tabs")
    function tabs:GetWorld() return owningWorld end
    function tabs:IsA(base) return base == objects[tabsClass] end
    tabs.LockedIDs = { "Map", "Quest", "Inventory", "Literature" }
    tabs.TabButtonIDs = {}
    function tabs:GetTabButtonBaseByID() return nil end
    root.TabList = tabs
    return root
end

local root = widget(controller, world, "W_Systembase_C")
local foreignOwner = widget(object("OtherController"), world, "W_Systembase_C")
local foreignWorld = widget(controller, object("OtherWorld"), "W_Systembase_C")
local popup = widget(controller, world, "ChildWidget")
local private, saves = true, 0
local function onClose(player)
    assert(player == pawn)
    saves = saves + 1
end
local policy = require("ArenaMapPolicy")
local function start()
    return policy.only(pawn, controller, function() return private end, "Character", "System", onClose)
end
local session = start()
root.active = true
roots = { root }
event(init, root)
event(open, root, "Character")
event(selectTab, root, "System")
event(registerTabs, root.TabList)
for _, other in ipairs({ foreignOwner, foreignWorld, popup }) do
    other.active = true
    event(init, other)
    event(closeEvent, other)
end
assert(saves == 0, "tab changes, child pages and foreign widgets must not save")

root.active = false
event(closeEvent, root)
assert(saves == 1, "closing the system menu must save once")
for tick = 1, 6 do assert(session:update(pawn, tick)) end
event(registerTabs, root.TabList)
event(closeEvent, root)
assert(saves == 1, "periodic tab maintenance and repeated Destruct must not rearm a closed root")

event(open, root, "System")
root.active = true
event(selectTab, root, "Character")
root.active = false
event(closeEvent, root)
assert(saves == 2, "a pooled widget can open and close again")

root.active = true
event(init, root)
private = false
event(closeEvent, root)
assert(saves == 2, "the private scope must still own the player at close")
private = true
event(closeEvent, root)
assert(saves == 2, "regaining private admission cannot replay a previous close")
event(open, root, "System")
local late = hooks[closeEvent]
assert(session:close())
invoke(late, root)
assert(not next(hooks) and saves == 2, "closed policies must unregister and ignore stale events")

session = start() -- The local root is already active when the policy attaches.
root.active = false
event(closeEvent, root)
assert(saves == 3)
assert(session:close())
print("PASS private system menu close saves once per opening")
