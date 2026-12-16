-- ============================================================
-- inventory_ui.lua - owns `state`, refresh_inventory, and the
-- native bridge swap entry point. Wraps swap_engine.perform_swap:
-- this file decides what happens to selection/status after a swap.
-- ============================================================

return function(utils, weaponData, swapEngine)
  local InventoryUI = {}

  local MOD_NAME = "SkinChangerPlus"

  local state = {
    weapons = {},
    selectedWeaponKey = nil,
    selectedVariantId = nil,
    status = "",
    statusLevel = "info",
  }

  local function set_status(level, message)
    state.statusLevel = level or "info"
    state.status = message or ""
    if level == "error" or level == "warn" or level == "ok" then
      print("[" .. MOD_NAME .. "] " .. state.status)
    end
  end
  InventoryUI.set_status = set_status

  local function get_weapon_entry_by_key(key)
    for _, weapon in ipairs(state.weapons) do
      if weapon.key == key then
        return weapon
      end
    end

    return nil
  end
  InventoryUI.find_weapon_by_key = get_weapon_entry_by_key

  local function get_weapon_entry_by_base_id(baseId)
    for _, weapon in ipairs(state.weapons) do
      if weapon.baseId == baseId then
        return weapon
      end
    end

    return nil
  end
  InventoryUI.find_weapon_by_base_id = get_weapon_entry_by_base_id

  function InventoryUI.refresh()
    local ctx, err = swapEngine.get_context()
    if not ctx then
      set_status("error", err)
      return
    end

    local equippedSlots = swapEngine.get_equipped_weapon_slots(ctx)
    local weapons = {}

    for _, invItem in ipairs(swapEngine.get_inventory_items(ctx)) do
      local itemID = invItem:GetID()
      if utils.is_valid_item_id(itemID) then
        local itemData = ctx.ts:GetItemData(ctx.player, itemID)
        if itemData and utils.has_tag(itemData, "Weapon") then
          local baseId = utils.base_id_from_item_id(itemID)
          local modelKey = weaponData.get_model_for_base_id(baseId)
          local parts = weaponData.inspect_weapon_parts(itemData)
          local eligible, reason = weaponData.classify_weapon(baseId, itemData, parts)
          local nativeEligible, nativeReason = weaponData.classify_weapon(baseId, itemData, parts, false)
          local key = utils.item_instance_key(itemID)
          local crafted = weaponData.is_crafted_weapon(baseId)
          local currentVariantId = weaponData.get_current_variant_id(baseId, modelKey)

          utils.push(weapons, {
            key = key,
            itemID = itemID,
            baseId = baseId,
            displayName = utils.get_display_name(baseId),
            modelKey = modelKey,
            modelLabel = modelKey and weaponData.variants.models[modelKey].label or "No mapping",
            equippedSlot = equippedSlots[key],
            eligible = eligible,
            reason = reason,
            nativeEligible = nativeEligible,
            nativeReason = nativeReason,
            parts = parts,
            crafted = crafted,
            currentVariantId = currentVariantId,
          })
        end
      end
    end

    table.sort(weapons, function(a, b)
      if a.equippedSlot ~= nil and b.equippedSlot == nil then
        return true
      end

      if a.equippedSlot == nil and b.equippedSlot ~= nil then
        return false
      end

      return a.displayName < b.displayName
    end)

    state.weapons = weapons

    if #weapons == 0 then
      state.selectedWeaponKey = nil
      state.selectedVariantId = nil
      set_status("warn", "No inventory weapons found to list.")
      return
    end

    if not get_weapon_entry_by_key(state.selectedWeaponKey) then
      state.selectedWeaponKey = weapons[1].key
    end

    local selectedWeapon = get_weapon_entry_by_key(state.selectedWeaponKey)
    if selectedWeapon and selectedWeapon.modelKey then
      if not state.selectedVariantId or weaponData.get_model_for_base_id(state.selectedVariantId) ~= selectedWeapon.modelKey then
        state.selectedVariantId = weaponData.pick_default_variant_id(selectedWeapon)
      end
    end

    set_status("info", "Inventory refreshed.")
  end

  -- Asks the reds side to make the open inventory screen re-read the equipped gun (see
  -- SCPBridgeStateService.NotifySwapFinished). Both kinds of swap need it: the screen looks at the gun
  -- while the swap is still happening and caches "no scope", which hid the Scope Skin button.
  local function notify_swap_finished(why)
    local ok, err = pcall(function()
      Game.GetScriptableServiceContainer():GetService(CName.new("SCPBridgeStateService")):NotifySwapFinished()
    end)
    if not ok then
      print("[SkinChanger] " .. why .. ": could not ask the inventory to refresh: " .. tostring(err))
    end
  end

  -- Seconds until each queued refresh; run by InventoryUI.tick.
  InventoryUI.pendingRefreshes = {}

  -- Shared by both call sites (ImGui button + native bridge):
  -- runs the engine, applies the result to state/status, and
  -- refreshes the inventory list afterwards.
  local function apply_swap_result(result)
    if not result.ok then
      set_status("warn", result.message)
      return
    end

    state.selectedWeaponKey = result.newWeaponKey
    state.selectedVariantId = result.targetVariantId
    InventoryUI.refresh()
    set_status("ok", result.message)

    -- A gun skin change makes a NEW gun, equips it, then moves the scope across. Equipping is
    -- asynchronous, so the screen checked the new gun before its scope arrived and hid the Scope Skin
    -- button (Gary, build 13 - the scope-swap version of this bug was already fixed). Re-check a
    -- moment later, twice, once the new gun is really in the slot.
    table.insert(InventoryUI.pendingRefreshes, 0.3)
    table.insert(InventoryUI.pendingRefreshes, 1.0)
  end

  -- Called by native_bridge's onCommand callback (swap requested
  -- from the reds popup in the real inventory UI).
  function InventoryUI.swap_native(weaponKey, baseId, targetVariantId, targetSeed)
    InventoryUI.refresh()

    local weapon = get_weapon_entry_by_key(weaponKey)
    if not weapon and baseId and baseId ~= "" then
      weapon = get_weapon_entry_by_base_id(baseId)
    end

    if not weapon then
      set_status("error", "Native inventory request could not find the selected weapon.")
      return
    end

    -- Remember exactly what was on the gun before (record + seed), so UNDO SKIN
    -- can restore the same look instead of rolling a new one.
    local previous = InventoryUI.look_of(weapon)
    local oldKey = weapon.key
    -- 1.7.9-test9: the gun's Custom Weapon Colours paint before the swap. One of our looks / RESTORE DEFAULT takes the
    -- paint off (cwc_paint.lua sets cwc.cleared); then this snapshot rides with the UNDO SKIN step.
    local cwc = swapEngine.signal and swapEngine.signal.cwc
    local paintBefore = nil
    if cwc then
      pcall(function()
        cwc.cleared = false
        if cwc.apply_available() then paintBefore = cwc.snapshot(weapon.itemID) end
      end)
    end

    local result = swapEngine.perform_swap(weapon, targetVariantId, true, targetSeed)
    if result.ok and not result.unchanged and cwc and cwc.cleared and paintBefore then
      previous.paint = paintBefore
    end
    if result.ok and not result.unchanged then
      local h = InventoryUI.history_for(oldKey)
      table.insert(h.undo, previous)
      while #h.undo > InventoryUI.HISTORY_STEPS do
        table.remove(h.undo, 1)
      end
      h.redo = {}        -- a new change ends the redo chain, as in UNDO MOD
      InventoryUI.move_history(oldKey, result.newWeaponKey)
    end
    apply_swap_result(result)
  end

  -- ---- UNDO SKIN / REDO SKIN (1.5.0, Gary 2 Oct: UNDO LAST only remembered one change, so a second press
  -- closed the picker and did nothing). The last 6 looks per gun, record AND seed, until the game is quit.
  -- A swap makes a new gun with a new key, so the history moves to the new key after each one. The counts go
  -- to the reds side (SCPBridgeStateService.SetSkinHistory) so the picker can say when there is nothing left.
  InventoryUI.HISTORY_STEPS = 6
  InventoryUI.skinHistory = {}

  -- (bridge_service further down is a local declared later, so it is not visible here)
  local function scp_bridge()
    return Game.GetScriptableServiceContainer():GetService(CName.new("SCPBridgeStateService"))
  end

  function InventoryUI.look_of(weapon)
    local look = { baseId = weapon.baseId }
    local okSeed, seed = pcall(function() return weapon.itemID.rng_seed end)
    if okSeed then
      look.seed = seed
    end
    return look
  end

  function InventoryUI.history_for(key)
    local h = InventoryUI.skinHistory[key or ""]
    if not h then
      h = { undo = {}, redo = {} }
      InventoryUI.skinHistory[key or ""] = h
    end
    return h
  end

  local function report_history(h, why)
    local ok, err = pcall(function()
      scp_bridge():SetSkinHistory(#h.undo, #h.redo)
    end)
    if not ok then
      print("[SkinChanger] " .. why .. ": could not tell the picker the undo count: " .. tostring(err))
    end
  end

  function InventoryUI.move_history(oldKey, newKey)
    local h = InventoryUI.history_for(oldKey)
    if newKey and newKey ~= "" and newKey ~= oldKey then
      InventoryUI.skinHistory[newKey] = h
      InventoryUI.skinHistory[oldKey] = nil
    end
    report_history(h, "swap")
  end

  -- direction "undo" or "redo": take a look off one list, put the gun's current look on the other
  function InventoryUI.step_skin(direction, weaponKey, baseId)
    InventoryUI.refresh()

    local weapon = get_weapon_entry_by_key(weaponKey)
    if not weapon and baseId and baseId ~= "" then
      weapon = get_weapon_entry_by_base_id(baseId)
    end

    local function failed(level, message)
      set_status(level, message)
      pcall(function() scp_bridge():SkinStepFailed(message) end)
    end

    if not weapon then
      failed("error", "Could not find the weapon to change back.")
      return
    end

    local h = InventoryUI.history_for(weapon.key)
    local from = direction == "redo" and h.redo or h.undo
    local to = direction == "redo" and h.undo or h.redo
    local target = from[#from]
    if not target or (not target.baseId and target.kind ~= "paint") then
      report_history(h, direction)
      failed("warn", direction == "redo" and "Nothing to redo." or "Nothing to undo.")
      return
    end

    -- 1.7.9-test7: a Custom Weapon Colours preset applied from the COLOURS tab is one step too - its paint
    -- (taken just before) goes back on the same gun, and the paint it replaces goes on the other list
    if target.kind == "paint" then
      local cwc = swapEngine.signal and swapEngine.signal.cwc
      if not cwc or not cwc.apply_available() then
        failed("warn", "Custom Weapon Colours is not available - the paint cannot be changed back.")
        return
      end
      local now = cwc.snapshot(weapon.itemID)
      local okPaint, why = cwc.restore(weapon.itemID, target.snapshot, direction)
      if okPaint then
        table.remove(from)
        table.insert(to, { kind = "paint", snapshot = now, label = target.label })
        report_history(h, direction)
        set_status("ok", direction == "redo" and ("Colour preset " .. tostring(target.label) .. " put back on.")
          or "Previous paint restored.")
      else
        failed("warn", "Could not change the paint back: " .. tostring(why))
      end
      return
    end

    local current = InventoryUI.look_of(weapon)
    local oldKey = weapon.key
    -- 1.7.9-test9: this step crosses one of our look changes that took CWC paint off - the paint of the look being
    -- left goes with the opposite step, and the target's own paint goes back on after the swap
    local cwc = swapEngine.signal and swapEngine.signal.cwc
    if target.paint and cwc then
      pcall(function() current.paint = cwc.snapshot(weapon.itemID) end)
    end
    swapEngine.nextReason = direction     -- "undo" / "redo" for the public signal (1.7.8-cwc-test1)
    local result = swapEngine.perform_swap(weapon, target.baseId, true, target.seed)
    if result.ok then
      table.remove(from)
      table.insert(to, current)
      InventoryUI.move_history(oldKey, result.newWeaponKey)
      if target.paint and cwc then
        InventoryUI.refresh()
        local newGun = get_weapon_entry_by_key(result.newWeaponKey)
        if newGun then
          pcall(cwc.restore, newGun.itemID, target.paint, direction .. " (paint of that look)")
        else
          print("[SkinChangerPlus] CWC paint for " .. direction .. ": new gun not found, paint not put back")
        end
      end
      result.message = direction == "redo" and "Skin change redone." or "Previous skin restored."
    else
      pcall(function() scp_bridge():SkinStepFailed(result.message or "") end)
    end
    apply_swap_result(result)
  end

  -- 1.7.9-test7 COLOURS tab APPLY: paint the gun with a Custom Weapon Colours preset. The gun is not replaced (same
  -- ItemID); the paint it had is kept as an UNDO SKIN step.
  function InventoryUI.apply_colour_preset(weaponKey, baseId, presetName)
    InventoryUI.refresh()
    local weapon = get_weapon_entry_by_key(weaponKey)
    if not weapon and baseId and baseId ~= "" then
      weapon = get_weapon_entry_by_base_id(baseId)
    end
    local cwc = swapEngine.signal and swapEngine.signal.cwc
    if not weapon then
      set_status("error", "Could not find the weapon to paint.")
      return
    end
    if not cwc or not cwc.apply_available() then
      set_status("warn", "Custom Weapon Colours is not available - open its FINISH editor to apply presets.")
      return
    end
    local ok, message, before = cwc.apply_preset(weapon.itemID, presetName)
    if ok then
      local h = InventoryUI.history_for(weapon.key)
      if before then
        table.insert(h.undo, { kind = "paint", snapshot = before, label = presetName })
        while #h.undo > InventoryUI.HISTORY_STEPS do
          table.remove(h.undo, 1)
        end
        h.redo = {}
      end
      report_history(h, "colour preset")
      set_status("ok", message)
    else
      pcall(function() scp_bridge():SkinStepFailed(message or "") end)
      set_status("warn", message)
    end
  end

  -- the old name, for the "back" command
  function InventoryUI.restore_previous(weaponKey, baseId)
    InventoryUI.step_skin("undo", weaponKey, baseId)
  end

  -- Called by native_bridge's onCommand callback when the SCOPE picker applied a look.
  -- Deliberately not routed through apply_swap_result: nothing about the gun changes, so the
  -- selected weapon key and the selected weapon variant must both be left exactly as they were.
  function InventoryUI.swap_scope_native(weaponKey, baseId, scopeVariantId, lookLabel)
    InventoryUI.refresh()

    local weapon = get_weapon_entry_by_key(weaponKey)
    -- A runtime preference must never be written to a different copy of a gun.
    local customRequest = type(scopeVariantId) == "string" and scopeVariantId:find("__scp_custom_", 1, true)
    if not weapon and not customRequest and baseId and baseId ~= "" then
      weapon = get_weapon_entry_by_base_id(baseId)
    end

    if not weapon then
      set_status("error", "Native inventory request could not find the selected weapon.")
      return
    end
    -- 1.7.8-test8: which gun got it (two copies of one gun: compare with r6\storages\shared\SkinChangerPlus.selection.txt)
    print("[SkinChangerPlus] scope change for " .. tostring(weapon.baseId) .. " key " .. tostring(weapon.key)
      .. " (weapon slot " .. tostring(weapon.equippedSlot) .. ", asked for key " .. tostring(weaponKey) .. ")")

    local result
    if InventoryUI.scopeTransmog then
      local ok, runtimeResult = pcall(InventoryUI.scopeTransmog.select, weapon, scopeVariantId, lookLabel)
      if not ok then
        set_status("error", "Scope transmog failed: " .. tostring(runtimeResult))
        return
      end
      result = runtimeResult
    end
    if not result then
      result = swapEngine.perform_scope_swap(weapon, scopeVariantId, lookLabel)
    end
    if not result.ok then
      set_status("warn", result.message)
      return
    end

    if result.reequip then
      InventoryUI.pendingReequip = result.reequip   -- only the last gun matters; tick() runs it
    end
    InventoryUI.refresh()
    set_status("ok", result.message)

    -- The inventory screen looked at the gun mid-swap (old scope off, new one not on yet) and is
    -- still showing that: no Scope Skin button, old scope in the attachment tile (build 12). Tell
    -- the reds side the swap is finished so it re-reads the gun now.
    notify_swap_finished("scope swap")
  end

  -- ATTACHMENT TIER 5 / RESTORE DEFAULT's attachment half (1.6.0). The gun itself is not replaced, only the
  -- items in its scope and muzzle slots; the picker stays open and reads the counts (SCPExtrasSystem.SetPartsResult)
  -- when the swap-finished signal arrives.
  function InventoryUI.attachment_tier_native(weaponKey, baseId, direction, kind)
    InventoryUI.refresh()

    local weapon = get_weapon_entry_by_key(weaponKey)
    if not weapon and baseId and baseId ~= "" then
      weapon = get_weapon_entry_by_base_id(baseId)
    end

    if not weapon then
      set_status("error", "Native inventory request could not find the selected weapon.")
      notify_swap_finished("attachment tier (no weapon)")
      return
    end

    local dir = direction == "down" and "down" or "up"
    local result
    if kind == "mods" then
      result = swapEngine.mods_tier(weapon, dir)
    elseif kind == "all" then
      result = swapEngine.maximize_all(weapon, dir)
    else
      if kind ~= "scope" and kind ~= "muzzle" then
        kind = nil      -- both
      end
      result = swapEngine.attachment_tier(weapon, dir, kind)
    end
    if result.reequip then
      InventoryUI.pendingReequip = result.reequip   -- only the last gun matters; tick() runs it
    end
    InventoryUI.refresh()
    set_status("ok", "Attachments: " .. result.up .. " up, " .. result.down .. " back, " .. result.none .. " no Tier 5, "
      .. result.already .. " already Tier 5, " .. result.failed .. " failed")
    notify_swap_finished("attachment tier")
  end

  -- ---- Scope picker PREVIEW (build 23) -------------------------------------------------------
  -- Temporary gun + scope are made (swap_engine.make_preview_items), shown by the reds side, and
  -- deleted by tick() as soon as the reds side says the preview is closed.
  local function bridge_service()
    return Game.GetScriptableServiceContainer():GetService(CName.new("SCPBridgeStateService"))
  end

  InventoryUI.previewItems = nil
  InventoryUI.previewAge = 0

  -- 1.7.10-test2: every temporary preview item is listed in the save (SCPPreviewLeftovers, colour_preview.lua) while it
  -- exists, so one left behind (CET reloaded mid-preview...) is deleted the next time a save is played.
  local function note_temporary(items, add)
    local cp = InventoryUI.colourPreview
    if not cp or not items or not items.created then return end
    for _, id in ipairs(items.created) do
      pcall(cp.note_temporary, id, add)
    end
  end

  function InventoryUI.cleanup_preview()
    if InventoryUI.previewItems then
      local items = InventoryUI.previewItems
      swapEngine.remove_preview_items(items)
      InventoryUI.previewItems = nil
      note_temporary(items, false)
    end
  end

  function InventoryUI.preview_scope_native(weaponKey, baseId, scopeVariantId, lookLabel)
    InventoryUI.cleanup_preview()
    InventoryUI.refresh()
    local weapon = get_weapon_entry_by_key(weaponKey)
    if not weapon and baseId and baseId ~= "" then
      weapon = get_weapon_entry_by_base_id(baseId)
    end
    local items, err = nil, "Native inventory request could not find the selected weapon."
    if weapon then
      items, err = swapEngine.make_preview_items(weapon, scopeVariantId)
    end
    local ok, e = pcall(function()
      if items then
        InventoryUI.previewItems = items
        InventoryUI.previewAge = 0
        note_temporary(items, true)
        bridge_service():ShowScopePreview(items.gun, lookLabel or "")
      else
        bridge_service():ScopePreviewFailed()
      end
    end)
    if not items then
      set_status("warn", err)
    end
    if not ok then
      print("[SkinChanger] scope preview: could not reach the inventory: " .. tostring(e))
      InventoryUI.cleanup_preview()
    end
  end

  local function in_menu()
    local ok, value = pcall(function()
      local defs = Game.GetAllBlackboardDefs()
      return Game.GetBlackboardSystem():Get(defs.UI_System):GetBool(defs.UI_System.IsInMenu)
    end)
    -- if the question cannot be asked, assume we are still in a menu rather than risk the jump
    return (not ok) or value == true
  end

  -- Called every frame from init.lua. Rebuilds the held gun after a scope swap, but only once the
  -- player has left the menu, so the inventory is not thrown back to the gun list (build 12).
  function InventoryUI.tick(deltaTime)
    -- 2.5 dual wield (1.6.6-test5): put every gun back into the weapon slot it had before the swap
    if swapEngine.pendingLayout then
      local okFix, fixErr = pcall(swapEngine.fix_weapon_layout, deltaTime)
      if not okFix then
        swapEngine.pendingLayout = nil
        print("[SkinChangerPlus] weapon slots check failed: " .. tostring(fixErr))
      end
    end
    -- queued re-checks after a gun swap run in the menu too - that is where the button lives
    local waiting = {}
    for _, t in ipairs(InventoryUI.pendingRefreshes) do
      t = t - (deltaTime or 0)
      if t <= 0 then
        notify_swap_finished("gun swap")
      else
        table.insert(waiting, t)
      end
    end
    InventoryUI.pendingRefreshes = waiting

    -- delete the scope preview's temporary gun and scope once the preview has closed (checked after a
    -- short grace period, so the preview has time to open and report itself)
    if InventoryUI.previewItems then
      InventoryUI.previewAge = InventoryUI.previewAge + (deltaTime or 0)
      if InventoryUI.previewAge > 1.0 then
        local okOpen, open = pcall(function() return bridge_service():IsScopePreviewOpen() end)
        if not okOpen or not open then
          InventoryUI.cleanup_preview()
        end
      end
    end

    -- 1.7.8-test6: after a scope / attachment change (SwapEngine.reequip_tick): 0.5 s after the menu closed, a gun in
    -- V's hands is holstered and drawn again with the game's own requests; a holstered gun is not touched at all.
    local pending = InventoryUI.pendingReequip
    if pending then
      InventoryUI.pendingReequip = nil
      swapEngine.queue_reequip(pending)
    end
    if swapEngine.reequipJob then
      local okR, errR = pcall(swapEngine.reequip_tick, deltaTime, in_menu())
      if not okR then
        swapEngine.reequipJob = nil
        print("[SkinChangerPlus] re-equip: step failed: " .. tostring(errR))
      end
    end
  end

  return InventoryUI
end

