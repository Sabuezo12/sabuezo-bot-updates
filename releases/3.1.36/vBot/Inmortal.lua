-- Inmortal: Energy Ring/Might Ring/Amulet Protector
-- Energy Ring + Might Ring + Amulet editable
-- Corregido para OTC/vBot v15:
-- 1) El Energy Ring se quita inmediatamente al llegar al HP de OFF.
-- 2) El Might Ring conserva sus cargas. El SSA se retira tras la recuperacion.
-- 3) El Might Ring NO pelea contra el Energy Ring mientras el Energy Ring está puesto.
-- 4) Después de quitarse el Energy Ring, el Might Ring ya puede funcionar inmediatamente.
-- 5) La recuperacion de anillos conserva el margen de 10 puntos.

local function exactPercent(currentMethod, maxMethod)
  local character = player or (g_game.getLocalPlayer and g_game.getLocalPlayer())
  if not character or type(character[currentMethod]) ~= "function" or type(character[maxMethod]) ~= "function" then return end
  local ok, current, maximum = pcall(function()
    return character[currentMethod](character), character[maxMethod](character)
  end)
  if ok and type(current) == "number" and type(maximum) == "number"
      and current >= 0 and current <= maximum and maximum > 0 then
    return current * 100 / maximum
  end
end

local function safeHpPercent()
  local exact = exactPercent("getHealth", "getMaxHealth")
  if exact then return exact end
  if HelperAPI and type(HelperAPI.hpPercent) == "function" then
    local ok, val = pcall(HelperAPI.hpPercent)
    if ok and type(val) == "number" then return val end
  end
  if type(hppercent) == "function" then
    local ok, val = pcall(hppercent)
    if ok and type(val) == "number" then return val end
  end
  if player and type(player.getHealthPercent) == "function" then
    local ok, val = pcall(function() return player:getHealthPercent() end)
    if ok and type(val) == "number" then return val end
  end
  return 100
end

local function safeMpPercent()
  local exact = exactPercent("getMana", "getMaxMana")
  if exact then return exact end
  if HelperAPI and type(HelperAPI.mpPercent) == "function" then
    local ok, val = pcall(HelperAPI.mpPercent)
    if ok and type(val) == "number" then return val end
  end
  if type(manapercent) == "function" then
    local ok, val = pcall(manapercent)
    if ok and type(val) == "number" then return val end
  end
  if type(mppercent) == "function" then
    local ok, val = pcall(mppercent)
    if ok and type(val) == "number" then return val end
  end
  if player and type(player.getManaPercent) == "function" then
    local ok, val = pcall(function() return player:getManaPercent() end)
    if ok and type(val) == "number" then return val end
  end
  return 100
end

local hppercent = safeHpPercent
local manapercent = safeMpPercent

setDefaultTab("Hp")

local panelName = "autoProtect_Ultra"

-- Interfaz minimalista en el panel
local ui = setupUI([[
Panel
  height: 19

  HelperThemePower
    id: title
    anchors.top: parent.top
    anchors.left: parent.left
    text-align: center
    width: 130
    height: 17
    font: verdana-11px-antialised
    !text: tr('Inmortal')
    color: #ffffff

  HelperThemeButton
    id: setup
    anchors.top: prev.top
    anchors.left: prev.right
    anchors.right: parent.right
    margin-left: 3
    height: 17
    text: Setup

]])
ui:setId(panelName)

-- =========================
-- STORAGE
-- =========================
local function defaultSection(enabled, hpAt, mpAt, dangerItem, normalItem)
  return {
    enabled = enabled,
    hpAt = hpAt or 75,
    mpAt = mpAt or 75,
    dangerItem = dangerItem or 0,
    normalItem = normalItem or 0
  }
end

local function normalizeSection(section, fallback)
  if type(section) ~= "table" then section = {} end
  if section.enabled == nil then section.enabled = fallback.enabled end

  local oldThreshold = tonumber(section.threshold)

  section.hpAt = tonumber(section.hpAt) or oldThreshold or fallback.hpAt
  section.mpAt = tonumber(section.mpAt) or oldThreshold or fallback.mpAt
  section.dangerItem = tonumber(section.dangerItem) or fallback.dangerItem
  section.normalItem = tonumber(section.normalItem) or fallback.normalItem

  return section
end

local function normalizeEringSection(section, fallback)
  if type(section) ~= "table" then section = {} end
  if section.enabled == nil then section.enabled = fallback.enabled end

  local oldThreshold = tonumber(section.threshold)

  section.mode = section.mode or fallback.mode
  section.hpAt = tonumber(section.hpAt) or oldThreshold or fallback.hpAt
  section.removeAt = tonumber(section.removeAt) or tonumber(section.mpAt) or fallback.removeAt
  section.dangerItem = tonumber(section.dangerItem) or fallback.dangerItem
  section.normalItem = tonumber(section.normalItem) or fallback.normalItem

  -- Variables modo Spell
  section.spellOn = section.spellOn or fallback.spellOn
  section.spellOff = section.spellOff or fallback.spellOff

  local spellItemId = tonumber(section.manaItemId)
  if spellItemId == 268 then spellItemId = nil end

  section.manaItemId = spellItemId or fallback.manaItemId
  section.manaItemMp = tonumber(section.shieldItemHp) or tonumber(section.manaItemHp) or tonumber(section.manaItemMp) or fallback.manaItemMp
  section.shieldItemHp = section.manaItemMp

  if section.removeAt <= section.hpAt then
    section.removeAt = math.min(100, section.hpAt + 2)
  end

  return section
end

if type(storage[panelName]) ~= "table" then
  storage[panelName] = {}
end

local config = storage[panelName]

if config.enabled == nil then config.enabled = false end
config.hudEnabled = config.hudEnabled ~= false

config.ering = normalizeEringSection(config.ering, {
  enabled = true,
  mode = "ring",
  hpAt = config.equipAt or 75,
  removeAt = config.removeAt or config.manaAt or 90,
  dangerItem = 3051,
  normalItem = config.normalRing or 3004,
  spellOn = "utamo vita",
  spellOff = "exana vita",
  manaItemId = 35563,
  manaItemMp = 50
})

config.ring = normalizeSection(config.ring, defaultSection(false, 70, 70, 3048, config.normalRing or 3004))
config.amulet = normalizeSection(config.amulet, defaultSection(false, 80, 80, 3081, 0))

-- =========================
-- CONFIG INTERNA
-- =========================
local safeDelay = 500
local neckRecoveryDelay = 200
local safeMargin = 10
local safeSince = {}
local moveDelayMin = 35
local moveDelayMax = 110
local globalMoveGap = 25
local urgentSlotGap = 25
local urgentGlobalGap = 10

local dangerActionButtons = {
  ering = "8.3",
  ring = "7.2",
  amulet = "8.2"
}

local function registerCounterItem(id, name, aliases, keepOnUse)
  id = tonumber(id)
  if not id or id <= 0 or not vBot.ItemCounter then return end

  if vBot.ItemCounter.registerItemId then
    vBot.ItemCounter.registerItemId(id)
  end

  if vBot.ItemCounter.register then
    vBot.ItemCounter.register(id, name, aliases, keepOnUse ~= false)
  end

  if vBot.ItemCounter.registerWatchItem then
    vBot.ItemCounter.registerWatchItem(id)
  end
end

local function registerCounterItems()
  registerCounterItem(config.amulet.dangerItem, "stone skin amulet", {"stone skin amulets", "ssa"})
  registerCounterItem(config.ring.dangerItem, "might ring", {"might rings", "mr"})
  registerCounterItem(config.ering.dangerItem, "energy ring", {"energy rings", "ering", "e-ring"})
  registerCounterItem(3081, "stone skin amulet", {"stone skin amulets", "ssa"})
  registerCounterItem(3048, "might ring", {"might rings", "mr"})
  -- Let the client supply the potion's actual name for Server Log matching.
  registerCounterItem(35563, nil, nil, false)
end

