-- Run from repository root with Lua 5.3 or LuaJIT.
local base="bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/"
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
local recipe={componentName=extra,meshHash=high,meshLook=look,componentHash="2218418478635888644ULL",appearanceHash="9110952330735885843ULL",appearanceName="dex",chunkMask="18446744073709551615ULL",skinBind="Barrel",parentBind="Barrel"}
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
assert(unbytes(saved.nameBytes)==extra and saved~=recipe)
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
