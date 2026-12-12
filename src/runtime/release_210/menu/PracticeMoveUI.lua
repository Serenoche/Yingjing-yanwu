local Locale = require("ArenaLocale")
local UI = require("DreamPalaceUI")
local Portrait = require("PortraitLayout")

local Page, View = {}, {}
View.__index = View

local RIGHT = 740
local ROW_TOP, ROW_BOTTOM = 261, 808
local ROW_HEIGHT, HINT_HEIGHT = 73, 34
local MARKERS = {
    red = { "红光", .99, .45, .46 },
    blue = { "蓝光", .45, .75, 1 },
    black = { "黑光", .79, .70, .89 },
    ultimate = { "大招", .99, .78, .38 },
    unblockable = { "无法防御", 1, .76, .57 },
    undodgeable = { "无法闪避", .80, .89, .65 },
    unparryable = { "无法弹反", .94, .82, .68 },
    unstoppable = { "不可阻挡", .97, .86, .64 },
    unverifiedLight = { "光色待确认", .82, .83, .85 },
}

local function repaint(button, enabled)
    if button then button:setSelected(enabled) end
end

local function rowHeight(move)
    return ROW_HEIGHT + #(move.lightHints or {}) * HINT_HEIGHT
end

local function tint(label, marker)
    label:OverrideTextColor({ SpecifiedColor = { R = marker[2], G = marker[3], B = marker[4], A = 1 }, ColorUseRule = 0 })
end

function View:clearRows()
    if not self.scroll then return end
    self.screen:releaseButtons(self.scroll)
    self.scroll:RemoveFromParent()
    self.scroll = nil
end

function View:revealFocus()
    local row = self.options[self.focus]
    local offset = self.scroll:GetScrollOffset()
    if row and row.top then
        local height = self.listHeight
        local desired = math.min(row.top, math.max(offset, row.bottom - height))
        if desired ~= offset then self.scroll:SetScrollOffset(desired) end
        offset = desired
    end
    self.navPointer, self.navOffset = self.screen:pointerPosition(), offset
end

