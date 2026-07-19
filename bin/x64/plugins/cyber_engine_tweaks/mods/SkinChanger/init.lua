local MOD_NAME = "Skin Changer"
local mod = {
  name = MOD_NAME,
  ready = false,
  version = "1.0.0",
}

print("[" .. MOD_NAME .. "] loading...")

local variants = {
  models = {},
}

local function load_variants()
  local ok, result = pcall(dofile, "variants.lua")
  if ok and type(result) == "table" and type(result.models) == "table" then
    variants = result
    print("[" .. MOD_NAME .. "] variants.lua loaded.")
    return
  end

  print("[" .. MOD_NAME .. "] failed to load variants.lua: " .. tostring(result))
end

load_variants()

local function get_mod_directory()
  local ok, info = pcall(function()
    return debug.getinfo(1, "S")
  end)

  if not ok or not info or type(info.source) ~= "string" or info.source == "" then
    return nil
  end

  local source = info.source
  if source:sub(1, 1) == "@" then
    source = source:sub(2)
  end

  return source:match("^(.*)[/\\][^/\\]+$")
end

local function join_windows_path(basePath, childPath)
  if not basePath or basePath == "" then
    return childPath
  end

  if basePath:sub(-1) == "\\" or basePath:sub(-1) == "/" then
    return basePath .. childPath
  end

  return basePath .. "\\" .. childPath
end

local MOD_DIRECTORY = get_mod_directory()
local UI_LOCALE_CONFIG_PATH = join_windows_path(MOD_DIRECTORY, "ui_locale.json")
local UI_LOCALIZATION_DIRECTORY = join_windows_path(MOD_DIRECTORY, "localization")
local uiLocalizationSynced = false
local uiLocalizationSyncElapsed = 0

local function trim_ui_text(text)
  if not text then
    return ""
  end

  text = string.gsub(text, "^%s+", "")
  text = string.gsub(text, "%s+$", "")
  return text
end

local function read_ui_text_file(path)
  local file = nil
  local ok, result = pcall(function()
    return io.open(path, "r")
  end)

  if ok and result then
    file = result
  end

  if not file then
    return nil
  end

  local readOk, content = pcall(function()
    return file:read("*a")
  end)

  file:close()
  if not readOk then
    return nil
  end

  return content
end

local function unescape_ui_json_string(value)
  if not value then
    return ""
  end

  value = string.gsub(value, "\\\\", "\1")
  value = string.gsub(value, '\\"', '"')
  value = string.gsub(value, "\\n", "\n")
  value = string.gsub(value, "\\r", "\r")
  value = string.gsub(value, "\\t", "\t")
  value = string.gsub(value, "\1", "\\")
  return value
end

local function parse_ui_locale_json(content)
  local entries = {}
  if not content or content == "" then
    return entries
  end

  for key, value in string.gmatch(content, '"([^"\\]+)"%s*:%s*"(.-)"') do
    entries[key] = unescape_ui_json_string(value)
  end

  return entries
end

local function normalize_ui_locale_code(rawLocale)
  local normalized = string.lower(trim_ui_text(rawLocale))
  normalized = string.gsub(normalized, "_", "-")
  normalized = string.gsub(normalized, "%s+", "")

  if normalized == "" or normalized == "auto" then
    return "auto"
  end

  if normalized == "english" then
    return "en"
  end

  if normalized == "spanish" or normalized == "latinamericanspanish" or normalized == "mexican" then
    return "es"
  end

  local shortCode = string.match(normalized, "^([a-z][a-z])")
  if shortCode then
    return shortCode
  end

  return "auto"
end

local function read_ui_locale_override()
  local content = read_ui_text_file(UI_LOCALE_CONFIG_PATH)
  if not content or content == "" then
    return "auto"
  end

  local entries = parse_ui_locale_json(content)
  return normalize_ui_locale_code(entries.language)
end

local function load_ui_locale_entries(localeCode)
  local localePath = join_windows_path(UI_LOCALIZATION_DIRECTORY, localeCode .. ".json")
  local content = read_ui_text_file(localePath)
  if not content or content == "" then
    return {}
  end

  return parse_ui_locale_json(content)
