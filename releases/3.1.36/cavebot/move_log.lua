-- Registro de quien mueve al personaje (2026-12-21).
--
-- Cada vez que cambia el sistema que mueve al personaje se anota (Huida PvP, Antitrap, PushMax,
-- Party Support, Teamhunt, Follow, TargetBot, PlayerBlocker, CaveBot o a mano). Tambien si el
-- CaveBot lleva 10 s encendido sin moverse. En la consola solo salen los cambios poco comunes
-- (no el ir y venir normal entre CaveBot y TargetBot); todo queda en
-- _diagnostics/movement-<personaje>.json (ultimos 300 eventos) para revisar fallos.
RinoMoveLog = {}
local L = RinoMoveLog
local MAX_EVENTS, STILL_MS, SAVE_MS = 300, 10000, 20000
local folder = type(configDir) == "string" and configDir or
  ("/bot/" .. modules.game_bot.contentsPanel.config:getCurrentOption().text)
local events, dirty = {}, false
local lastOwner, lastMoveAt, stillLogged = nil, tonumber(now) or 0, false
local ROUTINE = {CaveBot = true, TargetBot = true, ["sin sistema"] = true}

local function call(t, name, ...)
  local f = t and t[name]
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f, ...)
  return ok and v == true
end

local function waypoint()
  local list = CaveBot and CaveBot.actionList
  local row = list and list:getFocusedChild()
  if not row then return "" end
  return " | waypoint " .. tostring(list:getChildIndex(row)) .. " (" .. tostring(row.action) .. ":" .. tostring(row.value) .. ")"
end

-- Quien tiene el movimiento ahora, del mas fuerte al mas comun.
function L.owner()
  local flee = CaveBot and CaveBot.Flee
  if call(flee, "isEscaping") then return "Huida PvP" end
  if call(TargetBot and TargetBot.Antitrap, "ownsMovement") then return "Antitrap" end
  if call(PushMax, "ownsMovement") then return "PushMax" end
  if call(HelperPartySupport, "ownsMovement") then return "Party Support" end
  if call(TargetBot and TargetBot.TeamHunt, "blocksCave") then return "Teamhunt" end
  if call(ComboFollowCombat, "isRestocking") then return "Follow (refill)" end
  if call(ComboFollowCombat, "isFollowing") then return "Follow" end
  if call(CaveBot and CaveBot.AutoExplorer, "isOn") then return "Auto Explorer" end
  local caveOn = call(CaveBot, "isOn")
  if caveOn and call(TargetBot, "isActive") then return "TargetBot" end
  if caveOn and call(CaveBot.PlayerBlocker, "isActive") then return "PlayerBlocker" end
  if caveOn then return "CaveBot" end
  return "sin sistema"
end

local function stamp() return os.date("%H:%M:%S") end
local function here()
  local p = player and player:getPosition()
  return p and (p.x .. "," .. p.y .. "," .. p.z) or "?"
end

local function add(text, console)
  events[#events + 1] = stamp() .. " " .. text
  if #events > MAX_EVENTS then table.remove(events, 1) end
  dirty = true
  if console and type(RinoConsole) == "table" and type(RinoConsole.log) == "function" then
    pcall(RinoConsole.log, "info", "Movimiento", text)
  end
end
L.add = add

local function noteMove()
  local owner = L.owner()
  if owner ~= lastOwner then
    local from = lastOwner or "inicio"
    lastOwner = owner
    local caveOn = call(CaveBot, "isOn")
    -- caminar a mano con el CaveBot encendido tambien es raro
    local console = not (ROUTINE[owner] and ROUTINE[from] ~= nil or from == "inicio") or (owner == "sin sistema" and caveOn)
    add(from .. " -> " .. owner .. " en " .. here() .. waypoint(), console)
  end
end

onPlayerPositionChange(function(newPos, oldPos)
  lastMoveAt, stillLogged = tonumber(now) or 0, false
  pcall(noteMove)
end)

macro(1000, function()
  local t = tonumber(now) or 0
  if call(CaveBot, "isOn") and not stillLogged and t - lastMoveAt >= STILL_MS then
    stillLogged = true
    local owner = L.owner()
    if owner ~= "TargetBot" then
      add("Quieto " .. math.floor((t - lastMoveAt) / 1000) .. " s con el CaveBot encendido (" .. owner .. ") en " .. here() .. waypoint(), true)
    end
  end
end)

local function save()
  if not dirty or not (g_resources and json) then return end
  dirty = false
  pcall(function()
    local name = player and player:getName() or "?"
    g_resources.makeDir(folder .. "/_diagnostics")
    g_resources.writeFileContents(folder .. "/_diagnostics/movement-" .. name:gsub("[^%w]", "_") .. ".json",
      json.encode({character = name, saved = os.date("%Y-%m-%d %H:%M:%S"), events = events}, 2))
  end)
end
L.save = save
local function saveLoop() save(); schedule(SAVE_MS, saveLoop) end
schedule(SAVE_MS, saveLoop)
