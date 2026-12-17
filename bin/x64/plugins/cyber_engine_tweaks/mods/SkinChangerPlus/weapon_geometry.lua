-- Experimental geometry planner and opt-in per-assembly reconciliation.
-- No item records, inventory data, or global resources are modified.
local Geometry = {}
local function prefix(name)
  -- A convention shared by many meshes; not a model/family lookup table.
  return name:match("^(.+__)")
end
local function role(name) return name:lower():find("decal", 1, true) and "decal" or "mesh" end
local function common(a, b)
  local n = 0
  while n < #a and n < #b and a:sub(n+1,n+1) == b:sub(n+1,n+1) do n = n+1 end
  return n
end
function Geometry.plan(source, target)
  local a, b, pairs_ = {}, {}, {}
  for name, value in pairs(source) do a[name] = value end
  for name, value in pairs(target) do b[name] = value end
  local function take(s, t)
    a[s.name], b[t.name] = nil, nil
    if s.hashKey ~= t.hashKey then pairs_[#pairs_+1] = {source=s,target=t} end
  end
  -- Same name is a direct identity match. Unchanged resource is not a swap.
  for name, s in pairs(source) do if b[name] then take(s,b[name]) end end
  -- First pair mutually unique strongest name stems, within a common asset
  -- namespace and decal/mesh role. Never pair an ambiguous tie.
  local function best(entry, candidates)
    local p, winner, score, tied = prefix(entry.name), nil, 0, false
    if not p then return nil end
    for _, candidate in pairs(candidates) do
      if prefix(candidate.name) == p and role(candidate.name) == role(entry.name) then
        local n = common(entry.name, candidate.name)
        if n > #p + 3 then
          if n > score then winner, score, tied = candidate, n, false
          elseif n == score then tied = true end
        end
      end
    end
    return not tied and winner or nil
  end
  local changed = true
  while changed do
    changed = false
    for _, s in pairs(a) do
      local t = best(s,b)
      if t and best(t,a) == s then take(s,t); changed = true; break end
    end
  end
  -- A remaining one-to-one role in the same asset namespace is a candidate.
  -- This is only an opt-in experiment: binding differences may still matter.
  for _, s in pairs(a) do
    local p, countA, countB, t = prefix(s.name), 0, 0, nil
    if p then
      for _, other in pairs(a) do if prefix(other.name)==p and role(other.name)==role(s.name) then countA=countA+1 end end
      for _, other in pairs(b) do if prefix(other.name)==p and role(other.name)==role(s.name) then countB=countB+1; t=other end end
      if countA==1 and countB==1 then take(s,t) end
    end
  end
  table.sort(pairs_, function(x,y) return x.source.name<y.source.name end)
  return pairs_, a, b
end

function Geometry.new(resolver, runtime, utils, logger)
  local function log(s, warning)
    if logger then
      if warning then logger.warn("geometry",s) else logger.trace("geometry",s) end
    else print("[SkinChangerPlus] Geometry: "..s) end
  end
  -- Session-only, scalar descriptions; never retain an entity or component.
  local states, count, enabled, sequence = {}, 0, false, 0
  local LIMIT = 64
  local function identity(w)
    if not w or not w:IsAttached() then return nil end
    local item = utils.item_instance_key(w:GetItemID())
    local entity = tostring(w:GetEntityID().hash):gsub("[Uu][Ll][Ll]$", "")
    if item == "" or entity == "0" then return nil end
    return entity..":"..item
  end
  local function current()
    local player = Game.GetPlayer()
    return player and player:GetWeaponRight()
  end
  local function find(w,name,hash)
    local result
    for _, c in ipairs(w:GetComponents()) do
      if resolver.mesh_key(c) == name.."\t"..hash then
        if result then return nil end
        result=c
      end
    end
    return result
  end
  local function change(c,entry)
    return c:ChangeResource(entry.hash,true) and c:ChangeAppearance(CName.new(entry.look),true)
  end
  local function drop(id) if states[id] then states[id]=nil; count=count-1 end end
  local function get(id)
    sequence=sequence+1
    local state=states[id]
    if not state then
      if count>=LIMIT then
        local oldest, age
        for key, entry in pairs(states) do
          if #entry.changes==0 and (not age or entry.used<age) then oldest,age=key,entry.used end
        end
        if oldest then drop(oldest) end
      end
      if count>=LIMIT then return nil end
      state={changes={}}
      states[id]=state; count=count+1
    end
    state.used=sequence
    return state
  end
  local function restore(w,state)
    local remaining={}
    for _, pair in ipairs(state.changes) do
      local c=find(w,pair.source.name,pair.target.hashKey)
      local ok,result=false,false
      if c then ok,result=pcall(change,c,pair.source)
      elseif find(w,pair.source.name,pair.source.hashKey) then ok,result=true,true end
      if not ok or not result then
        remaining[#remaining+1]=pair
        if not pair.reported then log("restore pending: "..pair.source.name); pair.reported=true end
      end
    end
    state.changes=remaining
    return #remaining==0
  end
  local function execute(w,state,plan)
    local n=0
    for _, pair in ipairs(plan) do
      local c=find(w,pair.source.name,pair.source.hashKey)
      if c then
        local ok,result=pcall(change,c,pair.target)
        if ok and result then
          state.changes[#state.changes+1]=pair
          n=n+1
          log("changed "..pair.source.name.." -> "..pair.target.name)
        else
          local restored,success=pcall(change,c,pair.source)
          if not restored or not success then log("rollback incomplete; re-equip the weapon",true); state.changes[#state.changes+1]=pair end
          log("resource or appearance refused: "..pair.source.name)
        end
      else log("skipped ambiguous or missing source: "..pair.source.name) end
    end
    return n
  end
  local function snapshot(w)
    local source=resolver.geometry_snapshot(w)
    -- Injected decals belong to the separate visibility reconciler; never
    -- let a cached extra decal become the source of a geometry replacement.
    if runtime.decals and runtime.decals.filterSource then
      return runtime.decals.filterSource(w,source)
    end
    return source
  end
  local function signature(source)
    local names={}
    for name,value in pairs(source) do names[#names+1]=name.."\t"..value.hashKey end
    table.sort(names)
    return table.concat(names,"\n")
  end
  local self={}
  function self.reset_session() states,count,sequence={},0,0 end
  function self.enable(value) enabled=value==true; return enabled end
  function self.hasWork() return enabled or count>0 end
  function self.isEnabled() return enabled end
  function self.restore()
    -- Explicit restore also opts out so the poller cannot reapply the test.
    enabled=false
    local w=current()
    local id=identity(w)
    if not id then return false end
    local state=states[id]
    if not state then return true end
    if restore(w,state) then drop(id); return true end
    return false
  end
  function self.reconcile(w,variant)
    local id=identity(w)
    if not id then return end
    local state=states[id]
    local target=enabled and variant and variant~="" and resolver.geometry(variant) or nil
    if state and state.manual and not enabled then return end
    if not target then
      if state and restore(w,state) then drop(id) end
      return
    end
    state=get(id)
    if not state then return end
    if state.variant~=variant or state.manual then
      if not restore(w,state) then return end
      state.variant, state.manual, state.signature, state.previous, state.done = variant,false,nil,nil,false
    end
    local source=snapshot(w)
    local sig=signature(source)
    if sig=="" then return end
    -- Wait for two matching assemblies; native weapon parts arrive in stages.
    if state.previous~=sig then state.previous=sig; return end
    if state.done and state.signature==sig then return end
    -- An assembly can be rebuilt in-place. If its known changed slots are
    -- already back to original, restore treats those as complete.
    if #state.changes>0 then
      if not restore(w,state) then return end
      source=snapshot(w)
    end
    local plan,_,unmatched=Geometry.plan(source,target)
    execute(w,state,plan)
    if not logger or logger.isEnabled("geometry") then
      local actual=resolver.geometry_snapshot(w)
      for name,entry in pairs(unmatched) do
        if actual[name] and actual[name].hashKey==entry.hashKey then
          log("target already present (excluded from replacements): "..name)
        else log("target not paired for replacement; may need assembly addition: "..name) end
      end
    end
    -- Save the post-change signature to avoid repeatedly swapping geometry.
    state.signature=signature(snapshot(w))
    state.previous=state.signature
    state.done=true
  end
  function self.test(apply)
    local w=current()
    local id=identity(w)
    if not id then log("draw the intended weapon"); return false end
    local existing=states[id]
    if existing and #existing.changes>0 then log("restore previous test first"); return false end
    local variant=runtime.current(w:GetItemID())
    local target=resolver.geometry(variant)
    if not target then log("select and resolve the target finish first"); return false end
    local plan,unusedSource,unusedTarget=Geometry.plan(snapshot(w),target)
    for _, pair in ipairs(plan) do log(pair.source.name.." -> "..pair.target.name) end
    for name in pairs(unusedSource) do log("unmatched source: "..name) end
    for name in pairs(unusedTarget) do log("unmatched target: "..name) end
    if not apply then log("dry run; "..#plan.." candidate replacements"); return #plan end
    local state=get(id)
    if not state then return false end
    state.manual=true
    return execute(w,state,plan)
  end
  return self
end
return Geometry
