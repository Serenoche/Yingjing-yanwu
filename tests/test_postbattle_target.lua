-- Exercise the production settlement, selector and target model with a mock CommonUI modal.
local H = { modals = {}, now = 0 }
local function object(fields)
    fields = fields or {}
    function fields:IsValid() return true end
    function fields:GetAddress() return self end
    return fields
end
function H.widget(kind)
    local widget = object({ kind = kind, Slot = object({ SetZOrder = function() end }) })
    local bindings = {}
    widget.OnButtonBaseClicked = {
        GetBindings = function() return { table.unpack(bindings) } end,
        Clear = function() bindings = {} end,
        Add = function(_, target, name)
            table.insert(bindings, { Object = target, FunctionName = name })
        end,
    }
    function widget:GetIsFocusable() return self.focusable ~= false end
    function widget:SetIsFocusable(value) self.focusable = value end
    function widget:SetFocus() H.focus = self end
    function widget:HasUserFocus() return H.focus == self end
    function widget:HasUserFocusedDescendants()
        local current = H.focus
        while current do
            if current == self then return true end
            current = current.parent
        end
        return false
    end
    function widget:AddChildToOverlay(child) child.parent = self; return child.Slot end
    function widget:RemoveFromParent() self.parent = nil end
    function widget:SetText(value) self.value = value end
    for _, method in ipairs({ "SetAutoWrapText", "SetButtonText", "SetIsEnabled", "SetVisibility",
        "SetNavigationRuleBase", "SetRenderOpacity", "SetRenderTranslation" }) do
        widget[method] = function() end
    end
    return widget
