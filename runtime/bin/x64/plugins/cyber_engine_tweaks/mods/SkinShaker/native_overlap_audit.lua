-- Developer-only audit. No inventory edits, saved preferences, or map writes.
local Audit = {}
local function read(fn)
  local ok, v = pcall(fn)
  return ok and v ~= nil and tostring(v) or "?"
end
local function signature(entity)
  local seen, rows = {}, {}
  for _, c in ipairs(entity:GetComponents()) do
    local mesh = read(function() return c.mesh.hash end)
    if mesh ~= "?" and mesh ~= "0" and mesh ~= "0ULL" then
      local row = table.concat({
        read(function() return c:GetName() end), mesh,
        read(function() return c:GetClassName() end),
        read(function() return c.meshAppearance end),
        read(function() return c:IsEnabled() end),
        read(function() return c.skinning.bindName end),
        read(function() return c.parentTransform.bindName end),
      }, "\t")
      if not seen[row] then rows[#rows+1], seen[row] = row, true end
    end
  end
  if #rows == 0 then return nil end
  table.sort(rows)
  return table.concat(rows, "\n")
end

local function candidates()
  local out = {}
  for _, v in ipairs(SSRecordNames.ShippedLooks()) do
    local proxy = tostring(v):match("%[%[%s*(.-)%s*%-%-%]%]") or ""
    if proxy:match("^Items%.SCP_Preset_") then
      local donor = TweakDB:GetFlat(proxy..".scpLookFrom")
      if type(donor) == "string" and donor:match("^Items%.Preset_") then
        local id, other = TweakDBID.new(proxy), TweakDBID.new(donor)
        if TweakDB:GetRecord(id) and TweakDB:GetRecord(other) and SSNativeWeapons.IsKnown(other) then
          out[#out+1] = {proxy=proxy, donor=donor, ids={id,other}}
        end
      end
    end
  end
  table.sort(out,function(a,b) return a.proxy < b.proxy end)
  return out
end

function Audit.new(resolver)
  local self = {}
  local rows, pairs, index, stop, side, pending, serial, captures, active = {}, {}, 1, 0, 1, nil, 0, {}, false
  local function status()
    return (active and "Running" or "Idle") .. " | completed=" .. math.max(0,#rows-1)
      .. " | next=" .. index .. "/" .. stop .. " | candidates=" .. #pairs
      .. (resolver.blocked and " | resolver blocked" or "")
  end
  function self.command(action, limit, offset)
    if action == "rows" then return rows end
    if action == "cancel" then active = false; return status() end
    if action ~= "start" then return status() end
    if active or pending and resolver.queued[pending] then return "Audit already running or closing" end
    pairs = candidates()
    index = math.max(1,math.min(#pairs+1,math.floor(tonumber(offset) or 1)))
    stop = math.min(#pairs,index + math.max(1,math.floor(tonumber(limit) or #pairs))-1)
    rows = {"SCP record\tNative donor\tAssembly comparison"}
    side, pending, captures, active = 1, nil, {}, index <= stop
    return status()
  end
  function self.tick()
    if not active then return end
    if resolver.blocked then active = false; return end
    if pending then
      if resolver.queued[pending] then return end
      pending = nil
      if side == 1 then
        side = 2
      else
        local result = "DIFFERENT"
        if not captures[1] or not captures[2] then result = "INCONCLUSIVE"
        elseif captures[1] == captures[2] then result = "MATCH" end
        local pair = pairs[index]
        rows[#rows+1] = table.concat({pair.proxy,pair.donor,result},"\t")
        index, side, captures = index + 1, 1, {}
        if index > stop then active = false; print("[SkinShaker] Overlap audit finished: " .. status()); return end
      end
    end
    local pair = pairs[index]
    local captureSide = side
    serial = serial + 1
    local key = "__ss_overlap_audit_" .. serial
    if resolver.requestInspection(key,pair.ids[side],function(entity)
      captures[captureSide] = signature(entity)
    end) then pending = key end
  end
  return self
end
Audit.signature = signature
return Audit