local nativeCounterTotals = {}
local counterSnapshots = {}
local function counterValue(id)
  id = tonumber(id)
  if not id or id <= 0 then return "?" end
  if not vBot.ItemCounter or not vBot.ItemCounter.format then return "?" end

  local counter = vBot.ItemCounter
  -- Item Counter can rebuild its watch list when its editor opens.
  local watched = storage.itemCounter and storage.itemCounter.watchItems
  if counter.registerWatchItem and not (watched and watched[tostring(id)]) then
    counter.registerWatchItem(id)
  end
  local snapshot = counterSnapshots[id]
  local interval = nativeCounterTotals[id] and 250 or 1000
  if not snapshot or now - snapshot.at >= interval then
    local total
    if player and type(player.getInventoryCount) == "function" then
      local ok, value = pcall(player.getInventoryCount, player, id, 0)
      total = ok and tonumber(value) or nil
    elseif player and type(player.getItemsCount) == "function" then
      local ok, value = pcall(player.getItemsCount, player, id)
      total = ok and tonumber(value) or nil
    end
    local visible = snapshot and snapshot.visible or 0
    if not nativeCounterTotals[id] or not total or total < 0 then
      if player and type(player.getItemsCount) == "function" then
        local ok, cnt = pcall(player.getItemsCount, player, id)
        visible = ok and (tonumber(cnt) or 0) or 0
      else
        visible = 0
      end
    end
    if total and total >= 0 and total > visible then nativeCounterTotals[id] = true end
    snapshot = {at=now, total=total, visible=visible}
    counterSnapshots[id] = snapshot
  end
  local total, visible = snapshot.total, snapshot.visible
  if total and total >= 0 and nativeCounterTotals[id] then
    if counter.set and (not counter.get or counter.get(id) ~= total) then
      counter.set(id, total, "confirmed", 0)
    end
    return tostring(total)
  end
  if counter.getAmount then counter.getAmount(id, visible) end
  -- Closing a BP must not turn its last known stock into zero.
  if visible > 0 and counter.set and counter.getSource and counter.getSource(id) == "visible" then
    counter.set(id, counter.get and counter.get(id) or visible, "confirmed", 0)
  end

  local text = counter.format(id)
  local known = tonumber(text)
  return known and known > visible and "~" .. text or text
end

local protectWindow = nil
-- Use the same map parent/style as CaveBot HUD, anchored to the opposite corner.
-- setupUI registers this widget for the bot's normal reload cleanup.
local hudPanel = setupUI([[
InmortalHudLabel < HelperThemeLabel
  height: 12
  text-auto-resize: true
  font: verdana-11px-antialised
  text-align: left
  color: #ffffff
  phantom: true
  focusable: false

InmortalHudRow < Panel
  height: 12
  background-color: #00000055
  opacity: 0.92
  phantom: true
  focusable: false
  anchors.left: parent.left
  anchors.right: parent.right

  InmortalHudLabel
    id: caption
    anchors.top: parent.top
    anchors.left: parent.left

  InmortalHudLabel
    id: amount
    anchors.top: parent.top
    anchors.right: parent.right
    text-align: right
    color: #ffd166

Panel
  id: inmortalHudPanel
  width: 1
  height: 36
  anchors.right: parent.right
  anchors.bottom: parent.bottom
  margin-right: 5
  margin-bottom: 5
  phantom: true
  focusable: false

  InmortalHudRow
    id: ssa
    anchors.top: parent.top

  InmortalHudRow
    id: rings
    anchors.top: prev.bottom

  InmortalHudRow
    id: potion
    anchors.top: prev.bottom
]], modules.game_interface.getMapPanel())
hudPanel.ssa.caption:setText("~ SSA:")
hudPanel.rings.caption:setText("~ Might Rings:")
hudPanel.potion.caption:setText("~ MSP:")
local hudCaptionWidth = math.max(hudPanel.ssa.caption:getWidth(), hudPanel.rings.caption:getWidth(), hudPanel.potion.caption:getWidth())
hudPanel:setVisible(config.hudEnabled)

local lastCounterText
local function updateCounterLabel()
  local ssa, rings, potion = counterValue(3081), counterValue(3048), counterValue(35563)
  local text = "SSA: " .. ssa .. "  MR: " .. rings .. "  MSP: " .. potion
  if text == lastCounterText then return end
  hudPanel.ssa.amount:setText(ssa)
  hudPanel.rings.amount:setText(rings)
  hudPanel.potion.amount:setText(potion)
  local amountWidth = math.max(hudPanel.ssa.amount:getWidth(), hudPanel.rings.amount:getWidth(), hudPanel.potion.amount:getWidth())
  hudPanel:setWidth(hudCaptionWidth + 6 + amountWidth)
  if protectWindow and protectWindow.counts then
    protectWindow.counts:setColoredText({
      "SSA: ", "#ffffff", ssa, "#ffff00",
      "  MR: ", "#ffffff", rings, "#ffff00",
      "  MSP: ", "#ffffff", potion, "#ffff00"
    })
  end
  lastCounterText = text
end

registerCounterItems()

local fingerSlot = (ClientDetector and ClientDetector.caps and ClientDetector.caps.fingerSlot) or (HelperAPI and HelperAPI.caps and HelperAPI.caps.fingerSlot) or SlotFinger or InventorySlotFinger or 9
local neckSlot = (ClientDetector and ClientDetector.caps and ClientDetector.caps.neckSlot) or (HelperAPI and HelperAPI.caps and HelperAPI.caps.neckSlot) or SlotNeck or InventorySlotNecklace or InventorySlotNeck or 2
local backSlot = (ClientDetector and ClientDetector.caps and ClientDetector.caps.backSlot) or (HelperAPI and HelperAPI.caps and HelperAPI.caps.backSlot) or SlotBack or InventorySlotBack or 3

local lastMove = {
  finger = 0,
  neck = 0,
  manaItem = 0
}
local lastGlobalMove = 0
local lastEquipmentSlot = nil
local itemSearchAfter = {}
local actionButtonCache = {}
local pendingEquip = {}
local lastProtectionAmuletRequest
local equipFailures = {}
local recoveryPauseUntil = {}
local mainSupplySearch,mainSupplyAfter = nil,0
local normalGearDeparture = {}
local supplyRejectedContainers = {}
local supplyOpenLinks = {}
local counterNeedsSync = false

local shieldItemDelay = 1000

-- Pendiente de poner ring normal después de quitar Energy Ring.
-- OJO: Esto NO bloquea Might Ring.
local eringPendingNormal = false
local eringProtectionActive = false
local resumeMightAfterEring = false

-- =========================
-- FUNCIONES UI
-- =========================
local function setSwitch(widget, value)
  widget:setOn(value)
end

local function updateEringLabel(panel, section)
  local prefix = section.mode == "ring" and "ERing" or "Utamo"
  panel.label:setText(prefix .. " ON <= " .. section.hpAt .. "%  OFF >= " .. section.removeAt .. "%")
  local sm = panel.spellMode
  local itemHp = tonumber(section.shieldItemHp) or tonumber(section.manaItemMp) or 50
  local conflict = section.mode == "spell" and (tonumber(section.manaItemId) or 0) > 0 and itemHp >= section.removeAt
  sm.mspWarning:setVisible(conflict)
  sm.fixOff:setVisible(conflict)
  sm.fixOff:setEnabled(itemHp < 100 and section.hpAt < 100)
  sm.mspWarning:setText(itemHp >= 100 and "MSP 100%: baja su limite." or
    "MSP " .. itemHp .. "% requiere OFF > " .. itemHp .. "%.")
end

local function syncEringRemove(section, panel)
  if section.removeAt <= section.hpAt then
    section.removeAt = math.min(100, section.hpAt + 2)
    panel.mpThreshold:setValue(section.removeAt)
  end
end

local function bindEringSection(panel, section)
  setSwitch(panel.enabled, section.enabled)

  panel.enabled.onClick = function(widget)
    section.enabled = not section.enabled
    setSwitch(widget, section.enabled)
  end

  local function updateView()
    if section.mode == "ring" then
      panel.modeBtn:setText("Mode: Ring")
      panel.ringMode:setVisible(true)
      panel.spellMode:setVisible(false)
    else
      panel.modeBtn:setText("Mode: Spell")
      panel.ringMode:setVisible(false)
      panel.spellMode:setVisible(true)
    end

    updateEringLabel(panel, section)
  end

  panel.modeBtn.onClick = function()
    section.mode = section.mode == "ring" and "spell" or "ring"
    updateView()
  end

  panel.hpThreshold:setValue(section.hpAt)
  panel.hpThreshold.onValueChange = function(scroll, value)
    section.hpAt = value
    syncEringRemove(section, panel)
    updateEringLabel(panel, section)
  end

  panel.mpThreshold:setValue(section.removeAt)
  panel.mpThreshold.onValueChange = function(scroll, value)
    section.removeAt = value
    syncEringRemove(section, panel)
    updateEringLabel(panel, section)
  end

  local rm = panel.ringMode

  HelperClientCompat.setItemIdForDisplay(rm.dangerItem,section.dangerItem)
  rm.dangerItem.onItemChange = function(widget)
    section.dangerItem = HelperClientCompat.itemIdFromWidget(widget)
    registerCounterItems()
    updateCounterLabel()
  end

  HelperClientCompat.setItemIdForDisplay(rm.normalItem,section.normalItem)
  rm.normalItem.onItemChange = function(widget)
    section.normalItem = HelperClientCompat.itemIdFromWidget(widget)
  end

  local sm = panel.spellMode

  sm.spellOn:setText(section.spellOn)
  sm.spellOn.onTextChange = function(widget, text)
    section.spellOn = text
  end

  sm.spellOff:setText(section.spellOff)
  sm.spellOff.onTextChange = function(widget, text)
    section.spellOff = text
  end

  HelperClientCompat.setItemIdForDisplay(sm.manaItem,section.manaItemId)
  sm.manaItem.onItemChange = function(widget)
    section.manaItemId = HelperClientCompat.itemIdFromWidget(widget)
    updateEringLabel(panel, section)
  end

  sm.manaPctLabel:setText((section.manaItemMp or 50) .. "%")
  sm.manaItemThreshold:setValue(section.manaItemMp or 50)
  sm.manaItemThreshold.onValueChange = function(scroll, value)
    section.manaItemMp = value
    section.shieldItemHp = value
    sm.manaPctLabel:setText(value .. "%")
    updateEringLabel(panel, section)
  end
  sm.fixOff.onClick = function()
    local itemHp = tonumber(section.shieldItemHp) or tonumber(section.manaItemMp) or 50
    if itemHp >= 100 or section.hpAt >= 100 then return end
    section.removeAt = math.min(100, math.max(section.hpAt, itemHp) + 2)
    panel.mpThreshold:setValue(section.removeAt)
    updateEringLabel(panel, section)
  end

  updateView()
