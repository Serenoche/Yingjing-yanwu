local Locale = require("ArenaLocale")
-- Passive native HUD for the practice controls.
local Hud, current = { toggleKey = "F4" }, nil
local gameLayer
local LIB = "/Script/ProjectPBZ.Default__PBZBlueprintFunctionLibrary"
local WRAPPERS = { SafeZone = true, SizeBox = true, ScaleBox = true, Border = true }
local function valid(o) return o ~= nil and type(o.IsValid) == "function" and o:IsValid() end
local function unwrap(o)
    if o and type(o.IsValid) ~= "function" then
        local get = o.get or o.Get
        if type(get) == "function" then return get(o) end
    end
    return o
end
local function check(o, message) o = unwrap(o); assert(valid(o), message); return o end
local function required(path) return check(StaticFindObject(path), "missing practice HUD interface: " .. path) end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function make(kind, outer)
    local o=check(StaticConstructObject(required("/Script/UMG."..kind),outer),"cannot create practice HUD "..kind)
    o:SetVisibility(3); return o
end
local function rootOf(layout)
    local root=check(check(layout.WidgetTree,"practice HUD has no tree").RootWidget,"practice HUD has no root")
    local seen={}
    for _=1,8 do
        local kind=root:GetClass():GetFName():ToString()
        assert(not seen[root:GetAddress()],"practice HUD root cycle"); seen[root:GetAddress()]=true
        if kind=="Overlay" or kind=="CanvasPanel" then return root,kind end
        assert(WRAPPERS[kind],"unsupported practice HUD root: "..kind)
        root=check(root:GetContent(),"practice HUD root content missing")
    end
    error("practice HUD root exceeds depth")
end
-- A native layout can remove an owned child without destroying its UObject.
-- Rebuild detached or partly constructed trees, rather than trusting IsValid.
local function intact(session,layout,root,controller,world)
    if not same(session.layout,layout) or not same(session.root,root)
        or not same(session.controller,controller) or not same(session.world,world)
        or not valid(session.panel) or not same(unwrap(session.panel:GetParent()),root)
        or not valid(session.border) or not same(unwrap(session.border:GetParent()),session.panel)
        or not valid(session.body) or not same(unwrap(session.body:GetParent()),session.border)
        or type(session.labels)~="table" or #session.labels~=7 then return false end
    for index=1,7 do
        local label=session.labels[index]
        if not valid(label) or not same(unwrap(label:GetParent()),session.body) then return false end
    end
    return true
end
function Hud.close()
    if current and valid(current.panel) then pcall(current.panel.RemoveFromParent,current.panel) end
    current=nil
end
function Hud.hide()
    if not current or current.covered or not valid(current.panel) then return end
    if pcall(current.panel.SetVisibility, current.panel, 1) then
        current.covered = true
    else
        Hud.close()
    end
