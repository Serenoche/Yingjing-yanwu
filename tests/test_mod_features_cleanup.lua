local nextAddress, badKeys = 0, 0
local widgetMethods = {}
function widgetMethods:IsValid() return true end
function widgetMethods:GetAddress() return self.address end
function widgetMethods:GetVisibility() return self.visibility or 0 end
function widgetMethods:SetVisibility(value) self.visibility = value end
function widgetMethods:GetIsEnabled() return self.enabled ~= false end
function widgetMethods:SetIsEnabled(value) self.enabled = value end
function widgetMethods:GetParent() return nil end
function widgetMethods:RemoveFromParent() self.removed = true end
function widgetMethods:IsHovered() return false end
function widgetMethods:SetFocus() self.focused = true end
for _, method in ipairs({"SetAutoWrapText", "SetBrushColor", "SetRenderOpacity", "SetText", "SetJustification",
    "OverrideTextColor"}) do
    widgetMethods[method] = function() end
end

local function delegate()
    return {
        Add = function(self, pulse) self.pulse = pulse end,
        Clear = function(self) self.pulse = nil; self.cleared = true end,
    }
end

local function widget()
    nextAddress = nextAddress + 1
    return setmetatable({address = nextAddress, OnButtonBaseClicked = delegate(), OnClicked = delegate()}, {
        __index = function(_, key)
            if type(key) ~= "string" then
                badKeys = badKeys + 1
                error("UE4SS widget indexed with a non-string delegate")
            end
            return widgetMethods[key]
        end,
    })
end

local function upvalue(fn, key, replacement)
    for i = 1, math.huge do
        local name, value = debug.getupvalue(fn, i)
        assert(name, "missing upvalue " .. key)
        if name == key then
            if replacement then debug.setupvalue(fn, i, replacement) end
            return value
        end
    end
end

function FName(text) return text end
function FText(text) return text end

local clicks, unconfiguredClicks = 0, 0
package.loaded.ParameterFeedback = {
    configureArrow = function(button) button.configured = true end,
    click = function(_, button)
        clicks = clicks + 1
        if not button.configured then unconfiguredClicks = unconfiguredClicks + 1 end
    end,
}
package.loaded.ParameterStyle = {
    button = function() return widget(), widget() end,
    row = function()
        return {root = widget(), label = widget(), decrease = widget(), increase = widget(),
            refresh = function(self, value) self.lastValue = value end}
    end,
}
package.loaded.ModFeaturesBridge = { list = function()
    local rows = {}
    for index = 1, 9 do rows[index] = {id = "Demo" .. index, status = "loaded"} end
    return rows
end }
package.loaded.ModLoaderSettings = { read = function() return {} end, enabled = function() return true end }
local statusHudEnabled = true
package.loaded.DisplayPreferences = {
    statusHudEnabled = function() return statusHudEnabled end,
    setStatusHudEnabled = function(value) statusHudEnabled = value; return true end,
}
package.loaded.ModFeatureInventory = { list = function()
    return {ue4ss = {}, pak = {{id = "DemoPackage", kind = "pak", label = "已安装"}}}
end }
package.loaded.InputActionHint = {create = function() end}
package.loaded.DreamPalaceUI = {
    heading = function() end,
    direction = function() end,
    confirmHeld = function() return false end,
    backHeld = function(router) return router.held.Escape == true end,
    pointer = function() return nil, true end,
    button = function(screen, label, x, y, w, h, callback, layer)
        local button = screen:button(label, x, y, w, h, callback, layer)
        function button:setSelected(selected) self.selected = selected end
        return button
    end,
    footer = function(screen, layer, _, _, _, _, back)
        screen.testBack = screen:button("返回", 0, 0, 1, 1, back, layer)
    end,
}

local Screen = require("NativeScreen")
local Home = require("TitleHome")
local methods = upvalue(Screen.open, "Instance")
local controller, modal = widget(), widget()
function modal:IsActivated() return true end
function modal:GetOwningPlayer() return controller end
function modal:HasUserFocus() return true end
local screen = setmetatable({modal = modal, controller = controller, buttons = {}, actions = {}, pending = {}},
    {__index = methods})
