-- Drive the title view entry points with real blueprint screens. The substitutes
-- below only draw the controls, route virtual keys and supply keyboard focus.
local function noop() end
function FName(value) return value end
function FText(value) return value end
package.loaded.ParameterFeedback = { click=noop, menuSelect=noop, navigate=noop }
package.loaded.DreamBlueprintStore = {loadDraft=function() return nil end, saveDraft=noop}
local blueprint = require("DreamBlueprintUI")
local palace = require("DreamPalaceUI")
local View
for i=1,20 do
    local name, value = debug.getupvalue(palace.open, i)
    if name == "View" then View=value; break end
    if not name then break end
end
assert(View, "missing DreamPalaceUI view")

local focus
local function widget()
    local w = {
        SetText=function(self,value) self.value=value end,
        GetText=function(self) return {ToString=function() return self.value or "" end} end,
        SetHintText=noop,SetAutoWrapText=noop,SetVisibility=noop,SetIsReadOnly=noop,
        SetSelectAllTextWhenFocused=noop,SetClearKeyboardFocusOnCommit=noop,
        IsValid=function() return true end,IsHovered=function() return false end,
        SetKeyboardFocus=function(self) focus=self end,SetFocus=function(self) focus=self end,
        HasUserFocus=function(self) return self==focus end,HasKeyboardFocus=function(self) return self==focus end,
        HasUserFocusedDescendants=function() return false end,
        RemoveFromParent=noop,Slot={SetZOrder=noop},
    }
    return w
end
local keys={}
local screen={make=function() return widget() end,text=function() return widget() end,
    place=function(_,w) return w end,update=function(self)
        local click=self.click
        self.click=nil
        if click then click() end
        return true
    end}
local theme={inkPanel=noop}
local modal=widget()
modal.HasUserFocusedDescendants=function() return focus~=nil end
local v=setmetatable({
    screen=screen,input={GetCurrentInputType=function() return 2 end},
    session={modal=modal,controller={},buttons={widget()}},
    router={IsUIKeyHeld=function(_,k)return keys[k.KeyName] or false end},
    page="blueprint",path="test",header=noop,
},View)
function v:option(label,x,y,width,height,action)
    local e={action=action,label=label,button={setSelected=noop,widget=widget(),
        caption=widget(),x=x,y=y,right=x+width,bottom=y+height}}
    table.insert(self.options,e)
    table.insert(self.pointerEntries,e)
end
function v:go(page)
    assert(page=="blueprint","moved out of the blueprint while editing")
    self.page,self.layer=page,widget()
    self.options,self.pointerEntries,self.index,self.columns,self.initialIndex={},{},nil,1,1
    self.confirmHeld,self.directionHeld=true,nil
    blueprint.draw(self,theme)
    self:select(self.initialIndex,false)
    self.session.buttons[1]:SetFocus()
