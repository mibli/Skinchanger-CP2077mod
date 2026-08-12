-- ============================================================
-- swap_engine.lua - the actual item give/remove/part-transfer
-- mechanics. perform_swap() is a pure function: it takes a weapon
-- entry + target variant id explicitly and returns a result table,
-- instead of reading/writing global UI state or calling
-- refresh_inventory() itself. inventory_ui.lua owns all of that
-- orchestration; this file only knows how to execute one swap.
-- ============================================================

return function(utils, weaponData)
  local SwapEngine = {}

  local PRESERVED_STATS = {
    "Quality",
    "ItemLevel",
    "PowerLevel",
    "IsItemPlus",
    "ItemPlusDPS",
  }

  local function get_system(scriptableSystems, systemName)
    local ok, result = pcall(function()
      return scriptableSystems:Get(CName.new(systemName))
    end)

    if ok and result then
      return result
    end

    ok, result = pcall(function()
      return scriptableSystems:Get(systemName)
    end)

    if ok and result then
      return result
    end

    return nil
  end

  -- Builds a fresh game-systems context. Called at the start of
  -- every operation (refresh, swap) - nothing is cached across calls.
  function SwapEngine.get_context()
    local player = Game.GetPlayer()
    if not player then
      return nil, "The player is not available yet."
    end

    local transactionSystem = Game.GetTransactionSystem()
    local statsSystem = Game.GetStatsSystem()
    local scriptableSystems = Game.GetScriptableSystemsContainer()
    if not transactionSystem or not statsSystem or not scriptableSystems then
      return nil, "Could not resolve the required game systems."
    end

    local equipmentSystem = get_system(scriptableSystems, "EquipmentSystem")
    local modSystem = get_system(scriptableSystems, "ItemModificationSystem")
    if not equipmentSystem or not modSystem then
      return nil, "Could not resolve EquipmentSystem or ItemModificationSystem."
    end

    local playerData = equipmentSystem:GetPlayerData(player)
    if not playerData then
      return nil, "Could not resolve EquipmentSystemPlayerData."
    end

    if not playerData.GetItemInEquipSlot2 and playerData["GetItemInEquipSlot;gamedataEquipmentAreaInt32"] then
      playerData.GetItemInEquipSlot2 = playerData["GetItemInEquipSlot;gamedataEquipmentAreaInt32"]
    end

    return {
      player = player,
      ts = transactionSystem,
      ss = statsSystem,
      ssc = scriptableSystems,
      es = equipmentSystem,
      ms = modSystem,
      pd = playerData,
    }
  end

  function SwapEngine.get_inventory_items(ctx)
    local raw = { ctx.ts:GetItemList(ctx.player) }
    if #raw == 0 then
      return {}
    end

    if type(raw[#raw]) == "table" then
      return raw[#raw]
    end

    return raw
  end

  local function get_equipped_item_in_slot(playerData, slotIndex)
    local attempts = {
      function()
        return playerData:GetItemInEquipSlot2("Weapon", slotIndex)
      end,
      function()
        return playerData:GetItemInEquipSlot2(CName.new("Weapon"), slotIndex)
      end,
      function()
        return playerData:GetItemInEquipSlot2(34, slotIndex)
      end,
    }

    for _, attempt in ipairs(attempts) do
      local ok, result = pcall(attempt)
      if ok and utils.is_valid_item_id(result) then
        return result
      end
    end

    return nil
  end

  function SwapEngine.get_equipped_weapon_slots(ctx)
    local equipped = {}

    for slotIndex = 0, 2 do
      local itemID = get_equipped_item_in_slot(ctx.pd, slotIndex)
      if utils.is_valid_item_id(itemID) then
        equipped[utils.item_instance_key(itemID)] = slotIndex
      end
    end

    return equipped
  end

  local function try_unequip_item(playerData, itemID)
    local attempts = {
      function()
        return playerData:UnequipItem(itemID)
      end,
      function()
        return playerData["UnequipItem;ItemID"](playerData, itemID)
      end,
    }

    for _, attempt in ipairs(attempts) do
      local ok, result = pcall(attempt)
      if ok and result ~= false then
        return true
      end
    end

    return false
  end

  local function try_equip_item(playerData, itemID, slotIndex)
    local attempts = {
      function()
        return playerData:EquipItem(itemID)
      end,
      function()
        return playerData:EquipItem(itemID, slotIndex)
      end,
      function()
        return playerData["EquipItem;ItemID"](playerData, itemID)
      end,
    }

    for _, attempt in ipairs(attempts) do
      local ok, result = pcall(attempt)
      if ok and result ~= false then
        return true
      end
    end

    return false
  end

  local function snapshot_stats(ctx, itemData)
    local stats = {}
    local statsObjectId = itemData:GetStatsObjectID()

    for _, statName in ipairs(PRESERVED_STATS) do
      local ok, value = pcall(function()
        return ctx.ss:GetStatValue(statsObjectId, statName)
      end)

      if ok and value ~= nil then
        stats[statName] = value
      end
    end

    return stats
  end

  local function apply_stat_value(ctx, statsObjectId, statName, value)
    pcall(function()
      ctx.ss:RemoveAllModifiers(statsObjectId, statName, true)
    end)

    local okModifier, modifier = pcall(function()
      return Game["gameRPGManager::CreateStatModifier;gamedataStatTypegameStatModifierTypeFloat"](statName, "Additive", value)
    end)

    if not okModifier or not modifier then
      return false, "Could not create the modifier for " .. statName .. "."
    end

    local okApply = pcall(function()
      ctx.ss:AddSavedModifier(statsObjectId, modifier)
    end)

    if not okApply then
      return false, "Could not apply stat " .. statName .. "."
    end

    return true
  end

  -- After apply_stats, RemoveAllModifiers(true) may leave TweakDB-persistent
  -- base modifiers intact. For same-family swaps the base is identical so the
  -- math cancels; for cross-record Iconic swaps the bases differ and the
  -- resulting value is wrong. This function reads back the actual stat value
  -- and corrects it with a delta modifier so the final value matches exactly.
  local function correct_stat_after_apply(ctx, statsObjectId, statName, targetValue)
    local ok, actual = pcall(function()
      return ctx.ss:GetStatValue(statsObjectId, statName)
    end)

    if not ok or actual == nil then return end

    local delta = targetValue - actual
    if math.abs(delta) < 0.001 then return end

    local okMod, corrMod = pcall(function()
      return Game["gameRPGManager::CreateStatModifier;gamedataStatTypegameStatModifierTypeFloat"](statName, "Additive", delta)
    end)

    if okMod and corrMod then
      pcall(function()
        ctx.ss:AddSavedModifier(statsObjectId, corrMod)
      end)
    end
  end

  local function apply_stats(ctx, itemData, statSnapshot)
    local statsObjectId = itemData:GetStatsObjectID()

    for _, statName in ipairs(PRESERVED_STATS) do
      local value = statSnapshot[statName]
      if value ~= nil then
        local ok, err = apply_stat_value(ctx, statsObjectId, statName, value)
        if not ok then
          return false, err
        end
        correct_stat_after_apply(ctx, statsObjectId, statName, value)
      end
    end

    return true
  end

  function SwapEngine.snapshot_inventory_keys(ctx)
    local snapshot = {}

    for _, invItem in ipairs(SwapEngine.get_inventory_items(ctx)) do
      local itemID = invItem:GetID()
      snapshot[utils.item_instance_key(itemID)] = true
    end

    return snapshot
  end

  local function find_new_item_instance(ctx, beforeSnapshot, expectedBaseId)
    for _, invItem in ipairs(SwapEngine.get_inventory_items(ctx)) do
      local itemID = invItem:GetID()
      local key = utils.item_instance_key(itemID)
      if not beforeSnapshot[key] and utils.base_id_from_item_id(itemID) == expectedBaseId then
        return itemID
      end
    end

    return nil
  end

  local function give_item(ctx, baseId)
    local tweakId = utils.tweakdbid_from_string(baseId)
    local ok = pcall(function()
      ctx.ts:GiveItem(ctx.player, ItemID.FromTDBID(tweakId), 1)
    end)

    return ok
  end

  local function remove_item(ctx, itemID)
    local ok = pcall(function()
      ctx.ts:RemoveItem(ctx.player, itemID, 1)
    end)

    return ok
  end

  local function detach_part(ctx, weaponID, partInfo)
    if not partInfo.slotID then
      return false
    end

    local ok, result = pcall(function()
      return ctx.ms:RemoveItemPart(ctx.player, weaponID, partInfo.slotID, true)
    end)

    if not ok then
      return false
    end

    return result ~= false
  end

  local function destroy_part(ctx, weaponID, partInfo)
    if not partInfo.slotID then
      return false
    end

    local removedID = nil
    local ok, result = pcall(function()
      return ctx.ts:RemovePart(ctx.player, weaponID, partInfo.slotID)
    end)

    if ok and result then
      removedID = result
    else
      local detached = detach_part(ctx, weaponID, partInfo)
      if not detached then
        return false
      end
    end

    if removedID and utils.is_valid_item_id(removedID) then
      pcall(function()
        ctx.ts:RemoveItem(ctx.player, removedID, 1)
      end)
    else
      pcall(function()
        ctx.ts:RemoveItem(ctx.player, partInfo.itemID, 1)
      end)
    end

    return true
  end

  local function strip_baked_attachments(ctx, weaponID)
    local itemData = ctx.ts:GetItemData(ctx.player, weaponID)
    if not itemData then
      return false, "Could not read the new weapon to clean attachments."
    end

    local parts = weaponData.inspect_weapon_parts(itemData)
    if #parts.attachments == 0 then
      return true, nil, 0
    end

    local removedCount = 0
    for _, attachmentInfo in ipairs(parts.attachments) do
      if not destroy_part(ctx, weaponID, attachmentInfo) then
        return false, "Could not remove default attachment '" .. attachmentInfo.label .. "' from the target preset."
      end

      removedCount = removedCount + 1
    end

    local refreshedData = ctx.ts:GetItemData(ctx.player, weaponID)
    if not refreshedData then
      return false, "Could not re-read the new weapon after cleaning attachments."
    end

    local refreshedParts = weaponData.inspect_weapon_parts(refreshedData)
    if #refreshedParts.attachments > 0 then
      return false, "The target preset still has attachments after cleanup."
    end

    return true, nil, removedCount
  end

  local function try_install_part(ctx, weaponID, partInfo)
    local attempts = {
      function()
        return ctx.ms:InstallItemPart(ctx.player, weaponID, partInfo.itemID, partInfo.slotID)
      end,
      function()
        return ctx.ms:InstallItemPart(ctx.player, weaponID, partInfo.itemID)
      end,
      function()
        return ctx.ms:AddItemPart(ctx.player, weaponID, partInfo.itemID, partInfo.slotID)
      end,
      function()
        return ctx.ms:AddItemPart(ctx.player, weaponID, partInfo.itemID)
      end,
      function()
        return ctx.ts:InstallPart(ctx.player, weaponID, partInfo.itemID, partInfo.slotID)
      end,
      function()
        return ctx.ts:InstallPart(ctx.player, weaponID, partInfo.itemID)
      end,
    }

    for _, attempt in ipairs(attempts) do
      local ok, result = pcall(attempt)
      if ok and result ~= false then
        return true
      end
    end

    return false
  end

  local function try_install_part_by_base_id(ctx, weaponID, partInfo)
    if not partInfo or not partInfo.baseId then
      return false
    end

    local partTdbId = utils.tweakdbid_from_string(partInfo.baseId)
    if not partTdbId then
      return false
    end

    local partItemId = ItemID.FromTDBID(partTdbId)
    local attempts = {
      function()
        return ctx.ms:InstallItemPart(ctx.player, weaponID, partItemId, partInfo.slotID)
      end,
      function()
        return ctx.ms:InstallItemPart(ctx.player, weaponID, partItemId)
      end,
      function()
        return ctx.ms:AddItemPart(ctx.player, weaponID, partItemId, partInfo.slotID)
      end,
      function()
        return ctx.ms:AddItemPart(ctx.player, weaponID, partItemId)
      end,
      function()
        return ctx.ts:InstallPart(ctx.player, weaponID, partItemId, partInfo.slotID)
      end,
      function()
        return ctx.ts:InstallPart(ctx.player, weaponID, partItemId)
      end,
    }

    for _, attempt in ipairs(attempts) do
      local ok, result = pcall(attempt)
      if ok and result ~= false then
        return true
      end
    end

    return false
  end

  local function rollback_new_weapon(ctx, oldWeaponID, newWeaponID, movedParts)
    for index = #movedParts, 1, -1 do
      local partInfo = movedParts[index]
      detach_part(ctx, newWeaponID, partInfo)
      if not try_install_part(ctx, oldWeaponID, partInfo) then
        try_install_part_by_base_id(ctx, oldWeaponID, partInfo)
      end
    end

    remove_item(ctx, newWeaponID)
  end

  local function move_preserved_attachments(ctx, oldWeaponID, newWeaponID, preservedAttachments, movedParts)
    local warnings = {}

    for _, attachmentInfo in ipairs(preservedAttachments or {}) do
      if not detach_part(ctx, oldWeaponID, attachmentInfo) then
        return false, "Could not detach preserved attachment '" .. attachmentInfo.label .. "' from the original weapon."
      end

      if not try_install_part(ctx, newWeaponID, attachmentInfo) then
        -- Attachment slot not compatible with target preset; scope is already in inventory (detach returned it there)
        utils.push(warnings, attachmentInfo.label)
      else
        utils.push(movedParts, attachmentInfo)
      end
    end

    if #warnings > 0 then
      return true, "Attachment(s) left in inventory (slot not available on target): " .. table.concat(warnings, ", ")
    end

    return true
  end

  -- ------------------------------------------------------------
  -- perform_swap(weapon, targetVariantId, fromNativeBridge)
  --
  -- Pure-ish: takes everything it needs as arguments, does NOT read
  -- or write any UI/global state, does NOT call refresh_inventory.
  -- Returns a result table:
  --   { ok = bool, message = string, newWeaponKey = string|nil,
  --     rerollingCurrentVariant = bool }
  -- The caller (inventory_ui.lua) is responsible for status text,
  -- selection state, and calling refresh afterwards.
  --
  -- fromNativeBridge = true means the swap came from the reds popup
  -- (shared-storage). In that case eligibility comes from
  -- weapon.nativeEligible/nativeReason (no VARIANT_SUFFIXES model-
  -- table requirement) instead of weapon.eligible/reason.
  -- ------------------------------------------------------------
  function SwapEngine.perform_swap(weapon, targetVariantId, fromNativeBridge)
    if not weapon then
      return { ok = false, message = "Select a weapon first." }
    end

    if not targetVariantId then
      return { ok = false, message = "Select a target skin." }
    end

    local rerollingCurrentVariant = (not weapon.crafted) and targetVariantId == weapon.currentVariantId

    local gateEligible = weapon.eligible
    local gateReason = weapon.reason
    if fromNativeBridge then
      gateEligible = weapon.nativeEligible
      gateReason = weapon.nativeReason
    end

    if not gateEligible then
      return { ok = false, message = gateReason }
    end

    local ctx, err = SwapEngine.get_context()
    if not ctx then
      return { ok = false, message = err }
    end

    local oldItemData = ctx.ts:GetItemData(ctx.player, weapon.itemID)
    if not oldItemData then
      return { ok = false, message = "Could not read the original weapon." }
    end

    local parts = weaponData.inspect_weapon_parts(oldItemData)
    local eligible, reason = weaponData.classify_weapon(weapon.baseId, oldItemData, parts, not fromNativeBridge)
    if not eligible then
      return { ok = false, message = reason }
    end

    local _, preservedAttachments = weaponData.split_attachment_parts(weapon.baseId, parts.attachments)

    local statsSnapshot = snapshot_stats(ctx, oldItemData)
    local inventoryBefore = SwapEngine.snapshot_inventory_keys(ctx)
    local targetVariantName = utils.get_display_name(targetVariantId)

    if not give_item(ctx, targetVariantId) then
      return { ok = false, message = "Could not create the new weapon." }
    end

    local newWeaponID = find_new_item_instance(ctx, inventoryBefore, targetVariantId)
    if not newWeaponID then
      return { ok = false, message = "The new weapon did not appear in the inventory; the original was left untouched." }
    end

    local newItemData = ctx.ts:GetItemData(ctx.player, newWeaponID)
    if not newItemData then
      remove_item(ctx, newWeaponID)
      return { ok = false, message = "The new weapon exists, but its data could not be read; reverted." }
    end

    local stripOk, stripErr, removedAttachmentCount = strip_baked_attachments(ctx, newWeaponID)
    if not stripOk then
      remove_item(ctx, newWeaponID)
      return { ok = false, message = stripErr .. " Reverted." }
    end

    if removedAttachmentCount > 0 then
      print("[SkinChanger] removed " .. tostring(removedAttachmentCount) .. " baked attachment(s) from target preset " .. targetVariantId .. ".")
    end

    newItemData = ctx.ts:GetItemData(ctx.player, newWeaponID)
    if not newItemData then
      remove_item(ctx, newWeaponID)
      return { ok = false, message = "Could not re-read the new weapon after cleanup; reverted." }
    end

    local statsOk, statsErr = apply_stats(ctx, newItemData, statsSnapshot)
    if not statsOk then
      remove_item(ctx, newWeaponID)
      return { ok = false, message = statsErr .. " Reverted." }
    end

    local movedParts = {}

    local preservedOk, preservedErr = move_preserved_attachments(ctx, weapon.itemID, newWeaponID, preservedAttachments, movedParts)
    if not preservedOk then
      rollback_new_weapon(ctx, weapon.itemID, newWeaponID, movedParts)
      return { ok = false, message = preservedErr .. " Reverted." }
    end

    for _, modInfo in ipairs(parts.weaponMods) do
      if not detach_part(ctx, weapon.itemID, modInfo) then
        rollback_new_weapon(ctx, weapon.itemID, newWeaponID, movedParts)
        return { ok = false, message = "Could not detach mod '" .. modInfo.label .. "' from the original weapon." }
      end

      if not try_install_part(ctx, newWeaponID, modInfo) then
        try_install_part(ctx, weapon.itemID, modInfo)
        rollback_new_weapon(ctx, weapon.itemID, newWeaponID, movedParts)
        return { ok = false, message = "Could not install mod '" .. modInfo.label .. "' on the new weapon." }
      end

      utils.push(movedParts, modInfo)
    end

    if weapon.equippedSlot ~= nil then
      try_unequip_item(ctx.pd, weapon.itemID)
    end

    if not remove_item(ctx, weapon.itemID) then
      rollback_new_weapon(ctx, weapon.itemID, newWeaponID, movedParts)
      if weapon.equippedSlot ~= nil then
        try_equip_item(ctx.pd, weapon.itemID, weapon.equippedSlot)
      end
      return { ok = false, message = "Could not remove the original weapon. The old weapon was kept." }
    end

    if weapon.equippedSlot ~= nil then
      try_equip_item(ctx.pd, newWeaponID, weapon.equippedSlot)
    end

    local newWeaponKey = utils.item_instance_key(newWeaponID)

    local message
    if rerollingCurrentVariant then
      message = "Reroll completed: " .. targetVariantName
    elseif weapon.crafted then
      message = "Swap completed: " .. weapon.displayName .. " -> " .. targetVariantName .. ". Stats were preserved and the crafted weapon was converted to a preset variant."
    else
      message = "Swap completed: " .. weapon.displayName .. " -> " .. targetVariantName
    end

    return {
      ok = true,
      message = message,
      newWeaponKey = newWeaponKey,
      targetVariantId = targetVariantId,
      rerollingCurrentVariant = rerollingCurrentVariant,
    }
  end

  return SwapEngine
end
