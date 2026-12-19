-- Runtime-only scope finishes. All stock item and gameplay data stays intact.
-- The scope picker never replaces inventory items. Gameplay extras remain separate.
local POLL_INTERVAL = 0.25
local ARCHIVE = "SSS_CustomScopes.archive"

local function parse_variant(record)
  if type(record) ~= "string" then return nil end
  local model, suffix, tag = record:match("^Items%.SCP_w_att_scope_([a-z]+_%d%d)(.-)__([%w_]+)$")
  if not model then
    model, suffix, tag = record:match("^Items%.SSS_w_att_scope_([a-z]+_%d%d)(.-)__([%w_]+)$")
    if not tag or not (tag:match("^sss_custom_") or tag:match("^scp_custom_")) then return nil end
  end
  if suffix == "" or suffix == "_legendary" then return model, tag end
end

local function is_custom(tag)
  return tag:match("^sss_custom_") ~= nil or tag:match("^scp_custom_") ~= nil
end

local function scope_model(record)
  if type(record) ~= "string" then return nil end
  return record:match("^Items%.w_att_scope_([a-z]+_%d%d)")
end

return function(utils, weaponData, swapEngine, logger, iron, scopeResolver, sourceIDs)
  local Runtime = {}
  local reportedErrors = {}
  local missingHousings = {}

  local function state()
    return Game.GetScriptableSystemsContainer():Get("SSRuntimeScopeSystem")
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
    local recipe = scopeResolver.resolve(model, tag)
    if not recipe then return end
    local report = iron.apply(entity, recipe)
    if report.status == "no-matching-components" and not missingHousings[model] then
      missingHousings[model] = true
      if logger then logger.trace("scope","no canonical housing found for "..model) end
    elseif report.failed > 0 and not reportedErrors[model .. ":change-rejected"] then
      reportedErrors[model .. ":change-rejected"] = true
      if logger then logger.warn("scope","IronFixer rejected a mesh appearance for "..model) end
    end
  end

  local function item_data(ts, owner, entity)
    local data = ts:GetItemData(owner, entity:GetItemID())
    if data then return data end
    return entity:GetItemData()
  end

  local function preview_scope(ts, preview, entity, liveWeapon, liveScope)
    local scope = fitted_scope(item_data(ts, preview, entity))
    local candidates = {}
    if sourceIDs then
      for _,id in ipairs(sourceIDs() or {}) do candidates[#candidates+1] = id end
    end
    if liveWeapon then candidates[#candidates+1] = liveWeapon:GetItemID() end
    local source, reason = iron.previewSource(ts, entity:GetItemID(), candidates, utils.item_instance_key,
      function(expected, actual) return IronFixerPreviewIdentity.Matches(expected, actual) end)
    if reason == "ambiguous-preview" then return nil end
    if source then
      local original = fitted_scope(ts:GetItemData(Game.GetPlayer(), source))
      if not scope or not original or scope_model(scope.baseId) ~= scope_model(original.baseId) then return nil end
      return original
    end
    -- Unmatched preview can only use an actual stored scope identity, never
    -- borrow a selection from the drawn weapon by model.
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
      if logger then logger.warn("scope",message) else print("[SkinShaker] Scope transmog: " .. message) end
    end
  end

  local scheduler = iron.newRefresh(function()
    local ok, err = pcall(refresh)
    if not ok then report_error(err) end
  end, {poll=POLL_INTERVAL, retry=0.15, attempts=8})
  Runtime.tick = scheduler.tick
  Runtime.invalidate = scheduler.signal
  local installed = false
  function Runtime.install_hooks()
    if installed then return end
    installed = true
    if not ObserveAfter then return end
    for _, hook in ipairs({
      {"WeaponObject", "OnVisualSpawnAttached"},
      {"inkPuppetPreviewGameController", "OnPreviewInitialized"},
      {"ItemModificationSystem", "OnInstallItemPart"},
    }) do
      local ok, err = pcall(ObserveAfter, hook[1], hook[2], scheduler.signal)
      if not ok then report_error(err) end
    end
  end

  function Runtime.select(weapon, target, label)
    if target == "original" then
      local ok = Runtime.forget(weapon.itemID)
      return {ok=ok, message=ok and "Original scope finish restored on re-equip." or "No supported fitted scope."}
    end
    local model, tag = parse_variant(target)
    if not model then
      return { ok = false, message = "Unsupported scope finish." }
    end
    if not scopeResolver.resolve(model, tag) then
      return { ok = false, message = "No supported housing recipe for this scope finish." }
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
    scheduler.signal()
    return { ok = true, message = "Runtime scope finish: " .. (label or tag) }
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
    scheduler.signal()
    return true
  end

  return Runtime
end
