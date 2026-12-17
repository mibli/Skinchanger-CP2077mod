-- ============================================================
-- axl_notice.lua - one in-game notice when ArchiveXL is not running (1.7.10-test6).
--
-- snowsnarck (Nexus): ArchiveXL never loaded in his game for weeks; the only sign was the
-- "[Weapon Skin Changer] WARNING: ArchiveXL ..." line in the CET log, so he never knew.
-- Now, when look_tag_fallback.lua finds ArchiveXL missing (or too old), one HUD warning line
-- (core\ArchiveXLNotice.reds, text "popup.archivexl_missing" in every language) shows once per
-- game start, a few seconds into free play: a save is loaded, no menu is open, no scene or
-- conversation is running. With a working ArchiveXL nothing is ever shown.
--
-- Test without touching ArchiveXL (CET console):
--   GetMod("SkinChangerPlus").test_axl_notice()
-- -> the same notice is queued and shows the same way (once), e.g. call it in the main menu,
-- then load a save.
-- ============================================================

local Notice = {}
local function trace(message)
  if Notice.logger then Notice.logger.trace("lifecycle",message) else print(message) end
end
local function warn(message)
  if Notice.logger then Notice.logger.warn("lifecycle",message) else print(message) end
end
local function manual(message)
  if Notice.logger then Notice.logger.manual("lifecycle",message) else print(message) end
end

local WAIT_SECONDS = 5.0     -- free play this long without a break before the notice shows
local pending = false
local forced = false
local calm = 0.0             -- seconds of uninterrupted free play so far
local tries = 0
local startStamp = nil       -- game clock when the wait began: it stands still on loading / "press to continue" screens

local function in_free_play()
  local player = Game.GetPlayer()
  if player == nil then
    return false
  end
  local okPre, pre = pcall(function()
    return GetSingleton("inkMenuScenario"):GetSystemRequestsHandler():IsPreGame()
  end)
  if okPre and pre == true then
    return false
  end
  local okMenu, menu = pcall(function()
    local defs = Game.GetAllBlackboardDefs()
    return Game.GetBlackboardSystem():Get(defs.UI_System):GetBool(defs.UI_System.IsInMenu)
  end)
  if (not okMenu) or menu == true then
    return false
  end
  -- scenes / conversations / cutscenes: tier above 1 (gamePSMHighLevel SceneTier1 = free play)
  local okTier, tier = pcall(function()
    local defs = Game.GetAllBlackboardDefs()
    return player:GetPlayerStateMachineBlackboard():GetInt(defs.PlayerStateMachine.SceneTier)
  end)
  if okTier and type(tier) == "number" and tier > 1 then
    return false
  end
  return true
end

local function game_clock()
  local ok, stamp = pcall(function() return Game.GetTimeSystem():GetGameTimeStamp() end)
  if ok and type(stamp) == "number" then
    return stamp
  end
  return nil
end

local function show()
  local ok, shown = pcall(function()
    local service = Game.GetScriptableServiceContainer():GetService(CName.new("SCPArchiveXLNotice"))
    if service == nil then
      return false
    end
    return service:Show()
  end)
  return ok and shown == true
end

-- look_tag_fallback.apply() said ArchiveXL is not usable: show the notice once this game start.
function Notice.arm()
  pending = true
  calm = 0.0
end

-- CET console test: queue the same notice even though ArchiveXL is fine.
function Notice.force()
  pending = true
  forced = true
  calm = 0.0
  tries = 0
  manual("[SkinChangerPlus] test_axl_notice: the ArchiveXL notice will show after " .. WAIT_SECONDS
    .. " s of free play (save loaded, no menu, no scene)")
end

function Notice.tick(deltaTime)
  if not pending then
    return
  end
  if not in_free_play() then
    calm = 0.0
    startStamp = nil
    return
  end
  if calm == 0.0 then
    startStamp = game_clock()
  end
  calm = calm + (deltaTime or 0)
  if calm < WAIT_SECONDS then
    return
  end
  calm = 0.0
  -- the world must really have been running during the wait (the game clock moved)
  local now = game_clock()
  if startStamp ~= nil and now ~= nil and now <= startStamp then
    startStamp = nil
    return
  end
  startStamp = nil
  if show() then
    pending = false
    trace("[SkinChangerPlus] ArchiveXL notice shown in game" .. (forced and " (console test)" or ""))
    forced = false
    return
  end
  tries = tries + 1
  if tries >= 3 then
    pending = false
    warn("[SkinChangerPlus] ArchiveXL notice could not be shown (notice service not found) - see the WARNING line above")
  end
end

return Notice
