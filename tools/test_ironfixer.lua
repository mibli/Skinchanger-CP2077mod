-- Run from repository root with Lua 5.1+.
local base="runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/lib/"
local iron=dofile(base.."ironfixer.lua")
local scope=dofile(base.."scope_appearance.lua")
CName={new=function(v) return {value=v} end}
local function mesh(hash,name,look)
  return {
    mesh={hash=hash.."ULL"}, meshAppearance=CName.new(look), calls=0, resets=0,
    GetName=function() return CName.new(name) end,
    ChangeAppearance=function(self,appearance)
      self.calls=self.calls+1
      if self.fail then return false end
      self.meshAppearance=appearance
      return true
    end,
    ResetMaterialCache=function(self) self.resets=self.resets+1 end,
  }
end
local a=mesh("14019526922557570611","housing","pimp_2")
local b=mesh("123","decal","default")
local components={a,b}
local entity={IsAttached=function() return true end, GetComponents=function() return components end}
local recipe=assert(scope.resolve("short_02","neon1"))
local original=assert(iron.capture(entity,function(d) return d.hash=="14019526922557570611" end))
assert(#original==1 and original[1].appearance=="pimp_2")
assert(iron.apply(entity,recipe).changed==1 and a.meshAppearance.value=="neon_1" and b.calls==0)
assert(iron.apply(entity,recipe).unchanged==1 and a.calls==1 and a.resets==0)
assert(iron.apply(entity,recipe,{force=true}).changed==1 and a.resets==1)
assert(iron.restore(entity,original,recipe).changed==1 and a.meshAppearance.value=="pimp_2")
a.meshAppearance=CName.new("external")
assert(iron.restore(entity,original,recipe).status=="external-change")
assert(a.meshAppearance.value=="external")
local hash=iron.hash(a.mesh.hash)
assert(hash=="14019526922557570611" and iron.hash("18446744073709551615ULL")=="18446744073709551615")
assert(iron.apply(entity,{{hash=hash,appearance="one"},{hash=hash,name="housing",appearance="two"}}).status=="conflicting-rules")
assert(a.meshAppearance.value=="external")
assert(iron.apply(entity,{{hash="99",appearance="one"}}).status=="no-matching-components")
a.fail=true
assert(iron.apply(entity,recipe).failed==1)
a.fail=false
components[3]=mesh(hash,"housing","different")
local _,reason=iron.capture(entity)
assert(reason=="ambiguous-component")
assert(scope.resolve("short_06","neon3")==nil)
local ts={CreatePreviewItemID=function(_,id) return "preview-"..id end}
local key=function(id) return id end
assert(iron.previewSource(ts,"preview-a",{"a","a","b"},key)=="a")
assert(iron.previewSource(ts,"preview-a-unique",{"a","b"},key,
  function(expected,actual) return expected.."-unique"==actual end)=="a")
local _,ambiguous=iron.previewSource(ts,"preview-a",{"a","b"},key,function() return true end)
assert(ambiguous=="ambiguous-preview")
assert(iron.previewSource(ts,"unknown",{"a","b"},key)==nil)
local ticks=0
local scheduler=iron.newRefresh(function() ticks=ticks+1 end,{poll=1,retry=0.25,attempts=3})
assert(not scheduler.tick(0.5))
scheduler.signal()
assert(scheduler.tick(0) and ticks==1)
assert(scheduler.tick(0.25) and scheduler.tick(0.25) and ticks==3)
assert(not scheduler.tick(0.5) and scheduler.tick(0.5) and ticks==4)
-- A resource bank owns only temporary loads and cached appearance names.
local loaded, loads, failed = false, 0, false
local bank=iron.newAppearanceBank(function(hash)
  loads=loads+1
  return {IsLoaded=function() return loaded end, IsFailed=function() return failed end,
    GetResource=function() return {appearances={{name=CName.new("neon_1")}}} end}
end,1)
components[3]=nil
local keyFor=function(c) return c==a and "housing" or nil end
a.meshAppearance=CName.new("default")
local map={housing="neon_1"}
assert(iron.reconcileMap(entity,map,bank,keyFor,true).pending and loads==1)
assert(bank.names("123ULL")==nil and loads==1, "pending token is not evicted")
loaded=true
local inspected=iron.reconcileMap(entity,map,bank,keyFor,false)
assert(inspected.compatible==1 and inspected.changed==0 and a.meshAppearance.value=="default")
assert(iron.reconcileMap(entity,map,bank,keyFor,true).changed==1)
assert(iron.reconcileMap(entity,map,bank,keyFor,true).unchanged==1 and loads==1)
assert(iron.reconcileMap(entity,{housing="missing"},bank,keyFor,true).compatible==0)
assert(bank.names("123ULL").neon_1 and loads==2, "completed bank entry can be evicted")
bank.reset()
loaded=false; failed=true
assert(next(bank.names("123ULL"))==nil and loads==3)
assert(next(bank.names("123ULL"))==nil and loads==3, "failed token is not retried per tick")
print("IronFixer component, identity, lifecycle and resource bank tests passed")
