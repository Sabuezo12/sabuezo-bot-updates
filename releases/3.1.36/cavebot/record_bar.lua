-- Barra flotante de grabacion de ruta (2026-12-21).
--
-- Aparece sola con "Grabar ruta ON" y se va al detener: asi se puede grabar con el Helper
-- minimizado. Seis acciones fijas, "Mas acciones" con todas las demas, Deshacer y Detener.
-- Los botones pulsan los mismos botones del editor (cavebot/editor.lua), con sus dialogos y el
-- Stand automatico de la grabadora. Mientras graba, "Ver waypoints" se enciende solo y al
-- detener vuelve a como estaba. Hotkeys: vBot/custom_hotkeys.lua (Hotkeys > Funcion).
RinoRecordBar = {}
local Bar = RinoRecordBar
local FIXED = {
  {"buysupplies", "Buy supplies"}, {"label", "Label"}, {"supplycheck", "Check supplies"},
  {"bank", "Bank"}, {"stand", "Stand"}, {"setprofile", "Set profile"},
}
-- Botones del editor que no agregan acciones: no van en "Mas acciones".
local NOT_ACTIONS = {["Revisar ruta"] = true, ["move up"] = true, edit = true, ["move down"] = true, remove = true}
local rootWidget = g_ui.getRootWidget()
local window, pollToken, blink = nil, 0, false

-- Una barra de la carga anterior del bot (sus botones apuntan a un bot que ya no existe).
do
  local old = rootWidget:recursiveGetChildById("rinoRecordBar")
  if old then pcall(function() old:destroy() end) end
end

storage.rinoRecordBar = type(storage.rinoRecordBar) == "table" and storage.rinoRecordBar or {}
local saved = storage.rinoRecordBar

-- Colores propios (no dependen del tema del Helper): fondo oscuro, botones planos con una
-- franja del color de cada accion, Detener en rojo.
local STYLES = [[
RinoRecButton < UIButton
  height: 26
  font: verdana-11px-rounded
  color: #dfe8ee
  text-align: center
  background-color: #1c2830
  border-width: 1
  border-color: #2b3c47
  $hover !disabled:
    background-color: #253641
    border-color: #41606f
    color: #ffffff
  $pressed:
    background-color: #142028

RinoRecQuiet < RinoRecButton
  background-color: #151f25
  color: #b9c7cf

RinoRecStop < RinoRecButton
  background-color: #6a2230
  border-color: #8f3344
  color: #ffffff
  $hover !disabled:
    background-color: #82293b
    border-color: #b04257
  $pressed:
    background-color: #561b27

RinoRecStripe < UIWidget
  width: 3
  phantom: true
  anchors.left: parent.left
  anchors.top: parent.top
  anchors.bottom: parent.bottom
  margin: 1
]]

local UI_SOURCE = [[
UIWindow
  id: rinoRecordBar
  size: 360 162
  background-color: #10181df2
  border-width: 1
  border-color: #2b3b45
  padding: 10
  focusable: true

  UIWidget
    id: dot
    size: 8 8
    anchors.left: parent.left
    anchors.top: parent.top
    margin-top: 4
    background-color: #ff4d5e
    phantom: true

  Label
    id: title
    text: GRABANDO
    font: verdana-11px-rounded
    color: #ff6b78
    anchors.left: dot.right
    anchors.top: parent.top
    margin-left: 7
    text-auto-resize: true
    phantom: true

  Label
    id: route
    font: verdana-11px-rounded
    color: #dbe5ea
    anchors.left: title.right
    anchors.top: parent.top
    margin-left: 8
    text-auto-resize: true
    phantom: true

  Label
    id: count
    font: verdana-11px-rounded
    color: #9fdcff
    background-color: #1f3340
    anchors.right: parent.right
    anchors.top: parent.top
    margin-top: -2
    text-auto-resize: true
    text-offset: 0 1
    padding: 1 7 1 7
    phantom: true

  Label
    id: last
    font: verdana-11px-rounded
    color: #7d929d
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: title.bottom
    margin-top: 5
    height: 14
    phantom: true

  UIWidget
    id: separator
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: last.bottom
    margin-top: 7
    height: 1
    background-color: #26353e
    phantom: true

  Panel
    id: row1
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: separator.bottom
    margin-top: 8
    height: 26
    layout:
      type: horizontalBox
      spacing: 6

  Panel
    id: row2
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: row1.bottom
    margin-top: 6
    height: 26
    layout:
      type: horizontalBox
      spacing: 6

  Panel
    id: row3
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: row2.bottom
    margin-top: 8
    height: 26
    layout:
      type: horizontalBox
      spacing: 6
]]
local BUTTON_W = 109 -- (360 - 2*10 de margen - 2*6 de espacio) / 3

