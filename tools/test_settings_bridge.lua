local create = dofile("runtime/bin/x64/plugins/cyber_engine_tweaks/mods/SkinShaker/settings_bridge.lua")
local config = {available=false, debug=false, animation="instant"}
function config:HasModSettings() return self.available end
function config:DebugLoggingEnabled() return self.debug end
function config:ReassemblyAnimationMode() return self.animation end
local logs, animations = {}, {}
local bridge = create(function() return config end,
  function(value, ...) assert(select("#", ...) == 0); logs[#logs+1] = value end,
  function(value) animations[#animations+1] = value end)
bridge.tick(0, true)
assert(#logs == 0 and #animations == 0)
config.available = true
bridge.tick(0.2)
assert(#logs == 1 and logs[1] == false and animations[1] == "instant")
config.debug, config.animation = true, "normal"
bridge.tick(0.05)
assert(#logs == 1)
bridge.tick(0.2)
assert(logs[2] == true and animations[2] == "normal")
bridge.tick(0.2)
assert(#logs == 2 and #animations == 2)
config.animation = "first_equip"
bridge.tick(0.2)
assert(animations[3] == "first_equip")
config.animation = "invalid"
bridge.tick(0.2)
assert(#animations == 3)
config.debug = false
bridge.tick(0.2)
assert(logs[3] == false)
config.available = false
bridge.tick(0.2)
config.available, config.animation = true, "instant"
bridge.tick(0.2)
assert(#logs == 4 and animations[4] == "instant")
print("settings bridge tests passed")
