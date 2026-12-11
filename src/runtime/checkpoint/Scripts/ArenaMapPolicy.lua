-- Use the game's instance-local tab lock before a tab can be activated.
-- Tab and back bindings are scoped to the owned system screen instance.
local Scene = require("SceneArena")
local Policy, Session = {}, {}
Session.__index = Session
local ROOT = "/Script/ProjectPBZ.PBZSystemScreenWidget"
local TABS = "/Script/ProjectPBZ.PBZTabListWidgetBase"
local GAMEPLAY = "/Script/Engine.Default__GameplayStatics"
local FORBIDDEN = 0x08023630
local MAP = "Map"
local SYSTEM_SCREEN = "W_Systembase_C"
local SYSTEM_DESTRUCT = "/Game/PBZContent/UI/UINew/System/W_Systembase.W_Systembase_C:Destruct"
local SYSTEM_TABS = { MAP, "Quest", "Character", "Inventory", "Literature", "System" }
local COLLAPSED = 1
local HOOKS = { ROOT .. ":InitWidget", ROOT .. ":OpenByTabID", ROOT .. ":SelectTab", TABS .. ":RegisterTabs" }
local owners = {} -- only owned current-instance locks, never shared descriptors.
local function valid(v) return v ~= nil and type(v.IsValid) == "function" and v:IsValid() end
local function name(v) return type(v) == "string" and v or (v and v:ToString() or "") end
local function unwrap(v)
    if v then local ok, result = pcall(function() return v:get() end); if ok then return result end end
    return v
end
local function clean(v) return valid(v) and not v:HasAnyFlags(FORBIDDEN) end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress() == b:GetAddress() end
local function world(v)
    if not valid(v) then return end
    local actual = Scene.runtimeWorld(v)
    return valid(actual) and actual:GetAddress() or nil
end
local function uiWorld(v)
    if not valid(v) then return end
    local actual = v:GetWorld() -- UWidget UObject native virtual, not LuaAActor outer-world helper.
    return valid(actual) and actual:GetAddress() or nil
end
local function locked(tabs, tab)
    local ids = tabs.LockedIDs
    assert(ids ~= nil, "original tab lock array is unavailable")
    for index = 1, #ids do if name(ids[index]):lower() == tab:lower() then return true end end
    return false
end
local function buttonsReady(tabs)
    local ids=tabs.TabButtonIDs
    if ids==nil then return false end
    for index=1,#ids do
        if not clean(tabs:GetTabButtonBaseByID(FName(name(ids[index])))) then return false end
    end
    return true
