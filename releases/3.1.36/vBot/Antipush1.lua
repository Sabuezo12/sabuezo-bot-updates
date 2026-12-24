setDefaultTab("tools")
UI.Separator()

local panelName = "antipushCoins"
local GOLD_COIN_ID = 3031
local PLATINUM_COIN_ID = 3035
local CRYSTAL_COIN_ID = 3043
local DEFAULT_WITHDRAW_TEXT = "!withdraw 2000"
local MIN_COINS = 20
local CHANGE_RETRY_MS = 1200
local WITHDRAW_DELAY = 5000
local STACK_LAYER_COUNT = 6
local DROP_AMOUNT = 2
-- Automatic mode: a player who is not a friend or party member within 2 SQM while you stand still.
local AUTO_RANGE = 2
local AUTO_STILL_MS = 400
local AUTO_LINGER_MS = 60000 -- Gold Converter keeps waiting this long after the last automatic drop
local ROOM_WARN_MS = 30000
local LOST_PAUSE_MS = 30000

if not storage[panelName] then
  storage[panelName] = {
    enabled = false,
    hotkey = "Numpad0",
    withdrawText = DEFAULT_WITHDRAW_TEXT,
    dropItems = { GOLD_COIN_ID }
  }
end

local config = storage[panelName]
config.hotkey = config.hotkey or "Numpad0"
if type(config.withdrawText) ~= "string" then config.withdrawText = DEFAULT_WITHDRAW_TEXT end
config.dropItems = config.dropItems or { GOLD_COIN_ID }
if type(config.autoOffAfterMove)~='boolean'then config.autoOffAfterMove=true end
if type(config.autoNearPlayers)~='boolean'then config.autoNearPlayers=true end
if type(config.dropItems) ~= "table" then
  config.dropItems = { GOLD_COIN_ID }
end

local ui = setupUI([[
Panel
  height: 20

  HelperThemePower
    id: title
    anchors.top: parent.top
    anchors.left: parent.left
    text-align: center
    width: 130
    !text: tr('AntiPush Coins')

  HelperThemeButton
    id: edit
    anchors.top: prev.top
    anchors.left: prev.right
    anchors.right: parent.right
    margin-left: 3
    height: 18
    text: Edit
]])

local edit = setupUI([[
Panel
  height: 180
  margin-top: 2

  HelperThemeLabel
    id: itemsLabel
    anchors.top: parent.top
    anchors.left: parent.left
    text: Items to Drop:
    height: 18

  BotContainer
    id: DropItems
    anchors.top: itemsLabel.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    height: 56
    margin-top: 2

  HelperThemeLabel
    id: hotkeyLabel
    anchors.top: DropItems.bottom
    anchors.left: parent.left
    text: Hotkey:
    height: 18
    margin-top: 6

  HelperThemeButton
    id: HotkeyButton
    anchors.top: prev.top
    anchors.left: parent.horizontalCenter
    anchors.right: parent.right
    height: 18
    text-align: center
    text: Set

  HelperThemeLabel
    id: withdrawLabel
    anchors.top: hotkeyLabel.bottom
    anchors.left: parent.left
    text: Bank Text:
    height: 18
    margin-top: 6

  HelperThemeButton
    id: WithdrawButton
    anchors.top: prev.top
    anchors.left: parent.horizontalCenter
    anchors.right: parent.right
    height: 18
    text-align: center
    text: Edit

  HelperThemeLabel
    id: movementLabel
    anchors.top: withdrawLabel.bottom
    anchors.left: parent.left
    height: 18
    margin-top: 6
    text: Apagar al tercer paso

  HelperThemePower
    id: MovementGuard
    anchors.top: movementLabel.top
    anchors.left: parent.horizontalCenter
    anchors.right: parent.right
    height: 18
    text-align: center
    tooltip: Se apaga al tercer paso desde que lo activas. Una diagonal cuenta como un paso.

  HelperThemeLabel
    id: autoLabel
    anchors.top: movementLabel.bottom
    anchors.left: parent.left
    height: 18
    margin-top: 6
    text: Auto con jugadores cerca

  HelperThemePower
    id: AutoGuard
    anchors.top: autoLabel.top
    anchors.left: parent.horizontalCenter
    anchors.right: parent.right
    height: 18
    text-align: center
    tooltip: Tira monedas solo cuando estas quieto con un jugador que no es amigo ni de tu party a 2 SQM o menos. Fuera de PZ.
]])
edit:hide()