local function live(w) return w and not (w.isDestroyed and w:isDestroyed()) end
local function editorButton(action)
  local buttons = CaveBot.Editor and CaveBot.Editor.buttons
  local b = buttons and buttons[action]
  if live(b) and type(b.onClick) == "function" then return b end
end
local function press(action)
  if CaveBot.isOn and CaveBot.isOn() then warn("Apaga el CaveBot para editar la ruta.") return end
  local b = editorButton(action)
  if not b then warn("Grabar ruta: la accion '" .. action .. "' no esta disponible.") return end
  b.onClick(b)
  Bar.update()
end

local function button(style, parent, text, onClick, tooltip, stripeColor)
  local b = g_ui.createWidget(style, parent)
  b:setText(text)
  b:setWidth(BUTTON_W)
  b.onClick = onClick
  if tooltip then b:setTooltip(tooltip) end
  if stripeColor then
    local stripe = g_ui.createWidget("RinoRecStripe", b)
    if not pcall(stripe.setBackgroundColor, stripe, stripeColor) then stripe:setBackgroundColor("#8fa3ad") end
  end
  return b
end

local stylesReady = false
local function build()
  if live(window) then return window end
  if not stylesReady then
    local ok, err = pcall(g_ui.importStyleFromString, STYLES)
    if not ok then warn("Barra de grabacion: estilos: " .. tostring(err)) return nil end
    stylesReady = true
  end
  window = g_ui.loadUIFromString(UI_SOURCE, rootWidget)
  if not window then return nil end
  for i, entry in ipairs(FIXED) do
    local action, caption = entry[1], entry[2]
    local source = editorButton(action)
    local color = source and source:getColor() or "#8fa3ad"
    button("RinoRecButton", i <= 3 and window.row1 or window.row2, caption, function() press(action) end,
      "Agrega " .. caption .. " (igual que el boton del editor).", color)
  end
  button("RinoRecQuiet", window.row3, "Mas acciones", function(w)
    local p = w:getPosition()
    Bar.menu(p and {x = p.x, y = p.y + w:getHeight()} or nil)
  end, "Todas las demas acciones del editor.")
  button("RinoRecQuiet", window.row3, "Deshacer", function() Bar.undo() end,
    "Borra el ultimo waypoint o accion de la ruta.")
  button("RinoRecStop", window.row3, "Detener", function() Bar.stop() end,
    "Termina de grabar y guarda la ruta.")
  window.onEscape = function() return true end
  return window
end

local function place()
  local size = rootWidget:getSize()
  local width, height = window:getWidth(), window:getHeight()
  local x = tonumber(saved.x) or math.floor((size.width - width) / 2)
  local y = tonumber(saved.y) or 60
  x = math.max(0, math.min(x, size.width - width))
  y = math.max(0, math.min(y, size.height - height))
  window:setPosition({x = x, y = y})
end

function Bar.update()
  if not live(window) or not window:isVisible() then return end
  local list = CaveBot.actionList
  local count = list and list:getChildCount() or 0
  local route = CaveBot.getCurrentProfile and CaveBot.getCurrentProfile() or "?"
  window.route:setText(tostring(route))
  window.count:setText(count .. (count == 1 and " accion" or " acciones"))
  local last = list and list:getLastChild()
  if not window.last.undoText then
    window.last:setText(last and ("Ultimo: " .. tostring(last:getText())) or "Todavia no hay waypoints: camina para empezar.")
  end
  local pos = window:getPosition()
  if pos and (pos.x ~= saved.x or pos.y ~= saved.y) then saved.x, saved.y = pos.x, pos.y end