end
local function removeEarlyLock(tabs, tab)
    local ids,remaining=tabs.LockedIDs,{}
    -- Convert each name into an independent Lua string before Empty reallocates
    -- the native array. Keep order, duplicates, case and FName number suffixes.
    for index=1,#ids do
        local value=name(ids[index]);if value:lower()~=tab:lower()then remaining[#remaining+1]=value end
    end
    ids:Empty()
    for index,value in ipairs(remaining)do ids[index]=FName(value)end
end
function Session:active()
    if self.closed then return false, "policy closed" end
    local ok, active = pcall(self.gate)
    if not ok or active ~= true then return false, "private admission ended" end
    if not clean(self.pawn) or self.pawn:GetAddress() ~= self.pawnId or world(self.pawn) ~= self.world then
        return false, "private pawn changed worlds"
    end
    if not clean(self.controller) then return false, "controller not ready" end
    if self.possession then
        -- The streamed pawn establishes the live world. Its possessing local
        -- controller can have a different outer package in the UE4SS wrapper.
        return same(unwrap(self.controller:K2_GetPawn()), self.pawn), "controller does not possess private pawn"
    end
    return world(self.controller) == self.world and same(self.gameplay:GetPlayerPawn(self.controller,0), self.pawn),
        "controller not in private world"
end
function Session:rootMatches(root)
    return clean(root) and clean(self.rootClass) and root:IsA(self.rootClass)
        and uiWorld(root) == self.world and same(root:GetOwningPlayer(),self.controller)
end
function Session:systemMenuDestruct(context)
    if self.closed then return end
    local root = unwrap(context)
    if not valid(root) then return end
    local id = root:GetAddress()
    local expected = self.openSystemMenus[id]
    if not expected or root:GetFullName() ~= expected then return end
    self.openSystemMenus[id] = nil
    if self:active() and self:rootMatches(root) then
        self.onSystemMenuClosed(self.pawn)
    end
end
function Session:watchSystemMenuClose(root)
    if not self.onSystemMenuClosed then return end
    local ok, failure = pcall(function()
        if name(root:GetClass():GetFName()) ~= SYSTEM_SCREEN then return end
        if not self.systemCloseHook then
            -- The opening root has loaded its blueprint. Its Destruct is the
            -- common exit after both the native pop and the close animation.
            local pre, post = RegisterHook(SYSTEM_DESTRUCT, function(context)
                local done, reason = pcall(self.systemMenuDestruct, self, context)
                if not done then print("[PBZSystemMenu] Close callback failed: " .. tostring(reason) .. "\n") end
            end)
            assert(pre and post, "system menu close hook returned no handles")
            self.hooks[#self.hooks+1] = {path=SYSTEM_DESTRUCT, pre=pre, post=post}
            self.systemCloseHook = true
        end
        self.openSystemMenus[root:GetAddress()] = root:GetFullName()
    end)
    if not ok then print("[PBZSystemMenu] Cannot observe menu close: " .. tostring(failure) .. "\n") end
end
function Session:queueBackBinding(root, opening)
    if name(root:GetClass():GetFName()) ~= SYSTEM_SCREEN then return end
    local address = root:GetAddress()
    local rootName = root:GetFullName()
    local record = self.backBindings[address]
    if not record or record.name ~= rootName then
        for key,old in pairs(self.backBindings) do
            if not clean(old.root) then self.backBindings[key] = nil end
        end
        record = {root=root, name=rootName}
        self.backBindings[address] = record
    end
    if not root:IsActivated() then
        if not opening then return end
        record.bound = nil
    end
    if record.pending or record.bound or record.unavailable then return end
    record.pending = true
    -- OpenByTabID can run in BeforePush, ahead of the menu's activation.
    local scheduled, reason = pcall(ExecuteInGameThread,function()
        record.pending = nil
        if self.closed or self.backBindings[address] ~= record then return end
        local ok, failure = pcall(function()
            if not self:active() or not self:rootMatches(root) or not root:IsActivated()
                or root:GetFullName() ~= record.name then return end
            local original = root.bBindDefaultBackKey
            assert(type(original) == "boolean", "native system back binding is unreadable")
            assert(type(root.ClearBackKey) == "function" and type(root.BindBackKey) == "function",
                "native system back binding is unavailable")
            if record.original == nil then record.original = original end
            record.touched = true
            -- Use the CommonUI Return_Game path, so child pages retain native back priority.
            root:ClearBackKey()
            root.bBindDefaultBackKey = true
            root:BindBackKey()
            record.bound = true
            print("[PBZSystemBack] bound native return\n")
        end)
        if not ok then
            record.unavailable = true
            local restored, why = pcall(self.releaseBackBinding,self,record)
            print("[PBZSystemBack] bind failed: " .. tostring(failure)
                .. (restored and "" or "; cleanup: " .. tostring(why)) .. "\n")
        end
    end)
    if not scheduled then
        record.pending, record.unavailable = nil, true
        print("[PBZSystemBack] scheduling failed: " .. tostring(reason) .. "\n")
    end
end

function Session:releaseBackBinding(record)
    local root = record.root
    if not record.touched or not self:rootMatches(root) or root:GetFullName() ~= record.name then return end
    root:ClearBackKey()
    root.bBindDefaultBackKey = record.original
    if record.original and root:IsActivated() then root:BindBackKey() end
    record.touched = false
end

function Session:recordMatches(record)
    return self:rootMatches(record.root) and record.root:GetAddress() == record.rootId
        and record.root:GetFullName() == record.rootName and same(record.root.TabList,record.tabs)
        and clean(record.tabs) and record.tabs:GetAddress() == record.tabId
        and record.tabs:GetFullName() == record.tabName and uiWorld(record.tabs) == self.world
        and record.tabs:IsA(self.tabClass)
end
function Session:ensureTab(root, tabs, tab, ready)
    local key = tostring(tabs:GetAddress()) .. ":" .. tab
    local prior=owners[key]
    if prior and prior.session~=self and prior.record.tabName==tabs:GetFullName()
        and prior.session.world==self.world then
        -- Never mistake another session's failed-cleanup lock for original
        -- game state. A closed owner must finish undo before this owner begins.
        if prior.session.closed then prior.session:close()end
        if owners[key]==prior then self.status="waiting-for-owned-map-cleanup";return false end
    end
    local record = self.records[key]
    if record and not self:recordMatches(record) then return false end
    if not record then
        record = { root=root, rootId=root:GetAddress(), rootName=root:GetFullName(), tabs=tabs,
            tabId=tabs:GetAddress(), tabName=tabs:GetFullName(), tab=tab, originalLocked=locked(tabs,tab), owned=false }
        self.records[key] = record
    end
    if not locked(tabs,tab) then
        -- Register ownership before a native setter can mutate then fail.
        record.owned = not record.originalLocked
        if record.owned then owners[key]={session=self,record=record}end
        if ready then
            record.nativeApplied=true
            tabs:SetTabRuntimeHidden(FName(tab),true)
        else
            -- Pinned LuaTArray NewIndex extends its real FName array. The
            -- original setter's AddLockedId loop dereferences every button;
            -- only this early native-array guard is safe before all exist.
            local ids=tabs.LockedIDs;ids[#ids+1]=FName(tab);record.early=true
        end
        assert(locked(tabs,tab), "original tab lock was rejected: " .. tab)
    end
    if record.early and ready then
        record.nativeApplied=true;tabs:SetTabRuntimeHidden(FName(tab),true);record.early=nil
    end
    if self.allowed then
        local button = tabs:GetTabButtonBaseByID(FName(tab))
        if clean(button) then
            local visibility = button:GetVisibility()
            if not same(record.button, button) then record.button, record.visibility = button, nil end
            if visibility ~= COLLAPSED then
                record.visibility = visibility
                button:SetVisibility(COLLAPSED)
            end
        end
    end
    return true
end

function Session:ensure(root)
    if not self:active() or not self:rootMatches(root) then return false end
    local tabs = root.TabList
    if not clean(tabs) or not tabs:IsA(self.tabClass) or uiWorld(tabs) ~= self.world then return false end
    local ready = buttonsReady(tabs)
    for _,tab in ipairs(self.hidden) do
        if not self:ensureTab(root, tabs, tab, ready) then return false end
    end
    self.status = self.allowed and "native-tabs-filtered" or "native-map-tab-locked"
    return true, ready
end
function Session:discover(onlyTabs, initial)
    if not self:active() then return end
    for _,root in ipairs(FindAllOf("PBZSystemScreenWidget") or {}) do
        if self:rootMatches(root) and (not onlyTabs or same(root.TabList,onlyTabs)) then
            self:ensure(root)
            if root:IsActivated() then
                if initial then self:watchSystemMenuClose(root) end
                self:queueBackBinding(root,false)
            end
        end
    end
end
function Session:callback(path,context,tabParam)
    if not self:active() then return end
    local object = unwrap(context)
    if path == TABS .. ":RegisterTabs" then
        if clean(object) and object:IsA(self.tabClass) and uiWorld(object) == self.world then self:discover(object) end
    elseif self:rootMatches(object) then
        if path == ROOT .. ":OpenByTabID" or path == ROOT .. ":InitWidget" then
            self:watchSystemMenuClose(object)
        end
        self:ensure(object)
        if path == ROOT .. ":OpenByTabID" then self:queueBackBinding(object,true)
        elseif path == ROOT .. ":InitWidget" and object:IsActivated() then self:queueBackBinding(object,false) end
        if self.allowed and tabParam and not self.allowed[name(unwrap(tabParam)):lower()] then
            tabParam:set(FName(self.defaultTab))
        end
    end
end
local function newPolicy(pawn, gate, controller, defaultTab, alternateTab, onSystemMenuClosed)
    assert(type(gate) == "function", "private map policy requires a live scope gate")
    local gameplay,rootClass,tabClass = StaticFindObject(GAMEPLAY),StaticFindObject(ROOT),StaticFindObject(TABS)
    assert(valid(gameplay) and not gameplay:HasAnyFlags(0x08023600) and clean(rootClass) and clean(tabClass), "native map-tab policy metadata is not ready")
    local hidden = { MAP }
    local allowed
    if defaultTab then
        allowed = { [defaultTab:lower()] = true }
        if alternateTab then allowed[alternateTab:lower()] = true end
        hidden = {}
        for _,tab in ipairs(SYSTEM_TABS) do if not allowed[tab:lower()] then hidden[#hidden+1] = tab end end
    end
    local self = setmetatable({pawn=pawn,pawnId=valid(pawn) and pawn:GetAddress(),world=world(pawn),
        controller=controller or gameplay:GetPlayerController(pawn,0), gameplay=gameplay,rootClass=rootClass,tabClass=tabClass,
        gate=gate,allowed=allowed,defaultTab=defaultTab,possession=controller ~= nil,hidden=hidden,
        onSystemMenuClosed=onSystemMenuClosed,openSystemMenus=onSystemMenuClosed and {},
        records={},hooks={},backBindings={},status="waiting-for-native-system-menu"},Session)
    local active, reason = self:active()
    assert(self.world and active, "map policy cannot own this private player: " .. tostring(reason))
    local ok, why = pcall(function()
        assert(type(RegisterHook) == "function", "native map policy hooks are unavailable")
        for _,path in ipairs({TABS..":SetTabRuntimeHidden",TABS..":RemoveLockedID",
            "/Script/CommonUI.CommonTabListWidgetBase:GetTabButtonBaseByID"})do
            assert(clean(StaticFindObject(path)),"missing original map-tab lock interface: "..path)
        end
        for _,path in ipairs(HOOKS) do
            assert(clean(StaticFindObject(path)), "missing original map-tab entry: " .. path)
            local function dispatch(context, tabParam)
                if self.closed then return end
                local good, failure = pcall(self.callback,self,path,context,
                    (path == ROOT .. ":OpenByTabID" or path == ROOT .. ":SelectTab") and tabParam or nil)
                if not good and not self.lastError then
                    self.lastError=tostring(failure)
                    print("[PBZTestArenaNative] Arena map-tab policy: " .. self.lastError .. "\n")
                end
            end
            -- All four are pinned native UFUNCTIONs. PRE locks the two real
            -- activation entries. RegisterTabs POST re-applies after rebuild.
            local pre,post = RegisterHook(path,dispatch,path == TABS .. ":RegisterTabs" and dispatch or nil)
            assert(pre and post, "native map-tab hook installation returned no handles")
            self.hooks[#self.hooks+1] = {path=path,pre=pre,post=post}
        end
        self:discover(nil,true)
    end)
    if not ok then
        self.lastError=tostring(why)
        local cleaned=self:close()
        -- Return the closed handle when cleanup itself failed, so the caller's
        -- existing retry queue can retain it instead of losing an owned lock.
        if not cleaned then self.status="cleanup-pending";return self end
        error(why,0)
    end
    return self
end

function Policy.new(pawn, gate, controller)
    return newPolicy(pawn, gate, controller)
end

function Policy.only(pawn, controller, gate, defaultTab, alternateTab, onSystemMenuClosed)
    assert(defaultTab == "Character" or defaultTab == "System", "unsupported native tab")
    assert(alternateTab == nil or (defaultTab == "Character" and alternateTab == "System"), "unsupported native tab pair")
    return newPolicy(pawn, gate, controller, defaultTab, alternateTab, onSystemMenuClosed)
end

function Session:update(pawn,now)
    if self.closed or not same(pawn,self.pawn) then return false,"private-map-policy-scope-ended" end
    assert(type(now) == "number" and now > -math.huge and now < math.huge, "map policy clock is unavailable")
    if self.nextAt and now < self.nextAt then return true end
    if not self:active() then return false,"private-map-policy-scope-ended" end
    self.nextAt = now + 1
    -- The engine hooks still check active scope on every menu activation or
    -- rebuild. The periodic repair only needs to validate scope when due.
    local seen = {}
    for _,record in pairs(self.records)do
        if not seen[record.rootId] then self:ensure(record.root); seen[record.rootId] = true end
    end
    return true
end
function Session:close()
    self.closed=true -- late native callbacks are inert even if unregistration fails.
    self.onSystemMenuClosed,self.openSystemMenus=nil,nil
    self.closeError=nil
    for key,record in pairs(self.backBindings) do
        local ok, failure = pcall(self.releaseBackBinding,self,record)
        if ok then self.backBindings[key]=nil else self.closeError=tostring(failure) end
    end
    local remaining = {}
    for key,record in pairs(self.records) do
        local tab = record.tab
        local ok, why = pcall(function()
            if not clean(record.root) or not clean(record.tabs) then return end
            if not self:recordMatches(record) then error("map tab identity/world changed before cleanup") end
            if record.visibility ~= nil then
                local button = record.tabs:GetTabButtonBaseByID(FName(tab))
                if same(button, record.button) and button:GetVisibility() == COLLAPSED then
                    button:SetVisibility(record.visibility)
                end
                record.visibility = nil
            end
            if record.owned and (locked(record.tabs,tab)or record.refreshPending) then
                -- Do NOT call SetTabRuntimeHidden(false): its final force-unlock
                -- would override native descriptor/story locks. This original
                -- remover recomputes those conditions after removing our ID.
                if buttonsReady(record.tabs)then record.tabs:RemoveLockedID(FName(tab))
                else
                    record.refreshPending=record.nativeApplied
                        or clean(record.tabs:GetTabButtonBaseByID(FName(tab)))
                    removeEarlyLock(record.tabs,tab)
                    if record.refreshPending then error("waiting for native Map-button cleanup readiness")end
                end
                assert(not locked(record.tabs,tab), "owned tab lock cleanup was rejected: " .. tab)
            end
        end)
        if not ok then remaining[key]=record;self.closeError=tostring(why)
        elseif owners[key]and owners[key].session==self then owners[key]=nil end
    end
    self.records=remaining
    local hooks={}
    for _,hook in ipairs(self.hooks) do
        local ok, why = pcall(UnregisterHook,hook.path,hook.pre,hook.post)
        if not ok then hooks[#hooks+1]=hook;self.closeError=tostring(why) end
    end
    self.hooks=hooks
    return next(self.records) == nil and next(self.backBindings) == nil and #hooks == 0,self.closeError
end
return Policy
