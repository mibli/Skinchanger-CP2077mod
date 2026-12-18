local D=dofile(os.getenv("SCP_WEAPON_DECALS_MODULE") or "runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/weapon_decals.lua")
local G=dofile(os.getenv("SCP_WEAPON_GEOMETRY_MODULE") or "runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/weapon_geometry.lua")
local p="w_custom__test__"
local function entry(n,h) return {name=n,hashKey=h,hash=h,look="default"} end
local function map(entries) local t={} for _,e in ipairs(entries) do t[e.name]=e end return t end
local source=map({entry(p.."body","1"),entry(p.."decal_src","2")})
local target=map({entry(p.."body","1"),entry(p.."decal_src","2"),entry(p.."decal_extra","3"),entry(p.."decal_duplicate","2"),entry(p.."silencer","4"),entry("w_other__test__decal_other","5")})
local prototypes={}
for name in pairs(target) do prototypes[name]={name=name} end
local plan=D.plan(source,target,prototypes,G)
assert(#plan==1 and plan[1].name==p.."decal_extra")
-- Extra non-decal components are safe only with an exact retained mesh
-- from the same appearance group, matching binding and unique stem.
do
  local body=entry(p.."receiver_011234","11")
  body.skinBind="Receiver";body.parentBind="Receiver";body.appearanceHashKey="99"
  local stock=entry(p.."receiver_01_stock_015678","12")
  stock.skinBind="Receiver";stock.parentBind="Receiver";stock.appearanceHashKey="99"
  local a=entry(p.."receiver_01_legendary1234","13")
  local b=entry(p.."receiver_01_stock_01_legendary1234","14")
  local src=map({body,stock})
  local dst=map({body,stock,a,b})
  local recipe={skinBind="Receiver",parentBind="Receiver",appearanceHash="99ULL"}
  local recipes={[a.name]=recipe,[b.name]=recipe}
  local additions=D.plan(src,dst,{},G,recipes)
  assert(#additions==2 and additions[1].nativeMarker and additions[2].nativeMarker)
  assert(not a.nativeMarker and not b.nativeMarker)
  assert(#D.plan(src,dst,{},G)==0)
  assert(#D.plan(src,dst,{},G,{[a.name]={skinBind="Wrong",parentBind="Receiver",appearanceHash="99ULL"}})==0)
  assert(#D.plan(src,dst,{},G,{[a.name]={skinBind="Receiver",parentBind="Receiver",appearanceHash="98ULL"}})==0)
  -- Diagnostics are optional and report actual binding evidence without
  -- changing the result of the conservative matching rules.
  local messages={}
  local mismatch={[a.name]={skinBind="Receiver",parentBind="Receiver",appearanceHash="98ULL"}}
  assert(#D.plan(src,dst,{},G,mismatch,function(msg) messages[#messages+1]=msg end)==0)
  local diagnostic=table.concat(messages,"\n")
  assert(diagnostic:find("no retained marker with matching binding/resource and stem",1,true))
  assert(diagnostic:find("recipe skin=Receiver | parent=Receiver | app=98ULL",1,true))
  assert(diagnostic:find("retained | skin=Receiver | parent=Receiver | app=99",1,true))
  -- A leftover original ordinary mesh could be a failed replacement; refuse.
  local extra=entry(p.."unmatched_original","15")
  src[extra.name]=extra
  local _,unmatched=G.plan(src,dst)
  assert(unmatched[extra.name] and #D.plan(src,dst,{},G,recipes)==0)
  -- A genuinely different attachment binding no longer blocks body additions.
  extra.skinBind="Magazine";extra.parentBind="Magazine";extra.appearanceHashKey="99"
  assert(#D.plan(src,dst,{},G,recipes)==2)
  -- Still reject potentially failed replacements in the same or unknown group.
  extra.skinBind="Receiver";extra.parentBind="Receiver"
  assert(#D.plan(src,dst,{},G,recipes)==0)
  extra.skinBind="Magazine";extra.parentBind="Receiver"
  assert(#D.plan(src,dst,{},G,recipes)==0)
  extra.parentBind=nil
  assert(#D.plan(src,dst,{},G,recipes)==0)
end
-- Reproduce the observed Lexington donor: the body/rails use Barrel/Barrel, the additional mesh is root/root, and the donor omits
-- the original's four magazine meshes. All body components share an
-- appearance resource. The complete base name wins over sibling rails.
do
  local app="17862120110855338095"
  local ns="w_handgun__militech_lexington__"
  local function bound(name,hash,binding,appearance)
    local v=entry(ns..name,hash)
    v.skinBind=binding;v.parentBind=binding;v.appearanceHashKey=appearance or app
    return v
  end
  local body=bound("base1_01","7941622141241000421","Barrel")
  local rail=bound("base1_01_rail_01","9596538623541049758","Barrel")
  local rail2=bound("base1_01_rail_8707","7429332055773807391","Barrel")
  local body2=bound("base1_8143","3093658307680290524","Barrel")
  local extra=bound("base1_01_krausser_armory_d01_012308","17807794892388106414","root")
  local mag=bound("mag_std_01","15047917954097801192","Magazine")
  local mag2=bound("mag_std_2883","3168871782569695798","Magazine")
  local reload=bound("mag_stdr_01","1239311739469331296","MagazineReload")
  local reload2=bound("mag_stdr_8231","3168871782569695798","MagazineReload")
  local src=map({body,rail,rail2,body2,mag,mag2,reload,reload2})
  local donorBody=bound("base1_01",body.hashKey,"Barrel")
  local dst=map({donorBody,rail,rail2,body2,extra})
  local recipe={skinBind="root",parentBind="root",appearanceHash=app.."ULL"}
  local recipes={[extra.name]=recipe}
  local function selected() return D.plan(src,dst,{},G,recipes) end
  local plan=selected()
  assert(#plan==1 and plan[1].nativeMarker==body.name)
  -- A marker still needs the exact same group/mesh/bindings in both models.
  donorBody.appearanceHashKey="1";assert(#selected()==0);donorBody.appearanceHashKey=app
  donorBody.skinBind="Other";assert(#selected()==0);donorBody.skinBind="Barrel"
  donorBody.hashKey="1";assert(#selected()==0);donorBody.hashKey=body.hashKey
  -- The donor recipe must describe the actual root-bound component.
  extra.parentBind="Other";assert(#selected()==0);extra.parentBind="root"
  -- A missing ordinary mesh in the same body group is still ambiguous.
  local other=bound("base1_other","9","Barrel");src[other.name]=other
  assert(#selected()==0);src[other.name]=nil
  -- Sibling rails are not adequate substitutes for the exact body marker.
  src[body.name]=nil;dst[body.name]=nil;assert(#selected()==0)
end
print("Native-only additive geometry planner test passed")
local components={}
local w={GetItemID=function()return "gun"end, IsAttached=function()return true end, GetEntityID=function()return {hash=123}end, GetComponents=function()return components end}
local s={IsArmed=function(self)return self.armed==true end,Arm=function(self,id,variant)assert(id=="gun" and variant=="special");self.armed=true;return true end,AddPrototype=function(self,m)assert(m.name==p.."decal_extra");return true end,Clear=function(self) self.armed=false end}
Game={GetPlayer=function()return {GetWeaponRight=function()return w end}end,GetScriptableServiceContainer=function()return {GetService=function()return s end}end}
CName={new=function(v)return v end};TweakDBID=CName
local variant="special"
local resolver={enable_decal_capture=function() end,geometry=function()return target end,decal_prototypes=function()return prototypes end,geometry_snapshot=function()return source end}
local d=D.new(resolver,{current=function()return variant end},{item_instance_key=function(x)return x end},G)
assert(d.enable(true))
assert(d.test(false)==1 and not s.armed);assert(d.test(true)==1 and s.armed)
local c={mesh={hash="0"},meshAppearance="default",GetName=function()return p.."decal_extra" end,ChangeResource=function(self,h)self.mesh.hash=h;return true end,ChangeAppearance=function()return true end,Toggle=function(self,v)self.enabled=v end}
components={c}
d.tick(.25);assert(c.mesh.hash=="0")
d.tick(.25);assert(c.mesh.hash=="3")
-- A cached entity survives Clear; the hidden clone still has its mesh hash.
d.clear(); assert(not s.armed and c.enabled==false)
source[p.."decal_extra"]=entry(p.."decal_extra","3")
assert(d.test(false)==1 and not s.armed)
assert(d.test(true)==1 and s.armed)
d.tick(.25);d.tick(.25)
assert(c.mesh.hash=="3" and c.enabled==true)
variant="";d.tick(.25);assert(not s.armed and c.enabled==false)
print("Generic decal planner and explicit assembly test passed")

-- Automatic preparation uses the exact selected inventory ID while the player
-- has another weapon out or no weapon out. Both entities settle independently.
local function make_entity(eid,item)
  local list={}
  return {
    GetItemID=function()return item end,
    IsAttached=function()return true end,
    GetEntityID=function()return {hash=eid}end,
    GetComponents=function()return list end,
  },list
end
local preview,pc=make_entity(456,"gun")
local wrong,wc=make_entity(789,"wrong")
local held=wrong
Game.GetPlayer=function()return {GetWeaponRight=function()return held end}end
variant="special"
source[p.."decal_extra"]=nil
local resolvedSource=nil
local runtime={
  current=function(id)assert(id=="gun");return variant end,
  assemblyFor=function(id)assert(id=="gun");return resolvedSource end,
  preview=function()return preview end,
}
local auto=D.new(resolver,runtime,{item_instance_key=function(x)return x end},G)
auto.enable(true)
auto.queue("gun","special")
auto.tick(.25);auto.tick(.25);assert(not s.armed) -- unrelated drawn gun is not a source
resolvedSource=preview
auto.tick(.25);assert(not s.armed)
auto.tick(.25);assert(s.armed) -- armed before the selected gun is drawn
local function new_clone()
  return {mesh={hash="0"},meshAppearance="default",GetName=c.GetName,ChangeResource=c.ChangeResource,ChangeAppearance=c.ChangeAppearance,Toggle=c.Toggle}
end
pc[1]=new_clone()
local actual,ac=make_entity(999,"gun")
held=actual;ac[1]=new_clone()
auto.tick(.25);auto.tick(.25)
assert(pc[1].mesh.hash=="3" and ac[1].mesh.hash=="3")
auto.clear();auto.tick(.25)
assert(pc[1].enabled==false and ac[1].enabled==false)
print("Automatic selected-item preparation and independent preview/live reconciliation passed")

-- A draw can turn a hidden cached component back on, including when a
-- different entity ID represents the same original inventory item.
ac[1].enabled=true; auto.tick(.25); assert(ac[1].enabled==false)
local recycled,rc=make_entity(1001,"gun")
rc[1]=new_clone();rc[1].mesh.hash="3";rc[1].enabled=true
held=recycled;auto.tick(.25);assert(rc[1].enabled==false)
local other,oc=make_entity(1002,"unrelated")
oc[1]=new_clone();oc[1].mesh.hash="3";oc[1].enabled=true
held=other;auto.tick(.25);assert(oc[1].enabled==true)
local cloneSource=map({entry(p.."body","1"),entry(p.."decal_extra","3")})
assert(auto.filterSource(recycled,cloneSource)[p.."decal_extra"]==nil)
assert(cloneSource[p.."body"])
local otherSource=map({entry(p.."decal_extra","3")})
assert(auto.filterSource(other,otherSource)[p.."decal_extra"])
-- A cached matching resource can be shown again if the chosen variant returns.
held=recycled
source[p.."decal_extra"]=entry(p.."decal_extra","3")
assert(auto.test(true)==1)
auto.tick(.25);assert(rc[1].enabled==true)
-- Changing the preference also disarms automatically, without manual Clear.
variant="default"
auto.tick(.25);assert(not s.armed and rc[1].enabled==false)
rc[1].enabled=true;auto.tick(.25);assert(rc[1].enabled==false)
print("Cached redraw visibility, item isolation and geometry source filtering passed")

-- World reload must not clear desired state merely because the native
-- preference service/blackboard is temporarily unavailable.
variant="special"
held=recycled
assert(auto.test(true)==1 and s.armed)
local ready=false
runtime.ready=function() return ready end
variant=""
auto.tick(.25)
assert(s.armed)
ready=true
variant="special"
auto.tick(.25)
assert(s.armed and rc[1].enabled==true)
print("Temporary world unavailability leaves an armed plan intact")

-- A fresh Lua session with an existing persisted preference must discover
-- the currently drawn item without requiring a second picker selection.
s:Clear()
held=actual
source[p.."decal_extra"]=nil
local inMenu=false
local recoveryRuntime={
  menuOpen=function()return inMenu end,
  current=function(id)return id=="gun" and "special" or "" end,
  owns=function(id)return id=="gun" end,
  ready=function()return true end
}
local recovered=D.new(resolver,recoveryRuntime,{item_instance_key=function(x)return x end},G)
recovered.enable(true)
recovered.tick(10);assert(not s.armed)
inMenu=true
recovered.tick(.25);assert(not s.armed)
inMenu=false
recovered.tick(10);assert(not s.armed)
inMenu=true
recovered.tick(.25);assert(s.armed)
s:Clear() -- native callback lost, Lua still alive
recovered.tick(.25);assert(not s.armed)
recovered.tick(.25);assert(s.armed)
recovered.clear();assert(not s.armed)
recovered.tick(.25);assert(not s.armed) -- explicit clear is respected
print("Saved visible-item selection is re-queued automatically after enable")
-- Prewarm is only a target preview request, not an equip or an attempt to
-- inject decals into an unassembled source weapon.
local requests=0
local warmResolver={enable_decal_capture=function() end,geometry=function() return nil end,decal_prototypes=function()return nil end,
  request=function(variant,retry,background)assert(variant=="special" and retry and background);requests=requests+1 end}
local warmRuntime={menuOpen=function()return inMenu end,equippedFinishes=function()return {"special"},false end}
held=nil
local warm=D.new(warmResolver,warmRuntime,{item_instance_key=function(x)return x end},G)
warm.enable(true);inMenu=false;warm.prewarm();assert(requests==0);inMenu=true;warm.prewarm();warm.prewarm()
assert(requests==1 and not s.armed)
print("Holstered load prewarm queues once and never arms or equips passed")

