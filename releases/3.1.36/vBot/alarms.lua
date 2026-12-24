UI.Separator()
setDefaultTab("Tools")
local panelName = "alarms"
local ui = setupUI([[
Panel
  height: 19

  HelperThemePower
    id: title
    anchors.top: parent.top
    anchors.left: parent.left
    text-align: center
    width: 130
    !text: tr('Alarms')

  HelperThemeButton
    id: alerts
    anchors.top: prev.top
    anchors.left: prev.right
    anchors.right: parent.right
    margin-left: 3
    height: 17
    text: Edit

]])
ui:setId(panelName)

if not storage[panelName] then
  storage[panelName] = {}
end

local config = storage[panelName]
local alarmIconControl
local iconManaged = false

ui.title:setOn(config.enabled)
ui.title.onClick = function(widget)
  config.enabled = not config.enabled
  widget:setOn(config.enabled)
end

local window = UI.createWindow("AlarmsWindow")
window:hide()

window.phoneButton.onClick = function()
  if RinoNotify and type(RinoNotify.open) == "function" then RinoNotify.open() end
end

ui.alerts.onClick = function()
  window:show()
  window:raise()
  window:focus()
end

local widgets = 
{
  "AlarmCheckBox", 
  "AlarmCheckBoxAndSpinBox", 
  "AlarmCheckBoxAndTextEdit"
}

local parents = 
{
  window.list, 
  window.settingsList
}


-- type
addAlarm = function(id, title, defaultValue, alarmType, parent, tooltip)
  local widget = UI.createWidget(widgets[alarmType], parents[parent])
  widget:setId(id)

  if type(config[id]) ~= 'table' then
    config[id] = {
      enabled = alarmType == 1 and defaultValue or false,
      value = alarmType == 2 and defaultValue or nil,
      text = alarmType == 3 and defaultValue or nil,
    }
  end

  widget.tick:setText(title)
  widget.tick:setChecked(config[id].enabled)
  widget.tick:setTooltip(tooltip)
  
  if id == "alarmIcon" then alarmIconControl = widget.tick end
  widget.tick.onClick = function()
    config[id].enabled = not config[id].enabled
    widget.tick:setChecked(config[id].enabled)
    if id == "alarmIcon" and Alarms and type(Alarms.onIconVisibilityChange) == "function" then
      Alarms.onIconVisibilityChange(config[id].enabled)
    end
  end

  if alarmType == 2 then
    widget.value:setValue(config[id].value)
    widget.value.onValueChange = function(widget, value)
      config[id].value = value
    end
  elseif alarmType == 3 then
    widget.text:setText(config[id].value)
    widget.text.onTextChange = function(widget, newText)
      config[id].value = newText
    end
  end

end

-- settings
addAlarm("ignoreFriends", "Ignore Friends", true, 1, 2)
addAlarm("flashClient", "Flash Client", true, 1, 2)
addAlarm("alarmIcon", "Create Icon", true, 1, 2)

-- alarm list
addAlarm("lowSupplies", "Low Supplies", false, 1, 1, "You have to configure 'Supply Settings' in CaveBot.")
addAlarm("lowHealth", "Low Health", 20, 2, 1)
addAlarm("lowMana", "Low Mana", 20, 2, 1)
addAlarm("damageTaken", "Damage Taken", false, 1, 1)
addAlarm("playerAttack", "Player Attack", false, 1, 1)

UI.Separator(window.list)

addAlarm("privateMsg", "Private Message", false, 1, 1)
addAlarm("defaultMsg", "Default Message", false, 1, 1)
addAlarm("customMessage", "Custom Message:", "", 3, 1, "You can add text, that if found in any incoming message will trigger alert.\n You can add many, just separate them by comma.")

UI.Separator(window.list)

addAlarm("creatureDetected", "Creature Detected", false, 1, 1)
addAlarm("playerDetected", "Player Detected", false, 1, 1)
addAlarm("creatureName", "Creature Name:", "", 3, 1, "You can add a name or part of it, that if found in any visible creature name will trigger alert.\nYou can add many, just separate them by comma.")


local lastCall = now
local function alarm(file, windowText)
  if now - lastCall < 2000 then return end -- 2s delay
  lastCall = now

  if not g_resources.fileExists(file) then
    file = "/sounds/alarm.ogg"
  end
  
  if file == "/sounds/alarm.ogg" then
    lastCall = now + 4000 -- alarm.ogg length is 6s
  end
  
  -- g_app.getOs and g_window.flash are missing in some clients (e.g. Valkaris).
  -- Without these guards the error aborted the alarm before its sound played.
  if config.flashClient.enabled and type(g_window) == "table" and type(g_window.flash) == "function" then
    local app = g_app or (modules and modules.game_bot and modules.game_bot.g_app)
    local ok, osName = pcall(function() return app and app.getOs and app.getOs() or nil end)
    if not ok or osName == nil or osName == "windows" then pcall(g_window.flash) end
  end
  g_window.setTitle(player:getName() .. " - " .. windowText)
  playSound(file)
end

