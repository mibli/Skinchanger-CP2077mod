-- IronFixer: stateless component appearance operations. Never changes inventory,
-- item IDs, entity ownership, TweakDB or saved preferences.
local Iron = {}

function Iron.name(value)
  if type(value) == "string" then return value end
  if not value then return "" end
  local ok, name = pcall(function() return value.value end)
  if ok and type(name) == "string" and name ~= "" then return name end
  return tostring(value):match("%[%[%s*(.-)%s*%-%-%]%]") or ""
end

function Iron.hash(value)
  if value == nil then return nil end
  local key = tostring(value):gsub("[Uu][Ll][Ll]$", "")
  if key == "0" or not key:match("^%d+$") then return nil end
  return key
end

function Iron.describe(component)
  local ok, hash, appearance = pcall(function()
    return component.mesh.hash, Iron.name(component.meshAppearance)
  end)
  if not ok or not Iron.hash(hash) or appearance == "" or appearance == "None" then return nil end
  local named, name = pcall(function() return Iron.name(component:GetName()) end)
  return { hash = Iron.hash(hash), name = named and name or "", appearance = appearance }
end

local function matches(rule, d)
  return rule.hash == d.hash and (not rule.name or rule.name == d.name)
end

-- Rules are value-only tables: { hash="decimal uint64", name=optional, appearance="..." }.
-- An absent name is an explicit opt-in to affect every component of that mesh.
local function plan(entity, recipe)
  if not entity or not entity:IsAttached() then return nil, "entity-not-ready" end
  if type(recipe) ~= "table" or #recipe == 0 then return nil, "empty-recipe" end
  for _, r in ipairs(recipe) do
    if type(r.hash) ~= "string" or not Iron.hash(r.hash) or
        type(r.appearance) ~= "string" or r.appearance == "" or r.appearance == "None" or
        (r.name ~= nil and (type(r.name) ~= "string" or r.name == "")) then
      return nil, "invalid-rule"
    end
  end
  local targets = {}
  for _, c in ipairs(entity:GetComponents()) do
    local d = Iron.describe(c)
    if d then
      local desired
      for _, rule in ipairs(recipe) do
        if matches(rule, d) then
          if desired and desired ~= rule.appearance then return nil, "conflicting-rules" end
          desired = rule.appearance
        end
      end
      if desired then targets[#targets+1] = { component=c, descriptor=d, desired=desired } end
    end
  end
  if #targets == 0 then return nil, "no-matching-components" end
  return targets
end

-- Exact per-component capture; no native handles are retained in the recipe.
-- Ambiguous duplicates are rejected, rather than restoring an incorrect look.
function Iron.capture(entity, filter)
  local seen, result = {}, {}
  if not entity or not entity:IsAttached() then return nil, "entity-not-ready" end
  for _, c in ipairs(entity:GetComponents()) do
    local d = Iron.describe(c)
    if d and d.name ~= "" and (not filter or filter(d)) then
      local key = d.hash .. "\t" .. d.name
      if seen[key] and seen[key] ~= d.appearance then return nil, "ambiguous-component" end
      if not seen[key] then result[#result+1] = d; seen[key] = d.appearance end
    end
  end
  if #result == 0 then return nil, "no-matching-components" end
  return result
end

-- Set only existing mesh appearances, never mutate shared mesh/material arrays.
-- force=true is explicitly for refreshing an already selected material bank.
-- Normal repeated reconciliation is a no-op, not a material cache flush.
function Iron.apply(entity, recipe, options)
  options = options or {}
  local targets, reason = plan(entity, recipe)
  local report = { status=reason or "applied", matched=0, changed=0, unchanged=0, failed=0 }
  if not targets then return report end
  report.matched = #targets
  for _, t in ipairs(targets) do
    local same = t.descriptor.appearance == t.desired
    if same and not options.force then
      report.unchanged = report.unchanged + 1
    else
      local ok, result = pcall(function()
        if same then t.component:ResetMaterialCache() end
        return t.component:ChangeAppearance(CName.new(t.desired), options.wait ~= false)
      end)
      if ok and result == true then report.changed = report.changed + 1
      else report.failed = report.failed + 1 end
    end
  end
  if report.failed > 0 then report.status = "change-rejected" end
  return report
end

-- Restore caller-owned value-only snapshots. Refuse to overwrite third-party
-- changes: a component must still show the last requested finish (or baseline).
function Iron.restore(entity, baseline, applied)
  if type(baseline) ~= "table" or type(applied) ~= "table" then
    return {status="missing-snapshot",matched=0,changed=0,failed=0}
  end
  local targets, reason = plan(entity, baseline)
  if not targets then return {status=reason,matched=0,changed=0,failed=0} end
  local safe = {}
  for _, t in ipairs(targets) do
    local d = t.descriptor
    local desired
    for _, r in ipairs(applied) do
      if matches(r, d) then
        if desired and desired ~= r.appearance then return {status="conflicting-rules",matched=0,changed=0,failed=0} end
        desired = r.appearance
      end
    end
    if not desired or (d.appearance ~= desired and d.appearance ~= t.desired) then
      return {status="external-change",matched=0,changed=0,failed=0}
    end
    safe[#safe+1] = {hash=d.hash,name=d.name,appearance=t.desired}
  end
  return Iron.apply(entity,safe)
end

-- Match exact native preview IDs; optionally use the REDscript bridge which
-- normalizes ONLY uniqueCounter and verifies the explicit Preview flag.
-- Candidate enumeration belongs to the caller; ambiguity fails closed.
function Iron.previewSource(ts, actual, candidates, key, normalize)
  if not ts or not actual then return nil end
  local actualKey = key(actual)
  if not actualKey or actualKey == "" then return nil end
  local found, seen = nil, {}
  for _, source in ipairs(candidates or {}) do
    local sourceKey = key(source)
    if sourceKey and sourceKey ~= "" and not seen[sourceKey] then
      seen[sourceKey] = true
      local ok, expected = pcall(function() return ts:CreatePreviewItemID(source) end)
      if ok and expected then
        local match = key(expected) == actualKey
        if not match and normalize then
          local success, result = pcall(normalize, expected, actual)
          match = success and result == true
        end
        if match then
          if found then return nil, "ambiguous-preview" end
          found = source
        end
      end
    end
  end
  return found
end

-- A caller-owned scheduler: bounded retry burst after a lifecycle event and
-- a low-frequency fallback. Signals never touch engine objects.
function Iron.newRefresh(callback, options)
  options = options or {}
  local poll, retry, limit = options.poll or 0.25, options.retry or 0.15, options.attempts or 8
  local remaining, due = 0, poll
  local refresh = {}
  function refresh.signal()
    remaining, due = limit, 0
  end
  function refresh.tick(dt)
    due = due - math.max(0, dt or 0)
    if due > 0 then return false end
    if remaining > 0 then remaining = remaining - 1 end
    due = remaining > 0 and retry or poll
    callback()
    return true
  end
  return refresh
end

return Iron
