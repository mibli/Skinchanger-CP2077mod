-- ============================================================
-- Custom Weapon Colours (CWC, Nexus 37915) paint follows the gun through every SCP swap (1.7.9-test6, 21 Nov 2026).
--
-- Why: CWC keeps a gun's paint in save-backed stores keyed by the gun's ItemID (CWC 0.1.107):
--   WFCWeaponStore      body colours / materials / tuning        Read(item) / Write(item, ...) / Remove(item)
--   WFCScopeStore       scope, power module and magazine paint,  Read(item, model) / Write(item, model, ...) /
--                       keyed by the GUN's ItemID + part model    Remove(item, model), StyleSelected / SetStyleSelected
--   AchillesFinishStore the chosen style ("finish") per gun      Finish(item) / Set(item, finish)
--   WFCDecalStore       decals per gun                           ReadIds(item) / WriteIds(item, ids)
--                       (CWC 1.0.11: defined in r6\scripts\WFCDecalInspector\Persistence.reds, same names; old saves
--                       migrate on the first ReadIds. WFCWeaponStore also keeps a sight-lights mode per gun - moved too.)
-- Every SCP swap (look, Krausser add/remove, restore, undo/redo, uninstall) makes a NEW ItemID, so the paint stayed
-- with the old ID and the new gun came out plain. Embattledraven gave written OK (Nexus PM, 21 Nov 2026) for SCP to
-- move the rows itself: Read(old) -> Write(new) -> Remove(old), through CWC's own public functions.
--
-- Rules:
--   - Only CWC's public functions are called; its rows are moved, never edited.
--   - CWC is looked up by name at run time (CET resolves the classes dynamically) - no compile dependency. No CWC
--     installed = this does nothing and says nothing. Every step is wrapped: it can never fail a swap.
--   - The new row is written and read back BEFORE the old one is removed, so a failed write never loses paint.
--   - Undo / redo are swaps too, so the paint moves back and forth with the gun.
--   - After a move CWC is asked to repaint (AchillesFinishPrototype.Refresh - the same call CWC makes itself when a
--     gun spawns or an attachment changes), so the gun in hand and the inventory preview show it straight away.
--   - One line per move in r6\storages\shared\SkinChangerPlus.api.txt.
-- ============================================================

local Paint = {}

local function name_of(cname)
  local ok, s = pcall(function() return Game.NameToString(cname) end)
  if ok and s then return tostring(s) end
  return tostring(cname)
end

local function key(itemID)
  local ok, k = pcall(function() return tostring(ItemID.GetCombinedHash(itemID)) end)
  return ok and (string.gsub(k or "", "[Uu][Ll][Ll]$", "")) or "?"
end

local function log(text)
  pcall(function() SCPApiLog.Line(text) end)
  print("[SkinChangerPlus] " .. text)
end

