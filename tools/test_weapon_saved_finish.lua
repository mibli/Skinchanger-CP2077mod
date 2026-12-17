-- Run from repository root with Lua 5.3 or LuaJIT.
local base="runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/"
local Resolver=dofile(os.getenv("SCP_WEAPON_RESOLVER_MODULE") or base.."weapon_appearance_resolver.lua")
local Decals=dofile(os.getenv("SCP_WEAPON_DECALS_MODULE") or base.."weapon_decals.lua")
local Geometry=dofile(os.getenv("SCP_WEAPON_GEOMETRY_MODULE") or base.."weapon_geometry.lua")
CName={new=function(v)return v end}; TweakDBID=CName
local function bytes(s) local a={} for i=1,#s do a[i]=s:byte(i) end; return a end
local function unbytes(a) local s={} for _,b in ipairs(a) do s[#s+1]=string.char(b) end;return table.concat(s)end
local high="10519318086033445989ULL"
local marker="w_test__model__decal_n018507"
local extra="w_test__model__decal_d01_dex5136"
local look="default"
local blob=extra.."\t10519318086033445989\tdefault"
local maps={}
local snapshot={version=1,item="gun",variant="finish",mapBytes=bytes(blob),geometry={
  {nameBytes=bytes(extra),lookBytes=bytes(look),meshHash=high},
}}
local native={
  ResolvedMap=function(_,v)return maps[v] or "" end,
  StoreResolvedMap=function(_,v,m)maps[v]=m;return true end,
  SavedVariant=function(_,v)if v==snapshot.variant then return snapshot end end,
}
Game={GetScriptableSystemsContainer=function()return {Get=function()return native end}end}
local r=Resolver.new()
assert(r.get("finish")[extra.."\t10519318086033445989"]==look)
local entry=r.geometry("finish")[extra]
assert(entry.hash==high and entry.hashKey=="10519318086033445989")
-- A later save with the same variant must not reuse the previous map/geometry.
maps={}
snapshot={variant="finish",mapBytes=bytes("different\t5\tnew"),geometry={{nameBytes=bytes("different"),lookBytes=bytes("new"),meshHash="5ULL"}}}
r.reset_session()
assert(not r.get("finish")[extra.."\t10519318086033445989"])
assert(r.geometry("finish").different.hash=="5ULL")
print("Cold save map, byte identifiers, exact uint64 and session reset passed")

-- Capture to exact equipped item, with a generic marker and pure value recipe.
local function e(n,h)return {name=n,hash=h,hashKey=h:gsub("ULL$",""),look=look} end
local source={[marker]=e(marker,"2ULL")}
local target={[marker]=e(marker,"2ULL"),[extra]=e(extra,high)}
local recipe={componentName=extra,meshHash=high,meshLook=look,componentHash="2218418478635888644ULL",appearanceHash="9110952330735885843ULL",appearanceName="dex",chunkMask="18446744073709551615ULL",skinBind="Barrel",parentBind="Barrel",alwaysVisible=true}
-- Force fallback marker selection: an unchanged marker isn't a paired swap,
-- and the generic source candidate is not present under its original name.
target[marker]=nil
target["w_test__model__decal_n01_dex6311"]=e("w_test__model__decal_n01_dex6311","3ULL")
local id="gun"
local equipped={"gun","other"}
local w={GetItemID=function()return id end,IsAttached=function()return true end,GetComponents=function()return {}end,GetEntityID=function()return {hash=1}end}
local bridge={Arm=function()return true end,AddPrototype=function()return true end,Clear=function()end}
Game.GetPlayer=function()return {GetWeaponRight=function()return w end}end
Game.GetScriptableServiceContainer=function()return {GetService=function()return bridge end}end
NewObject=function()return {}end
native.ResolvedMap=function()return blob end
local written
native.PruneEquippedFinishes=function(_,ids)assert(ids==equipped)end
native.StoreEquippedFinish=function(_,v)written=v;return true end
local fake={enable_decal_capture=function()end,geometry=function()return target end,geometry_snapshot=function()return source end,
  decal_prototypes=function()return {[extra]={}}end,saved_recipes=function()return {[extra]=recipe}end,record_id=function(v)return v end}
local d=Decals.new(fake,{current=function()return "finish"end,equippedIDs=function()return equipped end},{item_instance_key=function(x)return x end},Geometry)
d.enable(true)
assert(d.test(true)==1)
assert(written.item=="gun" and written.variant=="finish" and written.version==1)
assert(unbytes(written.mapBytes)==blob and #written.geometry==2 and #written.decals==1)
local saved=written.decals[1]
assert(saved.marker==marker and saved.componentHash==recipe.componentHash and saved.chunkMask==recipe.chunkMask and saved.meshHash==high)
assert(unbytes(saved.nameBytes)==extra and saved~=recipe and saved.alwaysVisible==true)
d.clear();written=nil;id="not_equipped"
assert(d.test(true)==1 and written==nil)
print("Equipped snapshot, original identity, lossless recipe and unequipped exclusion passed")

-- A cold assembly that missed token readiness gets exactly one cache-only
-- refresh after the menu. A failed retry falls back to the existing resolver.
id="gun"
local restored={decals={saved}}
local restoreActive=true
native.IsSavedAssembly=function(_,v)return v=="gun" and restoreActive end
native.SavedFinish=function(_,v)return v=="gun" and restored end
native.SavedAssemblyReady=function(_,v)return v=="gun" and restoreActive end
local released=0
native.ReleaseSavedAssembly=function(_,v)assert(v=="gun");restoreActive=false;released=released+1 end
local inMenu=false
local requests,refreshes=0,0
local coldResolver={enable_decal_capture=function()end,geometry=function()return nil end,decal_prototypes=function()return nil end,request=function()requests=requests+1 end}
local coldRuntime={current=function()return "finish"end,menuOpen=function()return inMenu end,owns=function()return true end,refreshBridge={
  queue=function(v,variant,expected,origin)
    assert(v=="gun" and variant=="finish" and origin=="restore")
    assert(expected[extra].hash==high)
    refreshes=refreshes+1;return true
  end
}}
local cold=Decals.new(coldResolver,coldRuntime,{item_instance_key=function(x)return x end},Geometry)
cold.enable(true)
cold.tick(1);assert(refreshes==0 and requests==0)
inMenu=true;cold.tick(1);cold.tick(1)
assert(refreshes==1 and requests==0 and released==0)
inMenu=false;cold.tick(1)
assert(requests==0 and released==0)
inMenu=true;cold.tick(1)
assert(refreshes==1 and requests==1 and released==1)
print("One cache-only menu retry, then preview fallback; no gameplay forced refresh passed")

-- New selections use the same persistent recipe and native extraction bridge.
-- Never clone or refresh a preview while either token is still loading.
local ready,armCalls,cloneCalls,refreshCalls=false,0,0,0
local activeRecipe=false
id="gun";inMenu=true
native.ArmSavedAssembly=function(_,v) assert(v=="gun");armCalls=armCalls+1;activeRecipe=true;return true end
native.IsSavedAssembly=function(_,v)return v=="gun" and activeRecipe end
native.SavedFinish=function(_,v)if v=="gun" then return written end end
native.SavedAssemblyReady=function(_,v)return v=="gun" and activeRecipe and ready end
native.ReleaseSavedAssembly=function(_,v)assert(v=="gun");activeRecipe=false;released=released+1 end
bridge.Arm=function()cloneCalls=cloneCalls+1;return true end
local selectedRuntime={current=function()return "finish"end,equippedIDs=function()return equipped end,
  menuOpen=function()return inMenu end,owns=function()return true end,
  refreshBridge={queue=function(v,variant,expected,origin)
    assert(v=="gun" and variant=="finish" and expected[extra].hash==high)
    refreshCalls=refreshCalls+1;return true
  end}}
local unified=Decals.new(fake,selectedRuntime,{item_instance_key=function(x)return x end},Geometry)
unified.enable(true);unified.queue("gun","finish")
assert(unified.deferPreview("gun","finish") and not unified.deferPreview("other","finish"))
unified.tick(.25);unified.tick(.25);unified.tick(.25)
assert(armCalls==1 and refreshCalls==0 and cloneCalls==0)
assert(unified.deferPreview("gun","finish"))
ready=true;unified.tick(.25)
assert(refreshCalls==1 and cloneCalls==0 and not unified.deferPreview("gun","finish"))
unified.tick(.25)
assert(refreshCalls==1 and armCalls==1)
print("Fresh selection arms native extraction and defers the exact preview until tokens load")

-- A failed assembly after the queued menu refresh must go to the legacy
-- path on the next visit, rather than endlessly rearming fresh extraction.
inMenu=false;unified.tick(.25)
inMenu=true;unified.tick(.25);unified.tick(.25)
assert(cloneCalls==1 and armCalls==1 and refreshCalls==2)
print("Missed fresh extraction falls back to clone once, without rearming native")

-- A token timeout preserves the saved recipe but releases the native plan
-- BEFORE arming a clone. No double insertion from the two native callbacks.
activeRecipe=false;ready=false
local timed=Decals.new(fake,selectedRuntime,{item_instance_key=function(x)return x end},Geometry)
timed.enable(true);timed.queue("gun","finish")
timed.tick(.25);timed.tick(.25)
assert(armCalls==2 and cloneCalls==1 and activeRecipe)
inMenu=false;timed.tick(10)
assert(cloneCalls==1 and activeRecipe)
inMenu=true;timed.tick(4.1)
assert(cloneCalls==2 and not activeRecipe and refreshCalls==3)
print("Fresh token timeout uses clone fallback only in the menu; native plan released first")

-- Neon-like additive finish: the source marker is unchanged in the target.
target[marker]=e(marker,"2ULL")
target["w_test__model__decal_n01_dex6311"]=nil
id="gun";inMenu=true;ready=true
local unchanged=Decals.new(fake,selectedRuntime,{item_instance_key=function(x)return x end},Geometry)
unchanged.enable(true);unchanged.queue("gun","finish")
unchanged.tick(.25);unchanged.tick(.25)
assert(written and #written.decals==1 and written.decals[1].marker==marker)
assert(armCalls==3 and cloneCalls==2)
print("Additive finish accepts unchanged exact decal marker and uses fresh extraction")

-- A stashed weapon cancels an unprepared request without forgetting the
-- user's selected variant; retrieving/re-equipping queues passive recovery.
local ids={"gun"}
local owns=true
local variant="finish"
local sourceAvailable=false
local pruned,asked=0,0
native.PruneEquippedFinishes=function(_,list)pruned=pruned+1 end
native.IsSavedAssembly=function()return false end
native.SavedVariant=function()return nil end
local lifecycleRuntime={current=function(v)return v=="gun" and variant or "" end,menuOpen=function()return true end,
  equippedIDs=function()return ids end,owns=function(v)return v=="gun" and owns end,
  assemblyFor=function()return sourceAvailable and w or nil end}
local lifecycleResolver={enable_decal_capture=function()end,geometry=function()return nil end,decal_prototypes=function()return nil end,
  geometry_snapshot=function()return source end,request=function()asked=asked+1 end}
local life=Decals.new(lifecycleResolver,lifecycleRuntime,{item_instance_key=function(x)return x end},Geometry)
life.enable(true)
-- Stable equipped baseline before the user changes a finish.
life.tick(.25);life.tick(.25);life.tick(.25)
life.queue("gun","finish")
assert(life.deferPreview("gun","finish"))
ids={};owns=false
life.tick(.25);life.tick(.25);life.tick(.25)
assert(not life.deferPreview("gun","finish") and variant=="finish" and pruned>=2)
ids={"gun"};owns=true
life.tick(.25);life.tick(.25);life.tick(.25)
assert(life.deferPreview("gun","finish") and variant=="finish" and asked>0)
print("Stash cancels original preparation; same remembered item re-equipped queues passive recovery")

-- Reproduce the offhand gap: resolve A while its source is absent, select B,
-- close inventory, then naturally draw A. Its already-resolved target must
-- produce a native recipe and passive rebuild without reopening inventory.
id="other";inMenu=true;ready=true;activeRecipe=false
local naturalRefresh=0
local naturalRuntime={
  current=function(v)return v=="gun" and "finish" or "unresolved"end,
  equippedIDs=function()return equipped end,owns=function()return true end,
  menuOpen=function()return inMenu end,
  assemblyFor=function(v)return id==v and w or nil end,
  refreshBridge={queue=function(v,look,expected,origin)
    assert(v=="gun" and look=="finish" and origin=="restore")
    assert(expected[extra].hash==high);naturalRefresh=naturalRefresh+1;return true
  end}
}
local cachedResolver={
  enable_decal_capture=function()end,geometry=function(v)if v=="finish" then return target end end,
  decal_prototypes=function(v)if v=="finish" then return {[extra]={}} end end,
  saved_recipes=function(v)if v=="finish" then return {[extra]=recipe} end end,
  geometry_snapshot=function()return source end,record_id=function(v)return v end,
  request=function()error("natural cached recovery must not open a preview")end
}
native.IsSavedAssembly=function(_,v)return v=="gun" and activeRecipe end
local natural=Decals.new(cachedResolver,naturalRuntime,{item_instance_key=function(x)return x end},Geometry)
natural.enable(true);natural.queue("gun","finish");natural.tick(.25)
natural.queue("other","unresolved")
inMenu=false
natural.tick(.25);natural.tick(.25)
assert(naturalRefresh==0 and armCalls==3 and cloneCalls==2)
id="gun"
natural.tick(.25);natural.tick(.25)
assert(naturalRefresh==1 and armCalls==4 and cloneCalls==2 and activeRecipe)
assert(not natural.deferPreview("gun","finish"))
print("Resolved offhand selection completes on exact natural draw; no preview or unexpected switch")

-- Unsupported cached additions remain pending until inventory opens; they
-- must not arm the old clone bridge during gameplay.
activeRecipe=false;inMenu=false
cachedResolver.saved_recipes=function(v)return v=="finish" and {} or nil end
local unsupported=Decals.new(cachedResolver,naturalRuntime,{item_instance_key=function(x)return x end},Geometry)
unsupported.enable(true);unsupported.queue("gun","finish")
unsupported.tick(.25);unsupported.tick(.25);unsupported.tick(.25)
assert(armCalls==4 and cloneCalls==2 and naturalRefresh==1 and unsupported.deferPreview("gun","finish"))
inMenu=true;unsupported.tick(.25)
assert(cloneCalls==3 and naturalRefresh==2)
print("Unsupported cached recipe stays menu-only; no background clone")
