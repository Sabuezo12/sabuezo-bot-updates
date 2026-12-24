setDefaultTab("Cave")
local panelName = "supplies"
local DEFAULT_SUPPLY_STAMINA = 2340 -- 39:00; the engine uses minutes.
local function supplyTimeText(minutes)
  return string.format("%02d:%02d", math.floor(minutes / 60), minutes % 60)
end
local function parseSupplyTime(text)
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local hours, minutes = text:match("^(%d%d?):(%d%d)$")
  if not hours and text:match("^%d%d?$") then hours, minutes = text, "0" end
  hours, minutes = tonumber(hours), tonumber(minutes)
  if not hours or not minutes or minutes > 59 or hours * 60 + minutes > 2520 then return nil end
  return hours * 60 + minutes
end
local function normalizeSupplyStamina(profile)
  local minutes = tonumber(profile.staminaValue)
  if not minutes and type(profile.staminaValue) == "string" then minutes=parseSupplyTime(profile.staminaValue) end
  if not minutes or minutes ~= minutes or minutes < 0 or minutes > 2520 or (minutes == 0 and not profile.staminaHours) then
    minutes=DEFAULT_SUPPLY_STAMINA
  end
  profile.staminaValue=math.floor(minutes)
  profile.staminaHours=true
end
local function newSupplyProfile()
  return {items={}, staminaValue=DEFAULT_SUPPLY_STAMINA, staminaHours=true}
end
local function mainSupplyProfileName()
  local name
  if HelperProfiles and HelperProfiles.valid() then name=HelperProfiles.name() end
  if not name or name == "" or name == "?" then name=player and player:getName() end
  name=tostring(name or "Default"):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then name="Default" end
  if name == "currentProfile" or name == "_legacyDefaultProfile" then name="Perfil: " .. name end
  return name
end
local mainProfileName=mainSupplyProfileName()


if not SuppliesConfig[panelName] or SuppliesConfig[panelName].item1 then
  SuppliesConfig[panelName] = {
    currentProfile = mainProfileName,
    [mainProfileName] = newSupplyProfile()
  }
end

local function convertOldConfig(config)
  if config and config.items then
    return config
  end -- config is new

  local newConfig = {
    items = {},
    capSwitch = config.capSwitch,
    SoftBoots = config.SoftBoots,
    imbues = config.imbues,
    staminaSwitch = config.staminaSwitch,
    capValue = config.capValue,
    staminaValue = config.staminaValue
  }

  local items = {
    config.item1,
    config.item2,
    config.item3,
    config.item4,
    config.item5,
    config.item6
  }
  local mins = {
    config.item1Min,
    config.item2Min,
    config.item3Min,
    config.item4Min,
    config.item5Min,
    config.item6Min
  }
  local maxes = {
    config.item1Max,
    config.item2Max,
    config.item3Max,
    config.item4Max,
    config.item5Max,
    config.item6Max
  }

  for i, item in ipairs(items) do
    if item > 100 then
      local min = mins[i]
      local max = maxes[i]
      newConfig.items[tostring(item)] = {
        min = min,
        max = max,
        avg = 0
      }
    end
  end

  return newConfig
end

-- convert old configs
for k, profile in pairs(SuppliesConfig[panelName]) do
  if type(profile) == 'table' then
    SuppliesConfig[panelName][k] = convertOldConfig(profile)
    normalizeSupplyStamina(SuppliesConfig[panelName][k])
  end
end

local profiles = SuppliesConfig[panelName]
if type(profiles[mainProfileName]) ~= "table" then
  if mainProfileName ~= "Default" and type(profiles.Default) == "table" then
    profiles[mainProfileName]=profiles.Default
    profiles.Default=nil
    profiles._legacyDefaultProfile=mainProfileName
  else
    profiles[mainProfileName]=newSupplyProfile()
  end
end
if not profiles.currentProfile or (profiles.currentProfile == "Default" and mainProfileName ~= "Default") then
  profiles.currentProfile=mainProfileName
end

