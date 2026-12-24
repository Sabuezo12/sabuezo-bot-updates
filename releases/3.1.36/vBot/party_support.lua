-- Native adapter for coordinated party buffs and short emergency assistance.
if HelperPartySupport and HelperPartySupport.dispose then pcall(HelperPartySupport.dispose)end
HelperPartySupport={}
local P=HelperPartySupport
dofile('/vBot/party_support_engine.lua')
dofile('/vBot/party_support_network.lua')
local E=HelperPartySupportEngine
local peers,confirmed,spellUntil,groupUntil,nativeSpellUntil={},{},{},{},{}
local pending,frame,engine,config,options,window,lastSocket
local actionUntil,lastMove,nextReport,reportKey,wasMoving=0,0,0,nil,false
local offenseUntil=0
local itemCount,network
local manaBlocked,healthBlocked,alive=false,false,true
local defaults={enabled=true,buffs=true,rescue=true,move=true,heal=true,taunt=true,manaItems=true,
 rescueHp=60,manaLow=25,minOwnHp=65,minOwnMp=35,maxRange=12,buffMana=60,manaItem=268,healthItems=false,healthItem=0}
local function clock()return tonumber(now)or 0 end
local function call(object,name,...)
 if not object or type(object[name])~='function'then return end
 local ok,value=pcall(object[name],...);if ok then return value end
end
local function method(object,name,...)
 if not object or type(object[name])~='function'then return end
 local ok,value=pcall(object[name],object,...);if ok then return value end
end
local function localPlayer()return call(g_game,'getLocalPlayer')or player end
local function ownName()return method(localPlayer(),'getName')or''end
local function percent(value)
 value=tonumber(value);if not value or value~=value or value<0 or value>100 then return end
 return math.floor(value+.5)
end
local function pos(value)
 if type(value)~='table'then return end
 local x,y,z=tonumber(value.x),tonumber(value.y),tonumber(value.z)
 if x and y and z and x==math.floor(x)and y==math.floor(y)and z==math.floor(z)and x>=0 and x<=65535 and y>=0 and y<=65535 and z>=0 and z<=15 then return{x=x,y=y,z=z}end
end
local function vocation(actor)
 -- Change 277: 8.60 sends no vocation; creatureVocation knows yours and Navi members'.
 local value=call(HelperClientCompat,'creatureVocation',actor) or method(actor,'getVocation')
 if HelperClientCompat and HelperClientCompat.baseVocation then value=call(HelperClientCompat,'baseVocation',value)end
 return({[1]='Knight',[11]='Knight',[2]='Paladin',[12]='Paladin',[3]='Sorcerer',[13]='Sorcerer',[4]='Druid',[14]='Druid',[5]='Monk',[15]='Monk'})[tonumber(value)]
end
local function party()return HelperPartyContext and HelperPartyContext.snapshot()or{inParty=false,members={},byName={}}end
local function serverReady()
 local state=call(BotServer,'getFollowStatus','')
 return BotServer and BotServer._websocket and state and state.enabled==true and state.connected==true
end
local function log(text)
 if RinoConsole and RinoConsole.log then pcall(RinoConsole.log,'action','Auto Party / Apoyo',text)end
end
local function blocked()
 local actor=localPlayer();local move=TargetBot and TargetBot.Movement
 local safety=TargetBot and TargetBot.Antitrap
 return not actor or method(actor,'getHealthPercent')==0 or call(g_game,'isDead')==true or
  call(HelperPause,'isPaused')==true or call(CaveBot and CaveBot.Flee,'blocksCombat')==true or
  call(CaveBot and CaveBot.WaitStamina,'isBlocking')==true or
  call(move,'isManual')==true or call(safety,'ownsMovement')==true or call(PushMax,'ownsMovement')==true or
  (type(isInPz)=='function'and isInPz())or call(g_game,'isOnline')==false
end
local function busy()
 local trip=options and options.trip and options.trip()
 return trip and trip.away==true or call(ComboFollowCombat,'isRestocking')==true or call(ComboFollowCombat,'isSupportBusy')==true or
  (CaveBot and CaveBot.BuySupplies and call(CaveBot.BuySupplies,'isActive'))or
  call(g_game,'isNpcTrading')==true or call(ComboFollowUse,'busyUntil')and clock()<call(ComboFollowUse,'busyUntil')or false
end
function P.enabled()
 if not alive or not options or not config or config.enabled~=true or options.paused and options.paused()then return false end
 return options.config.enabled==true or call(TargetBot and TargetBot.TeamHunt,'wantsSupport')==true
end
function P.noteAction(kind)
 actionUntil=math.max(actionUntil,clock()+(kind=='heal'and 450 or 250))
 if kind~='heal'or engine and engine.current and engine.current.critical then offenseUntil=math.max(offenseUntil,clock()+250)end
