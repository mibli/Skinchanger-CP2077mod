-- ============================================================
-- on_demand.lua - 1.7.8-test3: looks made on demand (core/SkinOnDemandLooks.reds).
--
-- Guns of mass-made weapon sets (Iconic Weaponsmith's ~7,000 "convert to iconic" records) no longer get their look
-- records at game start; the reds side makes them the first time such a gun is looked at in the inventory. A gun the
-- player put one of those looks on must have its records before a save loads, so:
--   * remember(recordId): when we give the player an item on such a record, the gun's name goes into
--     on-demand-guns.txt (this folder, one name per line, never removed);
--   * startup(): at the first CET update (main menu - before any save can load, after every CET mod's onInit) the
--     looks of every remembered gun are made again, with the same names.
-- On a setup without such sets the reds side reports 0 and nothing here does anything.
-- ============================================================

local OnDemand = {}
local function trace(message)
  if OnDemand.logger then OnDemand.logger.trace("catalogue",message) else print(message) end
end
local function warn(message)
  if OnDemand.logger then OnDemand.logger.warn("catalogue",message) else print(message) end
end

local FILE = "on-demand-guns.txt"
local known = nil
local list = {}
local started = false

local function service()
  local ok, s = pcall(function()
    return Game.GetScriptableServiceContainer():GetService(CName.new("SCPOnDemandLooks"))
  end)
  if ok and s then
    return s
  end
  return nil
end

local function load()
  if known then
    return
  end
  known = {}
  list = {}
  local f = io.open(FILE, "r")
  if not f then
    return
  end
  for line in f:lines() do
    local name = (line or ""):gsub("%s+$", ""):gsub("^%s+", "")
    if name ~= "" and not known[name] then
      known[name] = true
      table.insert(list, name)
    end
  end
  f:close()
end

-- true once done (or nothing to do); false while the reds service is not up yet (try again next frame)
function OnDemand.startup()
  if started then
    return true
  end
  local s = service()
  if not s then
    return false
  end
  started = true
  load()
  local okCount, count = pcall(function() return s:DeferredCount() end)
  count = (okCount and tonumber(count)) or 0
  if count <= 0 then
    if #list > 0 then
      trace("[SkinChangerPlus] looks on demand: none needed on this setup (" .. #list .. " remembered guns not here)")
    end
    return true
  end
  pcall(function() s:Prewarm() end)
  local made = 0
  for _, gun in ipairs(list) do
    local ok, n = pcall(function() return s:Ensure(gun) end)
    if ok and tonumber(n) then
      made = made + tonumber(n)
    end
  end
  trace("[SkinChangerPlus] looks on demand: " .. count .. " guns of mass-made weapon sets get their looks when first"
    .. " opened (not at game start); " .. #list .. " remembered, " .. made .. " looks made again")
  return true
end

-- called after an item was given to the player on recordId (swap_engine give_item)
function OnDemand.remember(recordId)
  if type(recordId) ~= "string" or not recordId:find("^Items%.SCP") then
    return
  end
  local s = service()
  if not s then
    return
  end
  local ok, gun = pcall(function() return s:OnDemandGun(recordId) end)
  if not ok or type(gun) ~= "string" or gun == "" then
    return
  end
  load()
  if known[gun] then
    return
  end
  known[gun] = true
  table.insert(list, gun)
  -- added at the end; if append is refused, the whole list is written (one line per gun ever skinned - small)
  local f = io.open(FILE, "a")
  if f then
    f:write(gun .. "\n")
    f:close()
    return
  end
  f = io.open(FILE, "w")
  if not f then
    warn("[SkinChangerPlus] looks on demand: could not write " .. FILE .. " - " .. gun .. " may lose its look after a restart")
    return
  end
  f:write(table.concat(list, "\n") .. "\n")
  f:close()
end

return OnDemand