end

local function updateSectionLabel(panel, section, title)
  panel.label:setText(title .. " HP <= " .. section.hpAt .. "% o MP <= " .. section.mpAt .. "%")
end

local function bindSection(panel, section, title)
  setSwitch(panel.enabled, section.enabled)

  panel.enabled.onClick = function(widget)
    section.enabled = not section.enabled
    setSwitch(widget, section.enabled)
  end

  panel.hpThreshold:setValue(section.hpAt)
  panel.hpThreshold.onValueChange = function(scroll, value)
    section.hpAt = value
    updateSectionLabel(panel, section, title)
  end

  panel.mpThreshold:setValue(section.mpAt)
  panel.mpThreshold.onValueChange = function(scroll, value)
    section.mpAt = value
    updateSectionLabel(panel, section, title)
  end

  HelperClientCompat.setItemIdForDisplay(panel.dangerItem,section.dangerItem)
  panel.dangerItem.onItemChange = function(widget)
    section.dangerItem = HelperClientCompat.itemIdFromWidget(widget)
    registerCounterItems()
    updateCounterLabel()
  end

  HelperClientCompat.setItemIdForDisplay(panel.normalItem,section.normalItem)
  panel.normalItem.onItemChange = function(widget)
    section.normalItem = HelperClientCompat.itemIdFromWidget(widget)
  end

  updateSectionLabel(panel, section, title)
end

-- =========================
-- CREACIÓN DE VENTANA SETUP
-- =========================
local rootWidget = g_ui.getRootWidget()

if rootWidget then
  protectWindow = UI.createWindow('AutoProtectWindow', rootWidget)
  protectWindow:setText("Inmortal by Sabuezo")
  protectWindow:hide()

  protectWindow.closeButton.onClick = function()
    protectWindow:hide()
  end

  protectWindow.showHud:setOn(config.hudEnabled)
  protectWindow.showHud.onClick = function(widget)
    config.hudEnabled = not config.hudEnabled
    widget:setOn(config.hudEnabled)
    hudPanel:setVisible(config.hudEnabled)
    updateCounterLabel()
  end

  ui.setup.onClick = function()
    protectWindow:show()
    protectWindow:raise()
    protectWindow:focus()
  end

  bindEringSection(protectWindow.ering, config.ering)
  bindSection(protectWindow.ring, config.ring, "Ring")
  bindSection(protectWindow.amulet, config.amulet, "Amulet")
end
updateCounterLabel()

-- =========================
-- CONTROL DE ENCENDIDO
-- =========================
local function setProtectEnabled(enabled)
  if enabled and ERing and ERing.isOn and ERing.isOn() and ERing.setOff then
    pcall(ERing.setOff)
  end

  config.enabled = enabled == true
  if not config.enabled then mainSupplySearch=nil end
  safeSince.finger, safeSince.neck = nil, nil
  ui.title:setOn(config.enabled)
end

Inmortal = Inmortal or {}

function Inmortal.setOn()
  setProtectEnabled(true)
end

function Inmortal.setOff()
  setProtectEnabled(false)
end

function Inmortal.isOn()
  return config.enabled == true
end

setProtectEnabled(config.enabled)

ui.title.onClick = function()
  setProtectEnabled(not config.enabled)
end

-- =========================
-- FUNCIONES DE ITEMS
-- =========================
local function safeActiveId(id)
  if not id or id <= 0 then return id end
  if type(getActiveItemId) == "function" then
    local ok, res = pcall(getActiveItemId, id)
    if ok and res then return res end
  end
  if id == 3051 then return 3088 end
  return id
end

local function safeInactiveId(id)
  if not id or id <= 0 then return id end
  if type(getInactiveItemId) == "function" then
    local ok, res = pcall(getInactiveItemId, id)
    if ok and res then return res end
  end
  if id == 3088 then return 3051 end
  return id
end

local function activeId(itemId)
  return safeActiveId(itemId)
end

local function inactiveId(itemId)
  return safeInactiveId(itemId)
end

local function isEquipped(slotItem, itemId)
  if not slotItem or not itemId or itemId <= 0 then return false end

  local slotId = slotItem:getId()

  return slotId == itemId or slotId == activeId(itemId) or inactiveId(slotId) == itemId
end

local counterSuppressUntil = {
  finger = 0,
  neck = 0
}
local counterExpectedId = {}

local lastCounterSlotId = {
  finger = false,
  neck = false
}

local lastCounterLabelAt = 0

local function matchCounterId(slotId, inactiveSlotId, itemId)
  itemId = tonumber(itemId)
  if itemId and itemId > 0 and
      (slotId == itemId or slotId == activeId(itemId) or inactiveSlotId == itemId) then
    return itemId
  end
  return nil
end

local function trackedCounterId(slotItem)
  if not slotItem then return nil end

  local slotId = slotItem:getId()
  local inactiveSlotId = inactiveId(slotId)
  return matchCounterId(slotId, inactiveSlotId, config.ering.dangerItem) or
    matchCounterId(slotId, inactiveSlotId, config.ring.dangerItem) or
    matchCounterId(slotId, inactiveSlotId, config.amulet.dangerItem)
end

local function suppressCounterSlot(slotKey, itemId)
  counterSuppressUntil[slotKey] = now + 1500
  itemId = tonumber(itemId) or 0
  counterExpectedId[slotKey] = itemId > 0 and (
    matchCounterId(itemId, inactiveId(itemId), config.ering.dangerItem) or
    matchCounterId(itemId, inactiveId(itemId), config.ring.dangerItem) or
    matchCounterId(itemId, inactiveId(itemId), config.amulet.dangerItem)) or false
end

local function updateCounterSlot(slotKey, slotItem)
  local currentId = trackedCounterId(slotItem)
  local previousId = lastCounterSlotId[slotKey]

  if previousId == false then
    lastCounterSlotId[slotKey] = currentId
    return
  end

  local ownMove = now <= (counterSuppressUntil[slotKey] or 0) and
    counterExpectedId[slotKey] ~= nil and (currentId or false) == counterExpectedId[slotKey]
  if ownMove then
    -- Suppress just the acknowledged swap, never later consumption during
    -- the same 1.5-second window (a low-charge SSA may expire immediately).
    counterSuppressUntil[slotKey], counterExpectedId[slotKey] = 0, nil
  end
  if previousId and previousId ~= currentId and not ownMove then
    if vBot.ItemCounter and vBot.ItemCounter.adjust then
      vBot.ItemCounter.adjust(previousId, -1, "slot")
    end
  end

  lastCounterSlotId[slotKey] = currentId
end

local function updateCounterSlots()
  updateCounterSlot("finger", getFinger())
  updateCounterSlot("neck", getNeck())
end

local function canMove(slotKey, urgent)
  if now<(recoveryPauseUntil[slotKey] or 0) then return false end
  local pending = pendingEquip[slotKey]
  if pending and now < pending.untilAt then return false end
  if pending then
    if not pending.removing then
      local previous=equipFailures[slotKey]
      equipFailures[slotKey]={id=pending.id,count=(previous and previous.id==pending.id and previous.count or 0)+1,
        method=pending.method}
    end
  end
  pendingEquip[slotKey] = nil
  local ping = g_game.getPing and tonumber(g_game.getPing()) or 0
  local delayMs = urgent and urgentSlotGap
    or math.max(moveDelayMin, math.min(moveDelayMax, math.floor((ping * 0.65) + 20)))

  if now - (lastMove[slotKey] or 0) < delayMs then
    return false
  end

  if now - lastGlobalMove < (urgent and urgentGlobalGap or globalMoveGap) then return false end

  return true
end

local function markMove(slotKey)
  lastMove[slotKey] = now
  lastGlobalMove = now
  lastEquipmentSlot = slotKey
