local MOD_NAME = "Weapon Skin Changer"
local mod = {
  name = MOD_NAME,
  ready = false,
  version = "1.7.10",
}

local logging = dofile("debug_logging.lua").new(function(level, message)
  if not spdlog then return false end
  local writer = (level == "warn" or level == "error") and spdlog[level] or spdlog.info
  if not writer then return false end
  writer(message)
  return true
end, "debug-settings.txt")
mod.debug_mode = logging.configure
mod.debug_status = logging.status
logging.trace("lifecycle", "loading "..MOD_NAME)

-- ============================================================
-- Module wiring. Each file is dofile()'d exactly once, here.
-- utils/localization/native_bridge are stateless-ish and just
-- return a table; weapon_data/swap_engine/inventory_ui return a
-- constructor function that takes their dependencies explicitly,
-- so nothing is duplicated and the dependency graph is explicit:
--
--   utils            (no deps)
--   localization      (no deps)
--   native_bridge     (no deps)
--   weapon_data       (utils)
--   swap_engine       (utils, weapon_data)
--   inventory_ui      (utils, weapon_data, swap_engine)
--   uninstall         (utils, weapon_data, swap_engine, inventory_ui)
-- ============================================================

local utils = dofile("utils.lua")
local localization = dofile("localization.lua")
local nativeBridge = dofile("native_bridge.lua")
localization.logger = logging
nativeBridge.logger = logging
local weaponData = dofile("weapon_data.lua")(utils, logging)
local swapEngine = dofile("swap_engine.lua")(utils, weaponData, logging)
local inventoryUI = dofile("inventory_ui.lua")(utils, weaponData, swapEngine, logging)
local scopeTransmog = dofile("scope_transmog.lua")(utils, weaponData, swapEngine, logging)
inventoryUI.scopeTransmog = scopeTransmog
local weaponResolver = dofile("weapon_appearance_resolver.lua").new(logging)
local weaponTransmog = dofile("weapon_transmog.lua")(utils, weaponData, weaponResolver, logging)
inventoryUI.weaponTransmog = weaponTransmog
mod.weapon_transmog_debug = function() return weaponTransmog.debug_drawn() end
local weaponGeometryModule = dofile("weapon_geometry.lua")
local weaponGeometry = weaponGeometryModule.new(weaponResolver, weaponTransmog, utils, logging)
weaponTransmog.geometry = weaponGeometry
mod.weapon_geometry_enable = function(value)
  if value ~= false and not weaponResolver.enable(true) then return false end
  return weaponGeometry.enable(value ~= false)
end
local weaponDecals = dofile("weapon_decals.lua").new(weaponResolver, weaponTransmog, utils, weaponGeometryModule, logging)
weaponTransmog.decals = weaponDecals
local weaponRefresh = dofile("weapon_refresh.lua").new(weaponTransmog, utils, logging)
weaponTransmog.refreshBridge = weaponRefresh
mod.weapon_refresh_enable = function(value) return weaponRefresh.enable(value == true) end
mod.weapon_refresh_animation = function(mode) return weaponRefresh.animation(mode) end
mod.weapon_decals_enable = function(value)
  if value ~= false and not mod.weapon_geometry_enable(true) then return false end
  return weaponDecals.enable(value ~= false)
