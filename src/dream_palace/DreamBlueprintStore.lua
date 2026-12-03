local Model = require("DreamBlueprintModel")
local Store = {}
local maxFile = math.ceil(1024*1024*4/3)+32

local function directory(base)
    local parent = type(base)=="string" and base:match("^(.*[/\\])")
    return assert(parent, "蓝图账户存档位置不可用")
end
function Store.paths(base)
    local account = directory(base)
    return {
        draft = account .. "PBZDreamBlueprint-draft.txt",
        import = account .. "PBZDreamBlueprint-import.txt",
        export = account .. "PBZDreamBlueprint-export.txt",
    }
end
local function read(path)
    local f,why,code = io.open(path,"rb")
    if not f then
        if code==2 then return nil end
        error(why or "无法读取蓝图文件",0)
    end
    local bytes,detail = f:read(maxFile+1)
    local closed=f:close()
    assert(closed and not detail,"读取蓝图文件失败")
    -- The extra byte is enough for Model.decode to reject oversized data.
    -- Return it so that draft recovery can still check the previous revision.
    return bytes or ""
end
local function atomic(path,code)
    local data=code.."\n"
    local previous=path..".previous"
    local current, backup=read(path),read(previous)
    if data==current then return end
    local tmp=("%s.new-%d-%s"):format(path,os.time(),tostring({}):gsub("[^%w]",""))
    local ok,err=pcall(function()
        local f=assert(io.open(tmp,"wb"))
        local wrote, detail=f:write(data)
        local flushed=f:flush()
        local closed=f:close()
        assert(wrote and flushed and closed,detail or "蓝图写入失败")
        assert(read(tmp)==data, "蓝图写入后校验失败")
        assert(read(path)==current and read(previous)==backup,"蓝图文件已被其他进程更新，请重试")
        if current then
            if backup and not pcall(Model.decode,current) and pcall(Model.decode,backup) then
                -- Preserve the recoverable backup when replacing a damaged current copy.
                assert(os.remove(path),"无法替换损坏的蓝图文件")
            else
                if backup then assert(os.remove(previous),"无法轮换蓝图备份") end
                assert(os.rename(path,previous),"无法备份原蓝图")
            end
        end
        assert(os.rename(tmp,path),"无法提交蓝图文件")
    end)
    if not ok then os.remove(tmp); error(err,0) end
end
function Store.saveDraft(base,plan)
    local path=Store.paths(base).draft
    atomic(path,Model.encode(plan))
    return path
end
function Store.loadDraft(base)
    local path=Store.paths(base).draft
    local current=read(path)
    local problem
    if current then
        local ok,plan=pcall(Model.decode,current)
        if ok then return plan end
        problem=plan
    end
    local backup=read(path..".previous")
    if backup then return Model.decode(backup) end
    if problem then error(problem,0) end
end
function Store.exportSeed(base,plan)
    local path=Store.paths(base).export
    local code=Model.encode(plan)
    atomic(path,code)
    return code,path
end
function Store.importSeed(base)
    local path=Store.paths(base).import
    local content=assert(read(path),"未找到导入文件。请粘贴种子，或将种子保存到下方显示的路径。")
    local plan=Model.decode(content)
    return plan,Model.encode(plan)
end
return Store
