-- Opt-in, one selected item at a time; arm before its next assembly.
-- Resource hashes are read from the resolved preview; never converted to Lua numbers.
local Decals = {}
local function log(s) print("[SkinChangerPlus] Decals: "..s) end
local function name_of(c)
  local n=c:GetName()
  if type(n)=="string" then return n end
  if type(n.value)=="string" and n.value~="" then return n.value end
  return tostring(n):match("%[%[%s*(.-)%s*%-%-%]%]") or ""
end
local function hash_of(c)
  local ok,h=pcall(function() return c.mesh.hash end)
  return ok and h and tostring(h):gsub("[Uu][Ll][Ll]$", "") or ""
end
local function namespace(s) return s:match("^(.+__)") end
function Decals.plan(source,target,prototypes,geometry)
  local _,_,missing=geometry.plan(source,target)
  local spaces, resources={},{}
  for name, entry in pairs(source) do
    local ns=namespace(name)
    if ns then spaces[ns]=true end
    resources[entry.hashKey]=true
  end
  local result={}
  for name, entry in pairs(missing) do
    local ns=namespace(name)
    if ns and spaces[ns] and prototypes[name] and not resources[entry.hashKey]
       and name:lower():find("decal",1,true) then
      result[#result+1]=entry
    end
  end
  table.sort(result,function(a,b) return a.name<b.name end)
  return result
end

function Decals.new(resolver,runtime,utils,geometry)
  local active, pending, enabled, elapsed = nil, nil, false, 0
  local resume, prewarmDone = false, false
  local probeKey -- explicit opt-in isolation from the normal visibility worker
  -- Remember injected resources by exact inventory instance, not transient
  -- entity ID. The engine can move/re-enable cached components on redraw.
  local owned, ownedCount = {}, 0
  local function entity_key(w)
    return tostring(w:GetEntityID().hash)..":"..utils.item_instance_key(w:GetItemID())
  end
  local function decal_key(name,hash) return name.."\t"..hash end
  local function ownership(key,create)
    if not owned[key] and create and ownedCount<128 then
      owned[key]={}
      ownedCount=ownedCount+1
    end
    return owned[key]
  end
  local function want(w,name,hash)
    local entry=active and active.key==utils.item_instance_key(w:GetItemID()) and active.expected[name]
    return entry and entry.hashKey==hash or false
  end
  local function visibility(c,desired)
    -- Not all RTTI builds expose an enabled getter. If it is unavailable,
    -- reassert only our own known components, never all weapon meshes.
    local ok,actual=pcall(function() return c:IsEnabled() end)
    if ok and type(actual)=="boolean" and actual==desired then return true end
    return pcall(function() c:Toggle(desired) end)
  end
  local function reconcile_visibility(w)
    if not w or not w:IsAttached() then return end
    local key=utils.item_instance_key(w:GetItemID())
    if probeKey and probeKey==key then return end
    local entries=ownership(key,false)
    if not entries then return end
    for _,c in ipairs(w:GetComponents()) do
      local name,hash=name_of(c),hash_of(c)
      local entry=entries[decal_key(name,hash)]
      if entry then
        local desired=want(w,name,hash)
        local changed=entry.lastWanted~=desired
        if visibility(c,desired) then
          entry.lastWanted=desired
          if changed and desired then log("re-enabled cached "..name.." | entity "..tostring(w:GetEntityID().hash)) end
        end
      end
    end
  end
  local function service()
    local container=Game.GetScriptableServiceContainer()
    return container and container:GetService(CName.new("SCPWeaponDecalAssembler"))
  end
  local function drawn()
    local player=Game.GetPlayer()
    return player and player:GetWeaponRight()
  end
  local function clear()
    probeKey=nil
    pending=nil
    resume=false
    local sys=service()
    if sys then sys:Clear() end
    if active then
      active=nil
      reconcile_visibility(drawn())
      if runtime.preview then reconcile_visibility(runtime.preview()) end
      log("disarmed; owned decals remain hidden on subsequent draws")
    end
  end
  local self={}
  function self.enable(value)
    probeKey=nil
    enabled=value==true
    resolver.enable_decal_capture(enabled)
    if not enabled then clear() else resume=true;prewarmDone=false end
    return enabled
  end
  function self.isolateProbe(id)
    if enabled then return false end
    local key=utils.item_instance_key(id)
    if not key or key=="" then return false end
    probeKey=key
    return true
  end
  local function prepare(w,id,variant,apply,quiet)
    if not w or not w:IsAttached() then return false end
    local key=utils.item_instance_key(id)
    if key=="" or runtime.current(id)~=variant or variant=="" then return false end
    local target=resolver.geometry(variant)
    local prototypes=resolver.decal_prototypes(variant)
    if not target or not prototypes then
      if not quiet then
        resolver.request(variant,true)
        log("resolve the selected finish in the weapon modification screen first")
      end
      return false
    end
    local source={}
    for name,entry in pairs(resolver.geometry_snapshot(w)) do source[name]=entry end
    local known=ownership(key,false) or {}
    local cached={}
    for name,entry in pairs(source) do
      if known[decal_key(name,entry.hashKey)] then
        source[name]=nil
        if target[name] and target[name].hashKey==entry.hashKey and prototypes[name] then
          cached[name]=target[name]
        end
      end
    end
    local plan=Decals.plan(source,target,prototypes,geometry)
    local planned={}
    for _,entry in ipairs(plan) do planned[entry.name]=true end
    for name,entry in pairs(cached) do if not planned[name] then plan[#plan+1]=entry end end
    table.sort(plan,function(a,b) return a.name<b.name end)
    for _,entry in ipairs(plan) do
      log((cached[entry.name] and "cached " or "missing ")..entry.name.." | "..entry.hashKey.." | "..entry.look)
    end
    if not apply or #plan==0 then return #plan end
    if #plan>8 then log("too many additions; refusing experimental assembly"); return false end
    if not ownership(key,true) then log("session decal ownership limit reached"); return false end
    if active then
      if active.key==key and active.variant==variant then
        log("already armed for this item")
        return active.count
      end
      clear()
    end
    local sys=service()
    if not sys or not sys:Arm(id,resolver.record_id and resolver.record_id(variant) or TweakDBID.new(variant)) then log("assembly bridge refused item"); return false end
    for _,entry in ipairs(plan) do
      if not sys:AddPrototype(prototypes[entry.name]) then sys:Clear();log("prototype refused: "..entry.name);return false end
    end
    local expected={}
    for _,entry in ipairs(plan) do expected[entry.name]=entry end
    active={id=id,key=key,variant=variant,expected=expected,count=#plan,polls={},pollClock=0}
    pending=nil
    log("armed "..#plan.." decal(s); cached components can be re-enabled immediately")
    return #plan
  end
  function self.queue(id,variant,origin)
    if not enabled or not variant or variant=="" then return end
    local key=utils.item_instance_key(id)
    if key=="" then return end
    if active and active.key==key and active.variant==variant then return end
    if active then clear() end
    resume=false
    pending={id=id,key=key,variant=variant,origin=origin}
    log("queued selected item for automatic decal preparation")
  end
  function self.test(apply)
    if not enabled then log("enable decal capture before selecting the finish"); return false end
    local w=drawn()
    if not w or not w:IsAttached() then log("draw the intended weapon"); return false end
    local id=w:GetItemID()
    local variant=runtime.current(id)
    if apply then resume=false end
    return prepare(w,id,variant,apply,false)
  end
  local function prepare_pending()
    local job=pending
    if not job then return end
    if runtime.current(job.id)~=job.variant then pending=nil;return end
    -- No visible rebuild just because a saved finish was missing its cache.
    if job.origin=="restore" and runtime.menuOpen and not runtime.menuOpen() then return end
    if not resolver.geometry(job.variant) or not resolver.decal_prototypes(job.variant) then return end
    local w
    if runtime.assemblyFor then w=runtime.assemblyFor(job.id) else w=drawn() end
    if not w or not w:IsAttached() then return end
    if not runtime.assemblyFor and utils.item_instance_key(w:GetItemID())~=job.key then return end
    local parts={}
    for name,e in pairs(resolver.geometry_snapshot(w)) do parts[#parts+1]=name.."	"..e.hashKey end
    table.sort(parts)
    local sig=entity_key(w)..":"..table.concat(parts,"\n")
    if #parts==0 or job.sig~=sig then job.sig=sig;return end
    -- Exact original inventory ItemID, not the temporary preview ID.
    local result=prepare(w,job.id,job.variant,true,true)
    pending=nil
    if result==0 then log("selected finish needs no additional decals")
    elseif result==false then log("automatic decal plan refused") end
    -- Refresh after a successful automatic plan, never before native arming.
    if runtime.refreshBridge and type(result)=="number" and
       (result>0 or next(ownership(job.key,false) or {})) then
      runtime.refreshBridge.queue(job.id,job.variant,result>0 and active and active.expected or {},job.origin)
    end
  end
  local function reconcile(w)
    if not w or not w:IsAttached() then return end
    reconcile_visibility(w)
    if not active or utils.item_instance_key(w:GetItemID())~=active.key then return end
    local entity=entity_key(w)
    local components=w:GetComponents()
    local sig=tostring(#components)
    active.pollClock=active.pollClock+1
    local poll=active.polls[entity]
    if not poll then
      local count,oldest,age=0,nil,nil
      for k,v in pairs(active.polls) do
        count=count+1
        if not age or v.used<age then oldest,age=k,v.used end
      end
      if count>=16 and oldest then active.polls[oldest]=nil end
      poll={}
      active.polls[entity]=poll
    end
    poll.used=active.pollClock
    if poll.sig~=sig then poll.sig=sig; return end
    local byName={}
    for _,c in ipairs(components) do
      local name=name_of(c)
      if active.expected[name] then
        byName[name]=byName[name] or {}
        table.insert(byName[name],c)
      end
    end
    for name,list in pairs(byName) do
      local entry=active.expected[name]
      -- A native clone in the proven path starts with an empty resource.
      -- Never overwrite a non-empty, different resource, or ambiguous duplicate.
      if #list==1 and hash_of(list[1])=="0" then
        local c=list[1]
        local ok,result=pcall(function()
          if not c:ChangeResource(entry.hash,true) then return false end
          local entries=ownership(active.key,true)
          entries[decal_key(name,entry.hashKey)]={lastWanted=true}
          c:Toggle(true)
          if tostring(c.meshAppearance):find("[[ "..entry.look.." --]]",1,true) or c.meshAppearance==entry.look then return true end
          return c:ChangeAppearance(CName.new(entry.look),true)
        end)
        if ok and result then
          log("loaded "..name.." | entity "..tostring(w:GetEntityID().hash))
        else log("resource load failed: "..name); clear(); return end
      elseif #list==1 and hash_of(list[1])==entry.hashKey then
        local known=ownership(active.key,false) or {}
        if known[decal_key(name,entry.hashKey)] then
          local c=list[1]
          if not (tostring(c.meshAppearance):find("[[ "..entry.look.." --]]",1,true) or c.meshAppearance==entry.look) then
            local ok,result=pcall(function() return c:ChangeAppearance(CName.new(entry.look),true) end)
            if not ok or not result then log("could not restore cached "..name);clear();return end
          end
        end
      end
    end
  end
  function self.prewarm()
    if not enabled or not resume or prewarmDone or not runtime.equippedFinishes then return end
    if runtime.menuOpen and not runtime.menuOpen() then return end
    local variants, attached = runtime.equippedFinishes()
    if not variants then return end
    prewarmDone = true
    for _,variant in ipairs(variants) do
      if not resolver.geometry(variant) or not resolver.decal_prototypes(variant) then
        resolver.request(variant,true,true)
        log("prewarming equipped finish (weapon attached: "..tostring(attached).."): "..variant)
      end
    end
  end
  local function recover_saved(live,preview)
    if not enabled or not resume or pending then return end
    if runtime.menuOpen and not runtime.menuOpen() then return end
    if active then
      local sys=service()
      if not sys then return end
      if runtime.current(active.id)==active.variant and sys.IsArmed and sys:IsArmed() then
        resume=false;return
      end
      -- A native session can lose its callback while Lua survives a reload.
      clear()
      resume=true
    end
    local candidates={live or false,preview or false}
    for _,w in ipairs(candidates) do
      if w and w:IsAttached() then
        local id=w:GetItemID()
        local variant=runtime.current(id)
        -- A preview copy alone is not sufficient proof of inventory ownership.
        if variant~="" and (not runtime.owns or runtime.owns(id)) then
          self.queue(id,variant,"restore")
          if pending then
            if (not resolver.geometry(variant) or not resolver.decal_prototypes(variant)) and resolver.request then
              resolver.request(variant,true,true)
            end
            log("recovering saved finish "..variant)
            return
          end
        end
      end
    end
  end
  function self.tick(dt)
    if not resume and not pending and not active and next(owned)==nil then return end
    elapsed=elapsed+(dt or 0)
    local fast=(runtime.refreshBridge and runtime.refreshBridge.isFast and runtime.refreshBridge.isFast())
      or (resolver.isBackgroundWorking and resolver.isBackgroundWorking())
      or (pending and pending.origin=="restore" and resolver.geometry(pending.variant)~=nil)
    if elapsed<(fast and .05 or .25) then return end
    elapsed=0
    if runtime.ready and not runtime.ready() then
      if enabled then resume=true end
      if not Game.GetPlayer() then prewarmDone=false end
      return
    end
    if active and runtime.current(active.id)~=active.variant then
      local recover=resume
      clear()
      resume=recover
    end
    if active and enabled then
      local sys=service()
      if sys and not sys:IsArmed() then resume=true end
    end
    local live=drawn()
    local preview=runtime.preview and runtime.preview() or nil
    recover_saved(live,preview)
    if pending then prepare_pending() end
    reconcile(live)
    -- Only exact instance keyed native clones are loaded; preview identity
    -- authorization follows the same combined hash as the armed bridge.
    if preview and (not live or entity_key(preview)~=entity_key(live)) then reconcile(preview) end
  end
  function self.filterSource(w,source)
    local known=ownership(utils.item_instance_key(w:GetItemID()),false)
    if known then
      for name,entry in pairs(source) do
        if known[decal_key(name,entry.hashKey)] then source[name]=nil end
      end
    end
    return source
  end
  self.clear=clear
  return self
end
return Decals

