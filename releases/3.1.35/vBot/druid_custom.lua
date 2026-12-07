-- DruidCustom (change 280): Pazzur Ravnica's custom druid spells, run as a script in Scripts.
-- * exevo mas vor (Mana Drain): same area as exura gran mas res, drains mana from the monsters
--   around (the more the better). 0 mana, 5 s exhaust, no skull needed, never in a protection zone.
-- * exura boost / exura haste / exura tempo "name": on allies on screen (party, guild, Player List
--   friends), 3 s between casts and 10 s per player, only with a white skull (or red/black). The
--   user picks one (boost by default); it rotates over the allies.
-- 8.60 sends no cooldowns: the waits come from the client's spell table (what the action bar shows,
-- with these values as fallback) and a cast counts when the server echoes its words.
-- The script entry in Scripts only runs DruidCustom.tick(); its "Editar" opens the settings.
DruidCustom = DruidCustom or {}
local D = DruidCustom

local config = storage.druidCustom
if type(config) ~= "table" then config = {}; storage.druidCustom = config end
if config.manaDrain == nil then config.manaDrain = true end
config.drainMana = tonumber(config.drainMana) or 90
config.drainMonsters = tonumber(config.drainMonsters) or 2
-- Change 281: also against players attacking you (PK), whatever your mana.
if config.drainPlayers == nil then config.drainPlayers = true end
if config.allies == nil then config.allies = true end
if config.allySpell ~= "exura boost" and config.allySpell ~= "exura haste" and config.allySpell ~= "exura tempo" then
  config.allySpell = "exura boost"
end
if config.party == nil then config.party = true end
if config.guild == nil then config.guild = true end
if config.friends == nil then config.friends = true end
D.config = config

D.DRAIN = "exevo mas vor"
D.ALLY_SPELLS = {["exura boost"] = true, ["exura haste"] = true, ["exura tempo"] = true}
D.FALLBACK_EXHAUST = {["exevo mas vor"] = 5000, ["exura boost"] = 3000, ["exura haste"] = 3000, ["exura tempo"] = 3000}
D.PER_PLAYER = 10000
D.AGGRESSOR_MS = 10000
D.CONFIRM_MS = 1200
D.RETRY_MS = 1000
-- Half-widths of the area by row distance from the caster (exura gran mas res).
D.DRAIN_ROWS = {3, 3, 2, 1}
local state = {readyAt = {}, pending = nil, retryAt = 0, lastAlly = {}, failures = {}, skipUntil = {}, aggressors = {}}
D.state = state
D.status = "-"

local function lower(text) return tostring(text or ""):lower() end
local function clock() return tonumber(now) or 0 end

function D.isPazzur()
  if ServerDetector and type(ServerDetector.getServerId) == "function" then
    local ok, id = pcall(ServerDetector.getServerId)
    if ok and id == "pazzur-ravnica" then return true end
  end
  local ok, world = pcall(function() return g_game.getWorldName() end)
  return ok and type(world) == "string" and world:lower():find("pazzur", 1, true) ~= nil
end

local function isDruid()
  local compat = HelperClientCompat
  if not compat or type(compat.selfVocation) ~= "function" then return true end
  local id = tonumber(compat.selfVocation())
  if not id or id == 0 then return true end -- not learned yet: let the server decide
  if type(compat.baseVocation) == "function" then id = tonumber(compat.baseVocation(id)) end
  return id == 4
end

-- The client's spell table (any profile), as the action bar reads it.
local spellCache = {}
local function clientSpell(words)
  local cached = spellCache[words]
  if cached and clock() - cached.at < 10000 and clock() >= cached.at then return cached.data end
  local found
  local lib = modules and modules.gamelib and modules.gamelib.SpellInfo
  if type(lib) == "table" then
    for _, profile in pairs(lib) do
      if type(profile) == "table" then
        for _, data in pairs(profile) do
          if type(data) == "table" and lower(data.words) == words then found = data; break end
        end
      end
      if found then break end
    end
  end
  spellCache[words] = {at = clock(), data = found}
  return found
