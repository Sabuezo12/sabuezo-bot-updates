-- Party roles, phases and formation preferences. No native APIs or movement.
HelperTeamhuntEngine={}
local E=HelperTeamhuntEngine
function E.key(s)return tostring(s or''):match('^%s*(.-)%s*$'):lower()end
function E.distance(a,b)
 if not a or not b or a.z~=b.z then return math.huge end
 return math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))
end
function E.point(p)return p and{x=p.x,y=p.y,z=p.z}end
function E.valid(m)return m and m.confirmed==true and m.hp and m.hp>0 and not m.hostile end
function E.member(m)return m and m.confirmed==true and m.hp~=0 and not m.hostile end
function E.role(m)
 if m.role and m.role~='auto'then return m.role end
 return({Knight='tank',Paladin='ranged',Druid='healer',Sorcerer='mage',Monk='support'})[m.voc]or'ranged'
end
-- Change 294 (Alfonso): the danger rule a member follows, by vocation. Sorcerer/Druid
-- ('mage'): 6+ monsters next to it and mana under 40%. Paladin/Monk ('mana'): mana under 20%;
-- the monsters around it do not count. Knight: none; it holds the pack and the Druid and Monk
-- heal it. Without a known vocation, by the role. Same rule in party_support_engine.lua.
E.dangerMana={mage=40,mana=20}
E.dangerCrowd=6
function E.dangerKind(m)
 if not m then return end
 local v=m.voc
 if v=='Sorcerer'or v=='Druid'then return'mage'end
 if v=='Paladin'or v=='Monk'then return'mana'end
 if v=='Knight'then return end
 if m.role=='mage'or m.role=='healer'then return'mage'end
 if m.role=='ranged'or m.role=='support'then return'mana'end
end
function E.isTank(m,tank)
 return E.role(m)=='tank'or tank and E.key(m.name)==E.key(tank.name)
end
-- Change 285 (Alfonso: "que puedan asignarse un rol de tanque y demas en caso que falte una
-- voc"): who tanks, best first. Tanque chosen by hand, the Knight, then the Monk (it fights in
-- melee), then the Paladin. A member with another role chosen by hand never tanks; a Druid or
-- Sorcerer on Automatico neither (only casters left: the guide, as before).
function E.tankRank(m)
 if not m then return end
 if m.role=='tank'then return 0 end
 if m.role and m.role~='auto'then return end
 return({Knight=1,Monk=2,Paladin=3})[m.voc]
end
function E.side(a,b)
 if not a or not b or a.z~=b.z then return end
 if a.x==b.x and a.y~=b.y then return a.y<b.y and 0 or 2 end
 if a.y==b.y and a.x~=b.x then return a.x>b.x and 1 or 3 end
end
local labels={off='Teamhunt apagado.',solo='Teamhunt espera una party.',apart='Teamhunt espera a tu party en pantalla.',safety='Tu control y seguridad tienen prioridad.',
 travel='Siguiendo al guia.',rejoin='Recuperando al guia con Follow/Navi.',combat='Peleando en formacion.',
 wait='Reuniendo y recuperando al equipo.',refill='Supplies y regreso al equipo.',busy='Viaje u operacion en curso.',
 assist='Apoyando al companero en peligro.'}
