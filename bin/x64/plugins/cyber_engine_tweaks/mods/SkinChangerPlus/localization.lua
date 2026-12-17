-- ============================================================
-- localization.lua - syncs ui_locale.json / localization/*.json
-- into the reds-side SCPLocalizationService. Self-contained,
-- no dependency on other mod files.
-- ============================================================

local Localization = {}

local synced = false
local syncElapsed = 0
local syncedLocale = nil   -- the language whose files are loaded (what sync() used)
local watchElapsed = 0

local function get_mod_directory()
  local ok, info = pcall(function()
    return debug.getinfo(1, "S")
  end)

  if not ok or not info or type(info.source) ~= "string" or info.source == "" then
    return nil
  end

  local source = info.source
  if source:sub(1, 1) == "@" then
    source = source:sub(2)
  end

  return source:match("^(.*)[/\\][^/\\]+$")
end

local function join_windows_path(basePath, childPath)
  if not basePath or basePath == "" then
    return childPath
  end

  if basePath:sub(-1) == "\\" or basePath:sub(-1) == "/" then
    return basePath .. childPath
  end

  return basePath .. "\\" .. childPath
end

local MOD_DIRECTORY = get_mod_directory()
local UI_LOCALE_CONFIG_PATH = join_windows_path(MOD_DIRECTORY, "ui_locale.json")
local UI_LOCALIZATION_DIRECTORY = join_windows_path(MOD_DIRECTORY, "localization")

local function trim_ui_text(text)
  if not text then
    return ""
  end

  text = string.gsub(text, "^%s+", "")
  text = string.gsub(text, "%s+$", "")
  return text
end

local function read_ui_text_file(path)
  local file = nil
  local ok, result = pcall(function()
    return io.open(path, "r")
  end)

  if ok and result then
    file = result
  end

  if not file then
    return nil
  end

  local readOk, content = pcall(function()
    return file:read("*a")
  end)

  file:close()
  if not readOk then
    return nil
  end

  return content
end

local function unescape_ui_json_string(value)
  if not value then
    return ""
  end

  value = string.gsub(value, "\\\\", "\1")
  -- 中-style escapes, which JSON tools write for Chinese and other non-Latin text by default.
  -- Pairs (😀) are joined first; LuaJIT has no utf8 library, so the bytes are built by hand.
  local function utf8_char(cp)
    if cp < 0x80 then
      return string.char(cp)
    elseif cp < 0x800 then
      return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40)
    elseif cp < 0x10000 then
      return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
    end
    return string.char(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40,
      0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
  end
  value = string.gsub(value, "\\u([dD][89abAB]%x%x)\\u([dD][c-fC-F]%x%x)", function(hi, lo)
    return utf8_char(0x10000 + (tonumber(hi, 16) - 0xD800) * 0x400 + (tonumber(lo, 16) - 0xDC00))
  end)
  value = string.gsub(value, "\\u(%x%x%x%x)", function(hex)
    return utf8_char(tonumber(hex, 16))
  end)
  value = string.gsub(value, '\\"', '"')
  value = string.gsub(value, "\\n", "\n")
  value = string.gsub(value, "\\r", "\r")
  value = string.gsub(value, "\\t", "\t")
  value = string.gsub(value, "\1", "\\")
  return value
end

-- Reads the next JSON string starting at the opening quote at position i. Returns its raw (still escaped)
-- text and the position after the closing quote. A translation may contain \" - the old one-line pattern
-- stopped at the first quote mark and cut such a line short.
local function read_json_string(content, i)
  local j = i + 1
  local len = #content
  while j <= len do
    local c = content:sub(j, j)
    if c == "\\" then
      j = j + 2
    elseif c == '"' then
      return content:sub(i + 1, j - 1), j + 1
    else
      j = j + 1
    end
  end
  return nil, len + 1
end

local function parse_ui_locale_json(content)
  local entries = {}
  if not content or content == "" then
    return entries
  end

  -- a UTF-8 byte order mark (Notepad adds one) would otherwise hide the first key
  if content:sub(1, 3) == "\239\187\191" then
    content = content:sub(4)
  end

  local i = 1
  local len = #content
  while i <= len do
    local q = string.find(content, '"', i, true)
    if not q then
      break
    end
    local key, after = read_json_string(content, q)
    if not key then
      break
    end
    local colon = string.match(content, "^%s*:%s*()", after)
    if colon and content:sub(colon, colon) == '"' then
      local value, nextPos = read_json_string(content, colon)
      if not value then
        break
      end
      entries[unescape_ui_json_string(key)] = unescape_ui_json_string(value)
      i = nextPos
    else
      i = after
    end
  end

  return entries
end

local function normalize_ui_locale_code(rawLocale)
  local normalized = string.lower(trim_ui_text(rawLocale))
  normalized = string.gsub(normalized, "_", "-")
  normalized = string.gsub(normalized, "%s+", "")

  if normalized == "" or normalized == "auto" then
    return "auto"
  end

  if normalized == "english" then
    return "en"
  end

  -- The game's own codes are kept whole ("zh-cn", "zh-tw", "pt-br") so Simplified and Traditional Chinese
  -- stay apart; sync() also loads the two-letter file ("zh.json") underneath as a fallback.
  if string.match(normalized, "^[a-z][a-z]") then
    return normalized
  end

  return "auto"
end

local function read_ui_locale_override()
  local content = read_ui_text_file(UI_LOCALE_CONFIG_PATH)
  if not content or content == "" then
    return "auto"
  end

  local entries = parse_ui_locale_json(content)
  return normalize_ui_locale_code(entries.language)
end

local function load_ui_locale_entries(localeCode)
  local localePath = join_windows_path(UI_LOCALIZATION_DIRECTORY, localeCode .. ".json")
  local content = read_ui_text_file(localePath)
  if not content or content == "" then
    return {}
  end

  return parse_ui_locale_json(content)
end

local function get_ui_localization_service()
  local ok, container = pcall(function()
    return Game.GetScriptableServiceContainer()
  end)

  if not ok or not container then
    return nil
  end

  ok, container = pcall(function()
    return container:GetService("SCPLocalizationService")
  end)

  if ok and container then
    return container
  end

  ok, container = pcall(function()
    return Game.GetScriptableServiceContainer():GetService(CName.new("SCPLocalizationService"))
  end)

  if ok and container then
    return container
  end

  return nil
end

-- Runs the actual sync. Returns true/false. Also used internally
-- by tick() for the retry-until-service-is-ready loop.
function Localization.sync()
  local service = get_ui_localization_service()
  if not service then
    return false
  end

  local overrideLocale = read_ui_locale_override()

  local ok = pcall(function()
    service:Reset()
    service:SetOverrideLocale(overrideLocale)

    local effectiveLocale = overrideLocale
    if effectiveLocale == "auto" then
      effectiveLocale = service:GetResolvedLocaleForSync()
    end
    syncedLocale = effectiveLocale
    if Localization.logger then Localization.logger.trace("lifecycle","text language: "..tostring(effectiveLocale)) else print("[SkinChangerPlus] text language: " .. tostring(effectiveLocale)) end

    -- English always; then the two-letter file and the exact one, if the player's language has them
    -- ("zh.json" and "zh-cn.json"). The service looks up the exact code first, then the two letters.
    local localeCodes = { "en" }
    if effectiveLocale and effectiveLocale ~= "" and effectiveLocale ~= "auto" then
      local short = string.sub(effectiveLocale, 1, 2)
      if short ~= "en" then
        table.insert(localeCodes, short)
      end
      if effectiveLocale ~= short then
        table.insert(localeCodes, effectiveLocale)
      end
    end

    for _, localeCode in ipairs(localeCodes) do
      local entries = load_ui_locale_entries(localeCode)
      for key, value in pairs(entries) do
        service:SetEntry(localeCode, key, value)
      end
    end
  end)

  if ok then
    synced = true
    syncElapsed = 0
    return true
  end

  return false
end

-- Marks localization as not-yet-synced (call once on mod init /
-- before the first sync attempt of a session).
function Localization.reset_sync_state()
  synced = false
  syncElapsed = 0
end

-- Call every onUpdate tick. Retries Localization.sync() once per
-- second until it succeeds (the reds service may not exist yet
-- on the first few frames after a session/session-reload starts).
function Localization.tick(deltaTime)
  if synced then
    -- The player can change the game's on-screen text language while playing (and at start-up the game may
    -- not report it yet): every 2 s, if the language the game reports is not the one loaded, load again.
    -- Before this the files were read once at start-up, so a switch to German showed English (Gary, 3 Oct).
    watchElapsed = watchElapsed + (deltaTime or 0)
    if watchElapsed >= 2.0 then
      watchElapsed = 0
      local service = get_ui_localization_service()
      if service then
        local ok, current = pcall(function()
          return service:GetResolvedLocaleForSync()
        end)
        if ok and current and current ~= "" and current ~= syncedLocale then
          Localization.sync()
        end
      end
    end
    return
  end

  syncElapsed = syncElapsed + (deltaTime or 0)
  if syncElapsed >= 1.0 then
    syncElapsed = 0
    Localization.sync()
  end
end

return Localization
