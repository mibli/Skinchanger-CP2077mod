-- Runtime weapon finishes. No inventory transactions or resource replacement.
local POLL_INTERVAL = 0.25
local CACHE_LIMIT = 256
-- Initial scope: conventional cosmetic looks sharing the same geometry.
local STANDARD_LOOKS = {
  default = true, military1 = true, military2 = true,
  neon1 = true, neon2 = true, neon3 = true, pimp1 = true, pimp2 = true,
}

local function name_string(name)
  if not name then return "" end
  if type(name) == "string" then return name end
  if type(name.value) == "string" and name.value ~= "" then return name.value end
  return tostring(name):match("%[%[%s*(.-)%s*%-%-%]%]") or ""
end

local function variant_parts(record)
  if type(record) ~= "string" then return nil end
  local base, look = record:match("^Items%.SCP_(Preset_[%w_]+)__([%w_]+)$")
  if base and STANDARD_LOOKS[look] then return "Items." .. base, look end
end

-- Only components belonging to the firearm's own internal part families.
-- In particular, never infer ownership from a mesh supporting the same look.
local function internal_families(parts)
  local families = {}
  for _, part in ipairs(parts.internalParts or {}) do
    local prefix = (part.baseId or ""):match("^Items%.(w_[^_]+__.-__)")
    if prefix and not prefix:match("^w_att_") then families[prefix] = true end
  end
  return families
end

