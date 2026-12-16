local G=dofile(os.getenv("SCP_WEAPON_GEOMETRY_MODULE") or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/weapon_geometry.lua")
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
