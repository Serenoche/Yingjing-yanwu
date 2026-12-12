local function object(fields)
    fields = fields or {}
    function fields:IsValid() return true end
    function fields:GetAddress() return self end
    return fields
end

function FName(name) return { ToString = function() return name end } end

local tabbed, selected, labels = {}, nil, {}
local cursor, direction, confirm, now = { X = 50, Y = 50 }, nil, false, 0
local widget = {
    SetJustification = function() end, OverrideTextColor = function() end,
    RemoveFromParent = function(self) self.removed = true end, SetFocus = function() end,
    SetVisibility = function(self, value) self.visibility = value end,
    SetClipping = function(self, value) self.clipping = value end,
    SetConsumeMouseWheel = function(self, value) self.wheel = value end,
    SetHeightOverride = function(self, value) self.height = value end,
    SetContent = function(self, content) self.content = content end,
    AddChild = function(self, frame) self.frame = frame end,
    SetScrollOffset = function(self, value) self.offset = value end,
    GetScrollOffset = function(self) return self.offset or 0 end,
}
local modal = { HasUserFocus = function() return true end }
local session = { modal = modal, router = { IsUIKeyHeld = function() return false end }, buttons = { widget } }
local screen = { modal = modal, controller = {}, panel = function() return widget end }
function screen:make(kind)
    return setmetatable({ kind = kind }, { __index = widget })
end
function screen:place(child, x, y, w, h, parent)
    child.parent, child.x, child.y, child.w, child.h = parent, x, y, w, h
    child.Slot = { SetZOrder = function(slot, value) slot.z = value end }
    return child
end
function screen:text(label) labels[label] = true; return widget end
function screen:fitText(label, x, y, width)
    labels[label] = { x = x, y = y, right = x + width }
    return widget
end
function screen:releaseButtons(owner) self.lastReleased = owner end
function screen:pointerPosition() return cursor end
function screen:update() return true end
local portraitOpened, portraitClosed, inkLayer
package.loaded.PortraitLayout = {
    open = function(view, _, id, crop, rect)
        assert(id == "boss" and crop == "full")
        local foreground = view.canvas
        assert(foreground and foreground ~= screen.canvas and foreground.kind == "CanvasPanel")
        assert(foreground.parent == inkLayer and foreground.Slot.z > 10 and foreground.Slot.z < 20)
        assert(foreground.x == 131 and foreground.y == 195 and foreground.w == rect.w and foreground.h == rect.h)
        assert(foreground.visibility == 3 and rect.x == 0 and rect.y == 0)
        portraitOpened = true
        return { close = function() portraitClosed = true end }
    end,
}
package.loaded.DreamPalaceUI = {
    heading = function(_, title) assert(title == "招式练习" or title == "选择演出招式") end,
    inkPanel = function(_, layer) inkLayer = layer end,
    direction = function() return direction end,
    confirmHeld = function() return confirm end,
    footer = function() end,
    pointer = function(_, _, options)
        for i, option in ipairs(options) do
            local button, viewport = option.button, option.button.owner
            if option.nativeHitOnly then
                assert(option.nativeHitOnly and button.canvas == viewport.frame.content)
                local y = cursor.Y - viewport.y
                if cursor.X >= viewport.x and cursor.X < viewport.x + button.right and y >= 0 and y < viewport.h then
                    local rowY = y + viewport:GetScrollOffset()
                    if rowY >= button.y and rowY < button.bottom then return i, true end
                end
            end
        end
        return nil, true
    end,
    button = function(_, label, x, y, w, h, callback, canvas, _, _, _, owner)
        local button = { widget = widget, click = callback, x = x, y = y, right = x + w, bottom = y + h,
            canvas = canvas, owner = owner }
        function button:setSelected(on) self.selected = on end
        tabbed[label] = button
        return button
    end,
}
local english = false
package.loaded.ArenaLocale = {
    text = function(label) return english and label == "蓝光" and "Blue Eye" or label end,
    isEnglish = function() return english end, format = string.format,
}

