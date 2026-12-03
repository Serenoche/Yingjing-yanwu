-- The PAK owns readings and drawing. This adapter attaches it only to native
-- HP widgets belonging to the arena's current controller and target roster.
local Hud, session = {}, nil
local PANEL = "/Game/PBZArenaHud/WBP_ArenaStatusPanel.WBP_ArenaStatusPanel_C"
local READER = "/Game/PBZArenaHud/BP_ArenaStatusReader.BP_ArenaStatusReader_C"
local bars = {
    {name="WB_BossHPBar", field="Character", frame="Image_187", boss=true},
    {name="WB_EnemyHPBar", field="SelfActor", frame="Image"},
}
local colors = {
    {.35,.90,.95}, {.35,.77,1}, {1,.38,.12}, {.49,.85,.30},
    {.91,.16,.22}, {.38,.30,.87}, {1,.67,.76}, {.78,.47,1},
}
local function valid(o)
    local t=type(o)
    return (t=="userdata" or t=="table") and type(o.IsValid)=="function" and o:IsValid()
end
local function same(a,b)
    return valid(a) and valid(b) and (rawequal(a,b) or a:GetAddress()==b:GetAddress())
end
local function param(o)
    if (type(o)=="userdata" or type(o)=="table") and type(o.type)=="function" then
        local t=o:type()
        if t=="RemoteUnrealParam" or t=="LocalUnrealParam" then return o:get() end
    end
    return o
end
local function requireObject(path)
    local o=StaticFindObject(path)
    assert(valid(o),"异常条所需资源尚未就绪 "..path)
    return o
end
local function loadClass(path,base)
    local cls=StaticFindObject(path)
    if not valid(cls) then
        local sys=requireObject("/Script/Engine.Default__KismetSystemLibrary")
        cls=sys:LoadClassAsset_Blocking(sys:Conv_SoftClassPathToSoftClassRef(sys:MakeSoftClassPath(path)))
    end
    assert(valid(cls) and not cls:HasAnyFlags(0x08023600),"无法加载异常条 PAK 类 "..path)
    if base then assert(cls:IsChildOf(base),"异常条资源父类不符 "..path) end
    return cls
end
local function make(class,tree)
    local w=StaticConstructObject(requireObject("/Script/UMG."..class),tree)
    assert(valid(w),"无法创建状态条布局 "..class)
    w:SetVisibility(3)
    return w
