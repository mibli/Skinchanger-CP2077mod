-- FNV-1a 64-bit hashes of the two canonical housing depot paths:
-- <base|ep1>/weapons/firearms/attachments/scope/w_att__scope_<model>/
-- entities/meshes/w_att__scope_<model>[_01].mesh
-- This is the same housing filename rule as generate-scope-pack.py.
-- Strings preserve all 64 bits, including CET's LuaJIT unsigned hashes.
-- Do not infer identity from component names: multiple unrelated meshes
-- have identical-looking names on long_01 and short_06.
local HOUSING_HASHES = {
  short_01 = { ["11820591644851727409"] = true, ["15486276965052571319"] = true },
  short_02 = { ["10139485671849410253"] = true, ["14019526922557570611"] = true },
  short_03 = { ["18351232159104803861"] = true, ["10683171639424709979"] = true },
  short_04 = { ["14331672131868933145"] = true, ["14419122440385291455"] = true },
  short_05 = { ["11719721707910982057"] = true, ["8998824327355912591"] = true },
  short_06 = { ["16879993117747476381"] = true, ["121931447557850563"] = true },
  short_07 = { ["5271199198376620677"] = true, ["438914973583161035"] = true },
  long_01 = { ["16177741713405767885"] = true, ["10919310306352735283"] = true },
  long_02 = { ["1213688811025508611"] = true, ["1461635752147956537"] = true },
  long_03 = { ["751959615084922197"] = true, ["7888639529593349275"] = true },
  long_04 = { ["14158258589115127599"] = true, ["16383205815586283845"] = true },
  long_05 = { ["15940888509565926829"] = true, ["3385461014217997011"] = true },
  long_06 = { ["6068678248580081108"] = true, ["10246188776979375808"] = true },
  sniper_01 = { ["5423492510349936519"] = true, ["4782958455151122365"] = true },
  sniper_02 = { ["2806013244486893917"] = true, ["13214697214677560451"] = true },
  sniper_03 = { ["1400578672973018043"] = true, ["5641608648124775505"] = true },
}

-- Appearance definition names are not always the housing mesh's names.
-- Verified against the native .app/.mesh recipe audit; keep the saved tag
-- unchanged and translate only at the component boundary.
local HOUSING_APPEARANCE_ALIASES = {
  short_02 = {
    military1 = "military_1", military2 = "military_2",
    neon1 = "neon_1", neon2 = "neon_2",
    pimp1 = "pimp_1", pimp2 = "pimp_2",
  },
  short_03 = { frank = "Frank_Kenshin" },
}

local Scope = {}
-- Canonical native housing recipe. No catalogue or SkinShaker state.
function Scope.resolve(model, appearance)
  local hashes = HOUSING_HASHES[model]
  if not hashes or type(appearance) ~= "string" or appearance == "" then return nil end
  if model == "short_06" and appearance == "neon3" then return nil end
  local aliases = HOUSING_APPEARANCE_ALIASES[model]
  local result = {}
  for hash in pairs(hashes) do
    result[#result+1] = {hash=hash, appearance=aliases and aliases[appearance] or appearance}
  end
  return result
end
return Scope
