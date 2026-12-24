---@diagnostic disable: undefined-global
setDefaultTab('Main')
local root=g_ui.getRootWidget()
local previous=root._rinoPushMax
if previous then
  -- The native reload may destroy Helper's forms before this script is loaded.
  -- Retire first: even a legacy dispose/cancel must not write to its dead window.
  previous.active=false
  if type(previous.clearMarkers)=='function'then pcall(previous.clearMarkers)end
  if root._rinoPushMax==previous then root._rinoPushMax=nil end
  if previous.engine and type(previous.engine.cancel)=='function' then pcall(previous.engine.cancel,'Recarga del bot') end
  if previous.observer and type(previous.observer.setOff)=='function' then pcall(previous.observer.setOff,previous.observer) end
  if type(previous.dispose)=='function' then pcall(previous.dispose) end
  if previous.window then pcall(function()
    if not previous.window:isDestroyed() then previous.window:destroy() end
  end)end
end
dofile('/vBot/pushmax_engine.lua')
-- A reload in the middle of a push still owes the player's chase mode back,
-- and keeps the runes just used (their exhaust is still running on the server).
local owner={active=true,wakePending=false,chaseBefore=previous and previous.chaseBefore or nil,
  chaseSet=previous and previous.chaseSet or nil,runeLog=previous and previous.runeLog or nil,
  nativeUntil=previous and previous.nativeUntil or nil}
root._rinoPushMax=owner
local function valid() return owner.active and root._rinoPushMax==owner end
local function time() return tonumber(now) or 0 end
local function consoleLog(level,message,detail)
  if RinoConsole and RinoConsole.valid()then RinoConsole.log(level,'Push Max',message,detail)end
end
local function equal(a,b) return a and b and a.x==b.x and a.y==b.y and a.z==b.z end
local function distance(a,b)
  if not a or not b or a.z~=b.z then return 999 end
  return math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))
end
local DEFAULT_DESTROY_FIELD_IDS='2118,2119,2120,118,105,2121,2122,2123,2124,2125,2126,2131,2132,2133,2134,2135'
storage.pushmax=storage.pushmax or {}
local config=storage.pushmax
if config.destroyFieldRuneId==nil and config.destroyRuneId~=nil then config.destroyFieldRuneId=config.destroyRuneId end
-- Preserve the player's hotkey, retry delay and old fields; migrate only known defaults.
local defaults={enabled=true,pushDelay=190,pushMaxKey='PageUp',pushMaxRuneId=3188,disintegrateRuneId=3197,
  destroyFieldRuneId=3148,finalMwallRuneId=3180,mwallBlockId=2128,destroyFieldIds=DEFAULT_DESTROY_FIELD_IDS,blockHealItems=true}
for k,v in pairs(defaults) do if config[k]==nil then config[k]=v end end
for _,old in ipairs({'2118,105,2122','2118,118,105,2122,2123,2124,2125',
  '2118,118,105,2121,2122,2123,2124,2125,2126,2131,2132,2133,2134,2135'}) do
  if config.destroyFieldIds==old then config.destroyFieldIds=DEFAULT_DESTROY_FIELD_IDS end
end
config.engineVersion=3
local ui=setupUI([[
Panel
  height: 19
  HelperThemePower
    id: title
    anchors.top: parent.top
    anchors.left: parent.left
    width: 130
    text: Push Max
  HelperThemeButton
    id: push
    anchors.top: prev.top
    anchors.left: prev.right
    anchors.right: parent.right
    margin-left: 3
    height: 17
    text: Setup
]])
ui:setId('pushmax')
local pushWindow=UI.createWindow('PushMaxWindow',root)
owner.window=pushWindow
pushWindow:hide()
local function tooltip(widget,text) if widget and widget.setTooltip then widget:setTooltip(text) end end
tooltip(ui.title,'Activa Push Max.\nSelecciona al jugador y marca el destino.\nEscape cancela el intento y conserva al jugador.')
tooltip(ui.push,'Configura las runas y la tecla\nde Push Max.')
tooltip(pushWindow.delayText,'Estado del intento actual.\nEl intervalo solo regula reintentos\nsin confirmacion.')
tooltip(pushWindow.delay,'Espera minima entre reintentos.\nUn movimiento confirmado permite\ncontinuar de inmediato.')
tooltip(pushWindow.runeId,'Fire Field: antipush desde distancia.\nPegado al objetivo usa Disintegrate.\nHuida PvP nunca usa esta runa.')
tooltip(pushWindow.disintegrateRuneId,'Disintegrate: antipush bajo el jugador.\nLos objetos delante solo se limpian si bloquean el paso.\nEncadena el empuje sin esperar las monedas repuestas.')
tooltip(pushWindow.destroyRuneId,'Destroy Field: limpia fields a su alcance.\nReconoce etapas y flags del cliente.')
tooltip(pushWindow.mwallId,'Objeto de Magic Wall que bloquea el paso.')
tooltip(pushWindow.finalMwallRuneId,'Magic Wall final.\nElige una casilla libre junto al objetivo\ny comprueba que la wall aparezca.')
tooltip(pushWindow.destroyFieldIds,'IDs de fields separados por comas.\nLas tres etapas del fuego\nse reconocen juntas.')
tooltip(pushWindow.hotkey,'Selecciona al jugador y apunta al destino.\nCtrl + esta tecla: los MCs empujan y colocan la MW final.\nEscape cancela la maniobra.')
pushWindow.label3:setText('Fire Field')
pushWindow.disintegrateLabel:setText('Disint.')
pushWindow.label2:setText('MW obj.')
pushWindow.label4:setText('MW final')
pushWindow.label5:setText('IDs de fields')
pushWindow.label1:setText('Tecla de Push Max')
pushWindow.closeButton.onClick=function()pushWindow:hide()end

-- UI bindings are kept independent of the native engine for borrowed PvP forms.
local function bindControls(pushWindow,config,onEdit)
  if pushWindow.delay.setRange then pushWindow.delay:setRange(10,2000) end
  if pushWindow.delay.setStep then pushWindow.delay:setStep(10) end
  local updateDelayText=function()pushWindow.delayText:setText('Reintento: '..config.pushDelay..' ms')end
  updateDelayText()
  pushWindow.delay.onValueChange=function(_,value)config.pushDelay=value;if onEdit then onEdit()end;updateDelayText()end
  pushWindow.delay:setValue(config.pushDelay)
  pushWindow.runeId.onItemChange=function(widget)config.pushMaxRuneId=HelperClientCompat.itemIdFromWidget(widget);if onEdit then onEdit()end end
  HelperClientCompat.setItemIdForDisplay(pushWindow.runeId,config.pushMaxRuneId)
  pushWindow.disintegrateRuneId.onItemChange=function(widget)config.disintegrateRuneId=HelperClientCompat.itemIdFromWidget(widget);if onEdit then onEdit()end end
  HelperClientCompat.setItemIdForDisplay(pushWindow.disintegrateRuneId,config.disintegrateRuneId)
  pushWindow.destroyRuneId.onItemChange=function(widget)config.destroyFieldRuneId=HelperClientCompat.itemIdFromWidget(widget);if onEdit then onEdit()end end
  HelperClientCompat.setItemIdForDisplay(pushWindow.destroyRuneId,config.destroyFieldRuneId)
  pushWindow.mwallId.onItemChange=function(widget)config.mwallBlockId=HelperClientCompat.itemIdFromWidget(widget);if onEdit then onEdit()end end
  HelperClientCompat.setItemIdForDisplay(pushWindow.mwallId,config.mwallBlockId)
  pushWindow.finalMwallRuneId.onItemChange=function(widget)config.finalMwallRuneId=HelperClientCompat.itemIdFromWidget(widget);if onEdit then onEdit()end end
  HelperClientCompat.setItemIdForDisplay(pushWindow.finalMwallRuneId,config.finalMwallRuneId)
  pushWindow.destroyFieldIds.onTextChange=function(_,text)config.destroyFieldIds=text;if onEdit then onEdit()end end
  pushWindow.destroyFieldIds:setText(config.destroyFieldIds)
  pushWindow.hotkey.onTextChange=function(_,text)config.pushMaxKey=text;if onEdit then onEdit()end end
  pushWindow.hotkey:setText(config.pushMaxKey)
  if pushWindow.blockHeal then
    pushWindow.blockHeal.onCheckChange=function(_,checked)config.blockHealItems=checked==true;if onEdit then onEdit()end end
    pushWindow.blockHeal:setChecked(config.blockHealItems~=false)
    tooltip(pushWindow.blockHeal,'Mientras Push Max empuja, el bot no usa pociones/items de curacion'..string.char(10)..'(vida o mana): usar un item retrasa el push.'..string.char(10)..'Los hechizos de curacion no se pausan.')
  end
  -- The key is picked by pressing it, not typed.
  if KeyCapture then KeyCapture.bind(pushWindow.hotkey) end
end
bindControls(pushWindow,config,function()
  if owner.engine and owner.engine.job then owner.engine.cancel('Configuracion modificada')end
end)

local fields,fieldSource={},nil
local function fieldIds()
  local text=tostring(config.destroyFieldIds or '')
  if text~=fieldSource then
    fields={};fieldSource=text
    for id in DEFAULT_DESTROY_FIELD_IDS:gmatch('%d+') do fields[tonumber(id)]=true end
    for id in text:gmatch('%d+') do fields[tonumber(id)]=true end
    if fields[2118] or fields[2119] or fields[2120] then fields[2118]=true;fields[2119]=true;fields[2120]=true end
  end
  return fields
end
local function isPushWall(id)
  return id>=2127 and id<=2130 or id>=58242 and id<=58250 or id==tonumber(config.mwallBlockId)
end
local function isField(item)
  if isPushWall(item:getId()) then return false end
  if fieldIds()[item:getId()] then return true end
  local ok,value=pcall(function()return item.isMagicField and item:isMagicField()end)
  return ok and value==true
end
local function creature(id)
  if not id then return nil end
  if g_map.getCreatureById then
    local value=g_map.getCreatureById(id)
    if value then return value end
  end
  if getSpectators then
    for _,who in ipairs(getSpectators() or {}) do if who:getId()==id then return who end end
  end
end
local function playerTarget(who)
  if not who then return nil,'no-selection' end
  local ok,reason=pcall(function()
    if not who:isPlayer() then return 'not-player' end
    if not player or who:getId()==player:getId() then return 'self' end
    local p,own=who:getPosition(),player:getPosition()
    if not p or not own then return 'not-visible' end
    if p.z~=own.z then return 'other-floor' end
    if who.isDead and who:isDead() or who.getHealthPercent and who:getHealthPercent()<=0 then return 'dead' end
  end)
  if not ok then return nil,'invalid-creature' end
  if reason then return nil,reason end
  return who
end
local function clearSelection()
  owner.selection=nil;owner.selectionCleared=true
end
local function remember(who,source)
  if not who then return nil,'no-selection' end
  local ok,id,name=pcall(function()
    if not who:isPlayer()then return nil,'not-player' end
    if not player or who:getId()==player:getId()then return nil,'self' end
    return who:getId(),type(who.getName)=='function'and who:getName()or nil
  end)
  if not ok then return nil,'invalid-creature' end
  if not id then return nil,name end
  -- Position visibility and attack cancellation are not identity changes.
  if not owner.selection or owner.selection.id~=id or owner.selection.name~=name then
    owner.selection={id=id,name=type(name)=='string'and name:sub(1,100)or nil,at=time(),source=source}
  end
  owner.selectionCleared=false
  return who
end
local function liveTarget()
  local function read(fn)
    if type(fn)~='function' then return nil end
    local ok,who=pcall(fn);if ok then return who end
  end
  local who=read(g_game.getAttackingCreature)
  if who then return who,'native' end
  who=read(target);if who then return who,'target' end
  who=read(getTarget);if who then return who,'getTarget' end
end
local function resolvePlayer()
  owner.blockingTarget=nil
  local who,source=liveTarget()
  if who then
    local selected,reason=remember(who,source)
    if selected then
      local visible,why=playerTarget(selected)
      return visible,source,why
    end
    local ok,id=pcall(function()return who:getId()end)
    owner.blockingTarget=ok and id or nil
    return nil,source,reason
  end
  if owner.selection then
    local selected,reason=playerTarget(creature(owner.selection.id))
    if selected and owner.selection.name and type(selected.getName)=='function'
      and selected:getName()~=owner.selection.name then return nil,'remembered','identity-changed' end
    if selected then return selected,'remembered' end
    return nil,'remembered',reason
  end
  return nil,'none','no-selection'
end
-- R155: the remembered player is away (on another floor or out of view): its selection, so a
-- destination can be chosen before it comes back. Nil when it is here, dead or unknown.
local function awaySelection()
  local s=owner.selection
  if not s or not s.id then return nil end
  local visible,why=playerTarget(creature(s.id))
  if visible then return nil end
  if why=='other-floor' or why=='not-visible' or why=='no-selection' then return s end
end
local function attacked()
  local who=resolvePlayer()
  return who and who:getId() or owner.blockingTarget
end
-- The client's own attack target, without the remembered selection: the server
-- chases only what we really attack.
local function nativeAttackId()
  if type(g_game.getAttackingCreature)~='function' then return nil end
  local ok,who=pcall(g_game.getAttackingCreature)
  if not ok or not who then return nil end
  local okId,id=pcall(function()return who:getId()end)
  return okId and id or nil
end
-- R154: another player is attacked instead of the push target. A monster (TargetBot while
-- the target is upstairs) or no attack at all does not count.
local function otherPlayerAttacked(id)
  if type(g_game.getAttackingCreature)~='function' then return false end
  local ok,who=pcall(g_game.getAttackingCreature)
  if not ok or not who then return false end
  local okOther,other=pcall(function()
    return who:isPlayer() and who:getId()~=id and not(player and who:getId()==player:getId())
  end)
  return okOther and other==true
end
-- The target's current step as seen on screen: walking, ms left and its duration.
local function targetStep(id)
  local who=creature(id)
  if not who then return nil end
  local ok,walking=pcall(function()return who:isWalking()end)
  if not ok or not walking then return {walking=false} end
  local left,duration
  if type(who.getStepTicksLeft)=='function' then
    local okLeft,value=pcall(who.getStepTicksLeft,who);if okLeft then left=tonumber(value)end
  end
  if type(who.getStepDuration)=='function' then
    local okDuration,value=pcall(who.getStepDuration,who,false);if okDuration then duration=tonumber(value)end
  end
  return {walking=true,left=left,duration=duration}
end
-- Client protocol version (860 for 8.60); nil when the client does not say.
local function clientVersion()
  for _,name in ipairs({'getClientVersion','getProtocolVersion'})do
    local fn=g_game[name]
    if type(fn)=='function'then
      local ok,value=pcall(fn);value=ok and tonumber(value)or nil
      if value and value>0 then return value end
    end
  end
end
-- Your own straight step in ms: the server walks it before a push from 2 SQM.
local function ownStep()
  if not player or type(player.getStepDuration)~='function' then return nil end
  local ok,value=pcall(player.getStepDuration,player,true)
  return ok and tonumber(value) or nil
end
local function nativeTile(p,targetId)
  local tile=g_map.getTile(p)
  local ground=tile and tile:getGround()
  if not ground then return nil end
  local movement=TargetBot and TargetBot.Movement
  local safe=movement and movement.floorSafe and movement.floorSafe(p,tile)
  if safe==nil then
    local color=tonumber(g_map.getMinimapColor and g_map.getMinimapColor(p)) or 0
    safe=not (color>=210 and color<=213) and not (tile.hasElevation and tile:hasElevation(3))
  end
  -- Ignore creature occupancy in terrain classification. The selected player
  -- blocks isWalkable(false) outside PZ; actors are validated separately below.
  local out={safe=safe,walkable=tile:isWalkable(true)==true,trash=0,hard=false,other=false,selected=false,
    shootable=not tile.canShoot or tile:canShoot()~=false}
  local ownId=player and player:getId()
  local selectedId=targetId or owner.selection and owner.selection.id
  for _,who in ipairs(tile:getCreatures() or {}) do
    local id=who:getId()
    if id~=ownId and id~=selectedId then out.other=true end
    if id==selectedId then out.selected=true end
  end
  local ids=fieldIds()
  for _,item in ipairs(tile:getItems() or {}) do
    local id=item:getId()
    if isPushWall(id) then
      -- Same MythicOT color/retro family already used by the existing wall timers.
      out.hard=true;out.wall=true
    elseif isField(item) then
      out.field=id
      if id==2118 or id==2119 or id==2120 then out.fire=true end
    elseif item~=ground and not (item.isGround and item:isGround()) and not (item.isGroundBorder and item:isGroundBorder())
      and type(item.isNotMoveable)=='function' and not item:isNotMoveable() then
      out.trash=out.trash+1
    elseif type(item.isBlocking)=='function' and item:isBlocking() then out.hard=true end
  end
  if not out.walkable and not out.field and out.trash==0 then out.hard=true end
  -- Some clients report a tile with a fire/energy/poison field as not walkable; nothing solid
  -- is on it, so you can step there (Codex review: otherwise walkOverFields had no effect).
  if not out.walkable and out.field and not out.hard and not out.wall then out.walkable=true end
  return out