end

local function get_ui_localization_service()
  local ok, container = pcall(function()
    return Game.GetScriptableServiceContainer()
  end)

  if not ok or not container then
    return nil
  end

  ok, container = pcall(function()
    return container:GetService("WSSLocalizationService")
  end)

  if ok and container then
    return container
  end

  ok, container = pcall(function()
    return Game.GetScriptableServiceContainer():GetService(CName.new("WSSLocalizationService"))
  end)

  if ok and container then
    return container
  end

  return nil
end

local function get_bridge_state_service()
  local ok, container = pcall(function()
    return Game.GetScriptableServiceContainer()
  end)

  if not ok or not container then
    return nil
  end

  ok, container = pcall(function()
    return container:GetService("WSSBridgeStateService")
  end)

  if ok and container then
    return container
  end

  ok, container = pcall(function()
    return Game.GetScriptableServiceContainer():GetService(CName.new("WSSBridgeStateService"))
  end)

  if ok and container then
    return container
  end

  return nil
end

local function is_native_bridge_active()
  local service = get_bridge_state_service()
  if not service then
    return false
  end

  local ok, active = pcall(function()
    return service:IsBridgeActive()
  end)

  return ok and active == true
end

local function set_native_bridge_active(active)
  local service = get_bridge_state_service()
  if not service then
    return
  end

  pcall(function()
    service:SetBridgeActive(active == true)
  end)
end

local function sync_native_ui_localization()
  local service = get_ui_localization_service()
  if not service then
    return false
  end

  local overrideLocale = read_ui_locale_override()

  local ok = pcall(function()
    service:Reset()
    service:SetOverrideLocale(overrideLocale)

    local effectiveLocale = overrideLocale
    if effectiveLocale == "auto" then
      effectiveLocale = service:GetResolvedLocaleForSync()
    end

    local localeCodes = { "en" }
    if effectiveLocale and effectiveLocale ~= "" and effectiveLocale ~= "auto" and effectiveLocale ~= "en" then
      table.insert(localeCodes, effectiveLocale)
    end

    for _, localeCode in ipairs(localeCodes) do
      local entries = load_ui_locale_entries(localeCode)
      for key, value in pairs(entries) do
        service:SetEntry(localeCode, key, value)
      end
    end
  end)

  if ok then
    uiLocalizationSynced = true
    uiLocalizationSyncElapsed = 0
    return true
  end

  return false
end

local state = {
  open = false,
  overlayVisible = false,
  weapons = {},
  selectedWeaponKey = nil,
  selectedVariantId = nil,
  status = "Press Refresh to scan the inventory.",
  statusLevel = "info",
}

local NATIVE_COMMAND_POLL_INTERVAL = 0.20
local nativeCommandPollElapsed = 0
local nativeSharedStorage = nil

local PRESERVED_STATS = {
  "Quality",
  "ItemLevel",
  "PowerLevel",
  "IsItemPlus",
  "ItemPlusDPS",
}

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

