local catalog = require("MingzhuMobCatalog")
local Policy = {}

-- The fixed MIE profile has the same probability and waiting rules for all
-- seven roles. Only movement and reactions to an approaching player vary.
local roles = {
    melee     = {approach=1.35, idle=.70, counter=1.25},
    shield    = {approach=1.20, idle=.85, counter=1.10},
    heavy     = {approach=1.20, idle=.85, counter=1.10},
    beast     = {approach=1.25, idle=.80, counter=1.15},
    ranged    = {idle=.85},
    support   = {idle=.90},
    formation = {approach=1.15, idle=.90, counter=1.10},
}

Policy.rules = {
    {"重新规划-进攻欲望", "probability"},
    {"远距离进攻概率", "probability"},
    {"中距离进攻概率", "probability"},
    {"近距离进攻概率", "probability", "contact"},
    {"立回-近距离二人转最小持续时间", "wait"},
    {"立回-近距离二人转最大持续时间", "wait"},
    {"立回-中距离二人转最小持续时间", "wait"},
    {"立回-中距离二人转最大持续时间", "wait"},
    {"立回-远距离二人转最小持续时间", "wait"},
    {"立回-远距离二人转最大持续时间", "wait"},
    {"立回-中距离靠近权重", "approach"},
    {"立回-远距离靠近权重", "approach"},
    {"玩家靠近-无行为权重", "idle"},
    {"玩家靠近-抢招权重", "counter"},
}

Policy.groupRules = {
    {"MetaAI-自动切换Leader最小时间", .80},
    {"MetaAI-自动切换Leader最大时间", .80},
    {"受击时切换MetaAI Delay", .75},
}

-- These four profiles are additions for the authored Mingzhu encounters. Each
-- requires both the encounter member and its actual gameplay AI config.
local mobs = "/PBZCombatAsset/ActorData/Mobs/"
local additions = {
    E039 = {role="melee", path=mobs .. "HuWei/AIConfig/AIConfig_HuWei.AIConfig_HuWei"},
    E047 = {role="melee", path=mobs .. "028_YanYan/AIConfig/AIConfig_YanYan.AIConfig_YanYan"},
    BP_Monster_TieGui = {role="heavy", path=mobs .. "Luanshi/AIConfig/AIConfig_TieGui.AIConfig_TieGui"},
    BP_Monster_Yuu = {role="melee", path=mobs .. "046_Yuu/AIConfig/AIConfig_Yuu.AIConfig_Yuu"},
}

function Policy.classify(configFullName, member)
    if type(configFullName) ~= "string" then return end
    local path = configFullName:match("^[^ ]+ (/.+)$") or configFullName
    local profile = catalog[path]
    if profile then return profile.role, "catalog" end
    local memberId = type(member) == "table" and member.id or member
    local addition = additions[memberId]
    -- Unreal package names are case insensitive (the index spells LuanShi
    -- while the exported TieGui package reference spells Luanshi).
    if addition and path:lower() == addition.path:lower() then
        return addition.role, "roster"
    end
end

function Policy.target(kind, before, role, scope)
    local tuning = roles[role]
    if not tuning or type(before) ~= "number" or not (before > 0 and before < math.huge) then return end
    if scope == "contact" and role == "ranged" then return end
    if kind == "probability" then
        if before < 1 then return before + (1 - before) * .60 end
        return
    end
    local factor = kind == "wait" and .55 or tuning[kind]
    if factor then
        local value = before * factor
        if value < math.huge then return value end
    end
end

return Policy
