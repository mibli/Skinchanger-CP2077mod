-- Explicit, experimental runtime geometry test. Never called by the picker.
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

local function log(s) print("[SkinChangerPlus] Geometry test: "..s) end
function Geometry.new(resolver, runtime, utils)
  local changes, identity = {}, nil
  local function current()
    local player = Game.GetPlayer()
    local w = player and player:GetWeaponRight()
    if not w or not w:IsAttached() then return nil end
    return w, tostring(w:GetEntityID().hash) .. ":" .. utils.item_instance_key(w:GetItemID())
  end
  local function find(w,name,hash)
    local result
    for _, c in ipairs(w:GetComponents()) do
      if resolver.mesh_key(c) == name.."\t"..hash then
        -- A live entity can contain duplicate meshes. Do not select one
        -- arbitrarily; all geometry edits require an unambiguous component.
        if result then return nil end
        result=c
      end
    end
    return result
  end
  local function change(c,entry)
    return c:ChangeResource(entry.hash,true) and c:ChangeAppearance(CName.new(entry.look),true)
  end
  local self={}
  function self.restore()
    local w,id=current()
    if not w or id~=identity then changes={}; identity=nil; log("original assembly no longer drawn; re-equip to restore"); return false end
    local remaining={}
    for _, pair in ipairs(changes) do
      local c=find(w,pair.source.name,pair.target.hashKey)
      local ok,result=false,false
      if c then ok,result=pcall(change,c,pair.source) end
      if not ok or not result then remaining[#remaining+1]=pair; log("restore incomplete: "..pair.source.name) end
    end
    changes=remaining
    if #changes==0 then identity=nil end
    return #changes==0
  end
  function self.test(apply)
    local w,id=current()
    if not w then log("draw the intended weapon"); return false end
    if #changes>0 then log("restore previous test first"); return false end
    local variant=runtime.current(w:GetItemID())
    local target=resolver.geometry(variant)
    if not target then log("select and resolve the target finish first"); return false end
    local source=resolver.geometry_snapshot(w)
    local plan,unusedSource,unusedTarget=Geometry.plan(source,target)
    for _, pair in ipairs(plan) do log(pair.source.name.." -> "..pair.target.name) end
    for name in pairs(unusedSource) do log("unmatched source: "..name) end
    for name in pairs(unusedTarget) do log("unmatched target: "..name) end
    if not apply then log("dry run; "..#plan.." candidate replacements"); return #plan end
    identity=id
    for _, pair in ipairs(plan) do
      local c=find(w,pair.source.name,pair.source.hashKey)
      if c then
        local ok,result=pcall(change,c,pair.target)
        if ok and result then
          changes[#changes+1]=pair
          log("changed "..pair.source.name)
        else
          local restored,success=pcall(change,c,pair.source)
          if not restored or not success then log("rollback incomplete; re-equip the weapon"); changes[#changes+1]=pair end
          log("resource or appearance refused: "..pair.source.name)
        end
      else log("skipped ambiguous or missing source: "..pair.source.name) end
    end
    return #changes
  end
  return self
end
return Geometry
