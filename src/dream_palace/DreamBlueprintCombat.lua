local Model = require("DreamBlueprintModel")
local Combat = {}
local Progress = require("BloodyPalaceProgress")
local Pressure = require("DreamPalacePressure")
local enemies = Model.byId

-- Extend the existing marked places inside the same arena footprint. The ordinary
-- spawn path still checks ground slope, capsule height, separation and player distance.
local function positions(scene, regular)
    local all, seen = {}, {}
    local function add(p)
        local key = ("%.0f:%.0f"):format(p.X, p.Y)
        if not seen[key] then all[#all+1], seen[key] = p, true end
    end
    local layout = assert(scene.palacePlacement)
    for _,p in ipairs(regular and layout.mobs or layout.bosses) do add(p) end
    for _,p in ipairs(regular and layout.bosses or layout.mobs) do add(p) end
    local left,right,near,far = math.huge,-math.huge,math.huge,-math.huge
    for _,p in ipairs(scene.spawnPoints) do
        add(p)
        left,right,near,far = math.min(left,p.X),math.max(right,p.X),math.min(near,p.Y),math.max(far,p.Y)
    end
    for y=near,far,350 do
        for x=left,right,350 do add({X=x,Y=y}) end
    end
    return all
end
local mobPositions,bossPositions
function Combat.positions(scene, regular)
    if not mobPositions then mobPositions,bossPositions=positions(scene,true),positions(scene,false) end
    return regular and mobPositions or bossPositions
end

function Combat.preflight(plan, freshRunBase)
    local scene = require("ArenaScenes").get("xigu","bloody-palace")
    local upper = #Combat.positions(scene,true)
    for number,f in pairs(plan.floors) do
        if f.limit>9007199254740 then return nil,("第 %d 层：限时超出战斗时钟的毫秒精度"):format(number) end
        for i,wave in ipairs(f.waves) do
            local count,bindings = 0,0
            for _,slot in ipairs(wave) do
                local where=("第 %d 层第 %d 波 · %s："):format(number,i,enemies[slot.id].name)
                if slot.id=="BP_Monster_LengTu" then return nil,where.."当前游戏战斗入口已停用冷荼适配器" end
                if slot.qty > upper-count then return nil,where.."阵容超过本场地可用候选落点" end
                count=count+slot.qty
                if slot.pressure and Model.supportsPressure(slot.id) then
                    if not Pressure.available() then return nil,where.."此游戏版本未启用自定义压力" end
                    bindings=bindings+slot.qty
                    if bindings>16 then return nil,where.."每波最多可为 16 个首领设置自定义压力" end
                end
            end
        end
    end
    if freshRunBase then
        local ok, problem = pcall(Combat.identity, Combat.runPath(freshRunBase, plan), plan, false)
        if not ok then return nil, problem end
    end
    return true
end

function Combat.entry(plan,number)
    local f=Model.floorAt(plan,number)
    local entry={id="dream_blueprint_floor_"..number,name=plan.name,category="bloody-palace",
        categoryName="造梦",stages={},limit=f.limit,rest=f.rest}
    for i,wave in ipairs(f.waves) do
        local stage={name=("第 %d 波"):format(i),members={},enemyCycle=0,regularMobs=true,blueprint=true}
        for _,slot in ipairs(wave) do
            local source=assert(enemies[slot.id],"蓝图敌人不存在："..slot.id)
            local member={id=source.id,name=source.name,classPath=source.classPath,regularMob=source.regularMob,
                capsuleRadius=source.capsuleRadius,capsuleHalfHeight=source.capsuleHalfHeight,
                blueprint=true,recovery=slot.recovery}
            if slot.pressure and Model.supportsPressure(slot.id) then member.pressure=slot.pressure end
            if not member.regularMob then stage.regularMobs=false end
            for _=1,slot.qty do stage.members[#stage.members+1]=member end
        end
        entry.stages[i]=stage
    end
    return entry,0,f.rest
end

function Combat.runPath(base,plan)
    local stem=assert(base:match("^(.*)%.tsv$"),"蓝图存点路径无效")
    return stem.."-blueprint-"..Model.rulesKey(plan)..".tsv"
end
-- Persist the full canonical rules beside the compact path. A short-key
-- collision must never adopt or discard progress from another blueprint.
function Combat.identity(path,plan,create)
    local fileName=path..".rules"
    local expected=Model.encode({name="rules",total=plan.total,floors=plan.floors})
    local file,reason,code=io.open(fileName,"rb")
    if file then
        local bytes=file:read(#expected+1)
        assert(file:close() and bytes==expected,"蓝图记录签名冲突或文件受损")
        return true
    end
    assert(code==2,reason)
    -- A missing signature is a new namespace only if it has no prior records.
    -- Otherwise a failed fresh start could attach someone else's checkpoint.
    for _, candidate in ipairs({path, path .. ".previous", path .. ".results", path .. ".ended"}) do
        local record, problem, errorCode = io.open(candidate, "rb")
        if record then
            record:close()
            error("已有挑战记录缺少规则签名，请恢复文件：" .. fileName, 0)
        end
        assert(errorCode == 2, problem)
    end
    if not create then return false end
    local tmp=fileName..".tmp-"..os.time().."-"..tostring({}):gsub("[^%x]","")
    file=assert(io.open(tmp,"wb"))
    local wrote=file:write(expected)
    local closed=file:close()
    if not wrote or not closed then os.remove(tmp);error("蓝图规则写入失败") end
    local moved=os.rename(tmp,fileName)
    if not moved then os.remove(tmp);return assert(Combat.identity(path,plan,false),"蓝图规则提交失败") end
    return true
end
function Combat.load(base,plan)
    local path=Combat.runPath(base,plan)
    if Combat.identity(path,plan,false) then return Progress.load(path,true,plan.total) end
end

function Combat.recovery(stage,actors)
    local targets={}
    for i,m in ipairs(stage.members) do
        if m.recovery and m.recovery.rate>0 then
            targets[#targets+1]={actor=actors[i],rate=m.recovery.rate/100,delay=m.recovery.delay}
        end
    end
    return #targets>0 and targets or nil
end

function Combat.bindPressure(challenge,pawn)
    local runs={}
    local function close()
        for _,run in ipairs(runs) do run:close() end
    end
    for i,m in ipairs(challenge.entry.stages[challenge.stageIndex].members) do
        if m.pressure and Model.supportsPressure(m.id) then
            local ok,run=pcall(Pressure.new,pawn,{{actor=challenge.bosses[i],id=m.id}},m.pressure,challenge.stageIndex)
            if not ok then
                close()
                error(("第 %d 层第 %d 波 · %s #%d 压力未能生效：%s"):format(
                    challenge.palace.floor,challenge.stageIndex,m.name,i,tostring(run)),0)
            end
            runs[#runs+1]=run
        end
    end
    if #runs>0 then
        return {close=close,sample=function(_,now) for _,run in ipairs(runs) do run:sample(now) end end}
    end
end

-- Per actor: a mixed wave's second boss cannot replace the first boss's owner.
function Combat.mechanics(pawn,gameplay,system,scene,stage,nextStage)
    local single=require("BloodyPalaceMechanics")
    local all,byId={},{}
    local group={}
    function group:close() for i=#all,1,-1 do all[i]:close() end end
    function group:bind(actor,id,ground)
        local slots=byId[id]
        if slots then
            local rec=table.remove(slots,1)
            if rec then rec:bind(actor,id,ground) end
        end
    end
    for _,method in ipairs({"update","preserveLeiDangHealth"}) do
        group[method]=function(_,...) for _,rec in ipairs(all) do rec[method](rec,...) end end
    end
    function group:deathEffectFinished(...)
        local finished=true
        for _,rec in ipairs(all) do if not rec:deathEffectFinished(...) then finished=false end end
        return finished
    end
    local ok,reason=pcall(function()
        for _,m in ipairs(stage.members) do
            if not m.regularMob then
                local leiDangNext=false
                if m.id=="BP_Monster_LeiDang" and nextStage then
                    for _,n in ipairs(nextStage.members) do
                        if n.id=="BP_Monster_LeiDang_P2" then leiDangNext=true;break end
                    end
                end
                local prior = byId[m.id]
                local rec,wait=single.new(pawn,gameplay,system,scene,{members={m}},leiDangNext,false,
                    prior and prior[1])
                if wait then error(wait,0) end
                if rec then
                    all[#all+1]=rec
                    byId[m.id]=byId[m.id] or {}
                    table.insert(byId[m.id],rec)
                end
            end
        end
    end)
    if not ok then group:close();return nil,reason end
    return #all>0 and group or nil
end

function Combat.clock(palace,now)
    local duration=palace.blueprintBank or 0
    if palace.blueprintSince and now then
        duration=duration+math.max(0,math.floor((now-palace.blueprintSince)*1000+.5))
    end
    return duration
end
function Combat.stopClock(palace,now)
    palace.blueprintBank, palace.blueprintSince=Combat.clock(palace,now),nil
end
return Combat
