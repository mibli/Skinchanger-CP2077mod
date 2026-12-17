local G=dofile(os.getenv("SCP_WEAPON_GEOMETRY_MODULE") or "runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/weapon_geometry.lua")
local function entry(n,h) return {name=n,hashKey=h,hash=h,look="default"} end
local function map(entries) local r={} for _,e in ipairs(entries) do r[e.name]=e end return r end
local prefix="w_rifle__custom_model__"
local s=map({entry(prefix.."body012","1"),entry(prefix.."decal_default45","2"),entry(prefix.."muzzle_brake78","3")})
local t=map({entry(prefix.."body012","1"),entry(prefix.."decal_special45","4"),entry(prefix.."silencer45","5"),entry(prefix.."silencer_decal45","6")})
local plan, left, right=G.plan(s,t)
assert(#plan==2 and next(left)==nil and right[prefix.."silencer_decal45"])
assert(plan[1].source.hashKey=="2" and plan[1].target.hashKey=="4")
assert(plan[2].source.hashKey=="3" and plan[2].target.hashKey=="5")
local ambiguous=map({entry(prefix.."othera","7"),entry(prefix.."otherb","8")})
assert(#G.plan(map({entry(prefix.."muzzle_brake78","3")}),ambiguous)==0)
assert(#G.plan(map({entry("misc","3")}),map({entry("other","5")}))==0)
print("Geometry planning tests passed")

-- Automatic application is opt-in and waits for stable assemblies. Changes
-- are isolated by full entity/item identity, restored on another finish or
-- disable, and reapplied after a native assembly rebuild.
local maps={special=t,original=s}
local function weapon(id)
  local w={id=id,components={}}
  for _,e in pairs(s) do
    local c={name=e.name,hash=e.hashKey,look=e.look}
    function c:ChangeResource(h) self.hash=h;return true end
    function c:ChangeAppearance(l) self.look=l;return true end
    w.components[#w.components+1]=c
  end
  function w:IsAttached() return true end
  function w:GetEntityID() return {hash=self.id} end
  function w:GetItemID() return self.id end
  function w:GetComponents() return self.components end
  return w
end
local live=weapon("live")
local preview=weapon("preview")
local resolver={
  geometry=function(v) return maps[v] end,
  mesh_key=function(c) return c.name.."\t"..c.hash end,
  geometry_snapshot=function(w)
    local out={}
    for _,c in ipairs(w.components) do out[c.name]={name=c.name,hash=c.hash,hashKey=c.hash,look=c.look} end
    return out
  end
}
Game={GetPlayer=function() return {GetWeaponRight=function() return live end} end}
CName={new=function(v) return v end}
local g=G.new(resolver,{current=function()return "special"end},{item_instance_key=function(x)return x end})
local function hash(w, name)
  for _,c in ipairs(w.components) do if c.name==prefix..name then return c.hash end end
end
local function twice(w,v) g.reconcile(w,v);g.reconcile(w,v) end
twice(live,"special");assert(hash(live,"muzzle_brake78")=="3")
assert(g.enable(true))
g.reconcile(live,"special");assert(hash(live,"muzzle_brake78")=="3")
g.reconcile(live,"special");assert(hash(live,"muzzle_brake78")=="5")
twice(preview,"special");assert(hash(preview,"muzzle_brake78")=="5")
g.reconcile(live,"original");assert(hash(live,"muzzle_brake78")=="3" and hash(preview,"muzzle_brake78")=="5")
twice(live,"special");assert(hash(live,"muzzle_brake78")=="5")
-- Native rebuild returns the original components on the same identity.
live=weapon("live")
twice(live,"special");assert(hash(live,"muzzle_brake78")=="5")
assert(g.enable(false)==false)
g.reconcile(live,"special");g.reconcile(preview,"special")
assert(hash(live,"muzzle_brake78")=="3" and hash(preview,"muzzle_brake78")=="3")
print("Geometry reconciliation tests passed")

-- Native additions are intentionally excluded from replacement matching.
-- Diagnostic logs must not claim they are absent if the entity has them.
do
  local records={}
  local logger={isEnabled=function()return true end,trace=function(_,line)records[#records+1]=line end,warn=function(_,line)records[#records+1]=line end}
  local w=weapon("with_addition")
  local n=prefix.."silencer_decal45"
  w.components[#w.components+1]={name=n,hash="6",look="default"}
  local runtime={current=function()return "special"end,decals={filterSource=function(_,source)source[n]=nil;return source end}}
  local geom=G.new(resolver,runtime,{item_instance_key=function(x)return x end},logger)
  geom.enable(true);geom.reconcile(w,"special");geom.reconcile(w,"special")
  local logs=table.concat(records,"\n")
  assert(logs:find("target already present (excluded from replacements): "..n,1,true))
  assert(not logs:find("unmatched target (not added)",1,true))
end
print("Native additions reported as present, not falsely missing")
