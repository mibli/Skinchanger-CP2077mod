-- Runtime weapon finishes. No inventory transactions or resource replacement.
local POLL_INTERVAL = 0.25
local CACHE_LIMIT = 256
local function name_string(name)
  if not name then return "" end
  if type(name) == "string" then return name end
  if type(name.value) == "string" and name.value ~= "" then return name.value end
  return tostring(name):match("%[%[%s*(.-)%s*%-%-%]%]") or ""
end

local function variant_parts(record)
  if type(record) ~= "string" then return nil end
  local base, look = record:match("^Items%.SCPI?_(Preset_[%w_]+)__([%w_]+)$")
  if base then return "Items." .. base, look end
end

local function source_base(record)
  if type(record) ~= "string" then return nil end
  if record:match("^Items%.Preset_") then return record end
  -- Existing legacy SCP/SCPI records can receive runtime visuals without
  -- replacing them or claiming to migrate them into uninstall-safe items.
  return variant_parts(record)
end

-- The native picker already resolves iconic/unbreakable record families.
-- Use its catalogue rather than duplicating that logic in Lua.
local function catalogue_contains(baseId, target)
  local getters = {
    function() return SCPInventoryVariants.GetVariants(baseId) end,
    function() return SCPInventoryVariants.GetIconicVariants(baseId) end,
  }
  for _, getter in ipairs(getters) do
    local ok, variants = pcall(getter)
    if ok then
      for _, variant in ipairs(variants or {}) do
        if variant.id == target then return true end
      end
    end
  end
  return false
end

