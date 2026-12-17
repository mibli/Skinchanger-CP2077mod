local D=dofile(os.getenv("SCP_WEAPON_DECALS_MODULE") or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/weapon_decals.lua")
local G=dofile(os.getenv("SCP_WEAPON_GEOMETRY_MODULE") or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/weapon_geometry.lua")
local p="w_custom__test__"
local function entry(n,h) return {name=n,hashKey=h,hash=h,look="default"} end
local function map(entries) local t={} for _,e in ipairs(entries) do t[e.name]=e end return t end
local source=map({entry(p.."body","1"),entry(p.."decal_src","2")})
local target=map({entry(p.."body","1"),entry(p.."decal_src","2"),entry(p.."decal_extra","3"),entry(p.."decal_duplicate","2"),entry(p.."silencer","4"),entry("w_other__test__decal_other","5")})
local prototypes={}
for name in pairs(target) do prototypes[name]={name=name} end
local plan=D.plan(source,target,prototypes,G)
assert(#plan==1 and plan[1].name==p.."decal_extra")
local components={}
local w={GetItemID=function()return "gun"end, IsAttached=function()return true end, GetEntityID=function()return {hash=123}end, GetComponents=function()return components end}
local s={Arm=function(self,id,variant)assert(id=="gun" and variant=="special");self.armed=true;return true end,AddPrototype=function(self,m)assert(m.name==p.."decal_extra");return true end,Clear=function(self) self.armed=false end}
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