end
function D.exhaust(words)
  local data = clientSpell(words)
  local value = data and tonumber(data.exhaustion or data.cooldown)
  if value and value > 0 and value < 100 then value = value * 1000 end -- seconds
  if value and value >= 500 and value <= 60000 then return value end
  return D.FALLBACK_EXHAUST[words] or 2000
end
function D.manaCost(words)
  local data = clientSpell(words)
  return tonumber(data and data.mana) or 0
end

local function inPz()
  if type(isInPz) == "function" then
    local ok, value = pcall(isInPz)
    if ok then return value == true end
  end
  local ok, states = pcall(function() return player:getStates() end)
  local pz = PlayerStates and PlayerStates.Pz or 16384
  return ok and math.floor((tonumber(states) or 0) / pz) % 2 == 1
end

local function skullAllows()
  local ok, skull = pcall(function() return player:getSkull() end)
  skull = ok and tonumber(skull) or 0
  local white, red, black = SkullWhite or 3, SkullRed or 4, SkullBlack or 5
  return skull == white or skull == red or skull == black
end

local function currentMana()
  local ok, value = pcall(function() return player:getMana() end)
  return ok and tonumber(value) or tonumber(mana and mana()) or 0
end
local function manaPercent()
  local ok, value = pcall(manapercent)
  return ok and tonumber(value) or 100
end
local function healthPercent()
  local ok, value = pcall(hppercent)
  return ok and tonumber(value) or 100
end

local function spectators()
  local ok, list = pcall(function() return getSpectators(false) end)
  return ok and type(list) == "table" and list or {}
end

-- A player who hit you in the last 10 s (server message) or that the client marks with the
-- attack square. Allies never count.
local function isAggressor(creature, name, time)
  local key = name:lower()
  local at = state.aggressors[key]
  if at and time >= at and time - at <= D.AGGRESSOR_MS then return true end
  local ok, square = pcall(function() return creature:isTimedSquareVisible() end)
  return ok and square == true
end

-- Monsters and attacking players inside the area (rows 3,3,2,1 like exura gran mas res).
function D.drainCount(list)
  local ok, me = pcall(function() return player:getPosition() end)
  if not ok or not me then return 0, 0 end
  local monsters, players = 0, 0
  local time = clock()
  for _, creature in ipairs(list or spectators()) do
    local okPos, pos = pcall(function() return creature:getPosition() end)
    local okHp, hp = pcall(function() return creature:getHealthPercent() end)
    if okPos and pos and pos.z == me.z and (not okHp or (tonumber(hp) or 0) > 0) then
      local dy = math.abs(pos.y - me.y)
      local width = D.DRAIN_ROWS[dy + 1]
      if width and math.abs(pos.x - me.x) <= width then
        local okMonster, monster = pcall(function() return creature:isMonster() end)
        local okPlayer, enemy = pcall(function() return creature:isPlayer() and not creature:isLocalPlayer() end)
        local okName, name = pcall(function() return creature:getName() end)
        if okMonster and monster then
          monsters = monsters + 1
        elseif okPlayer and enemy and okName and type(name) == "string" and isAggressor(creature, name, time) and
            not D.isFriendly(creature, name) then
          players = players + 1
        end
      end
    end
  end
  return monsters, players
end

-- "You lose 120 hitpoints due to an attack by Name." (also mana): remember who hit you.
function D.onTextMessage(text)
  if type(text) ~= "string" then return end
  local name = text:match("due to an attack by (.-)%.%s*$")
  if not name or name == "" then return end
  local lowerName = name:lower()
  if lowerName:sub(1, 2) == "a " or lowerName:sub(1, 3) == "an " then return end -- a monster
  state.aggressors[lowerName] = clock()
end
if type(onTextMessage) == "function" then
  onTextMessage(function(mode, text) pcall(D.onTextMessage, text) end)
