local namedElites = require("DreamPalacePressurePolicy").namedElites
local waves, namedFloors = {}, {}
local eliteCycles = { health = 4, attack = 4, shachi = 3 }
local bossCycles = { health = 4, attack = 4, shachi = 4 }

local function add(groups, preset, regular)
    local index = #waves + 1
    waves[index] = {
        groups = groups, preset = preset, regular = regular,
        statCycles = regular and eliteCycles or bossCycles,
        checkpoint = index % 5 == 0, restore = index % 10 == 0,
    }
    if regular then
        for _, group in ipairs(groups) do
            for _, id in ipairs(group) do
                if namedElites[id] then namedFloors[index] = true end
            end
        end
    end
end

local function elite(...) add({ {...} }, nil, true) end
local function boss(id) add({ {id} }) end

local melee, pipa = "E001", "M072" -- 铁面杀手·杂兵配置、持琵琶的寒冰乐师偶
elite("E040", melee, melee, "E039", "E039")       -- 1 残钢
add({ {"HookMan"}, {"HookMan_P2"} }, "gauntlet_hookman")
elite("E006", "E006", "E006", "M014", "M014")
elite("E044", "E005", "E005", pipa)
boss("YuCong")                                   -- 5 三色玉琮单体
elite("E041", melee, melee, "M014", "M014")
boss("JingYe")
elite("E043", "E039", pipa)
boss("HuaQianXIao")
boss("MuXiaoKui_P2")                            -- 10 铁玉女王
elite("E017", "E017", "E015", "E015", "E039")
boss("LuanShi")
elite("E042", "E007", "E007", "M014")
add({ {"WuLengShuang"}, {"YuBi"} })
add({ {"QiShu_Huo", "QiShu_Lei"}, {"QiShu_Bing", "QiShu_Du"} }) -- 15
elite("E048", "M042", "M042", "M042")
boss("DuYanBoss")
elite("E047", "E005", "E005", pipa)
boss("ChiLian")
add({ {"LeiDang"}, {"LeiDang_P2"} }, "gauntlet_leidang")
elite("E050", "E049", pipa)
add({ {"YingMei_RedShadowBoneBlade", melee, melee, melee} })
add({ {"TieGui", "Yuu"} })
add({ {"ChangHong_Spear"}, {"ChangHong_P2"} }, "gauntlet_changhong")
boss("MoTian")                                   -- 25 魔渊
elite("E017", "E017", pipa, pipa, "M014")
add({ {"MBoss"}, {"MBossVariants"} }, "gauntlet_mboss")
elite("E048", "E049", "E050")
add({ {"FemaleVessel_YuDing"}, {"FengXueDaoKe"} })
add({ {"ZuoShang_Ending"}, {"ZuoShang_P2"} }, "gauntlet_zuoshang")
waves[#waves].checkpoint = false -- 左殇战后直接通关

return { waves = waves, namedEliteFloors = namedFloors, eliteCycles = eliteCycles }
