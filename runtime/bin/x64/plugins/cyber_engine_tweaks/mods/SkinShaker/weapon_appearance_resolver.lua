-- Resolve catalogue appearances using a private native preview notification.
-- No item is added, equipped or removed from the player's inventory.
local Resolver = {}
local MARKER = "SS_RUNTIME_APPEARANCE_WORKER"
local MAX_WAIT = 3.0
local LOAD_INIT_WAIT = 45.0
local LOAD_ASSEMBLY_WAIT = 15.0
local MAX_QUEUE = 32
local MAX_CACHE = 128

local function name_string(name)
  if not name then return "" end
  if type(name) == "string" then return name end
  if type(name.value) == "string" and name.value ~= "" then return name.value end
  return tostring(name):match("%[%[%s*(.-)%s*%-%-%]%]") or ""
end

local function mesh_key(component)
  local name = name_string(component:GetName())
  if name == "" or name == "None" or name:match("^w_att_") or name == "AppearanceProxyMesh" or name:find("[\t\r\n]") then return nil end
  local ok, hash = pcall(function() return component.mesh.hash end)
  if not ok or not hash then return nil end
  local key = tostring(hash):gsub("[Uu][Ll][Ll]$", "")
  if key == "" or key == "0" then return nil end
  return name .. "\t" .. key
end

