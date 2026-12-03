-- Exercise the on-disk checkpoints through the same rule key used at admission.
local Combat = require("DreamBlueprintCombat")
local Model = require("DreamBlueprintModel")
local Progress = require("BloodyPalaceProgress")
local account = assert(...)
local base = account .. "/PBZDreamPalace.tsv"
local plan = Model.demo()
plan.total = 10
local path = Combat.runPath(base, plan)
local gear = {mainWeapons={"Weapon"}, shadowWeapons={}, accessories={}, medicines={}}
assert(Combat.identity(path, plan, true))

local function save(floor, milliseconds, restart)
    Progress.save(path, floor, milliseconds, gear, {Talent=1}, true, false, nil, 0, plan.total, restart)
end
local function write(file, bytes)
    local out = assert(io.open(file, "wb"))
    assert(out:write(bytes))
    assert(out:close())
end
local function loadFloor()
    local record = Combat.load(base, plan)
    return record and record.cleared
end
save(1, 100)
save(2, 200)
write(path, "PBZDreamPalace/1\n2")
assert(loadFloor() == 1, "a truncated checkpoint hid a healthy backup")
write(path, string.rep("x", 8200))
assert(loadFloor() == 1, "an oversized checkpoint hid a healthy backup")
local rename = os.rename
os.rename = function(source, target)
    if target == path then return nil, "simulated interrupted commit" end
    return rename(source, target)
end
local ok = pcall(save, 2, 210)
os.rename = rename
assert(not ok and loadFloor() == 1, "the only good backup was lost on interruption")
save(1, 100)
save(2, 210)
write(path .. ".previous", "invalid")
save(3, 310)
assert(loadFloor() == 3, "a damaged old backup blocked new progress")

-- A new run of identical rules may move backwards, but it must never expose
-- the superseded run through its backup once the first new floor is committed.
save(1, 50, true)
assert(loadFloor() == 1)
assert(os.remove(path))
local prior = loadFloor()
assert(prior == nil or prior == 1, "resumed into a superseded run")
save(1, 50, true)
save(2, 10000000000)
assert(Combat.load(base, plan).milliseconds == 10000000000, "long cumulative time lost on resume")
-- Failure before the replacement becomes durable must leave the old run usable.
os.rename = function(source, target)
    if target == path .. ".previous" then return nil, "simulated restart write failure" end
    return rename(source, target)
end
ok = pcall(save, 1, 30, true)
os.rename = rename
assert(not ok and loadFloor() == 2)
-- Failure after publication leaves the new checkpoint usable at the backup path.
os.rename = function(source, target)
    if target == path then return nil, "simulated primary rename failure" end
    return rename(source, target)
end
ok = pcall(save, 1, 30, true)
os.rename = rename
assert(not ok and loadFloor() == 1)
save(2, 40)
write(path, "broken primary")
write(path .. ".previous", "broken backup")
assert(not pcall(loadFloor), "corruption without a good copy must be reported")
save(1, 30, true)
assert(loadFloor() == 1)
save(2, 90)
write(path, "truncated")
Progress.discard(path, true)
assert(loadFloor() == nil, "death or settlement let a backup resurrect expired progress")
local alt = Model.decode(Model.encode(plan))
alt.total = alt.total + 1
assert(Combat.load(base, alt) == nil)
assert(not io.open(base, "rb"))
local orphan = Model.newPlan("orphan", 5)
local orphanPath = Combat.runPath(base, orphan)
Progress.save(orphanPath, 2, 90, gear, {Talent=1}, true, false, nil, 0, orphan.total)
assert(not Combat.preflight(orphan, base), "fresh-run admission ignored an unsigned checkpoint")
assert(not pcall(Combat.identity, orphanPath, orphan, true))
assert(not pcall(Combat.load, base, orphan))
assert(not io.open(orphanPath .. ".rules", "rb"))
assert(Progress.load(orphanPath, true, 5).cleared == 2)

-- Inject a sharing violation during settlement. Both a late write by the old
-- run and a fresh run whose first checkpoint fails must leave the old run closed.
save(1, 30, true)
save(2, 75)
local remove = os.remove
os.remove = function(file)
    if file == path then return nil, "simulated file in use" end
    return remove(file)
end
local ended, why = pcall(Progress.discard, path, true)
os.remove = remove
assert(ended, why)
assert(loadFloor() == nil, "a locked file resurrected a settled blueprint")
assert(not pcall(save, 3, 100), "late progress reopened a settled blueprint")
os.rename = function(source, target)
    if target == path then return nil, "simulated new checkpoint failure" end
    return rename(source, target)
end
ok = pcall(save, 1, 15, true)
os.rename = rename
assert(not ok and loadFloor() == nil)
os.remove = function(file)
    if file == path .. ".ended" then return nil, "simulated marker in use" end
    return remove(file)
end
ok = pcall(save, 1, 15, true)
os.remove = remove
assert(not ok and loadFloor() == nil, "a failed first commit exposed a checkpoint")
save(1, 15, true)
assert(Combat.load(base, plan).milliseconds == 15)
save(2, 30)
Progress.discard(path, true)
assert(os.remove(path .. ".rules"))
local claimed, missingRules = pcall(Combat.identity, path, plan, true)
assert(not claimed and tostring(missingRules):find("缺少规则签名", 1, true),
    "missing rules silently claimed a closed run")
print("Blueprint checkpoint recovery, restart isolation, and long run timing passed")
