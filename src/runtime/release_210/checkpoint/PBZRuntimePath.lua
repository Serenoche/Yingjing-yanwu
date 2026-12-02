local RuntimePath = {}
local resolvedRoot, entryRoot, installedRoot, samePath
local scriptsSuffix = "/platform/steam/ue4ss/Mods/PBZTestArena/Scripts"

local function normalize(path)
    if type(path) ~= "string" then return nil end
    path = path:gsub("\\", "/"):gsub("^//%?/([A-Za-z]:/)", "%1")
    if not path:match("^[A-Za-z]:/") or path:sub(3):find(":", 1, true)
        or path:find('[%z\1-\31\127<>"|*?]') or path:find("//", 1, true) then return nil end
    for part in path:sub(4):gmatch("[^/]+") do
        if part:match("[. ]$") then return nil end
    end
    return path
end

local function matchesTail(path, tail)
    return path:sub(-#tail):lower() == tail:lower()
end

local function sourcePath(source)
    return type(source) == "string" and source:sub(1, 1) == "@" and normalize(source:sub(2)) or nil
end

local function loadSibling(path)
    local searcher = package.searchers and package.searchers[1]
    if type(searcher) == "function" then
        -- The bundled UE4SS searcher can read a wide path. Verify its selected
        -- file before executing it because it also searches the shared folder.
        local found, loader = pcall(searcher, "IntegratedConfig")
        if found and type(loader) == "function" then
            local selected = sourcePath(debug.getinfo(loader, "S").source)
            if selected and selected:lower() == path:lower() then return pcall(loader) end
        end
    end
    local loader = loadfile(path)
    if loader then return pcall(loader) end
    return false
end

function RuntimePath.configure(source)
    local main = sourcePath(source)
    local configPath = main and main:match("^(.+/)[^/]+$")
    if not configPath then return true end
    configPath = configPath .. "IntegratedConfig.lua"
    local loaded, config = loadSibling(configPath)
    if not loaded or type(config) ~= "table" then
        if type(source) == "string" and source:find("[\128-\255]") then
            return false, "无法读取当前安装的演武配置"
        end
        return true
    end
    if config.asciiEntryRoot == nil then return true end
    local configSource = sourcePath(config.asciiConfigSource)
    local tail = scriptsSuffix .. "/main.lua"
    if not matchesTail(main, tail) or not configSource or configSource:lower() ~= configPath:lower() then
        return false, "无法确认演武配置来自当前安装"
    end
    local live = main:sub(1, -#tail-1)
    local entry, installed = normalize(config.asciiEntryRoot), normalize(config.asciiInstallRoot)
    local token = config.asciiEntryToken
    if config.platform ~= "steam" or not entry or entry:find("[\128-\255]") or not installed
        or not installed:find("[\128-\255]") or type(token) ~= "string" or #token ~= 32 or token:find("[^a-f0-9]") then
        return false, "英文联接配置无效"
    end
    if live:lower() ~= entry:lower() and live:lower() ~= installed:lower() then
        return false, "当前游戏目录与演武安装不匹配"
    end

    local scripts = entry .. scriptsSuffix
    local file = io.open(scripts .. "/IntegratedConfig.lua", "rb")
    if not file then return false, "英文联接没有指向本次安装" end
    local text = file:read(8192)
    file:close()
    local marker = '\n    asciiEntryToken = "' .. token .. '",'
    if not text or not text:find(marker, 1, true) then return false, "英文联接没有指向本次安装" end

    local compare = package.loadlib(scripts .. "/PBZPathIdentity.dll", "PBZSamePath")
    if not compare or compare(live, installed) ~= true or compare(installed, entry) ~= true then
        return false, "英文联接的真实位置已变化，或无法验证目录"
    end
    resolvedRoot, entryRoot, installedRoot, samePath = live, entry, installed, compare
    return true
end

function RuntimePath.assertCurrent()
    if samePath then assert(samePath(installedRoot, entryRoot) == true, "英文联接目标已变化，请退出游戏检查安装") end
end

local function replaceRoot(path, original, replacement)
    if path:sub(1, #original + 1):lower() == (original .. "/"):lower() then
        return replacement .. path:sub(#original + 1)
    end
    return path
end

function RuntimePath.source(source)
    if not entryRoot or type(source) ~= "string" or source:sub(1, 1) ~= "@" then return source end
    local path = normalize(source:sub(2))
    if not path then return source end
    return "@" .. replaceRoot(path, resolvedRoot, entryRoot)
end

function RuntimePath.providerPath(path)
    if not entryRoot then return path end
    return replaceRoot(path, entryRoot, installedRoot)
end

return RuntimePath
