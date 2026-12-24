-- Leaks between reloads (2026-12-21).
--
-- Every bot reload is a new Lua environment; the previous one must become garbage. If anything
-- the client keeps (a callback, an event handler, a timer, a field on a widget...) still points
-- to it, the whole previous bot stays in memory: ~2 MB per reload were measured, a staircase
-- from 10 MB to 94 MB in 25 reloads.
-- 1. Each load notes its environment in a weak table on the root widget. 40 s after loading,
--    after a full collection, the loads still alive are counted (console "Memoria").
-- 2. RinoLeak.find(): walks what the client keeps (the Lua registry and the globals) looking
--    for the old environments, in slices so the game does not freeze, and writes how each one
--    is reached: _diagnostics/leak-paths-<character>.json. Read-only: it changes nothing.
RinoLeak = {}
local L = RinoLeak
local root = g_ui.getRootWidget()

local function host(name)
  local ok, value = pcall(function()
    local h = modules and (modules.corelib or modules.game_bot)
    return h and h[name]
  end)
  if ok then return value end
end
local gc = type(collectgarbage) == "function" and collectgarbage or host("collectgarbage")
local dbg = host("debug")
local envOf = host("getfenv")
if type(dbg) ~= "table" then dbg = nil end
if type(envOf) ~= "function" then envOf = nil end
-- next/rawget/select are not in the bot sandbox either: take them from the client.
local nextOf = type(next) == "function" and next or host("next")
local rawgetOf = type(rawget) == "function" and rawget or host("rawget")
if type(nextOf) ~= "function" then nextOf = pairs({}) end -- pairs hands out the real next
if type(rawgetOf) ~= "function" then rawgetOf = function(t, k) return t[k] end end
L.canSearch = dbg ~= nil and type(dbg.getregistry) == "function" and envOf ~= nil

local ownEnv
if envOf then
  local ok, env = pcall(envOf, function() end)
  if ok and type(env) == "table" then ownEnv = env end
end
L.env = ownEnv

local envs = root._rinoEnvs
if type(envs) ~= "table" then
  envs = setmetatable({}, {__mode = "v"}) -- generation -> environment, kept only while alive
  root._rinoEnvs = envs
end
local generation = (root._rinoEnvGeneration or 0) + 1
root._rinoEnvGeneration = generation
L.generation = generation
if ownEnv then envs[generation] = ownEnv end

local function say(text)
  if RinoConsole and type(RinoConsole.log) == "function" then pcall(RinoConsole.log, "info", "Memoria", text) end
end

local function charName()
  local name = "?"
  pcall(function() name = g_game.getCharacterName() end)
  if type(name) ~= "string" or name == "" then name = "?" end
  return name
end
local function writeResult(kind, data)
  pcall(function()
    local folder = "/bot/" .. modules.game_bot.contentsPanel.config:getCurrentOption().text .. "/_diagnostics"
    if not g_resources.directoryExists(folder) then g_resources.makeDir(folder) end
    data.at = os.date("%Y-%m-%d %H:%M:%S"); data.character = charName(); data.load = generation
    data.canSearch = L.canSearch
    g_resources.writeFileContents(folder .. "/" .. kind .. "-" .. charName():gsub("[^%w_%-]", "_") .. ".json", json.encode(data, 2))
  end)
end

local function collect()
  if gc then pcall(gc, "collect"); pcall(gc, "collect") end
end

