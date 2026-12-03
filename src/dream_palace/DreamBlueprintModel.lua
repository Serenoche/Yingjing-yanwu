-- ZM-P2 format and ruleset 1 are shared with the offline blueprint editor.
-- Wire numbers are fixed in this ruleset, independent of translated labels or sort order.
local Model = { catalog = {}, byId = {} }
local byWire = {}
local maxInteger, maxPayload = 9007199254740991, 1024 * 1024
local bossWireOrder = {
    "BP_Monster_MobMan_Elite_Sword",
    "BP_Monster_PengMeng_Axe",
    "BP_Monster_HookMan",
    "BP_Monster_YuCong_FirstTime",
    "BP_Monster_HookMan_P2",
    "BP_Monster_AHua_GuiTouDao",
    "BP_Monster_Scavenger",
    "BP_Monster_QiShu_Bing",
    "BP_Monster_MoTian_LongZhu_01",
    "BP_Monster_MoTian",
    "BP_Monster_HuaQianXIao",
    "BP_Monster_LuanShi",
    "BP_Monster_JingYe",
    "BP_Monster_ChiLian",
    "BP_Monster_ChiLian_P2",
    "BP_Monster_YuCong",
    "BP_Monster_YuCong_P1",
    "BP_Monster_YuCong_WuLi",
    "BP_Monster_YuCong_Bing",
    "BP_Monster_YuCong_HunDun",
    "BP_Monster_Zhuobi",
    "BP_Monster_CanQu_BiHai",
    "BP_Monster_BiYuan",
    "BP_Monster_FemaleVessel_YuZan",
    "BP_Monster_QiShu_Huo",
    "BP_Monster_Danghui",
    "BP_Monster_MuXiaoKui",
    "BP_Monster_MuXiaoKui_P2",
    "BP_Monster_Yuu",
    "BP_Monster_TieGui",
    "BP_Monster_XiaoXue",
    "BP_Monster_WanJun_JinGua",
    "BP_Monster_EMei_Sword_Top",
    "BP_Monster_HuaShan_Blue",
    "BP_Monster_HuaShan_JianOu",
    "BP_Monster_WuLengShuang",
    "BP_Monster_YuBi",
    "BP_Monster_GuiChai_Red",
    "BP_Monster_GuiChai_Red_P2",
    "BP_Monster_GuiChai_Yellow_MoDao",
    "BP_Monster_GuiChai_Yellow_ShuangGou",
    "BP_Monster_HuoDaoDuiZhang",
    "BP_Monster_GuiChai_Cyan_ShuangYue",
    "BP_Monster_QiShu_Du",
    "BP_Monster_HuaShan_RedTroop_BigBro",
    "BP_Monster_DuYanBoss",
    "BP_Monster_YouLong_Harpoon",
    "BP_Monster_YanQianSui",
    "BP_Monster_WuXuan",
    "BP_Monster_GuWanYue",
    "BP_Monster_Maddoctor_Elite",
    "BP_Monster_YouLong_SecondBrother",
    "BP_Monster_QiShu_Lei",
    "BP_Monster_ChangHong_Spear",
    "BP_Monster_ChangHong_P2",
    "BP_Monster_LionDancer",
    "BP_Monster_LionDancer_P2",
    "BP_Monster_MobMan_Elite",
    "BP_Monster_GreatBladeMan",
    "BP_Monster_YanYan_Club",
    "BP_Monster_JadeMaskMan",
    "BP_Monster_MBoss",
    "BP_Monster_MBossVariants",
    "BP_Monster_YingMei_RedShadowBoneBlade",
    "BP_Monster_FemaleVessel_YuDing",
    "BP_Monster_LeiDang",
    "BP_Monster_LeiDang_P2",
    "BP_Monster_PowerMan",
    "BP_Monster_PowerMan_P2",
    "BP_Monster_LengTu",
    "BP_Monster_MengHua",
    "BP_Monster_ZuoShang_Ending",
    "BP_Monster_ZuoShang_P2",
    "BP_Monster_FengXueDaoKe",
    "BP_Monster_EMei_Sword_JianZhen",
}

