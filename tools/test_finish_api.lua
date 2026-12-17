local path="runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/"
local original={itemID="gun-123",baseId="Items.Preset_Nue_Default"}
local fitted={itemID="scope-456",baseId="Items.w_att_scope_short_01"}
local reader={slot=function(n) if n==0 then return original end return nil,"No weapon" end,
  find_scope_part=function(p)return p.attachments[1]end}
local parts={inspect_weapon_parts=function(data)assert(data=="weapondata");return {attachments={fitted}}end}
local applied={}
local weapon={select=function(e,target)assert(e==original);applied.weapon=target;return {ok=true}end}
local scope={select=function(e,target)assert(e==original);applied.scope=target;return {ok=true}end}
local catalogue={GetVariants=function(base)assert(base==original.baseId);return {{id="gun-look",label="Gold"}}end,
  GetIconicVariants=function()error("Unexpected iconic lookup")end,
  GetScopeVariants=function(base)assert(base==fitted.baseId);return {{id="scope-look",label="Neon"}}end,
  ScopeCandidates=function(base)assert(base==fitted.baseId);return {"scope-look","missing-look"}end}
Game={GetPlayer=function()return "player"end,GetTransactionSystem=function()return {GetItemData=function(_,p,id)assert(id==original.itemID);return "weapondata"end}end}
local api=dofile(path.."finish_api.lua")(reader,parts,weapon,scope,catalogue)
assert(api.weapon_looks(0):find("gun-look",1,true))
assert(api.scope_looks(0):find("scope-look",1,true))
assert(not api.weapon_skin(1,"gun-look").ok and not applied.weapon)
assert(not api.scope_skin(1,"scope-look").ok and not applied.scope)
assert(api.weapon_skin(0,"gun-look").ok and applied.weapon=="gun-look")
assert(api.scope_skin(0,"scope-look").ok and applied.scope=="scope-look")
assert(api.weapon_skin(0,"original").ok and applied.weapon=="original")
assert(api.scope_skin(0,"original").ok and applied.scope=="original")
TweakDB={GetRecord=function(_,id)if id=="scope-look" then return {} end end}
local diagnostic=api.scope_diagnostics(0)
assert(diagnostic:find(fitted.baseId,1,true))
assert(diagnostic:find("Candidates: 2 | Available: 1",1,true))
assert(diagnostic:find("scope-look | present",1,true))
assert(diagnostic:find("missing-look | missing",1,true))
catalogue.GetScopeVariants=function()return {}end
assert(api.scope_looks(0):find("No available cosmetic records",1,true))
print("Standalone API resolves exact slot identities; empty scope catalogue is diagnosed")