screen.make, screen.panel, screen.shade, screen.text = widget, widget, widget, widget
function screen:place(child) child.placed = true; return child end

local router = {held = {}, IsUIKeyHeld = function(self, key) return self.held[key.KeyName] == true end}
local session = {menu = widget(), controller = controller, modal = modal, router = router, page = {},
    palaceScreen = screen, homeLayer = widget(), illustrationLayer = widget(), buttons = {widget()}}
upvalue(Home.update, "current", session)
local open = upvalue(Home.update, "openModFeatures")
local function queue(button)
    local pulse = assert(button.OnButtonBaseClicked.pulse)
    local action = assert(screen.actions[pulse:GetAddress()])
    action.epoch = screen.actionEpoch
    screen.pending[#screen.pending+1] = action
end

open(session)
local view = assert(session.modFeatures)
local arrow = view.entries[1].style.increase
assert(not arrow.placed, "the authored arrow stays in its HorizontalBox")
queue(arrow)
assert(Home.update() and view.draft == false)
local firstLayer = view.listLayer
local nextPage = screen.buttons[#screen.buttons].widget
assert(#view.entries == 8 and view.entries[8].style.increase ~= nextPage)
queue(nextPage)
assert(Home.update() and view.first == 9 and firstLayer.removed)
assert(badKeys == 0, "paging must never index a UE4SS widget with a nil delegate")
assert(arrow.OnButtonBaseClicked.cleared)
arrow = view.entries[1].style.increase

queue(view.tabs[2])
queue(arrow)
local before = clicks
assert(Home.update() and view.tab == 2 and #view.rows == 1 and view.rows[1].id == "PBZTestArena")
assert(clicks == before + 1, "a queued click from the cleared category must be discarded")
assert(arrow.OnButtonBaseClicked.cleared)
router.held.C = true
assert(Home.update() and view.tab == 3 and #view.rows == 3 and view.rows[1].id == "statusHud")
router.held.C = false
queue(view.entries[1].style.increase)
assert(Home.update() and view.draft == false and statusHudEnabled)
queue(view.saveButton)
assert(Home.update() and statusHudEnabled == false)
view:select(2)
assert(view.draft == nil and not view.saveButton:GetIsEnabled() and view.entries[2].style.lastValue == "核心组件 · 锁定")
assert(not view.entries[2].style.increase:GetIsEnabled() and not view.entries[2].style.increase.OnButtonBaseClicked.pulse)

queue(view.tabs[1])
assert(Home.update() and view.tab == 1)
arrow = view.entries[1].style.increase
queue(screen.testBack)
assert(Home.update() and not session.modFeatures and not next(screen.actions) and #screen.buttons == 0)
assert(arrow.OnButtonBaseClicked.cleared)
assert(session.homeLayer:GetVisibility() == 0 and session.illustrationLayer:GetVisibility() == 0)
open(session)
view = assert(session.modFeatures)
queue(view.tabs[2])
assert(Home.update() and view.tab == 2)
queue(view.tabs[1])
assert(Home.update() and view.tab == 1)
arrow = view.entries[1].style.increase
router.held.Escape = true
assert(Home.update() and not session.modFeatures and #screen.buttons == 0 and not next(screen.actions))
assert(arrow.OnButtonBaseClicked.cleared)
assert(session.buttons[1].focused and badKeys == 0, "menu cleanup must never index a UE4SS widget with nil")

local layer, legacy, pulse, custom = widget(), widget(), widget(), widget()
legacy.OnButtonBaseClicked:Add(pulse)
screen.buttons[1] = {widget = legacy, pulse = pulse, canvas = layer}
screen:listenButton(custom, function() end, layer, nil, "OnClicked")
screen:releaseButtons(layer)
assert(legacy.OnButtonBaseClicked.cleared and custom.OnClicked.cleared and not custom.OnButtonBaseClicked.cleared)
assert(not next(screen.actions) and badKeys == 0 and unconfiguredClicks == 0)
print("MOD categories, paging, button and keyboard exits, reopening and delegate cleanup passed")
