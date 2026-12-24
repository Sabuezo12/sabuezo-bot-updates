setDefaultTab("Tools")
UI.Separator()

local panelName = "RecogeTodo"

-- 1. Inicializar almacenamiento seguro
if not storage[panelName] then
  storage[panelName] = {
    enabled = false,
    lootItems = {}
  }
end

local config = storage[panelName]
if not config.lootItems then config.lootItems = {} end

-- 2. Panel de control (Interruptor y Botón Edit)
local ui = setupUI([[
Panel
  height: 20

  HelperThemePower
    id: title
    anchors.top: parent.top
    anchors.left: parent.left
    text-align: center
    width: 130
    !text: tr('Recoge Todo')

  HelperThemeButton
    id: edit
    anchors.top: prev.top
    anchors.left: prev.right
    anchors.right: parent.right
    margin-left: 3
    height: 18
    text: Edit
]])

-- 3. Panel de Edición
local edit = setupUI([[
Panel
  height: 80
  margin-top: 2

  HelperThemeLabel
    id: itemsLabel
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    text: Items to Loot:
    height: 15

  BotContainer
    id: LootItems
    anchors.top: prev.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 5
    height: 56
    horizontal-scrollbar: false
    vertical-scrollbar: false
]])
edit:hide()

-- 4. Lógica de la interfaz
local showEdit = false
ui.edit.onClick = function(widget)
  showEdit = not showEdit
  edit:setVisible(showEdit)
end

local function setEnabled(enabled)
  config.enabled = enabled == true
  ui.title:setOn(config.enabled)
end

ui.title:setOn(config.enabled)
ui.title.onClick = function(widget)
  setEnabled(not config.enabled)
end

RecogeTodo = {
  isOn = function()
    return config.enabled == true
  end,
  setOn = function()
    return setEnabled(true)
  end,
  setOff = function()
    return setEnabled(false)
  end
}

-- 5. Sincronización de Items
UI.Container(function()
  local currentItems = edit.LootItems:getItems()
  if currentItems then
    config.lootItems = currentItems
  end
end, true, nil, edit.LootItems)

schedule(100, function()
  if edit.LootItems and config.lootItems then
    edit.LootItems:setItems(config.lootItems)
  end
end)

-- 6. Función auxiliar para verificar si un ID está en la lista
local function isLootItem(id)
  for _, item in pairs(config.lootItems) do
    local itemId = type(item) == "table" and item.id or item
    if itemId == id then return true end
  end
  return false
end

-- 7. Macro de Auto Loot (área 3x3)
-- On 8.60 the server moves the TOP movable item of a floor tile, whatever stackpos is sent.
-- Before: a listed item under another item (or one that could not move: full backpack, too
-- heavy) was retried every tick forever and nothing else was picked up. Now only the top item
-- is tried, and an item that stays on its tile after 3 tries waits 3 s while the others go.
local OFFSETS = {{0, 0}, {0, -1}, {1, 0}, {0, 1}, {-1, 0}, {-1, -1}, {1, -1}, {1, 1}, {-1, 1}}
local attempts = {}

local function clock()
  if type(now) == "number" then return now end
  return g_clock and g_clock.millis and g_clock.millis() or 0
end

local function topItem(tile)
  if tile.getTopMoveThing then
    local thing = tile:getTopMoveThing()
    if thing and thing.isItem and thing:isItem() then return thing end
    return nil
  end
  return tile:getItems()[1]
end

macro(150, function()
  if not config.enabled then return end

  local playerPos = pos()
  if not playerPos then return end
  local time = clock()
  for key, entry in pairs(attempts) do
    if time - entry.at > 10000 then attempts[key] = nil end
  end
  -- Give the server time to answer before the same item counts as a new try.
  local ping = g_game.getPing and tonumber(g_game.getPing()) or 0
  local gap = math.max(300, ping + 150)
  for _, offset in ipairs(OFFSETS) do
    local tilePos = {x = playerPos.x + offset[1], y = playerPos.y + offset[2], z = playerPos.z}
    local tile = g_map.getTile(tilePos)
    local item = tile and topItem(tile)
    if item and item:isPickupable() and isLootItem(item:getId()) then
      local key = tilePos.x .. "," .. tilePos.y .. "," .. tilePos.z .. ":" .. item:getId()
      local entry = attempts[key]
      if entry and time - entry.at > 1500 and (entry.skipUntil or 0) <= time then entry = nil end
      if not entry or ((entry.skipUntil or 0) <= time and time - entry.at >= gap) then
        entry = entry or {tries = 0}
        entry.tries = entry.tries + 1
        entry.at = time
        if entry.tries >= 3 then entry.skipUntil = time + 3000 end
        attempts[key] = entry
        g_game.move(item, {x = 65535, y = 3, z = 0}, item:getCount())
        delay(25)
        return
      end
    end
  end
end)
