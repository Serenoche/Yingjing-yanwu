-- Exercise the actual page and button callbacks with a small UMG test double.
local Model=require("DreamBlueprintModel")
local draft,exported
package.loaded.DreamBlueprintStore={
    paths=function()return {import="account/import.txt",export="account/export.txt"} end,
    loadDraft=function()return draft end,
    saveDraft=function(_,plan)draft=Model.decode(Model.encode(plan)) end,
    exportSeed=function(_,plan)exported=Model.encode(plan);return exported,"out" end,
    importSeed=function()return Model.decode(exported),exported end,
}
package.loaded.DreamBlueprintCombat={preflight=function()return true end,load=function()return {cleared=1} end}
local UI=require("DreamBlueprintUI")
function FText(s)return s end
function FName(s)return s end
local focused
local keys={}
local function noop()end
local function widget()
    return {
        SetText=function(w,s)w.value=s end,
        GetText=function(w)return {ToString=function()return w.value or "" end}end,
        SetAutoWrapText=noop,SetVisibility=function(w,s)w.visibility=s end,SetIsReadOnly=function(w,s)w.readonly=s end,
        SetSelectAllTextWhenFocused=noop,SetClearKeyboardFocusOnCommit=noop,
        SetKeyboardFocus=function(w)focused=w end,SetFocus=function(w)focused=w end,
        HasKeyboardFocus=function(w)return focused==w end,
        HasUserFocus=function(w)return focused==w end,HasUserFocusedDescendants=function()return false end,
        SetForegroundColor=noop,SetHintText=function(w,s)w.hint=s end,
        RemoveFromParent=function(w)w.removed=true;if focused==w then focused=nil end end,
        IsValid=function(w)return not w.removed end,
        Slot={SetZOrder=function(slot,z)slot.z=z end},
    }
end
local screen={make=function(_,kind)local w=widget();w.kind=kind;return w end}
function screen:text(value,_,y)
    if y==304 then self.details=value end
    return widget()
end
function screen:place(w,x,y,width,height)
    w.bounds={x=x,y=y,right=x+width,bottom=y+height}
    return w
end
local theme={inkPanel=function()end}
local v={screen=screen,session={buttons={widget()}},router={IsUIKeyHeld=function(_,key)return keys[key.KeyName] or false end},path="base",options={}}
function v:header(title)self.heading=title end
function v:option(label,x,y,w,h,act)
    local button={x=x,y=y,right=x+w,bottom=y+h,caption=widget(),widget=widget()}
    table.insert(self.options,{label=label,act=act,button=button})
