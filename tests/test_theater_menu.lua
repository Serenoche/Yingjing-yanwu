local Home = require("TitleHome")
local Flow = require("ArenaSetupFlow")
local Menu = require("ArenaSetupMenu")
local Encounters = require("EncounterCatalog")
local Catalog = require("ArenaMenuCatalog")

local function upvalue(fn, wanted)
    for index = 1, math.huge do
        local name, value = debug.getupvalue(fn, index)
        assert(name, wanted)
        if name == wanted then return value, index end
    end
end
local showHome = upvalue(Home.open, "showHome")
local View = upvalue(Menu.open, "View")
local mounted
function Menu.open(session, _, flow, enter, leave)
    mounted = setmetatable({ flow = flow, start = enter, leave = leave, render = function() end }, View)
    return mounted
end

local function pick(view, id, gamepad)
    local picker = view.flow.picker
    local row, item
    if picker.pinned and picker.pinned.id == id then
        row, item = 0, picker.pinned
    else
        for region, group in ipairs(picker.groups) do
            for index, candidate in ipairs(group.entries) do
                if candidate.id == id then row, item, picker.region = index, candidate, region end
            end
        end
    end
    assert(item, id)
    function view:button(_, _, _, _, _, _, action, entry)
        entry.action, entry.button = action, { widget = { bCanPlaySound = true } }
        return entry
    end
    local entry = view:pickRow(row, item, 0, 0, 200, 50)
    if gamepad then
        view.selected, view.confirmHeld = entry, false
        view:confirmNative()
    else entry.action() end
end

for _, palace in ipairs({ true, false }) do
    local session = { palacePath = palace and "palace-path" or nil }
    showHome(session)
    local home = session.page
    local theater = #home.railLabels
    assert(home.railLabels[theater] == "剧院")
    assert(home.railLabels[theater - 1] == (palace and "浊梦" or "挑战模式"))
    home.modeActions[theater]()
    assert(table.concat(session.page.railLabels, "|") == "招式演示|杂兵演示|首领演示")
    session.page.back()
    assert(session.page.home and session.homeIndex == theater)
    for index, branch in ipairs(Flow.theaterBranches) do
        session.page.modeActions[theater]()
        session.page.modeActions[index]()
        session.page.mount()
        local view, flow = mounted, mounted.flow
        local scene
        if branch.id == "moves" then
            assert(flow.page == "scene" and not flow:back())
            scene = flow.picker.pinned.id
        elseif branch.id == "mob" then
            assert(flow.page == "target" and flow.trainingFilters and not flow:back())
            assert(flow.trainingCount == #require("TrainingMobCatalog"))
            assert(not flow.picker:select("training-dummy") and not flow.picker:select("gold-mask"))
            flow.trainingFilters.rows[1].change(1)
            flow:refreshTrainingTargets()
            for _, group in ipairs(flow.picker.groups) do
                for _, item in ipairs(group.entries) do assert(item.rank == "ordinary") end
            end
            pick(view, "M010", palace)
            assert(flow.page == "scene" and flow:back() and flow.page == "target")
            assert(flow.picker:current().id == "M010")
            pick(view, "M010")
            scene = "xigu"
        else
            assert(flow.page == "targetChoice" and not flow:back())
            assert(not flow.picker:select("gauntlet_guichai_red"))
            for _, group in ipairs(flow.picker.groups) do
                for _, item in ipairs(group.entries) do assert(item.encounter.category == "duel") end
            end
            local boss = "BP_Monster_LionDancer_P2"
            pick(view, boss, palace)
            assert(flow.page == "scene" and not flow.picker:select("pangzhen_lion"))
            assert(flow:back() and flow.page == "targetChoice" and flow.picker:current().id == boss)
            pick(view, boss)
            scene = "default"
        end
        assert(flow.page == "scene" and not view.starting and not session.starting)
        local closed = 0
        session.modal = { IsValid = function() return true end, CloseWindowByCancel = function() closed = closed + 1 end }
        pick(view, scene, palace)
        local chosen = assert(session.starting)
        assert(view.starting and closed == 1 and chosen.theater == branch.id)
        assert(chosen.playerCycle == 6 and chosen.enemyCycle == 0 and chosen.skillLevel == 30 and chosen.difficultyMode == 3)
        assert(not chosen.customPlayer and not chosen.customPressure and not chosen.arenaLimits)
        if branch.id == "boss" then
            assert(chosen.mode == "practice" and chosen.category == "duel")
            assert(chosen.encounterId == "BP_Monster_LionDancer_P2" and chosen.sceneChoice == "default")
            assert(chosen.sceneId == Catalog.resolveScene(Encounters.resolve(chosen.encounterId), "default", "practice"))
        else
            assert(chosen.mode == "training" and not chosen.encounterId and not chosen.category)
            assert(chosen.trainingMobId == (branch.id == "mob" and "M010" or nil))
            assert(chosen.sceneChoice == scene)
        end
        session.modal, session.starting = nil, nil
        showHome(session)
    end
end

-- A pointer click switches rails while NativeScreen:update is still dispatching it.
local _, currentSlot = upvalue(Home.update, "current")
local object = { IsValid = function() return true end, IsActivated = function() return true end }
local rail = { {}, {}, {}, {}, {} }
local session = { menu = object, controller = object, modal = object, homeEntries = rail,
    page = { home = true }, homeIndex = 5, palaceScreen = {} }
function session.palaceScreen:update()
    session.homeEntries, session.homeIndex, session.page = { {}, {}, {} }, 1, { theater = true }
end
local ui = require("DreamPalaceUI")
local pointer = ui.pointer
ui.pointer = function(_, _, entries) assert(entries == rail); return 5, true end
debug.setupvalue(Home.update, currentSlot, session)
assert(Home.update() and session.homeIndex == 1)
debug.setupvalue(Home.update, currentSlot, nil)
ui.pointer = pointer
print("Theater menu passed: all branches from both home layouts, scene restrictions, Back and direct entry.")
