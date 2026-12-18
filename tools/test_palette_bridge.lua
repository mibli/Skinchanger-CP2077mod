local path="runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/"
local gunA={key="9007199254740993",base="Items.Preset_Nue_Default"}
local gunB={key="9007199254740994",base=gunA.base}
local scopeA={key="9007199254740995",base="Items.w_att_scope_short_01"}
local scopeB={key="9007199254740996",base=scopeA.base}
local slots={[0]={itemID=gunA,baseId=gunA.base},[1]={itemID=gunB,baseId=gunB.base}}
local attached={[gunA.key]=scopeA,[gunB.key]=scopeB}
local calls, refreshes, warnings={},{},{}
local select=function(kind)
  return function(entry,target)
    calls[#calls+1]={kind=kind,id=entry.itemID.key,target=target}
    return {ok=true,message="ok"}
  end
end
local reader={slot=function(n)return slots[n]end,find_scope_part=function(p)return p.attachments[1]end}
local parts={inspect_weapon_parts=function(data)
  local scope=attached[data.key]
  return {attachments=scope and {{itemID=scope,baseId=scope.base}} or {}}
end}
local utils={is_valid_item_id=function(id)return id and id.key~=nil end,
  item_instance_key=function(id)return id.key end,base_id_from_item_id=function(id)return id.base end}
local s={ready=false,Take=function(self,dt)self.dt=dt;local cmd=self.pending;self.pending=nil;return cmd end,
  SetReady=function(self,value)self.ready=value end,Refresh=function(_,cmd)refreshes[#refreshes+1]=cmd end}
CName={new=function(v)return v end}
Game={GetPlayer=function()return {}end,GetTransactionSystem=function()return {GetItemData=function(_,p,id)return id end}end,
  GetScriptableServiceContainer=function()return {GetService=function(_,n)assert(n=="SSPaletteService");return s end}end}
local bridge=dofile(path.."palette_bridge.lua")(reader,parts,{select=select("weapon")},{select=select("scope")},utils,
  {trace=function()end,warn=function(_,message)warnings[#warnings+1]=message end})
bridge.ready(true);assert(s.ready)
s.pending={weapon=gunB,target="gold",isScope=false}
bridge.tick(0.025);assert(s.dt==0.025);bridge.tick();assert(s.dt==0)
assert(#calls==1 and calls[1].id==gunB.key and #refreshes==1)
s.pending={weapon=gunB,scope=scopeB,target="original",isScope=true}
bridge.tick()
assert(#calls==2 and calls[2].id==gunB.key and calls[2].kind=="scope" and calls[2].target=="original")
-- A weapon can move between slots while the picker is open.
slots[2]=slots[1];slots[1]=nil
assert(bridge.apply({weapon=gunB,target="neon",isScope=false}).ok and calls[3].id==gunB.key)
-- No nearest-record fallback and no substitution of a same-model scope.
attached[gunB.key]=scopeA
s.pending={weapon=gunB,scope=scopeB,target="gold",isScope=true}
bridge.tick();assert(#calls==3 and #warnings==1 and #refreshes==2)
slots[2]=nil
s.pending={weapon=gunB,target="gold",isScope=false}
bridge.tick();assert(#calls==3 and #warnings==2 and #refreshes==2)
assert(not bridge.apply({weapon=gunA,target="",isScope=false}).ok)
bridge.ready(false);assert(not s.ready)
print("Palette commands preserve exact weapon/scope identity, reject stale selection, and refresh only on success")
