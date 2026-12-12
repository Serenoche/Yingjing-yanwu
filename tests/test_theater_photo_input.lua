package.path = "src/theater/?.lua;" .. package.path
local key = { P = false, Escape = false }
local ui = { P = false, Escape = false }
local justPressed = false
local function object(methods)
    methods.IsValid = function() return true end
    return methods
end

local controller = object({
    IsInputKeyDown = function(_, value) return key[value.KeyName:ToString()] end,
    WasInputKeyJustPressed = function() return justPressed end,
})
local router = object({ IsUIKeyHeld = function(_, value) return ui[value.KeyName:ToString()] end })
local library = object({ GetLocalPlayerSubsystem = function() return router end })
function FName(name) return { ToString = function() return name end } end

local rows, assets = {}, {}
for index = 1, 2 do
    local row = { KeyboardInputTypeInfo = { Key = { KeyName = FName("P") } } }
    rows[index] = row
    assets[index] = object({ FindRow = function(_, name) assert(name == "CameraBack"); return row end })
end
function StaticFindObject(path)
    if path:find("Default__SubsystemBlueprintLibrary", 1, true) then return library end
    if path:find("PBZUIActionRouterBase", 1, true) then return router end
    return path:find("DT_PBZUniversalActions", 1, true) and assets[1] or assets[2]
end

local Input = require("TheaterPhotoInput")
local input = assert(Input.new(controller))
for _, row in ipairs(rows) do assert(row.KeyboardInputTypeInfo.Key.KeyName:ToString() == "Escape") end
assert(not input:held())

-- A press and release between polls can leave only a just-pressed edge.
justPressed = true
assert(input:held())
assert(not input:held())
assert(not input:held())
justPressed = false
assert(not input:held())
justPressed = true
assert(input:held() and not input:held())
justPressed = false
assert(not input:held())

-- A held key can reach either native input layer, including UI-only focus.
ui.P = true
assert(input:held() and input:held())
ui.P, justPressed = false, true
assert(not input:held())
justPressed, key.P = false, true
assert(input:held())
key.P, ui.Escape = false, true
assert(not input:held() and input:exitHeld())
assert(input:close())
for _, row in ipairs(rows) do assert(row.KeyboardInputTypeInfo.Key.KeyName:ToString() == "P") end
print("Photo input preserves taps between frame polls and restores the return binding.")