local world = object()
local pc = object({ GetWorld = function() return world end })
local layout = object({ HasModal = function(self) return self.covered == true end, HasWidgetAboveLayer = function() return false end })
local interfaces = {
    ["/Script/Engine.Default__GameplayStatics"] = object({ GetRealTimeSeconds = function() return now end }),
    ["/Script/ProjectPBZ.Default__PBZBlueprintFunctionLibrary"] = object({ GetUILayOut = function(_, controller) assert(controller == pc); return layout end }),
    ["/Script/CommonInput.CommonInputSubsystem"] = object(),
    ["/Script/Engine.Default__SubsystemBlueprintLibrary"] = object({ GetLocalPlayerSubsystem = function() return {} end }),
}
function StaticFindObject(path) return interfaces[path] end
local single = { id = "ability.one", name = "突刺", kind = "single", markers = { "blue" } }
local combo = { id = "ability.two", name = "连斩", kind = "combo",
    markers = { "red", "black", "ultimate", "unblockable", "undodgeable" },
    lightHints = {
        { color = "blue", text = "首段命中后", en = "After the first hit lands" },
        { color = "blue", text = "近距离跳段时", en = "When the attack skips ahead at close range", unverified = true },
    } }
local choices = { single = { single }, combo = { combo } }
local entry = { id = "boss", name = "首领", category = "duel", stages = { { members = { "boss" } } } }
local tab = require("PracticeMoveUI").open(session, screen,
    { entry = entry, moves = choices, selected = single },
    function(chosen) selected = chosen or false end, function() end)
assert(portraitOpened and not tab.fight and tab.tabs.single.selected and not tab.tabs.combo.selected and labels["蓝光"])
tab.tabs.combo.click()
assert(tab.tabs.combo.selected and not tab.tabs.single.selected)
local rowEnd = tabbed["连斩"].right
for _, name in ipairs({ "红光", "黑光", "大招", "无法防御", "无法闪避" }) do
    local badge = assert(labels[name])
    assert(rowEnd <= badge.x and badge.x < badge.right and badge.right <= 1760)
    rowEnd = badge.right
end
local detail = assert(labels["蓝光  ·  首段命中后"])
assert(detail.y >= tabbed["连斩"].bottom and detail.right <= 1760 and not labels["条件蓝光"])
assert(labels["蓝光待确认  ·  近距离跳段时"].y == detail.y + 34)
tabbed["连斩"].click()
assert(selected == combo)
tabbed["停止招式练习"].click()
assert(selected == false)
tab:close()
assert(portraitClosed)

local many = { single = {}, combo = {} }
for i = 1, 10 do
    many.single[i] = { id = tostring(i), name = "招式" .. i, kind = "single", markers = {},
        lightHints = { combo.lightHints[1] } }
end
for i = 2, 8 do
    many.single[10].lightHints[i] = { color = "blue", text = "后续" .. i, en = "Follow-up " .. i }
end
english = true
local scrolling = require("PracticeMoveUI").open(session, screen, { entry = entry, moves = many, selected = many.single[8] },
    function(chosen) selected = chosen end, function() end)