end
function v:go(page)self.page=page;self.options={};self.index=nil;UI.draw(self,theme);self.index=self.initialIndex end
function v:dialog(_,buttons)self.confirm=buttons[1][2]end
function v.start(settings)v.launched=settings end
local function hit(label)
    for i,option in ipairs(v.options)do
        if option.label==label or option.label:sub(1,#label)==label then v.index=i;option.act();return end
    end
    error(v.heading.." missing button "..label)
end
local function back()assert(UI.back(v)=="blueprint");v:go("blueprint") end
local function noPressure()
    for _,option in ipairs(v.options) do assert(not option.label:find("压力",1,true),option.label) end
    assert(screen.details:find("回气　",1,true) and not screen.details:find("压力",1,true),screen.details)
end
local function openNumber(label)
    local stack=v.session.blueprintEditor.stack
    local depth,tab=#stack,stack[#stack]
    hit(label)
    assert(v.page=="blueprint" and #stack==depth and stack[depth]==tab,label.." opened a submenu")
    local editor=assert(v.blueprintNumber,label.." did not open inline editing")
    assert(editor.box.kind=="EditableTextBox" and editor.box:HasKeyboardFocus(),label.." is not focused")
    local button=v.options[v.index].button
    local b=editor.box.bounds
    assert(b.x>=button.x and b.right<=button.right and b.y>=button.y and b.bottom<=button.bottom,label.." input outside row")
    assert(b.right>b.x and b.bottom>b.y and editor.box.Slot.z>0,label.." input hidden")
    return editor.box,function()
        assert(v.page=="blueprint" and #stack==depth and stack[depth]==tab,label.." left its page")
    end
end
local function number(label,digits)
    local box,samePage=openNumber(label)
    box.value=digits
    assert(UI.finishNumber(v,true)~=false,label.." rejected "..digits)
    assert(not v.blueprintNumber,label.." did not close on commit")
    samePage()
end
local function reject(label,values)
    local old=Model.encode(v.session.blueprintEditor.plan)
    local box,samePage=openNumber(label)
    for _,bad in ipairs(values) do
        box.value=bad
        assert(UI.finishNumber(v,true)==false,label.." accepted "..bad)
        assert(v.blueprintNumber and v.blueprintNumber.box==box)
        assert(Model.encode(v.session.blueprintEditor.plan)==old,label.." changed on invalid input")
        samePage()
    end
    UI.finishNumber(v,false)
    assert(not v.blueprintNumber and Model.encode(v.session.blueprintEditor.plan)==old)
    samePage()
end
v:go("blueprint")
hit("编排当前蓝图")
hit("玩家轮回　3")
assert(#v.options==7 and v.index==4)
hit("0 轮回")
for _,entry in ipairs(v.options) do assert(not entry.label:find("敌人轮回",1,true)) end
hit("编排第 1 层")
hit("敌人轮回　3")
assert(v.heading=="第 1 层敌人轮回" and #v.options==7 and v.index==4)
hit("6 轮回")
assert(v.heading=="第 1 层" and draft.playerCycle==0 and Model.floorAt(draft,1).enemyCycle==6)
assert(Model.floorAt(draft,2).enemyCycle==3)
back()
reject("挑战总层数",{"0","1.5","9007199254740990.5","9007199254740992","2e4","2..3"})
number("挑战总层数","9007199254740991")
assert(draft.total==9007199254740991)
local box,samePage=openNumber("挑战总层数")
assert(tonumber(box.hint)==9007199254740991,"current value lost integer precision")
box.value="12";UI.finishNumber(v,false)
assert(not v.blueprintNumber and draft.total==9007199254740991);samePage()
number("挑战总层数","")
assert(draft.total==9007199254740991,"an untouched input must keep its old value")
keys.Enter=true
box,samePage=openNumber("挑战总层数")
box.value="1002"
assert(UI.updateNumber(v) and v.blueprintNumber and draft.total==9007199254740991,"opening Enter also submitted")
keys.Enter=false
assert(UI.updateNumber(v) and v.blueprintNumber)
keys.Enter=true
assert(UI.updateNumber(v) and not v.blueprintNumber and draft.total==1002,"Enter failed to submit")
keys.Enter=false
samePage()
reject("选择楼层",{"0","1003"})
box,samePage=openNumber("选择楼层")
box.value="1003"
assert(UI.updateNumber(v))
focused=nil
assert(UI.updateNumber(v) and v.blueprintNumber and box:HasKeyboardFocus(),"invalid value lost focus")
box.value="999"
assert(UI.updateNumber(v))
focused=nil
assert(UI.updateNumber(v) and not v.blueprintNumber and v.session.blueprintEditor.floor==999)
samePage()
hit("编排第 999 层")
hit("敌人轮回　3");hit("0 轮回")
number("跳至其他楼层","1000")
assert(v.session.blueprintEditor.floor==1000 and Model.floorAt(draft,1000).enemyCycle==3)
number("跳至其他楼层","999")
reject("楼层限时",{"-1","9007199254740993","9007199254740993.0","18446744073709551617",
    string.rep("1",12000).."x", "x"..string.rep(" ",12000),
    "0."..string.rep("0",400).."1", "-0."..string.rep("0",400).."1"})
number("楼层限时","0")
number("楼层限时","   25.5"..string.rep(" ",12000))
hit("清层补给")
hit("编排第 1 波")
hit("设置")
noPressure()
hit("选择敌人")
hit("首领")
hit("痴狂暴徒")
hit("压力模式");hit("最低压力");number("压力值","39")
number("脱压回气率","0.75")
hit("选择敌人");hit("精英");hit(Model.byId.E001.name)
noPressure()
local changed=draft.floors[999].waves[1][1]
assert(changed.id=="E001" and not changed.pressure and changed.recovery.rate==0.75)
-- Old imported slots could have pressure saved before non-boss settings were hidden.
v.session.blueprintEditor.plan.floors[999].waves[1][1].pressure={mode="fixed",value=98}
v:go("blueprint");noPressure()
hit("选择敌人");hit("首领");hit("痴狂暴徒")
assert(not draft.floors[999].waves[1][1].pressure and screen.details:find("压力　原生",1,true))
reject("数量",{"0","-3","1.5"})
number("数量","7")
hit("压力模式");hit("固定压力")
reject("压力值",{"101","-101","0.5"})
number("压力值","0");number("压力值","-37")
number("脱压回气率","0")
number("脱压回气率","12.5");number("回气延迟","1.25")
back()
hit("添加一组敌人");back()
hit("添加一组敌人");back()
back()
hit("在本波后添加一波");back()
number("选择波次","1");hit("编排第 1 波")
number("选择敌人组","3")
assert(v.session.blueprintEditor.unit==3)
v.session.blueprintEditor.plan.floors[999].waves[1][3].pressure={mode="fixed",value=95}
v:go("blueprint");noPressure()
back()
number("与指定楼层互换","998")
assert(draft.floors[998].limit==25.5 and Model.floorAt(draft,998).enemyCycle==0 and Model.floorAt(draft,999).enemyCycle==3)
number("与指定楼层互换","999")
back()
hit("修改蓝图名称")
local nameBox=v.session.blueprintEditor.field
local invalidName=string.rep("名",97)
nameBox:SetText(invalidName)
hit("保存名称")
assert(v.session.blueprintEditor.field:GetText():ToString()==invalidName,"an invalid name was erased before correction")
assert(v.session.blueprintEditor.plan.name=="虎关三试")
v.session.blueprintEditor.field.value="   共战试炼  "
hit("保存名称")
assert(v.session.blueprintEditor.plan.name==draft.name and draft.name=="共战试炼",
    "the displayed name differed from the saved draft")
hit("生成分享种子")
assert(Model.decode(exported).total==1002)
local exportBox=v.session.blueprintEditor.field
hit("选中种子文字框")
assert(exportBox.readonly and exportBox:HasKeyboardFocus() and exportBox:GetText():ToString()==exported)
local f=Model.decode(exported).floors[999]
local s=f.waves[1][1]
assert(#f.waves==2 and #f.waves[1]==3 and f.waves[1][2].id=="M001" and f.waves[1][3].id=="M001")
assert(s.id=="BP_Monster_MobMan_Elite_Sword" and s.qty==7 and s.pressure.mode=="fixed" and s.pressure.value==-37)
assert(s.recovery.rate==12.5 and s.recovery.delay==1.25 and f.rest and f.limit==25.5)
back()
number("挑战总层数","3");number("挑战总层数","1002")
assert(draft.floors[999].limit==25.5 and Model.floorAt(draft,999).enemyCycle==0)
back();hit("读取分享种子")
hit("输入或粘贴种子")
local importBox=v.session.blueprintEditor.field
assert(not importBox.readonly and importBox:HasKeyboardFocus())
importBox:SetText(exported.."x")
hit("读取文字框")
assert(v.session.blueprintEditor.field:GetText():ToString()==exported.."x","an invalid pasted seed was erased")
assert(v.heading=="读取分享种子" and v.blueprintNotice)
back();hit("生成分享种子")
assert(not v.blueprintNotice, "a successful export still showed an earlier import error")
back();hit("读取分享种子")
importBox=v.session.blueprintEditor.field
importBox:SetText(exported)
hit("读取文字框")
assert(v.heading=="挑战预览" and Model.encode(v.session.blueprintEditor.incoming)==exported)
assert(screen.details:find("玩家轮回 0　·　第 1 层敌人轮回 6",1,true))
back();hit("读取种子文件")
number("预览楼层","999");number("查看波次","1");number("查看敌人组","3")
assert(screen.details:find("玩家轮回 0　·　第 999 层敌人轮回 0",1,true))
noPressure()
number("查看敌人组","1");assert(screen.details:find("压力　固定 -37",1,true))
hit("挑战这份蓝图");v.confirm()
assert(v.launched.mode=="bloody-palace" and v.launched.palaceTier==nil and v.launched.palaceBlueprint.name=="共战试炼")
assert(v.launched.palaceBlueprint.playerCycle==0 and Model.floorAt(v.launched.palaceBlueprint,1).enemyCycle==6)
assert(Model.floorAt(v.launched.palaceBlueprint,999).enemyCycle==0)
assert(Model.encode(v.launched.palaceBlueprint)==exported)
hit("继续这份蓝图");v.confirm();assert(v.launched.palaceResume==true)
hit("采用为当前草稿")
assert(v.heading=="蓝图编排")
number("选择楼层","999");hit("编排第 999 层")
number("选择波次","2");hit("移除第 2 波")
assert(#draft.floors[999].waves==1 and v.session.blueprintEditor.wave==1 and v.session.blueprintEditor.unit==1)
hit("编排第 1 波")
number("选择敌人组","3");hit("移除该组")
assert(#draft.floors[999].waves[1]==2 and v.session.blueprintEditor.unit==2)
hit("移除该组")
assert(#draft.floors[999].waves[1]==1 and v.session.blueprintEditor.unit==1)
assert(Model.encode(v.session.blueprintEditor.incoming)==exported,"editing an adopted blueprint mutated its preview")
back();back();number("挑战总层数","2")
assert(v.session.blueprintEditor.floor==2 and not draft.floors[999])
local store = require("DreamBlueprintStore")
local writeDraft = store.saveDraft
store.saveDraft = function() error("simulated disk error") end
number("挑战总层数","3")
assert(v.blueprintNotice and draft.total==2)
hit("生成分享种子")
assert(v.blueprintNotice and Model.decode(exported).total==3, "a successful export hid the unsaved-draft warning")
back()
store.saveDraft = writeDraft
number("挑战总层数","4")
assert(not v.blueprintNotice and draft.total==4)

local locale = require("ArenaLocale")
local language = "en-US"
function StaticFindObject()
    return { IsValid = function() return true end, GetCurrentLanguage = function() return language end }
end
assert(locale.refresh(true) == "en")
v:go("blueprint")
number("Total Floors","5")
assert(draft.total==5 and draft.name=="共战试炼")
hit("Player Cycle　0");hit("Cycle 4")
hit("Edit Floor")
hit("Enemy Cycle　3");assert(v.heading=="Floor 2 Enemy Cycle");hit("Cycle 2")
assert(draft.playerCycle==4 and Model.floorAt(draft,2).enemyCycle==2 and Model.floorAt(draft,1).enemyCycle==6)
number("Floor Time Limit","37")
assert(draft.floors[v.session.blueprintEditor.floor].limit==37)
assert(screen.details:find("Floor Limit: 37 sec",1,true))
language = "zh-Hans"
assert(locale.refresh(true) == "zh")
v:go("blueprint")
assert(screen.details:find("本层限时 37 秒",1,true))
back();back();hit("新建空白蓝图");hit("创建并打开编辑器")
assert(draft.playerCycle==3 and Model.floorAt(draft,1).enemyCycle==3 and draft.total==1)
-- A legacy seed can encode every floor implicitly. Its old cycle must follow
-- the floor when it trades places with a newly added, default-cycle floor.
local oldPlan=Model.newPlan("旧蓝图",2)
oldPlan.enemyCycle=1
exported=Model.encode(oldPlan)
back();hit("读取分享种子");hit("读取种子文件");hit("采用为当前草稿")
number("挑战总层数","3")
assert(Model.floorAt(draft,2).enemyCycle==1 and Model.floorAt(draft,3).enemyCycle==3)
hit("编排第 1 层");number("与指定楼层互换","3")
assert(Model.floorAt(draft,3).enemyCycle==1 and Model.floorAt(draft,1).enemyCycle==3)
print("native blueprint inline input, validation, navigation and launch checks passed")
