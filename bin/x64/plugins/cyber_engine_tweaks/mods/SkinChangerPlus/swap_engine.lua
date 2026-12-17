-- ============================================================
-- swap_engine.lua - the actual item give/remove/part-transfer
-- mechanics. perform_swap() is a pure function: it takes a weapon
-- entry + target variant id explicitly and returns a result table,
-- instead of reading/writing global UI state or calling
-- refresh_inventory() itself. inventory_ui.lua owns all of that
-- orchestration; this file only knows how to execute one swap.
-- ============================================================

return function(utils, weaponData, logger)
  local function trace(message)
    if logger then logger.trace("legacy",message) else print(message) end
  end
  local function warn(message)
    if logger then logger.warn("legacy",message) else print(message) end
  end
  local SwapEngine = {}

  -- ORDER MATTERS. An iconic's Quality is not a fixed number: IconicQualityRandomization makes it from
  -- curves fed by WasItemUpgraded (workbench upgrades), RandomCurveInput, PowerLevel and LootLevel. Copying
  -- Quality first and PowerLevel after let the curves move it again - Gary's Psalm 11:6 (Tier 5++, upgraded
  -- 10 times) came out Tier 1 on 1 Oct. So every curve INPUT is copied first, and Quality / IsItemPlus last,
  -- where correct_stat_after_apply pins the final value. For a normal gun the extra stats change nothing
  -- (no curves read them) except keeping its upgrade count.
  -- ItemPlusDPS is NOT copied any more (1.5.0): the record works it out from Quality + IsItemPlus
  -- (base_weapon.tweak), which are copied, and pinning it as a fixed number held back the damage bonus when the
  -- gun's tier went up later (TIER 5++ button, workbench).
  local PRESERVED_STATS = {
    "WasItemUpgraded",
    "RandomCurveInput",
    "LootLevel",
    "PowerLevel",
    "ItemLevel",
    "Quality",
    "IsItemPlus",
  }

  -- 1.7.10-test7 (Nexus bug 1184944, SarSean: re-skinned guns dropping a tier after some loads). Markers the game's own
  -- tier/level fixers read, which the new item never had: ScalingBlocked (stash.swift ScaleStashIconicsToPlayerLevel
  -- re-tiers every StashScaling_Iconic gun without it at EVERY stash / trunk opening; player.swift TryScaleItemToPlayer
  -- re-levels a picked-up gun without it), IsItemCrafted and ItemPurchasedAtVendor (both keep RetroRescaleNonIconic-
  -- Weapons from re-rolling the tier). Copied only when the old gun had them (value 1), so nothing new is added.
  local MARKER_STATS = {
    "ScalingBlocked",
    "IsItemCrafted",
    "ItemPurchasedAtVendor",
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

  -- Game patch 2.5 (dual wield, 22 Oct 2026): EquipmentArea.Weapon has 6 slots, not 3 - the left-hand guns sit in
  -- slots 3-5 (EquipmentSystemPlayerData.IsLeftWeaponSlotIndex / GetOppositeWeaponSlotIndex; equip_area_records
  -- .tweak). Only slots 0-2 were read before, so a left-hand gun did not count as equipped: a skin change removed it
  -- and the new gun stayed in the backpack. Ask the game how many there are (locked ones too), at least 6.
  local function weapon_slot_count(playerData)
    local count = 6
    pcall(function()
      local n = playerData:GetNumberOfSlots("Weapon", true)
      if type(n) == "number" and n > count then
        count = n
      end
    end)
    return count
  end

  function SwapEngine.get_equipped_weapon_slots(ctx)
    local equipped = {}

    for slotIndex = 0, weapon_slot_count(ctx.pd) - 1 do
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

  -- 2.5 dual wield: the gun goes back into the SAME slot it came from, so a left-hand gun (slots 3-5) stays in the
  -- left hand and its pair is kept. EquipItem(itemID) alone picks a slot itself (a right-hand one), so the slot
  -- form is tried first, then checked; the old forms stay as fallbacks.
  local function in_slot(playerData, slotIndex)
    local found = nil
    pcall(function() found = playerData:GetItemInEquipSlot2("Weapon", slotIndex) end)
    return found
  end

  -- 1.6.6-test5: test4's log showed "did not land in weapon slot 0 (attempt 1/2)" on every right-hand swap -
  -- the 2-argument EquipItem call does not reach the slot overload on 2.5, and the slot-less fallback then put
  -- the gun in a FREE slot, which with a left gun equipped is the left hand (Gary, 26 Oct). Now: the slot
  -- overloads by their full names, and if the gun is still not in its slot, the game's own EquipRequest with
  -- slotIndex + equipToCurrentActiveSlot = false (what Expanded Dual Wielding uses for the left hand). The
  -- slot-less form is only the last resort when nothing could be queued.
  local function landed_in(playerData, slotIndex, itemID)
    local now = in_slot(playerData, slotIndex)
    return now ~= nil and utils.is_valid_item_id(now) and utils.item_instance_key(now) == utils.item_instance_key(itemID)
  end

  local function queue_equip_request(itemID, slotIndex)
    local ok, err = pcall(function()
      local player = Game.GetPlayer()
      local es = get_system(Game.GetScriptableSystemsContainer(), "EquipmentSystem")
      local req = EquipRequest.new()
      req.owner = player
      req.itemID = itemID
      req.slotIndex = slotIndex
      req.addToInventory = false
      pcall(function() req.equipToCurrentActiveSlot = false end)
      es:QueueRequest(req)
    end)
    if not ok then
      warn("[SkinChangerPlus] equip: could not queue an equip request: " .. tostring(err))
    end
    return ok
  end

  local function try_equip_item(playerData, itemID, slotIndex)
    if slotIndex ~= nil then
      local slotForms = {
        function() return playerData["EquipItem;ItemIDInt32BoolBool"](playerData, itemID, slotIndex, false, false) end,
        function() return playerData["EquipItem;ItemIDInt32Bool"](playerData, itemID, slotIndex, false) end,
      }
      for _, attempt in ipairs(slotForms) do
        pcall(attempt)
        if landed_in(playerData, slotIndex, itemID) then
          return true
        end
      end
      if queue_equip_request(itemID, slotIndex) then
        trace("[SkinChangerPlus] equip: queued an equip request for weapon slot " .. tostring(slotIndex))
        return true
      end
    end

    local attempts = {
      function() return playerData:EquipItem(itemID) end,
      function() return playerData["EquipItem;ItemID"](playerData, itemID) end,
    }
    for _, attempt in ipairs(attempts) do
      local ok, result = pcall(attempt)
      if ok and result ~= false then
        return true
      end
    end

    return false
  end

  -- The weapon slots as they were before a swap (slot index -> ItemID), so the whole set - right AND left
  -- hand - can be put back afterwards. 2.5 may move or drop the left gun when the right one is unequipped.
  local function snapshot_weapon_layout(playerData)
    local layout = {}
    for slotIndex = 0, weapon_slot_count(playerData) - 1 do
      local itemID = get_equipped_item_in_slot(playerData, slotIndex)
      if utils.is_valid_item_id(itemID) then
        layout[slotIndex] = itemID
      end
    end
    return layout
  end

  -- Checked from InventoryUI.tick (equip requests are handled a frame or two later): every slot that held a gun
  -- before the swap must hold the same gun (or its replacement) again. Right-hand slots first, then left.
  -- A few rounds at most; each round logs what it had to move.
  SwapEngine.pendingLayout = nil

  function SwapEngine.fix_weapon_layout(deltaTime)
    local job = SwapEngine.pendingLayout
    if not job then
      return
    end
    job.wait = job.wait - (deltaTime or 0)
    if job.wait > 0 then
      return
    end
    local ctx = SwapEngine.get_context()
    if not ctx then
      SwapEngine.pendingLayout = nil
      return
    end

    local wrong = 0
    local slots = {}
    for slotIndex in pairs(job.layout) do
      table.insert(slots, slotIndex)
    end
    table.sort(slots)

    for _, slotIndex in ipairs(slots) do
      local wanted = job.layout[slotIndex]
      local replacement = job.replace[utils.item_instance_key(wanted)]
      if replacement then
        wanted = replacement
      end
      local has = false
      pcall(function() has = ctx.ts:HasItem(ctx.player, wanted) end)
      if has and not landed_in(ctx.pd, slotIndex, wanted) then
        wrong = wrong + 1
        if job.round >= 1 then
          -- still not there after a queued request: it may sit in another slot - take it out first
          local equippedNow = SwapEngine.get_equipped_weapon_slots(ctx)
          if equippedNow[utils.item_instance_key(wanted)] ~= nil then
            try_unequip_item(ctx.pd, wanted)
          end
        end
        trace("[SkinChangerPlus] weapon slots: putting a gun back into slot " .. tostring(slotIndex)
          .. " (round " .. tostring(job.round + 1) .. ")")
        queue_equip_request(wanted, slotIndex)
      end
    end

    job.round = job.round + 1
    if wrong == 0 or job.round >= 4 then
      if wrong > 0 then
        warn("[SkinChangerPlus] weapon slots: " .. tostring(wrong) .. " gun(s) still not in their old slot")
      end
      SwapEngine.pendingLayout = nil
    else
      job.wait = 0.25
    end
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

    -- markers (1.7.10-test7): kept apart so apply_stats can copy only the ones the old gun really had
    stats.markers = {}
    for _, statName in ipairs(MARKER_STATS) do
      local ok, value = pcall(function()
        return ctx.ss:GetStatValue(statsObjectId, statName)
      end)
      if ok and type(value) == "number" and value > 0.5 then
        stats.markers[statName] = value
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

    -- markers first (1.7.10-test7); a failure here is logged, never stops the swap
    for statName, value in pairs(statSnapshot.markers or {}) do
      local okMarker = apply_stat_value(ctx, statsObjectId, statName, value)
      if okMarker then
        correct_stat_after_apply(ctx, statsObjectId, statName, value)
      else
        warn("[SkinChangerPlus] could not copy " .. statName .. " to the new item")
      end
    end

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

  -- With a seed we know exactly which item we asked for, so match on it as well:
  -- two guns of the same record differing only in seed are different looks.
  local function find_new_item_instance(ctx, beforeSnapshot, expectedBaseId, expectedSeed)
    local fallback = nil

    for _, invItem in ipairs(SwapEngine.get_inventory_items(ctx)) do
      local itemID = invItem:GetID()
      local key = utils.item_instance_key(itemID)
      if not beforeSnapshot[key] and utils.base_id_from_item_id(itemID) == expectedBaseId then
        if expectedSeed == nil or expectedSeed == 0 then
          return itemID
        end

        local okSeed, seed = pcall(function() return itemID.rng_seed end)
        if okSeed and tostring(seed) == tostring(expectedSeed) then
          return itemID
        end

        fallback = fallback or itemID
      end
    end

    return fallback
  end

  -- The game picks which look a skin gets from the item's rng_seed, so a plain
  -- GiveItem(ItemID.FromTDBID(...)) rolls a new look every time. Building the
  -- ItemID with the seed the user actually chose makes one grid cell always
  -- produce the same gun. Without a seed we fall back to the old behaviour.
  local function build_item_id(tweakId, seed)
    -- 0 means "the record already decides the look" (a pinned record from the mod's
    -- tweak file), so let the game make the item normally.
    if seed == nil or seed == 0 then
      return ItemID.FromTDBID(tweakId)
    end

    local attempts = {
      function() return ItemID.new(tweakId, seed) end,
      function() return ItemID.new(tweakId, seed, 0, 0) end,
      function()
        local id = ItemID.FromTDBID(tweakId)
        id.rng_seed = seed
        return id
      end,
    }

    for _, attempt in ipairs(attempts) do
      local ok, id = pcall(attempt)
      if ok and id ~= nil then
        local okSeed, actual = pcall(function() return id.rng_seed end)
        if okSeed and tostring(actual) == tostring(seed) then
          return id
        end
      end
    end

    return nil
  end

  local function give_item(ctx, baseId, seed)
    local tweakId = utils.tweakdbid_from_string(baseId)
    local itemId = build_item_id(tweakId, seed)
    if itemId == nil then
      return false
    end

    local ok = pcall(function()
      ctx.ts:GiveItem(ctx.player, itemId, 1)
    end)

    -- 1.7.8-test3: a look made on demand (on_demand.lua) is remembered so it is made again at the next start
    if ok and SwapEngine.onGive then
      pcall(SwapEngine.onGive, baseId)
    end

    return ok
  end

  -- 1.7.2: "Weapon Skin Icons" (Nexus 35480, optional) swaps a freshly added gun of a vanilla record for one of
  -- its own records in a random look 0.2 s later. Called straight after our new gun appears, this tells it the
  -- gun is ours so it leaves it alone (core/WeaponSkinIconsCompat.reds). Does nothing without that mod.
  local function protect_from_other_mods(itemID)
    if not itemID then
      return
    end
    pcall(function()
      local service = Game.GetScriptableServiceContainer():GetService(CName.new("SCPWsiCompatService"))
      if service then
        service:Protect(itemID)
      end
    end)
  end

  local function remove_item(ctx, itemID)
    local ok = pcall(function()
      ctx.ts:RemoveItem(ctx.player, itemID, 1)
    end)

    return ok
  end

  -- keepEntity (1.7.8-test9): do not rebuild the gun's model for this removal - the game's own part swap does exactly
  -- this (itemModificationSystem.swift SwapItemPart: RemoveItemPart(..., false) then InstallItemPart, whose
  -- ForcePartInSlot rebuilds it once). Used by the scope swap, where the new part goes on straight after.
  local function detach_part(ctx, weaponID, partInfo, keepEntity)
    if not partInfo.slotID then
      return false
    end

    local ok, result = pcall(function()
      return ctx.ms:RemoveItemPart(ctx.player, weaponID, partInfo.slotID, not keepEntity)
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
    -- 1.7.7: a hidden sight part the record fits (Preset_Kenshin_Spy's KenshinSpy_scope) goes too, so the old gun's
    -- real scope can move into the Scope slot without pushing it into the backpack; sync_hidden_sight puts the right
    -- one back at the end of the swap.
    local baked = {}
    for _, p in ipairs(parts.attachments) do utils.push(baked, p) end
    for _, p in ipairs(parts.hiddenParts or {}) do utils.push(baked, p) end
    if #baked == 0 then
      return true, nil, 0
    end

    local removedCount = 0
    for _, attachmentInfo in ipairs(baked) do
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

  -- 1.7.8-test8 ROOK SILENCER (Gary's test7, 14 Nov). The Rook's record fits a hidden silencer, Items.Rook_Silencer
  -- (DummyPart, AttachmentSlots.PowerModule - preset_base_lexington.tweak), and every look record of the Rook
  -- (Items.SCPI_/SCPJ_Preset_Lexington_Rook__<look>) inherits it from Items.Preset_Lexington_Rook. So the silencer
  -- stayed on in every look and the muzzle slot never opened, while the x-MOD2's looks (no such part) offered
  -- muzzles. Since test5 it is an internal part (weapon_data.lua), so nothing moves it; here the NEW gun loses it
  -- unless it wears the Rook look itself: the Rook record ("Original", no "__") or a "__original" / "__rook" look.
  -- Destroyed, never put in the backpack (it is a hidden part). A muzzle the old gun had then moves across as usual.
  function SwapEngine.drop_rook_silencer(ctx, weaponID, targetVariantId)
    local name = tostring(targetVariantId or "")
    local look = string.match(name, "__([^_].*)$")
    if look == nil or look == "original" or look == "rook" then
      return false
    end
    local itemData = ctx.ts:GetItemData(ctx.player, weaponID)
    if not itemData then
      return false
    end
    for _, p in ipairs(weaponData.inspect_weapon_parts(itemData).internalParts) do
      if p.baseId == "Items.Rook_Silencer" then
        local ok = destroy_part(ctx, weaponID, p)
        trace("[SkinChangerPlus] Rook silencer: " .. name .. " is not the Rook look - built-in silencer "
          .. (ok and "removed, the muzzle slot is free" or "could NOT be removed"))
        return ok
      end
    end
    return false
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

  -- The game keeps favourites as a list of ItemIDs in UIScriptableSystem (uiScriptableSystem.swift:
  -- m_playerFavouriteItems, set through UIScriptableSystemSetItemPlayerFavourite). A swap makes a new
  -- item, so the star was lost on every skin change (Gary, 29 Sep). Move it to the new gun.
  local function carry_favourite(ctx, oldWeaponID, newWeaponID)
    local ok, err = pcall(function()
      local ui = get_system(ctx.ssc, "UIScriptableSystem")
      if not ui or not ui:IsItemPlayerFavourite(oldWeaponID) then
        return
      end
      local add = UIScriptableSystemSetItemPlayerFavourite.new()
      add.itemID = newWeaponID
      add.favourite = true
      ui:QueueRequest(add)
      local drop = UIScriptableSystemSetItemPlayerFavourite.new()
      drop.itemID = oldWeaponID
      drop.favourite = false
      ui:QueueRequest(drop)
    end)
    if not ok then
      warn("[SkinChangerPlus] could not carry the favourite mark: " .. tostring(err))
    end
  end

  -- Enhanced Craft (optional, Nexus 4378) keeps custom weapon names per ItemID in its own system. The swap makes a
  -- new item, so copy the name to the new ID. Without Enhanced Craft get_system returns nil and this does nothing.
  local function carry_custom_name(ctx, oldWeaponID, newWeaponID)
    local ok, err = pcall(function()
      local ec = get_system(ctx.ssc, "EnhancedCraft.System.EnhancedCraftSystem")
      if not ec or not ec:HasCustomName(oldWeaponID) or ec:HasCustomName(newWeaponID) then
        return
      end
      local name = ec:GetCustomName(oldWeaponID)
      if name and name ~= "" then
        ec:AddCustomName(newWeaponID, name)
      end
    end)
    if not ok then
      warn("[SkinChangerPlus] could not carry the Enhanced Craft name: " .. tostring(err))
    end
  end

  -- 1.7.8-test9: an attachment went to the backpack because the new gun's own built-in part sits in that slot
  local movedToBackpackBuiltIn = false
  SwapEngine.moved_for_built_in = function() return movedToBackpackBuiltIn end

  local function move_preserved_attachments(ctx, oldWeaponID, newWeaponID, preservedAttachments, movedParts)
    local warnings = {}
    movedToBackpackBuiltIn = false

    -- 1.7.8-test9 (Gary's test8: Rook RESTORE DEFAULT with his own silencer fitted kept that silencer and lost the
    -- built-in one): the install below is ForcePartInSlot, which REPLACES whatever is in the slot - here the Rook record's
    -- own hidden Items.Rook_Silencer. A slot the new gun already fills with a built-in (internal) part is left alone:
    -- the old gun's attachment goes to the backpack and the player is told (status.silencer_moved).
    local builtInSlots = {}
    pcall(function()
      for _, p in ipairs(weaponData.inspect_weapon_parts(ctx.ts:GetItemData(ctx.player, newWeaponID)).internalParts) do
        builtInSlots[p.slotLabel or ""] = p.baseId
      end
    end)

    for _, attachmentInfo in ipairs(preservedAttachments or {}) do
      if not detach_part(ctx, oldWeaponID, attachmentInfo) then
        return false, "Could not detach preserved attachment '" .. attachmentInfo.label .. "' from the original weapon."
      end

      local builtIn = builtInSlots[attachmentInfo.slotLabel or ""]
      if builtIn then
        trace("[SkinChangerPlus] " .. tostring(attachmentInfo.baseId) .. " moved to the backpack - the new gun has its own "
          .. tostring(builtIn) .. " in " .. tostring(attachmentInfo.slotLabel))
        movedToBackpackBuiltIn = true
        utils.push(warnings, attachmentInfo.label)
      elseif not try_install_part(ctx, newWeaponID, attachmentInfo) then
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

  SwapEngine.detach_part = detach_part

  -- ------------------------------------------------------------
  -- 1.7.7 BUILT-IN SIGHTS (jared91124557, 9 Nov: Ambition on a JKE-X2 aimed down the iron sights)
  --
  -- A few looks have a sight built into the model (Kenshin "spy" = Ambition, Grad panam/buck/scav/soviet, Nekomata
  -- breakthrough, Lexington rook/wilson, MA70 + Achilles xmod2, Tactician headsman, Overture cassidy). The game's own
  -- iconic with that look carries a HIDDEN part in its Scope slot (DummyPart / HideInUI), and that part moves the aim
  -- point up to the built-in sight. After every gun swap - a look, UNDO / REDO, RESTORE DEFAULT, the Krausser bonus,
  -- Prepare to uninstall - this makes the new gun's Scope slot match its look (SCPHiddenSights.PartFor, reds):
  --   * the look needs a part: a real scope in the Scope slot goes to the backpack (never lost - Gary's choice), then
  --     the game's own hidden part is made and fitted;
  --   * the look needs none: any hidden part on the gun is destroyed (never the backpack).
  -- Hidden parts are never carried across a swap (weapon_data.lua: parts.hiddenParts), so the old gun's one goes with it.
  -- Runs once the swap can no longer be rolled back; a failure here only logs - the swap itself stands.
  -- Returns a short note for the log, or nil when there was nothing to do.
  -- ------------------------------------------------------------
  local SCOPE_SLOT = "AttachmentSlots.Scope"

  -- 1.7.7-test2: movedScope = a real scope went to the backpack (and stayed there) - the caller tells the player
  local movedScope = false
  -- 1.7.7-test5: scopeElsewhere = the scope to refit is on another gun now - the caller tells the player
  local scopeElsewhere = false

  -- 1.7.7-test5 AUTO-REFIT (Gary, 10 Nov): the gun is leaving its built-in-sight look. The EXACT scope item that look
  -- moved to the backpack (SCPExtrasSystem.NoteSightScope, saved with the gun) goes back on - only if it is still loose
  -- in the backpack. On another gun: left there, the player is told. Gone (sold / dismantled / dropped): nothing.
  -- quiet (Prepare to uninstall): no refit. The memory is dropped in every case.
  local function refit_moved_scope(ctx, weaponID, parts, notes, quiet)
    local extras = get_system(ctx.ssc, "SCPExtrasSystem")
    if not extras then
      return
    end
    local okHas, has = pcall(function() return extras:HasSightScope(weaponID) end)
    if not okHas or not has then
      return
    end
    local scopeID = extras:SightScopeOf(weaponID)
    extras:ClearSightScope(weaponID)
    local scopeName = tostring(utils.base_id_from_item_id(scopeID))
    if quiet then
      utils.push(notes, "moved scope " .. scopeName .. " left in the backpack (uninstall)")
      return
    end
    for _, attachment in ipairs(parts.attachments) do
      if attachment.slotLabel == SCOPE_SLOT then
        utils.push(notes, "Scope slot already holds " .. tostring(attachment.baseId) .. " - " .. scopeName .. " not refitted")
        return
      end
    end
    local wanted = utils.item_instance_key(scopeID)
    local own = utils.item_instance_key(weaponID)
    for _, data in ipairs(SwapEngine.get_inventory_items(ctx)) do
      if utils.has_tag(data, "Weapon") then
        local okId, gunID = pcall(function() return data:GetID() end)
        if okId and utils.item_instance_key(gunID) ~= own then
          for _, part in ipairs(weaponData.inspect_weapon_parts(data).attachments) do
            if part.itemID and utils.item_instance_key(part.itemID) == wanted then
              scopeElsewhere = true
              utils.push(notes, scopeName .. " is on " .. tostring(utils.base_id_from_item_id(gunID)) .. " now - left there")
              return
            end
          end
        end
      end
    end
    local okLoose, loose = pcall(function() return ctx.ts:HasItem(ctx.player, scopeID) end)
    if not okLoose or not loose then
      utils.push(notes, scopeName .. " no longer in the backpack - nothing refitted")
      return
    end
    if try_install_part(ctx, weaponID, { itemID = scopeID, slotID = utils.tweakdbid_from_string(SCOPE_SLOT) }) then
      utils.push(notes, "refitted " .. scopeName .. " from the backpack")
    else
      utils.push(notes, "could not refit " .. scopeName .. " - it stays in the backpack")
    end
  end

  -- 1.7.8-test6 (immo7etsu, 14 Nov, x-MOD2 Lexington = Items.Preset_Lexington_Shooting_Competition: "when returning to
  -- the original skin, the sight is gone, but there is a slot for a sight"). A second opinion from Lua when the reds
  -- side says "no hidden sight" for a record that is the game's gun itself (or one of our records with no look of its
  -- own, e.g. Items.SCPJ_X__original): its own slotPartListPreset is read here, and a Scope-slot entry that is one of
  -- the game's 13 hidden sights wins. So "Original" always gets the gun's OWN built-in sight back.
  local function own_preset_sight(recordId)
    if not recordId or recordId == "" then
      return nil
    end
    local found = nil
    pcall(function()
      if utils.starts_with(recordId, "Items.SCP") then
        local app = TweakDB:GetFlat(recordId .. ".appearanceName")
        local appStr = app and tostring(Game.NameToString and Game.NameToString(app) or app) or ""
        if appStr ~= "" and appStr ~= "None" then
          return                      -- one of our look records: its look decides (reds ForLook)
        end
      end
      local list = TweakDB:GetFlat(recordId .. ".slotPartListPreset")
      if type(list) ~= "table" then
        return
      end
      local scope = TweakDBID.new("AttachmentSlots.Scope")
      local function same(a, b)
        return a ~= nil and b ~= nil and a.hash == b.hash and a.length == b.length
      end
      for _, element in ipairs(list) do
        local slot = TweakDB:GetFlat(TweakDBID.new(element, ".slot"))
        if same(slot, scope) then
          local part = TweakDB:GetFlat(TweakDBID.new(element, ".itemPartPreset"))
          for name, _ in pairs(weaponData.KNOWN_HIDDEN_SIGHTS or {}) do
            if same(part, TweakDBID.new(name)) then
              found = name
              return
            end
          end
        end
      end
    end)
    return found
  end
  SwapEngine.own_preset_sight = own_preset_sight

  local function sync_hidden_sight(ctx, weaponID, recordId, quiet)
    movedScope = false
    scopeElsewhere = false
    local okWant, want = pcall(function() return SCPHiddenSights.PartFor(recordId) end)
    if not okWant or type(want) ~= "string" then
      -- the reds side is not running (another mod's script compile error): leave the gun exactly as it is
      return nil
    end
    if want == "" then
      local own = own_preset_sight(recordId)
      if own then
        trace("[SkinChangerPlus] built-in sight: " .. tostring(recordId) .. " - the reds check found none, its own preset fits "
          .. own .. " - using that")
        want = own
      end
    end
    trace("[SkinChangerPlus] built-in sight check: " .. tostring(recordId) .. " needs " .. (want ~= "" and want or "no hidden sight"))
    local itemData = ctx.ts:GetItemData(ctx.player, weaponID)
    if not itemData then
      return "could not read the gun"
    end
    local parts = weaponData.inspect_weapon_parts(itemData)
    local notes = {}
    local have = nil
    for _, hidden in ipairs(parts.hiddenParts) do
      if want ~= "" and hidden.baseId == want and not have then
        have = hidden
      else
        if destroy_part(ctx, weaponID, hidden) then
          utils.push(notes, "removed hidden " .. tostring(hidden.baseId))
        else
          utils.push(notes, "could not remove hidden " .. tostring(hidden.baseId))
        end
      end
    end
    if want == "" then
      -- 1.7.7-test5: leaving a built-in-sight look puts back the scope it moved (if it still can)
      local okRefit, refitErr = pcall(refit_moved_scope, ctx, weaponID, parts, notes, quiet)
      if not okRefit then
        utils.push(notes, "refit failed: " .. tostring(refitErr))
      end
      return #notes > 0 and table.concat(notes, ", ") or nil
    end
    if have then
      return #notes > 0 and table.concat(notes, ", ") or nil
    end

    -- a real scope in the Scope slot (not the rail) makes room: off the gun, into the backpack
    local realScope = nil
    for _, attachment in ipairs(parts.attachments) do
      if attachment.slotLabel == SCOPE_SLOT then
        realScope = attachment
      end
    end
    if realScope then
      if not detach_part(ctx, weaponID, realScope) then
        utils.push(notes, "could not take " .. tostring(realScope.baseId) .. " off - hidden " .. want .. " not fitted")
        return table.concat(notes, ", ")
      end
      utils.push(notes, tostring(realScope.baseId) .. " moved to the backpack")
      movedScope = true
      -- 1.7.7-test5: remember that exact item for the refit when the gun leaves this look
      pcall(function()
        local extras = get_system(ctx.ssc, "SCPExtrasSystem")
        if extras then
          extras:NoteSightScope(weaponID, realScope.itemID)
        end
      end)
    end
    local function put_scope_back()
      if realScope and not try_install_part(ctx, weaponID, realScope) then
        try_install_part_by_base_id(ctx, weaponID, realScope)
      end
      if realScope then
        pcall(function()
          local extras = get_system(ctx.ssc, "SCPExtrasSystem")
          if extras then
            extras:ClearSightScope(weaponID)
          end
        end)
      end
      movedScope = false
    end

    local before = SwapEngine.snapshot_inventory_keys(ctx)
    if not give_item(ctx, want, nil) then
      put_scope_back()
      utils.push(notes, "could not make " .. want)
      return table.concat(notes, ", ")
    end
    local partID = find_new_item_instance(ctx, before, want, nil)
    if not partID then
      put_scope_back()
      utils.push(notes, want .. " did not appear")
      return table.concat(notes, ", ")
    end
    local slotID = utils.tweakdbid_from_string(SCOPE_SLOT)
    if not try_install_part(ctx, weaponID, { itemID = partID, slotID = slotID }) then
      remove_item(ctx, partID)          -- a hidden part never stays in the backpack
      put_scope_back()
      utils.push(notes, "could not fit " .. want)
      return table.concat(notes, ", ")
    end
    utils.push(notes, "fitted hidden " .. want)
    return table.concat(notes, ", ")
  end
  SwapEngine.sync_hidden_sight = sync_hidden_sight
  function SwapEngine.sync_moved_scope() return movedScope end      -- for tests

  -- 1.7.5 PREPARE TO UNINSTALL: a LOOSE item (a scope in the backpack) on one of our look records becomes the game's
  -- own record: the new item is made first and gets the old one's tier, and only then is the old one removed.
  -- Returns the new ItemID, or nil and why.
  function SwapEngine.convert_loose_item(ctx, itemID, targetId, stage, cancel)
    local oldData = ctx.ts:GetItemData(ctx.player, itemID)
    if not oldData then
      return nil, "could not read it"
    end
    local statsSnapshot = snapshot_stats(ctx, oldData)
    local before = SwapEngine.snapshot_inventory_keys(ctx)
    if not give_item(ctx, targetId, nil) then
      return nil, "could not make " .. tostring(targetId)
    end
    local newID = find_new_item_instance(ctx, before, targetId, nil)
    if not newID then
      return nil, tostring(targetId) .. " did not appear"
    end
    local newData = ctx.ts:GetItemData(ctx.player, newID)
    local okStats, statsErr
    if newData then okStats, statsErr = apply_stats(ctx, newData, statsSnapshot) end
    if not okStats or not stage or not cancel then
      remove_item(ctx, newID)
      return nil, statsErr or "could not preserve legacy scope"
    end
    local ok, saved = pcall(stage, newID)
    if not ok or not saved or not remove_item(ctx, itemID) or ctx.ts:HasItem(ctx.player, itemID) then
      pcall(cancel, newID)
      remove_item(ctx, newID)
      return nil, "legacy scope kept: could not commit replacement"
    end
    return newID
  end

  -- The iconic record a gun IS, or nil for a plain gun. One of our SCPI_ looks maps back to its iconic
  -- ("Items.SCPI_Preset_Overture_Kerry__neon1" -> "Items.Preset_Overture_Kerry"); a vanilla gun counts when
  -- the game tags it iconic.
  -- Items.SCPJ_ = the same iconic with the Krausser bonus (1 Oct 2026), "__original" = in its own look.
  function SwapEngine.iconic_original(baseId, itemData)
    -- (SCPJ2_ / SCPJ3_ are backup names for a few bonus records whose first name hit a TweakDB hash collision)
    for _, pattern in ipairs({ "^Items%.SCPI_(.+)__.-$", "^Items%.SCPJ%d*_(.+)__.-$" }) do
      local name = string.match(baseId or "", pattern)
      if name then
        return "Items." .. name
      end
    end
    if itemData and (utils.has_tag(itemData, "IconicWeapon") or utils.has_tag(itemData, "Iconic")) then
      return baseId
    end
    -- 1.7.5: Give 'Em Guns' copy of an ICONIC modded gun has IconicWeapon taken off; it is still that gun, so it may
    -- wear that gun's own looks (Items.SCPI_X__<look>) - same as the picker (WeaponSkinChanger.reds CaptureSelectionFrom).
    local origin = string.match(baseId or "", "^GiveEmGuns%.(Items%.[^%.]+)$")
    if origin and SwapEngine.record_exists(origin) then
      local tags = nil
      pcall(function() tags = TweakDB:GetFlat(origin .. ".tags") end)
      for _, t in ipairs(tags or {}) do
        local ok, s = pcall(function() return Game.NameToString(t) end)
        if (ok and s == "IconicWeapon") or tostring(t) == "IconicWeapon" or string.find(tostring(t), "IconicWeapon", 1, true) then
          return origin
        end
      end
    end
    return nil
  end

  -- ------------------------------------------------------------
  -- migrate_legacy_weapon: confirmed, one-way record conversion only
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
  function SwapEngine.migrate_legacy_weapon(weapon, targetVariantId, targetSeed, stage, cancel)
    if not weapon or not (weapon.baseId or ""):match("^Items%.SCP%u?%d*_")
      or not (targetVariantId or ""):match("^Items%.Preset_")
      or type(stage) ~= "function" or type(cancel) ~= "function" then
      return { ok = false, message = "Only confirmed legacy-to-vanilla migrations may replace a weapon." }
    end
    local fromNativeBridge = true
    if not weapon then
      return { ok = false, message = "Select a weapon first." }
    end

    if not targetVariantId then
      return { ok = false, message = "Select a target skin." }
    end

    -- 1.7.8-cwc-test1 PUBLIC SIGNAL: why this swap runs ("undo" / "redo" / "uninstall"; set by the caller just before,
    -- "swap" otherwise - the reds side then names it from what the picker sent). Taken once, so it never sticks.
    local signalReason = "uninstall" -- existing replacement API reason for compatibility

    -- Picking the same cell twice is no longer a reroll: the seed pins the look.
    local rerollingCurrentVariant = (not weapon.crafted) and targetVariantId == weapon.currentVariantId and targetSeed == nil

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

    -- An iconic (or x-MOD2) gun may only become itself in another look: one of its own Items.SCPI_ records
    -- (or Items.SCPJ_ - the same with the Krausser bonus),
    -- or its original record ("Original"). Anything else would trade its stats and ability for another
    -- weapon's. A plain gun never becomes an SCPI_ record. The picker only offers these; this is the guard.
    local iconicOriginal = SwapEngine.iconic_original(weapon.baseId, oldItemData)
    if iconicOriginal then
      local ownPrefix = "Items.SCPI_" .. string.sub(iconicOriginal, 7) .. "__"
      local bonusRest = string.match(targetVariantId, "^Items%.SCPJ%d*_(.+)$")
      local ownBonus = bonusRest ~= nil and utils.starts_with(bonusRest, string.sub(iconicOriginal, 7) .. "__")
      -- 1.7.5-test8: back from one of its looks to the Give 'Em Guns copy it was ("GiveEmGuns.Items.X") - RESTORE DEFAULT,
      -- the "Original" cell, UNDO - only when that copy is what this gun wore before its first skin change (saved
      -- original look). Test7 blocked this ("An iconic weapon can only change to its own looks").
      local backToGeg = false
      if targetVariantId == "GiveEmGuns." .. iconicOriginal then
        pcall(function()
          local extras = get_system(ctx.ssc, "SCPExtrasSystem")
          backToGeg = extras ~= nil and extras:OriginalLook(weapon.itemID) == targetVariantId
        end)
      end
      if targetVariantId ~= iconicOriginal and targetVariantId ~= weapon.baseId and not backToGeg and not utils.starts_with(targetVariantId, ownPrefix) and not ownBonus then
        return { ok = false, message = "An iconic weapon can only change to its own looks." }
      end
    elseif utils.starts_with(targetVariantId, "Items.SCPI_") or utils.starts_with(targetVariantId, "Items.SCPJ") then
      return { ok = false, message = "That look belongs to an iconic weapon." }
    end

    local _, preservedAttachments = weaponData.split_attachment_parts(weapon.baseId, parts.attachments)

    -- An ItemID is record + seed, so asking for the version the gun already wears
    -- means asking the game to duplicate an item it already has: GiveItem quietly
    -- does nothing and the old code then reported "the new weapon did not appear".
    if targetSeed ~= nil and targetSeed ~= 0 and targetVariantId == weapon.baseId then
      local okSeed, currentSeed = pcall(function() return weapon.itemID.rng_seed end)
      if okSeed and tostring(currentSeed) == tostring(targetSeed) then
        return {
          ok = true,
          message = "This gun already wears " .. utils.get_display_name(targetVariantId) .. " (that version). Nothing to change.",
          newWeaponKey = utils.item_instance_key(weapon.itemID),
          targetVariantId = targetVariantId,
          rerollingCurrentVariant = false,
          unchanged = true,
        }
      end
    end

    local statsSnapshot = snapshot_stats(ctx, oldItemData)
    -- 1.7.3 (DuxBarbarorum, 29 Oct: a skin change "removes" mod slots): the gun's own open mod slots before the
    -- swap, so the end of the swap can check the new gun has the same and write both numbers to extras.txt.
    local ownSlotsBefore = -1
    pcall(function()
      local extras = get_system(ctx.ssc, "SCPExtrasSystem")
      if extras then
        ownSlotsBefore = extras:OwnModSlots(weapon.itemID)
      end
    end)
    local inventoryBefore = SwapEngine.snapshot_inventory_keys(ctx)
    local targetVariantName = utils.get_display_name(targetVariantId)

    if not give_item(ctx, targetVariantId, targetSeed) then
      return { ok = false, message = "Could not create the new weapon." }
    end

    local newWeaponID = find_new_item_instance(ctx, inventoryBefore, targetVariantId, targetSeed)
    if not newWeaponID then
      return { ok = false, message = "The new weapon did not appear in the inventory; the original was left untouched." }
    end
    protect_from_other_mods(newWeaponID)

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
      trace("[SkinChanger] removed " .. tostring(removedAttachmentCount) .. " baked attachment(s) from target preset " .. targetVariantId .. ".")
    end

    -- 1.7.8-test8 ROOK SILENCER (Gary's test7): the built-in silencer belongs to the Rook LOOK only.
    pcall(function() SwapEngine.drop_rook_silencer(ctx, newWeaponID, targetVariantId) end)

    newItemData = ctx.ts:GetItemData(ctx.player, newWeaponID)
    if not newItemData then
      remove_item(ctx, newWeaponID)
      return { ok = false, message = "Could not re-read the new weapon after cleanup; reverted." }
    end

    -- 1.7.10-test8 (Nexus bug 1184944, SarSean 5 Dec: Raiju dropped to Tier 1 the moment a look was applied). The new
    -- gun is a NEW item, so the game runs its pick-up fixers on it a moment after this swap (player.swift
    -- OnItemAddedToInventory -> SetIconicWeaponsTier). On an iconic whose upgrade count is below 1 that one rewrites the
    -- tier: count + Quality x 2, Quality - count / 2, and IsItemPlus taken off and rebuilt from a curve - our pinned tier
    -- is gone. The game's own rule for iconics is upgrade count = Quality x 2 + IsItemPlus (that fixer, the workbench,
    -- RPGManager.GetItemTierForUpgrades), so an iconic that arrives without a count gets that one: the fixer then
    -- leaves the new gun alone. Quality / IsItemPlus are pinned after it as before, so the tier itself does not move.
    if utils.has_tag(newItemData, "IconicWeapon") and (statsSnapshot.WasItemUpgraded or 0) < 0.5
        and statsSnapshot.Quality ~= nil then
      local count = math.floor(statsSnapshot.Quality + 0.5) * 2 + math.floor((statsSnapshot.IsItemPlus or 0) + 0.5)
      count = math.max(0, math.min(10, count))
      if count >= 1 then
        trace("[SkinChangerPlus] iconic without an upgrade count: count set to " .. tostring(count) .. " (its tier) so the game's pick-up fixer leaves it alone")
        statsSnapshot.WasItemUpgraded = count
      end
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

    -- An iconic's own mod (its ability) sits in an Iconic* slot. The new gun is the same iconic record and
    -- arrives with its own copy there, so moving the old one across would fail or leave a duplicate.
    local newSlotsFilled = {}
    local newPartsNow = weaponData.inspect_weapon_parts(ctx.ts:GetItemData(ctx.player, newWeaponID))
    for _, p in ipairs(newPartsNow.weaponMods) do
      newSlotsFilled[p.slotLabel or ""] = true
    end

    for _, modInfo in ipairs(parts.weaponMods) do
      local iconicSlot = string.find(string.lower(modInfo.slotLabel or ""), "iconic", 1, true) ~= nil
      if iconicSlot and newSlotsFilled[modInfo.slotLabel or ""] then
        trace("[SkinChanger] kept the new gun's own iconic mod in " .. tostring(modInfo.slotLabel) .. "; the old one goes with the old gun.")
      else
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
    end

    -- 1.7.3: the gun's own mod slots open with its tier (Quality: mod 1 from Uncommon, mod 2 from Rare). Read the
    -- tier back now that everything is on the new gun; if anything moved it, pin it again so the slots match.
    -- 1.7.10-test8: all three tier values (upgrade count, Quality, IsItemPlus), not only Quality - the tier guard
    -- remembers what the new gun has at the end of this swap (AfterSkinChange -> NoteTier), so it must be the old gun's.
    if statsSnapshot.Quality ~= nil then
      pcall(function()
        local sid = ctx.ts:GetItemData(ctx.player, newWeaponID):GetStatsObjectID()
        local drift = false
        for _, statName in ipairs({ "WasItemUpgraded", "Quality", "IsItemPlus" }) do
          local want = statsSnapshot[statName]
          local now = ctx.ss:GetStatValue(sid, statName)
          if want ~= nil and now ~= nil and math.abs(now - want) > 0.001 then
            warn("[SkinChangerPlus] tier drifted on the new gun: " .. statName .. " " .. tostring(now) .. ", was " .. tostring(want))
            drift = true
          end
        end
        if drift then
          for _, statName in ipairs({ "WasItemUpgraded", "Quality", "IsItemPlus" }) do
            local want = statsSnapshot[statName]
            if want ~= nil then
              apply_stat_value(ctx, sid, statName, want)
              correct_stat_after_apply(ctx, sid, statName, want)
            end
          end
          trace("[SkinChangerPlus] tier pinned again on the new gun")
        end
      end)
    end

    -- Persist the cosmetic on the replacement before destroying the legacy item.
    local okStage, staged = pcall(stage, newWeaponID)
    if not okStage or not staged then
      pcall(cancel, newWeaponID)
      rollback_new_weapon(ctx, weapon.itemID, newWeaponID, movedParts)
      return { ok = false, message = "Could not save legacy finish; original weapon kept." }
    end

    local weaponLayout = nil
    if weapon.equippedSlot ~= nil then
      weaponLayout = snapshot_weapon_layout(ctx.pd)
      try_unequip_item(ctx.pd, weapon.itemID)
    end

    if not remove_item(ctx, weapon.itemID) or ctx.ts:HasItem(ctx.player, weapon.itemID) then
      pcall(cancel, newWeaponID)
      rollback_new_weapon(ctx, weapon.itemID, newWeaponID, movedParts)
      if weapon.equippedSlot ~= nil then
        try_equip_item(ctx.pd, weapon.itemID, weapon.equippedSlot)
      end
      return { ok = false, message = "Could not remove the original weapon. The old weapon was kept." }
    end

    -- only once the swap can no longer be rolled back, so a failed swap never loses the star
    carry_favourite(ctx, weapon.itemID, newWeaponID)
    carry_custom_name(ctx, weapon.itemID, newWeaponID)

    -- Do not carry legacy extra-slot counts, bonus history or old record-swap
    -- undo state onto the replacement. Its stats and fitted vanilla parts
    -- have already been copied; runtime preferences are keyed to the new ID.
    -- 1.7.3: the inventory keeps its own copy of every item (UIInventoryItem: tier + mod slots, worked out ONCE when
    -- it is made). The new gun's copy can be made mid-swap, before its tier was pinned, and then shows the slots of
    -- the tier it was born with (fewer at a low level - DuxBarbarorum). Remake it now from the finished gun, as the
    -- workbench does after an upgrade, and log the slot counts before/after (SCPExtrasSystem.AfterSkinChange).
    local okAfter, afterErr = pcall(function()
      local extras = get_system(ctx.ssc, "SCPExtrasSystem")
      if extras then
        extras:AfterSkinChange(newWeaponID, ownSlotsBefore, tonumber(statsSnapshot.Quality) or -1.0)
      end
    end)
    -- 1.7.10-test8: one more tier check 1 s from now, after the game's own pick-up fixers and the re-equip
    pcall(function()
      local extras = get_system(ctx.ssc, "SCPExtrasSystem")
      if extras then
        extras:GuardSoon(newWeaponID)
      end
    end)
    if not okAfter then
      warn("[SkinChangerPlus] could not refresh the new gun's inventory data: " .. tostring(afterErr))
    end

    -- 1.7.7 BUILT-IN SIGHTS: the new gun's Scope slot gets the game's hidden sight part its look needs, or loses one it
    -- does not need (see sync_hidden_sight). Before the re-equip below, so the gun in V's hands is built with it.
    local sightRecord = utils.base_id_from_item_id(newWeaponID)
    if not sightRecord or sightRecord == "" then
      sightRecord = targetVariantId
    end
    local okSight, sightNote = pcall(sync_hidden_sight, ctx, newWeaponID, sightRecord, weapon.quietSight)
    if not okSight then
      trace("[SkinChangerPlus] built-in sight: " .. tostring(sightNote))
    elseif sightNote then
      trace("[SkinChangerPlus] built-in sight (" .. tostring(targetVariantId) .. "): " .. sightNote)
    end
    -- 1.7.7-test2: say it on screen (picker status line) - not during Prepare to uninstall, which has its own report
    if okSight and movedScope and not weapon.quietSight then
      pcall(function() SCPHiddenSights.ScopeMovedToBackpack() end)
    end
    -- 1.7.7-test5: the scope to refit is on another gun - say so (not during Prepare to uninstall: no refit there)
    if okSight and scopeElsewhere and not weapon.quietSight then
      pcall(function() SCPHiddenSights.ScopeOnAnotherGun() end)
    end
    -- 1.7.8-test9: the old gun's silencer / muzzle went to the backpack because this look has its own (the Rook)
    if movedToBackpackBuiltIn and not weapon.quietSight then
      pcall(function() SCPHiddenSights.SilencerMovedToBackpack() end)
    end

    if weapon.equippedSlot ~= nil then
      -- the slot it is in NOW (the list may be older than the last equip change), else the listed one
      local slotNow = weapon.equippedSlot
      if weaponLayout then
        for slotIndex, itemID in pairs(weaponLayout) do
          if utils.item_instance_key(itemID) == utils.item_instance_key(weapon.itemID) then
            slotNow = slotIndex
          end
        end
      end
      try_equip_item(ctx.pd, newWeaponID, slotNow)
      if weaponLayout then
        SwapEngine.pendingLayout = {
          layout = weaponLayout,
          replace = { [utils.item_instance_key(weapon.itemID)] = newWeaponID },
          round = 0,
          wait = 0.15,
        }
      end
    end

    -- 1.7.8-cwc-test1 PUBLIC SIGNAL (docs\PUBLIC-API.md): the old gun is gone and the new one carries everything - tell
    -- other mods (Custom Weapon Colours keeps colours per ItemID). Never fails the swap.
    if SwapEngine.signal then
      local okSignal, signalErr = pcall(SwapEngine.signal.weapon_replaced, weapon.itemID, newWeaponID, signalReason)
      if not okSignal then
        warn("[SkinChangerPlus] api: weapon signal failed: " .. tostring(signalErr))
      end
    end
    local newWeaponKey = utils.item_instance_key(newWeaponID)
    local seedNote = ""
    if targetSeed ~= nil and targetSeed ~= 0 then
      local okSeed, actualSeed = pcall(function() return newWeaponID.rng_seed end)
      if okSeed and tostring(actualSeed) ~= tostring(targetSeed) then
        seedNote = " (the game gave version seed " .. tostring(actualSeed) .. " instead of " .. tostring(targetSeed) .. ")"
      end
    end

    local message
    if rerollingCurrentVariant then
      message = "Reroll completed: " .. targetVariantName
    elseif weapon.crafted then
      message = "Swap completed: " .. weapon.displayName .. " -> " .. targetVariantName .. ". Stats were preserved and the crafted weapon was converted to a preset variant."
    else
      message = "Swap completed: " .. weapon.displayName .. " -> " .. targetVariantName .. seedNote
    end

    return {
      ok = true,
      message = message,
      newWeaponKey = newWeaponKey,
      newWeaponID = newWeaponID,      -- 1.7.5: PREPARE TO UNINSTALL puts a stash gun back in the stash
      targetVariantId = targetVariantId,
      rerollingCurrentVariant = rerollingCurrentVariant,
    }
  end

  -- ------------------------------------------------------------
  -- Scope looks
  --
  -- A scope's look is pinned by its record's visualTags, so our scope records differ from the
  -- vanilla one ONLY by that tag: same stats, same quality, same everything. That makes this much
  -- simpler than a weapon swap - no stats to snapshot and restore, no attachments to carry across,
  -- no seed. Take the old scope off, make the new one, fit it, destroy the old.
  --
  -- The order matters. The new scope is created BEFORE the old one comes off, so a failure to
  -- create leaves the gun untouched; and the old one is only destroyed once the new one is actually
  -- fitted, so no failure can leave the player with a bare rail and nothing to put on it.
  -- ------------------------------------------------------------

  local function find_scope_part(parts)
    for _, attachment in ipairs(parts.attachments) do
      local slotLabel = string.lower(attachment.slotLabel or "")
      -- Scope and ScopeRail only. PowerModule (silencers, muzzle brakes) is deliberately excluded:
      -- every muzzle in the game has exactly one appearance, so there is nothing to change.
      if string.find(slotLabel, "scope", 1, true) then
        return attachment
      end
    end

    return nil
  end
  SwapEngine.find_scope_part = find_scope_part

  -- The muzzle slot (silencers and muzzle brakes: AttachmentSlots.PowerModule). Only the ATTACHMENT TIER 5 button
  -- swaps these (1.6.0) - they have no looks, so the skin picker never does.
  local function find_muzzle_part(parts)
    for _, attachment in ipairs(parts.attachments) do
      local slotLabel = string.lower(attachment.slotLabel or "")
      if string.find(slotLabel, "powermodule", 1, true) then
        return attachment
      end
    end

    return nil
  end
  SwapEngine.find_muzzle_part = find_muzzle_part

  -- ------------------------------------------------------------
  -- Scope PREVIEW (build 23)
  --
  -- What Gary's tests established: the game's item previewer never draws attachments (builds 13-15);
  -- the wardrobe previewer DOES draw a real item's fitted scope (build 21 showed his gun with its
  -- scope), but only for items that really exist, and showing the EQUIPPED gun was janky because a
  -- scope swap leaves it half-rebuilt until he leaves the menu. Giving items to the previewer's own
  -- puppet CRASHED the game (build 20).
  --
  -- So: give the PLAYER a temporary copy of the gun and a temporary scope in the chosen look, fit the
  -- scope to the copy, show the copy, and delete everything created here once the preview closes. The
  -- real gun is never touched. Every item created is tracked in `created`; remove_preview_items
  -- removes exactly those and nothing else.
  -- ------------------------------------------------------------
  function SwapEngine.make_preview_items(weapon, scopeVariantId)
    local ctx, err = SwapEngine.get_context()
    if not ctx then
      return nil, err
    end
    local itemData = ctx.ts:GetItemData(ctx.player, weapon.itemID)
    if not itemData then
      return nil, "Could not read the weapon."
    end
    local scope = find_scope_part(weaponData.inspect_weapon_parts(itemData))
    if not scope then
      return nil, "This weapon has no scope fitted."
    end

    local items = { created = {}, slotID = scope.slotID }
    local before = SwapEngine.snapshot_inventory_keys(ctx)
    if not give_item(ctx, weapon.baseId, nil) then
      return nil, "Could not make the preview gun."
    end
    items.gun = find_new_item_instance(ctx, before, weapon.baseId, nil)
    if not items.gun then
      return nil, "The preview gun did not appear."
    end
    protect_from_other_mods(items.gun)
    table.insert(items.created, items.gun)

    -- A fresh gun can come with a scope of its own from its record; take it off (it lands in the
    -- inventory, so it is tracked for deletion too).
    local gunData = ctx.ts:GetItemData(ctx.player, items.gun)
    local stock = gunData and find_scope_part(weaponData.inspect_weapon_parts(gunData)) or nil
    if stock then
      local beforeStock = SwapEngine.snapshot_inventory_keys(ctx)
      detach_part(ctx, items.gun, stock)
      local loose = find_new_item_instance(ctx, beforeStock, stock.baseId, nil)
      if loose then
        table.insert(items.created, loose)
      end
    end

    local beforeScope = SwapEngine.snapshot_inventory_keys(ctx)
    if not give_item(ctx, scopeVariantId, nil) then
      SwapEngine.remove_preview_items(items)
      return nil, "Could not make the preview scope."
    end
    items.scope = find_new_item_instance(ctx, beforeScope, scopeVariantId, nil)
    if not items.scope then
      SwapEngine.remove_preview_items(items)
      return nil, "The preview scope did not appear."
    end
    table.insert(items.created, items.scope)

    if not try_install_part(ctx, items.gun, { itemID = items.scope, slotID = scope.slotID }) then
      SwapEngine.remove_preview_items(items)
      return nil, "Could not fit the preview scope."
    end
    trace("[SkinChanger] scope preview: made a temporary " .. weapon.baseId .. " wearing " .. scopeVariantId)
    return items
  end

  function SwapEngine.remove_preview_items(items)
    local ctx = SwapEngine.get_context()
    if not ctx or not items then
      return
    end
    -- the scope first, off the gun, so nothing is left half-attached
    if items.gun and items.slotID then
      detach_part(ctx, items.gun, { slotID = items.slotID })
    end
    local removed = 0
    for i = #items.created, 1, -1 do
      if remove_item(ctx, items.created[i]) then
        removed = removed + 1
      end
    end
    trace("[SkinChanger] scope preview: removed " .. removed .. " of " .. #items.created .. " temporary items")
    return removed
  end

  -- 1.7.10-test2 COLOURS tab PREVIEW: a temporary copy of the gun (same record) for colour_preview.lua to paint and
  -- show. Same give / find / protect steps as the scope preview's copy; the real gun is not touched. Deleted with
  -- remove_preview_items. NOT given the real gun's seed: an ItemID built from the same record + seed can be the SAME
  -- ItemID as the real gun, and the delete afterwards could then take the real gun. A fresh seed is a new item for sure
  -- (the preset's CWC style replaces the look's paint anyway; a random-look game gun may show another of its looks).
  function SwapEngine.make_colour_preview_gun(weapon)
    local ctx, err = SwapEngine.get_context()
    if not ctx then
      return nil, err
    end
    local before = SwapEngine.snapshot_inventory_keys(ctx)
    if not give_item(ctx, weapon.baseId, nil) then
      return nil, "Could not make the preview gun."
    end
    local gun = find_new_item_instance(ctx, before, weapon.baseId, nil)
    if gun and utils.item_instance_key(gun) == utils.item_instance_key(weapon.itemID) then
      return nil, "The preview gun came out as the real gun's own item - stopped."
    end
    if not gun then
      return nil, "The preview gun did not appear."
    end
    protect_from_other_mods(gun)
    return { gun = gun, created = { gun }, before = before }
  end

  -- opts (1.6.0, ATTACHMENT TIER 5 / RESTORE DEFAULT), all optional:
  --   kind    = "muzzle" swaps the silencer / muzzle brake instead of the scope
  --   quality / plus = the tier the NEW part gets, instead of copying the old part's (an upgrade sets Tier 5,
  --                    a restore puts the remembered tier back)
  -- Whatever the caller, a part the extras system tracks keeps being tracked under its new item (RekeyPart).
  function SwapEngine.perform_scope_swap(weapon, scopeVariantId, lookLabel, opts)
    opts = opts or {}
    if not weapon then
      return { ok = false, message = "Select a weapon first." }
    end

    if not scopeVariantId or scopeVariantId == "" then
      return { ok = false, message = "Select a scope look." }
    end

    local ctx, err = SwapEngine.get_context()
    if not ctx then
      return { ok = false, message = err }
    end

    local weaponItemData = ctx.ts:GetItemData(ctx.player, weapon.itemID)
    if not weaponItemData then
      return { ok = false, message = "Could not read the weapon." }
    end

    local parts = weaponData.inspect_weapon_parts(weaponItemData)
    -- opts.part: a weapon mod (MODS TO MAX, 1.6.0) - swapped in its own slot, its tier comes from its record
    -- NOT "kind == muzzle and find_muzzle_part() or find_scope_part()": with no muzzle fitted that fell through to the
    -- SCOPE, so MUZZLE TIER 5 upgraded the scope (Gary, test9, Nekomata + Prospecta).
    local scope = opts.part
    if not scope then
      if opts.kind == "muzzle" then
        scope = find_muzzle_part(parts)
      else
        scope = find_scope_part(parts)
      end
    end
    if not scope then
      return { ok = false, message = (opts.kind == "muzzle") and "This weapon has no silencer or muzzle fitted." or "This weapon has no scope fitted." }
    end

    local lookName = (lookLabel and lookLabel ~= "") and lookLabel or utils.get_display_name(scopeVariantId)
    -- so the log can answer "what was on the gun before?" (it could not, 27 Sep)
    trace("[SkinChanger] scope swap: " .. tostring(scope.baseId) .. " -> " .. tostring(scopeVariantId))

    if scope.baseId == scopeVariantId and not opts.retier then
      return {
        ok = true,
        unchanged = true,
        message = "That scope is already wearing " .. lookName .. ".",
      }
    end

    -- ORDER MATTERS, and the order here was wrong until build 9.
    --
    -- The scope has to come OFF the gun before we can read it. An installed attachment is a part of
    -- the weapon, not an inventory entry, so ts:GetItemData(player, scope.itemID) returns nil while
    -- it is fitted. Build 7 tried to snapshot the tier at this point, silently got nil, and skipped
    -- the whole copy - which is why the scope kept coming back Tier 3 AND why build 8's measurement
    -- printed nothing at all. The empty log was the evidence: the code never ran.
    --
    -- So: detach first, then read, then build the replacement. Everything after the detach puts the
    -- original back if it fails, so the gun is never left with a bare rail.
    -- 1.7.8-test6: was the gun in V's hands when the change was made? Only then is it holstered + drawn again after
    -- the menu (SwapEngine.reequip_tick); a holstered gun is left alone - it is built from its new parts when drawn.
    local heldBefore = nil
    if weapon.equippedSlot ~= nil and SwapEngine.gun_in_hands then
      pcall(function() heldBefore = SwapEngine.gun_in_hands(ctx, weapon.itemID) end)
    end
    -- 1.7.8-test9: removed WITHOUT a model rebuild, like the game's own part swap (see detach_part) - the install below
    -- rebuilds the gun once. test8 log for every in-hand change: the model was gone from V's hand after the menu while
    -- the game still counted the gun as drawn; a removal that rebuilt the held model mid-menu is the step the game's
    -- own scope screen never does.
    if not detach_part(ctx, weapon.itemID, scope, heldBefore ~= nil) then
      return { ok = false, message = "Could not take the old scope off the weapon; nothing was changed." }
    end

    local function put_the_old_one_back()
      if not try_install_part(ctx, weapon.itemID, scope) then
        try_install_part_by_base_id(ctx, weapon.itemID, scope)
      end
    end

    -- Now it is a real inventory item and its tier can be read.
    local oldScopeData = ctx.ts:GetItemData(ctx.player, scope.itemID)
    local statsSnapshot = nil
    local origTier = nil
    if oldScopeData then
      statsSnapshot = snapshot_stats(ctx, oldScopeData)
      origTier = { quality = statsSnapshot.Quality, plus = statsSnapshot.IsItemPlus }
      if opts.quality ~= nil then statsSnapshot.Quality = opts.quality end
      if opts.plus ~= nil then statsSnapshot.IsItemPlus = opts.plus end
      if opts.noStats then
        statsSnapshot = nil      -- a mod: copying the old Quality across would make the Legendary mod Rare again
      end
    end

    local inventoryBefore = SwapEngine.snapshot_inventory_keys(ctx)
    if not give_item(ctx, scopeVariantId, nil) then
      put_the_old_one_back()
      return { ok = false, message = "Could not create the new scope; the original was put back." }
    end

    local newScopeID = find_new_item_instance(ctx, inventoryBefore, scopeVariantId, nil)
    if not newScopeID then
      put_the_old_one_back()
      return { ok = false, message = "The new scope did not appear in the inventory; the original was put back." }
    end

    if opts.migrationStage and not statsSnapshot then
      remove_item(ctx, newScopeID)
      put_the_old_one_back()
      return { ok = false, message = "Could not read the legacy scope tier." }
    end
    if statsSnapshot then
      local newScopeData = ctx.ts:GetItemData(ctx.player, newScopeID)
      if not newScopeData then
        remove_item(ctx, newScopeID)
        put_the_old_one_back()
        return { ok = false, message = "Could not read the new scope to copy its tier across; the original was put back." }
      end

      local statsOk, statsErr = apply_stats(ctx, newScopeData, statsSnapshot)
      if not statsOk then
        remove_item(ctx, newScopeID)
        put_the_old_one_back()
        return { ok = false, message = statsErr .. " The scope was left alone rather than downgraded." }
      end

      local readback = ctx.ts:GetItemData(ctx.player, newScopeID)
      for _, statName in ipairs(PRESERVED_STATS) do
        local after = nil
        if readback then
          local okRead, value = pcall(function()
            return ctx.ss:GetStatValue(readback:GetStatsObjectID(), statName)
          end)
          if okRead then after = value end
        end
        trace("[SkinChanger] scope stat " .. statName
          .. ": old=" .. tostring(statsSnapshot[statName])
          .. " new=" .. tostring(after))
      end
    else
      warn("[SkinChanger] scope stats could not be read even after detaching - tier will not carry over.")
    end

    local newPart = {
      itemID = newScopeID,
      baseId = scopeVariantId,
      label = lookName,
      slotID = scope.slotID,
      slotLabel = scope.slotLabel,
    }

    if opts.migrationStage then
      local ok, saved = pcall(opts.migrationStage, newScopeID)
      if not ok or not saved then
        pcall(opts.migrationCancel, newScopeID)
        remove_item(ctx, newScopeID)
        put_the_old_one_back()
        return { ok = false, message = "Could not store legacy scope finish." }
      end
    end
    if not try_install_part(ctx, weapon.itemID, newPart) then
      if opts.migrationCancel then pcall(opts.migrationCancel, newScopeID) end
      remove_item(ctx, newScopeID)
      put_the_old_one_back()
      return { ok = false, message = "Could not fit the new scope; the original was put back." }
    end

    -- Only now is the old scope safe to destroy: the gun is already wearing its replacement.
    local removed = remove_item(ctx, scope.itemID)
    if opts.migrationStage and (not removed or ctx.ts:HasItem(ctx.player, scope.itemID)) then
      if detach_part(ctx, weapon.itemID, newPart) then
        pcall(opts.migrationCancel, newScopeID)
        remove_item(ctx, newScopeID)
        put_the_old_one_back()
      end
      return { ok = false, message = "Could not remove legacy scope; migration incomplete." }
    end

    -- 1.7.8-cwc-test1 PUBLIC SIGNAL: the part in this slot is a new item now (same gun).
    if SwapEngine.signal then
      local okSignal, signalErr = pcall(SwapEngine.signal.part_replaced, weapon.itemID, scope.itemID, newScopeID,
        scope.slotLabel or "", opts.reason or "scope_look")
      if not okSignal then
        warn("[SkinChangerPlus] api: part signal failed: " .. tostring(signalErr))
      end
    end

    -- an attachment the TIER 5 button upgraded stays tracked under its new item (for RESTORE DEFAULT)
    pcall(function()
      local extras = get_system(ctx.ssc, "SCPExtrasSystem")
      if extras then
        extras:RekeyPart(scope.itemID, newScopeID)
        extras:RekeyMod(scope.itemID, newScopeID)
      end
    end)

    -- Changing a part on a weapon the player is HOLDING leaves the model in their hands stale - Gary
    -- reported the gun going invisible after unpausing (23 Sep). Taking it off and putting it back
    -- makes the game rebuild the weapon entity with its new part.
    -- NOT done here any more (build 12): doing it inside the menu threw the inventory back from the
    -- scope list to the gun list after every apply (Gary, 24 Sep). The caller queues it and
    -- SwapEngine.reequip runs it once the player is out of the menu - see InventoryUI.tick.
    return {
      ok = true,
      scopeVariantId = scopeVariantId,
      oldPartId = scope.itemID,
      newPartId = newScopeID,
      origTier = origTier,
      reequip = (weapon.equippedSlot ~= nil) and { itemID = weapon.itemID, slot = weapon.equippedSlot, held = heldBefore } or nil,
      message = "Scope look changed: " .. lookName,
    }
  end

  -- ------------------------------------------------------------
  -- ATTACHMENT TIER 5 (1.6.0, Gary 3 Oct)
  --
  -- An attachment's numbers are fixed in its RECORD; the tier label (Quality / IsItemPlus) changes nothing
  -- (Gary: his 5++ scopes show Tier 5 numbers; Madcat: a "Tier 5" Type 2067 has Tier 4 stats). Only 11
  -- attachments have a real, stronger Tier 5 record, "<record>_legendary" (measured in tweakdb.bin - base game,
  -- no Phantom Liberty needed): 6 scopes and 5 muzzles below. The button swaps those to their Tier 5 record
  -- (scopes keep their look) and leaves everything else alone with a note - a Tier 5 LABEL on a Tier 4 record
  -- is exactly what confused people (Gary's call: skip with a note).
  -- 1.6.0-test7: that holds for the records with fixed numbers. 16 others scale with their OWN tier (QUALITY_SCOPES /
  -- QUALITY_MUZZLES below) - for those, rebuilding the same record at Tier 5 is the real Tier 5.
  -- RESTORE DEFAULT turns back only parts the button upgraded that are STILL on that gun (SCPExtrasSystem tracks
  -- them by item); a part taken off simply stays a normal Tier 5 part.
  -- ------------------------------------------------------------
  local TIER5_SCOPES = { long_04 = true, long_05 = true, short_06 = true, short_07 = true, sniper_01 = true, sniper_03 = true }
  -- These scope models have ONE record whose numbers grow with the scope's own tier (CombinedStatModifiers on
  -- BaseStats.Quality in scopes.tweak - zoom, range, sway...), the way the game makes stronger drops of them. For them
  -- Tier 5 = the same record rebuilt at Tier 5 (Gary, 4 Oct: Prospecta sniper_02 / Gimlet Eye short_01 stayed Tier 1).
  -- short_06 and sniper_01 scale too but have a stronger _legendary record, which wins.
  local QUALITY_SCOPES = { short_01 = true, short_02 = true, short_03 = true, short_04 = true,
                           long_01 = true, long_02 = true, long_03 = true, long_06 = true, sniper_02 = true }
  -- The same for these silencers / muzzle brakes (power_modules.tweak; Gary, 4 Oct: "do the muzzles too").
  local QUALITY_MUZZLES = { w_silencer_01 = true, w_silencer_02 = true, w_silencer_04 = true, w_muzzle_brake_02 = true,
                            w_muzzle_brake_06 = true, w_muzzle_brake_07 = true, w_muzzle_brake_08 = true }
  local TIER5_MUZZLES = { w_silencer_03 = true, w_muzzle_brake_01 = true, w_muzzle_brake_03 = true,
                          w_muzzle_brake_09 = true, w_muzzle_brake_10 = true }

  local function record_exists(id)
    local ok, rec = pcall(function() return TweakDB:GetRecord(id) end)
    return ok and rec ~= nil
  end
  SwapEngine.record_exists = record_exists

  -- "Neon_1" (another scope mod's naming) -> "neon1"
  local function look_tag_from(text)
    return string.lower((text or ""):gsub("_(%d)", "%1"))
  end

  -- The Tier 5 record for this part, or nil and why ("already" / "none").
  local function tier5_target(baseId)
    if not baseId then return nil, "none" end
    if string.find(baseId, "_legendary", 1, true) then return nil, "already" end
    local model = string.match(baseId, "scope_(%a+_%d%d)")
    if model then
      if not TIER5_SCOPES[model] then
        if QUALITY_SCOPES[model] then return baseId, "retier" end
        return nil, "none"
      end
      local legendary = "Items.w_att_scope_" .. model .. "_legendary"
      local look = string.match(baseId, "^Items%.SCP_w_att_scope_" .. model .. "__(.+)$")
      if not look then
        -- another mod's scope (Craft All Scope Variants: Items.Inepted_w_att_scope_long_04_Neon_1): keep its look if we have it
        look = look_tag_from(string.match(baseId, "scope_" .. model .. "_(%a+_?%d?)$"))
      end
      if look and look ~= "" and record_exists("Items.SCP_w_att_scope_" .. model .. "_legendary__" .. look) then
        return "Items.SCP_w_att_scope_" .. model .. "_legendary__" .. look
      end
      return legendary
    end
    local name = string.match(baseId, "^Items%.(w_[%a_]-_%d%d)")
    if name and TIER5_MUZZLES[name] then
      return "Items." .. name .. "_legendary"
    end
    if name and QUALITY_MUZZLES[name] then
      return baseId, "retier"
    end
    return nil, "none"
  end
  SwapEngine.tier5_target = tier5_target

  local function is_quality_part(baseId)
    if not baseId or string.find(baseId, "_legendary", 1, true) then return false end
    local model = string.match(baseId, "scope_(%a+_%d%d)")
    if model then return QUALITY_SCOPES[model] == true end
    local name = string.match(baseId, "^Items%.(w_[%a_]-_%d%d)")
    return name ~= nil and QUALITY_MUZZLES[name] == true
  end

  -- RESTORE: the Tier 4 record of an upgraded part (same look).
  local function tier4_target(baseId)
    if not baseId then return nil end
    local t = baseId:gsub("_legendary__", "__"):gsub("_legendary$", "")
    if t == baseId then return nil end
    return t
  end

  -- direction "up": every scope / muzzle on the gun that has a Tier 5 record becomes it (tracked for RESTORE).
  -- direction "down": every part on the gun the button upgraded goes back to its Tier 4 record and old tier label.
  -- Returns { up, already, none, down, failed, reequip, message }.
  -- only = "scope" / "muzzle" (one button each since 1.6.0-test4) or nil for both.
  function SwapEngine.attachment_tier(weapon, direction, only, quiet)
    local result = { up = 0, already = 0, none = 0, down = 0, failed = 0, untracked = 0, missing = 0 }
    local ctx, err = SwapEngine.get_context()
    if not ctx then
      result.message = err
      return result
    end
    local extras = get_system(ctx.ssc, "SCPExtrasSystem")
    if not extras then
      result.message = "The gun upgrades system is not running."
      return result
    end

    local function part_on_gun(kind)
      local itemData = ctx.ts:GetItemData(ctx.player, weapon.itemID)
      local parts = itemData and weaponData.inspect_weapon_parts(itemData) or nil
      if not parts then return nil end
      if kind == "muzzle" then return find_muzzle_part(parts) end   -- never falls back to the scope (see perform_scope_swap)
      return find_scope_part(parts)
    end

    for _, kind in ipairs(only and { only } or { "scope", "muzzle" }) do
      local part = part_on_gun(kind)
      if not part then
        result.missing = result.missing + 1
      else
        if direction == "up" then
          local target, why = tier5_target(part.baseId)
          if why == "retier" then
            trace("[SkinChanger] tier 5 " .. kind .. ": " .. tostring(part.baseId) .. " fitted tier read as " .. tostring(part.quality))
            if part.quality and part.quality >= 3.99 then
              target, why = nil, "already"          -- already Tier 5: don't take it off and rebuild it
            end
          end
          if target then
            local retier = (why == "retier")
            local swap = SwapEngine.perform_scope_swap(weapon, target, utils.get_display_name(target),
              { kind = kind, quality = 4, retier = retier, reason = "attachment_tier" })
            if swap.ok and retier and swap.origTier and (swap.origTier.quality or 0) >= 3.99 then
              result.already = result.already + 1      -- it was Tier 5 already: rebuilt the same, nothing to restore
              result.reequip = swap.reequip or result.reequip
            elseif swap.ok then
              result.up = result.up + 1
              local q = (swap.origTier and swap.origTier.quality) or 0
              local p = (swap.origTier and swap.origTier.plus) or 0
              pcall(function() extras:TrackPart(weapon.itemID, swap.newPartId, q, p) end)
              result.reequip = swap.reequip or result.reequip
              trace("[SkinChanger] tier 5 " .. kind .. ": " .. tostring(part.baseId) .. " -> " .. target)
            else
              result.failed = result.failed + 1
              warn("[SkinChanger] tier 5 " .. kind .. " failed: " .. tostring(swap.message))
            end
          elseif why == "already" then
            result.already = result.already + 1
          else
            result.none = result.none + 1
            trace("[SkinChanger] tier 5 " .. kind .. ": " .. tostring(part.baseId) .. " has no Tier 5 version")
          end
        else
          local tracked = false
          pcall(function() tracked = extras:IsTrackedPart(weapon.itemID, part.itemID) end)
          local target = tracked and tier4_target(part.baseId) or nil
          local retier = false
          if tracked and not target and is_quality_part(part.baseId) then
            target, retier = part.baseId, true          -- same record, back to the tier it had
          end
          if not target then
            result.untracked = result.untracked + 1     -- on the gun, but this button didn't upgrade it
          else
            local q, p = 0, 0
            pcall(function() q = extras:TrackedQuality(part.itemID); p = extras:TrackedPlus(part.itemID) end)
            local swap = SwapEngine.perform_scope_swap(weapon, target, utils.get_display_name(target),
              { kind = kind, quality = q, plus = p, retier = retier, reason = "attachment_tier" })
            if swap.ok then
              result.down = result.down + 1
              pcall(function() extras:UntrackPart(swap.newPartId) end)
              result.reequip = swap.reequip or result.reequip
              trace("[SkinChanger] restore " .. kind .. ": " .. tostring(part.baseId) .. " -> " .. target)
            else
              result.failed = result.failed + 1
              warn("[SkinChanger] restore " .. kind .. " failed: " .. tostring(swap.message))
            end
          end
        end
      end
    end
    -- parts this gun's upgrade made that are no longer on it are normal Tier 5 parts now - forget them; an upgraded
    -- part of the OTHER kind still on the gun stays tracked, so its own RESTORE still works
    if direction == "down" then
      local keep = nil
      if only then
        local other = part_on_gun(only == "scope" and "muzzle" or "scope")
        keep = other and other.itemID or nil
      end
      pcall(function()
        if keep then
          extras:ForgetGunPartsExcept(weapon.itemID, keep)
        else
          extras:ForgetGunParts(weapon.itemID)
        end
      end)
    end
    if not quiet then
      pcall(function()
        extras:SetPartsRun(only or "", direction, result.up, result.already, result.none, result.down, result.failed,
          result.untracked, result.missing)
      end)
    end
    return result
  end

  -- ---- MODS TO MAX / RESTORE MODS (1.6.0) ----
  -- Weapon mods come in up to five records per mod (Items.ARSMGLMGMod1_Common ... _Legendary, mods.tweak); a higher
  -- record has stronger stats. Some families stop below Legendary, so "max" = the highest tier that exists.
  local MOD_TIERS = { "Common", "Uncommon", "Rare", "Epic", "Legendary" }

  local function mod_max_target(baseId)
    if not baseId then return nil, "none" end
    local family, tier = string.match(baseId, "^(Items%..-)_(%a+)$")
    local rank = nil
    for i, name in ipairs(MOD_TIERS) do
      if name == tier then rank = i end
    end
    -- Tier 1 also comes as _Base / _Base_LowTier / _Base_HighTier (Gary's AIO sheet: PRSRMod3_Base_HighTier = TIER 1)
    if tier == "Base" then
      rank = 0
    elseif tier == "LowTier" or tier == "HighTier" then
      family = string.match(baseId, "^(Items%..-)_Base_%a+$")
      rank = family and 0 or nil
    end
    if not rank then return nil, "none" end         -- iconic / unique mods: one record, nothing stronger
    for i = #MOD_TIERS, rank + 1, -1 do
      local candidate = family .. "_" .. MOD_TIERS[i]
      if record_exists(candidate) then return candidate end
    end
    return nil, "already"
  end
  SwapEngine.mod_max_target = mod_max_target

  local function mods_on_gun(ctx, weapon)
    local itemData = ctx.ts:GetItemData(ctx.player, weapon.itemID)
    local parts = itemData and weaponData.inspect_weapon_parts(itemData) or nil
    return parts and parts.weaponMods or {}
  end

  -- direction "up": every mod on the gun becomes its strongest record (tracked with the record it was, for RESTORE MODS).
  -- direction "down": every mod the button upgraded that is still on the gun goes back to the record it was.
  function SwapEngine.mods_tier(weapon, direction, quiet)
    local result = { up = 0, already = 0, none = 0, down = 0, failed = 0, untracked = 0, missing = 0 }
    local ctx, err = SwapEngine.get_context()
    if not ctx then
      result.message = err
      return result
    end
    local extras = get_system(ctx.ssc, "SCPExtrasSystem")
    if not extras then
      result.message = "The gun upgrades system is not running."
      return result
    end

    local slots = {}
    for _, m in ipairs(mods_on_gun(ctx, weapon)) do
      slots[#slots + 1] = m.slotLabel
    end
    if #slots == 0 then
      result.missing = 1
    end
    for _, slotLabel in ipairs(slots) do
      local part = nil
      for _, m in ipairs(mods_on_gun(ctx, weapon)) do      -- read again: every swap makes new items
        if m.slotLabel == slotLabel then part = m end
      end
      if part then
        if direction == "up" then
          local target, why = mod_max_target(part.baseId)
          if target then
            local swap = SwapEngine.perform_scope_swap(weapon, target, utils.get_display_name(target), { part = part, noStats = true, reason = "mod_tier" })
            if swap.ok then
              result.up = result.up + 1
              pcall(function() extras:TrackMod(weapon.itemID, swap.newPartId, part.baseId) end)
              result.reequip = swap.reequip or result.reequip
              trace("[SkinChanger] mod to max: " .. tostring(part.baseId) .. " -> " .. target)
            else
              result.failed = result.failed + 1
              warn("[SkinChanger] mod to max failed: " .. tostring(swap.message))
            end
          elseif why == "already" then
            result.already = result.already + 1
          else
            result.none = result.none + 1
          end
        else
          local tracked, from = false, nil
          pcall(function()
            tracked = extras:IsTrackedMod(weapon.itemID, part.itemID)
            if tracked then from = extras:TrackedModFrom(part.itemID) end
          end)
          if not tracked or not from or not record_exists(from) then
            result.untracked = result.untracked + 1
          else
            local swap = SwapEngine.perform_scope_swap(weapon, from, utils.get_display_name(from), { part = part, noStats = true, reason = "mod_tier" })
            if swap.ok then
              result.down = result.down + 1
              pcall(function() extras:UntrackMod(swap.newPartId) end)
              result.reequip = swap.reequip or result.reequip
              trace("[SkinChanger] restore mod: " .. tostring(part.baseId) .. " -> " .. from)
            else
              result.failed = result.failed + 1
              warn("[SkinChanger] restore mod failed: " .. tostring(swap.message))
            end
          end
        end
      end
    end
    if direction == "down" then
      -- upgraded mods taken off this gun earlier are ordinary Legendary mods now
      pcall(function() extras:ForgetGunMods(weapon.itemID) end)
    end
    if not quiet then
      pcall(function()
        extras:SetPartsRun("mods", direction, result.up, result.already, result.none, result.down, result.failed,
          result.untracked, result.missing)
      end)
    end
    return result
  end

  -- MAXIMIZE ALL (the reds side has already done TIER 5++): scope, muzzle and mods to their strongest records.
  -- RESTORE ALL (direction "down"): all three back; the reds side then runs RESTORE DEFAULT for the gun.
  function SwapEngine.maximize_all(weapon, direction)
    direction = direction == "down" and "down" or "up"
    -- BUG A (test6/test7): this loop used pairs(total), and total.reequip (a table, set once a part of an EQUIPPED gun
    -- was swapped) then got "+ number" -> "attempt to perform arithmetic on a table value". The error ended the
    -- command before notify_swap_finished, so the menu never redrew (tier icon stuck) and the picker kept saying
    -- "Maximizing..." (CET scripting.log, Gary's test7, 4 Oct 16:47). Only the count keys are added up now.
    local COUNTS = { "up", "already", "none", "down", "failed", "untracked", "missing" }
    local total = { up = 0, already = 0, none = 0, down = 0, failed = 0, untracked = 0, missing = 0 }
    for _, r in ipairs({
      SwapEngine.attachment_tier(weapon, direction, "scope", true),
      SwapEngine.attachment_tier(weapon, direction, "muzzle", true),
      SwapEngine.mods_tier(weapon, direction, true),
    }) do
      for _, k in ipairs(COUNTS) do total[k] = total[k] + (tonumber(r[k]) or 0) end
      total.reequip = r.reequip or total.reequip
    end
    pcall(function()
      local ctx = SwapEngine.get_context()
      local extras = ctx and get_system(ctx.ssc, "SCPExtrasSystem")
      if extras then
        extras:SetPartsRun("all", direction, total.up, total.already, total.none, total.down, total.failed, total.untracked, total.missing)
      end
    end)
    return total
  end

  -- Unequip + equip a weapon so the game rebuilds the model in the player's hands (see above).
  -- (1.7.7 and older did this in one frame; 1.7.8 uses the stepped version below. Kept for reference only.)
  function SwapEngine.reequip(itemID, slot)
    local ctx, err = SwapEngine.get_context()
    if not ctx then
      return false, err
    end
    try_unequip_item(ctx.pd, itemID)
    return try_equip_item(ctx.pd, itemID, slot)
  end

  -- ------------------------------------------------------------
  -- 1.7.8-test6 RE-EQUIP = HOLSTER + DRAW, and only for a gun in V's hands (Jae42 11 Nov, Gary's test5 14 Nov).
  -- test5's log for every scope change: "in hands: no" (holstered), and still "unequip asked / equipping again /
  -- back in weapon slot 1" - afterwards key 2 and the weapon wheel could not draw the gun until another gun was
  -- picked. Unequip + equip re-runs the game's HandleEquipWeapon (SetSlotActiveItem + a PSM Equip request) for a gun
  -- that is not out, so the equipment data and the state machine disagree about what is in V's hands; the slot key
  -- (EquipmentSystemPlayerData.GetWeaponSlotItem) then treats it as already drawn. The game's own scope screen never
  -- unequips (ItemModificationSystem.InstallItemPart = ForcePartInSlot on the item data) - a holstered gun is built
  -- from that data the next time it is drawn. So now:
  --   1. wait until the menu has been closed for 0.5 s (reopening the menu starts the wait again)
  --   2. the gun must still be in a weapon slot - else nothing is done
  --   3. not in V's hands (now, and when the change was made) -> NOTHING is done (logged)
  --   4. in V's hands -> holster it (the game's weapon-hide request, instant), wait until the hands are empty,
  --      then draw it again (the game's DrawItemRequest) and check it - the gun never leaves its weapon slot
  -- Test switch: SwapEngine.skipReequip (GetMod("SkinChangerPlus").skip_reequip(true)) skips step 4 too.
  SwapEngine.reequipJob = nil
  SwapEngine.skipReequip = false
  local REEQUIP_SETTLE = 0.5
  local REEQUIP_STEP_TIMEOUT = 2.0

  local function rlog(msg)
    trace("[SkinChangerPlus] re-equip: " .. msg)
  end

  local function secs(t)
    return string.format("%.2f s", t or 0)
  end

  -- "right hand" / "left hand" (or nil) when this gun is the one V is holding
  local function in_hands(ctx, itemID)
    local key = utils.item_instance_key(itemID)
    local where = nil
    for _, s in ipairs({ { "AttachmentSlots.WeaponRight", "right hand" }, { "AttachmentSlots.WeaponLeft", "left hand" } }) do
      pcall(function()
        local obj = ctx.ts:GetItemInSlot(ctx.player, TweakDBID.new(s[1]))
        if obj and where == nil then
          local id = obj:GetItemID()
          if utils.is_valid_item_id(id) and utils.item_instance_key(id) == key then
            where = s[2]
          end
        end
      end)
    end
    return where
  end
  -- perform_scope_swap (above) asks before it changes anything: was the gun out when the change was made?
  SwapEngine.gun_in_hands = in_hands

  local function extras_system(ctx)
    local sys = nil
    pcall(function() sys = get_system(ctx.ssc, "SCPExtrasSystem") end)
    return sys
  end

  -- what the equipment data says a hand holds (1.7.8-test5 read GetSlotActiveItem("Weapon") - not a hand name, so it
  -- always printed "no active weapon item"; the reds side reads it with the real enum now)
  local function hand_active(ctx, itemID, left)
    local sys = extras_system(ctx)
    local v = nil
    if sys then
      pcall(function() v = sys:HandActiveIs(itemID, left) end)
    end
    if v == 1 then return "this gun" end
    if v == 0 then return "another gun" end
    if v == -1 then return "nothing" end
    return "?"
  end

  -- 1.7.8-test9: what the TransactionSystem binds V's right-hand slot to (the model may be gone while it is bound)
  function SwapEngine.hand_slot(ctx, itemID)
    local sys = extras_system(ctx)
    local v = nil
    if sys then
      pcall(function() v = sys:HandSlotItemIs(itemID) end)
    end
    if v == 1 then return "this gun" end
    if v == 0 then return "another item" end
    if v == -1 then return "nothing" end
    return "?"
  end

  local function slot_state(ctx, job)
    local parts = {}
    local equipped = nil
    pcall(function() equipped = ctx.pd:IsEquipped(job.itemID) end)
    table.insert(parts, "equipped " .. tostring(equipped))
    table.insert(parts, "in weapon slot " .. tostring(job.slot) .. ": "
      .. tostring(job.slot ~= nil and landed_in(ctx.pd, job.slot, job.itemID)))
    table.insert(parts, "right hand active: " .. hand_active(ctx, job.itemID, false))
    table.insert(parts, "left hand active: " .. hand_active(ctx, job.itemID, true))
    table.insert(parts, "hand slot bound to: " .. SwapEngine.hand_slot(ctx, job.itemID))
    local hasData = false
    pcall(function() hasData = ctx.ts:GetItemData(ctx.player, job.itemID) ~= nil end)
    table.insert(parts, "item data " .. tostring(hasData))
    table.insert(parts, "in hands: " .. (in_hands(ctx, job.itemID) or "no"))
    return table.concat(parts, ", ")
  end

  -- result.reequip = { itemID, slot, held } from a scope swap / TIER 5 / MODS TO MAX / RESTORE. Only the last gun counts.
  function SwapEngine.queue_reequip(pending)
    if not pending or not pending.itemID then
      return
    end
    local held = pending.held
    if SwapEngine.reequipJob then
      -- the same gun changed twice in one menu visit: it was out if it was out at either change
      local old = SwapEngine.reequipJob
      if old.held and utils.item_instance_key(old.itemID) == utils.item_instance_key(pending.itemID) then
        held = held or old.held
      end
      rlog("a newer change replaces the waiting re-equip")
    end
    SwapEngine.reequipJob = { itemID = pending.itemID, slot = pending.slot, held = held, state = "menu", t = 0, total = 0 }
  end

  function SwapEngine.reequip_tick(deltaTime, inMenu)
    local job = SwapEngine.reequipJob
    if not job then
      return
    end
    local dt = deltaTime or 0
    job.total = job.total + dt
    job.t = job.t + dt
    local function done(msg)
      rlog(msg)
      SwapEngine.reequipJob = nil
    end

    if job.state == "menu" then
      if inMenu then
        job.t = 0
        return
      end
      if job.t < REEQUIP_SETTLE then
        return
      end
      local ctx, err = SwapEngine.get_context()
      if not ctx then
        return done("no game context (" .. tostring(err) .. ") - nothing done")
      end
      local key = utils.item_instance_key(job.itemID)
      if job.slot == nil or not landed_in(ctx.pd, job.slot, job.itemID) then
        local nowSlot = SwapEngine.get_equipped_weapon_slots(ctx)[key]
        if nowSlot == nil then
          return done("the gun is not in a weapon slot any more - nothing done")
        end
        rlog("the gun moved from weapon slot " .. tostring(job.slot) .. " to " .. tostring(nowSlot) .. " - using that")
        job.slot = nowSlot
      end
      local handsNow = in_hands(ctx, job.itemID)
      rlog("start, " .. secs(job.t) .. " after the menu closed: gun in weapon slot " .. tostring(job.slot)
        .. ", in hands now: " .. (handsNow or "no") .. ", at the change: " .. (job.held or "no")
        .. " (" .. slot_state(ctx, job) .. ")")
      if not handsNow and not job.held then
        return done("not in V's hands - nothing done; the new part is built when V draws the gun")
      end
      -- 1.7.8-test10 (Gary's test9 X1: the gun came out of the menu already wearing the new scope, then holstered and
      -- drew again - a visible glitch). test9's log for every in-hand change: "in hands now: right hand ... right hand
      -- active: this gun" - since the old scope comes off without a model rebuild (as in the game's own scope screen),
      -- the model in V's hand is intact and already rebuilt with the new part. Nothing to do then. Holster + draw (and
      -- the fallbacks) stay only for a gun that was out at the change and has NO model in the hand now.
      if handsNow then
        return done("the model in V's " .. handsNow .. " already has the new part - nothing done")
      end
      if SwapEngine.skipReequip then
        return done("skipped - test switch skip_reequip is on (the gun was not touched)")
      end
      local sys = extras_system(ctx)
      if not sys then
        return done("no SCPExtrasSystem - nothing done")
      end
      job.sys = sys
      -- 1.7.8-test8 (Gary's test7, 14 Nov: in-hand scope change -> empty hands, key 2 dead until another gun was
      -- picked). The log: "in hands now: no, at the change: right hand ... right hand active: this gun" - the part
      -- change took the gun's model out of V's hand, but the equipment data AND the equipment state machine still say
      -- it is drawn. test7 then only asked for a draw, and the state machine drops an Equip request for the item it
      -- already holds (psm/equipment.swift EquippedDecisions.ToUnequipCycle: IsProperItemEquipped -> request removed);
      -- key 2 asks for the same item, so it did nothing too. So the holster request goes out whenever the gun was out
      -- (now OR at the change): an Unequip is always taken in the Equipped state, model or not, and clears the
      -- "drawn" record; the draw after it starts a real equip that builds the model with its new part.
      local ok = false
      pcall(function() ok = sys:HolsterWeapon() end)
      rlog("holster asked (" .. tostring(ok) .. ")" .. (handsNow and "" or " - the model is already gone from V's hand, the game still counts the gun as drawn"))
      job.state = "holster"
      job.t = 0
      return
    end

    local ctx, err = SwapEngine.get_context()
    if not ctx then
      return done("lost the game context (" .. tostring(err) .. ") in step " .. job.state .. " - stopped")
    end

    if job.state == "holster" then
      -- done when the model is out of the hand AND the equipment data no longer counts this gun as drawn
      if not in_hands(ctx, job.itemID) and hand_active(ctx, job.itemID, false) ~= "this gun" then
        rlog("hands empty after " .. secs(job.t) .. " (" .. slot_state(ctx, job) .. ")")
        job.state = "pause"
        job.t = 0
      elseif job.t > REEQUIP_STEP_TIMEOUT then
        done("TIMEOUT: still in V's hands " .. secs(job.t) .. " after the holster request - left as it is ("
          .. slot_state(ctx, job) .. ")")
      end
      return
    end

    if job.state == "pause" then
      if job.t < 0.1 then
        return
      end
      -- 1.7.8-test9 (Gary's test8: holster happened, the draw never did, wheel and keys dead too): the right-hand
      -- attachment slot can still be bound to this gun although its model is gone - the game's draw (EquipStart) then
      -- has nothing to attach. Free that binding first (only for this exact gun).
      if SwapEngine.hand_slot(ctx, job.itemID) == "this gun" then
        local freed = false
        pcall(function() freed = job.sys:FreeHandSlot(job.itemID) end)
        rlog("hand slot still bound to the gun with no model - freed (" .. tostring(freed) .. ")")
      end
      local ok = false
      pcall(function() ok = job.sys:DrawWeapon(job.itemID) end)
      rlog("draw asked (" .. tostring(ok) .. ")")
      job.state = "draw"
      job.t = 0
      return
    end

    if job.state == "draw" then
      local where = in_hands(ctx, job.itemID)
      if where then
        rlog("drawn again (" .. where .. ") after " .. secs(job.t))
        job.state = "verify"
        job.t = 0
      elseif job.t > REEQUIP_STEP_TIMEOUT then
        -- 1.7.8-test9: test8 asked for the same draw again, which never helped. Instead the gun goes out of its weapon
        -- slot and straight back into the SAME slot (1.7.7's re-equip, which rebuilt a held gun) - for a gun that was
        -- out, the game's equip of the active slot draws it again.
        rlog("not drawn after " .. secs(REEQUIP_STEP_TIMEOUT) .. " (" .. slot_state(ctx, job) .. ") - out of weapon slot "
          .. tostring(job.slot) .. " and back in")
        try_unequip_item(ctx.pd, job.itemID)
        local okEq = try_equip_item(ctx.pd, job.itemID, job.slot)
        rlog("equip in weapon slot " .. tostring(job.slot) .. " asked (" .. tostring(okEq) .. ")")
        job.state = "rebind"
        job.t = 0
      end
      return
    end

    if job.state == "rebind" then
      local where = in_hands(ctx, job.itemID)
      if where then
        rlog("drawn again after the slot re-equip (" .. where .. ") after " .. secs(job.t))
        job.state = "verify"
        job.t = 0
      elseif job.t > REEQUIP_STEP_TIMEOUT then
        done("NOT DRAWN even after the slot re-equip (" .. slot_state(ctx, job) .. ")")
      end
      return
    end

    if job.state == "verify" then
      if job.t < 0.3 then
        return
      end
      done("check: " .. slot_state(ctx, job) .. " (" .. secs(job.total) .. " since the change)")
      return
    end

    done("unknown step " .. tostring(job.state) .. " - stopped")
  end

  return SwapEngine
end