local showEdit = false
local waitingHotkey = false
local canonicalKey
local lastWithdrawAt = -WITHDRAW_DELAY
local pendingChange, changeFailures = nil, 0
local changeRetryAt = 0
local dropIds = {}
local dropSequence = {}
local nextDropIndex = 1
local lastPosKey = ""
local lastItemLayerCount = 0
local buildMoves = 0

local function getTime()
  if now then return now end
  if g_clock and g_clock.millis then return g_clock.millis() end
  return 0
end

local function trim(text)
  return tostring(text or ""):gsub("^%s*(.-)%s*$", "%1")
end

local function firstLine(text)
  text = tostring(text or ""):gsub("\r\n", "\n")
  return trim(text:match("([^\n]*)") or text)
end

-- The bank text is the user's own chat command (servers differ). Keep one
-- line within the chat limit; an empty text means no automatic withdrawal.
local MAX_WITHDRAW_TEXT = 255
config.withdrawText = firstLine(config.withdrawText):sub(1, MAX_WITHDRAW_TEXT)

local function addUnique(list, itemId)
  for _, id in ipairs(list) do
    if id == itemId then return end
  end
  table.insert(list, itemId)
end

local function refreshDropSequence()
  dropSequence = {}
  if #dropIds == 0 then return end

  local index = 1
  while #dropSequence < STACK_LAYER_COUNT do
    table.insert(dropSequence, dropIds[index])
    index = index + 1
    if index > #dropIds then
      index = 1
    end
  end

  if nextDropIndex > #dropSequence then
    nextDropIndex = 1
  end
end

-- Only what the user put in "Items to Drop" (gold when empty). Platinum is no longer added
-- on its own: each drop of it cost 200 gold.
local function refreshDropIds()
  dropIds = {}
  local items = config.dropItems or {}

  for _, item in pairs(items) do
    local itemId = item
    if type(item) == "table" then
      itemId = item.id
    end
    itemId = tonumber(itemId)
    if itemId and itemId > 0 then
      addUnique(dropIds, itemId)
    end
  end
  if #dropIds == 0 then dropIds = { GOLD_COIN_ID } end

  refreshDropSequence()
end

local function dropIdsContain(itemId)
  for _, dropId in ipairs(dropIds) do
    if dropId == itemId then return true end
  end
  return false
end

local function sayText(text)
  if not text or text == "" then return false end
  if type(say) == "function" then
    local ok = pcall(function() say(text) end)
    if ok then return true end
  end
  if g_game and g_game.talk then
    g_game.talk(text)
    return true
  end
  return false
end

local function getItemCount(itemId)
  local total = 0
  if not getContainers then return total end

  for _, container in pairs(getContainers()) do
    if not container.lootContainer then
      for _, item in ipairs(container:getItems()) do
        if item:getId() == itemId then total = total + item:getCount() end
      end
    end
  end
  return total
end

local function getPosKey(p)
  if not p then return "" end
  return p.x .. "," .. p.y .. "," .. p.z
end

local function getItemLayerCount(tile)
  local items = tile and tile:getItems()
  if not items then return 0 end
  return #items
end