-- CWC's class tables, or nil when CWC is not installed.
-- 1.7.9-test8: test7 looked the classes up as _G[name] - in CET a mod's script runs in its own environment, where a
-- game class is found by its BARE name (as CWC's own init.lua does: WFCScopeStore.Get(player)) but _G[name] is nil.
-- So every check said "no CWC" and nothing ran (Gary's test7: "Custom Weapon Colours is not available" on APPLY, no
-- "CWC" line in api.txt). Each class is now read by its bare name.
local CLASSES = {
  WFCWeaponStore = function() return WFCWeaponStore end,
  WFCScopeStore = function() return WFCScopeStore end,
  AchillesFinishPrototype = function() return AchillesFinishPrototype end,
  WFCPrototype = function() return WFCPrototype end,
  WFCPresets = function() return WFCPresets end,
  WFCPresetAttachment = function() return WFCPresetAttachment end,
  WFCBatchSupport = function() return WFCBatchSupport end,
  WFCAssets = function() return WFCAssets end,
  WFCDecalStore = function() return WFCDecalStore end,
  WFCDecalPersistence = function() return WFCDecalPersistence end,
}

local function cwc_class(name)
  local get = CLASSES[name]
  if not get then return nil end
  local ok, cls = pcall(get)
  if ok and cls ~= nil then return cls end
  return nil
end

-- Silence must never hide a failure: when a needed class is missing, say so ONCE per session (api.txt + CET log).
local missingLogged = false
local function needed_missing()
  local missing = {}
  for _, n in ipairs({ "WFCWeaponStore", "WFCScopeStore", "AchillesFinishPrototype" }) do
    if not cwc_class(n) then table.insert(missing, n) end
  end
  return missing
end

function Paint.installed()
  local missing = needed_missing()
  if #missing == 0 then return true end
  if not missingLogged then
    missingLogged = true
    pcall(function() SCPApiLog.Line("CWC not found: " .. table.concat(missing, ", ") .. " missing (Custom Weapon Colours"
      .. " not installed, or its scripts did not compile) - its paint is left alone") end)
    print("[SkinChangerPlus] CWC not found: " .. table.concat(missing, ", ") .. " missing")
  end
  return false
end

local function system(name)
  local ok, sys = pcall(function() return Game.GetScriptableSystemsContainer():Get(CName.new(name)) end)
  if ok and sys then return sys end
  return nil
end

-- ---- the four stores ----

-- 1.7.10-test3: CWC 1.0.11 keeps a per-gun "sight lights" mode next to the body row (WFCWeaponStore
-- SightLightsMode115 / SetSightLightsMode115, Militech Ticon). Its Remove(item) erases that mode, so a row move
-- without it lost the mode. Older CWC has no such method: the pcall answers nil and nothing happens.
local function sight_lights_of(store, item)
  local ok, mode = pcall(function() return store:SightLightsMode115(item) end)
  if ok and type(mode) == "number" then return mode end
  return nil
end

local function set_sight_lights(store, item, mode)
  if mode == nil then return false end
  local ok = pcall(function() store:SetSightLightsMode115(item, mode) end)
  return ok
end

local function move_weapon_row(player, oldID, newID)
  local store = nil
  pcall(function() store = WFCWeaponStore.Get(player) end)
  if not store then return 0 end
  local lights = sight_lights_of(store, oldID)
  if lights and lights > 0 then set_sight_lights(store, newID, lights) end
  local rec = store:Read(oldID)
  if not rec then return 0 end
  store:Write(newID, rec.model, rec.style, rec.colors, rec.flags, rec.name, rec.surface, rec.groupSurfaces, rec.tuning)
  if not store:Read(newID) then
    log("CWC paint: weapon row of " .. key(oldID) .. " could not be written to " .. key(newID) .. " - left where it was")
    return 0
  end
  store:Remove(oldID)
  if lights and lights > 0 then set_sight_lights(store, newID, lights) end   -- Remove(old) never touches new; kept explicit
  return 1
end

-- The part models CWC saved for the old gun. First its own row list (exact); if that cannot be read, the models of
-- the parts the NEW gun now wears (the swap moved them over, so they are the same parts).
local function scope_models(player, store, oldID, newID)
  local models = {}
  local seen = {}
  local function add(m)
    local s = name_of(m)
    if s ~= "" and s ~= "None" and not seen[s] then
      seen[s] = true
      table.insert(models, m)
    end
  end
  local okRows = pcall(function()
    local items = store.items
    local names = store.models
    if type(items) ~= "table" or type(names) ~= "table" then error("no rows") end
    local oldKey = key(oldID)
    for i, item in ipairs(items) do
      if key(item) == oldKey and names[i] ~= nil then add(names[i]) end
    end
  end)
  if not okRows or #models == 0 then
    for target = 1, 3 do
      pcall(function() add(WFCBatchSupport.Model(player, newID, target)) end)
      pcall(function() add(WFCBatchSupport.Model(player, oldID, target)) end)
    end
  end
  return models
end

local function move_scope_rows(player, oldID, newID)
  local store = nil
  local moved = 0
  pcall(function() store = WFCScopeStore.Get(player) end)
  if not store then return 0 end
  for _, model in ipairs(scope_models(player, store, oldID, newID)) do
    pcall(function()
      local rec = store:Read(oldID, model)
      if not rec then return end
      local selected = false
      pcall(function() selected = store:StyleSelected(oldID, model) end)
      store:Write(newID, model, rec.style, rec.colors, rec.flags, rec.name, rec.surface, rec.groupSurfaces, rec.tuning)
      if not store:Read(newID, model) then
        log("CWC paint: " .. name_of(model) .. " row of " .. key(oldID) .. " could not be written to " .. key(newID))
        return
      end
      pcall(function() store:SetStyleSelected(newID, model, selected) end)
      store:Remove(oldID, model)
      moved = moved + 1
    end)
  end
  return moved
end

local function move_finish(oldID, newID)
  local store = system("AchillesFinishStore")
  if not store then return 0 end
  local finish = store:Finish(oldID)
  if finish == nil or name_of(finish) == "Original" or name_of(finish) == "" then return 0 end
  store:Set(newID, finish)
  if name_of(store:Finish(newID)) ~= name_of(finish) then return 0 end
  store:Set(oldID, CName.new("Original"))
  return 1
end

local function move_decals(player, oldID, newID)
  if not cwc_class("WFCDecalStore") then return 0 end
  local store = nil
  pcall(function() store = WFCDecalStore.Get(player) end)
  if not store then return 0 end
  local ids = store:ReadIds(oldID)
  if type(ids) ~= "table" or #ids == 0 then return 0 end
  if not store:WriteIds(newID, ids) then return 0 end
  store:WriteIds(oldID, {})
  return 1
end

-- Ask CWC to paint every gun it knows again (gun in hand, inventory / photo previews). Settles over ~2 s on its own.
local function repaint(player, why)
  local ok = pcall(function() AchillesFinishPrototype.ForPlayer(player):Refresh(why) end)
  return ok
end

-- ---- called from swap_signal.lua, at the single point every swap reports from ----

-- A gun was replaced by a new item (look / krausser / restore / undo / redo / uninstall).
function Paint.weapon_replaced(oldID, newID, reason)
  Paint.cleared = false
  if not Paint.installed() then return end
  local player = Game.GetPlayer()
  if not player or oldID == nil or newID == nil then return end
  local weaponRows, scopeRows, finishRows, decalRows = 0, 0, 0, 0
  local ok, err = pcall(function()
    weaponRows = move_weapon_row(player, oldID, newID)
    scopeRows = move_scope_rows(player, oldID, newID)
    finishRows = move_finish(oldID, newID)
    decalRows = move_decals(player, oldID, newID)
  end)
  if not ok then
    log("CWC paint move " .. key(oldID) .. " -> " .. key(newID) .. " stopped: " .. tostring(err)
      .. " (weapon rows " .. weaponRows .. ", scope rows " .. scopeRows .. ")")
  end
  if weaponRows + scopeRows + finishRows + decalRows == 0 then
    if ok then
      log("CWC paint: nothing saved on " .. key(oldID) .. " (" .. tostring(reason or "swap") .. ")")
    end
    return
  end
  -- 1.7.9-test9 (Gary, test8: with a gold preset on, picking one of OUR looks showed it for a second, then CWC painted
  -- gold over it again; RESTORE DEFAULT stayed gold too). Picking one of our looks (GAME tab) or RESTORE DEFAULT =
  -- "I want this skin": the body paint, style and decals are taken OFF the new gun (CWC's own Request "Original",
  -- which restores and clears its saved colours, and an empty decal list). Scope rows stay (a scope look clears
  -- its own, part_replaced). inventory_ui.lua took a snapshot of the paint before the swap and keeps it with the
  -- UNDO SKIN step, so UNDO puts the gold back. Krausser, tiers, undo/redo keep moving the paint (look unchanged).
  local r = tostring(reason or "swap")
  local partsCleared = 0
  if (r == "look" or r == "restore") and (weaponRows + scopeRows + finishRows + decalRows) > 0 then
    local okClear, clearErr = pcall(function()
      if weaponRows + finishRows > 0 then
        AchillesFinishPrototype.ForPlayer(player):Request(newID, CName.new("Original"))
      end
      if decalRows > 0 and cwc_class("WFCDecalPersistence") then
        WFCDecalPersistence.Select(player, newID, {})
      end
      -- 1.7.9-test10 (Gary, test9: "the scope stays gold"): the whole gun goes back to our look - scope / power module /
      -- magazine paint too. Their rows are in the same UNDO snapshot (inventory_ui.lua), so UNDO brings them back.
      if scopeRows > 0 then
        local store = WFCScopeStore.Get(player)
        for target = 1, 3 do
          local model = WFCBatchSupport.Model(player, newID, target)
          if name_of(model) ~= "" and store:Read(newID, model) then
            local state = WFCPrototype.ForAttachment(player, newID, target)
            if state then
              pcall(function() state:Restore() end)
              state:ClearSaved()
              pcall(function() store:SetStyleSelected(newID, model, false) end)
              partsCleared = partsCleared + 1
            end
          end
        end
      end
    end)
    Paint.cleared = okClear
    repaint(player, "Skin Changer Plus " .. r)
    log("CWC paint cleared for our look " .. key(newID) .. " (" .. r .. ", was weapon rows " .. weaponRows .. ", style "
      .. finishRows .. ", decals " .. decalRows .. "; part rows cleared " .. partsCleared .. " of " .. scopeRows .. "; backup kept for UNDO SKIN)"
      .. (okClear and "" or (" - clear FAILED: " .. tostring(clearErr))))
    return
  end
  local repainted = repaint(player, "Skin Changer Plus " .. tostring(reason or "swap"))
  log("CWC paint moved " .. key(oldID) .. "->" .. key(newID) .. " (weapon rows " .. weaponRows .. ", scope rows "
    .. scopeRows .. ", style " .. finishRows .. ", decals " .. decalRows .. ", " .. tostring(reason or "swap")
    .. (repainted and ", repaint asked" or ", repaint call failed") .. ")")
end

-- A part on a gun was replaced (scope look, tier 5). CWC files part paint under the GUN's ItemID + part model, and
-- our scope looks keep the scope's model, so nothing moves - the new scope only needs painting.
function Paint.part_replaced(weaponID, oldID, newID, slot, reason)
  if not Paint.installed() then return end
  local player = Game.GetPlayer()
  if not player or weaponID == nil then return end
  local rows = 0
  local cleared = 0
  pcall(function()
    local store = WFCScopeStore.Get(player)
    for target = 1, 3 do
      local model = WFCBatchSupport.Model(player, weaponID, target)
      if name_of(model) ~= "" and store:Read(weaponID, model) then
        -- 1.7.9-test8 (Gary's A4): picking one of OUR scope looks means "show that look". CWC files scope paint under
        -- the gun + scope model, which our scope looks keep, so its paint would be put straight back over the new
        -- look on the next repaint. The chosen look wins: CWC's paint on THAT scope is cleared (its own Restore +
        -- ClearSaved). Re-applying a CWC preset that carries scope paint puts it back.
        if target == 1 and tostring(reason or "") == "scope_look" then
          local state = WFCPrototype.ForAttachment(player, weaponID, 1)
          if state then
            pcall(function() state:Restore() end)
            state:ClearSaved()
            pcall(function() store:SetStyleSelected(weaponID, model, false) end)
            cleared = cleared + 1
          end
        else
          rows = rows + 1
        end
      end
    end
  end)
  if rows + cleared == 0 then return end
  local repainted = repaint(player, "Skin Changer Plus " .. tostring(reason or "part"))
  log("CWC part paint on " .. key(weaponID) .. " (" .. tostring(slot) .. ", " .. tostring(reason) .. "): kept " .. rows
    .. ", scope paint cleared for the chosen scope look " .. cleared .. (repainted and ", repaint asked" or ", repaint call failed"))
end

-- 1.7.9-test9: the COLOURS tab asks CWC's own model name through SCPCwcBridge.Model (ColourPresets.reds); its body is
-- filled in here (called from init.lua onInit), with CWC's WFCModelResolver.Model - the name CWC files presets under
-- and the one WFCPrototype.ForItem (APPLY, paint move) uses. Katana presets are "w_katana_common", not the item name.
function Paint.register_overrides()
  local ok, err = pcall(function()
    Override("SCPCwcBridge", "Model", function(self, itemID)
      local answer = ""
      pcall(function()
        local resolver = WFCModelResolver
        local player = Game.GetPlayer()
        if resolver and player then
          local data = Game.GetTransactionSystem():GetItemData(player, itemID)
          if data then answer = name_of(resolver.Model(data)) end
        end
      end)
      if answer == "None" then answer = "" end
      return answer
    end)
  end)
  if not ok then
    print("[SkinChangerPlus] CWC model bridge not set up: " .. tostring(err))
  end
end

-- ============================================================
-- 1.7.9-test7: APPLY a CWC preset from our COLOURS tab, and put the old paint back with UNDO SKIN.
--
-- Same steps, in the same order, as CWC's own editor when you click a preset there (Inventory.reds ApplyPreset,
-- CWC 0.1.107), all through CWC's public functions:
--   AchillesFinishPrototype.Request(item, style)   pick the preset's base style (CWC's own "Change style")
--   WFCPrototype.ForItem(...).Configure(...)       colours + which groups the preset sets (saves the body row)
--   SetSurfaces / SetTuning                        materials (incl. gold ids) and tuning
--   WFCPresetAttachment.Apply(storage, ..., 1..3)  scope / power module / magazine paint the preset carries
--   WFCDecalPersistence.Select(...)                the preset's decals
--   SetPresetName + Refresh                        name shown in CWC, then repaint
-- The preset is read with CWC's own WFCPresets (its CET half reads presets.json). Only a preset saved for this gun's
-- model is applied (as CWC itself checks). Before applying, the gun's current paint is copied (snapshot) so UNDO SKIN
-- can write it back the same way.
-- ============================================================

