-- ============================================================
-- Weapon look diagnostic (1.7.8.1-test2 / gold-test4, 15 Nov 2026)
--
-- Why: a look we add (Hypercritical Red, gold Overture) vanished in V's hand
-- with a scope attached. This prints what the game really built, so a test
-- gives hard evidence instead of a guess. Read-only: changes nothing.
--
-- CET console, gun drawn:   GetMod("SkinChangerPlus").diag("no scope")
--                           (attach a scope, draw the gun again)
--                           GetMod("SkinChangerPlus").diag("scope")
-- Output: the CET console AND bin\x64\plugins\cyber_engine_tweaks\mods\
-- SkinChangerPlus\scp-diag.txt (appended, one block per call).
-- ============================================================

local Diag = {}
local function manual(message)
  if Diag.logger then Diag.logger.manual("diagnostic",message) else print(message) end
end

local function s(v)
  if v == nil then return "nil" end
  local ok, r = pcall(function()
    if type(v) == "userdata" or type(v) == "table" then
      local okN, n = pcall(function() return NameToString(v) end)
      if okN and n and n ~= "" and n ~= "None" then return n end
      local okH, h = pcall(function() return v.hash end)
      if okH and h ~= nil then return "hash:" .. tostring(h) end
    end
    return tostring(v)
  end)
  return ok and tostring(r) or "?"
end

local function try(f)
  local ok, r = pcall(f)
  if ok then return r end
  return "(n/a)"
end

function Diag.run(label)
  local lines = {}
  local function out(t) lines[#lines + 1] = t; manual("[SCP diag] " .. t) end
  out("===== " .. tostring(label or "") .. "  " .. os.date("%Y-%m-%d %H:%M:%S") .. " =====")
  local player = Game.GetPlayer()
  local ts = Game.GetTransactionSystem()
  if not player or not ts then out("no player / transaction system") return end
  local slots = { "AttachmentSlots.WeaponRight", "AttachmentSlots.WeaponLeft" }
  local found = false
  for _, slotName in ipairs(slots) do
    local w = try(function() return ts:GetItemInSlot(player, TweakDBID.new(slotName)) end)
    if w and w ~= "(n/a)" then
      found = true
      local id = try(function() return w:GetItemID() end)
      out("slot " .. slotName)
      out("  record      " .. s(try(function() return TDBID.ToStringDEBUG(id.id) end)))
      out("  entity look " .. s(try(function() return w:GetCurrentAppearanceName() end)))
      out("  item look   " .. s(try(function() return ts:GetItemAppearance(player, id) end)))
      out("  record appearanceName " .. s(try(function() return TweakDB:GetFlat(TDBID.ToStringDEBUG(id.id) .. ".appearanceName") end)))
      out("  record appearanceResourceName " .. s(try(function() return TweakDB:GetFlat(TDBID.ToStringDEBUG(id.id) .. ".appearanceResourceName") end)))
      out("  template    " .. s(try(function() return w:GetTemplatePath() end)))
      local data = try(function() return ts:GetItemData(player, id) end)
      local used = try(function() return data:GetUsedSlotsOnItem() end)
      if type(used) == "table" then
        for _, sl in ipairs(used) do
          local part = try(function() return data:GetItemPart(sl) end)
          local pid = try(function() return InnerItemData.GetItemID(part) end)
          out("  part " .. s(try(function() return TDBID.ToStringDEBUG(sl) end)) .. " = " .. s(try(function() return TDBID.ToStringDEBUG(pid.id) end)))
        end
      end
      local comps = try(function() return w:GetComponents() end)
      if type(comps) ~= "table" then
        out("  components: (Codeware GetComponents not available)")
      else
        out("  components: " .. #comps)
        for _, c in ipairs(comps) do
          local cls = s(try(function() return c:GetClassName() end))
          local line = "   - " .. s(try(function() return c:GetName() end)) .. " [" .. cls .. "]"
          line = line .. " enabled=" .. s(try(function() return c:IsEnabled() end))
          local mapp = try(function() return c.meshAppearance end)
          if mapp ~= "(n/a)" and mapp ~= nil then
            line = line .. " meshApp=" .. s(mapp)
            line = line .. " mesh=" .. s(try(function() return c.mesh end))
            line = line .. " chunkMask=" .. s(try(function() return c.chunkMask end))
            line = line .. " visible=" .. s(try(function() return c:IsVisible() end))
          end
          out(line)
        end
      end
    end
  end
  if not found then out("no weapon in hand (draw the gun first)") end
  local f = io.open("scp-diag.txt", "a")
  if f then
    f:write(table.concat(lines, "\n") .. "\n\n")
    f:close()
    manual("[SCP diag] written to scp-diag.txt")
  end
end

return Diag