-- Cambios de supplies preparados desde fuera (_helper_profiles/supplies-push.json).
-- Con el cliente abierto, editar Supplies.json no sirve: al recargar, el bot guarda primero lo
-- que tiene en memoria. Este archivo se aplica una sola vez por version, al cargar, sobre el
-- perfil de supplies del personaje: agrega/reemplaza esos items y la capacidad.
pcall(function()
  if type(configDir) ~= "string" or type(json) ~= "table" then return end
  local path = configDir:gsub("/+$", "") .. "/_helper_profiles/supplies-push.json"
  if not g_resources.fileExists(path) then return end
  local push = json.decode(g_resources.readFileContents(path))
  if type(push) ~= "table" or type(push.version) ~= "number" or type(push.profiles) ~= "table" then return end
  local done = type(SuppliesConfig._pushApplied) == "table" and SuppliesConfig._pushApplied or {}
  SuppliesConfig._pushApplied = done
  local key = mainProfileName:lower()
  if (tonumber(done[key]) or 0) >= push.version then return end
  local change
  for name, value in pairs(push.profiles) do
    if tostring(name):lower() == key then change = value end
  end
  if type(change) ~= "table" then return end
  local target = profiles[mainProfileName]
  if type(target.items) ~= "table" or target.items[1] ~= nil then target.items = {} end
  if type(change.items) == "table" then
    for id, data in pairs(change.items) do
      if tonumber(id) and type(data) == "table" then
        target.items[tostring(id)] = {max = tonumber(data.max) or 0, min = tonumber(data.min) or 0, avg = tonumber(data.avg) or 0}
      end
    end
  end
  if change.capValue ~= nil then target.capValue = tostring(change.capValue) end
  if change.capSwitch ~= nil then target.capSwitch = change.capSwitch == true end
  profiles.currentProfile = mainProfileName
  done[key] = push.version
  if RinoConsole and RinoConsole.valid and RinoConsole.valid() then
    RinoConsole.log("action", "Supplies", "Supplies actualizados desde supplies-push.json (version " .. push.version .. ")")
  end
end)

local currentProfile = SuppliesConfig[panelName].currentProfile
local config = SuppliesConfig[panelName][currentProfile]

local function registerSupplyCounter(id, data)
  id = tonumber(id)
  if not id or id <= 0 then return end
  if vBot.ItemCounter and vBot.ItemCounter.registerSupplyItem then
    vBot.ItemCounter.registerSupplyItem(id, data)
  elseif vBot.ItemCounter and vBot.ItemCounter.registerItemId then
    vBot.ItemCounter.registerItemId(id)
  end
end

local function trimAlias(text)
  return tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function updateAliasButton(widget, alias)
  if not widget then return end
  alias = trimAlias(alias)
  widget._alias = alias
  widget:setText(alias ~= "" and "Log*" or "Log")
  widget:setTooltip(alias ~= "" and ("Server Log: " .. alias .. "\nClick para editar el nombre.") or "Click para poner el nombre del item en Server Log.")
end

vBotConfigSave("supply")

if not config then
  for k, v in pairs(SuppliesConfig[panelName]) do
    if type(v) == "table" then
      SuppliesConfig[panelName].currentProfile = k
      config = SuppliesConfig[panelName][k]
      break
    end
  end
end

function getEmptyItemPanels()
  local panel = SuppliesWindow.items
  local count = 0

  for i, child in ipairs(panel:getChildren()) do
    count = child:getId() == "blank" and count + 1 or count
  end

  return count
end

function deleteFirstEmptyPanel()
  local panel = SuppliesWindow.items

  for i, child in ipairs(panel:getChildren()) do
    if child:getId() == "blank" then
      child:destroy()
      break
    end
  end
end

function clearEmptyPanels()
  local panel = SuppliesWindow.items

  if panel:getChildCount() > 1 then
    if getEmptyItemPanels() > 1 then
      deleteFirstEmptyPanel()
    end
  end
end

