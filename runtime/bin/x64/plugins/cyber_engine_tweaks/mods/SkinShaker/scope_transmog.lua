-- Compatibility entry point; the implementation lives under shaker/.
return function(utils, weaponData, reader, logger, sourceIDs)
  return dofile("shaker/scope_transmog.lua")(utils, weaponData, reader, logger,
    dofile("lib/ironfixer.lua"), dofile("lib/scope_appearance.lua"), sourceIDs)
end
