local M=dofile(os.getenv("SCP_WEAPON_REFRESH_MODULE") or "runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/weapon_refresh.lua")
local menu,ready,variant=false,true,"dex"
local equipped,held,left="gun",nil,nil
local preview,puppet
local requests,ops,rebuilds,holsters={},{},0,0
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
gameEquipAnimationType={Instant="Instant",Default="Default",FirstEquip="FirstEquip"}
TweakDBID={new=function(v)return v end}
NewObject=function(t)return {type=t} end
local e={GetSlotIndex=function(self,id)return 0 end,GetItemInEquipSlot=function(self,area,s)assert(area=="Weapon" and s==0);return equipped end}
e.EquipItem=function(self,id,s,block,force)
  assert(id=="gun" and s==0 and block==true and force==false)
  assert(equipped==id and not held and not left)
  rebuilds=rebuilds+1
end
local es={GetPlayerData=function()return e end,QueueRequest=function(self,r)assert(r.type=="gameDrawItemRequest");requests[#requests+1]=r end}
local extras={HolsterWeapon=function()holsters=holsters+1;held=nil;return true end}
local ts={
 HasItem=function(self,owner,id)assert(owner==p);return id=="gun" end,
 GetItemInSlot=function(self,owner,slot)assert(owner==p and slot=="AttachmentSlots.WeaponLeft");return left end,
 RemoveItemFromSlot=function(self,owner,slot,destroy,keep,skip)assert(owner==puppet and destroy and not keep and skip);ops[#ops+1]="remove";preview=nil;return true end,
 AddItemToSlot=function(self,owner,slot,id)assert(owner==puppet and id=="gun");ops[#ops+1]="add";preview=ent(id,11,true);return true end
}
Game={GetPlayer=function()return p end,GetScriptableSystemsContainer=function()return {Get=function(_,n)return n=="SSWeaponRefreshService" and extras or es end}end,GetTransactionSystem=function()return ts end}
local runtime={ready=function()return ready end,menuOpen=function()return menu end,current=function()return variant end,preview=function()return preview,puppet end}
local refresh=M.new(runtime,{item_instance_key=function(id)return id end})
local expected={decal={hashKey="7"}}
local function ticks(n)for _=1,n do refresh.tick(.25) end end
assert(not refresh.queue("gun","dex",expected))
assert(refresh.enable(true))
assert(refresh.animation()=="instant")
assert(refresh.animation("first_equip")=="first_equip")
assert(not refresh.animation("bogus"))
held=ent("gun",7)
ticks(1) -- record pre-menu drawn state
menu=true
assert(not refresh.queue("wrong","dex",expected))
assert(refresh.queue("gun","dex",expected))
ticks(1);assert(#ops==1 and ops[1]=="remove" and #requests==0)
ticks(1);assert(#ops==2 and ops[2]=="add" and #requests==0)
ticks(1);assert(#ops==2 and #requests==0)
menu=false
ticks(1);assert(holsters==1 and held==nil and rebuilds==0 and equipped=="gun")
ticks(1);assert(rebuilds==0)
ticks(1);assert(rebuilds==1 and equipped=="gun")
ticks(2);assert(#requests==1 and requests[1].itemID=="gun" and requests[1].equipAnimationType=="FirstEquip")
held=ent("gun",20,true)
ticks(1)
-- A holstered weapon remains holstered; never send a draw request.
held=nil;ticks(1);menu=true
assert(refresh.queue("gun","dex",expected))
menu=false;ticks(1);assert(rebuilds==2 and holsters==1)
ticks(2);assert(#requests==1 and not held)
-- Intentional skin selection draws the modified weapon even if a different
-- weapon was equipped in-hand when the menu opened.
held=ent("other",21);ticks(1);menu=true
assert(refresh.queue("gun","dex",expected))
menu=false;ticks(1);assert(holsters==2 and held==nil and rebuilds==2)
ticks(2);assert(rebuilds==3)
ticks(2);assert(#requests==2 and requests[2].itemID=="gun" and requests[2].equipAnimationType=="FirstEquip")
held=ent("gun",25,true);ticks(1)
-- Passive load recovery must not switch away from a different drawn weapon.
held=ent("other",26);ticks(1)
assert(refresh.queue("gun","dex",expected,"restore"))
ticks(1);assert(rebuilds==3 and holsters==2 and #requests==2)
-- Slot changed during menu: cancel instead of overwriting.
ticks(1);menu=true
assert(refresh.queue("gun","dex",expected))
menu=false;equipped="other";ticks(1);assert(rebuilds==3)
-- A visible weapon already containing the decal needs no rebuild.
equipped="gun";held=ent("gun",22,true);ticks(1);menu=true
assert(refresh.queue("gun","dex",expected))
menu=false;ticks(1);assert(rebuilds==3 and holsters==2)
-- Load recovery bypasses menu requirement and forces quick draw, not first equip.
held=ent("gun",23);ticks(1)
assert(refresh.queue("gun","dex",expected,"restore"))
ticks(1);assert(holsters==3)
ticks(2);assert(rebuilds==4)
ticks(2);assert(#requests==3 and requests[3].equipAnimationType=="Instant")
held=ent("gun",24,true);ticks(1)
-- No forced draw or rebuild into a different loaded session.
held=nil;ticks(1);menu=true
assert(refresh.queue("gun","dex",expected))
ready=false;ticks(1);ready=true;menu=false;ticks(1);assert(rebuilds==4)
print("Preview refresh, in-place rebuild, preserved drawn state and animation tests passed")
held=ent("gun",28);ticks(1);menu=true;held=nil
assert(refresh.queue("gun","dex",expected))
local hook
ObserveBefore=function(class,method,cb)assert(class=="gameuiPopupsManager" and method=="OnMenuUpdate");hook=cb end
refresh.install_hooks()
hook({},false) -- pre-close callback, before the next onUpdate and while menu flag is still true
assert(holsters==4 and rebuilds==4 and refresh.isFast())
ticks(1);assert(rebuilds==4)
menu=false
-- If the engine tries to restore its old held entity, hide it immediately.
held=ent("gun",29);refresh.tick(.016);assert(holsters==5 and held==nil)
refresh.tick(.05);assert(rebuilds==4)
refresh.tick(.05);assert(rebuilds==5)
refresh.tick(.05);assert(#requests==3)
refresh.tick(.05);assert(#requests==4)
held=ent("gun",30,true);refresh.tick(.016)
assert(refresh.isFast())
print("Menu-exit callback and frame-based rebuild timing passed")

-- Two intentional selections in one menu: the most recent is applied
-- immediately; the older request stays pending for its own natural draw.
local slots={[0]="gun",[1]="second"}
local owned={gun=true,second=true}
e.GetSlotIndex=function(_,id)for slot,v in pairs(slots) do if v==id then return slot end end;return -1 end
e.GetItemInEquipSlot=function(_,area,s)assert(area=="Weapon");return slots[s] end
local rebuilt={}
e.EquipItem=function(_,id,s,block,force)assert(slots[s]==id and block and not force and not held);rebuilt[#rebuilt+1]=id end
ts.HasItem=function(_,owner,id)return owner==p and owned[id]==true end
local multi=M.new(runtime,{item_instance_key=function(id)return id end})
multi.enable(true)
menu=false;held=ent("gun",100);multi.tick(.25)
menu=true;preview=nil
assert(multi.queue("gun","dex",expected))
assert(multi.queue("second","dex",expected))
assert(multi.isPending("gun","dex") and multi.isPending("second","dex"))
menu=false;multi.tick(.25);multi.tick(.25);multi.tick(.25)
assert(rebuilt[1]=="second")
multi.tick(.25);multi.tick(.25)
assert(requests[#requests].itemID=="second")
held=ent("second",101,true);multi.tick(.25);multi.tick(.25)
assert(multi.isPending("gun","dex") and not multi.isPending("second","dex"))
assert(#rebuilt==1)
held=ent("gun",102);multi.tick(.25);multi.tick(.25);multi.tick(.25)
assert(rebuilt[2]=="gun")
multi.tick(.25);multi.tick(.25)
assert(requests[#requests].itemID=="gun")
held=ent("gun",103,true);multi.tick(.25)
assert(not multi.isPending("gun","dex"))
print("Independent jobs: latest selection draws immediately, older waits for natural draw")

-- Even a selection without an actual refresh request supersedes an older
-- auto-draw. Unequipping or stashing the old item cancels it by identity.
menu=true;preview=nil
assert(multi.queue("gun","dex",expected))
multi.noteSelection("second")
menu=false;held=ent("second",104,true);multi.tick(.25)
assert(multi.isPending("gun","dex") and #rebuilt==2)
slots[0]=nil;owned.gun=false;multi.tick(.25)
assert(not multi.isPending("gun","dex") and #rebuilt==2)
-- A preview already detached for a now-stashed item must not be reattached.
slots[0]="gun";owned.gun=true;menu=true;preview=ent("gun",105)
assert(multi.queue("gun","dex",expected))
local previousOps=#ops
multi.tick(.25);assert(#ops==previousOps+1 and ops[#ops]=="remove")
slots[0]=nil;owned.gun=false
multi.tick(.25)
assert(#ops==previousOps+1 and not multi.isPending("gun","dex"))
print("Selection without rebuild supersedes old draw; unequip and stash cancel detached preview")


-- Reset has no expected decals, but must rebuild the exact preview and
-- gameplay assembly instead of waiting for a natural redraw.
local reset=M.new(runtime,{item_instance_key=function(id)return id end})
reset.enable(true)
slots[0]="gun";owned.gun=true;menu=false;held=ent("gun",106);preview=ent("gun",107)
reset.tick(.25)
menu=true;variant=""
local opsBefore, rebuiltBefore, requestsBefore=#ops,#rebuilt,#requests
assert(reset.queue("gun","",{},"reset"))
reset.tick(.25)
assert(#ops==opsBefore+1 and ops[#ops]=="remove")
reset.tick(.25)
assert(#ops==opsBefore+2 and ops[#ops]=="add")
menu=false
reset.tick(.25);reset.tick(.25);reset.tick(.25)
assert(#rebuilt==rebuiltBefore+1 and rebuilt[#rebuilt]=="gun")
reset.tick(.25);reset.tick(.25)
assert(#requests==requestsBefore+1 and requests[#requests].itemID=="gun")
held=ent("gun",108,true);reset.tick(.25)
assert(not reset.isPending("gun",""))
print("Original appearance reset refreshes preview and exact equipped item")