function addItemPanel()
  local parent = SuppliesWindow.items
  local childs = parent:getChildCount()
  local panel = UI.createWidget("ItemPanel", parent)
  local item = panel.id
  local min = panel.min
  local max = panel.max
  local avg = panel.avg
  local alias = panel.alias
  local aliasValue = panel.aliasValue

  panel:setId("blank")
  item:setShowCount(false)
  updateAliasButton(alias, "")

  item.onItemChange = function(widget)
    local id = HelperClientCompat.itemIdFromWidget(widget)
    local panelId = panel:getId()

    -- empty, verify
    if id < 100 then
      config.items[panelId] = nil
      panel:setId("blank")
      aliasValue:setText("")
      updateAliasButton(alias, "")
      clearEmptyPanels() -- clear empty panels if any
      return
    end

    -- itemId was not changed, ignore
    if tonumber(panelId) == id then
      return
    end

    -- check if isnt already added
    if config.items[tostring(id)] then
      warn("vBot[Drop Tracker]: Item already added!")
      HelperClientCompat.setItemIdForDisplay(widget,0)
      return
    end

    -- new item id
    if panelId ~= "blank" then
      config.items[tostring(panelId)] = nil
    end

    config.items[tostring(id)] = config.items[tostring(id)] or {} -- min, max, avg
    local aliasText = trimAlias(aliasValue:getText())
    if aliasText ~= "" then
      config.items[tostring(id)].alias = aliasText
    end
    registerSupplyCounter(id, config.items[tostring(id)])
    panel:setId(id)
    addItemPanel() -- add new panel
  end

  aliasValue.onTextChange = function(widget, text)
    local aliasText = trimAlias(text)
    updateAliasButton(alias, aliasText)

    local id = HelperClientCompat.itemIdFromWidget(item)
    if id > 100 then
      local key = tostring(id)
      config.items[key] = config.items[key] or {}
      config.items[key].alias = aliasText ~= "" and aliasText or nil
      registerSupplyCounter(id, config.items[key])
    end
  end

  alias.onClick = function()
    if HelperClientCompat.itemIdFromWidget(item) <= 100 then return end
    local window = (Helper and Helper.editText or modules.client_textedit.show)(
      aliasValue,
      {
        title = "Nombre en Server Log",
        description = "Escribe como aparece este item en Server Log. Puedes poner varios separados por coma."
      }
    )
    schedule(50, function()
      if window then
        window:raise()
        window:focus()
      end
    end)
  end

  return panel
end

SuppliesWindow = UI.createWindow("SuppliesWindow")
SuppliesWindow:hide()

UI.Button(
  "Supply Settings",
  function()
    if SuppliesWindow:isVisible() then
      SuppliesWindow:hide()
    else
      Supplies.show()
    end
  end
)

local supplyTimeTooltip="Horas:minutos de stamina. Ejemplo: 39:00 (39 horas); escribir 39 equivale a 39:00. Rango 00:00 a 42:00. Enter o Guardar aplica el valor."
local function supplyTimeFeedback(valid)
  local input=SuppliesWindow.staminaValue
  input:setBorderColor(valid and "#6a8492" or "#ffad72")
  input:setTooltip(valid and supplyTimeTooltip or "Stamina invalida: usa HH:MM entre 00:00 y 42:00. Se conserva el ultimo valor valido.")
end
local function commitSupplyTime()
  local minutes=parseSupplyTime(SuppliesWindow.staminaValue:getText())
  supplyTimeFeedback(minutes ~= nil)
  if minutes == nil then return false end
  config.staminaValue=minutes
  config.staminaHours=true
  SuppliesWindow.staminaValue:setText(supplyTimeText(minutes))
  return true
end


