TargetBot.Looting = {}
TargetBot.Looting.list = {} -- list of containers to loot
dofile('/targetbot/loot_mode.lua')
dofile('/targetbot/loot_policy.lua')
dofile('/targetbot/loot_bags.lua')
dofile('/targetbot/loot_studio.lua')
local lootPolicy=TargetBot.LootPolicy
local lootMode=TargetBot.LootMode

local ui
local items = {}
local containers = {}
local itemsById = {}
local containersById = {}
local dontSave = false
local globalLootStorageKey = "targetBotGlobalLoot"
local updateVBotLootLists

local cloneLootList = function(list)
  local result = {}
  if type(list) ~= "table" then return result end
  for _, entry in ipairs(list) do
    if type(entry) == "table" then
      local copy = {}
      for key, value in pairs(entry) do
        copy[key] = value
      end
      table.insert(result, copy)
    end
  end
  return result
end

local hasLootEntries = function(list)
  return type(list) == "table" and #list > 0
end

local loadPreferredGlobalLoot = function()
  for _, profileName in ipairs({"Mounstros", "Monsters", "monsters"}) do
    if Config.fileExists("targetbot_configs", profileName) then
      local ok, profile = pcall(Config.load, "targetbot_configs", profileName)
      local looting = ok and type(profile)=="table" and profile.looting or nil
      if type(looting)=="table" and (hasLootEntries(looting.items) or hasLootEntries(looting.containers)) then
        return {items=cloneLootList(looting.items), containers=cloneLootList(looting.containers)}
      end
    end
  end
  return nil
end

local ensureGlobalLootStorage = function(profileLooting)
  storage.extras = storage.extras or {}

  local globalLoot = storage.extras[globalLootStorageKey]
  if type(globalLoot) ~= "table" or globalLoot.version ~= 1 then
    local seed = loadPreferredGlobalLoot() or profileLooting or {}
    globalLoot = {
      version = 1,
      items = cloneLootList(seed.items),
      containers = cloneLootList(seed.containers)
    }
    storage.extras[globalLootStorageKey] = globalLoot
  end

  if type(globalLoot.items) ~= "table" then globalLoot.items = {} end
  if type(globalLoot.containers) ~= "table" then globalLoot.containers = {} end

  return globalLoot
end

local saveGlobalLootFromUi = function()
  local globalLoot = ensureGlobalLootStorage({})
  globalLoot.items = cloneLootList(ui.items:getItems())
  globalLoot.containers = cloneLootList(ui.containers:getItems())
  return globalLoot
end

local normalizeIgnoreCreatureName = function(text)
  local name = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  return name:gsub("%s+", " ")
end

local parseIgnoreCreatureNames = function(text)
  local list = {}
  local seen = {}
  for rawName in tostring(text or ""):gmatch("[^,]+") do
    local name = normalizeIgnoreCreatureName(rawName)
    local key = name:lower()
    if name:len() > 0 and not seen[key] then
      seen[key] = true
      table.insert(list, name)
    end
  end
  return list
end

local ensureIgnoreCreaturesStorage = function()
  storage.extras = storage.extras or {}
  if storage.extras.ignoreCreatures == nil then
    storage.extras.ignoreCreatures = "deer,rabbit"
  end
end

local getIgnoreCreatures = function()
  ensureIgnoreCreaturesStorage()
  return parseIgnoreCreatureNames(storage.extras.ignoreCreatures)
end

local saveIgnoreCreatures = function()
  if not ui or not ui.ignoreCreaturesPanel then return end
  ensureIgnoreCreaturesStorage()
  local list = {}
  local seen = {}
  for _, child in ipairs(ui.ignoreCreaturesPanel.ignoreCreaturesList:getChildren()) do
    local name = normalizeIgnoreCreatureName(child.value or child:getText())
    local key = name:lower()
    if name:len() > 0 and not seen[key] then
      seen[key] = true
      table.insert(list, name)
    end
  end
  storage.extras.ignoreCreatures = table.concat(list, ",")
  if TargetBot.Creature and TargetBot.Creature.resetConfigsCache then
    TargetBot.Creature.resetConfigsCache()
  end
end

local ignoreCreatureNameExists = function(name, exceptEntry)
  if not ui or not ui.ignoreCreaturesPanel then return false end
  local key = normalizeIgnoreCreatureName(name):lower()
  for _, child in ipairs(ui.ignoreCreaturesPanel.ignoreCreaturesList:getChildren()) do
    if child ~= exceptEntry and normalizeIgnoreCreatureName(child.value or child:getText()):lower() == key then
      return true
    end
  end
  return false
end

local addIgnoreCreatureEntry = function(name, focus)
  name = normalizeIgnoreCreatureName(name)
  if name:len() < 1 or ignoreCreatureNameExists(name) then return nil end

  local widget = UI.createWidget("TargetBotEntry", ui.ignoreCreaturesPanel.ignoreCreaturesList)
  widget:setText(name)
  widget.value = name
  widget.onDoubleClick = function(entry)
    schedule(20, function()
      TargetBot.Looting.editIgnoreCreature(entry)
    end)
  end

  if focus then
    widget:focus()
    ui.ignoreCreaturesPanel.ignoreCreaturesList:ensureChildVisible(widget)
  end
  return widget