end
local controller = object()
H.context = object()
H.gameplay = object({
    GetPlayerController = function() return controller end,
    GetRealTimeSeconds = function() return H.now end,
})
local function createModal()
    local modal = H.widget("Confirmation")
    modal.active, modal.buttons = true, {}
    function modal:IsActivated() return self.active end
    function modal:GetOwningPlayer() return controller end
    function modal:CloseWindowByCancel() self.active = false end
    modal.WidgetTree = object({ RootWidget = H.widget("Overlay") })
    modal.WidgetTree.RootWidget.parent = modal
    modal.Text_Title, modal.RichText_Description = H.widget("TextBlock"), H.widget("TextBlock")
    for i = 1, 3 do
        local button = H.widget("CommonButton")
        button.parent = modal.WidgetTree.RootWidget
        button.OnButtonBaseClicked:Add(object({ native = true }), "OriginalClicked")
        modal.buttons[i] = button
    end
    modal.ButtonGroup = object({
        bBindButtonNavigation = true,
        GetButtonCount = function() return #modal.buttons end,
        GetButtonBaseAtIndex = function(_, index) return modal.buttons[index + 1] end,
    })
    H.modals[#H.modals + 1] = modal
end
local routerClass = object()
local router = object({ IsUIKeyHeld = function() return false end })
local apis = {
    ["/Script/Engine.Default__GameplayStatics"] = H.gameplay,
    ["/Script/ProjectPBZ.PBZUIActionRouterBase"] = routerClass,
    ["/Script/CommonInput.CommonInputSubsystem"] = object(),
    ["/Script/Engine.Default__SubsystemBlueprintLibrary"] = object({
        GetLocalPlayerSubsystem = function(_, _, class) return class == routerClass and router or object() end,
    }),
    ["/Script/CommonGame.Default__CommonGameDialogDescriptor"] = object({
        CreateConfirmationOk = function() return object({ ButtonActions = {} }) end,
    }),
    ["/Script/CommonGame.Default__AsyncAction_ShowConfirmation"] = object({
        ShowConfirmationCustom = function() return object({ Activate = createModal }) end,
    }),
    ["/Script/UMG.TextBlock"] = object({ kind = "TextBlock" }),
}
function StaticFindObject(path) return assert(apis[path], "unexpected API " .. path) end
function StaticConstructObject(class) return H.widget(class.kind) end
function FindAllOf(class) assert(class == "W_ConfirmationDefault_C"); return H.modals end
function FText(value) return value end
function FName(value) return value end
local hook
function RegisterHook(path, callback)
    assert(path == "/Script/UMG.Widget:ForceLayoutPrepass" and not hook)
    hook = callback
    return 1, 2
end
function UnregisterHook(_, pre, post)
    assert(hook and pre == 1 and post == 2)
    hook = nil
end
function H.click(button)
    for _, binding in ipairs(button.OnButtonBaseClicked:GetBindings()) do
        assert(not binding.Object.native and binding.FunctionName == "ForceLayoutPrepass")
        hook({ get = function() return binding.Object end })
    end
end
function H.active()
    for i = #H.modals, 1, -1 do
        if H.modals[i].active then return H.modals[i] end
    end
end
function H.tick(owner, delta)
    H.now = H.now + (delta or .05)
    owner.update(H.gameplay)
end
package.loaded.ParameterFeedback = { click = function() end, navigate = function() end }
package.loaded.ArtAssets = {}

local screens = {}
local Screen = {}
function Screen.open(modal, _, options)
    local screen = { modal = modal, clicks = {}, options = options }
    function screen:update() end
    function screen:close() self.closed = true end
    function screen:panel() return H.widget("CanvasPanel") end
    function screen:shade() return H.widget("Border") end
    function screen:textScaled() return H.widget("TextBlock") end
    function screen:button(label, x, y, width, height, click)
        self.clicks[label] = click
        return H.widget("Button"), H.widget("TextBlock")
    end
    screens[#screens + 1] = screen
    return screen
end
package.loaded.NativeScreen = Screen
package.loaded.ParameterStyle = { scaleText = function() end }
package.loaded.PortraitLayout = { open = function() return { close = function() end } end }
package.loaded.NativeSelection = { open = function() error("legacy selection reached") end }
local Menu = require("ArenaSetupMenu")
local View
for i = 1, 12 do
    local name, value = debug.getupvalue(Menu.open, i)
    if name == "View" then View = value; break end
end
assert(View)
local mounted, failRender
function View:render()
    mounted = self
    self.notice = H.widget("TextBlock")
    if failRender then error("injected target paint failure") end
end
function View:update() end

local Victory = require("ChallengeVictory")
local Custom = require("CustomChallenges")
local Catalog = require("EncounterCatalog")
local first, second, third = table.unpack(Custom.choices(), 1, 3)
local actions, chosen, saved, failSave = {}, nil, {}, false
function Custom.remember(id)
    saved[#saved + 1] = id
    return not failSave, failSave and "保存失败" or nil
end
local function settings(id)
    return { bossId = id, encounterId = id, category = Catalog.resolve(id).category, mode = "practice",
        playerCycle = 3, enemyCycle = 2, skillLevel = 12, difficultyMode = 2,
        sceneChoice = "night", arenaLimits = { noHit = true } }
end
local function open(state)
    Victory.open(H.gameplay, H.context, { bossId = state.bossId, mode = state.mode },
        function(action, result)
            actions[#actions + 1] = action
            chosen = result
        end, nil, state)
    assert(screens[#screens].clicks["更换目标"])
end
local function resultAction(label)
    local result = screens[#screens]
    result.clicks[label]()
    H.tick(Victory)
    return result
end
local function selectOverview()
    local result = resultAction("更换目标")
    assert(result.closed and mounted.session.targetView == mounted and mounted.flow.page == "overview")
    assert(mounted.confirmLabel == "确认更换" and not mounted.targetOnly)
    return mounted
end
local function section(view, name)
    view.flow:open(name)
    view:render()
    assert(view.flow.page == name)
end
local function popModal()
    H.active().active = false
    H.tick(Victory)
end
local state = settings(first.id)
open(state)
local view = selectOverview()
section(view, "character")
view.flow.draft.settings.customPlayer = { values = {} }
view.flow:openCustom("gear")
view.flow.draft.settings.customPlayer.values.weapon = 0
popModal()
assert(view.closed and mounted ~= view and mounted.flow.page == "character")
assert(mounted.flow.draft.settings.customPlayer.values.weapon == nil)
view = mounted
view:back()
assert(view.flow.page == "overview" and view.flow.focus == "character" and #actions == 0)

section(view, "target")
view:chooseTarget(second.id)
assert(#actions == 0 and view.flow.page == "target" and view.flow.draft.settings.bossId == second.id)
assert(view.flow:settings().bossId == first.id)
view.flow:openTargets(nil, third.id)
-- Exercise the actual native button callback/back routing as well as a popped modal.
H.click(H.active().buttons[2])
H.tick(Victory)
assert(view.flow.page == "target" and view.flow.draft.settings.bossId == second.id)
view.flow:openTargets(nil, third.id)
popModal()
assert(view.closed and mounted ~= view and mounted.flow.page == "target")
assert(mounted.flow.draft.settings.bossId == second.id)
popModal()
assert(mounted.flow.page == "overview" and mounted.flow.focus == "target")
assert(mounted.flow:settings().bossId == first.id and #actions == 0)
popModal()
assert(mounted.closed and screens[#screens].clicks["更换目标"] and #actions == 0)
view = selectOverview()
section(view, "target")
assert(view.flow.draft.settings.bossId == first.id)
view:chooseTarget(second.id)
view:apply()
assert(view.flow.page == "overview" and view.flow:settings().bossId == second.id and #actions == 0)
assert(state.bossId == first.id)
view:enter()
assert(#actions == 1 and actions[1] == "change" and chosen.bossId == second.id and chosen.encounterId == second.id)
assert(chosen.mode == state.mode and chosen.playerCycle == state.playerCycle and chosen.enemyCycle == state.enemyCycle)
assert(chosen.skillLevel == state.skillLevel and chosen.difficultyMode == state.difficultyMode and chosen.arenaLimits.noHit)
assert(chosen.sceneChoice == state.sceneChoice and #saved == 0)
Victory.close()

local id = assert(Custom.encode("custom_group", { first.id, second.id }))
open(settings(id))
view = selectOverview()
section(view, "target")
view.flow:showTargets(2)
view:chooseTarget(third.id)
view:apply()
assert(view.flow.page == "overview" and #actions == 1 and #saved == 0)
view:back()
assert(screens[#screens].clicks["更换目标"] and #actions == 1 and #saved == 0)
view = selectOverview()
assert(view.flow:settings().bossId == id)
section(view, "target")
view.flow:showTargets(2)
view:chooseTarget(third.id)
local expected = assert(Custom.encode("custom_group", { first.id, third.id }))
assert(view.flow.draft.settings.bossId == expected and view.flow:settings().bossId == id)
view:apply()
assert(view.flow.page == "overview" and view.flow:settings().bossId == expected and #saved == 0)
failSave = true
view:enter()
assert(view.notice.value == "保存失败" and #actions == 1 and #saved == 1 and saved[1] == expected)
assert(view.flow.page == "overview" and not view.starting and not view.closed)
failSave = false
view:enter()
assert(#actions == 2 and #saved == 2 and saved[2] == expected and chosen.bossId == expected)
Victory.close()

open(state)
failRender = true
resultAction("更换目标")
assert(mounted.closed and screens[#screens-1].closed and screens[#screens].clicks["更换目标"])
assert(mounted.session.view == "result" and not mounted.session.targetFlow and not mounted.session.targetView)
H.tick(Victory)
failRender = false
view = selectOverview()
view:back()
resultAction("重试")
resultAction("退出演武")
assert(actions[3] == "retry" and actions[4] == "exit" and #actions == 4)
Victory.close()

local challenge = settings(first.id)
challenge.mode = "challenge"
open(challenge)
H.tick(Victory, 4)
view = selectOverview()
view:back()
assert(screens[#screens].clicks["更换目标"] and #actions == 4)
view = selectOverview()
section(view, "scene")
view:back()
section(view, "target")
view:chooseTarget(second.id)
view:apply()
assert(view.flow.page == "overview" and #actions == 4)
view:enter()
assert(#actions == 5 and actions[5] == "change" and chosen.bossId == second.id and chosen.mode == "challenge")
Victory.close()
assert(not hook)
print("PASS post-battle overview in both modes, nested character/target back and remount, confirm/cancel, custom teams, recovery and retry/exit")
