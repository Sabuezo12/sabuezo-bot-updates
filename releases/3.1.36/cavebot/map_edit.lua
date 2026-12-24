-- Editar la ruta sobre el mapa (2026-12-21).
--
-- Clic derecho en una casilla del juego: el menu normal trae "Ruta: editar aqui..." mientras
-- "Ver waypoints" esta encendido o se esta grabando. Abre un menu con los waypoints de esa
-- casilla (ir a la fila, Stand/Goto, mover, borrar) y para agregar ahi Goto, Stand, Use,
-- Use with, Clear tile u Open doors. Lo nuevo va debajo de la fila marcada, como en el editor.
-- "Mover": el siguiente clic izquierdo en el mapa elige la casilla nueva (Esc cancela).
-- Ctrl+Shift + clic izquierdo en una casilla abre el menu directo, con cualquier ruta cargada
-- (Ctrl+Shift + clic derecho es del Follow: el lider usa un objeto). Con Classic control el menu
-- del juego, donde tambien esta la entrada, sale con Ctrl + clic derecho.
RinoMapEdit = {}
local M = RinoMapEdit
local HOOK_CATEGORY, HOOK_NAME = "RinoBot", "Ruta: editar aqui..."
local alive = true
local moving = nil -- {row=, at=}

local function list() return CaveBot and CaveBot.actionList end
local function live(w) return w and not (w.isDestroyed and w:isDestroyed()) end
local function say(text)
  if type(RinoConsole) == "table" and type(RinoConsole.log) == "function" then
    pcall(RinoConsole.log, "info", "CaveBot", text)
  end
  pcall(function() modules.game_textmessage.displayStatusMessage(text) end)
end
local function key(p) return p.x .. "," .. p.y .. "," .. p.z end

-- Campos de la posicion dentro del valor de cada accion (como CaveBot.Waypoints.position).
local OFFSET = {["goto"] = 1, zonapz = 1, use = 1, cleartile = 1, opendoors = 1, usewith = 2, poscheck = 3, floorchange = 1}