return function(utils, weaponData, resolver, logger)
  local Runtime = { sessionEpoch = 0 }
  local elapsed = 0
  local cache, cacheCount, sequence = {}, 0, 0
  local reported = {}
  local variantKeys, variantLabels = {}, {}

  local function report_once(message, warning)
    if not reported[message] then
      reported[message] = true
      if logger then
        if warning then logger.warn("weapon",message) else logger.trace("weapon",message) end
      else print("[SkinChangerPlus] Weapon transmog: " .. message) end
    end
  end

  local function state()
    local container = Game.GetScriptableSystemsContainer()
    return container and container:Get("SCPRuntimeWeaponSystem")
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

  -- Returns counts instead of assuming ChangeAppearance() succeeded because
  -- a catalogue tag exists. Pending resource tokens are checked on later ticks.
  local function inspect_assembly(entity, data, variant, change)
    if not entity or not data or not entity:IsAttached() or not variant or variant == "" then return 0, false end
    local map = resolver.get(variant)
    if not map then
      resolver.request(variant)
      return 0, true
    end
    local compatible, pending = 0, false
    for _, component in ipairs(entity:GetComponents()) do
      local key = resolver.mesh_key(component)
      local target = key and map[key]
      if target then
        local names = appearances(component.mesh.hash)
        if not names then
          pending = true
        elseif names[target] then
          compatible = compatible + 1
          if change and name_string(component.meshAppearance) ~= target then
            if not component:ChangeAppearance(CName.new(target), true) then
              report_once("mesh refused " .. target .. " on " .. key, true)
            end
          end
        end
      end
    end
    return compatible, pending
  end

  local function apply(entity, data, variant)
    if Runtime.geometry then Runtime.geometry.reconcile(entity, variant) end
    if not variant or variant == "" then return end
    local count, pending = inspect_assembly(entity, data, variant, true)
    if count == 0 and not pending then
      report_once("no compatible meshes for " .. variant .. " on " .. utils.base_id_from_item_id(entity:GetItemID()))
    end
  end

  -- A copied preview must correspond to this exact inventory item.
  -- Absence of a rendered assembly is normal for an inventory item.
  local function ui_board()
    local defs = Game.GetAllBlackboardDefs()
    local system = Game.GetBlackboardSystem()
    local ui = defs and defs.UI_System
    return system and ui and system:Get(ui), ui
  end

  -- A save reload can temporarily leave the player or UI blackboard undefined.
  -- Missing world context is not a request to discard an armed decal plan.
  function Runtime.ready()
    if not Game.GetPlayer() or not state() or not Game.GetTransactionSystem() then return false end
    local board = ui_board()
    return not not board
  end

  function Runtime.owns(id)
    local player,ts=Game.GetPlayer(),Game.GetTransactionSystem()
    return player and ts and ts:HasItem(player,id) or false
  end

  function Runtime.menuOpen()
    local board, ui = ui_board()
    return board and board:GetBool(ui.IsInMenu) == true or false
  end

  function Runtime.preview()
    if not Runtime.menuOpen() then return nil end
    local system = Game.GetPlayerSystem()
    local puppet = system and system:GetInventoryPuppet()
    local ts = Game.GetTransactionSystem()
    if not puppet or not puppet:IsAttached() or not ts then return nil end
    return ts:GetItemInSlot(puppet, TweakDBID.new("AttachmentSlots.WeaponRight")), puppet
  end

  -- Preview copies can have a different ItemID. Map only the currently
  -- displayed entity to one unambiguous original equipped inventory instance.
  function Runtime.previewOriginalID(w)
    if not w then return nil end
    local preview=Runtime.preview()
    if not preview or not preview.GetEntityID or not w.GetEntityID then return nil end
    local hash=preview:GetEntityID().hash
    if not hash or tostring(hash):gsub("[Uu][Ll][Ll]$","")=="0" or tostring(hash)~=tostring(w:GetEntityID().hash) then return nil end
    local id=w:GetItemID()
    if Runtime.owns(id) then return id end
    local ts=Game.GetTransactionSystem()
    local key=utils.item_instance_key(id)
    if not ts or key=="" then return nil end
    local original
    for _,candidate in ipairs(Runtime.equippedIDs() or {}) do
      if utils.item_instance_key(ts:CreatePreviewItemID(candidate))==key then
        if original then return nil end
        original=candidate
      end
    end
    return original
  end

  local function selected_assembly(player, ts, id)
    local key = utils.item_instance_key(id)
    local weapon = player:GetWeaponRight()
    if weapon and weapon:IsAttached() and key ~= "" and key == utils.item_instance_key(weapon:GetItemID()) then
      return weapon
    end
    local preview = Runtime.preview()
    if preview then
      local previewKey = utils.item_instance_key(preview:GetItemID())
      local expected = utils.item_instance_key(ts:CreatePreviewItemID(id))
      if previewKey ~= "" and (previewKey == key or previewKey == expected) then return preview end
    end
  end

  function Runtime.assemblyFor(id)
    local player = Game.GetPlayer()
    local ts = Game.GetTransactionSystem()
    return player and ts and selected_assembly(player, ts, id)
  end

  local function refresh()
    local player = Game.GetPlayer()
    if not player then return end
    local system = state()
    if not system or (not system:HasPreferences() and not (Runtime.geometry and Runtime.geometry.hasWork())) then return end
    local ts = Game.GetTransactionSystem()
    if not ts then return end
    local weapon = player:GetWeaponRight()
    local liveID = weapon and weapon:GetItemID()
    if liveID then
      apply(weapon, ts:GetItemData(player, liveID), Runtime.current(liveID))
    end

    local preview, puppet = Runtime.preview()
    if not preview then return end
    local id = preview:GetItemID()
    local original = Runtime.previewOriginalID(preview) or id
    local variant = Runtime.current(original)
    local data = ts:GetItemData(puppet, id) or preview:GetItemData()
    -- Never apply the held gun's skin to an unrelated preview copy.
    if variant == "" and liveID then
      local expected = utils.item_instance_key(ts:CreatePreviewItemID(liveID))
      if expected ~= "" and expected == utils.item_instance_key(id) then
        original = liveID
        variant = Runtime.current(liveID)
        data = ts:GetItemData(player, liveID)
      end
    end
    -- Leave the current preview visually intact until the reconstruction
    -- is armed. The refresh bridge detaches/rebuilds it at that point.
    if Runtime.decals and Runtime.decals.deferPreview and Runtime.decals.deferPreview(original,variant) then return end
    apply(preview, data, variant)
  end

  -- Read the real equipped slots before the rendered weapon is attached. This
  -- only requests target previews; it never changes the loadout or arms decals.
  function Runtime.equippedIDs(allowEmpty)
    local player = Game.GetPlayer()
    local container, ts = Game.GetScriptableSystemsContainer(), Game.GetTransactionSystem()
    local es = container and container:Get("EquipmentSystem")
    local equipment = player and es and es:GetPlayerData(player)
    if not equipment or not ts then return nil end
    local ids = {}
    for slot = 0, 2 do
      local id = equipment:GetItemInEquipSlot(gamedataEquipmentArea.Weapon, slot)
      if id and ItemID.IsValid(id) and ts:HasItem(player,id) then ids[#ids+1] = id end
    end
    -- Do not prune saved data on a transient empty equipment view during load.
    return (#ids > 0 or allowEmpty==true) and ids or nil
  end

  function Runtime.equippedFinishes()
    local player, system = Game.GetPlayer(), state()
    if not player or not system or not system:HasPreferences() then return nil end
    local container, ts = Game.GetScriptableSystemsContainer(), Game.GetTransactionSystem()
    local es = container and container:Get("EquipmentSystem")
    local equipment = es and es:GetPlayerData(player)
    if not equipment or not ts then return nil end
    local result, seen, found = {}, {}, false
    local function add(id)
      if not id or not ItemID.IsValid(id) or not ts:HasItem(player,id) then return end
      found = true
      local variant = Runtime.current(id)
      if variant ~= "" and not seen[variant] then
        seen[variant] = true
        result[#result+1] = variant
      end
    end
    local held = player:GetWeaponRight()
    if held then add(held:GetItemID()) end
    for slot = 0, 2 do add(equipment:GetItemInEquipSlot(gamedataEquipmentArea.Weapon,slot)) end
    if not found then return nil end
    return result, held and held:IsAttached() or false
  end

  function Runtime.tick(dt)
    elapsed = elapsed + (dt or 0)
    local fast=(Runtime.refreshBridge and Runtime.refreshBridge.isFast and Runtime.refreshBridge.isFast())
      or (resolver.isBackgroundWorking and resolver.isBackgroundWorking())
    if elapsed < (fast and .05 or POLL_INTERVAL) then return end
    local step = elapsed
    elapsed = 0
    local system = state()
    if system and system.ClaimRuntimeSession and system:ClaimRuntimeSession() then
      Runtime.sessionEpoch = Runtime.sessionEpoch + 1
      cache, cacheCount, sequence, reported, variantKeys, variantLabels = {}, 0, 0, {}, {}, {}
      if resolver.reset_session then resolver.reset_session() end
      if Runtime.geometry and Runtime.geometry.reset_session then Runtime.geometry.reset_session() end
      if Runtime.decals and Runtime.decals.reset_session then Runtime.decals.reset_session() end
      if Runtime.refreshBridge and Runtime.refreshBridge.reset_session then Runtime.refreshBridge.reset_session() end
      if system.RestoreEquippedFinishes and system:SavedFinishCount()>0 then system:RestoreEquippedFinishes() end
    end
    if Runtime.decals and Runtime.decals.prewarm then
      local ok, err = pcall(Runtime.decals.prewarm)
      if not ok then report_once("equipped prewarm unavailable: " .. tostring(err), true) end
    end
    local resolveOk, resolveErr = pcall(resolver.tick, step)
    if not resolveOk then
      resolver.shutdown()
      report_once(tostring(resolveErr), true)
    end
    local ok, err = pcall(refresh)
    if not ok then report_once(tostring(err), true) end
  end

  function Runtime.current(weaponID)
    local system = state()
    if not system or system:LookName(weaponID) == "" then return "" end
    local name = system:VariantName(weaponID)
    local raw = system:Variant(weaponID)
    -- Hash and length are the actual identity; ToStringDEBUG is only a label.
    -- Preserve the same cache/queue key even if a later lookup registers a name.
    local rawKey = tostring(raw.hash) .. ":" .. tostring(raw.length)
    local key = variantKeys[rawKey]
    if not key then
      if not variant_parts(name) then
        -- Recover a human-readable name from the existing catalogue by exact
        -- TDBID identity, not merely by matching a skin tag.
        local base = utils.base_id_from_item_id(weaponID)
        local bases = {base, source_base(base)}
        for _, b in ipairs(bases) do
          if not variant_parts(name) then
            for _, getter in ipairs({SCPInventoryVariants.GetVariants, SCPInventoryVariants.GetIconicVariants}) do
              local ok, options = pcall(getter, b)
              if ok then
                for _, option in ipairs(options or {}) do
                  local candidate = TweakDBID.new(option.id)
                  if candidate.hash == raw.hash and candidate.length == raw.length then
                    name = option.id
                    break
                  end
                end
              end
              if variant_parts(name) then break end
            end
          end
        end
        report_once("recovered saved variant " .. name .. " from native ID " .. rawKey)
      end
      key = name
      variantKeys[rawKey] = key
    end
    if variant_parts(name) then variantLabels[key] = name end
    resolver.bind_id(key, raw)
    return key
  end

  -- Only used by the confirmed old-save migration. Never invokes the resolver.
  function Runtime.planLegacy(id, old, original, fallback)
    local system = state()
    if not system then return nil, "weapon preference storage unavailable" end
    local prefix, rest, look = old:match("^Items%.(SCP%u?%d*)_(Preset_[%w_]+)__([%w_]+)$")
    if not prefix then return nil, "unsupported legacy weapon record" end
    local target = Runtime.current(id)
    if target == "" then
      if look ~= "original" then
        local iconic = prefix == "SCPI" or prefix:match("^SCPJ%d*$")
        target = "Items." .. (iconic and "SCPI_" or "SCP_") .. rest .. "__" .. look
      end
    end
    local _, tag = variant_parts(target)
    if target ~= "" and (not tag or not TweakDB:GetRecord(target)) then
      return nil, "legacy look has no supported runtime variant"
    end
    for _, base in ipairs({original or "", fallback or ""}) do
      if base:match("^Items%.Preset_") and TweakDB:GetRecord(base)
        and (target == "" and base == fallback or target ~= "" and catalogue_contains(base, target)) then
        return { original = base, variant = target, look = tag }
      end
    end
    return nil, "no compatible vanilla original for the legacy look"
  end

  function Runtime.stageLegacy(id, plan)
    local system = state()
    if not system or utils.base_id_from_item_id(id) ~= plan.original then return false end
    if plan.variant == "" then return true end
    return system:Remember(id, CName.new(plan.look), TweakDBID.new(plan.variant))
  end

  function Runtime.legacyDone(stash)
    local system = state()
    return system and system:LegacyMigrationDone(stash) == true
  end

  function Runtime.markLegacyDone(stash)
    local system = state()
    if system then system:MarkLegacyMigrationDone(stash) end
  end

  function Runtime.select(weapon, target)
    local catalogueBase = source_base(weapon.baseId)
    if catalogueBase and target == weapon.baseId then
      if not Runtime.forget(weapon.itemID) then
        return { ok = false, message = "Weapon transmog storage unavailable." }
      end
      if Runtime.refreshBridge and Runtime.refreshBridge.noteSelection then Runtime.refreshBridge.noteSelection(weapon.itemID) end
      return { ok = true, message = "Original weapon finish restored on re-equip." }
    end
    local base, look = variant_parts(target)
    if not base then
      return { ok = false, message = "Unsupported weapon finish record." }
    end
    if not catalogueBase or not TweakDB:GetRecord(catalogueBase) or not TweakDB:GetRecord(weapon.baseId) then
      return { ok = false, message = "Unrecognized original or legacy weapon record." }
    end
    if not catalogue_contains(weapon.baseId, target) and not catalogue_contains(catalogueBase, target) then
      return { ok = false, message = "Weapon finish is not in this original weapon's catalogue." }
    end
    if not TweakDB:GetRecord(target) then
      return { ok = false, message = "Weapon finish record unavailable." }
    end
    local player = Game.GetPlayer()
    local ts = player and Game.GetTransactionSystem()
    local data = ts and ts:GetItemData(player, weapon.itemID)
    if not data then
      return { ok = false, message = "The original inventory item was not found." }
    end
    local assembly = selected_assembly(player, ts, weapon.itemID)
    local deferred = not assembly or not resolver.get(target)
    if assembly and not deferred and not (Runtime.geometry and Runtime.geometry.isEnabled()) then
      local compatible, pending = inspect_assembly(assembly, data, target, false)
      if compatible == 0 and not pending then
        return { ok = false, message = "No assembled weapon mesh supports " .. look .. " yet." }
      end
      deferred = compatible == 0
    end
    local system = state()
    if not system or not system:Remember(weapon.itemID, CName.new(look), TweakDBID.new(target)) then
      return { ok = false, message = "Could not store weapon finish." }
    end
    local key = Runtime.current(weapon.itemID)
    resolver.request(key, true)
    if Runtime.decals then Runtime.decals.queue(weapon.itemID, key) end
    elapsed = POLL_INTERVAL
    local message = deferred and ("Weapon finish saved; applies to compatible meshes when available: " .. look)
      or ("Runtime weapon finish: " .. look)
    return { ok = true, message = message }
  end

  function Runtime.forget(weaponID)
    local system = state()
    if not system then return false end
    system:Forget(weaponID)
    return true
  end

  function Runtime.debug_drawn()
    local function out(message)
      if logger then logger.manual("diagnostic",message) else print(message) end
    end
    local player = Game.GetPlayer()
    local weapon = player and player:GetWeaponRight()
    if not weapon or not weapon:IsAttached() then out("[SkinChangerPlus] Draw the weapon first."); return false end
    local id = weapon:GetItemID()
    local variant = Runtime.current(id)
    out("[SkinChangerPlus] Drawn record: " .. utils.base_id_from_item_id(id) .. " | key: " .. utils.item_instance_key(id) .. " | selected: " .. tostring(variant))
    local map = resolver.get(variant)
    if not map then out("[SkinChangerPlus] No resolved map for drawn instance."); return false end
    local matched, visited = {}, {}
    local exact, different, missing = 0, 0, 0
    for _, component in ipairs(weapon:GetComponents()) do
      local key = resolver.mesh_key(component)
      if key and not visited[key] then
        visited[key] = true
        local desired = map[key]
        local actual = name_string(component.meshAppearance)
        if desired then
          matched[key] = true; exact = exact + 1
          if desired ~= actual then different = different + 1 end
          local names = appearances(component.mesh.hash)
          out("[SCP] " .. key .. " | current=" .. actual .. " target=" .. desired .. " supported=" .. tostring(names and names[desired]))
        else
          out("[SCP] source-only " .. key .. " | current=" .. actual)
        end
      end
    end
    for key, desired in pairs(map) do
      if not matched[key] then missing = missing+1; out("[SCP] target-only " .. key .. " | target=" .. desired) end
    end
    out("[SkinChangerPlus] Exact: " .. exact .. " | wrong material: " .. different .. " | target-only: " .. missing)
    return true
  end

  function Runtime.install_icon_hook()
    ObserveBefore("InventoryItemDisplayController", "UpdateIcon", function(controller)
      local ok, err = pcall(function()
        if not Game.GetPlayer() then return end
        local data = controller.itemData
        if not data then return end
        local key = Runtime.current(data.ID)
        local variant = variantLabels[key] or key
        if not variant_parts(variant) then return end
        local icon = TweakDB:GetFlat(variant .. ".iconPath")
        if type(icon) == "string" and icon ~= "" then
          data.IconPath = icon
          controller.itemData = data
        else
          report_once("missing iconPath for " .. variant)
        end
      end)
      if not ok then report_once(tostring(err), true) end
    end)
  end

  return Runtime
end