-- Change: only what the drop list needs, one coin at a time, never upward.
--  * Gold under 22: 1 platinum -> 100 gold. A stack of exactly 100 platinum would become a
--    crystal (the server's changegold), so one coin is split off to a free slot first.
--  * No platinum left: 1 crystal -> 100 platinum, then the step above. Crystals are never
--    changed just because there are many: that made stack after stack of 100 platinum.
--  * The 100 new coins need room: a free slot, or the coin used is the last of its stack.
--    With the backpack full the server drops them under you, 100 at a time.
local function isCoin(itemId)
  return itemId == GOLD_COIN_ID or itemId == PLATINUM_COIN_ID or itemId == CRYSTAL_COIN_ID
end
local function ownStacks(itemId)
  local list = {}
  for _,container in pairs(getContainers and getContainers() or {}) do
    if not container.lootContainer then
      for _,item in ipairs(container:getItems()) do
        if item:getId()==itemId and item:getCount()>0 then list[#list+1]=item end
      end
    end
  end
  return list
end
local function freeSlotContainer()
  for _,container in pairs(getContainers and getContainers() or {}) do
    if not container.lootContainer and container.getCapacity and container:getCapacity()>#container:getItems() then
      return container
    end
  end
end
local lastWarnAt = {}
local function warnOnce(kind, text)
  local time = getTime()
  if lastWarnAt[kind] and time-lastWarnAt[kind] < ROOM_WARN_MS then return end
  lastWarnAt[kind] = time
  if type(warn) == "function" then pcall(warn, "[AntiPush] " .. text) end
end
local function coinCounts()
  return getItemCount(GOLD_COIN_ID),getItemCount(PLATINUM_COIN_ID),getItemCount(CRYSTAL_COIN_ID)
end
-- needRoom: a free slot even if the coin is the last of its stack (a crystal changed for
-- gold leaves a full stack of platinum that must be split next).
local function requestChange(itemId, gold, platinum, crystal, needRoom)
  local single,partial,full
  for _,item in ipairs(ownStacks(itemId)) do
    local n=item:getCount()
    if n==1 then single=single or item
    elseif itemId~=PLATINUM_COIN_ID or n<100 then partial=partial or item
    else full=full or item end
  end
  if not single and not partial and not full then return false end
  local room=freeSlotContainer()
  local item=single
  if not room and (needRoom or not single) then
    warnOnce("room","Sin espacio libre en la mochila: no cambio monedas (las 100 nuevas caerian al suelo). Libera un espacio.")
    return false
  end
  if not item then item=partial end
  if not item then
    -- Only full stacks of platinum: one coin to the free slot first.
    if not room.getSlotPosition then return false end
    local ok,result=pcall(g_game.move,full,room:getSlotPosition(#room:getItems()),1)
    if not ok or result==false then return false end
    pendingChange={kind="split",gold=gold,platinum=platinum,crystal=crystal,at=getTime()}
    return true
  end
  if not g_game or type(g_game.use) ~= "function" then return false end
  local ok,result=pcall(function()
    if PushMax and type(PushMax.performItem)=='function'then return PushMax.performItem('AntiPush Coins',itemId,false,g_game.use,item)end
    return g_game.use(item)
  end)
  if not ok or result == false then return false end
  pendingChange = {kind=itemId,gold=gold,platinum=platinum,crystal=crystal,at=getTime()}
  return true
end
-- True when coins may be dropped (no change in flight).
local function ensureCoins()
  local time = getTime()
  local gold,platinum,crystal = coinCounts()
  if pendingChange then
    local p = pendingChange
    local confirmed,lost=false,false
    if p.kind==CRYSTAL_COIN_ID then
      confirmed=crystal<p.crystal and platinum>p.platinum;lost=crystal<p.crystal
    elseif p.kind==PLATINUM_COIN_ID then
      confirmed=platinum<p.platinum and gold>p.gold;lost=platinum<p.platinum
    else
      for _,item in ipairs(ownStacks(PLATINUM_COIN_ID)) do
        if item:getCount()<100 then confirmed=true;break end
      end
    end
    if confirmed then pendingChange=nil;changeFailures=0;return false end -- counts settle first
    if time-p.at < CHANGE_RETRY_MS then return false end
    pendingChange=nil
    if lost then
      -- The coin was used but the new coins never reached the backpack: they fell under you.
      changeRetryAt=time+LOST_PAUSE_MS
      warnOnce("lost","El cambio de monedas no entro en la mochila (cayo al suelo). Pauso los cambios 30 s.")
      return true
    end
    changeFailures=changeFailures+1
    changeRetryAt=time+math.min(10000,CHANGE_RETRY_MS*changeFailures)
    return true
  end
  if time < changeRetryAt then return true end
  local reserve=MIN_COINS+DROP_AMOUNT
  local wantGold=dropIdsContain(GOLD_COIN_ID) and gold<reserve
  local wantPlatinum=dropIdsContain(PLATINUM_COIN_ID) and platinum<reserve
  local changing,needRoom
  if wantGold and platinum>0 then changing=PLATINUM_COIN_ID
  elseif (wantGold or wantPlatinum) and crystal>0 then changing,needRoom=CRYSTAL_COIN_ID,wantGold end
  if changing then
    if not requestChange(changing,gold,platinum,crystal,needRoom) then changeRetryAt=time+CHANGE_RETRY_MS end
    return pendingChange==nil
  end
  -- Nothing left to change: the bank text, if the user set one.
  if (wantGold or wantPlatinum) and time-lastWithdrawAt >= WITHDRAW_DELAY then
    if sayText(config.withdrawText) then lastWithdrawAt=time end
  end
  return true
end
-- The smallest of the user's own stacks that holds a full drop (full stacks stay whole).
local function dropStack(itemId)
  local best,fallback
  for _,item in ipairs(ownStacks(itemId)) do
    local n=item:getCount()
    if n>=DROP_AMOUNT then
      if not best or n<best:getCount() then best=item end
    elseif not fallback then fallback=item end
  end
  return best or fallback
end
-- The tile's top movable item: a stackable of the same kind dropped on it only joins that
-- stack (no new layer for a pusher to clear, coins wasted).
local function topItemId(tile)
  if type(tile.getTopMoveThing) ~= "function" then return nil end
  local ok,top=pcall(tile.getTopMoveThing,tile)
  if not ok or not top then return nil end
  local okItem,isItem=pcall(function() return top:isItem() end)
  if not okItem or isItem~=true then return nil end
  local okId,id=pcall(function() return top:getId() end)
  return okId and id or nil
end
local function stackable(item)
  local ok,value=pcall(function() return item:isStackable() end)
  return ok and value==true
end

local function updateSettingButtons()
  local displayKey=canonicalKey and canonicalKey(config.hotkey)or(config.hotkey or "")
  edit.HotkeyButton:setText(displayKey)
  edit.WithdrawButton:setText(config.withdrawText ~= "" and config.withdrawText or "Sin retiro")
  edit.MovementGuard:setOn(config.autoOffAfterMove)
  edit.MovementGuard:setText(config.autoOffAfterMove and 'ON'or 'OFF')
  edit.AutoGuard:setOn(config.autoNearPlayers)
  edit.AutoGuard:setText(config.autoNearPlayers and 'ON'or 'OFF')
  if edit.HotkeyButton.setTooltip then
    edit.HotkeyButton:setTooltip("Hotkey: " .. displayKey)
  end
  if edit.WithdrawButton.setTooltip then
    edit.WithdrawButton:setTooltip(config.withdrawText ~= "" and
      ("Se dice cuando faltan monedas: " .. config.withdrawText .. "\nClic para cambiarlo.") or
      "Sin retiro automatico. Clic para escribir el texto del banco.")
  end
end

local movementSteps,movementPos=0,nil
local function movementPosition(p)
  if not p or type(p.x)~='number'or type(p.y)~='number'or type(p.z)~='number'then return nil end
  return{x=p.x,y=p.y,z=p.z}
end
local function resetMovement()
  movementSteps=0
  movementPos=movementPosition(type(pos)=='function'and pos())
end
local function setEnabled(enabled)
  local changed=config.enabled~=(enabled==true)
  config.enabled = enabled == true
  if changed then resetMovement()end
  ui.title:setOn(config.enabled)
  lastPosKey = ""
  lastItemLayerCount = 0
  buildMoves = 0
  nextDropIndex = 1
end
local function observeMovement(newPos,oldPos)
  newPos=movementPosition(newPos)
  if not newPos then return end
  if not config.enabled or not config.autoOffAfterMove then
    movementSteps=0;movementPos=newPos;return
  end
  local prior=movementPos or movementPosition(oldPos)
  movementPos=newPos
  if not prior or prior.z~=newPos.z then return end
  local step=math.max(math.abs(newPos.x-prior.x),math.abs(newPos.y-prior.y))
  if step~=1 then return end -- Duplicates, login/teleports and floor changes are not walking steps.
  movementSteps=movementSteps+1
  if movementSteps>2 then
    setEnabled(false)
    if type(info)=='function'then info('[AntiPush] Desactivado al dar el tercer paso.')end
  end
end
resetMovement()
edit.MovementGuard.onClick=function()
  config.autoOffAfterMove=not config.autoOffAfterMove
  resetMovement();updateSettingButtons()
  if type(saveConfig)=='function'then pcall(saveConfig)end
end
if type(onPlayerPositionChange)=='function'then onPlayerPositionChange(observeMovement)end

-- Automatic mode: on its own while you stand still with a player who could push you next to
-- you (not a friend, not your party), outside PZ. Never while Push Max or the PvP flee is
-- moving: a coin move could take the place of their queued push on the server.
local autoActive,lastAutoAt=false,nil
local autoThreat,autoCheckAt=false,0
local stillKey,stillSince="",0
local function safeTrue(fn,...)
  if type(fn)~="function" then return false end
  local ok,value=pcall(fn,...)
  return ok and value==true
end
local function walkingNow()
  return player~=nil and safeTrue(function() return player:isWalking() end)
end
local function isThreat(c,p)
  return safeTrue(function()
    if not c:isPlayer() or c:isLocalPlayer() or c:getHealthPercent()<=0 then return false end
    local cp=c:getPosition()
    if not cp or cp.z~=p.z or math.max(math.abs(cp.x-p.x),math.abs(cp.y-p.y))>AUTO_RANGE then return false end
    if c.isPartyMember and c:isPartyMember() then return false end
    if type(isFriend)=="function" and isFriend(c) then return false end
    return true
  end)
end
local function threatNear(p)
  if not g_map or type(g_map.getSpectators)~="function" then return false end
  local ok,list=pcall(g_map.getSpectators,p,false)
  if not ok or type(list)~="table" then return false end
  for _,c in ipairs(list) do if isThreat(c,p) then return true end end
  return false
end
local function movingElsewhere()
  if PushMax and safeTrue(PushMax.ownsMovement) then return true end
  local flee=CaveBot and CaveBot.Flee
  return flee~=nil and safeTrue(flee.isEscaping)
end
local function autoWanted(p,time)
  if not config.autoNearPlayers then return false end
  local key=getPosKey(p)
  if key~=stillKey or walkingNow() then stillKey=key;stillSince=time;return false end
  if time-stillSince<AUTO_STILL_MS then return false end
  if time>=autoCheckAt then
    autoCheckAt=time+100
    autoThreat=not safeTrue(isInPz) and not movingElsewhere() and threatNear(p)
  end
  return autoThreat
end
local function setAuto(value)
  config.autoNearPlayers=value==true
  if not config.autoNearPlayers then autoActive=false end
  updateSettingButtons()
  if type(saveConfig)=='function'then pcall(saveConfig)end
end
edit.AutoGuard.onClick=function() setAuto(not config.autoNearPlayers) end

AntiPush = {
  isOn = function()
    return config.enabled == true
  end,
  setOn = function()
    return setEnabled(true)
  end,
  setOff = function()
    return setEnabled(false)
  end,
  -- Dropping coins now: switched on, or the automatic mode with a player next to you.
  isActive = function()
    return config.enabled == true or autoActive
  end,
  -- Using coins now, or the automatic mode dropped some in the last minute.
  holdsCoins = function()
    return config.enabled == true or autoActive or lastAutoAt ~= nil and getTime()-lastAutoAt < AUTO_LINGER_MS
  end,
  -- How many coins of this kind the Gold Converter must leave in the backpack: the antipush's
  -- own change of 1 platinum makes a stack of 100 gold that would go straight back to platinum
  -- (and the antipush would change again, and again). 0 when the antipush is not using coins.
  keepCoins = function(itemId)
    if not AntiPush.holdsCoins() then return 0 end
    local reserve = MIN_COINS + DROP_AMOUNT
    if dropIdsContain(itemId) and (itemId == GOLD_COIN_ID or itemId == PLATINUM_COIN_ID) then return reserve end
    -- Platinum about to become gold: the stack of 100 a crystal change just made.
    if itemId == PLATINUM_COIN_ID and dropIdsContain(GOLD_COIN_ID) and getItemCount(GOLD_COIN_ID) < reserve then return 1 end
    return 0
  end,
  isAuto = function()
    return config.autoNearPlayers == true
  end,
  setAuto = setAuto
}

ui.title:setOn(config.enabled)
ui.title.onClick = function()
  setEnabled(not config.enabled)
end

ui.edit.onClick = function()
  showEdit = not showEdit
  edit:setVisible(showEdit)
end

UI.Container(function()
  local currentItems = edit.DropItems:getItems()
  if currentItems then
    config.dropItems = currentItems
    refreshDropIds()
  end
end, true, nil, edit.DropItems)

schedule(100, function()
  if edit.DropItems and config.dropItems then
    edit.DropItems:setItems(config.dropItems)
    refreshDropIds()
  end
end)

refreshDropIds()
updateSettingButtons()

-- All listeners and polling share one press latch. The existing 20ms engine
-- supplies a physical-state fallback when a focused widget eats KeyDown.
local hotkeyHeld,captureUntil=false,0
local lastHotkeyAt,captureGuardUntil,physicalWasDown=-1000,0,false
canonicalKey=function(key,modifiers)
  if type(key)=='number' then
    if modifiers~=nil and type(determineKeyComboDesc)=='function' then
      local ok,value=pcall(determineKeyComboDesc,key,modifiers)
      if ok and value and value~='' then key=value end
    end
    if type(key)=='number' then key=KeyCodeDescs and KeyCodeDescs[key] or '' end
  end
  local ctrl,alt,shift,base=false,false,false,nil
  for part in tostring(key or ''):gmatch('[^+]+')do
    part=trim(part);local name=part:lower():gsub('%s+',''):gsub('_','')
    if name=='ctrl'or name=='control'then ctrl=true
    elseif name=='alt'then alt=true
    elseif name=='shift'then shift=true
    else
      local digit=name:match('^keynumpad(%d)$')or name:match('^numpad(%d)$')or
        name:match('^keypad(%d)$')or name:match('^num(%d)$')or name:match('^kp(%d)$')
      -- MythicOT reports the physical keypad zero as NIns in the user's
      -- capture. Keep the ordinary Insert key and top-row 0 distinct.
      if name=='nins' then digit='0'end
      base=digit and('Numpad'..digit)or(name=='esc'and'Escape'or part)
    end
  end
  local result={};if ctrl then result[#result+1]='Ctrl'end;if alt then result[#result+1]='Alt'end
  if shift then result[#result+1]='Shift'end;if base then result[#result+1]=base end
  return table.concat(result,'+'),base,ctrl,alt,shift
end
local function typingFocus()
  local widget=g_ui and g_ui.getRootWidget and g_ui.getRootWidget()
  for _=1,16 do
    if not widget then break end
    local class=widget.getClassName and widget:getClassName()or ''
    if tostring(class):lower():find('textedit',1,true)and(not widget.isVisible or widget:isVisible())then return true end
    widget=widget.getFocusedChild and widget:getFocusedChild()or nil
  end
  return false
end
local pollCache
local function physicalKey(key)
  local kb=g_keyboard
  if not kb or type(kb.isKeyPressed)~='function'then return nil end
  local normalized,base,ctrl,alt,shift=canonicalKey(key)
  if not base then return nil end
  if not pollCache or pollCache.name~=normalized then
    local codes={}
    for number,description in pairs(KeyCodeDescs or{})do
      if canonicalKey(description):lower()==canonicalKey(base):lower()then codes[#codes+1]=number end
    end
    -- Some clients expose separate native codes for NIns and Numpad0.
    -- Poll every matching code so an inactive alias cannot clear the latch.
    if #codes==0 then
      codes={base}
      if base=='Numpad0'then codes[#codes+1]='NIns'end
    end
    pollCache={name=normalized,codes=codes}
  end
  local readable,pressed=false,false
  for _,code in ipairs(pollCache.codes)do
    local ok,value=pcall(kb.isKeyPressed,code)
    if ok and type(value)=='boolean'then readable=true;pressed=pressed or value end
  end
  if not readable then return nil end
  if not pressed then return false,false end
  for _,check in ipairs({{'isCtrlPressed',ctrl},{'isAltPressed',alt},{'isShiftPressed',shift}})do
    if type(kb[check[1]])~='function'then return nil end
    local ok,value=pcall(kb[check[1]])
    if not ok then return nil end
    if(value==true)~=check[2]then return false,true end
  end
  return true,true
end
local function cancelHotkeyCapture()
  waitingHotkey=false;captureUntil=0;updateSettingButtons()
end
local function handleHotkey(key,modifiers,phase,repeatTicks)
  local normalized,base=canonicalKey(key,modifiers)
  if normalized==''then return false end
  if waitingHotkey then
    if normalized:lower()=='escape'then cancelHotkeyCapture();return true end
    if not base then return true end -- wait for the non-modifier key
    config.hotkey=normalized;waitingHotkey=false;captureUntil=0
    hotkeyHeld=true;pollCache=nil
    lastHotkeyAt=getTime();captureGuardUntil=getTime()+150
    updateSettingButtons()
    if type(saveConfig)=='function'then pcall(saveConfig)end
    return true -- assigning never also toggles AntiPush
  end
  if canonicalKey(config.hotkey):lower()~=normalized:lower()then return false end
  -- This explicitly assigned keypad shortcut must work while the console
  -- retains a text focus. Printable/custom shortcuts keep their edit guard.
  if base~='Numpad0'and typingFocus()then hotkeyHeld=true;return false end
  if phase=='press'and tonumber(repeatTicks)and tonumber(repeatTicks)>0 then return true end
  if phase=='down'then
    local _,down=physicalKey(config.hotkey)
    if down==true then physicalWasDown=true end
  end
  local time=getTime()
  if time<captureGuardUntil then return true end
  -- Down is a fresh native press, even if its previous Up was consumed by a
  -- focused widget. Keep a short shared-delivery guard for polling/Down/Press.
  if hotkeyHeld and not physicalWasDown and time-lastHotkeyAt>120 and
    (phase=='down'or phase=='press'and tonumber(repeatTicks)==0)then hotkeyHeld=false end
  if not hotkeyHeld then
    hotkeyHeld=true;lastHotkeyAt=time;setEnabled(not config.enabled)
  end
  return true
end
local function pollHotkey()
  if waitingHotkey then
    if getTime()>=captureUntil then cancelHotkeyCapture();return end
    -- Scan only while explicitly assigning a key. Never turn the top-row 0
    -- or Insert into a Numpad0 alias.
    local prefix=''
    for _,entry in ipairs({{'isCtrlPressed','Ctrl+'},{'isAltPressed','Alt+'},{'isShiftPressed','Shift+'}})do
      local fn=g_keyboard and g_keyboard[entry[1]]
      if type(fn)=='function'then local ok,value=pcall(fn);if ok and value then prefix=prefix..entry[2]end end
    end
    for _,name in pairs(KeyCodeDescs or{})do
      local _,base=canonicalKey(name)
      if base and physicalKey(prefix..base)==true then handleHotkey(prefix..base);return end
    end
    if physicalKey(config.hotkey)==true then handleHotkey(config.hotkey)end
    return
  end
  local pressed,down=physicalKey(config.hotkey)
  if pressed==true then physicalWasDown=true;handleHotkey(config.hotkey,nil,'poll')
  elseif down==true then physicalWasDown=true;hotkeyHeld=true -- keep modifier-release guard
  elseif pressed==false and physicalWasDown then
    -- A client can report false for an unsupported alias. Only a state we
    -- actually observed down may release the event latch via polling.
    physicalWasDown=false;hotkeyHeld=false;captureGuardUntil=0
  end
end
edit.HotkeyButton.onClick=function()
  waitingHotkey=true;captureUntil=getTime()+10000
  edit.HotkeyButton:setText('Pulsa tecla...')
  edit.HotkeyButton:setTooltip('Pulsa la tecla. Esc cancela.')
  if edit.HotkeyButton.focus then edit.HotkeyButton:focus()end
end
edit.HotkeyButton.onKeyDown=function(widget,keyCode,modifiers)
  if waitingHotkey then return handleHotkey(keyCode,modifiers,'down')end
  return false
end
edit.onVisibilityChange=function(widget,visible)
  if visible==false and waitingHotkey then cancelHotkeyCapture()end
end

-- Render the canonical label after its normalizer is initialized.
updateSettingButtons()

-- The user edits the bank text: each server has its own withdraw command.
edit.WithdrawButton.onClick = function()
  local options = {title = "Texto del banco", description = "Se dice cuando faltan monedas. Vacio = no retirar."}
  local function save(text)
    text = firstLine(text)
    if #text > MAX_WITHDRAW_TEXT then
      if type(warn) == "function" then warn("[AntiPush] Texto del banco demasiado largo (max. 255).") end
      return false
    end
    config.withdrawText = text
    updateSettingButtons()
    if type(saveConfig) == "function" then pcall(saveConfig) end
    return true
  end
  if type(UI.SinglelineEditorWindow) == "function" then
    return UI.SinglelineEditorWindow(config.withdrawText, options, save)
  end
  options.multiline = false
  return UI.EditorWindow(config.withdrawText, options, save)
end
if edit.WithdrawButton.setEnabled then edit.WithdrawButton:setEnabled(true) end

macro(20, function()
  pollHotkey()
  if not config.enabled and not config.autoNearPlayers then return end
  local playerPos = pos()
  if not playerPos then return end
  if config.enabled then observeMovement(playerPos) end
  local time = getTime()
  local manual = config.enabled == true
  local auto = not manual and autoWanted(playerPos, time)
  if auto ~= autoActive then
    autoActive = auto
    if auto then lastPosKey = "" end
  end
  if auto then lastAutoAt = time end
  if not manual and not auto then return end
  if #dropSequence == 0 then return end

  local currentPosKey = getPosKey(playerPos)
  if currentPosKey ~= lastPosKey then
    lastPosKey = currentPosKey
    lastItemLayerCount = 0
    buildMoves = 0
    nextDropIndex = 1
  end

  local tile = g_map.getTile(playerPos)
  if not tile then return end

  local coinsReady = ensureCoins()

  local itemLayerCount = getItemLayerCount(tile)
  if itemLayerCount ~= lastItemLayerCount then
    buildMoves = 0
  end
  lastItemLayerCount = itemLayerCount

  if itemLayerCount >= STACK_LAYER_COUNT then return end
  if tile:getThingCount() >= 10 then return end
  local missingLayers = STACK_LAYER_COUNT - itemLayerCount
  if buildMoves >= missingLayers then return end

  local top = topItemId(tile)
  for _ = 1, #dropSequence do
    local itemId = dropSequence[nextDropIndex]
    nextDropIndex = nextDropIndex + 1
    if nextDropIndex > #dropSequence then
      nextDropIndex = 1
    end
    local item
    if isCoin(itemId) then
      -- Two coins from the user's own backpack, keeping 20 of them.
      if coinsReady and getItemCount(itemId) >= MIN_COINS+DROP_AMOUNT then item = dropStack(itemId) end
    else
      item = findItem(itemId)
    end
    -- Two coins on top of the same coins only join that stack: wait for a new layer instead.
    if item and itemId == top and (isCoin(itemId) or stackable(item)) then item = nil end
    if item then
      g_game.move(item, playerPos, math.min(DROP_AMOUNT,item:getCount()))
      buildMoves = buildMoves + 1
      return
    end
  end
end)

onKeyDown(function(key)handleHotkey(key,nil,'down')end)
if type(onKeyPress)=='function'then onKeyPress(function(key,ticks)handleHotkey(key,nil,'press',ticks)end)end
if type(onKeyUp)=='function'then
  onKeyUp(function(key)
    local _,released=canonicalKey(key)
    local _,configured=canonicalKey(config.hotkey)
    if released and configured and released:lower()==configured:lower()then hotkeyHeld=false;physicalWasDown=false;captureGuardUntil=0 end
  end)
end

UI.Separator()
