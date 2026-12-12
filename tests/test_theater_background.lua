local Home = require("TitleHome")
local Screen = require("NativeScreen")
local Menu = require("ArenaSetupMenu")

local function upvalue(fn, key)
    for index = 1, math.huge do
        local name, value = debug.getupvalue(fn, index)
        assert(name, key)
        if name == key then return value end
    end
end
local draw = upvalue(upvalue(Home.update, "updateHomeSelection"), "updateIllustration")
local Instance = upvalue(Screen.open, "Instance")
local View = upvalue(Menu.open, "View")

local function valid() return true end
local imports = {}
local renderer = { IsValid = valid }
function renderer:ImportFileAsTexture2D(_, path)
    if path:match("/DreamPalaceEdgeMask%.png$") then return { IsValid = valid } end
    local file = assert(path:match("UiAssets/([^/]+)$"), path)
    imports[file] = (imports[file] or 0) + 1
    return { IsValid = valid, file = file }
end
function StaticFindObject(path)
    if path:find("T_MainQuestInkBar", 1, true) then
        return { IsValid = valid, Blueprint_GetSizeX = function() return 128 end, Blueprint_GetSizeY = function() return 32 end }
    end
    assert(path == "/Script/Engine.Default__KismetRenderingLibrary")
    return renderer
end
local function noop() end
local function widget()
    return {
        IsValid = valid, SetVisibility = function(self, v) self.visibility = v end,
        SetBrushFromTexture = function(self, texture) self.texture = texture end,
        SetRenderOpacity = function(self, opacity) self.opacity = opacity end,
        SetClipping = function(self, v) self.clipping = v end,
        SetRenderTransformPivot = noop, SetRenderTransformAngle = noop,
        SetBrushColor = noop, SetColorAndOpacity = noop,
        AddChildToCanvas = function(_, child) return child.Slot end,
        Slot = { IsValid = valid, SetZOrder = noop, SetAnchors = noop, SetPosition = function(self, v) self.position = v end,
            SetSize = function(self, v) self.size = v end },
    }