local scroll = scrolling.scroll
assert(scroll.kind == "ScrollBox" and scroll.clipping == 1 and scroll.visibility == 0 and scroll.wheel == 0)
assert(scroll.frame.height == 1308 and scroll.frame.content.kind == "CanvasPanel")
assert(#scrolling.options == 11 and scrolling.focus == 8 and scroll.offset == 856 - scroll.h)
assert(labels["Blue Eye  ·  After the first hit lands"].y + 34 <= scroll.frame.height)
local fixedStop = tabbed["停止招式练习"]
assert(fixedStop.canvas == scrolling.layer and fixedStop.y > scroll.y + scroll.h)
assert(not tabbed["上一页"] and not tabbed["下一页"])

-- Simulate an intermediate native wheel offset and a stationary mouse. The hit at
-- this position moves to a different row as the wheel scrolls; each keeps its ID.
scroll:SetScrollOffset(128)
cursor = { X = scroll.x + 90, Y = scroll.y + 110 }
scrolling:update()
assert(scrolling.focus == 3)
scrolling.options[3].button.click()
assert(selected == many.single[3])
scroll:SetScrollOffset(231)
scrolling:update()
assert(scrolling.focus == 4)

direction = 2
scrolling:update()
assert(scrolling.focus == 5)
now = .2
scrolling:update()
assert(scrolling.focus == 5)
for _ = 1, 5 do now = now + .4; scrolling:update() end
assert(scrolling.focus == 10 and scroll.offset == 1308 - scroll.h)
assert(scrolling.options[10].top >= scroll.offset and labels["Blue Eye  ·  Follow-up 8"].y + 34 <= scroll.offset + scroll.h)
direction, confirm = nil, true
scrolling:update()
assert(selected == many.single[10])
direction, confirm = 2, false
scrolling:update()
assert(scrolling.focus == 11 and scrolling.options[11].button == fixedStop)
scrolling.tabs.combo.click()
assert(scroll.removed and screen.lastReleased == scroll and scrolling.options[1].button == fixedStop)
assert(labels["暂无可练招式"] and scrolling.scroll:GetScrollOffset() == 0)
scrolling:close()
direction = nil
english = false

-- Exercise the actual Challenge F2 endpoint around the mock CommonUI host.
-- The HUD owns one child of the game's overlay. Observe that child's real
-- visibility and attachment across menu and gameplay ticks.
local hudRoot = object({ GetClass = function() return { GetFName = function() return FName("Overlay") end } end })
local function noop() end
local hudSlot = { SetPadding = noop, SetHorizontalAlignment = noop, SetVerticalAlignment = noop }
function hudRoot:AddChildToOverlay(child)
    assert(not self.panel)
    self.panel, child.parent = child, self
    return hudSlot
end
layout.WidgetTree = object({ RootWidget = hudRoot })
layout.GetOwningPlayer = function() return pc end
layout.GetWorld = function() return world end
local hudWidget = {
    GetParent = function(self) return self.parent end,
    SetVisibility = widget.SetVisibility,
    SetContent = function(self, child) child.parent = self end,
    AddChildToVerticalBox = function(self, child) child.parent = self; return hudSlot end,
    RemoveFromParent = function(self)
        assert(self == hudRoot.panel)
        self.parent, hudRoot.panel = nil, nil
    end,
    SetFont = noop, SetAutoWrapText = noop, SetWidthOverride = noop,
    SetColorAndOpacity = noop, SetBrushColor = noop, SetPadding = noop, SetText = noop,
}
for _, kind in ipairs({ "SizeBox", "Border", "TextBlock", "VerticalBox" }) do
    interfaces["/Script/UMG." .. kind] = object()
end
function StaticConstructObject() return setmetatable(object({ Font = {} }), { __index = hudWidget }) end
function FText(value) return value end
local ai = { bAIStarted = true }
local stopped, native = 0, nil
local refuseOpen = false
package.loaded.CombatSpawn = {
    ai = function() return ai end,
    challengeAI = function(_, enabled) assert(not enabled); stopped = stopped + 1; ai.bAIStarted = false end,
}
package.loaded.PracticeMove = nil
package.loaded.PracticeMoveData = nil
local Move = require("PracticeMove")
Move.choices = function() return choices end
package.loaded.TitleHome = {
    isOpen = function() return native ~= nil end,
    openPracticeMoves = function(_, controller, owner, data, choose)
        assert(controller == pc and data.entry == entry and data.moves == choices)
        if refuseOpen then return false end
        native = { owner = owner, choose = choose, freeFight = data.freeFight }
        return true
    end,
    closePracticeMoves = function(owner)
        if native and native.owner == owner then native = nil end
    end,
    requestPracticeMoveClose = function(owner)
        assert(native and native.owner == owner)
        if native.pendingAttach then native.cancel = true; return false end
        native = nil
        return true
    end,
    isPracticeMoveOpen = function(owner) return native and native.owner == owner end,
    update = function()
        if native.cancel then native = nil
        elseif native.delivery ~= nil then
            local menu = native
            native = nil
            menu.choose(menu.delivery or nil)
        end
    end,
}

local Challenge = require("Challenge")
local enemy = object({ IsActorBeingDestroyed = function() return false end, IsAlive = function() return true end })
local hero = object()
local gameplay = object({
    GetPlayerController = function() return pc end,
    GetRealTimeSeconds = function() return now end,
    IsGamePaused = function(self) return self.paused == true end,
    SetGamePaused = function(self, context, enabled) assert(context == pc); self.paused = enabled; return true end,
})
local run = setmetatable({ entry = entry, bosses = { enemy }, status = "combat", mode = "practice" }, Challenge)
run.difficulty = { update = noop }
run.practice = { update = noop, getState = function() return {} end }
run.practiceBossInfoRetryAt = math.huge
function run:updateMenuOnly(...)
    if self.practiceMenu then return Challenge.updateMenuOnly(self, ...) end
    return true -- End the gameplay tick after the practice HUD, before unrelated arena work.
end
local function tick()
    run:tick(gameplay, nil, hero, now)
    assert(not run.practiceFault and not run.practiceHudFault)
end
tick()
local panel = assert(hudRoot.panel)
assert(panel.visibility == 3)
layout.covered = true
assert(run:practiceKey("F2", gameplay, hero) == false and not native)
layout.covered = nil
run.mode = "challenge"
assert(run:practiceKey("F2", gameplay, hero) == false and not native)
run.mode, entry.category = "practice", "group"
assert(run:practiceKey("F2", gameplay, hero) == false and not native)
entry.category = "duel"
assert(panel.visibility == 3 and not run.practiceHudHidden)
refuseOpen = true
assert(not run:practiceKey("F2", gameplay, hero) and not native and not gameplay.paused)
assert(hudRoot.panel == panel and panel.visibility == 3)
refuseOpen = false
assert(run:practiceKey("F2", gameplay, hero) == true and native and gameplay.paused)
assert(hudRoot.panel == panel and panel.visibility == 1 and not run.practiceHudHidden)
tick()
assert(panel.visibility == 1 and native)
native.delivery = single
assert(run:updateMenuOnly(gameplay, nil, hero, 0))
assert(not native and not gameplay.paused and run.practiceMove == single and stopped == 1)
tick()
assert(hudRoot.panel == panel and panel.visibility == 3)
assert(run:practiceKey("F2", gameplay, hero))
native.delivery = { id = single.id, kind = single.kind, name = single.name }
assert(run:updateMenuOnly(gameplay, nil, hero, 0))
assert(not gameplay.paused and run.practiceMove == single and stopped == 1)
assert(run:practiceKey("F2", gameplay, hero))
native.delivery = false
assert(run:updateMenuOnly(gameplay, nil, hero, 0))
assert(not native and not gameplay.paused and run.practiceMove == nil)
assert(run:practiceKey("F2", gameplay, hero))
native.pendingAttach = true
assert(run:togglePracticeMenu())
assert(native.cancel and gameplay.paused)
assert(run:updateMenuOnly(gameplay, nil, hero, 0))
assert(not native and not gameplay.paused and run.view == nil)
tick()
assert(hudRoot.panel == panel and panel.visibility == 3)
assert(run:practiceKey("F4", gameplay, hero) and run.practiceHudHidden and not hudRoot.panel)
assert(run:practiceKey("F2", gameplay, hero) and native)
tick()
assert(not hudRoot.panel and run.practiceHudHidden)
assert(run:practiceKey("F2", gameplay, hero) and not native)
tick()
assert(not hudRoot.panel and run.practiceHudHidden)
assert(run:practiceKey("F4", gameplay, hero))
tick()
assert(hudRoot.panel and hudRoot.panel.visibility == 3 and not run.practiceHudHidden)
run.theater, run.practiceHudHidden = "boss", true
local previousStops = stopped
run.practice.set = function(self, key, enabled) assert(key == "ai"); self.ai = enabled; return true end
run.practice.theaterCombat = { setExecution = function(self, on) self.on = on; return true end }
assert(not run:canUseBell() and not run:practiceKey("F5", gameplay, hero))
assert(run:practiceKey("F2", gameplay, hero))
local freeFight = assert(native.freeFight)
assert(freeFight.name == "自由对战")
local theaterMenu = require("PracticeMoveUI").open(session, screen,
    { entry = entry, moves = choices, selected = freeFight, theater = "boss", freeFight = freeFight },
    function(option) native.delivery = option end, noop)
assert(theaterMenu.fight and theaterMenu.stop and theaterMenu.options[theaterMenu.focus].move == freeFight)
assert(theaterMenu.fight.right < theaterMenu.stop.x and theaterMenu.fight.y > theaterMenu.scroll.y + theaterMenu.scroll.h)
theaterMenu.tabs.combo.click()
theaterMenu:select(#choices.combo + 1, true)
theaterMenu.confirm, confirm = false, true
theaterMenu:update()
confirm = false
assert(native.delivery == freeFight and run.theaterFreeFight ~= true)
theaterMenu:close()
run:updateMenuOnly(gameplay, nil, hero, 0)
assert(run.theaterSelectedMove == freeFight and not run.theaterFreeFight and not run.practiceMove)
assert(run:practiceKey("F5", gameplay, hero) and run.theaterFreeFight and run.practice.ai and not run.practiceMove)
assert(run:practiceKey("F2", gameplay, hero))
native.delivery = combo
run:updateMenuOnly(gameplay, nil, hero, 0)
assert(run.theaterSelectedMove == combo and not run.practiceMove and not run.theaterFreeFight and not run.practice.ai)
assert(stopped == previousStops)
assert(run:practiceKey("F5", gameplay, hero) and run.practiceMove.id == combo.id)
local playing = run.practiceMove
assert(playing ~= combo and playing.theaterOnce and run.practice.ai and run.awake)
assert(run:practiceKey("F2", gameplay, hero))
native.delivery = single
run:updateMenuOnly(gameplay, nil, hero, 0)
assert(run.theaterSelectedMove == single and run.practiceMove == playing)
assert(run:practiceKey("F4", gameplay, hero) and run.theaterExecution and run.practice.theaterCombat.on)
assert(run:practiceKey("F4", gameplay, hero) and not run.theaterExecution and run.practiceHudHidden)
-- Switching from free combat to the QTE must leave ordinary AI off,
-- even after the player toggles back, and preserve the actual F2 choice.
assert(run:theaterFight())
function run.practice.theaterCombat:setExecution(on)
    self.opener = on and { id = "interactive" } or nil
    return true
end
assert(run:practiceKey("F4", gameplay, hero) and run.theaterExecution)
assert(not run.practiceMove and not run.theaterFreeFight and not run.practice.ai and not run.awake)
assert(not run:practiceKey("F5", gameplay, hero) and run.theaterSelectedMove == single)
assert(run:practiceKey("F4", gameplay, hero) and not run.theaterExecution)
assert(not run.practice.ai and not run.awake and not run.practiceMove and run.theaterSelectedMove == single)
assert(run:theaterPose() and not run.practiceMove and not run.practice.ai)
assert(run:theaterFight() and run.practice.ai and run.awake)
assert(run:practiceKey("F5", gameplay, hero) and run.practiceMove.id == single.id)
assert(not run:practiceKey("F7", gameplay, hero))
local oldChoices, originalCategory = choices, entry.category
choices, entry.category = { single = {}, combo = {} }, "group"
run.theaterSelectedMove = nil
assert(run:practiceKey("F2", gameplay, hero) and native.freeFight == freeFight)
local emptyMenu = require("PracticeMoveUI").open(session, screen,
    { entry = entry, moves = choices, theater = "boss", freeFight = freeFight },
    function(option) native.delivery = option end, noop)
assert(#emptyMenu.options == 1 and emptyMenu.options[1].move == freeFight and not emptyMenu.stop)
emptyMenu.fight.click()
emptyMenu:close()
run:updateMenuOnly(gameplay, nil, hero, 0)
assert(run:practiceKey("F5", gameplay, hero) and run.theaterFreeFight)
choices, entry.category = oldChoices, originalCategory
print("F2 menu scope, pause, HUD visibility and F4 preference, portrait, tabs, badges and selection passed.")