end

local function markNativeMove(slotKey, itemId, removing,method)
  if slotKey == "neck" and not removing and inactiveId(itemId) == inactiveId(config.amulet.dangerItem) then
    lastProtectionAmuletRequest = string.format("Ultimo envio del amuleto: HP %.2f%% | MP %.2f%%", hppercent(), manapercent())
  end
  suppressCounterSlot(slotKey, not removing and itemId or 0)
  markMove(slotKey)
  local ping = g_game.getPing and tonumber(g_game.getPing()) or 0
  pendingEquip[slotKey] = {
    id=itemId, removing=removing,method=method,
    untilAt=now + math.max(200, math.min(1000, ping*2+100))
  }
end

local function observeEquipment(slotKey, item)
  local departure = normalGearDeparture[slotKey]
  if departure and not isEquipped(item, departure.id) then normalGearDeparture[slotKey] = nil end
  local failure=equipFailures[slotKey]
  if failure and isEquipped(item,failure.id) then equipFailures[slotKey]=nil end
  local pending = pendingEquip[slotKey]
  if not pending then return end
  local equipped = isEquipped(item, pending.id)
  if pending.removing and not equipped or not pending.removing and equipped then
    if not pending.removing then
      equipFailures[slotKey]=nil
    end
    pendingEquip[slotKey] = nil
  end
end

local function safeCall(fn, ...)
  if type(fn) ~= "function" then return false end
  local ok, result = pcall(fn, ...)
  return ok and result ~= false
end

local function getActionBar()
  if modules and modules.game_actionbar then return modules.game_actionbar end
  if modules and modules.game_actionbars then return modules.game_actionbars end
  return nil
end

local function executeActionButton(actionButtonId)
  if not actionButtonId or actionButtonId == "" then return false end

  local ab = getActionBar()
  if not (ab and ab.onExecuteAction and g_ui) then
    return false
  end

  local button = actionButtonCache[actionButtonId]
  if not button then
    local root = g_ui.getRootWidget()
    button = root and root:recursiveGetChildById(actionButtonId)
    if button then actionButtonCache[actionButtonId] = button end
  end

  if not button then return false end

  return safeCall(ab.onExecuteAction, button)
end

local function equipItemById(itemId,preferObject)
  if not itemId or itemId <= 0 then return false end
  if HelperAPI and type(HelperAPI.equipItemById) == "function" then
    local ok, res, method = pcall(HelperAPI.equipItemById, itemId, preferObject)
    if ok and res then return res, method end
  end
  local function nativeObject()
    if not (type(g_game.equipItem)=="function" and Item and type(Item.create)=="function") then return false end
    local ok,item=pcall(Item.create,itemId)
    return ok and item and safeCall(g_game.equipItem,item) or false
  end
  -- This is the same virtual-item path used by the native action bar.
  -- Neither native command is a server acknowledgement: the slot confirms it.
  if preferObject and nativeObject() then return true,"object" end
  if g_game.equipItemId and safeCall(g_game.equipItemId, itemId, 0) then
    return true,"id"
  end
  if not preferObject and nativeObject() then return true,"object" end

  if modules and modules.game_hotkeys then
    if modules.game_hotkeys.useHotkeyItem and safeCall(modules.game_hotkeys.useHotkeyItem, itemId) then
      return true
    end

    if modules.game_hotkeys.useHotkeyItemWith and safeCall(modules.game_hotkeys.useHotkeyItemWith, itemId, player) then
      return true
    end
  end

  if g_game.useInventoryItem and safeCall(g_game.useInventoryItem, itemId, 0) then
    return true
  end

  if g_game.useInventoryItemWith and safeCall(g_game.useInventoryItemWith, itemId, player, 0) then
    return true
  end

  return false
end

local function useItemOnSelf(itemId)
  if not itemId or itemId <= 0 then return false end

  -- MSP is consumed directly, rather than used as a targeted healing potion.
  -- Keep numeric-ID use for closed supply BPs, and target fallbacks for other items.
  if itemId == 35563 and g_game.useInventoryItem and safeCall(g_game.useInventoryItem, itemId, 0) then
    return true
  end
  if g_game.useInventoryItemWith and safeCall(g_game.useInventoryItemWith, itemId, player, 0) then
    return true
  end
  if useWith and safeCall(useWith, itemId, player, 0) then
    return true
  end
  if g_game.useInventoryItem and safeCall(g_game.useInventoryItem, itemId, 0) then
    return true
  end

  return false
end

-- Cooperate only at this script's item boundary; protective equipment/spells stay independent.
local native_useItemOnSelf=useItemOnSelf
useItemOnSelf=function(itemId)
  if PushMax and type(PushMax.performItem)=='function'then
    return PushMax.performItem('Inmortal',itemId,(hppercent()or 100)<=(config.ering.hpAt or 0)and 'protection'or true,native_useItemOnSelf,itemId)
  end
  return native_useItemOnSelf(itemId)
end

local function findItemSmart(itemId)
  if not itemId or itemId <= 0 then return nil end
  if now < (itemSearchAfter[itemId] or 0) then return nil end

  local ids = {
    itemId,
    inactiveId(itemId),
    activeId(itemId)
  }

  for _, id in ipairs(ids) do
    if id and id > 0 then
      local item = nil
      if HelperAPI and type(HelperAPI.findItem) == "function" then
        local ok, found = pcall(HelperAPI.findItem, id)
        if ok and found then item = found end
      end
      if not item and type(findItem) == "function" then
        local ok, found = pcall(findItem, id)
        if ok and found then item = found end
      end

      -- Some clients omit loot containers from findItem. The Loot Pouch in
      -- the purse is also a valid supply source, regardless of that flag.
      if not item and g_game and type(g_game.getContainers) == "function" then
        local cOk, containers = pcall(g_game.getContainers)
        if cOk and type(containers) == "table" then
          for _, container in pairs(containers) do
            if container and type(container.getItems) == "function" then
              local iOk, items = pcall(function() return container:getItems() end)
              if iOk and type(items) == "table" then
                for _, candidate in ipairs(items) do
                  if candidate and type(candidate.getId) == "function" and candidate:getId() == id then
                    item = candidate
                    break
                  end
                end
              end
            end
            if item then break end
          end
        end
      end

      if item then
        itemSearchAfter[itemId] = 0
        return item
      end
    end
  end

  itemSearchAfter[itemId] = now + 60
  return nil
end

local supplyContainerHints = {}

local function findSupplyContainerId(itemId)
  local validIds = {[itemId] = true}
  local inactiveItemId = inactiveId(itemId)
  local activeItemId = activeId(itemId)
  if inactiveItemId then validIds[inactiveItemId] = true end
  if activeItemId then validIds[activeItemId] = true end

  for _, container in pairs(ApiCompat.getContainers()) do
    for _, item in ipairs(container:getItems()) do
      if validIds[item:getId()] then
        local containerItem = container:getContainerItem()
        return containerItem and containerItem:getId() or nil
      end
    end
  end

  return nil
end

local function maintainSupplyContainer(section, supplyKey)
  if not section.enabled then return end

  local itemId = tonumber(section.dangerItem)
  if not itemId or itemId <= 0 then return end

  local containerId = findSupplyContainerId(itemId)
  if containerId then
    supplyContainerHints[itemId] = containerId
    return
  end

  if ContainerManager and ContainerManager.requestItemContainer then
    pcall(ContainerManager.requestItemContainer, itemId, supplyContainerHints[itemId], {
      config.ering.dangerItem,
      config.ring.dangerItem,
      config.amulet.dangerItem
    }, supplyKey)
  end
end

-- Reuse the manager's live receipts and opening policy. A protection search
-- must not bypass its pause or open unrelated ammo/loot backpacks. Without a
-- compatible manager, the direct equip-by-ID path still works; discovery waits.
local function requestRecoveryOpen(item,itemId)
  if not ContainerManager or type(ContainerManager.requestSupplyParent)~='function' then return false end
  local ok,sent=pcall(ContainerManager.requestSupplyParent,item,itemId)
  return ok and sent==true
end

local purseOpenAfter = 0
local purseChildren = {}
local function requestPurseSupply(itemId)
  if now < purseOpenAfter then return false end
  local purse
  if type(getPurse) == "function" then
    local ok, value = pcall(getPurse)
    if ok then purse = value end
  end
  if not purse and player and type(player.getInventoryItem) == "function" then
    local ok, value = pcall(player.getInventoryItem, player, SlotPurse or InventorySlotPurse or 11)
    if ok then purse = value end
  end
  if not purse then return false end

  local function open(item)
    if not requestRecoveryOpen(item,itemId) then return false end
    purseOpenAfter = now + 1000
    return true
  end

  local containers, opened = ApiCompat.getContainers(), {}
  local root
  for _, container in pairs(containers) do
    local containerItem = container:getContainerItem()
    if containerItem then
      local id = containerItem:getId()
      opened[id] = true
      if id == purse:getId() then root = container end
    end
  end
  -- Only open branches discovered inside the equipped purse, never arbitrary
  -- ground containers. This also handles a server-specific Loot Pouch ID.
  if not root then
    return open(purse)
  end
  for _, container in pairs(containers) do
    local containerItem = container:getContainerItem()
    if container == root or containerItem and purseChildren[containerItem:getId()] then
      for _, item in ipairs(container:getItems()) do
        if item.isContainer and item:isContainer() then
          local id = item:getId()
          purseChildren[id] = true
          if not opened[id] and open(item) then
            return true
          end
        end
      end
    end
  end
  purseOpenAfter = now + 1000
  return false
