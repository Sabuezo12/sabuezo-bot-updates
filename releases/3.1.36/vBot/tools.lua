-- tools tab
setDefaultTab("Tools")


if type(storage.moneyItems) ~= "table" then
  storage.moneyItems = {3031, 3035}
end
local goldConverterMacro = macro(600, "Change Gold", function()
  if AntiPush and AntiPush.isOn and AntiPush.isOn() then return end
  if storage.antipushCoins and storage.antipushCoins.enabled == true then return end
  if not storage.moneyItems[1] then return end
  local containers = g_game.getContainers()
  -- The automatic antipush does not stop this: only the coins it is using stay (keepCoins).
  local keep = AntiPush and type(AntiPush.keepCoins) == "function" and AntiPush.keepCoins
  local function leavesEnough(id)
    local ok, wanted = pcall(keep, id)
    wanted = ok and tonumber(wanted) or 0
    if wanted <= 0 then return true end
    local total = 0
    for _, container in pairs(containers) do
      if not container.lootContainer then
        for _, item in ipairs(container:getItems()) do
          if item:getId() == id then total = total + item:getCount() end
        end
      end
    end
    return total - 100 >= wanted
  end
  for index, container in pairs(containers) do
    if not container.lootContainer then -- ignore monster containers
      for i, item in ipairs(container:getItems()) do
        if item:getCount() == 100 then
          for m, moneyId in ipairs(storage.moneyItems) do
            local id = type(moneyId) == "table" and moneyId.id or moneyId
            if item:getId() == tonumber(id) and (not keep or leavesEnough(item:getId())) then
              if PushMax and type(PushMax.performItem)=='function'then return PushMax.performItem('Gold Converter',item,false,g_game.use,item)end
              return g_game.use(item)            
            end
          end
        end
      end
    end
  end
end)

GoldConverter = {
  isOn = function() return goldConverterMacro.isOn() == true end,
  setOn = function() goldConverterMacro.setOn() end,
  setOff = function() goldConverterMacro.setOff() end,
  isPaused = function() return storage.antipushCoins and storage.antipushCoins.enabled == true or false end
}

local moneyContainer = UI.Container(function(widget, items)
  storage.moneyItems = items
end, true)
moneyContainer:setHeight(35)
moneyContainer:setItems(storage.moneyItems)

UI.Separator()

macro(60000, "Send message on trade", function()
  local trade = getChannelId("advertising")
  if not trade then
    trade = getChannelId("trade")
  end
  if trade and storage.autoTradeMessage:len() > 0 then    
    sayChannel(trade, storage.autoTradeMessage)
  end
end)
UI.TextEdit(storage.autoTradeMessage or "I'm using OTClientV8!", function(widget, text)    
  storage.autoTradeMessage = text
end)

UI.Separator()
