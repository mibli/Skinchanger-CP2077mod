-- Sync optional native Mod Settings without overwriting console diagnostics
-- on every update. The menu takes effect on startup or a changed value.
return function(getService, applyDebug, applyAnimation)
  local elapsed, lastDebug, lastAnimation = 0, nil, nil
  local self = {}
  function self.tick(dt, force)
    elapsed = elapsed + (dt or 0)
    if not force and elapsed < 0.2 then return end
    elapsed = 0
    local service = getService()
    if not service or not service:HasModSettings() then
      lastDebug, lastAnimation = nil, nil
      return
    end
    local debug = service:DebugLoggingEnabled()
    if type(debug) == "boolean" and debug ~= lastDebug then
      applyDebug(debug)
      lastDebug = debug
    end
    local animation = service:ReassemblyAnimationMode()
    if (animation == "instant" or animation == "normal" or animation == "first_equip")
      and animation ~= lastAnimation then
      applyAnimation(animation)
      lastAnimation = animation
    end
  end
  return self
end
