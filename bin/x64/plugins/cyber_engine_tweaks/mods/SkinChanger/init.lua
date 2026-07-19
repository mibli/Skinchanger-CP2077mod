local MOD_NAME = "Skin Changer"
local mod = {
  name = MOD_NAME,
  ready = false,
  version = "1.1.0",
}

print("[" .. MOD_NAME .. "] loading...")

-- ============================================================
-- Module wiring. Each file is dofile()'d exactly once, here.
-- utils/localization/native_bridge are stateless-ish and just
-- return a table; weapon_data/swap_engine/inventory_ui return a
-- constructor function that takes their dependencies explicitly,
-- so nothing is duplicated and the dependency graph is explicit:
--
--   utils            (no deps)
--   localization      (no deps)
--   native_bridge     (no deps)
--   weapon_data       (utils)
--   swap_engine       (utils, weapon_data)
--   inventory_ui      (utils, weapon_data, swap_engine)
-- ============================================================

local utils = dofile("utils.lua")
local localization = dofile("localization.lua")
local nativeBridge = dofile("native_bridge.lua")
local weaponData = dofile("weapon_data.lua")(utils)
local swapEngine = dofile("swap_engine.lua")(utils, weaponData)
local inventoryUI = dofile("inventory_ui.lua")(utils, weaponData, swapEngine)

-- ============================================================
-- Native bridge wiring: a swap command from the reds popup just
-- calls into inventoryUI.swap_native(); any error is reported
-- through the same status line the ImGui overlay uses.
-- ============================================================

local function on_native_command(action, weaponKey, baseId, targetVariantId)
  inventoryUI.swap_native(weaponKey, baseId, targetVariantId)
end

local function on_native_error(message)
  inventoryUI.set_status("error", message)
end

-- ============================================================
-- Hotkeys / CET events
-- ============================================================

registerHotkey("weapon_skin_swapper_toggle", "Weapon Skin Swapper - Toggle Window", function()
  localization.sync()
  inventoryUI.toggle_open()
end)

registerForEvent("onOverlayOpen", function()
  localization.sync()
  inventoryUI.set_overlay_visible(true)
end)

registerForEvent("onOverlayClose", function()
  inventoryUI.set_overlay_visible(false)
end)

registerForEvent("onDraw", function()
  inventoryUI.draw()
end)

registerForEvent("onUpdate", function(deltaTime)
  nativeBridge.poll(deltaTime, on_native_command, on_native_error)
  localization.tick(deltaTime)
end)

registerForEvent("onInit", function()
  localization.reset_sync_state()
  localization.sync()
  nativeBridge.set_active(false)
  mod.ready = true
  inventoryUI.set_status("info", "Hotkey registered. Open the window from CET.")
end)

return mod
