-- Leader selection only. The existing Follow engine owns paths, stairs and movement.
HelperFollowLeaders={}
local F=HelperFollowLeaders
local function clean(s)return tostring(s or''):match('^%s*(.-)%s*$')end
function F.names(primary,alternatives,selfName)
 local list,seen={},{}
 local own=clean(selfName):lower()
 for _,source in ipairs({primary or'',alternatives or''})do
  for token in tostring(source):gmatch('[^,;\r\n|]+')do
   local name=clean(token);local key=name:lower()
   if name~=''and key~='name'and key~=own and #name<=64 and not seen[key]then
    seen[key]=true;list[#list+1]=name
    if #list>=16 then return list end
   end
  end
 end
 return list
end
function F.enabled(ctx)
 if TargetBot and TargetBot.TeamHunt then
  if not TargetBot.TeamHunt.refreshFollowSelector()then return false end
  return TargetBot.TeamHunt.followWanted(ctx.settings.followEnabled)
 end
 return ctx.settings.followEnabled==true
end
function F.new(ctx)
 local S={};local active,lastAt,lastConfig,missingSince
 local availableSince={}
 local triedUnknown={}
 local cachedPrimary,cachedAlternatives,cachedNames
 local function names()
  local primary,alternatives=ctx.settings.followName,ctx.settings.followAlternatives
  if not cachedNames or primary~=cachedPrimary or alternatives~=cachedAlternatives then
   cachedPrimary,cachedAlternatives=primary,alternatives
   cachedNames=F.names(primary,alternatives,ctx.selfName and ctx.selfName())
  end
  return cachedNames
 end
 function S.name()local list=names();return active or list[1]or''end
 function S.refresh(time)
  local list=names();local signature=table.concat(list,'\n')
  if lastConfig==signature and lastAt and time>=lastAt and time-lastAt<250 then return false end
  if lastAt and time<lastAt then availableSince={};missingSince=nil;triedUnknown={}end
  lastAt,lastConfig=time,signature
  local old=S.name();local index={}
  for i,name in ipairs(list)do index[name:lower()]=i end
  local function select(name)
   active=name;missingSince=nil
   local changed=old:lower()~=name:lower()
   if changed and ctx.changed then ctx.changed(old,name)end
   return changed
  end
  if not F.enabled(ctx)then return false end
  if #list<=1 then return select(list[1]or'')end
  local current=active and index[active:lower()]
  if current and ctx.busy and ctx.busy(time)then return false end
  local state=ctx.observe(list,time)or{}
  local death=ctx.waitReason and ctx.waitReason()=='death'
  local best
  for i,name in ipairs(list)do
   local key=name:lower();local observation=state[key]or{}
   local ready=observation.available==true and(not death or observation.visible==true)
   if ready then
    if not availableSince[key]or time<availableSince[key]then availableSince[key]=time end
    if not best then best=i end
   else availableSince[key]=nil end
  end
  for key in pairs(availableSince)do if not index[key]then availableSince[key]=nil end end
  local function unknownCandidate()
   if death then return end
   for i,name in ipairs(list)do
    local key=name:lower();local observation=state[key]or{}
    if i~=current and observation.online and not observation.positionKnown and not observation.available and time>=(triedUnknown[key]or 0)then
     triedUnknown[key]=time+30000;return i
    end
   end
  end
  if not current then return select(list[best or unknownCandidate()or 1])end
  local currentState=state[active:lower()]or{}
  if currentState.available and(not death or currentState.visible)then missingSince=nil else missingSince=missingSince or time end
  if not best then
   if missingSince and time-missingSince>=4000 then
    local trial=unknownCandidate();if trial then return select(list[trial])end
   end
   return false
  end
  if best==current then return false end
  local key=list[best]:lower()
  if time-(availableSince[key]or time)<2000 then return false end
  -- Prefer the first configured available leader, after a stable return. A brief loss
  -- of sight is not an absence: the existing recovery keeps its four-second grace.
  if best<current or(missingSince and time-missingSince>=4000)then return select(list[best])end
  return false
 end
 return S
end

-- One passive snapshot per selection pass; never replace Navi's in-flight route request
-- with probes to backups (the transport has one pending request at a time).
function F.observe(ctx,names,time)
 local result={};local own=ctx.position()
 local wanted={};for _,name in ipairs(names)do wanted[name:lower()]=true end
 local ok,actors=pcall(ctx.actors)
 local working=ok and type(actors)=='table'
 local function visible(actor)
  if not actor or not actor.isPlayer or not actor:isPlayer()or(actor.isRemoved and actor:isRemoved())then return end
  if actor.isLocalPlayer and actor:isLocalPlayer()then return end
  local key=actor:getName():lower();local p=actor:getPosition()
  if wanted[key]and p and own and p.z==own.z then result[key]={available=true,visible=true}end
 end
 if working then
  local count=0;for _,actor in pairs(actors)do count=count+1;if count>256 then break end;visible(actor)end
 elseif ctx.lookup then for _,name in ipairs(names)do local found,actor=pcall(ctx.lookup,name);if found then visible(actor)end end end
 local server=ctx.server()
 if not server or not server.getFollowStatus or not server.getMemberSnapshot then return result end
 local valid,status=pcall(server.getFollowStatus,'')
 if not valid or not status or not status.enabled or not status.connected then return result end
 local valid,snapshot=pcall(server.getMemberSnapshot)
 if not valid or type(snapshot)~='table'then return result end
 for name,member in pairs(snapshot)do
  local key=tostring(name):lower()
  if wanted[key]and not result[key]and type(member)=='table'then
   local p=member.pos;local at=tonumber(member.positionSeenAt)
   local seen=tonumber(member.lastSeen)
   local observation={online=seen~=nil and time>=seen and time-seen<=15000}
   if own and type(p)=='table'and tonumber(p.x)and tonumber(p.y)and tonumber(p.z)and at and time>=at and time-at<=90000 then
    local distance=math.max(math.abs(own.x-p.x),math.abs(own.y-p.y))
    observation.available=ctx.settings.followWaitSight==false or distance<200
    observation.visible=false;observation.positionKnown=true
   end
   if observation.online or observation.positionKnown then result[key]=observation end
  end
 end
 return result
end
function F.bind(ctx)
 local observer=ctx.observe
 ctx.observe=observer or function(names,time)return F.observe(ctx,names,time)end
 F.selector=F.new(ctx)
end
function F.name()return F.selector and F.selector.name()end
function F.refresh(time)return F.selector and F.selector.refresh(time)or false end
return F