end
local screen = setmetatable({ make = widget, canvas = widget() }, { __index = Instance })
local session = { palaceScreen = screen, illustrationLayer = widget() }
local file = "arena-background-theater.png"
local function checkCrop(art, expected)
    assert(art.image.texture.file == expected and art.frame.clipping == 1)
    assert(art.mask.visibility == 3 and #art.wash == 4)
    for _, stroke in ipairs(art.wash) do assert(stroke.visibility == 3) end
    local image, frame = art.image.Slot, art.frame.Slot
    for _, axis in ipairs({ "X", "Y" }) do
        local inset = -image.position[axis] / image.size[axis]
        assert(math.abs(inset - .065) < .00001, "unexpected crop: " .. expected)
        assert(math.abs(frame.size[axis] / image.size[axis] - .87) < .00001)
    end
end
for _, index in ipairs({4, 5}) do
    session.palacePath = index == 5 and "palace" or nil
    session.page = { home = true, railLabels = { [index] = "剧院" } }
    draw(session, index)
    checkCrop(session.illustration, file)
    local frame = session.illustration.frame.Slot
    assert(math.abs(frame.size.X / frame.size.Y - 1591 / 898) < .00001)
    session.page = { theater = true }
    for branch = 1, 3 do draw(session, branch) end
    checkCrop(session.illustration, file)
    assert(imports[file] == 1)
    session.palacePath, session.page = nil, { home = true, railLabels = { [2] = "练习模式" } }
    draw(session, 2)
    checkCrop(session.illustration, "home-practice.png")
end

local mounts = 0
function screen:modeBackground(texture, meta, canvas, art)
    mounts = mounts + 1
    assert(meta.width == 1591 and meta.height == 898)
    local result = Instance.modeBackground(self, texture, meta, canvas, art)
    checkCrop(result, file)
    return result
end
for _, branch in ipairs({ "moves", "mob", "boss" }) do
    local view = setmetatable({ session = session, screen = screen, flow = { theater = branch } }, View)
    if branch ~= "moves" then view:refreshBackground("targetChoice") end
    view:refreshBackground("scene")
end
assert(imports[file] == 1 and mounts == 3)
print("Theater and practice keep the same crop, edge mask and four ink strokes across menu changes.")

local UI, Locale = require("DreamPalaceUI"), require("ArenaLocale")
local language, available = "en-US", false
local find = StaticFindObject
function StaticFindObject(path)
    if path == "/Script/Engine.Default__KismetInternationalizationLibrary" then
        return { IsValid = valid, GetCurrentLanguage = function() return language end }
    end
    return find(path)
end
function screen:text(label) return Locale.text(label) end
local title, dream = "MenuTitleTheater.png", "MenuTitleDream.png"
local titleWidths = { MenuTitleTheater = 1635, MenuTitleDream = 544, MenuTitleTest = 901,
    MenuTitlePractice = 1098, MenuTitleChallenge = 1214 }
function renderer:ImportFileAsTexture2D(_, path)
    local name = assert(path:match("/(MenuTitle%a+%.png)$"), path)
    assert(not path:find("/UiAssets/", 1, true))
    imports[name] = (imports[name] or 0) + 1
    if not available then return end
    local width, height = assert(titleWidths[name:match("^(.+)%.png$")]), name == title and 962 or 320
    return { IsValid = valid, file = name, Blueprint_GetSizeX = function() return width end,
        Blueprint_GetSizeY = function() return height end }
end
Locale.refresh(true)
assert(UI.heading(screen, "剧院", screen.canvas) == "Theater" and not imports[title])
language = "zh-CN"
Locale.refresh(true)
assert(UI.heading(screen, "剧院", screen.canvas) == "剧院" and imports[title] == 1)
available = true
local theater = UI.heading(screen, "剧院", screen.canvas)
local other = UI.heading(screen, "浊梦", screen.canvas)
assert(theater.texture.file == title and other.texture.file == dream)
for _, heading in ipairs({ theater, other }) do
    assert(heading.Slot.position.X == 110 and heading.Slot.position.Y == 42)
    assert(heading.Slot.size.Y == 102 and math.abs(heading.Slot.size.X - 173.4) < .1)
end
assert(UI.heading(screen, "剧院", screen.canvas).texture == theater.texture and imports[title] == 2)

-- Render the actual setup page. A working title lookup alone cannot catch a page
-- bypassing the image renderer and drawing an ordinary text label instead.
function FName(name) return name end
UI.footer = noop
local view = setmetatable({
    screen = screen, session = { buttons = { { SetFocus = noop } } },
    router = { IsUIKeyHeld = function() return false end },
    removeLayer = noop, refreshBackground = noop, drawOverview = noop, drawScene = noop,
    focus = noop, revealChoice = noop, refreshFields = noop, refreshDetail = noop,
}, View)
local function renderHeading(mode, page, branch)
    local output
    function screen:panel()
        local layer = widget()
        function layer:AddChildToCanvas(child)
            assert(not output)
            output = child
            return child.Slot
        end
        return layer
    end
    function screen:text(label)
        assert(not output)
        output = Locale.text(label)
        return output
    end
    view.flow = { model = { settings = { mode = mode } }, page = page, theater = branch }
    view:render()
    return assert(output)
end
for _, row in ipairs({ { "training", "MenuTitleTest", "测试场", "Training Ground" },
        { "practice", "MenuTitlePractice", "练习模式", "Practice" },
        { "challenge", "MenuTitleChallenge", "挑战模式", "Challenges" } }) do
    local mode, name, chinese, english = table.unpack(row)
    available = false
    assert(renderHeading(mode, "overview") == chinese)
    available = true
    local image = renderHeading(mode, "overview")
    assert(type(image) == "table" and image.texture.file == name .. ".png", mode)
    assert(image.Slot.position.X == 110 and image.Slot.position.Y == 42)
    assert(image.Slot.size.Y == 102 and math.abs(image.Slot.size.X - 102 * titleWidths[name] / 320) < .001)
    assert(renderHeading(mode, "scene") == "场景")
    assert(renderHeading(mode, "overview").texture == image.texture and imports[name .. ".png"] == 2)
    language = "en-US"
    Locale.refresh(true)
    assert(renderHeading(mode, "overview") == english)
    language = "zh-CN"
    Locale.refresh(true)
end
assert(renderHeading("practice", "scene", "moves") == "场地选择")
