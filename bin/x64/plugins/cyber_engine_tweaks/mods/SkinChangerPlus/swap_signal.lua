-- ============================================================
-- PUBLIC "gun swapped" signal (1.7.8-cwc-test1, 17 Nov 2026). Guide: docs\PUBLIC-API.md.
--
-- swap_engine.lua calls these at the moment a swap can no longer be rolled back. Each call:
--   1. goes to the reds side (SCPSwapSignal, core/SwapSignal.reds), which logs it to
--      r6\storages\shared\SkinChangerPlus.api.txt and hands it to every redscript listener
--      (SkinChangerPlus.Api.SCPSwapEvents);
--   2. goes to every CET listener registered through GetMod("SkinChangerPlus").api (below);
--   3. prints one line to the CET log.
-- Nothing here can fail a swap: every step is wrapped, a broken listener is reported and skipped.
-- ============================================================

local Signal = {}
local function trace(message)
  if Signal.logger then Signal.logger.trace("api",message) else print(message) end
end
local function warn(message)
  if Signal.logger then Signal.logger.warn("api",message) else print(message) end
end

Signal.VERSION = 1

local listeners = { weapon = {}, part = {}, look = {} }

-- 1.7.9-test6: Custom Weapon Colours paint moves with the gun (cwc_paint.lua; does nothing without CWC).
local okPaint, cwcPaint = pcall(dofile, "cwc_paint.lua")
if not okPaint then
  Signal.loadError = "cwc_paint.lua failed to load: " .. tostring(cwcPaint)
  cwcPaint = nil
end

local function reds_signal()
  local ok, sys = pcall(function()
    return Game.GetScriptableSystemsContainer():Get(CName.new("SCPSwapSignal"))
  end)
  if ok and sys then
    return sys
  end
  ok, sys = pcall(function()
    return Game.GetScriptableSystemsContainer():Get("SCPSwapSignal")
  end)
  if ok and sys then
    return sys
  end
  return nil
end

local function key(itemID)
  local ok, k = pcall(function() return tostring(ItemID.GetCombinedHash(itemID)) end)
  return ok and (string.gsub(k or "", "[Uu][Ll][Ll]$", "")) or "?"
end

local function record(itemID)
  local ok, name = pcall(function() return TDBID.ToStringDEBUG(itemID.id) end)
  return ok and tostring(name) or "?"
end

local function call_listeners(kind, info)
  for i, fn in ipairs(listeners[kind]) do
    local ok, err = pcall(fn, info)
    if not ok then
      warn("[SkinChangerPlus] api: CET listener " .. kind .. " #" .. i .. " failed: " .. tostring(err))
    end
  end
end

-- A gun was replaced: oldID is gone, newID took its place. reason: "swap", "undo", "redo", "uninstall" (the reds side
-- turns "swap" into "look" / "krausser" / "restore" when the picker said which).
function Signal.weapon_replaced(oldID, newID, reason)
  reason = reason or "swap"
  trace("[SkinChangerPlus] api: weapon replaced (" .. reason .. ") " .. key(oldID) .. " " .. record(oldID)
    .. " -> " .. key(newID) .. " " .. record(newID))
  if cwcPaint then
    -- 1.7.9-test9: the picker's reason ("look" / "krausser" / "restore"...), read before the reds side uses it up
    local effective = reason
    local sysNow = reds_signal()
    if sysNow then
      pcall(function()
        local r = sysNow:EffectiveReason(reason)
        if r ~= nil and tostring(r) ~= "" then effective = tostring(r) end
      end)
    end
    local okMove, moveErr = pcall(cwcPaint.weapon_replaced, oldID, newID, effective)
    if not okMove then
      warn("[SkinChangerPlus] api: CWC paint move failed: " .. tostring(moveErr))
    end
  end
  local sys = reds_signal()
  if sys then
    local ok, err = pcall(function() sys:WeaponReplaced(oldID, newID, reason) end)
    if not ok then
      warn("[SkinChangerPlus] api: reds signal failed: " .. tostring(err))
    end
  end
  call_listeners("weapon", { oldItemID = oldID, newItemID = newID, reason = reason })
end

-- A part on weaponID was replaced: oldID -> newID in slot (e.g. "AttachmentSlots.Scope").
-- reason: "scope_look", "attachment_tier", "mod_tier", "uninstall".
function Signal.part_replaced(weaponID, oldID, newID, slot, reason)
  reason = reason or "swap"
  slot = slot or ""
  trace("[SkinChangerPlus] api: part replaced (" .. reason .. ", " .. slot .. ") on " .. key(weaponID) .. ": "
    .. key(oldID) .. " " .. record(oldID) .. " -> " .. key(newID) .. " " .. record(newID))
  local sys = reds_signal()
  if sys then
    local ok, err = pcall(function() sys:PartReplaced(weaponID, oldID, newID, slot, reason) end)
    if not ok then
      warn("[SkinChangerPlus] api: reds signal failed: " .. tostring(err))
    end
  end
  if cwcPaint then
    local okPart, partErr = pcall(cwcPaint.part_replaced, weaponID, oldID, newID, slot, reason)
    if not okPart then
      warn("[SkinChangerPlus] api: CWC part repaint failed: " .. tostring(partErr))
    end
  end
  call_listeners("part", { weaponItemID = weaponID, oldItemID = oldID, newItemID = newID, slot = slot, reason = reason })
end

-- A gun kept its item and record; only the record's look changed (Johnny's Malorian). itemID may be nil.
function Signal.look_changed_in_place(itemID, rec, oldLook, newLook, reason)
  reason = reason or "record_look"
  trace("[SkinChangerPlus] api: look changed in place (" .. reason .. ") " .. tostring(rec) .. " " .. tostring(oldLook)
    .. " -> " .. tostring(newLook))
  local sys = reds_signal()
  if sys and itemID then
    local ok, err = pcall(function() sys:LookChangedInPlace(itemID, rec, oldLook, newLook, reason) end)
    if not ok then
      warn("[SkinChangerPlus] api: reds signal failed: " .. tostring(err))
    end
  end
  call_listeners("look", { itemID = itemID, record = rec, oldLook = oldLook, newLook = newLook, reason = reason })
end

-- The table other CET mods get as GetMod("SkinChangerPlus").api
--   local scp = GetMod("SkinChangerPlus")
--   if scp and scp.api and scp.api.version >= 1 then
--     scp.api.on_weapon_replaced(function(e) ... e.oldItemID, e.newItemID, e.reason ... end)
--   end
-- 1.7.9-test7: the COLOURS tab's APPLY and UNDO SKIN reach cwc_paint.lua through here (nil without the file)
Signal.cwc = cwcPaint
if cwcPaint and cwcPaint.register_overrides then
  -- swap_signal.lua is loaded at the top of init.lua, before onInit: Override must run in onInit, so init.lua calls this
  Signal.register_cwc_overrides = cwcPaint.register_overrides
end

function Signal.public_table()
  return {
    version = Signal.VERSION,
    on_weapon_replaced = function(fn) if type(fn) == "function" then table.insert(listeners.weapon, fn) end end,
    on_part_replaced = function(fn) if type(fn) == "function" then table.insert(listeners.part, fn) end end,
    on_look_changed_in_place = function(fn) if type(fn) == "function" then table.insert(listeners.look, fn) end end,
  }
end

return Signal
