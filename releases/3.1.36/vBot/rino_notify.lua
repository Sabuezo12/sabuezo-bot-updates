-- RinoNotify: avisos al celular (Telegram) + screenshots por evento + respuestas desde el celular.
--
-- * Cada evento tiene 3 casillas: Aviso (texto al celular), Foto (screenshot al celular), Guardar (screenshot en la PC).
-- * Las fotos las sube el enviador de la PC (_notify/Iniciar-Enviador.bat), porque el cliente no puede subir archivos.
--   Los avisos de texto y los comandos del celular funcionan sin el enviador.
-- * Ver _notify/LEEME.txt

if RinoNotify and type(RinoNotify.stop) == "function" then pcall(RinoNotify.stop) end
RinoNotify = {}
local N = RinoNotify
local alive = true
local hooks = {}
N.stop = function()
  alive = false
  for _, h in ipairs(hooks) do pcall(h) end
  hooks = {}
end
-- Each reconnect creates a fresh bot environment. Retire the old native listeners.
if RinoRam and RinoRam.onClose then RinoRam.onClose(N.stop) end

setDefaultTab("Tools")

-- ---------------------------------------------------------------------------
-- util
-- ---------------------------------------------------------------------------
local function try(f, ...)
  local ok, r = pcall(f, ...)
  if ok then return r end
  return nil
end

local function logWarn(msg) pcall(function() warn("RinoNotify: " .. tostring(msg)) end) end

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- Emojis como bytes UTF-8 (el archivo se mantiene en ASCII).
local ICON = {
  bell    = "\240\159\148\148",
  up      = "\226\172\134",
  muscle  = "\240\159\146\170",
  swords  = "\226\154\148",
  skull   = "\240\159\146\128",
  mail    = "\226\156\137",
  person  = "\240\159\145\164",
  heart   = "\226\157\164",
  clock   = "\240\159\149\146",
  ok      = "\226\156\133",
  warn    = "\226\154\160",
}

-- ---------------------------------------------------------------------------
-- configuracion (storage del perfil del bot)
-- ---------------------------------------------------------------------------
local EVENTS = {
  {key = "levelup",  label = "Subir de nivel",       icon = ICON.up,     alert = true,  cd = 0},
  {key = "skillup",  label = "Subir de skill",       icon = ICON.muscle, alert = true,  cd = 0},
  {key = "pk",       label = "Me atacan (jugador)",  icon = ICON.swords, alert = true},
  {key = "death",    label = "Muerte",               icon = ICON.skull,  alert = true,  cd = 0},
  {key = "pm",       label = "Mensaje privado",      icon = ICON.mail,   alert = true,  cd = 0},
  {key = "player",   label = "Jugador en pantalla",  icon = ICON.person},
  {key = "lowhp",    label = "Vida baja",            icon = ICON.heart,  alert = true},
  {key = "periodic", label = "Reporte periodico",    icon = ICON.clock,  cd = 0},
  {key = "supplies", label = "Pocos suministros",    icon = ICON.warn,   alert = true},
  {key = "cap",      label = "Sin capacidad",        icon = ICON.warn,   alert = true},
}
local META = {}
for _, e in ipairs(EVENTS) do META[e.key] = e end

if type(storage) ~= "table" then storage = {} end
storage.rinoNotify = type(storage.rinoNotify) == "table" and storage.rinoNotify or {}
local C = storage.rinoNotify
local function def(t, k, v) if t[k] == nil then t[k] = v end end
def(C, "enabled", false)
def(C, "token", "")
def(C, "chatId", "")
def(C, "remote", true)      -- aceptar comandos/respuestas desde el celular
def(C, "cooldown", 60)      -- segundos minimos entre avisos del mismo evento
def(C, "hp", 30)            -- % de vida para "Vida baja"
def(C, "periodic", 0)       -- minutos entre reportes periodicos (0 = apagado)
def(C, "idleMin", 10)       -- los avisos solo salen tras estos minutos sin teclado ni raton en este cliente
def(C, "offset", 0)         -- ultimo update de Telegram ya leido
C.token = tostring(C.token or "")
C.chatId = tostring(C.chatId or "")
if type(C.events) ~= "table" then C.events = {} end
for _, e in ipairs(EVENTS) do
  local ev = C.events[e.key]
  if type(ev) ~= "table" then
    ev = {alert = e.alert == true, shot = false, save = false}
    C.events[e.key] = ev
  end
  ev.alert, ev.shot, ev.save = ev.alert == true, ev.shot == true, ev.save == true
end

-- ---------------------------------------------------------------------------
-- archivos (carpeta de escritura del cliente) y enviador de fotos
-- ---------------------------------------------------------------------------
local DIR = "rino_notify"
local MAX_SHOTS = 300

local function ensureDirs()
  for _, d in ipairs({DIR, DIR .. "/shots", DIR .. "/outbox"}) do
    if not g_resources.directoryExists(d) then g_resources.makeDir(d) end
  end
end

local function writeDirPath()
  local wd = try(g_resources.getWriteDir) or ""
  wd = tostring(wd):gsub("\\", "/")
  if wd ~= "" and wd:sub(-1) ~= "/" then wd = wd .. "/" end
  return wd .. DIR
end

local function writeSenderConfig()
  local ok = pcall(function()
    ensureDirs()
    g_resources.writeFileContents(DIR .. "/sender.json", json.encode({
      token = C.token, chat_id = C.chatId, api = "https://api.telegram.org",
    }))
  end)
  return ok
end

