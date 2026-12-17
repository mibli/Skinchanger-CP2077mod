-- ============================================================
-- uninstall.lua - PREPARE TO UNINSTALL (1.7.5, DarkNbMv 4 Nov).
--
-- Started from Mod Settings (core/UninstallPrep.reds: SCPUninstallService.Request). Polls that service, then works
-- through the backpack and - when V is near it - the stash, ONE item per step, waiting for the weapon slots to settle
-- after each swap (SwapEngine.pendingLayout), so an equipped gun ends up back in its own slot:
--   * mods in our added mod slots (AttachmentSlots.SCP_ExtraMod*) are taken off into the backpack;
--   * a part on one of our look records (a re-skinned scope) becomes the game's record, same tier;
--   * a gun on one of our records (Items.SCP_ / SCPB_ / SCPK_ / SCPN_ / SCPI_ / SCPJ*_) becomes its game record
--     (SCPInventoryVariants.VanillaIdFor), with the original look's seed when SCPExtrasSystem saved one for it,
--     otherwise the game picks its look; a Krausser bonus (SCPB_ / SCPJ_) is dropped. Stats, mods, attachments,
--     favourite mark and the equipped slot carry over exactly as in a normal skin change (SwapEngine.perform_swap);
--   * a loose scope on one of our records becomes the game's record, same tier.
-- Stash items are moved to V, changed, and moved back (mods taken out of added slots stay in the backpack).
-- At the end the counts go to SCPUninstallService.Finish, which shows them.
-- 1.7.9-test12 (jriftee): started also from the picker's PREPARE TO UNINSTALL button and the CET console
-- (GetMod("SkinChangerPlus").prepare_uninstall()); says "Working on N items" when it starts, writes one line per item
-- to r6\storages\shared\SkinChangerPlus.uninstall.txt, and scans the backpack (+ stash) again at the end: anything
-- still on this mod's records is counted in the result, loudly.
-- ============================================================