end

-- Never drain a friend, whatever the Exura source boxes say.
function D.isFriendly(creature, name)
  local ok, party = pcall(function() return creature:isPartyMember() end)
  if ok and party then return true end
  if HelperPartyContext and type(HelperPartyContext.isMember) == "function" then
    local okMember, member = pcall(HelperPartyContext.isMember, name)
    if okMember and member then return true end
  end
  if PlayerList then
    for _, key in ipairs({"isFriend", "isGuildMember"}) do
      if type(PlayerList[key]) == "function" then
        local okList, listed = pcall(PlayerList[key], name)
        if okList and listed then return true end
      end
    end
  end
  return false
end

local function isAlly(creature, name)
  if config.party then
    local ok, party = pcall(function() return creature:isPartyMember() end)
    if ok and party then return true end
    if HelperPartyContext and type(HelperPartyContext.isMember) == "function" then
      local okMember, member = pcall(HelperPartyContext.isMember, name)
      if okMember and member then return true end
    end
  end
  if config.guild and PlayerList and type(PlayerList.isGuildMember) == "function" then
    local ok, member = pcall(PlayerList.isGuildMember, name)
    if ok and member then return true end
  end
  if config.friends and PlayerList and type(PlayerList.isFriend) == "function" then
    local ok, friend = pcall(PlayerList.isFriend, name)
    if ok and friend then return true end
  end
  return false
end

-- Allies on screen and on this floor, the one boosted longest ago first.
function D.allies(list)
  local ok, me = pcall(function() return player:getPosition() end)
  if not ok or not me then return {} end
  local result = {}
  for _, creature in ipairs(list or spectators()) do
    local okPlayer, isPlayer = pcall(function() return creature:isPlayer() and not creature:isLocalPlayer() end)
    local okName, name = pcall(function() return creature:getName() end)
    local okPos, pos = pcall(function() return creature:getPosition() end)
    local okHp, hp = pcall(function() return creature:getHealthPercent() end)
    if okPlayer and isPlayer and okName and type(name) == "string" and okPos and pos and pos.z == me.z and
        math.abs(pos.x - me.x) <= 7 and math.abs(pos.y - me.y) <= 5 and (not okHp or (tonumber(hp) or 0) > 0) and
        isAlly(creature, name) then
      result[#result + 1] = {name = name, key = lower(name), hp = okHp and tonumber(hp) or 100,
        last = state.lastAlly[lower(name)] or -math.huge}
    end
  end
  table.sort(result, function(a, b)
    if a.last ~= b.last then return a.last < b.last end
    return a.key < b.key
  end)
  return result
end

local function ready(words, time)
  return time >= (state.readyAt[words] or 0)
end

local function cast(words, target, time)
  local text = target and (words .. ' "' .. target .. '"') or words
  local ok = pcall(say, text)
  if not ok then return false end
  state.pending = {words = words, target = target and lower(target) or nil, at = time}
  return true
end

