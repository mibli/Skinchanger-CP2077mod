-- Simulate confirmation, old inventory conversion, cancellation, and per-save stash detection.
local module = os.getenv("SCP_LEGACY_MIGRATION_MODULE") or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/uninstall.lua"
local old, vanilla = "Items.SCP_Preset_Nue_Pimp__pimp1", "Items.Preset_Nue_Default"
local backpack, stash = {}, {}
local player = { GetEntityID=function() return {hash=1} end }
local stashOwner = {}
local stashVisible, request, prompts, result, conversions = false, false, 0, nil, 0
local function bag(owner) return owner == player and backpack or stash end
local function item(base) return {base=base, parts={attachments={}, weaponMods={}, internalParts={}}} end
local service = {
  VanillaIdFor=function(_,id) return id == old and vanilla or id end,
  GetStash=function() return stashVisible and stashOwner or nil end,
  AskLegacyMigration=function() prompts=prompts+1;return true end,
  TakeRequest=function() local r=request;request=false;return r end,
  TickPending=function() end, Log=function() end, Started=function() end,
  Finish=function(_,guns,scopes,mods,failed,st,left) result={guns,scopes,mods,failed,st,left} end,
  Abort=function() end
}
CName = {new=function(x)return x end}
Game = {
  GetPlayer=function()return player end,
  GetScriptableServiceContainer=function()return {GetService=function()return service end}end,
  GetScriptableSystemsContainer=function()return {Get=function() return {OriginalLook=function()return vanilla end,OriginalSeed=function()return 123 end} end}end
}
local ts = {
  GetItemList=function(_,owner)local out={} for id in pairs(bag(owner)) do out[#out+1]={GetID=function()return id end} end return out end,
  GetItemData=function(_,owner,id)return bag(owner)[id]end,
  HasItem=function(_,owner,id)return bag(owner)[id]~=nil end,
  TransferItem=function(_,from,to,id)bag(to)[id]=bag(from)[id];bag(from)[id]=nil end
}
local ctx={ts=ts,player=player}
local utils={is_valid_item_id=function()return true end,base_id_from_item_id=function(id)return (backpack[id] or stash[id]).base end,
  has_tag=function()return true end,item_instance_key=function(id)return id end,get_display_name=function(x)return x end}
local data={inspect_weapon_parts=function(x)return x.parts end,classify_weapon=function() return true end,is_crafted_weapon=function()return false end}
local marks, prefs={},{}
local runtime={sessionEpoch=1,ready=function()return true end,menuOpen=function()return true end,
  legacyDone=function(isStash)return marks[tostring(isStash)]end,
  markLegacyDone=function(isStash)marks[tostring(isStash)]=true end,
  planLegacy=function(id,base,original,fallback)assert(base==old and original==vanilla and fallback==vanilla);return {original=vanilla,variant=old}end,
  stageLegacy=function(id,plan)assert(backpack[id].base==vanilla);prefs[id]=plan.variant;return true end,
  forget=function(id)prefs[id]=nil end}
local engine={get_context=function()return ctx end,get_equipped_weapon_slots=function()return {}end,
  detach_part=function(_,id,part)assert(part.slotLabel=="SCP_ExtraMod1");backpack[id].parts.weaponMods={};return true end,
  migrate_legacy_weapon=function(entry,target,seed,stage,cancel)
    assert(target==vanilla and seed==123 and #backpack[entry.itemID].parts.weaponMods==0)
    local id=entry.itemID.."new";backpack[id]=item(vanilla)
    assert(stage(id) and prefs[id]==old and backpack[entry.itemID])
    backpack[entry.itemID]=nil;conversions=conversions+1
    return {ok=true,newWeaponID=id}
  end}
local worker=dofile(module)(utils,data,engine,{refresh=function()end},{manual=function()end},runtime,{})
local function ticks(n)for _=1,n do worker.tick(.25)end end
backpack.a=item(old);backpack.a.parts.weaponMods={{slotLabel="SCP_ExtraMod1",baseId="Items.mod"}}
ticks(20);assert(prompts==1 and conversions==0 and backpack.a and not marks["false"])
ticks(20);assert(prompts==1 and conversions==0) -- cancellation never silently converts or nags
request=true;ticks(20)
assert(conversions==1 and not backpack.a and backpack.anew and prefs.anew==old)
assert(result[1]==1 and result[3]==1 and result[4]==0 and result[6]==0)
assert(marks["false"] and not marks["true"]) -- unloaded stash not declared clean
stash.b=item(old);stashVisible=true;ticks(20);assert(prompts==2 and stash.b and not marks["true"])
request=true;ticks(20)
assert(conversions==2 and stash.bnew and not stash.b and prefs.bnew==old and marks["true"])
ticks(30);assert(prompts==2 and conversions==2)
-- Loading a different save resets the once-per-session confirmation suppression.
runtime.sessionEpoch=2;marks={};backpack.c=item(old);ticks(20);assert(prompts==3 and backpack.c)
print("Legacy migration waits for confirmation, preserves cosmetics, returns added mods and separately verifies stash")
