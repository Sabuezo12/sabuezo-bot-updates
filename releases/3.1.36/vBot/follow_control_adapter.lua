-- Observations and bounded path probes; these functions never send movement.
HelperFollowNavigation={}
function HelperFollowNavigation.bind(ctx)
  local nav={}
  local cachedRoute,routeAt,routeName,probe,lastName,borrowed
  local function copy(p)return p and{x=p.x,y=p.y,z=p.z}end
  local function gap(a,b)return a and b and a.z==b.z and math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))or math.huge end
  local function key(p)return p and(p.x..','..p.y..','..p.z)or''end
  local function nativeRoute(name,t)
    if routeName==name and routeAt and t>=routeAt and t-routeAt<250 then return cachedRoute end
    routeName,routeAt,cachedRoute=name,t,nil
    if not BotServer then return end
    local status
    if BotServer.getFollowStatus then
      local ok,value=pcall(BotServer.getFollowStatus,name);if ok then status=value end
    end
    if status and(status.enabled~=true or status.connected~=true or status.selfTarget)then return end
    if BotServer.requestFollowRoute then pcall(BotServer.requestFollowRoute,name)end
    if BotServer.getMemberFollowRoute then
      local ok,value=pcall(BotServer.getMemberFollowRoute,name)
      if ok then cachedRoute=ctx.fresh(value,t)end
    end
    if not cachedRoute and BotServer.getMemberSnapshot then
      local ok,list=pcall(BotServer.getMemberSnapshot)
      if ok and type(list)=='table'then
        for who,value in pairs(list)do
          if type(who)=='string'and who:lower()==name:lower()then cachedRoute=ctx.fresh(value,t);break end
        end
      end
    end
    return cachedRoute
  end
  -- What the leader's Helper says over Navi (vBot/follow_state.lua): refill trip, protection
  -- zone, route waypoint, and when anything was last heard from him.
  local GONE_MS,PZ_MS=4000,20000
  local function naviOnline()
    if not BotServer or not BotServer.getFollowStatus then return false end
    local ok,status=pcall(BotServer.getFollowStatus,'')
    return ok and type(status)=='table'and status.enabled==true and status.connected==true
  end
  local function selfPz()
    if type(isInPz)~='function'then return false end
    local ok,value=pcall(isInPz);return ok and value==true
  end
  local function leaderSignals(name,actor,t)
    local out={}
    if actor then nav.hiddenSince=nil else nav.hiddenSince=nav.hiddenSince or t end
    if not naviOnline()then nav.pzSince=nil;return out end
    local state
    if BotServer.getMemberFollowState then
      local ok,value=pcall(BotServer.getMemberFollowState,name);if ok and type(value)=='table'then state=value end
    end
    -- Out of sight and nothing heard since (no route reply, presence or state): logged
    -- out, dead or bot off. Requests go every 600 ms while he is out of sight.
    if not actor and nav.hiddenSince and t-nav.hiddenSince>=GONE_MS then
      local heard=state and tonumber(state.seenAt)
      if not heard or heard<nav.hiddenSince then out.gone=true end
    end
    if not actor and state and state.pz==true and not selfPz()then nav.pzSince=nav.pzSince or t else nav.pzSince=nil end
    out.pz=nav.pzSince~=nil and t-nav.pzSince>=PZ_MS
    out.trip=state and state.trip==true or nil
    local cave=state and state.cave
    if type(cave)=='table'then
      out.hint={route=cave.r,index=cave.i,count=cave.n,at=state.caveAt}
      -- Change 273: the leader's last action row and when he started it, in our clock.
      if cave.a and cave.t and tonumber(state.caveAt)then
        out.hint.act=cave.a;out.hint.seq=cave.s;out.hint.actAt=state.caveAt-cave.t
      end
    end
    return out
  end
  function nav.snapshot(t)
    local tracking=HelperFollowParty and HelperFollowParty.state()
    local name=ctx.name()
    local enabled=ctx.settings.followEnabled==true
    if ctx.follow and ctx.follow.wanted then enabled=ctx.follow.wanted()end
    local intent=enabled and name~=''
    local origin=ctx.position()
    if tracking and(tracking.phase=='visible'or tracking.phase=='search')then borrowed=true
    elseif intent then borrowed=false end
    if tracking and(tracking.phase=='route'or tracking.phase=='search'and t>=tracking.deadline)then
      probe=nil;return{kind='combo',intent=false,name=tostring(tracking.name):lower(),origin=origin,teamFallback=true}
    end
    if not intent and borrowed then probe=nil;return{kind='combo',intent=false,name=name,origin=origin,teamReleased=true}end
    if not intent then probe=nil;nav.hiddenSince=nil;nav.pzSince=nil;return{intent=false,name=name,origin=origin}end
    if lastName~=name then
      probe=nil;nav.failedAccess=nil;nav.retryAccessAt=nil;lastName=name;nav.hiddenSince=nil;nav.pzSince=nil
    end
    if ctx.arrival and ctx.arrival(name) then
      return {kind='combo',intent=true,name=name:lower(),origin=copy(origin),goal=copy(origin),
        visible=true,stack=true,settled=true}
    end
    if ctx.stack then
      local stack,frame=ctx.stack(name)
      if stack then
        local goal=frame and frame.pos
        local waiting=HelperFollowWait and HelperFollowWait.reason()
        return {kind='combo',intent=true,name=name:lower(),origin=copy(origin),goal=copy(goal),
          visible=goal~=nil and origin~=nil and gap(origin,goal)<=7,stack=true,settled=true,
          waiting=waiting=='death' and waiting or nil}
      end
    end
    local actor=ctx.visible()
    local goal=actor and actor:getPosition()
    if goal and origin and goal.z~=origin.z then actor,goal=nil,nil end
    local route
    if not actor then
      route=HelperFollowParty and HelperFollowParty.route(name,t)
      if not route or not origin or route.pos.z~=origin.z then
        local ok,value=pcall(nativeRoute,name,t)
        if ok then route=HelperFollowParty and HelperFollowParty.route(name,t,value)or value or route end
      end
    end
    goal=goal or route and route.pos
    local search=ctx.search()
    local job=search.job or search.journey and search.journey.job or search.prefetch
    local plan=job and(table.concat({tostring(job),tostring(job.phase),tostring(job.queries),tostring(job.count)},':'))
    local busy=ctx.busy(t)
    local combat=actor and ctx.combat and ctx.combat()or{}
    local team
    if actor and TargetBot and TargetBot.TeamHunt and TargetBot.TeamHunt.navigationState then
      local ok,value=pcall(TargetBot.TeamHunt.navigationState)
      if ok and value and type(value.name)=='string'and value.name:lower()==name:lower()then team=value end
    end
    local separation=team and team.distance or ctx.distance()
    local settled=actor~=nil and(gap(origin,goal)<=separation or combat.active==true and combat.ready==true)
    -- Casting readiness is not proof of having reached a usable team position.
    if team then settled=team.settled==true end
    local okSignals,signals=pcall(leaderSignals,name,actor,t)
    if not okSignals then signals={}end
    if route and route.party then signals.gone=nil end
    local waiting=HelperFollowWait and HelperFollowWait.reason()or nil
    local searching=tracking and tracking.phase=='search'and t<tracking.deadline
    if searching and waiting=='far'then waiting=nil end
    return{kind='combo',intent=true,name=name:lower(),origin=copy(origin),goal=copy(goal),
      visible=actor~=nil,route=route,distance=separation,teamhunt=team~=nil,
      settled=settled,
      plan=plan,planning=job~=nil and not job.done,busyUntil=busy,
      leaderGone=signals.gone,leaderPz=signals.pz,leaderTrip=signals.trip,hint=signals.hint,
      keepHunting=ctx.settings.followKeepHunting==true,
      -- Follow en espera (vBot/follow_wait.lua): 'death' or 'far'; CaveBot goes on meanwhile.
      waiting=waiting,searchDeadline=searching and tracking.deadline or nil}
  end
  local function query(from,to,limit,precision)
    if type(getPath)~='function'then return nil end
    return getPath(from,to,limit,{precision=precision,ignoreFields=ctx.settings.followIgnoreFields==true,
      ignoreNonPathable=false,ignoreStairs=false,allowUnseen=true,allowOnlyVisibleTiles=false})
  end
  local function connector(from,to,precision)
    local path=query(from,to,16,precision)
    if type(path)~='table'or #path>16 then return false end
    local offsets={{0,-1},{1,0},{0,1},{-1,0},{1,-1},{1,1},{-1,1},{-1,-1}}
    local position=copy(from)
    for _,direction in ipairs(path)do
      local offset=offsets[direction+1];if not offset then return false end
      position.x=position.x+offset[1];position.y=position.y+offset[2]
    end
    return gap(position,to)<=precision
  end
  local function access(s)
    local goal=s.goal
    if not goal or not s.origin then return end
    if goal.z==s.origin.z then return goal,s.distance end
    local route=s.route
    if not route then return end
    local links=ctx.links(route)
    for i=#links,1,-1 do
      local edge=links[i]
      if edge.from.z==s.origin.z then
        local floor=edge.to.z
        for j=i+1,#links do if links[j].from.z==floor then floor=links[j].to.z end end
        if floor==goal.z then return edge.from,1 end
      end
    end
  end
  function nav.probe(s,t)
    if s.stack then return true end
    local goal,precision=access(s)
    if not goal then probe=nil;return false end
    if s.goal.z~=s.origin.z and nav.failedAccess==key(goal)..':'..s.goal.z and t<(nav.retryAccessAt or 0)then return false end
    if gap(s.origin,goal)<=precision then
      if s.teamhunt and not s.settled then return false end
      -- Being next to an access that just failed does not prove the crossing.
      if s.goal.z~=s.origin.z and nav.failedAccess==key(goal)..':'..s.goal.z and t<(nav.retryAccessAt or 0)then return false end
      return true
    end
    if not probe or probe.name~=s.name or gap(probe.job.goal,goal)>8 or
      gap(probe.job.from,s.origin)>8 or probe.precision~=precision or t-probe.at>10000 then
      probe={name=s.name,at=t,precision=precision,job=ctx.planner.new(s.origin,goal,precision,nil,false)}
    end
    local started=os.clock()*1000
    local path,state=ctx.planner.advanceWithin(function()
      return ctx.planner.advance(probe.job,t,query)
    end,probe.job,function()return os.clock()*1000 end,2,2)
    if state=='planning'then return nil end
    if not path then probe=nil;return false end
    -- A route planned from a nearby earlier tile still needs a connector from
    -- the current tile, and a moving leader needs a valid final connector.
    if gap(s.origin,probe.job.from)>0 then
      if os.clock()*1000-started>=4 then return nil end
      if not connector(s.origin,probe.job.from,0)then probe=nil;return false end
    end
    if gap(goal,probe.job.goal)>0 then
      if os.clock()*1000-started>=4 then return nil end
      if not connector(probe.job.goal,goal,precision)then probe=nil;return false end
    end
    probe=nil -- Each positive confirmation must come from a newly calculated path.
    return true
  end
  function nav.stop(reason)
    local s=nav.snapshot(ctx.time())
    local goal=access(s)
    if reason=='stalled'and goal and s.goal and s.origin and s.goal.z~=s.origin.z and gap(s.origin,goal)<=1 then
      nav.failedAccess=key(goal)..':'..s.goal.z;nav.retryAccessAt=ctx.time()+30000
    end
    probe=nil;ctx.stop()
  end
  ctx.follow.navigation=nav
  return nav
end
return HelperFollowNavigation
