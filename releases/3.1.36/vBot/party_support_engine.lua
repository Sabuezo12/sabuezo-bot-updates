-- Party coordination rules. No native actions, network calls or movement here.
HelperPartySupportEngine={}
local E=HelperPartySupportEngine
E.buffs={
 Knight={words='utito mas sio',name='Train Party',duration=120000,cooldown=2000},
 Paladin={words='utamo mas sio',name='Protect Party',duration=120000,cooldown=2000},
 Sorcerer={words='utori mas sio',name='Enchant Party',duration=120000,cooldown=2000},
 Druid={words='utura mas sio',name='Heal Party',duration=120000,cooldown=2000},
 Monk={words='utevo mas sio',name='Enlighten Party',duration=120000,cooldown=300000}}
function E.key(name)return tostring(name or''):match('^%s*(.-)%s*$'):lower()end
function E.distance(a,b)
 if not a or not b or a.z~=b.z then return math.huge end
 return math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))
end
function E.inBuffArea(a,b)
 if not a or not b or a.z~=b.z then return false end
 local x,y=math.abs(a.x-b.x),math.abs(a.y-b.y)
 return y<=3 and x<=({[0]=3,[1]=3,[2]=2,[3]=1})[y]
end
-- Change 294 (Alfonso): the danger rule a member follows, by vocation. Sorcerer/Druid
-- ('mage'): 6+ monsters next to it and mana under 40%. Paladin/Monk ('mana'): mana under 20%;
-- the monsters around it do not count. Knight: none; it holds the pack and the Druid and Monk
-- heal it. Without a known vocation, by the role. Same rule in teamhunt_engine.lua.
E.dangerMana={mage=40,mana=20}
E.dangerCrowd=6
function E.dangerKind(voc,role)
 if voc=='Sorcerer'or voc=='Druid'then return'mage'end
 if voc=='Paladin'or voc=='Monk'then return'mana'end
 if voc=='Knight'then return end
 if role=='mage'or role=='healer'then return'mage'end
 if role=='ranged'or role=='support'then return'mana'end
end
-- Mana under the limit: true, false, or nil when it cannot be told. Exact mana comes only in
-- a requested sample; otherwise the Navi band: 2 = 10% or less, 1 = 25% or less, 0 = 35% or
-- more, each kept in between (band 1 is up to 34%, band 0 down to 26%).
function E.manaUnder(member,limit)
 if member.mp~=nil then return member.mp<limit end
 local band=member.manaBand
 if band==nil and member.manaLow==true then band=1 end
 if band==nil then return end
 if limit>=35 then if band>=1 then return true end;return end
 if band==2 then return true end
 if band==0 and limit<=26 then return false end
end
function E.rescueRank(v)return({Druid=1,Sorcerer=1,Paladin=2,Monk=3,Knight=4})[v]or 5 end
local function higherPriority(a,b)
 if not b then return true end
 if(a.mild==true)~=(b.mild==true)then return b.mild==true end
 local ar,br=E.rescueRank(a.member.voc),E.rescueRank(b.member.voc)
 if ar~=br then return ar<br end
 if a.severity~=b.severity then return a.severity>b.severity end
 return E.key(a.member.name)<E.key(b.member.name)
end
local function copyPos(p)return p and{x=p.x,y=p.y,z=p.z}end
local function role(v)return v=='Knight'and'tank'or(v=='Druid'or v=='Monk')and'heal'or'damage'end
local function usable(member)
 return member.confirmed==true and member.hp and member.hp>0 and member.pos~=nil and member.hostile~=true
