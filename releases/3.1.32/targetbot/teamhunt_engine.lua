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
function E.isTank(m,tank)
 return E.role(m)=='tank'or tank and E.key(m.name)==E.key(tank.name)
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
  if tank then local old=find(tank.name);if old and not old.trip and E.role(old)=='tank'then return old end end
  for _,m in ipairs(frame.members or{})do
   if E.member(m)and not m.trip and E.role(m)=='tank'and(not chosen or E.key(m.name)<E.key(chosen.name))then chosen=m end
  end
  return chosen
 end
 local function selectGuide()
  local chosen=available(cfg.guideName);if chosen then return chosen end
  chosen=available(frame.partyLeader);if chosen then return chosen end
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
 local function notReady()
  for _,m in ipairs(frame.members or{})do
   if E.member(m)and not m.trip then
    if m.hp and m.hp<(cfg.readyHp or 60)then return m.name..' recuperando vida'end
    if m.manaLow or m.mp and m.mp<25 then return m.name..' con mana bajo'end
    if m.team and m.ready==false then return m.name..' recuperando recursos'end
    if not m.self and(not m.visible or E.distance(frame.self.pos,m.pos)>(cfg.teamRange or 8))then return m.name..' rezagado'end
   end
  end
 end
 function S.clear()
  guide,tank,anchor,anchorAt,waitAt,post,postAt,progressAt,lastPos,seenAt=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
  S.combat=false;S.hold=false;S.waiting=false;S.ready=false;S.post=nil;S.guide=nil;S.tank=nil
  S.escort=false;S.forming=false;guidePos=nil;guideKey=nil;heading=nil;S.heading=nil
 end
 function S.update(f)
  frame=f;local t=f.now
  local wasForming=S.forming
  if previousTime and t<previousTime then S.clear();blockedUntil=nil;waitUntil=nil end;previousTime=t
  S.combat=false;S.hold=false;S.waiting=false;S.ready=false;S.escort=false;S.forming=false
  if not f.enabled then S.clear();return state('off')end
  local count=0;for _,m in ipairs(f.members or{})do if E.member(m)then count=count+1 end end
  if not f.inParty or count<2 then S.clear();return state('solo')end
  if f.withTeam==false then S.clear();return state('apart')end
  -- Keep identities through a boat dialogue or a shop transaction.
  if not f.busy or not guide then
   tank=selectTank();local nextGuide=selectGuide()
   if guide and nextGuide and E.key(guide.name)~=E.key(nextGuide.name)then anchor=nil;post=nil;waitAt=nil end
   guide=nextGuide
  else guide=find(guide.name)or guide;tank=tank and(find(tank.name)or tank)end
  observeGuide(t)
  if f.blocked then post=nil;return state('safety')end
  if f.busy then post=nil;return state(f.trip and'refill'or'busy')end
  if f.needsRefill or f.trip then post=nil;return state('refill')end
  if f.rescue then post=nil;return state('assist')end
  if f.followWaiting then post=nil;return state('rejoin','Follow en espera; conserva su recuperacion y tu ruta.')end
  if f.followYielding then post=nil;return state('rejoin','CaveBot continua; Follow espera un acceso comprobado al guia.')end
  tank=tank or guide
  local ownGuide=guide and E.key(guide.name)==E.key(f.self.name)
  S.ownGuide=ownGuide==true
  S.escort=cfg.follow~=false and not ownGuide and not E.isTank(f.self,tank)and guide and
   guide.visible==true and E.distance(f.self.pos,guide.pos)<=12 or false
  local visibleTank=tank and tank.visible and tank.pos and tank.pos.z==f.self.pos.z
  local enemies=visibleTank and pressure(tank.pos,4)or 0
  if visibleTank then
   seenAt=t
   if not anchor or E.distance(anchor,tank.pos)>2 then anchor=E.point(tank.pos);anchorAt=t;post=nil end
   if tank.walking and enemies==0 then anchor=E.point(tank.pos);anchorAt=t;post=nil end
  else anchor=nil;anchorAt=nil;post=nil end
  local settled=visibleTank and t-(anchorAt or t)>=100 and enemies>0
  if S.escort and E.role(guide)~='tank'and(guide.walking or t-(guideMovedAt or t)<100)then settled=false end
  if guide and guide.walking and E.distance(guide.pos,tank and tank.pos)>(cfg.radius or 6)then settled=false end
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
   if cfg.formation~=false and not E.isTank(f.self,tank)and(not blockedUntil or t>=blockedUntil)then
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
   else post=nil;if not E.isTank(f.self,tank)then S.hold=S.escort end end
   return state('combat')
  end
  if not S.escort or wasForming or post and not S.guideBounds(post)then post=nil end
  if S.escort then S.hold=true end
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
  local desired=forming and((role=='healer'or role=='mage')and 3 or role=='support'and 1 or 2)or 2
  local names={};for _,m in ipairs(frame.members)do if E.valid(m)and(E.role(m)=='mage'or E.role(m)=='healer')then names[#names+1]=E.key(m.name)end end
  table.sort(names);local side=0;for i,name in ipairs(names)do if name==E.key(frame.self.name)then side=(i-1)%4;break end end
  local best,value
  for _,c in ipairs(candidates or{})do
   local d=E.distance(c.pos,centre);local cardinal=E.side(c.pos,centre)
   if c.safe and d>=1 and d<=(forming and(cfg.radius or 6)or(cfg.closeDistance or 3))and S.guideBounds(c.pos)and not c.reserved and not c.blockedSight then
    local score=E.distance(c.pos,frame.self.pos)+math.abs(d-desired)*4+(c.adjacent or 0)*8
    if forming and(role=='mage'or role=='healer')then score=score+(cardinal==nil and 25 or cardinal==side and 0 or 3)end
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
 function S.guideBounds(p,from,force)
  if not S.escort and not force then return true end
  if not p or not guide or not guide.pos or p.z~=guide.pos.z then return false end
  local radius=cfg.closeDistance or 3
  local allowed=from and math.max(radius,E.distance(from,guide.pos))or radius
  if E.distance(p,guide.pos)>allowed then return false end
  if not from and E.distance(p,guide.pos)<1 then return false end
  if heading then
   local ahead=(p.x-guide.pos.x)*heading.x+(p.y-guide.pos.y)*heading.y
   local prior=from and(from.x-guide.pos.x)*heading.x+(from.y-guide.pos.y)*heading.y or 0
   if ahead>math.max(0,prior)then return false end
  end
  return true
 end
 function S.bounds(p)
  return S.combat and tank and p and p.z==tank.pos.z and E.distance(p,tank.pos)>=1 and E.distance(p,tank.pos)<=(cfg.radius or 6)and S.guideBounds(p)
 end
 return S
end
return E