local applyMissingLogged = false
local function apply_available()
  if not Paint.installed() then return false end
  local missing = {}
  for _, n in ipairs({ "WFCPresets", "WFCPrototype", "WFCPresetAttachment", "WFCAssets", "WFCBatchSupport" }) do
    if not cwc_class(n) then table.insert(missing, n) end
  end
  if #missing > 0 and not applyMissingLogged then
    applyMissingLogged = true
    log("CWC found, but its preset functions are missing: " .. table.concat(missing, ", ") .. " - APPLY is off")
  end
  return #missing == 0
end
Paint.apply_available = apply_available

local function rgb_of(colors)
  local out = {}
  for _, c in ipairs(colors or {}) do
    table.insert(out, c.Red)
    table.insert(out, c.Green)
    table.insert(out, c.Blue)
  end
  return out
end

local function hdr_of(values)
  local out = {}
  local i = 1
  while values[i + 2] ~= nil do
    table.insert(out, HDRColor.new({ Red = values[i], Green = values[i + 1], Blue = values[i + 2], Alpha = 1.0 }))
    i = i + 3
  end
  return out
end

local function copy_list(list)
  local out = {}
  for _, v in ipairs(list or {}) do table.insert(out, v) end
  return out
end

local function copy_row(rec)
  if not rec then return nil end
  return {
    style = name_of(rec.style),
    colors = rgb_of(rec.colors),
    flags = copy_list(rec.flags),
    surfaces = copy_list(rec.groupSurfaces),
    tuning = copy_list(rec.tuning),
    name = tostring(rec.name or ""),
  }