function View:renderRows()
    self:clearRows()
    self.options = {}
    local list = self.data.moves[self.tab]
    local screen = self.screen
    local scroll = screen:make("ScrollBox")
    scroll:SetVisibility(0)
    scroll:SetClipping(1)
    scroll:SetConsumeMouseWheel(0)
    self.scroll = screen:place(scroll, RIGHT + 18, ROW_TOP, 982, self.listHeight, self.layer)
    local frame, layer = screen:make("SizeBox"), screen:make("CanvasPanel")
    frame:SetContent(layer)
    scroll:AddChild(frame)
    if #list == 0 then
        screen:text(self.data.theater and "暂无可演出招式" or "暂无可练招式", 14, 49, 930, 70, false, layer, 32)
    end
    local y = 0
    for index, move in ipairs(list) do
        local rightEdge = 958 -- Leave room for the native scrollbar.
        for i = #move.markers, 1, -1 do
            local marker = MARKERS[move.markers[i]]
            if marker then
                local width = utf8.len(marker[1]) > 2 and 144 or 96
                rightEdge = rightEdge - width
                local label = screen:fitText(marker[1], rightEdge, y + 7, width - 8, 48, true, layer, 25, true)
                label:SetJustification(1)
                tint(label, marker)
            end
        end
        local row = {
            button = UI.button(screen, move.name, 0, y, rightEdge, 60, function() self.choose(move) end,
                layer, true, true, nil, scroll, true),
            move = move, top = y, bottom = y + rowHeight(move), nativeHitOnly = true,
        }
        self.options[index] = row
        for i, hint in ipairs(move.lightHints or {}) do
            local marker = MARKERS[hint.color]
            local condition = Locale.isEnglish() and hint.en or hint.text
            local color = Locale.text(marker[1])
            if hint.unverified then color = Locale.format("%s待确认", color) end
            local caption = ("%s  ·  %s"):format(color, condition)
            local label = screen:fitText(caption, 31, y + 60 + (i - 1) * HINT_HEIGHT,
                922, HINT_HEIGHT, false, layer, 23, false)
            tint(label, hint.unverified and MARKERS.unverifiedLight or marker)
        end
        y = row.bottom
    end
    frame:SetHeightOverride(math.max(y, 130))
    if self.fight then self.options[#self.options + 1] = { button = self.fight, move = self.data.freeFight } end
    if self.stop then self.options[#self.options + 1] = { button = self.stop } end
    self.focus = math.min(self.focus or 1, math.max(1, #self.options))
    if self.options[self.focus] then
        repaint(self.options[self.focus].button, true)
        self:revealFocus()
    end
end

function View:selectTab(tab)
    if self.tab == tab then return end
    self.tab, self.focus, self.hovered = tab, 1, nil
    repaint(self.fight, false)
    repaint(self.stop, false)
    repaint(self.tabs.single, tab == "single")
    repaint(self.tabs.combo, tab == "combo")
    self:renderRows()
end

function View:select(index, reveal)
    if not self.options[index] then return end
    if index ~= self.focus then
        if self.options[self.focus] then repaint(self.options[self.focus].button, false) end
        self.focus = index
        repaint(self.options[index].button, true)
    end
    if reveal then self:revealFocus() end
end

function View:back() self.leave() end

function View:close()
    self.closed = true
    self:clearRows()
    if self.portrait then self.portrait:close(); self.portrait = nil end
    if self.layer then
        self.screen:releaseButtons(self.layer)
        self.layer:RemoveFromParent()
        self.layer = nil
    end
end

function View:update()
    if self.closed then return end
    local before = self.scroll
    local hovered, mouse = UI.pointer(self.screen, self.input, self.options)
    if not self.screen:update(mouse) or self.closed then return end
    if before ~= self.scroll then return end
    -- Keyboard navigation can scroll a different row under a stationary mouse.
    -- Return hover control when the player actually moves the mouse or scrolls.
    if self.navPointer then
        local cursor = mouse and self.screen:pointerPosition()
        if cursor and (cursor.X ~= self.navPointer.X or cursor.Y ~= self.navPointer.Y
            or math.abs(self.scroll:GetScrollOffset() - self.navOffset) > 1) then
            self.navPointer, self.hovered = nil, nil
        end
    end
    if hovered and hovered ~= self.hovered and not self.navPointer then self:select(hovered) end
    self.hovered = hovered
    local router = self.session.router
    local modal, pc = self.session.modal, self.session.controller
    if not modal:HasUserFocus(pc) and not modal:HasUserFocusedDescendants(pc) and not mouse then return end
    local direction, confirm = UI.direction(router), UI.confirmHeld(router)
    if direction and direction >= 3 then
        if direction ~= self.direction then
            self:selectTab(direction == 3 and "single" or "combo")
        end
    elseif direction and #self.options > 0 then
        local now = self.gameplay:GetRealTimeSeconds(modal)
        local pressed = direction ~= self.direction
        if pressed or (self.repeatAt and now >= self.repeatAt) then
            local step = direction == 1 and -1 or 1
            self:select(math.max(1, math.min(#self.options, self.focus + step)), true)
            self.repeatAt = now + (pressed and .38 or .12)
        end
    else
        self.repeatAt = nil
    end
    self.direction = direction
    local pressed = confirm and not self.confirm
    self.confirm = confirm
    if pressed and self.options[self.focus] then self.choose(self.options[self.focus].move) end
end

function Page.open(session, screen, data, choose, leave)
    local input = StaticFindObject("/Script/CommonInput.CommonInputSubsystem")
    local subsystems = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
    local self = setmetatable({
        session = session, screen = screen, data = data, choose = choose, leave = leave,
        gameplay = StaticFindObject("/Script/Engine.Default__GameplayStatics"),
        listHeight = ((data.selected or data.freeFight) and ROW_BOTTOM or 874) - ROW_TOP,
        input = subsystems:GetLocalPlayerSubsystem(session.modal, input),
        tab = data.selected and data.selected.kind or (#data.moves.single == 0 and #data.moves.combo > 0 and "combo" or "single"),
        focus = 1, confirm = true, direction = UI.direction(session.router),
    }, View)
    local layer = screen:panel(0, 0, 1920, 1080)
    self.layer = layer
    UI.heading(screen, data.theater and "选择演出招式" or "招式练习", layer)
    UI.inkPanel(screen, layer, 116, 174, 567, 719, .82)
    UI.inkPanel(screen, layer, RIGHT, 174, 1020, 719, .9)
    local portraitLayer = screen:place(screen:make("CanvasPanel"), 131, 195, 535, 563, layer)
    portraitLayer:SetVisibility(3)
    portraitLayer.Slot:SetZOrder(15) -- Ink at 10, captions at 20.
    local portraitScreen = setmetatable({ canvas = portraitLayer }, { __index = screen })
    self.portrait = Portrait.open(portraitScreen, session.modal, data.entry.id, "full",
        { x = 0, y = 0, w = 535, h = 563 })
    screen:fitText(data.entry.name, 145, 767, 510, 57, true, layer, 35, true)
    local active = data.selected and Locale.text(data.selected.name) or Locale.text(data.theater and "未选招式" or "自由对战")
    screen:fitText(Locale.format(data.theater and "已选招式　%s" or "当前练习　%s", active), 140, 832, 520, 43, false, layer, 23, true)
    self.tabs = {
        single = UI.button(screen, "单招", RIGHT + 20, 182, 474, 66, function() self:selectTab("single") end, layer, false),
        combo = UI.button(screen, "连招", RIGHT + 507, 182, 474, 66, function() self:selectTab("combo") end, layer, false),
    }
    repaint(self.tabs.single, self.tab == "single")
    repaint(self.tabs.combo, self.tab == "combo")
    if data.freeFight then
        self.fight = UI.button(screen, data.freeFight.name, RIGHT + 18, 824, 370, 60,
            function() self.choose(data.freeFight) end, layer, true, true)
        if data.selected == data.freeFight then self.focus = #data.moves[self.tab] + 1 end
    end
    if data.selected then
        local stopX = RIGHT + (data.freeFight and 507 or 18)
        self.stop = UI.button(screen, data.theater and "清除选择" or "停止招式练习", stopX, 824, 370, 60,
            function() self.choose(nil) end, layer, true, true)
        for index, row in ipairs(data.moves[self.tab]) do
            if row.id == data.selected.id then
                self.focus = index
                break
            end
        end
    end
    self:renderRows()
    UI.footer(screen, layer, nil, nil, nil, true, leave)
    session.buttons[1]:SetFocus()
    return self
end

return Page
