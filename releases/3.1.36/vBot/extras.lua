setDefaultTab("Main")

-- securing storage namespace
local panelName = "extras"
storage[panelName] = storage[panelName] or {}
local settings = storage[panelName]

-- Bot Settings keeps this script's storage and controls, but shares one window.
extrasWindow = BotSettings.window
local leftPanel, rightPanel = BotSettings.getColumns("basic")

-- objects made by Kondrah - taken from creature editor, minor changes to adapt
local addCheckBox = function(id, title, defaultValue, dest, tooltip)
  local widget = UI.createWidget('BotSettingsCheckBox', dest)
  widget.onClick = function()
    widget:setOn(not widget:isOn())
    settings[id] = widget:isOn()
    if id == "checkPlayer" then
      local label = rootWidget.newHealer.targetSettings.vocations.title
      if not widget:isOn() then
        label:setColor("#d9321f")
        label:setTooltip("! WARNING ! \nTurn on check players in extras to use this feature!")
      else
          label:setColor("#dfdfdf")
          label:setTooltip("")
      end
    end
  end
  widget:setText(title)
  widget:setTooltip(tooltip)
  if settings[id] == nil then
    widget:setOn(defaultValue)
  else
    widget:setOn(settings[id])
  end
  settings[id] = widget:isOn()
  return widget
end

local addItem = function(id, title, defaultItem, dest, tooltip)
  local widget = UI.createWidget('BotSettingsItem', dest)
  widget.text:setText(title)
  widget.text:setTooltip(tooltip)
  widget.item:setTooltip(tooltip)
  HelperClientCompat.setItemIdForDisplay(widget.item,settings[id] or defaultItem)
  widget.item.onItemChange = function(widget)
    settings[id] = HelperClientCompat.itemIdFromWidget(widget)
  end
  settings[id] = settings[id] or defaultItem
end

local addTextEdit = function(id, title, defaultValue, dest, tooltip)
  local widget = UI.createWidget('BotSettingsTextEdit', dest)
  widget.text:setText(title)
  widget.textEdit:setText(settings[id] or defaultValue or "")
  widget.text:setTooltip(tooltip)
  widget.textEdit.onTextChange = function(widget,text)
    settings[id] = text
  end
  settings[id] = settings[id] or defaultValue or ""
  return widget
end

local addScrollBar = function(id, title, min, max, defaultValue, dest, tooltip)
  local widget = UI.createWidget('BotSettingsScrollBar', dest)
  widget.text:setTooltip(tooltip)
  widget.scroll:setRange(min, max)
  widget.scroll.onValueChange = function(scroll, value)
    widget.text:setText(title .. ": " .. value)
    if value == 0 then
      value = 1
    end
    settings[id] = value
  end
  widget.scroll:setTooltip(tooltip)
  if max-min > 1000 then
    widget.scroll:setStep(100)
  elseif max-min > 100 then
    widget.scroll:setStep(10)
  end
  widget.scroll:setValue(settings[id] or defaultValue)
  widget.scroll.onValueChange(widget.scroll, widget.scroll:getValue())
end

addItem("rope", "Cuerda", 3003, leftPanel, "This item will be used in various bot related scripts as default rope item.")
addItem("shovel", "Pala", 3457, leftPanel, "This item will be used in various bot related scripts as default shovel item.")
addItem("machete", "Machete", 3308, leftPanel, "This item will be used in various bot related scripts as default machete item.")
addItem("scythe", "Guadana", 3453, leftPanel, "This item will be used in various bot related scripts as default scythe item.")
addScrollBar("maxUseDist", "Distancia maxima", 1, 10, 2, leftPanel, "Max distance to 'Use All' hotkey.")

if not settings.useAll or settings.useAll == "" or settings.useAll == "space" then
  settings.useAll = "|"
end

local useAllEdit = addTextEdit("useAll", "Tecla para usar items", "|", leftPanel,
  "Set hotkey for universal actions - rope, shovel, scythe, use, open doors")
-- The key is picked by pressing it, not typed.
if KeyCapture and useAllEdit then
  KeyCapture.bind(useAllEdit.textEdit)
  useAllEdit.textEdit:setTooltip("Clic y pulsa la tecla. Escape cancela.")