end
mod.weapon_decals_test = function(apply) return weaponDecals.test(apply == true) end
mod.weapon_decals_clear = function() weaponDecals.clear() end
mod.weapon_geometry_test = function(apply) return weaponGeometry.test(apply == true) end
mod.weapon_geometry_restore = function() return weaponGeometry.restore() end
-- Console override retained for isolating resolver issues during testing.
mod.weapon_resolver_enable = function(value) return weaponResolver.enable(value ~= false) end
-- Concise persistence diagnostic, never dump component objects.
mod.weapon_saved_finish_status = function()
  local systems = Game.GetScriptableSystemsContainer()
  local sys = systems and systems:Get("SCPRuntimeWeaponSystem")
  if not sys then return "weapon save system unavailable" end
  local counts = {"saved="..tostring(sys:SavedFinishCount()), "restore="..tostring(sys:SavedRestoreCount())}
  for _,id in ipairs(weaponTransmog.equippedIDs() or {}) do
    local finish = sys:SavedFinish(id)
    if finish then
      counts[#counts+1]="item "..utils.item_instance_key(id).." | meshes="..#finish.geometry.." | decals="..#finish.decals.." | bytes="..#finish.mapBytes
    end
  end
  return table.concat(counts, "\n")
end
-- Read-only comparison of the currently held assembly and resolved target.
-- A preview fallback or a partially applied geometry swap is visible here.
mod.weapon_reconstruction_debug = function()
  local p = Game.GetPlayer()
  local w = p and p:GetWeaponRight()
  if not w or not w:IsAttached() then return "draw the intended weapon first" end
  local id = w:GetItemID()
  local variant = weaponTransmog.current(id)
  local target = weaponResolver.geometry(variant)
  if not target then return "no resolved target; select the finish first: "..tostring(variant) end
  local raw = weaponResolver.geometry_snapshot(w)
  local source = {}
  for name,e in pairs(raw) do source[name]=e end
  source = weaponDecals.filterSource(w,source)
  local plan, unmatchedSource, unmatchedTarget = weaponGeometryModule.plan(source,target)
  local recipes = weaponResolver.saved_recipes(variant) or {}
  local lines = {"variant="..tostring(variant).." | item="..utils.item_instance_key(id)..
    " | entity="..tostring(w:GetEntityID().hash)}
  local function rows(label, entries)
    local names = {}
    for name in pairs(entries) do names[#names+1]=name end
    table.sort(names)
    lines[#lines+1]=label.." ("..#names..")"
    for i=1,math.min(#names,32) do
      local name=names[i]
      local entry=entries[name]
      local status=""
      if label=="UNMATCHED TARGET" then
        local reason=weaponResolver.recipe_rejection(variant,name)
        status=" | recipe="..(recipes[name] and "captured" or (reason or "not captured"))
        if raw[name] and raw[name].hashKey==entry.hashKey then status=status.." | present on held entity" end
      end
      lines[#lines+1]=name.." | "..entry.hashKey.." | "..entry.look..status
    end
    if #names>32 then lines[#lines+1]="... "..(#names-32).." more" end
  end
  lines[#lines+1]="REPLACEMENTS ("..#plan..")"
  for i=1,math.min(#plan,32) do
    local pair=plan[i]
    lines[#lines+1]=pair.source.name.." -> "..pair.target.name
  end
  rows("UNMATCHED SOURCE",unmatchedSource)
  rows("UNMATCHED TARGET",unmatchedTarget)
  local result=table.concat(lines,"\n")
  logging.manual("diagnostic",result)
  return result
end
-- Manual cold-load proof only. No preview entity or persisted cache is used;
-- the Dex record and resource were obtained from the in-game diagnostic.
mod.weapon_fresh_dex_probe = function(slot, resourceHash, chunkMask, assignResource, cloneFresh)
  slot = slot or 0
  if type(slot) ~= "number" or slot < 0 or slot > 2 or slot % 1 ~= 0 then return false end
  if tostring(resourceHash):gsub("[Uu][Ll][Ll]$", "") ~= "10519318086033445989" or
     tostring(chunkMask):gsub("[Uu][Ll][Ll]$", "") ~= "18446744073709551615" then
    print("[SkinChangerPlus] Fresh Dex probe needs its exact uint64 resource hash and mask")
    return false
  end
  local p = Game.GetPlayer()
  local systems = Game.GetScriptableSystemsContainer()
  local equipment = p and systems and systems:Get("EquipmentSystem")
  local data = equipment and equipment:GetPlayerData(p)
  local id = data and data:GetItemInEquipSlot(gamedataEquipmentArea.Weapon, slot)
  local state = systems and systems:Get("SCPRuntimeWeaponSystem")
  local ts = Game.GetTransactionSystem()
  if not id or not ItemID.IsValid(id) or not state or not ts or not ts:HasItem(p, id) then
    print("[SkinChangerPlus] Fresh Dex probe: equipped item unavailable")
    return false
  end
  local variant = state:Variant(id)
  if variant ~= TweakDBID.new("Items.SCP_Preset_Liberty_Default__dex") then
    print("[SkinChangerPlus] Fresh Dex probe: slot has no matching saved Dex preference")
    return false
  end
  local container = Game.GetScriptableServiceContainer()
  local assembler = container and container:GetService(CName.new("SCPWeaponDecalAssembler"))
  if not assembler then return false end
  -- Keep the decimal hashes lossless in LuaJIT. Do not mix with the normal
  -- decal state; the opt-in test ends at restart or explicit Clear().
  mod.weapon_decals_enable(false)
  mod.weapon_resolver_enable(false)
  local armed = assembler:ArmFreshDex(id, variant, resourceHash, chunkMask, assignResource ~= false and not cloneFresh, cloneFresh == true)
  if armed then weaponDecals.isolateProbe(id) end
  print("[SkinChangerPlus] Fresh Dex probe armed: " .. tostring(armed))
  return armed
end
-- RTTI and load snapshots go to the mod's CET log rather than flooding the
-- overlay. These probes are read-only and can be called behind the loading screen.
local function weapon_diag_log(message)
  return logging.manual("diagnostic", message)
end
-- Explicit file sink for interactive CET console commands. Never call print
-- here: the console may have replaced print with a wrapper around this sink.
mod.debug_log = function(...)
  if not (spdlog and spdlog.info) then return false end
  local parts = {}
  for i = 1, select("#", ...) do
    parts[i] = tostring((select(i, ...)))
  end
  local ok = pcall(spdlog.info, "[Console] " .. table.concat(parts, "\t"))
  return ok
end
mod.weapon_dump_rtti = function(...)
  local names = {...}
  if #names == 0 then return false, "specify an RTTI type explicitly" end
  for _, name in ipairs(names) do
    local ok, result = pcall(function() return tostring(DumpType(name, true)) end)
    weapon_diag_log("RTTI " .. tostring(name) .. "\n" .. (ok and result or ("ERROR: " .. tostring(result))))
  end
  return true
end
-- Inspect the real target component before Clone() discards native resource
-- state. The callback is one-shot and retains no entity or component handles.
mod.weapon_decal_dump = function(mode, needle, verbose)
  needle = needle or "decal_d01_dex"
  local function inspect(entity, label)
    if not entity or not entity:IsAttached() then return false end
    local function properties(obj, class, prefix)
      local ok, dump = pcall(function() return tostring(DumpType(class, true)) end)
      if not ok then weapon_diag_log(prefix .. " RTTI unavailable: " .. tostring(dump)); return end
      local inProperties = false
      for line in dump:gmatch("[^\r\n]+") do
        if line:find("properties:", 1, true) then inProperties = true
        elseif inProperties then
          if line:match("^%s*}%s*,?%s*$") then break end
          local name, typ = line:match("^%s*([%w_]+):%s*(.-),?%s*$")
          if name then
            local read, value = pcall(function() return obj[name] end)
            weapon_diag_log(prefix .. "." .. name .. " (" .. typ .. ") = " ..
              (read and tostring(value) or ("unavailable: " .. tostring(value))))
          end
        end
      end
    end
    for _, c in ipairs(entity:GetComponents()) do
      local name = tostring(c:GetName())
      if name:find(needle, 1, true) then
        local function read(fn)
          local ok, value = pcall(fn)
          return ok and tostring(value) or "unavailable"
        end
        local summary = "Decal " .. tostring(label) .. " | appearancePath.hash=" .. read(function() return ResRef.GetHash(c.appearancePath) end) ..
          " | appearanceName=" .. read(function() return c.appearanceName end) ..
          " | mesh.hash=" .. read(function() return c.mesh.hash end) ..
          " | meshAppearance=" .. read(function() return c.meshAppearance end) ..
          " | ID=" .. read(function() return c.id end) .. " | " .. name
        weapon_diag_log(summary)
        if verbose ~= true then return true end
        weapon_diag_log("Decal inspection " .. tostring(label) .. ": " .. name)
        properties(c, "entSkinnedMeshComponent", "component")
        for _, key in ipairs({"mesh", "appearancePath", "skinning", "localTransform", "parentTransform"}) do
          local ok, v = pcall(function() return c[key] end)
          if ok and v then
            local got, class = pcall(function() return v:GetClassName() end)
            if got and class then
              local className = tostring(class):match("%[%[%s*(.-)%s*%-%-%]%]") or tostring(class)
              properties(v, className, key)
            end
            for _, field in ipairs({"hash", "bindName", "enabled", "position", "orientation", "scale", "Position", "Orientation"}) do
              local read, value = pcall(function() return v[field] end)
              if read and value ~= nil then weapon_diag_log(key .. "." .. field .. " = " .. tostring(value)) end
            end
          end
        end
        return true
      end
    end
    return false
  end
  if mode == "target" then
    weaponResolver.inspectNext = inspect
    return true
  elseif mode == "cancel" then
    weaponResolver.inspectNext = nil
    return true
  end
  local p = Game.GetPlayer()
  return inspect(p and p:GetWeaponRight(), "held")
end
-- One-shot target probe: include disabled/non-skinned meshes too, since the
-- geometry planner intentionally omits certain component classes.
mod.weapon_assembly_probe = function(mode, needle)
  needle = needle or "umbra"
  local function inspect(entity, label)
    if not entity or not entity:IsAttached() then return false end
    local function read(fn)
      local ok,value=pcall(fn)
      if not ok or value==nil then return "?" end
      local str=tostring(value)
      return str:match("%[%[%s*(.-)%s*%-%-%]%]") or str
    end
    local rows={}
    for _,c in ipairs(entity:GetComponents()) do
      local name=read(function()return c:GetName()end)
      if name:lower():find(needle:lower(),1,true) then
        local row=name.." | "..read(function()return c:GetClassName()end)..
          " | mesh="..read(function()return c.mesh.hash end)..
          " | look="..read(function()return c.meshAppearance end)..
          " | enabled="..read(function()return c:IsEnabled()end)..
          " | LOD="..read(function()return c.LODMode end)..
          " | skin="..read(function()return c.skinning.bindName end)..
          " | parent="..read(function()return c.parentTransform.bindName end)..
          " | app="..read(function()return ResRef.GetHash(c.appearancePath)end)
        rows[#rows+1]=row
      end
    end
    if #rows==0 then return false end
    table.sort(rows)
    weapon_diag_log("Assembly probe: "..tostring(label).." | "..#rows.." matching components")
    for i=1,math.min(#rows,40) do weapon_diag_log(rows[i]) end
    return true
  end
  if mode=="target" then weaponResolver.inspectNext=inspect;return true end
  if mode=="cancel" then weaponResolver.inspectNext=nil;return true end
  local p=Game.GetPlayer()
  return inspect(p and p:GetWeaponRight(),"held")
end
mod.weapon_load_diagnostics = function()
  local function check(label, fn)
    local ok, value = pcall(fn)
    weapon_diag_log(label .. ": " .. (ok and tostring(value) or ("unavailable: " .. tostring(value))))
  end
  check("player/weapon", function()
    local p=Game.GetPlayer(); local w=p and p:GetWeaponRight()
    return "player=" .. tostring(p~=nil) .. " weapon=" .. tostring(w~=nil) .. " attached=" .. tostring(w and w:IsAttached()) .. " components=" .. tostring(w and #w:GetComponents())
  end)
  check("resolver", function()
    local j=weaponResolver.active or weaponResolver.closing
    return "blocked=" .. tostring(weaponResolver.blocked) .. " queued=" .. tostring(#weaponResolver.queue) .. " job=" .. tostring(j and j.variant) .. " host=" .. tostring(j and j.hostKind) .. " initialized=" .. tostring(j and j.initialized) .. " elapsed=" .. tostring(j and j.elapsed)
  end)
  check("captured", function()
    local s=Game.GetScriptableServiceContainer():GetService(CName.new("SCPWeaponResolverProbe"))
    return s and s:Count()
  end)
  for _,name in ipairs({"inkLoadingLayer", "inkGameNotificationsLayer", "inkMenuLayer"}) do
    check(name,function()
      local ink=Game.GetInkSystem(); local l=ink and ink:GetLayer(CName.new(name)); local list={}
      if l then for _,c in ipairs(l:GetGameControllers()) do list[#list+1]=tostring(c:GetClassName()) end end
      return table.concat(list, ", ")
    end)
  end
  return true
end
mod.weapon_transmog_clear = function()
  local player = Game.GetPlayer()
  local weapon = player and player:GetWeaponRight()
  if not weapon then return false end
  return weaponTransmog.forget(weapon:GetItemID())
end
mod.scope_transmog_clear = function()
  local player = Game.GetPlayer()
  local weapon = player and player:GetWeaponRight()
  if not weapon then return false end
  return scopeTransmog.forget(weapon:GetItemID())
end
local uninstall = dofile("uninstall.lua")(utils, weaponData, swapEngine, inventoryUI, logging, weaponTransmog, scopeTransmog) -- legacy migration only
local slotLists = dofile("slot_lists.lua")
slotLists.logger = logging
local slotListsDone = false
local cetCheckedIn = false
local lookTagFallback = dofile("look_tag_fallback.lua")
lookTagFallback.logger = logging
local axlNotice = dofile("axl_notice.lua")   -- 1.7.10-test6: one in-game notice when ArchiveXL is not running
axlNotice.logger = logging
local diag = dofile("diag.lua")   -- 1.7.8.1-test2: GetMod("SkinChangerPlus").diag("label") prints what the game built for the gun in hand
diag.logger = logging
local onDemand = dofile("on_demand.lua")      -- 1.7.8-test3 looks on demand (mass-made weapon sets)
onDemand.logger = logging
local onDemandDone = false
swapEngine.onGive = onDemand.remember
-- 1.7.8-cwc-test1 PUBLIC SIGNAL (docs\PUBLIC-API.md): SCP tells other mods when it replaces a gun / part with a new item.
-- CET mods: GetMod("SkinChangerPlus").api.on_weapon_replaced(fn); redscript mods: SkinChangerPlus.Api.SCPSwapEvents.
local swapSignal = dofile("swap_signal.lua")
swapSignal.logger = logging
if swapSignal.loadError then logging.warn("api",swapSignal.loadError) end
swapEngine.signal = swapSignal
mod.api = swapSignal.public_table()
-- 1.7.10-test2 MEASURE build: 3D preview of Custom Weapon Colours presets + console probes M1-M4
-- (docs\RESEARCH-1.7.10-preview-icons.md A; console lines: docs\1.7.10-test2-console-lines.txt)
local colourPreview = dofile("colour_preview.lua")(utils, swapEngine, inventoryUI, swapSignal.cwc, logging)
inventoryUI.colourPreview = colourPreview
mod.pp = colourPreview.console

-- ============================================================
-- Native bridge wiring: a swap command from the reds popup just
-- calls into inventoryUI.swap_native(); any error is reported
-- through the same status line the ImGui overlay uses.
-- ============================================================

local function on_native_command(action, weaponKey, baseId, targetVariantId, targetSeed, fifth)
  -- UNDO SKIN / REDO SKIN in the picker
  if action == "back" or action == "forward" then
    inventoryUI.step_skin(action == "forward" and "redo" or "undo", weaponKey, baseId)
    return
  end

  -- Scope Apply goes through the runtime-only finish backend, without replacing any items.
  if action == "scope" then
    inventoryUI.swap_scope_native(weaponKey, baseId, targetVariantId, fifth)
    return
  end

  -- SCOPE / MUZZLE TIER 5 (target "up") and RESTORE SCOPE / RESTORE MUZZLE (target "down"), 1.6.0; fifth = the part
  if action == "parts" then
    inventoryUI.attachment_tier_native(weaponKey, baseId, targetVariantId, fifth)
    return
  end

  -- 1.7.9-test7 COLOURS tab APPLY: paint the gun with a Custom Weapon Colours preset (cwc_paint.lua)
  if action == "colourpreset" then
    inventoryUI.apply_colour_preset(weaponKey, baseId, targetVariantId)
    return
  end

  -- 1.7.10-test2 COLOURS tab PREVIEW (a temporary copy of the gun painted with the preset, colour_preview.lua) does not
  -- ship in 1.7.10 (test13): the picker shows the old note instead and never sends this; a stale command is ignored.
  if action == "previewcolour" then
    logging.trace("inventory", "previewcolour ignored (COLOURS 3D preview is off in this version)")
    return
  end

  -- PREVIEW in the scope picker: a temporary gun wearing the chosen scope look is made, shown, and
  -- deleted when the preview closes. The real gun is not touched.
  if action == "previewscope" then
    inventoryUI.preview_scope_native(weaponKey, baseId, targetVariantId, fifth)
    return
  end

  inventoryUI.swap_native(weaponKey, baseId, targetVariantId, targetSeed)
end

local function on_native_error(message)
  inventoryUI.set_status("error", message)
end

-- 1.7.8-test1 PICKER SAFETY NET: the second trigger (PickerSafetyNet.reds). A few times a second, ask the reds
-- side whether a picker close has been stuck for a second; it finishes the close itself if so.
local pickerGuardElapsed = 0
local function picker_guard_service()
  local ok, service = pcall(function()
    return Game.GetScriptableServiceContainer():GetService(CName.new("SCPPickerGuard"))
  end)
  if ok then
    return service
  end
  return nil
end

local function picker_guard_tick(deltaTime)
  pickerGuardElapsed = pickerGuardElapsed + (deltaTime or 0)
  if pickerGuardElapsed < 0.25 then
    return
  end
  pickerGuardElapsed = 0
  local service = picker_guard_service()
  if service then
    pcall(function() service:Tick() end)
  end
end

-- Hidden test switches for 1.7.8-test1 (CET console; docs\1.7.8-test1-console-lines.txt). Not saved: a game
-- restart turns them off.
--   GetMod("SkinChangerPlus").skip_reequip(true)      -- no re-equip after scope / attachment changes (is it needed?)
--   GetMod("SkinChangerPlus").test_picker_lock(1)     -- next picker close loses its fade-out finish (net must rescue)
--   GetMod("SkinChangerPlus").test_picker_lock(2)     -- next picker close loses its close request (net must rescue)
function mod.skip_reequip(on)
  swapEngine.skipReequip = (on == true)
  print("[SkinChangerPlus] re-equip after scope / attachment changes: " .. (swapEngine.skipReequip and "OFF (test switch)" or "on"))
end

function mod.test_picker_lock(n)
  local service = picker_guard_service()
  if not service then
    print("[SkinChangerPlus] test_picker_lock: picker guard not found")
    return
  end
  pcall(function() service:SetTestLock(tonumber(n) or 0) end)
  print("[SkinChangerPlus] test_picker_lock(" .. tostring(n) .. "): the NEXT picker close loses one step on purpose")
end

registerForEvent("onUpdate", function(deltaTime)
  -- 1.7.8-test3: remembered on-demand looks made again before any save can load (tried until the reds service answers)
  if mod.ready and not onDemandDone then
    local okOd, doneOd = pcall(onDemand.startup)
    onDemandDone = (not okOd) or doneOd == true
    if not okOd then
      logging.warn("lifecycle", "looks on demand: start-up step failed: " .. tostring(doneOd))
    end
  end
  -- once, after EVERY CET mod's onInit (Unlocked Attachments sets its lists there - see slot_lists.lua)
  if mod.ready and not slotListsDone then
    slotListsDone = true
    slotLists.mirror(utils)
  end
  -- 1.7.5-test4: tell the reds side this Lua half is running (the greyed-button note names CET when it is not);
  -- tried every frame until the service answers, then never again
  if not cetCheckedIn then
    cetCheckedIn = nativeBridge.mark_cet_running()
  end
  picker_guard_tick(deltaTime)
  local okAxl, axlErr = pcall(axlNotice.tick, deltaTime)
  if not okAxl then
    logging.warn("lifecycle", "ArchiveXL notice step failed: " .. tostring(axlErr))
  end
  nativeBridge.poll(deltaTime, on_native_command, on_native_error)
  localization.tick(deltaTime)
  inventoryUI.tick(deltaTime)
  scopeTransmog.tick(deltaTime)
  local hideOk, hideErr = pcall(weaponResolver.hide_worker)
  if not hideOk then
    logging.warn("lifecycle", "Weapon resolver visibility failed: " .. tostring(hideErr))
    weaponResolver.enable(false)
  end
  weaponTransmog.tick(deltaTime)
  local decalOK, decalError = pcall(weaponDecals.tick, deltaTime)
  if not decalOK then
    logging.warn("lifecycle", "Decal test failed: " .. tostring(decalError))
    pcall(weaponDecals.clear)
  end
  local refreshOK, refreshErr = pcall(weaponRefresh.tick, deltaTime)
  if not refreshOK then logging.warn("lifecycle", "Weapon refresh failed: " .. tostring(refreshErr)) end
  local okCp, cpErr = pcall(colourPreview.tick, deltaTime)
  if not okCp then
    logging.warn("lifecycle", "colour preview step failed: " .. tostring(cpErr))
  end
  local okUninstall, uninstallErr = pcall(uninstall.tick, deltaTime)
  if not okUninstall then
    logging.warn("lifecycle", "uninstall step failed: " .. tostring(uninstallErr))
  end
end)

registerForEvent("onShutdown", function()
  pcall(weaponDecals.clear)
  weaponResolver.shutdown()
end)

registerForEvent("onInit", function()
  local okRefresh, refreshErr = pcall(weaponRefresh.install_hooks)
  if not okRefresh then logging.warn("lifecycle", "Weapon refresh exit hook unavailable: " .. tostring(refreshErr)) end
  local okResolver, resolverErr = pcall(weaponResolver.install_hooks)
  if not okResolver then
    logging.warn("lifecycle", "Weapon resolver hooks unavailable: " .. tostring(resolverErr))
  end
  -- Enable the complete runtime finish pipeline after its hooks are registered.
  -- The console switches remain available to isolate cold-load/assembly issues.
  local okDefaults, defaults = pcall(mod.weapon_decals_enable, true)
  if okDefaults and defaults then
    mod.weapon_refresh_enable(true)
    logging.trace("lifecycle", "Weapon decals and automatic refresh enabled (instant draw)")
  else
    logging.warn("lifecycle", "Weapon finish defaults unavailable: " .. tostring(defaults))
  end
  localization.reset_sync_state()
  localization.sync()
  nativeBridge.set_active(false)
  -- 1.7.2: katana looks stay visible without ArchiveXL; 1.7.10-test6: and the player is told once, in game
  local okFb, axlFine = pcall(lookTagFallback.apply)
  if okFb and axlFine == false then
    axlNotice.arm()
  end
  -- 1.7.9-test9: CWC's own model name for the COLOURS tab (cwc_paint.lua, SCPCwcBridge in ColourPresets.reds)
  if swapSignal.register_cwc_overrides then pcall(swapSignal.register_cwc_overrides) end
  local okIcon, iconErr = pcall(scopeTransmog.install_icon_hook)
  if not okIcon then
    logging.warn("lifecycle", "Scope transmog icon hook unavailable: " .. tostring(iconErr))
  end
  local okWeaponIcon, weaponIconErr = pcall(weaponTransmog.install_icon_hook)
  if not okWeaponIcon then
    logging.warn("lifecycle", "Weapon transmog icon hook unavailable: " .. tostring(weaponIconErr))
  end
  mod.ready = true
  inventoryUI.set_status("info", "Weapon Skin Changer ready.")
end)

mod.diag = function(label) diag.run(label) end

-- 1.7.10-test6: show the "ArchiveXL isn't running" notice once, even with a working ArchiveXL (CET console test;
-- docs.7.10-test6-console-lines.txt):  GetMod("SkinChangerPlus").test_axl_notice()
mod.test_axl_notice = function() axlNotice.force() end

-- 1.7.10-test7 TIER GUARD console lines (Nexus bug 1184944; docs/1.7.10-test7-tier-guard-tests.txt). The gun in V's hands:
--   GetMod("SkinChangerPlus").tier_show()       its tier values and whether the guard knows it
--   GetMod("SkinChangerPlus").tier_drop()       knocks its tier down 2 steps the way the game's stash fixer does (test only)
--   GetMod("SkinChangerPlus").tier_guard()      checks all of V's guns now (the same check that runs after a load)
--   GetMod("SkinChangerPlus").tier_nocount()    (test8, test only) upgrade count 0, tier kept - the state the game re-tiers on pick-up
local function scp_tier_gun()
  local player = Game.GetPlayer()
  if not player then return nil end
  local ok, item = pcall(function()
    return Game.GetTransactionSystem():GetItemInSlot(player, TweakDBID.new("AttachmentSlots.WeaponRight"))
  end)
  if not ok or not item then
    print("[SkinChangerPlus] tier: draw the gun first")
    return nil
  end
  return item:GetItemID(), Game.GetTransactionSystem():GetItemData(player, item:GetItemID())
end
local function scp_tier_line(id, data)
  local ss = Game.GetStatsSystem()
  local sid = data:GetStatsObjectID()
  local guard = Game.GetScriptableSystemsContainer():Get("SCPExtrasSystem")
  return tostring(utils.base_id_from_item_id(id)) .. ": Quality " .. tostring(ss:GetStatValue(sid, "Quality"))
    .. ", plus " .. tostring(ss:GetStatValue(sid, "IsItemPlus"))
    .. ", upgrades " .. tostring(ss:GetStatValue(sid, "WasItemUpgraded"))
    .. ", ScalingBlocked " .. tostring(ss:GetStatValue(sid, "ScalingBlocked"))
    .. ", guarded " .. tostring(guard and guard:IsTierTracked(id))
end
mod.tier_show = function()
  local id, data = scp_tier_gun()
  if id and data then print("[SkinChangerPlus] tier " .. scp_tier_line(id, data)) end
end
mod.tier_drop = function()
  local id, data = scp_tier_gun()
  if not (id and data) then return end
  local ss = Game.GetStatsSystem()
  local mod2 = Game["gameRPGManager::CreateStatModifier;gamedataStatTypegameStatModifierTypeFloat"]("Quality", "Additive", -1.0)
  ss:AddSavedModifier(data:GetStatsObjectID(), mod2)
  print("[SkinChangerPlus] tier TEST DROP (Quality -1 = 2 tier steps) -> " .. scp_tier_line(id, data))
end
-- 1.7.10-test8 TEST ONLY: upgrade count to 0 while the tier stays as it is (Quality / plus pinned again) - an iconic in
-- the state the game's pick-up fixer re-tiers. The next look applied must keep the tier.
mod.tier_nocount = function()
  local id, data = scp_tier_gun()
  if not (id and data) then return end
  local ss = Game.GetStatsSystem()
  local sid = data:GetStatsObjectID()
  local q = ss:GetStatValue(sid, "Quality")
  local p = ss:GetStatValue(sid, "IsItemPlus")
  local function pin(stat, value)
    ss:RemoveAllModifiers(sid, stat, true)
    ss:AddSavedModifier(sid, Game["gameRPGManager::CreateStatModifier;gamedataStatTypegameStatModifierTypeFloat"](stat, "Additive", value))
    local now = ss:GetStatValue(sid, stat)
    if math.abs(now - value) > 0.001 then
      ss:AddSavedModifier(sid, Game["gameRPGManager::CreateStatModifier;gamedataStatTypegameStatModifierTypeFloat"](stat, "Additive", value - now))
    end
  end
  pin("WasItemUpgraded", 0.0)
  pin("Quality", q)
  pin("IsItemPlus", p)
  print("[SkinChangerPlus] tier TEST: upgrade count 0, tier kept -> " .. scp_tier_line(id, data))
end
mod.tier_guard = function()
  local guard = Game.GetScriptableSystemsContainer():Get("SCPExtrasSystem")
  if not guard then print("[SkinChangerPlus] tier guard: system not found") return end
  print("[SkinChangerPlus] tier guard: " .. tostring(guard:GuardNow()) .. " gun(s) put back (details: r6/storages/shared/SkinChangerPlus.extras.txt)")
end

-- 1.7.10-test9 (Alfabarh, 9 Dec - PreemWeaponsmith copies our look records as <record>_PreemTech etc.). TEST ONLY:
--   GetMod("SkinChangerPlus").copies_count()   how many other-mod copies of our look records the picker leaves out
--   GetMod("SkinChangerPlus").copies_test()    makes two such copies the way Preem does (this session only), then counts again
local function scp_copies_count(label)
  local ok, n = pcall(function()
    local cache = Game.GetScriptableServiceContainer():GetService("SCPVariantCache")
    if label == "test" then cache:ForgetLooks() end
    return cache:CopiesSkipped()
  end)
  if ok then
    print("[SkinChangerPlus] copies left out of the picker: " .. tostring(n))
  else
    print("[SkinChangerPlus] copies: could not read (" .. tostring(n) .. ")")
  end
end
mod.copies_count = function() scp_copies_count("count") end
mod.copies_test = function()
  local made = 0
  local pairs_ = {
    { "Items.SCP_Preset_Nue_Pimp__pimp2_PreemTech", "Items.SCP_Preset_Nue_Pimp__pimp2" },
    { "Items.SCPI_Preset_Overture_Kerry__military1_PreemSmart", "Items.SCPI_Preset_Overture_Kerry__military1" },
  }
  for _, p in ipairs(pairs_) do
    if TweakDB:GetRecord(p[1]) == nil and TweakDB:GetRecord(p[2]) ~= nil then
      if TweakDB:CloneRecord(p[1], p[2]) then made = made + 1 end
    end
  end
  print("[SkinChangerPlus] copies TEST: made " .. made .. " copy record(s) like PreemWeaponsmith's")
  scp_copies_count("test")
end

-- 1.7.9-test12 PREPARE TO UNINSTALL from the CET console (no Mod Settings needed; typing it is the confirmation):
--   GetMod("SkinChangerPlus").prepare_uninstall()
mod.migrate_legacy = function() uninstall.from_console() end
mod.prepare_uninstall = mod.migrate_legacy -- compatibility alias, now requests migration confirmation

return mod