end

local refreshIgnoreCreatures = function()
  ui.ignoreCreaturesPanel.ignoreCreaturesList:destroyChildren()
  for _, name in ipairs(getIgnoreCreatures()) do
    addIgnoreCreatureEntry(name)
  end
end

-- The adjacent editor shares this exact exclusion source with the engine.
TargetBot.Looting.getIgnoredCreatures = getIgnoreCreatures
TargetBot.Looting.setIgnoredCreatures = function(names)
  ensureIgnoreCreaturesStorage()
  storage.extras.ignoreCreatures=table.concat(parseIgnoreCreatureNames(table.concat(names,',')),',')
  if ui then refreshIgnoreCreatures() end
  if TargetBot.Creature and TargetBot.Creature.resetConfigsCache then TargetBot.Creature.resetConfigsCache() end
end

TargetBot.Looting.editIgnoreCreature = function(entry)
  local currentName = entry and entry.value or ""
  UI.EditorWindow(currentName, {
    title = entry and "Edit ignored creature" or "Add ignored creature",
    description = "Enter one monster name to ignore.",
    multiline = false
  }, function(newText)
    local names = parseIgnoreCreatureNames(newText)
    if #names < 1 then return end
    if entry then
      local name = names[1]
      if ignoreCreatureNameExists(name, entry) then return end
      entry:setText(name)
      entry.value = name
      for i = 2, #names do
        addIgnoreCreatureEntry(names[i])
      end
    else
      local focusFirst = true
      for _, name in ipairs(names) do
        local widget = addIgnoreCreatureEntry(name, focusFirst)
        if widget then focusFirst = false end
      end
    end
    saveIgnoreCreatures()
  end)
end

TargetBot.Looting.setup = function(parent)
  ui = UI.createWidget("TargetBotLootingPanel",parent)
  TargetBot.Looting.widget = ui
  UI.Container(TargetBot.Looting.onItemsUpdate, true, nil, ui.items)
  UI.Container(TargetBot.Looting.onContainersUpdate, true, nil, ui.containers) 
  refreshIgnoreCreatures()
  ui.ignoreCreaturesButtons.add.onClick = function()
    TargetBot.Looting.editIgnoreCreature(nil)
  end
  ui.ignoreCreaturesButtons.edit.onClick = function()
    local entry = ui.ignoreCreaturesPanel.ignoreCreaturesList:getFocusedChild()
    if not entry then return end
    TargetBot.Looting.editIgnoreCreature(entry)
  end
  ui.ignoreCreaturesButtons.remove.onClick = function()
    local entry = ui.ignoreCreaturesPanel.ignoreCreaturesList:getFocusedChild()
    if not entry then return end
    entry:destroy()
    saveIgnoreCreatures()
  end
  ui.everyItem.onClick = function()
    ui.everyItem:setOn(not ui.everyItem:isOn())
    TargetBot.save()
  end
  ui.maxDangerPanel.value.onTextChange = function()
    local value = tonumber(ui.maxDangerPanel.value:getText())
    if not value then
      ui.maxDangerPanel.value:setText(0)
    end
    if dontSave then return end
    TargetBot.save()
  end
  ui.minCapacityPanel.value.onTextChange = function()
    local value = tonumber(ui.minCapacityPanel.value:getText())
    if not value then
      ui.minCapacityPanel.value:setText(0)
    end
    if dontSave then return end
    TargetBot.save()
  end
  -- The legacy fields remain the compatibility bridge used by older scripts.
  ui:hide()
  importStyle('/targetbot/loot_studio.otui')
  TargetBot.Looting.studio=TargetBot.LootStudio.create(parent,{
    snapshot=function()
      local stored=storage.extras and storage.extras[globalLootStorageKey]or{}
      return{items=cloneLootList(stored.items),containers=cloneLootList(stored.containers),
        everyItem=ui.everyItem:isOn(),maxDanger=tonumber(ui.maxDangerPanel.value:getText()),
        minCapacity=tonumber(ui.minCapacityPanel.value:getText())}
    end,
    apply=function(value)
      local ok,err=lootPolicy.commit(value);if not ok then return false,err end
      dontSave=true
      ui.items:setItems(cloneLootList(value.accepted))
      ui.everyItem:setOn(value.filter=='skip')
      ui.maxDangerPanel.value:setText(value.maxDanger);ui.minCapacityPanel.value:setText(value.minCapacity)
      saveGlobalLootFromUi();TargetBot.Looting.updateItemsAndContainers();dontSave=false
      updateVBotLootLists()
      if type(saveConfig)=='function'then pcall(saveConfig)end
      return true
    end,

  })
end

