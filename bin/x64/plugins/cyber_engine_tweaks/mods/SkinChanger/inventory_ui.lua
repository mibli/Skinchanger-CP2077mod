-- ============================================================
-- inventory_ui.lua - owns `state`, refresh_inventory, and all
-- ImGui drawing (they're tightly coupled, kept together on
-- purpose). Wraps swap_engine.perform_swap: this file decides
-- what happens to selection/status/refresh after a swap: the
-- engine itself does not touch UI state.
-- ============================================================

return function(utils, weaponData, swapEngine)
  local InventoryUI = {}

  local MOD_NAME = "WeaponSkinSwapper"

  local state = {
    open = false,
    overlayVisible = false,
    weapons = {},
    selectedWeaponKey = nil,
    selectedVariantId = nil,
    status = "Press Refresh to scan the inventory.",
    statusLevel = "info",
  }

  local function set_status(level, message)
    state.statusLevel = level or "info"
    state.status = message or ""
    print("[" .. MOD_NAME .. "] " .. state.status)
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

  -- Called by the ImGui "Swap Skin"/"Reroll Skin" button.
  function InventoryUI.swap_from_button()
    local weapon = get_weapon_entry_by_key(state.selectedWeaponKey)
    if not weapon then
      set_status("error", "Select a weapon first.")
      return
    end

    local result = swapEngine.perform_swap(weapon, state.selectedVariantId, false)
    apply_swap_result(result)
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

  -- ------------------------------------------------------------
  -- Debug ImGui overlay (kept per user's request). Independent of
  -- the reds popup; lists variants via the legacy VARIANT_SUFFIXES
  -- model table in weapon_data.lua.
  -- ------------------------------------------------------------

  local function draw_weapon_selector()
    local preview = "Select a weapon"
    local selectedWeapon = get_weapon_entry_by_key(state.selectedWeaponKey)
    if selectedWeapon then
      preview = selectedWeapon.displayName
      if selectedWeapon.equippedSlot ~= nil then
        preview = preview .. " [equipped " .. tostring(selectedWeapon.equippedSlot + 1) .. "]"
      end
    end

    if ImGui.BeginCombo("Weapon", preview) then
      for _, weapon in ipairs(state.weapons) do
        local label = weapon.displayName
        if weapon.equippedSlot ~= nil then
          label = label .. " [equipped " .. tostring(weapon.equippedSlot + 1) .. "]"
        end
        if weapon.crafted then
          label = label .. " [crafted]"
        end
        if not weapon.eligible then
          label = label .. " [blocked]"
        end

        local isSelected = state.selectedWeaponKey == weapon.key
        if ImGui.Selectable(label, isSelected) then
          state.selectedWeaponKey = weapon.key
          state.selectedVariantId = weaponData.pick_default_variant_id(weapon)
        end
      end

      ImGui.EndCombo()
    end
  end

  local function draw_variant_selector(weapon)
    if not weapon or not weapon.modelKey then
      ImGui.TextWrapped("No configured variants for this weapon.")
      return
    end

    local model = weaponData.variants.models[weapon.modelKey]
    if not model then
      ImGui.TextWrapped("This model does not exist in variants.lua.")
      return
    end

    local preview = "Select a skin"
    for _, variant in ipairs(model.variants) do
      if variant.id == state.selectedVariantId then
        preview = variant.label
        break
      end
    end

    if ImGui.BeginCombo("Variant", preview) then
      for _, variant in ipairs(model.variants) do
        local label = variant.label
        if variant.id == weapon.currentVariantId then
          if weapon.crafted then
            label = label .. " [crafted base]"
          else
            label = label .. " [current, reroll]"
          end
        end

        local isSelected = state.selectedVariantId == variant.id
        if ImGui.Selectable(label, isSelected) then
          state.selectedVariantId = variant.id
        end
      end

      ImGui.EndCombo()
    end
  end

  local function draw_selected_weapon_details(weapon)
    if not weapon then
      ImGui.TextWrapped("No weapon selected.")
      return
    end

    ImGui.Separator()
    ImGui.TextWrapped("BaseID: " .. weapon.baseId)
    ImGui.TextWrapped("Model: " .. weapon.modelLabel)
    if weapon.crafted then
      ImGui.TextColored(1.0, 0.84, 0.0, 1.0, "CRAFTED WEAPON WARNING")
      ImGui.PushStyleColor(ImGuiCol.Text, 1.0, 0.84, 0.0, 1.0)
      ImGui.TextWrapped("This swap keeps the weapon stats, but the result becomes a preset weapon and will no longer be identified as crafted.")
      ImGui.PopStyleColor(1)
    end
    ImGui.TextWrapped("Eligibility: " .. weapon.reason)
    ImGui.TextWrapped("Weapon Mods: " .. weaponData.describe_part_list(weapon.parts.weaponMods))
    ImGui.TextWrapped("Attachments: " .. weaponData.describe_part_list(weapon.parts.attachments))
    ImGui.TextWrapped("Internal parts: " .. weaponData.describe_part_list(weapon.parts.internalParts))
  end

  local function draw_status()
    ImGui.Separator()
    ImGui.TextWrapped("Status [" .. state.statusLevel .. "]: " .. state.status)
  end

  function InventoryUI.draw()
    if not state.open and not state.overlayVisible then
      return
    end

    ImGui.SetNextWindowPos(80, 120, ImGuiCond.FirstUseEver)
    ImGui.SetNextWindowSize(780, 460, ImGuiCond.FirstUseEver)
    local visible = ImGui.Begin("Weapon Skin Swapper")
    if visible then
      local actionLabel = "Swap Skin"
      local selectedWeapon = get_weapon_entry_by_key(state.selectedWeaponKey)
      if selectedWeapon and not selectedWeapon.crafted and state.selectedVariantId == selectedWeapon.currentVariantId then
        actionLabel = "Reroll Skin"
      end

      if ImGui.Button("Refresh") then
        InventoryUI.refresh()
      end

      ImGui.SameLine()
      if ImGui.Button(actionLabel) then
        InventoryUI.swap_from_button()
      end

      draw_weapon_selector()

      selectedWeapon = get_weapon_entry_by_key(state.selectedWeaponKey)
      draw_variant_selector(selectedWeapon)
      draw_selected_weapon_details(selectedWeapon)
      draw_status()
    end

    ImGui.End()
  end

  function InventoryUI.toggle_open()
    state.open = not state.open
    if state.open then
      InventoryUI.refresh()
    end
  end

  function InventoryUI.set_overlay_visible(visible)
    state.overlayVisible = visible
    if visible then
      InventoryUI.refresh()
    end
  end

  return InventoryUI
end