-- damage taken & custom message
onTextMessage(function(mode, text)
  if not config.enabled then return end
  if mode == 22 and config.damageTaken.enabled then
    return alarm('/sounds/magnum.ogg', "Damage Received!")
  end

  if config.customMessage.enabled then
    local alertText = config.customMessage.value
    if alertText:len() > 0 then
      text = text:lower()
      local parts = string.split(alertText, ",")

      for i=1,#parts do
        local part = parts[i]
        part = part:trim()
        part = part:lower()

        if text:find(part) then
          return alarm('/sounds/magnum.ogg', "Special Message!")
        end
      end
    end
  end
end)

-- default, private message & custom message
onTalk(function(name, level, mode, text, channelId, pos)
  if not config.enabled then return end
  if name == player:getName() then return end -- ignore self messages
  if config.ignoreFriends.enabled and isFriend(name) then return end -- ignore friends if enabled

  if mode == 1 and config.defaultMsg.enabled then
    return alarm("/sounds/magnum.ogg", "Default Message!")
  end

  if mode == 4 and config.privateMsg.enabled then
    return alarm("/sounds/Private_Message.ogg", "Private Message!")
  end

  if config.customMessage.enabled then
    local alertText = config.customMessage.value
    if alertText:len() > 0 then
      text = text:lower()
      local parts = string.split(alertText, ",")

      for i=1,#parts do
        local part = parts[i]
        part = part:trim()
        part = part:lower()

        if text:find(part) then
          return alarm('/sounds/magnum.ogg', "Special Message!")
        end
      end
    end
  end
end)

-- health, mana, specs & supplies
macro(500, function() 
  if not config.enabled then return end
  if config.lowHealth.enabled then
    if hppercent() < config.lowHealth.value then
      return alarm("/sounds/Low_Health.ogg", "Low Health!")
    end
  end

  if config.lowMana.enabled then
    if hppercent() < config.lowMana.value then
      return alarm("/sounds/Low_Mana.ogg", "Low Mana!")
    end
  end

  if config.lowSupplies.enabled then
    if hasSupplies() ~= true then
      return alarm("/sounds/alarm.ogg", "Low Supplies!")
    end
  end

  for i, spec in ipairs(getSpectators()) do
    if not spec:isLocalPlayer() and not (config.ignoreFriends.enabled and isFriend(spec)) then

      if config.creatureDetected.enabled then
        return alarm("/sounds/magnum.ogg", "Creature Detected!")
      end

      if spec:isPlayer() then 
        if spec:isTimedSquareVisible() and config.playerAttack.enabled then
          return alarm("/sounds/Player_Attack.ogg", "Player Attack!")
        end
        if config.playerDetected.enabled then
          return alarm("/sounds/Player_Detected.ogg", "Player Detected!")
        end
      end

      if config.creatureName.enabled then
        local name = spec:getName():lower()
        local fragments = string.split(config.creatureName.value, ",")
        
        for i=1,#fragments do
          local frag = fragments[i]:trim():lower()

          if name:lower():find(frag) then
            return alarm("/sounds/alarm.ogg", "Special Creature Detected!")
          end
        end
      end
    end
  end
end)

Alarms = {} -- global table

Alarms.isOff = function()
  return not config.enabled
end

Alarms.isOn = function()
  return config.enabled
end

Alarms.setOff = function()
  config.enabled = false
  ui.title:setOn(config.enabled)
end

Alarms.setOn = function()
  config.enabled = true
  ui.title:setOn(config.enabled)
end

Alarms.isIconVisible = function()
  return config.alarmIcon and config.alarmIcon.enabled == true
end
Alarms.setIconVisible = function(value)
  config.alarmIcon.enabled = value == true
  if alarmIconControl then alarmIconControl:setChecked(config.alarmIcon.enabled) end
end
Alarms.manageIcon = function()
  iconManaged = true
  if aIcon then aIcon:hide() end
end

-- ==========================================
-- ICONO DE ALARMAS CORREGIDO
-- ==========================================
if true then
  -- Agregamos un item (3456) para que el botón no colapse, pero lo haremos invisible
  aIcon = addIcon("aI",{text="Alarms\n ", item=3456, switchable=false, moveable=true}, function()
    if Alarms.isOff() then 
      Alarms.setOn()
    else 
      Alarms.setOff()
    end
  end)
  
  if aIcon then
    aIcon:setSize({height=35, width=60}) -- Ajuste de área de clic
    if aIcon.item then aIcon.item:setOpacity(0) end -- Ítem invisible
    -- Alineamos el texto al centro para que el clic sea preciso
    aIcon.text:addAnchor(AnchorVerticalCenter, 'parent', AnchorVerticalCenter)
    aIcon.text:setFont('verdana-11px-rounded')
    aIcon:breakAnchors()
    aIcon:move(200,155) -- Posición debajo de Cave/Target
    aIcon:hide()
  end

  macro(250,function()
    if iconManaged then return end -- visibility belongs to the icon editor after handoff
    -- IMPORTANTE: Verificamos si existe la tabla alarmIcon antes de leer .enabled
    local a = config.alarmIcon and config.alarmIcon.enabled
    
    if a and aIcon then
      aIcon:show()
      if Alarms.isOn() then
        aIcon.text:setColoredText({"Alarms\n","white","ON","green"})
      else
        aIcon.text:setColoredText({"Alarms\n","white","OFF","red"})
      end
    elseif aIcon then
      aIcon:hide()
    end
  end)
end