-- Run from repository root: lua tools/test_weapon_appearance_resolver.lua
local Resolver = dofile(os.getenv("SCP_WEAPON_RESOLVER_MODULE") or "runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/weapon_appearance_resolver.lua")
local hooks, saved = {}, {}
local function comp(name, hash, look)
  return { GetName = function() return name end, mesh = {hash = hash}, meshAppearance = look }
end
local entity = {
  IsAttached = function() return true end,
  GetComponents = function() return {
    comp("custom_model", "999ULL", "custom_finish"),
    comp("custom_model", "999ULL", "custom_finish"),
    comp("conflict", "333ULL", "old"), comp("conflict", "333ULL", "default"),
    comp("w_att_scope", "444ULL", "neon1"), comp("AppearanceProxyMesh", "555ULL", "default"),
  } end,
}
local menu, armed, attached, controller, immediateClose = true, false, true, nil, true
local opened, cleared, closed, disarmed = 0, 0, 0, 0
local deferInit=false
local probe = {
  Arm = function() armed = true; return true end,
  Count = function() return attached and 1 or 0 end,
  At = function() return entity end,
  Disarm = function() armed = false; disarmed = disarmed + 1 end,
}
local state = {
  ResolvedMap = function(_, id) return saved[id] or "" end,
  StoreResolvedMap = function(_, id, blob) saved[id] = blob; return true end,
}
local host = { ShowGameNotification = function(_, data)
  opened = opened + 1
  assert(armed and not data.useCursor and not data.isBlocking)
  controller = { data = data, GetRootWidget = function(self) return { SetVisible = function(_, value) self.visible = value end, SetOpacity = function(_, value) self.opacity = value end } end,
    DisableCamera = function(self) self.camera = false end,
    ClearPreview = function() cleared = cleared + 1 end }
  if not deferInit then hooks.init(controller) end
  local token = { TriggerCallback = function(_, payload)
    assert(payload == nil)
    closed = closed + 1
    if immediateClose then hooks.uninit(controller) end
  end }
  data.token = token
  return token
end }
Game = {
  GetPlayer = function() return {} end,
  GetAllBlackboardDefs = function() return { UI_System = { IsInMenu = "menu" } } end,
  GetBlackboardSystem = function() return { Get = function() return {GetBool = function() return menu end} end } end,
  GetScriptableServiceContainer = function() return {GetService = function() return probe end} end,
  GetScriptableSystemsContainer = function() return {Get = function() return state end} end,
}
SSSelectionService = { Get = function() return { GetItemModeController = function() return host end } end }
CName = { new = function(s) return s end }; TweakDBID = CName
ItemID = { FromTDBID = function(s) return s end }
TweakDB = { GetRecord = function() return {} end }
NewObject = function() return {} end
ObserveAfter = function(_, _, cb) hooks.init = cb end
ObserveBefore = function(_, _, cb) hooks.uninit = cb end
local r = Resolver.new()
local realCollect = collectgarbage
local closeOnCollect = false
collectgarbage = function(mode)
  assert(mode == "collect")
  assert(not r.active)
  if r.closing then
    assert(not r.closing.token and not r.closing.controller and not r.closing.data and not r.closing.probe)
    if closeOnCollect then hooks.uninit(controller) end
  end
  return realCollect(mode)
end
r.install_hooks()
r.request("variant1")
r.tick(0.25)
assert(opened == 0)
assert(r.enable(true))
r.tick(0.25)
assert(opened == 1 and controller.visible == false and controller.opacity == 0 and controller.camera == false)
controller.visible, controller.opacity = true, 1
r.hide_worker()
assert(controller.visible == false and controller.opacity == 0)
r.tick(0.25); assert(not saved.variant1)
r.tick(0.25)
assert(saved.variant1 and not armed and cleared == 1 and closed == 1 and disarmed == 1)
local map = r.get("variant1")
assert(map["custom_model\t999"] == "custom_finish" and next(map, "custom_model\t999") == nil)
r.request("variant1"); r.tick(0.25); assert(opened == 1)
-- Cold-load unknown debug name must be passed to the preview and cache as the
-- actual saved TDBID, never reconstructed from the printed name.
local coldKey, rawID = "<TDBID:56B2B254:2A>", {hash=0x56B2B254,length=42}
r.bind_id(coldKey,rawID)
assert(r.record_id(coldKey)==rawID)
saved[rawID]=saved.variant1
assert(r.get(coldKey)["custom_model\t999"]=="custom_finish")