end

local function finish_of(player, item)
  local ok, f = pcall(function() return AchillesFinishPrototype.ForPlayer(player):Finish(item) end)
  return ok and name_of(f) or "Original"
end

-- The gun's paint as it is now (all four stores), as plain values - not tied to the ItemID.
function Paint.snapshot(item)
  local player = Game.GetPlayer()
  local snap = { finish = "Original", parts = {} }
  if not player or not apply_available() then return nil end
  snap.finish = finish_of(player, item)
  pcall(function() snap.weapon = copy_row(WFCWeaponStore.Get(player):Read(item)) end)
  pcall(function() snap.sightLights = sight_lights_of(WFCWeaponStore.Get(player), item) end)   -- CWC 1.0.11+, else nil
  pcall(function()
    local store = WFCScopeStore.Get(player)
    for target = 1, 3 do
      local model = WFCBatchSupport.Model(player, item, target)
      if name_of(model) ~= "" then
        local entry = { target = target, model = name_of(model), selected = false }
        entry.row = copy_row(store:Read(item, model))
        pcall(function() entry.selected = store:StyleSelected(item, model) end)
        table.insert(snap.parts, entry)
      end
    end
  end)
  pcall(function()
    if cwc_class("WFCDecalStore") then snap.decals = copy_list(WFCDecalStore.Get(player):ReadIds(item)) end
  end)
  return snap
