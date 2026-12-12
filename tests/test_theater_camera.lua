local Camera = dofile("src/theater/TheaterCamera.lua")
local ENABLE, HOLD = "PBZ.PhotoMode.Enable", "PBZ.PhotoMode.HoldTimeDilation"
local PROXY, FREEZE, NIAGARA = "PBZ.PhotoMode.Proxy.Enable", "PBZ.PhotoMode.FreezeTimeDilation",
    "PBZ.PhotoMode.NiagaraSkipTickSeconds"
local ADVANCE_TAG = "PBZTheaterAdvance"
local RIGHT_BACK, MOUSE_TAG = "PBZ.UI.RightClickBack", "PBZTheaterMouseLook"
local function object(fields)
    fields.IsValid = function(self) return not self.invalid end
    return fields
end

local function fixture(initialEnable)
    local values = { [ENABLE] = initialEnable, [HOLD] = .33, [PROXY] = 1, [FREEZE] = .0001, [NIAGARA] = .0001,
        [RIGHT_BACK] = 1,
        ["PBZ.PhotoMode.Allow"] = 1,
        ["PBZ.PhotoMode.Block.Combat"] = 0, ["PBZ.PhotoMode.Block.Boss"] = 0 }
    local photo = object({
        GetFullName = function() return "test.Photo" end,
        IsPhotoModeActive = function(self) return self.active == true end,
        GetSession = function(self) return self.session end,
        EnterPhotoModeDirect = function(self) self.requested = true; return not self.deny end,
        RequestExit = function(self) self.active = false; self.exitRequested = true end,
    })
    local controller = object({})
    local system = object({
        GetConsoleVariableFloatValue = function(_, name) return values[name] end,
        ExecuteConsoleCommand = function() error("retail console command does not change the photo gate") end,
    })
    local tagName = "PBZTheaterPhoto"
    local settings = object({
        writes = { [ADVANCE_TAG] = {}, [tagName] = {}, [MOUSE_TAG] = {} },
        SetConsoleVariableTagged = function(self, name, value, tag)
            assert(type(value) == "string" and ((name == ENABLE and tag == tagName)
                or ((name == PROXY or name == FREEZE or name == NIAGARA) and tag == ADVANCE_TAG)
                or (name == RIGHT_BACK and tag == MOUSE_TAG)))
            if self.reject or self.rejectName == name then return end
            local record = self.writes[tag][name] or { previous = values[name] }
            record.value = assert(tonumber(value))
            self.writes[tag][name] = record
            if not (self.higherPriority and name == RIGHT_BACK) then values[name] = record.value end
        end,
        HasConsoleVariablesWithTag = function(self, tag)
            return next(self.writes[tag]) ~= nil
        end,
        UnsetConsoleVariablesWithTag = function(self, tag)
            if self.rejectRestore then return end
            for name, record in pairs(self.writes[tag]) do
                if values[name] == record.value then values[name] = record.previous end
            end
            self.writes[tag] = {}
        end,
    })
    local class = object({ GetSuperStruct = function()
        return object({ GetFName = function()
            return { ToString = function() return "GameInstanceSubsystem" end }
        end })
    end })
    local library = object({ GetGameInstanceSubsystem = function(_, ctx, requestedClass)
        assert(ctx == controller and requestedClass == class)
        return photo
    end })
    local globals = { ["/Script/Engine.Default__KismetSystemLibrary"] = system,
        ["/Script/ProjectPBZ.Default__PBZBlueprintFunctionLibrary"] = settings,
        ["/Script/ProjectPBZ.PBZPhotoModeSubsystem"] = class,
        ["/Script/Engine.Default__SubsystemBlueprintLibrary"] = library }
    StaticFindObject = function(path) return globals[path] end
    FName = function(value) return value end
    return assert(Camera.new(controller)), controller, values, photo, settings
end

local session, controller, values, photo, system = fixture(0)
assert(session:enable() and values[ENABLE] == 1)
photo.deny = true
assert(not session:freeze() and photo.requested)
photo.deny = false
assert(session:freeze() and not session:isPhotoActive())
photo.active = true
assert(session:isPhotoActive() and not session:freeze())
assert(session:close() and photo.exitRequested)
assert(values[HOLD] == .33 and values[ENABLE] == 0)
assert(session:close() and not session:isPhotoActive())