local function push(list, value)
  list[#list + 1] = value
end

local function lower(text)
  if not text then
    return ""
  end

  return string.lower(text)
end

local function contains(text, needle)
  return string.find(lower(text), lower(needle), 1, true) ~= nil
end

local function ends_with(text, suffix)
  if not text or not suffix or suffix == "" then
    return false
  end

  return text:sub(-#suffix) == suffix
end

local function matches_any(text, patterns)
  for _, pattern in ipairs(patterns) do
    if contains(text, pattern) then
      return true
    end
  end

  return false
end

local function starts_with(text, prefix)
  if not text or not prefix then
    return false
  end

  return text:sub(1, #prefix) == prefix
end

local function split_string(text, separator)
  local parts = {}
  if not text or text == "" then
    return parts
  end

  local pattern = "([^" .. separator .. "]+)"
  for part in string.gmatch(text, pattern) do
    push(parts, part)
  end

  return parts
end

local function join_parts(parts, startIndex)
  local joined = {}
  for index = startIndex or 1, #parts do
    push(joined, parts[index])
  end

  return table.concat(joined, "_")
end

local function is_preserved_scope_weapon(baseId)
  return matches_any(baseId, PRESERVED_SCOPE_WEAPON_PATTERNS)
end

local function is_crafted_weapon(baseId)
  return starts_with(baseId, CRAFTABLE_PREFIX)
end

local function get_craftable_family_candidates(baseId)
  local candidates = {}
  if not is_crafted_weapon(baseId) then
    return candidates
  end

  local tail = baseId:sub(#CRAFTABLE_PREFIX + 1)
  if tail == "" then
    return candidates
  end

  push(candidates, "Items.Preset_" .. tail)

  local tailParts = split_string(tail, "_")
  if #tailParts > 1 and CRAFTABLE_TIER_TOKENS[lower(tailParts[1])] then
    push(candidates, "Items.Preset_" .. join_parts(tailParts, 2))
  end

  return candidates
end

local function is_scope_attachment(partInfo)
  return contains(partInfo and partInfo.slotLabel, "scope")
    or contains(partInfo and partInfo.slotLabel, "weaponright")
    or contains(partInfo and partInfo.baseId, "scope")
end

local function split_attachment_parts(baseId, attachments)
  local blocking = {}
  local preserved = {}

  for _, attachmentInfo in ipairs(attachments or {}) do
    if is_preserved_scope_weapon(baseId) and is_scope_attachment(attachmentInfo) then
      push(preserved, attachmentInfo)
    else
      push(blocking, attachmentInfo)
    end
  end

  return blocking, preserved
end

local function set_status(level, message)
  state.statusLevel = level or "info"
  state.status = message or ""
  print("[" .. MOD_NAME .. "] " .. state.status)
end

local function get_redfilesystem_shared_storage()
  if nativeSharedStorage then
    return nativeSharedStorage
  end

  local ok, storage = pcall(function()
    return FileSystem.GetSharedStorage()
  end)

  if ok and storage then
    nativeSharedStorage = storage
    return nativeSharedStorage
  end

  return nil
end

local function read_shared_storage_command_file()
  local storage = get_redfilesystem_shared_storage()
  if not storage then
    return nil
  end

  local okFile, file = pcall(function()
    return storage:GetFile("WeaponSkinSwapper.command.txt")
  end)

  if not okFile or not file then
    return nil
  end

  local okText, payload = pcall(function()
    return file:ReadAsText()
  end)

  if not okText or not payload or payload == "" then
    return nil
  end

  payload = string.gsub(payload, "^%s+", "")
  payload = string.gsub(payload, "%s+$", "")
  if payload == "" then
    return nil
  end

  local okDelete = pcall(function()
    storage:DeleteFile("WeaponSkinSwapper.command.txt")
  end)

  if not okDelete then
    return nil
  end

  return payload
end

local function safe_tdbid_to_string(value)
  local ok, result = pcall(function()
    return TDBID.ToStringDEBUG(value)
  end)

  if ok and result then
    return result
  end

  return ""
end

local function slot_id_to_string(slotID)
  if not slotID then
    return ""
  end

  local asTdbid = safe_tdbid_to_string(slotID)
  if asTdbid ~= "" then
    return asTdbid
  end

  local ok, result = pcall(function()
    return tostring(slotID)
  end)

  if ok and result then
    return result
  end

  return ""
end

local function base_id_from_item_id(itemID)
  if not itemID then
    return ""
  end

  if itemID.id then
    return safe_tdbid_to_string(itemID.id)
  end

  if itemID.tdbid then
    return safe_tdbid_to_string(itemID.tdbid)
  end

  return ""
end

local function item_instance_key(itemID)
  if not itemID then
    return ""
  end

  local ok, result = pcall(function()
    return tostring(ItemID.GetCombinedHash(itemID))
  end)

  if ok and result and result ~= "nil" then
    return result
  end

  return table.concat({
    base_id_from_item_id(itemID),
    tostring(itemID.rngSeed or itemID.seed or ""),
    tostring(itemID.uniqueCounter or itemID.counter or ""),
  }, "#")
end

local function is_valid_item_id(itemID)
  if not itemID then
    return false
  end

  if itemID.id and itemID.id.hash then
    return itemID.id.hash ~= 0
  end

  if itemID.tdbid and itemID.tdbid.hash then
    return itemID.tdbid.hash ~= 0
  end

  return base_id_from_item_id(itemID) ~= ""
end

local function get_display_name(baseId)
  if baseId == "" then
    return "<unknown>"
  end

  local ok, localized = pcall(function()
    return Game.GetLocalizedTextByKey(TDB.GetLocKey(baseId .. ".displayName"))
  end)

  if ok and localized and localized ~= "" then
    return localized
  end

  return baseId
end

local function has_tag(itemData, tag)
  local ok, result = pcall(function()
    return itemData:HasTag(tag)
  end)

  return ok and result or false
end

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

local function tweakdbid_from_string(baseId)
  local ok, result = pcall(function()
    return TweakDBID.new(baseId)
  end)

  if ok and result then
    return result
  end

  return baseId
end

local function get_context()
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

local function prettify_model_family(familyId)
  local label = familyId:gsub("^Items%.Preset_", "")
  return label:gsub("_", " ")
end

local function make_dynamic_model_key(familyId)
  return "__dynamic__" .. lower(familyId:gsub("[^%w]+", "_"))
end

local function tweak_record_exists(recordId)
  local tweakId = tweakdbid_from_string(recordId)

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
    if ends_with(baseId, token) then
      return baseId:sub(1, #baseId - #token)
    end
  end

  return nil
end

local function discover_model_for_base_id(baseId)
  local familyCandidates = {}
  local familyId = get_variant_family_id(baseId)
  if familyId then
    push(familyCandidates, familyId)
  end

  for _, candidate in ipairs(get_craftable_family_candidates(baseId)) do
    push(familyCandidates, candidate)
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
          push(discoveredVariants, {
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
        print("[" .. MOD_NAME .. "] discovered model family " .. candidateFamilyId .. " with " .. tostring(#discoveredVariants) .. " variants.")
        return modelKey
      end
    end
  end

  return nil
end

local function get_inventory_items(ctx)
  local raw = { ctx.ts:GetItemList(ctx.player) }
  if #raw == 0 then
    return {}
  end

  if type(raw[#raw]) == "table" then
    return raw[#raw]
  end

  return raw
end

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

local function get_item_parts(itemData)
  local ok, parts = pcall(function()
    return itemData:GetItemParts()
  end)

  if ok and type(parts) == "table" then
    return parts
  end

  return {}
end

local function inspect_weapon_parts(itemData)
  local result = {
    attachments = {},
    weaponMods = {},
    internalParts = {},
  }

  for _, part in ipairs(get_item_parts(itemData)) do
    local partItemId = part_get_item_id(part)
    local partBaseId = base_id_from_item_id(partItemId)
    local slotID = part_get_slot_id(part)
    local slotLabel = slot_id_to_string(slotID)
    local partData = {
      itemID = partItemId,
      baseId = partBaseId,
      label = get_display_name(partBaseId),
      slotID = slotID,
      slotLabel = slotLabel,
    }

    if matches_any(partBaseId, ATTACHMENT_PATTERNS) or matches_any(slotLabel, ATTACHMENT_SLOT_PATTERNS) then
      push(result.attachments, partData)
    elseif matches_any(partBaseId, WEAPON_MOD_PATTERNS) or matches_any(slotLabel, WEAPON_MOD_SLOT_PATTERNS) then
      push(result.weaponMods, partData)
    elseif matches_any(partBaseId, INTERNAL_PART_PATTERNS) then
      push(result.internalParts, partData)
    else
      push(result.internalParts, partData)
    end
  end

  return result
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

local function apply_stats(ctx, itemData, statSnapshot)
  local statsObjectId = itemData:GetStatsObjectID()

  for _, statName in ipairs(PRESERVED_STATS) do
    local value = statSnapshot[statName]
    if value ~= nil then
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
    end
  end

  return true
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
    if ok and is_valid_item_id(result) then
      return result
    end
  end

  return nil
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

local function get_equipped_weapon_slots(ctx)
  local equipped = {}

  for slotIndex = 0, 2 do
    local itemID = get_equipped_item_in_slot(ctx.pd, slotIndex)
    if is_valid_item_id(itemID) then
      equipped[item_instance_key(itemID)] = slotIndex
    end
  end

  return equipped
end

local function get_model_for_base_id(baseId)
  return VARIANT_INDEX[baseId] or discover_model_for_base_id(baseId)
end

local function get_current_variant_id(baseId, modelKey)
  if VARIANT_INDEX[baseId] then
    return baseId
  end

  if is_crafted_weapon(baseId) and modelKey then
    local model = variants.models[modelKey]
    if model then
      for _, variant in ipairs(model.variants or {}) do
        if ends_with(variant.id, "_Default") then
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

local function get_weapon_entry_by_key(key)
  for _, weapon in ipairs(state.weapons) do
    if weapon.key == key then
      return weapon
    end
  end

  return nil
end

local function get_weapon_entry_by_base_id(baseId)
  for _, weapon in ipairs(state.weapons) do
    if weapon.baseId == baseId then
      return weapon
    end
  end

  return nil
end

local function split_native_command(payload)
  local parts = {}
  for part in string.gmatch(payload or "", "([^|\r\n]+)") do
    push(parts, part)
  end
  return parts
end

local function pick_default_variant_id(weapon)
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

local function describe_part_list(parts)
  if #parts == 0 then
    return "none"
  end

  local names = {}
  for _, part in ipairs(parts) do
    push(names, part.label)
  end

  return table.concat(names, ", ")
end

-- ============================================================
-- classify_weapon: requireModelTable (4-й параметр, за замовчанням
-- true) дозволяє пропустити перевірку get_model_for_base_id для
-- свапів, ініційованих через reds-попап (native bridge). Той UI
-- вже сам підтвердив eligibility через VariantFamilyResolver.reds,
-- який працює через appearanceResourceName і нічого не знає про
-- застарілу захардкоджену таблицю VARIANT_SUFFIXES нижче. Вимога,
-- щоб get_model_for_base_id ТЕЖ впізнав зброю, блокувала свап З
-- будь-якого preset'у, чийого суфіксу немає в VARIANT_SUFFIXES
-- (Training, Amazon, Maiko, Angelica, Krausser...) - саме так
-- гравці застрягали і не могли свапнутись назад.
-- ============================================================
local function classify_weapon(baseId, itemData, parts, requireModelTable)
  if requireModelTable == nil then
    requireModelTable = true
  end

  if not has_tag(itemData, "Weapon") then
    return false, "This item is not a weapon."
  end

  if has_tag(itemData, "Quest") then
    return false, "Blocked: quest weapon."
  end

  if has_tag(itemData, "Iconic") then
    return false, "Blocked: iconic weapon."
  end

  if contains(baseId, "xmod2") or contains(baseId, "x-mod2") then
    return false, "Blocked: x-MOD2 weapon."
  end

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

local function refresh_inventory()
  local ctx, err = get_context()
  if not ctx then
    set_status("error", err)
    return
  end

  local equippedSlots = get_equipped_weapon_slots(ctx)
  local weapons = {}

  for _, invItem in ipairs(get_inventory_items(ctx)) do
    local itemID = invItem:GetID()
    if is_valid_item_id(itemID) then
      local itemData = ctx.ts:GetItemData(ctx.player, itemID)
      if itemData and has_tag(itemData, "Weapon") then
        local baseId = base_id_from_item_id(itemID)
        local modelKey = get_model_for_base_id(baseId)
        local parts = inspect_weapon_parts(itemData)
        local eligible, reason = classify_weapon(baseId, itemData, parts)
        local nativeEligible, nativeReason = classify_weapon(baseId, itemData, parts, false)
        local key = item_instance_key(itemID)
        local crafted = is_crafted_weapon(baseId)
        local currentVariantId = get_current_variant_id(baseId, modelKey)

        push(weapons, {
          key = key,
          itemID = itemID,
          baseId = baseId,
          displayName = get_display_name(baseId),
          modelKey = modelKey,
          modelLabel = modelKey and variants.models[modelKey].label or "No mapping",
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
    if not state.selectedVariantId or get_model_for_base_id(state.selectedVariantId) ~= selectedWeapon.modelKey then
      state.selectedVariantId = pick_default_variant_id(selectedWeapon)
    end
  end

  set_status("info", "Inventory refreshed.")
end

local function snapshot_inventory_keys(ctx)
  local snapshot = {}

  for _, invItem in ipairs(get_inventory_items(ctx)) do
    local itemID = invItem:GetID()
    snapshot[item_instance_key(itemID)] = true
  end

  return snapshot
end

local function find_new_item_instance(ctx, beforeSnapshot, expectedBaseId)
  for _, invItem in ipairs(get_inventory_items(ctx)) do
    local itemID = invItem:GetID()
    local key = item_instance_key(itemID)
    if not beforeSnapshot[key] and base_id_from_item_id(itemID) == expectedBaseId then
      return itemID
    end
  end

  return nil
end

local function give_item(ctx, baseId)
  local tweakId = tweakdbid_from_string(baseId)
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

  if removedID and is_valid_item_id(removedID) then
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

  local parts = inspect_weapon_parts(itemData)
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

  local refreshedParts = inspect_weapon_parts(refreshedData)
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

  local partTdbId = tweakdbid_from_string(partInfo.baseId)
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
  for _, attachmentInfo in ipairs(preservedAttachments or {}) do
    if not detach_part(ctx, oldWeaponID, attachmentInfo) then
      return false, "Could not detach preserved attachment '" .. attachmentInfo.label .. "' from the original weapon."
    end

    if not try_install_part(ctx, newWeaponID, attachmentInfo) then
      if not try_install_part(ctx, oldWeaponID, attachmentInfo) then
        try_install_part_by_base_id(ctx, oldWeaponID, attachmentInfo)
      end
      return false, "Could not preserve attachment '" .. attachmentInfo.label .. "' on the new weapon."
    end

    push(movedParts, attachmentInfo)
  end

  return true
end

-- ============================================================
-- perform_swap(fromNativeBridge): fromNativeBridge=true означає,
-- що свап прийшов з reds-попапу (через shared-storage). У такому
-- разі eligibility береться з weapon.nativeEligible/nativeReason
-- (без вимоги get_model_for_base_id) замість weapon.eligible/reason.
-- Виклик з ImGui-кнопки лишається без аргументу (стара поведінка).
-- ============================================================
local function perform_swap(fromNativeBridge)
  local weapon = get_weapon_entry_by_key(state.selectedWeaponKey)
  if not weapon then
    set_status("error", "Select a weapon first.")
    return
  end

  if not state.selectedVariantId then
    set_status("error", "Select a target skin.")
    return
  end

  local rerollingCurrentVariant = (not weapon.crafted) and state.selectedVariantId == weapon.currentVariantId

  local gateEligible = weapon.eligible
  local gateReason = weapon.reason
  if fromNativeBridge then
    gateEligible = weapon.nativeEligible
    gateReason = weapon.nativeReason
  end

  if not gateEligible then
    set_status("warn", gateReason)
    return
  end

  local ctx, err = get_context()
  if not ctx then
    set_status("error", err)
    return
  end

  local oldItemData = ctx.ts:GetItemData(ctx.player, weapon.itemID)
  if not oldItemData then
    set_status("error", "Could not read the original weapon.")
    return
  end

  local parts = inspect_weapon_parts(oldItemData)
  local eligible, reason = classify_weapon(weapon.baseId, oldItemData, parts, not fromNativeBridge)
  if not eligible then
    set_status("warn", reason)
    return
  end

  local _, preservedAttachments = split_attachment_parts(weapon.baseId, parts.attachments)

  local statsSnapshot = snapshot_stats(ctx, oldItemData)
  local inventoryBefore = snapshot_inventory_keys(ctx)
  local targetVariantId = state.selectedVariantId
  local targetVariantName = get_display_name(targetVariantId)

  if not give_item(ctx, targetVariantId) then
    set_status("error", "Could not create the new weapon.")
    return
  end

  local newWeaponID = find_new_item_instance(ctx, inventoryBefore, targetVariantId)
  if not newWeaponID then
    set_status("error", "The new weapon did not appear in the inventory; the original was left untouched.")
    return
  end

  local newItemData = ctx.ts:GetItemData(ctx.player, newWeaponID)
  if not newItemData then
    remove_item(ctx, newWeaponID)
    set_status("error", "The new weapon exists, but its data could not be read; reverted.")
    return
  end

  local stripOk, stripErr, removedAttachmentCount = strip_baked_attachments(ctx, newWeaponID)
  if not stripOk then
    remove_item(ctx, newWeaponID)
    set_status("error", stripErr .. " Reverted.")
    return
  end

  if removedAttachmentCount > 0 then
    print("[" .. MOD_NAME .. "] removed " .. tostring(removedAttachmentCount) .. " baked attachment(s) from target preset " .. targetVariantId .. ".")
  end

  newItemData = ctx.ts:GetItemData(ctx.player, newWeaponID)
  if not newItemData then
    remove_item(ctx, newWeaponID)
    set_status("error", "Could not re-read the new weapon after cleanup; reverted.")
    return
  end

  local statsOk, statsErr = apply_stats(ctx, newItemData, statsSnapshot)
  if not statsOk then
    remove_item(ctx, newWeaponID)
    set_status("error", statsErr .. " Reverted.")
    return
  end

  local movedParts = {}

  local preservedOk, preservedErr = move_preserved_attachments(ctx, weapon.itemID, newWeaponID, preservedAttachments, movedParts)
  if not preservedOk then
    rollback_new_weapon(ctx, weapon.itemID, newWeaponID, movedParts)
    set_status("error", preservedErr .. " Reverted.")
    return
  end

  for _, modInfo in ipairs(parts.weaponMods) do
    if not detach_part(ctx, weapon.itemID, modInfo) then
      rollback_new_weapon(ctx, weapon.itemID, newWeaponID, movedParts)
      set_status("error", "Could not detach mod '" .. modInfo.label .. "' from the original weapon.")
      return
    end

    if not try_install_part(ctx, newWeaponID, modInfo) then
      try_install_part(ctx, weapon.itemID, modInfo)
      rollback_new_weapon(ctx, weapon.itemID, newWeaponID, movedParts)
      set_status("error", "Could not install mod '" .. modInfo.label .. "' on the new weapon.")
      return
    end

    push(movedParts, modInfo)
  end

  if weapon.equippedSlot ~= nil then
    try_unequip_item(ctx.pd, weapon.itemID)
  end

  if not remove_item(ctx, weapon.itemID) then
    rollback_new_weapon(ctx, weapon.itemID, newWeaponID, movedParts)
    if weapon.equippedSlot ~= nil then
      try_equip_item(ctx.pd, weapon.itemID, weapon.equippedSlot)
    end
    set_status("error", "Could not remove the original weapon. The old weapon was kept.")
    return
  end

  if weapon.equippedSlot ~= nil then
    try_equip_item(ctx.pd, newWeaponID, weapon.equippedSlot)
  end

  state.selectedWeaponKey = item_instance_key(newWeaponID)
  state.selectedVariantId = targetVariantId
  refresh_inventory()
  if rerollingCurrentVariant then
    set_status("ok", "Reroll completed: " .. targetVariantName)
    return
  end

  if weapon.crafted then
    set_status("ok", "Swap completed: " .. weapon.displayName .. " -> " .. targetVariantName .. ". Stats were preserved and the crafted weapon was converted to a preset variant.")
    return
  end

  set_status("ok", "Swap completed: " .. weapon.displayName .. " -> " .. targetVariantName)
end

local function process_native_inventory_command(payload)
  local parts = split_native_command(payload)
  local action = parts[1]
  local weaponKey = parts[2]
  local baseId = parts[3]
  local targetVariantId = parts[4]

  print("[" .. MOD_NAME .. "] native command received: " .. tostring(payload))

  if action ~= "swap" then
    set_status("warn", "Ignored unknown native inventory action: " .. tostring(action))
    return
  end

  if not weaponKey or weaponKey == "" or not targetVariantId or targetVariantId == "" then
    set_status("error", "Ignored malformed native inventory request.")
    return
  end

  refresh_inventory()

  local weapon = get_weapon_entry_by_key(weaponKey)
  if not weapon and baseId and baseId ~= "" then
    weapon = get_weapon_entry_by_base_id(baseId)
  end

  if not weapon then
    set_status("error", "Native inventory request could not find the selected weapon.")
    return
  end

  state.selectedWeaponKey = weapon.key
  state.selectedVariantId = targetVariantId
  perform_swap(true)
end

local function poll_native_inventory_commands(deltaTime)
  nativeCommandPollElapsed = nativeCommandPollElapsed + (deltaTime or 0)
  if nativeCommandPollElapsed < NATIVE_COMMAND_POLL_INTERVAL then
    return
  end

  nativeCommandPollElapsed = 0

  local payload = read_shared_storage_command_file()
  if not payload then
    return
  end

  print("[" .. MOD_NAME .. "] consuming native inventory command from shared-storage")

  local ok, err = pcall(function()
    process_native_inventory_command(payload)
  end)

  set_native_bridge_active(false)

  if not ok then
    set_status("error", "Native inventory bridge failed: " .. tostring(err))
  end
end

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
        state.selectedVariantId = pick_default_variant_id(weapon)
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

  local model = variants.models[weapon.modelKey]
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
  ImGui.TextWrapped("Weapon Mods: " .. describe_part_list(weapon.parts.weaponMods))
  ImGui.TextWrapped("Attachments: " .. describe_part_list(weapon.parts.attachments))
  ImGui.TextWrapped("Internal parts: " .. describe_part_list(weapon.parts.internalParts))
end

local function draw_status()
  ImGui.Separator()
  ImGui.TextWrapped("Status [" .. state.statusLevel .. "]: " .. state.status)
end

local function draw_ui()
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
      refresh_inventory()
    end

    ImGui.SameLine()
    if ImGui.Button(actionLabel) then
      perform_swap()
    end

    draw_weapon_selector()

    selectedWeapon = get_weapon_entry_by_key(state.selectedWeaponKey)
    draw_variant_selector(selectedWeapon)
    draw_selected_weapon_details(selectedWeapon)
    draw_status()
  end

  ImGui.End()
end

registerHotkey("weapon_skin_swapper_toggle", "Weapon Skin Swapper - Toggle Window", function()
  sync_native_ui_localization()
  state.open = not state.open
  if state.open then
    refresh_inventory()
  end
end)

registerForEvent("onOverlayOpen", function()
  sync_native_ui_localization()
  state.overlayVisible = true
  refresh_inventory()
end)

registerForEvent("onOverlayClose", function()
  state.overlayVisible = false
end)

registerForEvent("onDraw", function()
  draw_ui()
end)

registerForEvent("onUpdate", function(deltaTime)
  if is_native_bridge_active() then
    poll_native_inventory_commands(deltaTime)
  end
  if not uiLocalizationSynced then
    uiLocalizationSyncElapsed = uiLocalizationSyncElapsed + (deltaTime or 0)
    if uiLocalizationSyncElapsed >= 1.0 then
      uiLocalizationSyncElapsed = 0
      sync_native_ui_localization()
    end
  end
end)

registerForEvent("onInit", function()
  uiLocalizationSynced = false
  uiLocalizationSyncElapsed = 0
  sync_native_ui_localization()
  mod.ready = true
  state.open = false
  state.overlayVisible = false
  nativeCommandPollElapsed = 0
  set_native_bridge_active(false)
  set_status("info", "Hotkey registered. Open the window from CET.")
end)

return mod
