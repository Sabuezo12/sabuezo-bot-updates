-- Automatic carried-backpack routing owned by Looting, not Container Manager.
local P=TargetBot.LootPolicy
local B={links={},active={},full={},expanded={},attempts={},attemptedAt={},closing={},revision=0}
P.bags=B
local call=P.call
local function clock()return tonumber(now)or 0 end
local function opened()return g_game.getContainers()or{}end
local function live(c)return c and opened()[call(c,'getId')]==c end
local function equalPos(a,b)return a and b and a.x==b.x and a.y==b.y and a.z==b.z end
local function has(list,item)for _,value in ipairs(list)do if value==item then return true end end;return false end
local function forget(list,item)for i=#list,1,-1 do if list[i]==item then table.remove(list,i)end end end
local function hasEntries(t)for _ in pairs(t)do return true end;return false end
local function ordered()
 local out={};for _,c in pairs(opened())do if not c.lootContainer then out[#out+1]=c end end
 local main=P.inventoryItem(SlotBack or InventorySlotBack or 3)
 table.sort(out,function(a,b)
  local first=B.source and B.source(a)==main or P.containerOwner(a)==main
  local second=B.source and B.source(b)==main or P.containerOwner(b)==main
  if first~=second then return first end
  return call(a,'getId')<call(b,'getId')
 end);return out
end
local function roots()
 local out={}
 for _,slot in ipairs({SlotBack or InventorySlotBack or 3,SlotPurse or InventorySlotPurse or 11,SlotAmmo or InventorySlotAmmo or 10,SlotLeft or InventorySlotLeft or 6,SlotRight or InventorySlotRight or 5})do
  local item=P.inventoryItem(slot)
  if call(item,'isContainer')then out[#out+1]={item=item,slot=slot}end
 end
 return out
end
local function changed()B.revision=B.revision+1;P.bindingRevision=P.bindingRevision+1 end
function B.source(c)
 local link=c and B.links[call(c,'getId')]
 if link and link.container==c and(link.selected or link.root and P.inventoryItem(link.slot)==link.root)then return link.item end
end
function B.carried(c)
 if not live(c)or c.lootContainer then return false end
 if B.source(c)then return true end
 return P.carriedPath(c)~=nil
end
-- Remember both objects: container IDs and UI windows can be reused.
local titles={}
function B.releaseTitle(c)
 local window=c and c.window
 local record=window and titles[window]
 if not record or record.container~=c then return end
 if call(window,'getText')==record.applied then call(window,'setText',record.original)end
 titles[window]=nil
end
function B.refreshTitle(c)
 local window=c and c.window
 if not window or call(window,'isDestroyed')==true then return false end
 local current=call(window,'getText');if type(current)~='string'then return false end
 local record=titles[window]
 if record and record.container~=c then titles[window]=nil;record=nil end
 local label=P.containerLabel(c)
 if not label then
  B.releaseTitle(c)
  return false
 end
 if not record and ContainerManager and ContainerManager.releaseTitle then
  ContainerManager.releaseTitle(c)
  current=call(window,'getText') or current
 end
 if not record then record={container=c,original=current};titles[window]=record end
 if current~=label then call(window,'setText',label)end
 record.applied=label;return true
end
function B.refreshTitles()
 local seen={}
 for _,c in pairs(opened())do if c.window then seen[c.window]=true;B.refreshTitle(c)end end
 for window in pairs(titles)do if not seen[window]then titles[window]=nil end end
end
local function physical(c)return B.source(c)or P.containerOwner(c)end
local function matches(c,id)return call(call(c,'getContainerItem'),'getId')==id end
local function knownOpen(item)
 for _,c in ipairs(ordered())do
  if B.carried(c)then
   local holder=physical(c)
   local positioned=not B.source(c)and call(holder,'getId')==call(item,'getId')and equalPos(call(holder,'getPosition'),call(item,'getPosition'))
   if holder==item or positioned then return c end
  end
 end
end
local function room(c,item)
 if item and call(item,'isStackable')then
  for _,other in ipairs(call(c,'getItems')or{})do
   if call(other,'getId')==call(item,'getId')and(call(other,'getCount')or 0)<100 then return true end
  end
 end
 return(call(c,'getItemsCount')or 0)<(call(c,'getCapacity')or 0)
end
function B.current(id)
 local c=B.active[id]
 if live(c)and B.carried(c)and matches(c,id)then
  if room(c)then forget(B.full,physical(c))end
  return c
 end
 B.active[id]=nil
 for _,candidate in ipairs(ordered())do
  if matches(candidate,id)and B.carried(candidate)and(room(candidate)or not has(B.full,physical(candidate)))then
   if room(candidate)then forget(B.full,physical(candidate))end
   B.active[id]=candidate;return candidate
  end
 end
end
local function bind(request,c)
 B.links[call(c,'getId')]={container=c,item=request.item,root=request.root,slot=request.slot,selected=request.selected}
 if call(request.item,'getId')==request.goal then B.active[request.goal]=c end
 if B.resetting and call(request.item,'getId')==request.goal then B.resetting.opened[request.goal]=true end
 B.attempts[request.key]=nil;B.attemptedAt[request.key]=nil;B.pending=nil;B.message=nil;changed()
 if request.parent and call(request.item,'getId')~=request.goal and not has(B.expanded,request.item)then B.expanded[#B.expanded+1]=request.item end
end
function B.expectedClose(c)
 local record=c and B.closing[call(c,'getId')]
 return record and record.container==c and clock()<record.untilAt or false
end
function B.poll()
 local request=B.pending;if not request then return end
 if not request.selected and request.root and P.inventoryItem(request.slot)~=request.root then
  B.lastFailure={reason='root_changed',id=call(request.item,'getId'),at=clock()}
  B.pending=nil;B.retryAt=nil;B.expanded={};B.exhaustedAt=nil;B.message='Revalidando inventario de loot';changed();return
 end
 local current=opened();local c
 local expected=type(request.expected)=='number'and request.expected>=0 and request.expected or request.previous and call(request.previous,'getId')
 if expected then
  local candidate=current[expected]
  if candidate and request.before[expected]~=candidate then c=candidate end
 else
  for id,candidate in pairs(current)do
   if request.before[id]~=candidate and matches(candidate,call(request.item,'getId'))and not candidate.lootContainer then
    if c then c=nil;break end;c=candidate
   end
  end
 end
 local position=call(request.item,'getPosition')
 local replaced=request.previous==request.parent and request.previous and c and call(c,'getId')==call(request.previous,'getId')and request.before[call(c,'getId')]==request.previous
 local valid=replaced or request.root==request.item and P.inventoryItem(request.slot)==request.item
 if not valid and live(request.parent)and equalPos(position,request.position)then
  for _,item in ipairs(call(request.parent,'getItems')or{})do if item==request.item then valid=true;break end end
 end
 if c and valid and not c.lootContainer and matches(c,call(request.item,'getId'))then bind(request,c);return end
 if clock()>=request.deadline then
  B.lastFailure={reason='open_timeout',id=call(request.item,'getId'),at=clock()}
  B.pending=nil;B.retryAt=clock()+1200;B.message='La BP no confirmo la apertura; reintentando';changed()
 end
end
local function request(item,parent,previous,goal)
 if B.pending or clock()<(B.retryAt or 0)then return true end
 if ContainerManager and ContainerManager.hasPendingOpen and ContainerManager.hasPendingOpen()then return true end
 if not item or not call(item,'isContainer')then return false end
 local pos=call(item,'getPosition');if not pos or pos.x~=65535 then return false end
 local root,slot,selected
 if parent then
  if not B.carried(parent)or pos.y~=64+call(parent,'getId')then return false end
  local path=P.carriedPath(parent)
  local link=B.links[call(parent,'getId')]
  if path then slot=path.root;root=P.inventoryItem(slot)
  elseif link then slot=link.slot;root=link.root;selected=link.selected end
 else
  if pos.y<=0 or pos.y>=64 or P.inventoryItem(pos.y)~=item then return false end
  root=item;slot=pos.y
 end
 if not previous then
  local count=0;for _ in pairs(opened())do count=count+1 end
  if count>=16 then
   if parent and physical(parent)~=P.inventoryItem(SlotBack or InventorySlotBack or 3)then previous=parent
   else
    for _,candidate in ipairs(ordered())do
     if candidate~=parent and B.carried(candidate)and has(B.full,physical(candidate))then previous=candidate;break end
    end
    if not previous then
     for _,candidate in ipairs(ordered())do
      if candidate~=parent and B.carried(candidate)and has(B.expanded,physical(candidate))then previous=candidate;break end
     end
    end
    if not previous then B.lastFailure={reason='window_limit',id=call(item,'getId'),at=clock()};B.message='Sin ventana libre para la BP de loot';return false end
   end
  end
 end
 local key=call(item,'getId')..':'..pos.y..':'..pos.z
 if(B.attempts[key]or 0)>=3 then
  if clock()-(B.attemptedAt[key]or 0)<15000 then return false end
  B.attempts[key]=0
 end
 local before={};for id,c in pairs(opened())do before[id]=c end
 local ping=type(g_game.getPing)=='function'and tonumber(g_game.getPing())or 0
 local job={item=item,parent=parent,previous=previous,goal=goal,root=root,slot=slot,selected=selected,
  position=P.copy(pos),key=key,before=before,deadline=clock()+math.max(2500,math.min(6000,ping*3+500))}
 B.pending=job;B.attempts[key]=(B.attempts[key]or 0)+1;B.attemptedAt[key]=clock();B.message='Abriendo BP '..call(item,'getId')
 if previous then B.closing[call(previous,'getId')]={container=previous,untilAt=job.deadline+2000}end
 local ok,result=pcall(g_game.open,item,previous)
 if not ok or result==false or type(result)=='number'and result<0 then
  B.lastFailure={reason='open_rejected',id=call(item,'getId'),at=clock()}
  B.pending=nil;B.retryAt=clock()+1200;return false
 end
 if B.pending==job then job.expected=result;B.poll()end
 return true
end
function B.ensure(id,item)
 B.poll()
 if B.pending or clock()<(B.retryAt or 0)then return nil,'waiting'end
 if B.exhaustedAt and clock()-B.exhaustedAt>=5000 then B.expanded={};B.exhaustedAt=nil end
 if B.resetting and not B.resetting.done then
  local main=P.inventoryItem(SlotBack or InventorySlotBack or 3)
  if main and not knownOpen(main)and request(main,nil,nil,id)then return nil,'waiting'end
 end
 local c=B.current(id)
 if c and room(c,item)then return c,'ready'end
 if c then
  local holder=physical(c);if holder and not has(B.full,holder)then B.full[#B.full+1]=holder end
  -- Only the assigned ID belongs to this chain. Other bags are never used as a substitute.
  for _,child in ipairs(call(c,'getItems')or{})do
   if call(child,'getId')==id and call(child,'isContainer')and not knownOpen(child)then
    if request(child,c,c,id)then return nil,'waiting'end
   end
  end
 end
 for _,candidate in ipairs(ordered())do
  if candidate~=c and matches(candidate,id)and B.carried(candidate)and room(candidate,item)then
   forget(B.full,physical(candidate))
   B.active[id]=candidate;changed();return candidate,'ready'
  end
 end
 -- Same-ID BPs outside the full BP: first visible carried items, then roots/parents.
 for _,parent in ipairs(ordered())do
  if B.carried(parent)then
   for _,child in ipairs(call(parent,'getItems')or{})do
    if call(child,'getId')==id and call(child,'isContainer')and not has(B.full,child)and not knownOpen(child)then
     if request(child,parent,nil,id)then return nil,'waiting'end
    end
   end
  end
 end
 -- A remembered full BP can still contain the next BP. If its window was
 -- refreshed/lost, reopen it as a carried parent instead of permanently
 -- excluding the only path into the remaining chain.
 if not c then
  for _,parent in ipairs(ordered())do
   if B.carried(parent)then
    for _,child in ipairs(call(parent,'getItems')or{})do
     if call(child,'getId')==id and call(child,'isContainer')and has(B.full,child)and not knownOpen(child)then
      if request(child,parent,nil,id)then B.lastRecovery={id=id,reason='reopen_full_parent',at=clock()};return nil,'waiting'end
     end
    end
   end
  end
 end
 for _,root in ipairs(roots())do
  if not knownOpen(root.item)and not has(B.full,root.item)then
   if request(root.item,nil,nil,id)then return nil,'waiting'end
  end
 end
 for _,parent in ipairs(ordered())do
  if B.carried(parent)then
   for _,child in ipairs(call(parent,'getItems')or{})do
    if call(child,'isContainer')and call(child,'getId')~=id and not knownOpen(child)and not has(B.expanded,child)then
     if #B.expanded<12 then
      if request(child,parent,nil,id)then return nil,'waiting'end
     end
    end
   end
  end
 end
 B.message='No hay otra BP '..id..' accesible con espacio'
 B.exhaustedAt=B.exhaustedAt or clock()
 return nil,'unavailable'
end
function B.busy()B.poll();return B.pending~=nil or B.resetting and not B.resetting.done end
function B.isOn()return P.active()and hasEntries(P.selectedContainerTypes())end
function B.ref(id)
 return{kind='bag',id=id,label=P.name(id)..' (automatico)'}
end
-- A bounded snapshot outside container callbacks makes an intermittent stall
-- inspectable without mixing characters or writing on every inventory event.
function B.report()
 if clock()<(B.reportAt or -10000)+5000 or not B.isOn()then return end
 if type(g_resources)~='table'or type(json)~='table'or type(json.encode)~='function'or
  type(g_resources.writeFileContents)~='function'or type(g_resources.makeDir)~='function'then return end
 local base=type(configDir)=='string'and configDir:gsub('\\','/'):gsub('/+$','')
 if not base or not base:match('^/bot/[^/]+$')or base:find('..',1,true)then return end
 B.reportAt=clock()
 pcall(function()
  local name=type(g_game.getCharacterName)=='function'and g_game.getCharacterName()or call(g_game.getLocalPlayer(),'getName')
  if not name or name==''then return end
  local data={build='autoloot-recovery-2026-12-09-1',categoryBuild='loot-categories-2026-12-16-1',sortBuild='loot-inventory-response-2026-12-17-1',character=name,at=clock(),
   targetBot=type(TargetBot.isOn)=='function'and TargetBot.isOn()or false,
   paused=HelperPause and HelperPause.isPaused()or false,
   trading=NPC and type(NPC.isTrading)=='function'and NPC.isTrading()or false,
   message=B.message,lastMove=P.message,lastFailure=B.lastFailure,lastRecovery=B.lastRecovery,
   fullRemembered=#B.full,parentsExplored=#B.expanded,exhaustedAt=B.exhaustedAt,destinations={},windows={}}
  if TargetBot.Looting and type(TargetBot.Looting.getQueueStatus)=='function'then data.corpseQueue=TargetBot.Looting.getQueueStatus()end
  for id in pairs(P.selectedContainerTypes())do
   local c=B.active[id];local carried=live(c)and B.carried(c)or false
   data.destinations[#data.destinations+1]={id=id,window=live(c)and call(c,'getId')or nil,carried=carried,
    count=carried and call(c,'getItemsCount')or nil,capacity=carried and call(c,'getCapacity')or nil}
  end
  for _,c in ipairs(ordered())do data.windows[#data.windows+1]={window=call(c,'getId'),id=call(call(c,'getContainerItem'),'getId'),
   count=call(c,'getItemsCount'),capacity=call(c,'getCapacity'),carried=B.carried(c),title=call(c.window,'getText')}end
  if B.pending then data.pending={id=call(B.pending.item,'getId'),goal=B.pending.goal,
   parent=call(B.pending.parent,'getId'),previous=call(B.pending.previous,'getId'),remaining=B.pending.deadline-clock()}end
  local folder=base..'/_diagnostics'
  if not B.reportReady then g_resources.makeDir(folder);B.reportReady=true end
  g_resources.writeFileContents(folder..'/looting-'..name:gsub('[^%w_-]','_')..'.json',json.encode(data,2))
 end)
end
function B.normalize(cfg)
 if not cfg then return end
 for _,group in ipairs({'categories','overrides'})do
  for key,ref in pairs(cfg[group]or{})do
   if ref.id and(ref.kind=='window'or ref.kind=='path')then cfg[group][key]=B.ref(ref.id)end
  end
 end
 if cfg.main and cfg.main.id and(cfg.main.kind=='window'or cfg.main.kind=='path')then cfg.main=B.ref(cfg.main.id)end
end
function B.restartContainers()
 local ids=P.selectedContainerTypes();if not hasEntries(ids)then return false,'No hay BPs de Looting asignadas'end
 B.sequence=(B.sequence or 0)+1
 B.pending=nil;B.retryAt=nil;B.active={};B.full={};B.expanded={};B.exhaustedAt=nil;B.attempts={};B.attemptedAt={}
 B.resetting={ticket=B.sequence,ids=ids,opened={},at=clock(),deadline=clock()+20000}
 local closing={}
 for _,c in ipairs(ordered())do
  if B.carried(c)and(ids[call(call(c,'getContainerItem'),'getId')]or physical(c)==P.inventoryItem(SlotBack or InventorySlotBack or 3))then closing[#closing+1]=c end
 end
 P.reset()
 for _,c in ipairs(closing)do B.closing[call(c,'getId')]={container=c,untilAt=clock()+3000};g_game.close(c)end
 changed();return true,B.sequence
end
function B.restartState(ticket)
 local job=B.resetting
 if not job or job.ticket~=ticket then return'done'end
 if job.failed then B.resetting=nil;return'timeout'end
 if clock()>=job.deadline and not job.done then B.resetting=nil;return'timeout'end
 if job.done then B.resetting=nil;return'done'end
 return'waiting'
end

local function openingCorpse()
 local loot=TargetBot.Looting
 return loot and loot.isOpeningContainer and loot.isOpeningContainer()
end

local function sortCarried(cfg,readyOnly)
 for _,source in ipairs(ordered())do
  if B.carried(source)then
   local sourceId=call(call(source,'getContainerItem'),'getId')
   for _,item in ipairs(call(source,'getItems')or{})do
    if not call(item,'isContainer')and P.accepts(call(item,'getId'),cfg)then
     local refs=P.destinationRefs(call(item,'getId'),cfg,true)
     local first=refs[1]
     if first and not(first.kind=='bag'and first.id==sourceId)then
      if readyOnly then
       -- Keep the preferred destination even if a lower-priority bag is open.
       local dest=first.kind=='bag'and B.current(first.id)
       if dest then
        local position,count=P.destinationSlot(item,dest)
        if position and P.move(item,source,dest,position,count)then return true end
       end
      else
       local hasBag=false
       for _,ref in ipairs(refs)do if ref.kind=='bag'then hasBag=true;break end end
       if hasBag then
        local dest,position,count=P.destination(item,cfg)
        if B.pending then return true end
        if dest and position then
         local destId=call(call(dest,'getContainerItem'),'getId')
         for _,ref in ipairs(refs)do
          if ref.kind=='bag'then
           if ref.id==sourceId then break end
           if ref.id==destId then
            if P.move(item,source,dest,position,count)then return true end
            break
           end
          end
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

function B.tick()
 B.poll()
 if B.resetting and not B.resetting.done and clock()>=B.resetting.deadline then
  B.resetting.failed=true;B.resetting.done=true;B.pending=nil;B.message='No se pudo reiniciar la BP de loot';changed();return
 end
 if not P.active()then return end
 if HelperPause and HelperPause.isPaused()then return end
 local resetting=B.resetting and not B.resetting.done
 if not resetting and(not TargetBot.isOn or not TargetBot.isOn())then return end
 if not resetting and NPC and type(NPC.isTrading)=='function'and NPC.isTrading()then return end
 if not resetting and P.waiting()then return end
 if B.pending then return end
 local cfg=P.current()
 -- Sort into an open destination before exploring an unrelated missing BP.
 -- A move between open carried bags does not need a new corpse window.
 if not resetting then
  if sortCarried(cfg,true)or openingCorpse()then return end
 end
 local ids=resetting and B.resetting.ids or P.selectedContainerTypes()
 if not hasEntries(ids)then return end
 for id in pairs(ids)do
  local c,state=B.ensure(id)
  if resetting and c then B.resetting.opened[id]=true end
  if state=='waiting'then return end
 end
 if resetting then
  local ready=clock()-B.resetting.at>=600
  for id in pairs(ids)do if not B.resetting.opened[id]then ready=false end end
  if ready then B.resetting.done=true;if type(saveConfig)=='function'then pcall(saveConfig)end end
  return
 end
 sortCarried(cfg,false)
end

function B.afterMove(container)
 if not P.active()or B.pending or not TargetBot.isOn or not TargetBot.isOn()then return end
 if HelperPause and HelperPause.isPaused()then return end
 if NPC and type(NPC.isTrading)=='function'and NPC.isTrading()then return end
 if openingCorpse()then return end
 local id=call(call(container,'getContainerItem'),'getId')
 if id and P.selectedContainerTypes()[id]and B.current(id)==container and not room(container)then B.ensure(id)end
end

local manualOptions=P.options
function P.options()
 local out={{text='Destinos anteriores',ref={kind='legacy'}},{text='Mochila principal',ref={kind='main'}}}
 local ids=P.selectedContainerTypes()
 for _,option in ipairs(manualOptions())do if option.ref.id then ids[option.ref.id]=true end end
 for _,root in ipairs(roots())do ids[call(root.item,'getId')]=true end
 for _,parent in ipairs(ordered())do
  if B.carried(parent)then for _,item in ipairs(call(parent,'getItems')or{})do if call(item,'isContainer')then ids[call(item,'getId')]=true end end end
 end
 local sorted={};for id in pairs(ids)do sorted[#sorted+1]=id end;table.sort(sorted)
 for _,id in ipairs(sorted)do local ref=B.ref(id);out[#out+1]={text=ref.label,ref=ref,container=B.current(id)}end
 return out
end
function P.refForItemId(id)
 local thing=P.validId(id)and g_things.getThingType(id,0)
 if call(thing,'isContainer')~=true or call(thing,'isCorpse')==true then return nil,'Elige el ID de una mochila valida.'end
 return B.ref(id)
end
B.normalize(P.current())
local nextInventoryCheck=0
if type(onContainerOpen)=='function'then onContainerOpen(function()
 B.poll()
 nextInventoryCheck=0
end)end
if type(onContainerUpdateItem)=='function'then onContainerUpdateItem(function(c)
 if c and not c.lootContainer then nextInventoryCheck=0 end
end)end
if type(onContainerClose)=='function'then onContainerClose(function(c)
 local request=B.pending
 if request and request.previous~=c and request.before[call(c,'getId')]==c and matches(c,call(request.item,'getId'))then
  -- Some clients toggle an already-open detached BP instead of returning an
  -- Open packet. Reopen the observed physical item on the following tick.
  B.closing[call(c,'getId')]={container=c,untilAt=clock()+2000}
  B.pending=nil;B.retryAt=clock()+300;B.message='Reabriendo la BP de loot'
 end
 if not live(c)then
  local link=B.links[call(c,'getId')];if link and link.container==c then B.links[call(c,'getId')]=nil end
  for id,current in pairs(B.active)do if current==c then B.active[id]=nil end end
 end
end)end
-- Poll pending moves promptly. Keep the usual idle and title cadences.
local titleRefreshAt=-math.huge
macro(25,function()
 if clock()>=titleRefreshAt then titleRefreshAt=clock()+300;B.refreshTitles()end
 B.report()
 if clock()>=nextInventoryCheck or P.hasPendingMove()or B.pending then
  nextInventoryCheck=clock()+100
  B.tick()
 end
end)