-- load settings
local function loadSettings()
  -- panels
  SuppliesWindow.items:destroyChildren()

  for id, data in pairs(config.items) do
    local widget = addItemPanel()
    widget:setId(id)
    HelperClientCompat.setItemIdForDisplay(widget.id,tonumber(id))
    registerSupplyCounter(id, data)
    widget.min:setText(data.min)
    widget.max:setText(data.max)
    widget.avg:setText(data.avg)
    widget.aliasValue:setText(data.alias or data.name or data.logName or "")
    updateAliasButton(widget.alias, widget.aliasValue:getText())
  end
  addItemPanel() -- add empty panel

  -- switches and values
  SuppliesWindow.capSwitch:setOn(config.capSwitch)
  SuppliesWindow.SoftBoots:setOn(config.SoftBoots)
  SuppliesWindow.imbues:setOn(config.imbues)
  SuppliesWindow.staminaSwitch:setOn(config.staminaSwitch)
  SuppliesWindow.capValue:setText(config.capValue or 0)
  normalizeSupplyStamina(config)
  SuppliesWindow.staminaValue:setText(supplyTimeText(config.staminaValue))
  supplyTimeFeedback(true)
end
loadSettings()

-- save settings
local function saveSettings()
  if not commitSupplyTime() then return false end
  local currentProfile = SuppliesConfig[panelName].currentProfile
  SuppliesConfig[panelName][currentProfile].items = {}
  local parent = SuppliesWindow.items

  -- items
  for i, panel in ipairs(parent:getChildren()) do
    if HelperClientCompat.itemIdFromWidget(panel.id) > 100 then
      local id = tostring(HelperClientCompat.itemIdFromWidget(panel.id))
      local min = panel.min:getValue()
      local max = panel.max:getValue()
      local avg = panel.avg:getValue()
      local alias = trimAlias(panel.aliasValue and panel.aliasValue:getText() or "")

      local itemData = {
        min = min,
        max = max,
        avg = avg
      }
      if alias ~= "" then
        itemData.alias = alias
      end

      SuppliesConfig[panelName][currentProfile].items[id] = itemData
    end
  end

  vBotConfigSave("supply")
end
SuppliesWindow.onVisibilityChange = function(widget, visible)
  if not visible then
    -- Closing discards an incomplete time draft and still saves the item rows.
    if not parseSupplyTime(SuppliesWindow.staminaValue:getText()) then
      SuppliesWindow.staminaValue:setText(supplyTimeText(config.staminaValue))
    end
    saveSettings()
  end
end
SuppliesWindow.saveButton.onClick = saveSettings
SuppliesWindow.closeButton.onClick = function()
  SuppliesWindow:hide()
  if Helper and Helper.valid() and not Helper.isFloating(SuppliesWindow) then Helper.openModule("cavebot") end
end

local function refreshProfileList()
  local profiles = SuppliesConfig[panelName]

  SuppliesWindow.profiles:destroyChildren()
  for k, v in pairs(profiles) do
    if type(v) == "table" then
      local label = UI.createWidget("ProfileLabel", SuppliesWindow.profiles)
      label:setText(k)
      label:setTooltip("Click to load this profile. \nDouble click to change the name.")
      label.remove.onClick = function()
        local childs = SuppliesWindow.profiles:getChildCount()
        if childs == 1 then
          return info("vBot[Supplies] You need at least one profile!")
        end
        profiles[k] = nil
        label:destroy()
        vBotConfigSave("supply")
      end
      label.onDoubleClick = function(widget)
        local window =
          (Helper and Helper.editText or modules.client_textedit.show)(
          widget,
          {title = "Set Profile Name", description = "Enter a new name for selected profile"}
        )
        schedule(
          50,
          function()
            window:raise()
            window:focus()
          end
        )
      end
      label.onClick = function()
        SuppliesConfig[panelName].currentProfile = label:getText()
        config = SuppliesConfig[panelName][label:getText()]
        loadSettings()
        vBotConfigSave("supply")
      end
      label.onTextChange = function(widget, text)
        currentProfile = text
        SuppliesConfig[panelName].currentProfile = text
        profiles[text] = profiles[k]
        profiles[k] = nil
        if profiles._legacyDefaultProfile == k then profiles._legacyDefaultProfile=text end
        vBotConfigSave("supply")
      end
    end
  end
end
refreshProfileList()

local function setProfileFocus()
  for i, v in ipairs(SuppliesWindow.profiles:getChildren()) do
    local name = v:getText()
    if name == SuppliesConfig[panelName].currentProfile then
      return v:focus()
    end
  end
