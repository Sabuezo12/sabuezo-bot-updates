-- securing storage namespace
local panelName = "extras"
storage[panelName] = storage[panelName] or {}
local settings = storage[panelName]

-- Bot Settings keeps this script's storage and controls, but shares one window.
CaveBotConfigsWindow = BotSettings.window
local leftPanel, rightPanel = BotSettings.getColumns("cave")

-- objects made by Kondrah - taken from creature editor, minor changes to adapt
local addCheckBox = function(id, title, defaultValue, dest, tooltip)
  local widget = UI.createWidget('BotSettingsCheckBox', dest)
  widget.onClick = function()
    widget:setOn(not widget:isOn())
    settings[id] = widget:isOn()
  end
  widget:setText(title)
  widget:setTooltip(tooltip)
  if settings[id] == nil then
    widget:setOn(defaultValue)
  else
    widget:setOn(settings[id])
  end
  settings[id] = widget:isOn()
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
end

-- infinite=true: the slider gets one extra step past `max`; that last position
-- means "no limit" (shown as "Infinito") and is stored as a value above `max`.
local addScrollBar = function(id, title, min, max, defaultValue, dest, tooltip, infinite)
  local widget = UI.createWidget('BotSettingsScrollBar', dest)
  widget.text:setTooltip(tooltip)
  local top = max
  if infinite then
    top = max + ((max-min > 1000) and 100 or (max-min > 100) and 10 or 1)
  end
  widget.scroll:setRange(min, top)
  widget.scroll.onValueChange = function(scroll, value)
    if infinite and value > max then
      widget.text:setText(title .. ": Infinito")
    else
      widget.text:setText(title .. ": " .. value)
    end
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

--- to maintain order, add options right after another:
--- add object
--- add variables for function (optional)
--- add callback (optional)
--- optionals should be addionaly sandboxed (if true then end)

addCheckBox("pathfinding", "Buscar ruta alcanzable", true, rightPanel, "Cavebot will automatically search for first reachable waypoint after missing 10 goto's.")
addScrollBar("talkDelay", "Espera al hablar con NPC (ms)", 0, 2000, 1000, leftPanel, "Breaks between each talk action in cavebot (time in miliseconds).")
addScrollBar("looting", "Distancia maxima de loot", 0, 50, 40, leftPanel, "Every loot corpse futher than set distance (in sqm) will be ignored and forgotten.")
addScrollBar("lootDelay", "Espera de loot (ms)", 0, 2000, 200, leftPanel, "Wait time for loot container to open. Lower value means faster looting. \n WARNING if you are having looting issues(e.g. container is locked in closing/opnening), increase this value.")
local lootButton=UI.Button('Configurar looting...',function()
  local editor=TargetBot and TargetBot.Unified and TargetBot.Unified.instance
  if editor and editor.showLooting then editor.showLooting() end
end,rightPanel)
lootButton:setId('openTargetLooting')
lootButton:setTooltip('Abrir TargetBot > Looting. Alli se elige Automatico, Quick Loot o Tradicional.')
addCheckBox("buySuppliesV15", "Buy Supplies v15", false, rightPanel, "Activar solo en MythicOTC v15: usa la tienda nativa y compra toda la cantidad faltante en una operacion cuando el cliente lo permita. Desactivar para usar la compra tradicional en otros servidores.")
addScrollBar("huntRoutes", "Limite de vueltas", 0, 300, 50, leftPanel, "Round limit for supply check, if character already made more rounds than set, on next supply check will return to city. Arrastra al maximo (Infinito) para no limitar las vueltas: solo volvera a ciudad por falta de supplies, cap, stamina, etc.", true)
addScrollBar("killUnder", "Forzar ataque por debajo de HP (%)", 0, 100, 1, leftPanel, "Force TargetBot to kill added creatures when they are below set percentage of health - will ignore all other TargetBot settings.")
addScrollBar("gotoMaxDistance", "Distancia maxima GoTo", 0, 127, 37, leftPanel, "Maximum distance to next goto waypoint for the bot to try to reach.")
addCheckBox("lootLast", "Loot desde el ultimo cuerpo", true, rightPanel, "Looting sequence will be reverted and bot will start looting newest bodies.")
addCheckBox("joinBot", "Unir paneles Cave y Target", false, rightPanel, "Cave and Target tabs will be joined into one.")
addCheckBox("reachable", "Objetivos alcanzables", false, rightPanel, "Ignore monsters that can't be reached.")

addCheckBox("stake", "Desollar criaturas", false, rightPanel, "Automatically skin & stake corpses when cavebot is enabled")
if true then
    -- START CONFIG
  local exhausted = 350
  local maxDistance = 6
  local config = {
    [5908] = { -- Obsidian Knife
      4286, 4272, 4173, 4011, 4025, 4047, 4052, 4057, 4062, 4112, 4212, 4321, 4324, 4327, 10352, 10356, 10360, 10364,
    },
    [5942] = { -- blessed wooden stake
      4097, 4137, 8738, 18958,
    },
    [3483] = { -- fishing
      9582
    }
  }
  -- END CONFIG

  local function lookAround()
    local maxLook = (TargetBot and TargetBot.isActive()) and 1 or maxDistance
    for x = -maxLook,maxLook do
      for y = -maxLook,maxLook do
        if x ~= 0 or y ~= 0 then
          local p = pos()
          p.x, p.y =  p.x + x, p.y + y
          local path = findPath(pos(),p,maxDistance)
          if path then
            local tile = g_map.getTile(p)
            if tile then
              local top = tile:getTopUseThing()
              if top and top:isContainer() then
                for stake, items in pairs(config) do
                  local findStake = findItem(stake)
                  if findStake then
                    if table.find(items,top:getId()) then
                      local wait = #path * exhausted
                      CaveBot.delay(wait + exhausted)
                      return tile, findStake, wait
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
    return false
  end

  macro(exhausted,function()
    if not settings.stake then return end
    if not CaveBot or not CaveBot.isOn() then return end
    local tile, stake, wait = lookAround()
    if tile then
      local top = tile:getTopUseThing()
      if top and top:isContainer() then
        useWith(stake, top)
        delay(wait)
        return
      end
    end
  end)
end

addCheckBox("suppliesControl", "Parar Target con pocos supplies", false, rightPanel, "Turn off TargetBot if either one of supply amount is below 50% of minimum.")
if true then
  macro(500, function()
    if not settings.suppliesControl then return end
    if TargetBot.isOff() then return end
    if CaveBot.isOff() then return end
    if type(hasSupplies()) == 'table' then
        TargetBot.setOff()
    end
  end)
end

addCheckBox("showTargetPriority", "Mostrar prioridad del objetivo", false, rightPanel)

local hudSettingsName = "caveBotHud"
if type(storage[hudSettingsName]) ~= "table" then
  storage[hudSettingsName] = {}
end
local hudSettings = storage[hudSettingsName]
if hudSettings.enabled == nil then
  hudSettings.enabled = true
end

local hudToggle = UI.createWidget("BotSettingsCheckBox", rightPanel)
hudToggle:setText("CaveBot HUD")
hudToggle:setTooltip("Muestra u oculta la informacion del CaveBot sobre el mapa.")
hudToggle:setOn(hudSettings.enabled ~= false)
hudToggle.onClick = function(widget)
  local enabled = not widget:isOn()
  widget:setOn(enabled)
  hudSettings.enabled = enabled

  if CaveBotHUD and CaveBotHUD.setEnabled then
    CaveBotHUD.setEnabled(enabled)
  end
end
