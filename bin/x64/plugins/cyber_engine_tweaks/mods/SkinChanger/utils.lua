-- ============================================================
-- utils.lua - stateless string helpers + TweakDB/ItemID helpers.
-- No dependencies on other mod files. Safe to dofile() more than
-- once (pure functions only, no mutable state), but init.lua
-- only does it once and passes the returned table around.
-- ============================================================

local Utils = {}

function Utils.push(list, value)
  list[#list + 1] = value
end

function Utils.lower(text)
  if not text then
    return ""
  end

  return string.lower(text)
end

function Utils.contains(text, needle)
  return string.find(Utils.lower(text), Utils.lower(needle), 1, true) ~= nil
end

function Utils.ends_with(text, suffix)
  if not text or not suffix or suffix == "" then
    return false
  end

  return text:sub(-#suffix) == suffix
end

function Utils.starts_with(text, prefix)
  if not text or not prefix then
    return false
  end

  return text:sub(1, #prefix) == prefix
end

function Utils.split_string(text, separator)
  local parts = {}
  if not text or text == "" then
    return parts
  end

  local pattern = "([^" .. separator .. "]+)"
  for part in string.gmatch(text, pattern) do
    Utils.push(parts, part)
  end

  return parts
end

function Utils.join_parts(parts, startIndex)
  local joined = {}
  for index = startIndex or 1, #parts do
    Utils.push(joined, parts[index])
  end

  return table.concat(joined, "_")
end

function Utils.matches_any(text, patterns)
  for _, pattern in ipairs(patterns) do
    if Utils.contains(text, pattern) then
      return true
    end
  end

  return false
end

function Utils.safe_tdbid_to_string(value)
  local ok, result = pcall(function()
    return TDBID.ToStringDEBUG(value)
  end)

  if ok and result then
    return result
  end

  return ""
end

function Utils.slot_id_to_string(slotID)
  if not slotID then
    return ""
  end

  local asTdbid = Utils.safe_tdbid_to_string(slotID)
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

function Utils.base_id_from_item_id(itemID)
  if not itemID then
    return ""
  end

  if itemID.id then
    return Utils.safe_tdbid_to_string(itemID.id)
  end

  if itemID.tdbid then
    return Utils.safe_tdbid_to_string(itemID.tdbid)
  end

  return ""
end

function Utils.item_instance_key(itemID)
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
    Utils.base_id_from_item_id(itemID),
    tostring(itemID.rngSeed or itemID.seed or ""),
    tostring(itemID.uniqueCounter or itemID.counter or ""),
  }, "#")
end

function Utils.is_valid_item_id(itemID)
  if not itemID then
    return false
  end

  if itemID.id and itemID.id.hash then
    return itemID.id.hash ~= 0
  end

  if itemID.tdbid and itemID.tdbid.hash then
    return itemID.tdbid.hash ~= 0
  end

  return Utils.base_id_from_item_id(itemID) ~= ""
end

function Utils.tweakdbid_from_string(baseId)
  local ok, result = pcall(function()
    return TweakDBID.new(baseId)
  end)

  if ok and result then
    return result
  end

  return baseId
end

function Utils.has_tag(itemData, tag)
  local ok, result = pcall(function()
    return itemData:HasTag(tag)
  end)

  return ok and result or false
end

function Utils.get_display_name(baseId)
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

return Utils