end
setProfileFocus()

SuppliesWindow.newProfile.onClick = function()
  local n = SuppliesWindow.profiles:getChildCount()
  if n > 60 then
    return info("vBot[Supplies] - max profile count reached!")
  end
  local name = "Profile #" .. n + 1
  while SuppliesConfig[panelName][name] ~= nil do
    n = n + 1
    name = "Profile #" .. n + 1
  end
  SuppliesConfig[panelName][name] = newSupplyProfile()
  refreshProfileList()
  setProfileFocus()
  vBotConfigSave("supply")
end

SuppliesWindow.capSwitch.onClick = function(widget)
  config.capSwitch = not config.capSwitch
  widget:setOn(config.capSwitch)
end

SuppliesWindow.SoftBoots.onClick = function(widget)
  config.SoftBoots = not config.SoftBoots
  widget:setOn(config.SoftBoots)
end

SuppliesWindow.imbues.onClick = function(widget)
  config.imbues = not config.imbues
  widget:setOn(config.imbues)
end

SuppliesWindow.staminaSwitch.onClick = function(widget)
  config.staminaSwitch = not config.staminaSwitch
  widget:setOn(config.staminaSwitch)
end

SuppliesWindow.capValue.onTextChange = function(widget, text)
  local value = tonumber(SuppliesWindow.capValue:getText())
  if not value then
    SuppliesWindow.capValue:setText(0)
    config.capValue = 0
  else
    text = text:match("0*(%d+)")
    config.capValue = text
  end
end

SuppliesWindow.staminaValue.onTextChange = function(widget, text)
  supplyTimeFeedback(parseSupplyTime(text) ~= nil)
end
SuppliesWindow.staminaValue.onEnter = function()
  return commitSupplyTime()
end
SuppliesWindow.staminaValue.onFocusChange = function(widget, focused)
  if not focused and not commitSupplyTime() then
    widget:setText(supplyTimeText(config.staminaValue))
    supplyTimeFeedback(true)
  end
end

Supplies = {} -- public functions
Supplies.save = saveSettings
Supplies.show = function()
  SuppliesWindow:show()
  SuppliesWindow:raise()
  SuppliesWindow:focus()
end

Supplies.getItemsData = function()
  local t = {}
  if vBot.ItemCounter and vBot.ItemCounter.clearSupplyItems then
    vBot.ItemCounter.clearSupplyItems()
  end
  -- items
  for i, panel in ipairs(SuppliesWindow.items:getChildren()) do
    if HelperClientCompat.itemIdFromWidget(panel.id) > 100 then
      local id = tostring(HelperClientCompat.itemIdFromWidget(panel.id))
      local min = panel.min:getValue()
      local max = panel.max:getValue()
      local avg = panel.avg:getValue()
      local alias = trimAlias(panel.aliasValue and panel.aliasValue:getText() or "")

      local itemData = {
        min = min,
        max = max,
        avg = avg
      }
      if alias ~= "" then
        itemData.alias = alias
      end

      t[id] = itemData
      registerSupplyCounter(id, itemData)
    end
  end

  config.items = t
  return t
end

Supplies.isSupplyItem = function(id)
  local data = Supplies.getItemsData()
  id = tostring(id)

  if data[id] then
    return data[id]
  else
    return false
  end
end

