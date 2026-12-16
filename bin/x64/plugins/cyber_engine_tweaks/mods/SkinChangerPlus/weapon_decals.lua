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
      if w and utils.item_instance_key(w:GetItemID())==active.key then
        for _,c in ipairs(w:GetComponents()) do
          local entry=active.loaded[name_of(c)]
          if entry and hash_of(c)==entry.hashKey then pcall(function() c:Toggle(false) end) end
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
    local plan=Decals.plan(resolver.geometry_snapshot(w),target,prototypes,geometry)
    for _,entry in ipairs(plan) do log("missing "..entry.name.." | "..entry.hashKey.." | "..entry.look) end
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
    log("armed "..#plan.." missing decal(s); holster and redraw or unequip/re-equip")
    return #plan
  end
  function self.tick(dt)
    if not active then return end
    elapsed=elapsed+(dt or 0)
    if elapsed<0.25 then return end
    elapsed=0
    if runtime.current(active.id)~=active.variant then clear();return end
    local w=drawn()
    if not w or not w:IsAttached() or utils.item_instance_key(w:GetItemID())~=active.key then return end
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
          active.loaded[name]=entry
          if tostring(c.meshAppearance):find("[[ "..entry.look.." --]]",1,true) or c.meshAppearance==entry.look then return true end
          return c:ChangeAppearance(CName.new(entry.look),true)
        end)
        if ok and result then
          active.loaded[name]=entry
          log("loaded "..name)
        else log("resource load failed: "..name); clear(); return end
      end
    end
  end
  self.clear=clear
  return self
end
return Decals
