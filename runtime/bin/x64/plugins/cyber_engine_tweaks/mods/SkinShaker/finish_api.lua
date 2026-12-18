-- Slot-based entry points for the isolation build. The native palette picker
-- will use exact ItemIDs instead; no inventory replacements or legacy fallback.
return function(reader, parts, weapon, scope, catalogue)
  local api={}
  local function slot_entry(slot)
    local entry, err=reader.slot(slot)
    if not entry then return nil,err end
    return entry
  end
  local function formatted(options)
    local lines={"original | Original appearance"}
    for _,v in ipairs(options or {}) do
      lines[#lines+1]=v.id.." | "..v.label
    end
    return table.concat(lines,"\n")
  end
  function api.weapon_looks(slot)
    local entry,err=slot_entry(slot)
    if not entry then return err end
    local record=type(entry.itemID) ~= "string" and (entry.itemID.id or entry.itemID.tdbid)
    local variants
    if record and catalogue.GetVariantsById then
      variants=catalogue.GetVariantsById(record)
      if #variants==0 then variants=catalogue.GetIconicVariantsById(record) end
    else
      variants=catalogue.GetVariants(entry.baseId)
      if #variants==0 then variants=catalogue.GetIconicVariants(entry.baseId) end
    end
    return formatted(variants)
  end
  function api.weapon_skin(slot,target)
    local entry,err=slot_entry(slot)
    if not entry then return {ok=false,message=err} end
    return weapon.select(entry,target)
  end
  local function fitted_scope(slot)
    local entry,err=slot_entry(slot)
    if not entry then return nil,err end
    local player=Game.GetPlayer()
    local data=Game.GetTransactionSystem():GetItemData(player,entry.itemID)
    local fitted=reader.find_scope_part(parts.inspect_weapon_parts(data))
    if not fitted then return nil,"No supported fitted scope." end
    return fitted
  end
  function api.scope_looks(slot)
    local fitted,err=fitted_scope(slot)
    if not fitted then return err end
    local variants=catalogue.GetScopeVariants(fitted.baseId)
    if not variants or #variants==0 then
      return "original | Original appearance\nNo available cosmetic records for "..tostring(fitted.baseId)..". Run scope_diagnostics("..tostring(slot)..")."
    end
    return formatted(variants)
  end
  function api.scope_diagnostics(slot)
    local fitted,err=fitted_scope(slot)
    if not fitted then return err end
    local candidates=catalogue.ScopeCandidates(fitted.baseId) or {}
    local options=catalogue.GetScopeVariants(fitted.baseId) or {}
    local lines={"Fitted scope: "..tostring(fitted.baseId), "Candidates: "..#candidates.." | Available: "..#options}
    for _,id in ipairs(candidates) do
      local ok,r=pcall(function() return TweakDB:GetRecord(id) end)
      lines[#lines+1]=id.." | "..(ok and r and "present" or "missing")
    end
    return table.concat(lines,"\n")
  end
  function api.scope_skin(slot,target)
    local entry,err=slot_entry(slot)
    if not entry then return {ok=false,message=err} end
    return scope.select(entry,target)
  end
  return api
end

