-- ============================================================
-- 1.7.10-test2 (23 Nov 2026) MEASURE build: 3D preview of Custom Weapon Colours presets in the COLOURS tab.
-- Plan + questions: docs\RESEARCH-1.7.10-preview-icons.md section A. Console lines: docs\1.7.10-test2-console-lines.txt.
--
--   M1  GetMod("SkinChangerPlus").pp.m1()  the game's item inspection of the SELECTED gun (the real one, display only -
--                                          nothing is made or written); SCP calls nothing of CWC. Painted or plain?
--   M2  GetMod("SkinChangerPlus").pp.m2()  the same, and SCP calls CWC's public repaint (ApplyKnown) on the inspection
--                                          gun 6-7 times a second for 10 s. Painted now?
--   M3  PREVIEW on a COLOURS cell          a TEMPORARY copy of the gun is made, painted with the preset through CWC's
--                                          own APPLY steps (rows for the copy only), and shown in the wardrobe
--                                          previewer (V holds it, as the scope picker's PREVIEW). With pp.mode("inspect")
--                                          it is shown in the item inspection instead. When the preview closes, the
--                                          copy's CWC rows are cleared, the copy is deleted, the picker opens again.
--   M4  every run logs times (+seconds): preview asked, gun entity attached, each paint call, first finished paint
--                                          result, preview closed.
-- Every line goes to r6\storages\shared\SkinChangerPlus.extras.txt, starting "[colour preview]".
--
-- Safety: the real gun is never painted, swapped or written to (M1/M2 only READ its CWC rows; ApplyKnown is the call
-- CWC itself makes on every repaint). The temporary copy is listed in the save (SCPPreviewLeftovers) while it exists,
-- and anything listed there is deleted - its CWC rows first - the next time a save is played outside a menu.
-- ============================================================

return function(utils, swapEngine, inventoryUI, Paint, logger)
  local CP = {
    mode = "wardrobe",   -- PREVIEW button view: "wardrobe" (V holds it) or "inspect" (item inspection)
    assist = nil,        -- PREVIEW paint help: nil = default for the view, "off", "known" (ApplyKnown), "direct" (ApplyTo)
    clock = 0,
    run = nil,
    sweepElapsed = 0,
    sweepLogged = {},
  }

  local PULSE = 0.15          -- s between paint calls (CWC's own settle step is 0.15 s)
  local PULSE_FOR = 10.0      -- s of paint calls, then stop (so Gary can say whether the paint stays without them)
  local GRACE = 1.0           -- s before "preview closed" is believed (it needs a moment to report itself open)

  local function log(text)
    local line = "[colour preview] " .. text
    pcall(function() SCPExtras.Log(line) end)
    if logger then logger.trace("colour",line) else print("[SkinChangerPlus] " .. line) end
  end

  local function say(text)
    if logger then logger.manual("colour",text) else print("[SkinChangerPlus] " .. text) end
  end

  local function fmt(t)
    return string.format("%.2f", t or 0)
  end

  local function key(id)
    if Paint and Paint.key then return Paint.key(id) end
    return utils.item_instance_key(id)
  end

  local function bridge()
    local ok, s = pcall(function()
      return Game.GetScriptableServiceContainer():GetService(CName.new("SCPBridgeStateService"))
    end)
    return ok and s or nil
  end

  local function probe()
    local ok, s = pcall(function()
      return Game.GetScriptableServiceContainer():GetService(CName.new("SCPPaintProbe"))
    end)
    return ok and s or nil
  end

  local function selection()
    local ok, s = pcall(function()
      return Game.GetScriptableServiceContainer():GetService(CName.new("SCPSelectionService"))
    end)
    return ok and s or nil
  end

  local function leftovers()
    local ok, s = pcall(function()
      return Game.GetScriptableSystemsContainer():Get(CName.new("SCPPreviewLeftovers"))
    end)
    return ok and s or nil
  end

  local function has_item(id)
    local ok, yes = pcall(function()
      return Game.GetTransactionSystem():HasItem(Game.GetPlayer(), id)
    end)
    return ok and yes == true
  end

  local function record_of(id)
    local ok, s = pcall(function() return utils.base_id_from_item_id(id) end)
    return ok and tostring(s) or "?"
  end

  local function in_menu()
    local ok, value = pcall(function()
      local defs = Game.GetAllBlackboardDefs()
      return Game.GetBlackboardSystem():Get(defs.UI_System):GetBool(defs.UI_System.IsInMenu)
    end)
    return (not ok) or value == true
  end

  -- List / unlist a temporary preview item in the save. Unlisting keeps an item the player still has (its delete failed).
  function CP.note_temporary(id, add)
    local sys = leftovers()
    if not sys or id == nil then return end
    if add then
      sys:Add(id)
    elseif not has_item(id) then
      sys:Remove(id)
    else
      log("temporary item " .. key(id) .. " (" .. record_of(id) .. ") is still in the backpack - kept on the leftover list")
    end
  end

  -- ---- one run (probe or PREVIEW) at a time ----

  local function default_assist(inspect)
    if CP.assist ~= nil then return CP.assist end
    return inspect and "direct" or "off"
  end

  local function begin(kind, source, shown, label, inspect, assist, items)
    local p = probe()
    local b = bridge()
    if not p or not b then
      return false, "SCP's preview services are missing (scripts did not compile?)"
    end
    local armed = false
    pcall(function() armed = p:Arm(shown, label) end)
    local run = {
      kind = kind, source = source, shown = shown, label = label, inspect = inspect, assist = assist, items = items,
      t = 0, seen = {}, lastPulse = -1, calls = 0, results = {}, firstCall = nil, firstDone = nil, armed = armed,
      paintBefore = Paint and Paint.describe(source) or "CWC module missing",
    }
    CP.run = run
    log(kind .. " start: " .. label .. " | gun " .. record_of(source) .. " " .. key(source) .. " | view "
      .. (inspect and "item inspection" or "wardrobe previewer (V holds it)") .. " | paint calls by SCP: " .. assist
      .. " | CWC rows: " .. run.paintBefore)
    local shownOk = false
    local okShow, errShow = pcall(function() shownOk = b:ShowColourPreview(shown, label, inspect, kind == "PREVIEW") end)
    if not okShow or not shownOk then
      CP.run = nil
      pcall(function() p:Disarm() end)
      return false, "the 3D view could not be opened (" .. (okShow and "inventory screen not ready - open Inventory > Backpack and click the gun first" or tostring(errShow)) .. ")"
    end
    log(kind .. " +0.00 s: 3D view asked for")
    return true, ""
  end

  -- Clear + delete a PREVIEW's temporary copy. Returns a short note.
  local function remove_copy(items, why)
    if not items then return "" end
    local left = 0
    if Paint and Paint.installed() then
      left = Paint.clear_item(items.gun, why) or 0
    end
    local removed = swapEngine.remove_preview_items(items) or 0
    for _, id in ipairs(items.created) do CP.note_temporary(id, false) end
    -- anything else that appeared in the backpack since the copy was made (parts that came off it, say): reported only
    local extra = {}
    pcall(function()
      local ctx = swapEngine.get_context()
      if ctx and items.before then
        for _, invItem in ipairs(swapEngine.get_inventory_items(ctx)) do
          local id = invItem:GetID()
          local k = utils.item_instance_key(id)
          if not items.before[k] then table.insert(extra, utils.base_id_from_item_id(id) .. " " .. k) end
        end
      end
    end)
    return "copy deleted " .. removed .. "/" .. #items.created .. ", CWC rows left on it " .. left
      .. (#extra > 0 and (", NEW ITEMS STILL IN THE BACKPACK: " .. table.concat(extra, "; ")) or ", nothing new left in the backpack")
  end

  local function finish(run, why)
    pcall(function() local p = probe(); if p then p:Disarm() end end)
    local note = ""
    if run.items then
      note = " | " .. remove_copy(run.items, "preview closed")
    end
    local results = {}
    for _, r in ipairs(run.results) do table.insert(results, r) end
    log(run.kind .. " END (" .. why .. ") after " .. fmt(run.t) .. " s | gun entities caught " .. #run.seen
      .. " | first entity +" .. (run.seen[1] and fmt(run.seen[1].at) or "-") .. " s | paint calls " .. run.calls
      .. (run.firstCall and (" (first +" .. fmt(run.firstCall) .. " s)") or "")
      .. " | first paint result that was not WAIT or ERROR " .. (run.firstDone and ("+" .. fmt(run.firstDone) .. " s") or "none")
      .. " | results seen: " .. (#results > 0 and table.concat(results, " / ") or "-") .. note)
    CP.run = nil
  end

  local function note_result(run, text)
    text = tostring(text or "")
    if text == "" then return end
    local short = text:sub(1, 90)
    for _, r in ipairs(run.results) do
      if r:find(short, 1, true) then return end
    end
    table.insert(run.results, "+" .. fmt(run.t) .. " s " .. short)
    log(run.kind .. " +" .. fmt(run.t) .. " s: CWC says: " .. short)
    if not run.firstDone and not text:find("WAIT", 1, true) and not text:find("ERROR", 1, true)
        and not text:find("Preparing", 1, true) then
      run.firstDone = run.t
    end
  end

  local function alive(entity)
    if entity == nil then return false end
    local ok, yes = pcall(function() return IsDefined(entity) end)
    return (not ok) or yes == true
  end

  local function seed_of(id)
    local ok, s = pcall(function() return tostring(id.rng_seed) end)
    return ok and s or "?"
  end

  local function pulse(run)
    if run.assist == "off" or run.t > PULSE_FOR then return end
    if run.t - run.lastPulse < PULSE then return end
    run.lastPulse = run.t
    for _, s in ipairs(run.seen) do
      local entity = nil
      pcall(function() entity = probe():At(s.index) end)
      -- only the previewed item's own entities (same look seed): never a paperdoll copy of another gun of that record
      if alive(entity) and s.sameSeed then
        run.calls = run.calls + 1
        if not run.firstCall then
          run.firstCall = run.t
          log(run.kind .. " +" .. fmt(run.t) .. " s: first paint call (" .. run.assist .. ") on entity " .. (s.index + 1))
        end
        if run.assist == "known" then
          local ok, status = Paint.apply_known(entity, "Skin Changer Plus colour preview")
          note_result(run, (ok and "" or "call failed: ") .. tostring(status))
        else
          note_result(run, Paint.apply_direct(run.source, entity))
        end
      end
    end
    if run.t + PULSE > PULSE_FOR then
      log(run.kind .. " +" .. fmt(run.t) .. " s: paint calls stopped (10 s) - does the paint stay?")
    end
  end

  local function watch(run)
    local p = probe()
    if not p then return end
    local n = 0
    pcall(function() n = p:Count() end)
    for i = #run.seen, n - 1 do
      local entity = nil
      pcall(function() entity = p:At(i) end)
      local text = "gone"
      local sameSeed = false
      if alive(entity) then
        local id = entity:GetItemID()
        local previewOfSource = "?"
        pcall(function()
          previewOfSource = key(Game.GetTransactionSystem():CreatePreviewItemID(run.source))
        end)
        sameSeed = seed_of(id) == seed_of(run.shown)
        text = "item " .. key(id) .. " seed " .. seed_of(id) .. (sameSeed and " (the previewed item's)" or " (ANOTHER item - left alone)")
          .. ", preview id of the gun " .. previewOfSource .. ", CWC store finds source: "
          .. (Paint and Paint.source_for(entity) or "-")
      end
      table.insert(run.seen, { index = i, at = run.t, sameSeed = sameSeed })
      log(run.kind .. " +" .. fmt(run.t) .. " s: gun entity " .. (i + 1) .. " seen - " .. text)
    end
  end

  -- ---- leftover sweep (cleanup at load) ----

  local function sweep()
    local sys = leftovers()
    if not sys then return end
    local n = 0
    pcall(function() n = sys:Count() end)
    if n == 0 then return end
    local removed, gone, kept = 0, 0, 0
    for i = n - 1, 0, -1 do
      local id = nil
      pcall(function() id = sys:At(i) end)
      if id then
        if has_item(id) then
          if Paint and Paint.installed() then pcall(Paint.clear_item, id, "leftover sweep") end
          pcall(function() Game.GetTransactionSystem():RemoveItem(Game.GetPlayer(), id, 1) end)
          if has_item(id) then
            kept = kept + 1
            local k = key(id)
            if not CP.sweepLogged[k] then
              CP.sweepLogged[k] = true
              log("leftover sweep: temporary item " .. k .. " (" .. record_of(id) .. ") could not be deleted - kept on the list")
            end
          else
            removed = removed + 1
            pcall(function() sys:Remove(id) end)
          end
        else
          -- not in the backpack any more: only its CWC rows (if any) are cleared
          if Paint and Paint.installed() then pcall(Paint.clear_item, id, "leftover sweep, item already gone") end
          gone = gone + 1
          pcall(function() sys:Remove(id) end)
        end
      end
    end
    if removed + gone > 0 then
      log("leftover sweep: " .. n .. " temporary preview item(s) from an earlier preview found in this save - "
        .. removed .. " deleted, " .. gone .. " already gone, " .. kept .. " kept")
    end
  end

  function CP.tick(dt)
    dt = dt or 0
    CP.clock = CP.clock + dt
    local run = CP.run
    if run then
      run.t = run.t + dt
      watch(run)
      if Paint then pulse(run) end
      if run.t > GRACE then
        local open = true
        local ok = pcall(function() open = bridge():IsScopePreviewOpen() end)
        if not ok or not open then
          finish(run, "3D view closed")
        end
      end
      return
    end
    -- the sweep: every 2 s while a save is being played (not in a menu) and no preview of ours is open
    CP.sweepElapsed = CP.sweepElapsed + dt
    if CP.sweepElapsed < 2.0 then return end
    CP.sweepElapsed = 0
    if inventoryUI.previewItems or not Game.GetPlayer() or in_menu() then return end
    sweep()
  end

  -- ---- PREVIEW on a COLOURS cell (M3) ----

  function CP.start_preset(weaponKey, baseId, presetName)
    local b = bridge()
    local function fail(why)
      log("PREVIEW of preset " .. tostring(presetName) .. " not shown: " .. why)
      inventoryUI.set_status("warn", "Colour preview: " .. why)
      pcall(function() b:ScopePreviewFailed() end)     -- back to the picker
    end
    if CP.run then
      return fail("a preview is already open")
    end
    inventoryUI.refresh()
    local weapon = inventoryUI.find_weapon_by_key(weaponKey)
    if not weapon and baseId and baseId ~= "" then
      weapon = inventoryUI.find_weapon_by_base_id(baseId)
    end
    if not weapon then
      return fail("the gun was not found")
    end
    if not Paint or not Paint.apply_available() then
      return fail("Custom Weapon Colours' apply functions are not available")
    end
    local items, err = swapEngine.make_colour_preview_gun(weapon)
    if not items then
      return fail(tostring(err))
    end
    for _, id in ipairs(items.created) do CP.note_temporary(id, true) end
    log("PREVIEW: temporary copy " .. key(items.gun) .. " made of " .. weapon.baseId .. " " .. key(weapon.itemID)
      .. " (real gun's CWC rows: " .. Paint.describe(weapon.itemID) .. ")")
    local okPaint, message = Paint.apply_preset(items.gun, presetName)
    if not okPaint then
      log("PREVIEW: " .. remove_copy(items, "paint failed"))
      return fail(tostring(message))
    end
    log("PREVIEW: copy painted - its CWC rows: " .. Paint.describe(items.gun) .. " | real gun still: " .. Paint.describe(weapon.itemID))
    local inspect = CP.mode == "inspect"
    local ok, why = begin("PREVIEW", items.gun, items.gun, presetName, inspect, default_assist(inspect), items)
    if not ok then
      log("PREVIEW: " .. remove_copy(items, "view failed"))
      return fail(why)
    end
  end

  -- ---- console (GetMod("SkinChangerPlus").pp.*) ----

  local function start_probe(kind, assist)
    if CP.run then
      say("A preview is already open - close it first (Esc).")
      return
    end
    local sel = selection()
    local gun = nil
    pcall(function() if sel and sel:HasSelection() then gun = sel:GetItemId() end end)
    if not gun or not utils.is_valid_item_id(gun) or not has_item(gun) then
      say("No gun selected: open Inventory > Backpack, click the painted gun once, then type the line again.")
      return
    end
    if not Paint or not Paint.installed() then
      say("Custom Weapon Colours is not installed - nothing to measure.")
      return
    end
    local ok, why = begin(kind, gun, gun, kind .. " probe", true, assist, nil)
    if ok then
      say(kind .. " probe started - close the CET overlay and look at the gun. Esc closes the 3D view.")
    else
      say(kind .. " probe not started: " .. why)
      log(kind .. " not started: " .. why)
    end
  end

  CP.console = {
    m1 = function() start_probe("M1", "off") end,
    m2 = function() start_probe("M2", "known") end,
    -- the PREVIEW button's view: "wardrobe" (default, V holds the gun) or "inspect" (item inspection)
    mode = function(m)
      if m == "inspect" or m == "wardrobe" then CP.mode = m end
      say("COLOURS PREVIEW view: " .. CP.mode)
    end,
    -- the PREVIEW button's paint help: "off", "known" (CWC ApplyKnown), "direct" (CWC ApplyTo) or "auto"
    -- (auto = off in the wardrobe view, direct in the inspection)
    assist = function(a)
      if a == "off" or a == "known" or a == "direct" then CP.assist = a elseif a == "auto" then CP.assist = nil end
      say("COLOURS PREVIEW paint help: " .. tostring(CP.assist or "auto"))
    end,
    status = function()
      local sys = leftovers()
      local n = -1
      pcall(function() n = sys:Count() end)
      say("colour preview: view " .. CP.mode .. ", paint help " .. tostring(CP.assist or "auto") .. ", open run "
        .. tostring(CP.run and CP.run.kind or "none") .. ", temporary items listed in this save " .. n)
    end,
  }

  return CP
end