-- One decision every macro tick (200 ms). Returns what it did, for the panel and the tests.
function D.tick()
  local time = clock()
  if not D.isPazzur() then D.status = "Solo en Pazzur Ravnica."; return "server" end
  if not isDruid() then D.status = "Solo para druid."; return "vocation" end
  local pending = state.pending
  if pending then
    if time - pending.at < D.CONFIRM_MS then return "pending" end
    -- No echo: exhausted, out of range or not allowed. Try again a little later.
    state.pending = nil
    state.retryAt = time + D.RETRY_MS
    if pending.target then
      -- The next ally gets the turn; after 3 misses this one waits 10 s.
      local failures = (state.failures[pending.target] or 0) + 1
      state.failures[pending.target] = failures
      state.skipUntil[pending.target] = time + (failures >= 3 and D.PER_PLAYER or 3000)
      if failures >= 3 then state.failures[pending.target] = 0 end
    end
  end
  if time < state.retryAt then return "retry" end
  local list = spectators()

  if config.manaDrain and ready(D.DRAIN, time) and not inPz() and currentMana() >= D.manaCost(D.DRAIN) then
    local monsters, players = D.drainCount(list)
    if config.drainPlayers and players >= 1 then
      -- Being attacked by players: drain them whatever your own mana.
      D.status = "Mana Drain: " .. players .. " jugador(es) atacandote"
      if cast(D.DRAIN, nil, time) then return "drain-pvp" end
    elseif manaPercent() < config.drainMana and monsters >= config.drainMonsters then
      D.status = "Mana Drain: " .. monsters .. " monstruos"
      if cast(D.DRAIN, nil, time) then return "drain" end
    end
  end

  if config.allies then
    local words = config.allySpell
    if not skullAllows() then D.status = "Exura a aliados: falta skull blanca."; return "skull" end
    if not ready(words, time) then return "cooldown" end
    if healthPercent() < 50 then D.status = "Primero tu vida."; return "self" end
    if currentMana() < D.manaCost(words) then D.status = "Sin mana para " .. words .. "."; return "mana" end
    local allies = D.allies(list)
    for _, ally in ipairs(allies) do
      -- Healing first: a hurt ally is the Friend Healer's.
      if ally.hp < 60 then D.status = ally.name .. " herido: primero curar."; return "heal" end
    end
    for _, ally in ipairs(allies) do
      if time - ally.last >= D.PER_PLAYER and time >= (state.skipUntil[ally.key] or 0) then
        D.status = words .. " -> " .. ally.name
        if cast(words, ally.name, time) then return "ally" end
      end
    end
    D.status = #allies == 0 and "Sin aliados en pantalla." or "Aliados al dia; espera 10 s por jugador."
  end
  return "idle"
end

-- The server echoes a cast spell's words: that is the confirmation on 8.60.
function D.onTalk(name, text)
  local okName, own = pcall(function() return player:getName() end)
  if not okName or name ~= own or type(text) ~= "string" then return end
  local time = clock()
  local said = lower(text):gsub("^%s+", ""):gsub("%s+$", "")
  if said == D.DRAIN then
    state.readyAt[D.DRAIN] = time + D.exhaust(D.DRAIN)
    if state.pending and state.pending.words == D.DRAIN then state.pending = nil end
    return
  end
  local words, target = said:match('^(exura %a+)%s+"(.-)"%s*$')
  if words and D.ALLY_SPELLS[words] then
    state.readyAt[words] = time + D.exhaust(words)
    state.lastAlly[target] = time
    state.failures[target] = 0
    if state.pending and state.pending.words == words then state.pending = nil end
  end
end
if type(onTalk) == "function" then
  onTalk(function(name, level, mode, text) pcall(D.onTalk, name, text) end)
end