local function belongs_to_weapon(component, families)
  local name = name_string(component:GetName())
  for prefix in pairs(families) do
    if name:sub(1, #prefix) == prefix then return true end
  end
  return false
end

return function(utils, weaponData)
  local Runtime = {}
  local elapsed = 0
  local cache, cacheCount, sequence = {}, 0, 0
  local reported = {}

  local function report_once(message)
    if not reported[message] then
      reported[message] = true
      print("[SkinChangerPlus] Weapon transmog: " .. message)
    end
  end

  local function state()
    return Game.GetScriptableSystemsContainer():Get("SCPRuntimeWeaponSystem")
  end

  local function evict_one()
    local oldest, age
    for key, entry in pairs(cache) do
      if not entry.token and (not age or entry.used < age) then
        oldest, age = key, entry.used
      end
    end
    if oldest then cache[oldest] = nil; cacheCount = cacheCount - 1 end
  end

  -- Codeware loads asynchronously. Cache names, not resource/component handles.
  -- Pending tokens are temporary; never block the game thread while loading.
  local function appearances(hash)
    local key = tostring(hash):gsub("[Uu][Ll][Ll]$", "")
    if key == "" or key == "0" then return nil end
    sequence = sequence + 1
    local entry = cache[key]
    if not entry then
      if cacheCount >= CACHE_LIMIT then evict_one() end
      if cacheCount >= CACHE_LIMIT then return nil end
      local token = Game.GetResourceDepot():LoadResource(hash)
      entry = { token = token, used = sequence }
      if not token then entry.names = {} end
      cache[key], cacheCount = entry, cacheCount + 1
    end
    entry.used = sequence
    if entry.token then
      if entry.token:IsLoaded() then
        local resource = entry.token:GetResource()
        local names = {}
        if resource then
          for _, appearance in ipairs(resource.appearances or {}) do
            names[name_string(appearance.name)] = true
          end
        end
        entry.names, entry.token = names, nil
      elseif entry.token:IsFailed() then
        entry.names, entry.token = {}, nil
      end
    end
    return entry.names
  end

  local function apply(entity, data, look)
    if not entity or not data or not entity:IsAttached() or not STANDARD_LOOKS[look] then return end
    local families = internal_families(weaponData.inspect_weapon_parts(data))
    if not next(families) then
      report_once("no recognized internal parts for " .. utils.base_id_from_item_id(entity:GetItemID()))
      return
    end
    for _, component in ipairs(entity:GetComponents()) do
      if belongs_to_weapon(component, families) then
        local ok, hash = pcall(function() return component.mesh.hash end)
        if ok and hash then
          local names = appearances(hash)
          if names and names[look] and name_string(component.meshAppearance) ~= look then
            if not component:ChangeAppearance(CName.new(look), true) then
              report_once("mesh refused " .. look .. " on " .. tostring(hash))
            end
          end
        end
      end
    end
  end

  local function refresh()
    local player = Game.GetPlayer()
    if not player then return end
    local system = state()
    if not system or not system:HasPreferences() then return end
    local ts = Game.GetTransactionSystem()
    local slot = TweakDBID.new("AttachmentSlots.WeaponRight")
    local weapon = player:GetWeaponRight()
    local liveID = weapon and weapon:GetItemID()
    if liveID then
      apply(weapon, ts:GetItemData(player, liveID), system:LookName(liveID))
    end

    local defs = Game.GetAllBlackboardDefs()
    local menu = Game.GetBlackboardSystem():Get(defs.UI_System):GetBool(defs.UI_System.IsInMenu)
    local puppet = menu and Game.GetPlayerSystem():GetInventoryPuppet()
    local preview = puppet and puppet:IsAttached() and ts:GetItemInSlot(puppet, slot)
    if not preview then return end
    local id = preview:GetItemID()
    local look = system:LookName(id)
    local data = ts:GetItemData(puppet, id) or preview:GetItemData()
    -- Never apply the held gun's skin to an unrelated preview copy.
    if look == "" and liveID then
      local expected = utils.item_instance_key(ts:CreatePreviewItemID(liveID))
      if expected ~= "" and expected == utils.item_instance_key(id) then
        look = system:LookName(liveID)
        data = ts:GetItemData(player, liveID)
      end
    end
    apply(preview, data, look)
  end

  function Runtime.tick(dt)
    elapsed = elapsed + (dt or 0)
    if elapsed < POLL_INTERVAL then return end
    elapsed = 0
    local ok, err = pcall(refresh)
    if not ok then report_once(tostring(err)) end
  end

  function Runtime.current(weaponID)
    local system = state()
    if not system or system:LookName(weaponID) == "" then return "" end
    return system:VariantName(weaponID)
  end

  function Runtime.select(weapon, target)
    if type(weapon.baseId) == "string" and weapon.baseId:match("^Items%.Preset_") and target == weapon.baseId then
      if not Runtime.forget(weapon.itemID) then
        return { ok = false, message = "Weapon transmog storage unavailable." }
      end
      return { ok = true, message = "Original weapon finish restored on re-equip." }
    end
    local base, look = variant_parts(target)
    if not base then
      return { ok = false, message = "Only standard cosmetic weapon looks are supported by runtime transmog yet." }
    end
    if not weapon.baseId:match("^Items%.Preset_") then
      return { ok = false, message = "Fit an original weapon first; legacy and crafted records are not supported yet." }
    end
    local sourceModel = weaponData.get_model_for_base_id(weapon.baseId)
    if not sourceModel or sourceModel ~= weaponData.get_model_for_base_id(base) then
      return { ok = false, message = "Weapon finish does not match this original weapon model." }
    end
    if not TweakDB:GetRecord(target) then
      return { ok = false, message = "Weapon finish record unavailable." }
    end
    local player = Game.GetPlayer()
    local data = player and Game.GetTransactionSystem():GetItemData(player, weapon.itemID)
    if not data or not next(internal_families(weaponData.inspect_weapon_parts(data))) then
      return { ok = false, message = "No recognized weapon mesh families; this assembly is not supported yet." }
    end
    local system = state()
    if not system or not system:Remember(weapon.itemID, CName.new(look), TweakDBID.new(target)) then
      return { ok = false, message = "Could not store weapon finish." }
    end
    elapsed = POLL_INTERVAL
    return { ok = true, message = "Runtime weapon finish: " .. look }
  end

  function Runtime.forget(weaponID)
    local system = state()
    if not system then return false end
    system:Forget(weaponID)
    return true
  end

  function Runtime.install_icon_hook()
    ObserveBefore("InventoryItemDisplayController", "UpdateIcon", function(controller)
      local ok, err = pcall(function()
        if not Game.GetPlayer() then return end
        local data = controller.itemData
        if not data then return end
        local variant = Runtime.current(data.ID)
        if not variant_parts(variant) then return end
        local icon = TweakDB:GetFlat(variant .. ".iconPath")
        if type(icon) == "string" and icon ~= "" then
          data.IconPath = icon
          controller.itemData = data
        end
      end)
      if not ok then report_once(tostring(err)) end
    end)
  end

  return Runtime
end
