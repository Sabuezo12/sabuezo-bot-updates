-- Teamhunt borrows existing executors. Saved Follow/route/spell switches stay intact.
if HelperTeamhunt and HelperTeamhunt.dispose then pcall(HelperTeamhunt.dispose)end
dofile('/targetbot/teamhunt_engine.lua')
dofile('/targetbot/teamhunt_recovery.lua')
HelperTeamhunt={};TargetBot.TeamHunt=HelperTeamhunt
local T=HelperTeamhunt;local E=HelperTeamhuntEngine
local cfg,engine,window,ui,frame,recovery
local alive,held,chase=true,false,nil
local lastTick,lastSearch,lastStep,lastSupply=0,-10000,-10000,-10000
local stepPath,stepGoal,stepOrigin,planSince,needRefill,rosterKey
local needSince,teamNeed,joinAt=nil,{},-10000
-- Change 292: when this bot first saw each member on a team refill (for older Helpers that
-- do not send how long ago it started).
local teamTripSeen={}
-- Change 293: members as last listed (a party view blink keeps them 3 s) and the party leader
-- as last seen (an off-screen member's leader shield can be missing for a while).
local lastListed,leaderSeen={},nil
local pendingWalk,chainUntil,nativeRetryAt=nil,0,0
local failedPosts={}
local defaults={enabled=false,guideName='',tankName='',role='auto',follow=true,formation=true,waitTeam=true,support=true,leaderLoot=false,teamRefill=false,regroupMax=180000,radius=6,closeDistance=3,teamRange=8,readyHp=60,waitMax=6000,searchMax=10000}
local roles={{'auto','Automatico'},{'tank','Tanque'},{'healer','Curador'},{'mage','Mago'},{'ranged','Distancia'},{'support','Apoyo'}}
local function clock()return tonumber(now)or 0 end
local function call(o,k,...)
 if o and type(o[k])=='function'then local ok,v=pcall(o[k],...);if ok then return v end end
end
local function method(o,k,...)
 if o and type(o[k])=='function'then local ok,v=pcall(o[k],o,...);if ok then return v end end
end
local function localPlayer()return call(g_game,'getLocalPlayer')or player end
local function snap()return call(HelperPartyContext,'snapshot')or{inParty=false,members={},byName={}}end
local function deathWaiting()
 local safety=CaveBot and CaveBot.Config and CaveBot.Config.safety or{}
 return(tonumber(safety.deathWaitUntil)or 0)>clock()
end
local function blocked()
 local me=localPlayer();local m=TargetBot and TargetBot.Movement
 return not me or method(me,'getHealthPercent')==0 or call(g_game,'isOnline')==false or call(g_game,'isDead')==true or
  deathWaiting()or
  call(HelperPause,'isPaused')==true or call(CaveBot and CaveBot.Flee,'blocksCombat')==true or
  call(CaveBot and CaveBot.WaitStamina,'isBlocking')==true or call(m,'isManual')==true or
  call(TargetBot and TargetBot.Antitrap,'ownsMovement')==true or call(PushMax,'ownsMovement')==true or
  type(isInPz)=='function'and isInPz()
end
local function busy()
 return call(ComboFollowCombat,'isSupportBusy')==true or call(g_game,'isNpcTrading')==true or
  (call(ComboFollowUse,'busyUntil')or 0)>clock()
end
function T.modeOn()return alive and type(cfg)=='table'and cfg.enabled==true and call(TargetBot,'isOn')==true end
function T.isEnabled()
 return T.modeOn()and snap().inParty==true and frame and frame.withTeam==true and
  clock()>=frame.now and clock()-frame.now<=200 or false
end
function T.trackingState()
 if not recovery or not T.modeOn()or cfg.follow==false or not snap().inParty or not frame or clock()<frame.now or clock()-frame.now>650 or
  method(localPlayer(),'getHealthPercent')==0 or call(g_game,'isDead')==true or call(g_game,'isOnline')==false or deathWaiting()then return end
 return recovery
end
function T.searching()
 local s=T.trackingState();return s and s.phase=='search'and clock()<s.deadline or false
end
function T.suppressesSoloMovement()
 return T.isEnabled()or T.searching()and not call(CaveBot and CaveBot.FollowControl,'isYielding')or false
end
function T.wantsSupport()return T.isEnabled()and cfg.support~=false end
function T.wantsNetwork()
 local s=T.trackingState()
 return T.isEnabled()or s and s.phase=='refill'or false -- Keep existing refill metadata until return/party exit.
end
local function current()
 return T.isEnabled()and frame and clock()>=frame.now and clock()-frame.now<=650 and engine and engine.active
end
-- Change 271 (RL teamhunt): the party leader, next to the monsters, opens the bodies around
-- him. Returns his position while he is on screen with us; nil = loot as usual.
function T.lootLeader()
 if not cfg or cfg.leaderLoot~=true or not current()or not frame.partyLeader or not frame.self then return end
 local key=E.key(frame.partyLeader)
 if key==E.key(frame.self.name)then return end
 for _,m in ipairs(frame.members or{})do
  if E.key(m.name)==key then
   if m.visible==true and m.confirmed==true and(m.hp or 0)>0 and m.pos and frame.self.pos and m.pos.z==frame.self.pos.z then return E.point(m.pos)end
   return
  end
 end
end
-- Only the route guide who tanks the pull may retain its configured lure.
-- Followers keep formation; this does not restore solo escape/repositioning.
function T.allowsRouteLure()
 -- Change 293: the guide follows nobody; its own Follow yielding to CaveBot does not count.
 return current()and engine.ownGuide==true and E.isTank(frame.self,engine.tank)and
  (engine.phase=='travel'or engine.phase=='combat')and not blocked()and not busy()and
  not call(HelperPartySupport,'ownsMovement')or false
end
function T.followName()
 if T.modeOn()and cfg.follow~=false and deathWaiting()then return''end
 local s=T.trackingState()
 if s and s.phase=='search'and clock()>=s.deadline then return''end
 if s and(s.phase=='route'or s.phase=='guide'or s.phase=='refill')then return''end
 if s and(s.phase=='visible'or s.phase=='search')then return s.name end
end
function T.onFollowToggle(on)
 -- The standalone Follow switch does not disable Teamhunt cohesion.
end
function T.followWanted(fallback)
 local name=T.followName();if name~=nil then return name~=''end;return fallback==true
end
function T.refreshFollowSelector()
 local s=T.trackingState();return not s or s.phase=='standby'
end
function T.role()return cfg and cfg.role or'auto'end
function T.meta()
 return{enabled=T.isEnabled(),role=T.role(),phase=engine and engine.phase or'off',post=current()and engine.post or nil}
end
-- Teamhunt keeps the team together (escort, formation, hold, escape): the normal Follow and the
-- CaveBot route wait. Who walks is decided by T.followMoves.
local function teamHold()
 return current()and not T.allowsRouteLure()and not blocked()and not busy()and engine.hold==true and engine.phase~='safety'and
  (engine.ownGuide==true or not call(CaveBot and CaveBot.FollowControl,'isYielding'))and
  not call(HelperPartySupport,'ownsMovement')or false
end
-- Change 282 (Alfonso: "que sea igual que el follow normal ... al leader de la pt"): walking
-- with the guide in sight, and a caster's place in combat, are done by the normal Follow
-- (spacing at Cerca SQM, Follow en Combate and its wave posts) toward the party leader (or
-- the guide written in Teamhunt). Teamhunt keeps the steps it adds: the mage standing while
-- help comes, the escape without help, the lurer bringing its pack, EK/RP/Monk free on their
-- rule, the guide's wait. T.followStepFilter keeps Follow's steps behind the guide and away
-- from the pack.
function T.followMoves()
 if not teamHold()or not engine.escort or engine.waiting or engine.escape or engine.holdGround or engine.bringing or
  engine.combat and engine.free or not engine.guide then return false end
 local name=T.followName()
 return name~=nil and name~=''and E.key(name)==E.key(engine.guide.name)or false
end
function T.holdsFollow()
 return teamHold()and not T.followMoves()
end
-- Change 269: the EK and the RP/Monk keep their own TargetBot rule while fighting, inside the
-- team area (EK: around the team; RP/Monk: around the EK). The guide/tank that gathers on
-- its route keeps change 261 (route lure and hold) unchanged.
function T.freeInCombat()
 return current()and engine.combat and engine.free and engine.area~=nil and not T.allowsRouteLure()and not blocked()and not busy()and
  not call(HelperPartySupport,'ownsMovement')or false
end
function T.ruleArea()
 if not T.freeInCombat()then return end
 return{E.point(engine.area[1]),engine.area[2]}
end
function T.navigationState()
 if not current()or cfg.follow==false or blocked()or busy()or not engine.guide then return end
 local guide=engine.guide;local own=method(localPlayer(),'getPosition')
 if not guide.visible or E.key(guide.name)==E.key(frame.self.name)or E.isTank(frame.self,engine.tank)or E.distance(own,guide.pos)>12 then return end
 -- Change 282: while the normal Follow walks, its separation band (Cerca +1, where it stops and
 -- where Follow en Combate casts waves) is the team place; its steps keep the limits.
 local placed=T.followMoves()and E.distance(own,guide.pos)<=cfg.closeDistance+1 or engine.guideBounds(own,nil,true)
 local settled=placed and call(g_map,'isSightClear',own,guide.pos)~=false
 local tile=settled and call(g_map,'getTile',own);local move=TargetBot.Movement
 if settled and(not tile or move.floorSafe and not move.floorSafe(own,tile))then settled=false end
 for _,item in ipairs(settled and(method(tile,'getItems')or{})or{})do
  if move.isDamageField and move.isDamageField(item)then settled=false;break end
 end
 return{name=guide.name,distance=cfg.closeDistance,settled=settled==true}
end
function T.blocksCave()
 -- Change 293: the guide waiting for its team out of sight (Teamhunt is not 'with the team').
 if T.modeOn()and frame and frame.withTeam==false and engine.phase=='wait'and engine.waiting and
   clock()>=frame.now and clock()-frame.now<=650 and not blocked()and not busy()and
   not call(HelperPartySupport,'ownsMovement')then return true end
 return teamHold()and(engine.waiting or not engine.ownGuide or not E.isTank(frame.self,engine.tank))or false
end
T.blocksExplorer=T.blocksCave
function T.controlsTargetMovement()
 if T.searching()and not blocked()and not busy()and not call(CaveBot and CaveBot.FollowControl,'isYielding')and not call(HelperPartySupport,'ownsMovement')then return true end
 return teamHold()and not(engine.combat and engine.free)and(engine.waiting or engine.escort or engine.escape or engine.combat and not E.isTank(frame.self,engine.tank))or false
end
function T.ownsMovement()
 return T.controlsTargetMovement()and not T.followMoves()and not engine.waiting and stepGoal~=nil and engine.post and
  E.distance(method(localPlayer(),'getPosition'),engine.post)>0 and clock()-lastTick<=650 or false
end
function T.blocksSpellMovement()return T.searching()or T.controlsTargetMovement()and(engine.waiting or engine.escort and not engine.combat or T.ownsMovement())end
function T.combatState()
 if not T.holdsFollow()or not engine.combat or not engine.tank then return end
 if engine.free or E.isTank(frame.self,engine.tank)then return{active=false,ready=false,time=clock()}end
 return{active=true,ready=true,anchor=E.point(engine.tank.pos),minimum=1,radius=cfg.radius,desired=E.role(frame.self)=='support'and 1 or 3,
  wavePositioning=true,borrowed=true,post=engine.post and E.distance(engine.post,frame.self.pos)==0 and E.point(engine.post)or nil,time=clock()}
end
-- Change 286: `wave` (a wave/beam tile in combat) may be 1 SQM past Cerca, the Follow band.
function T.allowsPosition(p,wave)
 if not current()or not(engine.combat or engine.escort)then return true end
 if engine.combat and engine.free then
  local area=engine.area
  return not area or p and p.z==area[1].z and E.distance(p,area[1])<=area[2]or false
 end
 if engine.escape then return true end
 if E.isTank(frame.self,engine.tank)then return true end
 local slack=wave and engine.combat and 1 or nil
 if engine.combat and not engine.bounds(p,nil,slack)or not engine.guideBounds(p,nil,nil,slack)then return false end
 for _,m in ipairs(frame.members)do
  if not m.self and type(m.post)=='table'and m.team and E.distance(p,m.post)==0 and E.key(m.name)<E.key(frame.self.name)then return false end
 end
 return true
end
-- Change 286 (Alfonso: Sorcerer and Druid "quieto en cruz del leader" where waves and beams hit
-- most monsters, "muy rapido"): in combat a caster's wave post is on the tank's cross, chosen
-- by the AttackBot (vBot/attack_alignment.lua). nil: no Teamhunt wave post.
function T.waveAnchor()
 if not current()or blocked()or busy()or not engine.combat or engine.free or engine.escape or engine.holdGround or engine.bringing then return end
 local tank,me=engine.tank,frame.self
 if not tank or not tank.visible or not tank.pos or not me.pos or tank.pos.z~=me.pos.z or E.isTank(me,tank)then return end
 local role=E.role(me);if role~='mage'and role~='healer'then return end
 return{anchor=E.point(tank.pos),radius=cfg.radius}
end
-- Change 282: the normal Follow asks once per step search; nil = no Teamhunt limit.
function T.followStepFilter(from)
 if not from or not T.followMoves()then return end
 local start=E.point(from)
 return function(p)return engine.followStep(p,start)end
end
function T.targetPriority(actor)
 if not current()or not engine.combat or not engine.tank or method(actor,'isMonster')~=true then return 0 end
 local p=method(actor,'getPosition');local around=0
 for _,m in ipairs(frame.monsters)do if E.distance(p,m.pos)<=1 then around=around+1 end end
 return E.distance(p,engine.tank.pos)<=3 and math.min(12,around*2)or 0
end
function T.summary()
 if cfg and cfg.enabled and not call(TargetBot,'isOn')then return 'Activa TargetBot para usar Teamhunt.'end
 local s=T.trackingState()
 if s and s.phase=='search'then return 'Buscando a '..s.name..': '..math.max(0,math.ceil((s.deadline-clock())/1000))..' s. CaveBot observa la ruta.'end
 if s and s.phase=='route'then return 'Busqueda terminada. CaveBot continua; vuelvo al guia cuando este a la vista.'end
 if s and s.phase=='refill'then return 'Refill de '..tostring(s.name or'el equipo')..'. CaveBot continua; no persigo ese viaje.'end
 if T.modeOn()and not T.isEnabled()then return 'En espera: reunete en pantalla y en el mismo piso con tu party. Tus ajustes de caza siguen activos.'end
 if engine and(engine.phase=='travel'or engine.phase=='rejoin')and cfg.follow==false then return 'Follow usa tu configuracion habitual; Teamhunt mantiene el apoyo.'end
 return engine and engine.reason or'Teamhunt apagado.'
end
local function vocation(actor)
 -- Change 277: 8.60 sends no vocation; creatureVocation knows yours and Navi members'.
 local id=call(HelperClientCompat,'creatureVocation',actor) or method(actor,'getVocation')
 id=call(HelperClientCompat,'baseVocation',id)or id
 return({[1]='Knight',[11]='Knight',[2]='Paladin',[12]='Paladin',[3]='Sorcerer',[13]='Sorcerer',[4]='Druid',[14]='Druid',[5]='Monk',[15]='Monk'})[tonumber(id)]
end
-- Change 268: what Teamhunt decided and why, to read after a real hunt. Only changes are
-- recorded (phase, guide/tank, post, who moves, errors); written at most every 5 s to
-- _diagnostics/teamhunt-<personaje>.txt. No network traffic.
local diag={events={},last={},dirty=false,savedAt=-10000,start=clock()}
T.diag=diag
local function stamp()
 local ok,text=pcall(function()return os.date('%H:%M:%S')end)
 return ok and text or string.format('%.1f s',(clock()-diag.start)/1000)
end
function diag.note(kind,text)
 text=tostring(text)
 if diag.last[kind]==text then return end
 diag.last[kind]=text
 local events=diag.events;events[#events+1]=stamp()..' '..kind..': '..text
 if #events>300 then table.remove(events,1)end
 diag.dirty=true
end
local function where(p,centre)
 if not p then return'-'end
 if centre and centre.z==p.z then return string.format('%+d,%+d',p.x-centre.x,p.y-centre.y)end
 return p.x..','..p.y..','..p.z
end
function diag.observe()
 if not engine then return end
 diag.note('fase',tostring(engine.phase)..' - '..tostring(engine.reason))
 local me=frame and frame.self
 diag.note('equipo','guia '..tostring(engine.guide and engine.guide.name or'-')..' | tanque '..tostring(engine.tank and engine.tank.name or'-')..
  ' | mi rol '..(me and E.role(me)or'-')..(engine.ownGuide and' (guio yo)'or''))
 if recovery then diag.note('busqueda',tostring(recovery.phase)..(recovery.name and(' '..recovery.name)or''))end
 local centre=engine.tank and engine.tank.pos
 diag.note('puesto',engine.post and('en '..where(engine.post,centre)..' del tanque')or'sin puesto')
 local wave=call(AttackAlignment,'teamPost')
 diag.note('waves',wave and('puesto en '..where(wave,centre)..' del tanque, pegan a '..tostring(wave.hits))or'sin puesto de waves')
 local pack=engine.packTank
 diag.note('manada',pack and(pack.around and(pack.n..' monstruos rodean al tanque')or
  string.format('%d monstruos hacia %+.1f,%+.1f del tanque',pack.n,pack.x,pack.y))or'sin monstruos cerca del tanque')
 diag.note('rol',engine.combat and(engine.free and('libre en area de '..tostring(engine.area and engine.area[2])..' SQM')or
  engine.bringing and'llevo monstruos al tanque'or engine.forming and'en formacion'or'en combate')or engine.escort and'escolta'or'-')
 diag.note('peligro',engine.danger or'ninguno')
end
function diag.save(force)
 if not diag.dirty or not force and clock()-diag.savedAt<5000 then return end
 if not ApiCompat or not ApiCompat.writeDiagnostic then return end
 diag.dirty=false;diag.savedAt=clock()
 local name=tostring(method(localPlayer(),'getName')or'personaje'):gsub('[^%w]+','_')
 local me=frame and frame.self
 local lines={'Teamhunt (cambio 268): ultimas decisiones, la mas nueva al final.',
  'Ahora: '..tostring(engine and engine.phase or'off')..' - '..tostring(engine and engine.reason or''),
  'Combate '..tostring(engine and engine.combat)..' | formando '..tostring(engine and engine.forming)..' | escolta '..tostring(engine and engine.escort)..
   ' | retiene '..tostring(engine and engine.hold)..' | mi casilla '..where(me and me.pos),
  ''}
 for _,line in ipairs(diag.events)do lines[#lines+1]=line end
 ApiCompat.writeDiagnostic('teamhunt-'..name..'.txt',table.concat(lines,'\n'))
end

-- Change 272 (RL teamhunt): refill as a team. Who runs short tells the party over Navi; the
-- guide takes everybody at its next supply check; each one runs the refill part of its own
-- route at the same time and they wait for each other at the hunt label (Reunir equipo).
function T.teamRefillOn()return cfg~=nil and cfg.teamRefill==true and T.modeOn()and snap().inParty==true or false end
function T.publishesNeed()return T.teamRefillOn()and frame~=nil and frame.ownNeed==true or false end
-- Read by the supply check: a reason to take the team on refill now, or nil.
function T.teamRefillWanted()
 if not T.teamRefillOn()or not frame then return end
 local t=clock()
 for _,m in ipairs(frame.members)do
  -- Change 292: only a team refill that started less than 90 s ago. One that started long ago
  -- is on its way back: following it sent the one who had just come back on refill again, and
  -- the two took turns forever without hunting together.
  if not m.self and m.confirmed and m.teamTrip and(m.tripAge or 0)<=90 then return m.name..' ya salio a refill en equipo'end
 end
 for _,m in ipairs(frame.members)do
  local since=not m.self and m.confirmed and not m.trip and teamNeed[E.key(m.name)]
  if since and t-since>=3000 then return m.name..' necesita refill'end
 end
end
local function teamRefillTick()
 if not T.teamRefillOn()or not frame then teamNeed={};return end
 local t=frame.now;local seen={}
 for _,m in ipairs(frame.members)do
  local key=E.key(m.name)
  if not m.self and m.need and not m.trip then teamNeed[key]=teamNeed[key]or t;seen[key]=true end
 end
 for key in pairs(teamNeed)do if not seen[key]then teamNeed[key]=nil end end
 -- The guide (or anybody) left on a team refill right next to me: go too, now.
 if frame.trip or frame.dead or not frame.self.pos or clock()-joinAt<1000 then return end
 for _,m in ipairs(frame.members)do
  -- Change 292: only one that left less than 30 s ago. A teammate coming back from its refill
  -- is still on its trip until it reaches the hunt label, and walking past this character
  -- it took it back to town.
  if not m.self and m.confirmed and m.teamTrip and(m.tripAge or 0)<=30 and m.pos and m.pos.z==frame.self.pos.z and
    E.distance(m.pos,frame.self.pos)<=12 then
   joinAt=clock()
   local check=CaveBot and CaveBot.Extensions and CaveBot.Extensions.SupplyCheck
   if call(check,'joinTeamTrip',12,m.visible==true)then diag.note('refill','salgo a refill en equipo con '..m.name)end
   return
  end
 end
end
-- Change 292: party members the party view does not list right now (a read can miss one for
-- a moment, and one far away in town may not be listed) while Navi says they are on a refill
-- trip. The regroup kept going as 'equipo completo' when that happened.
local partySeen={}
local function awayOnTrip()
 local out={}
 if not frame then return out end
 local t=clock();local listed={}
 for _,m in ipairs(frame.members)do listed[E.key(m.name)]=true end
 for k,seen in pairs(partySeen)do
  if t<seen.at or t-seen.at>600000 then partySeen[k]=nil
  elseif not listed[k]then
   local state=call(BotServer,'getMemberFollowState',seen.name)
   if type(state)=='table'and state.trip==true and not state.dead then
    out[#out+1]={name=seen.name,trip=true,teamTrip=state.team==true,eta=state.eta,tripAge=state.ta}
   end
  end
 end
 table.sort(out,function(a,b)return E.key(a.name)<E.key(b.name)end)
 return out
end
-- Change 291: a member's refill as the window and the regroup say it.
function T.tripText(m)
 local eta=type(m.eta)=='number'and m.eta
 if not eta then return'refill'end
 if eta<=0 then return eta< -60 and'refill, con retraso'or'refill, llegando'end
 if eta<60 then return'refill, vuelve en menos de 1 min'end
 return'refill, vuelve en ~'..math.ceil(eta/60)..' min'
end
-- Read by the CaveBot while it waits at the hunt label: true while somebody is missing.
function T.regroupHold(since)
 if not T.teamRefillOn()or not frame or not frame.self.pos then return false end
 local limit=tonumber(cfg.regroupMax)or 180000
 if clock()-(tonumber(since)or 0)>=limit then diag.note('refill','reunion: tiempo agotado');return false,'tiempo de reunion agotado'end
 local missing,total,waiting={},0,0
 for _,m in ipairs(frame.members)do
  local here=m.pos and m.pos.z==frame.self.pos.z
  -- On its team trip: wait. Seen on this floor but more than 10 SQM away: it is coming, wait.
  -- Off screen and not on a trip: it is not coming back along the route, like the 269 guide wait.
  if not m.self and m.confirmed and(m.hp==nil or m.hp>0)and(m.trip or here)then
   total=total+1
   if m.trip or E.distance(m.pos,frame.self.pos)>10 then
    -- Change 291: with the return time it gave over Navi, more than 1 min late = not waited for.
    if not(m.trip and type(m.eta)=='number'and m.eta< -60)then waiting=waiting+1 end
    missing[#missing+1]=m.name..(m.trip and(' ('..T.tripText(m)..')')or'')
   end
  end
 end
 for _,m in ipairs(awayOnTrip())do
  total=total+1
  if not(type(m.eta)=='number'and m.eta< -60)then waiting=waiting+1 end
  missing[#missing+1]=m.name..' ('..T.tripText(m)..')'
 end
 if #missing==0 then diag.note('refill','reunion completa');return false,'equipo completo'end
 if waiting==0 then diag.note('refill','reunion: los que faltan llevan mas de 1 min de retraso');return false,'los que faltan van con retraso'end
 local text='Reuniendo equipo '..(total-#missing)..'/'..total..': falta '..table.concat(missing,', ')
 diag.note('refill',text)
 return true,text
end

local function nativeFrame()
 local s=snap();local source=HelperPartySupport and HelperPartySupport.frame
 local f={now=clock(),enabled=T.modeOn(),inParty=s.inParty,members={},monsters={},partyLeader=nil,dead=call(g_game,'isDead')==true or call(g_game,'isOnline')==false}
 local observed={}
 for _,actor in pairs(type(getSpectators)=='function'and getSpectators(false)or{})do
  if method(actor,'isPlayer')then observed[E.key(method(actor,'getName'))]=actor
  elseif method(actor,'isMonster')then f.monsters[#f.monsters+1]={id=method(actor,'getId'),pos=method(actor,'getPosition'),hp=method(actor,'getHealthPercent')or 0}end
 end
 if source and f.now>=source.now and f.now-source.now<=300 then
  for _,m in ipairs(source.members)do local copy={};for k,v in pairs(m)do copy[k]=v end;f.members[#f.members+1]=copy end
 else
  for _,entry in ipairs(s.members or{})do
   local actor=entry.self and localPlayer()or observed[E.key(entry.name)]
   f.members[#f.members+1]={name=entry.name,self=entry.self,confirmed=entry.confirmed,visible=actor~=nil,creature=actor,
    pos=method(actor,'getPosition'),hp=method(actor,'getHealthPercent'),voc=vocation(actor)}
  end
 end
 local trip=CaveBot and CaveBot.Extensions and CaveBot.Extensions.SupplyCheck and CaveBot.Extensions.SupplyCheck.trip
 f.trip=trip and trip.away==true;f.busy=busy()or f.trip;f.blocked=blocked()
 for _,m in ipairs(f.members)do
  local entry=s.byName[E.key(m.name)]
  m.confirmed=entry and entry.confirmed==true or false
  m.creature=m.self and localPlayer()or observed[E.key(m.name)]
  m.visible=m.creature~=nil
  if entry and entry.leader then f.partyLeader=m.name end
  if not m.pos and entry and entry.pos and entry.positionSeenAt and f.now-entry.positionSeenAt<=15000 then m.pos=E.point(entry.pos)end
  m.walking=method(m.creature,'isWalking')==true;m.direction=method(m.creature,'getDirection')
  m.pos=method(m.creature,'getPosition')or m.pos;m.hp=method(m.creature,'getHealthPercent')or m.hp
  if not m.self then
   local state=call(BotServer,'getMemberFollowState',m.name)
   if state and state.trip~=nil and(m.trip==nil or not m.at or(tonumber(state.caveAt)or 0)>=m.at)then m.trip=state.trip==true end
   -- Change 272: team refill flags over Navi (option on, supplies short, trip of the team).
   if state then m.teamRefill=state.tr==true;m.need=state.need==true;m.teamTrip=state.team==true and m.trip==true end
   -- Change 292: how long ago its team refill started (s): its own count over Navi, else since
   -- this bot first saw it on that trip.
   local key=E.key(m.name)
   if m.teamTrip then
    teamTripSeen[key]=teamTripSeen[key]or f.now
    m.tripAge=type(state)=='table'and type(state.ta)=='number'and state.ta or math.floor((f.now-teamTripSeen[key])/1000)
   else teamTripSeen[key]=nil end
   -- Change 291: return time of its refill (s; negative = late) and its death, over Navi; and
   -- a Knight's answer to our ask for help.
   if state then m.eta=state.eta;if state.dead then m.dead=true;m.hp=0 end end
   m.helpReply=call(HelperPartySupport and HelperPartySupport.network,'helpReply',m.name,f.now)
  end
  if m.self then m.trip=f.trip;m.role=cfg.role;f.self=m;m.pos=method(localPlayer(),'getPosition');m.hp=method(localPlayer(),'getHealthPercent')or 0
   local value=method(localPlayer(),'getMana');local maximum=method(localPlayer(),'getMaxMana')
   m.mp=maximum and maximum>0 and value and value*100/maximum or method(localPlayer(),'getManaPercent')or m.mp
  end
 end
 -- Change 293: a member the party view missed for a moment stays 3 s as last listed (no
 -- creature; its position while fresh). A blink reset the whole team ('Teamhunt espera una
 -- party') several times a minute with 4 in the party.
 local listed={}
 for _,m in ipairs(f.members)do
  local k=E.key(m.name);listed[k]=true
  if not m.self then lastListed[k]={m=m,at=f.now,posAt=m.pos and f.now or nil}end
 end
 for k,keep in pairs(lastListed)do
  if f.now<keep.at or f.now-keep.at>60000 then lastListed[k]=nil
  elseif s.inParty and not listed[k]and f.now-keep.at<=3000 then
   local m={};for key,value in pairs(keep.m)do m[key]=value end
   m.creature=nil;m.visible=false;m.walking=false;m.stale=true;m.helpReply=nil
   if not(keep.posAt and f.now-keep.posAt<=15000)then m.pos=nil end
   f.members[#f.members+1]=m;listed[k]=true
  end
 end
 if f.partyLeader then leaderSeen={name=f.partyLeader,at=f.now}
 elseif leaderSeen and s.inParty and not s.leader and f.now>=leaderSeen.at and f.now-leaderSeen.at<=120000 then
  f.partyLeader=leaderSeen.name
 end
 f.self=f.self or{name=method(localPlayer(),'getName')or'',hp=0,mp=0,pos=method(localPlayer(),'getPosition'),self=true,confirmed=false}
 f.withTeam=false
 for _,m in ipairs(f.members)do
  if not m.self and not m.trip and E.valid(m)and m.visible and m.pos and f.self.pos and m.pos.z==f.self.pos.z then f.withTeam=true;break end
 end
 f.followEnabled=storage.ComboLeaderPlus and storage.ComboLeaderPlus.followEnabled==true or false
 f.followName=call(HelperFollowLeaders,'name')or'';f.followWaiting=call(HelperFollowWait,'isWaiting')==true
 f.followYielding=call(CaveBot and CaveBot.FollowControl,'isYielding')==true
 f.rescue=call(HelperPartySupport,'ownsMovement')==true
 if f.now-lastSupply>=1000 then
  lastSupply=f.now;needRefill=false
  if call(CaveBot,'isOn')and CaveBot.actionList then
   for _,row in ipairs(CaveBot.actionList:getChildren())do
    if row.action=='supplycheck'then needRefill=call(CaveBot.Extensions and CaveBot.Extensions.SupplyCheck,'needsRefill')~=nil;break end
   end
  end
 end
 -- Change 272: with "Refill en equipo" a follower short of supplies stays with the team and
 -- tells the guide, who takes everybody at its supply check. Alone (guide without the option,
 -- a manual guide, or 10 minutes without a team trip) it goes by itself as before.
 f.ownNeed=needRefill
 f.needsRefill=needRefill
 if needRefill and cfg.teamRefill==true and f.inParty then
  needSince=needSince or f.now
  local guide=engine and engine.guide and not engine.ownGuide and E.key(engine.guide.name)
  for _,m in ipairs(f.members)do
   if guide and E.key(m.name)==guide and not m.self and m.teamRefill and f.now-needSince<600000 then f.needsRefill=false;f.teamNeed=true end
  end
 else needSince=nil end
 return f
end
local function cancelWalk(stop)
 local owned=pendingWalk and pendingWalk.native
 pendingWalk=nil;chainUntil=0
 if owned and stop and not blocked()and not call(HelperPartySupport,'ownsMovement')then call(g_game,'stop')end
end
local function release()
 cancelWalk(true)
 stepPath=nil;stepGoal=nil;stepOrigin=nil;planSince=nil
 if held and not blocked()and not call(HelperPartySupport,'ownsMovement')then
  call(TargetBot,'walkTo',nil);call(CaveBot,'resetWalking')
  call(ComboFollowCombat,'invalidate',true)
 end
 if chase~=nil and not blocked()and not call(HelperPartySupport,'ownsMovement')then
  if call(g_game,'getChaseMode')==0 then call(g_game,'setChaseMode',chase)end
  chase=nil
 end
 if held then diag.note('control','Teamhunt suelta el movimiento')end
 held=false
end
local function candidates()
 local out={};local own=frame.self.pos;local centre=engine.forming and engine.tank.pos or engine.guide.pos;local movement=TargetBot.Movement
 local seen={};local desired=(E.role(frame.self)=='healer'or E.role(frame.self)=='mage')and 3 or E.role(frame.self)=='support'and 1 or 2
 local occupied={}
 for _,m in ipairs(frame.members)do if not m.self and m.pos then occupied[m.pos.x..','..m.pos.y..','..m.pos.z]=true end end
 local function add(p)
  local key=p.x..','..p.y..','..p.z;if seen[key]then return end;seen[key]=true
  if occupied[key]or E.distance(p,centre)<1 or E.distance(p,centre)>(engine.forming and cfg.radius or cfg.closeDistance)or not T.allowsPosition(p)then return end
  local tile=call(g_map,'getTile',p);if not tile then return end
  local ownTile=E.distance(p,own)==0
  if not ownTile and method(tile,'isWalkable',false)~=true then return end
  if movement and movement.floorSafe and not movement.floorSafe(p,tile)then return end
  for _,item in ipairs(method(tile,'getItems')or{})do if movement and movement.isDamageField and movement.isDamageField(item)then return end end
  if not ownTile and #(method(tile,'getCreatures')or{})>0 then return end
  local adjacent=0;for _,m in ipairs(frame.monsters)do if E.distance(p,m.pos)<=1 then adjacent=adjacent+1 end end
  local limit=E.role(frame.self)=='support'and 4 or E.role(frame.self)=='ranged'and 4 or 2
  if adjacent>limit then return end
  local reserved=false
  for _,m in ipairs(frame.members)do if not m.self and m.team and type(m.post)=='table'and E.distance(p,m.post)==0 and E.key(m.name)<E.key(frame.self.name)then reserved=true end end
  local sight=call(g_map,'isSightClear',p,centre)
  out[#out+1]={pos=p,safe=true,adjacent=adjacent,reserved=reserved,blockedSight=sight==false}
 end
 add(own)
 if engine.post then add(engine.post)end
 for d=1,math.min(5,cfg.radius)do
  add({x=centre.x,y=centre.y-d,z=centre.z});add({x=centre.x+d,y=centre.y,z=centre.z})
  add({x=centre.x,y=centre.y+d,z=centre.z});add({x=centre.x-d,y=centre.y,z=centre.z})
 end
 if engine.escort then for dx=-cfg.closeDistance,cfg.closeDistance do for dy=-cfg.closeDistance,cfg.closeDistance do add({x=engine.guide.pos.x+dx,y=engine.guide.pos.y+dy,z=engine.guide.pos.z})end end end
 for dx=-1,1 do for dy=-1,1 do add({x=own.x+dx,y=own.y+dy,z=own.z})end end
 return out
end
local function pathAllowed(origin,path)
 local at=E.point(origin)
 for _,direction in ipairs(path)do
  local dest=TargetBot.Movement.destination(at,direction)
  if not engine.guideBounds(dest,at)then return false end
  at=dest
 end
 return true
end
-- Change 269: a pressed caster nobody can help steps to the free tile with the fewest
-- monsters next to it, as close to the tank as possible (RL: run to the EK). At most 3 SQM.
-- Change 295: as close as possible to the member who can help it (engine.rescuer: a healer,
-- the Knight, potions), else the tank. Every new escape step goes on towards that member.
local function planEscape()
 local own=method(localPlayer(),'getPosition');if not own then return end
 if stepGoal and stepPath and #stepPath>0 then return end
 if clock()-lastSearch<120 then return end;lastSearch=clock()
 local tank=engine.tank and engine.tank.pos
 local rescuer=engine.rescuer and engine.rescuer.pos and engine.rescuer.pos.z==own.z and engine.rescuer or nil
 local centre=rescuer and rescuer.pos or tank and tank.z==own.z and tank or own;local movement=TargetBot.Movement
 local function crowd(p)local n=0;for _,m in ipairs(frame.monsters)do if E.distance(p,m.pos)<=1 then n=n+1 end end;return n end
 local here=crowd(own);local list={}
 for dx=-3,3 do for dy=-3,3 do
  local p={x=own.x+dx,y=own.y+dy,z=own.z}
  if(dx~=0 or dy~=0)and E.distance(p,centre)>=1 then
   local tile=call(g_map,'getTile',p);local ok=tile and method(tile,'isWalkable',false)==true and #(method(tile,'getCreatures')or{})==0
   if ok and movement and movement.floorSafe and not movement.floorSafe(p,tile)then ok=false end
   for _,item in ipairs(ok and(method(tile,'getItems')or{})or{})do if movement.isDamageField and movement.isDamageField(item)then ok=false;break end end
   local n=ok and crowd(p)
   if ok and n<here then list[#list+1]={pos=p,score=n*10+E.distance(p,centre)*2+E.distance(p,own)}end
  end
 end end
 table.sort(list,function(a,b)return a.score<b.score end)
 for i=1,math.min(4,#list)do
  local p=list[i].pos
  local path=type(getPath)=='function'and getPath(own,p,8,{precision=0,ignoreNonPathable=false,ignoreCreatures=false,ignoreFields=false,allowUnseen=false,allowOnlyVisibleTiles=true})
  if type(path)=='table'and #path>0 and #path<=6 and movement.pathSafe(own,path)then
   engine.setPost(p,clock());stepGoal=E.point(p);stepOrigin=E.point(own);stepPath=path;planSince=nil
   diag.note('escape','me aparto a '..(p.x-centre.x)..','..(p.y-centre.y)..(rescuer and(' de '..rescuer.name..' ('..rescuer.why..')')or' del tanque')..
    ' ('..tostring(engine.danger)..')')
   return
  end
 end
end
local function planFormation()
 if engine.escape then return planEscape()end
 if engine.holdGround then stepPath=nil;stepGoal=nil;return end
 if not engine.hold or not(engine.escort or engine.combat and engine.forming)or E.isTank(frame.self,engine.tank)and not engine.bringing then stepPath=nil;stepGoal=nil;return end
 local own=method(localPlayer(),'getPosition');local centre=engine.forming and engine.tank.pos or engine.guide.pos
 -- Change 286: a Sorcerer/Druid whose AttackBot chose a wave post on the tank's cross walks
 -- there with the AttackBot and stays; Teamhunt picks a post itself only without one.
 local wave=engine.combat and call(AttackAlignment,'teamPost')
 if wave then
  stepGoal=nil;stepPath=nil;stepOrigin=nil
  if E.distance(own,wave)==0 then engine.setPost(own,clock())end
  return
 end
 local sight=call(g_map,'isSightClear',own,centre)~=false
 if stepGoal and(not engine.post or not T.allowsPosition(stepGoal))then stepGoal=nil;stepPath=nil;stepOrigin=nil end
 -- Preserve a useful casting plan, provided that it stays with the guide.
 local spell=not stepGoal and engine.combat and call(AttackAlignment,'getPlan')
 if spell and(not spell.position or T.allowsPosition(spell.position))then return end
 if spell then call(AttackAlignment,'reset',true)end
 if engine.post and E.distance(own,engine.post)==0 and sight and T.allowsPosition(own)then stepGoal=nil;stepPath=nil;return end
 if engine.combat and engine.post and not stepGoal and method(localPlayer(),'isWalking')~=true and sight and T.allowsPosition(own)then engine.setPost(own,clock());return end
 -- Keep the selected short route while it remains safe, without solving it every step.
 if stepGoal and stepPath and #stepPath>0 then return end
 if clock()-lastSearch<120 then return end;lastSearch=clock()
 local list=candidates();local tried=0;local start=os.clock()*1000
 for i=#list,1,-1 do local p=list[i].pos;local key=p.x..','..p.y..','..p.z;if (failedPosts[key]or 0)>clock()then table.remove(list,i)end end
 for key,untilAt in pairs(failedPosts)do if untilAt<=clock()then failedPosts[key]=nil end end
 while #list>0 and tried<4 and os.clock()*1000-start<3 do
  local best=engine.choosePost(list);if not best then break end
  if E.distance(own,best.pos)==0 then engine.setPost(best.pos,clock());stepGoal=nil;stepPath=nil;planSince=nil;return end
  local path=type(getPath)=='function'and getPath(own,best.pos,12,{precision=0,ignoreNonPathable=false,ignoreCreatures=false,ignoreFields=false,allowUnseen=false,allowOnlyVisibleTiles=true})
  tried=tried+1
  if type(path)=='table'and #path>0 and #path<=12 and TargetBot.Movement.pathSafe(own,path)and pathAllowed(own,path)then
   engine.setPost(best.pos,clock());stepGoal=E.point(best.pos);stepOrigin=E.point(own);stepPath=path;planSince=nil;return
  end
  failedPosts[best.pos.x..','..best.pos.y..','..best.pos.z]=clock()+600
  for i,c in ipairs(list)do if c==best then table.remove(list,i);break end end
 end
 planSince=planSince or clock()
 if clock()-planSince>=2500 then engine.releasePost(clock());stepGoal=nil;stepPath=nil;planSince=nil end
end
local function validStep(from,direction)
 local move=TargetBot.Movement;local dest=move.destination(from,direction)
 local escape=engine.escape
 if not dest or not move.pathSafe(from,{direction})or not move.canStep(from,direction)or not escape and not engine.guideBounds(dest,from)then return end
 -- No corner cutting, stairs, damage fields or newly occupied party tiles.
 if direction>=4 then
  if not move.canStep(from,dest.x>from.x and 1 or 3)or not move.canStep(from,dest.y>from.y and 2 or 0)then return end
 end
 local tile=call(g_map,'getTile',dest);if not tile then return end
 for _,actor in ipairs(method(tile,'getCreatures')or{})do if actor~=localPlayer()then return end end
 for _,item in ipairs(method(tile,'getItems')or{})do if move.isDamageField and move.isDamageField(item)then return end end
 local adjacent=0;for _,monster in ipairs(frame.monsters)do if E.distance(dest,monster.pos)<=1 then adjacent=adjacent+1 end end
 if not escape and adjacent>((E.role(frame.self)=='support'or E.role(frame.self)=='ranged')and 4 or 2)then return end
 return dest
end
local function observeWalk(own)
 if not stepPath or not stepOrigin or E.distance(own,stepOrigin)==0 then return end
 local at=E.point(stepOrigin);local reached
 for i=1,math.min(#stepPath,pendingWalk and pendingWalk.left or 1)do
  at=TargetBot.Movement.destination(at,stepPath[i]);if not at then break end
  if E.distance(own,at)==0 then reached=i;break end
 end
 if not reached then cancelWalk(true);stepPath=nil;stepGoal=nil;stepOrigin=nil;return end
 for i=1,reached do table.remove(stepPath,1)end;stepOrigin=E.point(own)
 if pendingWalk then
  pendingWalk.left=pendingWalk.left-reached
  if pendingWalk.left==0 then chainUntil=pendingWalk.native and clock()+500 or 0;pendingWalk=nil end
 end
end
-- Change 291: who left the party and why (death told over Navi), shown for 5 min; and the ask
-- for help of a caster with monsters on it to the party's Knights.
local gone={seen={},byKey={},dead={}}
local function trackGone()
 local t=clock()
 if not frame then return end
 -- Out of party (a duo ends when the other one dies or leaves): the ones seen before go too.
 local roster={}
 for _,m in ipairs(frame.inParty and frame.members or{})do
  if not m.self and not m.stale then
   local k=E.key(m.name);roster[k]=m.name;gone.byKey[k]=nil;partySeen[k]={name=m.name,at=t}
   if m.dead then
    if not gone.dead[k]then diag.note('equipo',m.name..' murio')end
    gone.dead[k]=t
   end
  end
 end
 -- Missing for 3 s (a party list read can miss a member for a moment).
 for k,entry in pairs(gone.seen)do
  if not roster[k]and t-entry.at>=3000 then
   -- The game drops a dead member from the party at once: its last Navi state says why.
   local state=call(BotServer,'getMemberFollowState',entry.name)
   local dead=gone.dead[k]and t-gone.dead[k]<=60000 or type(state)=='table'and state.dead==true
   -- Change 292: on its refill per Navi, the party view just does not list it: not gone.
   local away=frame.inParty and not dead and type(state)=='table'and state.trip==true
   if not away then
    local why=dead and'murio'or frame.inParty and'salio de la party'or'party disuelta'
    gone.byKey[k]={name=entry.name,why=why,at=t}
    diag.note('equipo',entry.name..': '..why)
    gone.seen[k]=nil
   end
  end
 end
 for k,name in pairs(roster)do gone.seen[k]={name=name,at=t}end
 for k,g in pairs(gone.byKey)do if t-g.at>300000 then gone.byKey[k]=nil end end
 for k,at in pairs(gone.dead)do if t-at>300000 then gone.dead[k]=nil end end
end
function T.teamNotes()
 local out={};local t=clock()
 for _,m in ipairs(frame and frame.members or{})do
  if not m.self then
   if m.dead then out[#out+1]=m.name..': murio'
   elseif m.trip then out[#out+1]=m.name..': '..T.tripText(m)end
  end
 end
 for _,m in ipairs(awayOnTrip())do out[#out+1]=m.name..': '..T.tripText(m)end
 local left={}
 for _,g in pairs(gone.byKey)do left[#left+1]=g end
 table.sort(left,function(a,b)return E.key(a.name)<E.key(b.name)end)
 for _,g in ipairs(left)do
  local minutes=math.floor((t-g.at)/60000)
  out[#out+1]=g.name..': '..g.why..(minutes>=1 and(' hace '..minutes..' min')or'')
 end
 return out
end
local function askHelp()
 local net=HelperPartySupport and HelperPartySupport.network
 if not net or type(net.askHelp)~='function'or not engine.danger or not engine.dangerCount or engine.ownGuide or not frame or not frame.self.pos then return end
 local names={}
 for _,m in ipairs(frame.members)do
  if not m.self and E.member(m)and not m.trip and m.voc=='Knight'then names[#names+1]=m.name end
 end
 if #names==0 then return end
 local ok,sent=pcall(net.askHelp,names,engine.dangerCount,frame.self.hp,frame.self.pos)
 if ok and sent then diag.note('ayuda','pido ayuda a '..table.concat(names,', ')..' ('..engine.dangerCount..' monstruos encima)')end
end
local wasStance=0
local function movement()
 local holding=T.holdsFollow()
 if not holding or engine.combat and engine.free then
  release()
  if T.followMoves()then diag.note('control','Follow normal sigue a '..tostring(engine.guide.name)..' a '..tostring(cfg.closeDistance)..' SQM')end
  return
 end
 if not engine.escape and call(ComboFollowCombat,'isArrivalHolding')==true then
  cancelWalk(true);stepPath=nil;stepGoal=nil;stepOrigin=nil;return
 end
 local stance=engine.escape and 2 or engine.holdGround and 1 or 0
 if stance~=wasStance then
  wasStance=stance
  if pendingWalk or stepPath then cancelWalk(true);stepPath=nil;stepGoal=nil;stepOrigin=nil end
 end
 if not held then
  local prepared=call(AttackAlignment,'getPlan')
  if prepared and prepared.committed and engine.combat and(not prepared.position or T.allowsPosition(prepared.position))then return end
  call(ComboFollowCombat,'pauseForTeam');call(TargetBot,'walkTo',nil);call(CaveBot,'resetWalking');call(AttackAlignment,'reset',true)
  call(g_game,'cancelFollow');call(g_game,'stop')
  local mode=call(g_game,'getChaseMode');if chase==nil then chase=mode end
  if mode and mode~=0 then call(g_game,'setChaseMode',0)end
  held=true;diag.note('control','Teamhunt toma el movimiento ('..tostring(engine.phase)..')')
 end
 local own=method(localPlayer(),'getPosition')
 observeWalk(own)
 if pendingWalk then
  local at=E.point(own)
  for i=1,pendingWalk.left do
   at=stepPath and validStep(at,stepPath[i])
   if not at then cancelWalk(true);stepPath=nil;stepGoal=nil;return end
  end
  if clock()>=pendingWalk.deadline then
   cancelWalk(true);nativeRetryAt=clock()+1000;stepPath=nil;stepGoal=nil
  end
  return
 end
 planFormation()
 if not T.ownsMovement()or not stepPath or #stepPath<1 then return end
 local native=clock()>=nativeRetryAt and g_game and type(g_game.stop)=='function'and
  (type(autoWalk)=='function'and autoWalk or type(g_game.autoWalk)=='function'and g_game.autoWalk)
 local chain=native and chainUntil>=clock()and chainUntil>0
 if method(localPlayer(),'isWalking')and not chain then return end
 if method(localPlayer(),'canWalk')==false and not chain then return end
 if clock()-lastStep<20 then return end
 local directions,at,duration={},E.point(own),0
 for i=1,math.min(#stepPath,native and 3 or 1)do
  local dest=validStep(at,stepPath[i]);if not dest then break end
  directions[#directions+1]=stepPath[i];at=dest
  duration=duration+math.max(20,tonumber(method(localPlayer(),'getStepDuration',false,stepPath[i]))or 150)
 end
 if #directions==0 then stepPath=nil;stepGoal=nil;return end
 lastStep=clock()
 pendingWalk={native=native and true or false,left=#directions,deadline=clock()+math.max(1000,duration*3+500)};chainUntil=0
 local send=native or type(safeBotWalk)=='function'and safeBotWalk or function(d)return call(g_game,'walk',d,false)end
 local ok,result=pcall(send,native and directions or directions[1])
 if not ok or result==false then
  if native then nativeRetryAt=clock()+1000 end
  pendingWalk=nil
 end
end
function T.tick(force)
 if not alive then return end
 local mode=T.modeOn();local changed=mode~=T.modeWasOn;T.modeWasOn=mode
 lastTick=clock()
 if not mode then
  -- Change 268: with Teamhunt or TargetBot off the party is not read every 100 ms.
  if frame or changed then frame=nil;T.frame=nil;engine.update({now=clock(),enabled=false});recovery.clear();diag.observe()end
 elseif force or not frame or changed or clock()<frame.now or clock()-frame.now>=100 then
  frame=nativeFrame();T.frame=frame
  if T.suppressesSoloMovement()then
   call(TargetBot.Antitrap,'reset');frame.blocked=blocked()
  end
  engine.update(frame)
  frame.guide=engine.guide and engine.guide.name
  askHelp();trackGone()
  for _,m in ipairs(frame.members)do
   if m.helpReply then diag.note('ayuda',m.name..' responde: '..tostring(m.helpReply.why or(m.helpReply.ok and'voy'or'-')))end
  end
  recovery.update(frame,cfg)
  if T.suppressesSoloMovement()then call(TargetBot.Creature,'suspendSoloMovement',T.allowsRouteLure())end
  teamRefillTick()
  diag.observe()
 end
 movement()
 diag.save()
 if ui then
  if T.uiEnabled~=cfg.enabled then T.uiEnabled=cfg.enabled;ui.tabs.teamhunt:setOn(cfg.enabled==true)end
  local status=T.summary()..(T.isEnabled()and(T.allowsRouteLure()and' Guia/tanque: lure y pausa dinamica activos segun tu regla; sin escapes de caza individual.'or' Agrupar, BugMap, evitar waves y lure quedan suspendidos.')or'')
  if T.uiStatus~=status then T.uiStatus=status;ui.tabs.teamhunt:setTooltip(status)end
 end
 if window and window:isVisible()and(not T.refreshAt or clock()-T.refreshAt>=200)then T.refreshAt=clock();T.refresh()end
end
function T.dispose()
 alive=false;release();if engine then engine.clear()end
 if window then pcall(function()window:destroy()end)end
end
function T.refresh()
 if not window then return end
 local ap=T.page=='party'and HelperAutoParty
 local enabled=ap and ap.config.enabled==true or not ap and cfg.enabled==true
 window.master:setOn(enabled)
 window.master:setText((ap and'Party automatica'or'Teamhunt')..(enabled and' ON'or' OFF'))
 for _,key in ipairs({'follow','formation','waitTeam','support','leaderLoot','teamRefill'})do window[key]:setChecked(cfg[key]==true)end
 if ap then ap.refreshParty();window.status:setText(ap.window.partySummary:getText())
 else
  local line='Guia: '..(engine.guide and engine.guide.name or'Auto')..' | Tanque: '..(engine.tank and engine.tank.name or'Auto')
  -- Change 291: who is missing and why (refill and its return, death, left the party).
  local notes=T.teamNotes()
  window.status:setText(T.summary()..'\n'..(#notes>0 and table.concat(notes,' | ')or line))
  window.status:setTooltip(T.summary()..'\n'..line..(#notes>0 and('\n'..table.concat(notes,'\n'))or''))
 end
 local net=HelperPartySupport and HelperPartySupport.network
 local stats=net and net.stats or{}
 window.traffic:setText(string.format('Navi: solo party | %.1f kB enviados', (stats.bytes or 0)/1024))
 window.traffic:setTooltip(string.format('%.1f kB reenviados estimados, %d mensajes. Mana por cambios y consultas puntuales; fuera de party no se comparte.',(stats.fanoutBytes or 0)/1024,stats.sent or 0))
 local s=snap();local names={'Auto'};for _,m in ipairs(s.members or{})do names[#names+1]=m.name end
 table.sort(names,function(a,b)if a=='Auto'then return true elseif b=='Auto'then return false end;return E.key(a)<E.key(b)end)
 local key=table.concat(names,'|')..'|'..cfg.guideName..'|'..cfg.tankName
 if key~=rosterKey then
  rosterKey=key;T.filling=true
  for _,entry in ipairs({{'guide','guideName'},{'tank','tankName'}})do
   local list=window[entry[1]];list:clearOptions();local found=false
   for _,name in ipairs(names)do list:addOption(name);if name==cfg[entry[2]]then found=true end end
   if cfg[entry[2]]~=''and not found then list:addOption(cfg[entry[2]])end
   list:setCurrentOption(cfg[entry[2]]~=''and cfg[entry[2]]or'Auto')
  end
  T.filling=false
 end
end
function T.selectPage(page)
 T.page=page=='party'and'party'or page=='help'and'help'or'settings'
 if not window then return end
 local title=T.page=='party'and'Teamhunt | Party'or T.page=='help'and'Teamhunt | Ayuda'or'Teamhunt | Movimiento'
 local size={width=388,height=T.page~='settings'and 368 or 316}
 local item=Helper and Helper.widgets and Helper.widgets[window]
 if item then item.dialogTitle=title;item.size=size end
 window:setSize(size)
 window.mainPage:setVisible(T.page=='settings');window.helpPage:setVisible(T.page=='help');window.partyPage:setVisible(T.page=='party')
 window.settingsTab:setOn(T.page=='settings');window.helpTab:setOn(T.page=='help');window.partyTab:setOn(T.page=='party')
 if T.page=='party'and HelperAutoParty and HelperAutoParty.mount then HelperAutoParty.mount(window.partyPage)end
 local shell=item and(item.floatingPanel or item.popupPanel)
 if shell and shell.widget and shell.widget.heading then shell.widget.heading:setText(title)end
 T.refresh()
end
function T.open(page)
 if not alive or not cfg then return false end
 if not window then
  importStyle('/targetbot/teamhunt.otui');window=UI.createWindow('TeamhuntWindow',g_ui.getRootWidget());T.window=window
  for _,key in ipairs({'role','guide','tank','follow','formation','waitTeam','support','leaderLoot','teamRefill','regroupMax','regroupLabel','radius','closeDistance','waitMax','searchMax','traffic','roleLabel','guideLabel','tankLabel','radiusLabel','closeLabel','waitLabel','searchLabel','helpText'})do window[key]=window:recursiveGetChildById(key)end
  if Helper and Helper.widgets and Helper.widgets[window]then Helper.widgets[window].dialogTitle='Teamhunt | Movimiento';Helper.widgets[window].compact=true end
  window.helpText:setText([[Teamhunt actua con tu party en pantalla.
Guia: quien sigues; Auto usa al lider de party.
Tanque: centro de combate. Rol: tu tarea.
Cerca: distancia al guia. Radio: combate.
Buscar: recuperar guia. Espera: reunir equipo.
Guia/tanque mantiene lure; seguidores forman.
Solo el lider recoge loot: los demas no dejan
su puesto por cuerpos cerca del lider.
Refill en equipo: salen juntos, cada uno hace
su refill y se esperan en el label de caza.
Party > Equipo: miembros, XP y lideres fiables.
Invitar: lista y frase para invitar/aceptar.
Relevo: lider en refill; Auto EK > Monk > RP > magos.
Pasar siempre a se aplica tambien fuera del refill.
Ajustes: expulsion XP, protegidos y comandos.
Party automatica tiene su propio ON/OFF.
Administrar party no exige TargetBot encendido.
Apoyo: curas, rescates y buffs del equipo.
Manual y escape siempre tienen prioridad.]])
  window.settingsTab.onClick=function()T.selectPage('settings')end
  window.partyTab.onClick=function()T.selectPage('party')end
  window.helpTab.onClick=function()T.selectPage('help')end
  window.master.onClick=function()
   if T.page=='party'and HelperAutoParty then HelperAutoParty.window.autoEnabled.onClick()
   else cfg.enabled=not cfg.enabled;T.tick(true)end
   T.refresh()
  end
  for _,key in ipairs({'follow','formation','waitTeam','support','leaderLoot','teamRefill'})do local field=key;window[field].onClick=function()cfg[field]=not cfg[field];T.tick(true);T.refresh()end end
  T.filling=true
  for _,entry in ipairs(roles)do window.role:addOption(entry[2])end
  for _,entry in ipairs(roles)do if cfg.role==entry[1]then window.role:setCurrentOption(entry[2])end end
  T.filling=false
  window.role.onOptionChange=function(widget)if not T.filling then local o=widget:getCurrentOption();if o then for _,r in ipairs(roles)do if o.text==r[2]then cfg.role=r[1]end end end end end
  for _,entry in ipairs({{'guide','guideName'},{'tank','tankName'}})do local key=entry[2];window[entry[1]].onOptionChange=function(widget)if not T.filling then local o=widget:getCurrentOption();if o then cfg[key]=o.text=='Auto'and''or o.text;T.tick(true)end end end end
  for _,entry in ipairs({{'radius',2,7,1},{'closeDistance',1,5,1},{'waitMax',0,10000,1000},{'searchMax',0,120000,1000},{'regroupMax',0,600000,1000}})do
   local key,low,high,mult=entry[1],entry[2],entry[3],entry[4];window[key]:setText(tostring(cfg[key]/mult))
   window[key].onTextChange=function(_,text)local n=tonumber(text);if n and n*mult>=low and n*mult<=high then cfg[key]=math.floor(n*mult)end end
  end
  window.supportSetup.onClick=function()if HelperPartySupport and HelperPartySupport.open then HelperPartySupport.open()end end
  window.close.onClick=function()window:hide()end
 end
 T.selectPage(type(page)=='string'and page or T.page);T.tick(true);T.refresh();window:show();window:raise();window:focus();return window
end
function T.bind(panel)
 ui=panel;local fresh=type(storage.teamhunt)~='table'
 storage.teamhunt=type(storage.teamhunt)=='table'and storage.teamhunt or{};cfg=storage.teamhunt
 if fresh then cfg.leaderLoot=true;cfg.teamRefill=true end
 for k,v in pairs(defaults)do if cfg[k]==nil then cfg[k]=v end end
 for _,key in ipairs({'guideName','tankName'})do cfg[key]=type(cfg[key])=='string'and cfg[key]:match('^%s*(.-)%s*$'):sub(1,80)or''end
 local validRole=false;for _,role in ipairs(roles)do if cfg.role==role[1]then validRole=true end end;if not validRole then cfg.role='auto'end
 cfg.closeDistance=math.max(1,math.min(5,math.floor(tonumber(cfg.closeDistance)or 3)))
 cfg.radius=math.max(2,math.min(7,tonumber(cfg.radius)or 6));cfg.waitMax=math.max(0,math.min(10000,tonumber(cfg.waitMax)or 6000))
 cfg.searchMax=math.max(0,math.min(120000,math.floor(tonumber(cfg.searchMax)or 10000)))
 cfg.regroupMax=math.max(0,math.min(600000,math.floor(tonumber(cfg.regroupMax)or 180000)))
 recovery=HelperTeamhuntRecovery.new();engine=E.new(cfg);T.engine=engine;T.config=cfg;T.ui=panel
 ui.tabs.teamhunt.onClick=function()cfg.enabled=not cfg.enabled;T.tick()end
 ui.tabs.teamhuntSetup.onClick=T.open
 method(ui.tabs.teamhuntSetup,'setTooltip','Teamhunt: movimiento, party, invitaciones, relevo y apoyo del equipo.')
 macro(20,function()local ok,err=pcall(T.tick);if not ok then release();engine.clear();recovery.clear();engine.reason='Teamhunt en pausa: '..tostring(err)
  pcall(diag.note,'error',tostring(err));pcall(diag.save,true)end end)
 ui.tabs.teamhunt:setOn(cfg.enabled==true)
end