-- Exactly matching names and resource hashes only; no filename family guesses.
-- Duplicates with contradictory appearances are deliberately excluded.
local function snapshot(entity)
  if not entity or not entity:IsAttached() then return nil end
  local seen, conflicts = {}, {}
  for _, component in ipairs(entity:GetComponents()) do
    local key = mesh_key(component)
    if key then
      local look = name_string(component.meshAppearance)
      if look ~= "" and look ~= "None" and not look:find("[\t\r\n]") then
        if seen[key] and seen[key] ~= look then conflicts[key] = true end
        seen[key] = look
      end
    end
  end
  local lines = {}
  for key, look in pairs(seen) do
    if not conflicts[key] then lines[#lines + 1] = key .. "\t" .. look end
  end
  if #lines == 0 then return nil end
  table.sort(lines)
  return table.concat(lines, "\n")
end

-- Session-only geometry descriptors, including native uint64 values. The
-- numeric hash must not be round-tripped through a Lua double.
local function geometry_snapshot(entity)
  local entries, conflicts = {}, {}
  for _, component in ipairs(entity:GetComponents()) do
    local key = mesh_key(component)
    local okBinding, binding = pcall(function() return name_string(component.skinning and component.skinning.bindName) end)
    local attachedSlot = okBinding and (binding == "Scope" or binding == "PowerModule" or binding == "Muzzle")
    if key and not attachedSlot and name_string(component:GetClassName()) == "entSkinnedMeshComponent" then
      local name, hashKey = key:match("^(.-)\t(.+)$")
      local look = name_string(component.meshAppearance)
      if look ~= "" and look ~= "None" then
        local previous = entries[name]
        if previous and (previous.hashKey ~= hashKey or previous.look ~= look) then conflicts[name] = true end
        local okParent, parent = pcall(function() return name_string(component.parentTransform.bindName) end)
        local okApp, app = pcall(function() return ResRef.GetHash(component.appearancePath) end)
        entries[name] = { name = name, hashKey = hashKey, hash = component.mesh.hash, look = look,
          skinBind = okBinding and binding or nil, parentBind = okParent and parent or nil,
          appearanceHashKey = okApp and app and tostring(app):gsub("[Uu][Ll][Ll]$", "") or nil }
      end
    end
  end
  for name in pairs(conflicts) do entries[name] = nil end
  return entries
end

-- Native save fields only contain primitive values. Decode in Lua rather
-- than persisting a REDscript String or recreating a uint64 from decimal text.
local function bytes_string(bytes)
  if not bytes or #bytes==0 or #bytes>65536 then return "" end
  local chunks={}
  for i=1,#bytes,128 do
    local part={}
    for j=i,math.min(i+127,#bytes) do
      local byte=bytes[j]
      if type(byte)~="number" or byte<0 or byte>255 or byte%1~=0 then return "" end
      part[#part+1]=string.char(byte)
    end
    chunks[#chunks+1]=table.concat(part)
  end
  return table.concat(chunks)
end

local function decode(blob)
  local map = {}
  for line in (blob or ""):gmatch("[^\n]+") do
    local name, hash, look = line:match("^([^\t]+)\t([^\t]+)\t([^\t]+)$")
    if name then map[name .. "\t" .. hash] = look end
  end
  return map
end

local function state()
  local container = Game.GetScriptableSystemsContainer()
  return container and container:Get("SSRuntimeWeaponSystem")
end

local function probe()
  return Game.GetScriptableServiceContainer():GetService(CName.new("SSWeaponResolverProbe"))
end

local function menu_open()
  local defs = Game.GetAllBlackboardDefs()
  local system = Game.GetBlackboardSystem()
  local ui = defs and defs.UI_System
  local board = system and ui and system:Get(ui)
  return Game.GetPlayer() and board and board:GetBool(ui.IsInMenu)
end

function Resolver.new(logger)
  local self = { queue = {}, queued = {}, cache = {}, cacheCount = 0, sequence = 0, active = nil, failed = {}, installed = false, enabled = false, blocked = false, nextJob = 0, geometryCache = {}, geometryOrder = {}, decalCapture = false, decalCache = {}, recipeCache = {}, recipeRejections = {} }

  -- Debug TDBID strings are not record paths after a cold start. Keep the
  -- native value supplied by the save, never hash its printed representation.
  local recordIds, inspections = {}, {}
  local background, retryAfter, clock = {}, {}, 0
  function self.isBackgroundWorking()
    local job = self.active or self.closing
    return job ~= nil and job.hostKind == "notification"
  end
  function self.bind_id(key, id)
    if key and key ~= "" and id then recordIds[key] = id end
  end
  function self.record_id(key)
    return recordIds[key] or TweakDBID.new(key)
  end

  local function report(message, warning)
    if logger then
      if warning then logger.warn("resolver",message) else logger.trace("resolver",message) end
    else print("[SkinShaker] Weapon resolver: " .. message) end
  end

  local function hide(controller)
    local root = controller:GetRootWidget()
    if root then
      root:SetVisible(false)
      root:SetOpacity(0)
    end
  end

  -- Called per frame while the preview is assembling. The notification intro
  -- can reset visibility after OnInitialize, so reinforce it without touching
  -- a parent widget or the normal inventory.
  function self.hide_worker()
    local job = self.active
    if job and job.controller and not job.closed then
      hide(job.controller)
    end
  end

  local function finish(job)
    if self.active ~= job then return end
    job.closing = true
    local function cleanup(label, action)
      local ok, err = pcall(action)
      if not ok then
        self.blocked = true
        report(label .. " failed; background worker disabled: " .. tostring(err), true)
      end
    end
    local hadToken = job.token ~= nil
    if job.controller and not job.closed then
      cleanup("clear preview", function() job.controller:ClearPreview() end)
    end
    if hadToken and not job.closed then
      cleanup("close notification", function()
        local token = job.controller and job.controller.data and job.controller.data.token
        token = token or job.token
        token:TriggerCallback(nil)
      end)
    end
    if job.probe then cleanup("disarm probe", function() job.probe:Disarm() end) end
    -- The notification's life is tied to native references. Keep only the
    -- string marker and timeout metadata while waiting for OnUninitialize.
    -- Explicit collection reproduces the successful in-game CET experiment.
    self.active = nil
    self.queued[job.variant] = nil
    if inspections[job.variant] then
      inspections[job.variant], recordIds[job.variant], self.failed[job.variant] = nil, nil, nil
    end
    background[job.variant], retryAfter[job.variant] = nil, nil
    job.controller, job.data, job.token, job.probe = nil, nil, nil, nil
    if hadToken and not job.closed then self.closing = job end
    cleanup("release notification references", function() collectgarbage("collect") end)
  end

  function self.install_hooks()
    ObserveAfter("ItemPreviewGameController", "OnInitialize", function(controller)
      if not controller.data then return end
      local marker = controller.data.itemName
      if type(marker) ~= "string" or marker:sub(1, #MARKER) ~= MARKER then return end
      local job = self.active or self.closing
      hide(controller)
      controller:DisableCamera()
      if job and marker == job.marker then
        if job.closing then
          controller:ClearPreview()
          local token = controller.data.token
          if token then token:TriggerCallback(nil) end
          job.collectAgain = true
        else
          job.controller = controller
          if not job.initialized then
            job.initialized = true
            if job.hostKind == "notification" then
              report(string.format("notification preview initialized after %.2fs: %s", job.elapsed, job.variant))
              -- Loading may queue the token long before the scene is active.
              job.elapsed = 0
            end
          end
        end
      end
    end)
    ObserveBefore("ItemPreviewGameController", "OnUninitialize", function(controller)
      local job = self.active or self.closing
      if job and controller.data and controller.data.itemName == job.marker then
        job.closed = true
        job.controller = nil
        report("preview closed: " .. job.variant)
      end
    end)
    self.installed = true
  end

  function self.enable(value)
    self.enabled = value == true
    if not self.enabled then self.shutdown() end
    return self.enabled and self.installed and not self.blocked
  end

  function self.get(variant)
    if not variant or variant == "" then return nil end
    local system = state()
    local blob = system and system:ResolvedMap(self.record_id(variant)) or ""
    if blob == "" and system and system.SavedVariant then
      local saved=system:SavedVariant(self.record_id(variant))
      if saved then
        blob=bytes_string(saved.mapBytes)
        if blob~="" and not system:StoreResolvedMap(self.record_id(variant),blob) then return nil end
      end
    end
    if blob == "" then return nil end
    self.sequence = self.sequence + 1
    local entry = self.cache[variant]
    if not entry or entry.blob ~= blob then
      if not entry then
        if self.cacheCount >= MAX_CACHE then
          local oldest, age
          for k, v in pairs(self.cache) do if not age or v.used < age then oldest, age = k, v.used end end
          if oldest then self.cache[oldest] = nil; self.cacheCount = self.cacheCount - 1 end
        end
        self.cacheCount = self.cacheCount + 1
      end
      entry = { blob = blob, map = decode(blob) }
      self.cache[variant] = entry
    end
    entry.used = self.sequence
    return entry.map
  end

  function self.request(variant, retry, allowBackground)
    if not variant or variant == "" then return end
    if self.queued[variant] then
      if allowBackground and background[variant] == nil then background[variant] = 0 end
      return
    end
    if self.get(variant) and (not self.decalCapture or self.decalCache[variant]) then return end
    if retry then self.failed[variant] = nil end
    if self.failed[variant] or #self.queue >= MAX_QUEUE then return end
    self.queue[#self.queue + 1] = variant
    self.queued[variant] = true
    if allowBackground then background[variant] = 0 end
  end

  -- Opt-in, inventory-only inspection: bypass the gameplay map and recipe
  -- caches entirely. The caller submits one job at a time.
  function self.requestInspection(key, id, callback)
    if not self.installed or not self.enabled or self.blocked or self.active or self.closing
      or #self.queue > 0 or self.queued[key] or not menu_open() then return false end
    local sel = SSSelectionService.Get()
    if not sel or not sel:GetItemModeController() then return false end
    recordIds[key], inspections[key] = id, callback
    self.queue[#self.queue + 1], self.queued[key] = key, true
    return true
  end

  local function fail(job, message, interrupted)
    report(message)
    self.failed[job.variant] = true
    local attempt = job.backgroundAttempt or (background[job.variant] ~= nil and background[job.variant] + 1)
    finish(job)
    -- Loading can expose the notification host before its 3D scene is ready.
    -- Retry only a bounded number of times, then leave the inventory route open.
    if attempt and not self.blocked then
      self.failed[job.variant] = nil
      self.queue[#self.queue + 1] = job.variant
      self.queued[job.variant] = true
      if interrupted or attempt < 3 then
        background[job.variant] = interrupted and (attempt - 1) or attempt
        retryAfter[job.variant] = clock + .75
      end
    end
  end

  local function begin()
    if not self.installed or not self.enabled or self.blocked or #self.queue == 0 or not Game.GetPlayer() then return end
    -- Cold-cache recovery is deliberately deferred until the player opens a
    -- menu. Never queue a new native preview behind the loading screen.
    if not menu_open() then return end
    local index = 1
    local variant = self.queue[index]
    local host, kind
    if menu_open() then
      local ok, controller = pcall(function()
        local sel = SSSelectionService.Get()
        return sel and sel:GetItemModeController()
      end)
      if ok and controller then host, kind = controller, "inventory" end
    end
    if not host then
      -- An inventory-only job at the front must not starve a saved recovery.
      index = nil
      for i, candidate in ipairs(self.queue) do
        if background[candidate] ~= nil and clock >= (retryAfter[candidate] or 0) then index, variant = i, candidate; break end
      end
      if not index then return end
      local ok, controller = pcall(function()
        local ink = Game.GetInkSystem()
        local layer = ink and ink:GetLayer(CName.new("inkGameNotificationsLayer"))
        return layer and layer:GetGameController()
      end)
      if ok and controller then host, kind = controller, "notification" end
    end
    if not host then return end
    table.remove(self.queue, index)
    self.nextJob = self.nextJob + 1
    local job = { variant = variant, elapsed = 0, marker = MARKER .. "_" .. self.nextJob,
      hostKind = kind, backgroundAttempt = kind == "notification" and (background[variant] + 1) or nil }
    self.active = job
    if kind == "notification" then report("resolving saved finish via notification host: " .. variant) end
    local ok, err = pcall(function()
      if not TweakDB:GetRecord(self.record_id(variant)) then error("variant record missing: " .. variant) end
      job.probe = probe()
      local id = ItemID.FromTDBID(self.record_id(variant))
      if not job.probe or not job.probe:Arm(id) then error("preview probe unavailable") end
      local data = NewObject("InventoryItemPreviewData")
      job.data = data
      data.itemID = id
      data.itemName = job.marker
      data.queueName = CName.new("modal_popup_fullscreen")
      data.notificationName = CName.new("base\\gameplay\\gui\\widgets\\notifications\\item_preview.inkwidget")
      data.isBlocking = false
      data.useCursor = false
      job.token = host:ShowGameNotification(data)
      if not job.token then error("preview notification unavailable") end
    end)
    if not ok then fail(job, tostring(err)) end
  end

  function self.tick(dt)
    clock = clock + (dt or 0)
    if self.closing then
      local closing = self.closing
      if closing.collectAgain then
        closing.collectAgain = nil
        collectgarbage("collect")
      end
      if closing.closed then self.closing = nil
      else
        closing.closeElapsed = (closing.closeElapsed or 0) + (dt or 0)
        local closeLimit = closing.hostKind == "notification" and not closing.initialized and LOAD_INIT_WAIT or MAX_WAIT
        if closing.closeElapsed >= closeLimit and not self.blocked then
          self.blocked = true
          report("notification close not observed; no further background workers this session", true)
        end
        return
      end
    end
    local job = self.active
    if not job then begin(); return end
    job.elapsed = job.elapsed + (dt or 0)
    local global = job.hostKind == "notification"
    local limit = global and (job.initialized and LOAD_ASSEMBLY_WAIT or LOAD_INIT_WAIT) or MAX_WAIT
    local reason
    if job.closed then reason = "preview closed before capture"
    elseif not Game.GetPlayer() or not menu_open() then reason = "inventory context lost"
    elseif job.elapsed >= limit then reason = job.initialized and "assembly timeout" or "notification initialization timeout" end
    if reason then
      fail(job, "preview interrupted or timed out (" .. reason .. "): " .. job.variant, reason == "inventory context lost")
      return
    end
    -- Player and scriptable systems can temporarily disappear during loading;
    -- that is not proof that the queued global notification is invalid.
    if not job.controller or not Game.GetPlayer() or not state() then return end
    local latest, latestEntity
    for i = 0, job.probe:Count() - 1 do
      local entity = job.probe:At(i)
      local blob = snapshot(entity)
      if blob then latest, latestEntity = blob, entity end
    end
    -- Two identical polls after attach prevent caching the partly assembled model.
    if latest and latest == job.previous then
      local inspect = inspections[job.variant]
      if inspect then
        local ok, err = pcall(inspect, latestEntity, job.variant)
        if not ok then report("audit inspection failed: " .. tostring(err), true) end
        latestEntity = nil
        finish(job)
        return
      end
      if self.inspectNext then
        local ok, matched = pcall(self.inspectNext, latestEntity, job.variant)
        if not ok then report("component inspection failed: " .. tostring(matched), true) end
        if not ok or matched then self.inspectNext = nil end
      end
      local sys = state()
      if sys and sys:StoreResolvedMap(self.record_id(job.variant), latest) then
        local ok, descriptors = pcall(geometry_snapshot, latestEntity)
        if ok then
          if not self.geometryCache[job.variant] then
            if #self.geometryOrder >= MAX_CACHE then
              local old = table.remove(self.geometryOrder, 1)
              self.geometryCache[old], self.decalCache[old], self.recipeCache[old], self.recipeRejections[old] = nil, nil, nil, nil
            end
            self.geometryOrder[#self.geometryOrder + 1] = job.variant
          end
          self.geometryCache[job.variant] = descriptors
          if self.decalCapture then
            local captured, recipes, rejections = {}, {}, {}
            local captureOk, captureError = pcall(function()
              local service = Game.GetScriptableServiceContainer():GetService(CName.new("SSWeaponDecalAssembler"))
              if not service then error("decal service unavailable") end
              local names = {}
              for name in pairs(descriptors) do
                names[#names+1] = name
              end
              table.sort(names)
              local decalCount = 0
              for i = 1, math.min(#names, 128) do
                local name = names[i]
                if name:lower():find("decal", 1, true) and decalCount < 32 then
                  decalCount = decalCount + 1
                  local prototype = service:CapturePrototype(latestEntity, CName.new(name))
                  if prototype then captured[name] = prototype end
                end
                -- Capture from the live target, before cloning drops resource data.
                if sys.CaptureSavedDecal then
                  for _, component in ipairs(latestEntity:GetComponents()) do
                    if name_string(component:GetName()) == name then
                      local appHash
                      local success, recipe = pcall(function()
                        appHash = ResRef.GetHash(component.appearancePath)
                        return sys:CaptureSavedDecal(component, descriptors[name].hash, appHash)
                      end)
                      if success and recipe then
                        recipes[name] = recipe
                      else
                        local reason = success and "native capture returned no recipe" or ("capture error: " .. tostring(recipe))
                        if success and sys.SavedDecalRejection then
                          local ok, detail = pcall(function()
                            return sys:SavedDecalRejection(component, descriptors[name].hash, appHash)
                          end)
                          if ok and type(detail) == "string" and detail ~= "" then reason = detail end
                        end
                        rejections[name] = reason
                      end
                      break
                    end
                  end
                end
              end
            end)
            if captureOk then self.decalCache[job.variant], self.recipeCache[job.variant], self.recipeRejections[job.variant] = captured, recipes, rejections
            else report("decal capture failed: " .. tostring(captureError), true) end
          end
        end
        -- Do not retain the entity across finish()'s garbage collection.
        latestEntity = nil
        report("resolved " .. job.variant)
      else
        self.failed[job.variant] = true
        report("could not store resolved component map", true)
      end
      finish(job)
    else
      job.previous = latest
    end
  end

  function self.shutdown()
    if self.active then finish(self.active) end
    self.queue, self.queued, self.failed = {}, {}, {}
    background, retryAfter = {}, {}
    for key in pairs(inspections) do recordIds[key] = nil end
    inspections = {}
  end

  function self.enable_decal_capture(value)
    self.decalCapture = value == true
    if not self.decalCapture then self.decalCache, self.recipeCache, self.recipeRejections = {}, {}, {} end
    return self.decalCapture
  end
  self.decal_prototypes = function(variant) return self.decalCache[variant] end
  function self.geometry(variant)
    if not self.get(variant) then return nil end
    local system = state()
    local saved = system and system.SavedVariant and system:SavedVariant(self.record_id(variant))
    if saved then
      local result = {}
      for _, row in ipairs(saved.geometry) do
        local name, look = bytes_string(row.nameBytes), bytes_string(row.lookBytes)
        local hash = row.meshHash
        if name~="" and look~="" and hash then
          result[name] = {name=name, hash=hash, hashKey=tostring(hash):gsub("[Uu][Ll][Ll]$", ""), look=look}
        end
      end
      if next(result) then return result end
    end
    return self.geometryCache[variant]
  end
  self.saved_recipes = function(variant) return self.recipeCache[variant] end
  self.recipe_rejection = function(variant, name)
    local rejected = self.recipeRejections[variant]
    return rejected and rejected[name]
  end
  function self.reset_session()
    self.shutdown()
    self.cache, self.cacheCount, self.geometryCache, self.geometryOrder = {}, 0, {}, {}
    self.decalCache, self.recipeCache, self.recipeRejections = {}, {}, {}
    recordIds = {}
  end
  self.geometry_snapshot = geometry_snapshot
  self.mesh_key = mesh_key
  return self
end

Resolver.snapshot = snapshot
Resolver.mesh_key = mesh_key
Resolver.decode = decode
return Resolver