end

local function poll(token)
  if token ~= pollToken or not live(window) or not window:isVisible() then return end
  blink = not blink
  pcall(function() window.dot:setOpacity(blink and 1 or 0.25) end)
  pcall(Bar.update)
  schedule(500, function() poll(token) end)
end

-- "Ver waypoints" encendido mientras se graba; al detener vuelve a como estaba.
local function waypoints() return CaveBot.Waypoints and type(CaveBot.Waypoints.setEnabled) == "function" and CaveBot.Waypoints end
local function waypointsOn()
  local W = waypoints()
  if not W or W.isEnabled() then return end
  saved.waypointsAuto = true
  pcall(W.setEnabled, true)
end
local function waypointsRestore()
  if not saved.waypointsAuto then return end
  saved.waypointsAuto = nil
  local W = waypoints()
  if W then pcall(W.setEnabled, false) end
end
-- Una recarga a mitad de grabacion termina la grabacion: lo encendido por ella se apaga.
schedule(1500, function()
  if not (CaveBot.Recorder and CaveBot.Recorder.isOn and CaveBot.Recorder.isOn()) then waypointsRestore() end
end)

function Bar.show()
  if not build() then return end
  place()
  window:show()
  window:raise()
  window.last.undoText = nil
  waypointsOn()
  pollToken = pollToken + 1
  poll(pollToken)
end

function Bar.hide()
  pollToken = pollToken + 1
  if live(window) then
    pcall(Bar.update)
    window:hide()
  end
  waypointsRestore()
end

function Bar.undo()
  if not (CaveBot.Recorder and CaveBot.Recorder.undo) then return end
  if CaveBot.isOn and CaveBot.isOn() then return end
  local removed = CaveBot.Recorder.undo()
  if live(window) then
    window.last.undoText = true
    window.last:setText(removed and ("Deshecho: " .. removed) or "No hay nada que deshacer.")
    schedule(2500, function() if live(window) then window.last.undoText = nil; pcall(Bar.update) end end)
  end
  pcall(Bar.update)
end

function Bar.stop()
  if CaveBot.Recorder and CaveBot.Recorder.isOn() and CaveBot.Recorder.toggleUi then
    CaveBot.Recorder.toggleUi()
  else
    Bar.hide()
  end
end

-- Menu con todas las acciones del editor, en su orden. pos: donde abrirlo (por defecto, el raton).
function Bar.menu(pos)
  if CaveBot.isOn and CaveBot.isOn() then warn("Apaga el CaveBot para editar la ruta.") return end
  local items = {}
  for action, b in pairs(CaveBot.Editor and CaveBot.Editor.buttons or {}) do
    if live(b) and not NOT_ACTIONS[action] and type(b.onClick) == "function" then
      items[#items + 1] = {action = action, text = b:getText(), rank = b.caveRank or 9999}
    end
  end
  if #items == 0 then return end
  table.sort(items, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.text < b.text
  end)
  local menu = g_ui.createWidget("PopupMenu")
  menu:setGameMenu(true)
  for _, item in ipairs(items) do
    menu:addOption(item.text, function() press(item.action) end)
  end
  menu:display(pos or g_window.getMousePosition())
end

-- Aparece y se va con la grabacion, la encienda quien la encienda.
do
  local baseEnable, baseDisable = CaveBot.Recorder.enable, CaveBot.Recorder.disable
  CaveBot.Recorder.enable = function(...)
    local result = baseEnable(...)
    local ok, err = pcall(Bar.show)
    if not ok then warn("Barra de grabacion: " .. tostring(err)) end
    return result
  end
  CaveBot.Recorder.disable = function(...)
    pcall(Bar.hide)
    return baseDisable(...)
  end
end