TargetBot.Looting.onItemsUpdate = function()
  if dontSave then return end
  TargetBot.save()
  TargetBot.Looting.updateItemsAndContainers()
end

TargetBot.Looting.onContainersUpdate = function()
  if dontSave then return end
  TargetBot.save()
  TargetBot.Looting.updateItemsAndContainers()
end

updateVBotLootLists = function()
  vBot.lootConainers = {}
  vBot.lootItems = {}
  for i, item in ipairs(ui.containers:getItems()) do
    table.insert(vBot.lootConainers, item['id'])
  end
  for i, item in ipairs(ui.items:getItems()) do
    table.insert(vBot.lootItems, item['id'])
  end
end

TargetBot.Looting.update = function(data)
  data = data or {}
  dontSave = true
  TargetBot.Looting.list = {}
  local globalLoot = ensureGlobalLootStorage(data)
  ui.items:setItems(cloneLootList(globalLoot.items))
  ui.containers:setItems(cloneLootList(globalLoot.containers))
  ui.everyItem:setOn(data['everyItem'])
  ui.maxDangerPanel.value:setText(data['maxDanger'] or 10)
  ui.minCapacityPanel.value:setText(data['minCapacity'] or 100)
  TargetBot.Looting.updateItemsAndContainers()
  dontSave = false
  updateVBotLootLists()
  lootPolicy.reset()
  if TargetBot.Looting.studio then TargetBot.Looting.studio.load()end
end

TargetBot.Looting.save = function(data)
  local globalLoot = saveGlobalLootFromUi()
  data['items'] = cloneLootList(globalLoot.items)
  data['containers'] = cloneLootList(globalLoot.containers)
  data['maxDanger'] = tonumber(ui.maxDangerPanel.value:getText())
  data['minCapacity'] = tonumber(ui.minCapacityPanel.value:getText())
  data['everyItem'] = ui.everyItem:isOn()
end

TargetBot.Looting.updateItemsAndContainers = function()
  items = ui.items:getItems()
  containers = ui.containers:getItems()
  itemsById = {}
  containersById = {}
  for i, item in ipairs(items) do
    itemsById[item.id] = 1
  end
  for i, container in ipairs(containers) do
    containersById[container.id] = 1
  end
  if not dontSave then
    updateVBotLootLists()
  end
end

local waitTill = 0
local waitingForContainer = nil
local status = ""
local lastFoodConsumption = 0
local managedRetryAt=0
local lastBagRevision
local waitingLoot,openedLoot={},{}
local activeLoot,lateOpen
local yieldUntil=0
local legacyMove
local finishedCorpses={}
local queueStats={added=0,completed=0,duplicates=0,lateDetected=0,capacityPauses=0,removed={},deferred={},opens=0,acknowledged=0,windowFallbacks=0}
local function selectedLoot()
  local list=TargetBot.Looting.list
  -- The body already opened is finished before another one is started.
  if activeLoot and now>=(activeLoot.retryAt or 0)then
    for _,entry in ipairs(list)do if entry==activeLoot then return entry end end
  end
  local first,last,step=1,#list,1
  if storage.extras.lootLast then first,last,step=#list,1,-1 end
  for index=first,last,step do local entry=list[index];if now>=(entry.retryAt or 0)then return entry end end
end
local function hasEntry(entry)
  for _,queued in ipairs(TargetBot.Looting.list)do if queued==entry then return true end end
  return false