end
if true then
  local useId = Global.useIds
  local shovelId = Global.shovelIds
  local ropeId = Global.ropeIds
  local macheteId = Global.macheteIds
  local scytheId = Global.scytheIds
  local lastUseAll = -1000

  setDefaultTab("Tools")

  local function clockMillis()
    if now then
      return now
    elseif g_clock and g_clock.millis then
      return g_clock.millis()
    end
    return 0
  end

  local function normalizeKey(key)
    key = tostring(key or ""):lower()
    if key == "spacebar" then
      return "space"
    end
    return key
  end

  local function useAllKeyMatches(key)
    local wanted = normalizeKey(settings.useAll)
    local pressed = normalizeKey(key)

    if wanted == "|" then
      return pressed == "|" or pressed == "\\" or pressed == "backslash" or
        pressed == "oem_5" or pressed == "oem5"
    end

    return wanted ~= "" and pressed == wanted
  end

  local function directionPriority(tilePos)
    local playerPos = pos()
    local dir = player:getDirection()
    local front = { x = playerPos.x, y = playerPos.y, z = playerPos.z }

    if dir == 0 then
      front.y = front.y - 1
    elseif dir == 1 then
      front.x = front.x + 1
    elseif dir == 2 then
      front.y = front.y + 1
    elseif dir == 3 then
      front.x = front.x - 1
    end

    if tilePos.x == front.x and tilePos.y == front.y and tilePos.z == front.z then
      return 0
    elseif tilePos.x == playerPos.x and tilePos.y == playerPos.y and tilePos.z == playerPos.z then
      return 1
    end

    return 2
  end

  local function safeUse(func, ...)
    if not func then
      return false
    end
    local ok, result = pcall(func, ...)
    return ok and result ~= false
  end

  local function useAllTiles()
    local tiles = {}
    local maxDistance = settings.maxUseDist or 2

    for _, tile in pairs(g_map.getTiles(posz())) do
      local distance = distanceFromPlayer(tile:getPosition())
      if distance <= maxDistance then
        table.insert(tiles, {
          tile = tile,
          distance = distance,
          priority = directionPriority(tile:getPosition())
        })
      end
    end

    table.sort(tiles, function(a, b)
      if a.priority ~= b.priority then
        return a.priority < b.priority
      end
      return a.distance < b.distance
    end)

    for _, entry in ipairs(tiles) do
      local topUseThing = entry.tile:getTopUseThing()
      if topUseThing and table.find(Global.doorIds or {}, topUseThing:getId()) then
        if safeUse(use, topUseThing) then return true end
      end

      for _, item in pairs(entry.tile:getItems()) do
        local id = item:getId()
        if table.find(useId, id) then
          if safeUse(use, item) then return true end
        elseif table.find(shovelId, id) then
          if safeUse(useWith, settings.shovel, item) then return true end
        elseif table.find(ropeId, id) then
          if safeUse(useWith, settings.rope, item) then return true end
        elseif table.find(macheteId, id) then
          if safeUse(useWith, settings.machete, item) then return true end
        elseif table.find(scytheId, id) then
          if safeUse(useWith, settings.scythe, item) then return true end
        end
      end
    end
    return false
  end

  local function triggerUseAll()
    local currentTime = clockMillis()
    if currentTime - lastUseAll < 150 then
      return
    end
    lastUseAll = currentTime
    useAllTiles()
  end

  onKeyDown(function(key)
    if KeyCapture and KeyCapture.active() then return end
    if useAllKeyMatches(key) then
      triggerUseAll()
    end
  end)
end

addCheckBox("title", "Titulo del cliente", true, rightPanel, "Personalize OTCv8 window name according to character specific.")
if true then
  local vocText = ""

  if voc() == 1 or voc() == 11 then
      vocText = "- EK"
  elseif voc() == 2 or voc() == 12 then
      vocText = "- RP"
  elseif voc() == 3 or voc() == 13 then
      vocText = "- MS"
  elseif voc() == 4 or voc() == 14 then
      vocText = "- ED"
  end

  macro(5000, function()
    if settings.title then
      if hppercent() > 0 then
          g_window.setTitle("Tibia - " .. name() .. " - " .. lvl() .. "lvl " .. vocText)
      else
          g_window.setTitle("Tibia - " .. name() .. " - DEAD")
      end
    else
      g_window.setTitle("Tibia - " .. name())
    end
  end)
end

addCheckBox("separatePm", "Mensajes en ventana propia", true, rightPanel, "PM's will be automatically opened in new tab after receiving one.")
if true then
  onTalk(function(name, level, mode, text, channelId, pos)
    if mode == 4 and settings.separatePm then
        local g_console = modules.game_console
        -- Algunos clientes personalizados no exportan getTab/addTab. En ese
        -- caso dejamos que la consola nativa maneje el mensaje privado.
        if not g_console or type(g_console.getTab) ~= "function" or
           type(g_console.addTab) ~= "function" or
           type(g_console.addPrivateText) ~= "function" then
          return
        end
        local privateTab = g_console.getTab(name)
        if privateTab == nil then
            privateTab = g_console.addTab(name, true)
            g_console.addPrivateText(g_console.applyMessagePrefixies(name, level, text), g_console.SpeakTypesSettings['private'], name, false, name)
        end
        return
    end
  end)
end

addCheckBox("antiKick", "Evitar desconexion", true, rightPanel, "Turn every 10 minutes to prevent kick.")
if true then
  macro(600*1000, function()
    if not settings.antiKick then return end
    local dir = player:getDirection()
    turn((dir + 1) % 4)
    schedule(50, function() turn(dir) end)
  end)
end