end

-- Recovery runs only after unanswered equipment requests, never from the
-- normal 10ms path. Only the equipped BP and its observed descendants qualify.
local function supplyPosition(item)
  if not item or type(item.getPosition)~="function" then return nil end
  local p=item:getPosition()
  return p and p.x==65535 and p.y>0 and p or nil
end
local function sameSupplyItem(a,b)
  if a==b then return true end
  if not a or not b or a:getId()~=b:getId() then return false end
  local x,y=supplyPosition(a),supplyPosition(b)
  return x and y and x.x==y.x and x.y==y.y and x.z==y.z or false
end
local function openSupplyContainer(item,containers)
  if ContainerManager and type(ContainerManager.getContainerSource)=='function' then
    for _,container in pairs(containers)do
      if ContainerManager.getContainerSource(container)==item then return container end
    end
  end
  for id,link in pairs(supplyOpenLinks) do
    if containers[id]~=link.container then supplyOpenLinks[id]=nil
    elseif link.item==item then return link.container end
  end
  for _,container in pairs(containers) do
    if not supplyRejectedContainers[container] and sameSupplyItem(container:getContainerItem(),item) then return container end
  end
end
local function requestMainSupply(itemId)
  if now<mainSupplyAfter then return false,true end
  mainSupplyAfter=now+250
  local back=type(getBack)=="function" and getBack() or nil
  if not back or not back.isContainer or not back:isContainer() then return false,false end
  local job=mainSupplySearch
  if job and now<job.retryAfter then return false,false end
  if not job or job.backId~=back:getId() or now>job.expires or job.exhausted then
    job={backId=back:getId(),expires=now+20000,retryAfter=0,queue={},head=1,seen={},opens=0}
    mainSupplySearch=job
  end
  local containers=ApiCompat.getContainers()
  local function enqueue(container,depth)
    local id=container:getId()
    if job.seen[id]==container then return end
    job.seen[id]=container
    job.queue[#job.queue+1]={id=id,container=container,depth=depth,cursor=1}
  end
  if job.pending then
    local pending=job.pending
    local container=type(pending.id)=="number" and containers[pending.id] or
      openSupplyContainer(pending.item,containers)
    -- The returned ID belongs to a request we sent from this inventory tree.
    -- A same-ID ground BP already open before that request is not a match.
    if container and container~=pending.before and container:getContainerItem() and
      container:getContainerItem():getId()==pending.item:getId() then
      if pending.depth==0 then job.root=container end
      supplyOpenLinks[container:getId()]={item=pending.item,container=container}
      enqueue(container,pending.depth);job.pending=nil
    elseif now<pending.untilAt then return false,true
    else job.pending=nil end
  end
  local function open(item,depth)
    local count,occupied=0,{};for id,c in pairs(containers) do count=count+1;occupied[id]=c end
    if count>=16 or job.opens>=12 then return false end
    if not requestRecoveryOpen(item,itemId) then return false end
    job.opens=job.opens+1
    local id=nil -- The shared manager binds the native asynchronous response.
    local ping=g_game.getPing and tonumber(g_game.getPing()) or 0
    job.pending={item=item,id=id,depth=depth,before=type(id)=="number" and occupied[id] or nil,
      untilAt=now+math.max(500,math.min(2000,ping*3+300))}
    return true
  end
  if not job.root or containers[job.root:getId()]~=job.root then
    local root=openSupplyContainer(back,containers)
    if root then job.root=root;enqueue(root,0)
    else
      local sent = open(back,0)
      return sent,sent
    end
  end
  local work,started=0,os.clock()
  while job.head<=#job.queue and work<32 and os.clock()-started<0.002 do
    local node=job.queue[job.head]
    if containers[node.id]~=node.container then job.head=job.head+1
    else
      local items=node.container:getItems()
      while node.cursor<=#items and work<32 and os.clock()-started<0.002 do
        local item=items[node.cursor];node.cursor=node.cursor+1;work=work+1
        if item:getId()==itemId then
          itemSearchAfter[itemId]=0
          return false,true
        end
        if node.depth<6 and item.isContainer and item:isContainer() then
          local child=openSupplyContainer(item,containers)
          if child then enqueue(child,node.depth+1)
          elseif open(item,node.depth+1) then return true,true end
        end
      end
      if node.cursor>#items then job.head=job.head+1 end
    end
  end
  if job.head>#job.queue or job.opens>=12 then
    job.exhausted=true;job.retryAfter=now+5000
    return false,false
  end
  return false,true
end

local urgentSupplyAfter = {}
local function requestDangerSupply(itemId)
  itemId = tonumber(itemId)
  if not itemId or now < (urgentSupplyAfter[itemId] or 0) then return end
  urgentSupplyAfter[itemId] = now + 250
  -- Purse recovery must not wait for the main-BP search to finish: a lost
  -- main open response used to keep the loot pouch unreachable indefinitely.
  if requestPurseSupply(itemId) then return true end
  local opened,searching=requestMainSupply(itemId)
  if searching then return opened end

  if itemId == tonumber(config.amulet.dangerItem) then
    maintainSupplyContainer(config.amulet, "ssa")
  elseif itemId == tonumber(config.ring.dangerItem) then
    maintainSupplyContainer(config.ring, "might")
  elseif itemId == tonumber(config.ering.dangerItem) then
    maintainSupplyContainer(config.ering, "ering")
  end
end

local function unequipToBack(slotItem, slotKey)
  if not slotItem or not canMove(slotKey) then return false end
  -- Address the equipped main BP directly, even when its window is closed.
  -- Do not toggle equip-by-ID: that lets the server choose the source BP.
  local back = type(getBack) == "function" and getBack() or nil
  if not back then return false end
  local outgoingId = slotItem:getId()
  if safeCall(g_game.move, slotItem, {x = 65535, y = backSlot, z = 0}, 1) then
    markNativeMove(slotKey, outgoingId, true)
    return true
  end
  return false
end

local function equipmentFor(slotKey)
  if slotKey == "finger" then return getFinger() end
  return getNeck()
end

local function sectionDanger(section)
  if not section.enabled then return false end
  if not section.dangerItem or section.dangerItem <= 0 then return false end
  local hp = hppercent() or 100
  local mp = manapercent() or 100
  return hp <= (section.hpAt or 75) or mp <= (section.mpAt or 75)
end

-- Normal rings and amulets must leave for Main BP before pouch protection:
-- exchanging an occupied slot would send that normal item into the loot pouch.
-- Send it onto the equipped main BP (also valid when its window is closed).
local function parkNormalEquipment(itemId, slotKey, swapCandidate)
  local section = slotKey == "neck" and config.amulet or slotKey == "finger" and config.ring
  if not section or itemId ~= tonumber(section.dangerItem) then return false end
  local normalId = tonumber(section.normalItem) or 0
  local current = equipmentFor(slotKey)
  if normalId <= 0 or not isEquipped(current, normalId) or isEquipped(current, itemId) then return false end
  -- Reserve the equipment slot while normal gear is still waiting for Main BP.
  -- A native swap could put it into the protective item's supply backpack.
  -- Both normal items can choose the same observed free Main BP cell. Wait
  -- for an in-flight departure before selecting the next item's destination.
  for other, pending in pairs(pendingEquip) do
    if other ~= slotKey and pending.method == "normal-main-bp" and now < pending.untilAt and
      isEquipped(equipmentFor(other), pending.id) then return true end
  end
  local back = type(getBack) == "function" and getBack() or nil
  if not back or not back.isContainer or not back:isContainer() then return true end
  local destination = {x=65535, y=backSlot, z=0}
  local method = "direct"
  local main = openSupplyContainer(back, ApiCompat.getContainers())
  if main then
    if main.isUnlocked and not main:isUnlocked() then return true end
    -- A swap into the occupied slot leaves normal gear in Main BP if
    -- the protective item itself comes from that exact backpack.
    local inMain = supplyPosition(swapCandidate)
    if inMain and inMain.y == 64 + main:getId() then return false end
    local capacity = main.getCapacity and tonumber(main:getCapacity())
    local count = main.getItemsCount and tonumber(main:getItemsCount())
    if capacity and count and count >= capacity then return true end
    -- An already observed free cell avoids exchanging with any contents.
    if capacity and count and count >= 0 and count < capacity and main.getSlotPosition and
      not (main.hasPages and main:hasPages()) and not (main.getItem and main:getItem(count)) then
      local cell = main:getSlotPosition(count)
      if cell and cell.x == 65535 and cell.y == 64+main:getId() then
        destination = cell
        method = "cell"
      end
    end
  end
  local departure = normalGearDeparture[slotKey]
  if departure and departure.id == normalId and sameSupplyItem(departure.back, back) and
    (departure.method == "cell" or method == "direct") then
    if now < departure.retryAt then return true end
  end
  -- Retry rejected or unacknowledged placement without exchanging into a supply BP.
  normalGearDeparture[slotKey] = {id=normalId, back=back, method=method, retryAt=now+500}
  if not safeCall(g_game.move, current, destination, 1) then return true end
  markNativeMove(slotKey, current:getId(), true, "normal-main-bp")
  local ping = g_game.getPing and tonumber(g_game.getPing()) or 0
  pendingEquip[slotKey].untilAt = now + math.max(100, math.min(300, ping+50))
  return true
end

local function moveItemToSlot(itemId, slot, slotKey, urgent)
  if not itemId or itemId <= 0 then return false end
  if not canMove(slotKey, urgent) then return false end

  local equipped = equipmentFor(slotKey)
  if isEquipped(equipped, itemId) then return true end
  local failure=equipFailures[slotKey]
  if failure and inactiveId(failure.id)~=inactiveId(itemId) then failure=nil end
  local modern=type(g_game.equipItemId)=="function" or type(g_game.equipItem)=="function"
  local function nativeEquip()
    local sent,method=equipItemById(inactiveId(itemId),failure and failure.count%2==1)
    if sent then markNativeMove(slotKey,itemId,false,method) end
    return sent
  end
  local visibleFailed=failure and failure.method=="visible"
  -- Open loot pouches can be omitted by native equip-by-ID and findItem.
  -- Use the actual visible supply first; alternate after an unanswered move.
  local item = not visibleFailed and findItemSmart(itemId) or nil
  if parkNormalEquipment(itemId, slotKey, urgent and modern and item or nil) then return true end
  -- Native ID equip can reach closed supply BPs after normal gear is parked.
  if not item and nativeEquip() then return true end

  -- Modern clients can exchange the incoming visible item in one move.
  if equipped and not modern then return unequipToBack(equipped, slotKey) end
  item = item or findItemSmart(itemId)

  if item then
    if safeCall(g_game.move, item, {x = 65535, y = slot, z = 0}, 1) then
      markNativeMove(slotKey,itemId,false,"visible")
      return true
    end
    -- A rejected visible move must not keep retrying that source forever.
    if nativeEquip() then return true end
  end

  return false
end

local function equipDangerItem(itemId, slot, slotKey, actionButtonId)
  if not itemId or itemId <= 0 then return false end
  if slotKey == "neck" and not sectionDanger(config.amulet) then return false end
  if not canMove(slotKey, true) then return false end
  local failure=equipFailures[slotKey]
  if failure and inactiveId(failure.id)==inactiveId(itemId) and failure.count>=2 and not findItemSmart(itemId) then
    if requestDangerSupply(itemId) then
      local ping=g_game.getPing and tonumber(g_game.getPing()) or 0
      recoveryPauseUntil[slotKey]=now+math.max(150,math.min(500,ping+100))
      return true
    end
  end
  if moveItemToSlot(itemId, slot, slotKey, true) then return true end

  requestDangerSupply(itemId)
  if not canMove(slotKey, true) then return false end
  if slotKey == "neck" and not sectionDanger(config.amulet) then return false end
  -- Do not trigger an unrelated action-bar fallback while outgoing gear remains.
  if equipmentFor(slotKey) then return false end

  if executeActionButton(actionButtonId) then
    markNativeMove(slotKey, itemId, false)
    return true
  end

  return false
end

-- =========================
-- CONDICIONES
-- =========================
local function markSlotDanger(slotKey)
  safeSince[slotKey] = nil
end

local function slotSafe(slotKey, delay)
  return safeSince[slotKey] ~= nil and now - safeSince[slotKey] >= (delay or safeDelay)
end

local function sectionRecovered(section, hp, mp)
  if not section.enabled or not section.dangerItem or section.dangerItem <= 0 then return true end
  return hp >= math.min(100, (section.hpAt or 75) + safeMargin) and
    mp >= math.min(100, (section.mpAt or 75) + safeMargin)
end

local function updateSlotRecovery(slotKey, ready)
  if not ready then safeSince[slotKey] = nil
  elseif safeSince[slotKey] == nil then safeSince[slotKey] = now end
end

local function updateFingerRecovery()
  local hp, mp = hppercent() or 100, manapercent() or 100
  local fingerRecovered = sectionRecovered(config.ring, hp, mp)
  if config.ering.enabled and config.ering.mode == "ring" and config.ering.dangerItem > 0 then
    fingerRecovered = fingerRecovered and hp >= math.min(100, config.ering.hpAt + safeMargin)
  end
  updateSlotRecovery("finger", fingerRecovered)
end

-- Newer shields expose remaining capacity even without the old state icon.
local shieldReading = {legacy=false, amount=nil, active=false}
local shieldReason = "Pendiente"
local shieldLastWords, shieldLastAt
local function protectiveShieldActive()
  local ok, legacy = pcall(hasManaShield)
  local amountOk, amount = pcall(function()
    if player and type(player.getManaShield) == "function" then return player:getManaShield() end
  end)
  amount = amountOk and tonumber(amount) or nil
  if amount and amount < 0 then amount = nil end
  shieldReading.legacy = ok and legacy == true
  shieldReading.amount = amount
  shieldReading.active = shieldReading.legacy or amount ~= nil and amount > 0
  return shieldReading.active
end
function Inmortal.getShieldStatus()
  local active = protectiveShieldActive()
  return {active=active, legacy=shieldReading.legacy, amount=shieldReading.amount,
    hp=hppercent() or 100, off=config.ering.removeAt, enabled=config.enabled == true,
    sectionEnabled=config.ering.enabled == true, mode=config.ering.mode,
    reason=not config.enabled and "Inmortal OFF" or not config.ering.enabled and "Magic Shield OFF" or
      config.ering.mode ~= "spell" and "Modo Ring" or shieldReason,
    lastWords=shieldLastWords, lastAt=shieldLastAt}
end
local function normalGearBlocked()
  if sectionDanger(config.ring) or sectionDanger(config.amulet) then return true end
  if not config.ering.enabled then return false end
  local hp = hppercent() or 100
  if hp <= config.ering.hpAt then return true end
  local shield = config.ering.mode == "spell" and protectiveShieldActive() or
    config.ering.mode == "ring" and (eringProtectionActive or isEquipped(getFinger(), config.ering.dangerItem))
  return shield and hp < config.ering.removeAt
end

-- =========================
-- MODO SPELL / UTAMO
-- =========================
local shieldSpellCooldowns, shieldGroupCooldowns = {}, {}
local shieldFallbackCooldowns, shieldFallbackGroups = {}, {}
local shieldSpellCache, shieldAttemptAt = {}, {}
local shieldUnobservedSince = {}
local shieldPending = nil
local shieldRejected = {}
local shieldPotionPendingUntil = 0
local lastShield = protectiveShieldActive()

local function shieldPhrase(words)
  return tostring(words or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
end

local function shieldSpellData(words)
  local cached = shieldSpellCache[words]
  if cached and now < cached.untilAt then return cached.data end
  local data
  if type(getSpellData) == "function" then
    local ok, value = pcall(getSpellData, words)
    if ok and type(value) == "table" then data = value end
  end
  shieldSpellCache[words] = {data=data, untilAt=now+(data and 1000 or 100)}
  return data
end

local function confirmShieldSpell(words, castAt)
  words = shieldPhrase(words)
  local spellOn, spellOff = shieldPhrase(config.ering.spellOn), shieldPhrase(config.ering.spellOff)
  if words ~= spellOn and words ~= spellOff then return end
  local data = shieldSpellData(words)
  castAt = castAt or now
  -- These are compatibility fallbacks only. A sent/failed phrase never starts
  -- the full timer, and Utamo's individual cooldown never blocks Exana.
  shieldFallbackCooldowns[words] = castAt + (data and tonumber(data.exhaustion) or
    (words == spellOn and 14000 or 2000))
  local groups = data and data.group or {[3]=2000}
  if type(groups) == "table" then
    for group, duration in pairs(groups) do
      group, duration = tonumber(group), tonumber(duration)
      if group and duration then shieldFallbackGroups[group] = castAt + duration end
    end
  end
  if shieldPending and shieldPending.words == words then shieldPending = nil end
  shieldRejected[words] = nil
end

if type(onSpellCooldown) == "function" then
  onSpellCooldown(function(id, duration)
    id, duration = tonumber(id), tonumber(duration)
    if not id or not duration then return end
    shieldSpellCooldowns[id] = now + math.max(0, duration)
    if shieldPending then
      local data = shieldSpellData(shieldPending.words)
      if data and tonumber(data.id) == id then
        confirmShieldSpell(shieldPending.words, shieldPending.at)
      end
    end
  end)
end
if type(onGroupSpellCooldown) == "function" then
  onGroupSpellCooldown(function(id, duration)
    id, duration = tonumber(id), tonumber(duration)
    if id and duration then shieldGroupCooldowns[id] = now + math.max(0, duration) end
  end)
end
if type(onTalk) == "function" then
  onTalk(function(name, _, _, words)
    words = shieldPhrase(words)
    if words ~= shieldPhrase(config.ering.spellOn) and words ~= shieldPhrase(config.ering.spellOff) then return end
    local ok, ownName = pcall(function() return player:getName() end)
    if ok and ownName and name == ownName then
      confirmShieldSpell(words, shieldPending and shieldPending.words == words and shieldPending.at or now)
    end
  end)
end

local function shieldSpellBlocked(words)
  local data = shieldSpellData(words)
  local cooldown = modules and modules.game_cooldown
  local function blocked(expiresAt, api, id, fallbackAt, key, duration)
    if expiresAt then return now < expiresAt end -- server deadline also clears stale widgets
    if type(api) == "function" and id then
      local ok, active = pcall(api, id)
      if ok then
        if active ~= true then shieldUnobservedSince[key] = nil; return false end
        shieldUnobservedSince[key] = shieldUnobservedSince[key] or now
        return now - shieldUnobservedSince[key] < math.max(300, tonumber(duration) or 2000)
      end
    end
    return fallbackAt and now < fallbackAt or false
  end
  local id = data and tonumber(data.id)
  local onData = shieldSpellData(shieldPhrase(config.ering.spellOn))
  if words == shieldPhrase(config.ering.spellOff) and onData and
      id == tonumber(onData.id) then
    -- A shared/custom icon must not make cancel inherit Utamo's long
    -- individual cooldown. Keep cancel's own confirmed phrase and groups.
    id = nil
  end
  local onCooldown = blocked(id and shieldSpellCooldowns[id], cooldown and cooldown.isCooldownIconActive,
    id, shieldFallbackCooldowns[words], "spell:" .. words, data and data.exhaustion)
  local reason = onCooldown and "Cooldown del hechizo" or nil
  local groups = data and data.group or {[3]=2000}
  if type(groups) == "table" then
    for group, duration in pairs(groups) do
      group = tonumber(group)
      if group then
        local groupBlocked = blocked(shieldGroupCooldowns[group], cooldown and cooldown.isGroupCooldownIconActive,
          group, shieldFallbackGroups[group], "group:" .. group, duration)
        if groupBlocked then reason = "Cooldown de grupo " .. group end
        onCooldown = groupBlocked or onCooldown
      end
    end
  end
  return onCooldown, reason
end

local function shieldReplyDelay()
  local ping = g_game.getPing and tonumber(g_game.getPing()) or 0
  return math.max(180, math.min(500, ping * 2 + 40))
end

local function tryShieldSpell(words)
  words = shieldPhrase(words)
  if words == "" then shieldReason = "Formula vacia"; return false end
  local blocked, reason = shieldSpellBlocked(words)
  if blocked then shieldReason = reason or "Esperando cooldown"; return false end
  local lastAttempt = shieldAttemptAt[words]
  if lastAttempt and now - lastAttempt < shieldReplyDelay() then
    shieldReason = "Reintentando " .. words
    return false
  end
  shieldAttemptAt[words] = now
  -- Register before say: some clients synchronously report talk/cooldowns.
  shieldPending = {words=words, at=now}
  if safeCall(say, words) then
    shieldLastWords, shieldLastAt = words, now
    shieldReason = "Enviado: " .. words
    shieldRejected[words] = nil
    return true
  end
  shieldReason = "No se pudo enviar: " .. words
  shieldPending = nil
  shieldRejected[words] = true
  return false
end

local function handleSpellShield()
  if not config.ering.enabled or config.ering.mode ~= "spell" then return end

  local hp = hppercent() or 100
  local hasShield = protectiveShieldActive()
  if hasShield ~= lastShield and shieldPending then
    local expected = hasShield and shieldPhrase(config.ering.spellOn) or shieldPhrase(config.ering.spellOff)
    if shieldPending.words == expected and now - shieldPending.at <= 1500 then
      confirmShieldSpell(expected, shieldPending.at)
    end
  end
  lastShield = hasShield
  if hasShield then shieldPotionPendingUntil = 0 end

  -- OFF wins even when HP Item was configured above the removal threshold.
  -- Otherwise a recovered player can repeatedly drink and cancel the shield.
  if hp >= config.ering.removeAt then
    if hasShield then tryShieldSpell(config.ering.spellOff)
    else shieldReason = "Sin escudo: no necesita cancelar" end
    return
  end
  shieldReason = hasShield and "Escudo activo: esperando OFF" or "Sin escudo: esperando ON/MSP"
  if hasShield or now < shieldPotionPendingUntil then return end

  local wantsUtamo = hp <= config.ering.hpAt
  local words = shieldPhrase(config.ering.spellOn)
  if wantsUtamo then
    local lastAttempt = shieldAttemptAt[words]
    if lastAttempt and not shieldRejected[words] and now - lastAttempt < shieldReplyDelay() then return end
    -- Try Utamo first, then let the potion cover an unanswered or blocked cast.
    if (not shieldPending or shieldPending.words ~= words) and tryShieldSpell(words) then return end
  end

  if config.ering.manaItemId and config.ering.manaItemId > 0 then
    local itemHp = config.ering.shieldItemHp or config.ering.manaItemMp or 50
    if hp <= itemHp then
      local lastItem = lastMove.manaItem
      if (not lastItem or now - lastItem >= shieldItemDelay) and useItemOnSelf(config.ering.manaItemId) then
        lastMove["manaItem"] = now
        shieldPending = nil -- the potion's shield must not confirm a rejected Utamo
        shieldPotionPendingUntil = now + shieldReplyDelay()
        shieldReason = "MSP enviada: esperando escudo"
        return
      end
    end
  end

  if wantsUtamo and shieldPending and shieldPending.words == words then
    tryShieldSpell(words)
  end

end

local shieldTooltip, amuletTooltip
local function updateShieldTooltip()
  if not protectWindow or Helper and not Helper.valid() then return end
  local state = Inmortal.getShieldStatus()
  local value = "Escudo detectado: " .. (state.active and "SI" or "NO") ..
    "\nIndicador antiguo: " .. (state.legacy and "SI" or "NO") ..
    " | Escudo restante: " .. (state.amount ~= nil and tostring(state.amount) or "no disponible") ..
    "\nHP actual: " .. state.hp .. "% | OFF: " .. state.off .. "%" ..
    "\nEstado: " .. state.reason ..
    "\nUltimo envio: " .. (state.lastWords or "ninguno")
  if value ~= shieldTooltip then
    protectWindow.ering.label:setTooltip(value)
    protectWindow.ering.modeBtn:setTooltip(value)
    shieldTooltip = value
  end
  if lastProtectionAmuletRequest and lastProtectionAmuletRequest ~= amuletTooltip then
    protectWindow.amulet.label:setTooltip(lastProtectionAmuletRequest)
    amuletTooltip = lastProtectionAmuletRequest
  end
end

-- =========================
-- FINGER / ENERGY RING + MIGHT RING
-- =========================
local function handleFinger()
  local finger = getFinger()
  observeEquipment("finger", finger)
  local hp = hppercent() or 100

  -- =====================================================
  -- ENERGY RING TIENE PRIORIDAD DESDE ON HASTA OFF, AUNQUE SE CONSUMA
  -- =====================================================
  if config.ering.enabled and config.ering.mode == "ring" and config.ering.dangerItem and config.ering.dangerItem > 0 then
    local eringEquipped = isEquipped(finger, config.ering.dangerItem)
    local eringHpAt = config.ering.hpAt or 75
    local eringRemoveAt = config.ering.removeAt or math.min(100, eringHpAt + 2)

    -- Keep the ON/OFF phase even if the ring expires or its first equip
    -- is still awaiting acknowledgement. Might Ring must wait for OFF.
    if hp >= eringRemoveAt then
      eringProtectionActive = false
    elseif hp <= eringHpAt or eringEquipped then
      eringProtectionActive = true
    end

    if eringProtectionActive then
      eringPendingNormal = false
      markSlotDanger("finger")

      if not eringEquipped then
        -- Preserve a charged MR interrupted by ERing: resume protection when
        -- the shield ring is removed, rather than returning normal too early.
        if isEquipped(finger, 3048) then resumeMightAfterEring = true end
        equipDangerItem(config.ering.dangerItem, fingerSlot, "finger", dangerActionButtons.ering)
      end

      return
    end

    -- Si el Energy Ring está puesto y ya llegó al HP de OFF,
    -- se quita inmediatamente, conservando el OFF configurado.
    if eringEquipped and hp >= eringRemoveAt then
      if unequipToBack(finger, "finger") then
        -- El equipo normal espera la recuperacion de 500 ms.
        -- Esto NO bloquea al Might Ring.
        eringPendingNormal = true
        markSlotDanger("finger")
      end

      return
    end
  else
    eringPendingNormal = false
    eringProtectionActive = false
  end

  -- =====================================================
  -- MIGHT RING / RING DE PELIGRO
  -- Ya puede funcionar si Energy Ring NO está equipado.
  -- Si entra Might Ring, cancelamos el pendiente de ring normal.
  -- =====================================================
  finger = getFinger()

  local ringEquipped = isEquipped(finger, config.ring.dangerItem)

  if sectionDanger(config.ring) then
    eringPendingNormal = false
    markSlotDanger("finger")

    if not ringEquipped then
      equipDangerItem(config.ring.dangerItem, fingerSlot, "finger", dangerActionButtons.ring)
    end

    return
  end

  if resumeMightAfterEring then
    if isEquipped(finger, 3048) then resumeMightAfterEring = false
    else equipDangerItem(3048, fingerSlot, "finger", dangerActionButtons.ring) end
    return
  end

  -- A Might Ring already in use is retained until the server consumes it.
  -- Energy Ring still has priority above and keeps its configured ON/OFF.
  if isEquipped(finger, 3048) or normalGearBlocked() then return end

  -- =====================================================
  -- RING NORMAL DESPUÉS DEL ENERGY RING
  -- Esperar 500 ms por encima del margen de recuperacion.
  -- =====================================================
  if eringPendingNormal then
    if not slotSafe("finger") then
      return
    end

    local normalAfterEring = config.ering.normalItem or 0

    if normalAfterEring and normalAfterEring > 0 then
      finger = getFinger()

      if not isEquipped(finger, normalAfterEring) then
        moveItemToSlot(normalAfterEring, fingerSlot, "finger")
        return -- keep pending until the equipment change is observed
      end
    end

    eringPendingNormal = false
    return
  end

  -- =====================================================
  -- NORMAL RING DEL SISTEMA DE MIGHT RING
  -- =====================================================
  if not slotSafe("finger") then return end

  local normalRing = 0

  if config.ring.enabled and config.ring.normalItem and config.ring.normalItem > 0 then
    normalRing = config.ring.normalItem
  end

  if normalRing and normalRing > 0 then
    if not isEquipped(finger, normalRing) then
      if not moveItemToSlot(normalRing, fingerSlot, "finger") and ringEquipped then
        unequipToBack(finger, "finger")
      end
    end

    return
  end

  -- Si NO hay normal ring configurado, quitar solo el ring de peligro.
  if finger and ringEquipped then
    unequipToBack(finger, "finger")
  end
end

-- =========================
-- NECK / SSA
-- =========================
local function handleNeck()
  local neck = getNeck()
  observeEquipment("neck", neck)

  local section = config.amulet
  if not section.enabled then
    markSlotDanger("neck")
    return
  end

  local danger = sectionDanger(section)
  local amuletEquipped = isEquipped(neck, section.dangerItem)
  updateSlotRecovery("neck", not danger)

  if danger then
    if not amuletEquipped then
      equipDangerItem(section.dangerItem, neckSlot, "neck", dangerActionButtons.amulet)
    end
    return
  end

  -- Neck recovery depends on its own thresholds, even if a ring is active.
  -- Both values must stay above their thresholds for the recovery delay.
  if not slotSafe("neck", neckRecoveryDelay) then return end

  local normalAmulet = section.normalItem or 0
  if normalAmulet > 0 and inactiveId(normalAmulet) ~= inactiveId(section.dangerItem) then
    if isEquipped(neck, normalAmulet) then return end
    -- If the normal amulet cannot be seen, park the SSA before trying
    -- equip-by-ID. A request for a missing amulet may never be acknowledged.
    if not amuletEquipped or findItemSmart(normalAmulet) then
      if moveItemToSlot(normalAmulet, neckSlot, "neck") then return end
    end
  end

  if amuletEquipped then
    unequipToBack(neck, "neck")
  end
end

-- =========================
-- CICLO PRINCIPAL: eventos para respuesta inmediata y macro para reintentos.
-- =========================
-- Explains an otherwise silent "nothing happened": HP is low enough that a
-- section's threshold was crossed, but no section that is switched ON covers it.
local lastIdleExplainAt = 0
local function explainIdle()
  if now - lastIdleExplainAt < 5000 then return end
  lastIdleExplainAt = now
  local hp = hppercent() or 100
  local sections = {{"Energy Ring", config.ering}, {"Might Ring", config.ring}, {"SSA/Amuleto", config.amulet}}
  local crossed, covered, status = false, false, {}
  for _, entry in ipairs(sections) do
    local section = entry[2]
    local usable = section.enabled and (tonumber(section.dangerItem) or 0) > 0
    local threshold = tonumber(section.hpAt) or 0
    if hp <= threshold then
      crossed = true
      if usable then covered = true end
    end
    status[#status + 1] = entry[1] .. (section.enabled and " ON" or " OFF") .. "<=" .. threshold .. "%"
  end
  if crossed and not covered then
    HelperAPI.consoleLog("HP " .. hp .. "%: ninguna proteccion activa lo cubre", table.concat(status, " | "))
  end
end

local cycleRunning = false
local function runProtectionCycle()
  if not config.enabled then return end
  if cycleRunning then return end
  explainIdle()

  cycleRunning = true
  local ok, err = pcall(function()
    updateFingerRecovery()
    handleSpellShield()
    -- Share the global move gap fairly. A ring consumed between every poll
    -- must not take every turn while SSA is still waiting behind it.
    if lastEquipmentSlot == "finger" then
      handleNeck()
      handleFinger()
    else
      handleFinger()
      handleNeck()
    end
  end)
  cycleRunning = false
  if counterNeedsSync then
    updateCounterSlots()
    counterNeedsSync = false
  end
  if not ok then error(err) end
end

macro(10, function()
  runProtectionCycle()
end)

-- El contador sigue los cambios de inventario, incluso con Inmortal apagado.
-- La proteccion conserva sus eventos de HP/mana y sus reintentos de 10 ms.
local counterScanInterval = 1000
local function counterInventoryChange(slot, item)
  if slot==backSlot then
    normalGearDeparture={}
    mainSupplySearch=nil;mainSupplyAfter=0
    supplyOpenLinks={}
    supplyRejectedContainers={}
    for _,container in pairs(ApiCompat.getContainers()) do supplyRejectedContainers[container]=true end
    return
  end
  local slotKey
  if slot == fingerSlot then
    slotKey = "finger"
  elseif slot == neckSlot then
    slotKey = "neck"
  else
    return
  end
  local pending = pendingEquip[slotKey]
  observeEquipment(slotKey, item)

  -- Algunos clientes notifican dentro de move/equip. Esperar a que termine
  -- el ciclo permite aplicar la supresion de movimientos propios primero.
  if cycleRunning then
    counterNeedsSync = true
    return
  end

  updateCounterSlot(slotKey, item)
  if config.enabled and pending and not pendingEquip[slotKey] and type(schedule) == "function" then
    schedule(0, runProtectionCycle)
  end
end

if type(onPlayerInventoryChange) == "function" then
  onPlayerInventoryChange(counterInventoryChange)
elseif type(onInventoryChange) == "function" then
  onInventoryChange(function(creature, slot, item)
    if creature == player then counterInventoryChange(slot, item) end
  end)
else
  counterScanInterval = 250
end

updateCounterSlots()
local lastCounterScanAt = now
macro(250, function()
  if counterNeedsSync or now - lastCounterScanAt >= counterScanInterval then
    updateCounterSlots()
    lastCounterScanAt = now
    counterNeedsSync = false
  end

  if now - lastCounterLabelAt >= 250 then
    updateCounterLabel()
    updateShieldTooltip()
    lastCounterLabelAt = now
  end
end)

onPlayerHealthChange(function()
  if not config.enabled then return end

  runProtectionCycle()
end)

onManaChange(function()
  if config.enabled then runProtectionCycle() end
end)

macro(500, function()
  if not config.enabled then return end
  -- Native equip-by-ID does not need to open supply backpacks first.
  if type(g_game.equipItemId) == "function" then return end
  maintainSupplyContainer(config.ring, "might")
  maintainSupplyContainer(config.amulet, "ssa")
end)