hooks.init({data = {itemName = "normal player preview"}})
-- Interrupt an unfinished resolution by closing inventory.
attached = false
r.request("variant2"); r.tick(0.25); menu = false; r.tick(0.25)
assert(not saved.variant2 and not armed and closed == 2)
-- Native closure may depend on dropping all Lua references and collecting.
menu, attached, immediateClose, closeOnCollect = true, true, false, true
r.request("variantGC")
r.tick(0.25); r.tick(0.25); r.tick(0.25)
assert(saved.variantGC and r.closing.closed and not armed)
r.tick(0.25); assert(not r.closing)
closeOnCollect = false
-- A notification that never signals closure must prevent later jobs.
menu, attached, immediateClose = true, true, false
r.request("variant3"); r.request("variant4")
r.tick(0.25); r.tick(0.25); r.tick(0.25)
assert(saved.variant3 and opened == 4 and not armed)
r.tick(3.1); r.tick(0.25)
assert(opened == 4 and not saved.variant4)
assert(not r.enable(true))
r.shutdown()
print("Weapon appearance resolver tests passed")
-- A cold-start request survives absent inventory host and uses the native ID
-- throughout the actual assembly once the existing preview host is available.
collectgarbage=realCollect
local cold=Resolver.new()
local savedNative={hash=0x56B2B254,length=42}
local coldName="<TDBID:56B2B254:2A>"
local available=false
SSSelectionService.Get=function() return {GetItemModeController=function() return available and host or nil end} end
TweakDB.GetRecord=function(_,id) assert(id==savedNative);return {} end
probe.Arm=function(_,id) assert(id==savedNative);armed=true;return true end
menu,attached,immediateClose=true,true,true
cold.install_hooks();cold.enable(true);cold.bind_id(coldName,savedNative)
cold.request(coldName)
local before=opened
cold.tick(.25);assert(opened==before and #cold.queue==1)
available=true
cold.tick(.25);assert(opened==before+1 and controller.data.itemID==savedNative)
cold.tick(.25);cold.tick(.25)
assert(saved[savedNative] and cold.get(coldName)["custom_model\t999"]=="custom_finish")
print("Cold-start native ID preview and late host availability passed")
-- Saved recovery waits for a menu, then may use the global host if the
-- item mode controller is absent. Unrelated picker jobs must wait.
local global=Resolver.new()
local globalID={hash=21,length=42}
local globalName="savedGlobal"
local globalAvailable=false
Game.GetInkSystem=function() return {GetLayer=function(_,n)
  assert(n=="inkGameNotificationsLayer")
  return {GetGameController=function() return globalAvailable and host or nil end}
end} end
TweakDB.GetRecord=function(_,id) assert(id==globalID);return {} end
probe.Arm=function(_,id) assert(id==globalID);armed=true;return true end
menu,attached,available,immediateClose=false,true,false,true
global.install_hooks();global.enable(true);global.bind_id(globalName,globalID)
global.request("pickerOnly")
global.request(globalName) -- inspect_assembly may queue before recover_saved
global.request(globalName,true,true) -- upgrade the existing request
local oldOpened=opened
global.tick(.25);assert(opened==oldOpened and #global.queue==2)
globalAvailable=true;attached=false
global.tick(.25);assert(opened==oldOpened and #global.queue==2)
menu=true
global.tick(.25);assert(opened==oldOpened+1 and global.active.hostKind=="notification")
global.tick(15.1);assert(not armed and #global.queue==2)
global.tick(.25);assert(opened==oldOpened+1) -- wait for the scene, not a spin loop
attached=true
global.tick(.5);assert(opened==oldOpened+2 and controller.data.itemID==globalID)
global.tick(.25);global.tick(.25)
assert(saved[globalID] and #global.queue==1 and global.queue[1]=="pickerOnly" and not armed)
global.tick(.25);assert(opened==oldOpened+2)
print("Saved-only background notification, retry, and cleanup passed")

-- A saved preview canceled by menu exit must close and retry on the next
-- menu visit, never carry its assembly into gameplay.
local delayed=Resolver.new()
local delayedID={hash=22,length=42}
TweakDB.GetRecord=function(_,id) assert(id==delayedID);return {} end
probe.Arm=function(_,id) assert(id==delayedID);armed=true;return true end
menu,attached,deferInit,globalAvailable=false,true,true,true
delayed.install_hooks();delayed.enable(true);delayed.bind_id("delayed",delayedID);delayed.request("delayed",true,true)
local startOpened=opened
delayed.tick(60);assert(not delayed.active and not armed and opened==startOpened)
menu=true
delayed.tick(.25);assert(delayed.active and not delayed.active.controller)
menu=false
delayed.tick(.25);assert(not delayed.active and not armed and #delayed.queue==1)
delayed.tick(5);assert(opened==startOpened+1)
menu=true
delayed.tick(.25);assert(delayed.active and delayed.active.backgroundAttempt==1)
local inspections=0
delayed.inspectNext=function(e,v) assert(e==entity and v=="delayed");inspections=inspections+1;return true end
hooks.init(controller);assert(delayed.active.initialized and delayed.active.elapsed==0)
delayed.tick(.05);delayed.tick(.05)
assert(saved[delayedID] and not armed and not delayed.active and not delayed.blocked)
assert(inspections==1 and delayed.inspectNext==nil)
deferInit=false
print("Menu-only recovery, cancellation, retry and one-shot inspection passed")

-- Capture refusal is remembered per target component, alongside valid
-- recipes, but never changes the legacy prototype path.
local diagnostic=Resolver.new()
local diagID="diagnostic"
available=true
TweakDB.GetRecord=function(_,id) assert(id==diagID);return {} end
probe.Arm=function(_,id) assert(id==diagID);armed=true;return true end
probe.CapturePrototype=function(_,_,name) return {name=name} end
local function decal(name,hash)
  local c=comp(name,hash,"default")
  c.GetClassName=function() return "entSkinnedMeshComponent" end
  c.appearancePath={hash="123ULL"}
  return c
end
entity.GetComponents=function()return {decal("decal_good","12ULL"),decal("decal_rejected","34ULL")}end
ResRef={GetHash=function(r)return r.hash end}
state.CaptureSavedDecal=function(_,c,hash,appHash)
  assert(appHash=="123ULL")
  if c:GetName()=="decal_good" then return {meshHash=hash} end
end
state.SavedDecalRejection=function(_,c) assert(c:GetName()=="decal_rejected");return "non-default local transform" end
diagnostic.install_hooks();diagnostic.enable(true);diagnostic.enable_decal_capture(true)
diagnostic.request(diagID);diagnostic.tick(.25);diagnostic.tick(.25);diagnostic.tick(.25)
assert(diagnostic.saved_recipes(diagID).decal_good.meshHash=="12ULL")
assert(not diagnostic.saved_recipes(diagID).decal_rejected)
assert(diagnostic.decal_prototypes(diagID).decal_rejected)
assert(diagnostic.recipe_rejection(diagID,"decal_rejected")=="non-default local transform")
assert(not diagnostic.recipe_rejection(diagID,"decal_good"))
diagnostic.reset_session()
assert(not diagnostic.recipe_rejection(diagID,"decal_rejected"))
print("Per-component native rejection diagnostics and session cleanup passed")


-- Inspection is forced even when a donor map has already been saved. It
-- must not replace the map or add geometry/decal entries to gameplay caches.
local inspection = Resolver.new()
local auditKey="__audit"
local stored = saved[diagID]
local seen = 0
inspection.install_hooks(); inspection.enable(true); inspection.enable_decal_capture(true)
assert(inspection.requestInspection(auditKey,diagID,function(e,k)
  assert(e==entity and k==auditKey)
  seen=seen+1
end))
inspection.tick(.25); inspection.tick(.25); inspection.tick(.25)
assert(seen==1 and not inspection.queued[auditKey] and not armed)
assert(saved[diagID]==stored and not saved[auditKey] and not inspection.decal_prototypes(auditKey))
assert(inspection.record_id(auditKey)==auditKey)
print("Read-only preview inspection passed")
