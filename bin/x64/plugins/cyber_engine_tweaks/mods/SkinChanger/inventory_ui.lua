-- ============================================================
-- inventory_ui.lua - owns `state`, refresh_inventory, and the
-- native bridge swap entry point. Wraps swap_engine.perform_swap:
-- this file decides what happens to selection/status after a swap.
-- ============================================================

return function(utils, weaponData, swapEngine)
  local InventoryUI = {}

  local MOD_NAME = "WeaponSkinSwapper"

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
  end

  -- Called by native_bridge's onCommand callback (swap requested
  -- from the reds popup in the real inventory UI).
  function InventoryUI.swap_native(weaponKey, baseId, targetVariantId)
    InventoryUI.refresh()

    local weapon = get_weapon_entry_by_key(weaponKey)
    if not weapon and baseId and baseId ~= "" then
      weapon = get_weapon_entry_by_base_id(baseId)
    end

    if not weapon then
      set_status("error", "Native inventory request could not find the selected weapon.")
      return
    end

    local result = swapEngine.perform_swap(weapon, targetVariantId, true)
    apply_swap_result(result)
  end

  return InventoryUI
end
