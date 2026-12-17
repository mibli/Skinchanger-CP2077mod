-- ============================================================
-- weapon_data.lua - "what is this weapon, and what variants does
-- it have": attachment/mod part recognition, crafted-weapon
-- detection, classify_weapon (eligibility rules), and the legacy
-- VARIANT_SUFFIXES-based model table.
--
-- NOTE: the legacy model table (VARIANT_SUFFIXES / variants.lua /
-- get_model_for_base_id) is NOT how the real popup in-game finds
-- variants - that goes entirely through VariantFamilyResolver.reds
-- on the redscript side, and this Lua side never calls it directly;
-- it only receives an already-resolved "swap|key|baseId|targetId"
-- command. The table here exists ONLY to feed the separate CET
-- ImGui debug overlay (inventory_ui.lua's draw_variant_selector),
-- which lists variants independently for manual testing.
-- ============================================================

return function(utils, logger)
  local WeaponData = {}

  local MOD_NAME = "SkinChangerPlus"

  -- ------------------------------------------------------------
  -- Part / attachment / mod recognition
  -- ------------------------------------------------------------

  local ATTACHMENT_PATTERNS = {
    "w_att_scope_",
    "w_scope_",
    "w_att_silencer",
    "w_handgun_silencer",
    "w_muzzle_brake_",
    "w_silencer_",
    "w_att_muzzle",
    "scope_short",
    "scope_long",
    "scope_sniper",
    "silencer",
    "muzzle",
  }

  local WEAPON_MOD_PATTERNS = {
    "arsmglmgmod",
    "genericmod",
    "hgmod",
    "powermod",
    "prsrmod",
    "rangedmod",
    "shotgunmod",
    "smartmod",
    "techmod",
    "meleemod",
    "blademod",
    "bluntmod",
    "throwmod",
    "chimerapowermod",
    "chimerasmartmod",
    "chimeratechmod",
  }

  local INTERNAL_PART_PATTERNS = {
    "_rcv",
    "_mag",
    "_base",
    "_barrel",
    "_body",
    "_grip",
    "_handle",
    "_rail",
    "_stock",
    "_rec",
  }

  local ATTACHMENT_SLOT_PATTERNS = {
    "scope",
    "muzzle",
    "silencer",
  }

  local WEAPON_MOD_SLOT_PATTERNS = {
    "mod",
  }

  local PRESERVED_SCOPE_WEAPON_PATTERNS = {
    "preset_grad_",
    "preset_nekomata_",
  }

  local function is_preserved_scope_weapon(baseId)
    return utils.matches_any(baseId, PRESERVED_SCOPE_WEAPON_PATTERNS)
  end
  WeaponData.is_preserved_scope_weapon = is_preserved_scope_weapon

  local function is_scope_attachment(partInfo)
    return utils.contains(partInfo and partInfo.slotLabel, "scope")
      or utils.contains(partInfo and partInfo.slotLabel, "weaponright")
      or utils.contains(partInfo and partInfo.baseId, "scope")
  end

  -- 1.0.0 (Gary, 20 Sep): having to strip a scope and put it back just to change a skin was the most
  -- annoying thing left in the mod. The machinery to carry parts across a swap already existed and had
  -- been proven on the Grad and Nekomata (move_preserved_attachments in swap_engine.lua: detach from
  -- the old weapon, install on the new one, roll the whole swap back if the detach fails, and if the
  -- target has no such slot the part is simply left in the inventory with a warning). So every
  -- attachment is now carried instead of blocking the swap.
  --
  -- To go back to the old behaviour, set this to false: scopes on the Grad/Nekomata are still carried
  -- (is_preserved_scope_weapon), everything else blocks the swap again.
  local PRESERVE_ALL_ATTACHMENTS = true

  local function split_attachment_parts(baseId, attachments)
    local blocking = {}
    local preserved = {}

    for _, attachmentInfo in ipairs(attachments or {}) do
      if PRESERVE_ALL_ATTACHMENTS
        or (is_preserved_scope_weapon(baseId) and is_scope_attachment(attachmentInfo)) then
        utils.push(preserved, attachmentInfo)
      else
        utils.push(blocking, attachmentInfo)
      end
    end

    return blocking, preserved
  end
  WeaponData.split_attachment_parts = split_attachment_parts

  local function part_get_item_id(part)
    local ok, result = pcall(function()
      return part:GetItemID(part)
    end)

    if ok and result then
      return result
    end

    ok, result = pcall(function()
      return part:GetItemID()
    end)

    if ok and result then
      return result
    end

    return nil
  end

  local function part_get_slot_id(part)
    local ok, result = pcall(function()
      return part:GetSlotID(part)
    end)

    if ok and result then
      return result
    end

    ok, result = pcall(function()
      return part:GetSlotID()
    end)

    if ok and result then
      return result
    end

    return nil
  end

  -- The part's own tier (Quality stat) while it is still fitted, or nil when CET can't read it (1.6.0-test8: so
  -- SCOPE / MUZZLE TIER 5 can say "already Tier 5" without taking the part off and rebuilding it).
  local function part_quality(part)
    local attempts = {
      function() return part:GetStatValueByType(part, gamedataStatType.Quality) end,
      function() return InnerItemData.GetStatValueByType(part, gamedataStatType.Quality) end,
      function() return part:GetStatValueByType(gamedataStatType.Quality) end,
    }
    for _, attempt in ipairs(attempts) do
      local ok, value = pcall(attempt)
      if ok and type(value) == "number" then
        return value
      end
    end
    return nil
  end

  local function get_item_parts(itemData)
    local ok, parts = pcall(function()
      return itemData:GetItemParts()
    end)

    if ok and type(parts) == "table" then
      return parts
    end

    return {}
  end

  -- 1.7.7 BUILT-IN SIGHTS: the game's hidden sight parts (tags DummyPart / HideInUI) that some looks need in the Scope
  -- slot to aim through the sight built into the model (Ambition's Add-Vantage, Panam's scope...). See SCPHiddenSights
  -- in core/ScopeSkinChanger.reds. They are listed apart (parts.hiddenParts), so nothing that handles attachments -
  -- the carry-over in a skin change, the scope picker, SCOPE TIER 5, MODS TO MAX, Prepare to uninstall - ever moves
  -- one or puts it in the backpack. SwapEngine.sync_hidden_sight alone fits and removes them.
  -- The 13 the game has (measured 9 Nov in its tweak sources); anything else is asked of the record's tags.
  local KNOWN_HIDDEN_SIGHTS = {
    ["Items.KenshinSpy_scope"] = true, ["Items.Panam_scope"] = true, ["Items.Buck_scope"] = true,
    ["Items.Scav_scope"] = true, ["Items.AirDrop_scope"] = true, ["Items.Breakthrough_scope"] = true,
    ["Items.Rook_scope"] = true, ["Items.Lexington_Shooting_Competition_scope"] = true, ["Items.MA70_scope"] = true,
    ["Items.Achilles_scope"] = true, ["Items.Headsman_scope"] = true, ["Items.Dante_scope"] = true,
    ["Items.Scene_Ajax_Scope"] = true,
  }
  WeaponData.KNOWN_HIDDEN_SIGHTS = KNOWN_HIDDEN_SIGHTS
  local hiddenPartCache = {}

  local function is_hidden_part(partBaseId)
    if not partBaseId or partBaseId == "" then
      return false
    end
    if KNOWN_HIDDEN_SIGHTS[partBaseId] then
      return true
    end
    local cached = hiddenPartCache[partBaseId]
    if cached == nil then
      local ok, result = pcall(function() return SCPHiddenSights.IsHiddenPart(partBaseId) end)
      cached = ok and result == true
      hiddenPartCache[partBaseId] = cached
    end
    return cached
  end
  WeaponData.is_hidden_part = is_hidden_part

  function WeaponData.inspect_weapon_parts(itemData)
    local result = {
      attachments = {},
      weaponMods = {},
      internalParts = {},
      hiddenParts = {},     -- 1.7.7: hidden sight parts (see above)
    }

    for _, part in ipairs(get_item_parts(itemData)) do
      local partItemId = part_get_item_id(part)
      local partBaseId = utils.base_id_from_item_id(partItemId)
      local slotID = part_get_slot_id(part)
      local slotLabel = utils.slot_id_to_string(slotID)
      local partData = {
        itemID = partItemId,
        baseId = partBaseId,
        label = utils.get_display_name(partBaseId),
        slotID = slotID,
        slotLabel = slotLabel,
        quality = part_quality(part),
      }

      local isAttachment = utils.matches_any(partBaseId, ATTACHMENT_PATTERNS) or utils.matches_any(slotLabel, ATTACHMENT_SLOT_PATTERNS)
      local hidden = isAttachment and is_hidden_part(partBaseId)
      if hidden and (slotLabel == "AttachmentSlots.Scope" or KNOWN_HIDDEN_SIGHTS[partBaseId]) then
        utils.push(result.hiddenParts, partData)
      elseif hidden then
        -- 1.7.8-test5 (immo7etsu, 14 Nov: "the Rook ... becomes a regular pistol with slots"). The Rook also has a
        -- hidden SILENCER (Items.Rook_Silencer, DummyPart, PowerModule slot) - the only hidden part outside the Scope
        -- slot in the game's tweak sources. 1.7.7 filed it with the hidden sights, so every skin change destroyed it
        -- (sync_hidden_sight keeps only the sight the look needs) and the muzzle slot opened. It is part of the gun
        -- record now, like a receiver: the new gun keeps the one its own preset fits, nothing moves or removes it.
        utils.push(result.internalParts, partData)
      elseif isAttachment then
        utils.push(result.attachments, partData)
      elseif utils.matches_any(partBaseId, WEAPON_MOD_PATTERNS) or utils.matches_any(slotLabel, WEAPON_MOD_SLOT_PATTERNS) then
        utils.push(result.weaponMods, partData)
      elseif utils.matches_any(partBaseId, INTERNAL_PART_PATTERNS) then
        utils.push(result.internalParts, partData)
      else
        utils.push(result.internalParts, partData)
      end
    end

    return result
  end

  function WeaponData.describe_part_list(parts)
    if #parts == 0 then
      return "none"
    end

    local names = {}
    for _, part in ipairs(parts) do
      utils.push(names, part.label)
    end

    return table.concat(names, ", ")
  end

  -- ------------------------------------------------------------
  -- Crafted-weapon detection (Craftable_* naming convention)
  -- ------------------------------------------------------------

  local CRAFTABLE_PREFIX = "Items.Craftable_"
  local CRAFTABLE_TIER_TOKENS = {
    common = true,
    uncommon = true,
    rare = true,
    epic = true,
    legendary = true,
    iconic = true,
    tier1 = true,
    tier2 = true,
    tier3 = true,
    tier4 = true,
    tier5 = true,
    tier5plus = true,
  }

  local function is_crafted_weapon(baseId)
    return utils.starts_with(baseId, CRAFTABLE_PREFIX)
  end
  WeaponData.is_crafted_weapon = is_crafted_weapon

  local function get_craftable_family_candidates(baseId)
    local candidates = {}
    if not is_crafted_weapon(baseId) then
      return candidates
    end

    local tail = baseId:sub(#CRAFTABLE_PREFIX + 1)
    if tail == "" then
      return candidates
    end

    utils.push(candidates, "Items.Preset_" .. tail)

    local tailParts = utils.split_string(tail, "_")
    if #tailParts > 1 and CRAFTABLE_TIER_TOKENS[utils.lower(tailParts[1])] then
      utils.push(candidates, "Items.Preset_" .. utils.join_parts(tailParts, 2))
    end

    return candidates
  end
  WeaponData.get_craftable_family_candidates = get_craftable_family_candidates

  -- ------------------------------------------------------------
  -- Legacy VARIANT_SUFFIXES model table - debug ImGui overlay only.
  -- ------------------------------------------------------------

  local variants = {
    models = {},
  }

  local function load_variants()
    -- variants.lua is an optional, unshipped dev file (debug overlay only,
    -- see comment above) - check existence first so a normal install
    -- doesn't spam the log with a dofile-not-found exception.
    local file = io.open("variants.lua", "r")
    if not file then
      return
    end
    file:close()

    local ok, result = pcall(dofile, "variants.lua")
    if ok and type(result) == "table" and type(result.models) == "table" then
      variants = result
      if logger then logger.trace("catalogue","variants.lua loaded") else print("[" .. MOD_NAME .. "] variants.lua loaded.") end
      return
    end

    if logger then logger.warn("catalogue","failed to load variants.lua: "..tostring(result)) else print("[" .. MOD_NAME .. "] failed to load variants.lua: " .. tostring(result)) end
  end

  load_variants()
  WeaponData.variants = variants

  local VARIANT_SUFFIXES = {
    "Arasaka_2020",
    "Arasaka_2077",
    "Military",
    "Krausser",
    "Default",
    "Trauma",
    "Neon",
    "Pimp",
  }

  local function build_variant_index()
    local index = {}

    for modelKey, model in pairs(variants.models) do
      for _, variant in ipairs(model.variants) do
        index[variant.id] = modelKey
      end
    end

    return index
  end

  local VARIANT_INDEX = build_variant_index()
  local DYNAMIC_MODEL_CACHE = {}

  local function register_model(modelKey, modelData)
    variants.models[modelKey] = modelData

    for _, variant in ipairs(modelData.variants or {}) do
      VARIANT_INDEX[variant.id] = modelKey
    end
  end

  local function prettify_variant_suffix(suffix)
    return suffix:gsub("_", " ")
  end
  WeaponData.prettify_variant_suffix = prettify_variant_suffix

  local function prettify_model_family(familyId)
    local label = familyId:gsub("^Items%.Preset_", "")
    return label:gsub("_", " ")
  end

  local function make_dynamic_model_key(familyId)
    return "__dynamic__" .. utils.lower(familyId:gsub("[^%w]+", "_"))
  end

  local function tweak_record_exists(recordId)
    local tweakId = utils.tweakdbid_from_string(recordId)

    local ok, result = pcall(function()
      return TweakDB:GetRecord(tweakId)
    end)

    if ok and result then
      return true
    end

    ok, result = pcall(function()
      return TweakDB:GetRecord(recordId)
    end)

    return ok and result ~= nil
  end

  local function get_variant_family_id(baseId)
    for _, suffix in ipairs(VARIANT_SUFFIXES) do
      local token = "_" .. suffix
      if utils.ends_with(baseId, token) then
        return baseId:sub(1, #baseId - #token)
      end
    end

    return nil
  end

  local function discover_model_for_base_id(baseId)
    local familyCandidates = {}
    local familyId = get_variant_family_id(baseId)
    if familyId then
      utils.push(familyCandidates, familyId)
    end

    for _, candidate in ipairs(get_craftable_family_candidates(baseId)) do
      utils.push(familyCandidates, candidate)
    end

    for _, candidateFamilyId in ipairs(familyCandidates) do
      if DYNAMIC_MODEL_CACHE[candidateFamilyId] ~= nil then
        if DYNAMIC_MODEL_CACHE[candidateFamilyId] then
          return DYNAMIC_MODEL_CACHE[candidateFamilyId]
        end
      else
        local discoveredVariants = {}
        for _, suffix in ipairs(VARIANT_SUFFIXES) do
          local candidate = candidateFamilyId .. "_" .. suffix
          if tweak_record_exists(candidate) then
            utils.push(discoveredVariants, {
              id = candidate,
              label = prettify_variant_suffix(suffix),
            })
          end
        end

        if #discoveredVariants == 0 then
          DYNAMIC_MODEL_CACHE[candidateFamilyId] = false
        else
          local modelKey = make_dynamic_model_key(candidateFamilyId)
          register_model(modelKey, {
            label = prettify_model_family(candidateFamilyId),
            source = "runtime-discovery",
            dynamic = true,
            familyId = candidateFamilyId,
            variants = discoveredVariants,
          })

          DYNAMIC_MODEL_CACHE[candidateFamilyId] = modelKey
          if logger then logger.trace("catalogue","discovered model family "..candidateFamilyId.." with "..tostring(#discoveredVariants).." variants") else print("[" .. MOD_NAME .. "] discovered model family " .. candidateFamilyId .. " with " .. tostring(#discoveredVariants) .. " variants.") end
          return modelKey
        end
      end
    end

    return nil
  end

  local function get_model_for_base_id(baseId)
    return VARIANT_INDEX[baseId] or discover_model_for_base_id(baseId)
  end
  WeaponData.get_model_for_base_id = get_model_for_base_id

  function WeaponData.get_current_variant_id(baseId, modelKey)
    if VARIANT_INDEX[baseId] then
      return baseId
    end

    if is_crafted_weapon(baseId) and modelKey then
      local model = variants.models[modelKey]
      if model then
        for _, variant in ipairs(model.variants or {}) do
          if utils.ends_with(variant.id, "_Default") then
            return variant.id
          end
        end

        if model.variants[1] then
          return model.variants[1].id
        end
      end
    end

    return nil
  end

  function WeaponData.pick_default_variant_id(weapon)
    if not weapon or not weapon.modelKey then
      return nil
    end

    if weapon.currentVariantId then
      return weapon.currentVariantId
    end

    local model = variants.models[weapon.modelKey]
    if not model then
      return nil
    end

    for _, variant in ipairs(model.variants) do
      if variant.id == weapon.baseId then
        return variant.id
      end
    end

    for _, variant in ipairs(model.variants) do
      if variant.id ~= weapon.baseId then
        return variant.id
      end
    end

    return nil
  end

  -- ------------------------------------------------------------
  -- classify_weapon: requireModelTable (4th arg, default true) skips
  -- the get_model_for_base_id check for swaps coming from the reds
  -- popup (native bridge). That UI already confirmed eligibility via
  -- VariantFamilyResolver.reds, which knows nothing about the legacy
  -- VARIANT_SUFFIXES table above. Requiring get_model_for_base_id to
  -- ALSO recognize the weapon blocked swapping AWAY from any preset
  -- whose suffix isn't in VARIANT_SUFFIXES (Training, Amazon, Maiko,
  -- Angelica, Krausser...) - that's how players used to get stuck.
  -- ------------------------------------------------------------
  -- Quest guns that may change their look (7 Oct 2026): no quest needs them once you own them - measured in every
  -- quest/scene file (HANDOFF chat 012 "QUEST WEAPONS PLAN"). Same lists as SCPExtras.QuestLooksAllowedFor in
  -- GameplayExtras.reds - keep both in step. The rest keep their look; they still get the upgrade rows.
  local QUEST_LOOKS_OK = {
    ["Items.Preset_Overture_Cassidy"] = true, ["Items.Preset_Overture_Cassidy_Legendary"] = true,
    ["Items.Preset_Lexington_Wilson"] = true, ["Items.Preset_Lexington_Wilson_Rare"] = true,
    ["Items.Preset_Lexington_Wilson_Epic"] = true, ["Items.Preset_Lexington_Wilson_Legendary"] = true,
    ["Items.mq011_wilson_gun"] = true,
    -- 1.7.5: the prologue Dying Night (what a fresh game gives). Its quest/scene refs only clear its tags.
    ["Items.Preset_Q001_Lexington"] = true,
  }
  -- Crash: only once River's last quest is over (sq029_conclusion.questphase sets the fact).
  local QUEST_LOOKS_AFTER_RIVER = {
    ["Items.Preset_Overture_River"] = true, ["Items.Preset_Overture_River_Legendary"] = true,
    ["Items.sq029_rivers_gun"] = true,
  }

  -- Items.SCPI_Preset_Overture_Cassidy__neon1 -> Items.Preset_Overture_Cassidy (any of our look records);
  -- a vanilla record stays as it is.
  local function vanilla_record(baseId)
    local rest = string.match(baseId or "", "^Items%.SCP%u?%d*_(.+)$")
    if not rest then
      return baseId
    end
    local base = string.match(rest, "^(.+)__.+$")
    return base and ("Items." .. base) or baseId
  end
  WeaponData.vanilla_record = vanilla_record

  function WeaponData.quest_looks_allowed(baseId)
    local id = vanilla_record(baseId)
    if QUEST_LOOKS_OK[id] then
      return true
    end
    if QUEST_LOOKS_AFTER_RIVER[id] then
      local ok, done = pcall(function() return Game.GetQuestsSystem():GetFactStr("sq029_done") end)
      return ok and done ~= nil and done > 0
    end
    return false
  end

  function WeaponData.classify_weapon(baseId, itemData, parts, requireModelTable)
    if requireModelTable == nil then
      requireModelTable = true
    end

    if not utils.has_tag(itemData, "Weapon") then
      return false, "This item is not a weapon."
    end

    if utils.has_tag(itemData, "Quest") and not WeaponData.quest_looks_allowed(baseId) then
      return false, "Blocked: quest weapon."
    end

    -- Iconic and x-MOD2 guns are no longer blocked here (1 Oct 2026): they can wear the other looks of
    -- their family as Items.SCPI_ records - the SAME iconic record in another look, so stats and ability
    -- stay. SwapEngine.perform_swap only lets an iconic swap to its own SCPI_ looks or its original.

    if requireModelTable then
      local modelKey = get_model_for_base_id(baseId)
      if not modelKey then
        return false, "No configured variant table for this model."
      end
    end

    local blockingAttachments = split_attachment_parts(baseId, parts.attachments)
    if #blockingAttachments > 0 then
      return false, "Remove scope/muzzle/attachments first."
    end

    return true, "Ready to swap."
  end

  return WeaponData
end
