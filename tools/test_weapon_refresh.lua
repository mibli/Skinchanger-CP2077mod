local M=dofile(os.getenv("SCP_WEAPON_REFRESH_MODULE") or "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/weapon_refresh.lua")
local menu,ready,variant=true,true,"dex"
local equipped,held="gun",nil
local preview,puppet
local requests,ops={},{}
local function ent(id,n,mesh)
  local c={GetName=function()return "decal" end,mesh={hash="7"}}
  return {GetItemID=function()return id end,GetEntityID=function()return {hash=n}end,IsAttached=function()return true end,GetComponents=function()return mesh and {c} or {} end}
end
puppet=ent("puppet",100)
local p=ent("player",1)
p.GetWeaponRight=function()return held end
preview=ent("gun",10)
ItemID={IsValid=function(id)return id and id~="" end}
gamedataEquipmentArea={Weapon="Weapon"}
TweakDBID={new=function(v)return v end}
NewObject=function(t)return {type=t} end
local e={GetSlotIndex=function(self,id)return 0 end,GetItemInEquipSlot=function(self,area,s)assert(area=="Weapon" and s==0);return equipped end}
local es={GetPlayerData=function()return e end,QueueRequest=function(self,r)requests[#requests+1]=r end}
local ts={
 HasItem=function(self,owner,id)assert(owner==p);return id=="gun" end,
 RemoveItemFromSlot=function(self,owner,slot,destroy,keep,skip)assert(owner==puppet and destroy and not keep and skip);ops[#ops+1]="remove";preview=nil;return true end,
 AddItemToSlot=function(self,owner,slot,id)assert(owner==puppet and id=="gun");ops[#ops+1]="add";preview=ent(id,11,true);return true end
}
Game={GetPlayer=function()return p end,GetScriptableSystemsContainer=function()return {Get=function()return es end}end,GetTransactionSystem=function()return ts end}
local runtime={ready=function()return ready end,menuOpen=function()return menu end,current=function()return variant end,preview=function()return preview,puppet end}
local refresh=M.new(runtime,{item_instance_key=function(id)return id end})
local expected={decal={hashKey="7"}}
assert(not refresh.queue("gun","dex",expected))
assert(refresh.enable(true))
assert(not refresh.queue("wrong","dex",expected))
assert(refresh.queue("gun","dex",expected))
refresh.tick(.25);assert(#ops==1 and ops[1]=="remove" and #requests==0)
refresh.tick(.25);assert(#ops==2 and ops[2]=="add" and #requests==0)
refresh.tick(.25);assert(#ops==2 and #requests==0)
menu=false
refresh.tick(.25);assert(#requests==1 and requests[1].type=="UnequipRequest" and requests[1].slotIndex==0 and requests[1].owner==p)
refresh.tick(.25);assert(#requests==1) -- native still has original item in slot
equipped=""
refresh.tick(.25);assert(#requests==1)
refresh.enable(false) -- after detaching, must still restore
refresh.tick(.25);assert(#requests==2 and requests[2].type=="gameEquipRequest" and requests[2].itemID=="gun" and requests[2].slotIndex==0 and not requests[2].addToInventory)
equipped="gun"
refresh.tick(.25);refresh.tick(.25);assert(#requests==2)
-- An intervening equipment change must not be overwritten.
refresh.enable(true);menu=true
assert(refresh.queue("gun","dex",expected))
menu=false;equipped="other";refresh.tick(.25);assert(#requests==2)
equipped="gun";menu=true
assert(refresh.queue("gun","dex",expected))
menu=false;refresh.tick(.25);assert(#requests==3)
equipped="other";refresh.tick(.25);assert(#requests==3)
-- Correct visible decals avoid a redundant gameplay re-equip.
equipped="gun";menu=true;held=ent("gun",20,true)
assert(refresh.queue("gun","dex",expected))
menu=false;refresh.tick(.25);assert(#requests==3)
-- Reload invalidates a deferred action; never queue into the new session.
held=nil;menu=true
assert(refresh.queue("gun","dex",expected))
ready=false;refresh.tick(.25);ready=true;menu=false;refresh.tick(.25);assert(#requests==3)
print("Preview refresh and exact-slot asynchronous equipment restoration tests passed")
