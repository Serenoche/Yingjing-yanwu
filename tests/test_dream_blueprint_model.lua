-- Pass an empty scratch directory as the first argument; see run_dream_blueprint.py.
local Model=require("DreamBlueprintModel")
local Store=require("DreamBlueprintStore")
local tmp=assert(..., "missing temporary account directory")
local legacyDemo="ZM-P2-AQEM6JmO5YWz5LiJ6K-VAwMBAFoAAgKPCAEFhwE_-AAAAAAAAAAMDAIAApEQAQaMAAIACAEDAAIAAAEBAgMEAA4CAAMAeAACAZEQAQABkhABBaAAAQAQ.8bb67dad"
local oldBrowserDemo="ZM-P2-AQEM6JmO5YWz5LiJ6K-VAwMBAFoAAgKPCAEEAT_4AAAAAAAAAAwMAgACkRABBowAAgAIAQMAAgAAAQECAwQADgIAAwB4AAIBkRABAAGSEAEFoAABABA.45b4b8f3"
local browserDemo="ZM-P2-AQIDAwzomY7lhbPkuInor5UDAwEAWgACAo8IAQQBP_gAAAAAAAAADAwCAAKREAEGjAACAAgBAwACAAABAQIDBAAOAgADAHgAAgGREAEAAZIQAQWgAAEAEA.e8c1bebc"
local browserCycles="ZM-P2-AQIABgzomY7lhbPkuInor5UDAwEAWgACAo8IAQQBP_gAAAAAAAAADAwCAAKREAEGjAACAAgBAwACAAABAQIDBAAOAgADAHgAAgGREAEAAZIQAQWgAAEAEA.b9ea40c6"
local browser1002="ZM-P2-AQEP5rWL6K-V77ya5Y2D5bGC6gcB6gcBQCSAAAAAAAABAgOREAkFSQE_9AAAAAAAAAFAKQAAAAAAAJEQBwa0AUAEAAAAAAAAAUAKAAAAAAAADAwAAQMIAA.4452c173"
local mixedSeed="ZM-P2-AQMCAVIDAwEAAgMDBgA.4c363696"