addCheckBox("oberon", "Responder a Oberon", true, rightPanel, "Auto reply to Grand Master Oberon talk minigame.")
if true then
  onTalk(function(name, level, mode, text, channelId, pos)
    if not settings.oberon then return end
    if mode == 34 then
        if string.find(text, "world will suffer for") then
            say("Are you ever going to fight or do you prefer talking?")
        elseif string.find(text, "feet when they see me") then
            say("Even before they smell your breath?")
        elseif string.find(text, "from this plane") then
            say("Too bad you barely exist at all!") 
        elseif string.find(text, "ESDO LO") then
            say("SEHWO ASIMO, TOLIDO ESD") 
        elseif string.find(text, "will soon rule this world") then
            say("Excuse me but I still do not get the message!") 
        elseif string.find(text, "honourable and formidable") then
            say("Then why are we fighting alone right now?") 
        elseif string.find(text, "appear like a worm") then
            say("How appropriate, you look like something worms already got the better of!") 
        elseif string.find(text, "will be the end of mortal") then
            say("Then let me show you the concept of mortality before it!") 
        elseif string.find(text, "virtues of chivalry") then
            say("Dare strike up a Minnesang and you will receive your last accolade!") 
        end
    end
  end)
end

addCheckBox("autoOpenDoors", "Abrir puertas", true, rightPanel, "Open doors when trying to step on them.")
if true then

  local doorsIds = {
     5007, 8265,31570, 1629, 1632, 5129, 6252, 6249, 7715, 7712, 7714,
    7719, 6256, 1669, 1672, 5125, 5115, 5124, 17701, 17710, 1642,
    6260, 5107, 4912, 6251, 5291, 1683, 1696, 1692, 5006, 2179, 5116,
    11705, 30772, 30774, 6248, 5735, 5732, 5120, 23873, 5736,
    6264, 5122, 30049, 30042, 7727, 5293, 9567, 34847, 1764, 21051,
    30823, 5282, 20453, 2772, 27260, 2773, 5281, 1968, 31116, 31120,
    30742, 31115, 31118, 20474, 5733, 31202, 31228, 31199, 31200,
    33262, 30824, 5126, 8257, 8258, 8255, 8256, 30777, 30776,
    23877, 31130, 25803, 16277, 5098, 5104, 5102, 5106, 5109, 5111,
    5113, 5118, 5100, 1638, 1640, 19250, 3500, 3497, 3498, 3499,
    2177, 17709, 23875, 1644, 5131, 28546, 6254, 30364, 30365,
    30367, 30368, 30363, 30366, 31139, 31138, 31136, 31137, 4981,
    4977, 11714, 7771, 9558, 9559, 20475, 2909, 2907, 8618, 31366,
    1646, 1648, 4997, 22506, 8259, 27503, 27505, 27507, 31476, 31477,
     31475, 31474, 8363, 5097, 11237, 11246, 9874, 33634, 33633,
     22632, 22639, 1631, 1628, 20446, 20443, 20444, 2334, 9357, 9355, 1687, 1698}

  Global.doorIds = doorsIds
  Global.useIds = Global.useIds or {}
  for _, doorId in ipairs(doorsIds) do
    local exists = false
    for _, useId in ipairs(Global.useIds) do
      if useId == doorId then
        exists = true
        break
      end
    end
    if not exists then
      table.insert(Global.useIds, doorId)
    end
  end

  function checkForDoors(pos)
    if not pos then return false end
    local tile = g_map.getTile(pos)
    if tile then
      local useThing = tile:getTopUseThing()
      if useThing and table.find(doorsIds, useThing:getId()) then
        local ok = pcall(function() g_game.use(useThing) end)
        return ok
      end
    end
    return false
  end

  onKeyPress(function(keys)
    local wsadWalking = false
    if modules.game_console and modules.game_console.isEnabledWASD then
      wsadWalking = modules.game_console.isEnabledWASD()
    elseif modules.game_walking then
      wsadWalking = modules.game_walking.wsadWalking
    end
    if not settings.autoOpenDoors then return end
    local pos = player:getPosition()
    if not pos then return end
    if keys == 'Up' or (wsadWalking and keys == 'W') then
      pos.y = pos.y - 1
    elseif keys == 'Down' or (wsadWalking and keys == 'S') then
      pos.y = pos.y + 1
    elseif keys == 'Left' or (wsadWalking and keys == 'A') then
      pos.x = pos.x - 1
    elseif keys == 'Right' or (wsadWalking and keys == 'D') then
      pos.x = pos.x + 1
    elseif wsadWalking and keys == "Q" then
      pos.y = pos.y - 1
      pos.x = pos.x - 1
    elseif wsadWalking and keys == "E" then
      pos.y = pos.y - 1
      pos.x = pos.x + 1
    elseif wsadWalking and keys == "Z" then
      pos.y = pos.y + 1
      pos.x = pos.x - 1
    elseif wsadWalking and keys == "C" then
      pos.y = pos.y + 1
      pos.x = pos.x + 1
    else
      return -- Typing/non-movement keys must not use the tile under the player.
    end
    checkForDoors(pos)
  end)
end

local blessControl = addCheckBox("bless", "Bless: comprobando...", true, rightPanel,
  "Envia !bless al entrar o revivir y confirma la compra. Reintenta con pausa si no hay respuesta.")