session, controller, values, photo = fixture(1)
photo.active = true
assert(not session:enable() and not photo.exitRequested)
photo.active = false
values["PBZ.PhotoMode.Allow"] = 0
assert(not session:enable() and values[ENABLE] == 1)
values["PBZ.PhotoMode.Allow"] = 1
assert(session:enable())
values[HOLD] = .75
assert(session:close() and values[HOLD] == .75 and values[ENABLE] == 1)

session, controller, values, photo, system = fixture(0)
system.reject = true
assert(not session:enable() and values[ENABLE] == 0 and not session:freeze())
system.reject = false
assert(session:enable())
controller.invalid, photo.invalid = true, true
system.rejectRestore = true
assert(not session:close())
system.rejectRestore = false
assert(session:close() and values[ENABLE] == 0 and values[HOLD] == .33)

session, controller, values, photo, system = fixture(0)
assert(session:enable())
system.rejectName = FREEZE
assert(not session:configureAdvance() and values[PROXY] == 1 and values[FREEZE] == .0001)
assert(not system:HasConsoleVariablesWithTag(ADVANCE_TAG) and values[ENABLE] == 1)
system.rejectName = nil
assert(session:configureAdvance() and session:configureAdvance())
assert(values[PROXY] == 0 and values[FREEZE] == 1 and values[NIAGARA] == 0)
assert(session:advanceSession() == nil)
photo.active = true
assert(session:advanceSession() == nil and not session:configureAdvance())
photo.session = object({})
assert(session:advanceSession() == photo.session)
photo.active = false
assert(session:releaseAdvance() and session:advanceSession() == nil)
assert(values[ENABLE] == 1 and values[PROXY] == 1 and values[FREEZE] == .0001 and values[NIAGARA] == .0001)
assert(session:configureAdvance())
system.rejectRestore = true
assert(not session:releaseAdvance())
system.rejectRestore = false
assert(session:close() and values[ENABLE] == 0 and not system:HasConsoleVariablesWithTag(ADVANCE_TAG))

session, controller, values, photo, system = fixture(0)
assert(not session:configureMouseLook() and not session:canDragRight())
assert(session:enable() and session:configureAdvance() and session:configureMouseLook())
assert(session:canDragRight() and values[RIGHT_BACK] == 0 and system:HasConsoleVariablesWithTag(MOUSE_TAG))
assert(session:configureMouseLook())
photo.active = true
assert(session:canDragRight() and not session:configureMouseLook())
photo.active = false
values[RIGHT_BACK] = 2 -- A higher-priority change now wins.
assert(not session:canDragRight() and not session:configureMouseLook())
assert(session:releaseMouseLook() and values[RIGHT_BACK] == 2 and not system:HasConsoleVariablesWithTag(MOUSE_TAG))
assert(session:releaseMouseLook() and system:HasConsoleVariablesWithTag(ADVANCE_TAG))
assert(session:configureMouseLook() and values[RIGHT_BACK] == 0)
system.rejectRestore = true
assert(not session:releaseMouseLook() and not session:canDragRight())
system.rejectRestore = false
assert(session:close() and values[RIGHT_BACK] == 2 and values[ENABLE] == 0)

session, controller, values, photo, system = fixture(1)
assert(session:enable())
values[RIGHT_BACK] = 0
assert(session:configureMouseLook() and session:canDragRight() and not system:HasConsoleVariablesWithTag(MOUSE_TAG))
assert(session:releaseMouseLook() and not session:canDragRight() and values[RIGHT_BACK] == 0)
values[RIGHT_BACK] = 1
system.rejectName = RIGHT_BACK
assert(not session:configureMouseLook() and not session:canDragRight() and values[RIGHT_BACK] == 1)
system.rejectName, system.higherPriority = nil, true
assert(not session:configureMouseLook() and not system:HasConsoleVariablesWithTag(MOUSE_TAG))
system.higherPriority = false
assert(session:configureMouseLook() and session:canDragRight() and values[RIGHT_BACK] == 0)
assert(session:close() and session:close() and not session:canDragRight() and values[RIGHT_BACK] == 1)
session, controller, values, photo = fixture(1)
assert(session:enable())
photo.active = true -- The player entered through the native key.
assert(session:isPhotoActive() and session:close() and not photo.exitRequested)
session, controller, values, photo = fixture(1)
assert(session:enable() and session:freeze())
photo.active = true
assert(session:isPhotoActive())
photo.active = false
assert(not session:isPhotoActive())
photo.active = true -- A later native session must retain its own exit.
assert(session:isPhotoActive() and session:close() and not photo.exitRequested)
print("theater camera lifecycle passed")
