local JingYe = {}
local private = "AIStrategy_Mingzhu_JingYe_R12"
local privatePath = "/Game/Mods/PBZMingzhu/" .. private .. "." .. private
local stock = "AIStrategyConfig_JingYe_Horse"
local stockPath = "/PBZCombatAsset/ActorData/Mobs/045_JingYe/AIConfig/"..stock.."."..stock
local function valid(obj) return obj and obj:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function log(message) print("[MingzhuJingYe] "..message.."\n") end

-- The rider script sends StrategyOverride to its controller when mounting and
-- clears it on dismount. Assign only the script instanced for this encounter.
function JingYe.bind(mount,rider)
    local ok,reason=pcall(function()
        assert(same(mount.rider,rider) and mount:owns(rider) and mount:owns(mount.horse),"骑战单位不匹配")
        local script=mount.script
        assert(valid(script) and not script:HasAnyFlags(0x30) and same(script.Pawn,rider),"骑乘脚本不属于本场荆野")
        local original=StaticFindObject(stockPath)
        assert(same(script.StrategyOverride,original),"骑乘脚本已选择其他策略")
        local strategy=StaticFindObject(privatePath)
        if not valid(strategy) then
            LoadAsset(privatePath)
            strategy=StaticFindObject(privatePath)
        end
        assert(valid(strategy) and same(strategy:GetClass(),original:GetClass()),"未加载冥主骑战策略资源")
        script.StrategyOverride=strategy
        assert(same(script.StrategyOverride,strategy),"骑战策略写入未通过回读")
        mount.mingzhuRidingStrategy=strategy
        log("floor=7 mounted strategy bound before engagement")
    end)
    if not ok then log("floor=7 骑战策略绑定失败 "..tostring(reason)) end
end

-- Reuse the arena's one-shot drive-settled observation. If the rider had
-- already mounted before binding, send the original mounted-strategy event
-- once, only when the controller still has JingYe's stock mounted strategy.
function JingYe.confirm(mount)
    local ok,reason=pcall(function()
        local rider,strategy=mount.rider,mount.mingzhuRidingStrategy
        if not valid(rider) or not valid(strategy) or not rider:IsAlive() then return end
        local driver=rider:GetDriverComponent()
        if not valid(driver) or not same(driver.DrivingVehicle,mount.horse) then return end
        assert(same(mount.script.Pawn,rider) and same(mount.script.StrategyOverride,strategy),"骑乘脚本已变化")
        local ai=require("CombatSpawn").ai(rider)
        local active=ai:GetStrategyConfig()
        if same(active,StaticFindObject(stockPath)) then
            local event=StaticFindObject("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
            assert(valid(event),"骑战事件接口尚未就绪")
            event:SendGameplayEventToActor(rider,{TagName=FName("GameplayEvent.AI.OverrideCombatStateMachineConfig")},
                {OptionalObject2=strategy})
            active=ai:GetStrategyConfig()
        end
        assert(same(active,strategy),"原生控制器尚未切到冥主骑战策略")
        local lib=StaticFindObject("/Script/SGameAI.Default__SGameAIFunctionLibrary")
        local range=lib:FindFloatParameter(rider:GetController(),FName("进攻-起攻最大距离"))
        assert(range==3200,"起攻距离回读 "..tostring(range))
        log("floor=7 active="..private.." range=32m mountedAttackCooldown=12s")
    end)
    if not ok then log("floor=7 骑战策略复核 "..tostring(reason)) end
end
return JingYe
