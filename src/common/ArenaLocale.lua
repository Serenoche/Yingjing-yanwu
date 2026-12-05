local Locale = {}
local libraryPath = "/Script/Engine.Default__KismetInternationalizationLibrary"
local language = "zh"
local lastRead
local english

local function readGameLanguage()
    local library = StaticFindObject(libraryPath)
    if not library or not library:IsValid() then return end
    local value = library:GetCurrentLanguage()
    if value and type(value) ~= "string" then value = value:ToString() end
    return value
end

-- Called from the game thread while the title is active or a menu is opening.
-- Keep the last language if the engine library is temporarily unavailable.
function Locale.refresh(force)
    local now = os.time()
    if not force and lastRead == now then return language end
    lastRead = now
    local ok, tag = pcall(readGameLanguage)
    local primary, suffix
    if ok and type(tag) == "string" then primary, suffix = tag:lower():match("^([a-z]+)(.*)$") end
    if suffix and suffix ~= "" and not suffix:match("^[-_][a-z0-9]") then return language end
    if primary then language = primary == "en" and "en" or "zh" end
    return language
end

function Locale.isEnglish()
    return language == "en"
end

function Locale.text(source)
    if language ~= "en" or type(source) ~= "string" or not source:find("[\128-\255]") then return source end
    english = english or require("ArenaLocaleEnglish")
    local translation = english[source]
    if translation then return translation end
    local rank, cycle = source:match("^(.+)（(%d+)）$")
    if rank and english[rank] then return ("%s (%s)"):format(english[rank], cycle) end
    return source
end

function Locale.format(source, ...)
    return Locale.text(source):format(...)
end

function Locale.ftext(source)
    return FText(Locale.text(source))
end

return Locale
