-- Directed, bounded party state. Exact MP is sent only in a requested sample.
HelperPartySupportNetwork={}
local N=HelperPartySupportNetwork
local classes={Knight=true,Paladin=true,Sorcerer=true,Druid=true,Monk=true}
local roles={auto=true,tank=true,ranged=true,healer=true,mage=true,support=true}
local function key(s)return tostring(s or''):match('^%s*(.-)%s*$'):lower()end
local function validPercent(v)return type(v)=='number'and v==v and v>=0 and v<=100 end
local function point(p)
 if type(p)~='table'then return end
 for _,k in ipairs({'x','y','z'})do if type(p[k])~='number'or p[k]~=math.floor(p[k])then return end end
 if p.x<0 or p.x>65535 or p.y<0 or p.y>65535 or p.z<0 or p.z>15 then return end
 return{x=p.x,y=p.y,z=p.z}
end
local function bit(n,b)return math.floor(n/b)%2==1 end
local function manaBand(mp)
 if mp<=10 then return 2 elseif mp<=25 then return 1 elseif mp>=35 then return 0 end
end
function N.new(host)
 local S={stats={sent=0,received=0,bytes=0,fanoutBytes=0,receivedBytes=0,deferred=0},pending={},lastAsk={}}
 local credits,lastCredit,lastSent,sequence=16000,nil,-10000,0
 local rosterKey,capsKey,band,bandSent,capAt,current,meta,tripSent=nil,nil,nil,nil,-30000,nil,{},nil
 local replyAt={};local confirmAt={};local confirmCount={};local helloAt={};local knownBands={}
 local function now()return host.now()end
 local function size(packet)
  local ok,n=pcall(host.size,packet);return ok and tonumber(n)or 300
 end
 local function targets()
  if not current or not current.inParty then return{}end
  local out={}
  for _,m in ipairs(current.members or{})do
   if m.confirmed and not m.self and not m.hostile and type(m.name)=='string'and #m.name<=80 then
    out[#out+1]=m.name;if #out>=32 then break end
   end
  end
  table.sort(out,function(a,b)return key(a)<key(b)end);return out
 end
 local function ready()
  return current and current.inParty and host.allowed()and host.routing()and #targets()>0
 end
 local function send(message,to,urgent)
  if not ready()then return false end
  local recipients=to and{to}or targets();if #recipients==0 then return false end
  message.v=2;message._to=recipients
  local t=now();if lastCredit and t>=lastCredit then credits=math.min(16000,credits+(t-lastCredit)*16000/60000)end;lastCredit=t
  local bytes=size(message)+100;local charge=bytes*#recipients
  if credits-charge<(urgent and 0 or 3000)then S.stats.deferred=S.stats.deferred+1;return false end
  local ok,value=pcall(host.send,'helperPartySupport',message)
  if not ok or value==false then return false end
  credits=credits-charge;S.stats.sent=S.stats.sent+1;S.stats.bytes=S.stats.bytes+bytes;S.stats.fanoutBytes=S.stats.fanoutBytes+charge
  lastSent=t;return true
 end
 local function capabilities(s)
  return(s.support and 1 or 0)+(s.heal and 2 or 0)+(s.buffs and 4 or 0)+(s.trip and 8 or 0)+
   (s.rescue and 16 or 0)+(s.move and 32 or 0)+(s.manaAid and 64 or 0)+
   (s.hp>=65 and s.mp>=35 and not current.blocked and not current.busy and 128 or 0)+
   (s.hp>=85 and s.mp>=60 and 256 or 0)+(meta.enabled and 512 or 0)
 end
 function S.reset()
  current=nil;rosterKey=nil;capsKey=nil;band=nil;bandSent=nil;tripSent=nil;capAt=-30000;S.pending={};S.lastAsk={};replyAt={};confirmAt={};confirmCount={};helloAt={};knownBands={}
 end
 function S.update(frame,team,confirmed)
  current=frame;meta=team or{}
  if not frame.inParty or not host.allowed()then S.reset();return end
  for token,request in pairs(S.pending)do if now()>request.untilAt then S.pending[token]=nil end end
  if not ready()or not frame.self.voc then return end
  local s=frame.self;local list=targets();local membership=table.concat(list,'|')
  if rosterKey~=membership then rosterKey=membership;capsKey=nil;bandSent=nil end
  for name in pairs(knownBands)do if not host.isMember(name)then knownBands[name]=nil end end
  local f=capabilities(s);local post=point(meta.post)
  local identity=table.concat({s.voc,f,s.healthAid and 1 or 0,meta.role or'auto',meta.phase or'',post and(post.x..','..post.y..','..post.z)or'',tostring(host.buffStamp and host.buffStamp()or'')},':')
  band=manaBand(s.mp)or band or 0
  local tripChanged=tripSent~=nil and tripSent~=(s.trip==true)
  if now()-lastSent<(tripChanged and 500 or 1000)then return end
  if identity==capsKey and band==bandSent and now()-capAt<20000 then return end
  local payload={k='s',c=s.voc,f=f,hi=s.healthAid==true,r=meta.role or'auto',ph=meta.phase or'',o=post}
  if band~=bandSent then payload.b=band end
  if confirmed and #confirmed>0 then payload.bf=confirmed end
  if send(payload,nil,tripChanged or band==2 and band~=bandSent)then capsKey=identity;capAt=now();bandSent=band;tripSent=s.trip==true end
 end
 function S.requestMana(name,confirm)
  if not ready()or not host.isMember(name)or key(name)==key(host.name())then return false end
  local k=key(name);local t=now();local interval=confirm and 500 or 3000
  if confirm and not host.confirmNeeded(name)then return false end
  local prior=confirm and confirmAt[k]or S.lastAsk[k]
  if prior and t>=prior and t-prior<interval then return false end
  if confirm and(confirmCount[k]or 0)>=2 then return false end
  sequence=sequence+1;local token=tostring(host.session)..':'..sequence
  if send({k='q',q=token},name,true)then
   S.pending[token]={name=k,untilAt=t+2500};S.lastAsk[k]=t
   if confirm then confirmAt[k]=t;confirmCount[k]=(confirmCount[k]or 0)+1 end
   return true
  end
  return false
 end
 function S.beginItem(name)confirmAt[key(name)]=nil;confirmCount[key(name)]=0 end
 function S.receive(sender,m)
  if not ready()or type(sender)~='string'or #sender>80 or key(sender)==key(host.name())or not host.isMember(sender)or type(m)~='table'or m.v~=2 then return false end
  local t=now();local k=key(sender);S.stats.received=S.stats.received+1;S.stats.receivedBytes=S.stats.receivedBytes+size(m)+100
  if m.k=='q'then
   if type(m.q)~='string'or #m.q>100 or not host.near(sender)or replyAt[k]and t>=replyAt[k]and t-replyAt[k]<500 then return false end
   local sample=host.sample();if not sample or not validPercent(sample.h)or not validPercent(sample.m)then return false end
   replyAt[k]=t;return send({k='a',q=m.q,h=sample.h,m=sample.m,p=point(sample.p)},sender,true)
  elseif m.k=='a'then
   local request=type(m.q)=='string'and S.pending[m.q]
   if not request or request.name~=k or t>request.untilAt or not validPercent(m.h)or not validPercent(m.m)then return false end
   local p=point(m.p)
   S.pending[m.q]=nil;host.accept(sender,{hp=m.h,mp=m.m,mpAt=t,hpAt=t,pos=p,posAt=p and t,at=t});return true
  elseif m.k~='s'then return false end
  if not classes[m.c]or type(m.f)~='number'or m.f~=math.floor(m.f)or m.f<0 or m.f>1023 or not roles[m.r]or type(m.ph)~='string'or #m.ph>24 then return false end
  if m.hi~=nil and type(m.hi)~='boolean'then return false end
  if helloAt[k]and t>=helloAt[k]and t-helloAt[k]<500 then return false end;helloAt[k]=t
  local data={voc=m.c,support=bit(m.f,1),heal=bit(m.f,2),buffs=bit(m.f,4),trip=bit(m.f,8),rescue=bit(m.f,16),move=bit(m.f,32),manaAid=bit(m.f,64),
   healthAid=m.hi==true,ready=bit(m.f,128),buffReady=bit(m.f,256),team=bit(m.f,512),role=m.r,phase=m.ph,post=point(m.o)or false,at=t}
  if m.b~=nil then
   if type(m.b)~='number'or m.b%1~=0 or m.b<0 or m.b>2 then return false end
   knownBands[k]=m.b
  end
  if knownBands[k]~=nil then data.manaLow=knownBands[k]>0;data.manaBand=knownBands[k];data.bandAt=t end
  local newPeer=host.accept(sender,data)
  if type(m.bf)=='table'and #m.bf<=1 and host.buffs then host.buffs(sender,m.c,m.bf)end
  -- One directed handshake back fills a new member without a discovery broadcast.
  if newPeer then capsKey=nil;bandSent=nil;capAt=-30000 end
  return true
 end
 return S
end
return N