-- Once per load on Pazzur: the client's spell table, to check names and cooldowns.
function D.writeSpellList()
  if D.spellListWritten or type(g_resources) ~= "table" or type(g_resources.writeFileContents) ~= "function" then return end
  local base = type(configDir) == "string" and configDir:gsub("\\", "/"):gsub("/+$", "")
  if not base or not base:match("^/bot/[^/]+$") then return end
  local lib = modules and modules.gamelib and modules.gamelib.SpellInfo
  if type(lib) ~= "table" then return end
  local lines = {"Hechizos que trae el cliente (perfil | palabras | nombre | cooldown ms | mana | nivel)"}
  for profileName, profile in pairs(lib) do
    if type(profile) == "table" then
      for spellName, data in pairs(profile) do
        if type(data) == "table" and data.words then
          lines[#lines + 1] = tostring(profileName) .. " | " .. tostring(data.words) .. " | " .. tostring(spellName) .. " | " ..
            tostring(data.exhaustion or data.cooldown) .. " | " .. tostring(data.mana) .. " | " .. tostring(data.level)
        end
      end
    end
  end
  table.sort(lines, function(a, b)
    if a:sub(1, 9) == "Hechizos " then return true end
    if b:sub(1, 9) == "Hechizos " then return false end
    return a < b
  end)
  D.spellListWritten = pcall(function()
    g_resources.makeDir(base .. "/_diagnostics")
    g_resources.writeFileContents(base .. "/_diagnostics/hechizos-cliente.txt", table.concat(lines, "\n"))
  end)
end

-- The script entry's code (Scripts > DruidCustom).
D.SCRIPT_CODE = [=[
-- DruidCustom (Pazzur Ravnica): Mana Drain (exevo mas vor) y exura boost/haste/tempo a aliados.
-- Los ajustes estan en el boton Editar de este script.
macro(200, function()
  if DruidCustom then DruidCustom.tick() end
end)
]=]

-- Settings window, created the first time it is opened.
local window
local SPELL_OPTIONS = {["Exura Boost"] = "exura boost", ["Exura Haste"] = "exura haste", ["Exura Tempo"] = "exura tempo"}
local OPTION_TEXT = {["exura boost"] = "Exura Boost", ["exura haste"] = "Exura Haste", ["exura tempo"] = "Exura Tempo"}
local STYLES = {drainEnabled = "HelperThemeCheck", drainPlayers = "HelperThemeCheck", alliesEnabled = "HelperThemeCheck", party = "HelperThemeCheck",
  guild = "HelperThemeCheck", friends = "HelperThemeCheck", drainMana = "HelperThemeSpin", drainMonsters = "HelperThemeSpin",
  allySpell = "HelperThemeCombo", drainManaLabel = "HelperThemeLabel", drainMonstersLabel = "HelperThemeLabel",
  allySpellLabel = "HelperThemeLabel", sourcesLabel = "HelperThemeLabel", hint = "HelperThemeLabel",
  status = "HelperThemeLabel", middle = "HelperThemeDivider", separator = "HelperThemeDivider",
  closeButton = "HelperThemeButton"}

local function bindCheck(widget, key)
  widget:setChecked(config[key] == true)
  widget.onClick = function(changed)
    config[key] = not config[key]
    changed:setChecked(config[key])
  end
end
local function bindSpin(widget, key)
  widget:setValue(tonumber(config[key]) or 0)
  widget.onValueChange = function(_, value)
    local number = tonumber(value)
    if number then config[key] = number end
  end
end

function D.openSettings()
  if not window then
    local ok, created = pcall(function() return UI.createWindow("DruidCustomWindow", rootWidget) end)
    if not ok or not created then return false end
    window = created
    if HelperAppearance and type(HelperAppearance.track) == "function" then
      pcall(HelperAppearance.track, window, "HelperThemeWindow")
      for id, style in pairs(STYLES) do
        if window[id] then pcall(HelperAppearance.track, window[id], style) end
      end
    end
    bindCheck(window.drainEnabled, "manaDrain")
    bindCheck(window.drainPlayers, "drainPlayers")
    bindSpin(window.drainMana, "drainMana")
    bindSpin(window.drainMonsters, "drainMonsters")
    bindCheck(window.alliesEnabled, "allies")
    bindCheck(window.party, "party")
    bindCheck(window.guild, "guild")
    bindCheck(window.friends, "friends")
    window.allySpell:setOption(OPTION_TEXT[config.allySpell] or "Exura Boost")
    window.allySpell.onOptionChange = function(widget)
      local option = widget:getCurrentOption()
      config.allySpell = option and SPELL_OPTIONS[option.text] or "exura boost"
    end
    window.closeButton.onClick = function() window:hide() end
    macro(500, function()
      if window and window:isVisible() then window.status:setText(tostring(D.status or "-")) end
    end)
  end
  window:show()
  window:raise()
  window:focus()
  if D.isPazzur() then pcall(D.writeSpellList) end
  return true
end

if D.isPazzur() then schedule(3000, function() pcall(D.writeSpellList) end) end