end

local function count_rows(snap)
  local n = 0
  if snap and snap.weapon then n = n + 1 end
  for _, p in ipairs(snap and snap.parts or {}) do if p.row then n = n + 1 end end
  return n
end

-- Pick the style the way CWC's editor does: only when it differs (or the editor never committed one).
local function select_style(player, item, style)
  local ach = AchillesFinishPrototype.ForPlayer(player)
  local state = WFCPrototype.ForItem(player, item)
  local native = false
  pcall(function() native = state and state:IsNativeSession() end)
  if native or finish_of(player, item) ~= style then
    ach:Request(item, CName.new(style))
  end
  return WFCPrototype.ForItem(player, item)
end

-- Write a snapshot back onto the gun (UNDO / REDO of a preset). Returns ok, note.
function Paint.restore(item, snap, why)
  local player = Game.GetPlayer()
  if not player or not apply_available() or not snap then return false, "Custom Weapon Colours is not available." end
  local ok, err = pcall(function()
    if snap.weapon then
      local state = select_style(player, item, snap.weapon.style)
      if not state or not state:Configure(item, CName.new(snap.weapon.style), hdr_of(snap.weapon.colors), snap.weapon.flags) then
        error("CWC refused the colours (its previous weapon restore is not finished)")
      end
      state:SetSurfaces(snap.weapon.surfaces)
      state:SetTuning(snap.weapon.tuning)
      state:SetPresetName(snap.weapon.name)
    else
      -- no body paint before: back to CWC's plain finish (its Request override clears the saved colours itself)
      AchillesFinishPrototype.ForPlayer(player):Request(item, CName.new(snap.finish ~= "" and snap.finish or "Original"))
    end
    local store = WFCScopeStore.Get(player)
    for _, p in ipairs(snap.parts or {}) do
      local model = CName.new(p.model)
      if name_of(WFCBatchSupport.Model(player, item, p.target)) == p.model then
        local state = WFCPrototype.ForAttachment(player, item, p.target)
        if p.row and state then
          if state:Configure(item, CName.new(p.row.style), hdr_of(p.row.colors), p.row.flags) then
            state:SetSurfaces(p.row.surfaces)
            state:SetTuning(p.row.tuning)
          end
          store:SetStyleSelected(item, model, p.selected == true)
        elseif store:Read(item, model) and state then
          state:Restore()
          state:ClearSaved()
          store:SetStyleSelected(item, model, false)
        end
      end
    end
    if snap.decals and cwc_class("WFCDecalPersistence") then
      WFCDecalPersistence.Select(player, item, snap.decals)
    end
    if snap.sightLights ~= nil then
      pcall(function() set_sight_lights(WFCWeaponStore.Get(player), item, snap.sightLights) end)
    end
  end)
  repaint(player, "Skin Changer Plus " .. tostring(why or "undo"))
  if not ok then
    log("CWC paint " .. tostring(why or "undo") .. " on " .. key(item) .. " stopped: " .. tostring(err))
    return false, tostring(err)
  end
  log("CWC paint " .. tostring(why or "undo") .. " -> " .. key(item) .. " (weapon rows " .. (snap.weapon and 1 or 0)
    .. ", part rows " .. (count_rows(snap) - (snap.weapon and 1 or 0)) .. ", style " .. tostring(snap.finish) .. ")")
  return true, ""
