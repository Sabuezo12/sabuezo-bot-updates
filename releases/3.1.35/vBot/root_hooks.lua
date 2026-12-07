-- Hooks on client widgets that outlive a bot reload (the game panel's mouse events).
--
-- Change 298 (Alfonso: "revisa por que el perfil de chapo bravo sube exageradamente rapido la
-- ram a compraracion de las otras que no"): every bot reload is a new Lua environment, but the
-- client's widgets live on. Bug Map and Hotkeys wrapped "whatever handler is there" on the game
-- panel at every load, so each load wrapped the previous load's hook, and that closure kept the
-- whole previous bot alive (its tables, caches and destroyed windows). Chapo, who died and so
-- reloaded 56 times in one session, reached 5.6 GB against ~2 GB for his teammates.
-- Hooks made here are recorded on the widget with the load that made them: the next load takes
-- the old ones out of the chain before adding its own. Hooks left by loads from before this
-- change are recognized too (Hotkeys' old record, or the upvalue that holds what they wrapped).
RootHooks = {}
local LOAD = {} -- this load: bot globals and locals start empty on every reload
local FIELD = 'rinoHookChain'
local LIMIT = 5000
-- The old Bug Map and Hotkeys hooks, by the upvalues they always have: the handler they wrap
-- (first name) and a function of their own module (second name).
local SIGNATURES = {
  {'previousMousePress', 'matchesMouseHotkey'},  -- Bug Map, click
  {'previousMouseRelease', 'matchesMouseHotkey'}, -- Bug Map, release
  {'previousPress', 'trigger'},                   -- Hotkeys, click
  {'previousWheel', 'trigger'},                   -- Hotkeys, wheel
}
local stats = {removed = 0, legacy = 0}
RootHooks.stats = stats

local host = modules and (modules.corelib or modules.game_bot) or {}
local function hostValue(name)
  local ok, value = pcall(function() return host[name] end)
  if ok then return value end
end
local debugLib, envOf = hostValue('debug'), hostValue('getfenv')
if type(debugLib) ~= 'table' or type(debugLib.getupvalue) ~= 'function' then debugLib = nil end
if type(envOf) ~= 'function' then envOf = nil end
stats.canInspect = debugLib ~= nil

local function get(widget, key)
  local ok, value = pcall(function() return widget[key] end)
  if ok then return value end
end
local function set(widget, key, value)
  return pcall(function() widget[key] = value end)
end

-- hook -> {load, previous}; weak keys: a hook nobody calls any more takes its entry with it.
local function registry(widget)
  local reg = get(widget, FIELD)
  if type(reg) ~= 'table' then
    reg = setmetatable({}, {__mode = 'k'})
    if not set(widget, FIELD, reg) then return nil end
  end
  return reg
end

local ownEnv
if envOf then
  local ok, env = pcall(envOf, registry)
  if ok and type(env) == 'table' then ownEnv = env end
end

-- Upvalue names of a Lua function: list in order, and name -> value (present[name] = true).
local function upvalues(fn)
  local names, values, present = {}, {}, {}
  if not debugLib or type(fn) ~= 'function' then return names, values, present end
  for i = 1, 60 do
    local ok, name, value = pcall(debugLib.getupvalue, fn, i)
    if not ok or name == nil then break end
    names[#names + 1] = name; values[name] = value; present[name] = true
  end
  return names, values, present
end

-- A Bug Map or Hotkeys hook left by a load from before change 298: true and the handler it wraps.
-- Recognized by its upvalues only: in Thornia the old hooks were not told apart by environment
-- (the first 298 build kept them: the RAM stopped growing but did not come down).
local function legacyPrevious(widget, fn)
  if type(fn) ~= 'function' then return false end
  local state = get(widget, 'rinoHotkeyHooks')
  if type(state) == 'table' then
    if fn == state.press then return true, state.previousPress end
    if fn == state.wheel then return true, state.previousWheel end
  end
  if not debugLib then return false end
  local _, values, present = upvalues(fn)
  for _, sig in ipairs(SIGNATURES) do
    local wrapped = values[sig[1]]
    if present[sig[1]] and present[sig[2]] and (wrapped == nil or type(wrapped) == 'function') then
      return true, wrapped
    end
  end
  return false
end

-- The first handler from fn down that is not an old hook of ours.
local function skipOld(widget, reg, fn)
  local count = 0
  while fn ~= nil and count < LIMIT do
    local entry, old, previous = reg[fn], false, nil
    if entry then
      if entry.load == LOAD then break end
      old, previous = true, entry.previous
    else
      old, previous = legacyPrevious(widget, fn)
      if old then stats.legacy = stats.legacy + 1 end
    end
    if not old then break end
    reg[fn] = nil
    stats.removed = stats.removed + 1
    fn, count = previous, count + 1
  end
  return fn
end

-- Takes the hooks of older loads out of widget[event]; hooks of this load keep their place.
function RootHooks.unwrap(widget, event)
  local reg = widget and registry(widget)
  if not reg then return false end
  local top = get(widget, event)
  local first = skipOld(widget, reg, top)
  if first ~= top then set(widget, event, first) end
  local fn, count = first, 0
  while fn ~= nil and count < LIMIT do
    local entry = reg[fn]
    if not entry then break end -- the client's own handler or another module's: left as it is
    entry.previous = skipOld(widget, reg, entry.previous)
    fn, count = entry.previous, count + 1
  end
  return true
end

-- handler(previous, ...) runs for the event; previous is the rest of the chain (or nil).
function RootHooks.wrap(widget, event, handler)
  if not widget or type(handler) ~= 'function' then return nil end
  RootHooks.unwrap(widget, event)
  local reg = registry(widget)
  if not reg then return nil end
  local entry = {load = LOAD, previous = get(widget, event)}
  local function hook(...)
    return handler(entry.previous, ...)
  end
  reg[hook] = entry
  if not set(widget, event, hook) then reg[hook] = nil; return nil end
  return hook
end

-- How long the chain is (diagnostics and tests).
function RootHooks.depth(widget, event)
  local reg = widget and get(widget, FIELD)
  local fn, depth = get(widget, event), 0
  while type(reg) == 'table' and fn ~= nil and reg[fn] and depth < LIMIT do
    fn, depth = reg[fn].previous, depth + 1
  end
  return depth
end

-- ---------------------------------------------------------------------------
-- Diagnostics (change 298): _diagnostics/root-hooks-<character>.txt, once after the load and
-- then every minute: what is on the game panel's mouse events and the Lua memory. Read-only.
-- ---------------------------------------------------------------------------
local heapCounter = hostValue('collectgarbage')
if type(collectgarbage) == 'function' then heapCounter = collectgarbage end
local function luaMB()
  if type(heapCounter) ~= 'function' then return nil end
  local ok, kb = pcall(heapCounter, 'count')
  if ok and type(kb) == 'number' then return math.floor(kb / 1024) end
end
local function describe(widget, event)
  local reg = get(widget, FIELD)
  local out, fn = {}, get(widget, event)
  for i = 1, 8 do
    if fn == nil then out[#out + 1] = i .. ') nada (fin)'; break end
    local entry = type(reg) == 'table' and reg[fn] or nil
    if type(fn) ~= 'function' then out[#out + 1] = i .. ') ' .. type(fn); break end
    local names = upvalues(fn)
    local envText = ''
    if envOf then
      local ok, env = pcall(envOf, fn)
      local bot = false
      if ok and type(env) == 'table' then
        local okBot, value = pcall(function() return type(env.storage) == 'table' end)
        bot = okBot and value == true
      end
      envText = (ok and env == ownEnv) and ' entorno=este' or (bot and ' entorno=bot' or ' entorno=otro')
    end
    if entry then
      out[#out + 1] = i .. ') RootHooks, ' .. (entry.load == LOAD and 'esta carga' or 'carga vieja')
      fn = entry.previous
    else
      local old, previous = legacyPrevious(widget, fn)
      out[#out + 1] = i .. ') ' .. (old and 'gancho viejo reconocido' or 'otro') .. envText ..
        ' upvalues=' .. table.concat(names, ','):sub(1, 160)
      if not old then break end
      fn = previous
    end
  end
  return table.concat(out, ' | ')
end
local samples = {}
local function diagFolder()
  local base = type(configDir) == 'string' and configDir:gsub('\\', '/'):gsub('/+$', '') or nil
  if base and base:match('^/bot/[^/]+$') and not base:find('..', 1, true) then return base end
  local ok, config = pcall(function() return modules.game_bot.contentsPanel.config:getCurrentOption().text end)
  if ok and type(config) == 'string' and not config:find('[/\\%c]') then return '/bot/' .. config end
end
local function writeDiag()
  if type(g_resources) ~= 'table' or type(g_resources.writeFileContents) ~= 'function' then return end
  local folder = diagFolder();if not folder then return end
  local who = ''
  pcall(function() who = tostring(player:getName()):gsub('[^%w]', '_') end)
  if who == '' then return end
  samples[#samples + 1] = (os.date and os.date('%H:%M:%S') or '?') .. ' lua ' .. tostring(luaMB()) .. ' MB'
  while #samples > 60 do table.remove(samples, 1) end
  local root = modules and modules.game_interface and modules.game_interface.gameRootPanel
  local lines = {'Ganchos del panel del juego y memoria de Lua (cambio 298). Mas nuevo al final.',
    'Quitados en esta carga: ' .. stats.removed .. ' (de antes de 298: ' .. stats.legacy .. ') | debug ' ..
      tostring(stats.canInspect) .. ' | getfenv ' .. tostring(envOf ~= nil)}
  if root then
    for _, event in ipairs({'onMousePress', 'onMouseRelease', 'onMouseWheel'}) do
      lines[#lines + 1] = event .. ': ' .. describe(root, event)
    end
  end
  for _, line in ipairs(samples) do lines[#lines + 1] = line end
  pcall(function()
    if type(g_resources.makeDir) == 'function' then g_resources.makeDir(folder .. '/_diagnostics') end
    g_resources.writeFileContents(folder .. '/_diagnostics/root-hooks-' .. who .. '.txt', table.concat(lines, '\n') .. '\n')
  end)
end
RootHooks.describe = describe
RootHooks.writeDiag = writeDiag
if type(schedule) == 'function' then schedule(5000, function() pcall(writeDiag) end) end
if type(macro) == 'function' then macro(60000, function() pcall(writeDiag) end) end
