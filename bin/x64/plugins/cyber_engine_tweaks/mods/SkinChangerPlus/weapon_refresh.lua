-- Experimental, opt-in. Rebuild only the selected equipped item, once per
-- selection. Never remove/give inventory items or release a held object.
local M={}
function M.new(runtime,utils)
  local enabled,job,elapsed=false,nil,0
  local function log(s) print("[SkinChangerPlus] Weapon refresh: "..s) end
  local function key(id)
    return id and ItemID.IsValid(id) and utils.item_instance_key(id) or ""
  end
  local function entity(w) return w and tostring(w:GetEntityID().hash) or "" end
  local function context()
    local p=Game.GetPlayer()
    local c=Game.GetScriptableSystemsContainer()
    local es=c and c:Get("EquipmentSystem")
    local e=p and es and es:GetPlayerData(p)
    local ts=Game.GetTransactionSystem()
    if p and es and e and ts then return p,es,e,ts end
  end
  local function itemAt(e,s)
    return e:GetItemInEquipSlot(gamedataEquipmentArea.Weapon,s)
  end
  local function finish(reason)
    if reason then log(reason) end
    job=nil
  end
  local self={}
  function self.enable(value)
    enabled=value==true
    -- Do not abandon a request after it removed an equipment/preview slot.
    if not enabled and job and job.stage=="waiting" and not job.previewPending then finish() end
    return enabled
  end
  function self.queue(id,variant,expected)
    if not enabled or not runtime.menuOpen() or key(id)=="" then return false end
    if job and (job.stage~="waiting" or job.previewPending) then
      log("previous refresh still completing; not starting another")
      return false
    end
    local p,es,e,ts=context()
    if not p or not ts:HasItem(p,id) then return false end
    local s=e:GetSlotIndex(id)
    if type(s)~="number" or s<0 or key(itemAt(e,s))~=key(id) then return false end
    job={id=id,key=key(id),variant=variant,expected=expected,slot=s,owner=entity(p),stage="waiting",age=0}
    log("queued slot "..s.." for one refresh")
    return true
  end
  local function missing(w,expected)
    if not w or not w:IsAttached() then return true end
    local found={}
    for _,c in ipairs(w:GetComponents()) do
      local n=tostring(c:GetName())
      for name,v in pairs(expected) do
        if n==name or n:find("[[ "..name.." --]]",1,true) then
          local ok,h=pcall(function() return c.mesh.hash end)
          if ok and h and tostring(h):gsub("[Uu][Ll][Ll]$","")==v.hashKey then found[name]=true end
        end
      end
    end
    for name in pairs(expected) do if not found[name] then return true end end
    return false
  end
  local function preview_step(p,ts,menu)
    if job.previewPending then
      if not menu then job.previewPending=nil;return end
      local w,puppet=runtime.preview()
      if not puppet or entity(puppet)~=job.previewOwner then
        job.previewPending=nil;return
      end
      -- Do not override a preview that was changed by the inventory UI.
      if w then job.previewPending=nil;return end
      local ok=ts:AddItemToSlot(puppet,TweakDBID.new("AttachmentSlots.WeaponRight"),job.previewID)
      job.previewPending=nil
      log(ok and "preview reattached" or "preview reattach refused; reopen inventory")
      return
    end
    if job.previewDone or not menu or not enabled or runtime.current(job.id)~=job.variant then return end
    local w,puppet=runtime.preview()
    if not w or not puppet or key(w:GetItemID())~=job.key then return end
    job.previewDone=true
    if not next(job.expected) or not missing(w,job.expected) then return end
    job.previewID=w:GetItemID()
    job.previewOwner=entity(puppet)
    job.previewPending=true
    if not ts:RemoveItemFromSlot(puppet,TweakDBID.new("AttachmentSlots.WeaponRight"),true,false,true) then
      job.previewPending=nil
      log("preview detach refused")
    else log("preview detached for rebuild") end
  end
  function self.tick(dt)
    if not job then return end
    elapsed=elapsed+(dt or 0)
    if elapsed<.25 then return end
    local step=elapsed;elapsed=0
    if not runtime.ready() then
      -- Never restore a slot into a different loaded save.
      finish("world context lost; if a slot was emptied, re-equip manually")
      return
    end
    local p,es,e,ts=context()
    if not p or entity(p)~=job.owner then finish("player changed; cancelled");return end
    local menu=runtime.menuOpen()
    if job.stage=="waiting" then
      preview_step(p,ts,menu)
      if not enabled or runtime.current(job.id)~=job.variant then
        if not job.previewPending then finish("selection changed; cancelled") end
        return
      end
      if menu or job.previewPending then return end
      if key(itemAt(e,job.slot))~=job.key or not ts:HasItem(p,job.id) then
        finish("equipment changed; cancelled");return
      end
      local held=p:GetWeaponRight()
      if next(job.expected) and held and key(held:GetItemID())==job.key and not missing(held,job.expected) then
        finish("held weapon already has selected decals");return
      end
      -- Only the actual equipment request verified in-game, no ReleaseItem.
      local r=NewObject("UnequipRequest")
      local equip=NewObject("gameEquipRequest")
      if not r or not equip then finish("equipment request types unavailable");return end
      r.owner=p;r.areaType=gamedataEquipmentArea.Weapon;r.slotIndex=job.slot
      job.stage="unequipping";job.age=0;job.emptyAge=0
      es:QueueRequest(r)
      log("unequip requested for slot "..job.slot)
      return
    end
    job.age=job.age+step
    local current=key(itemAt(e,job.slot))
    if job.stage=="unequipping" then
      if current~="" and current~=job.key then finish("slot filled by another item; not overwriting");return end
      if current==job.key then
        job.emptyAge=0
        if job.age>=5 then finish("unequip not confirmed; stopped") end
        return
      end
      -- Two settled polls with the exact slot empty. Always complete recovery
      -- even if the user disabled refresh or changed the selected finish.
      job.emptyAge=job.emptyAge+step
      if job.emptyAge<.5 then return end
      if not ts:HasItem(p,job.id) then finish("original item unavailable; stopped");return end
      local r=NewObject("gameEquipRequest")
      if not r then finish("equip request unavailable; re-equip manually");return end
      r.owner=p;r.itemID=job.id;r.slotIndex=job.slot;r.addToInventory=false;r.equipToCurrentActiveSlot=false
      job.stage="equipping";job.age=0
      es:QueueRequest(r)
      log("re-equip requested for slot "..job.slot)
    elseif job.stage=="equipping" then
      if current==job.key then finish("original item restored to slot "..job.slot)
      elseif current~="" then finish("another item occupied slot; stopped")
      elseif job.age>=5 then finish("re-equip not confirmed; re-equip manually") end
    end
  end
  return self
end
return M