function E.new(cfg)
 local S={phase='off',reason=labels.off}
 local frame,guide,tank,anchor,anchorAt,seenAt,waitAt,waitUntil,post,postAt,progressAt,lastPos,previousTime,blockedUntil
 local guidePos,guideKey,guideMovedAt,heading
 local dangerAt,approach=nil,{}
 -- Change 293: the guide's wait for a team out of sight (start, and no wait until).
 -- Change 297: apartAt is now {at, best={member -> closest distance}, bestAt}.
 local apartAt,apartUntil
 local function state(phase,reason)
  S.phase=phase;S.reason=reason or labels[phase];S.guide=guide;S.tank=tank;S.post=post
  S.active=phase~='off'and phase~='solo';return S
 end
 local function find(name)
  local k=E.key(name);if k==''then return end
  for _,m in ipairs(frame.members or{})do if E.member(m)and E.key(m.name)==k then return m end end
 end
 local function available(name)
  local m=find(name);return m and not m.trip and m or nil
 end
 local function selectTank()
  local chosen=available(cfg.tankName);if chosen then return chosen end
  -- Two of the same kind: the guide (party leader) first, so the one who leads the route also
  -- tanks and keeps its route lure; then by name, the same on every bot.
  local lead=E.key(cfg.guideName)~=''and E.key(cfg.guideName)or E.key(frame.partyLeader)
  local function score(m)
   local rank=m and E.member(m)and not m.trip and E.tankRank(m)
   return rank and rank*2-(E.key(m.name)==lead and 1 or 0)or nil
  end
  local best,bestScore
  for _,m in ipairs(frame.members or{})do
   local value=score(m)
   if value and(not best or value<bestScore or value==bestScore and E.key(m.name)<E.key(best.name))then best,bestScore=m,value end
  end
  -- The tank stays while nobody ranks better: a member out of sight does not flip it.
  if tank then
   local old=find(tank.name);local value=score(old)
   if value and(not bestScore or value<=bestScore)then return old end
  end
  return best
 end
 local function selectGuide()
  local chosen=available(cfg.guideName);if chosen then return chosen end
  chosen=available(frame.partyLeader);if chosen then return chosen end
  -- Change 293: the party leader is another member this bot does not list right now (off
  -- screen, the party view missed it): it stays the guide and Follow/Navi look for it. A member
  -- took its place ('guio yo') and walked or held its own route meanwhile.
  local leader=E.key(frame.partyLeader)
  if leader~=''and leader~=E.key(frame.self and frame.self.name)and not find(frame.partyLeader)then return nil end
  if frame.followEnabled~=false then chosen=available(frame.followName);if chosen then return chosen end end
  -- Native off-screen entries may temporarily omit the leadership shield.
  if guide then chosen=available(guide.name);if chosen then return chosen end end
  return tank or(E.valid(frame.self)and not frame.self.trip and frame.self)
 end
 local function observeGuide(t)
  if not guide or not guide.pos then return end
  local identity=E.key(guide.name)
  if guideKey~=identity or not guidePos or guidePos.z~=guide.pos.z then
   guideKey=identity;heading=nil;guideMovedAt=t
  elseif E.distance(guidePos,guide.pos)>0 then
   local dx,dy=guide.pos.x-guidePos.x,guide.pos.y-guidePos.y
   if math.max(math.abs(dx),math.abs(dy))<=5 then
    heading={x=dx==0 and 0 or dx>0 and 1 or -1,y=dy==0 and 0 or dy>0 and 1 or -1}
   else heading=nil end
   guideMovedAt=t
  end
  if not heading then
   local vectors={[0]={0,-1},[1]={1,0},[2]={0,1},[3]={-1,0},[4]={1,-1},[5]={1,1},[6]={-1,1},[7]={-1,-1}}
   local v=vectors[guide.direction];if v then heading={x=v[1],y=v[2]}end
  end
  guidePos=E.point(guide.pos);S.heading=heading
 end
 local function pressure(p,range)
  local n=0;for _,m in ipairs(frame.monsters or{})do if m.hp>0 and E.distance(p,m.pos)<=range then n=n+1 end end;return n
 end
 -- Change 269: which side of a centre the monsters are on (unit vector), `around` when they
 -- surround it. RL: the casters stand on the far side of the EK from the box. With `within`
 -- only the monsters next to that tile count (the ones a lurer is bringing).
 local function packSide(centre,range,within)
  if not centre then return end
  local sx,sy,n=0,0,0
  for _,m in ipairs(frame.monsters or{})do
   if m.hp>0 and m.pos and m.pos.z==centre.z and E.distance(m.pos,centre)<=range and(not within or E.distance(m.pos,within)<=2)then
    sx=sx+m.pos.x-centre.x;sy=sy+m.pos.y-centre.y;n=n+1
   end
  end
  if n==0 then return end
  local x,y=sx/n,sy/n;local length=math.sqrt(x*x+y*y)
  if length<0.35 then return{x=0,y=0,n=n,around=true}end
  return{x=x/length,y=y/length,n=n}
 end
 local function towards(p,centre,side)
  if not p or not centre or not side or side.around then return 0 end
  return(p.x-centre.x)*side.x+(p.y-centre.y)*side.y
 end
 S.towards=towards
 local function teamCentre(f)
  local sx,sy,n=0,0,0
  for _,m in ipairs(f.members or{})do
   if not m.self and E.valid(m)and not m.trip and m.visible and m.pos and f.self.pos and m.pos.z==f.self.pos.z then sx=sx+m.pos.x;sy=sy+m.pos.y;n=n+1 end
  end
  if n>0 then return{x=math.floor(sx/n+0.5),y=math.floor(sy/n+0.5),z=f.self.pos.z}end
 end
 -- Change 269: a caster with monsters on it keeps casting while help can reach it (RL: the
 -- EK comes and challenges them with exeta res, a Druid or Monk heals, a member gives potions). It only steps away
 -- after 1.2 s with nobody able to help, or below 25% health.
 -- Change 295 (Alfonso: "que se aparten a algun miembro de la party que lo pueda socorrer"): who
 -- a member stepping away walks towards. The one who helps with what it lacks first, then the
 -- closest (15 SQM, same floor). Health: a Druid/Monk healer, potions for others, the Knight.
 -- Mana: mana potions, a healer, the Knight. A crowd on a mage: the Knight (exeta res), a healer.
 -- The team tank that is not a Knight comes last. A Knight that said no over Navi is skipped.
 local rescueRanks={
  life={heal=1,health=2,knight=3,mana=4,tank=5},
  mana={mana=1,heal=2,knight=3,health=4,tank=5},
  crowd={knight=1,heal=2,health=3,mana=4,tank=5}}
 local function rescuerFor(me,need,said)
  local ranks=rescueRanks[need];local best,bestRank,bestD,bestWhy
  if not ranks or not me.pos then return end
  for _,m in ipairs(frame.members or{})do
   if not m.self and E.valid(m)and not m.trip and not m.dead and m.pos and m.pos.z==me.pos.z and m.support~=false then
    local d=E.distance(me.pos,m.pos);local key=E.key(m.name);local rank,why
    if d<=15 then
     local able=(m.hp or 0)>=50
     local function offer(kind,text)local r=ranks[kind];if r and(not rank or r<rank)then rank,why=r,text end end
     if able and(m.voc=='Druid'or m.voc=='Monk')then offer('heal','puede curarme')end
     if able and m.healthAid==true then offer('health','puede darme vida')end
     if able and m.manaAid==true then offer('mana','puede darme mana')end
     if m.voc=='Knight'and said[key]~=false then offer('knight','puede quitarme los monstruos')end
     if tank and E.key(tank.name)==key then offer('tank','es el tanque')end
    end
    if rank and(not best or rank<bestRank or rank==bestRank and(d<bestD or d==bestD and key<E.key(best.name)))then
     best,bestRank,bestD,bestWhy=m,rank,d,why
    end
   end
  end
  if best then return{name=best.name,pos=E.point(best.pos),why=bestWhy,distance=bestD}end
 end
 -- Change 294 (Alfonso): in danger only by the vocation's rule (E.dangerKind); it was 2
 -- monsters next to a Sorcerer/Druid, or 1 below 60% health. Below 25% health with a monster
 -- next to it, it still steps away (safety net, as before).
 local function underAttack(t,kind)
  local me=frame.self;local adjacent=0
  for _,m in ipairs(frame.monsters or{})do if m.hp>0 and m.pos and E.distance(me.pos,m.pos)<=1 then adjacent=adjacent+1 end end
  local hp=me.hp or 100;local mp=type(me.mp)=='number'and me.mp or nil
  local low=kind~=nil and mp~=nil and mp<E.dangerMana[kind]
  local ruled=low and(kind=='mana'or adjacent>=E.dangerCrowd)
  if not ruled and not(adjacent>=1 and hp<=25)then dangerAt=nil;approach={};S.dangerCount=nil;return false end
  if adjacent==0 then
   -- A Paladin or Monk out of mana with nothing on it: no help to wait for and nothing to
   -- step away from; it stops luring (S.update) until its mana is back.
   dangerAt=nil;approach={};S.dangerCount=nil
   return false,'mana '..math.floor(mp)..'%; sin monstruos encima'
  end
  dangerAt=dangerAt or t;S.dangerCount=adjacent
  -- Change 291: the Knights' answers over Navi to our ask for help (teamhunt.lua asks):
  -- "voy" keeps us casting even before he is seen coming; a clear "no" from all of them, with
  -- nobody else able to help, steps away at once instead of after 1.2 s.
  local help,refused,undecided
  local said={}
  for _,m in ipairs(frame.members or{})do
   local reply=not m.self and E.member(m)and not m.trip and m.helpReply
   if type(reply)=='table'then
    said[E.key(m.name)]=reply.ok
    if reply.ok==true then help=help or m.name..' viene (aviso Navi)'
    elseif reply.ok==false then refused=refused or m.name..' no puede ('..tostring(reply.why or'?')..')'
    else undecided=true end
   end
  end
  for _,m in ipairs(frame.members or{})do
   if not m.self and E.valid(m)and not m.trip and m.visible and m.pos and m.support~=false then
    local d=E.distance(m.pos,me.pos);local key=E.key(m.name);local seen=approach[key]
    if not seen or d<seen.d then seen={d=d,at=t};approach[key]=seen elseif d>seen.d then seen.d=d end
    if d<=7 then
     if E.role(m)=='tank'and said[key]~=false and(d<=1 or t-seen.at<=2500)then help=help or m.name..' viene a ayudar';break end
     if(m.hp or 0)>=50 then
      if(m.voc=='Druid'or m.voc=='Monk')then help=help or m.name..' puede curarme'
      elseif m.healthAid==true or m.manaAid==true then help=help or m.name..' puede darme vida o mana'end
     end
    end
   end
  end
  -- Change 285: a Druid heals itself, so it keeps casting while health and mana last (with
  -- nobody else to help it stepped away at full health and stopped hitting the pack).
  if not help and me.voc=='Druid'and hp>40 and(me.mp or 100)>=25 then help='me curo yo'end
  local text=adjacent..' monstruos encima'..(low and(', mana '..math.floor(mp)..'%')or'')
  if t-dangerAt<1200 and not(refused and not help and not undecided)then return false,text..'; aguanto'end
  if help and hp>25 then return false,text..'; '..help end
  -- Change 295: towards a member who can help (planEscape in teamhunt.lua walks there).
  S.rescuer=rescuerFor(me,hp<=25 and'life'or kind=='mage'and adjacent>=E.dangerCrowd and'crowd'or'mana',said)
  return true,text..(hp<=25 and'; vida critica, me aparto'or refused and('; '..refused..', me aparto')or'; nadie puede ayudar, me aparto')..
   (S.rescuer and(' hacia '..S.rescuer.name..' ('..S.rescuer.why..')')or'')
 end
 local function notReady()
  for _,m in ipairs(frame.members or{})do
   if E.member(m)and not m.trip then
    -- Change 269: only who is with the team or catching up (same floor, 20 SQM) stops the
    -- guide; a member in the temple, another floor or a refill is Follow's job. An EK
    -- fights and challenges with little mana: only the casters' mana is waited for.
    local near=m.self or m.visible and E.distance(frame.self.pos,m.pos)<=(cfg.teamRange or 8)
    if near then
     local knight=m.voc=='Knight'
     if m.hp and m.hp<(cfg.readyHp or 60)then return m.name..' recuperando vida'end
     if not knight and(m.manaLow or m.mp and m.mp<25)then return m.name..' con mana bajo'end
     if not knight and m.team and m.ready==false then return m.name..' recuperando recursos'end
    elseif m.pos and E.distance(frame.self.pos,m.pos)<=20 then return m.name..' rezagado'end
   end
  end
 end
 -- Change 293: this bot leads the team: the Teamhunt guide written in the window, else the
 -- party leader.
 local function leads(f)
  local own=E.key(f.self and f.self.name)
  local named=E.key(cfg.guideName)
  if named~=''then return named==own end
  return own~=''and E.key(f.partyLeader)==own
 end
 -- Change 293: with the whole team out of sight the guide walked on with its route and nobody
 -- caught up (4 in a party: the leader never stopped). It now waits for a teammate known to be
 -- coming (same floor, 30 SQM, not on refill), 30 s at a time and then walks 15 s.
 -- Change 297 (Alfonso: "el leader por un lado y la party por otro en vez de que siempre se
 -- junten con el leader"): it waited only with nobody on its screen and only for who was 30 SQM
 -- away or less; with one member next to it the rest were left behind (live 2026-12-06 14:15:
 -- Sabu back from refill, Divine at 27 SQM and Chapo at 38). Now, with or without company, it
 -- waits for every member of the hunt that is away (out of sight or beyond 12 SQM; same floor up
 -- to 100 SQM, 1-2 floors away up to 30 SQM; not on refill, not dead) while they keep getting
 -- closer: 20 s with nobody closer than before and it walks its route 15 s, then waits again.
 local function apartWait(f,t)
  if cfg.waitTeam==false or not f.self or not f.self.pos or not leads(f)or pressure(f.self.pos,1)>0 then apartAt=nil;return end
  local own=f.self.pos
  local who,far,shown,floor
  local away={}
  for _,m in ipairs(f.members or{})do
   if not m.self and E.member(m)and not m.trip and not m.dead and m.pos then
    local d=E.distance(own,m.pos);local other=false
    if d==math.huge then
     local dz=math.abs(m.pos.z-own.z);local xy=math.max(math.abs(m.pos.x-own.x),math.abs(m.pos.y-own.y))
     d=dz<=2 and xy<=30 and xy+10*dz or nil;other=true
    elseif d>100 then d=nil end
    if d and(not m.visible or d>12)then
     away[E.key(m.name)]=d
     if not far or d>far then who,far,shown,floor=m.name,d,m.visible==true,other end
    end
   end
  end
  if not who then apartAt=nil;return end
  if apartUntil and t<apartUntil then return end
  if not apartAt then apartAt={at=t,best={},bestAt=t}end
  -- Someone new away, or closer than it has been in this wait: they are coming.
  for k,d in pairs(away)do
   local best=apartAt.best[k]
   if not best or d<best then apartAt.best[k]=d;apartAt.bestAt=t end
  end
  if t-apartAt.bestAt>=20000 then apartAt=nil;apartUntil=t+15000;return end
  if floor then return who..' en otro piso; el guia espera'end
  return who..(shown and' lejos a 'or' fuera de vista a ')..far..' SQM; el guia espera'
 end
 function S.clear()
  guide,tank,anchor,anchorAt,waitAt,post,postAt,progressAt,lastPos,seenAt=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
  S.combat=false;S.hold=false;S.waiting=false;S.ready=false;S.post=nil;S.guide=nil;S.tank=nil
  S.escort=false;S.forming=false;guidePos=nil;guideKey=nil;heading=nil;S.heading=nil
  S.free=false;S.escape=false;S.bringing=false;S.area=nil;S.danger=nil;S.packTank=nil;S.packGuide=nil;S.packBring=nil;S.holdGround=false
  dangerAt=nil;approach={};S.dangerCount=nil;S.rescuer=nil
 end
 function S.update(f)
  frame=f;local t=f.now
  local wasForming=S.forming
  if previousTime and t<previousTime then S.clear();blockedUntil=nil;waitUntil=nil;apartAt=nil;apartUntil=nil end;previousTime=t
  S.combat=false;S.hold=false;S.waiting=false;S.ready=false;S.escort=false;S.forming=false;S.ownGuide=false
  S.free=false;S.escape=false;S.bringing=false;S.area=nil;S.danger=nil;S.packBring=nil;S.holdGround=false;S.rescuer=nil
  if not f.enabled then S.clear();return state('off')end
  local count=0;for _,m in ipairs(f.members or{})do if E.member(m)then count=count+1 end end
  if not f.inParty or count<2 then S.clear();return state('solo')end
  if f.withTeam==false then
   S.clear()
   -- Change 299: not while it goes to refill (supplies short or on the trip). This branch came
   -- before the refill checks below: Sabu stopped in the middle of his refill 2026-12-06 16:51
   -- ("Rod Master fuera de vista a 12 SQM; el guia espera") and the team kept following him.
   local behind
   if f.trip or f.needsRefill then apartAt=nil else behind=apartWait(f,t)end
   if behind then S.waiting=true;S.hold=true;return state('wait',behind)end
   return state('apart')
  end
  -- Keep identities through a boat dialogue or a shop transaction.
  if not f.busy or not guide then
   tank=selectTank();local nextGuide=selectGuide()
   if guide and nextGuide and E.key(guide.name)~=E.key(nextGuide.name)then anchor=nil;post=nil;waitAt=nil end
   guide=nextGuide
  else guide=find(guide.name)or guide;tank=tank and(find(tank.name)or tank)end
  observeGuide(t)
  S.packGuide=guide and guide.pos and packSide(guide.pos,6)or nil
  if f.blocked then post=nil;return state('safety')end
  if f.busy then post=nil;return state(f.trip and'refill'or'busy')end
  if f.needsRefill or f.trip then post=nil;return state('refill')end
  if f.rescue then post=nil;return state('assist')end
  -- Change 293: the guide follows nobody. The party leader with Follow on had its Follow
  -- yielding to CaveBot all the time, this returned here before the team wait, and the leader
  -- never stopped for anybody.
  local leading=guide~=nil and E.key(guide.name)==E.key(f.self.name)
  S.ownGuide=leading
  if f.followWaiting and not leading then post=nil;return state('rejoin','Follow en espera; conserva su recuperacion y tu ruta.')end
  if f.followYielding and not leading then post=nil;return state('rejoin','CaveBot continua; Follow espera un acceso comprobado al guia.')end
  tank=tank or guide
  local ownGuide=guide and E.key(guide.name)==E.key(f.self.name)
  S.ownGuide=ownGuide==true
  S.escort=cfg.follow~=false and not ownGuide and not E.isTank(f.self,tank)and guide and
   guide.visible==true and E.distance(f.self.pos,guide.pos)<=12 or false
  local visibleTank=tank and tank.visible and tank.pos and tank.pos.z==f.self.pos.z
  local enemies=visibleTank and pressure(tank.pos,4)or 0
  S.packTank=visibleTank and packSide(tank.pos,6)or nil
  -- Change 294: every Sorcerer, Druid, Paladin and Monk measures its own danger by its rule
  -- (the tank and the guide never step away). A Paladin/Monk under 20% mana stops luring.
  local kind=not E.isTank(f.self,tank)and E.dangerKind(f.self)or nil
  if kind and not ownGuide then local escape,why=underAttack(t,kind);S.escape=escape==true;S.danger=why else dangerAt=nil;S.dangerCount=nil end
  local starved=kind=='mana'and not ownGuide and type(f.self.mp)=='number'and f.self.mp<E.dangerMana.mana
  if visibleTank then
   seenAt=t
   if not anchor or E.distance(anchor,tank.pos)>2 then anchor=E.point(tank.pos);anchorAt=t;post=nil end
   if tank.walking and enemies==0 then anchor=E.point(tank.pos);anchorAt=t;post=nil end
  else anchor=nil;anchorAt=nil;post=nil end
  local settled=visibleTank and t-(anchorAt or t)>=100 and enemies>0
  if S.escort and E.role(guide)~='tank'and(guide.walking or t-(guideMovedAt or t)<100)then settled=false end
  if guide and guide.walking and E.distance(guide.pos,tank and tank.pos)>(cfg.radius or 6)then settled=false end
  -- Change 297: the guide also waits for the members away when part of the team is with it
  -- (not while it fights the monsters around the tank; CaveBot does not walk then).
  local behind
  if ownGuide and not settled then behind=apartWait(f,t)else apartAt=nil end
  if behind then post=nil;S.waiting=true;S.hold=true;return state('wait',behind)end
  -- A bounded readiness hold only controls a bot guide, never a manual player.
  local reason=cfg.waitTeam~=false and ownGuide and notReady()
  if reason and pressure(f.self.pos,1)==0 and(not waitUntil or t>=waitUntil)then
   waitAt=waitAt or t
   if t-waitAt<(cfg.waitMax or 6000)then
    post=nil;S.waiting=true;S.hold=true;return state('wait',reason..'; espera breve del guia.')
   end
   waitAt=nil;waitUntil=t+10000
  elseif not reason then waitAt=nil end
  if settled and E.distance(f.self.pos,tank.pos)<=(cfg.radius or 6)+2 then
   S.combat=true;S.ready=true;S.hold=true
   -- Change 269 (RL roles): the EK boxes and the RP/Monk fight and lure on their own TargetBot
   -- rule inside the team area; only the casters (Sorcerer/Druid) take posts. A lurer away
   -- from the EK with monsters on it walks back past the EK so they end up on him.
   local isTank=E.isTank(f.self,tank);local role=E.role(f.self)
   local lurer=not isTank and(role=='ranged'or role=='support')
   local own=lurer and packSide(tank.pos,(cfg.radius or 6)+2,f.self.pos)
   -- Change 285: never onto a Druid or Sorcerer left as tank (unless chosen as Tanque).
   local onCaster=(tank.voc=='Druid'or tank.voc=='Sorcerer')and E.role(tank)~='tank'and
    E.key(tank.name)~=E.key(cfg.tankName)
   S.bringing=lurer and not onCaster and own~=nil and not own.around and own.n>=2 and E.distance(f.self.pos,tank.pos)>=3 and
    (not blockedUntil or t>=blockedUntil)or false
   S.packBring=S.bringing and own or nil
   S.free=isTank or lurer and not S.bringing and not starved
   if S.free then
    post=nil
    S.area=isTank and{teamCentre(f)or E.point(tank.pos),cfg.radius or 6}or{E.point(tank.pos),cfg.radius or 6}
    return state('combat',isTank and'Tanque: peleo con mi regla dentro del area del equipo.'or'Peleo con mi regla cerca del tanque.')
   end
   if S.danger and S.dangerCount and not S.escape and not S.bringing then
    -- Monsters on a caster while help can still come: it stands and keeps casting; no new
    -- post until they are gone or the escape is decided (RL: the mage does not run).
    S.holdGround=true;S.hold=true;post=nil
    return state('combat',S.danger)
   end
   if cfg.formation~=false and(not blockedUntil or t>=blockedUntil)then
    S.hold=true
    if not wasForming then post=nil end
    if post and E.distance(post,tank.pos)>(cfg.radius or 6)then post=nil end
    if post then
     if not lastPos or E.distance(lastPos,f.self.pos)>0 then lastPos=E.point(f.self.pos);progressAt=t end
     if E.distance(post,f.self.pos)>0 and(t-(progressAt or t)>2500 or t-(postAt or t)>7000)then
      post=nil;S.hold=S.escort;blockedUntil=t+1200
      return state('travel','Formacion sin avance: cedo al Follow y reintento.')
     end
    end
    S.forming=true
   else post=nil;S.hold=S.escort or S.escape end
   return state('combat',S.bringing and'Llevo mis monstruos hacia el tanque.'or S.escape and S.danger or nil)
  end
  if not S.escort or wasForming or post and not S.guideBounds(post)then post=nil end
  if S.escort or S.escape and not ownGuide then S.hold=true end
  if ownGuide then return state('travel','Guiando al equipo por tu ruta.')end
  if not guide or not guide.visible or E.distance(f.self.pos,guide.pos)>12 then return state('rejoin')end
  return state('travel')
 end
 function S.choosePost(candidates)
  if not frame or not S.hold or not tank or not(S.combat or S.escort)then return end
  local role=E.role(frame.self)
  local forming=S.combat and S.forming
  local centre=forming and tank.pos or guide and guide.pos
  if not centre then return end
  local desired=forming and(S.bringing and 2 or(role=='healer'or role=='mage')and 3 or role=='support'and 1 or 2)or 2
  -- Change 269: posts on the far side of the tank from the pack (or, for a lurer, from the
  -- monsters it brings); the further behind, the better. Replaces the side by name.
  local side=forming and(S.bringing and S.packBring or S.packTank)or nil
  local best,value
  for _,c in ipairs(candidates or{})do
   local d=E.distance(c.pos,centre);local lean=towards(c.pos,centre,side)
   if c.safe and d>=1 and d<=(forming and(cfg.radius or 6)or(cfg.closeDistance or 3))and S.guideBounds(c.pos)and not c.reserved and not c.blockedSight and lean<=0.3 then
    local score=E.distance(c.pos,frame.self.pos)+math.abs(d-desired)*4+(c.adjacent or 0)*8+lean
    if not forming and S.guideBounds(frame.self.pos)and E.distance(c.pos,frame.self.pos)==0 then score=score-6 end
    if post and E.distance(c.pos,post)==0 then score=score-5 end
    if E.distance(c.pos,frame.self.pos)==0 then score=score-3 end
    if not best or score<value or score==value and(c.pos.x<best.pos.x or c.pos.x==best.pos.x and c.pos.y<best.pos.y)then best,value=c,score end
   end
  end
  return best
 end
 function S.setPost(p,t)
  if not p then post=nil;S.post=nil;return end
  if not post or E.distance(post,p)>0 then post=E.point(p);postAt=t;progressAt=t;lastPos=E.point(frame.self.pos)end
  S.post=post
 end
 function S.releasePost(t)
  post=nil;S.post=nil;S.hold=S.escort;S.forming=false;blockedUntil=t+1200
 end
 function S.guideBounds(p,from,force,slack)
  if not S.escort and not force then return true end
  if not p or not guide or not guide.pos or p.z~=guide.pos.z then return false end
  local radius=cfg.closeDistance or 3
  local allowed=(from and math.max(radius,E.distance(from,guide.pos))or radius)+(slack or 0)
  if E.distance(p,guide.pos)>allowed then return false end
  if not from and E.distance(p,guide.pos)<1 then return false end
  -- Change 269: walking, never ahead of the guide (255); fighting, never on the pack's side of
  -- him (a pack that followed him from behind makes the front the safe side).
  local pack=S.combat and S.packGuide and not S.packGuide.around and S.packGuide
  local side=pack or heading
  if side then
   local ahead=(p.x-guide.pos.x)*side.x+(p.y-guide.pos.y)*side.y
   local prior=from and(from.x-guide.pos.x)*side.x+(from.y-guide.pos.y)*side.y or 0
   if ahead>math.max(pack and 0.3 or 0,prior)then return false end
  end
  return true
 end
 function S.bounds(p,from,slack)
  if not(S.combat and tank and p and p.z==tank.pos.z)then return false end
  local d=E.distance(p,tank.pos)
  if d<1 or d>(cfg.radius or 6)or not S.guideBounds(p,from,nil,slack)then return false end
  -- Change 269: a caster never steps to the pack's side of the tank, only away from it.
  local side=S.bringing and S.packBring or S.packTank
  return towards(p,tank.pos,side)<=math.max(0.3,from and towards(from,tank.pos,side)or 0)
 end
 -- Change 282: a step of the normal Follow (walking to the guide) keeps the Teamhunt limits:
 -- walking, never ahead of the guide; fighting, never to the pack's side of the guide or of
 -- the tank. `from` is where the follower stands now; a way round a wall may take it up to
 -- 2 SQM farther than now.
 function S.followStep(p,from)
  if not p or not S.guideBounds(p,from,true,2)then return false end
  if not(S.combat and tank and tank.pos and p.z==tank.pos.z)then return true end
  local side=S.bringing and S.packBring or S.packTank
  return towards(p,tank.pos,side)<=math.max(0.3,from and towards(from,tank.pos,side)or 0)
 end
 return S
end
return E
