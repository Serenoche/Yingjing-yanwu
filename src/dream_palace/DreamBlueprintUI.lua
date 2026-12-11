local Locale = require("ArenaLocale")
-- Rendered on the active Dream Palace title canvas. All navigable controls use
-- DreamPalaceUI.button and its native menu hit, focus, glow and sound paths.
local Model = require("DreamBlueprintModel")
local Store = require("DreamBlueprintStore")
local Menu = {}
local PAGE_SIZE = 7
local function short(text, count)
    local tail = utf8.offset(text, count + 1)
    return tail and text:sub(1, tail - 1) .. "…" or text
end
local function fmt(n)
    return tostring(math.tointeger(n) or n)
end
local function errorText(message)
    return tostring(message):gsub("^.-%.lua:%d+:%s*", "")
end
local function menu(v)
    local m = v.session.blueprintEditor
    if m then return m end
    local ok, saved = pcall(Store.loadDraft, v.path)
    m = { plan = ok and saved or Model.demo(), floor = 1, wave = 1, unit = 1,
          stack = {{id="home"}}, clipped = {}, draftNotice = not ok and errorText(saved) or nil }
    v.session.blueprintEditor = m
    return m
end
local function active(m) return m.stack[#m.stack] end
local function redraw(v)
    active(menu(v)).index = v.index or 1
    v:go("blueprint")
end
local function page(v, name, field)
    local m = menu(v)
    active(m).index = v.index or 1
    m.stack[#m.stack + 1] = {id=name, field=field}
    v:go("blueprint")
end
function Menu.back(v)
    local m = menu(v)
    m.field = nil
    if #m.stack == 1 then m.stack = {{id="home"}}; return "difficulty" end
    table.remove(m.stack)
    return "blueprint"
end
local function back(v) v:go(Menu.back(v)) end
local function message(v, s)
    if v.blueprintNotice then
        v.blueprintNotice:SetText(Locale.ftext(s))
    else
        v.blueprintNotice = v.screen:text(s,130,870,1640,104,false,v.layer,25)
        v.blueprintNotice:SetAutoWrapText(true)
    end
end
local function store(v)
    local m = menu(v)
    local ok, failure = pcall(Store.saveDraft, v.path, m.plan)
    m.draftNotice = not ok and ("草稿尚未保存：" .. errorText(failure)) or nil
end
local function mutate(v, action)
    local m = menu(v)
    local floor = Model.floorAt(m.plan, m.floor)
    action(floor)
    m.plan.floors[m.floor] = floor
    store(v)
end
local function resetPosition(m)
    m.floor, m.wave, m.unit = 1, 1, 1
end
local function name(id)
    local item = Model.byId[id]
    return item and Locale.text(item.name) or tostring(id)
end
local function pressure(s)
    if not s.pressure then return Locale.text("原生") end
    return Locale.format(s.pressure.mode == "fixed" and "固定 %d" or "最低 %d", s.pressure.value)
end
local function recovery(s)
    return s.recovery and Locale.format("%s 秒后，每秒 %s%%", fmt(s.recovery.delay), fmt(s.recovery.rate))
        or Locale.text("关闭")
end
local function combatDetails(s)
    local p = Model.supportsPressure(s.id) and ("\n"..Locale.text("压力").."　"..pressure(s)) or ""
    return p.."\n"..Locale.text("回气").."　"..recovery(s)
end
local function waveSummary(wave)
    local parts = {}
    for i=1,math.min(4,#wave) do
        local s = wave[i]
        parts[i] = name(s.id) .. " ×" .. fmt(s.qty)
    end
    if #wave > 4 then parts[#parts+1] = Locale.format("等 %d 组", #wave) end
    return table.concat(parts, Locale.isEnglish() and ", " or "、")
end
local function location(m)
    return Locale.format("第 %s 层　·　第 %d 波　·　第 %d 组", fmt(m.floor), m.wave, m.unit)
end
local function markedLimit(f)
    return f.limit > 0 and Locale.format("本层限时 %s 秒", fmt(f.limit)) or Locale.text("本层不限时")
end
local function cycleSummary(plan, n)
    local player, enemy = Model.cycles(plan, n)
    return Locale.format("玩家轮回 %d　·　第 %d 层敌人轮回 %d", player, n, enemy)
end
local function row(v, text, action, detail)
    local i = #v.options + 1
    v:option(short(Locale.text(text), Locale.isEnglish() and 48 or 26), 115, 178+(i-1)*69, 795, 60, action, true)
    if detail then v.options[i].details = detail end
end
local function side(v, title, text, customName)
    v.bpTheme.inkPanel(v.screen, v.layer, 931, 176, 855, 660, .92)
    local heading = v.screen:text(customName and "" or title, 980, 218, 759, 64, true, v.layer, 34)
    if customName then heading:SetText(FText(title)) end
    local body = v.screen:text(text or "", 980, 304, 755, 472, false, v.layer, 27)
    body:SetAutoWrapText(true)
    return function(value) body:SetText(Locale.ftext(value)) end
end
local function checkLaunch(v, plan, resume)
    local ok, frozen = pcall(function()
        local bp = Model.decode(Model.encode(plan))
        local combat = require("DreamBlueprintCombat")
        local ready, why = combat.preflight(bp, not resume and v.path)
        assert(ready, why)
        if resume then assert(combat.load(v.path, bp), "此蓝图暂无续打进度") end
        return bp
    end)
    if not ok then message(v, errorText(frozen)); return end
    local question = Locale.format(resume and "继续挑战《%s》？" or "从第 1 层开始挑战《%s》？", frozen.name)
    v:dialog(question .. (not resume and "\n" .. Locale.text("已有的本蓝图进度将从头计算。") or ""), {{
        "确定", function() v.start({mode="bloody-palace", palaceBlueprint=frozen, palaceResume=resume or nil}) end
    }})
end
local function readSeed(v, fromText)
    local m = menu(v)
    local ok, plan
    if fromText then
        ok, plan = pcall(function()
            assert(m.field and m.field:IsValid(), "文字框未就绪，请选择「读取种子文件」。")
            return Model.decode(m.field:GetText():ToString())
        end)
    else
        ok, plan = pcall(Store.importSeed, v.path)
    end
    if not ok then message(v, errorText(plan)); return end
    m.incoming, m.previewFloor, m.previewWave, m.previewUnit = plan, 1, 1, 1
    page(v, "preview")
end
local function writeSeed(v)
    local ok, code = pcall(Store.exportSeed, v.path, menu(v).plan)
    if not ok then message(v,errorText(code));return end
    menu(v).exported = code
    page(v,"export")
end
local function enterHeld(v)
    return v.router:IsUIKeyHeld({KeyName=FName("Enter")})
end
function Menu.numberBackspace(v)
    return v.router:IsUIKeyHeld({KeyName=FName("BackSpace")})
        and not v.router:IsUIKeyHeld({KeyName=FName("Escape")})
end
local function focusedBox(v, box)
    return box:HasKeyboardFocus() or box:HasUserFocus(v.session.controller)
        or box:HasUserFocusedDescendants(v.session.controller)
end
local function editNumber(v, title, value, minimum, maximum, integer, set)
    local button = v.options[v.index].button
    local y = button.y
    local range = maximum and Locale.format("%s 至 %s", fmt(minimum), fmt(maximum)) or Locale.format("%s 起", fmt(minimum))
    local hint = Locale.format("直接键入，Enter 保存，Esc 取消　·　%s%s", range, Locale.text(integer and "，整数" or "，可输入小数"))
    -- An empty text buffer with the current value as its hint gives the first
    -- keystroke replacement semantics, including a leading minus or decimal.
    local box = v.screen:make("EditableTextBox")
    box:SetVisibility(0)
    box.RevertTextOnEscape = true
    box.ClearKeyboardFocusOnCommit = true
    local style = box.WidgetStyle
    if button.caption and button.caption.Font and style and style.TextStyle then
        local font = style.TextStyle.Font
        font.FontObject = button.caption.Font.FontObject
        font.Size = 27
    end
    box:SetHintText(FText(fmt(value)))
    v.screen:place(box, button.x+398, y+4, button.right-button.x-428, 52, v.layer).Slot:SetZOrder(32)
    if button.appearance then button.appearance:SetVisibility(2) end
    if button.caption then button.caption:SetVisibility(2) end
    local label = v.screen:text(title, button.x+23, y+3, 365, 54, true, v.layer, 27)
    label:SetAutoWrapText(true)
    label.Slot:SetZOrder(31)
    if v.blueprintNotice then v.blueprintNotice:SetVisibility(2) end
    local tip = v.screen:text(hint, 130, 870, 1640, 94, false, v.layer, 25)
    tip.Slot:SetZOrder(31)
    v.blueprintNumber = {box=box, index=v.index, title=title, tip=tip, range=range,
        original=value, min=minimum, max=maximum, integer=integer, set=set, enterHeld=enterHeld(v)}
    box:SetKeyboardFocus()
    v.blueprintNumber.hadFocus = focusedBox(v, box)
end
function Menu.finishNumber(v, save)
    local edit = v.blueprintNumber
    if not edit then return true end
    if save then
        local input = edit.box:GetText():ToString()
        local first = input:find("%S")
        if first then
            local text = input:sub(first, input:match("^.*()%S"))
            local decimal = text:match("^[+%-]?%d+$") or text:match("^[+%-]?%d*%.%d+$")
                or text:match("^[+%-]?%d+%.$")
            local n = decimal and tonumber(text)
            local fraction = text:match("%.(%d*)$")
            local fractional = fraction and fraction:find("[1-9]")
            -- Above this point doubles may round even an integer literal. Check
            -- the typed digits as well, since tonumber may already have rounded it.
            local rounded = n and n < math.huge and n > 9007199254740991
                and (fractional or text:match("^%+?0*(%d+)") ~= ("%.0f"):format(n))
            -- Zero disables recovery and floor limits. A nonzero value that
            -- underflows must not silently select that rule.
            local underflow = n == 0 and text:find("[1-9]")
            local precisionError = not edit.integer and n and n >= 0 and n < math.huge
                and (underflow or rounded or not Model.supportsReal(n))
            if not n or n < edit.min or n == math.huge or (edit.max and n > edit.max)
                or precisionError or (edit.integer and (fractional or n > 9007199254740991)) then
                local problem = precisionError and Locale.text("该数值超出种子可保存的精度")
                    or Locale.format(edit.integer and "请输入%s的整数" or "请输入%s的数值", edit.range)
                edit.tip:SetText(FText(problem .. "　·　" .. Locale.text("Enter 保存，Esc 取消")))
                edit.box:SetKeyboardFocus()
                return false
            end
            if n ~= edit.original then edit.set(n) end
        end
    end
    v.blueprintNumber = nil
    v.index = edit.index
    redraw(v)
    return true
end
function Menu.updateNumber(v)
    local edit = v.blueprintNumber
    if not edit then return false end
    if v.router:IsUIKeyHeld({KeyName=FName("Escape")}) then
        v.blueprintBackGuard = true
        Menu.finishNumber(v, false)
        return true
    end
    local pressed = enterHeld(v)
    local submit = pressed and not edit.enterHeld
    edit.enterHeld = pressed
    local focus = focusedBox(v, edit.box)
    -- Slate can consume Enter before the game's key router sees it. Its
    -- default commit also releases text focus. Handle that and clicks outside.
    local blurred = edit.hadFocus and not focus
    edit.hadFocus = focus
    if submit or blurred then Menu.finishNumber(v, true) end
    return true
end
local function editFloorValue(v,title,val,min,max,integer,apply)
    editNumber(v,title,val,min,max,integer,function(n) mutate(v,function(f) apply(f,n) end) end)
end
local function chooseFloor(v, preview)
    local m = menu(v)
    editNumber(v, "跳至楼层", preview and m.previewFloor or m.floor, 1,
        (preview and m.incoming or m.plan).total,true,function(n)
            if preview then m.previewFloor,m.previewWave,m.previewUnit=n,1,1 else m.floor,m.wave,m.unit=n,1,1 end
        end)
end
local function resize(v)
    local m = menu(v)
    editNumber(v,"挑战总层数",m.plan.total,1,nil,true,function(n)
        for k,f in pairs(m.plan.floors) do
            if k>n then m.clipped[k]=f; m.plan.floors[k]=nil end
        end
        for k,f in pairs(m.clipped) do
            if k<=n then m.plan.floors[k]=f; m.clipped[k]=nil end
        end
        m.plan.total=n; m.floor=math.min(m.floor,n); m.wave,m.unit=1,1;store(v)
    end)
end
local screens = {}
function screens.home(v,m)
    v:header("造梦")
    side(v,m.plan.name,Locale.format("共 %s 层", fmt(m.plan.total)).."\n"..cycleSummary(m.plan,1)
        .."\n\n"..waveSummary(Model.floorAt(m.plan,1).waves[1])
        .."\n\n"..Locale.text("在编辑器逐层编排同场敌人、波次、首领压力与敌方回气。"), true)
    row(v,"编排当前蓝图",function() page(v,"edit") end)
    row(v,"开始挑战",function() checkLaunch(v,m.plan,false) end)
    row(v,"继续上次进度",function() checkLaunch(v,m.plan,true) end)
    row(v,"读取分享种子",function() page(v,"import") end)
    row(v,"生成分享种子",function() writeSeed(v) end)
    row(v,"新建空白蓝图",function() page(v,"new") end)
end
function screens.new(v,m)
    v:header("新建蓝图")
    side(v,"新草稿","当前草稿会被替换。可先返回生成分享种子，保留原编排。")
    row(v,"创建并打开编辑器",function()
        m.plan=Model.newPlan("自定义试炼",1);m.clipped={};resetPosition(m);store(v)
        active(m).id="edit";active(m).index=1;v:go("blueprint")
    end)
    row(v,"返回",function() back(v) end)
end
function screens.edit(v,m)
    v:header("蓝图编排")
    local f=Model.floorAt(m.plan,m.floor)
    side(v,m.plan.name,Locale.format("共 %s 层", fmt(m.plan.total)).."\n"..cycleSummary(m.plan,m.floor).."\n\n"..Locale.format("第 %d 层 · %d 波",m.floor,#f.waves).."\n"
        ..markedLimit(f)..(f.rest and "　"..Locale.text("清层补给") or "").."\n\n"..waveSummary(f.waves[1]), true)
    row(v,Locale.text("挑战总层数").."　"..fmt(m.plan.total),function() resize(v) end)
    row(v,Locale.text("玩家轮回").."　"..fmt(m.plan.playerCycle),function() page(v,"cycle","playerCycle") end)
    row(v,Locale.text("选择楼层").."　"..fmt(m.floor),function() chooseFloor(v,false) end)
    row(v,Locale.format("编排第 %d 层",m.floor),function() page(v,"floor") end)
    row(v,"修改蓝图名称",function() page(v,"name") end)
    row(v,"生成分享种子",function() writeSeed(v) end)
    row(v,"开始挑战",function() checkLaunch(v,m.plan,false) end)
end
function screens.cycle(v,m)
    local tab=active(m)
    local perFloor=tab.field=="enemyCycle"
    local player,enemy=Model.cycles(m.plan,m.floor)
    v:header(perFloor and Locale.format("第 %d 层敌人轮回",m.floor) or Locale.text("玩家轮回"))
    tab.index=(perFloor and enemy or player)+1
    for cycle=0,Model.maxCycle do
        row(v,Locale.format("%d 轮回",cycle),function()
            if perFloor then
                mutate(v,function(f) f.enemyCycle=cycle end)
            else
                m.plan.playerCycle=cycle
                store(v)
            end
            back(v)
        end)
    end
end
function screens.floor(v,m)
    local f=Model.floorAt(m.plan,m.floor)
    v:header(Locale.format("第 %d 层",m.floor))
    local recoveryLabel = Locale.text("清层补给").."　"..Locale.text(f.rest and "开启" or "关闭")
    side(v,"楼层配置",markedLimit(f).."\n"..recoveryLabel..
        "\n\n"..Locale.format("第 %d / %d 波，同波同时登场。",m.wave,#f.waves).."\n"..waveSummary(f.waves[m.wave]))
    row(v,Locale.text("敌人轮回").."　"..fmt(f.enemyCycle),function() page(v,"cycle","enemyCycle") end)
    row(v,Locale.format("楼层限时　%s 秒",fmt(f.limit)),function()
        editFloorValue(v,"本层限时 · 0 为不限时",f.limit,0,nil,false,function(x,n)x.limit=n end)
    end)
    row(v,recoveryLabel,function()
        mutate(v,function(x)x.rest=not x.rest end);redraw(v)
    end)
    row(v,Locale.text("选择波次").."　"..Locale.format("第 %d / %d 波",m.wave,#f.waves),function()
        editNumber(v,"选择波次",m.wave,1,#f.waves,true,function(n)m.wave,m.unit=n,1 end)
    end)
    row(v,Locale.format("编排第 %d 波",m.wave),function() page(v,"wave") end)
    row(v,"在本波后添加一波",function()
        mutate(v,function(x)m.wave=m.wave+1;table.insert(x.waves,m.wave,{Model.newSlot()});m.unit=1 end);page(v,"wave")
    end)
    if #f.waves>1 then row(v,Locale.format("移除第 %d 波",m.wave),function()
        mutate(v,function(x)table.remove(x.waves,m.wave);m.wave=math.min(m.wave,#x.waves);m.unit=1 end);redraw(v)
    end) end
    row(v,"跳至其他楼层",function() chooseFloor(v,false) end)
    if m.plan.total>1 then row(v,"与指定楼层互换",function()
        editNumber(v,"互换到第几层",m.floor,1,m.plan.total,true,function(n)
            if n~=m.floor then
                local old=m.floor
                m.plan.floors[old],m.plan.floors[n]=Model.floorAt(m.plan,n),Model.floorAt(m.plan,old)
                m.floor=n
                store(v)
            end
        end)
    end) end
end
function screens.wave(v,m)
    local f=Model.floorAt(m.plan,m.floor)
    local wave=f.waves[m.wave]
    local s=wave[m.unit]
    v:header(Locale.format("第 %d 层 · 第 %d 波",m.floor,m.wave))
    side(v,"同时登场",waveSummary(wave).."\n\n"..Locale.format("第 %d / %d 组",m.unit,#wave).."　"..name(s.id)
        .." ×"..fmt(s.qty)..combatDetails(s))
    row(v,Locale.text("选择敌人组").."　"..m.unit.." / "..#wave,function()
        editNumber(v,"选择敌人组",m.unit,1,#wave,true,function(n)m.unit=n end)
    end)
    row(v,Locale.text("设置").."　"..name(s.id),function()page(v,"unit")end)
    row(v,"添加一组敌人",function()
        mutate(v,function(x)local w=x.waves[m.wave];w[#w+1]=Model.newSlot();m.unit=#w end)
        page(v,"unit")
    end)
    if #wave>1 then row(v,"移除该组",function()
        mutate(v,function(x)local w=x.waves[m.wave];table.remove(w,m.unit);m.unit=math.min(m.unit,#w) end);redraw(v)
    end) end
end
function screens.unit(v,m)
    local s=Model.floorAt(m.plan,m.floor).waves[m.wave][m.unit]
    v:header("敌人设置")
    side(v,name(s.id),location(m).."\n"..Locale.text("数量").."　"..fmt(s.qty)..combatDetails(s)..
        "\n\n"..Locale.text("敌方再次损失杀气时重新计算延迟。回气率为最大杀气的百分比，每战斗秒计算。"))
    local function editSlot(fn) mutate(v,function(f)fn(f.waves[m.wave][m.unit]) end) end
    row(v,Locale.text("选择敌人").."　"..name(s.id),function()page(v,"kinds")end)
    row(v,Locale.text("数量").."　"..fmt(s.qty),function()
        editNumber(v,"同组数量",s.qty,1,nil,true,function(n)editSlot(function(x)x.qty=n end)end)
    end)
    if Model.supportsPressure(s.id) then
        row(v,Locale.text("压力模式").."　"..pressure(s),function()page(v,"pressure")end)
        if s.pressure then row(v,Locale.text("压力值").."　"..s.pressure.value,function()
            editNumber(v,"压力值",s.pressure.value,-100,100,true,function(n)editSlot(function(x)x.pressure.value=n end)end)
        end) end
    end
    row(v,Locale.format("脱压回气率　%s%% / 秒",fmt(s.recovery and s.recovery.rate or 0)),function()
        editNumber(v,"脱压回气率（% / 秒）",s.recovery and s.recovery.rate or 0,0,nil,false,function(n)
            editSlot(function(x)x.recovery=n>0 and {delay=x.recovery and x.recovery.delay or 0,rate=n} or nil end)
        end)
    end)
    if s.recovery then row(v,Locale.format("回气延迟　%s 秒",fmt(s.recovery.delay)),function()
        editNumber(v,"回气延迟（秒）",s.recovery.delay,0,nil,false,function(n)editSlot(function(x)x.recovery.delay=n end)end)
    end) end
end
function screens.pressure(v,m)
    v:header("压力模式")
    side(v,"AI 压力","固定将压力锁定在设置值。最低允许原生压力高于下限。可调范围为 −100 至 100。")
    local function choose(mode)
        mutate(v,function(f)
            local x=f.waves[m.wave][m.unit]
            x.pressure=mode and {mode=mode,value=x.pressure and x.pressure.value or 0} or nil
        end)
        back(v)
    end
    row(v,"原生压力",function()choose(nil)end)
    row(v,"固定压力",function()choose("fixed")end)
    row(v,"最低压力",function()choose("minimum")end)
end
function screens.kinds(v,m)
    v:header("选择敌人")
    side(v,"敌人目录","同一波可以混编杂兵、精英、首领，也可以多次选择同一敌人。")
    for _,kind in ipairs({"杂兵","精英","首领"}) do
        row(v,kind,function()m.kind=kind;m.catalogPage=1;page(v,"catalog")end)
    end
end
function screens.catalog(v,m)
    local items={}
    for _,item in ipairs(Model.catalog) do if item.kind==m.kind then items[#items+1]=item end end
    local pages=math.max(1,math.ceil(#items/PAGE_SIZE))
    m.catalogPage=math.max(1,math.min(m.catalogPage,pages))
    v:header(Locale.text(m.kind).." · "..Locale.text("选择目标"))
    local detail=side(v,"目标详情","")
    local first=(m.catalogPage-1)*PAGE_SIZE+1
    for i=first,math.min(first+PAGE_SIZE-1,#items) do
        local item=items[i]
        row(v,name(item.id),function()
            mutate(v,function(f)
                local s=f.waves[m.wave][m.unit]
                if s.id~=item.id and (not Model.supportsPressure(s.id) or not Model.supportsPressure(item.id)) then
                    s.pressure=nil
                end
                s.id=item.id
            end)
            table.remove(m.stack);back(v)
        end,function() detail(name(item.id).."\n\n"..Locale.text(m.kind).."　"..item.id) end)
    end
    if m.catalogPage>1 then row(v,"上一页",function()m.catalogPage=m.catalogPage-1;active(m).index=1;v:go("blueprint")end) end
    if m.catalogPage<pages then row(v,"下一页",function()m.catalogPage=m.catalogPage+1;active(m).index=1;v:go("blueprint")end) end
    v.pageLabel=m.catalogPage.." / "..pages
end
local function field(v,m,initial,readonly)
    local ok,result=pcall(function()
        local box=v.screen:make("EditableTextBox")
        box:SetVisibility(0)
        if readonly then box.SelectAllTextWhenFocused = true end
        box:SetText(FText(initial))
        box:SetIsReadOnly(readonly or false)
        v.screen:place(box,975,492,760,76,v.layer)
        return box
    end)
    if ok then m.field=result else m.field=nil;print("[PBZDreamBlueprint] 原生文本框不可用 "..tostring(result).."\n") end
end
function Menu.typing(v)
    local m=v.session.blueprintEditor
    local box=m and m.field
    if not box then return false end
    local ok,activeField=pcall(function()return box:IsValid() and focusedBox(v,box) end)
    m.fieldFocused = ok and activeField
    return ok and activeField
end
function Menu.typingBackspace(v)
    local m = v.session.blueprintEditor
    return Menu.numberBackspace(v) and m and m.field and m.field:IsValid() and (m.fieldFocused or Menu.typing(v))
end
local function textFocus(v,m)
    if not m.field then message(v,"原生文字框未就绪。");return end
    m.field:SetKeyboardFocus()
    m.fieldFocused = true
end
function Menu.dismissedField(v)
    if Menu.typingBackspace(v) then return menu(v).field:GetText():ToString() end
end
function Menu.restoreField(v, text)
    local m = menu(v)
    if not m.field then return end
    m.field:SetText(FText(text))
    textFocus(v,m)
end
function screens.name(v,m)
    v:header("蓝图名称")
    side(v,"输入名称","点选右侧文字框输入名称，然后选择保存。")
    field(v,m,m.plan.name)
    row(v,"输入名称",function()textFocus(v,m)end)
    row(v,"保存名称",function()
        if not m.field then back(v);return end
        local old=m.plan.name
        local ok,why=pcall(function()
            m.plan.name=Model.normalizeName(m.field:GetText():ToString())
            Model.encode(m.plan)
        end)
        if not ok then m.plan.name=old;message(v,errorText(why));return end
        store(v);back(v)
    end)
end
function screens.import(v,m)
    v:header("读取分享种子")
    side(v,"导入种子","在文字框中按 Ctrl+V 粘贴种子，然后选择「读取文字框」。也可将种子保存为下方的文本文件，选择「读取种子文件」。")
    field(v,m,"")
    local path = v.screen:text(Locale.text("导入文件") .. "\n" .. Store.paths(v.path).import, 980, 593, 755, 207, false, v.layer, 22)
    path:SetAutoWrapText(true)
    row(v,"输入或粘贴种子",function()textFocus(v,m)end)
    row(v,"读取文字框",function()readSeed(v,true)end)
    row(v,"读取种子文件",function()readSeed(v,false)end)
end
function screens.export(v,m)
    v:header("分享种子")
    side(v,"种子已生成","选择「选中种子文字框」，按 Ctrl+A、Ctrl+C 复制完整种子。也可以直接分享下方的导出文件。")
    field(v,m,m.exported or "",true)
    local path = v.screen:text(Locale.text("导出文件") .. "\n" .. Store.paths(v.path).export, 980, 593, 755, 207, false, v.layer, 22)
    path:SetAutoWrapText(true)
    row(v,"选中种子文字框",function()textFocus(v,m)end)
    row(v,"返回",function()back(v)end)
end
function screens.preview(v,m)
    local p=m.incoming
    local f=Model.floorAt(p,m.previewFloor)
    local wave=f.waves[m.previewWave]
    local s=wave[m.previewUnit]
    v:header("挑战预览")
    side(v,p.name,Locale.format("共 %s 层",fmt(p.total)).."　·　"..markedLimit(f)..(f.rest and "　"..Locale.text("清层补给") or "")
        .."\n"..cycleSummary(p,m.previewFloor).."\n\n"..waveSummary(wave).."\n\n"..name(s.id).." ×"..fmt(s.qty)..combatDetails(s), true)
    row(v,Locale.text("预览楼层").."　"..m.previewFloor.." / "..fmt(p.total),function()chooseFloor(v,true)end)
    row(v,Locale.text("查看波次").."　"..m.previewWave.." / "..#f.waves,function()
        editNumber(v,"查看波次",m.previewWave,1,#f.waves,true,function(n)m.previewWave,m.previewUnit=n,1 end)
    end)
    row(v,Locale.text("查看敌人组").."　"..m.previewUnit.." / "..#wave,function()
        editNumber(v,"查看敌人组",m.previewUnit,1,#wave,true,function(n)m.previewUnit=n end)
    end)
    row(v,"挑战这份蓝图",function()checkLaunch(v,p,false)end)
    row(v,"继续这份蓝图",function()checkLaunch(v,p,true)end)
    row(v,"采用为当前草稿",function()
        m.plan=Model.decode(Model.encode(p));m.clipped={};resetPosition(m);store(v)
        m.stack={{id="home"},{id="edit"}};v:go("blueprint")
    end)
end
function Menu.draw(v,theme)
    local m=menu(v)
    m.field,m.fieldFocused=nil,false
    v.blueprintNotice=nil
    v.bpTheme=theme
    local tab=active(m)
    screens[tab.id](v,m)
    if m.draftNotice then message(v,m.draftNotice) end
    v.initialIndex=math.max(1,math.min(tab.index or 1,#v.options))
end
return Menu