return function(utils, weaponData, swapEngine, inventoryUI, logger)
  local function out(message)
    if logger then logger.manual("uninstall",message) else print(message) end
  end
  local Uninstall = {}

  local TAG = "[SkinChangerPlus] uninstall: "
  local POLL_INTERVAL = 0.25
  -- 1.7.9-test13 (Gary, test12: "made everything really slow", ~1 item a second): 0.2 -> 0.05. An equipped gun still
  -- waits for its weapon slots to settle (SwapEngine.pendingLayout); every other item goes almost straight on. Each
  -- item's time is in SkinChangerPlus.uninstall.txt.
  local STEP_GAP = 0.05
  local MIN_SHOWN = 1.5      -- the "Working" popup stays at least this long, so the result never meets it opening
  local pollElapsed = 0
  local job = nil

  local function service()
    local ok, s = pcall(function()
      return Game.GetScriptableServiceContainer():GetService(CName.new("SCPUninstallService"))
    end)
    if ok then
      return s
    end
    return nil
  end

  local function extras_system()
    local ok, s = pcall(function()
      return Game.GetScriptableSystemsContainer():Get(CName.new("SCPExtrasSystem"))
    end)
    if ok then
      return s
    end
    return nil
  end

  -- one mapping for the whole mod: the reds one; the Lua copy only if the call fails
  local function vanilla_for(recordId)
    local v = nil
    pcall(function() v = service():VanillaIdFor(recordId) end)
    if type(v) ~= "string" or v == "" then
      v = weaponData.vanilla_record(recordId)
    end
    return v
  end

  local function is_ours(recordId)
    if type(recordId) ~= "string" or not string.find(recordId, "^Items%.SCP%u?%d*_") then
      return false
    end
    return vanilla_for(recordId) ~= recordId
  end

  local function is_extra_slot(part)
    return string.find(part.slotLabel or "", "SCP_ExtraMod", 1, true) ~= nil
  end

  local function player_hash()
    local hash = nil
    pcall(function() hash = tostring(Game.GetPlayer():GetEntityID().hash) end)
    return hash
  end

  local function get_stash()
    local stash = nil
    pcall(function() stash = service():GetStash() end)
    return stash
  end

  local function items_of(ctx, owner)
    local raw = { ctx.ts:GetItemList(owner) }
    if #raw == 0 then
      return {}
    end
    if type(raw[#raw]) == "table" then
      return raw[#raw]
    end
    return raw
  end

  local function all_parts(parts)
    local list = {}
    for _, group in ipairs({ parts.attachments, parts.weaponMods, parts.internalParts }) do
      for _, p in ipairs(group or {}) do
        table.insert(list, p)
      end
    end
    return list
  end

  local function has_item(ctx, owner, itemID)
    local has = false
    pcall(function() has = ctx.ts:HasItem(owner, itemID) end)
    return has == true
  end

  local function transfer(ctx, from, to, itemID)
    local attempts = {
      function() return ctx.ts:TransferItem(from, to, itemID, 1) end,
      function() return ctx.ts:TransferItem(from, to, itemID, 1, {}) end,
    }
    for _, attempt in ipairs(attempts) do
      pcall(attempt)
      if has_item(ctx, to, itemID) then
        return true
      end
    end
    return false
  end

  -- what needs doing, decided once at the start
  local function scan(ctx, owner, where, tasks)
    for _, invItem in ipairs(items_of(ctx, owner)) do
      local itemID = invItem:GetID()
      if utils.is_valid_item_id(itemID) then
        local data = ctx.ts:GetItemData(owner, itemID)
        local baseId = utils.base_id_from_item_id(itemID)
        if data then
          if utils.has_tag(data, "Weapon") then
            local needs = is_ours(baseId)
            for _, p in ipairs(all_parts(weaponData.inspect_weapon_parts(data))) do
              if is_extra_slot(p) or is_ours(p.baseId) then
                needs = true
              end
            end
            if needs then
              table.insert(tasks, { kind = "gun", where = where, itemID = itemID, baseId = baseId })
            end
          elseif is_ours(baseId) then
            table.insert(tasks, { kind = "loose", where = where, itemID = itemID, baseId = baseId })
          end
        end
      end
    end
  end

  -- the same entry InventoryUI.refresh builds, for one gun
  local function weapon_entry(ctx, itemID)
    local data = ctx.ts:GetItemData(ctx.player, itemID)
    if not data then
      return nil
    end
    local baseId = utils.base_id_from_item_id(itemID)
    local parts = weaponData.inspect_weapon_parts(data)
    local ok, reason = weaponData.classify_weapon(baseId, data, parts, false)
    local key = utils.item_instance_key(itemID)
    return {
      key = key,
      itemID = itemID,
      baseId = baseId,
      displayName = utils.get_display_name(baseId),
      equippedSlot = swapEngine.get_equipped_weapon_slots(ctx)[key],
      eligible = ok,
      reason = reason,
      nativeEligible = ok,
      nativeReason = reason,
      parts = parts,
      crafted = weaponData.is_crafted_weapon(baseId),
      currentVariantId = nil,
      quietSight = true,    -- 1.7.7-test2: no picker note for a scope a built-in sight moved (this has its own report)
    }
  end

  -- one line to the CET log and to SkinChangerPlus.uninstall.txt
  local function log(line)
    out(TAG .. line)
    pcall(function() service():Log(line) end)
  end

  -- 1.7.9-test16: a call into the reds half that fails is said in the CET log (each different error once), never
  -- swallowed - test15's silent pcalls left no trace of where the result went.
  local reported = {}
  local function call(what, fn)
    local ok, err = pcall(fn)
    if not ok then
      local key = what .. ":" .. tostring(err)
      if not reported[key] then
        reported[key] = true
        out(TAG .. "call to the redscript half failed (" .. what .. "): " .. tostring(err))
      end
    end
    return ok, err
  end

  local function fail(why)
    job.failed = job.failed + 1
    log("FAILED: " .. why)
  end

  local function run_gun(ctx, task, stash)
    local itemID = task.itemID
    local problems = 0

    -- 1. mods in our added slots -> backpack
    local data = ctx.ts:GetItemData(ctx.player, itemID)
    if not data then
      fail("could not read " .. task.baseId)
      return nil
    end
    for _, p in ipairs(all_parts(weaponData.inspect_weapon_parts(data))) do
      if is_extra_slot(p) then
        if swapEngine.detach_part(ctx, itemID, p) then
          job.mods = job.mods + 1
          log("took " .. tostring(p.baseId) .. " out of " .. tostring(p.slotLabel) .. " into the backpack")
        else
          problems = problems + 1
          fail("could not take " .. tostring(p.baseId) .. " out of " .. tostring(p.slotLabel) .. " on " .. task.baseId)
        end
      end
    end

    local gunIsOurs = is_ours(utils.base_id_from_item_id(itemID))

    -- 2. parts on our look records (a re-skinned scope) -> the game's record, same tier
    data = ctx.ts:GetItemData(ctx.player, itemID)
    for _, p in ipairs(data and all_parts(weaponData.inspect_weapon_parts(data)) or {}) do
      if is_ours(p.baseId) and not is_extra_slot(p) then
        local target = vanilla_for(p.baseId)
        local entry = weapon_entry(ctx, itemID)
        if not entry or not swapEngine.record_exists(target) then
          problems = problems + 1
          fail("no game record " .. tostring(target) .. " for the part " .. tostring(p.baseId))
        else
          local r = swapEngine.perform_scope_swap(entry, target, nil, { part = p, reason = "uninstall" })
          if r.ok then
            job.scopes = job.scopes + 1
            log(tostring(p.baseId) .. " -> " .. target)
            -- the held gun is rebuilt once the menu closes; a gun about to be replaced needs no rebuild
            if r.reequip and not gunIsOurs then
              inventoryUI.pendingReequip = r.reequip
            end
          else
            problems = problems + 1
            fail(tostring(p.baseId) .. ": " .. tostring(r.message))
          end
        end
      end
    end

    -- 3. the gun itself -> its game record
    local newID = itemID
    local changedGun = false
    if gunIsOurs then
      local baseId = utils.base_id_from_item_id(itemID)
      local target = vanilla_for(baseId)
      if not swapEngine.record_exists(target) then
        problems = problems + 1
        fail("no game record " .. tostring(target) .. " for " .. baseId)
      else
        local seed = nil
        pcall(function()
          local extras = extras_system()
          if extras and extras:OriginalLook(itemID) == target then
            seed = tonumber(extras:OriginalSeed(itemID))
          end
        end)
        if seed == 0 then
          seed = nil
        end
        local entry = weapon_entry(ctx, itemID)
        swapEngine.nextReason = entry and "uninstall" or nil     -- 1.7.8-cwc-test1 public signal
        local r = entry and swapEngine.perform_swap(entry, target, true, seed) or { ok = false, message = "could not read it" }
        if r.ok and r.newWeaponID then
          newID = r.newWeaponID
          changedGun = true
          log(baseId .. " -> " .. target .. (seed and (" (original look, seed " .. tostring(seed) .. ")") or ""))
        else
          problems = problems + 1
          fail(baseId .. ": " .. tostring(r.message))
        end
      end
    end

    if problems == 0 then
      job.guns = job.guns + 1
    end
    return newID, changedGun
  end

  local function run_loose(ctx, task)
    local target = vanilla_for(task.baseId)
    if not swapEngine.record_exists(target) then
      fail("no game record " .. tostring(target) .. " for " .. task.baseId)
      return nil
    end
    local newID, err = swapEngine.convert_loose_item(ctx, task.itemID, target)
    if not newID then
      fail(task.baseId .. ": " .. tostring(err))
      return nil
    end
    job.scopes = job.scopes + 1
    log("loose " .. task.baseId .. " -> " .. target)
    return newID
  end

  local function run_task(task)
    local ctx, err = swapEngine.get_context()
    if not ctx then
      fail(tostring(err))
      return
    end

    local stash = nil
    if task.where == "stash" then
      stash = get_stash()
      if not stash or not has_item(ctx, stash, task.itemID) then
        fail("stash item " .. task.baseId .. " is no longer in the stash")
        return
      end
      if not transfer(ctx, stash, ctx.player, task.itemID) then
        fail("could not take " .. task.baseId .. " out of the stash")
        return
      end
    elseif not has_item(ctx, ctx.player, task.itemID) then
      return      -- gone since the scan (e.g. sold); nothing to make safe
    end

    local newID
    if task.kind == "gun" then
      newID = run_gun(ctx, task, stash)
    else
      newID = run_loose(ctx, task)
    end
    newID = newID or task.itemID

    if stash then
      if not transfer(ctx, ctx.player, stash, newID) then
        log("could not put " .. utils.base_id_from_item_id(newID) .. " back in the stash - it is in the backpack")
        job.leftInBackpack = job.leftInBackpack + 1
      end
    end
  end

  -- 1.7.9-test12: look again - everything still on one of this mod's records would disappear on uninstall
  local function leftovers()
    local ctx = swapEngine.get_context()
    local left = {}
    if not ctx then
      return -1
    end
    pcall(function() scan(ctx, ctx.player, "backpack", left) end)
    local stash = get_stash()
    if stash then
      pcall(function() scan(ctx, stash, "stash", left) end)
    end
    for _, t in ipairs(left) do
      log("STILL ON THIS MOD'S RECORDS (" .. t.where .. "): " .. tostring(t.baseId))
    end
    return #left
  end

  local function finish()
    local left = leftovers()
    log("done: " .. job.guns .. " weapon(s), " .. job.scopes .. " scope(s), " .. job.mods
      .. " mod(s) to the backpack, " .. job.failed .. " failed, stash " .. (job.stashState == 1 and "checked" or "NOT reached")
      .. ", " .. job.leftInBackpack .. " stash item(s) left in the backpack, still on this mod's records: " .. tostring(left))
    local s = service()
    local g, sc, m, f, st = job.guns, job.scopes, job.mods, job.failed, job.stashState
    job = nil
    if not s then
      out(TAG .. "result NOT handed over: the redscript service was not found")
    elseif call("Finish", function() s:Finish(g, sc, m, f, st, left) end) then
      out(TAG .. "result handed to the redscript half - its popup opens on the next poll (see uninstall.txt)")
    end
    pcall(function() inventoryUI.refresh() end)
  end

  local function abort(why)
    log("stopped: " .. why)
    local g = job.guns
    job = nil
    call("Abort", function() service():Abort(g) end)
  end

  local function start()
    local ctx, err = swapEngine.get_context()
    if not ctx then
      job = { guns = 0 }
      abort(tostring(err))
      return
    end
    job = {
      tasks = {},
      guns = 0, scopes = 0, mods = 0, failed = 0, leftInBackpack = 0,
      stashState = 0,
      wait = 0,
      elapsed = 0,
      player = player_hash(),
    }
    scan(ctx, ctx.player, "player", job.tasks)
    local stash = get_stash()
    if stash then
      job.stashState = 1
      scan(ctx, stash, "stash", job.tasks)
    end
    out(TAG .. "started: " .. #job.tasks .. " item(s) to make safe, stash " .. (stash and "found" or "not reachable from here"))
    -- "Working on N items (stash found / not reachable)..." until the result replaces it; the file's item lines follow
    job.total = #job.tasks
    call("Started", function() service():Started(#job.tasks, job.stashState) end)
    for _, t in ipairs(job.tasks) do
      log("to change (" .. t.where .. "): " .. tostring(t.baseId))
    end
  end

  -- GetMod("SkinChangerPlus").prepare_uninstall() (init.lua): typing it is the confirmation
  function Uninstall.from_console()
    local s = service()
    if not s then
      out(TAG .. "the redscript half is not loaded (redscript / Codeware missing?) - nothing changed")
      return
    end
    local ok, text = pcall(function() return s:StartFromConsole() end)
    out(TAG .. tostring(ok and text or ("could not start: " .. tostring(text))))
  end

  -- called every frame from init.lua
  -- 1.7.9-test15: the popups (Confirm, Working, result) are opened from here, never inside the press that asked, with
  -- CET's real clock - the game clock stops while a menu is open (UninstallPrep.reds TickPending). Also during a run
  -- and after it, so the result popup shows once the Confirm popup has finished closing.
  local popupElapsed = 0
  local function tick_popups(deltaTime)
    popupElapsed = popupElapsed + (deltaTime or 0)
    if popupElapsed < 0.1 then
      return
    end
    popupElapsed = 0
    local s = service()
    if s then
      call("TickPending", function() s:TickPending(os.clock()) end)
    end
  end

  function Uninstall.tick(deltaTime)
    tick_popups(deltaTime)
    if not job then
      pollElapsed = pollElapsed + (deltaTime or 0)
      if pollElapsed < POLL_INTERVAL then
        return
      end
      pollElapsed = 0
      local s = service()
      if not s then
        return
      end
      local ok, take = call("TakeRequest", function() return s:TakeRequest() end)
      if ok and take then
        start()
      end
      return
    end

    -- the same save still? (loading another save mid-way stops here, before anything else is touched)
    local now = player_hash()
    if not now or now ~= job.player then
      abort("the player changed (a save was loaded?)")
      return
    end

    job.wait = job.wait - (deltaTime or 0)
    job.elapsed = job.elapsed + (deltaTime or 0)
    if job.wait > 0 or swapEngine.pendingLayout then
      return       -- let the weapon slots settle after the last swap (equipped guns go back to their own slot)
    end

    local task = table.remove(job.tasks, 1)
    if not task then
      if job.elapsed < MIN_SHOWN and (job.total or 0) > 0 then
        return     -- all done, but the "Working" popup has only just opened: the result follows a moment later
      end
      finish()
      return
    end
    local t0 = os.clock()
    local ok, err = pcall(run_task, task)
    if not ok then
      fail("error on " .. tostring(task.baseId) .. ": " .. tostring(err))
    end
    pcall(function() service():Log(string.format("  (%s took %.2f s)", tostring(task.baseId), os.clock() - t0)) end)
    job.wait = STEP_GAP
  end

  return Uninstall
end
