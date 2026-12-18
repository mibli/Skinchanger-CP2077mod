local Audit = dofile("runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/native_overlap_audit.lua")
local function component(hash)
  return {GetName=function()return "body" end, GetClassName=function()return "mesh" end,
    mesh={hash=hash}, meshAppearance="default", IsEnabled=function()return true end}
end
local function entity(...)
  local components={...}
  return {GetComponents=function()return components end}
end
assert(Audit.signature(entity(component("12ULL"), component("12ULL")))==Audit.signature(entity(component("12ULL"))))
assert(Audit.signature(entity(component("12ULL")))~=Audit.signature(entity(component("13ULL"))))
assert(Audit.signature(entity())==nil)
SSRecordNames={ShippedLooks=function() return {"[[ Items.SCP_Preset_A__a --]]","[[ Items.SCP_Preset_B__b --]]"} end}
TweakDBID={new=function(v)return v end}
TweakDB={GetFlat=function(_,v) return v:find("_A") and "Items.Preset_A_One" or "Items.Preset_B_One" end,
  GetRecord=function()return {} end}
SSNativeWeapons={IsKnown=function()return true end}
local pending
local resolver={queued={}}
resolver.requestInspection=function(key,id,cb) pending={key,id,cb};resolver.queued[key]=true;return true end
local a=Audit.new(resolver)
assert(a.command("start"):find("candidates=2",1,true))
local function complete(hash)
  local p=pending
  assert(p)
  if hash then p[3](entity(component(hash))) end
  resolver.queued[p[1]]=nil
end
a.tick();complete("12ULL");a.tick();complete("12ULL");a.tick();complete("13ULL");a.tick();complete("14ULL");a.tick()
local rows=a.command("rows")
assert(#rows==3 and rows[2]:match("MATCH$") and rows[3]:match("DIFFERENT$"))
assert(a.command("start",1,2):find("next=2/2",1,true))
a.tick();complete();a.tick();complete("14ULL");a.tick()
assert(a.command("rows")[2]:match("INCONCLUSIVE$"))
print("Overlap audit comparison, batch range and missing capture passed")