end

-- APPLY from the COLOURS tab. Returns ok, message, snapshot of the paint before (for UNDO SKIN).
function Paint.apply_preset(item, presetName)
  local player = Game.GetPlayer()
  if not player or not apply_available() then return false, "Custom Weapon Colours is not available.", nil end
  local before = Paint.snapshot(item)
  local storage = nil
  local note = ""
  local parts = 0
  local decalCount = -1
  local ok, err = pcall(function()
    storage = NewObject("WFCPresets")
    local state = WFCPrototype.ForItem(player, item)
    if not state then error("this gun has no Custom Weapon Colours model") end
    local model = state:Model()
    local count = WFCAssets.Count(model)
    local values = storage:Load(presetName) or {}
    local flags = storage:LoadFlags(presetName) or {}
    local style = tostring(storage:LoadStyle(presetName) or "")
    if tostring(storage:LoadModel(presetName) or "") ~= name_of(model) or #values ~= count * 3 then
      error("the preset was saved for another gun model (" .. tostring(storage:LoadModel(presetName)) .. ", this gun "
        .. name_of(model) .. ")")
    end
    if not WFCAssets.Supported(CName.new(style), model) or #flags ~= count then
      error("CWC does not support the preset's style " .. style .. " on this gun")
    end
    state = select_style(player, item, style)
    if not state or not state:Configure(item, CName.new(style), hdr_of(values), flags) then
      error("CWC refused the colours (its previous weapon restore is not finished)")
    end
    state:SetSurfaces(storage:LoadSurfaces(presetName))
    state:SetTuning(storage:LoadTuning(presetName))
    for target = 1, 3 do
      local okPart, applied = pcall(function() return WFCPresetAttachment.Apply(storage, presetName, player, item, target) end)
      if not okPart or applied == false then
        note = " (an attachment kept its old colours)"
      elseif tostring(storage:LoadAttachmentModel(presetName, target) or "") ~= "" then
        parts = parts + 1
      end
    end
    if cwc_class("WFCDecalPersistence") then
      pcall(function()
        local decals = storage:LoadDecals(presetName) or {}
        WFCDecalPersistence.Select(player, item, decals)
        decalCount = #decals
      end)
    end
    -- CWC 1.0.11+: the preset's sight lights mode (Ticon). Older CWC has no LoadSightLightsMode115: skipped.
    pcall(function()
      local mode = storage:LoadSightLightsMode115(presetName)
      if type(mode) == "number" and mode > 0 then set_sight_lights(WFCWeaponStore.Get(player), item, mode) end
    end)
    state:SetPresetName(presetName)
  end)
  repaint(player, "Skin Changer Plus preset")
  if not ok then
    log("CWC preset " .. tostring(presetName) .. " NOT applied to " .. key(item) .. ": " .. tostring(err))
    -- put back whatever a half-finished apply changed
    if before then pcall(Paint.restore, item, before, "preset rollback") end
    return false, "Could not apply the colour preset: " .. tostring(err), nil
  end
  log("CWC preset applied " .. tostring(presetName) .. " -> " .. key(item) .. " (weapon rows 1, part rows " .. parts
    .. ", decals " .. tostring(decalCount) .. ", backup kept: " .. count_rows(before) .. " rows, style " .. tostring(before and before.finish) .. ")" .. note)
  return true, "Colour preset " .. tostring(presetName) .. " applied" .. note .. ". UNDO SKIN puts the old paint back.", before
