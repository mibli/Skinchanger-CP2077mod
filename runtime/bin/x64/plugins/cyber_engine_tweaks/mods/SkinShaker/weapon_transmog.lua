-- Compatibility entry point; SkinShaker owns the weapon preferences.
return function(utils, weaponData, resolver, logger)
  return dofile("shaker/weapon_transmog.lua")(utils, weaponData, resolver, logger, dofile("lib/ironfixer.lua"))
end