end
local function removeLoot(entry,reason)
  if not entry then return end
  for index,queued in ipairs(TargetBot.Looting.list)do
    if queued==entry then
      table.remove(TargetBot.Looting.list,index)
      queueStats.removed[reason]=(queueStats.removed[reason]or 0)+1
      queueStats.lastRemoved={reason=reason,creature=entry.creature,pos=entry.pos,at=now}
      if reason=='completed'then queueStats.completed=queueStats.completed+1 end
      if entry.item then
        finishedCorpses[#finishedCorpses+1]=entry.item
        if #finishedCorpses>200 then table.remove(finishedCorpses,1)end
      end
      return
    end
  end
end
local function entryFor(container)
  local binding=openedLoot[container:getId()]
  return binding and binding.container==container and binding.entry or nil
end
local function deferLoot(entry,reason)
  if not hasEntry(entry)then return end
  entry.failures=(entry.failures or 0)+1
  local wait=math.min(15000,1000*2^math.min(4,entry.failures-1))
  entry.retryAt=now+wait
  queueStats.deferred[reason]=(queueStats.deferred[reason]or 0)+1
  queueStats.lastDeferred={reason=reason,creature=entry.creature,at=now,wait=wait}
  for id,binding in pairs(openedLoot)do
    if binding.entry==entry then
      local c=binding.container;openedLoot[id]=nil
      if(g_game.getContainers()or{})[id]==c then c.lootContainer=false;g_game.close(c)end
    end
  end
  if activeLoot==entry then activeLoot=nil end
  entry.uncovering=nil
  waitTill=0;legacyMove=nil;yieldUntil=now+700
  TargetBot.walkTo(nil)
end
local function corpseType(id)
  local ok,thing=pcall(g_things.getThingType,id,0)
  return ok and lootPolicy.call(thing,'isCorpse')==true
end
local function acknowledge(pending,container,method)
  if not hasEntry(pending.entry)then return false end
  container.lootContainer=true;openedLoot[container:getId()]={container=container,entry=pending.entry};activeLoot=pending.entry
  queueStats.acknowledged=queueStats.acknowledged+1
  if method=='corpse-window'then queueStats.windowFallbacks=queueStats.windowFallbacks+1 end
  queueStats.lastAck={window=container:getId(),header=container:getContainerItem():getId(),method=method,elapsed=now-pending.startedAt,at=now}
  if lateOpen and lateOpen.entry==pending.entry then lateOpen=nil end
  waitingForContainer=nil;waitingLoot={}
  -- The reply has already arrived; the configured open wait is no longer needed.
  waitTill=math.min(waitTill,math.max(now,pending.startedAt+100))
  return true
end
local function pollOpening()
  local pending=waitingLoot
  if not waitingForContainer or pending.previous or now-(pending.startedAt or now)<200 then return end
  local found
  for _,c in ipairs(pending.candidates or{})do
    if(g_game.getContainers()or{})[c:getId()]==c and not c.lootContainer and corpseType(c:getContainerItem():getId())then
      if found and found~=c then return end
      found=c
    end
  end
  if found then acknowledge(pending,found,'corpse-window')end
end
local function legacyMovePending()
  if not legacyMove then return false end
  local job=legacyMove;local source=(g_game.getContainers()or{})[job.source:getId()]
  local unchanged=false
  if source==job.source then
    for _,item in ipairs(source:getItems())do
      if item==job.item and item:getCount()>=job.count then unchanged=true;break end
    end
  end
  if unchanged and now<job.deadline then return true end
  legacyMove=nil
  if not unchanged then waitTill=math.min(waitTill,math.max(now,job.at+100))end
  return false
end
local function openCorpse(item,previous,entry,wait)
  if lateOpen and lateOpen.entry==entry then lateOpen=nil end
  local before={};for id,c in pairs(g_game.getContainers()or{})do before[id]=c end
  local ping=g_game.getPing and tonumber(g_game.getPing())or 0
  local pending={entry=entry,item=item,previous=previous,before=before,expected=previous and previous:getId(),startedAt=now,
    candidates={},deadline=now+math.max(1500,math.min(4000,ping*3+600))}
  waitingLoot=pending;waitingForContainer=item:getId();waitTill=now+wait
  queueStats.opens=queueStats.opens+1
  local result=ApiCompat.open(item,previous)
  if waitingLoot==pending and type(result)=='number'and result>=0 then pending.expected=result end
  if result==false or type(result)=='number'and result<0 then
    waitingLoot={};waitingForContainer=nil;deferLoot(entry,'open_rejected');return false
  end
  return true
end
-- Kratos 8.60 (TFS 0.3/0.4) uses and moves the TOP body of a pile whatever stackpos the client
-- sends. Opening a lower body opened the upper one, which was counted as the lower one and
-- closed with the lower loot left inside. Piles are looted from the top; a body above that is
-- not queued (already looted, ignored or another player's) is moved aside first.
local function queuedFor(item)
  for _,entry in ipairs(TargetBot.Looting.list)do if entry.item==item then return entry end end
end
local function queuedAt(pos)
  for _,entry in ipairs(TargetBot.Looting.list)do
    if entry.pos.x==pos.x and entry.pos.y==pos.y and entry.pos.z==pos.z then return true end
  end
  return false
end
local function asideSpot(pile)
  local me=player:getPosition();local spots={}
  for dx=-1,1 do for dy=-1,1 do if dx~=0 or dy~=0 then spots[#spots+1]={x=me.x+dx,y=me.y+dy,z=me.z}end end end
  spots[#spots+1]={x=me.x,y=me.y,z=me.z} -- under the player only as the last option
  for _,p in ipairs(spots)do
    if(p.x~=pile.x or p.y~=pile.y)and not queuedAt(p)then
      local tile=g_map.getTile(p)
      if tile and lootPolicy.call(tile,'isWalkable',true)==true then return p end
    end
  end
end
local function uncover(entry,cover)
  local job=entry.uncovering
  if job and job.item==cover and now<job.deadline then status='Apartando el cuerpo de encima';return true end
  if job and job.item==cover then entry.uncoverTries=(entry.uncoverTries or 0)+1 end
  entry.uncovering=nil
  local spot=(entry.uncoverTries or 0)<2 and lootPolicy.call(cover,'isNotMoveable')~=true and asideSpot(entry.pos)
  if not spot then
    entry.uncoverTries=0;deferLoot(entry,'covered');status='Cuerpo tapado; reintento pendiente';return false
  end
  local ping=g_game.getPing and tonumber(g_game.getPing())or 0
  entry.uncovering={item=cover,deadline=now+math.max(1200,math.min(4000,ping*3+600))}
  queueStats.uncovered=(queueStats.uncovered or 0)+1
  g_game.move(cover,spot,1)
  status='Apartando el cuerpo de encima';return true
end
TargetBot.Looting.getQueueStatus=function()
  local pending=waitingForContainer and{item=waitingForContainer,expected=waitingLoot.expected,elapsed=now-(waitingLoot.startedAt or now)}or nil
  return{build='corpse-pile-2026-12-11-1',pending=#TargetBot.Looting.list,limit=100,
    added=queueStats.added,completed=queueStats.completed,duplicates=queueStats.duplicates,
    lateDetected=queueStats.lateDetected,capacityPauses=queueStats.capacityPauses,openTimeouts=queueStats.openTimeouts or 0,
    uncovered=queueStats.uncovered or 0,resent=queueStats.resent or 0,lateReplies=queueStats.lateReplies or 0,
    opens=queueStats.opens,acknowledged=queueStats.acknowledged,windowFallbacks=queueStats.windowFallbacks,pendingOpen=pending,
    deferred=lootPolicy.copy(queueStats.deferred),lastDeferred=lootPolicy.copy(queueStats.lastDeferred),
    lastOpened=lootPolicy.copy(queueStats.lastOpened),lastAck=lootPolicy.copy(queueStats.lastAck),
    removed=lootPolicy.copy(queueStats.removed),lastRemoved=lootPolicy.copy(queueStats.lastRemoved)}
end
local previousEngine
local function syncEngine()
  lootMode.sync()
  local engine=lootMode.resolve()
  if previousEngine and previousEngine~=engine then
    waitTill=0;waitingForContainer=nil;waitingLoot={};openedLoot={};activeLoot=nil;lateOpen=nil;managedRetryAt=0;yieldUntil=0;legacyMove=nil
    lootPolicy.reset()
    -- Retain corpses in the queue; only clear in-flight manual bookkeeping.
    for _,container in pairs(g_game.getContainers() or {}) do container.lootContainer=false end
  end
  previousEngine=engine
  return engine
end

TargetBot.Looting.getStatus = function()
  return status
end
TargetBot.Looting.isOpeningContainer=function()return waitingForContainer~=nil and now<(waitingLoot.deadline or waitTill+4000)end

TargetBot.Looting.process = function(targets, dangerLevel)
  local quickLootMode = syncEngine()=='native'
  local managed=lootPolicy.active()
  local manager=lootPolicy.current()
  if now<yieldUntil then status='Loot pendiente; continuando ruta';return false end
  if managed and lootPolicy.bags and lastBagRevision~=lootPolicy.bags.revision then
    lastBagRevision=lootPolicy.bags.revision;managedRetryAt=0
  end
  if managed and lootPolicy.bags and lootPolicy.bags.busy()then status=lootPolicy.bags.message or'Preparando BP de loot';return true end
  if managed and now<managedRetryAt then return false end
  if not quickLootMode and not managed and ((not items[1] and not ui.everyItem:isOn()) or not containers[1]) then
    status = ""
    return false
  end
  if dangerLevel > (manager and manager.maxDanger or tonumber(ui.maxDangerPanel.value:getText())) then
    status = "High danger"
    return false
  end
  if player:getFreeCapacity() < (manager and manager.minCapacity or tonumber(ui.minCapacityPanel.value:getText())) then
    status = "No cap"
    queueStats.capacityPauses=queueStats.capacityPauses+1
    return false
  end
  -- Change 271 (Teamhunt "Solo el lider de party recoge loot"): bodies within 6 SQM of the
  -- leader are his (he queues what dies in that range); this character keeps its place.
  local lootLeader = TargetBot.TeamHunt and TargetBot.TeamHunt.lootLeader and TargetBot.TeamHunt.lootLeader()
  if lootLeader then
    for i = #TargetBot.Looting.list, 1, -1 do
      local entry = TargetBot.Looting.list[i]
      if entry.pos.z == lootLeader.z and math.max(math.abs(entry.pos.x - lootLeader.x), math.abs(entry.pos.y - lootLeader.y)) <= 6 then
        removeLoot(entry,'party_leader')
      end
    end
  end
  if waitingForContainer then
    pollOpening()
  end
  if waitingForContainer then
    if now<(waitingLoot.deadline or 0)then status='Abriendo cadaver';return true end
    local failed=waitingLoot.entry
    -- A reply after the deadline is adopted when it arrives: opening the body again would close it.
    if failed and not waitingLoot.previous then
      lateOpen={entry=failed,expected=waitingLoot.expected,item=waitingLoot.item,before=waitingLoot.before,untilAt=now+5000}
    end
    waitingForContainer=nil;waitingLoot={};queueStats.openTimeouts=(queueStats.openTimeouts or 0)+1
    deferLoot(failed,'open_timeout');status='Apertura sin respuesta; reintento pendiente';return false
  end
  local loot = selectedLoot()
  if loot == nil then
    status = #TargetBot.Looting.list>0 and'Loot pendiente; continuando ruta'or''
    return false
  end

  legacyMovePending()
  if waitTill > now then
    return true
  end
  if managed and lootPolicy.waiting()then status='Confirmando recogida';return true end
  local lootContainers
  if not quickLootMode then
    local openedContainers = g_game.getContainers()
    lootContainers = managed and{true}or TargetBot.Looting.getLootContainers(openedContainers)

    -- check if there's container for loot and has empty space for it
    if not lootContainers[1] then
      status = "No space"
      return false
    end

    for index, container in pairs(openedContainers) do
      if container.lootContainer then
        status = "Looting"
        local worked=TargetBot.Looting.lootContainer(lootContainers, container)
        return worked~=false
      end
    end
  end

  status = quickLootMode and "Quick Loot" or "Looting"

  local pos = player:getPosition()
  local dist = math.max(math.abs(pos.x-loot.pos.x), math.abs(pos.y-loot.pos.y))
  local maxRange = storage.extras.looting or 40
  -- A body opened with wanted loot still inside is finished within the queue radius (6 SQM)
  -- even with a shorter "Distancia maxima de loot": combat may have moved the player away.
  if loot.wanted then maxRange=math.max(maxRange,6) end
  if loot.tries > 30 or loot.pos.z ~= pos.z or dist > maxRange then
    removeLoot(loot,loot.pos.z~=pos.z and'other_floor'or dist>maxRange and'out_of_range'or'walk_limit')
    return true
  end

  local tile = g_map.getTile(loot.pos)
  local precision=1 -- Traditional servers can reject a corpse that is two squares away.
  if dist > precision or not tile then
    -- Combo Follow wave post: the follower never leaves it to loot (change 96).
    local follow=ComboFollowCombat and ComboFollowCombat.getState and ComboFollowCombat.getState()
    if follow and follow.post then
      removeLoot(loot,'follow_post')
      return true
    end
    -- Anclaje: during combat only corpses inside the radius are looted. This
    -- one stays queued (no try spent) until the fight ends and the anchor is released.
    local anchor=TargetBot.Creature.getAnchorBounds and TargetBot.Creature.getAnchorBounds()
    if anchor and math.max(math.abs(loot.pos.x-anchor[1].x),math.abs(loot.pos.y-anchor[1].y))>anchor[2]+precision then
      status = "Loot al terminar el combate (anclaje)"
      return false
    end
    loot.tries = loot.tries + 1
    TargetBot.walkTo(loot.pos, 20, { ignoreNonPathable = true, precision = precision })
    return true
  end

  local container
  if loot.item and type(tile.getItems)=='function'then
    for _,item in ipairs(tile:getItems()or{})do if item==loot.item then container=item;break end end
  else container=tile:getTopUseThing()end
  if not container or not container:isContainer() then
    removeLoot(loot,'corpse_missing')
    return true
  end

  if quickLootMode then
    local sent, err = lootMode.dispatch(container)
    if not sent then
      -- Preserve this corpse. The next tick resolves to Tradicional instead
      -- of retrying a rejected native request indefinitely.
      status=err or 'Quick Loot no disponible; se usa Tradicional.'
      return false
    end
    status='Quick Loot enviado'
    waitTill = now + math.max(300, storage.extras.lootDelay or 200)
    removeLoot(loot,'native_dispatched')
    return true
  end

  -- The server opens the top body of a pile (see uncover).
  local top=lootPolicy.call(tile,'getTopUseThing')
  if top and top~=container and top:isContainer()then
    local above=queuedFor(top)
    if above then
      if now<(above.retryAt or 0)then
        loot.retryAt=math.max(loot.retryAt or 0,above.retryAt);status='Cuerpo debajo de otro pendiente';return false
      end
      loot,container=above,top
    elseif corpseType(top:getId())then
      return uncover(loot,top)
    end
  end
  loot.uncovering=nil;loot.uncoverTries=0
  return openCorpse(container,nil,loot,storage.extras.lootDelay or 200)
end

TargetBot.Looting.getLootContainers = function(containers)
  local lootContainers = {}
  local openedContainersById = {}
  local toOpen = nil
  for index, container in pairs(containers) do
    openedContainersById[container:getContainerItem():getId()] = 1
    if containersById[container:getContainerItem():getId()] and not container.lootContainer then
      if container:getItemsCount() < container:getCapacity() or container:hasPages() then
        table.insert(lootContainers, container)
      else -- it's full, open next container if possible
        for slot, item in ipairs(container:getItems()) do
          if item:isContainer() and containersById[item:getId()] then
            toOpen = {item, container}
            break
          end
        end
      end
    end
  end
  if not lootContainers[1] then
    if toOpen then
      ApiCompat.open(toOpen[1], toOpen[2])
      waitTill = now + 500 -- wait 0.5s
      return lootContainers
    end
    -- check containers one more time, maybe there's any loot container
    for index, container in pairs(containers) do
      if not containersById[container:getContainerItem():getId()] and not container.lootContainer then
        for slot, item in ipairs(container:getItems()) do
          if item:isContainer() and containersById[item:getId()] then
            ApiCompat.open(item)
            waitTill = now + 500 -- wait 0.5s
            return lootContainers
          end
        end
      end
    end
    -- can't find any lootContainer, let's check slots, maybe there's one
    for slot = InventorySlotFirst, InventorySlotLast do
      local item = getInventoryItem(slot)
      if item and item:isContainer() and not openedContainersById[item:getId()] then
        -- container which is not opened yet, let's open it
        ApiCompat.open(item)
        waitTill = now + 500 -- wait 0.5s
        return lootContainers
      end
    end
  end
  return lootContainers
end

TargetBot.Looting.lootContainer = function(lootContainers, container)
  -- loot items
  local nextContainer = nil
  local managed=lootPolicy.active()
  local blocked=false
  for i, item in ipairs(container:getItems()) do
    local wanted=managed and lootPolicy.accepts(item:getId())or not managed and(itemsById[item:getId()]or(ui.everyItem:isOn()and not item:isContainer()))
    if item:isContainer() and not wanted then
      nextContainer = item
    elseif wanted then
      local owner=entryFor(container)or activeLoot;if owner then owner.wanted=true end
      if managed then
        if lootPolicy.move(item,container)then status=lootPolicy.message;return end
        status=lootPolicy.message;blocked=true
      else
        if now<(item.lootRetryAt or 0)then blocked=true
        else
          item.lootTries=(item.lootTries or 0)+1
          if item.lootTries<5 then return TargetBot.Looting.lootItem(lootContainers,item)end
          item.lootTries=0;item.lootRetryAt=now+1000;blocked=true
        end
      end
    elseif storage.foodItems and storage.foodItems[1] and lastFoodConsumption + 5000 < now then
      for _, food in ipairs(storage.foodItems) do
        if item:getId() == (type(food) == "table" and food.id or food) then
          g_game.use(item)
          lastFoodConsumption = now
          return
        end
      end
    end
  end

  -- An unavailable backpack is not an empty corpse. Retain it for a later
  -- attempt, yield movement to combat and avoid polling the same item every tick.
  if blocked then
    local opening=managed and lootPolicy.bags and lootPolicy.bags.busy()
    managedRetryAt=now+(opening and 100 or 1000)
    return opening and true or false
  end

  -- no more items to loot, open next container
  if nextContainer then
    if now<(nextContainer.lootRetryAt or 0)then return false end
    nextContainer.lootTries = (nextContainer.lootTries or 0) + 1
    if nextContainer.lootTries>3 then
      nextContainer.lootTries=0;nextContainer.lootRetryAt=now+1000
      deferLoot(entryFor(container)or activeLoot,'inner_open_retries')
      return false
    end
    return openCorpse(nextContainer,container,entryFor(container)or activeLoot,300)
  end
  
  -- looting finished, remove container from list
  local entry=entryFor(container)or activeLoot or selectedLoot()
  removeLoot(entry,'completed')
  if activeLoot==entry then activeLoot=nil end
  container.lootContainer = false
  g_game.close(container)
end

onTextMessage(function(mode, text)
  if type(TargetBot.isOff) ~= 'function' or TargetBot.isOff() then return end
  if #TargetBot.Looting.list == 0 then return end
  if string.find(text:lower(), "you are not the owner") then -- if we are not the owners of corpse then its a waste of time to try to loot it
    local entry=waitingLoot.entry
    -- The active body stays queued after its window is lost; only an open one is meant here.
    if not entry and activeLoot then
      for _,c in pairs(g_game.getContainers()or{})do if c.lootContainer and entryFor(c)==activeLoot then entry=activeLoot;break end end
    end
    removeLoot(entry,'not_owner')
    if entry then
      for _,c in pairs(g_game.getContainers()or{})do
        if c.lootContainer and entryFor(c)==entry then c.lootContainer=false;g_game.close(c)end
      end
    end
    if activeLoot==entry then activeLoot=nil end
    waitingForContainer=nil;waitingLoot={};waitTill=0
  end
end)

TargetBot.Looting.lootItem = function(lootContainers, item)
  local origin=item:getPosition();local source=origin and(g_game.getContainers()or{})[origin.y-64]
  if source then legacyMove={source=source,item=item,count=item:getCount(),at=now,deadline=now+300}end
  if item:isStackable() then
    local count = item:getCount()
    for _, container in ipairs(lootContainers) do
      for slot, citem in ipairs(container:getItems()) do
        if item:getId() == citem:getId() and citem:getCount() < 100 then
          g_game.move(item, container:getSlotPosition(slot - 1), count)
          waitTill = now + 300 -- give it 0.3s to move item
          return
        end
      end
    end
  end

  local container = lootContainers[1]
  g_game.move(item, container:getSlotPosition(container:getItemsCount()), item:isStackable()and item:getCount()or 1)
  waitTill = now + 300 -- give it 0.3s to move item
end

onContainerOpen(function(container, previousContainer)
  local id=container:getId();local header=container:getContainerItem():getId()
  -- The server re-sends an open body in the same window (for example when it decays). Without
  -- the mark the next tick opened the body again, and Use on an open body closes it.
  local bound=previousContainer and openedLoot[id]
  if bound and bound.container==previousContainer and hasEntry(bound.entry)
    and not(waitingForContainer and waitingLoot.previous==previousContainer)
    and(header==previousContainer:getContainerItem():getId()or corpseType(header))then
    container.lootContainer=true;openedLoot[id]={container=container,entry=bound.entry}
    queueStats.resent=(queueStats.resent or 0)+1
    return
  end
  local late=lateOpen
  if late and now<late.untilAt and id==late.expected and not(waitingForContainer and id==waitingLoot.expected)
    and late.before[id]~=container and not container.lootContainer and(header==late.item:getId()or corpseType(header))then
    lateOpen=nil
    if hasEntry(late.entry)then
      container.lootContainer=true;openedLoot[id]={container=container,entry=late.entry};activeLoot=late.entry
      late.entry.retryAt=nil;yieldUntil=0;queueStats.lateReplies=(queueStats.lateReplies or 0)+1
      return
    end
  end
  if not waitingForContainer then return end
  local pending=waitingLoot
  local sameHeader=header==waitingForContainer or pending.item and header==pending.item:getId()
  local expected=not pending.expected or id==pending.expected
  local replacement=pending.previous and previousContainer==pending.previous
  local fresh=not pending.before or pending.before[id]~=container or replacement or previousContainer==container
  queueStats.lastOpened={window=id,header=header,expected=pending.expected,requested=waitingForContainer,at=now}
  if fresh and(expected or replacement)and(sameHeader or expected and pending.expected~=nil and corpseType(header))then
    acknowledge(pending,container,'native-reply')
  elseif fresh and sameHeader and corpseType(header)and not pending.previous then
    pending.candidates[#pending.candidates+1]=container
  end
end)
onContainerClose(function(container)
  local bound=openedLoot[container:getId()]
  if bound and bound.container==container then openedLoot[container:getId()]=nil end
end)

onCreatureDisappear(function(creature)
  if isInPz() then return end
  if type(TargetBot.isOn) ~= 'function' or not TargetBot.isOn() then return end
  if not creature:isMonster() then return end
  local config = TargetBot.Creature.calculateParams(creature, {}) -- return {craeture, config, danger, priority}
  if not config.config or config.config.dontLoot then
    return
  end
  local pos = player:getPosition()
  local mpos = creature:getPosition()
  local name = creature:getName()
  if not mpos then return end
  if pos.z ~= mpos.z or math.max(math.abs(pos.x-mpos.x), math.abs(pos.y-mpos.y)) > 6 then return end
  local deathPos={x=mpos.x,y=mpos.y,z=mpos.z};local diedAt=now
  local function detect()
    if type(TargetBot.isOn)~='function'or not TargetBot.isOn()then return end
    if lootMode.resolve()~='native'and not lootPolicy.active()and not containers[1]then return end
    local tile=g_map.getTile(deathPos);if not tile then return end
    local candidates={};local top=tile:getTopUseThing();local added=false
    if type(tile.getItems)=='function'then
      for _,item in ipairs(tile:getItems()or{})do
        if item:isContainer()then
          local ok,thing=pcall(g_things.getThingType,item:getId(),0)
          if ok and lootPolicy.call(thing,'isCorpse')==true then candidates[#candidates+1]=item end
        end
      end
    end
    if #candidates==0 and top and top:isContainer()then candidates[1]=top end
    for _,container in ipairs(candidates)do
      local known=false
      for _,entry in ipairs(TargetBot.Looting.list)do if entry.item==container then known=true;break end end
      if not known then for _,finished in ipairs(finishedCorpses)do if finished==container then known=true;break end end end
      if known then queueStats.duplicates=queueStats.duplicates+1
      elseif #TargetBot.Looting.list<100 then
        table.insert(TargetBot.Looting.list,{pos=lootPolicy.copy(deathPos),creature=name,container=container:getId(),item=container,added=now,tries=0})
        queueStats.added=queueStats.added+1
        added=true
        if now-diedAt>20 then queueStats.lateDetected=queueStats.lateDetected+1 end
        if type(container.setMarked)=='function'then container:setMarked('#000088')end
      else queueStats.removed.queue_limit=(queueStats.removed.queue_limit or 0)+1 end
    end
    if added then table.sort(TargetBot.Looting.list,function(a,b)return distanceFromPlayer(a.pos)>distanceFromPlayer(b.pos)end)end
  end
  for _,wait in ipairs({20,120,350,800,1500})do schedule(wait,detect)end
end)