end
local function find(prefix)
    for i,e in ipairs(v.options) do
        if e.label:sub(1,#prefix)==prefix then return e,i end
    end
    error("missing row: "..prefix)
end
local function tab() local stack=v.session.blueprintEditor.stack;return stack[#stack].id end
local function editor() return assert(v.blueprintNumber,"expected active inline numeric editor") end
local function text(s) editor().box:SetText(s) end
local function typeIn(prefix,s)
    v:choose(find(prefix))
    assert(editor().box:HasKeyboardFocus())
    text(s)
end
local function frame() assert(v:update()) end
local function total() return v.session.blueprintEditor.plan.total end

v:go("blueprint")
v:choose(find("编排当前蓝图"))
local _,totalIndex=find("挑战总层数")
v:select(totalIndex,false)
frame()
keys.Enter=true
v:confirmNative()                         -- physical Enter opened the current row
local opening=editor()
text("8")
frame()
v:confirmNative()                         -- delayed native confirmation of that same press
assert(editor()==opening and total()==3)
keys.Enter=false;frame()
keys.Enter=true
v:confirmNative()
frame()
assert(not v.blueprintNumber and total()==8 and tab()=="edit","Enter did not commit once")
v:confirmNative();frame()
assert(not v.blueprintNumber and total()==8,"held Enter reopened the numeric row")
keys.Enter=false;frame()

v:select(totalIndex,false)
keys.Enter=true;frame()                    -- no native confirmation arrived for this key press
assert(editor().box:HasKeyboardFocus())
keys.Enter=false;frame()
text("7")
keys.Enter=true;frame()
assert(not v.blueprintNumber and total()==7,"polled Enter did not commit")
v:confirmNative();frame()
assert(not v.blueprintNumber and total()==7,"native event after polled Enter reopened the row")
keys.Enter=false;frame()

typeIn("挑战总层数","99")
keys.BackSpace=true
v:back()                                  -- TitleHome receives BackSpace before View:update
assert(v.blueprintNumber and tab()=="edit" and total()==7,"BackSpace navigated away")
keys.BackSpace=false
keys.Escape=true
v:back()
assert(not v.blueprintNumber and tab()=="edit" and total()==7,"Escape did not cancel only the edit")
keys.Escape=false;frame()

typeIn("挑战总层数","9")
frame()
focus=v.session.buttons[1]               -- Slate committed the text and returned focus
frame()
assert(not v.blueprintNumber and total()==9 and tab()=="edit","valid blur did not save")
typeIn("挑战总层数","0")
frame();focus=v.session.buttons[1];frame()
assert(editor().box:HasKeyboardFocus() and total()==9,"invalid blur committed or lost focus")

local function clickOnNextFrame(label)
    local entry=find(label)
    screen.click=function() v:choose(entry) end
    focus=v.session.buttons[1]
    frame()
end
clickOnNextFrame("选择楼层")
assert(editor().box:HasKeyboardFocus() and total()==9,"invalid input allowed a different row")
text("12")
clickOnNextFrame("选择楼层")
assert(total()==12 and editor().title=="跳至楼层","a valid edit swallowed the click on the next row")
text("5")
keys.BackSpace=true
local kept=v:backState()
assert(kept.page=="blueprint" and kept.numberText=="5" and tab()=="edit",
    "native modal dismiss consumed BackSpace as page navigation")
keys.BackSpace=false
keys.Escape=true
local state=v:backState()                 -- native modal was dismissed before local back dispatch
assert(state.page=="blueprint" and state.numberText==nil and tab()=="edit",
    "native modal back must remount the same page without restoring the cancelled input")
assert(v.session.blueprintEditor.floor==1,"native modal back saved a cancelled jump")
keys.Escape=false
blueprint.finishNumber(v,false)
v:choose(find("编排第 1 层"))
typeIn("跳至其他楼层","2")
clickOnNextFrame("与指定楼层互换")
assert(v.session.blueprintEditor.floor==2 and editor().title=="互换到第几层",
    "jumping from a two-wave floor to a one-wave floor swallowed the click on the relocated swap row")
blueprint.finishNumber(v,false)
local _,cycleIndex=find("敌人轮回")
v:select(cycleIndex,false)
local function tap(key)
    frame()
    keys[key]=true;frame()
    keys[key]=false;frame()
end
tap("Gamepad_FaceButton_Bottom")
assert(tab()=="cycle" and v.index==4)
tap("Gamepad_DPad_Down")
tap("Gamepad_FaceButton_Bottom")
local plan=v.session.blueprintEditor.plan
local model=require("DreamBlueprintModel")
assert(tab()=="floor" and model.floorAt(plan,2).enemyCycle==4 and model.floorAt(plan,1).enemyCycle==3,
    "the controller did not change only the selected floor's enemy cycle")
v:back()
v:choose(find("修改蓝图名称"))
v:choose(find("输入名称"))
local form=v.session.blueprintEditor.field
form:SetText("键入中的名称")
frame()
keys.BackSpace=true
focus=nil
local formState=v:backState()
assert(formState.page=="blueprint" and formState.fieldText=="键入中的名称" and tab()=="name",
    "native BackSpace dismissed a focused text field and lost its buffer")
v:go(formState.page)
blueprint.restoreField(v,formState.fieldText)
assert(v.session.blueprintEditor.field:HasKeyboardFocus())
assert(v.session.blueprintEditor.field:GetText():ToString()=="键入中的名称")
keys.BackSpace=false
print("Blueprint keyboard: real title routing, native and polled Enter, back, change-row and focus passed")
