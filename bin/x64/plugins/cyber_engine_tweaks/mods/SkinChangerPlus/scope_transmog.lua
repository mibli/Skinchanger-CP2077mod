-- Runtime-only scope finishes. All stock item and gameplay data stays intact.
-- The scope picker never replaces inventory items. Gameplay extras remain separate.
local POLL_INTERVAL = 0.25
local ARCHIVE = "SCP_CustomScopes.archive"

local function parse_variant(record)
  if type(record) ~= "string" then return nil end
  local model, suffix, tag = record:match("^Items%.SCP_w_att_scope_([a-z]+_%d%d)(.-)__([%w_]+)$")
  if suffix == "" or suffix == "_legendary" then return model, tag end
end

local function is_custom(tag)
  return tag:match("^scp_custom_") ~= nil
end

local function scope_model(record)
  if type(record) ~= "string" then return nil end
  return record:match("^Items%.w_att_scope_([a-z]+_%d%d)")
end

local function name_string(name)
  if not name then return "" end
  local value = name.value
  if type(value) == "string" and value ~= "" then return value end
  return tostring(name):match("%[%[%s*(.-)%s*%-%-%]%]") or ""
end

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

local function is_housing(component, model)
  local expected = HOUSING_HASHES[model]
  if not expected then return false end
  -- Non-mesh components do not expose this property.
  local ok, hash = pcall(function() return component.mesh.hash end)
  if not ok or not hash then return false end
  local key = tostring(hash):gsub("[Uu][Ll][Ll]$", "")
  return expected[key] == true
end

