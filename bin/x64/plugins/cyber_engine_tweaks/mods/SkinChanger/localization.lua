-- ============================================================
-- localization.lua - syncs ui_locale.json / localization/*.json
-- into the reds-side WSSLocalizationService. Self-contained,
-- no dependency on other mod files.
-- ============================================================

local Localization = {}

local synced = false
local syncElapsed = 0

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
  value = string.gsub(value, '\\"', '"')
  value = string.gsub(value, "\\n", "\n")
  value = string.gsub(value, "\\r", "\r")
  value = string.gsub(value, "\\t", "\t")
  value = string.gsub(value, "\1", "\\")
  return value
end

local function parse_ui_locale_json(content)
  local entries = {}
  if not content or content == "" then
    return entries
  end

  for key, value in string.gmatch(content, '"([^"\\]+)"%s*:%s*"(.-)"') do
    entries[key] = unescape_ui_json_string(value)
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

  if normalized == "spanish" or normalized == "latinamericanspanish" or normalized == "mexican" then
    return "es"
  end

  local shortCode = string.match(normalized, "^([a-z][a-z])")
  if shortCode then
    return shortCode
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
    return container:GetService("WSSLocalizationService")
  end)

  if ok and container then
    return container
  end

  ok, container = pcall(function()
    return Game.GetScriptableServiceContainer():GetService(CName.new("WSSLocalizationService"))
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

    local localeCodes = { "en" }
    if effectiveLocale and effectiveLocale ~= "" and effectiveLocale ~= "auto" and effectiveLocale ~= "en" then
      table.insert(localeCodes, effectiveLocale)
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
    return
  end

  syncElapsed = syncElapsed + (deltaTime or 0)
  if syncElapsed >= 1.0 then
    syncElapsed = 0
    Localization.sync()
  end
end

return Localization