assert(#Model.catalog==184)
assert(Model.byId.BP_Monster_EMei_Sword_Top.name=="红衣女剑客")
assert(Model.byId.BP_Monster_EMei_Sword_JianZhen.name=="红衣女剑客（剑阵）")
assert(Model.encode(Model.demo())==browserDemo)
assert(Model.encode(Model.decode(browserDemo))==browserDemo)
local oldDemo=Model.decode(oldBrowserDemo)
assert(oldDemo.playerCycle==3 and oldDemo.enemyCycle==0)
assert(Model.encode(oldDemo)==oldBrowserDemo and Model.rulesKey(oldDemo)=="b2-2451372e0b2aa742")
assert(not Model.sameRules(oldDemo,Model.demo()) and Model.rulesKey(oldDemo)~=Model.rulesKey(Model.demo()))
local cycles=Model.decode(browserCycles)
assert(cycles.playerCycle==0 and cycles.enemyCycle==6 and Model.encode(cycles)==browserCycles)
for _,field in ipairs({"playerCycle","enemyCycle"}) do
    local changed=Model.demo()
    changed[field]=6
    assert(not Model.sameRules(changed,Model.demo()) and Model.rulesKey(changed)~=Model.rulesKey(Model.demo()))
    for _,bad in ipairs({-1,7,1.5,"3",false}) do
        changed[field]=bad
        assert(not pcall(Model.encode,changed))
    end
end
local legacy=Model.decode(legacyDemo)
assert(Model.encode(legacy)==legacyDemo and Model.rulesKey(legacy)=="b2-73b5364be1a92de7")
local imported=Model.decode(browser1002)
assert(imported.name=="测试：千层" and imported.total==1002)
local f=Model.floorAt(imported,1002)
assert(f.limit==10.25 and f.rest and #f.waves==2)
assert(f.waves[1][1].id=="BP_Monster_LeiDang" and f.waves[1][2].id==f.waves[1][1].id)
assert(f.waves[1][1].qty==9 and f.waves[1][1].pressure.value==-27)
assert(f.waves[1][1].recovery.delay==1.25 and f.waves[1][1].recovery.rate==12.5)
assert(f.waves[1][2].pressure.mode=="minimum" and f.waves[1][2].recovery.rate==3.25)
assert(f.waves[2][1].qty==8 and Model.encode(imported)==browser1002)
local max=Model.decode("ZM-P2-AQEBQf________8PAA.cd266238")
assert(max.total==9007199254740991 and next(max.floors)==nil)
local simple=Model.newPlan("单层",1)
assert(simple.playerCycle==3 and simple.enemyCycle==3)
simple.floors[1]=Model.defaultFloor()
assert(Model.encode(simple)=="ZM-P2-AQIDAwbljZXlsYIBAA.ee1c1d28")
do
    local mixed=Model.newPlan("R",3)
    mixed.playerCycle=2
    for n,cycle in ipairs({0,3,6}) do
        local floor=Model.floorAt(mixed,n)
        assert(floor.enemyCycle==3)
        floor.enemyCycle=cycle
        mixed.floors[n]=floor
    end
    assert(Model.encode(mixed)==mixedSeed)
    local fromSeed=Model.decode(mixedSeed)
    assert(next(fromSeed.floors)==nil and Model.sameRules(mixed,fromSeed))
    for n,cycle in ipairs({0,3,6}) do
        local p,e=Model.cycles(fromSeed,n)
        assert(p==2 and e==cycle and Model.floorAt(fromSeed,n).enemyCycle==cycle)
    end
    local key=Model.rulesKey(mixed)
    mixed.floors[3].enemyCycle=0
    assert(Model.rulesKey(mixed)~=key and not Model.sameRules(mixed,fromSeed))
    for _,bad in ipairs({-1,7,1.5,"2",false}) do
        mixed.floors[3].enemyCycle=bad
        assert(not pcall(Model.encode,mixed))
    end
    for _,badSeed in ipairs({
        "ZM-P2-AQMCAVIDAgEDAgMA.064366a1", -- adjacent equal cycles
        "ZM-P2-AQMCAVIDAgICAwMA.f89d1123", -- missing first floor
        "ZM-P2-AQMCAVIDAgEDAQMA.0405d8f8", -- duplicate floor
        "ZM-P2-AQMCAVIDAgEBBAIA.b1dce3d9", -- out-of-range floor
        "ZM-P2-AQMCAVIDAgEAAwcA.7158667c", -- cycle 7
        "ZM-P2-AQMCAVIDAQEAAA.6e0fed3a",   -- uniform v3 is noncanonical
    }) do assert(not pcall(Model.decode,badSeed)) end

    -- A cycle-only change in a huge sparse legacy plan stays small and reversible.
    max.floors[max.total]=Model.floorAt(max,max.total)
    max.floors[max.total].enemyCycle=6
    local hugeSeed=Model.encode(max)
    local huge=Model.decode(hugeSeed)
    assert(#hugeSeed<100 and Model.floorAt(huge,huge.total-1).enemyCycle==0)
    assert(Model.floorAt(huge,huge.total).enemyCycle==6 and Model.sameRules(max,huge))
    huge.floors[huge.total]=Model.floorAt(huge,huge.total)
    huge.floors[huge.total].enemyCycle=0
    assert(Model.encode(huge)=="ZM-P2-AQEBQf________8PAA.cd266238")
    for _,seed in ipairs({oldBrowserDemo,browserCycles,mixedSeed}) do
        local expanded=Model.decode(seed)
        local oldTotal=expanded.total
        local oldLast=Model.floorAt(expanded,oldTotal).enemyCycle
        expanded.total=1000000000000
        assert(Model.floorAt(expanded,oldTotal+1).enemyCycle==3)
        expanded=Model.decode(Model.encode(expanded))
        assert(Model.floorAt(expanded,oldTotal).enemyCycle==oldLast)
        assert(Model.floorAt(expanded,expanded.total).enemyCycle==3)
        expanded.total=oldTotal
        assert(Model.encode(expanded)==seed)
    end
end
assert(not pcall(Model.decode,browser1002:sub(1,-4)))
assert(not pcall(Model.decode,browser1002:sub(1,-2).."4"))
assert(not pcall(Model.decode,"ZM-P1-X"))
assert(not pcall(Model.decode,"return os.execute('foo')"))
assert(not pcall(Model.decode,browserDemo:sub(1,24)..string.rep(" ",6000)..browserDemo:sub(25)))
assert(Model.decode("\239\187\191"..browserDemo.."\r\n").total==3)
local renamed=Model.decode(browserDemo);renamed.name="改名"
assert(Model.sameRules(renamed,Model.demo()) and Model.rulesKey(renamed)==Model.rulesKey(Model.demo()))
renamed.floors[1].waves[2][1].pressure.value=100
assert(not Model.sameRules(renamed,Model.demo()) and Model.rulesKey(renamed)~=Model.rulesKey(Model.demo()))
renamed.floors[1].waves[2][1].pressure.value=-101
assert(not pcall(Model.encode,renamed))
local every=Model.newPlan("目录",1)
local wave={}
for i,entry in ipairs(Model.catalog) do
    assert(Model.byId[entry.id]==entry and entry.classPath and entry.kind)
    assert(Model.supportsPressure(entry.id)==(entry.kind=="首领"))
    wave[i]={id=entry.id,qty=i,recovery={rate=i/100,delay=1.0},pressure={mode="fixed",value=-40}}
end
every.floors[1]={limit=0,rest=false,waves={wave}}
assert(Model.sameRules(Model.decode(Model.encode(every)),every))
local source=Model.floorAt(every,1)
source.waves[1][1].qty=900
assert(every.floors[1].waves[1][1].qty~=900)

local precise=Model.demo()
local rule=precise.floors[1].waves[1][1].recovery
rule.delay=9007199254740992
assert(Model.decode(Model.encode(precise)).floors[1].waves[1][1].recovery.delay==rule.delay)
rule.delay=9007199254740993
assert(not Model.supportsReal(rule.delay) and not pcall(Model.encode,precise))

do
    local base=tmp.."/PBZDreamPalace.tsv"
    local paths=Store.paths(base)
    assert(paths.draft==tmp.."/PBZDreamBlueprint-draft.txt")
    assert(paths.import==tmp.."/PBZDreamBlueprint-import.txt")
    assert(paths.export==tmp.."/PBZDreamBlueprint-export.txt")
    assert(Store.paths([[C:\account\ArenaPreferences\PBZDreamPalace.tsv]]).import
        ==[[C:\account\ArenaPreferences\PBZDreamBlueprint-import.txt]])
    local function write(path,s)
        local file=assert(io.open(path,"wb"));assert(file:write(s));assert(file:close())
    end
    local function read(path)
        local file=assert(io.open(path,"rb"));local data=file:read("a");assert(file:close());return data
    end
    write(base,"original progress")
    assert(Store.loadDraft(base)==nil)
    assert(Store.saveDraft(base,Model.demo())==paths.draft)
    assert(Store.loadDraft(base).name=="虎关三试" and Store.loadDraft(base).enemyCycle==3)
    assert(Store.saveDraft(base,imported)==paths.draft)
    assert(Store.loadDraft(base).total==1002)
    local code,path=Store.exportSeed(base,imported)
    assert(code==browser1002 and path==paths.export and read(path)==code.."\n")
    assert(not pcall(Store.importSeed,base))
    write(paths.import,"\239\187\191"..browserDemo.."\r\n")
    local plan,received=Store.importSeed(base)
    assert(plan.total==3 and received==browserDemo)
    local other=tmp.."/other/PBZDreamPalace.tsv"
    assert(Store.loadDraft(other)==nil and not pcall(Store.importSeed,other))
    assert(Store.paths(other).export~=paths.export)
    write(paths.import,"broken")
    assert(not pcall(Store.importSeed,base) and Store.loadDraft(base).total==1002)

    -- Simulate interruption after rotating the old current, before committing the new copy.
    local originalRename=os.rename
    os.rename=function(from,to)
        if to==paths.draft and from:find(".new-",1,true) then return nil,"simulated failure" end
        return originalRename(from,to)
    end
    local success=pcall(Store.saveDraft,base,Model.demo())
    os.rename=originalRename
    assert(not success and Store.loadDraft(base).total==1002)
    Store.saveDraft(base,Model.demo())
    assert(Store.loadDraft(base).total==3 and read(base)=="original progress")

    -- A damaged oversized revision cannot hide a valid draft or prevent subsequent saves.
    local oversized=string.rep("X",1400000)
    write(paths.draft,oversized)
    assert(Store.loadDraft(base).total==1002)
    Store.saveDraft(base,Model.demo())
    assert(Store.loadDraft(base).total==3 and read(paths.draft..".previous")==browser1002.."\n")
    write(paths.draft..".previous",oversized)
    Store.saveDraft(base,imported)
    assert(Store.loadDraft(base).total==1002 and read(paths.draft..".previous")==browserDemo.."\n")
    write(paths.import,oversized)
    assert(not pcall(Store.importSeed,base) and Store.loadDraft(base).total==1002)
end
print("DreamBlueprintModel/Store: 184 entries, browser cross-compatibility, independent state and interrupted commit passed")
return true