local function rowPosition(row)
  if not row or not row.action then return nil end
  if CaveBot.Waypoints and CaveBot.Waypoints.position then
    local ok, p = pcall(CaveBot.Waypoints.position, row.action, row.value)
    if ok and p then return p end
  end
  local offset = OFFSET[row.action]
  if not offset or type(row.value) ~= "string" then return nil end
  local f = {}
  for part in (row.value .. ","):gmatch("(.-),") do f[#f + 1] = part end
  local x, y, z = tonumber(f[offset]), tonumber(f[offset + 1]), tonumber(f[offset + 2])
  if x and y and z then return {x = x, y = y, z = z} end
end

local function rowsAt(pos)
  local out, l = {}, list()
  if not l then return out end
  for i = 1, l:getChildCount() do
    local row = l:getChildByIndex(i)
    local p = rowPosition(row)
    if p and p.x == pos.x and p.y == pos.y and p.z == pos.z then out[#out + 1] = {row = row, index = i} end
  end
  return out
end

local function changed()
  if CaveBot.Waypoints and CaveBot.Waypoints.changed then pcall(CaveBot.Waypoints.changed) end
end

-- Lo nuevo va debajo de la fila marcada (o al final), y queda marcado.
local function insert(action, value)
  local l = list()
  if not l then return nil end
  local focused = l:getFocusedChild()
  local index = focused and l:getChildIndex(focused) or l:getChildCount()
  local widget = CaveBot.addAction(action, value)
  if not widget then return nil end
  l:moveChildToIndex(widget, index + 1)
  l:focusChild(widget)
  l:ensureChildVisible(widget)
  if CaveBot.Recorder and CaveBot.Recorder.afterEditorAdd then pcall(CaveBot.Recorder.afterEditorAdd, widget) end
  CaveBot.save()
  changed()
  return widget
end

local function withPosition(row, pos)
  local offset = OFFSET[row.action]
  if not offset then return nil end
  local f = {}
  for part in (tostring(row.value) .. ","):gmatch("(.-),") do f[#f + 1] = part end
  if #f < offset + 2 then return nil end
  f[offset], f[offset + 1], f[offset + 2] = tostring(pos.x), tostring(pos.y), tostring(pos.z)
  return table.concat(f, ",")
end

local function label(entry)
  local row = entry.row
  local kind = row.action
  if kind == "goto" and CaveBot.IsStand and CaveBot.IsStand(row.value) then kind = "stand" end
  return "#" .. entry.index .. " " .. kind
end

local function rowMenu(menu, entry)
  local row, prefix = entry.row, label(entry)
  menu:addOption(prefix .. ": ir a la fila", function()
    if not live(row) then return end
    list():focusChild(row)
    list():ensureChildVisible(row)
  end)
  if row.action == "goto" then
    local p = rowPosition(row)
    local base = p and key(p)
    if base and CaveBot.IsStand and CaveBot.IsStand(row.value) then
      menu:addOption(prefix .. ": convertir en Goto (cerca, 3 sqm)", function()
        if live(row) then CaveBot.editAction(row, "goto", base .. ",3"); CaveBot.save(); changed() end
      end)
    elseif base then
      menu:addOption(prefix .. ": convertir en Stand (casilla exacta)", function()
        if live(row) then CaveBot.editAction(row, "goto", base .. ",0"); CaveBot.save(); changed() end
      end)
    end
  end
  if OFFSET[row.action] then
    menu:addOption(prefix .. ": mover (clic en la casilla nueva)", function()
      if not live(row) then return end
      moving = {row = row, at = tonumber(now) or 0}
      say("Mover waypoint " .. entry.index .. ": clic izquierdo en la casilla nueva (Esc cancela).")
    end)
  end
  menu:addOption(prefix .. ": borrar", function()
    if not live(row) then return end
    row:destroy()
    CaveBot.save()
    changed()
    say("Waypoint " .. entry.index .. " borrado.")
  end)
end

function M.menu(pos, mousePos)
  if not alive or not pos or not list() then return end
  local menu = g_ui.createWidget("PopupMenu")
  menu:setGameMenu(true)
  local rows = rowsAt(pos)
  for i = 1, math.min(#rows, 4) do
    rowMenu(menu, rows[i])
    menu:addSeparator()
  end
  local here = key(pos)
  menu:addOption("Agregar Goto aqui", function() insert("goto", here .. ",3") end)
  menu:addOption("Agregar Stand aqui", function()
    if CaveBot.Editor and CaveBot.Editor.markStand then CaveBot.Editor.markStand(pos); changed()
    else insert("goto", here .. ",0") end
  end)
  menu:addOption("Agregar Use aqui", function() insert("use", here) end)
  menu:addOption("Agregar Use with aqui...", function()
    if not (CaveBot.Editor and CaveBot.Editor.edit) then return insert("usewith", "itemId," .. here) end
    CaveBot.Editor.edit("usewith", "itemId," .. here, function(action, value) insert(action, value) end)
  end)
  if CaveBot.Actions.cleartile then menu:addOption("Agregar Clear tile aqui", function() insert("cleartile", here) end) end
  if CaveBot.Actions.opendoors then menu:addOption("Agregar Open doors aqui", function() insert("opendoors", here) end) end
  menu:display(mousePos or g_window.getMousePosition())
end

local function shown()
  if not alive or not g_game.isOnline() or not list() then return false end
  local recording = CaveBot.Recorder and CaveBot.Recorder.isOn and CaveBot.Recorder.isOn()
  return storage.rinoWaypointPreview == true or recording == true
end

local function thingPosition(...)
  for i = 1, select("#", ...) do
    local thing = select(i, ...)
    if thing and thing.getPosition then
      local ok, p = pcall(thing.getPosition, thing)
      if ok and p and p.x and p.x < 65535 then return p end
    end
  end
end

-- Entrada en el menu del clic derecho del juego.
do
  local gi = modules and modules.game_interface
  if gi and type(gi.addMenuHook) == "function" then
    gi.addMenuHook(HOOK_CATEGORY, HOOK_NAME,
      function(menuPosition, lookThing, useThing, creatureThing)
        if not alive then return end
        local pos = thingPosition(lookThing, useThing, creatureThing)
        if pos then pcall(M.menu, pos, menuPosition) end
      end,
      function(menuPosition, lookThing, useThing, creatureThing)
        local ok, yes = pcall(function() return shown() and thingPosition(lookThing, useThing, creatureThing) ~= nil end)
        return ok and yes == true
      end)
    local function unhook()
      alive = false
      if type(gi.removeMenuHook) == "function" then pcall(gi.removeMenuHook, HOOK_CATEGORY, HOOK_NAME) end
    end
    if RinoRam and type(RinoRam.onClose) == "function" then RinoRam.onClose(unhook) end
  end
end

-- "Mover": el siguiente clic izquierdo en el mapa elige la casilla.
-- Ctrl+Shift + clic izquierdo: menu de la ruta directo en esa casilla.
local function ctrlShift()
  local kb = g_keyboard
  if type(kb) ~= "table" then return false end
  local function pressed(name)
    if type(kb[name]) ~= "function" then return false end
    local ok, value = pcall(kb[name])
    return ok and value == true
  end
  return pressed("isCtrlPressed") and pressed("isShiftPressed") and not pressed("isAltPressed")
end
local function available()
  return alive and g_game.isOnline() and list() ~= nil
end
local function tileAt(widget, mousePos)
  local ok, pos = pcall(function()
    local tile = widget:getTile(mousePos)
    if tile then return tile:getPosition() end
    return widget:getPosition(mousePos)
  end)
  if ok and type(pos) == "table" and pos.x then return pos end
end
-- The press is ours: the map must not walk or use on the release that follows.
local function swallowRelease(widget)
  pcall(function() widget:blockNextMouseRelease() end)
end
local function mapPanel()
  local gi = modules and modules.game_interface
  if not gi then return nil end
  if type(gi.getMapPanel) == "function" then
    local ok, value = pcall(gi.getMapPanel)
    if ok and value then return value end
  end
  return gi.gameMapPanel
end

do
  local map = mapPanel()
  if map and RootHooks and type(RootHooks.wrap) == "function" then
    RootHooks.wrap(map, "onMousePress", function(previous, widget, mousePos, button)
      if alive and not moving and button == (MouseLeftButton or 1) and ctrlShift() then
        local ok, yes = pcall(available)
        local pos = ok and yes and tileAt(widget, mousePos)
        if pos then
          swallowRelease(widget)
          pcall(M.menu, pos, mousePos)
          return true
        end
      end
      if alive and moving and button == (MouseLeftButton or 1) then
        local job = moving
        moving = nil
        local ok = pcall(function()
          local t = tonumber(now) or 0
          if t - job.at > 30000 or not live(job.row) then return end
          local pos = tileAt(widget, mousePos)
          if not pos then return end
          local value = withPosition(job.row, pos)
          if not value then return end
          CaveBot.editAction(job.row, job.row.action, value)
          CaveBot.save()
          changed()
          say("Waypoint movido a " .. key(pos) .. ".")
        end)
        swallowRelease(widget)
        if ok then return true end
        return true
      end
      if previous then return previous(widget, mousePos, button) end
      return false
    end)
  end
end

onKeyDown(function(keys)
  if moving and keys == "Escape" then
    moving = nil
    say("Mover waypoint: cancelado.")
  end
end)

M.rowsAt = rowsAt
M.withPosition = withPosition
M.insert = insert