-- old loads still alive, after a full collection
function L.alive()
  collect()
  local list = {}
  for gen, env in pairs(envs) do
    if gen ~= generation and type(env) == "table" then list[#list + 1] = gen end
  end
  table.sort(list)
  return list
end

-- Loads from before this probe existed are not in the table above. root_hooks notes every load's
-- RootHooks (weakly) in root._rinoRamState.alive: an old RootHooks still alive means that old load
-- is still held. Its environment is found through any of its functions. Call after a collection.
local function priorLoads()
  local out = {}
  local state = root._rinoRamState
  local alive = type(state) == "table" and state.alive
  if type(alive) ~= "table" then return out end
  for serial, hooks in pairs(alive) do
    if type(hooks) == "table" and hooks ~= RootHooks then
      local env
      if envOf then
        for _, v in pairs(hooks) do
          if type(v) == "function" then
            local ok, e = pcall(envOf, v)
            if ok and type(e) == "table" and e ~= ownEnv then env = e; break end
          end
        end
      end
      out[#out + 1] = {serial = serial, hooks = hooks, env = env}
    end
  end
  return out
end
L.priorLoads = priorLoads

-- Approximate size of what the bot keeps on the root widget (it survives reloads): bytes of
-- strings and table entries, and how many functions it holds (a function from an old load
-- keeps that whole load alive). Functions are not entered.
local function sizeOf(value)
  local seen, bytes, functions, budget = {}, 0, 0, 300000
  local stack = {value}
  while #stack > 0 and budget > 0 do
    local v = table.remove(stack)
    local t = type(v)
    if t == "string" then bytes = bytes + #v + 24
    elseif t == "function" then
      if not seen[v] then seen[v] = true; functions = functions + 1 end
    elseif t == "table" and not seen[v] then
      seen[v] = true
      bytes = bytes + 56
      for k, x in nextOf, v do
        bytes = bytes + 40
        budget = budget - 1
        stack[#stack + 1] = k
        stack[#stack + 1] = x
      end
    end
  end
  return math.floor(bytes / 1024 + 0.5), functions
end
local ROOT_FIELDS = {"_rinoPushMax", "_sabuezoHelperRuntime", "_sabuezoHelperProfiles", "_rinoScriptControls",
  "_rinoRamOwner", "_rinoConsole", "_helperComboWallOwner", "_sabuezoHelperStartup", "_sabuezoHelperNativeGuard",
  "_sabuezoHelperAppearance", "_rinoPartyMonitor", "_rinoPartyEcho", "_rinoCubeTeleportObserver", "_rinoStyleCache",
  "_rinoRamState", "_rinoLangBase", "_rinoBoots", "_rinoLeakHistory", "rinoHookChain"}
function L.rootSizes()
  local out = {}
  for _, field in ipairs(ROOT_FIELDS) do
    local ok, value = pcall(function() return root[field] end)
    if ok and value ~= nil then
      local kb, fns = sizeOf(value)
      out[field] = {kb = kb, functions = fns}
    end
  end
  return out
end

-- widgets under the root (windows the bot creates and never destroys would pile up here)
local function widgetCount()
  local n, stack, guard = 0, {root}, 0
  while #stack > 0 and guard < 200000 do
    local w = table.remove(stack)
    guard = guard + 1
    n = n + 1
    local ok, children = pcall(function() return w:getChildren() end)
    if ok and type(children) == "table" then for _, c in ipairs(children) do stack[#stack + 1] = c end end
  end
  return n
end
L.widgetCount = widgetCount

-- kind: "carga" (20 s after loading, also after every relog) or "muestra" (every 10 min).
-- The history lives on the root widget, so it covers every reload until the client closes.
function L.report(kind)
  kind = kind or "carga"
  local list = L.alive()
  local prior = #priorLoads()
  local heap
  if gc then
    local okHeap, value = pcall(gc, "count")
    if okHeap then heap = value end
  end
  local text = string.format("Cargas viejas del bot todavia en memoria: %d (esta es la carga %d). Memoria Lua: %s MB.",
    #list, generation, type(heap) == "number" and string.format("%.0f", heap / 1024) or "?")
  if prior > 0 then text = text .. string.format(" Cargas anteriores (de antes de este registro) vivas: %d.", prior) end
  if #list > 0 or prior > 0 then text = text .. " Para ver que las retiene: Ajustes > Buscar fuga de memoria." end
  if kind == "carga" or #list > 0 then say(text) end
  local history = root._rinoLeakHistory
  if type(history) ~= "table" then history = {}; root._rinoLeakHistory = history end
  local okW, widgets = pcall(widgetCount)
  local fields = L.rootSizes()
  local compact = {}
  for name, info in pairs(fields) do
    if info.kb >= 20 or info.functions > 0 then compact[name] = info.kb .. "KB/" .. info.functions .. "f" end
  end
  history[#history + 1] = {kind = kind, load = generation, at = os.date("%m-%d %H:%M:%S"), oldLoads = #list, priorLoads = prior,
    settledMB = type(heap) == "number" and math.floor(heap / 1024 + 0.5) or nil, widgets = okW and widgets or nil,
    root = compact}
  while #history > 400 do table.remove(history, 1) end
  writeResult("leak-check", {oldLoads = list, priorLoads = prior, luaMB = type(heap) == "number" and math.floor(heap / 1024) or nil,
    history = history, rootFields = fields})
  return list
end

local reported = false
schedule(20000, function() if not reported then reported = true; pcall(L.report, "carga") end end)
-- every 10 minutes, all night if needed (one full collection each time, about a tenth of a second)
local SAMPLE_MS = 10 * 60 * 1000
local function sampleLoop()
  pcall(L.report, "muestra")
  schedule(SAMPLE_MS, sampleLoop)
end
schedule(SAMPLE_MS, sampleLoop)

-- ---------------------------------------------------------------------------
-- search
-- ---------------------------------------------------------------------------
local function describeKey(k)
  local t = type(k)
  if t == "string" then return #k > 40 and k:sub(1, 40) .. "..." or k end
  if t == "number" or t == "boolean" then return "[" .. tostring(k) .. "]" end
  return "[" .. t .. "]"
end

local function describeObject(o)
  local t = type(o)
  if t == "userdata" then
    local ok, name = pcall(function() return o:getClassName() end)
    local okId, id = pcall(function() return o:getId() end)
    return "<" .. (ok and tostring(name) or "userdata") .. (okId and id and id ~= "" and (" " .. tostring(id)) or "") .. ">"
  end
  if t == "function" and dbg and dbg.getinfo then
    local ok, info = pcall(dbg.getinfo, o, "S")
    if ok and info then return "<function " .. tostring(info.short_src or "?") .. ":" .. tostring(info.linedefined or "?") .. ">" end
  end
  return "<" .. t .. ">"
end

local searching = false
function L.find(done)
  if searching then return false, "ya se esta buscando" end
  if not reported then reported = true; pcall(L.report, "carga") end
  if not L.canSearch then
    say("Buscar fuga: el cliente no permite inspeccionar la memoria.")
    writeResult("leak-paths", {oldLoads = 0, found = {}, stopped = "sin debug.getregistry/getfenv",
      debug = dbg ~= nil, getregistry = dbg ~= nil and type(dbg.getregistry) == "function", getfenv = envOf ~= nil})
    return false, "no debug"
  end
  local old = {}
  local count = 0
  for _, gen in ipairs(L.alive()) do
    local env = envs[gen]
    if env then old[env] = gen; count = count + 1 end
  end
  for _, info in ipairs(priorLoads()) do
    local label = "anterior#" .. tostring(info.serial)
    if info.env and not old[info.env] then old[info.env] = label .. " (entorno)"; count = count + 1 end
    if not old[info.hooks] then old[info.hooks] = label .. " (RootHooks)"; if not info.env then count = count + 1 end end
  end
  if count == 0 then
    say("Buscar fuga: no quedan cargas viejas en memoria. No hay fuga en este momento.")
    writeResult("leak-paths", {oldLoads = 0, found = {}, stopped = "sin cargas viejas"})
    if done then pcall(done, {}) end
    return true
  end
  searching = true
  say(string.format("Buscar fuga: %d cargas viejas vivas. Recorriendo la memoria por partes...", count))

  local seen = setmetatable({}, {__mode = "k"})
  local parent = setmetatable({}, {__mode = "k"}) -- object -> {from, label}
  local queue, head = {}, 1
  local found, foundKeys = {}, {}
  local rootNames = {}
  local skip = {[envs] = true, [rootNames] = true, [L] = true, [seen] = true, [parent] = true, [queue] = true, [found] = true, [old] = true}
  if ownEnv then skip[ownEnv] = true end

  local function push(o, from, label)
    if o == nil then return end
    local t = type(o)
    if t ~= "table" and t ~= "function" and t ~= "userdata" and t ~= "thread" then return end
    if skip[o] then return end
    local gen = old[o]
    if gen then
      -- an edge into an old load: keep it with the way to it
      local steps = {label}
      local cur = from
      local guard = 0
      while cur ~= nil and guard < 60 do
        local p = parent[cur]
        local kind = type(cur)
        local suffix = (kind == "function" or kind == "userdata") and (" " .. describeObject(cur)) or ""
        if not p then steps[#steps + 1] = (rootNames[cur] or describeObject(cur)) .. suffix; break end
        steps[#steps + 1] = p.label .. suffix
        cur = p.from
        guard = guard + 1
      end
      local rev = {}
      for i = #steps, 1, -1 do rev[#rev + 1] = steps[i] end
      local path = table.concat(rev, " > ")
      local holder = describeObject(from)
      local k = holder .. "|" .. tostring(label)
      if not foundKeys[k] and #found < 40 then
        foundKeys[k] = true
        found[#found + 1] = {load = gen, holder = holder, path = path}
      end
      return
    end
    if seen[o] then return end
    seen[o] = true
    if from ~= nil then parent[o] = {from = from, label = label} end
    queue[#queue + 1] = o
  end

  local function expand(o)
    local t = type(o)
    if t == "table" then
      local mt = dbg.getmetatable and dbg.getmetatable(o)
      local mode = type(mt) == "table" and rawgetOf(mt, "__mode")
      local weakK = type(mode) == "string" and mode:find("k", 1, true) ~= nil
      local weakV = type(mode) == "string" and mode:find("v", 1, true) ~= nil
      if mt then push(mt, o, "(metatable)") end
      local k, v = nextOf(o)
      while k ~= nil do
        -- weak references do not keep anything alive: not followed
        if not weakK and type(k) ~= "string" and type(k) ~= "number" then push(k, o, "(clave)") end
        if not weakV then push(v, o, describeKey(k)) end
        k, v = nextOf(o, k)
      end
    elseif t == "function" then
      local okEnv, env = pcall(envOf, o)
      if okEnv and env then push(env, o, "(entorno)") end
      local i = 1
      while true do
        local ok, name, value = pcall(dbg.getupvalue, o, i)
        if not ok or name == nil then break end
        push(value, o, "upvalue " .. tostring(name))
        i = i + 1
      end
    elseif t == "userdata" then
      local mt = dbg.getmetatable and dbg.getmetatable(o)
      if mt then push(mt, o, "(metatable)") end
      local okEnv, env = pcall(envOf, o)
      if okEnv and type(env) == "table" then push(env, o, "(campos)") end
    end
  end

  local okReg, registry = pcall(dbg.getregistry)
  if okReg and type(registry) == "table" then rootNames[registry] = "REGISTRO"; push(registry, nil, "REGISTRO") end
  local okG, globals = pcall(envOf, 0)
  if okG and type(globals) == "table" then rootNames[globals] = "_G"; push(globals, nil, "_G") end

  local visited, started = 0, now
  local BUDGET, LIMIT = 15000, 6000000
  local function finish(reason)
    searching = false
    -- the search must not keep the old loads alive itself
    for k in pairs(old) do old[k] = nil end
    -- weak keys whose value points back to the key are a cycle LuaJIT never frees: emptied
    for k in pairs(parent) do parent[k] = nil end
    for k in pairs(seen) do seen[k] = nil end
    for i = #queue, 1, -1 do queue[i] = nil end
    head = 1
    writeResult("leak-paths", {oldLoads = count, visited = visited, seconds = math.floor(((now - started) / 1000) + 0.5),
      stopped = reason, found = found})
    local holders = {}
    for i = 1, math.min(4, #found) do holders[i] = found[i].path end
    say(string.format("Buscar fuga: %d caminos a cargas viejas (%d objetos revisados%s). %s", #found, visited,
      reason and (", " .. reason) or "", #holders > 0 and table.concat(holders, " || ") or ""))
    if done then pcall(done, found) end
  end
  local function step()
    local ok, err = pcall(function()
      local n = 0
      while head <= #queue and n < BUDGET do
        local o = queue[head]
        queue[head] = false
        head = head + 1
        n = n + 1
        expand(o)
      end
      visited = visited + n
    end)
    if not ok then return finish("error: " .. tostring(err)) end
    if head > #queue then return finish(nil) end
    if visited >= LIMIT then return finish("limite de objetos") end
    schedule(1, step)
  end
  schedule(1, step)
  return true
end