end
local function hook(s,path,fn)
    requireObject(path)
    local pre,post=RegisterHook(path,function(...)
        if s.closed or session~=s then return end
        local ok,why=pcall(fn,...)
        if not ok and why~=s.hookError then
            s.hookError=why
            print("[PBZStatusHud] "..path.." "..tostring(why).."\n")
        end
    end)
    assert(type(pre)=="number" and type(post)=="number" and (pre>=0 or post>=0),"无法绑定 "..path)
    local handle={path,pre,post}
    s.hooks[#s.hooks+1]=handle
    return handle
end
local function dimensions(widget,slate)
    local d=widget:GetDesiredSize()
    local w,h=d.X,d.Y
    if type(w)=="number" and type(h)=="number" and w>0 and h>0 then return w,h end
    -- Slate exposes the arranged size of both images and overlays as FVector2D.
    -- FSlateBrush.ImageSize is an opaque compatibility struct in this build.
    local cached=slate:GetLocalSize(widget:GetCachedGeometry())
    w,h=cached.X,cached.Y
    assert(type(w)=="number" and type(h)=="number" and w>0 and h>0,"等待原版血条完成布局")
    return w,h
end
local function axis(size,parent,lead,trail,align)
    if align==0 then return math.max(0,parent-lead-trail),(lead-trail)*.5 end
    if align==1 then return size,lead+(size-parent)*.5 end
    if align==3 then return size,(parent-size)*.5-trail end
    return size,(lead-trail)*.5
end
local function geometry(frame,host,slate)
    local w,h=dimensions(frame,slate)
    local pw,ph=dimensions(host,slate)
    local slot=frame.Slot
    local p=slot.Padding
    local x,y
    w,x=axis(w,pw,p.Left,p.Right,slot.HorizontalAlignment)
    h,y=axis(h,ph,p.Top,p.Bottom,slot.VerticalAlignment)
    local t=frame.RenderTransform
    local sx,sy=t.Scale.X,t.Scale.Y
    local tx,ty=t.Translation.X,t.Translation.Y
    local pivot=frame.RenderTransformPivot
    return w*math.abs(sx),h*math.abs(sy),x+tx+(sx-1)*w*(.5-pivot.X),y+ty+(sy-1)*h*(.5-pivot.Y)
end
local function padding(slot)
    local p=slot.Padding
    return {Left=p.Left,Top=p.Top,Right=p.Right,Bottom=p.Bottom}
end
local function reserve(view,height)
    local name=view.name
    if not name or name.lost or not valid(name.widget) or not same(name.widget.Slot,name.slot) then return end
    local old,p=padding(name.slot),name.original
    if math.abs(old.Top-(p.Top+name.added))>.001 or old.Bottom~=p.Bottom or old.Left~=p.Left or old.Right~=p.Right then
        name.lost=true
        return
    end
    if name.added~=height then
        name.slot:SetPadding({Left=p.Left,Top=p.Top+height,Right=p.Right,Bottom=p.Bottom})
        name.added=height
    end
end
local function paintSkin(panel,bar,frame)
    local source=bar.BreakmeterBar
    if not valid(source) or not valid(source.MID_Bar) or not valid(source.ImageBar) then return end
    local original=source.MID_Bar
    if not valid(original.Parent) then return end
    local lib=requireObject("/Script/Engine.Default__KismetMaterialLibrary")
    for i,c in ipairs(colors) do
        local outline=panel["Frame"..(i-1)]
        local fill=panel["Fill"..(i-1)]
        if not valid(outline) or not valid(fill) then return end
        local mid=lib:CreateDynamicMaterialInstance(panel,original.Parent,FName("None"),0)
        if valid(mid) and not same(mid,original) then
            mid:CopyParameterOverrides(original)
            mid:SetVectorParameterValue(FName("Color_FG"),{R=c[1],G=c[2],B=c[3],A=1})
            mid:SetVectorParameterValue(FName("TaintColor_FG"),{R=c[1]*.23,G=c[2]*.23,B=c[3]*.23,A=1})
            local tint=frame.ColorAndOpacity
            outline:SetBrush(frame.Brush)
            outline:SetColorAndOpacity({R=tint.R,G=tint.G,B=tint.B,A=tint.A})
            fill:SetBrush(source.ImageBar.Brush)
            fill:SetBrushFromMaterial(mid)
            outline:SetVisibility(3)
        end
    end
end
local function layout(s,v,r)
    local bar,def=v.bar,v.def
    local frame=bar[def.frame]
    assert(valid(frame),"等待原版杀气条边框")
    local host=frame:GetParent()
    assert(valid(host) and host:IsA(s.overlayClass),"等待原版血条容器")
    local width,height,x,y=geometry(frame,host,s.slate)
    assert(width>=16 and width<=8192,"原版血条宽度尚未就绪")
    local tree=bar.WidgetTree
    assert(valid(tree),"等待原版 WidgetTree")
    local cls=loadClass(PANEL,s.widgetBase)
    -- A null OwningPlayer selects the parent UserWidget overload. UE constructs
    -- the panel in this bar's WidgetTree and inherits its local-player context.
    local made,panel=pcall(function() return param(s.widgetLibrary:Create(bar,cls,nil)) end)
    if not made or not valid(panel) or not panel:IsA(cls) then
        r.factoryFailed=true
        s.pending[r.id]=nil
        local reason=made and type(panel) or tostring(panel)
        error("已停止为此血条创建状态条 "..cls:GetFullName().." / "..bar:GetFullName().." / "..reason)
    end
    v.panel=panel
    panel:SetVisibility(3)
    local ok,why=pcall(paintSkin,panel,bar,frame)
    if not ok and not s.skinWarning then
        s.skinWarning=true
        print("[PBZStatusHud] 使用 PAK 自带样式 "..tostring(why).."\n")
    end
    -- A zero-size sibling keeps the native HP/qi bar's desired size and
    -- anchor unchanged. The panel below it expands with its visible rows.
    local anchor=make("SizeBox",tree)
    v.anchor=anchor
    anchor:SetWidthOverride(0)
    anchor:SetHeightOverride(0)
    local canvas=make("CanvasPanel",tree)
    anchor:SetContent(canvas)
    local box=make("SizeBox",tree)
    box:SetWidthOverride(width)
    box:SetContent(panel)
    local placement=canvas:AddChildToCanvas(box)
    placement:SetAutoSize(true)
    placement:SetPosition({X=x-width*.5,Y=def.boss and y+height*.5 or math.max(16,y+height*.5)})
    local slot=host:AddChildToOverlay(anchor)
    slot:SetHorizontalAlignment(2)
    slot:SetVerticalAlignment(2)
    if def.boss then
        local name=bar.BossNameHorBox
        if valid(name) and valid(name.Slot) then
            v.name={widget=name,slot=name.Slot,original=padding(name.Slot),added=0}
        end
    end
end
local function release(s,v)
    if v.panelId then s.byPanel[v.panelId]=nil end
    if s.heightHook and not next(s.byPanel) then
        -- The last live panel still owns its class at this point.
        UnregisterHook(table.unpack(s.heightHook))
        for i,handle in ipairs(s.hooks) do
            if handle==s.heightHook then table.remove(s.hooks,i);break end
        end
        s.heightHook=nil
    end
    if v.rows>0 then s.visible=s.visible-1;v.rows=0 end
    reserve(v,0)
    if valid(v.reader) then
        v.reader:DetachStatusView()
        v.reader:K2_DestroyComponent(v.actor)
    end
    v.reader=nil
    if valid(v.anchor) then v.anchor:RemoveFromParent() end
    v.anchor,v.panel=nil,nil
end
local function retire(s,r)
    if r.view then release(s,r.view);r.view=nil end
    s.pending[r.id]=nil
end
local function ownBar(s,bar)
    return valid(bar) and not bar:HasAnyFlags(0x08023610)
        and same(bar:GetOwningPlayer(),s.controller) and same(bar:GetWorld(),s.world)
end
local function observed(s,bar,actor,def)
    if not ownBar(s,bar) then return end
    local id=bar:GetAddress()
    local r=s.bars[id]
    if r and (not same(r.actor,actor) or not same(r.bar,bar)) then retire(s,r);s.bars[id]=nil;r=nil end
    if not valid(actor) or not same(actor:GetWorld(),s.world) then return end
    if not r then
        r={id=id,bar=bar,actor=actor,def=def}
        s.bars[id]=r
    end
    if not r.view and not r.factoryFailed and s.allowed[actor:GetAddress()] then s.pending[id]=r end
end
local function changedRows(s,v,rows)
    if type(rows)~="number" or rows~=math.floor(rows) or rows<0 or rows>8 then return end
    if rows>0 and v.rows==0 then s.visible=s.visible+1
    elseif rows==0 and v.rows>0 then s.visible=s.visible-1 end
    v.rows=rows
    reserve(v,s.covered and 0 or 19*rows)
end
local function bind(s,r)
    local actor=r.actor
    if not ownBar(s,r.bar) or not valid(actor) or actor:IsActorBeingDestroyed() or not s.allowed[actor:GetAddress()] then
        retire(s,r)
        return
    end
    -- Init can arrive before this actor property or the visual tree is ready.
    assert(same(r.bar[r.def.field],actor),"等待血条绑定本场目标")
    if r.view then release(s,r.view) end
    local v={bar=r.bar,actor=actor,def=r.def,rows=0}
    r.view=v
    layout(s,v,r)
    v.panelId=v.panel:GetAddress()
    s.byPanel[v.panelId]=v
    if not s.heightHook then
        s.heightHook=hook(s,PANEL..":StatusHeightChanged",function(ctx,count)
            local panel=param(ctx)
            local view=valid(panel) and s.byPanel[panel:GetAddress()]
            if view and same(view.panel,panel) then changedRows(s,view,param(count)) end
        end)
    end
    if s.covered then v.anchor:SetVisibility(1) end
    local identity=s.math:MakeTransform({X=0,Y=0,Z=0},{Pitch=0,Yaw=0,Roll=0},{X=1,Y=1,Z=1})
    local cls=loadClass(READER,s.componentBase)
    v.reader=param(actor:AddComponentByClass(cls,false,identity,false))
    assert(valid(v.reader) and v.reader:IsA(cls) and same(v.reader:GetOwner(),actor),"无法创建目标状态读取组件")
    assert(v.reader:AttachStatusView(actor,v.panel)~=false,"目标状态读取组件拒绝绑定")
    changedRows(s,v,v.panel.VisibleRows)
    s.pending[r.id]=nil
    print("[PBZStatusHud] 已挂接 "..r.def.name.." 目标 "..tostring(actor:GetAddress()).."\n")
end
local function checkCover(s,now)
    if s.visible<=0 or now<s.coverAt then return end
    s.coverAt=now+.25
    if not valid(s.layout) then
        local layout=param(s.ui:GetUILayOut(s.controller))
        if not valid(layout) or not same(layout:GetOwningPlayer(),s.controller) or not same(layout:GetWorld(),s.world) then return end
        s.layout=layout
    end
    if not valid(s.layout) then return end
    local covered=s.layout:HasModal() or s.layout:HasWidgetAboveLayer(s.gameLayer,true)
    if covered==s.covered then return end
    s.covered=covered
    for _,v in pairs(s.byPanel) do
        if valid(v.anchor) then v.anchor:SetVisibility(covered and 1 or 3);reserve(v,covered and 0 or v.rows*19) end
    end
end
local function install(s,lookup)
    s.widgetLibrary=requireObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    s.widgetBase=requireObject("/Script/UMG.UserWidget")
    s.componentBase=requireObject("/Script/Engine.ActorComponent")
    s.slate=requireObject("/Script/UMG.Default__SlateBlueprintLibrary")
    s.overlayClass=requireObject("/Script/UMG.Overlay")
    s.math=requireObject("/Script/Engine.Default__KismetMathLibrary")
    s.ui=requireObject("/Script/ProjectPBZ.Default__PBZBlueprintFunctionLibrary")
    s.gameLayer={TagName=FName("UI.Layer.Game")}
    for _,def in ipairs(bars) do
        local path="/Game/PBZContent/UI/Hud/"..def.name.."."..def.name.."_C"
        loadClass(path)
        hook(s,path..":Init",function(ctx,actor) observed(s,param(ctx),param(actor),def) end)
        hook(s,path..":Destruct",function(ctx)
            local bar=param(ctx)
            if not valid(bar) then return end
            local id=bar:GetAddress()
            local r=s.bars[id]
            if r and same(r.bar,bar) then retire(s,r);s.bars[id]=nil end
        end)
    end
    for _,def in ipairs(bars) do
        for _,bar in ipairs((lookup or FindAllOf)(def.name.."_C") or {}) do
            if ownBar(s,bar) then observed(s,bar,bar[def.field],def) end
        end
    end
end
function Hud.close()
    local s=session
    if not s then return end
    s.closed=true
    local failures={}
    for id,r in pairs(s.bars) do
        local ok,why=pcall(retire,s,r)
        if ok then s.bars[id]=nil else failures[#failures+1]=tostring(why) end
    end
    for i=#s.hooks,1,-1 do
        local handle=s.hooks[i]
        local ok,why=pcall(UnregisterHook,table.unpack(handle))
        if ok then
            if s.heightHook==handle then s.heightHook=nil end
            table.remove(s.hooks,i)
        else failures[#failures+1]=tostring(why) end
    end
    if #failures>0 then
        -- A map can be tearing down its widgets at the same time. Keep the
        -- outstanding handles and retry only this failed cleanup operation.
        if not s.cleanupScheduled and type(LoopInGameThreadWithDelay)=="function" then
            s.cleanupScheduled=true
            local scheduled=pcall(LoopInGameThreadWithDelay,500,function()
                return session~=s or pcall(Hud.close)
            end)
            if not scheduled then s.cleanupScheduled=false end
        end
        error(table.concat(failures," / "))
    end
    session=nil
end
function Hud.needsCleanupRetry()
    return session and session.closed and not session.cleanupScheduled
end
local function syncTargets(s,actors)
    local changed=#actors~=#s.roster
    if not changed then
        for i,actor in ipairs(actors) do
            if not rawequal(actor,s.roster[i]) and not same(actor,s.roster[i]) then changed=true;break end
        end
    end
    if not changed then return end
    s.roster,s.allowed={},{}
    for i,actor in ipairs(actors) do
        s.roster[i]=actor
        if valid(actor) and same(actor:GetWorld(),s.world) then s.allowed[actor:GetAddress()]=true end
    end
    for _,r in pairs(s.bars) do
        if valid(r.actor) and s.allowed[r.actor:GetAddress()] then
            if not r.view and not r.factoryFailed then s.pending[r.id]=r end
        else retire(s,r) end
    end
end
function Hud.update(controller,actors,now,lookup,stage)
    if not valid(controller) or not actors or #actors==0 then Hud.close();return true end
    local world=controller:GetWorld()
    if not valid(world) then Hud.close();return false end
    local s=session
    if s and (s.closed or not same(controller,s.controller) or not same(world,s.world) or s.stage~=stage or now<s.now) then
        Hud.close();s=nil
    end
    if not s then
        s={controller=controller,world=world,stage=stage,bars={},hooks={},byPanel={},pending={},roster={},allowed={},
            visible=0,coverAt=now,covered=false}
        session=s
        syncTargets(s,actors)
        local ok,why=pcall(install,s,lookup)
        if not ok then Hud.close();error(why,0) end
    else syncTargets(s,actors) end
    s.now=now
    for id,r in pairs(s.pending) do
        if now>=(r.retry or 0) then
            local ok,why=pcall(bind,s,r)
            if not ok then
                if r.view then
                    local clean=pcall(release,s,r.view)
                    if clean then r.view=nil end
                end
                if r.error~=tostring(why) then
                    r.error=tostring(why)
                    print("[PBZStatusHud] 等待本场目标 "..tostring(id).." "..r.error.."\n")
                end
                if not r.factoryFailed then r.retry=now+.5 end
            end
        end
    end
    checkCover(s,now)
    return true
end
return Hud