end
function P.blocksOffense()
 return P.enabled()and(clock()<offenseUntil or pending and pending.kind=='taunt'and clock()-pending.at<1000)or false
end
function P.ownsMovement()
 return P.enabled()and engine and engine.active(clock())and not blocked()and not busy()or false
end
function P.helpName()return engine and engine.name()or''end
-- Change 296: this character is attacked by a player (CaveBot.Flee): warn the party.
function P.alarm(attacker)
 if not network or type(network.alarm)~='function'then return false end
 local sent=network.alarm(attacker,pos(method(localPlayer(),'getPosition')))
 if sent then log('Alarma al equipo: '..tostring(attacker)..' me ataca; aviso a la party.')end
 return sent
end
-- Alarms already handled (member -> time of the alarm).
local alarmSeen={}
function P.isProtectedActivity(name,time)
 return P.enabled()and engine and engine.protected(name,time)or false
end
function P.targetPriority(actor)
 if not P.enabled()or not engine or method(actor,'isMonster')~=true then return 0 end
 return engine.targetPriority({monster=true,id=method(actor,'getId'),hp=method(actor,'getHealthPercent')or 0,pos=method(actor,'getPosition')},clock())
end
function P.healPriority(name)
 if not P.enabled()or not engine or not frame or clock()-frame.now>600 then return 0 end
 local ally=engine.healPlan(frame)
 return ally and E.key(ally.name)==E.key(name)and 200 or 0
end
-- The same plan for every creature of one healing tick (friend_healer asks per spectator).
function P.healPriorityFn()
 if not P.enabled()or not engine or not frame or clock()-frame.now>600 then return nil end
 local ally=engine.healPlan(frame)
 if not ally then return nil end
 local key=E.key(ally.name)
 return function(name) return E.key(name)==key and 200 or 0 end
end
function P.canSupportHeal()
 return P.enabled()and config.rescue~=false and config.heal~=false and not blocked()and not busy()
end
local function nativeMana(actor)
 local manaValue=tonumber(method(actor,'getMana'));local max=tonumber(method(actor,'getMaxMana'))
 if manaValue and max and max>0 then return percent(manaValue/max*100)end
 return percent(method(actor,'getManaPercent'))