if true then
  local START_DELAY, RESPONSE_DELAY, MAX_ATTEMPTS, RETRY_DELAY = 3, 4, 3, 30
  -- Right after a death the character is out of battle within a minute: retry the purchase
  -- every 10 s (at most 12 times) instead of the slow exponential backoff used while hunting.
  local DEATH_WINDOW, FAST_RETRY, FAST_RETRY_MAX = 300, 10, 12
  local session, waitingForRevival, destroyed = nil, false, false
  local hooks, blessButton = {}, nil
  local lastLevel = nil
  -- Everything the module does is written to the RinoBot console (Acciones / Auto bless), so a
  -- missing purchase can be traced: death seen, session started, !bless sent, server answer.
  local function blessLog(message, detail)
    if RinoConsole and type(RinoConsole.log) == "function" and (not RinoConsole.valid or RinoConsole.valid()) then
      pcall(RinoConsole.log, "action", "Auto bless", message, detail ~= nil and tostring(detail):sub(1, 170) or nil)
    end
  end
  local function diedRecently()
    local safety = storage and storage.caveBotSafety
    local at = type(safety) == "table" and tonumber(safety.lastDeathAt) or 0
    local elapsed = os.time() - at
    return at > 0 and elapsed >= 0 and elapsed <= DEATH_WINDOW
  end
  local required = {
    {"Twist of Fate", "TwistOfFate", 2},
    {"Wisdom of Solitude", "WisdomOfSolitude", 4},
    {"Spark of the Phoenix", "SparkOfPhoenix", 8},
    {"Fire of the Suns", "FireOfSuns", 16},
    {"Spiritual Shielding", "SpiritualShielding", 32},
    {"Embrace of Tibia", "EmbraceOfTibia", 64},
    {"Heart of the Mountain", "HeartOfMountain", 128},
    {"Blood of the Mountain", "BloodOfMountain", 256}
  }
  local allNames = {}
  for _, entry in ipairs(required) do allNames[#allNames+1] = entry[1] end
  local function callPlayer(character, method)
    -- Some clients (e.g. Valkaris) have no bless methods on the player. Check first:
    -- calling a missing method raised a caught error on every poll.
    local fn = character and character[method]
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, character)
    if ok then return value end
    return nil
  end
  -- blessreply:begin
  -- Replies come in English, Portuguese or Spanish, with accents as UTF-8 or
  -- Latin-1 bytes ("Você já possui todas as blessings."): fold them to ASCII first.
  local FOLD = "aaaaaaaceeeeiiiidnooooo/ouuuuyty"
  local function latin1(text) -- UTF-8 accents to Latin-1 bytes
    return (text:gsub("\194([\128-\191])", "%1"):gsub("\195([\128-\191])", function(c) return string.char(c:byte() + 64) end))
  end
  local function fold(text)
    text = latin1(latin1(text)) -- twice: some clients show the server's UTF-8 as "VocÃª"
    return (text:gsub("[\192-\255]", function(c) local i = (c:byte() - 192) % 32 + 1; return FOLD:sub(i, i) end))
  end
  local function normalized(text)
    return fold(text):lower():gsub("^%s*%d%d:%d%d%s+", ""):gsub("%s+", " "):match("^%s*(.-)%s*$")
  end
  local function aboutBless(message)
    return message:find("bless", 1, true) ~= nil or message:find("bencao", 1, true) ~= nil
      or message:find("bendicion", 1, true) ~= nil
  end
  -- The server refuses !bless while the character is fighting. That is neither a
  -- failed purchase nor worth three sends in a few seconds: back off instead.
  local function battleRefusal(message)
    if not aboutBless(message) then return false end
    for _, cue in ipairs({"in battle", "in combat", "while fighting", "in a fight", "during battle", "during combat",
      "em batalha", "em combate", "en batalla", "en combate", "lutando", "peleando"}) do
      if message:find(cue, 1, true) then return true end
    end
    return false
  end
  -- Exact command replies; negative 'not blessed' text never matches.
  local BLESS_SUCCESS = {"you are already blessed", "you are now blessed", "you have been blessed",
    "you already have been blessed",
    "you already have all blessings", "you have received all blessings", "you received all blessings",
    "you have bought all blessings", "you bought all blessings", "you have purchased all blessings",
    "you purchased all blessings"}
  local BLESS_NEGATIVE = {" not ", "n't ", " no ", "cannot", "unable", "failed", "insufficient", "enough",
    " need ", " must ", "missing", " lost", " lose", " without ",
    " nao ", " sem ", " sin ", "suficiente", "precisa", "necesita", "falta", "perdeu", "perdiste"}
  local BLESS_POSITIVE = {" already ", " now ", "have been", "has been", "received", "bought", "purchased",
    "obtained", "activated", " ja ", " ya ", " agora ", " ahora ", "recebeu", "recibiste", "has recibido",
    "comprou", "compraste", "possui todas", "tem todas", "tienes todas", "posees todas"}
  -- What a server message says about !bless: "accepted", "funds", "battle",
  -- "unknown" (about blessings but not understood) or nil (not about blessings).
  local function blessReply(text)
    local message = normalized(text)
    local reply = message:gsub("[%.!]+$", "")
    for _, success in ipairs(BLESS_SUCCESS) do
      if reply == success then return "accepted", message end
    end
    -- General wording, for servers that confirm the purchase in other words: a
    -- single-line message about blessings with a success cue and no negative cue.
    -- Lists ("...following blessings:") are excluded; they are handled apart.
    if aboutBless(reply) and not text:find("[\r\n]") and reply:sub(-1) ~= ":" then
      local padded = " " .. reply .. " "
      local negative = false
      for _, cue in ipairs(BLESS_NEGATIVE) do
        if padded:find(cue, 1, true) then negative = true; break end
      end
      if not negative then
        for _, cue in ipairs(BLESS_POSITIVE) do
          if padded:find(cue, 1, true) then return "accepted", message end
        end
      end
    end
    if aboutBless(message) and (message:find("not enough", 1, true) or message:find("insufficient", 1, true)
        or message:find("suficiente", 1, true)) then return "funds", message end
    if battleRefusal(message) then return "battle", message end
    if aboutBless(message) then return "unknown", message end
    return nil, message
  end
  -- blessreply:end
  local function fromList(text)
    if type(text) ~= "string" then return end
    local message = normalized(text)
    if message:find("you are currently not protected by any blessing", 1, true) then
      return 0, "cliente: lista", table.concat(allNames, "\n")
    end
    if not message:find("you are protected by the following blessings:", 1, true) then return end
    local present, count, missing = {}, 0, {}
    for line in text:gmatch("[^\r\n]+") do
      present[normalized(line):gsub("^%-%s*", "")] = true
    end
    for _, entry in ipairs(required) do
      if present[entry[1]:lower()] then count = count+1
      else missing[#missing+1] = entry[1] end
    end
    return count, "cliente: lista", table.concat(missing, "\n")
  end
  local function clientBlessings(character)
    -- Mythic sends a separate visual status; getBlessings() can remain zero.
    -- An unknown native state also invalidates the old inventory tooltip after death.
    local known = callPlayer(character, "isBlessStatusKnown")
    if known == false then return nil, "cliente: esperando datos" end
    local mask = tonumber(callPlayer(character, "getBlessings"))
    if mask and mask > 0 and mask == math.floor(mask) then
      local count, missing = 0, {}
      for _, entry in ipairs(required) do
        local flag = Blessings and tonumber(Blessings[entry[2]]) or entry[3]
        if flag and flag > 0 and math.floor(mask/flag)%2 == 1 then count = count+1
        else missing[#missing+1] = entry[1] end
      end
      return count, "cliente: flags", table.concat(missing, "\n")
    end
    local ok, tooltip = pcall(function()
      if not blessButton or blessButton:isDestroyed() then
        blessButton = g_ui.getRootWidget():recursiveGetChildById("blessedButton")
      end
      return blessButton and blessButton:getTooltip()
    end)
    if not ok then blessButton = nil end
    if ok then return fromList(tooltip) end
  end
  local function showStatus(text, color, detail)
    blessControl:setText(text)
    blessControl:setColor(color)
    blessControl:setTooltip("Compra con !bless al entrar o revivir. Reintenta con pausa si no se confirma.\n" .. (detail or ""))
  end
  local function recordBless(stage)
    storage.sabuezoBlessDiagnostic = {
      stage=stage, attempts=session and session.attempts or 0,
      current=session and tonumber(callPlayer(session.character, "getBlessings")) or nil,
      nativeStatus=session and tonumber(callPlayer(session.character, "getBlessStatus")) or nil,
      count=session and session.count or nil, source=session and session.source or nil,
      missing=session and session.missing or nil, reason=session and session.reason or nil,
      totalAttempts=session and session.totalAttempts or 0,
      retryAt=session and session.retryAt or nil,
      time=os.time()
    }
  end
  local function confirm(source)
    if session.confirmed and session.source == source then return end
    -- !bless is the same command on every server, so a positive server reply is
    -- trusted on every client (not only Aurera): it confirms protection without
    -- specifying the individual flags, which the client may report differently.
    local serverStatus = source == "respuesta del servidor"
    session.confirmed, session.finished, session.count, session.source = true, true, 8, source
    session.confirmedByServer = source == "respuesta del servidor" or source == "lista del servidor"
    session.serverStatus = serverStatus == true
    session.confirmedClientCount = clientBlessings(session.character)
    if session.serverStatus then session.count = session.confirmedClientCount end
    session.retryAt = nil
    session.missing = ""
    recordBless("confirmed")
    blessLog("bless confirmadas", "origen: " .. tostring(source))
    if session.serverStatus then
      showStatus("Bless: activas", "#55dd77", "Proteccion confirmada por la respuesta de !bless del servidor.")
    else showStatus("Bless: 8/8 activas", "#55dd77", "Las 8 confirmadas mediante " .. source .. ".") end
  end
  local function warnOnce(stage, message)
    session.warnings = session.warnings or {}
    if session.warnings[stage] then return end
    session.warnings[stage] = true
    warn(message)
  end
  local function postpone(stage, text, detail, warning, delay)
    delay = delay or RETRY_DELAY
    session.finished, session.retryAt = true, os.time()+delay
    recordBless(stage)
    showStatus(text, "#ff7777", (detail or "") .. "\nNuevo intento en " .. delay .. " s.")
    warnOnce(stage, warning)
    blessLog(text .. ": se reintenta en " .. delay .. " s", detail)
  end
  local function sendBless()
    session.attempts, session.sentAt = session.attempts+1, os.time()
    session.totalAttempts = (session.totalAttempts or 0)+1
    recordBless("sent")
    blessLog("!bless enviado (intento " .. session.attempts .. "/" .. MAX_ATTEMPTS .. ", total " .. session.totalAttempts .. ")",
      "motivo: " .. tostring(session.reason) .. (session.afterDeath and " | tras una muerte" or ""))
    local ok, result = pcall(function() return say("!bless") end)
    if not ok or result == false then
      postpone("send_failed", "Bless: error al comprar", tostring(result),
        "Auto bless: !bless no se pudo enviar; se reintentara con pausa.")
    end
  end
  local function cleanup()
    if destroyed then return end
    destroyed, session = true, nil
    for event, callback in pairs(hooks) do
      local listeners = g_game[event]
      if listeners == callback then g_game[event] = nil
      elseif type(listeners) == "table" then
        for i=#listeners,1,-1 do if listeners[i] == callback then table.remove(listeners,i) end end
        if #listeners == 1 then g_game[event] = listeners[1] end
      end
    end
  end
  local shared = modules and modules.game_bot
  if shared and type(shared.sabuezoBlessCleanup) == "function" then shared.sabuezoBlessCleanup() end
  if shared then shared.sabuezoBlessCleanup = cleanup end
  local function addSignal(event, callback)
    local listeners = g_game[event]
    if listeners == nil then g_game[event] = callback
    elseif type(listeners) == "function" then g_game[event] = {listeners,callback}
    elseif type(listeners) == "table" then table.insert(listeners,callback)
    else return end
    hooks[event] = callback
  end
  local function markDead(source)
    if waitingForRevival then return end
    local character = g_game.getLocalPlayer()
    if character then callPlayer(character, "invalidateBlessStatus") end
    session, waitingForRevival, lastLevel = nil, true, nil
    if settings.bless then
      recordBless("waiting_for_respawn")
      showStatus("Bless: esperando revivir", "#ffcc55", "Al revivir se comprueban y se reponen las bless.")
      blessLog("muerte detectada (" .. tostring(source) .. ")", "al revivir se compran de nuevo")
    end
  end
  -- onDeath passes (deathType, penalty): never forward them as the source.
  addSignal("onDeath", function() markDead("evento onDeath") end)
  addSignal("onGameEnd", function() session, blessButton, lastLevel = nil, nil, nil end)
  addSignal("onGameStart", function() session, waitingForRevival, blessButton, lastLevel = nil, false, nil, nil end)
  local originalDestroy = blessControl.onDestroy
  blessControl.onDestroy = function(...)
    cleanup()
    if shared and shared.sabuezoBlessCleanup == cleanup then shared.sabuezoBlessCleanup = nil end
    if type(originalDestroy) == "function" then originalDestroy(...) end
  end
  local function deathState(character)
    local hp = tonumber(callPlayer(character, "getHealth"))
    if hp and hp <= 0 then return true end
    if g_game.isDead then
      local ok, value = pcall(function() return g_game.isDead() end)
      if ok and type(value) == "boolean" then return value end
    end
    if hp then return false end
    return waitingForRevival
  end
  onTextMessage(function(mode, text)
    if destroyed or not settings.bless or not session or waitingForRevival or type(text) ~= "string" then return end
    if session.attempts == 0 or session.confirmed then return end
    local count, source = fromList(text)
    if count == 8 then confirm("lista del servidor"); return end
    local kind, message = blessReply(text)
    if aboutBless(message) then blessLog("respuesta del servidor", text) end
    if kind == "accepted" then
      -- The same positive reply is trusted on every client; the client's own
      -- count may lag behind or use different flags.
      confirm("respuesta del servidor")
    elseif kind == "funds" then
      postpone("insufficient_funds", "Bless: faltan monedas", session.missing,
        "Auto bless: el servidor indico que faltan monedas; se reintentara con pausa.")
    elseif kind == "battle" then
      session.attempts = 0
      local delay
      if session.afterDeath and (session.fastRetries or 0) < FAST_RETRY_MAX then
        -- Just died: the fight flag clears within a minute, so keep trying every 10 s.
        session.fastRetries = (session.fastRetries or 0) + 1
        delay = FAST_RETRY
      else
        -- While hunting: 30 s, then 60, 120, 240 and at most 300 s between tries.
        session.battleBackoff = math.min(300, (session.battleBackoff or 15) * 2)
        delay = session.battleBackoff
      end
      postpone("in_battle", "Bless: en combate", "El servidor no vende bless en combate.",
        "Auto bless: el servidor no permite comprar en combate; se reintentara cuando pase.", delay)
    elseif kind == "unknown" then
      -- Unrecognised wording: it is already in the console above; say it was not understood.
      blessLog("mensaje del servidor no reconocido", "si es una compra correcta, hay que anadir esa frase a extras.lua")
    end
  end)
  macro(1000, function()
    if destroyed then return end
    local ok, online = pcall(function() return g_game.isOnline() end)
    local character = ok and online and g_game.getLocalPlayer() or nil
    if not character then
      session, blessButton = nil, nil
      showStatus("Bless: sin conexión", "#aaaaaa")
      return
    end
    if deathState(character) then markDead("HP 0 o estado del cliente"); return end
    -- A level can only go down by dying. This catches a death whose event never reached the
    -- bot (the character is alive again before the next tick, with the old session still open).
    local level = tonumber(callPlayer(character, "getLevel"))
    if level and not waitingForRevival then
      if lastLevel and level < lastLevel then
        local before = lastLevel
        markDead("nivel " .. before .. " -> " .. level)
        return
      end
      lastLevel = level
    end
    local reason = waitingForRevival and "respawn" or "login"
    waitingForRevival = false
    if not settings.bless then
      session = nil
      showStatus("Bless: desactivado", "#aaaaaa")
      return
    end
    local characterName = callPlayer(character, "getName") or "current"
    if not session or session.characterName ~= characterName then
      session = {character=character, characterName=characterName, loginAt=os.time(),
        attempts=0, sentAt=0, finished=false, confirmed=false, reason=reason,
        afterDeath=(reason == "respawn") or diedRecently()}
      recordBless("waiting_for_client")
      showStatus("Bless: comprobando...", "#ffcc55")
      local methods = {}
      for _, method in ipairs({"getBlessings", "isBlessStatusKnown", "getBlessStatus", "invalidateBlessStatus"}) do
        methods[#methods+1] = method .. "=" .. (type(character[method]) == "function" and "si" or "no")
      end
      blessLog("sesion de bless iniciada (" .. reason .. (session.afterDeath and ", tras una muerte" or "") .. ")",
        "getBlessings=" .. tostring(callPlayer(character, "getBlessings")) .. " | metodos: " .. table.concat(methods, ", "))
    end
    session.character = character
    local elapsed = os.time()
    if elapsed-session.loginAt < START_DELAY then return end
    local count, source, missing = clientBlessings(character)
    if session.confirmed then
      -- A stale/partial native mask must not undo Aurera's positive command reply.
      -- Death/login reset the session; a subsequently lower known count invalidates it.
      if session.serverStatus and (count == nil or count == 8 or
          session.confirmedClientCount == nil or count >= session.confirmedClientCount) then
        if count ~= nil then session.confirmedClientCount = count end
        return
      end
      if count == 8 or count == nil and session.confirmedByServer then return end
      session.attempts, session.finished, session.confirmed, session.confirmedByServer = 0, false, false, false
      session.retryAt = nil
      session.reason, session.loginAt = "blessings_lost", elapsed
      session.count, session.source = nil, source
    end
    -- The old full list/mask can survive death or login. Always send the command
    -- once, then require its reply or an observed missing/unknown -> full change.
    if session.attempts > 0 and count ~= nil and count < 8 then session.observedMissing = true end
    if session.attempts > 0 and count == 8 and (session.baselineCount ~= 8 or session.observedMissing) then
      confirm(source); return
    end
    if count ~= nil then
      if session.count ~= count or session.missing ~= missing then
        session.count, session.source, session.missing = count, source, missing
        recordBless(count == 8 and "awaiting_purchase_reply" or "missing_blessings")
        if count == 8 then
          showStatus("Bless: esperando respuesta", "#ffcc55", "La lista del cliente no sustituye la respuesta de !bless.")
        else showStatus("Bless: " .. count .. "/8", "#ffcc55", "Faltan:\n" .. missing) end
      end
    end
    if session.finished then
      if not session.retryAt or elapsed < session.retryAt then return end
      session.attempts, session.finished, session.retryAt = 0, false, nil
      recordBless("retrying")
      showStatus("Bless: reintentando...", "#ffcc55")
    end
    if session.attempts == 0 then
      session.baselineCount = count
      session.observedMissing = count ~= nil and count < 8
      sendBless(); return
    end
    if elapsed-session.sentAt < RESPONSE_DELAY then return end
    if session.attempts < MAX_ATTEMPTS then sendBless(); return end
    postpone("unconfirmed", "Bless: sin confirmar", missing or "Sin respuesta de compra confirmada.",
      "Auto bless: no se confirmo la compra; se reintentara con pausa.")
  end)
end

addCheckBox("reUse", "Mantener cursor", false, rightPanel, "Keep crosshair after using with item")
if true then
  local excluded = {268, 237, 238, 23373, 266, 236, 239, 7643, 23375, 7642, 23374, 5908, 5942} 

  onUseWith(function(pos, itemId, target, subType)
    if settings.reUse and not table.find(excluded, itemId) then
      schedule(50, function()
        item = findItem(itemId)
        if item then
          modules.game_interface.startUseWith(item)
        end
      end)
    end
  end)
end

addCheckBox("checkPlayer", "Revisar jugadores", true, rightPanel, "Auto look on players and mark level and vocation on character model")
if true then
  local found
  local lastLookAt = {}
  local lastLookAnyAt = 0
  local LOOK_INTERVAL = 250
  local LOOK_RETRY_INTERVAL = 5000

  local vocationAliases = {
    { code = "MS", aliases = { "master sorcerer", "hell wizard", "sorcerer", "wizard" } },
    { code = "RP", aliases = { "royal paladin", "force archer", "paladin", "guardian" } },
    { code = "ED", aliases = { "elder druid", "high saintes", "high saintess", "druid", "prophet", "prohpet", "saintes", "saintess" } },
    { code = "EK", aliases = { "elite knight", "titan blader", "knight", "champion", "blader" } },
    { code = "MK", aliases = { "exalted monk", "monk" } }
  }

  local function trim(value)
    value = tostring(value or "")
    return value:match("^%s*(.-)%s*$") or value
  end

  local function detectVocation(text)
    if HelperClientCompat and HelperClientCompat.parseVocation then
      local id=HelperClientCompat.baseVocation(HelperClientCompat.parseVocation(text))
      return({[1]='EK',[2]='RP',[3]='MS',[4]='ED',[5]='MK'})[id]or''
    end
    text = tostring(text or ""):lower():gsub("%s+", " ")
    -- Read the vocation sentence, not vocation words in the name or guild.
    text = text:match("%f[%a]you are (.-)%.") or
           text:match("%f[%a]he is (.-)%.") or
           text:match("%f[%a]she is (.-)%.") or ""

    for _, vocation in ipairs(vocationAliases) do
      for _, alias in ipairs(vocation.aliases) do
        if text:find(alias, 1, true) then
          return vocation.code
        end
      end
    end

    return ""
  end

  local function getCreatureKey(creature)
    if not creature then return nil end
    local ok, name = pcall(function() return creature:getName() end)
    if ok and name then
      return tostring(name):lower()
    end
    return nil
  end

  local function requestPlayerLook(creature)
    if not creature or creature == player then return false end
    local currentPos=creature:getPosition()
    if not currentPos or not creature:isPlayer() or currentPos.z ~= posz() then return false end
    local currentText = creature:getText()
    -- Recheck old Check Players labels that have a level but no vocation tag.
    if currentText ~= "" and not currentText:match("^\n%d+\n") then return false end

    local key = getCreatureKey(creature)
    if not key then return false end
    if lastLookAt[key] and now - lastLookAt[key] < LOOK_RETRY_INTERVAL then return false end
    if now - lastLookAnyAt < LOOK_INTERVAL then return false end

    g_game.look(creature)
    found = now
    lastLookAt[key] = now
    lastLookAnyAt = now
    return true
  end

  local function checkPlayers()
    for i, spec in ipairs(getSpectators()) do
      if requestPlayerLook(spec) then
        return true
      end
    end
    return false
  end
  if settings.checkPlayer then 
    schedule(500, function()
      checkPlayers()
    end)
  end

  macro(500, function()
    if settings.checkPlayer then
      checkPlayers()
    end
  end)

  onPlayerPositionChange(function(x,y)
    if not settings.checkPlayer then return end
    if x.z ~= y.z then
      schedule(20, function() checkPlayers() end)
    end
  end)

  onCreatureAppear(function(creature)
    if not settings.checkPlayer then return end
    requestPlayerLook(creature)
  end)

  local regex = [[You see ([^\(]*) \(Level ([0-9]*)\)((?:.)* of the ([\w ]*),|)]]
  onTextMessage(function(mode, text)
    if not settings.checkPlayer then return end

    local re = regexMatch(text, regex)
    if #re ~= 0 then
        local name = trim(re[1][2])
        local level = trim(re[1][3])
        local guild = trim(re[1][5] or "")

        if guild:len() > 10 then
          guild = guild:sub(1,10) -- change to proper (last) values
          guild = guild.."..."
        end
        local voc = ""
        local vocationCode = detectVocation(text)
        if vocationCode ~= "" then
            voc = ": " .. vocationCode
            if PlayerList and type(PlayerList.setVocation) == "function" then
                pcall(PlayerList.setVocation, name, vocationCode)
            end
        end
        local creature = getCreatureByName(name)
        if creature then
            creature:setText("\n"..level..voc.."\n"..guild)
        end
        if found and now - found < 500 then
          modules.game_textmessage.clearMessages()
        end
    end
  end)
end

addCheckBox("highlightTarget", "Resaltar objetivo", true, rightPanel, "Additionaly hightlight current target with red glow")
if true then
  local function forceMarked(creature)
    if target() == creature then
        creature:setMarked("red")
        return schedule(333, function() forceMarked(creature) end)
    end
  end

  onAttackingCreatureChange(function(newCreature, oldCreature)
    if not settings.highlightTarget then return end
      if oldCreature then
          oldCreature:setMarked('')
      end
      if newCreature then
          forceMarked(newCreature)
      end
  end)
end
