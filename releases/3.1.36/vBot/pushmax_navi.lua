-- Team preview for a locally initiated push. The receiver only paints a plan.
RinoPushMaxNavi={}
local TOPIC='helperPushMaxPlan'
local TTL,RENEW,MIN_SEND=2400,800,150
local GROUP_BEAT,GROUP_TTL,MAX_PEERS=1500,6000,16
local function name(value)
  if type(value)~='string' or #value>64 or value:find('%c') then return end
  local trimmed=value:match('^%s*(.-)%s*$')
  if trimmed~='' then return trimmed end
end
local function point(value)
  if type(value)~='table' then return end
  local x,y,z=value.x,value.y,value.z
  if type(x)=='number' and x%1==0 and x>=0 and x<=65535 and
     type(y)=='number' and y%1==0 and y>=0 and y<=65535 and
     type(z)=='number' and z%1==0 and z>=0 and z<=15 then return {x=x,y=y,z=z} end
end

function RinoPushMaxNavi.new(io)
  local api={}
  local peers,targets,plans={},{},{}
  local manual,discovered={},{}
  local group,advertised,helloAt,pruneAt=false,false,nil,nil
  local socket,bound,sent,sendAt,nextBind,order
  local function send(message)
    if io.socket()~=socket or not socket then return false end
    local ok,result=pcall(io.send,TOPIC,message)
    return ok and result~=false
  end
  local function clear()
    if sent then send({v=1,_to=sent.targets,clear=true});sent=nil end
  end
  local function reset()
    if io.onReset then io.onReset() end
    clear()
    plans={};sendAt=nil
  end
  local function rebuild()
    local names,keys={},{}
    if group then
      for key,entry in pairs(discovered) do
        names[#names+1]=entry.name;keys[key]=true
      end
      table.sort(names,function(a,b)return a:lower()<b:lower()end)
    else
      for _,who in ipairs(manual) do names[#names+1]=who;keys[who:lower()]=true end
    end
    peers,targets=keys,names
  end
  local function participating()
    return group and (not io.participating or io.participating()==true)
  end
  local function announce(to,reply)
    return send({v=1,mc=true,ready=participating(),reply=reply==true,_to=to and {to} or nil})
  end
  function api.setGroup(enabled)
    enabled=enabled==true
    if enabled==group then return end
    reset()
    if advertised then send({v=1,mc=true,ready=false}) end
    group,advertised=enabled,false
    discovered={};helloAt=nil;pruneAt=nil
    rebuild()
  end
  function api.setPeers(text)
    local names,keys={},{}
    local self=name(io.selfName())
    for item in tostring(text or ''):gmatch('[^,]+') do
      local who=name(item)
      local key=who and who:lower()
      if key and key~=(self and self:lower()) and not keys[key] and #names<MAX_PEERS then
        names[#names+1]=who;keys[key]=true
      end
    end
    if table.concat(names,',')~=table.concat(manual,',') then
      if not group then reset() end
      manual=names
      rebuild()
    end
  end
  function api.hasPeers() return #targets>0 end
  function api.peerCount() return #targets end
  local function allowedPeer(who)
    local key=who:lower()
    if not peers[key] then return false end
    if not group then return true end
    local entry=discovered[key]
    local age=entry and io.time()-entry.at
    return participating() and age and age>=0 and age<=GROUP_TTL
  end
  function api.sendRelay(to,message)
    local allowed=name(to)
    if to~=nil and not allowed then return false end
    if allowed and not allowedPeer(allowed) then return false end
    if group and not participating() then return false end
    message.v=1;message._to=allowed and {allowed} or targets
    if #message._to==0 then return false end
    return send(message)
  end
  local function receive(connected,sender,message)
    if socket~=connected or io.socket()~=connected then return end
    local who=name(sender)
    local self=name(io.selfName())
    if not who or not self or who:lower()==self:lower() or
       type(message)~='table' or message.v~=1 then return end
    -- The existing authenticated Navi transport routes only within its room.
    -- Discovery contains capabilities, never the room password. Opt-in is
    -- required at both ends; an ordinary Navi member is not an MC.
    if message.mc==true then
      if not participating() or type(message.ready)~='boolean' then return end
      local key=who:lower()
      if not message.ready then
        discovered[key]=nil;plans[key]=nil;rebuild();return
      end
      local fresh=not discovered[key]
      if fresh and #targets>=MAX_PEERS then return end
      discovered[key]={name=who,at=io.time()}
      if fresh then rebuild() end
      if fresh and not message.reply then announce(who,true) end
      return
    end
    if not allowedPeer(who) or type(message._to)~='table' then return end
    local directed=false
    for i=1,math.min(#message._to,MAX_PEERS)do
      local to=name(message._to[i])
      if to and to:lower()==self:lower() then directed=true;break end
    end
    if not directed then return end
    if message.relay then
      if api.onRelay then api.onRelay(who,message) end
      return
    end
    local key=who:lower()
    if message.clear==true then plans[key]=nil;return end
    local dest,target=point(message.dest),name(message.target)
    if not dest or not target or target:lower()==self:lower() then return end
    order=(order or 0)+1
    plans[key]={sender=who,target=target,dest=dest,at=io.time(),order=order}
  end
  function api.tick(job)
    local connected=io.socket()
    if socket~=connected then
      reset()
      socket=connected;bound=nil;sent=nil;sendAt=nil;nextBind=nil;plans={}
      discovered={};advertised=false;helloAt=nil;pruneAt=nil;rebuild()
    end
    if not socket or (not group and #targets==0) then return end
    local time=io.time()
    if not bound and (not nextBind or time>=nextBind or time<nextBind-1000) then
      nextBind=time+1000
      local ok,result=pcall(io.listen,TOPIC,function(who,msg)receive(connected,who,msg)end)
      bound=ok and result~=false
    end
    if not bound then return end
    if group then
      local active=participating()
      if active~=advertised then
        if not active then reset();discovered={};rebuild() end
        announce();advertised=active;helloAt=time
      elseif active and (not helloAt or time<helloAt or time-helloAt>=GROUP_BEAT) then
        announce();helloAt=time
      end
      if not active then return end
      if not pruneAt or time<pruneAt or time-pruneAt>=GROUP_BEAT then
        pruneAt=time
        local changed=false
        for key,entry in pairs(discovered) do
          local age=time-entry.at
          if age<0 or age>GROUP_TTL then discovered[key]=nil;plans[key]=nil;changed=true end
        end
        if changed then rebuild() end
      end
    end
    if #targets==0 then return end
    local dest=job and point(job.dest)
    local target=job and name(job.target)
    if not dest or not target then clear();return end
    local signature=table.concat({job.number or 0,target,dest.x,dest.y,dest.z},'|')
    local elapsed=sendAt and time-sendAt
    if elapsed and elapsed>=0 and (elapsed<MIN_SEND or sent and sent.key==signature and elapsed<RENEW) then return end
    local addressees={}
    local self=name(io.selfName())
    for _,who in ipairs(targets)do
      if self and who:lower()~=self:lower() then addressees[#addressees+1]=who end
    end
    if #addressees==0 then return end
    sendAt=time
    if send({v=1,_to=addressees,target=target,dest=dest}) then sent={key=signature,targets=addressees} end
  end
  function api.preview()
    local best
    if not socket or io.socket()~=socket then return end
    local time=io.time()
    for who,plan in pairs(plans)do
      local age=time-plan.at
      if age<0 or age>TTL then plans[who]=nil
      elseif not best or plan.order>best.order then
        local from=point(io.visiblePosition(plan.target))
        if from and from.z==plan.dest.z then
          best={sender=plan.sender,target=plan.target,dest=plan.dest,from=from,order=plan.order}
        end
      end
    end
    return best
  end
  function api.close()
    reset()
    if advertised then send({v=1,mc=true,ready=false}) end
    discovered={};advertised=false;rebuild()
    socket=nil;plans={}
  end
  return api
end
