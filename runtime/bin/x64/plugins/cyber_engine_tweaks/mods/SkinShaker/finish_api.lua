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
    local variants=catalogue.GetVariants(entry.baseId)
    if #variants==0 then variants=catalogue.GetIconicVariants(entry.baseId) end
    return formatted(variants)
  end
  function api.weapon_skin(slot,target)
    local entry,err=slot_entry(slot)
    if not entry then return {ok=false,message=err} end
    return weapon.select(entry,target)
  end
  function api.scope_looks(slot)
    local entry,err=slot_entry(slot)
    if not entry then return err end
    local player=Game.GetPlayer()
    local data=Game.GetTransactionSystem():GetItemData(player,entry.itemID)
    local fitted=reader.find_scope_part(parts.inspect_weapon_parts(data))
    if not fitted then return "No supported fitted scope." end
    return formatted(catalogue.GetScopeVariants(fitted.baseId))
  end
  function api.scope_skin(slot,target)
    local entry,err=slot_entry(slot)
    if not entry then return {ok=false,message=err} end
    return scope.select(entry,target)
  end
  return api
end
