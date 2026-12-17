-- ============================================================
-- slot_lists.lua - our skin records follow their vanilla gun's
-- attachment list (1.5.0).
--
-- Madcat221 (Nexus, 2 Oct 2026): with Unlocked Attachments, a gun
-- refuses unusual scopes / muzzles after a skin change, and allows
-- them again on the default skin. Unlocked Attachments (CET) sets a
-- bigger .slotPartList on a NAMED list of vanilla records in its
-- onInit; our Items.SCP*_<vanilla>__<look> records are copies made
-- earlier, so they keep the old list.
--
-- Here, once every CET mod's onInit has run (first onUpdate), each of
-- our weapon records takes the CURRENT .slotPartList of the vanilla
-- record it was made from. Generic: whatever any mod changed on the
-- vanilla gun, the skins follow - nothing of Unlocked Attachments is
-- copied, and without such a mod nothing changes (the lists match).
-- ============================================================

local SlotLists = {}
local function trace(message)
  if SlotLists.logger then SlotLists.logger.trace("catalogue",message) else print(message) end
end
local function warn(message)
  if SlotLists.logger then SlotLists.logger.warn("catalogue",message) else print(message) end
end

local function same_list(a, b)
  if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then
    return false
  end
  for i = 1, #a do
    if tostring(a[i]) ~= tostring(b[i]) then
      return false
    end
  end
  return true
end

-- Items.SCPI_Preset_Unity_Agent__default -> Items.Preset_Unity_Agent
local function vanilla_name_for(name)
  local rest = string.match(name, "^Items%.SCP%u?_(.+)$")
  if not rest then
    return nil
  end
  local base = string.match(rest, "^(.+)__.+$")   -- greedy: cuts at the LAST "__" (looks like dying_night)
  if not base then
    return nil
  end
  return "Items." .. base
end

-- 1.7.10-test9: another mod's copy of one of our records (PreemWeaponsmith: Items.SCP_X__pimp2_PreemTech) is not
-- ours to change. Same test as WeaponSkinChanger.reds IsOtherModsCopy: cutting the look part at an "_" leaves a
-- record that exists and wears the same look.
local function is_other_mods_copy(name)
  local cut = nil
  local from = 1
  while true do
    local s = string.find(name, "__", from, true)
    if not s then break end
    cut = s
    from = s + 1
  end
  if not cut then
    return false
  end
  local lookStart = cut + 2
  local app = nil
  for k = #name, lookStart + 1, -1 do
    if string.sub(name, k, k) == "_" then
      local source = string.sub(name, 1, k - 1)
      if TweakDB:GetRecord(source) ~= nil then
        if app == nil then
          app = tostring(TweakDB:GetFlat(name .. ".appearanceName"))
        end
        if tostring(TweakDB:GetFlat(source .. ".appearanceName")) == app then
          return true
        end
      end
    end
  end
  return false
end

function SlotLists.mirror(utils)
  local checked, changed, noVanilla = 0, 0, 0
  local ok, err = pcall(function()
    for _, record in ipairs(TweakDB:GetRecords("gamedataWeaponItem_Record")) do
      local name = utils.safe_tdbid_to_string(record:GetID())
      local vanilla = vanilla_name_for(name)
      if vanilla and is_other_mods_copy(name) then
        vanilla = nil
      end
      if vanilla then
        checked = checked + 1
        local wanted = TweakDB:GetFlat(vanilla .. ".slotPartList")
        if wanted == nil or TweakDB:GetRecord(vanilla) == nil then
          noVanilla = noVanilla + 1
        else
          local mine = TweakDB:GetFlat(name .. ".slotPartList")
          if not same_list(wanted, mine) then
            TweakDB:SetFlat(name .. ".slotPartList", wanted)
            changed = changed + 1
          end
        end
      end
    end
  end)
  if ok then
    trace("[Weapon Skin Changer] attachment lists: " .. checked .. " skin records checked, " .. changed
      .. " now follow their vanilla gun (another mod changed it), " .. noVanilla .. " without a vanilla gun")
  else
    warn("[Weapon Skin Changer] attachment lists: could not check (" .. tostring(err) .. ")")
  end
end

return SlotLists