end
local function receiveBuffs(sender,voc,records)
 local snap=party();local buff=E.buffs[voc]
 if not buff or not engine or type(records)~='table'or #records>1 then return end
 for _,record in ipairs(records)do
  local left=type(record)=='table'and tonumber(record.left)
  if left and record.w==buff.words and left>0 and left<=120 and type(record.names)=='table'and #record.names<=100 then
   local affected={};for _,name in ipairs(record.names)do if type(name)=='string'and snap.byName[E.key(name)]then affected[#affected+1]=name end end
   engine.confirmBuff(sender,voc,affected,clock()+left*1000,clock())
  end
 end
end
local function collect()
 local t=clock();local snap=party();local actor=localPlayer();local mine=pos(method(actor,'getPosition'))
 local asks={}
 for _,ask in ipairs(network and network.helpAsks and network.helpAsks(t)or{})do asks[E.key(ask.name)]=ask end
 local result={now=t,enabled=P.enabled(),inParty=snap.inParty==true,members={},monsters={},blocked=blocked(),busy=busy(),canMana=config.manaItems and not manaBlocked and(itemCount(config.manaItem)or 0)>20}
 for key,peer in pairs(peers)do if not snap.byName[key]or t<peer.at or t-peer.at>30000 then peers[key]=nil end end
 local visible={}
 for _,other in pairs(type(getSpectators)=='function'and getSpectators(false)or{})do
  if method(other,'isPlayer')then visible[E.key(method(other,'getName'))]=other
  elseif method(other,'isMonster')then
   result.monsters[#result.monsters+1]={monster=true,id=method(other,'getId'),hp=method(other,'getHealthPercent')or 0,pos=pos(method(other,'getPosition'))}
  end
 end
 for _,entry in ipairs(snap.members or{})do
  local key=E.key(entry.name);local other=visible[key]or(entry.self and actor)
  local peer=peers[key];if peer and(t<peer.at or t-peer.at>30000)then peer=nil end
  local fresh=peer and t>=(peer.mpAt or peer.at)and t-(peer.mpAt or peer.at)<=3500
  local position=other and pos(method(other,'getPosition'))or peer and t-(peer.posAt or peer.at)<=3500 and peer.pos
  local hp=other and percent(method(other,'getHealthPercent'))or peer and t-(peer.hpAt or peer.at)<=3500 and peer.hp
  local bandFresh=peer and peer.bandAt and t>=peer.bandAt and t-peer.bandAt<=30000
  local manaLow=bandFresh and peer.manaLow or false
  local real=entry.confirmed==true and(other==nil or entry.self or method(other,'isPartyMember')==true)
  -- Change 291: a fresh ask for help over Navi (count, health, position out of sight).
  local ask=asks[key]
  if ask and not entry.self then
   position=position or ask.p;hp=hp or ask.h
  end
  local m={name=entry.name,self=entry.self==true,confirmed=real,visible=other~=nil,creature=other,
   pos=position,hp=hp,mp=fresh and peer.mp or nil,voc=other and vocation(other)or peer and peer.voc,
   support=peer and peer.support==true,heal=peer and peer.heal,buffs=peer and peer.buffs,trip=peer and peer.trip,at=peer and peer.at or t,
   rescue=peer and peer.rescue,move=peer and peer.move,manaAid=peer and peer.manaAid,healthAid=peer and peer.healthAid,
   ready=peer and peer.ready,buffReady=peer and peer.buffReady,manaLow=manaLow,manaBand=bandFresh and peer.manaBand or nil,team=peer and peer.team,role=peer and peer.role,post=peer and peer.post,
   hostile=other and call(FriendHealer,'isHostilePartyMember',other)==true}
  if ask and not m.self then m.askedHelp=true;m.askedN=ask.n end
  if m.self then
   m.mp=nativeMana(actor)or 0;m.voc=vocation(actor);m.support=P.enabled();m.heal=config.rescue~=false and config.heal~=false and call(FriendHealer,'canPartyRescue')==true
   m.rescue=config.rescue;m.move=config.move
   m.manaAid=result.canMana
   m.healthAid=config.healthItems==true and not healthBlocked and(itemCount(config.healthItem)or 0)>20
   m.buffs=config.buffs;m.level=method(actor,'getLevel')or(type(level)=='function'and level())or 0
   local trip=options.trip and options.trip();m.trip=trip and trip.away==true;result.self=m
  end
  result.members[#result.members+1]=m
 end
 if not result.self then result.self={name=ownName(),hp=0,mp=0,pos=mine,level=0}end
 return result
end
local function validPeer(sender,message)
 if type(message)=='table'and message.v==2 and network then return network.receive(sender,message)end
 if type(sender)~='string'or #sender>80 or E.key(sender)==E.key(ownName())or type(message)~='table'or message.v~=1 then return end
 local snap=party();if not snap.inParty or not snap.byName[E.key(sender)]then return end
 local hp,mp,position=percent(message.h),percent(message.m),pos(message.p)
 if hp==nil or mp==nil or not position or not E.buffs[message.c]then return end
 local old=peers[E.key(sender)]
 if old and clock()>=old.at and clock()-old.at<300 then return end
 local peer={name=sender,hp=hp,mp=mp,pos=position,voc=message.c,support=message.s==true,
  heal=message.heal==true,buffs=message.buff~=false,trip=message.trip==true,at=clock(),rescue=message.r~=false,move=message.mv~=false,manaAid=message.mi==true}
 peer.mpAt=clock();peer.hpAt=clock();peer.posAt=clock()
 peers[E.key(sender)]=peer
 if type(message.bf)=='table'and #message.bf<=1 and engine then
  for _,record in ipairs(message.bf)do
   local buff=E.buffs[message.c];local left=type(record)=='table'and tonumber(record.left)
   if left and record.w==buff.words and left>0 and left<=120 and type(record.names)=='table'and #record.names<=100 then
    local affected={};for _,name in ipairs(record.names)do if type(name)=='string'and snap.byName[E.key(name)]then affected[#affected+1]=name end end
    engine.confirmBuff(sender,message.c,affected,clock()+left*1000,clock())
   end
  end
 end
end
P.receive=validPeer
P.helpLog={}
local function connect()
 if not serverReady()or not BotServer.listen then return end
 local socket=BotServer._websocket
 if lastSocket==socket then return end
 local ok,value=pcall(BotServer.listen,'helperPartySupport',function(sender,message)
  if alive and BotServer and BotServer._websocket==socket then validPeer(sender,message)end
 end)
 if ok and value~=false then lastSocket=socket end
end
local function publish(f)
 if not network then return end
 local buffs={}
 for words,record in pairs(confirmed)do
  local left=math.floor((record.untilAt-clock())/1000)
  if left>0 then buffs[#buffs+1]={w=words,left=left,names=record.names}end
 end
 network.update(f,call(TargetBot and TargetBot.TeamHunt,'meta')or{},buffs)
end
local function spellData(words)
 local ok,data=pcall(function()return getSpellData(words)end)
 if ok and type(data)=='table'and data.words==words then return data end
end
local function nativeCooldown(id,group)
 local deadline=group and groupUntil[id]or nativeSpellUntil[id]
 if deadline then return clock()<deadline end
 local cd=modules and modules.game_cooldown
 return cd and call(cd,group and'isGroupCooldownIconActive'or'isCooldownIconActive',id)==true
end
local function spellReady(plan)
 if pending or clock()<actionUntil or not frame or frame.blocked or frame.busy then return end
 if frame.self.level<(plan.level or 0)then return end
 local data=spellData(plan.words);local id=data and tonumber(data.id)
 if id and id<=0 then id=nil end
 if clock()<(spellUntil[plan.words]or 0)or id and nativeCooldown(id,false)then return end
 local groups=data and data.group or{[3]=2000}
 for key in pairs(groups)do local group=tonumber(key);if group and(clock()<(groupUntil[group]or 0)or nativeCooldown(group,true))then return end end
 local manaRequired=math.max(plan.mana or 0,data and tonumber(data.mana)or 0)
 if(method(localPlayer(),'getMana')or 0)<manaRequired then return end
 return true,id,data
end
local function confirmSpell()
 local action=pending;if not action or action.item then return end
 local t=clock();local cooldown=math.max(2000,tonumber(action.data and action.data.exhaustion)or 0,action.plan.cooldown or 0)
 spellUntil[action.plan.words]=t+cooldown
 if action.kind=='buff'then
  engine.confirmBuff(ownName(),frame.self.voc,action.plan.affected,t+action.plan.duration,t)
  engine.lastBuff[action.plan.words]=t+math.max(10000,cooldown)
  confirmed={[action.plan.words]={untilAt=t+action.plan.duration,names=action.plan.affected}}
  config.lastBuff={words=action.plan.words,voc=frame.self.voc,at=os.time(),names=action.plan.affected,cooldown=cooldown}
  reportKey=nil;nextReport=0
  log(action.plan.name..' confirmado para '..#action.plan.affected..' miembros.')
 end
 pending=nil
end
local function cast(plan,kind)
 local ready,id,data=spellReady(plan);if not ready then return false end
 pending={plan=plan,kind=kind,id=id,data=data,at=clock(),deadline=clock()+2000,mana=method(localPlayer(),'getMana')or 0}
 local ok,value=pcall(say,plan.words)
 if not ok or value==false then pending=nil;spellUntil[plan.words]=clock()+2000;return false end
 P.noteAction(kind);return true
end
P.pending=function()return pending end
itemCount=function(id)
 if type(getInventoryItemCount)=='function'then local ok,n=pcall(getInventoryItemCount,id);if ok and tonumber(n)then return tonumber(n)end end
 local item=type(findItem)=='function'and findItem(id)
 return item and tonumber(method(item,'getCount'))
end
local function tryPotion(ally,resource)
 local health=resource=='health'
 if(health and healthBlocked or not health and manaBlocked)or pending or clock()<actionUntil or not ally.creature then return false end
 local id=math.floor(tonumber(health and config.healthItem or config.manaItem)or 0);if id<100 or id>65535 then return false end
 local before=itemCount(id);if not before or before<=20 then return false end
 local function send()
  if not P.enabled()or blocked()or busy()or not HelperPartyContext.isMember(ally.name)or method(ally.creature,'isPartyMember')~=true then return false end
  if E.distance(method(localPlayer(),'getPosition'),method(ally.creature,'getPosition'))>1 then return false end
  pending={item=true,id=id,at=clock(),deadline=clock()+2500,mp=ally.mp,hp=ally.hp,resource=resource,name=ally.name,count=before,creature=ally.creature}
  if not health and network then network.beginItem(ally.name)end
  local ok,value
  if g_game.useInventoryItemWith then ok,value=pcall(g_game.useInventoryItemWith,id,ally.creature)
  else local item=findItem(id);if item then ok,value=pcall(g_game.useWith,item,ally.creature)end end
  if not ok or value==false then pending=nil;if health then healthBlocked=true;P.healthStatus='El cliente rechazo la pocion de vida.'else manaBlocked=true;P.manaStatus='El cliente rechazo el item.'end;return false end
  P.noteAction('item');return true
 end
 if PushMax and PushMax.performItem then return PushMax.performItem('Party Support',id,'urgent',send)end
 return send()
end
local function processPending()
 local action=pending;if not action then return end
 local t=clock()
 if action.item then
  local peer=peers[E.key(action.name)];local count=itemCount(action.id)
  if action.resource~='health'and network and t-action.at>=400 and t<action.deadline then network.requestMana(action.name,true)end
  local stamp=peer and(peer.mpAt or peer.at)
  local currentHp=action.resource=='health'and percent(method(action.creature,'getHealthPercent'))
  if action.resource=='health'and t>action.at and t-action.at<=2500 and HelperPartyContext.isMember(action.name)and method(action.creature,'isPartyMember')==true and currentHp and currentHp>action.hp and count and count<action.count then
   pending=nil;P.healthStatus='Vida a aliados: efecto confirmado.';actionUntil=math.max(actionUntil,t+1500);return
  end
  if action.resource~='health'and peer and peer.mp and stamp>action.at and stamp-action.at<=2500 and peer.mp>action.mp and count and count<action.count then
   pending=nil;P.manaStatus='Mana a aliados: efecto confirmado.';actionUntil=math.max(actionUntil,t+1500);return
  end
 elseif action.voice and(method(localPlayer(),'getMana')or action.mana)>=0 and(method(localPlayer(),'getMana')or action.mana)<action.mana then confirmSpell();return end
 if pending and t>=action.deadline then
  if action.item then
   if action.resource=='health'then healthBlocked=true;P.healthStatus='Vida a aliados sin confirmar; revisa el item.';log(P.healthStatus)
   else manaBlocked=true;P.manaStatus='Mana a aliados sin confirmar; detenido hasta revisar.';log(P.manaStatus)end
  else
   spellUntil[action.plan.words]=t+10000
   log(action.plan.words..' sin confirmar; no se da por aplicada la bonificacion.')
  end
  pending=nil
 end
end
local function step(plan)
 local actor=localPlayer();local t=clock()
 if not plan or not P.ownsMovement()or method(actor,'isWalking')==true then return end
 local ping=type(getPing)=='function'and tonumber(getPing())or 0
 if t-lastMove<math.max(200,math.min(1000,(ping or 0)*2+100))then return end
 local from=pos(method(actor,'getPosition'));if not from or E.distance(from,plan.pos)<=plan.precision then return end
 local move=TargetBot and TargetBot.Movement
 if not move or not move.pathSafe or not move.canStep or type(getPath)~='function'then return end
 local path=getPath(from,plan.pos,config.maxRange,{precision=plan.precision,ignoreNonPathable=false,ignoreCreatures=false,ignoreFields=false,allowUnseen=false})
 if type(path)~='table'or #path<1 or #path>config.maxRange or not move.pathSafe(from,path)then return end
 if not move.canStep(from,path[1])then return end
 local dest=move.destination(from,path[1]);local tile=g_map.getTile(dest)
 if not tile then return end
 for _,item in ipairs(method(tile,'getItems')or{})do if move.isDamageField and move.isDamageField(item)then return end end
 local adjacent=0;for _,monster in ipairs(frame.monsters)do if E.distance(dest,monster.pos)<=1 then adjacent=adjacent+1 end end
 local limit=frame.self.voc=='Knight'and 8 or(frame.self.voc=='Paladin'or frame.self.voc=='Monk')and 4 or 2
 if adjacent>limit then return end
 lastMove=t
 if type(safeBotWalk)=='function'then safeBotWalk(path[1])else g_game.walk(path[1],false)end
end
local function movement()
 local owns=P.ownsMovement()
 if owns and not wasMoving then
  call(TargetBot,'walkTo',nil);call(CaveBot,'resetWalking')
  call(AttackAlignment,'reset',true)
  if ComboFollowCombat and ComboFollowCombat.navigation then call(ComboFollowCombat.navigation,'stop','apoyo de party')end
  call(g_game,'cancelFollow');call(g_game,'stop')
 elseif not owns and wasMoving then
  -- Manual control and native safety always keep their current step.
  if not blocked()then call(TargetBot,'walkTo',nil);call(CaveBot,'resetWalking')end
 end
 wasMoving=owns
 if owns then
  local plan=engine.movePlan(frame);local ally=engine.current and engine.current.member
  if plan and frame.self.heal and ally and method(ally.creature,'canShoot')==false then plan.precision=1 end
  step(plan)
 end
end
function P.summary()
 if config and config.enabled~=true then return 'Apoyo apagado.'end
 if not party().inParty then return 'Esperando una party.'end
 if not P.enabled()then return 'Activa Auto Party o Teamhunt para usar el apoyo.'end
 return engine and engine.status or'Apoyo sin inicializar.'
end
function P.retryMana()manaBlocked=false;healthBlocked=false;P.manaStatus='Mana: pendiente de comprobar.';P.healthStatus='Vida: pendiente de comprobar.'end
function P.tick()
 if not alive or not engine then return end
 if not P.enabled()and call(TargetBot and TargetBot.TeamHunt,'wantsNetwork')~=true then engine.clear();pending=nil;frame=nil;wasMoving=false;peers={};if network then network.reset()end;return end
 connect();frame=collect();engine.update(frame);P.frame=frame
 -- Change 291: answer every fresh ask for help (I come / cannot and why).
 if network and network.helpAsks then
  for _,ask in ipairs(network.helpAsks(clock()))do
   local ok,why=engine.helpVerdict(ask.name,frame)
   local k=E.key(ask.name)
   if network.answerHelp(ask.name,ok,why)and P.helpLog[k]~=why then
    P.helpLog[k]=why;log('Pedido de ayuda de '..ask.name..' ('..ask.n..' monstruos): '..tostring(why))
   end
  end
 end
 -- Change 296: a teammate attacked by a player within 100 SQM (3 floors): leave too.
 if network and network.alarms then
  local mine=frame.self and frame.self.pos
  for _,alarm in ipairs(network.alarms(clock()))do
   local k=E.key(alarm.name)
   if alarmSeen[k]~=alarm.at then
    alarmSeen[k]=alarm.at
    local near=mine and alarm.p and math.abs(alarm.p.z-mine.z)<=3 and math.max(math.abs(alarm.p.x-mine.x),math.abs(alarm.p.y-mine.y))<=100
    local ok,why=false,'lejos de mi'
    if near then
     local flee=CaveBot and CaveBot.Flee
     if flee and type(flee.teamAlarm)=='function'then
      local done,result,reason=pcall(flee.teamAlarm,alarm.name,alarm.attacker)
      if done then ok,why=result,reason else why='error: '..tostring(result)end
     else why='sin Huida PvP'end
    end
    log('Alarma de '..alarm.name..': '..alarm.attacker..' lo ataca; '..tostring(why)..'.')
   end
  end
 end
 if not frame.inParty then pending=nil;confirmed={}end
 processPending();publish(frame)
 movement()
 if not P.enabled()or frame.blocked or frame.busy or not frame.inParty then return end
 if clock()<actionUntil then return end
 if FriendHealer and FriendHealer.tryPartyAreaRescue and FriendHealer.tryPartyAreaRescue()then return end
 local ally=engine.healPlan(frame)
 if ally and FriendHealer and FriendHealer.tryPartyRescue and FriendHealer.tryPartyRescue(ally.creature)then return end
 local taunt=engine.tauntPlan(frame)
 if taunt and cast(taunt,'taunt')then return end
 -- Change 294: exact mana where only the Navi band is known and the danger rule needs it (the
 -- network keeps at most one ask every 3 s per member).
 if network then for _,name in ipairs(engine.samples or{})do network.requestMana(name,false)end end
 local danger=engine.current and engine.current.member
 if danger and danger.manaLow and danger.mp==nil and danger.visible and E.distance(frame.self.pos,danger.pos)<=1 and config.manaItems and network then network.requestMana(danger.name,false)end
 local healthAlly=engine.healthPlan(frame)
 if healthAlly and tryPotion(healthAlly,'health')then return end
 local manaAlly=engine.manaPlan(frame)
 if manaAlly and tryPotion(manaAlly,'mana')then return end
 -- A prepared wave/beam is allowed to complete before a routine party buff.
 if AttackAlignment and AttackAlignment.getPlan and AttackAlignment.getPlan()then return end
 if FriendHealer and FriendHealer.holdsPriority and FriendHealer.holdsPriority()then return end
 if options.canSend and not options.canSend(clock())then return end
 local buff=engine.buffPlan(frame)
 if buff then cast(buff,'buff')end
end
if type(onSpellCooldown)=='function'then
 onSpellCooldown(function(id,duration)
  if tonumber(id)and tonumber(duration)then nativeSpellUntil[tonumber(id)]=clock()+tonumber(duration)end
  if pending and not pending.item and pending.id and tonumber(id)==pending.id then confirmSpell()end
 end)
end
if type(onGroupSpellCooldown)=='function'then
 onGroupSpellCooldown(function(id,duration)if tonumber(id)and tonumber(duration)then groupUntil[tonumber(id)]=clock()+tonumber(duration)end end)
end
onTalk(function(name,level,mode,text)
 if pending and not pending.item and E.key(name)==E.key(ownName())and type(text)=='string'and text:lower()==pending.plan.words then pending.voice=true end
end)
onTextMessage(function(mode,text)
 if not pending or type(text)~='string'then return end
 local lower=text:lower()
 if lower:find('you cannot use',1,true)or lower:find('only use this',1,true)or lower:find('not possible',1,true)or
  lower:find('not enough mana',1,true)or lower:find('do not know this spell',1,true)or lower:find('exhaust',1,true)then
  if pending.item then
   if pending.resource=='health'then healthBlocked=true;P.healthStatus='El servidor rechazo la pocion de vida.'
   else manaBlocked=true;P.manaStatus='El servidor no permite o rechazo dar mana con ese item.'end
  else spellUntil[pending.plan.words]=clock()+(lower:find('do not know',1,true)and 300000 or 10000)end
  pending=nil
 end
end)
function P.dispose()
 alive=false;pending=nil;peers={};if engine then engine.clear()end
 if window then pcall(function()window:destroy()end)end
end
function P.bind(value)
 options=value
 options.config.teamSupport=type(options.config.teamSupport)=='table'and options.config.teamSupport or{}
 config=options.config.teamSupport
 for key,v in pairs(defaults)do if config[key]==nil then config[key]=v end end
 config.rescueHp=math.max(20,math.min(90,tonumber(config.rescueHp)or 60))
 config.manaLow=math.max(5,math.min(80,tonumber(config.manaLow)or 25))
 config.maxRange=math.max(2,math.min(12,tonumber(config.maxRange)or 12))
 engine=E.new({config=config});P.engine=engine;P.config=config
 network=HelperPartySupportNetwork.new({now=clock,name=ownName,session=tostring(os.time())..':'..clock(),
  allowed=function()return alive and not(options.paused and options.paused())and(P.enabled()or call(TargetBot and TargetBot.TeamHunt,'wantsNetwork')==true)end,
  routing=function()
   local features=call(GameBotServerTransport,'serverFeatures')
   return serverReady()and features and features.v==2 and features.socket==BotServer._websocket
  end,
  send=function(topic,message)return BotServer.send(topic,message)end,
  size=function(message)return #json.encode(message)end,
  isMember=function(name)local snap=party();return snap.inParty and snap.byName[E.key(name)]~=nil end,
  sample=function()local actor=localPlayer();return{h=method(actor,'getHealthPercent'),m=nativeMana(actor),p=method(actor,'getPosition')}end,
  near=function(name)
   for _,m in ipairs(frame and frame.members or{})do if E.key(m.name)==E.key(name)then return m.visible and E.distance(frame.self.pos,m.pos)<=2 end end
   return false
  end,
  confirmNeeded=function(name)return pending and pending.item and E.key(pending.name)==E.key(name)and clock()<pending.deadline end,
  accept=function(name,data)
   local key=E.key(name);local old=peers[key];local fresh=old==nil;old=old or{name=name}
   for k,v in pairs(data)do old[k]=v end
   peers[key]=old;return fresh
  end,
  buffs=receiveBuffs,
  buffStamp=function()local value=config.lastBuff;return value and value.at or''end})
 P.network=network
 local saved=config.lastBuff;local t=clock()
 if type(saved)=='table'and E.buffs[saved.voc]and saved.words==E.buffs[saved.voc].words and type(saved.names)=='table'then
  local age=os.time()-(tonumber(saved.at)or 0);local buff=E.buffs[saved.voc]
  if age>=0 and age<math.max(buff.duration,buff.cooldown)/1000 then
   engine.lastBuff[saved.words]=t+math.max(0,(tonumber(saved.cooldown)or buff.cooldown)-age*1000)
   if age<buff.duration/1000 then
    local untilAt=t+buff.duration-age*1000
    engine.confirmBuff(ownName(),saved.voc,saved.names,untilAt,t)
    confirmed[saved.words]={untilAt=untilAt,names=saved.names}
   end
  end
 end
 macro(200,function()
  local ok,error=pcall(P.tick)
  if not ok then pending=nil;if engine then engine.release(clock(),'Apoyo en pausa por error.')end
   if not P.errorAt or clock()-P.errorAt>10000 then P.errorAt=clock();log(tostring(error))end
  end
  if window and window:isVisible()then P.refreshWindow()end
 end)
end
function P.selectPage(page)
 P.page=page=='team'and'team'or page=='help'and'help'or'settings'
 for _,spec in ipairs({{'settings','settingsPage','settingsTab'},{'team','teamPage','teamTab'},{'help','helpPage','helpTab'}})do
  window[spec[2]]:setVisible(P.page==spec[1]);window[spec[3]]:setOn(P.page==spec[1])
 end
 if P.page=='team'then P.refreshWindow()end
end
function P.refreshWindow()
 if not window then return end
 for _,key in ipairs({'enabled','buffs','rescue','move','heal','taunt','manaItems','healthItems'})do window[key]:setChecked(config[key]==true)end
 local snap=party();local leader=snap.inParty and'sin confirmar'or'sin party'
 for _,m in ipairs(snap.members)do if m.leader then leader=m.name end end
 local buff=E.buffs[vocation(localPlayer())]
 window.leaders:setText('Party: '..leader..' | '..(buff and buff.name or'Sin buff de vocacion'))
 window.leaders:setTooltip('Lider de party. El guia y el tanque se eligen en Teamhunt; pueden ser diferentes.')
 window.status:setText(P.summary()..((manaBlocked or healthBlocked)and'\nPociones detenidas: revisa y pulsa Revisar.'or''))
 window.status:setTooltip(table.concat({P.summary(),P.manaStatus or'Mana: sin intento pendiente.',P.healthStatus or'Vida: sin intento pendiente.'},'\n'))
 for _,kind in ipairs({'mana','health'})do local id=tonumber(config[kind..'Item'])or 0;window[kind..'Id']:setText(id>0 and('ID '..id)or'Sin objeto')end
 if P.page~='team'then return end
 local rows={}
 for _,m in ipairs(frame and frame.members or{})do
  local text=m.name..' ['..tostring(m.voc or'?')..'] HP '..tostring(m.hp or'?')..'% MP '..tostring(m.mp or'?')..'%'
  if m.trip then text=text..' | refill'end
  local active={}
  for words,coverage in pairs(engine.coverage)do
   local state=coverage[E.key(m.name)]
   if state and state.untilAt>clock()then active[#active+1]=words..' '..math.ceil((state.untilAt-clock())/1000)..'s'end
  end
  rows[#rows+1]=text..(#active>0 and'\n  '..table.concat(active,', ')or'')
 end
 window.roster:setText(#rows>0 and table.concat(rows,'\n')or'Los miembros y sus buffs apareceran aqui al entrar en party.')
end
function P.open()
 if not config then return end
 if not window then
  importStyle('/vBot/party_support.otui')
  window=UI.createWindow('PartySupportWindow',g_ui.getRootWidget());P.window=window
  for _,key in ipairs({'enabled','buffs','rescue','move','heal','taunt','manaItems','healthItems','rescueHp','manaLow','maxRange','thresholds','manaThresholdLabel','rangeLabel','manaItem','healthItem','manaId','healthId','clearMana','clearHealth','retryMana','roster','helpText'})do window[key]=window:recursiveGetChildById(key)end
  if Helper and Helper.widgets and Helper.widgets[window]then Helper.widgets[window].dialogTitle='Apoyo del equipo';Helper.widgets[window].compact=true end
  window.helpText:setText([[Teamhunt mueve y forma el equipo; este panel ayuda.
Apoyo: master de estas acciones. Buff: tu vocacion.
Rescate: magos > Paladin > Monk > EK.
HP/MP: umbrales del aliado. Radio: alcance de ayuda.
Curar: ajustes del Friend Healer y spells OFF.
Arrastra cada pocion al recuadro Mana o Vida.
Activa Dar mana / Dar vida (vida empieza OFF).
Solo aliado junto; conserva 20 pociones propias.
Rechazo o efecto sin confirmar: para hasta Revisar.
Tu HP/MP minimo: 65/35. Buffs: 85/60.]])
  for _,spec in ipairs({{'settingsTab','settings'},{'teamTab','team'},{'helpTab','help'}})do local page=spec[2];window[spec[1]].onClick=function()P.selectPage(page)end end
  for _,key in ipairs({'enabled','buffs','rescue','move','heal','taunt','manaItems','healthItems'})do
   local field=key
   window[field].onClick=function()config[field]=not config[field];if field=='manaItems'or field=='healthItems'then P.retryMana()end;P.refreshWindow()end
  end
  for _,entry in ipairs({{'rescueHp',20,90},{'manaLow',5,80},{'maxRange',2,12}})do
   local key,min,max=entry[1],entry[2],entry[3]
   window[key]:setText(tostring(config[key]))
   window[key].onTextChange=function(_,text)local n=tonumber(text);if n and n>=min and n<=max then config[key]=math.floor(n)end end
  end
  for _,kind in ipairs({'mana','health'})do
   local key=kind..'Item';local widget=window[key]
   local function choose(id)
    id=tonumber(id);if not id or id~=math.floor(id)or id~=0 and(id<100 or id>65535)then return false end
    config[key]=id;P.painting=true;HelperClientCompat.setItemIdForDisplay(widget,id);P.painting=false
    if kind=='mana'then manaBlocked=false;P.manaStatus=nil else healthBlocked=false;P.healthStatus=nil end
    P.refreshWindow();return true
   end
   P.painting=true;HelperClientCompat.setItemIdForDisplay(widget,config[key]);P.painting=false
   widget.onItemChange=function(w)if not P.painting then choose(HelperClientCompat.itemIdFromWidget(w))end end
   -- Virtual selection copies only an ID, never a move/use or an item count.
   widget.onDrop=function(_,source)
    local thing=source and source.currentDragThing
    if not thing or method(thing,'isItem')~=true then return false end
    return choose(method(thing,'getId'))
   end
   window[kind=='mana'and'clearMana'or'clearHealth'].onClick=function()choose(0)end
  end
  window.close.onClick=function()window:hide()end
  window.retryMana.onClick=function()P.retryMana();P.refreshWindow()end
 end
 P.selectPage(P.page);P.refreshWindow();window:show();window:raise();window:focus()
end