end
function Hud.update(controller,state,target)
    controller=check(controller,"practice HUD controller missing")
    local world=check(controller:GetWorld(),"practice HUD world missing")
    local layout=check(required(LIB):GetUILayOut(controller),"practice HUD layout missing")
    assert(same(unwrap(layout:GetOwningPlayer()),controller) and same(unwrap(layout:GetWorld()),world),"practice HUD owner mismatch")
    gameLayer=gameLayer or {TagName=FName("UI.Layer.Game")}
    if layout:HasModal() or layout:HasWidgetAboveLayer(gameLayer,true) then
        if current and (not same(current.controller,controller) or not same(current.world,world)
            or not same(current.layout,layout)) then Hud.close() end
        Hud.hide()
        return true
    end
    local root,kind=rootOf(layout)
    if current and not intact(current,layout,root,controller,world) then Hud.close() end
    if not current then
        local panel=make("SizeBox",root); panel:SetWidthOverride(286)
        current={panel=panel,controller=controller,world=world,layout=layout,root=root,labels={}}
        local border=make("Border",panel);current.border=border
        border:SetBrushColor({R=.025,G=.03,B=.035,A=.82})
        border:SetPadding({Left=12,Top=10,Right=12,Bottom=10});panel:SetContent(border)
        local body=make("VerticalBox",border);current.body=body;border:SetContent(body)
        for index=1,7 do
            local text=make("TextBlock",body)
            local font=text.Font; font.Size=index==1 and 18 or 14; text:SetFont(font)
            text:SetColorAndOpacity({SpecifiedColor={R=.95,G=.85,B=.57,A=1},ColorUseRule=0})
            text:SetAutoWrapText(true);text.WrapTextAt=262
            body:AddChildToVerticalBox(text):SetPadding({Left=0,Top=2,Right=0,Bottom=3})
            current.labels[index]=text
        end
        local slot
        if kind=="CanvasPanel" then
            slot=root:AddChildToCanvas(panel)
            slot:SetAnchors({Minimum={X=1,Y=0},Maximum={X=1,Y=0}})
            slot:SetAlignment({X=1,Y=0});slot:SetPosition({X=-20,Y=88});slot:SetAutoSize(true)
        else
            slot=root:AddChildToOverlay(panel);slot:SetHorizontalAlignment(3);slot:SetVerticalAlignment(1)
            slot:SetPadding({Left=0,Top=88,Right=20,Bottom=20})
        end
    end
    local theater = state.theater
    if theater then
        local mode = ({ moves = "招式演示", mob = "杂兵演示", boss = "首领演示" })[theater.kind]
        local selected = type(theater.move) == "table" and theater.move.name or theater.move
        local lines = {
            Locale.text("剧院") .. " · " .. Locale.text(mode),
            Locale.text("F3 切速") .. " · " .. Locale.text(theater.speed or "战斗速度 1×"),
            Locale.text(theater.photoReady and "F7 拍照 · P 推进" or "F7 重试拍照"),
            theater.kind ~= "moves" and (Locale.text("F4 处决") .. " · " .. Locale.text(theater.execution and "开启" or "关闭")) or "",
            theater.kind == "boss" and Locale.text("F2 选招 · F5 播放") or "",
            theater.kind == "boss" and Locale.text("F6 更换首领") or "",
            Locale.text(theater.notice or selected or ""),
        }
        if theater.interactionHint then
            lines[4] = Locale.text("F4 互动处决 · 循环中")
            lines[5] = Locale.text(theater.interactionHint)
        elseif theater.exactExecution then
            lines[4] = lines[4] .. " · " .. Locale.text("近身按处决键")
        elseif theater.kind == "mob" then
            local unit = theater.target
            local ai = unit and (unit.engaging and "接战中" or unit.ai and "开启" or "关闭") or "—"
            local currentUnit = unit and ("#%d  %s"):format(unit.id, Locale.text(unit.name)) or Locale.text("未选择目标")
            lines[1] = lines[1] .. ("  %d/%d"):format(theater.count, theater.limit)
            lines[4] = lines[4] .. "    F5 AI · " .. Locale.text(ai)
            lines[5] = Locale.text("F6 选杂兵 · F8 召唤") .. "\n" .. Locale.format("待召唤 · %s", Locale.text(theater.pending))
            lines[6] = Locale.text("F9 切换单位 · F10 清除") .. "\n" .. currentUnit
        end
        for index, line in ipairs(lines) do
            current.labels[index]:SetText(FText(line))
            current.labels[index]:SetVisibility(line ~= "" and 3 or 1)
        end
        current.theater = true
        current.panel:SetVisibility(3)
        current.covered = false
        return true
    end
    if current.theater then
        for index = 1, 6 do current.labels[index]:SetVisibility(3) end
        current.theater = nil
    end
    local function value(name) return Locale.text(state[name] and "开启" or "关闭") end
    local protection=({off="关闭",no_damage="无伤模式",invulnerable="无敌模式"})[state.damageMode or (state.invulnerable and "invulnerable" or "off")] or "关闭"
    local lines = {
        Locale.format("练习模式　%s 隐藏", Hud.toggleKey),
        Locale.format(state.moveName and "F5  出招　%s" or "F5  敌人 AI　%s", value("ai")),
        Locale.format("F6  回血／锁血　%s", value("enemyRegen")),
        Locale.format("F7  无伤模式　%s", Locale.text(protection)),
        Locale.format("F8  无限大招　%s", value("infiniteUltimate")),
        Locale.format("F9  无限暗源　%s", value("infiniteSpiritShadow")),
    }
    for index,text in ipairs(lines) do current.labels[index]:SetText(FText(text)) end
    local linesBelow = {}
    if state.moveControls then
        linesBelow[#linesBelow + 1] = Locale.text("F2  招式练习")
        if state.moveName then
            linesBelow[#linesBelow + 1] = Locale.text(state.moveName)
            linesBelow[#linesBelow + 1] = Locale.text(state.moveStatus or "等待首领就位")
        end
    end
    if state.lastError then linesBelow[#linesBelow + 1] = Locale.text(state.lastError)
    elseif not state.moveControls and state.damageMode == "no_damage" then
        linesBelow[#linesBelow + 1] = Locale.text("无伤模式：开启时补满，保留普通受击／击退")
    end
    local note = table.concat(linesBelow, "\n")
    current.labels[7]:SetText(FText(note))
    current.labels[7]:SetVisibility(note~="" and 3 or 1)
    current.panel:SetVisibility(3)
    current.covered=false
    return true
end
return Hud