local function senderAlive()
  local f = DIR .. "/sender_alive.txt"
  local ok, res = pcall(function()
    if not g_resources.fileExists(f) then return false end
    local t = tonumber(tostring(g_resources.readFileContents(f)):match("%d+"))
    return t ~= nil and math.abs(os.time() - t) < 20
  end)
  return ok and res == true
end

local function pruneShots()
  pcall(function()
    local dir = DIR .. "/shots"
    if not g_resources.directoryExists(dir) then return end
    local names = {}
    for _, n in ipairs(g_resources.listDirectoryFiles(dir)) do
      if n:match("%.png$") then names[#names + 1] = n end
    end
    table.sort(names)
    for i = 1, #names - MAX_SHOTS do
      g_resources.deleteFile(dir .. "/" .. names[i])
    end
  end)
end

-- ---------------------------------------------------------------------------
-- Telegram
-- ---------------------------------------------------------------------------
N.lastError = nil
local http = HTTP or (modules and modules.corelib and modules.corelib.HTTP)

local function api(method, payload, cb)
  if C.token == "" then
    if cb then cb(nil, "falta el token") end
    return
  end
  if not http then
    if cb then cb(nil, "HTTP no disponible en este cliente") end
    return
  end
  local url = "https://api.telegram.org/bot" .. C.token .. "/" .. method
  local op
  local function done(data, err)
    if op ~= nil and http.operations then http.operations[op] = nil end
    if type(data) == "table" and data.ok == false then
      err = tostring(data.description or "error de Telegram")
    end
    if err then N.lastError = tostring(err) elseif type(data) == "table" and data.ok then N.lastError = nil end
    if cb then cb(data, err) end
  end
  local ok, res = pcall(function()
    if payload then return http.postJSON(url, payload, done) end
    return http.getJSON(url, done)
  end)
  if ok then op = res else
    N.lastError = tostring(res)
    if cb then cb(nil, tostring(res)) end
  end
end

-- message_id de Telegram -> jugador (para responder un PM con "Responder" en el celular)
local msgOwner, msgOrder = {}, {}
local function rememberMessage(id, name)
  id = tostring(id)
  msgOwner[id] = name
  msgOrder[#msgOrder + 1] = id
  while #msgOrder > 60 do msgOwner[table.remove(msgOrder, 1)] = nil end
end

local function sendText(text, ownerName, cb)
  if C.token == "" or C.chatId == "" then
    if cb then cb(false, "falta token o chat vinculado") end
    return
  end
  text = tostring(text)
  if #text > 3900 then
    text = text:sub(1, 3900):gsub("[\192-\255][\128-\191]*$", "")
  end
  api("sendMessage", {chat_id = C.chatId, text = text}, function(data, err)
    local ok = type(data) == "table" and data.ok == true
    if ok and ownerName and type(data.result) == "table" and data.result.message_id then
      rememberMessage(data.result.message_id, ownerName)
    end
    if cb then cb(ok, err) end
  end)
end

-- ---------------------------------------------------------------------------
-- screenshots
-- ---------------------------------------------------------------------------
local shotSeq, lastShotAt = 0, 0

local function takeShot(tag, cb)
  if not pcall(ensureDirs) then return cb(nil, "no se pudo crear la carpeta " .. DIR) end
  local t = os.time()
  if t - lastShotAt < 3 then return cb(nil, "throttled") end
  lastShotAt = t
  shotSeq = shotSeq + 1
  local rel = string.format("%s/shots/%s_%s_%d.png", DIR, os.date("%Y%m%d-%H%M%S"), tag, shotSeq)
  local fn = type(doScreenshot) == "function" and doScreenshot or (g_app and g_app.doScreenshot)
  if type(fn) ~= "function" then return cb(nil, "este cliente no tiene doScreenshot") end
  local ok, err = pcall(fn, rel)
  if not ok then return cb(nil, tostring(err)) end
  local tries = 0
  local function check()
    if not alive then return end
    tries = tries + 1
    if g_resources.fileExists(rel) then return cb(rel) end
    if tries >= 20 then return cb(nil, "el cliente no creo el archivo " .. rel) end
    schedule(200, check)
  end
  schedule(150, check)
end

local jobSeq = 0
local function queuePhoto(rel, caption, keep)
  jobSeq = jobSeq + 1
  local job = {file = rel:sub(#DIR + 2), caption = caption, keep = keep == true, ts = os.time()}
  local name = string.format("%s/outbox/%s_%d.json", DIR, os.date("%Y%m%d-%H%M%S"), jobSeq)
  return pcall(g_resources.writeFileContents, name, json.encode(job))
end

-- ---------------------------------------------------------------------------
-- datos del personaje
-- ---------------------------------------------------------------------------
local function charName() return try(function() return player:getName() end) or "?" end

local function statusText()
  local lines = {}
  local name = charName()
  local level = try(function() return player:getLevel() end)
  local hp, hpmax = try(function() return player:getHealth() end), try(function() return player:getMaxHealth() end)
  local mp, mpmax = try(function() return player:getMana() end), try(function() return player:getMaxMana() end)
  lines[#lines + 1] = name .. (level and (" - nivel " .. level) or "")
  if hp and hpmax then lines[#lines + 1] = string.format("Vida: %d/%d (%d%%)", hp, hpmax, hpmax > 0 and math.floor(hp * 100 / hpmax) or 0) end
  if mp and mpmax then lines[#lines + 1] = string.format("Mana: %d/%d", mp, mpmax) end
  local p = try(function() return player:getPosition() end)
  if p then lines[#lines + 1] = string.format("Posicion: %d, %d, %d", p.x, p.y, p.z) end
  local n = 0
  for _, s in ipairs(try(getSpectators) or {}) do
    if try(function() return s:isPlayer() and not s:isLocalPlayer() end) then n = n + 1 end
  end
  lines[#lines + 1] = "Jugadores en pantalla: " .. n
  if HelperPause and type(HelperPause.isPaused) == "function" then
    lines[#lines + 1] = "Bot: " .. (try(HelperPause.isPaused) and "EN PAUSA" or "activo")
  end
  return table.concat(lines, "\n")
end

local function charTag() return "[" .. charName() .. "]  " .. os.date("%H:%M:%S") end

-- ---------------------------------------------------------------------------
-- disparo de eventos
-- ---------------------------------------------------------------------------
local lastFire = {}
local fire

-- RinoBot Mobile transport hook: detectors are shared, destinations stay independent.
local function detectorsEnabled()
  return C.enabled or (RinoMobile and type(RinoMobile.isOn)=="function" and RinoMobile.isOn())
end
fire = function(key, detail, ownerName)
  if alive and RinoMobile and type(RinoMobile.onNotify)=="function" then pcall(RinoMobile.onNotify,key,detail,ownerName) end
  if not alive or not C.enabled then return end
  -- jugando en este cliente (tocado hace menos de idleMin): no hace falta avisar al celular
  if type(N.isAway) == "function" and not N.isAway() then return end
  local ev, meta = C.events[key], META[key]
  if not ev or not meta or not (ev.alert or ev.shot or ev.save) then return end
  local cd = meta.cd
  if cd == nil then cd = tonumber(C.cooldown) or 60 end
  local t = os.time()
  if lastFire[key] and t - lastFire[key] < cd then return end
  lastFire[key] = t

  local text = string.format("%s %s: %s\n%s", meta.icon, meta.label, tostring(detail), charTag())
  if ev.alert then sendText(text, ownerName) end
  if ev.shot or ev.save then
    takeShot(key, function(rel, err)
      if not alive then return end
      if not rel then
        if err == "throttled" then return end  -- otro evento acaba de tomar una captura
        logWarn("no se pudo tomar la captura (" .. tostring(err) .. ")")
        if ev.shot then sendText(ICON.warn .. " No se pudo tomar la captura: " .. tostring(err)) end
        return
      end
      if ev.shot then
        if senderAlive() then
          queuePhoto(rel, text, ev.save)
        else
          -- sin enviador la foto no sale: se conserva en la PC y se avisa
          if not ev.alert then sendText(text, ownerName) end
          sendText(ICON.warn .. " Captura guardada en la PC, pero el enviador de fotos esta apagado.")
        end
      end
    end)
  end
end
N.fire = fire
N.capture = takeShot

-- ---------------------------------------------------------------------------
-- detectores
-- ---------------------------------------------------------------------------
local SKILLS = {
  {0, "Puno"}, {1, "Maza"}, {2, "Espada"}, {3, "Hacha"}, {4, "Distancia"}, {5, "Defensa"}, {6, "Pesca"},
}
local base, baseName = nil, nil
local advanceMsgAt = 0  -- ultima vez que el servidor dijo "You advanced in ..." / "... magic level"

-- Se leen los valores BASE (sin bonos de equipo ni buffs): el valor "con bonos" sube y baja
-- cuando te pones un anillo o usas un buff, y eso no es subir de skill.
-- OJO: en protocolos viejos (7.40) el servidor no manda el skill base aparte y getSkillBaseLevel
-- devuelve el valor CON buff (utito tempo, utito tempo san...). Por eso tambien se guarda el
-- porcentaje de progreso: un buff sube el nivel sin tocar el porcentaje; una subida real lo reinicia.
local function readStats()
  local s = {}
  s.level = try(function() return player:getLevel() end)
  s.ml = try(function() return player:getBaseMagicLevel() end) or try(function() return player:getMagicLevel() end)
  s.mlp = try(function() return player:getMagicLevelPercent() end)
  for _, sk in ipairs(SKILLS) do
    s["s" .. sk[1]] = try(function() return player:getSkillBaseLevel(sk[1]) end)
      or try(function() return player:getSkillLevel(sk[1]) end)
    s["p" .. sk[1]] = try(function() return player:getSkillLevelPercent(sk[1]) end)
  end
  return s
end

-- Subida real: el servidor la anuncio hace poco, o el porcentaje de progreso bajo (se reinicio).
-- Si el nivel sube y el porcentaje sigue igual (o sube), es un buff y no se avisa.
local function realAdvance(oldPct, newPct)
  if os.time() - advanceMsgAt <= 3 then return true end
  oldPct, newPct = tonumber(oldPct), tonumber(newPct)
  if oldPct and newPct then return newPct < oldPct end
  return true  -- cliente sin porcentaje: se mantiene el criterio anterior
end

local function checkProgress()
  if not alive or not try(function() return g_game.isOnline() end) then base = nil; return end
  local name = charName()
  local cur = readStats()
  if not cur.level then return end
  if not base or baseName ~= name then base, baseName = cur, name; return end
  if cur.level > (base.level or cur.level) then
    fire("levelup", string.format("nivel %d -> %d", base.level, cur.level))
  end
  local ups = {}
  -- Un skill sube de 1 en 1: saltos grandes son datos que acaban de cargar, no una subida.
  if cur.ml and base.ml and cur.ml > base.ml and cur.ml - base.ml <= 3 and realAdvance(base.mlp, cur.mlp) then
    ups[#ups + 1] = string.format("Nivel magico %d -> %d", base.ml, cur.ml)
  end
  for _, sk in ipairs(SKILLS) do
    local a, b = base["s" .. sk[1]], cur["s" .. sk[1]]
    if a and b and b > a and b - a <= 5 and realAdvance(base["p" .. sk[1]], cur["p" .. sk[1]]) then
      ups[#ups + 1] = string.format("%s %d -> %d", sk[2], a, b)
    end
  end
  if #ups > 0 then fire("skillup", table.concat(ups, ", ")) end
  base = cur
end

-- muerte
local deadAt = 0
local function onDeathEvent()
  if not alive then return end
  if os.time() - deadAt < 20 then return end
  deadAt = os.time()
  fire("death", "tu personaje murio")
end
-- `connect` no existe en el entorno del bot de todos los clientes; si esta, se usa ademas de la ventana.
if type(connect) == "function" and type(disconnect) == "function" then
  local sig = {onDeath = function() onDeathEvent() end}
  if try(function() connect(g_game, sig); return true end) then
    hooks[#hooks + 1] = function() disconnect(g_game, sig) end
  end
end
-- Comprobacion barata (sin buscar en el arbol de widgets) para correrla cada 50 ms:
-- el script "Aceptar muerte" cierra la ventana a los 250 ms y hay que verla antes.
local function deathWindowFast()
  local mod = modules and modules.game_playerdeath
  local w = mod and mod.deathWindow
  return w ~= nil and not (w.isDestroyed and w:isDestroyed()) and (not w.isVisible or w:isVisible())
end
local function deathWindowVisible()
  local mod = modules and modules.game_playerdeath
  local w = mod and mod.deathWindow
  if not w then
    local root = g_ui.getRootWidget()
    w = root and root:recursiveGetChildById("deathWindow")
  end
  return w ~= nil and not (w.isDestroyed and w:isDestroyed()) and (not w.isVisible or w:isVisible())
end

-- vida baja
local hpLatched = false
local function checkHealth()
  local pct = try(hppercent)
  if not pct then return end
  local thr = tonumber(C.hp) or 30
  if pct < thr then
    if not hpLatched then
      hpLatched = true
      fire("lowhp", string.format("%d%% de vida", pct))
    end
  elseif pct >= math.min(100, thr + 15) then
    hpLatched = false
  end
end

-- jugadores en pantalla
local lastSeen = {}
local function checkPlayers()
  local fresh = {}
  for _, spec in ipairs(try(getSpectators) or {}) do
    if try(function() return spec:isPlayer() and not spec:isLocalPlayer() end) then
      local friend = type(isFriend) == "function" and try(isFriend, spec)
      if not friend then
        local nm = try(function() return spec:getName() end)
        if nm then
          local prev = lastSeen[nm]
          lastSeen[nm] = os.time()
          if not prev or os.time() - prev > 120 then fresh[#fresh + 1] = nm end
        end
      end
    end
  end
  if #fresh > 0 then fire("player", table.concat(fresh, ", ")) end
end

-- suministros y capacidad: se comparan con el perfil de Supplies del bot (el mismo de la recarga).
-- Avisa cuando queda la MITAD del minimo de recarga o menos: con el cavebot normal se recarga antes,
-- asi que el aviso significa que la recarga no esta pasando. Se rearma al volver al minimo.
local SUPPLY_SHARE = 0.5
local CAP_FALLBACK = 20         -- sin recarga por capacidad: avisa con menos de 20 de capacidad libre
local supplyLow, supplyPending = {}, {}
local capLow, capPending = false, 0
local onlineSince = nil

local function supplyAmount(id)
  local visible = tonumber(try(function() return player:getItemsCount(id) end)) or 0
  local counter = vBot and vBot.ItemCounter
  if counter and type(counter.getAmountInfo) == "function" then
    local n = tonumber(try(counter.getAmountInfo, id, visible))
    if n then return n end
  end
  if type(itemAmount) == "function" then
    local n = tonumber(try(itemAmount, id))
    if n then return n end
  end
  return visible
end

local function containersOpen()
  local list = try(function() return g_game.getContainers() end)
  if type(list) ~= "table" then return false end
  for _ in pairs(list) do return true end  -- sin `next`: el entorno del bot no siempre lo trae
  return false
end

-- true si el personaje lleva al menos 60 s conectado (al entrar las mochilas aun no estan abiertas)
local function settled()
  if not try(function() return g_game.isOnline() end) then onlineSince = nil; return false end
  onlineSince = onlineSince or os.time()
  return os.time() - onlineSince >= 60
end

local function checkSupplies()
  if not (Supplies and type(Supplies.getItemsData) == "function") then return end
  if not containersOpen() then return end
  local data = try(Supplies.getItemsData)
  if type(data) ~= "table" then return end
  local low = {}
  for id, v in pairs(data) do
    local n = tonumber(id)
    local minimum = type(v) == "table" and tonumber(v.min) or 0
    if n and minimum and minimum > 0 then
      local amount = supplyAmount(n)
      local limit = math.floor(minimum * SUPPLY_SHARE)
      if amount <= limit then
        supplyPending[n] = (supplyPending[n] or 0) + 1
        -- dos lecturas seguidas (10 s) para no avisar por un conteo de un instante
        if not supplyLow[n] and supplyPending[n] >= 2 then
          supplyLow[n] = true
          local name = type(v.alias) == "string" and trim(v.alias) ~= "" and trim(v.alias) or ("item " .. n)
          low[#low + 1] = string.format("%s: quedan %d (recarga en %d)", name, amount, minimum)
        end
      else
        supplyPending[n] = nil
        if amount >= minimum then supplyLow[n] = nil end
      end
    end
  end
  if #low > 0 then fire("supplies", table.concat(low, "; ")) end
end

local function checkCap()
  local free = tonumber(try(freecap)) or tonumber(try(function() return player:getFreeCapacity() end))
  if not free then return end
  local info = Supplies and type(Supplies.getAdditionalData) == "function" and try(Supplies.getAdditionalData)
  local refill = type(info) == "table" and type(info.capacity) == "table" and info.capacity.enabled and tonumber(info.capacity.value)
  local limit = (refill and refill > 0) and math.floor(refill * SUPPLY_SHARE) or CAP_FALLBACK
  if free < limit then
    capPending = capPending + 1
    if not capLow and capPending >= 2 then
      capLow = true
      fire("cap", string.format("quedan %d de capacidad libre (aviso con menos de %d)", math.floor(free), limit))
    end
  else
    capPending = 0
    if free >= limit * 2 + 10 then capLow = false end
  end
end
N.checkSupplies = checkSupplies
N.checkCap = checkCap

-- Avisos solo con el cliente sin tocar: teclado, raton o rueda en ESTA ventana. Mientras alguien lo
-- toco hace menos de C.idleMin minutos no sale ningun aviso (ni a la app ni a Telegram): estas jugando.
-- Cada cliente cuenta su propio tiempo (jugar en otro cliente no cuenta como tocar este).
-- Mismas senales que usa el modo AFK: eventos de la ventana + mover el raton con la ventana activa.
-- La hora del ultimo toque se guarda por personaje: el bot se recarga al reconectar, y una reconexion
-- sin nadie en la PC no debe dejarte otros 10 min sin avisos.
local core = (type(modules) == "table" and (modules.corelib or modules.game_bot)) or {}
local nativeWindow = core.g_window or g_window
if type(C.touchedAt) ~= "table" then C.touchedAt = {} end
local touchKey = charName()
local touchedAt = tonumber(C.touchedAt[touchKey])
if not touchedAt or touchedAt > os.time() then touchedAt = os.time() end
local lastFocus, lastMouseX, lastMouseY, primed
local function touched()
  touchedAt = os.time()
  C.touchedAt[touchKey] = touchedAt
end
N.touched = touched
local function idleMinutes() return math.max(1, math.min(240, tonumber(C.idleMin) or 10)) end
N.idleSeconds = function() return math.max(0, os.time() - touchedAt) end
N.isAway = function() return os.time() - touchedAt >= idleMinutes() * 60 end
do
  local nativeConnect, nativeDisconnect = core.connect or connect, core.disconnect or disconnect
  local root = try(function() return g_ui.getRootWidget() end)
  -- devuelven nil: no consumen el evento, solo lo anotan
  local sig = {onKeyPress = function() touched() end, onMousePress = function() touched() end,
    onMouseWheel = function() touched() end}
  if root and type(nativeConnect) == "function" and type(nativeDisconnect) == "function"
    and try(function() nativeConnect(root, sig); return true end) then
    hooks[#hooks + 1] = function() nativeDisconnect(root, sig) end
  end
  if type(onKeyDown) == "function" then pcall(onKeyDown, function() if alive then touched() end end) end
end

local function checkIdle()
  -- desconectado no cuenta como tocarlo: si reconecta solo, sin nadie en la PC, los avisos siguen
  if not try(function() return g_game.isOnline() end) then return end
  local focused = nativeWindow and try(function() return nativeWindow.hasFocus() end) == true
  local m = nativeWindow and try(function() return nativeWindow.getMousePosition() end)
  local mx, my = type(m) == "table" and tonumber(m.x) or nil, type(m) == "table" and tonumber(m.y) or nil
  -- la primera lectura tras cargar solo anota: una ventana que ya tenia el foco no es alguien tocandola
  if primed and focused and (not lastFocus or (mx and lastMouseX and (mx ~= lastMouseX or my ~= lastMouseY))) then touched() end
  primed = true
  lastFocus, lastMouseX, lastMouseY = focused, mx, my
end
N.checkIdle = checkIdle

-- ataque de jugador (por el texto de dano) y PM
local lastPM
local function isPlayerNamed(name)
  local lower = name:lower()
  for _, spec in ipairs(try(getSpectators) or {}) do
    local nm = try(function() return spec:getName() end)
    if nm and nm:lower() == lower then
      return try(function() return spec:isPlayer() end) == true, true
    end
  end
  return false, false
end

onTextMessage(function(mode, text)
  if not alive or type(text) ~= "string" then return end
  local low = text:lower()
  if low:find("you advanced in ", 1, true) or low:find("you advanced to magic level", 1, true) then
    advanceMsgAt = os.time()
  end
  if low:find("you are dead", 1, true) then return onDeathEvent() end
  local attacker = text:match("due to an attack by (.-)%.?$")
  if attacker and attacker ~= "" then
    local isPlayerSpec, found = isPlayerNamed(attacker)
    -- fuera de pantalla: los monstruos salen con articulo ("a rat"), los jugadores no
    local looksPlayer = found and isPlayerSpec or (not found and not attacker:lower():match("^an? ") and not attacker:lower():match("^the "))
    if looksPlayer then fire("pk", attacker .. " te esta atacando") end
  end
end)

onTalk(function(name, level, mode, text, channelId, pos)
  if not alive or mode ~= 4 then return end
  if name == charName() then return end
  lastPM = name
  fire("pm", string.format("%s: %s", tostring(name), tostring(text)), name)
end)

-- ---------------------------------------------------------------------------
-- comandos / respuestas desde el celular
-- ---------------------------------------------------------------------------
local function setPaused(p)
  if HelperPause and type(HelperPause.setPaused) == "function" then
    return pcall(HelperPause.setPaused, p)
  end
  return pcall(function()
    if p then CaveBot.setOff(); TargetBot.setOff() else CaveBot.setOn(); TargetBot.setOn() end
  end)
end

local function sendPrivate(name, text)
  if type(talkPrivate) == "function" then return pcall(talkPrivate, name, text) end
  return pcall(function() g_game.talkPrivate(5, name, text) end)
end

local HELP = table.concat({
  "Comandos:",
  "/foto - captura de pantalla ahora",
  "/estado - vida, mana, posicion",
  "/pausa  /reanudar - pausar o reanudar el bot",
  "/logout - cerrar sesion (no sale si estas en combate)",
  "/desconectar - corta la conexion ya (el personaje queda en el juego unos minutos)",
  "/r texto - responde al ultimo PM",
  "/pm Nombre | texto - escribe un PM",
  "Tambien puedes usar Responder sobre un aviso de PM.",
}, "\n")

local function remotePhoto(tag, caption)
  takeShot(tag, function(rel, err)
    if not alive then return end
    if not rel then return sendText(ICON.warn .. " No pude tomar la captura: " .. tostring(err)) end
    if senderAlive() then queuePhoto(rel, caption .. "\n" .. charTag(), false)
    else sendText(ICON.warn .. " El enviador de fotos esta apagado (_notify/Iniciar-Enviador.bat). Captura guardada en la PC.") end
  end)
end

local function doPrivate(name, text)
  name, text = trim(name), trim(text)
  if name == "" or text == "" then return sendText("Falta el nombre o el texto.") end
  local ok = sendPrivate(name, text)
  sendText(ok and (ICON.ok .. " Enviado a " .. name .. ": " .. text) or (ICON.warn .. " No se pudo enviar el PM."))
end

local function handleCommand(cmd, rest)
  if cmd == "ayuda" or cmd == "help" or cmd == "start" then return sendText(HELP) end
  if cmd == "estado" then return sendText(statusText()) end
  if cmd == "foto" then return remotePhoto("remoto", "Captura solicitada") end
  if cmd == "pausa" then
    local ok = setPaused(true)
    return sendText(ok and (ICON.ok .. " Bot en pausa.") or (ICON.warn .. " No pude pausar el bot."))
  end
  if cmd == "reanudar" then
    local ok = setPaused(false)
    return sendText(ok and (ICON.ok .. " Bot reanudado.") or (ICON.warn .. " No pude reanudar el bot."))
  end
  if cmd == "logout" then
    local ok = pcall(function() if type(safeLogout) == "function" then safeLogout() else g_game.safeLogout() end end)
    return sendText(ok and "Cerrando sesion... (si estas en combate no sale; usa /desconectar)" or (ICON.warn .. " No pude cerrar sesion."))
  end
  if cmd == "desconectar" then
    sendText("Cortando la conexion...")
    return pcall(function() g_game.forceLogout() end)
  end
  if cmd == "r" then
    if not lastPM then return sendText("No hay ningun PM reciente al que responder.") end
    return doPrivate(lastPM, rest)
  end
  if cmd == "pm" then
    local name, text = rest:match("^(.-)%s*|%s*(.+)$")
    if not name then name, text = rest:match("^(%S+)%s+(.+)$") end
    return doPrivate(name or "", text or "")
  end
  sendText("Comando desconocido. Escribe /ayuda")
end

local linkUntil = nil
local refreshUI = function() end

local function handleMessage(m)
  local chat = m.chat
  if type(chat) ~= "table" or chat.type ~= "private" then return end
  local cid = tostring(chat.id)
  local text = m.text
  if type(text) ~= "string" then return end

  if linkUntil and os.time() < linkUntil and text:match("^/start") then
    C.chatId = cid
    linkUntil = nil
    writeSenderConfig()
    refreshUI()
    sendText(ICON.ok .. " Vinculado con " .. charName() .. ". Escribe /ayuda para ver los comandos.")
    return
  end
  if C.chatId == "" or cid ~= C.chatId then return end  -- chats desconocidos se ignoran
  if not C.remote then return end
  if m.date and os.time() - m.date > 90 then return end  -- mensajes viejos no se ejecutan

  local cmd, rest = text:match("^/(%w+)@?%S*%s*(.-)%s*$")
  if cmd then return handleCommand(cmd:lower(), rest) end

  local reply = m.reply_to_message
  local owner = type(reply) == "table" and reply.message_id and msgOwner[tostring(reply.message_id)]
  if owner then return doPrivate(owner, text) end
  sendText("No entendi. Usa /ayuda, o 'Responder' sobre un aviso de PM.")
end

local polling, pollStamp, firstPoll = false, 0, true
local function pollOnce()
  if not alive or C.token == "" then return end
  if not (C.enabled and (C.remote or linkUntil)) then return end
  if linkUntil and os.time() >= linkUntil then linkUntil = nil; refreshUI() end
  if polling and os.time() - pollStamp < 20 then return end
  polling, pollStamp = true, os.time()
  api("getUpdates?limit=10&offset=" .. tostring((tonumber(C.offset) or 0) + 1), nil, function(data, err)
    polling = false
    if not alive or type(data) ~= "table" or not data.ok then return end
    for _, u in ipairs(data.result or {}) do
      if type(u.update_id) == "number" and u.update_id > (tonumber(C.offset) or 0) then C.offset = u.update_id end
      -- el primer lote (mensajes acumulados mientras el bot estaba apagado) se descarta
      if type(u.message) == "table" and not firstPoll then
        local ok, e = pcall(handleMessage, u.message)
        if not ok then logWarn("comando fallo: " .. tostring(e)) end
      end
    end
    firstPoll = false
  end)
end

-- ---------------------------------------------------------------------------
-- macros
-- ---------------------------------------------------------------------------
local lastPeriodic = os.time()
macro(1000, function()
  if not alive or not detectorsEnabled() then return end
  checkProgress()
  checkIdle()
  if C.events.player.alert or C.events.player.shot or C.events.player.save or (RinoMobile and RinoMobile.wants("player")) then checkPlayers() end
  local mins = tonumber(C.periodic) or 0
  if mins > 0 and os.time() - lastPeriodic >= mins * 60 then
    lastPeriodic = os.time()
    fire("periodic", "\n" .. statusText())
  end
end)

macro(500, function()
  if not alive or not detectorsEnabled() then return end
  checkHealth()
end)

local function wanted(key)
  local ev = C.events[key]
  return (C.enabled and ev and (ev.alert or ev.shot or ev.save)) or (RinoMobile and type(RinoMobile.wants) == "function" and RinoMobile.wants(key))
end
macro(10000, function()
  if not alive or not detectorsEnabled() then return end
  if not settled() then return end
  if wanted("supplies") then checkSupplies() end
  if wanted("cap") then checkCap() end
end)

macro(100, function()
  if not alive or not detectorsEnabled() then return end
  if try(deathWindowFast) then onDeathEvent() end
end)

macro(500, function()
  if not alive or not detectorsEnabled() then return end
  if try(deathWindowVisible) then onDeathEvent() end
end)

macro(3000, pollOnce)

macro(1800000, function() if alive then pruneShots() end end)
pruneShots()
if C.token ~= "" and C.chatId ~= "" then writeSenderConfig() end

-- ---------------------------------------------------------------------------
-- interfaz
-- ---------------------------------------------------------------------------
-- Estilos RinoNotifyPanel / RinoNotifyWindow: vBot/rino_notify.otui (el cargador los importa solo).
local win

local function describeStatus()
  local lines = {}
  if C.token == "" then lines[#lines + 1] = "1) Crea un bot con @BotFather en Telegram y pega aqui su token."
  elseif C.chatId == "" then lines[#lines + 1] = "2) Pulsa 'Vincular chat' y escribe /start a tu bot en Telegram."
  else lines[#lines + 1] = "Listo. Chat vinculado." end
  if linkUntil and os.time() < linkUntil then lines[1] = "Esperando... escribe /start a tu bot en Telegram (" .. (linkUntil - os.time()) .. " s)." end
  lines[#lines + 1] = "Enviador de fotos: " .. (senderAlive() and "ACTIVO" or "apagado (solo avisos de texto)")
  if RinoMobile and type(RinoMobile.isOn) == "function" and RinoMobile.isOn() then
    lines[#lines + 1] = "Las casillas de avisos tambien mandan en la app RinoBot Mobile (y se pueden cambiar desde ella)."
  end
  if N.lastError then lines[#lines + 1] = "Ultimo error: " .. tostring(N.lastError):sub(1, 90) end
  return table.concat(lines, "\n")
end

refreshUI = function()
  if win then
    pcall(function() win:getChildById("status"):setText(describeStatus()) end)
    pcall(function() win:getChildById("enabled"):setChecked(C.enabled == true) end)
    local chat = win:getChildById("chat")
    if chat and chat:getText() ~= C.chatId then pcall(function() chat:setText(C.chatId) end) end
  end
end

-- API: interruptor ON/OFF y apertura de la ventana (boton "Notificaciones celular" de Alarmas)
N.isOn = function() return C.enabled == true end
N.setOn = function() C.enabled = true; firstPoll = true; refreshUI() end
N.setOff = function() C.enabled = false; refreshUI() end
-- ---------------------------------------------------------------------------
-- ajustes compartidos con RinoBot Mobile: la app los lee del estado y los cambia con una orden.
-- La fuente de verdad es esta misma configuracion (la que muestra la ventana).
-- ---------------------------------------------------------------------------
local SETTING_COLS = {"alert", "shot", "save"}

local function syncWindow()
  if not win then return end
  pcall(function()
    for _, e in ipairs(EVENTS) do
      for _, col in ipairs(SETTING_COLS) do
        local w = win:getChildById("c_" .. e.key .. "_" .. col)
        local want = C.events[e.key][col] == true
        if w and w:isChecked() ~= want then w:setChecked(want) end
      end
    end
    for _, k in ipairs({"hp", "periodic", "idleMin"}) do
      local w = win:getChildById(k)
      if w and tonumber(w:getValue()) ~= tonumber(C[k]) then w:setValue(tonumber(C[k]) or 0) end
    end
  end)
end

-- Sube con cada cambio de ajustes (ventana o celular): RinoBot Mobile solo relee los ajustes cuando cambia.
N.version = 0
local function bumpSettings() N.version = N.version + 1 end

N.eventConf = function(key)
  local ev = C.events[key]
  if type(ev) ~= "table" then return nil end
  return {alert = ev.alert == true, shot = ev.shot == true, save = ev.save == true}
end

N.getSettings = function()
  local events = {}
  for _, e in ipairs(EVENTS) do events[e.key] = N.eventConf(e.key) end
  return {events = events, hp = tonumber(C.hp) or 30, periodic = tonumber(C.periodic) or 0,
    idleMin = tonumber(C.idleMin) or 10}
end

-- Aplica un parche parcial: {events={pm={alert=false}}, hp=25, periodic=0, idleMin=10}. Devuelve true, cambios.
N.applySettings = function(s)
  if type(s) ~= "table" then return false, "Ajuste no valido" end
  local changed = 0
  if type(s.events) == "table" then
    for key, patch in pairs(s.events) do
      local ev = META[key] and C.events[key]
      if type(ev) == "table" and type(patch) == "table" then
        for _, col in ipairs(SETTING_COLS) do
          if type(patch[col]) == "boolean" and ev[col] ~= patch[col] then ev[col] = patch[col]; changed = changed + 1 end
        end
      end
    end
  end
  local hp = tonumber(s.hp)
  if hp then
    hp = math.max(1, math.min(99, math.floor(hp + 0.5)))
    if hp ~= tonumber(C.hp) then C.hp = hp; changed = changed + 1 end
  end
  local per = tonumber(s.periodic)
  if per then
    per = math.max(0, math.min(720, math.floor(per + 0.5)))
    if per ~= tonumber(C.periodic) then C.periodic = per; lastPeriodic = os.time(); changed = changed + 1 end
  end
  local idle = tonumber(s.idleMin)
  if idle then
    idle = math.max(1, math.min(240, math.floor(idle + 0.5)))
    if idle ~= tonumber(C.idleMin) then C.idleMin = idle; changed = changed + 1 end
  end
  if changed > 0 then bumpSettings() end
  syncWindow()
  return true, changed
end

N.open = function()
  if not win then return end
  refreshUI()
  syncWindow()
  win:show(); win:raise(); win:focus()
end

local function bindWindow()
  local function child(id) return win:getChildById(id) end
  local function checkbox(id, get, set)
    local w = child(id)
    if not w then return end  -- ventana .otui anterior sin esta fila
    w:setChecked(get() == true)
    w.onCheckChange = function(_, v) set(v == true); bumpSettings() end
  end
  local function spin(id, key, minv, maxv)
    local w = child(id)
    if not w then return end  -- ventana .otui anterior sin este campo
    pcall(function() w:setMinimum(minv); w:setMaximum(maxv) end)
    w:setValue(tonumber(C[key]) or 0)
    w.onValueChange = function(_, v) if C[key] ~= v then C[key] = v; bumpSettings() end end
  end

  checkbox("enabled", function() return C.enabled end, function(v) C.enabled = v; if v then firstPoll = true end; refreshUI() end)
  checkbox("remote", function() return C.remote end, function(v) C.remote = v end)
  spin("cooldown", "cooldown", 0, 3600)
  spin("hp", "hp", 1, 99)
  spin("periodic", "periodic", 0, 720)
  spin("idleMin", "idleMin", 1, 240)

  local tok = child("token")
  pcall(function() tok:setTextHidden(true) end)
  tok:setText(C.token)
  tok.onTextChange = function(_, text)
    C.token = trim(text)
    C.offset = 0
    firstPoll = true
    writeSenderConfig()
    refreshUI()
  end

  local chat = child("chat")
  chat:setText(C.chatId)
  chat.onTextChange = function(_, text)
    local t = trim(text)
    if t ~= C.chatId then C.chatId = t; writeSenderConfig(); refreshUI() end
  end

  child("link").onClick = function()
    if C.token == "" then N.lastError = "primero pega el token del bot"; return refreshUI() end
    C.enabled = true
    pcall(function() child("enabled"):setChecked(true) end)
    firstPoll = true
    linkUntil = os.time() + 120
    pollOnce()
    refreshUI()
  end

  for _, e in ipairs(EVENTS) do
    for _, col in ipairs({"alert", "shot", "save"}) do
      checkbox("c_" .. e.key .. "_" .. col, function() return C.events[e.key][col] end,
        function(v) C.events[e.key][col] = v end)
    end
  end

  child("testMsg").onClick = function()
    sendText(ICON.ok .. " Prueba de RinoBot\n" .. charTag(), nil, function(ok, err)
      N.lastError = (not ok) and tostring(err or "no se pudo enviar") or nil
      refreshUI()
    end)
  end
  child("testShot").onClick = function()
    lastShotAt = 0
    takeShot("prueba", function(rel, err)
      if not rel then N.lastError = "captura: " .. tostring(err); return refreshUI() end
      N.lastError = nil
      if senderAlive() then queuePhoto(rel, "Prueba de captura\n" .. charTag(), true)
      else sendText(ICON.warn .. " Captura de prueba tomada, pero el enviador de fotos esta apagado.") end
      refreshUI()
      pcall(function() warn("RinoNotify: captura guardada en " .. writeDirPath() .. "/shots") end)
    end)
  end
  child("openDir").onClick = function()
    pcall(ensureDirs)
    pcall(function() g_platform.openDir(writeDirPath()) end)
  end
  child("close").onClick = function() win:hide() end
end

local uiOk, uiErr = pcall(function()
  win = UI.createWindow("RinoNotifyWindow")
  if not win then error("no se pudo crear la ventana") end
  win:hide()
  bindWindow()
  refreshUI()
end)
if not uiOk then logWarn("interfaz no disponible: " .. tostring(uiErr)) end

hooks[#hooks + 1] = function()
  if win then pcall(function() win:destroy() end); win = nil end
end

macro(5000, function() if alive then refreshUI() end end)