return function(utils, weaponData, swapEngine, logger)
  local Runtime = {}
  local elapsed = 0
  local reportedErrors = {}
  local missingHousings = {}

  local function state()
    return Game.GetScriptableSystemsContainer():Get("SCPRuntimeScopeSystem")
  end

  local function has_pack()
    return ModArchiveExists(ARCHIVE)
  end

  local function fitted_scope(data)
    if not data then return nil end
    return swapEngine.find_scope_part(weaponData.inspect_weapon_parts(data))
  end

  local function resolve_look(scope, system)
    if not scope or not scope_model(scope.baseId) then return nil end
    local look = system:LookName(scope.itemID)
    if look == "" then return nil end
    local model, tag = parse_variant(system:VariantName(scope.itemID))
    if model ~= scope_model(scope.baseId) or tag ~= look then return nil end
    if is_custom(tag) and not has_pack() then return nil end
    return model, tag
  end

  local function apply_to_entity(entity, scope, system)
    if not entity or not entity:IsAttached() then return end
    local model, tag = resolve_look(scope, system)
    if not model then return end

    -- Multiple components may render different chunks of the same housing
    -- resource. Apply to each of those, never to the other scope resources.
    local found = false
    for _, component in ipairs(entity:GetComponents()) do
      if is_housing(component, model) then
        found = true
        if name_string(component.meshAppearance) ~= tag then
          component:ChangeAppearance(CName.new(tag), true)
        end
      end
    end
    if not found and not missingHousings[model] then
      missingHousings[model] = true
      if logger then logger.trace("scope","no canonical housing found for "..model) else print("[SkinChangerPlus] Scope transmog: no canonical housing found for " .. model) end
    end
  end

  local function item_data(ts, owner, entity)
    local data = ts:GetItemData(owner, entity:GetItemID())
    if data then return data end
    return entity:GetItemData()
  end

  local function preview_scope(ts, preview, entity, liveWeapon, liveScope)
    local scope = fitted_scope(item_data(ts, preview, entity))
    -- Preview copies can use a separate ItemID. Only map to a real gun when
    -- the game's own preview-ID helper agrees, never by model alone.
    if liveWeapon and liveScope and scope and scope_model(scope.baseId) == scope_model(liveScope.baseId) then
      local expected = ts:CreatePreviewItemID(liveWeapon:GetItemID())
      local expectedKey = utils.item_instance_key(expected)
      if expectedKey and expectedKey ~= "" and expectedKey == utils.item_instance_key(entity:GetItemID()) then
        return liveScope
      end
    end
    return scope
  end

  local function refresh()
    local player = Game.GetPlayer()
    if not player then return end
    local system = state()
    if not system or not system:HasPreferences() then return end
    local ts = Game.GetTransactionSystem()
    local right = TweakDBID.new("AttachmentSlots.WeaponRight")
    local weapon = ts:GetItemInSlot(player, right)
    local scope
    if weapon then
      scope = fitted_scope(item_data(ts, player, weapon))
      apply_to_entity(weapon, scope, system)
    end

    local defs = Game.GetAllBlackboardDefs()
    local inMenu = Game.GetBlackboardSystem():Get(defs.UI_System):GetBool(defs.UI_System.IsInMenu)
    local preview = inMenu and Game.GetPlayerSystem():GetInventoryPuppet()
    if preview and preview:IsAttached() then
      local previewWeapon = ts:GetItemInSlot(preview, right)
      if previewWeapon then
        apply_to_entity(previewWeapon, preview_scope(ts, preview, previewWeapon, weapon, scope), system)
      end
    end
  end

  local function report_error(err)
    local message = tostring(err)
    if not reportedErrors[message] then
      reportedErrors[message] = true
      if logger then logger.warn("scope",message) else print("[SkinChangerPlus] Scope transmog: " .. message) end
    end
  end

  -- A deliberately bounded reconciliation pass for the first implementation.
  -- No stale native handles, no inventory transactions, no per-frame mesh work.
  function Runtime.tick(dt)
    elapsed = elapsed + (dt or 0)
    if elapsed < POLL_INTERVAL then return end
    elapsed = 0
    local ok, err = pcall(refresh)
    if not ok then report_error(err) end
  end

  function Runtime.planLegacy(id, old, target)
    local system = state()
    if not system then return nil, "scope preference storage unavailable" end
    local variant = system:LookName(id) ~= "" and system:VariantName(id) or old
    local model, tag = parse_variant(variant)
    if not model or model ~= scope_model(target) or not TweakDB:GetRecord(variant)
      or not TweakDB:GetRecord(target) or (is_custom(tag) and not has_pack()) then
      return nil, "unsupported legacy scope finish"
    end
    return { original = target, variant = variant, look = tag }
  end

  function Runtime.stageLegacy(id, plan)
    local system = state()
    return system and utils.base_id_from_item_id(id) == plan.original
      and system:Remember(id, CName.new(plan.look), TweakDBID.new(plan.variant))
  end

  function Runtime.forgetItem(id)
    local system = state()
    if system then system:Forget(id) end
  end

  function Runtime.select(weapon, target, label)
    local model, tag = parse_variant(target)
    if not model then
      return { ok = false, message = "Unsupported scope finish." }
    end
    if is_custom(tag) and not has_pack() then
      return { ok = false, message = "Custom scope pack is unavailable." }
    end
    if not TweakDB:GetRecord(target) then
      return { ok = false, message = "Scope finish record is unavailable." }
    end
    local system = state()
    if not system then return { ok = false, message = "Scope transmog storage unavailable." } end
    local player = Game.GetPlayer()
    local scope = player and fitted_scope(Game.GetTransactionSystem():GetItemData(player, weapon.itemID))
    if not scope or scope_model(scope.baseId) ~= model then
      return { ok = false, message = "Fit an original vanilla scope of this model first." }
    end
    if not system:Remember(scope.itemID, CName.new(tag), TweakDBID.new(target)) then
      return { ok = false, message = "Could not store scope finish." }
    end
    elapsed = POLL_INTERVAL
    return { ok = true, message = "Runtime scope finish: " .. (label or tag) }
  end

  -- Called before drawing the inventory tile, proven in CET. Update display
  -- data only, not the item record; leave the vanilla icon when no asset exists.
  local function update_icon(controller)
    if not Game.GetPlayer() then return end
    local system = state()
    if not system or not system:HasPreferences() then return end
    local data = controller.itemData
    if not data or system:LookName(data.ID) == "" then return end
    local record = system:VariantName(data.ID)
    local model, tag = parse_variant(record)
    if not model or (is_custom(tag) and not has_pack()) then return end
    local icon = TweakDB:GetFlat(record .. ".iconPath")
    if type(icon) == "string" and icon ~= "" then
      data.IconPath = icon
      controller.itemData = data
    end
  end

  function Runtime.install_icon_hook()
    ObserveBefore("InventoryItemDisplayController", "UpdateIcon", function(controller)
      local ok, err = pcall(update_icon, controller)
      if not ok then report_error(err) end
    end)
  end

  -- Clear the preference without modifying the scope. Re-equip to reconstruct
  -- the original assembly immediately if the old render entity is still alive.
  function Runtime.forget(weaponID)
    local player = Game.GetPlayer()
    local system = state()
    if not player or not system then return false end
    local scope = fitted_scope(Game.GetTransactionSystem():GetItemData(player, weaponID))
    if not scope then return false end
    system:Forget(scope.itemID)
    return true
  end

  return Runtime
end