end
function E.situation(member,monsters,cfg)
 if not usable(member)then return end
 local adjacent,attackers={},{}
 for _,monster in ipairs(monsters or{})do
  if monster.monster and monster.hp>0 and E.distance(member.pos,monster.pos)<=1 then adjacent[#adjacent+1]=monster end
  if monster.monster and monster.hp>0 and monster.victim and E.key(monster.victim)==E.key(member.name)then attackers[#attackers+1]=monster end
 end
 -- Change 291: a member who asked for help over Navi (a Paladin set as Mago, for example)
 -- counts like a Sorcerer/Druid, with the monsters it said it has if we see fewer (lag or
 -- out of sight).
 local asked=member.askedHelp==true
 local count=#adjacent
 if asked then count=math.max(count,tonumber(member.askedN)or 0)end
 -- Change 294 (Alfonso): danger only by the vocation's rule (E.dangerKind). It was 2 monsters
 -- next to a Sorcerer/Druid (4 = boxed), or low mana with monsters for a Paladin/Monk. An ask
 -- over Navi counts unless the mana we know says otherwise (the member measured itself).
 -- Health below the HP setting is still healed for everyone, Knights included.
 local kind=E.dangerKind(member.voc,member.role)
 local under
 if kind then under=E.manaUnder(member,E.dangerMana[kind])end
 local crowd=count>=E.dangerCrowd
 local boxed=kind=='mage'and crowd and(under==true or asked and under~=false)
 local starved=kind=='mana'and(under==true or asked and under~=false)
 local lowMana=under==true
 local hurt=member.hp<=cfg.rescueHp
 -- Only the Navi band is known and the rule could hold: an exact sample tells (S.samples).
 local unsure=kind~=nil and under==nil and not asked and(kind=='mage'and crowd or kind=='mana'and(#adjacent>0 or #attackers>0))
 if not boxed and not starved and not hurt then return nil,unsure end
 -- The EK walks there and challenges with exeta res only for a member in danger by its rule
 -- with monsters on it (change 270 called it for 2 monsters on a Sorcerer/Druid).
 local pressed=(boxed or starved)and count>=1
 local critical=member.hp<=25 or boxed or starved and count>=2
 local healOnly=member.voc=='Knight'
 local severity=math.max(0,cfg.rescueHp-member.hp)+(healOnly and 0 or count*4)+(critical and 70 or 25)+(lowMana and 25 or 0)
 local mild=starved and count==0 and not hurt
 return{member=member,adjacent=adjacent,attackers=attackers,boxed=boxed,lowMana=lowMana,critical=critical,severity=severity,
  healOnly=healOnly,pressed=pressed,mild=mild,starved=starved,unsure=unsure,
  reason=boxed and'mago rodeado con mana bajo'or starved and(count>0 and'mana bajo con monstruos encima'or'mana bajo')or'vida baja'},unsure
end
function E.new(options)
 local S={coverage={},lastBuff={},status='Sin party.',peers={},protectedUntil={}}
 local cfg=options.config
 local current,lease,previousTime,cooldownUntil,lastFrame
 -- Change 291: what this bot decided for the member it helps, to answer its ask over Navi.
 local decision
 local function enabled(f)return cfg.enabled~=false and f.enabled==true and f.inParty==true and f.self and f.self.hp>0 end
 -- Change 270: an EK has a small mana pool and exeta res costs 30: 10% is enough to help.
 local function ownMp(voc)return voc=='Knight'and math.min(cfg.minOwnMp,10)or cfg.minOwnMp end
 local function selfSafe(f)
  return not f.blocked and E.buffs[f.self.voc]~=nil and f.self.hp>=cfg.minOwnHp and f.self.mp~=nil and f.self.mp>=ownMp(f.self.voc)
 end
 local function eligibleHelper(m,own,kind)
  return usable(m)and m.support==true and m.rescue~=false and(kind~='heal'or m.heal~=false)and m.hp>=cfg.minOwnHp and(m.mp~=nil and m.mp>=ownMp(m.voc)or m.mp==nil and m.ready==true)and
    (not kind or role(m.voc)==kind)and E.distance(m.pos,own.pos)<=cfg.maxRange
 end
 local function elected(frame,victim,kind,moving)
  local best,cost
  for _,m in ipairs(frame.members)do
   if eligibleHelper(m,victim,kind)and(not moving or m.move~=false)and E.key(m.name)~=E.key(victim.name)and not m.trip then
    local value=E.distance(m.pos,victim.pos)*10+(m.voc=='Druid'and kind=='heal'and 0 or 1)
    if not best or value<cost or value==cost and E.key(m.name)<E.key(best.name)then best,cost=m,value end
   end
  end
  return best and E.key(best.name)==E.key(frame.self.name)
 end
 function S.confirmBuff(caster,vocation,affected,untilAt,time)
  local buff=E.buffs[vocation]
  if not buff or untilAt<=time or untilAt-time>buff.duration+1000 then return false end
  S.coverage[buff.words]=S.coverage[buff.words]or{}
  local coverage=S.coverage[buff.words]
  for _,name in ipairs(affected or{})do
   local key=E.key(name)
   if key~=''then coverage[key]={untilAt=untilAt,caster=caster}end
  end
  return true
 end
 function S.clear()
  current,lease,lastFrame=nil,nil,nil;S.current=nil;S.status='Apoyo desactivado.'
 end
 function S.active(time)
  return lease~=nil and time>=lease.at and time<lease.untilAt and time<lease.deadline
 end
 function S.name()return current and current.member.name or''end
 function S.release(time,reason)
  if lease then cooldownUntil=time+2000 end
  lease=nil;S.status=reason or'Equipo estable.'
 end
 function S.protected(name,time)
  local key=E.key(name);local peer=S.peers[key]
  return peer and peer.trip and time-peer.at<=12000 or time<(S.protectedUntil[key]or 0)
 end
 function S.update(frame)
  local t=frame.now
  decision=nil;S.decision=nil;S.samples={}
  if previousTime and t<previousTime then S.coverage={};S.lastBuff={};S.protectedUntil={};lease=nil;cooldownUntil=nil end
  previousTime=t;lastFrame=frame
  S.peers={};local roster={}
  for _,m in ipairs(frame.members or{})do
   local key=E.key(m.name);roster[key]=true;S.peers[key]=m
   if m.trip then S.protectedUntil[key]=t+60000 end
  end
  for _,coverage in pairs(S.coverage)do for key,state in pairs(coverage)do if not roster[key]or t>=state.untilAt then coverage[key]=nil end end end
  if not enabled(frame)then S.clear();return end
  local best
  if cfg.rescue~=false then
   for _,m in ipairs(frame.members)do
    if not m.self and not m.trip and E.distance(frame.self.pos,m.pos)<=cfg.maxRange then
     local danger,unsure=E.situation(m,frame.monsters,cfg)
     if danger and higherPriority(danger,best)then best=danger end
     -- Change 294: exact mana only where the answer changes what this bot does: a crowd on a
     -- Sorcerer/Druid (rare), or a Paladin/Monk with monsters when this bot is an EK or can
     -- give mana (a Paladin/Monk often hunts with mana in band 1).
     if unsure and m.visible and(E.dangerKind(m.voc,m.role)=='mage'or frame.self.voc=='Knight'or frame.canMana)then S.samples[#S.samples+1]=m.name end
    end
   end
  end
  -- Stability applies within a vocation tier; it never delays helping a mage.
  if current and best and E.key(best.member.name)~=E.key(current.member.name)then
   local m=S.peers[E.key(current.member.name)]
   local prior=m and not m.trip and E.distance(frame.self.pos,m.pos)<=cfg.maxRange and E.situation(m,frame.monsters,cfg)
   if prior and E.rescueRank(prior.member.voc)==E.rescueRank(best.member.voc)and prior.severity+20>=best.severity then best=prior end
  end
  current=best;S.current=best
  if not best then
   if lease then S.release(t,'Equipo estable; retomo el recorrido.')end
   S.status='Equipo estable.';return
  end
  S.protectedUntil[E.key(best.member.name)]=t+10000
  S.status='Apoyo a '..best.member.name..': '..best.reason
  local tankCall=best.pressed and role(frame.self.voc)=='tank'
  local key=E.key(best.member.name)
  local function decide(ok,why)decision={name=key,ok=ok,why=why};S.decision=decision end
  if not selfSafe(frame)or cfg.move==false or best.healOnly or not best.critical and not tankCall or frame.busy then
   decide(false,not selfSafe(frame)and'vida o mana bajos'or cfg.move==false and'apoyo sin moverse'or
    frame.busy and'ocupado'or best.healOnly and'sin rescate'or role(frame.self.voc)=='tank'and'sin peligro'or'no soy EK')
   if lease then S.release(t,frame.blocked and'Apoyo en pausa por seguridad.'or'Apoyo desde mi posicion.')end
   return
  end
  if not elected(frame,best.member,role(frame.self.voc),true)then
   decide(nil,'va otro')
   if lease then S.release(t,'Otro companero esta mejor situado para acercarse.')end;return
  end
  if cooldownUntil and t<cooldownUntil then decide(nil,'reintento');return end
  if not lease or lease.name~=key then
   lease={name=key,at=t,untilAt=t+600,deadline=t+8000,progressAt=t,pos=copyPos(frame.self.pos),hp=best.member.hp,count=#best.adjacent}
  else
   if E.distance(lease.pos,frame.self.pos)>0 or best.member.hp>lease.hp or #best.adjacent<lease.count then
    lease.progressAt=t;lease.pos=copyPos(frame.self.pos);lease.hp=best.member.hp;lease.count=#best.adjacent
   end
   if t>=lease.deadline or t-lease.progressAt>3000 then decide(nil,'reintento');S.release(t,'Apoyo sin avance; libero el movimiento y reintento.');return end
   lease.untilAt=t+600
  end
  decide(true,'voy')
 end
 -- Change 291: the answer to a member who asked for help: true (I come), false with the
 -- reason, or nil with the reason (another Knight goes, or I retry).
 function S.helpVerdict(name,frame)
  local k=E.key(name)
  if not frame or not frame.self or not enabled(frame)then return false,'apoyo apagado'end
  if cfg.rescue==false then return false,'rescate apagado'end
  if frame.self.voc~='Knight'then return false,'no soy EK'end
  local m=S.peers[k]
  if not m or not m.pos or E.distance(frame.self.pos,m.pos)>cfg.maxRange then return false,'lejos'end
  if decision and decision.name==k then return decision.ok,decision.why end
  if current then return false,'ayudo a '..current.member.name end
  return false,'no te veo en peligro'
 end
 function S.movePlan(frame)
  if not S.active(frame.now)or not current then return end
  local distance=role(frame.self.voc)=='tank'and 1 or role(frame.self.voc)=='heal'and 5 or 4
  if current.lowMana and frame.canMana then distance=1 end
  return{pos=current.member.pos,precision=distance,name=current.member.name,range=cfg.maxRange}
 end
 function S.healPlan(frame)
  if not enabled(frame)or cfg.rescue==false or cfg.heal==false or frame.self.heal==false or not selfSafe(frame)or frame.busy then return end
  if frame.self.voc~='Druid'and frame.self.voc~='Monk'then return end
  -- A full-health boxed mage needs space, not Sio: heal the next injured ally.
  local best
  for _,m in ipairs(frame.members)do
   if not m.self and not m.trip and m.visible and m.hp and m.hp<=cfg.rescueHp and E.distance(frame.self.pos,m.pos)<=7 then
    local danger=E.situation(m,frame.monsters,cfg)
    if danger and higherPriority(danger,best)then best=danger end
   end
  end
  local m=best and best.member;if not m then return end
  if m.hp>25 and not elected(frame,m,'heal')then return end
  return m
 end
 function S.tauntPlan(frame)
  if not current or current.healOnly or cfg.taunt==false or frame.self.voc~='Knight'or not selfSafe(frame)or frame.busy then return end
  if not elected(frame,current.member,'tank')then return end
  for _,monster in ipairs(current.adjacent)do
   if E.distance(frame.self.pos,monster.pos)<=1 then return{words='exeta res',level=20,mana=30,cooldown=2000,group=3}end
  end
 end
 function S.targetPriority(monster,time)
  if not current or current.healOnly or not lastFrame or not enabled(lastFrame)or time-lastFrame.now>600 or not selfSafe(lastFrame)then return 0 end
  if not monster or monster.monster~=true or monster.hp<=0 then return 0 end
  if E.distance(monster.pos,current.member.pos)<=1 or E.key(monster.victim)==E.key(current.member.name)then
   return 60+math.min(100,current.severity)
  end
  return 0
 end
 function S.buffPlan(frame)
  if cfg.buffs==false or not enabled(frame)or frame.blocked or frame.busy or current or frame.self.hp<85 or frame.self.mp<cfg.buffMana then return end
  local buff=E.buffs[frame.self.voc];if not buff or(frame.self.level or 0)<32 then return end
  if frame.now<(S.lastBuff[buff.words]or 0)then return end
  local affected,missing={},0;local coverage=S.coverage[buff.words]or{}
  for _,m in ipairs(frame.members)do
   if usable(m)and m.visible and E.inBuffArea(frame.self.pos,m.pos)then
    affected[#affected+1]=m.name
    local state=coverage[E.key(m.name)]
    if not state or state.untilAt-frame.now<=5000 then missing=missing+1 end
   end
  end
  if #affected<2 or missing==0 then return end
  -- Same-vocation casters elect the one covering the most present teammates.
  local best,bestCount
  for _,m in ipairs(frame.members)do
   if usable(m)and m.support and m.buffs~=false and m.voc==frame.self.voc and m.hp>=85 and(m.mp~=nil and m.mp>=cfg.buffMana or m.mp==nil and m.buffReady==true)and not m.trip then
    local count=0;for _,name in ipairs(affected)do local ally=S.peers[E.key(name)];if ally and E.inBuffArea(m.pos,ally.pos)then count=count+1 end end
    if count>=2 and(not best or count>bestCount or count==bestCount and E.key(m.name)<E.key(best.name))then best,bestCount=m,count end
   end
  end
  if best and E.key(best.name)~=E.key(frame.self.name)then return end
  return{words=buff.words,name=buff.name,voc=frame.self.voc,affected=affected,duration=buff.duration,cooldown=buff.cooldown,level=32}
 end
 function S.healthPlan(frame)
  if cfg.healthItems~=true or cfg.rescue==false or not enabled(frame)or not selfSafe(frame)or frame.busy then return end
  local best
  for _,m in ipairs(frame.members)do
   if not m.self and not m.trip and m.visible and m.hp and m.hp<=cfg.rescueHp and E.distance(frame.self.pos,m.pos)<=1 then
    local danger=E.situation(m,frame.monsters,cfg)
    if danger and higherPriority(danger,best)then best=danger end
   end
  end
  local victim=best and best.member;if not victim then return end
  local donor,cost
  for _,m in ipairs(frame.members)do
   if eligibleHelper(m,victim)and not m.trip and m.healthAid==true and E.key(m.name)~=E.key(victim.name)then
    local distance=E.distance(m.pos,victim.pos)
    if distance<=1 and(not donor or distance<cost or distance==cost and E.key(m.name)<E.key(donor.name))then donor,cost=m,distance end
   end
  end
  if donor and E.key(donor.name)==E.key(frame.self.name)then return victim end
 end
 function S.manaPlan(frame)
  if cfg.manaItems~=true or not current or current.healOnly or not selfSafe(frame)or frame.busy then return end
  local m=current.member
  if m.mp==nil or m.mp>cfg.manaLow or not m.visible or E.distance(frame.self.pos,m.pos)>1 then return end
  local best,cost
  for _,helper in ipairs(frame.members)do
   if eligibleHelper(helper,m)and not helper.trip and helper.manaAid==true and E.key(helper.name)~=E.key(m.name)then
    local distance=E.distance(helper.pos,m.pos)
    if distance<=1 and(not best or distance<cost or distance==cost and E.key(helper.name)<E.key(best.name))then best,cost=helper,distance end
   end
  end
  if best and E.key(best.name)~=E.key(frame.self.name)then return end
  return m
 end
 return S
end
return E