end

-- ============================================================
-- 1.7.10-test2: helpers for the COLOURS tab 3D preview and the console probes (colour_preview.lua). All public CWC
-- calls; the read helpers write nothing; clear_item only ever runs on SCP's own TEMPORARY preview guns.
-- ============================================================

Paint.key = key

-- The paint CWC keeps for this item, as one line of text (read only).
function Paint.describe(item)
  local player = Game.GetPlayer()
  if not player or not Paint.installed() then return "CWC not installed" end
  local parts = {}
  pcall(function()
    local rec = WFCWeaponStore.Get(player):Read(item)
    if rec then
      table.insert(parts, "body row yes (style " .. name_of(rec.style) .. ", preset '" .. tostring(rec.name or "") .. "')")
    else
      table.insert(parts, "body row no")
    end
  end)
  table.insert(parts, "finish " .. finish_of(player, item))
  pcall(function()
    local store = WFCScopeStore.Get(player)
    local n = 0
    for _, model in ipairs(scope_models(player, store, item, item)) do
      if store:Read(item, model) then n = n + 1 end
    end
    table.insert(parts, "part rows " .. n)
  end)
  pcall(function()
    if cwc_class("WFCDecalStore") then
      local ids = WFCDecalStore.Get(player):ReadIds(item)
      table.insert(parts, "decals " .. tostring(type(ids) == "table" and #ids or 0))
    end
  end)
  return table.concat(parts, ", ")
end

-- Rows CWC still keeps for this item (body row, a non-plain finish, part rows, decals).
local function rows_left(player, item)
  local n = 0
  pcall(function() if WFCWeaponStore.Get(player):Read(item) then n = n + 1 end end)
  if finish_of(player, item) ~= "Original" then n = n + 1 end
  pcall(function()
    local store = WFCScopeStore.Get(player)
    for _, model in ipairs(scope_models(player, store, item, item)) do
      if store:Read(item, model) then n = n + 1 end
    end
  end)
  pcall(function()
    if cwc_class("WFCDecalStore") then
      local ids = WFCDecalStore.Get(player):ReadIds(item)
      if type(ids) == "table" and #ids > 0 then n = n + 1 end
    end
  end)
  return n
end

-- Takes every CWC row off a TEMPORARY preview gun (before the gun itself is deleted, while CWC can still read it).
-- Same calls as APPLY-for-a-look's clear (weapon_replaced) plus the stores' own Remove. Returns the rows left (0 = clean).
function Paint.clear_item(item, why)
  local player = Game.GetPlayer()
  if not player or not Paint.installed() or item == nil then return 0 end
  local before = rows_left(player, item)
  if before == 0 then return 0 end
  pcall(function()
    local store = WFCScopeStore.Get(player)
    for target = 1, 3 do
      local model = WFCBatchSupport.Model(player, item, target)
      if name_of(model) ~= "" and name_of(model) ~= "None" and store:Read(item, model) then
        local state = WFCPrototype.ForAttachment(player, item, target)
        if state then
          pcall(function() state:Restore() end)
          pcall(function() state:ClearSaved() end)
        end
        pcall(function() store:SetStyleSelected(item, model, false) end)
      end
    end
    for _, model in ipairs(scope_models(player, store, item, item)) do
      if store:Read(item, model) then pcall(function() store:Remove(item, model) end) end
    end
  end)
  pcall(function()
    if WFCWeaponStore.Get(player):Read(item) or finish_of(player, item) ~= "Original" then
      AchillesFinishPrototype.ForPlayer(player):Request(item, CName.new("Original"))
    end
  end)
  pcall(function()
    local store = WFCWeaponStore.Get(player)
    if store:Read(item) then store:Remove(item) end
  end)
  pcall(function()
    local store = system("AchillesFinishStore")
    if store and name_of(store:Finish(item)) ~= "Original" then store:Set(item, CName.new("Original")) end
  end)
  pcall(function()
    if cwc_class("WFCDecalStore") then
      local ds = WFCDecalStore.Get(player)
      local ids = ds:ReadIds(item)
      if type(ids) == "table" and #ids > 0 then
        if cwc_class("WFCDecalPersistence") then pcall(function() WFCDecalPersistence.Select(player, item, {}) end) end
        ds:WriteIds(item, {})
      end
    end
  end)
  local left = rows_left(player, item)
  log("CWC rows cleared from temporary preview gun " .. key(item) .. " (" .. tostring(why or "preview") .. "): "
    .. before .. " before, " .. left .. " left")
  return left
end

-- Does CWC's store find a source item for this entity (what ApplyKnown looks up first)? Returns the key or "none".
function Paint.source_for(entity)
  local player = Game.GetPlayer()
  if not player or not Paint.installed() or not entity then return "none" end
  local answer = "none"
  pcall(function()
    local store = system("AchillesFinishStore")
    local src = store:Source(entity:GetItemID(), true, Game.GetTransactionSystem())
    local k = key(src)
    if k ~= "" and k ~= "0" and k ~= "?" then answer = k end
  end)
  return answer
end

-- M2: CWC's own public repaint call for one entity (the call it makes for the paperdoll / photo mode / gun in hand).
-- Returns ok, CWC's status line afterwards.
function Paint.apply_known(entity, why)
  local player = Game.GetPlayer()
  if not player or not Paint.installed() or not entity then return false, "no CWC" end
  local status = ""
  local ok, err = pcall(function()
    local ach = AchillesFinishPrototype.ForPlayer(player)
    ach:ApplyKnown(entity, true, tostring(why or "Skin Changer Plus preview"))
    status = tostring(ach.status or "")
  end)
  return ok, ok and status or tostring(err)
end

-- M2b / preview assist: paint this entity with the colour state CWC keeps for the source item (WFCPrototype.ForItem -
-- the same state CWC's ApplyWeapon uses - then its ApplyTo). Nothing is saved: ApplyTo only changes the entity's meshes.
function Paint.apply_direct(sourceItem, entity)
  local player = Game.GetPlayer()
  if not player or not Paint.installed() or not entity or sourceItem == nil then return "no CWC" end
  local result = ""
  local ok, err = pcall(function()
    local state = WFCPrototype.ForItem(player, sourceItem)
    if not state then error("no CWC colour state for this gun") end
    result = tostring(state:ApplyTo(entity))
  end)
  return ok and result or ("ERROR " .. tostring(err))
end

return Paint