local function register(source, wire, kind)
    assert(not byWire[wire] and not Model.byId[source.id], "重复蓝图敌人编号")
    local row = {}
    for k,v in pairs(source) do row[k] = v end
    if row.id == "BP_Monster_EMei_Sword_JianZhen" then row.name = row.name.."（剑阵）" end
    row.wire, row.kind, row.regularMob = wire, kind, kind ~= "首领"
    Model.catalog[#Model.catalog+1], Model.byId[row.id], byWire[wire] = row, row, row
end
for _,row in ipairs(require("TrainingMobCatalog")) do
    local category, number = row.id:match("^([ME])(%d+)$")
    assert(number, "无法识别蓝图杂兵编号")
    register(row, tonumber(number) + (category == "E" and 1000 or 0), category == "E" and "精英" or "杂兵")
end
local bosses = require("BossCatalog")
for i,id in ipairs(bossWireOrder) do
    local source = bosses[id]
    if source then register(source, 1999+i, "首领") end
end
table.sort(Model.catalog, function(a,b) return a.wire < b.wire end)

function Model.supportsPressure(id)
    local enemy = Model.byId[id]
    return enemy ~= nil and not enemy.regularMob
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local clone = {}
    for k,v in pairs(value) do clone[k] = copy(v) end
    return clone
end
function Model.newSlot(id)
    id = id or "M001"
    assert(Model.byId[id], "未知的蓝图敌人")
    return {id=id, qty=1}
end
function Model.defaultFloor() return {limit=0, rest=false, waves={{Model.newSlot()}}} end
local function integer(n)
    return type(n) == "number" and n >= 0 and n <= maxInteger and n % 1 == 0
end
function Model.newPlan(name,total)
    total = total or 1
    assert(integer(total) and total > 0, "蓝图总层数无效")
    return {name=name or "造梦", total=total, floors={}}
end
function Model.floorAt(plan, n)
    assert(integer(n) and n >= 1 and n <= plan.total, "楼层编号超出蓝图范围")
    local f = plan.floors[n]
    return f and copy(f) or Model.defaultFloor()
end
function Model.demo()
    local function group(id, qty, mode, value, delay, rate)
        return {id=id, qty=qty, pressure=mode and {mode=mode, value=value} or nil,
            recovery=rate and {delay=delay, rate=rate} or nil}
    end
    return {name="虎关三试", total=3, floors={
        {limit=90, rest=false, waves={
            {group("E039",1,nil,nil,1.5,12), group("M012",2)},
            {group("BP_Monster_LeiDang",1,"minimum",40,2,8), group("M001",3)}}},
        {limit=0, rest=true, waves={{group("M003",4), group("M014",2)}}},
        {limit=120, rest=false, waves={
            {group("BP_Monster_LeiDang",1)}, {group("BP_Monster_LeiDang_P2",1,"fixed",60,1,16)}}}
    }}
end

local function dense(t, detail)
    assert(type(t) == "table", detail)
    local count = 0
    for k in pairs(t) do
        assert(integer(k) and k > 0 and k <= #t, detail)
        count = count+1
    end
    assert(count == #t and count > 0, detail)
    return count
end
function Model.supportsReal(n)
    -- Rule values outside the safe integer range use an IEEE-754 double on the wire.
    return type(n) == "number" and n >= 0 and n < math.huge and n == n + 0.0
end
local function trim(text)
    local first = text:find("%S")
    if not first then return "" end
    return text:sub(first, text:match("^.*()%S"))
end
function Model.normalizeName(text)
    assert(type(text) == "string", "蓝图名称须为 1 至 96 字")
    local name = trim(text)
    local length = utf8.len(name)
    assert(length and length > 0 and length <= 96 and not name:find("[%z\1-\31\127]"), "蓝图名称须为 1 至 96 字")
    return name
end
local function isDefault(f)
    if f.limit ~= 0 or f.rest or #f.waves ~= 1 or #f.waves[1] ~= 1 then return false end
    local s = f.waves[1][1]
    return s.id == "M001" and s.qty == 1 and not s.pressure and not (s.recovery and s.recovery.rate ~= 0)
end

local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local chars, digits, checksumTable = {}, {}, {}
for n=0,63 do
    local c = alphabet:sub(n+1,n+1)
    chars[n], digits[c:byte()] = c, n
end
for n=0,255 do
    local v = n
    for _=1,8 do v = (v >> 1) ~ ((v & 1) == 1 and 0xedb88320 or 0) end
    checksumTable[n] = v
end
local function crc(bytes)
    local sum = 0xffffffff
    for i=1,#bytes do sum = checksumTable[(sum ~ bytes:byte(i)) & 255] ~ (sum >> 8) end
    return ("%08x"):format((~sum) & 0xffffffff)
end
local function base64(bytes)
    return (bytes:gsub("..?.?",function(group)
        local a,b,c = group:byte(1,3)
        local bits = (a << 16) | ((b or 0) << 8) | (c or 0)
        return chars[bits >> 18]..chars[(bits >> 12) & 63]..
            (b and chars[(bits >> 6) & 63] or "")..(c and chars[bits & 63] or "")
    end))
end
local function unbase64(text)
    assert(#text % 4 ~= 1, "蓝图种子长度不完整")
    return (text:gsub("..?.?.?",function(group)
        local a,b,c,d = group:byte(1,4)
        local v = (digits[a] << 18) | (digits[b] << 12) | ((digits[c] or 0) << 6) | (digits[d] or 0)
        if d then return string.char(v >> 16,(v >> 8) & 255,v & 255) end
        if c then return string.char(v >> 16,(v >> 8) & 255) end
        return string.char(v >> 16)
    end))
end
local function payload(plan)
    assert(type(plan) == "table" and type(plan.floors) == "table" and type(plan.name) == "string", "蓝图结构无效")
    local name = Model.normalizeName(plan.name)
    assert(integer(plan.total) and plan.total > 0, "总层数须为正整数")
    local out, size = {}, 0
    local function append(s)
        size = size+#s
        assert(size <= maxPayload,"蓝图超出单次分享容量")
        out[#out+1] = s
    end
    local function byte(b) append(string.char(b)) end
    local function uint(n)
        while n >= 128 do byte(n % 128 + 128); n = math.floor(n / 128) end
        byte(n)
    end
    local function real(n)
        assert(Model.supportsReal(n),"蓝图规则数值须为可无损保存的有限非负数")
        if integer(n) then byte(0); uint(n)
        else byte(1); append(string.pack(">d",n)) end
    end
    byte(1); byte(1)
    uint(#name); append(name); uint(plan.total)
    local keys = {}
    for k,f in pairs(plan.floors) do
        assert(integer(k) and k >= 1 and k <= plan.total, "楼层编号超出蓝图范围")
        assert(type(f) == "table" and Model.supportsReal(f.limit) and type(f.rest) == "boolean", "楼层限时或补给配置无效")
        dense(f.waves,"每层至少需要一波敌人")
        keys[#keys+1] = k
    end
    table.sort(keys)
    local changed = {}
    for _,k in ipairs(keys) do
        local f = plan.floors[k]
        for w,wave in ipairs(f.waves) do
            dense(wave, "第 "..k.." 层第 "..w.." 波需要敌人")
            for g,s in ipairs(wave) do
                local location = ("第 %d 层第 %d 波第 %d 组"):format(k,w,g)
                assert(type(s) == "table" and Model.byId[s.id] and integer(s.qty) and s.qty > 0, location.."敌人或数量无效")
                local p,r = s.pressure,s.recovery
                if p ~= nil then
                    assert(type(p)=="table" and (p.mode=="fixed" or p.mode=="minimum") and type(p.value)=="number"
                        and p.value>=-100 and p.value<=100 and p.value%1==0, location.."压力设置无效")
                end
                if r ~= nil then
                    assert(type(r)=="table" and Model.supportsReal(r.rate) and Model.supportsReal(r.delay), location.."回气设置无效")
                end
            end
        end
        if not isDefault(f) then changed[#changed+1] = k end
    end
    uint(#changed)
    for _,k in ipairs(changed) do
        local f = plan.floors[k]
        uint(k); real(f.limit); byte(f.rest and 1 or 0); uint(#f.waves)
        for _,wave in ipairs(f.waves) do
            uint(#wave)
            for _,s in ipairs(wave) do
                uint(Model.byId[s.id].wire); uint(s.qty)
                local p,r = s.pressure,s.recovery
                local recovery = r and r.rate > 0
                byte((p and (p.mode=="fixed" and 1 or 2) or 0) + (recovery and 4 or 0))
                if p then byte(p.value+100) end
                if recovery then real(r.delay); real(r.rate) end
            end
        end
    end
    return table.concat(out)
end
function Model.encode(plan)
    local bytes = payload(plan)
    return "ZM-P2-"..base64(bytes).."."..crc(bytes)
end
function Model.decode(input)
    assert(type(input) == "string" and #input <= math.ceil(maxPayload*4/3)+32, "蓝图种子超长或为空")
    local code = trim(input:gsub("^\239\187\191",""))
    local body, sum = code:match("^ZM%-P2%-([A-Za-z0-9_%-]+)%.(%x%x%x%x%x%x%x%x)$")
    assert(body, "需要完整的 ZM-P2 蓝图种子")
    local bytes = unbase64(body)
    assert(#bytes<=maxPayload and crc(bytes)==sum,"种子校验失败，请重新复制")
    local cursor=1
    local function byte()
        local n=bytes:byte(cursor)
        assert(n,"种子数据不完整")
        cursor=cursor+1
        return n
    end
    local function uint()
        local value,scale=0,1
        for _=1,8 do
            local b=byte()
            value=value+(b%128)*scale
            assert(integer(value),"种子整数超出精度范围")
            if b<128 then return value end
            scale=scale*128
        end
        error("种子整数编码无效")
    end
    local function real()
        local tag=byte()
        if tag==0 then return uint() end
        assert(tag==1 and cursor+7<=#bytes,"种子数值不完整")
        local n
        n,cursor=string.unpack(">d",bytes,cursor)
        assert(Model.supportsReal(n),"蓝图数值无效")
        return n
    end
    assert(byte()==1 and byte()==1,"需要匹配的蓝图规则和敌人目录版本")
    local size=uint()
    assert(size>=1 and size<=384 and cursor+size-1<=#bytes,"蓝图名称长度无效")
    local name=bytes:sub(cursor,cursor+size-1)
    cursor=cursor+size
    local total,count=uint(),uint()
    assert(total>=1 and count<=total and count<=#bytes-cursor+1,"蓝图楼层索引无效")
    local plan=Model.newPlan(name,total)
    for _=1,count do
        local n=uint()
        local limit, rest, waves=real(),byte(),uint()
        assert(n>=1 and n<=total and not plan.floors[n] and rest<=1 and waves>=1 and waves<=#bytes-cursor+1,"楼层规则无效")
        local floor={limit=limit,rest=rest==1,waves={}}
        for w=1,waves do
            local groups=uint()
            assert(groups>=1 and groups<=#bytes-cursor+1,"敌人组数据无效")
            local wave={}
            for g=1,groups do
                local row,qty,flags=byWire[uint()],uint(),byte()
                local mode=flags & 3
                assert(row and qty>=1 and flags<=6 and mode~=3, ("第 %d 层第 %d 波第 %d 组缺少敌人或规则"):format(n,w,g))
                local slot={id=row.id,qty=qty}
                if mode~=0 then slot.pressure={mode=mode==1 and "fixed" or "minimum",value=byte()-100} end
                if flags & 4 ~= 0 then
                    local delay,rate = real(),real()
                    slot.recovery={delay=delay,rate=rate}
                end
                wave[g]=slot
            end
            floor.waves[w]=wave
        end
        plan.floors[n]=floor
    end
    assert(cursor==#bytes+1 and Model.encode(plan)==code,"种子格式无效，请重新复制")
    return plan
end
function Model.rulesKey(plan)
    local bytes=payload({name="R",total=plan.total,floors=plan.floors})
    return "b2-"..crc(bytes)..crc(bytes:reverse())
end
function Model.sameRules(left,right)
    return payload({name="R",total=left.total,floors=left.floors}) ==
        payload({name="R",total=right.total,floors=right.floors})
end
return Model
