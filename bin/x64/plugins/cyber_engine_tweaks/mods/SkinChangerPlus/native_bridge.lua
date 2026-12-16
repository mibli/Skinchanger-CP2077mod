-- ============================================================
-- native_bridge.lua - bridge to the reds popup via RedFileSystem
-- shared storage. Knows nothing about weapons or swap logic -
-- just polls for a "swap|key|baseId|targetVariantId|seed" command line
-- and hands the parsed pieces to a caller-supplied callback.
-- ============================================================

local NativeBridge = {}

local MOD_NAME = "SkinChangerPlus"
local NATIVE_COMMAND_POLL_INTERVAL = 0.20
local nativeCommandPollElapsed = 0
local nativeSharedStorage = nil

local function get_bridge_state_service()
  local ok, container = pcall(function()
    return Game.GetScriptableServiceContainer()
  end)

  if not ok or not container then
    return nil
  end

  ok, container = pcall(function()
    return container:GetService("SCPBridgeStateService")
  end)

  if ok and container then
    return container
  end

  ok, container = pcall(function()
    return Game.GetScriptableServiceContainer():GetService(CName.new("SCPBridgeStateService"))
  end)

  if ok and container then
    return container
  end

  return nil
end

function NativeBridge.is_active()
  local service = get_bridge_state_service()
  if not service then
    return false
  end

  local ok, active = pcall(function()
    return service:IsBridgeActive()
  end)

  return ok and active == true
end

function NativeBridge.set_active(active)
  local service = get_bridge_state_service()
  if not service then
    return
  end

  pcall(function()
    service:SetBridgeActive(active == true)
  end)
end

-- true once SCPBridgeStateService.SetCetRunning() was reached (the reds side then knows CET runs our Lua)
function NativeBridge.mark_cet_running()
  local service = get_bridge_state_service()
  if not service then
    return false
  end

  local ok = pcall(function()
    service:SetCetRunning()
  end)
  return ok == true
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
    return storage:GetFile("SkinChangerPlus.command.txt")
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
    storage:DeleteFile("SkinChangerPlus.command.txt")
  end)

  if not okDelete then
    return nil
  end

  return payload
end

local function split_native_command(payload)
  local parts = {}
  for part in string.gmatch(payload or "", "([^|\r\n]+)") do
    parts[#parts + 1] = part
  end
  return parts
end

-- poll(deltaTime, onCommand, onError)
--   onCommand(action, weaponKey, baseId, targetVariantId, seed, fifth) is called
--   whenever a command line is consumed from shared storage.
--   `fifth` is the raw fifth field. For "swap" it is the seed (already parsed
--   into `seed`); for "scope" it is the look's display name, because a scope has
--   no seed to pin - visualTags does that job - and lua has no catalogue to look
--   a pretty name up in.
--   onError(message) is called if onCommand throws, or if the
--   command is malformed/unknown - message is a human-readable string.
function NativeBridge.poll(deltaTime, onCommand, onError)
  if not NativeBridge.is_active() then
    return
  end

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

  local parts = split_native_command(payload)
  local action = parts[1]
  local weaponKey = parts[2]
  local baseId = parts[3]
  local targetVariantId = parts[4]
  local targetSeed = tonumber(parts[5])

  print("[" .. MOD_NAME .. "] native command received: " .. tostring(payload))

  local ok, err = pcall(function()
    if action ~= "swap" and action ~= "back" and action ~= "forward" and action ~= "scope" and action ~= "previewscope"
       and action ~= "parts" and action ~= "colourpreset" and action ~= "previewcolour" then
      error("Ignored unknown native inventory action: " .. tostring(action))
    end

    if not weaponKey or weaponKey == "" then
      error("Ignored malformed native inventory request.")
    end

    if (action == "swap" or action == "scope" or action == "previewscope" or action == "parts") and (not targetVariantId or targetVariantId == "") then
      error("Ignored malformed native inventory request.")
    end

    -- 1.7.9-test7 "colourpreset|key|base|<preset name>": a preset name may itself hold "|" - put it back together
    -- 1.7.10-test2 "previewcolour|key|base|<preset name>" (COLOURS tab PREVIEW): same layout
    if action == "colourpreset" or action == "previewcolour" then
      targetVariantId = table.concat(parts, "|", 4)
      if targetVariantId == "" then
        error("Ignored malformed native inventory request.")
      end
    end
    onCommand(action, weaponKey, baseId, targetVariantId, targetSeed, parts[5])
  end)

  NativeBridge.set_active(false)

  if not ok and onError then
    onError("Native inventory bridge failed: " .. tostring(err))
  end
end

return NativeBridge
