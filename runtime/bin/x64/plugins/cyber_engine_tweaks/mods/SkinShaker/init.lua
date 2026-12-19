local MOD_NAME = "Skin Shaker"
local mod = {
  name = MOD_NAME,
  ready = false,
  version = "0.1.0-dev",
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

local utils = dofile("utils.lua")
local weaponData = dofile("weapon_data.lua")(utils)
local reader = dofile("inventory_reader.lua")(utils)
local weaponResolver = dofile("weapon_appearance_resolver.lua").new(logging)
local overlapAudit = dofile("native_overlap_audit.lua").new(weaponResolver)
mod.native_overlap_audit = overlapAudit.command
local iron = dofile("lib/ironfixer.lua")
local weaponTransmog = dofile("shaker/weapon_transmog.lua")(utils, weaponData, weaponResolver, logging, iron)
local scopeResolver = dofile("lib/scope_appearance.lua")
local scopeTransmog = dofile("shaker/scope_transmog.lua")(utils, weaponData, reader, logging,
  iron, scopeResolver, weaponTransmog.equippedIDs)
mod.ironfixer = iron
mod.ironfixer_scope = scopeResolver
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
  local sys = systems and systems:Get("SSRuntimeWeaponSystem")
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
    print("[SkinShaker] Fresh Dex probe needs its exact uint64 resource hash and mask")
    return false
  end
  local p = Game.GetPlayer()
  local systems = Game.GetScriptableSystemsContainer()
  local equipment = p and systems and systems:Get("EquipmentSystem")
  local data = equipment and equipment:GetPlayerData(p)
  local id = data and data:GetItemInEquipSlot(gamedataEquipmentArea.Weapon, slot)
  local state = systems and systems:Get("SSRuntimeWeaponSystem")
  local ts = Game.GetTransactionSystem()
  if not id or not ItemID.IsValid(id) or not state or not ts or not ts:HasItem(p, id) then
    print("[SkinShaker] Fresh Dex probe: equipped item unavailable")
    return false
  end
  local variant = state:Variant(id)
  if variant ~= TweakDBID.new("Items.SCP_Preset_Liberty_Default__dex") then
    print("[SkinShaker] Fresh Dex probe: slot has no matching saved Dex preference")
    return false
  end
  local container = Game.GetScriptableServiceContainer()
  local assembler = container and container:GetService(CName.new("SSWeaponDecalAssembler"))
  if not assembler then return false end
  -- Keep the decimal hashes lossless in LuaJIT. Do not mix with the normal
  -- decal state; the opt-in test ends at restart or explicit Clear().
  mod.weapon_decals_enable(false)
  mod.weapon_resolver_enable(false)
  local armed = assembler:ArmFreshDex(id, variant, resourceHash, chunkMask, assignResource ~= false and not cloneFresh, cloneFresh == true)
  if armed then weaponDecals.isolateProbe(id) end
  print("[SkinShaker] Fresh Dex probe armed: " .. tostring(armed))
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
    local s=Game.GetScriptableServiceContainer():GetService(CName.new("SSWeaponResolverProbe"))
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

-- CET-facing diagnostic selection surface, independent of the native palette.
local finishes = dofile("finish_api.lua")(reader, weaponData, weaponTransmog, scopeTransmog, {
  GetVariants=function(id) return SSInventoryVariants.GetVariants(id) end,
  GetVariantsById=function(id) return SSInventoryVariants.GetVariantsById(id) end,
  GetIconicVariantsById=function(id) return SSInventoryVariants.GetIconicVariantsById(id) end,
  GetIconicVariants=function(id) return SSInventoryVariants.GetIconicVariants(id) end,
  GetScopeVariants=function(id) return SSInventoryVariants.GetScopeVariants(id) end,
  ScopeCandidates=function(id) return SSInventoryVariants.ScopeCandidates(id) end,
})
mod.weapon_looks = finishes.weapon_looks
mod.weapon_skin = finishes.weapon_skin
mod.scope_looks = finishes.scope_looks
mod.scope_diagnostics = finishes.scope_diagnostics
mod.scope_skin = finishes.scope_skin

local palette = dofile("palette_bridge.lua")(reader, weaponData, weaponTransmog, scopeTransmog, utils, logging)

local settings = dofile("settings_bridge.lua")(function()
  return Game.GetScriptableServiceContainer():GetService(CName.new("SSPaletteService"))
end, logging.configure, weaponRefresh.animation)

local function guarded(label, fn, ...)
  local ok, err=pcall(fn,...)
  if not ok then logging.warn("lifecycle",label..": "..tostring(err)) end
end
registerForEvent("onInit",function()
  guarded("scope lifecycle",scopeTransmog.install_hooks)
  guarded("refresh hook",weaponRefresh.install_hooks)
  guarded("resolver hooks",weaponResolver.install_hooks)
  guarded("pipeline defaults",function()
    if mod.weapon_decals_enable(true) then mod.weapon_refresh_enable(true) end
  end)
  mod.ready=true
  guarded("palette ready",palette.ready,true)
  guarded("user settings",settings.tick,0,true)
  logging.trace("lifecycle","Skin Shaker runtime ready")
end)
registerForEvent("onUpdate",function(dt)
  if not mod.ready then return end
  guarded("user settings",settings.tick,dt)
  guarded("palette selection",palette.tick,dt)
  guarded("scope updates",scopeTransmog.tick,dt)
  guarded("resolver visibility",weaponResolver.hide_worker)
  guarded("weapon runtime",weaponTransmog.tick,dt)
  guarded("native overlap audit",overlapAudit.tick)
  guarded("decal updates",weaponDecals.tick,dt)
  guarded("refresh updates",weaponRefresh.tick,dt)
end)
registerForEvent("onShutdown",function()
  guarded("palette shutdown",palette.ready,false)
  guarded("decal cleanup",weaponDecals.clear)
  overlapAudit.command("cancel")
  guarded("resolver shutdown",weaponResolver.shutdown)
end)
return mod
