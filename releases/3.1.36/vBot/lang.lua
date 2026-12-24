-- Language / Idioma (2026-12-21).
--
-- The bot is written in Spanish; with English selected (the default) every text the bot shows
-- goes through a dictionary (vBot/lang/*.lua): window styles (.otui) when imported, setText /
-- setTooltip from code, warn() and the bot console. A text missing from the dictionary stays as
-- it is. getText() gives back the original Spanish text, so module logic that reads a label or
-- a button keeps working. The choice is shared by every character: <bot>/language.cfg ("en" or
-- "es"); it applies on the next reload.
RinoLang = RinoLang or {}
local L = RinoLang
local root = g_ui.getRootWidget()
local folder = "/bot/" .. modules.game_bot.contentsPanel.config:getCurrentOption().text
local FILE = folder .. "/language.cfg"

local function readCode()
  local ok, text = pcall(function()
    if g_resources.fileExists(FILE) then return g_resources.readFileContents(FILE) end
  end)
  text = ok and type(text) == "string" and text:lower():match("%a%a") or nil
  return text == "es" and "es" or "en"
end
L.code = readCode()
L.FILE = FILE

function L.set(code)
  code = code == "es" and "es" or "en"
  pcall(g_resources.writeFileContents, FILE, code)
  return code
end

-- ---------------------------------------------------------------------------
-- dictionary
-- ---------------------------------------------------------------------------
local exact, byPrefix, cache, cacheSize = {}, {}, {}, 0
local PREFIX = 4

local function escape(s) return (s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")) end
local function compile(source)
  local parts, n = {"^"}, 0
  local last = 1
  for start, kind, stop in source:gmatch("()%%([sd])()") do
    parts[#parts + 1] = escape(source:sub(last, start - 1))
    parts[#parts + 1] = kind == "d" and "(%-?[%d%.,]+)" or "(.-)"
    last, n = stop, n + 1
  end
  parts[#parts + 1] = escape(source:sub(last)) .. "$"
  return table.concat(parts), n
end
local function prefixOf(source)
  local literal = source:match("^(.-)%%[sd]") or source
  return literal:sub(1, PREFIX)
end

-- entries: {exact = {[es] = en, ...}, templates = {{"Grabando %s", "Recording %s"}, ...}}
function L.add(entries)
  if type(entries) ~= "table" then return end
  for es, en in pairs(entries.exact or {}) do
    if type(es) == "string" and type(en) == "string" and es ~= "" then exact[es] = en end
  end
  for _, t in ipairs(entries.templates or {}) do
    local es, en = t[1], t[2]
    if type(es) == "string" and type(en) == "string" and es:find("%%[sd]") then
      local pattern, count = compile(es)
      local p = prefixOf(es)
      -- the longest fixed piece must be in the text: a plain find rejects almost everything fast
      local need = ""
      for piece in (es .. "%s"):gmatch("(.-)%%[sd]") do if #piece > #need then need = piece end end
      byPrefix[p] = byPrefix[p] or {}
      table.insert(byPrefix[p], {pattern = pattern, out = en, count = count, need = need})
    elseif type(es) == "string" and type(en) == "string" then
      exact[es] = en
    end
  end
  cache, cacheSize = {}, 0
end

local function fill(out, captures)
  local i = 0
  return (out:gsub("%%[sd]", function()
    i = i + 1
    local v = captures[i]
    return v ~= nil and tostring(v) or ""
  end))
end

local function tryTemplates(s, list)
  if not list then return nil end
  for _, t in ipairs(list) do
    local captures = (t.need == "" or s:find(t.need, 1, true)) and {s:match(t.pattern)} or {}
    if captures[1] ~= nil or (t.count == 0 and s:match(t.pattern)) then
      for i, v in ipairs(captures) do captures[i] = exact[v] or v end -- "Druid" stays, "activo" translates
      return fill(t.out, captures)
    end
  end
end

local function translateOne(s)
  local hit = exact[s]
  if hit then return hit end
  local lead, body, trail = s:match("^(%s*)(.-)(%s*)$")
  if body ~= s then
    hit = exact[body]
    if hit then return lead .. hit .. trail end
  end
  return tryTemplates(s, byPrefix[s:sub(1, PREFIX)]) or tryTemplates(s, byPrefix[""])
end

function L.tr(s)
  if L.code ~= "en" or type(s) ~= "string" or s == "" or not s:find("%a") then return s end
  local c = cache[s]
  if c then return c end
  local out = translateOne(s)
  if not out and s:find("\n", 1, true) then
    local changed, lines = false, {}
    for line in (s .. "\n"):gmatch("(.-)\n") do
      local t = line ~= "" and translateOne(line) or nil
      if t then changed = true end
      lines[#lines + 1] = t or line
    end
    if changed then out = table.concat(lines, "\n") end
  end
  out = out or s
  if cacheSize > 6000 then cache, cacheSize = {}, 0 end
  cache[s], cacheSize = out, cacheSize + 1
  return out
end
local tr = L.tr

-- Styles: text/tooltip/title/placeholder lines, plain or !text: tr('...').
function L.translateStyle(source)
  if L.code ~= "en" or type(source) ~= "string" then return source end
  return (source:gsub("([^\n]*)", function(line)
    local indent, bang, field, value = line:match("^(%s*)(!?)([%a%-]+)%s*:%s*(.-)%s*$")
    if not field or (field ~= "text" and field ~= "tooltip" and field ~= "title" and field ~= "placeholder") then return line end
    if bang == "!" then
      local q, inner = value:match("^tr%((['\"])(.*)%1%)$")
      if not inner then return line end
      local t = tr(inner)
      if t == inner then return line end
      return indent .. "!" .. field .. ": tr(" .. q .. (t:gsub(q, "\\" .. q)) .. q .. ")"
    end
    local t = tr(value)
    if t == value then return line end
    return indent .. field .. ": " .. t
  end))
end

-- ---------------------------------------------------------------------------
-- hooks (kept across reloads: the originals are remembered on the root widget)
-- ---------------------------------------------------------------------------
-- The widget class is the client's own (not in the bot environment): reached like other
-- client globals, through a module environment. Changing it changes every widget, so each
-- hook falls back to the plain text on any error.
local function clientGlobal(name)
  local ok, value = pcall(function()
    local host = modules and (modules.corelib or modules.game_bot)
    return host and host[name]
  end)
  if ok then return value end
end
local Widget = type(UIWidget) == "table" and UIWidget or clientGlobal("UIWidget")
if type(Widget) ~= "table" then Widget = nil end
L.widgetHooks = Widget ~= nil
local W = Widget or {}
local base = type(root._rinoLangBase) == "table" and root._rinoLangBase or {
  setText = W.setText, getText = W.getText,
  setTooltip = W.setTooltip, getTooltip = W.getTooltip,
  importStyle = g_ui.importStyle, importStyleFromString = g_ui.importStyleFromString,
  loadUIFromString = g_ui.loadUIFromString,
}
root._rinoLangBase = base
L.base = base

local shown = setmetatable({}, {__mode = "k"})   -- widget -> {orig, shown}
local shownTip = setmetatable({}, {__mode = "k"})

local editCache = setmetatable({}, {__mode = "k"})
local function editable(w)
  local known = editCache[w]
  if known ~= nil then return known end
  local ok, name = pcall(w.getClassName, w)
  known = ok and name == "UITextEdit"
  editCache[w] = known
  return known
end

local function safeTr(text)
  local ok, t = pcall(tr, text)
  return ok and type(t) == "string" and t or text
end
local function botPath(path) return type(path) == "string" and path:find("/bot/", 1, true) ~= nil end

if L.code == "en" and Widget and base.setText and base.getText then
  Widget.setText = function(self, text, ...)
    if type(text) == "string" and text ~= "" and not editable(self) then
      local t = safeTr(text)
      if t ~= text then
        shown[self] = {orig = text, shown = t}
        return base.setText(self, t, ...)
      end
    end
    shown[self] = nil
    return base.setText(self, text, ...)
  end
  Widget.getText = function(self, ...)
    local v = base.getText(self, ...)
    local s = shown[self]
    if s and s.shown == v then return s.orig end
    return v
  end
  if base.setTooltip then
    Widget.setTooltip = function(self, text, ...)
      if type(text) == "string" then
        local t = safeTr(text)
        if t ~= text then shownTip[self] = {orig = text, shown = t}; return base.setTooltip(self, t, ...) end
      end
      shownTip[self] = nil
      return base.setTooltip(self, text, ...)
    end
  end
  if base.getTooltip then
    Widget.getTooltip = function(self, ...)
      local v = base.getTooltip(self, ...)
      local s = shownTip[self]
      if s and s.shown == v then return s.orig end
      return v
    end
  end
elseif Widget then
  Widget.setText, Widget.getText = base.setText, base.getText
  Widget.setTooltip, Widget.getTooltip = base.setTooltip, base.getTooltip
end

local function safeStyle(source)
  local ok, out = pcall(L.translateStyle, source)
  return ok and type(out) == "string" and out or source
end
if L.code == "en" then
  g_ui.importStyleFromString = function(source, ...)
    return base.importStyleFromString(safeStyle(source), ...)
  end
  g_ui.importStyle = function(path, ...)
    if botPath(path) and base.importStyleFromString then
      local ok, source = pcall(g_resources.readFileContents, path)
      if ok and type(source) == "string" and source ~= "" then
        return base.importStyleFromString(safeStyle(source), ...)
      end
    end
    return base.importStyle(path, ...)
  end
  if base.loadUIFromString then
    g_ui.loadUIFromString = function(source, ...)
      return base.loadUIFromString(safeStyle(source), ...)
    end
  end
  local baseWarn = warn -- this load's own warn (a new bot environment on every reload)
  L.baseWarn = baseWarn
  warn = function(text, ...) return baseWarn(type(text) == "string" and safeTr(text) or text, ...) end
else
  g_ui.importStyle, g_ui.importStyleFromString = base.importStyle, base.importStyleFromString
  g_ui.loadUIFromString = base.loadUIFromString
end

-- Dictionary parts: vBot/lang/*.lua, each calls RinoLang.add{...}.
if L.code == "en" then
  local files = {}
  pcall(function() files = g_resources.listDirectoryFiles(folder .. "/vBot/lang", false, false) or {} end)
  table.sort(files)
  for _, file in ipairs(files) do
    if file:match("%.lua$") then
      local ok, err = pcall(dofile, "/vBot/lang/" .. file)
      if not ok then pcall(L.baseWarn or warn, "Language: " .. file .. ": " .. tostring(err)) end
    end
  end
end