-- The remembered count only goes down with Server Log lines ("Using one of N ..."); a
-- refill seen in the backpack can only raise it. If those lines stop being read, the
-- count stays as it was, is saved with the profile and the supply check believes it for
-- days. A count nothing confirmed for SUPPLY_STALE_MS, with fewer than the minimum in
-- view (and some in view, so not just a closed backpack), gives way to what is in view.
local SUPPLY_STALE_MS = 10 * 60 * 1000
Supplies.lastCheck = {}
Supplies.hasEnough = function()
  local data = Supplies.getItemsData()

  if vBot.ItemCounter and vBot.ItemCounter.refreshVisible then
    vBot.ItemCounter.refreshVisible()
  end

  local report = {}
  Supplies.lastCheck = report
  for id, values in pairs(data) do
    id = tonumber(id)
    registerSupplyCounter(id, values)
    local minimum = tonumber(values.min) or 0
    local visible = player and player:getItemsCount(id) or 0
    local current = tonumber(itemAmount(id)) or 0
    local source = "unknown"
    if vBot.ItemCounter and vBot.ItemCounter.getAmountInfo then
      current, source = vBot.ItemCounter.getAmountInfo(id, visible)
      current = tonumber(current) or 0
    end
    local age = vBot.ItemCounter and vBot.ItemCounter.getAgeMs and vBot.ItemCounter.getAgeMs(id)
    -- The server's own count (source "native", Thornia) is never stale.
    if source ~= "native" and current >= minimum and visible > 0 and visible < minimum and age and age >= SUPPLY_STALE_MS then
      if vBot.ItemCounter.set then vBot.ItemCounter.set(id, visible, "visible", 0) end
      source = "visible; contador sin confirmar " .. math.floor(age / 60000) .. " min decia " .. current
      current = visible
    end
    report[#report + 1] = {id = id, amount = current, source = source, visible = visible, min = minimum}

    if current < minimum then
      return {id=id, amount=current, source=source}
    end
  end

  return true
end

-- "53164: 1181 (log, visible 150, min 200)" for the supply check line.
Supplies.describeLastCheck = function()
  local parts = {}
  for _, entry in ipairs(Supplies.lastCheck or {}) do
    parts[#parts + 1] = entry.id .. ": " .. entry.amount .. " (" .. tostring(entry.source) .. ", visible " ..
      entry.visible .. ", min " .. entry.min .. ")"
  end
  return table.concat(parts, "; ")
end

hasSupplies = Supplies.hasEnough

Supplies.setAverageValues = function(data)
  for id, amount in pairs(data) do
    local widget = SuppliesWindow.items[id]

    if widget then
      widget.avg:setText(amount)
    end
  end
end

Supplies.addSupplyItem = function(id, min, max, avg, alias)
  if not id then
    return
  end
  -- by F.Almeida
  local itemData = {min = min, max = max, avg = avg}
  alias = trimAlias(alias)
  if alias ~= "" then
    itemData.alias = alias
  end
  registerSupplyCounter(id, itemData)
  local pro = SuppliesConfig[panelName].currentProfile
  SuppliesConfig[panelName][pro]["items"][tostring(id)] = itemData
  vBotConfigSave("supply")
  loadSettings()
  refreshProfileList()
  setProfileFocus()
end

Supplies.getAdditionalData = function()
  local data = {
    stamina = {enabled = config.staminaSwitch, value = config.staminaValue},
    capacity = {enabled = config.capSwitch, value = config.capValue},
    softBoots = {enabled = config.SoftBoots},
    imbues = {enabled = config.imbues}
  }
  return data
end

Supplies.getFullData = function()
  local data = {
    items = Supplies.getItemsData(),
    additional = Supplies.getAdditionalData()
  }
  
  return data
end

-- by F.Almeida
Supplies.changeProfile = function(profile)
  if profile == "Default" and not SuppliesConfig[panelName].Default and SuppliesConfig[panelName]._legacyDefaultProfile then
    profile=SuppliesConfig[panelName]._legacyDefaultProfile
  end
  if not SuppliesConfig[panelName][profile] then
    return warn("[Supplies] Profile not found")
  end
  SuppliesConfig[panelName].currentProfile = profile
  currentProfile = SuppliesConfig[panelName].currentProfile
  config = SuppliesConfig[panelName][currentProfile]
  loadSettings()
  refreshProfileList()
  setProfileFocus()
end

Supplies.createProfile = function(profileName)
  if SuppliesConfig[panelName][profileName] then
    return warn("[Supplies] Profile already exists")
  end
  SuppliesConfig[panelName][profileName] = newSupplyProfile()
  vBotConfigSave("supply")
end
