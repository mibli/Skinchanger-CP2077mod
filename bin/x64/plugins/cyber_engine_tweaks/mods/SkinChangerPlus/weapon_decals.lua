-- Opt-in, one drawn item at a time. No weapon/skin-specific overrides.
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
  local active, enabled, elapsed = nil, false, 0
  -- Clearing cannot remove a component from an already assembled entity.
  -- Retain scalar ownership for cached entities so the same decal is reusable.
  local owned, clock = {}, 0
  local function entity_key(w)
    return tostring(w:GetEntityID().hash)..":"..utils.item_instance_key(w:GetItemID())
  end
  local function ownership(w,create)
    local key=entity_key(w)
    local state=owned[key]
    if not state and create then
      local count,oldest,age=0,nil,nil
      for k,v in pairs(owned) do
        count=count+1
        if not age or v.used<age then oldest,age=k,v.used end
      end
      if count>=64 and oldest then owned[oldest]=nil end
      state={entries={}}
      owned[key]=state
    end
    if state then clock=clock+1;state.used=clock;return state.entries end
    return nil
  end
  local function service()
    return Game.GetScriptableServiceContainer():GetService(CName.new("SCPWeaponDecalAssembler"))
  end
  local function drawn()
    local player=Game.GetPlayer()
    return player and player:GetWeaponRight()
  end
  local function clear()
    local sys=service()
    if sys then sys:Clear() end
    if active then
      local w=drawn()
      -- Mark any cached copies of this item's decals as no longer wanted.
      for _,state in pairs(owned) do
        for _,entry in pairs(state.entries) do
          if entry.item==active.key then entry.wanted=false end
        end
      end
      if w and utils.item_instance_key(w:GetItemID())==active.key then
        local entries=ownership(w,false) or {}
        for _,c in ipairs(w:GetComponents()) do
          local entry=entries[name_of(c)]
          if entry and not entry.wanted and hash_of(c)==entry.hashKey then
            if pcall(function() c:Toggle(false) end) then entry.shown=false end
          end
        end
      end
      log("disarmed; re-equip to restore the original assembly")
    end
    active=nil
  end
  local self={}
  function self.enable(value)
    enabled=value==true
    resolver.enable_decal_capture(enabled)
    if not enabled then clear() end
    return enabled
  end
  function self.test(apply)
    if not enabled then log("enable decal capture before selecting the finish"); return false end
    local w=drawn()
    if not w or not w:IsAttached() then log("draw the intended weapon"); return false end
    local id=w:GetItemID()
    local variant=runtime.current(id)
    local target=resolver.geometry(variant)
    local prototypes=resolver.decal_prototypes(variant)
    if not target or not prototypes then
      resolver.request(variant,true)
      log("resolve the selected finish in the weapon modification screen first"); return false
    end
    local source={}
    for name,entry in pairs(resolver.geometry_snapshot(w)) do source[name]=entry end
    local known=ownership(w,false) or {}
    -- An injected clone can stay in a cached entity after Clear hid it.
    -- Do not mistake it for a naturally present source decal.
    local cached={}
    for name,entry in pairs(known) do
      if source[name] and source[name].hashKey==entry.hashKey then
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
    if active then log("clear the previous decal test and re-equip first"); return false end
    local sys=service()
    if not sys or not sys:Arm(id,TweakDBID.new(variant)) then log("assembly bridge refused item"); return false end
    for _,entry in ipairs(plan) do
      if not sys:AddPrototype(prototypes[entry.name]) then sys:Clear();log("prototype refused: "..entry.name);return false end
    end
    local expected={}
    for _,entry in ipairs(plan) do expected[entry.name]=entry end
    active={id=id,key=utils.item_instance_key(id),variant=variant,expected=expected,loaded={}}
    log("armed "..#plan.." decal(s); cached components can be re-enabled immediately")
    return #plan
  end
  function self.tick(dt)
    if not active and next(owned)==nil then return end
    elapsed=elapsed+(dt or 0)
    if elapsed<0.25 then return end
    elapsed=0
    if active and runtime.current(active.id)~=active.variant then clear() end
    local w=drawn()
    if not w or not w:IsAttached() then return end
    local known=ownership(w,false) or {}
    -- A cleared weapon may have been holstered; hide its clones when it is
    -- next drawn, but never touch a native decal we did not load.
    for _,c in ipairs(w:GetComponents()) do
      local entry=known[name_of(c)]
      if entry and not entry.wanted and entry.shown~=false and hash_of(c)==entry.hashKey then
        if pcall(function() c:Toggle(false) end) then entry.shown=false end
      end
    end
    if not active or utils.item_instance_key(w:GetItemID())~=active.key then return end
    local entity=tostring(w:GetEntityID().hash)
    local components=w:GetComponents()
    local sig=entity..":"..#components
    if active.entity~=entity then active.entity=entity; active.loaded={} end
    if active.sig~=sig then active.sig=sig; return end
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
          local entries=ownership(w,true)
          entries[name]={hashKey=entry.hashKey,item=active.key,wanted=true,shown=true}
          active.loaded[name]=entry
          c:Toggle(true)
          if tostring(c.meshAppearance):find("[[ "..entry.look.." --]]",1,true) or c.meshAppearance==entry.look then return true end
          return c:ChangeAppearance(CName.new(entry.look),true)
        end)
        if ok and result then
          active.loaded[name]=entry
          log("loaded "..name)
        else log("resource load failed: "..name); clear(); return end
      elseif #list==1 and hash_of(list[1])==entry.hashKey then
        local cached=known[name]
        if cached and cached.hashKey==entry.hashKey and not cached.wanted then
          local ok=pcall(function()
            local c=list[1]
            if not (tostring(c.meshAppearance):find("[[ "..entry.look.." --]]",1,true) or c.meshAppearance==entry.look) then
              if not c:ChangeAppearance(CName.new(entry.look),true) then error("appearance refused") end
            end
            c:Toggle(true)
          end)
          if ok then
            cached.wanted=true;cached.shown=true
            active.loaded[name]=entry
            log("re-enabled cached "..name)
          else log("could not restore cached "..name);clear();return end
        end
      end
    end
  end
  self.clear=clear
  return self
end
return Decals
