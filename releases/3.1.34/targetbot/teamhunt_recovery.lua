-- A visual encounter arms one bounded recovery episode. Position updates never
-- extend its deadline. This module cannot walk, toggle a bot or send messages.
HelperTeamhuntRecovery={}
function HelperTeamhuntRecovery.new()
 local S={phase='standby'};local leader,seen,lostAt,lastTime,configured;local refilling={}
 local function key(s)return tostring(s or''):lower()end
 function S.clear()
  leader=nil;seen=nil;lostAt=nil;S.phase='standby';S.name=nil;S.deadline=nil;S.remaining=0
 end
 function S.update(f,cfg)
  local t=f.now
  if lastTime and t<lastTime then S.clear();refilling={}end;lastTime=t
  if configured~=key(cfg.guideName)then S.clear();refilling={};configured=key(cfg.guideName)end
  if not f.enabled or not f.inParty or cfg.follow==false or not f.self or (f.self.hp or 0)<=0 or f.dead then S.clear();refilling={};return S end
  for name,at in pairs(refilling)do if t<at or t-at>10800000 then refilling[name]=nil end end
  for _,m in ipairs(f.members or{})do if m.confirmed then
   if m.trip then refilling[key(m.name)]=t elseif m.trip==false then refilling[key(m.name)]=nil end
  end end
  if f.trip or f.needsRefill then S.clear();S.phase='refill';S.name=f.self.name;return S end
  local member,away
  if cfg.guideName and cfg.guideName~=''then
   local found
   for _,m in ipairs(f.members or{})do if m.confirmed and key(m.name)==key(cfg.guideName)then found=m;break end end
   if not found and not refilling[key(cfg.guideName)]or found and found.hp==0 then S.clear();return S end
   if not found then away=cfg.guideName end -- The refiller may have left the party after handing leadership over.
  end
  for _,preferred in ipairs({cfg.guideName or'',f.partyLeader or'',f.guide or'',leader or''})do
   for _,m in ipairs(f.members or{})do
    if m.confirmed and key(m.name)==key(preferred)and m.hp~=0 then
     if m.trip then away=away or m.name else member=m end
     break
    end
   end
   if member then break end
  end
  if not member then S.clear();if away then S.phase='refill';S.name=away end;return S end
  if key(member.name)==key(f.self.name)then S.clear();S.phase='guide';S.name=member.name;return S end
  if key(leader)~=key(member.name)then S.clear();leader=member.name end
  S.name=member.name
  if member.visible and member.pos and f.self.pos and member.pos.z==f.self.pos.z then
   seen=true;lostAt=nil;S.phase='visible';S.deadline=nil;S.remaining=0;return S
  end
  if not seen then S.phase='standby';return S end
  lostAt=lostAt or t
  S.deadline=lostAt+math.max(0,tonumber(cfg.searchMax)or 10000)
  S.remaining=math.max(0,S.deadline-t)
  S.phase=t<S.deadline and'search'or'route'
  return S
 end
 return S
end
return HelperTeamhuntRecovery