end
local directions={{0,-1},{1,0},{0,1},{-1,0},{1,-1},{1,1},{-1,1},{-1,-1}}
local function ownStepKey(from,to)
  return from.x..':'..from.y..':'..from.z..'>'..to.x..':'..to.y..':'..to.z
end
local function walkAvoided(from,to)
  local untilAt=owner.walkAvoid and owner.walkAvoid[ownStepKey(from,to)]
  return untilAt and untilAt>time()
end
local function walkFailed(from,to,reason)
  owner.walkPlan=nil;owner.walkRecoverySignature=nil
  local n=time();local entries={}
  owner.walkAvoid=owner.walkAvoid or {}
  for edge,untilAt in pairs(owner.walkAvoid)do
    if untilAt<=n then owner.walkAvoid[edge]=nil else entries[#entries+1]={edge=edge,untilAt=untilAt}end
  end
  if #entries>=16 then
    table.sort(entries,function(a,b)return a.untilAt<b.untilAt end)
    owner.walkAvoid[entries[1].edge]=nil
  end
  -- A refused step is temporary and directional, not proof that the tile or
  -- marked push destination is blocked. Keep this cache bounded to the session.
  owner.walkAvoid[ownStepKey(from,to)]=n+1500
end
-- Your own steps may cross fire/energy/poison fields to reach the push (the user's choice: being
-- stuck behind fields is worse than the burn). config.walkOverFields=false avoids them again.
-- Optional steps (step back 1 SQM, step out of a corner) still never stand on a field.
local function fieldStepOk(t)
  return t~=nil and(not t.field or config.walkOverFields~=false)
end
local function freeOwnTile(p)
  local t=nativeTile(p)
  return t and t.safe and t.walkable and not t.hard and not t.other and not t.selected and fieldStepOk(t)
end
-- readystep:begin
-- R158: where the server's walk before a push from distance leaves you: the square next to
-- the target on your side of it (TFS: shortest path, straight steps first).
local function landingOf(p,target)
  return {x=target.x+math.max(-1,math.min(1,p.x-target.x)),y=target.y+math.max(-1,math.min(1,p.y-target.y)),z=target.z}
end
-- A square 2 SQM from the target from which that walk is a single step (not the corner, R157)
-- and does not end on the destination (R158).
local function readySpot(p,target,dest)
  if p.z~=target.z or distance(p,target)~=2 or math.abs(p.x-target.x)==2 and math.abs(p.y-target.y)==2 then return false end
  local l=landingOf(p,target)
  if dest and equal(l,dest) then return false end
  local t=nativeTile(l)
  return t~=nil and t.walkable==true and not t.hard and not t.other
end
-- From 2 SQM away but not ready (the corner, or in line behind the destination), one straight
-- step to a square that is.
local function readyStep(target,dest)
  local own=player and player:getPosition()
  local movement=TargetBot and TargetBot.Movement
  if not own or not target or own.z~=target.z or distance(own,target)~=2 or readySpot(own,target,dest) then return end
  if not movement or not movement.pathSafe then return end
  for i=1,4 do
    local offset=directions[i]
    local to={x=own.x+offset[1],y=own.y+offset[2],z=own.z}
    local t=not equal(to,dest) and readySpot(to,target,dest) and nativeTile(to)
    if t and t.safe and t.walkable and not t.hard and not t.other and not t.selected and not t.field and not t.wall
      and not walkAvoided(own,to) and movement.pathSafe(own,{i-1})then
      return i-1,to
    end
  end
end
-- readystep:end
local function recoverWalk(own,target,excluded,range,choices,movement)
  local neighbors={}
  for i,offset in ipairs(directions)do
    local to={x=own.x+offset[1],y=own.y+offset[2],z=own.z}
    if not equal(to,target)and not equal(to,excluded)and not walkAvoided(own,to)
      and freeOwnTile(to)and movement.pathSafe(own,{i-1})then
      neighbors[#neighbors+1]={to=to,direction=i-1,cost=distance(to,target)+(i>4 and 0.1 or 0)}
    end
  end
  table.sort(neighbors,function(a,b)return a.cost<b.cost end)
  local total=#neighbors*#choices
  if total==0 then return end
  local signature=ownStepKey(own,target)..'/'..excluded.x..':'..excluded.y..'/'..range
  if owner.walkRecoverySignature~=signature then owner.walkRecoverySignature=signature;owner.walkRecoveryIndex=1 end
  -- Try alternate FIRST steps explicitly: changing the end square alone can
  -- return the same rejected first step from every shortest-path query.
  for _=1,math.min(2,total)do
    local index=((owner.walkRecoveryIndex or 1)-1)%total
    owner.walkRecoveryIndex=index+2
    local neighbor=neighbors[index%#neighbors+1]
    local choice=choices[math.floor(index/#neighbors)+1]
    local tail=equal(neighbor.to,choice.pos)and{}or movement.findPath(neighbor.to,choice.pos,11,{precision=0})
    if tail then
      local path={neighbor.direction};for _,dir in ipairs(tail)do path[#path+1]=dir end
      local steps={};local from=own;local valid=#path<=12
      for _,dir in ipairs(path)do
        local to=movement.destination(from,dir)
        if not to or equal(to,own)or equal(to,target)or equal(to,excluded)or walkAvoided(from,to)or not freeOwnTile(to)then valid=false;break end
        steps[#steps+1]={from=from,to=to,direction=dir};from=to
      end
      if valid and distance(from,target)<=range and movement.pathSafe(own,path)then
        owner.walkPlan={target={x=target.x,y=target.y,z=target.z},excluded={x=excluded.x,y=excluded.y,z=excluded.z},range=range,steps=steps}
        return steps[1].direction,steps[1].to
      end
    end
  end
end
local function walkStep(target,excluded,range)
  local movement=TargetBot and TargetBot.Movement
  local own=player:getPosition()
  if not movement or not movement.findPath then return nil end
  range=math.max(1,math.min(5,tonumber(range)or 1))
  local plan=owner.walkPlan
  if plan and equal(plan.target,target)and equal(plan.excluded,excluded)and plan.range==range then
    while plan.steps[1]and equal(own,plan.steps[1].to)do table.remove(plan.steps,1)end
    local step=plan.steps[1]
    local t=step and nativeTile(step.to)
    if step and equal(own,step.from)and not walkAvoided(own,step.to)and t and t.safe and t.walkable and not t.hard and not t.other and not t.selected and fieldStepOk(t)
      and movement.pathSafe(own,{step.direction})then return step.direction,step.to end
  end
  owner.walkPlan=nil
  local choices={}
  for radius=1,range do
    -- R160: at 2+ SQM a square one off the line (2 and 1 SQM away) is as good as the line: the
    -- server walks you radius-1 straight steps before the push. From a corner (2 and 2) it walks
    -- one step more (a little cheaper than one of yours, which waits for the server). Your own
    -- walk (findPath) is straight steps, so it costs dx+dy. User's log: 147,58 > 147,59 > 148,59,
    -- the corner of a target on 150,57, instead of one step to 148,58.
    local spots={}
    for i=1,8 do spots[i]={directions[i][1]*radius,directions[i][2]*radius} end
    if radius>=2 then
      for _,s in ipairs({{radius,1},{radius,-1},{-radius,1},{-radius,-1},{1,radius},{-1,radius},{1,-radius},{-1,-radius}})do
        spots[#spots+1]=s
      end
    end
    for _,s in ipairs(spots)do
      local p={x=target.x+s[1],y=target.y+s[2],z=target.z}
      -- R158: never a square in line behind the destination: the server's walk before the
      -- push would end on the destination. Straight first steps win ties (a diagonal is 3x).
      if not equal(p,excluded) and not(radius>=2 and equal(landingOf(p,target),excluded)) then
        local t=nativeTile(p)
        if t and t.safe and t.walkable and not t.hard and not t.other and not t.selected and fieldStepOk(t) then
          local extra=math.max(0,math.min(math.abs(s[1]),math.abs(s[2]))-1)
          -- A square with a field is used only when no clean one is about as close.
          choices[#choices+1]={pos=p,cost=math.abs(own.x-p.x)+math.abs(own.y-p.y)+extra*0.9
            +distance(p,excluded)*0.1+((p.x~=own.x and p.y~=own.y)and 0.01 or 0)+(t.field and 2.5 or 0)}
        end
      end
    end
  end
  table.sort(choices,function(a,b)return a.cost<b.cost end)
  for _,offset in ipairs(directions)do
    local to={x=own.x+offset[1],y=own.y+offset[2],z=own.z}
    if walkAvoided(own,to)then return recoverWalk(own,target,excluded,range,choices,movement)end
  end
  local signature=target.x..':'..target.y..':'..excluded.x..':'..excluded.y..':'..own.x..':'..own.y
  if owner.walkSignature~=signature then owner.walkSignature=signature;owner.walkIndex=1 end
  -- Rotate over candidates: two bounded searches per cycle must not starve a reachable third side.
  local best
  for _=1,math.min(2,#choices) do
    local index=((owner.walkIndex or 1)-1)%#choices+1
    owner.walkIndex=index+1
    local choice=choices[index]
    local path=movement.findPath(own,choice.pos,12,{precision=0})
    if path and #path>0 and movement.pathSafe(own,path) then
      if not best or #path< #best then best=path end
    end
  end
  if best then
    local steps={};local from={x=own.x,y=own.y,z=own.z}
    for _,direction in ipairs(best)do
      local to=movement.destination(from,direction)
      if not to or equal(to,excluded)or equal(to,target)then return nil end
      steps[#steps+1]={from=from,to=to,direction=direction};from=to
    end
    owner.walkPlan={target={x=target.x,y=target.y,z=target.z},excluded={x=excluded.x,y=excluded.y,z=excluded.z},range=range,steps=steps}
    return steps[1].direction,steps[1].to
  end
end
local function retreatStep(target,excluded)
  local own=player and player:getPosition()
  local movement=TargetBot and TargetBot.Movement
  if not own or distance(own,target)~=1 or not movement or not movement.pathSafe then return end
  local best
  for i,offset in ipairs(directions)do
    local to={x=own.x+offset[1],y=own.y+offset[2],z=own.z}
    -- R153: straight steps only; a diagonal one costs three steps of time on TFS.
    local t=(i<=4 or config.retreatDiagonal==true)and nativeTile(to)
    -- Loose items on the floor do not stop the step back (R152); blocking ones make the tile unwalkable.
    -- R158: not in line behind the destination (the server would walk you back onto it).
    if distance(to,target)==2 and not equal(to,excluded)and not equal(landingOf(to,target),excluded)and t and t.safe and t.walkable and not t.hard
      and not t.other and not t.selected and not t.field and not t.wall and(t.trash==0 or config.retreatAlways~=false)
      and movement.pathSafe(own,{i-1})then
      local score=(i<=4 and 100 or 0)+offset[1]*(own.x-target.x)+offset[2]*(own.y-target.y)
      if not best or score>best.score then best={direction=i-1,to=to,score=score}end
    end
  end
  if best then return best.direction,best.to end
end
local tick,refreshMarkers,wake,armItemWake
-- Session-only, cooperative item turns. Never disable HealBot or intercept
-- the client's global item functions. Spells do not enter this coordinator.
local ITEM_TURN_AFTER=300
local ITEM_TURN_LENGTH=150
local itemTurn={reservedUntil=0,foreignUntil=0,serial=0,stats={deferred=0,requests=0,urgent=0,earlyConfirmed=0}}
local function itemSpacing()
  local ping=g_game.getPing and tonumber(g_game.getPing())or 0
  return math.max(140,math.min(300,(ping or 0)*2+40))
end
local function confirmedItemSpacing()
  local ping=g_game.getPing and tonumber(g_game.getPing())or 0
  return math.max(80,math.min(180,(ping or 0)+20))
end
local function fleeJob()
  local f=CaveBot and CaveBot.Flee
  return f and f.getItemJob and f.getItemJob()or nil
end
local function syncItemTurn()
  local n=time()
  if itemTurn.checkedAt and n<itemTurn.checkedAt then
    itemTurn.reservedUntil=0;itemTurn.foreignUntil=0;itemTurn.waitSince=nil
    itemTurn.dangerUntil=nil;itemTurn.healthAt=nil;itemTurn.health=nil
    itemTurn.healthPeak=nil;itemTurn.healthWindowAt=nil;owner.healUntil=0
    itemTurn.proof=nil;itemTurn.earlyProtection=nil
    itemTurn.demandAt=nil;itemTurn.yieldUntil=nil;itemTurn.granted=nil;itemTurn.emitters=nil;itemTurn.selectedSource=nil
  end
  itemTurn.checkedAt=n
  local job=fleeJob()or owner.engine and owner.engine.job
  local number=job and job.number
  if itemTurn.job~=number then
    itemTurn.job=number;itemTurn.waitSince=nil;itemTurn.reservedUntil=0;itemTurn.proof=nil;itemTurn.earlyProtection=nil
    itemTurn.demandAt=nil;itemTurn.yieldUntil=nil;itemTurn.granted=nil;itemTurn.emitters=nil;itemTurn.selectedSource=nil
  end
  return n,job
end
local function readPercent(method,fallback)
  local ok,value=pcall(function()
    if player and type(player[method])=='function'then return player[method](player)end
    if type(fallback)=='function'then return fallback()end
  end)
  value=ok and tonumber(value)or nil
  if value and value>=0 and value<=100 then return value end
end
local function sampleHealth(value)
  local n=syncItemTurn();value=tonumber(value)
  if not value or value<0 or value>100 then return end
  if not itemTurn.healthWindowAt or n-itemTurn.healthWindowAt>500 then
    itemTurn.healthWindowAt=n;itemTurn.healthPeak=value
  end
  itemTurn.healthPeak=math.max(itemTurn.healthPeak or value,value)
  local recentDrop=itemTurn.health and itemTurn.healthAt and n-itemTurn.healthAt<=500 and itemTurn.health-value or 0
  if math.max(recentDrop,itemTurn.healthPeak-value)>=10 and value<=85 then
    itemTurn.dangerUntil=n+600
  end
  itemTurn.health=value;itemTurn.healthAt=n
end
local function healingUrgent()
  local hp=readPercent('getHealthPercent',hppercent)
  sampleHealth(hp)
  local mp=readPercent('getManaPercent',manapercent)
  -- Unreadable health fails open for healing. Low mana also protects the
  -- resource used by healing spells/mana shield, regardless of item ID.
  if not hp then return true,'Vida no disponible',hp,mp end
  if hp<=60 then return true,'Vida <=60%',hp,mp end
  if mp and mp<=20 then return true,'Mana <=20%',hp,mp end
  if (itemTurn.dangerUntil or 0)>time()then return true,'Caida rapida de vida',hp,mp end
  return false,'Rutinario',hp,mp
end
local movementKeys={'Up','Right','Down','Left','Numpad8','Numpad9','Numpad6','Numpad3','Numpad2','Numpad1','Numpad4','Numpad7'}
local wsadKeys={'W','D','S','A','E','Q','C','Z'}
local function typingFocus()
  local widget=root
  for _=1,16 do
    if not widget then break end
    local ok,class,nextWidget=pcall(function()
      return widget.getClassName and widget:getClassName()or '',widget.getFocusedChild and widget:getFocusedChild()or nil
    end)
    if not ok then return false end
    if tostring(class):lower():find('textedit',1,true)then return true end
    widget=nextWidget
  end
  return false
end
local function manualPushMovement()
  local n=time()
  if owner.manualCheckedAt and n<owner.manualCheckedAt then owner.manualUntil=0 end
  owner.manualCheckedAt=n
  local movement=TargetBot and TargetBot.Movement
  -- Broad lastManualWalk/keyboard caches can also be refreshed by spell
  -- shortcuts or text entry. Only actual movement input owns a push pause.
  if movement and type(movement.isPointerManual)=='function'then
    local ok,manual=pcall(movement.isPointerManual,n)
    if ok and manual then return true end
  elseif player and type(player.isAutoWalking)=='function'then
    local ok,manual=pcall(player.isAutoWalking,player)
    if ok and manual then return true end
  end
  local kb=g_keyboard
  if not kb or type(kb.isKeyPressed)~='function'then
    return movement and movement.isManual and movement.isManual(n,true)or false
  end
  local modified=false
  for _,method in ipairs({'isCtrlPressed','isAltPressed','isShiftPressed'})do
    if type(kb[method])=='function'then
      local ok,pressed=pcall(kb[method]);if ok and pressed then modified=true;break end
    end
  end
  local function held(keys)
    for _,key in ipairs(keys)do
      local ok,pressed=pcall(kb.isKeyPressed,key)
      if ok and pressed==true then return true end
    end
    return false
  end
  if not modified and not typingFocus()then
    local walking=modules and modules.game_walking
    local letters=walking and walking.wsadWalking==true
    local console=modules and modules.game_console
    if letters and console and type(console.isChatEnabled)=='function'then
      local ok,chat=pcall(console.isChatEnabled);if ok and chat then letters=false end
    end
    if held(movementKeys)or letters and held(wsadKeys)then owner.manualUntil=n+250 end
  end
  return n<(owner.manualUntil or 0)
end
local function coordinatingItems()
  if not valid()then return false end
  local fleeing=fleeJob()
  if not fleeing and(not config.enabled or not owner.engine or not owner.engine.job)then return false end
  if not fleeing and owner.engine.isParked and owner.engine.isParked()then return false end
  if not fleeing and CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat()then return false end
  if HelperPause and HelperPause.isPaused()then return false end
  return not manualPushMovement()
end
-- User choice: while a push job runs, self-heal items (health/mana potions) wait, because every
-- item use delays the push. Heal spells are not touched. Released as soon as the job ends.
local function blockingHealItems()
  if config.blockHealItems==false or not valid() or not config.enabled then return false end
  local job=owner.engine and owner.engine.job
  if not job then return false end
  -- Waiting for the target to come back (stairs): nothing to protect, heal freely.
  if owner.engine.isParked and owner.engine.isParked()then return false end
  -- Safety valve: a push that has confirmed nothing for 3 s is stuck, so healing is allowed again.
  if time()-(job.lastObservedAt or job.started or time())>3000 then return false end
  if HelperPause and HelperPause.isPaused()then return false end
  if CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat()then return false end
  return not manualPushMovement()
end
local function syncHealPause()
  local active=blockingHealItems()
  if type(vBot)~='table'then return active end
  if active then
    local wanted=time()+300
    if (vBot.pauseHealItemsUntil or 0)<wanted then vBot.pauseHealItemsUntil=wanted;owner.healPauseValue=wanted end
    local job=owner.engine.job
    if owner.healPauseLogged~=job.number then
      owner.healPauseLogged=job.number
      local hp=readPercent('getHealthPercent',hppercent);local mp=readPercent('getManaPercent',manapercent)
      consoleLog('info','Push Max','Pociones/items de curacion en pausa mientras empuja | HP='..tostring(hp)..'% MP='..tostring(mp)..'%')
    end
  elseif owner.healPauseValue then
    if vBot.pauseHealItemsUntil==owner.healPauseValue then vBot.pauseHealItemsUntil=0 end
    owner.healPauseValue=nil
  end
  return active
end
local function observeItemConsumption()
  local n,job=syncItemTurn();local proof=itemTurn.proof
  local protection=itemTurn.earlyProtection
  if protection then
    if not job or protection.serial~=itemTurn.serial or n>=protection.untilAt then itemTurn.earlyProtection=nil
    elseif healingUrgent()then
      itemTurn.foreignUntil=math.max(itemTurn.foreignUntil,protection.untilAt);itemTurn.earlyProtection=nil
    end
  end
  if not proof then return end
  if not job or job.number~=proof.job or proof.serial~=itemTurn.serial or n>=itemTurn.foreignUntil
    or healingUrgent()then itemTurn.proof=nil;return end
  local counter=vBot and vBot.ItemCounter
  local ok,used=pcall(function()return counter and counter.getUsed and counter.getUsed(proof.id)end)
  used=ok and tonumber(used)or nil
  -- A request, visible-stack change or newly discovered inventory count is
  -- insufficient: only the existing consumption counter can open this slot.
  if used and used%1==0 and used>proof.used then
    local untilAt=math.max(n,proof.notBefore)
    local saved=math.max(0,itemTurn.foreignUntil-untilAt)
    itemTurn.earlyProtection={serial=proof.serial,untilAt=itemTurn.foreignUntil}
    itemTurn.foreignUntil=math.min(itemTurn.foreignUntil,untilAt)
    itemTurn.stats.earlyConfirmed=itemTurn.stats.earlyConfirmed+1
    itemTurn.lastSavedMs=saved;itemTurn.proof=nil
  end
end
local function conflictingItemPending()
  local f=CaveBot and CaveBot.Flee
  if fleeJob()then return f.itemPending and f.itemPending()or nil end
  local e=owner.engine
  local pending=e and e.pending
  if pending and pending.action~='walk'then return pending.action end
  -- A rune ahead still unconfirmed: an item now would wait in the server's queue and
  -- either be replaced by the next push or replace it.
  local side=e and e.side
  return side and side.action or nil
end
local function cleanupFollowup(action,n)
  if action~='push'then return false end
  local e=owner.engine;local job=e and e.job;local r=e and e.attempts[#e.attempts]
  local who=job and creature(job.id)
  local target=who and who:getPosition()
  return job and r and r.job==job.number and r.target==job.id and equal(r.from,target)
    and(r.action=='fire'or r.action=='disintegrate'or r.action=='destroy')
    and(r.result=='observed'or r.result=='paired move probe'or r.result=='paired fire move probe')
    and r.observedAt and n>=r.observedAt and n-r.observedAt<=100
    and(equal(r.to,target)or job.route and equal(r.to,job.route[1]))
end
local function nextEmitter(n)
  local selected
  for source,entry in pairs(itemTurn.emitters or{})do
    if n<entry.at or n-entry.at>1000 then itemTurn.emitters[source]=nil
    elseif not selected or entry.since<selected.entry.since or entry.since==selected.entry.since and entry.order<selected.entry.order then
      selected={source=source,entry=entry}
    end
  end
  return selected
end
local function requestEmitter(source,n)
  itemTurn.emitters=itemTurn.emitters or{}
  nextEmitter(n)
  local entry=itemTurn.emitters[source]
  if not entry then
    local count=0;for _ in pairs(itemTurn.emitters)do count=count+1 end
    if count>=16 then return false end
    itemTurn.emitterOrder=(itemTurn.emitterOrder or 0)+1
    entry={since=n,at=n,order=itemTurn.emitterOrder};itemTurn.emitters[source]=entry
  end
  entry.at=n
  local selected=nextEmitter(n)
  itemTurn.demandAt=selected and selected.entry.at
  itemTurn.waitSince=selected and selected.entry.since
  return true
end
local function offerHealTurn(n)
  if itemTurn.yieldUntil and n>=itemTurn.yieldUntil then
    local entry=itemTurn.emitters and itemTurn.emitters[itemTurn.selectedSource]
    if entry then entry.since=n end
    itemTurn.yieldUntil=nil;itemTurn.waitSince=n
  end
  local selected=nextEmitter(n)
  itemTurn.selectedSource=selected and selected.source
  itemTurn.demandAt=selected and selected.entry.at
  itemTurn.waitSince=selected and selected.entry.since
  if not itemTurn.demandAt or n<itemTurn.demandAt or n-itemTurn.demandAt>1000 then
    itemTurn.yieldUntil=nil;return false
  end
  if itemTurn.yieldUntil then return true end
  if not itemTurn.waitSince or n-itemTurn.waitSince<ITEM_TURN_AFTER then return false end
  itemTurn.yieldUntil=n+ITEM_TURN_LENGTH
  return true
end
local function actionReady(action,pairedFlee)
  local n=syncItemTurn()
  observeItemConsumption()
  if action~='walk'and n<itemTurn.foreignUntil then
    if armItemWake then armItemWake()end
    return false,'Espacio tras pocion/objeto'
  end
  if action~='walk'and not pairedFlee and not cleanupFollowup(action,n)and offerHealTurn(n)then
    if armItemWake then armItemWake()end
    return false,'Turno de objeto entre intentos'
  end
  return true
end
local function pushRequest(action,fn,...)
  owner.pushDispatch=(owner.pushDispatch or 0)+1
  local ok,value=pcall(fn,...)
  owner.pushDispatch=owner.pushDispatch-1
  if not ok then error(value)end
  if value~=false then
    local n=syncItemTurn()
    itemTurn.reservedUntil=math.max(itemTurn.reservedUntil,n+itemSpacing())
  end
  return value
end
local function noteItemRequest(id,source,urgent)
  if not valid()then return end
  local n=syncItemTurn()
  -- Native requests are distinct, even in the same millisecond. Only the
  -- additional HealBot notification merges with its native callback.
  if source=='Objeto externo'or itemTurn.lastAt~=n or itemTurn.lastId~=id then
    itemTurn.overlap=n<itemTurn.foreignUntil
    itemTurn.serial=itemTurn.serial+1;itemTurn.proof=nil;itemTurn.earlyProtection=nil
    itemTurn.stats.requests=itemTurn.stats.requests+1
  end
  itemTurn.lastAt=n;itemTurn.lastId=id;itemTurn.lastSource=source
  itemTurn.foreignUntil=math.max(itemTurn.foreignUntil,n+itemSpacing())
  itemTurn.waitSince=nil
  itemTurn.demandAt=nil;itemTurn.yieldUntil=nil
  if itemTurn.emitters then itemTurn.emitters[source]=nil end
  itemTurn.selectedSource=nil
  if urgent then
    itemTurn.proof=nil
    itemTurn.stats.urgent=itemTurn.stats.urgent+1
    owner.healUntil=math.max(owner.healUntil or 0,itemTurn.foreignUntil)
  end
  if armItemWake then armItemWake()end
  if wake then wake()end
end
local runes={fire='pushMaxRuneId',destroy='destroyFieldRuneId',disintegrate='disintegrateRuneId',wall='finalMwallRuneId'}
-- rune-gap:begin
-- Rune clock (R149). No client gets past the server's rune exhaust: a rune sent
-- early is answered "You are exhausted.", does not come out, and on TFS it still
-- holds back the next push. So every rune waits exactly what this server needs:
--  * one memory per server (host + world), kept between sessions;
--  * learned from every rune you use (Push Max, AttackBot, Hold MW, hotkeys): the
--    wait after each rune lies between the longest spacing the server refused and
--    the shortest it accepted; tries move it down until both are 40 ms apart;
--  * attack, support and healing runes learn whether they share the exhaust on
--    this server (TFS 0.x) or run apart (TFS 1.x spell groups);
--  * servers that send spell-group cooldowns (newer protocols) give exact times.
local RUNE_MAX,RUNE_START,RUNE_STEP=4000,1000,40
local RUNE_FAMILY={}
for _,id in ipairs({3155,3191,3161,3200,3198,3174,3189,3179,3158,3175,3202,3195,3188,3190,3192,3164,3166,3149,3172,3173,3176})do RUNE_FAMILY[id]='attack'end
for _,id in ipairs({3180,3156,3148,3197,3165,3177,3178,3203})do RUNE_FAMILY[id]='support'end
for _,id in ipairs({3160,3152,3153})do RUNE_FAMILY[id]='healing'end
local FAMILY_NAME={attack='ataque',support='apoyo',healing='curacion'}
local function runeFamily(id)
  id=tonumber(id)
  if not id or id<=0 then return nil end
  if id==tonumber(config.pushMaxRuneId)then return 'attack'end
  if id==tonumber(config.finalMwallRuneId)or id==tonumber(config.destroyFieldRuneId)
    or id==tonumber(config.disintegrateRuneId)then return 'support'end
  return RUNE_FAMILY[id]
end
local RUNE_NAME={[3155]='SD',[3160]='UH',[3152]='IH',[3191]='GFB',[3161]='Avalanche',[3200]='Explosion',
  [3165]='Paralyze',[3156]='Wild Growth',[3166]='Energy Wall',[3174]='LMM',[3198]='HMM',[3202]='Thunderstorm',
  [3175]='Stone Shower',[3158]='Icicle',[3189]='Fireball',[3179]='Stalagmite'}
local function runeName(id)
  id=tonumber(id)
  for action,field in pairs(runes)do
    if id==tonumber(config[field])then
      return ({fire='Fire Field',destroy='Destroy Field',disintegrate='Disintegrate',wall='MW'})[action]
    end
  end
  return RUNE_NAME[id]or 'runa '..tostring(id)
end
local function runePing()
  local ok,value=pcall(function()return g_game.getPing()end)
  return math.max(0,math.min(1000,ok and tonumber(value)or 0))
end
-- The same profile can play on several servers: each one keeps its own timing.
local function runeWorldKey()
  if owner.runeWorld then return owner.runeWorld end
  local function text(fn)
    local ok,value=pcall(fn)
    if ok and type(value)=='string'and value~=''then return value end
  end
  local world=text(function()return g_game.getWorldName()end)
  local host=text(function()return g_game.getServerHost()end)
    or text(function()local eg=modules.client_entergame.EnterGame;return eg.host or eg.server end)
    or text(function()return G.host end)
  if not world and not host then return 'desconocido'end
  owner.runeWorld=(tostring(host or '?')..' | '..tostring(world or '?')):lower():sub(1,80)
  return owner.runeWorld
end
local function runeMemo()
  local k=runeWorldKey()
  if type(config.runeWorlds)~='table'then config.runeWorlds={}end
  local worlds=config.runeWorlds
  local m=worlds[k]
  if type(m)~='table'then
    local count,oldest,oldestUse=0,nil,nil
    for key,v in pairs(worlds)do
      count=count+1
      local use=type(v)=='table'and tonumber(v.use)or 0
      if not oldestUse or use<oldestUse then oldest,oldestUse=key,use end
    end
    if count>=12 and oldest then worlds[oldest]=nil end
    m={}
    -- R148 kept one wait for every server: it only seeds the first server seen after the update.
    local old=tonumber(config.runeGapMs)
    if old and not config.runeGapSeeded then m.start=math.floor(math.max(400,math.min(RUNE_MAX,old)))end
    config.runeGapSeeded=true
    worlds[k]=m
  end
  for _,field in ipairs({'gaps','cross','groups','spells'})do
    if type(m[field])~='table'then m[field]={}end
  end
  if owner.runeMemoKey~=k then
    owner.runeMemoKey=k
    config.runeUse=(tonumber(config.runeUse)or 0)+1;m.use=config.runeUse
  end
  return m
end
local function gapOf(m,id)
  local g=m.gaps[tostring(id)]
  if type(g)~='table'then return nil,0,nil end
  return g,tonumber(g.lo)or 0,tonumber(g.hi)
end
-- A rune not used yet on this server starts from what its family needs here.
local function familyStart(m,fam)
  local best
  for key,g in pairs(m.gaps)do
    local hi=type(g)=='table'and tonumber(g.hi)
    if hi and runeFamily(key)==fam then
      local wait=hi+(tonumber(g.slack)or 0)+10
      if not best or wait>best then best=wait end
    end
  end
  return best
end
-- Wait after rune `id` before the next rune that shares its exhaust. While the
-- search is open a shorter try is returned (second value true); strict never tries.
local function runeGapFor(m,id,strict)
  local g,lo,hi=gapOf(m,id)
  if hi then
    local slack=tonumber(g.slack)or 0
    if not strict and hi-lo>RUNE_STEP+slack then
      return math.max(0,hi-math.max(RUNE_STEP,math.floor((hi-lo)/4))),true
    end
    return math.min(RUNE_MAX,hi+slack+10)
  end
  local start=familyStart(m,runeFamily(id))or tonumber(m.start)or RUNE_START
  if lo<start then return start end
  return math.min(RUNE_MAX,math.floor(math.max(lo*1.5,lo+200)))
end
local function crossKey(a,b)return a<b and a..'|'..b or b..'|'..a end
-- true: both families share the exhaust on this server; false: apart; nil: not known yet.
local function crossKnown(m,a,b)
  if a==b then return true end
  local v=m.cross[crossKey(a,b)]
  if v=='shared'then return true elseif v=='free'then return false end
  return nil
end
local function crossWaits(m,a,b)
  local known=crossKnown(m,a,b)
  if known~=nil then return known end
  -- Not known yet: attack and support wait for each other (TFS 0.x); healing runs apart on every TFS.
  return a~='healing'and b~='healing'
end
local function setCross(m,a,b,shared)
  local v=shared and 'shared'or 'free'
  if m.cross[crossKey(a,b)]==v then return end
  m.cross[crossKey(a,b)]=v
  consoleLog('info','Runas de '..FAMILY_NAME[a]..' y de '..FAMILY_NAME[b],
    (shared and 'Comparten el cansancio'or 'Van por separado')..' en '..runeWorldKey())
end
-- Below this spacing after rune `id`, an accepted rune of the other family proves
-- that both run apart: a rune sharing the exhaust would have been refused.
local function crossProof(m,id)
  local _,lo,hi=gapOf(m,id)
  if lo>0 then return lo end
  if not hi or hi>300 then return 300 end
  return 0
end
local function runeLog(n)
  local log=owner.runeLog
  if type(log)~='table'then log={};owner.runeLog=log end
  while log[1] and(#log>24 or n-log[1].at>RUNE_MAX+2000 or n<log[1].at)do table.remove(log,1)end
  return log
end
local function runeWindow()return math.max(800,runePing()*3+400)end
-- The latest rune sent before r (in sending order: two can share a millisecond).
local function lastSpent(r,pred)
  local log=owner.runeLog or {}
  local i=#log
  while i>0 and log[i]~=r do i=i-1 end
  for j=i-1,1,-1 do
    local x=log[j]
    if(x.state=='ok'or x.state=='sent')and pred(x)then return x end
  end
end
local function noteGap(m,id)
  local gap,trying=runeGapFor(m,id)
  local g=m.gaps[tostring(id)]
  if g and not trying and g.logged~=gap then
    g.logged=gap
    consoleLog('info','Espera aprendida tras '..runeName(id),gap..' ms en '..runeWorldKey())
  end
end
local function gapEntry(m,id)
  local g=m.gaps[tostring(id)]
  if type(g)~='table'then g={};m.gaps[tostring(id)]=g end
  return g,tonumber(g.lo)or 0,tonumber(g.hi)
end
-- Accepted at spacing s after rune x: x needs s or less.
local function runeLower(m,x,s)
  local g,lo,hi=gapEntry(m,x.id)
  if not hi or s<hi then g.hi=s;hi=s end
  if lo>=hi then g.lo=math.max(0,hi-2*RUNE_STEP)end
  noteGap(m,x.id)
end
-- Refused at spacing s after rune x: x needs more than s.
local function runeRaise(m,x,s)
  local g,lo,hi=gapEntry(m,x.id)
  if s>lo then g.lo=s;lo=s end
  if hi and hi<=lo then
    -- Refused where it was accepted before: timing noise. Keep a margin and search above it.
    g.slack=math.min(160,(tonumber(g.slack)or 0)+20)
    g.hi=math.min(RUNE_MAX,lo+4*RUNE_STEP)
  end
  noteGap(m,x.id)
end
local function runeLearn(r)
  if r.ambiguous then return end
  local m=runeMemo()
  local accepted=r.state~='refused'
  local S=lastSpent(r,function(x)return x.fam==r.fam end)
  local C=lastSpent(r,function(x)return x.fam~=r.fam end)
  if S and(S.state~='ok'or r.at-S.at>RUNE_MAX+500)then S=nil end
  if C and(C.state~='ok'or r.at-C.at>RUNE_MAX+500)then C=nil end
  local cross=C and crossKnown(m,C.fam,r.fam)
  if accepted then
    if S then runeLower(m,S,r.at-S.at)end
    if C and cross==true then runeLower(m,C,r.at-C.at)
    elseif C and cross==nil and r.at-C.at<crossProof(m,C.id)then setCross(m,C.fam,r.fam,false)end
    return
  end
  local B,share
  if C and cross==true then
    -- Shared exhaust: the rune whose wait ends last is the one that held it.
    B=S and S.at+runeGapFor(m,S.id,true)>=C.at+runeGapFor(m,C.id,true)and S or C
  elseif C and cross==nil then
    local sameHi
    if S then local _;_,_,sameHi=gapOf(m,S.id)end
    if S and r.at-S.at<(sameHi or 2000)then B=S else B=C;share=true end
  else B=S end
  if not B then return end
  local s=r.at-B.at
  -- A refusal far beyond the expected wait was something else (a spell, a lost event).
  local _,_,hi=gapOf(m,B.id)
  if s>math.max(hi or 0,(runeGapFor(m,B.id)))*1.6+200 then return end
  if share then setCross(m,C.fam,r.fam,true)end
  runeRaise(m,B,s)
end
-- Answers are learned in the order the runes went out.
local function runeSettle(n)
  local w=runeWindow()
  local d=owner.runeDispute
  if d and n-d.at>w then
    -- Ours never showed on the map: it was the refused one.
    owner.runeDispute=nil
    if d.mine.state=='sent'then d.mine.state='refused'end
  end
  for _,r in ipairs(runeLog(n))do
    if r.state=='sent'then
      if n-r.at<=w then break end
      r.state='ok'
    end
    if not r.learned then r.learned=true;runeLearn(r)end
  end
end
local function nativeWait(m,id)
  if not m.native then return nil end
  local g=tonumber(m.groups[tostring(id)])
  if not g then return nil end
  local s=tonumber(m.spells[tostring(id)])
  local u=owner.nativeUntil or {}
  return math.max(u['group'..g]or 0,s and u['spell'..s]or 0)
end
-- Spell/group cooldown sent by the server (protocols that have it).
local function runeNative(kind,id,duration)
  id=tonumber(id);duration=tonumber(duration)
  if not id or not duration or duration<0 then return end
  local n=time()
  owner.nativeUntil=owner.nativeUntil or {}
  -- The server set it about half a ping ago and must see the next rune after it ends.
  owner.nativeUntil[kind..id]=math.max(n,n+duration-runePing()+30)
  local r=owner.runeLast
  if r and r.state~='refused'and n>=r.at and n-r.at<=runeWindow()
    and not(owner.lastOwnTalkAt and owner.lastOwnTalkAt>=r.at-50)then
    local m=runeMemo()
    local map=kind=='group'and m.groups or m.spells
    if not m.native or tonumber(map[tostring(r.id)])~=id then
      m.native=true;map[tostring(r.id)]=id
      if kind=='group'then consoleLog('info','Cooldown exacto del servidor',runeName(r.id)..' usa el grupo '..id..' en '..runeWorldKey())end
    end
  end
end
-- Earliest time rune `id` can go out. strict: proven waits only (runes ahead of time).
local function runeWaitUntil(id,n,strict)
  runeSettle(n)
  local m=runeMemo()
  local native=nativeWait(m,id)
  if native then return native end
  local fam=runeFamily(id)or 'support'
  local probed=owner.crossProbed or {}
  local untilAt=0
  for _,r in ipairs(owner.runeLog or {})do
    if(r.state=='sent'or r.state=='ok')and crossWaits(m,r.fam,fam)then
      -- Not known yet whether the other family holds this one back: one try per session settles it.
      local try=not strict and r.fam~=fam and crossKnown(m,r.fam,fam)==nil
        and not probed[crossKey(r.fam,fam)]and n-r.at<crossProof(m,r.id)
      if not try then untilAt=math.max(untilAt,r.at+runeGapFor(m,r.id,strict))end
    end
  end
  return untilAt
end
-- Every rune request, ours or another module's (AttackBot, Hold MW, hotkeys).
local function runeUsed(id,n,mine,action)
  local fam=runeFamily(id)
  if not fam then return nil end
  local log=runeLog(n)
  local m=runeMemo()
  for _,x in ipairs(log)do
    if(x.state=='sent'or x.state=='ok')and x.fam~=fam and crossKnown(m,x.fam,fam)==nil
      and crossWaits(m,x.fam,fam)and n<x.at+runeGapFor(m,x.id,true)then
      owner.crossProbed=owner.crossProbed or {};owner.crossProbed[crossKey(x.fam,fam)]=true
    end
  end
  local r={id=tonumber(id),fam=fam,at=n,mine=mine==true,action=action,state='sent'}
  log[#log+1]=r;owner.runeLast=r
  return r
end
-- Push Max saw the rune's effect on the map.
local function runeConfirmed(sentAt)
  for _,r in ipairs(owner.runeLog or {})do
    if r.mine and r.at==sentAt and(r.state=='sent'or r.state=='refused')then
      local d=owner.runeDispute
      if d and d.mine==r then
        -- Ours came out: the "exhausted" was the other module's rune.
        owner.runeDispute=nil;r.ambiguous=nil;d.other.ambiguous=nil
        if d.other.state=='sent'then d.other.state='refused'end
      elseif r.state=='refused'then r.ambiguous=true end -- it came out after all: learn nothing from it
      r.state='ok';break
    end
  end
  runeSettle(time())
end
-- An "exhausted" answer belongs to the rune whose answer was due now.
local function runeExhaustedText()
  local n=time()
  local log=owner.runeLog or {}
  local due={}
  for _,x in ipairs(log)do
    if x.state=='sent'and n>=x.at and n-x.at<=runePing()*2+150 then due[#due+1]=x end
  end
  if #due==0 then
    -- A late answer (lag): the latest rune still waiting for one.
    for i=#log,1,-1 do
      local x=log[i]
      if x.state=='sent'and n>=x.at and n-x.at<=runeWindow()then due[1]=x;break end
    end
  end
  local r=due[#due]
  if not r then return nil end
  if #due>=2 then
    local mine,other
    for _,x in ipairs(due)do if x.mine then mine=x else other=x end end
    if #due==2 and mine and other then
      -- Ours and another module's went out together: the map shows whether ours came out.
      mine.ambiguous=true;other.ambiguous=true
      owner.runeDispute={mine=mine,other=other,at=n}
      return nil
    end
    r.ambiguous=true
  end
  r.state='refused'
  -- Your own spell or another item (a potion) in the same moment could be the one
  -- refused: then nothing is learned from it.
  if owner.lastOwnTalkAt and owner.lastOwnTalkAt>=r.at-300 or owner.otherUseAt and owner.otherUseAt>=r.at-300 then
    r.ambiguous=true
  end
  local m=runeMemo()
  local native=nativeWait(m,r.id)
  if native and native<=r.at then
    -- The server said it was free and still refused it: stop trusting that mapping.
    m.groups[tostring(r.id)]=nil;m.spells[tostring(r.id)]=nil
  end
  runeSettle(n)
  return r
end
-- Other answers to a rune: the exhaust was passed (servers check it first) but
-- nothing was spent. Only right after a rune, with no push of ours in between.
local RUNE_FAILED={'throw there','only use this rune','not enough room','there is no way',
  'sorry, not possible','destination is out of','you cannot use','too far'}
local function runeFailedText(lower)
  local hit=false
  for _,words in ipairs(RUNE_FAILED)do if lower:find(words,1,true)then hit=true;break end end
  if not hit then return nil end
  local n=time()
  local log=owner.runeLog or {}
  local r=log[#log]
  if not r or r.state~='sent'or n<r.at or n-r.at>runeWindow()or(owner.lastPushAt or -1)>=r.at then return nil end
  r.state='failed'
  runeSettle(n)
  return r
end
-- One tick exactly when the wait ends, instead of the next 50 ms check.
local function armRuneWake(at)
  local n=time()
  if at<=n or owner.runeWakeAt and owner.runeWakeAt>n and owner.runeWakeAt<=at then return end
  owner.runeWakeAt=at
  schedule(math.max(1,math.ceil(at-n)),function()
    if owner.runeWakeAt==at then owner.runeWakeAt=nil end
    if valid()and tick then tick()end
  end)
end
local function runeSummary()
  local m=runeMemo()
  local id=tonumber(config.finalMwallRuneId)or 0
  if nativeWait(m,id)then return 'runas con cooldown exacto del servidor'end
  local gap,trying=runeGapFor(m,id)
  return 'espera tras MW '..gap..' ms'..(trying and ' (afinando)'or '')
end
-- rune-gap:end
local function runeReady(action,to,strict)
  local ready,reason=actionReady(action)
  if not ready then return false,reason end
  if (action=='fire'or action=='wall') and type(isInPz)=='function'and isInPz()then
    return false,action=='wall'and 'MW no disponible en PZ'or 'Fire Field no disponible en PZ',true
  end
  local n=time()
  local id=tonumber(config[runes[action]]) or 0
  if id<=0 then return false,'Configura la runa',true end
  -- strict (runes ahead of time): only a proven wait, never a try below it.
  local readyAt=runeWaitUntil(id,n,strict)
  if n<readyAt then armRuneWake(readyAt);return false,'Esperando cooldown de runa' end
  local own=player and player:getPosition()
  local limit=action=='disintegrate' and 1 or action=='destroy' and 5 or 7
  if distance(own,to)>limit then return false,'Fuera de alcance de runa' end
  local tile=g_map.getTile(to)
  if not tile or tile.canShoot and tile:canShoot()==false then return false,'Sin linea de tiro',action=='fire' end
  if player and type(player.getInventoryCount)=='function' then
    local ok,count=pcall(player.getInventoryCount,player,id,0)
    -- Some clients count only equipped items/open containers until a server
    -- cache arrives. Zero cannot veto a bounded inventory-by-ID request.
    if ok and tonumber(count) and count<=0 and type(g_game.useInventoryItemWith)~='function' then
      return false,'No hay runas disponibles',true
    end
  end
  return true
end
local function send(action,to,id,extra)
  if owner.relay and owner.relay.isDraining() then return false,'Cediendo turno Navi' end
  if CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat()then return false end
  if action=='push' then
    local who=playerTarget(creature(id))
    if not who then return false,'Jugador no disponible' end
    local from,own=who:getPosition(),player and player:getPosition()
    local range=extra.distancePush and 5 or 1
    if extra.from and not equal(from,extra.from) or distance(from,to)~=1
      or distance(own,from)>range or equal(own,to) then return false,'Posicion o alcance cambiaron' end
    local source,dest=nativeTile(from,id),nativeTile(to,id)
    if not source or not dest then return false,'Origen o destino sin suelo visible' end
    if not source.safe or not dest.safe then return false,'Piso inseguro o escalera' end
    if source.hard or dest.hard then return false,'Pared u objeto bloqueante' end
    -- Another player on the TARGET's square (everyone stacked after a staircase) does not stop
    -- the push: the server moves the chosen creature out of the stack. Only the destination counts.
    if dest.other or dest.selected then
      -- Say which square and who stands there: the log used to read only "Otro actor ocupa el paso".
      local function occupants(p)
        local names={}
        local t=g_map.getTile(p)
        local ownId,ownId2=player and player:getId(),id
        for _,who in ipairs(t and t:getCreatures() or {})do
          local wid=who:getId()
          if wid~=ownId and wid~=ownId2 then
            local okName,name=pcall(function()return who:getName()end)
            names[#names+1]=okName and name or tostring(wid)
          end
        end
        return #names>0 and table.concat(names,',') or '?'
      end
      local where='destino '..to.x..','..to.y..' ('..(dest.selected and 'el propio objetivo' or occupants(to))..')'
      -- 'actor': a local pre-send refusal that moving closer or farther cannot fix.
      return false,'Otro actor ocupa el paso: '..where,'actor'
    end
    -- A field under the target (fire at any stage, or one this client does not tell apart) never
    -- stops the push: only the destination's field does. (It used to depend on the engine having
    -- seen that field already; a Fire Field landing between both reads refused the push here.)
    if dest.field then
      return false,'Field pendiente de limpieza'
    end
    if not dest.walkable then return false,'Destino no caminable' end
    -- g_game.move is a native movement request, not a projectile. Keep rune
    -- line-of-sight checks in runeReady, without rejecting this request locally.
    owner.lastPushAt=time()
    return pushRequest('push',g_game.move,who,to,1)
  elseif action=='walk' then
    local job = owner.engine and owner.engine.job
    if not valid() or not config.enabled or not job or job.id ~= id then
      return false,'Push Max sin empuje activo'
    end
    if player.isWalking and player:isWalking() then return false,'Paso propio en curso','busy' end
    local own=player and player:getPosition()
    local movement=TargetBot and TargetBot.Movement
    local expected=movement and movement.destination and movement.destination(own,extra.direction)
    local t=nativeTile(to,id)
    local who=extra.retreat and playerTarget(creature(id))or nil
    if not equal(expected,to)then return false,'Posicion propia cambio antes del paso' end
    if not t then return false,'Paso sin suelo visible' end
    if not t.safe then return false,'Paso inseguro o escalera' end
    if not t.walkable or t.hard then return false,'Paso con pared u objeto bloqueante' end
    if t.other or t.selected then return false,'Paso ocupado por un actor' end
    if t.field and(extra.retreat or extra.corner or config.walkOverFields==false)then return false,'Paso con field' end
    if extra.retreat and(not equal(own,extra.own)or not who or not equal(who:getPosition(),extra.targetFrom))then
      return false,'Contexto de retroceso cambio'
    end
    local sent=safeBotWalk(extra.direction)
    if sent==false then return false,'Cliente rechazo caminar' end
    return sent
  end
  local rune=tonumber(config[runes[action]])
  local tile=g_map.getTile(to)
  local target=tile and tile:getGround()
  if action=='fire' then
    target=playerTarget(creature(id))
    if not target or not equal(target:getPosition(),to) then return false end
  elseif tile and action=='destroy' then
    for _,item in ipairs(tile:getItems() or {}) do
      if isField(item) then target=item;break end
    end
  elseif tile and action=='disintegrate'then
    local items=tile:getItems()or{}
    for i=#items,1,-1 do
      local item=items[i]
      if item~=target and type(item.isNotMoveable)=='function'and not item:isNotMoveable()
        and not(item.isGround and item:isGround())and not(item.isGroundBorder and item:isGroundBorder())then target=item;break end
    end
  end
  if not target or not rune then return false end
  if rune==3188 and action~='fire'then return false end -- Do not accept Fire Field in a cleanup slot.
  local function requested(value)
    runeUsed(rune,time(),true,action)
    local pending=owner.engine and owner.engine.pending
    if (action=='disintegrate'or action=='fire')and pending then
      schedule(40,function()
        if valid()and owner.engine.pending==pending then tick()end
      end)
    end
    return value
  end
  if type(g_game.useInventoryItemWith)=='function' then
    local ok,value=pcall(pushRequest,action,g_game.useInventoryItemWith,rune,target,0)
    if ok and value~=false then return requested(value)end
  end
  if type(findItem)=='function' and type(g_game.useWith)=='function' then
    local item=findItem(rune)
    if item then
      local value=pushRequest(action,g_game.useWith,item,target,0)
      if value~=false then return requested(value)end
      return false
    end
  end
  return false
end
local engineConfig=setmetatable({allowFire=true,pairedCleanup=true,preferDistance=true,distanceRange=5,
  sourceAntipushPriority=true,distanceCleanup=true,retreatOnSlow=true,avoidFailedPushEdges=true,adaptivePushAck=true,
  recoverAfterSpell=true,proactiveRetreat=true,adaptiveRange=true,retrySameDistance=true,adaptiveRetreat=true,
  prepareNextStep=true,pushFirstRunes=true,revision='R162-Push3'},{__index=config})
-- Antipush is a script that keeps dropping items under its player. Items that are just lying
-- there (a staircase arrival, old loot) do not stop a push, so a Fire Field first only costs time.
-- Remember when an item was last ADDED to each nearby square, ignoring the burst the client gets
-- when the map is (re)loaded after a floor change or a teleport.
local itemAdds,itemAddsCount,lastOwnPos,ownJumpAt,itemAddsPruned={},0,nil,0,0
-- Per player: when items last appeared under him. An antipush drops items wherever its player
-- stands, so this follows him from square to square; forgotten after 20 s (config.antipushMemoryMs)
-- so a player who switched it off is pushed without a Fire Field first.
local playerDrops,playerSeen={},{}
local function noteItemAdd(p,thing)
  local own=player and player:getPosition()
  if not own then return end
  if lastOwnPos and(own.z~=lastOwnPos.z or distance(own,lastOwnPos)>1)then ownJumpAt=time()end
  lastOwnPos={x=own.x,y=own.y,z=own.z}
  if time()-ownJumpAt<1000 or distance(own,p)>7 then return end
  -- Only real items: magic effects and creatures are added to tiles too (Codex review).
  local okI,isItem=pcall(function()return thing:isItem()end)
  if not okI or not isItem then return end
  local okF,fieldAdded=pcall(isField,thing)
  if okF and fieldAdded then return end
  local k=p.x..','..p.y..','..p.z
  if not itemAdds[k] then itemAddsCount=itemAddsCount+1 end
  itemAdds[k]=time()
  -- Who stands on that square (his antipush follows him). The square record above stays even if
  -- this lookup fails. Only well inside the screen: a step loads a new row of map at the edge
  -- (7 SQM up/down, 8-9 sideways) and its items would look freshly dropped. Only one player on
  -- the square (a stack after stairs is ambiguous), and only after a SECOND item within 3 s:
  -- an antipush refills every few hundred ms, a loot drop or a corpse is a single item.
  if math.abs(p.x-own.x)<=6 and math.abs(p.y-own.y)<=5 then
    pcall(function()
      local okG,ground=pcall(function()return thing:isGround()end)
      if okG and ground then return end
      local tile=g_map.getTile(p)
      local ownId=player:getId()
      local found
      for _,who in ipairs(tile and tile:getCreatures() or {})do
        if who:isPlayer() and who:getId()~=ownId then
          if found then return end
          found=who:getId()
        end
      end
      if not found then return end
      local seen=playerSeen[found]
      if seen and time()-seen<=3000 then playerDrops[found]=time()end
      playerSeen[found]=time()
    end)
  end
  if itemAddsCount>200 and time()-itemAddsPruned>2000 then
    local n=time();itemAddsCount=0;itemAddsPruned=n
    for key,at in pairs(itemAdds)do if n-at>10000 then itemAdds[key]=nil else itemAddsCount=itemAddsCount+1 end end
    for id,at in pairs(playerDrops)do if n-at>120000 then playerDrops[id]=nil end end
    for id,at in pairs(playerSeen)do if n-at>10000 then playerSeen[id]=nil end end
  end
end
local function trashActive(p,id)
  local at=p and itemAdds[p.x..','..p.y..','..p.z]
  if at~=nil and time()-at<=3000 then return true end
  local dropped=id and playerDrops[id]
  return dropped~=nil and time()-dropped<=(tonumber(config.antipushMemoryMs)or 20000)
end
local engine=RinoPushMaxEngine.new({
  time=time,trashActive=trashActive,
  ping=function()return g_game.getPing and g_game.getPing() or 0 end,
  player=function()
    if not player or player.isDead and player:isDead() or player.getHealthPercent and player:getHealthPercent()<=0 then return nil end
    return player:getPosition()
  end,
  target=function(id)
    local who=playerTarget(creature(id))
    if not who then return nil end
    return who:getPosition()
  end,
  attacking=attacked,tile=nativeTile,walkStep=walkStep,retreatStep=retreatStep,send=send,
  -- Sin la runa de limpieza lista o a tiro: pedirsela a otro MC por Navi (owner.askAssist).
  runeReady=function(action,to,strict)
    local ok,reason,unavailable=runeReady(action,to,strict)
    if not ok and owner.askAssist and (action=='fire' or action=='destroy' or action=='disintegrate') then
      pcall(owner.askAssist,action,to)
    end
    return ok,reason,unavailable
  end,
  actionReady=function(...)
    if owner.relay and owner.relay.isDraining() then return false,'Cediendo turno Navi' end
    return actionReady(...)
  end,
  moving=function()return player and player.isWalking and player:isWalking()end,
  targetStep=targetStep,ownStep=ownStep,clientVersion=clientVersion,otherPlayer=otherPlayerAttacked,readyStep=readyStep,
  ownWait=function()
    if not player or type(player.getStepTicksLeft)~='function' then return nil end
    local ok,left=pcall(player.getStepTicksLeft,player)
    return ok and tonumber(left) or nil
  end,
  preparedStepSafe=function(own,direction,to,kind)
    local movement=TargetBot and TargetBot.Movement
    return movement and movement.pathSafe and (kind~='ready' or not walkAvoided(own,to))
      and movement.pathSafe(own,{direction})
  end,
  -- Why the target is not available: other-floor (seen upstairs), not-visible (gone from the
  -- screen: the client invalidates its position, e.g. downstairs or out of range), dead...
  targetMissing=function(id)
    local who=creature(id)
    local _,why=playerTarget(who)
    if why=='other-floor' then
      local ok,p=pcall(function()return who:getPosition()end)
      if not ok or not p or not p.z or p.z>15 or (p.x or 65535)>=65535 then return 'not-visible' end
    end
    return why
  end,
  chaseReady=function(id)return type(g_game.setChaseMode)=='function' and nativeAttackId()==id end,
  inPz=function()return type(isInPz)=='function'and isInPz()end,
  walkFailed=walkFailed,
  responseBusy=function(sentAt)return itemTurn.lastAt and itemTurn.lastAt>=sentAt and itemTurn.lastAt<=time()end,
  -- Until when the server holds our next action after another module's item (AttackBot,
  -- Hold MW, potions, your hotkeys). Push Max's own runes are tracked by the engine.
  slotFreeAt=function()
    local free=owner.slotFreeAt
    if free and free-time()>1000 then owner.slotFreeAt=nil;return nil end
    return free
  end,
  report=function(p,result)
    local duration=result=='requested' and '' or ' | '..tostring(time()-p.at)..' ms'
    if p.record.playerDistance then duration=duration..' | distancia='..p.record.playerDistance..' SQM'end
    if p.record.responseWindowMs then duration=duration..' | plazo='..p.record.responseWindowMs..' ms ('..(p.record.adaptiveResponse and 'adaptable'or 'respaldo')..')'end
    if p.record.spellAfterRequest then duration=duration..' | spell tras solicitud='..p.record.spellAfterRequest end
    if p.record.recoveredAfterSpell then duration=duration..' | recuperado tras spell'end
    local where=p.from.x..','..p.from.y..','..p.from.z..' -> '..p.to.x..','..p.to.y..','..p.to.z
    consoleLog((result=='timeout' or result=='request error' or result=='request rejected')and 'warn' or 'action',
      p.action..' / '..result,where..duration..(p.record.error and ' | '..p.record.error or '')
      ..(p.record.reason and ' | '..p.record.reason or ''))
  end,
  wake=function()if wake then wake()end end,
  wakeIn=function(ms)
    local job=owner.engine and owner.engine.job
    if not valid() or not job then return end
    local delay=math.max(1,math.ceil(ms))
    local n=time()
    local due=n+delay
    local current=owner.soonWake
    if current and current.job==job and current.at<=n and n<=current.due and current.due<=due then return end
    local ticket={job=job,at=n,due=due}
    owner.soonWake=ticket
    schedule(delay,function()
      if owner.soonWake~=ticket then return end
      owner.soonWake=nil
      if valid() and owner.engine.job==job and tick then tick() end
    end)
  end,
  summary=function(s)
    -- Keep the learned cost of a diagonal push for the next session.
    if tonumber(s.diagonalLearned) then config.learnedDiagonalCost=s.diagonalLearned end
    consoleLog('info','Push Max / resumen',tostring(s.reason)..' | '..s.pushed..'/'..s.sent..' pushes | '..s.elapsed..' ms'
      ..(s.msPerSqm and ' | '..s.msPerSqm..' ms por SQM' or '')..(s.meanAck and ' | confirmacion media '..s.meanAck..' ms' or '')
      ..' | timeouts='..s.timeouts..' rechazados='..s.rejected..' | ping '..tostring(s.ping)..' ms'
      ..' | ruta '..s.planMs..' ms en '..s.planTicks..' pasos'..(s.retreats>0 and ' | retrocesos='..s.retreats or '')..(s.adaptiveRange and ' | rango adaptable='..s.adaptiveRange..' SQM' or '')..(s.sameRetries>0 and ' | reintentos a distancia='..s.sameRetries or '')
      ..(s.walks>0 and ' | acercamiento: '..s.walks..' pasos, '..s.stepWaits..' esperas, sin posicion '..s.noSpot..', primer paso a '..tostring(s.firstWalkMs)..' ms' or '')
      ..(s.firstConfirmedMs and ' | primer push confirmado a '..s.firstConfirmedMs..' ms' or '')
      ..(s.firstPushMs and ' | primera solicitud a '..s.firstPushMs..' ms' or '')
      ..((s.diagonalWaits or 0)>0 and ' | esperas tras diagonal='..s.diagonalWaits or '')
      ..(s.diagonalCost and ' | costo diagonal '..string.format('%.2f',s.diagonalCost/1000)..'x' or '')
      ..((s.quietTrash or 0)>0 and ' | items quietos: push sin fuego' or '')
      ..((s.carried or 0)>0 and ' | esperado lo ya enviado' or '')
      ..((s.fireOnly or 0)>0 and ' | 8.6: Fire Field x'..s.fireOnly..' (sin Disintegrate)' or '')
      ..((s.runSteps or 0)>0 and ' | en carrera: '..s.runSteps..' pasos del objetivo, '..s.runPushes..' pushes, '
        ..s.runWaits..' esperas de paso, '..s.runRefusals..' rechazos, seguido por el servidor '..s.chaseTicks..' veces' or '')
      ..((s.resumes or 0)>0 and ' | volvio de otro piso '..s.resumes..' veces (destino guardado)' or '')
      ..((s.attackKept or 0)>0 and ' | ataque a otro mientras no estaba x'..s.attackKept..' (destino guardado)' or '')
      ..(s.armed and ' | destino marcado sin el objetivo, empezo al volver' or '')
      ..((s.selfMax or 0)>0 and ' | pasos propios del objetivo '..s.selfMax..'/3' or '')
      ..((s.cornerSteps or 0)>0 and ' | salidas de la esquina x'..s.cornerSteps or '')
      ..((s.sideSteps or 0)>0 and ' | apartado del destino x'..s.sideSteps or '')
      ..((s.preparedSteps or 0)>0 and ' | pasos preparados x'..s.preparedSteps or '')
      ..((s.landingFallbacks or 0)>0 and ' | empuje pegado para no quedar encima del destino x'..s.landingFallbacks or '')
      ..((s.destWaits or 0)>0 and ' | destino ocupado: espero '..tostring(s.destWaitMs or 0)..' ms'
        ..(s.freedToSend and ', push enviado a '..s.freedToSend..' ms de liberarse' or '') or '')
      ..((s.sideSent or 0)>0 and ' | runas adelantadas '..s.sideOk..'/'..s.sideSent or '')
      ..' | '..runeSummary())
  end,
  manual=manualPushMovement,
  urgent=function()return(owner.healUntil or 0)>time()end,
  paused=function()return HelperPause and HelperPause.isPaused()or false end,
  runeObserved=function(_,sentAt)
    -- The rune's effect is on the map: the server accepted it at this spacing.
    runeConfirmed(sentAt)
  end,
  state=function(text,detail)
    if valid() then
      if not pushWindow:isDestroyed() then
        pushWindow.delayText:setText(text)
        tooltip(pushWindow.delayText,text..'\n'..detail..'\nReintento: '..config.pushDelay..' ms')
      end
      if RinoLab and type(RinoLab.state)=='function'and (not RinoLab.valid or RinoLab.valid())then RinoLab.state('Push Max',text,detail)
      else consoleLog('state',text,detail)end
      if refreshMarkers then refreshMarkers()end
    end
  end
},engineConfig)
owner.engine=engine
dofile('/vBot/pushmax_navi.lua')
dofile('/vBot/pushmax_relay.lua')
do
  local input=pushWindow.naviPeers
  local saveButton=pushWindow.naviSave
  local status=pushWindow.naviStatus
  local function localPairing()
    if not player or type(configDir)~='string' or type(json)~='table'
      or type(json.decode)~='function' then return false end
    local path=configDir:gsub('/+$','')..'/_helper_profiles/pushmax-navi-setup.json'
    if not g_resources.fileExists(path) then return false end
    local ok,setup=pcall(function()return json.decode(g_resources.readFileContents(path))end)
    if not ok or type(setup)~='table' or type(setup.version)~='number' or
      setup.version<=(tonumber(config.naviPairing) or 0) or type(setup.peers)~='table' then return false end
    local peers=setup.peers[player:getName():lower()]
    if type(peers)=='string' then peers={peers} end
    if type(peers)~='table' or #peers==0 then return false end
    local text=type(config.naviPeers)=='string' and config.naviPeers or ''
    local names={}
    for name in text:gmatch('[^,]+')do
      names[name:match('^%s*(.-)%s*$'):lower()]=true
    end
    for _,peer in ipairs(peers)do
      if type(peer)=='string' and peer~='' and #peer<=64 and not peer:find('[,%c]') and not names[peer:lower()] then
        text=text:match('%S') and text..', '..peer or peer
        names[peer:lower()]=true
      end
    end
    config.naviPeers=text
    if config.naviRelay==nil then config.naviRelay=true end
    config.naviPairing=setup.version
    return true
  end
  local savePairing=localPairing()
  local function saveNaviSettings()
    local save=saveConfig
    if HelperProfiles and type(HelperProfiles.valid)=='function' and HelperProfiles.valid() then
      save=HelperProfiles.save
    end
    if type(save)~='function' then return false end
    local ok,result=pcall(save)
    if not ok or result==false then
      consoleLog('warn','No se guardaron los compañeros de Navi','Comprueba el perfil del personaje.')
      return false
    end
    return true
  end
  local seenSocket,seenRoom
  local function socket()
    local state=GameBotServerTransport and GameBotServerTransport.state
    if valid() and state and state.active and state.activeMode=='websocket' and BotServer then
      local current=BotServer._websocket
      if current~=seenSocket then seenSocket,seenRoom=current,state.room end
      -- setRoom debounces reconnects: never treat the old connection as a
      -- member of the new room during those 500 ms.
      if state.room==seenRoom then return current end
    end
  end
  local function visiblePlayer(target)
    local who=type(getCreatureByName)=='function' and playerTarget(getCreatureByName(target))
    if who and who:getName():lower()==target:lower() then return who end
  end
  local function paused()
    return manualPushMovement() or (owner.healUntil or 0)>time() or
      HelperPause and HelperPause.isPaused() or
      CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat()
  end
  local function snapshot()
    local job=engine.job
    if not job then return end
    local target=playerTarget(creature(job.id))
    local pos=target and target:getPosition()
    local own=player and player:getPosition()
    local ready=pos and not equal(pos,job.dest) and not job.parkedAt and not job.closingAt and not paused()
    local walking=player and player.isWalking and player:isWalking()
    return {number=job.number,target=target and target:getName(),dest=job.dest,
      pos=pos,route=job.route,range=distance(own,pos),pushed=job.pushed or 0,ready=ready,
      idle=not(engine.pending or engine.side or walking)}
  end
  local function candidateScore(target,dest,remoteOnly)
    -- Un MC que va caminando (siguiendo al lider) tambien puede ofrecerse: antes solo se
    -- ofrecian los quietos y el relevo se quedaba sin candidatos durante la guerra.
    if not valid() or not config.enabled or engine.job or paused() or not player then return end
    local moving=player.isWalking and player:isWalking()
    local who=visiblePlayer(target)
    if not who then return end
    local pos,own=who:getPosition(),player:getPosition()
    local gap=distance(own,pos)
    local attack=liveTarget()
    if gap>6 or distance(pos,dest)>12 or (not remoteOnly and equal(pos,dest)) or equal(own,dest) or
      attack and attack:getId()~=who:getId() then return end
    local landing=nativeTile(dest,who:getId())
    if not landing or not landing.safe or landing.hard or landing.other then return end
    local dx,dy=dest.x-pos.x,dest.y-pos.y
    local ahead=(own.x-pos.x)*dx+(own.y-pos.y)*dy>0
    local nextX=pos.x+(dx==0 and 0 or dx>0 and 1 or -1)
    local nextY=pos.y+(dy==0 and 0 or dy>0 and 1 or -1)
    if own.x==nextX and own.y==nextY then return end
    return gap*10+(ahead and 4 or 0)+(moving and 3 or 0)
  end
  owner.navi=RinoPushMaxNavi.new({
    time=time,socket=socket,selfName=function()return player and player:getName()end,
    participating=function()return config.enabled==true and config.naviRelay==true end,
    onReset=function()if owner.relay then owner.relay.cancel()end end,
    send=function(topic,msg)return BotServer.send(topic,msg)end,
    listen=function(topic,fn)return BotServer.listen(topic,fn)end,
    visiblePosition=function(target)
      local who=visiblePlayer(target)
      return who and who:getPosition()
    end
  })
  root._rinoPushRelaySerial=(root._rinoPushRelaySerial or 0)+1
  owner.relay=RinoPushMaxRelay.new({
    time=time,instance=tostring(os.time())..'-'..root._rinoPushRelaySerial,
    connected=function()return socket()~=nil end,
    enabled=function()return config.enabled==true and config.naviRelay==true and owner.navi.hasPeers()end,
    send=owner.navi.sendRelay,score=candidateScore,
    stop=function(number,reason)
      if not engine.job or engine.job.number~=number then return false end
      engine.cancel(reason)
      if owner.restoreChase and not owner.relay.isRemoteCoordinator() then owner.restoreChase() end
      return true
    end,
    start=function(target,dest,remoteOnly)
      if not candidateScore(target,dest,remoteOnly) then return end
      local who=visiblePlayer(target)
      if not who or not remember(who,'navi-relay') then return end
      if engine.start(who:getId(),dest,time()) then return engine.job.number end
    end
  })
  -- Apoyo entre MCs: el que empuja pide Fire Field / Destroy Field / Disintegrate y
  -- otro MC con la runa lista y a tiro la tira por el.
  local assistAsked,assistDone={},{}
  local assistNames={fire='Fire Field',destroy='Destroy Field',disintegrate='Disintegrate'}
  local function assistKey(action,p) return action..':'..p.x..','..p.y..','..p.z end
  owner.askAssist=function(action,to)
    local job=engine.job
    if not job or not to or not config.enabled or config.naviRelay~=true or not owner.navi.hasPeers() then return end
    local k=assistKey(action,to)
    local n=time()
    if assistAsked[k] and n-assistAsked[k]<700 then return end
    local who=playerTarget(creature(job.id))
    if not who then return end
    assistAsked[k]=n
    owner.navi.sendRelay(nil,{relay='assist',plan='assist',turn=1,action=action,
      to={x=to.x,y=to.y,z=to.z},target=who:getName()})
  end
  local function assistStillNeeded(action,to,who)
    local tile=g_map.getTile(to)
    if not tile then return false end
    local field,trash=false,0
    for _,item in ipairs(tile:getItems() or {})do
      local okF,isF=pcall(isField,item)
      if okF and isF then field=true
      elseif type(item.isNotMoveable)=='function' and not item:isNotMoveable() then trash=trash+1 end
    end
    if action=='destroy' then return field end
    if action=='disintegrate' then return trash>0 end
    return not field and who and equal(who:getPosition(),to)
  end
  local function receiveAssist(sender,m)
    if not valid() or not config.enabled or config.naviRelay~=true or engine.job or paused() then return end
    local action=m.action
    if not assistNames[action] or type(m.target)~='string' or #m.target>64 or type(m.to)~='table' then return end
    local to={x=tonumber(m.to.x),y=tonumber(m.to.y),z=tonumber(m.to.z)}
    if not to.x or not to.y or not to.z then return end
    local k=assistKey(action,to)
    local n=time()
    if assistDone[k] and n-assistDone[k]<1200 then return end
    -- Un pequeno retraso distinto por MC evita que tiren todos la misma runa.
    local h=0
    local me=player and player:getName() or ''
    for i=1,#me do h=(h*31+me:byte(i))%997 end
    schedule(h%120,function()
      if not valid() or engine.job or paused() then return end
      if assistDone[k] and time()-assistDone[k]<1200 then return end
      local who=visiblePlayer(m.target)
      if not who or not assistStillNeeded(action,to,who) then return end
      local ready=runeReady(action,to,true)
      if not ready then return end
      if send(action,to,who:getId(),{}) then
        assistDone[k]=time()
        consoleLog('action','Apoyo a '..tostring(sender)..': '..assistNames[action],to.x..','..to.y..','..to.z)
      end
    end)
  end
  owner.navi.onRelay=function(sender,m)
    if type(m)=='table' and m.relay=='assist' then
      receiveAssist(sender,m)
      return
    end
    return owner.relay.receive(sender,m)
  end
  owner.remotePreview=function()
    local preview=owner.relay.remotePreview()
    local own=preview and player and player:getPosition()
    if not own or own.z~=preview.dest.z then return end
    local who=visiblePlayer(preview.target)
    preview.visible=who and who:getPosition()
    return preview
  end
  local function groupAllowed()
    local room=storage.BotServerChannel
    return type(room)=='string' and room:match('%S')~=nil and room~='Slegna1324'
  end
  local relayToggle=pushWindow.naviRelay
  local groupToggle=pushWindow.naviGroup
  local function applyGroup()
    owner.navi.setPeers(config.naviGroup and '' or config.naviPeers)
    owner.navi.setGroup(config.naviGroup==true and groupAllowed())
    input:setEnabled(config.naviGroup~=true)
    groupToggle:setChecked(config.naviGroup==true)
  end
  local configured=type(config.naviPeers)=='string' and config.naviPeers or ''
  owner.navi.setPeers(configured)
  input:setText(configured)
  applyGroup()
  relayToggle:setChecked(config.naviRelay==true)
  local saved=not savePairing
  local function commit(text,enabled)
    if not valid() then return false end
    local peersChanged=text~=(config.naviPeers or '')
    if not peersChanged and enabled==(config.naviRelay==true) then
      if not saved then saved=saveNaviSettings() end
      return saved
    end
    if peersChanged or not enabled then owner.relay.cancel() end
    config.naviPeers=text
    config.naviRelay=enabled
    if peersChanged then
      applyGroup()
    end
    saved=saveNaviSettings()
    return saved
  end
  groupToggle.onCheckChange=function(_,checked)
    if not valid() then return end
    local enabled=checked==true
    if enabled==(config.naviGroup==true) then return end
    owner.relay.cancel()
    config.naviGroup=enabled
    applyGroup()
    saved=saveNaviSettings()
    saveButton:setText(saved and 'Guardado' or 'Reintentar')
  end
  local function savePeers()
    local ok=commit(input:getText(),config.naviRelay==true)
    saveButton:setText(ok and 'Guardado' or 'Reintentar')
    return true
  end
  relayToggle.onCheckChange=function(_,checked)commit(input:getText(),checked==true)end
  tooltip(relayToggle,'Permite el relevo y las ordenes Ctrl+tecla.\nCada MC debe activar Push Max y este relevo. En modo grupo se reconocen por la clave privada de sala Navi.')
  saveButton.onClick=savePeers
  input.onTextChange=function()saveButton:setText('Guardar')end
  -- In OTClient the window dispatches Enter. A single-line TextEdit
  -- does not reliably dispatch its own onEnter in the embedded PvP panel.
  pushWindow.onEnter=function()if input:isFocused() then return savePeers()end end
  input.onEnter=savePeers
  input.onFocusChange=function(_,focused)
    if not focused and input:getText()~=(config.naviPeers or '') then savePeers()end
  end
  tooltip(input,'Escribe los nombres exactos de tus MCs separados por comas.\nCada MC debe incluir al otro. Pulsa Guardar para aplicar.')
  owner.updateNavi=function()
    if savePairing then
      savePairing=false
      if not saved then saved=saveNaviSettings() end
    end
    owner.navi.setGroup(config.naviGroup==true and groupAllowed())
    local job=owner.navi.hasPeers() and config.enabled and snapshot() or nil
    local outgoing
    if not owner.relay.isWorker() then
      outgoing=owner.relay.plan() or job and job.target and job
    end
    owner.navi.tick(outgoing)
    owner.relay.tick(job)
    local open=pushWindow:isVisible()
    local preview=(open or config.naviRelay) and owner.navi.preview()
    local own=preview and player and player:getPosition()
    local lane=6
    owner.relayNear=own and distance(own,preview.from)<=lane and not equal(own,preview.dest) or false
    if not open then return end
    local label='Sin compañeros Navi'
    if config.naviGroup then
      if not groupAllowed() then label='Configura una clave privada en Navi'
      elseif not socket() then label='Navi desconectado'
      elseif not config.enabled then label='Grupo Navi: activa Push Max'
      elseif not config.naviRelay then label='Grupo Navi: activa el relevo'
      else label='Buscando MCs con tu clave Navi' end
    end
    if owner.navi.hasPeers() then
      if not socket() then label='Navi desconectado'
      elseif not config.naviRelay then label='Navi listo · Relevo OFF'
      else label=owner.relay.label()~='' and owner.relay.label() or 'Navi listo · Relevo ON' end
      if config.naviGroup then label=label..' ('..owner.navi.peerCount()..' MCs)' end
      if preview and owner.relay.label()=='' then label=preview.sender..': '..preview.target end
    end
    if status:getText()~=label then status:setText(label) end
  end
end
-- markers:begin
-- Tile labels: PUSH1 where the target stands, PUSH2.. its planned steps, DEST.
-- R151: a target walking by itself onto its own route put two labels on one
-- tile, and clearing them in the wrong order left a PUSH1 behind on every step.
-- Now one label per tile, cleared newest first; if another script rewrote the
-- tile meanwhile, only our own line is taken out.
local function withoutLine(text,label)
  local lines,removed={},false
  for line in(tostring(text or'')..'\n'):gmatch('(.-)\n')do
    if not removed and line==label then removed=true else lines[#lines+1]=line end
  end
  return removed and table.concat(lines,'\n')or nil
end
local function clearMarkers()
  local marks=owner.markers or{}
  for i=#marks,1,-1 do
    local mark=marks[i]
    pcall(function()
      local tile=g_map.getTile(mark.pos)or mark.tile
      if not tile then return end
      local current=tile:getText()or''
      if current==mark.text then tile:setText(mark.before)
      else
        local rest=mark.label and withoutLine(current,mark.label)
        if rest then tile:setText(rest)end
      end
    end)
  end
  owner.markers={};owner.markerSignature=nil
end
owner.clearMarkers=clearMarkers
-- Labels left on the map by earlier versions: once at load, take out only the
-- lines that read exactly PUSH<n> (other scripts' texts stay as they are).
pcall(function()
  if type(g_map.getTiles)~='function'then return end
  for z=0,15 do
    local ok,tiles=pcall(g_map.getTiles,z)
    for _,tile in ipairs(ok and type(tiles)=='table'and tiles or{})do
      local text=type(tile.getText)=='function'and tile:getText()
      if type(text)=='string'and text:find('PUSH',1,true)then
        local lines,changed={},false
        for line in(text..'\n'):gmatch('(.-)\n')do
          if line:match('^PUSH%d+$')then changed=true else lines[#lines+1]=line end
        end
        if changed then tile:setText(table.concat(lines,'\n'))end
      end
    end
  end
end)
refreshMarkers=function()
  if not valid()then clearMarkers();return end
  local remote=config.enabled and owner.remotePreview and owner.remotePreview()
  local job=not remote and config.enabled and engine.job or nil
  local preview=not remote and not job and owner.navi and owner.navi.preview()
  if not remote and not job and not preview then clearMarkers();return end
  local wanted,used={},{}
  local function add(p,text)
    local k=p.x..','..p.y..','..p.z
    if used[k]then return end
    used[k]=true;wanted[#wanted+1]={pos=p,text=text}
  end
  if job or remote then
    local target=job and creature(job.id)
    local from=remote and (remote.visible or remote.from) or target and target:getPosition()
    local route=remote and remote.route or job and job.route
    local dest=(remote or job).dest
    if from and (route or remote) and not equal(from,dest)then
      add(from,'PUSH1')
      -- Walking along its route, the target already left the tiles before it behind.
      local first=1
      if route then
        for i,p in ipairs(route)do if equal(p,from)then first=i+1 end end
        if not remote or first>1 or equal(from,remote.from) then
          local n=1
          for i=first,#route do
            local p=route[i]
            if equal(p,dest)or #wanted>=31 then break end
            n=n+1;add(p,'PUSH'..n)
          end
        end
      end
    end
    add(dest,'DEST')
  else
    add(preview.dest,'NAVI DEST')
    add(preview.from,'NAVI OBJ')
  end
  local signature=remote and 'mc:'..remote.number or job and tostring(job.number) or 'navi:'..preview.sender..':'..preview.target
  for _,mark in ipairs(wanted)do signature=signature..'|'..mark.pos.x..','..mark.pos.y..','..mark.pos.z..':'..mark.text end
  if owner.markerSignature==signature then return end
  clearMarkers();owner.markerSignature=signature
  for _,mark in ipairs(wanted)do
    local tile=g_map.getTile(mark.pos)
    if tile and type(tile.getText)=='function'and type(tile.setText)=='function'then
      local before=tile:getText()or''
      local text=before==''and mark.text or before..'\n'..mark.text
      tile:setText(text)
      owner.markers[#owner.markers+1]={pos={x=mark.pos.x,y=mark.pos.y,z=mark.pos.z},text=text,before=before,label=mark.text,tile=tile}
    end
  end
end
-- markers:end
-- chase-hold:begin
-- During a push the chase mode belongs to Push Max. While the target walks by
-- itself the server follows it for us ("seguir": no round trip per step) and
-- Push Max sends no steps of its own. Otherwise "no seguir", so the server never
-- walks against the planned steps. Same contract as Antitrap: remember the
-- player's mode once, and give it back only if the mode is still the one Push
-- Max left, online, and no emergency owns movement.
local function chaseBlocked()
  local safety=TargetBot and TargetBot.Antitrap
  if safety and type(safety.ownsMovement)=='function' and safety.ownsMovement() then return true end
  local flee=CaveBot and CaveBot.Flee
  return flee and type(flee.blocksCombat)=='function' and flee.blocksCombat()==true or false
end
local function holdChase(follow)
  if not g_game.getChaseMode or not g_game.setChaseMode then return end
  if chaseBlocked() then return end
  local ok,mode=pcall(g_game.getChaseMode)
  if not ok then return end
  if owner.chaseBefore==nil then owner.chaseBefore=mode end
  local wanted=follow and 1 or 0
  owner.chaseSet=wanted
  if mode~=wanted then pcall(g_game.setChaseMode,wanted) end
end
local function restoreChase()
  if owner.chaseBefore==nil or chaseBlocked() then return end
  if g_game.isOnline and not g_game.isOnline() then return end
  if g_game.getChaseMode and g_game.setChaseMode then
    local ok,mode=pcall(g_game.getChaseMode)
    if ok and mode==(owner.chaseSet or 0) and mode~=owner.chaseBefore then pcall(g_game.setChaseMode,owner.chaseBefore) end
  end
  owner.chaseBefore=nil;owner.chaseSet=nil
end
owner.restoreChase=restoreChase
-- R151: Push Max never attacks (an attack can give a skull). A target that walks
-- away is followed with your own steps; the server chase ("seguir") is used only
-- while you yourself attack that player.
local function syncChase()
  -- While the job waits for the target to come back, your own chase mode is yours.
  if valid() and config.enabled and owner.relay.isRemoteCoordinator() then
    holdChase(false)
  elseif valid() and config.enabled and engine.job and not(engine.isParked and engine.isParked()) then
    holdChase(engine.wantsChase and engine.wantsChase())
  else restoreChase() end
end
-- chase-hold:end
local executing=false
tick=function()
  if owner.relay then owner.relay.beforeMove() end
  syncHealPause()
  syncChase()
  if not valid() or executing then return end
  -- Switched off in the middle of a push: its labels go too.
  if not config.enabled then refreshMarkers();return end
  syncItemTurn()
  observeItemConsumption()
  if itemTurn.lastAt and itemTurn.loggedSerial~=itemTurn.serial and engine.job and time()>=itemTurn.lastAt
    and time()-itemTurn.lastAt<=300 then
    itemTurn.loggedSerial=itemTurn.serial
    local d=itemTurn.lastDecision
    consoleLog('info','Item durante Push Max','id='..tostring(itemTurn.lastId)..' | origen='..tostring(itemTurn.lastSource)
      ..' | motivo='..tostring(itemTurn.lastSource=='HealBot'and itemTurn.lastReason or itemTurn.lastSource~='Objeto externo'and itemTurn.lastCooperativeReason or 'Uso externo observado')
      ..' | pendiente='..tostring(engine.pending and engine.pending.action or 'ninguno')
      ..(d and d.at==itemTurn.lastAt and ' | HP='..tostring(d.hp)..'% MP='..tostring(d.mp)..'%'or ''))
  end
  if armItemWake then armItemWake()end
  if CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat()then engine.cancel('Prioridad Huida PvP');refreshMarkers();return end
  local priorJob=engine.job
  local priorPending,priorSide=engine.pending,engine.side
  executing=true
  local ok,err=pcall(engine.tick)
  executing=false
  -- The tick may have just seen the target start or stop walking.
  syncChase()
  if not ok then
    engine.cancel('Error en Push Max')
    if warn then warn('Push Max: '..tostring(err)) end
  elseif priorJob and not engine.job then
    local drain=math.max(time()+200,priorPending and priorPending.deadline or 0,priorSide and priorSide.deadline or 0)
    owner.relay.engineStopped(priorJob.number,engine.status,drain)
  end
  refreshMarkers()
end
wake=function()
  if not valid() or owner.wakePending then return end
  owner.wakePending=true
  schedule(0,function()
    owner.wakePending=false
    if valid()then
      tick()
      local f=CaveBot and CaveBot.Flee
      if fleeJob()and f.wake then f.wake()end
    end
  end)
end
-- One logical deadline wake per owner; extensions reuse it and re-arm only
-- after it fires. The 50 ms observer remains a recovery path, not a busy loop.
armItemWake=function()
  if not valid()or not(fleeJob()or config.enabled and engine.job)or owner.itemWakeAt then return end
  local n=syncItemTurn()
  local due
  if fleeJob()and n<itemTurn.reservedUntil then due=itemTurn.reservedUntil end
  if n<itemTurn.foreignUntil then
    due=math.min(due or itemTurn.foreignUntil,itemTurn.foreignUntil)
    local firstCheck=(itemTurn.lastAt or n)+confirmedItemSpacing()
    if n<firstCheck then due=math.min(due,firstCheck)end
  end
  if itemTurn.yieldUntil and n<itemTurn.yieldUntil then due=math.min(due or itemTurn.yieldUntil,itemTurn.yieldUntil)end
  if not due then return end
  owner.itemWakeAt=due
  schedule(math.max(1,math.ceil(due-n)),function()
    owner.itemWakeAt=nil
    if valid()then
      if fleeJob()then local f=CaveBot.Flee;if f.wake then f.wake()end
      elseif config.enabled and engine.job then tick()end
    end
  end)
end
local api={}
api.experimentalDistanceFire=true
PushMax=api
function api.isOn()return valid() and config.enabled==true end
function api.setOn(value)
  if not valid() then return end
  config.enabled=value~=false;ui.title:setOn(config.enabled)
  if not config.enabled then owner.relay.cancel();engine.cancel('Push Max apagado') end
end
function api.setOff()api.setOn(false)end
function api.toggle()api.setOn(not api.isOn())end
function api.cancel(reason)
  if valid()then owner.relay.cancel();engine.cancel(reason or 'Cancelado')end
end
function api.start(id,p,inputAt)
  if not api.isOn() or not owner.relay.manualAvailable() then return false end
  if CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat()then return false end
  if not owner.selection or owner.selection.id~=id then
    if not remember(creature(id),'api') then return false end
  end
  local started=engine.start(id,p,inputAt);if started then wake()end;return started
end
-- R155: destination for a player who is away; the push starts when it is back on your floor.
function api.arm(id,p)
  if not api.isOn() or not engine.arm or not owner.relay.manualAvailable() then return false end
  if CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat()then return false end
  local armed=engine.arm(id,p);if armed then wake()end;return armed
end
function api.holdsRelayLane()
  return valid() and config.enabled and config.naviRelay and
    (owner.relay.isWorker() or owner.relay.plan()~=nil or owner.relayNear==true) and
    not(CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat())
end
function api.ownsMovement()
  -- A job waiting for its target to come back (stairs) moves nothing.
  return api.holdsRelayLane() or valid()and config.enabled and engine.job~=nil and not engine.isParked()
    and not(CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat())
end
function api.noteHealing(id)
  if not valid()then return false end
  local n=syncItemTurn()
  -- Legacy callers did not distinguish speech from an item. Honor this hint
  -- only inside an already observed item's margin; never add a spell delay.
  if not itemTurn.lastAt or n<itemTurn.lastAt or n-itemTurn.lastAt>100 or n>=itemTurn.foreignUntil
    or not itemTurn.lastId or itemTurn.lastId<=100 or id~=nil and tonumber(id)~=itemTurn.lastId
    or not healingUrgent()then return false end
  owner.healUntil=math.max(owner.healUntil or 0,itemTurn.foreignUntil)
  return true
end
function api.isCoordinatingItems()return coordinatingItems()end
-- When rune `id` can go out on this server (shared exhaust of every module's runes).
function api.runeReadyAt(id)if not valid()then return 0 end return runeWaitUntil(id,time(),true)end
-- 'fire' is the Huida PvP option "Fire Field contra antipush": the flee decides when it is on.
local fleeActions={push=true,destroy=true,disintegrate=true,fire=true,monster=true}
function api.fleeItemReady(action,paired)
  if not valid()or not fleeJob()then return true end
  if not fleeActions[action]then return false,'Accion de huida no permitida'end
  if not paired and time()<itemTurn.reservedUntil then armItemWake();return false,'Espacio tras runa de huida'end
  return actionReady(action,paired==true and action=='push')
end
function api.performFleeItem(action,fn,...)
  if not valid()or not fleeJob()or type(fn)~='function'then return false end
  if action=='push'or not fleeActions[action]then return false end
  return pushRequest(action,fn,...)
end
-- Flee runes in the rune clock (R149): the same server exhaust as every module's runes.
-- Logged like another module's rune, so Push Max never retries or confirms them itself.
function api.fleeRuneReadyAt(id)
  if not valid()or not tonumber(id)then return 0,false end
  return runeWaitUntil(tonumber(id),time(),true),true
end
function api.noteFleeRune(id,action)
  if not valid()or not tonumber(id)then return false end
  return runeUsed(tonumber(id),time(),false,'huida '..tostring(action))~=nil
end
function api.fleeItemState()syncItemTurn();return itemTurn.serial,itemTurn.lastAt,itemTurn.foreignUntil end
local function fleeFireBlocked(source,id)
  local f=CaveBot and CaveBot.Flee
  return f and f.blocksCombat()and(source=='Fire Bomb'or tonumber(id)==3188 or tonumber(id)==3192)
end
function api.allowScriptItem(source,id,healing)
  if fleeFireBlocked(source,id)then return false,'Huida sin Fire Field'end
  if not coordinatingItems()then return true end
  -- Self-heal items (flag true) wait for the push; ally heals ('urgent') and protection items do not.
  if healing==true and blockingHealItems()then
    itemTurn.stats.healBlocked=(itemTurn.stats.healBlocked or 0)+1
    return false,'Push Max: curacion en pausa durante el push'
  end
  source=tostring(source or 'Script'):sub(1,40)
  local n=syncItemTurn()
  local urgent,reason,hp,mp=healingUrgent()
  urgent=healing==true and urgent or healing=='urgent'or healing=='protection'
  local pending=conflictingItemPending()
  local function decision(allowed,why)
    itemTurn.lastDecision={at=n,id=id,source=source,allowed=allowed,reason=why,hp=hp,mp=mp,pending=pending}
    if allowed then itemTurn.granted={id=id,source=source,at=n,urgent=urgent,reason=why,hp=hp,mp=mp}end
    return allowed
  end
  if urgent then return decision(true,healing=='urgent'and 'Curacion urgente de aliado'or healing=='protection'and 'Proteccion urgente de escudo'or reason)end
  local registered=requestEmitter(source,n)
  local selected=nextEmitter(n)
  if registered and selected and selected.source==source and not pending and n>=itemTurn.foreignUntil
    and(n>=itemTurn.reservedUntil or n-itemTurn.waitSince>=ITEM_TURN_AFTER)then
    return decision(true,'Hueco entre intentos')
  end
  itemTurn.stats.deferred=itemTurn.stats.deferred+1
  if wake then wake()end
  return decision(false,pending and 'Esperando confirmacion de '..pending or 'Turno protegido del push/objeto')
end
function api.allowHealItem(id)return api.allowScriptItem('HealBot',id,true)end
-- Explicit cooperation by the calling script. Never wrap global client APIs
-- or retain callbacks/targets to execute a stale action after the turn changes.
function api.performItem(source,id,healing,fn,...)
  if type(fn)~='function'then return false end
  if type(id)~='number'and id and type(id.getId)=='function'then
    local ok,value=pcall(id.getId,id);id=ok and value or nil
  end
  if fleeFireBlocked(source,id)then return false,'Push Max: turno pendiente'end
  if not coordinatingItems()then return fn(...)end
  source=tostring(source or 'Script'):sub(1,40)
  if not api.allowScriptItem(source,id,healing)then return false,'Push Max: turno pendiente'end
  local granted=itemTurn.granted
  local previous=owner.itemDispatch
  if previous and not(granted and granted.urgent)then return false,'Push Max: turno pendiente'end
  local context={source=source,id=id,urgent=granted and granted.urgent==true,reason=granted and granted.reason}
  owner.itemDispatch=context
  local ok,value,detail=pcall(fn,...)
  owner.itemDispatch=previous
  if ok and value~=false then
    if not context.noted or itemTurn.lastSource==source then itemTurn.lastCooperativeReason=granted and granted.reason or 'Hueco entre intentos'end
    if not context.noted then noteItemRequest(id,source,context.urgent)end
  end
  if not ok then error(value)end
  return value,detail
end
function api.noteHealItem(id,before)
  if not valid()then return end
  id=tonumber(id);local urgent,reason=healingUrgent()
  local granted=itemTurn.granted
  if granted and granted.source=='HealBot'and granted.at==time()and granted.id==id and granted.urgent then urgent,reason=true,granted.reason end
  itemTurn.lastReason=reason
  noteItemRequest(id,'HealBot',urgent)
  local n,job=syncItemTurn()
  local used=type(before)=='table'and tonumber(before.used)or nil
  if job and not urgent and not itemTurn.overlap and used and used>=0 and used%1==0 then
    itemTurn.proof={id=id,used=used,serial=itemTurn.serial,job=job.number,notBefore=n+confirmedItemSpacing()}
    observeItemConsumption()
  end
end
function api.getStatus()
  local out=engine.snapshot()
  syncItemTurn()
  out.itemCoordination={routineTurnAfterMs=ITEM_TURN_AFTER,pendingItemExclusive=true,spacingMs=itemSpacing(),reservedUntil=itemTurn.reservedUntil,
    foreignUntil=itemTurn.foreignUntil,waitSince=itemTurn.waitSince,lastSource=itemTurn.lastSource,
    confirmedSpacingMs=confirmedItemSpacing(),lastSavedMs=itemTurn.lastSavedMs,turnUntil=itemTurn.yieldUntil,
    lastItemId=itemTurn.lastId,lastReason=itemTurn.lastSource=='HealBot'and itemTurn.lastReason or itemTurn.lastCooperativeReason,cooperativeEmitters=true,maxEmitters=16,spellSignalsDoNotPause=true,
    stats={deferred=itemTurn.stats.deferred,requests=itemTurn.stats.requests,urgent=itemTurn.stats.urgent,earlyConfirmed=itemTurn.stats.earlyConfirmed}}
  local waiting=0;for _ in pairs(itemTurn.emitters or{})do waiting=waiting+1 end
  out.itemCoordination.waitingEmitters=waiting;out.itemCoordination.selectedSource=itemTurn.selectedSource
  if itemTurn.lastDecision then
    out.itemCoordination.lastDecision={};for k,v in pairs(itemTurn.lastDecision)do out.itemCoordination.lastDecision[k]=v end
  end
  out.manualTraceAvailable=owner.manualTraceAvailable==true
  if owner.manualSample then
    out.manualDrag={}
    for k,v in pairs(owner.manualSample)do
      out.manualDrag[k]=type(v)=='table' and {x=v.x,y=v.y,z=v.z} or v
    end
  end
  if owner.selection then
    local who,reason=playerTarget(creature(owner.selection.id))
    out.selection={id=owner.selection.id,name=owner.selection.name,at=owner.selection.at,source=owner.selection.source,
      available=who~=nil,reason=reason}
  end
  if owner.input then
    out.input={key=owner.input.key,at=owner.input.at,outcome=owner.input.outcome,
      source=owner.input.source,target=owner.input.target,reason=owner.input.reason}
  end
  return out
end
function api.dispose()
  if type(vBot)=='table' and owner.healPauseValue and vBot.pauseHealItemsUntil==owner.healPauseValue then vBot.pauseHealItemsUntil=0 end
  owner.healPauseValue=nil
  if owner.relay then owner.relay.cancel() end
  if owner.navi then owner.navi.close() end
  clearMarkers()
  if owner.restoreManualDrop then owner.restoreManualDrop()end
  if not owner.active then return end
  owner.active=false
  if root._rinoPushMax==owner then root._rinoPushMax=nil end
  clearSelection();engine.cancel('Recarga del bot')
  pcall(restoreChase)
  if owner.observer and owner.observer.setOff then pcall(owner.observer.setOff,owner.observer) end
  if owner.window then pcall(function()
    if not owner.window:isDestroyed() then owner.window:destroy() end
  end)end
end
owner.dispose=api.dispose
-- Compare a real native drag with bot requests. Delegate the existing handler
-- exactly once; never synthesize input or resend a manual request.
local function observeManualDrag()
  local sample=owner.manualSample
  if not sample or sample.result~='pending' then return end
  local who=playerTarget(creature(sample.target));local p=who and who:getPosition()
  if p and not equal(p,sample.from) then
    sample.result=equal(p,sample.to) and 'observed' or 'moved elsewhere'
  elseif not who then sample.result='target unavailable'
  elseif time()-sample.sentAt>=2500 then sample.result='timeout' end
  if sample.result~='pending' then
    sample.observedAt=time();sample.elapsedMs=math.max(0,time()-sample.sentAt)
    consoleLog('info','Arrastre manual / '..sample.result,tostring(sample.elapsedMs)..' ms | reloj executor | bot previo pendiente='..tostring(sample.botWasPending))
  end
end
local function mapPanel()
  local interface=modules and modules.game_interface
  if interface and type(interface.getMapPanel)=='function' then
    local ok,map=pcall(interface.getMapPanel)
    if ok and (type(map)=='table' or type(map)=='userdata') then return map end
  end
end
do
  local map=mapPanel();local original=map and map.onDrop
  if type(original)=='function' and type(map.getTile)=='function' then
    local wrapped
    wrapped=function(self,widget,mousePos,...)
      local candidate
      if valid() then
        pcall(function()
          local who=playerTarget(widget and widget.currentDragThing)
          local tile=self:getTile(mousePos);local from=who and who:getPosition();local to=tile and tile:getPosition()
          if who and from and to and not equal(from,to) then
            candidate={target=who:getId(),from={x=from.x,y=from.y,z=from.z},to={x=to.x,y=to.y,z=to.z},
              sentAt=time(),result='pending',botWasPending=engine.pending~=nil}
          end
        end)
      end
      local function finish(...)
        local accepted=...
        if valid() and accepted==true and candidate then
          pcall(function()
            owner.manualSample=candidate;engine.cancel('Arrastre manual')
            consoleLog('info','Arrastre manual / accepted','Reloj executor | bot previo pendiente='..tostring(candidate.botWasPending))
            observeManualDrag()
          end)
        end
        return ...
      end
      return finish(original(self,widget,mousePos,...))
    end
    map.onDrop=wrapped
    owner.restoreManualDrop=function()
      pcall(function()
        local current=mapPanel()
        if current==map and current.onDrop==wrapped then current.onDrop=original end
      end)
    end
    owner.manualTraceAvailable=true
  end
end
ui.title:setOn(config.enabled==true)
ui.title.onClick=function()api.toggle()end
ui.push.onClick=function()if valid()then pushWindow:show();pushWindow:raise();pushWindow:focus()end end
local keyHeld
local function splitPushKey(value)
  local base=tostring(value or ''):match('^%s*(.-)%s*$')
  local mod={}
  while true do
    local prefix,rest=base:match('^([^+]+)%+(.*)$')
    prefix=prefix and prefix:lower()
    if prefix=='control' then prefix='ctrl' end
    if prefix~='ctrl' and prefix~='alt' and prefix~='shift' then break end
    mod[prefix]=true;base=rest
  end
  return base,mod
end
local function pushShortcut(key)
  local pressed,mod=splitPushKey(key)
  local assigned,wanted=splitPushKey(config.pushMaxKey)
  if assigned=='' or pressed:lower()~=assigned:lower() or mod.alt~=wanted.alt or mod.shift~=wanted.shift then return end
  if not mod.ctrl and g_keyboard and type(g_keyboard.isCtrlPressed)=='function' then
    local ok,ctrl=pcall(g_keyboard.isCtrlPressed)
    mod.ctrl=ok and ctrl==true
  end
  if wanted.ctrl and not mod.ctrl then return end
  return assigned,mod.ctrl==true
end
local rejectionText={['no-selection']='Sin jugador seleccionado', ['not-player']='El objetivo no es un jugador',
  self='No puedes empujarte', ['not-visible']='Objetivo fuera de vista', ['other-floor']='Objetivo en otro piso',
  dead='Objetivo no disponible', ['invalid-creature']='Objetivo no disponible',['identity-changed']='Identidad del jugador no coincide'}
local function reject(text,reason,preserveJob)
  owner.input.outcome='rejected';owner.input.reason=reason
  if not preserveJob then engine.cancel(text) end
  if type(info)=='function' and (not owner.lastNoticeAt or time()<owner.lastNoticeAt or time()-owner.lastNoticeAt>=1000) then
    owner.lastNoticeAt=time();pcall(info,'Push Max: '..text)
  end
end
onKeyDown(function(key)
  if not valid() then return end
  if KeyCapture and KeyCapture.active() then return end
  if key=='Escape' or key=='Esc' then api.cancel('Escape');return end
  local base,remoteOnly=pushShortcut(key)
  if not base or keyHeld then return end
  owner.input={key=tostring(key),at=time(),outcome='received'}
  consoleLog('info','Tecla recibida: '..tostring(key))
  if RinoLab then RinoLab.dirty=true end
  if not api.isOn() then reject('Push Max apagado','disabled');return end
  if not owner.relay.manualAvailable() then
    owner.input.outcome='relay'
    if type(info)=='function'then pcall(info,'Push Max: ya hay un MC al mando. Escape cancela el relevo.')end
    return
  end
  if pushWindow:isVisible() and
    (pushWindow.hotkey:isFocused() or pushWindow.naviPeers:isFocused()) then
    owner.input.outcome='editing-shortcut';return
  end
  keyHeld=base
  local who,source,reason=resolvePlayer()
  owner.input.source=source
  local tile=getTileUnderCursor()
  if remoteOnly then
    if not who then reject(rejectionText[reason] or 'Objetivo no disponible',reason,true);return end
    local dest=tile and tile:getPosition()
    if distance(who:getPosition(),dest)>12 then
      reject('Apunta al destino en el mismo piso, hasta 12 SQM del objetivo','invalid-destination',true)
      return
    end
    local sent,why=owner.relay.delegate(who:getName(),dest,engine.job and engine.job.number)
    if sent then
      owner.input.target=who:getId();owner.input.outcome='delegated';refreshMarkers()
    else
      reject(why or 'No se pudo enviar el empuje a tus MCs','navi-not-ready',true)
    end
    return
  end
  if not who then
    -- The player is away (stairs, out of view): the destination waits for it and the push
    -- starts as soon as it is back on your floor (R155). With a job already waiting, a new
    -- tile moves its destination; an invalid tile keeps the one it had.
    local away=awaySelection()
    local parked=engine.isParked()
    if away or parked then
      local id=away and away.id or engine.job.id
      local name=away and away.name or owner.selection and owner.selection.name or 'el objetivo'
      local armed=tile and api.arm(id,tile:getPosition())
      if armed then
        owner.input.target=id;owner.input.outcome='armed';refreshMarkers()
        if type(info)=='function' then pcall(info,'Push Max: destino guardado, empieza cuando vuelva '..tostring(name))end
      elseif parked then
        owner.input.outcome='kept';refreshMarkers()
        if type(info)=='function' then pcall(info,'Push Max: destino guardado, esperando que vuelva')end
      elseif not tile then reject('Apunta a una casilla del mapa','no-tile')
      else reject(engine.status,'invalid-destination')end
      return
    end
    reject(rejectionText[reason] or 'Objetivo no disponible',reason);return
  end
  owner.input.target=who:getId()
  if not tile then reject('Apunta a una casilla del mapa','no-tile');return end
  if api.start(who:getId(),tile:getPosition(),owner.input.at) then owner.input.outcome='started'
  else reject(engine.status,'invalid-destination')end
end)
if onKeyUp then onKeyUp(function(key)
  if not valid() or not keyHeld then return end
  local base=splitPushKey(key)
  if base:lower()==keyHeld:lower() then keyHeld=nil end
end) end
owner.observer=macro(50,function()
  if not valid() then return end
  observeManualDrag()
  if keyHeld and g_keyboard and type(g_keyboard.isKeyPressed)=='function' then
    local ok,down=pcall(g_keyboard.isKeyPressed,keyHeld)
    if ok and not down then keyHeld=nil end
  end
  tick()
  owner.updateNavi()
end)
-- R158: someone stepping off (or onto) the destination wakes the push at once, so a teammate
-- who moves away lets the last push go out the same frame.
local function nearDest(p)
  local dest=engine.job and engine.job.dest
  return type(p)=='table' and dest~=nil and p.z==dest.z and distance(p,dest)<=1
end
onCreaturePositionChange(function(who,newPos,oldPos)
  if valid() and owner.manualSample and who:getId()==owner.manualSample.target then observeManualDrag()end
    if not valid() or not engine.job then return end
    if who:getId()==engine.job.id then
      -- Process successive position notifications separately, before the next
      -- polling tick. Native callbacks may also fire synchronously inside send.
      if not executing and newPos and oldPos and newPos.z==oldPos.z and not equal(newPos,oldPos)
         and equal(who:getPosition(),newPos) then tick() end
      if engine.job then wake() end
    elseif nearDest(newPos) or nearDest(oldPos) then wake() end
end)
if type(onCreatureDisappear)=='function' then onCreatureDisappear(function(who)
  if not valid() or not engine.job then return end
  local ok,p=pcall(function()return who:getPosition()end)
  if ok and nearDest(p) then wake() end
end)end
onPlayerPositionChange(function()wake()end)
onAttackingCreatureChange(function(newCreature,oldCreature)
  if not valid() then return end
  if newCreature then
    local selected=remember(newCreature,'attack-event')
    if engine.job and (not selected or selected:getId()~=engine.job.id) then
      -- R154: target upstairs or back from there: a monster attacked keeps the destination.
      if engine.attackChanged then engine.attackChanged(selected~=nil) else engine.cancel('Cambio de objetivo') end
    end
  elseif oldCreature and not owner.selection and not owner.selectionCleared then
    -- A server attack cancellation can arrive before the push key (for example in protection).
    -- Keep only the actual selected ID, never an arbitrary spectator or a name-based replacement.
    remember(oldCreature,'last-attack-event')
  end
  wake()
end)
local function changedTile(tile,thing,added)
  if not valid() then return end
  local p=tile and tile.getPosition and tile:getPosition()
  if added and p and thing then pcall(noteItemAdd,p,thing) end
  if not engine.job then return end
  if added and p and thing and type(thing.getId)=='function' and engine.pending and engine.pending.action=='fire' then
    -- Any field appearing on the Fire Field's square is its result (fire ids differ by server/zone).
    local okField,fieldAdded=pcall(isField,thing)
    if okField and fieldAdded then engine.changed(p,'fire') end
  end
  -- R160: while a wall closes the route, a creature stepping anywhere on the floor does not
  -- restart the search (it did every tick in the user's log); the wall itself is an item.
  local creature=thing~=nil and type(thing.isCreature)=='function' and thing:isCreature()==true
  if not p or engine.job.waitingWall and p.z==engine.job.floor and not creature or distance(p,engine.job.dest)<=2
    or engine.pending and distance(p,engine.pending.to)<=1 or engine.side and equal(p,engine.side.to)then
    engine.changed(nil,creature and 'creature' or nil);wake()
  end
end
onAddThing(function(tile,thing)changedTile(tile,thing,true)end)
onRemoveThing(function(tile,thing)changedTile(tile,thing)end)
-- Spell speech/cooldown groups do not own the push or item/rune turns.
if type(onSpellCooldown)=='function'then onSpellCooldown(function()
  if valid()and engine.job then wake()end
end)end
if onGameEnd then onGameEnd(function()if valid()then clearSelection();api.cancel('Desconexion')end end)end
if onPlayerHealthChange then onPlayerHealthChange(function(percent)if valid()then sampleHealth(percent)end end)end
local function foreignItem(_,id)
  if valid()and(owner.pushDispatch or 0)==0 then
    local context=owner.itemDispatch
    if context then
      context.noted=true;itemTurn.lastCooperativeReason=context.reason or 'Hueco entre intentos'
      noteItemRequest(tonumber(id)or context.id,context.source,context.urgent)
    else noteItemRequest(tonumber(id),'Objeto externo',false)end
  end
end
if onUse then onUse(foreignItem)end
if onUseWith then onUseWith(foreignItem)end
local function itemResponse()
  if valid()and itemTurn.proof then wake()end
end
if onContainerUpdateItem then onContainerUpdateItem(itemResponse)end
if onTextMessage then onTextMessage(itemResponse)end
if onTextMessage then onTextMessage(function(_,text)
  if not valid()or not engine.pending or type(text)~='string'then return end
  local lower=text:lower()
  if lower:find('not possible',1,true)or lower:find('cannot move',1,true)or lower:find('cannot be moved',1,true)
    or lower:find('have to wait',1,true)or lower:find('exhaust',1,true)then
    consoleLog('warn','Mensaje durante '..engine.pending.action,text)
  end
  -- Generic "not possible" / exhaust text can belong to healing or another
  -- script. Only move-specific messages qualify as a short-lived push hint.
  -- "not enough room" / "out of reach" / "no way" are also answers to a move:
  -- retry at once instead of waiting out the whole confirmation window.
  local p=engine.pending
  if p.action=='push' and (lower:find('cannot move',1,true)or lower:find('cannot be moved',1,true)
    or lower:find('cannot push',1,true)or lower:find('not moveable',1,true)or lower:find('not movable',1,true)
    or lower:find('not enough room',1,true)or lower:find('out of reach',1,true)or lower:find('there is no way',1,true))then
    if engine.refused('push',text)then consoleLog('warn','Posible rechazo de push',text);wake()end
  end
end)end
-- Rune clock (R149): every rune answer, ours or another module's.
if onTextMessage then onTextMessage(function(_,text)
  if not valid()or type(text)~='string'then return end
  local lower=text:lower()
  if lower:find('exhaust',1,true)or lower:find('agotad',1,true)or lower:find('exaust',1,true)then
    local r=runeExhaustedText()
    if not r then return end
    consoleLog('warn','Runa rechazada por cansancio',runeName(r.id)..(r.mine and ''or ' (otro modulo)')..' | '..runeSummary())
    -- Not a failure of the push: the rune waits for the corrected time and goes again.
    if r.mine and engine.retryRune and engine.retryRune(r.at,text)then wake()end
  else runeFailedText(lower)end
end)end
-- Runes used by AttackBot, Hold MW or your hotkeys share the server's exhaust with Push Max.
-- An item of another module while our push waits in the server's queue cancels it there:
-- give the map a short grace, then send the push again if the target did not move.
local function itemInterrupt()
  local p=engine.pending
  if not p or p.action~='push'or type(engine.itemObserved)~='function'then return end
  local recovery,after=engine.itemObserved()
  if recovery then
    consoleLog('info','Push Max','Objeto de otro modulo con el push en cola: se reenvia si el objetivo no se movio')
    schedule(after,function()if valid()and engine.pending==p then tick()end end)
  end
end
if onUseWith then onUseWith(function(_,id)
  if not valid()or(owner.pushDispatch or 0)>0 then return end
  local n=time()
  if not runeUsed(id,n,false)then owner.otherUseAt=n end
  -- On TFS any use-with holds the next action about 1 s (timeBetweenExActions).
  owner.slotFreeAt=math.max(owner.slotFreeAt or 0,n+(tonumber(config.actionHoldMs)or 1000))
  itemInterrupt()
end)end
-- A plain use (food, coins) holds it less (timeBetweenActions, about 0.2 s).
if type(onUse)=='function'then onUse(function()
  if not valid()or(owner.pushDispatch or 0)>0 then return end
  owner.slotFreeAt=math.max(owner.slotFreeAt or 0,time()+200)
  itemInterrupt()
end)end
if type(onTalk)=='function'then onTalk(function(name)
  if not valid()then return end
  local ok,ownName=pcall(function()return player and player:getName()end)
  if ok and ownName and name==ownName then owner.lastOwnTalkAt=time()end
end)end
if type(onGroupSpellCooldown)=='function'then onGroupSpellCooldown(function(group,duration)
  if valid()then runeNative('group',group,duration);if engine.job then wake()end end
end)end
if type(onSpellCooldown)=='function'then onSpellCooldown(function(id,duration)
  if valid()then runeNative('spell',id,duration)end
end)end
if type(onTalk)=='function'then onTalk(function(name,_,_,text)
  if not valid()or not engine.job or type(text)~='string'then return end
  local ok,ownName=pcall(function()return player and player:getName()end)
  if not ok or not ownName or name~=ownName then return end
  local words=text:lower():gsub('^%s+',''):gsub('%s+$','')
  local prefix=words:match('^(%a+) ')
  if not words:match('^[a-z ]+$')then return end
  local isSpell=({utani=true,utamo=true,utito=true,utana=true,utura=true,utevo=true,
    exura=true,exana=true,exevo=true,exori=true,exani=true,exeta=true,exiva=true,
    exito=true,adevo=true,adori=true,adana=true,alito=true,alana=true})[prefix]
  if not isSpell and type(getSpellData)=='function'then
    local found,data=pcall(getSpellData,words)
    -- Lookup misses return false. Learned cooldowns can also associate a
    -- normal phrase with an icon; only explicit catalogue words validate it.
    isSpell=found and type(data)=='table'and type(data.words)=='string'and data.words:lower()==words
  end
  if not isSpell then return end
  if owner.lastSpellObservedAt and time()-owner.lastSpellObservedAt<100 then return end
  owner.lastSpellObservedAt=time()
  local p=engine.pending
  local detail=words:sub(1,60)..' | pendiente='..tostring(p and p.action or 'ninguno')
  if p then
    detail=detail..' | desde solicitud='..tostring(time()-p.at)..' ms'
    p.record.spellAfterRequest=words:sub(1,60)..' +'..tostring(time()-p.at)..' ms'
  end
  consoleLog('info','Spell propio observado',detail)
  if type(engine.spellObserved)=='function'then
    local recovery,after=engine.spellObserved()
    if recovery then schedule(after,function()
      if valid()and engine.pending==p then tick()end
    end)end
  end
  wake()
end)end
consoleLog('info','Modulo Push Max cargado','ON='..tostring(config.enabled)..' | tecla='..tostring(config.pushMaxKey)..' | spells validados | recuperacion cercana tras spell | cierre sin MW en PZ | visual PUSH/DEST')
