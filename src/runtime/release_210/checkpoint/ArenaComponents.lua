local Components = {}
local Integrity = require("ArenaPakIntegrity")
local core, hud = "PBZArenaCore", "PBZArenaStatusHud"
local entries = {
    {core, core, "演武核心组件", "/Game/PBZArenaLimits/GE_YanwuCoreMarkerR8.GE_YanwuCoreMarkerR8_C"},
    {hud, "PBZArenaStatusHudR4", "异常状态条界面", "/Game/PBZArenaHud/WBP_ArenaStatusPanel.WBP_ArenaStatusPanel_C"},
    {hud, "PBZArenaHudDataR4", "异常状态条读数", "/Game/PBZArenaHud/BP_ArenaStatusReader.BP_ArenaStatusReader_C"},
}
local source = require("PBZRuntimePath").source(debug.getinfo(1, "S").source)
local filePath = source:gsub("\\", "/"):gsub("^@", "")
local start = filePath:lower():find("/platform/[^/]+/ue4ss/mods/pbztestarena/scripts/arenacomponents%.lua$")
local root = start and filePath:sub(1, start - 1)
local order = {".pak", ".utoc", ".ucas"}
local function readClass(path)
    local sys = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local soft = sys:Conv_SoftClassPathToSoftClassRef(sys:MakeSoftClassPath(path))
    local class = sys:LoadClassAsset_Blocking(soft)
    if class and class:IsValid() and not class:HasAnyFlags(0x08023600)
        and class:GetFullName():match("^%S+ (.+)$") == path then
        return true
    end
end

function Components.inspect(folder, verify, resolve)
    local missing, summary = {}, {}
    for _, entry in ipairs(entries) do
        local parts = {}
        for _, ext in ipairs(order) do
            local name = entry[2] .. ext
            local good, reason = verify(folder .. "/" .. entry[1] .. "/" .. name, name)
            if not good then parts[#parts+1] = ext .. " " .. (reason or "缺失") end
        end
        if #parts > 0 then
            missing[#missing+1] = entry[3] .. " · " .. entry[2] .. " " .. table.concat(parts, "/")
            summary[#summary+1] = entry[3] .. "　" .. table.concat(parts," / ")
        else
            local ok, loaded = pcall(resolve, entry[4])
            if not ok or not loaded then
                missing[#missing+1] = entry[3] .. " · " .. entry[2] .. " 未挂载"
                summary[#summary+1] = entry[3] .. "　未挂载"
            end
        end
    end
    return missing,summary
end

Components.errorPrefix = "演武组件检查失败"
function Components.requireReady()
    local header = Components.errorPrefix .. "，请退出并用同版安装器修复。"
    if not root then error(header .. "\n无法定位演武的游戏资源目录。", 0) end
    local missing, summary = Components.inspect(root .. "/ProjectPBZ/Content/Paks/~mods", Integrity.check, readClass)
    if #missing > 0 then
        print("[PBZArenaComponents] " .. table.concat(missing, "\n") .. "\n")
        local lines = {header}
        for i=1,math.min(#summary,3) do lines[#lines+1]=summary[i] end
        lines[#lines+1]=("共 %d 组，文件名见 UE4SS 日志。"):format(#summary)
        error(table.concat(lines,"\n"), 0)
    end
end

function Components.managementRows(inventory)
    local rows = {{id="statusHud", name="异常状态条", kind="feature"}}
    local managed = {}
    for _, entry in ipairs(entries) do
        managed[(entry[1] .. "/" .. entry[2]):lower()] = true
        if entry[1] ~= hud then rows[#rows+1] = {
            id=entry[2], name=entry[3], kind="corePak", label="核心组件 · 锁定", protected=true,
        } end
    end
    for _, row in ipairs(inventory or {}) do
        if not managed[row.id:gsub("\\", "/"):lower()] then rows[#rows+1] = row end
    end
    return rows
end

function Components.enabled(id)
    if id=="statusHud" then return require("DisplayPreferences").statusHudEnabled() end
end

function Components.setEnabled(id, enabled)
    if id=="statusHud" and type(enabled)=="boolean" then
        return require("DisplayPreferences").setStatusHudEnabled(enabled)
    end
    return false, "核心组件必须保持启用。"
end
return Components
