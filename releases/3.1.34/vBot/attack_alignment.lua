-- Cooperative, bounded preparation of the NEXT directional attack. No native
-- path search, per-tile macros or movement while looting/manual input owns it.
AttackAlignment = {}
local A=AttackAlignment
local dirs={{0,-1,0},{1,0,1},{0,1,2},{-1,0,3},{1,-1,4},{1,1,5},{-1,1,6},{-1,-1,7}}
local motion,plan,lastSearch,lastOrigin=nil,nil,0,nil
local chaseBefore,avoidUntil,lastTurn=nil,0,0
local pendingStep=nil
local movementHeld=false
local lastCrossSearch
local MOVE_LIMIT,FOLLOW_WAVE_MOVE_LIMIT=2,3
-- Translation is reserved for wave/beam geometry. Other directional attacks
-- can still turn and fire, but cannot request a positioning route.
function A.isWaveOrBeam(entry)
  if not entry then return false end
  if entry.category==5 and entry.patternCategory==4 then
    local p=entry.pattern
    -- 12: Strong Ice Wave with the Wheel's enlarged area.
    return p==2 or p==6 or p==7 or p==9 or p==10 or p==11 or p==12
  end
  local model=entry.category==6 and AttackSpellCatalog and AttackSpellCatalog.models[entry.pattern]
  return model and model.directional==true and (tonumber(model.beam) or model.wave==true) and true or false
end
-- Knight and Paladin (change 210): an area spell centred on the caster (Divine Caldera,
-- Groundshaker...) may take the same short repositioning as a wave (context.areaMoves).
function A.isCasterArea(entry,patterns)
  if not entry or entry.category~=5 or entry.patternCategory~=4 or not AttackRotation then return false end
  return not AttackRotation.isDirectional(entry,patterns)
end
local function movable(entry,context,patterns)
  return A.isWaveOrBeam(entry) and AttackRotation.isDirectional(entry,patterns) or
    context.areaMoves==true and A.isCasterArea(entry,patterns)
end
function A.isManual()
  local movement=TargetBot and TargetBot.Movement
  return movement and movement.isManual and movement.isManual() or false
end
local function followState()
  return ComboFollowCombat and ComboFollowCombat.getState and ComboFollowCombat.getState()
end
-- True once the character has stood on the same tile, not walking, for ms.
local still={key=nil,at=0}
function A.standingStill(ms)
  local p=player and player:getPosition()
  if not p or player:isWalking() then still.key=nil;return false end
  local id=p.x..':'..p.y..':'..p.z
  if still.key~=id then still.key,still.at=id,now;return false end
  return now-still.at>=(ms or 0)
end
-- Combo Follow still on its way (blocked by terrain or the pack): turning in
-- place is allowed once it has stood still 600 ms, so waves can still be cast.
local FOLLOW_TURN_STILL_MS=600
function A.canFace()
  local standing=A.standingStill(FOLLOW_TURN_STILL_MS) -- Sampled on every call.
  local state=followState()
  return not state or not state.active or state.ready or standing
end
-- Any own step restarts the 600 ms, even between two samples.
if type(onPlayerPositionChange)=='function' then
  onPlayerPositionChange(function() still.key=nil end)
end
-- Modo de pelea Quieto (change 222): the TargetBot rule says no movement for spells.
local stillAt=nil
function A.canReposition()
  if TargetBot and TargetBot.TeamHunt and TargetBot.TeamHunt.blocksSpellMovement()then return false end
  if HelperPartySupport and HelperPartySupport.ownsMovement()then return false end
  if stillAt and now>=stillAt and now-stillAt<500 then return false end
  if AttackBot and AttackBot.canRepositionSpells and not AttackBot.canRepositionSpells() then return false end
  if TargetBot and TargetBot.isOn and not TargetBot.isOn() then return false end
  if CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat() then return false end
  if type(isInPz)=='function' and isInPz() then return false end
  if CaveBot and CaveBot.WaitStamina and CaveBot.WaitStamina.isBlocking()then return false end
  if A.isManual() then return false end
  local state=followState()
  if state and state.active then return state.ready end
  local explorer=CaveBot and CaveBot.AutoExplorer
  if explorer and explorer.isOn and explorer.isOn() then return true end
  if not CaveBot or type(CaveBot.isOn) ~= 'function' then return false end
  local ok,on = pcall(CaveBot.isOn)
  return ok and on == true
end
local function point(p) return {x=p.x,y=p.y,z=p.z} end
local function same(a,b) return a and b and a.x==b.x and a.y==b.y and a.z==b.z end
local function distance(a,b) return math.max(math.abs(a.x-b.x),math.abs(a.y-b.y)) end
local function leaderSide(position,leader)
  if position.z~=leader.z then return nil end
  if position.x==leader.x and position.y~=leader.y then return position.y<leader.y and 0 or 2 end
  if position.y==leader.y and position.x~=leader.x then return position.x>leader.x and 1 or 3 end
end
local function visibleBounds(origin)
  local range=type(g_map.getAwareRange)=='function' and g_map.getAwareRange() or {}
  local halfWidth=math.floor((tonumber(range.width) or 18)/2)
  local halfHeight=math.floor((tonumber(range.height) or 14)/2)
  return {minX=origin.x-(tonumber(range.left) or halfWidth),maxX=origin.x+(tonumber(range.right) or halfWidth),
    minY=origin.y-(tonumber(range.top) or halfHeight),maxY=origin.y+(tonumber(range.bottom) or halfHeight)}
end
local function inBounds(p,bounds)
  return p.x>=bounds.minX and p.x<=bounds.maxX and p.y>=bounds.minY and p.y<=bounds.maxY
end
local function key(p) return p.x..':'..p.y..':'..p.z end
local function emergency()
  local safety=TargetBot and TargetBot.Antitrap
  return safety and safety.ownsMovement and safety.ownsMovement()
end
local function restoreChase()
  if chaseBefore==nil or emergency() then return end
  if g_game.getChaseMode and g_game.setChaseMode then
    local ok,value=pcall(g_game.getChaseMode)
    if ok and value==0 then pcall(g_game.setChaseMode,chaseBefore) end
  end
  chaseBefore=nil
end
local function holdChase()
  if not g_game.getChaseMode or not g_game.setChaseMode then return end
  local ok,value=pcall(g_game.getChaseMode)
  if not ok then return end
  if chaseBefore==nil then chaseBefore=value end
  if value~=0 then pcall(g_game.setChaseMode,0) end
end
function A.reset(clearContext)
  local releaseSpell=movementHeld and plan and plan.followWave
  plan=nil;pendingStep=nil;A.waitingDirection=nil
  movementHeld=false
  if clearContext then motion=nil;lastSearch=0;lastOrigin=nil;avoidUntil=0;lastTurn=0;lastCrossSearch=nil end
  restoreChase()
  if (releaseSpell or clearContext) and ComboFollowCombat and ComboFollowCombat.releaseSpell then
    ComboFollowCombat.releaseSpell(clearContext)
  end
end
function A.yieldToFollow()
  local owned=pendingStep~=nil and movementHeld
  A.reset(true)
  -- Stop only this planner's outstanding step, never the leader's route or
  -- manual/emergency movement. Follow can then issue its next request.
  if owned and not A.isManual() and not emergency() and
    not (CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat()) and
    player and player:isWalking() and g_game.stop then pcall(g_game.stop) end
end
function A.sync()
  if not A.canReposition() and (plan or motion) then A.reset(true) end
  if motion and (now<motion.time or now-motion.time>400) then A.reset(true) end
  if plan and (now>(plan.committed and plan.deadline or plan.expires) or emergency()) then
    if plan.committed then avoidUntil=now+400 end
    A.reset(false)
  end
  if not plan then restoreChase() end
end
function A.setContext(creature,config,gathering)
  local creatureApi=TargetBot and TargetBot.Creature
  local mode=config and creatureApi and creatureApi.fightMode and creatureApi.fightMode(config) or nil
  if mode=='still' then stillAt=now;A.reset(true);return end
  stillAt=nil
  if not A.canReposition() or not creature or not config or not player then A.reset(true);return end
  local targetPos,origin=creature:getPosition(),player:getPosition()
  if not targetPos or not origin or targetPos.z~=origin.z then A.reset(true);return end
  local id=creature:getId()
  local follow=followState()
  local followWave=follow and follow.active and follow.wavePositioning
  if motion and motion.origin.z~=origin.z then
    A.reset(true)
  elseif motion and motion.id~=id then
    if followWave and plan and plan.leaderCross then plan.target=id
    else A.reset(not followWave) end
  end
  local anchor=TargetBot.Creature.getAnchorPosition and TargetBot.Creature.getAnchorPosition()
  motion={id=id,time=now,origin=point(origin),target=point(targetPos),
    keepDistance=not followWave and config.keepDistance==true,chase=config.chase==true,followWave=followWave,
    stepLimit=followWave and FOLLOW_WAVE_MOVE_LIMIT or MOVE_LIMIT,
    gathering=gathering==true,
    range=gathering and distance(origin,targetPos) or
      config.keepDistance and math.max(1,tonumber(config.keepDistanceRange) or 1) or
      config.chase and 1 or distance(origin,targetPos),
    -- Dinamico (change 222): any tile within the step limit, the most monsters for the next area.
    dynamic=mode=='dynamic' and not gathering and not followWave and config.keepDistance~=true,
    -- Dinamico while the lure gathers (change 228): during the cooldown, one step on the same
    -- ring around the target (the pack chases: never towards it) for 2 or more monsters.
    dynamicGather=mode=='dynamic' and gathering==true and not followWave and config.keepDistance~=true,
    anchor=config.anchor and anchor and point(anchor) or nil,radius=tonumber(config.anchorRange) or 3}
  -- Dinamico + Tirar hacia la ruta (224, 225): spell steps stay within 2 SQM behind the best
  -- progress to the next CaveBot waypoint.
  local movement=TargetBot and TargetBot.Movement
  if motion.dynamic and config.routePull==true and movement and movement.routeLimit then
    motion.routeAhead,motion.routeLimit=movement.routeLimit(origin)
  end
  -- Dinamico, Knight and Monk (change 225): they fight next to the pack, so a spell tile may be
  -- next to monsters, up to the Agrupar cercanos maximum (3 without it), never more than now.
  -- Only standing: walking with the route it stopped the walk for nothing.
  local vocation=AttackBot and AttackBot.vocation and AttackBot.vocation()
  if motion.dynamic and (vocation=='Knight' or vocation=='Monk') and not player:isWalking() then
    motion.meleeLimit=config.closeLure==true and math.max(1,tonumber(config.closeLureAmount) or 3) or 3
  end
end
local function inside(p,target)
  -- Change 286: a wave tile may be 1 SQM past Teamhunt's Cerca (the Follow band).
  if TargetBot and TargetBot.TeamHunt and not TargetBot.TeamHunt.allowsPosition(p,motion and motion.followWave)then return false end
  if plan and (p.z~=plan.start.z or plan.bounds and not inBounds(p,plan.bounds) or
    not plan.bounds and distance(p,plan.start)>motion.stepLimit) then return false end
  if ComboFollowCombat and ComboFollowCombat.allowsPosition and
    not ComboFollowCombat.allowsPosition(p,motion.followWave) then return false end
  local explorer=CaveBot and CaveBot.AutoExplorer
  if explorer and explorer.canMoveTo and not explorer.canMoveTo(p,player:getPosition()) then return false end
  -- Follow's allowed area is independent of the selected monster's distance.
  if motion.followWave then return true end
  if plan and plan.committed then
    return p.z==plan.position.z and (plan.dynamic or distance(p,plan.targetPosition)==plan.range) and
      (not plan.anchor or distance(p,plan.anchor)<=plan.radius)
  end
  return (motion.dynamic or distance(p,target)==motion.range) and
    (not motion.anchor or distance(p,motion.anchor)<=motion.radius)
end
local function walkable(p,occupied,cache)
  local id=key(p)
  if cache[id]~=nil then return cache[id] end
  local tile=p.x>=0 and p.x<=65535 and p.y>=0 and p.y<=65535 and not occupied[id] and g_map.getTile(p)
  local color=tonumber(g_map.getMinimapColor and g_map.getMinimapColor(p)) or 0
  local movement=TargetBot and TargetBot.Movement
  local physical=tile and tile:isWalkable(false)==true
  if movement and movement.walkableTile then physical=movement.walkableTile(tile,false) end
  cache[id]=physical and
    (not tile.hasElevation or not tile:hasElevation(3)) and not (color>=210 and color<=213) and
    (not TargetBot.Movement or TargetBot.Movement.floorSafe(p,tile)) or false
  return cache[id]
end
local function routes(origin,target,actors,bounds)
  local occupied,cache,monsters={},{},{}
  for _,actor in ipairs(actors) do
    if actor.pos and actor.pos.z==origin.z then
      occupied[key(actor.pos)]=true
      if actor.monster and (actor.hp or 100)>0 then monsters[#monsters+1]=actor.pos end
    end
  end
  local function adjacent(p)
    local count=0
    for _,monster in ipairs(monsters) do if distance(p,monster)<=1 then count=count+1 end end
    return count
  end
  local currentPressure=adjacent(origin)
  local antitrap=TargetBot and TargetBot.Antitrap
  local function safe(p)
    -- Follow waves may stand next to the pack the leader holds (preferring
    -- tiles without neighbours); other modes keep away from 2+ monsters.
    if not motion.followWave then
      local near=adjacent(p)
      if motion.meleeLimit then
        if near>math.max(currentPressure,motion.meleeLimit) then return false end
      elseif near>currentPressure or near>=2 then return false end
    end
    -- Change 210: never a tile the TargetBot's antitrap would flee from at once (Agrupar
    -- cercanos limit, BugMap sin salida pockets); it walked there and back otherwise.
    if not motion.followWave and antitrap and antitrap.spellSpot and not antitrap.spellSpot(origin,p) then return false end
    if motion.routeAhead and distance(p,motion.routeAhead)>math.max(motion.routeLimit or 0,distance(origin,motion.routeAhead)) then return false end
    local exits=0
    for _,dir in ipairs(dirs) do
      local neighbor={x=p.x+dir[1],y=p.y+dir[2],z=p.z}
      if same(neighbor,origin) or walkable(neighbor,occupied,cache) then exits=exits+1 end
    end
    return exits>=2
  end
  local function scan(limit)
    local queue,head={{pos=point(origin),path={},depth=0,diagonals=0,adjacent=currentPressure}},1
    local seen={[key(origin)]=true}
    while head<=#queue do
      local node=queue[head];head=head+1
      if bounds or node.depth<motion.stepLimit then
        for index=1,limit do
          local dir=dirs[index]
          local p={x=node.pos.x+dir[1],y=node.pos.y+dir[2],z=origin.z}
          local valid=(not bounds or inBounds(p,bounds)) and not seen[key(p)] and inside(p,target) and walkable(p,occupied,cache)
          -- A conservative diagonal cannot cut a corner or step through a mob.
          if valid and dir[1]~=0 and dir[2]~=0 then
            valid=walkable({x=node.pos.x+dir[1],y=node.pos.y,z=origin.z},occupied,cache) and
              walkable({x=node.pos.x,y=node.pos.y+dir[2],z=origin.z},occupied,cache)
          end
          if valid and safe(p) then
            seen[key(p)]=true
            local path={}
            for _,step in ipairs(node.path) do path[#path+1]=step end
            path[#path+1]={from=point(node.pos),pos=point(p),direction=dir[3]}
            queue[#queue+1]={pos=p,path=path,depth=node.depth+1,diagonals=node.diagonals+(dir[3]>=4 and 1 or 0),
              adjacent=adjacent(p)}
          end
        end
      end
    end
    return queue
  end
  if bounds then return scan(8) end -- Shortest safe route across the visible floor.
  -- Retain a straight two-step route even when the same square has a one-step
  -- diagonal shortcut. Add diagonal-only destinations after the straight scan.
  local result,seen=scan(4),{}
  for _,node in ipairs(result) do seen[key(node.pos)]=true end
  for _,node in ipairs(scan(8)) do
    if not seen[key(node.pos)] then result[#result+1]=node end
  end
  return result -- At most 49 squares / three steps, including the current one.
end
-- Follow waves: more monsters first, but every step costs half a monster, so
-- one step needs one more monster and two steps need two more. Standing next
-- to monsters costs like one more step.
local function followValue(candidate)
  return candidate.amount*2-(candidate.depth or 0)-((candidate.adjacent or 0)>0 and 1 or 0)
end
local function preferable(candidate,previous)
  if not previous then return true end
  if motion and motion.followWave then
    if followValue(candidate)~=followValue(previous) then return followValue(candidate)>followValue(previous) end
    if (candidate.adjacent or 0)~=(previous.adjacent or 0) then return (candidate.adjacent or 0)<(previous.adjacent or 0) end
  end
  if candidate.leaderAxis~=previous.leaderAxis then return candidate.leaderAxis end
  if motion and motion.keepDistance and (candidate.diagonals==0)~=(previous.diagonals==0) then return candidate.diagonals==0 end
  if candidate.amount~=previous.amount then return candidate.amount>previous.amount end
  if candidate.score~=previous.score then return candidate.score>previous.score end
  if candidate.diagonals~=previous.diagonals then return candidate.diagonals<previous.diagonals end
  if candidate.depth~=previous.depth then return candidate.depth<previous.depth end
  if plan then
    local a=same(candidate.position,plan.position) and candidate.direction==plan.direction
    local b=same(previous.position,plan.position) and previous.direction==plan.direction
    if a~=b then return a end
  end
  local facing=player:getDirection()
  if (candidate.direction==facing)~=(previous.direction==facing) then return candidate.direction==facing end
  return false
end
local function sightCheck(origin)
  local sightCache={}
  return function(from,to)
    if same(from,origin) then return true end -- Actors already passed native canShoot here.
    local id=key(from)..'>'..key(to)
    if sightCache[id]~=nil then return sightCache[id] end
    local clear=true
    if type(g_map.isSightClear)=='function' then
      local ok,value=pcall(g_map.isSightClear,from,to,true)
      clear=ok and value==true
    else
      -- Conservative tile ray for older sandboxes without the native LOS API.
      local x,y=from.x,from.y
      local dx,dy=math.abs(to.x-x),math.abs(to.y-y)
      local sx,sy=x<to.x and 1 or -1,y<to.y and 1 or -1
      local error=dx-dy
      for _=1,15 do
        if x==to.x and y==to.y then break end
        local twice=2*error
        if twice>-dy then error=error-dy;x=x+sx end
        if twice<dx then error=error+dx;y=y+sy end
        if x~=to.x or y~=to.y then
          local tile=g_map.getTile({x=x,y=y,z=from.z})
          if not tile or tile.isBlocking and tile:isBlocking() then clear=false;break end
        end
      end
    end
    sightCache[id]=clear;return clear
  end
end
local function shiftedSpectators(actors)
  local shifted={}
  for _,actor in ipairs(actors) do
    local copied={}
    for name,value in pairs(actor) do copied[name]=value end
    copied.shootable=true -- Check LOS from the hypothetical origin.
    shifted[#shifted+1]=copied
  end
  return shifted
end
local function stepDuration()
  if player.getStepDuration then
    local ok,value=pcall(player.getStepDuration,player,false,0)
    if ok and tonumber(value) then return math.max(100,math.min(600,tonumber(value))) end
  end
  return 200
end
local function firstOnSide(a,b,leader)
  local aGap,bGap=distance(a.pos,leader),distance(b.pos,leader)
  return aGap<bGap or aGap==bGap and a.id<b.id
end
local function crossOccupants(actors,leader)
  local sides,tiles={},{}
  for _,actor in ipairs(actors) do
    if actor.pos and actor.pos.z==leader.z and (actor.hp or 0)>0 then
      tiles[key(actor.pos)]=true
      local side=actor.player and not actor.walking and leaderSide(actor.pos,leader)
      if side and (not sides[side] or firstOnSide(actor,sides[side],leader)) then sides[side]=actor end
    end
  end
  return sides,tiles
end
function A.followLeaderCross(creature,entries,origin,target,actors,patterns,context,castHere)
  A.sync()
  local leader=context.followAnchor
  local holdCross=ComboFollowCombat and ComboFollowCombat.holdCross
  if not leader or not holdCross or #entries==0 or not motion or not motion.followWave or motion.id~=target.id or
    not A.canReposition() or emergency() or not inside(origin,target.pos) then return false end
  local occupied,tiles=crossOccupants(actors,leader)
  local ownSide=leaderSide(origin,leader)
  local rival=occupied[ownSide]
  local crossing=plan and plan.leaderCross
  local blocked,yieldSide
  if crossing then
    blocked=not same(origin,plan.position) and not walkable(plan.position,tiles,{})
    if not blocked and (plan.sharedSide or not occupied[leaderSide(plan.position,leader)]) then return A.move(creature,tiles) end
    -- Finish the outstanding step before redirecting from the confirmed tile.
    if pendingStep and same(pendingStep.from,origin) and now-pendingStep.time<900 then return true end
  elseif plan and plan.committed then
    return false
  else
    -- A follower approaching an occupied side yields. If both arrived
    -- together, distance and then creature ID decide which one stays.
    local follow=followState()
    yieldSide=rival and (not follow.cross or firstOnSide(rival,{pos=origin,id=player:getId()},leader))
    if ownSide and not yieldSide then holdCross(origin);return false end
    if castHere and not yieldSide or now<avoidUntil or lastCrossSearch and now-lastCrossSearch<200 then return false end
  end
  lastCrossSearch=now
  local bounds=crossing and plan.bounds or visibleBounds(origin)
  local shifted=shiftedSpectators(actors)
  local geometry={ready=function() return true end,rotate=true,safe=context.safe,canHit=sightCheck(origin)}
  local best,bestHits,bestGap,bestShared
  local hereAdjacent=0
  local allowShared=not ownSide and (not crossing or blocked)
  for _,node in ipairs(routes(origin,target.pos,actors,bounds)) do
    local side=leaderSide(node.pos,leader)
    local shared=side and occupied[side]~=nil
    if node.depth==0 then hereAdjacent=node.adjacent or 0 end
    if side and node.depth>0 and (not shared or allowShared) then
      local hits=0
      for _,candidate in ipairs(AttackRotation.rank(entries,node.pos,target,shifted,patterns,geometry)) do
        hits=math.max(hits,candidate.amount)
      end
      local gap=math.abs(distance(node.pos,leader)-context.followDistance)
      local near,bestNear=node.adjacent or 0,best and best.adjacent or 0
      if not best or bestShared and not shared or shared==bestShared and
        (hits>bestHits or hits==bestHits and (near<bestNear or near==bestNear and
        (node.depth<best.depth or node.depth==best.depth and gap<bestGap))) then
        best,bestHits,bestGap,bestShared=node,hits,gap,shared
      end
    end
  end
  if not best then
    if crossing and not blocked then plan.sharedSide=true;return A.move(creature,tiles) end
    if ownSide then holdCross(origin) end
    if crossing then A.reset(false) end
    return false
  end
  if not crossing and not yieldSide then
    -- The cross must not cost monsters: stay where a wave already hits as many.
    -- With no wave fitting here yet, the cross is still taken in advance.
    local hereHits=0
    for _,candidate in ipairs(AttackRotation.rank(entries,origin,target,shifted,patterns,geometry)) do
      hereHits=math.max(hereHits,candidate.amount)
    end
    -- Stability: a tile where a wave already fits is kept unless the cross
    -- hits at least 2 more monsters and is worth its steps.
    if hereHits>0 and (bestHits<hereHits+2 or followValue({amount=bestHits,depth=best.depth,adjacent=best.adjacent})<=
      followValue({amount=hereHits,depth=0,adjacent=hereAdjacent})) then return false end
  end
  pendingStep=nil
  plan={start=point(origin),position=point(best.pos),path=best.path,target=motion.id,bounds=bounds,
    followWave=true,leaderCross=true,sharedSide=bestShared,committed=movementHeld,
    deadline=now+best.depth*stepDuration()+700,expires=now+350}
  return A.move(creature,tiles)
end
-- Direction from origin to the leader: the longer axis; on an exact diagonal
-- the current facing if it is one of the two, otherwise the horizontal one.
function A.towardLeader(origin,leader,facing)
  if not origin or not leader or origin.z~=leader.z then return nil end
  local dx,dy=leader.x-origin.x,leader.y-origin.y
  if dx==0 and dy==0 then return nil end
  local h,v=dx>0 and 1 or 3,dy>0 and 2 or 0
  if math.abs(dx)>math.abs(dy) then return h end
  if math.abs(dy)>math.abs(dx) then return v end
  return facing==v and v or h
end
-- Follow waves, fixed post: once the leader stops, take ONE tile on his row or
-- column at the Follow separation (so the leader is in the middle of the wave)
-- and stay there. More monsters elsewhere never move the follower again.
-- Returns 'walking' while going to the post, 'planted' once on it, or false.
-- Terrain: the post must be at most POST_MAX_STEPS away, and after 3 walks in
-- 15 s that never reach it the follower stops trying for 10 s (it just follows
-- and casts what it can from where it stands).
local POST_MAX_STEPS=6
local postTry={count=0,since=0,blockedUntil=0,leader=nil}
-- A post reached, or a leader that moved on, starts the attempts over.
local function postTryReset(leader)
  postTry.count,postTry.since,postTry.blockedUntil,postTry.leader=0,0,0,leader and point(leader) or nil
end
local function postTaken()
  local state=followState()
  if state and state.post then postTryReset();return 'planted' end
  return false
end
-- Change 286 (Alfonso, Teamhunt: the Sorcerer and Druid "quieto en cruz del leader", a few SQM
-- north, south, east or west, where waves and beams hit most monsters, "muy rapido"). The post
-- is a tile on the tank's cross (team.anchor), at most team.radius SQM from him: the one where
-- the enabled waves and beams hit the most monsters (each one's best direction, its monster
-- count ignored, all of them added). A step costs half a monster, a monster next to the tile
-- one, an arm another player already holds one. The current tile wins a tie. On the post the
-- mage stays: checked again every second, left only for a tile TEAM_MARGIN better. The tank
-- walking more than 2 SQM away starts over. nil: nothing hits anywhere (change 96 decides).
local TEAM_RECHECK_MS,TEAM_MARGIN=1000,3
local teamPost={}
local function teamProbes(waves)
  local probes={}
  for _,entry in ipairs(waves) do
    local probe={}
    for name,value in pairs(entry) do probe[name]=value end
    probe.count=1;probe.orMore=true;probes[#probes+1]=probe
  end
  return probes
end
local function teamHits(probes,p,target,list,patterns,context,canHit)
  local geometry={ready=function() return true end,rotate=true,safe=context.safe,canHit=canHit}
  local best,total={},0
  for _,candidate in ipairs(AttackRotation.rank(probes,p,target,list,patterns,geometry)) do
    best[candidate.order]=math.max(best[candidate.order] or 0,candidate.amount)
  end
  for _,amount in pairs(best) do total=total+amount end
  return total
end
local function teamValue(c)
  return c.hits*2-c.depth-(c.adjacent>0 and 2 or 0)-(c.shared and 2 or 0)
end
local function teamFollowPost(creature,origin,target,actors,context,team,waves,patterns,state)
  local anchor=team.anchor
  if not teamPost.seenAt or now-teamPost.seenAt>1000 or not teamPost.anchor or teamPost.anchor.z~=anchor.z or
    distance(teamPost.anchor,anchor)>2 then teamPost={anchor=point(anchor)} end
  teamPost.seenAt=now
  if not motion or not motion.followWave or motion.id~=target.id or not A.canReposition() or emergency() then return false end
  local occupied,tiles=crossOccupants(actors,anchor)
  if plan and plan.teamPost then
    if A.move(creature,tiles) then return 'walking' end
  elseif plan then A.reset(false) end
  local onPost=teamPost.goal~=nil and same(origin,teamPost.goal)
  if not onPost then teamPost.goal=nil;teamPost.checkedAt=nil
  elseif not (state.post and same(state.post,origin)) then ComboFollowCombat.plant(origin) end
  if onPost and teamPost.checkedAt and now-teamPost.checkedAt<TEAM_RECHECK_MS then return 'planted' end
  if lastCrossSearch and now-lastCrossSearch<200 or not onPost and now<avoidUntil then return onPost and 'planted' or false end
  local searchedAt=lastCrossSearch
  lastCrossSearch=now
  -- An arm where another player stands (in front or behind) is shared: the mages spread out.
  local function shared(p)
    local side=leaderSide(p,anchor)
    return side~=nil and occupied[side]~=nil
  end
  local near=0
  for _,actor in ipairs(actors) do
    if actor.monster and (actor.hp or 100)>0 and actor.pos and actor.pos.z==origin.z and distance(actor.pos,origin)<=1 then near=near+1 end
  end
  local canHit,probes=sightCheck(origin),teamProbes(waves)
  local here={pos=point(origin),depth=0,adjacent=near,shared=shared(origin),
    hits=teamHits(probes,origin,target,actors,patterns,context,canHit)}
  local hereValue=inside(origin,target.pos) and teamValue(here) or nil
  local shifted=shiftedSpectators(actors)
  local desired=math.max(1,tonumber(context.followDistance) or 3)
  local best,bestValue
  if now>=postTry.blockedUntil then
    for _,node in ipairs(routes(origin,target.pos,actors,visibleBounds(origin))) do
      local side=node.depth>0 and node.depth<=POST_MAX_STEPS and leaderSide(node.pos,anchor)
      local gap=side and distance(node.pos,anchor)
      if side and gap<=(team.radius or 6) and (node.adjacent or 0)<2 then
        local c={pos=node.pos,path=node.path,depth=node.depth,adjacent=node.adjacent or 0,shared=shared(node.pos),
          gap=math.abs(gap-desired),hits=teamHits(probes,node.pos,target,shifted,patterns,context,canHit)}
        local value=teamValue(c)
        if c.hits>0 and (not best or value>bestValue or value==bestValue and (c.gap<best.gap or c.gap==best.gap and
          (c.depth<best.depth or c.depth==best.depth and (c.pos.x<best.pos.x or c.pos.x==best.pos.x and c.pos.y<best.pos.y)))) then
          best,bestValue=c,value
        end
      end
    end
  end
  if onPost then
    postTryReset();teamPost.checkedAt=now;teamPost.hits=here.hits
    if not best or bestValue<(hereValue or -math.huge)+TEAM_MARGIN then return 'planted' end
  elseif not best or hereValue and bestValue<=hereValue then
    if hereValue and here.hits>0 then
      if ComboFollowCombat.plant(origin) then
        postTryReset();teamPost.goal=point(origin);teamPost.hits=here.hits;teamPost.checkedAt=now
        return 'planted'
      end
      return false
    end
    if not best then lastCrossSearch=searchedAt;return nil end
  end
  pendingStep=nil
  if postTry.count==0 or now-postTry.since>15000 then postTry.count,postTry.since=0,now end
  postTry.count=postTry.count+1
  if postTry.count>3 then
    -- Three walks did not reach a post: the terrain or the pack keeps it out.
    postTry.count,postTry.since=0,0;postTry.blockedUntil=now+10000;avoidUntil=now+1000
    return onPost and 'planted' or false
  end
  if onPost and ComboFollowCombat.unplant then ComboFollowCombat.unplant() end
  teamPost.goal=point(best.pos);teamPost.hits=best.hits;teamPost.checkedAt=nil
  plan={start=point(origin),position=point(best.pos),path=best.path,target=motion.id,bounds=visibleBounds(origin),
    followWave=true,leaderCross=true,post=true,teamPost=true,sharedSide=best.shared,committed=movementHeld,
    deadline=now+best.depth*stepDuration()+700,expires=now+350}
  if A.move(creature,tiles) then return 'walking' end
  teamPost.goal=same(player:getPosition(),best.pos) and teamPost.goal or nil
  return teamPost.goal and 'planted' or false
end
-- Change 286: the Teamhunt wave post (reached or on the way) with the monsters its waves hit
-- there, while the AttackBot keeps choosing it; nil otherwise.
function A.teamPost()
  if not teamPost.goal or not teamPost.seenAt or now-teamPost.seenAt>600 then return nil end
  return {x=teamPost.goal.x,y=teamPost.goal.y,z=teamPost.goal.z,hits=teamPost.hits or 0}
end
function A.followPost(creature,origin,target,actors,context,waves,patterns,team)
  A.sync()
  local state=followState()
  local leader=team and team.anchor or context.followAnchor
  local plant=ComboFollowCombat and ComboFollowCombat.plant
  if not state or not state.active or not leader or not plant then return false end
  if team and waves and patterns then
    local result=teamFollowPost(creature,origin,target,actors,context,team,waves,patterns,state)
    if result~=nil then return result end
  end
  if state.post then postTryReset();return 'planted' end
  if not postTry.leader or postTry.leader.z~=leader.z or distance(postTry.leader,leader)>2 then postTryReset(leader) end
  if not motion or not motion.followWave or motion.id~=target.id or not A.canReposition() or emergency() then return false end
  local occupied,tiles=crossOccupants(actors,leader)
  if plan and plan.post then
    if A.move(creature,tiles) then return 'walking' end
    return postTaken()
  end
  if plan then A.reset(false) end
  if now<avoidUntil or lastCrossSearch and now-lastCrossSearch<200 then return false end
  lastCrossSearch=now
  local desired=math.max(1,tonumber(context.followDistance) or 1)
  local here=distance(origin,leader)
  local ownSide=leaderSide(origin,leader)
  local rival=ownSide and occupied[ownSide]
  -- Already on the cross near the separation: this is the post.
  if ownSide and math.abs(here-desired)<=1 and
    not (rival and firstOnSide(rival,{pos=origin,id=player:getId()},leader)) then
    if plant(origin) then postTryReset();return 'planted' end
    return false
  end
  -- After 3 failed walks only a post reached by the Follow itself is taken.
  if now<postTry.blockedUntil then return false end
  local bounds=visibleBounds(origin)
  local best,bestGap,bestShared
  for _,node in ipairs(routes(origin,target.pos,actors,bounds)) do
    local side=node.depth>0 and node.depth<=POST_MAX_STEPS and leaderSide(node.pos,leader)
    if side then
      local shared=occupied[side]~=nil
      local gap=math.abs(distance(node.pos,leader)-desired)
      if not best or bestShared and not shared or shared==bestShared and
        (gap<bestGap or gap==bestGap and node.depth<best.depth) then
        best,bestGap,bestShared=node,gap,shared
      end
    end
  end
  if best and bestGap<=1 then
    pendingStep=nil
    if postTry.count==0 or now-postTry.since>15000 then postTry.count,postTry.since=0,now end
    postTry.count=postTry.count+1
    if postTry.count>3 then
      -- Three walks did not reach a post: the terrain or the pack keeps it out.
      postTry.count,postTry.since=0,0;postTry.blockedUntil=now+10000;avoidUntil=now+1000
      return false
    end
    plan={start=point(origin),position=point(best.pos),path=best.path,target=motion.id,bounds=bounds,
      followWave=true,leaderCross=true,post=true,sharedSide=bestShared,committed=movementHeld,
      deadline=now+best.depth*stepDuration()+700,expires=now+350}
    if A.move(creature,tiles) then return 'walking' end
    return postTaken()
  end
  -- No cross tile within POST_MAX_STEPS: no post off the cross. The regular
  -- Follow keeps going, any spell that fits is cast; search again in 1 s.
  avoidUntil=now+1000
  return false
end
-- Follow: the wave that reaches its count from this tile and is ready the
-- soonest within window ms. Such a wave keeps the character on its tile
-- instead of walking back and forth between the tiles of two waves.
local function waveHere(entries,origin,target,actors,patterns,context,window)
  local M=AttackRotation
  local ctx={}
  for name,value in pairs(context) do ctx[name]=value end
  ctx.collectCandidates=true
  ctx.canHit=sightCheck(origin)
  ctx.timing=function(entry)
    local t=context.timing(entry,M.find(entry))
    if t and not t.ready and t.wait>window then return nil end
    return t
  end
  local list={}
  for _,entry in ipairs(entries) do
    if entry.enabled and A.isWaveOrBeam(entry) then list[#list+1]=entry end
  end
  local found
  for _,candidate in ipairs(M.rank(list,origin,target,actors,patterns,ctx)) do
    if not found or candidate.timing.wait<found.timing.wait then found=candidate end
  end
  return found
end
function A.update(entries,origin,target,actors,patterns,context)
  A.sync()
  local canSearch=A.canReposition() and motion and target and motion.id==target.id and context.rotate and
    not emergency() and now>=avoidUntil and inside(origin,target.pos) and
    TargetBot and TargetBot.isOn and TargetBot.isOn()
  local waitLimit=context.followWaveWait or 0
  if not canSearch then
    A.reset(false)
    -- Current-tile coverage can reserve a cast even when TargetBot has no
    -- movement context, for example while it is looting.
    if waitLimit<=0 then return nil end
  end
  if plan and now>plan.deadline then avoidUntil=now+400;A.reset(false);return nil end
  if plan and plan.committed and plan.prepare and same(origin,plan.position) then
    -- Reached during the cooldown: the tile stays held, the cast is planned afresh.
    A.reset(false)
  end
  if plan and plan.committed then
    -- The initial scene admitted this cast. Finish the same destination and
    -- facing; a moving pack must not start another optimization at arrival.
    for _,entry in ipairs(entries) do if entry==plan.entry and entry.enabled and (A.isWaveOrBeam(entry) or plan.area) then plan.timing=context.timing;return plan end end
    A.reset(false);return nil
  end
  local M=AttackRotation
  local timing,order,directional={}, {}, {}
  local ctx={}
  for name,value in pairs(context) do ctx[name]=value end
  ctx.collectCandidates=true
  ctx.canHit=sightCheck(origin)
  ctx.timing=function(entry)
    local cached=timing[entry]
    if cached==nil then
      cached=context.timing(entry,M.find(entry)) or false
      -- Near-ready Follow waves are considered for reservation, and for
      -- movement only while preparing during the attack cooldown.
      if cached and not cached.ready and (context.followWave or motion and motion.gathering or A.isWaveOrBeam(entry) or
        context.areaMoves and A.isCasterArea(entry,patterns)) and
        not (cached.wait>0 and cached.wait<=waitLimit) then cached=false end
      timing[entry]=cached
    end
    return cached or nil
  end
  for index,entry in ipairs(entries) do
    order[entry]=index
    if entry.enabled and movable(entry,context,patterns) and
      (not context.followWave or ctx.timing(entry)) then directional[#directional+1]=entry end
  end
  if #directional==0 then A.reset(false);return nil end
  local soonest=math.huge
  for _,entry in ipairs(entries) do
    if entry.enabled then
      local t=ctx.timing(entry)
      if t then soonest=math.min(soonest,t.wait) end
    end
  end
  if soonest>2000 then A.reset(false);return nil end
  local shiftedActors=shiftedSpectators(actors)
  if not context.followWave and now-lastSearch<200 and same(lastOrigin,origin) then
    -- Reuse the route only while its spell still meets the current count,
    -- safety and availability. Moving/dead actors must invalidate it promptly.
    if plan then
      for _,candidate in ipairs(M.rank({plan.entry},plan.position,target,shiftedActors,patterns,ctx)) do
        if candidate.direction==plan.direction then return plan end
      end
      A.reset(false)
    else return nil end
  end
  lastSearch=now;lastOrigin=point(origin)
  local options,best,current={},{},{}
  local reserved, upcoming
  local stepTime=stepDuration()
  local positions=canSearch and routes(origin,target.pos,actors) or {{pos=origin,path={},depth=0,diagonals=0}}
  local leader=context.followAnchor
  local occupiedSides=leader and crossOccupants(actors,leader)
  for index,node in ipairs(positions) do
    local side=leader and leaderSide(node.pos,leader)
    local axis=side and not occupiedSides[side] or false
    local source=index==1 and entries or directional
    for _,candidate in ipairs(M.rank(source,node.pos,target,index==1 and actors or shiftedActors,patterns,ctx)) do
      candidate.order=order[candidate.entry];candidate.position=node.pos;candidate.path=node.path;candidate.depth=node.depth;candidate.diagonals=node.diagonals
      candidate.leaderAxis=axis;candidate.adjacent=node.adjacent or 0
      if context.followWave and not context.prepareWindow and not candidate.timing.ready then
        if not upcoming or candidate.timing.wait<upcoming.timing.wait then upcoming=candidate end
      else
        if index==1 and preferable(candidate,current[candidate.entry]) then current[candidate.entry]=candidate end
        if plan and candidate.entry==plan.entry and same(node.pos,plan.position) and
          candidate.timing.wait<=plan.deadline-now and preferable(candidate,reserved) then reserved=candidate end
        -- Follow's three-step route already has a deadline based on step time.
        -- Keep the travel-time cutoff used by the ordinary hunt planner.
        local enoughTime=context.followWave or node.depth==0 or node.depth*stepTime<=candidate.timing.wait+600
        if enoughTime and preferable(candidate,best[candidate.entry]) then best[candidate.entry]=candidate end
      end
    end
  end
  if reserved then
    local here=current[reserved.entry]
    if same(origin,plan.position) or not here or reserved.amount>here.amount or reserved.amount==here.amount and reserved.score>here.score then
      -- Keep the destination across cooldown expiry and partial hits. Refresh
      -- its mask/path, but retain the original deadline so failures cannot stall.
      plan.direction=reserved.direction;plan.path=reserved.path;plan.amount=reserved.amount;plan.expires=now+350
      return plan
    end
  end
  local earliest=math.huge
  for _,entry in ipairs(entries) do
    local candidate=best[entry]
    local harmonyAllowed=candidate and (candidate.spec.harmony~='spender' or context.harmony~=nil and
      context.harmony>=(candidate.entry.minimumHarmony or 5))
    if candidate and harmonyAllowed then
      local t=candidate.timing
      -- Compare SPELL readiness at the next attack slot, not arrival time.
      -- Otherwise an instant rune always beats a wave requiring any movement.
      candidate.timing={wait=t.wait,cooldown=t.cooldown,lock=t.lock,groups=t.groups}
      earliest=math.min(earliest,candidate.timing.wait)
      options[#options+1]=candidate
    end
  end
  -- Follow: stay when a wave fits here within window ms, and hold the tile
  -- so the regular Follow does not pull the character off it.
  local function stayHere(window)
    if not context.followWave or not context.stayWindow or context.improveFrom then return false end
    local here=waveHere(entries,origin,target,actors,patterns,context,window)
    if not here then return false end
    A.reset(false)
    if ComboFollowCombat and ComboFollowCombat.holdCross then ComboFollowCombat.holdCross(origin,true) end
    -- Hold the turn only for a wave ready within the wait limit; otherwise a filler goes first.
    return true,not context.prepareWindow and here.timing.wait>0 and here.timing.wait<=waitLimit and here or nil
  end
  if earliest>2000 then
    -- Do not reserve the turn for another tile's wave when one fits here.
    if upcoming and upcoming.depth>0 then
      local stayed,held=stayHere(upcoming.timing.wait+(context.stayWindow or 0))
      if stayed then return nil,held end
    end
    A.reset(false);return nil,upcoming
  end
  for _,candidate in ipairs(options) do
    candidate.timing.wait=math.max(0,candidate.timing.wait-earliest)
    candidate.timing.ready=candidate.timing.wait<=50
  end
  table.sort(options,function(a,b)
    local ah,bh=M.harmonyFirst(a,context),M.harmonyFirst(b,context)
    if ah~=bh then return ah end
    local ac,bc=M.countPriority(a.entry),M.countPriority(b.entry)
    if ac~=bc then return ac>bc end
    if context.priorityOrder and a.order~=b.order then return a.order<b.order end
    if a.amount~=b.amount then return a.amount>b.amount end
    if a.score~=b.score then return a.score>b.score end
    return a.order<b.order
  end)
  local selected
  if context.improveFrom or context.prepareWindow then
    -- Most monsters for the next wave. When a wave already fits here, only a
    -- tile worth its steps justifies moving.
    for _,candidate in ipairs(options) do
      -- Improving in Follow: only a better tile for a wave that already fits
      -- here, never a switch to another wave's tile.
      -- Full Harmony (change 140): a spender's tile beats any builder's tile.
      local spender,selectedSpender=M.harmonyFirst(candidate,context),selected and M.harmonyFirst(selected,context)
      if candidate.timing.ready and (not context.improveFrom or not context.stayWindow or current[candidate.entry]) and
        (not selected or spender~=selectedSpender and spender or
          spender==selectedSpender and followValue(candidate)>followValue(selected)) then selected=candidate end
    end
    -- Stability: move only for 2+ more monsters (and worth the steps).
    if selected and context.improveFrom and (selected.amount<context.improveFrom+2 or followValue(selected)<=
      followValue({amount=context.improveFrom,depth=0,adjacent=positions[1].adjacent})) then selected=nil end
    -- Preparing: stay if the next wave already reaches its count from here. Dinamico
    -- (change 222): move anyway when another tile hits more monsters with it.
    if selected and context.prepareWindow and current[selected.entry] and
      not (motion and motion.dynamic and selected.amount>current[selected.entry].amount) and
      not (motion and motion.dynamicGather and selected.depth<=1 and selected.amount>=current[selected.entry].amount+2) then selected=nil end
  elseif context.dynamicImprove then
    -- Dinamico (change 245), with a spell ready here: a tile 1-2 steps away wins only when its
    -- best spell hits 2+ more monsters and its damage pays for the steps (+30% per step).
    local base,bestValue=context.dynamicImprove,nil
    for _,candidate in ipairs(options) do
      if candidate.timing.ready and (candidate.depth or 0)>0 and candidate.amount>=base.amount+2 then
        local value=(candidate.damage or 0)/(1+0.3*candidate.depth)
        if value>=base.damage and (not bestValue or value>bestValue) then selected,bestValue=candidate,value end
      end
    end
  elseif context.priorityOrder then
    for _,candidate in ipairs(options) do if candidate.timing.ready then selected=candidate;break end end
  else
    for i,candidate in ipairs(options) do candidate.rankOrder=i end
    selected=M.plan(options,context)[1]
  end
  if selected and selected.depth>0 then
    -- A wave that fits here and is ready by the slot after the next wave
    -- keeps the tile; the next wave is skipped if it needs another tile.
    local stayed,held=stayHere(earliest+(context.stayWindow or 0))
    if stayed then return nil,held end
  end
  if not selected or context.followWave and selected.depth==0 or
    not movable(selected.entry,context,patterns) then A.reset(false);return nil end
  local deadline=plan and plan.entry==selected.entry and plan.deadline or
    now+math.max(earliest,selected.depth*stepTime)+700
  plan={entry=selected.entry,start=point(origin),timing=context.timing,position=point(selected.position),direction=selected.direction,path=selected.path,
    amount=selected.amount,deadline=deadline,expires=now+350,target=motion.id,followWave=context.followWave,
    improve=context.improveFrom~=nil,prepare=context.prepareWindow~=nil,area=not A.isWaveOrBeam(selected.entry),
    dynamicImprove=context.dynamicImprove~=nil}
  return plan
end
-- During the attack cooldown, walk to the tile of the wave that gets ready
-- next, so it can be cast as soon as the cooldown ends.
local lastPrepare
function A.prepare(creature,entries,origin,target,actors,patterns,context,window)
  A.sync()
  if plan and plan.committed and plan.prepare then return A.move(creature) end
  if plan then A.reset(false) end
  if lastPrepare and now-lastPrepare.at<150 and same(lastPrepare.origin,origin) then return false end
  lastPrepare={at=now,origin=point(origin)}
  local ctx={}
  for name,value in pairs(context) do ctx[name]=value end
  ctx.prepareWindow=window;ctx.followWaveWait=window
  local next=A.update(entries,origin,target,actors,patterns,ctx)
  if next and next.prepare and not same(origin,next.position) then return A.move(creature) end
  A.reset(false)
  return false
end
function A.getPlan() A.sync();return plan end
-- Modo de pelea Dinamico (not while the lure gathers), as the TargetBot set it this tick.
function A.isDynamic() return motion~=nil and motion.dynamic==true end
-- withCast: the spell goes out right after this turn (Monk, change 126), so the
-- 100 ms turn throttle does not apply; casts have their own send and cooldown limits.
function A.face(direction, inPlace, duringWalk, withCast)
  if A.isManual() then A.reset(true);return false end
  if emergency() or direction==nil or (now-lastTurn<100 and not withCast) then return false end
  if inPlace then
    if not player or player:isWalking() and not duringWalk then return false end
  elseif not A.canFace() then return false end
  local state=followState()
  -- A turn while walking sends only the native turn, leaving the route owned by Follow.
  if not duringWalk and state and state.active and state.ready and ComboFollowCombat and ComboFollowCombat.acquire and
    not ComboFollowCombat.acquire() then return false end
  local sendTurn=type(turn)=='function' and turn or g_game.turn
  if type(sendTurn)~='function' then return false end
  A.waitingDirection=direction
  lastTurn=now
  if sendTurn(direction)==false then A.waitingDirection=nil;return false end
  return true
end
-- Change 126: a Monk sends the turn and its directional spell in the same tick. If the
-- server ever kept the old facing, the spell would go that way; with PvP safe on, that
-- facing must also be clear of unknown players (same margin as the area check),
-- otherwise the Monk waits for the turn to show, as before.
function A.turnCastSafe(entry,origin,actors,patterns,safe)
  if not safe then return true end
  local facing=player and player:getDirection()
  if type(facing)~='number' then return false end
  -- Diagonal steps leave a diagonal facing; the server faces east or west then.
  if facing==4 or facing==5 then facing=1 elseif facing==6 or facing==7 then facing=3 end
  if facing<0 or facing>3 then return false end
  return AttackRotation.isDirectionalSafe(entry,origin,actors,patterns,facing,true)
end
-- Next attack to be cast, out of candidates ranked WITH their timing (ready or not): the ones ready now
-- or, failing that, the ones that become ready first (no more than 2 s away). Same readiness and Harmony
-- rules and the same order as the planner; nil when nothing is coming.
function A.nextCandidate(candidates,harmony)
  local pool,earliest={},math.huge
  for _,candidate in ipairs(candidates or {}) do
    local timing,spec=candidate.timing,candidate.spec
    local allowed=not spec or spec.harmony~='spender' or
      harmony~=nil and harmony>=((candidate.entry and candidate.entry.minimumHarmony) or 5)
    if timing and allowed then
      local wait=timing.ready and 0 or tonumber(timing.wait) or math.huge
      pool[#pool+1]={candidate=candidate,wait=wait}
      earliest=math.min(earliest,wait)
    end
  end
  if earliest>2000 then return nil end
  for _,item in ipairs(pool) do
    if item.wait<=earliest+50 then return item.candidate end
  end
  return nil
end
-- Direction to turn to ahead of time, only when the NEXT attack points somewhere: a wave, a beam or
-- (change 210) another directional area such as the Knight's Front Sweep. Any other attack (rune,
-- single target, area around you) must never make the character turn by itself.
function A.nextWaveOrBeamDirection(candidates,harmony)
  local candidate=A.nextCandidate(candidates,harmony)
  if candidate and candidate.direction~=nil then return candidate.direction end
  return nil
end
function A.consume(entry)
  if motion and motion.gathering and not motion.followWave and TargetBot and TargetBot.allowCaveBot then TargetBot.allowCaveBot(150) end
  if plan and plan.followWave and A.isWaveOrBeam(entry) and ComboFollowCombat and ComboFollowCombat.holdCross then
    -- Stay on the tile chosen for the wave (cross or not) while the leader stays.
    ComboFollowCombat.holdCross(player:getPosition(),true)
  end
  A.reset(false);lastSearch=0
  if A.isWaveOrBeam(entry) and ComboFollowCombat and ComboFollowCombat.releaseSpell then ComboFollowCombat.releaseSpell() end
end
function A.move(creature,occupants)
  A.sync()
  if not A.canReposition() or not plan or not motion or creature:getId()~=plan.target or emergency() then return false end
  if not plan.leaderCross then
    if not plan.entry.enabled or not (A.isWaveOrBeam(plan.entry) or plan.area) then A.reset(false);return false end
    local ready=plan.timing and plan.timing(plan.entry,AttackRotation.find(plan.entry))
    if plan.prepare then
      if not ready then A.reset(false);return false end -- The next wave is no longer available.
    elseif not ready or not ready.ready then return true end -- Preserve admission, send no new step.
  end
  local origin,target=player:getPosition(),creature:getPosition()
  -- Change 286: a Teamhunt wave post walk may leave a tile the pack made off-limits (every
  -- step is still checked).
  if not origin or not target or origin.z~=plan.position.z or not (plan.teamPost or inside(origin,target)) then A.reset(false);return false end
  -- Perseguir: the tile was chosen next to the target. When the target walks off, give the
  -- movement back to the TargetBot chase instead of waiting there for the cast (up to ~2.7 s).
  if motion.chase and not plan.leaderCross and not plan.followWave and distance(target,plan.position)>(plan.range or motion.range or 1) then
    if plan.committed then avoidUntil=now+400 end
    A.reset(false);return false
  end
  local spellDeadline=plan.followWave and plan.deadline+100 or nil
  if ComboFollowCombat and ComboFollowCombat.acquire and not ComboFollowCombat.acquire(spellDeadline) then A.reset(true);return false end
  if TargetBot.holdCaveBot then TargetBot.holdCaveBot(false) end
  if TargetBot.walkTo then TargetBot.walkTo(nil) end
  holdChase()
  if not movementHeld then
    movementHeld=true
    plan.committed=true;plan.targetPosition=point(target);plan.range=motion.range;plan.dynamic=motion.dynamic
    plan.anchor=motion.anchor and point(motion.anchor) or nil;plan.radius=motion.radius
    if CaveBot and CaveBot.resetWalking then CaveBot.resetWalking() end
    local explorer=CaveBot and CaveBot.AutoExplorer
    if explorer and explorer.holdMovement then explorer.holdMovement(100) end
    -- Cancel the old automatic route once, then wait for native movement to
    -- settle. Never stop every tick or cancel this planner's own next step.
    if player:isWalking() and g_game.stop then pcall(g_game.stop) end
  end
  if not same(origin,plan.position) then
    if player:isWalking() then
      if pendingStep and same(pendingStep.from,origin) and now-pendingStep.time>math.max(450,stepDuration()*3) then
        if g_game.stop then pcall(g_game.stop) end
        avoidUntil=now+250;A.reset(false);return false
      end
      return true
    end
    local step
    for _,item in ipairs(plan.path) do if same(item.from,origin) then step=item;break end end
    local blocked=occupants or {}
    local cache={}
    if not step or not inside(step.pos,target) or not walkable(step.pos,blocked,cache) then A.reset(false);return false end
    if step.pos.x~=origin.x and step.pos.y~=origin.y and
      (not walkable({x=step.pos.x,y=origin.y,z=origin.z},blocked,cache) or
       not walkable({x=origin.x,y=step.pos.y,z=origin.z},blocked,cache)) then A.reset(false);return false end
    local safety=TargetBot.Antitrap
    local guarded=step.direction
    if safety and safety.guardStep then guarded=safety.guardStep(origin,step.direction) end
    if guarded~=step.direction then
      A.reset(false)
      if guarded~=nil and safety and safety.ownsMovement() then safety.send({step=guarded},now) end
      return true
    end
    if pendingStep and same(pendingStep.from,origin) then
      if now-pendingStep.time<math.max(250,stepDuration()*1.5) then return true end
      avoidUntil=now+250;A.reset(false);return false
    end
    if CaveBot and CaveBot.resetWalking then CaveBot.resetWalking() end
    if safeBotWalk(step.direction)~=false then
      pendingStep={from=point(origin),time=now}
    elseif plan.followWave then
      avoidUntil=now+400;A.reset(false);return false
    end
    return true
  end
  pendingStep=nil
  if plan.leaderCross then
    if plan.post then ComboFollowCombat.plant(origin) else ComboFollowCombat.holdCross(origin) end
    A.reset(false)
    return false
  end
  -- Keep the wave tile while waiting to face or for the cooldown to end.
  if plan.followWave and ComboFollowCombat and ComboFollowCombat.holdCross then ComboFollowCombat.holdCross(origin,true) end
  if player:isWalking() then return true end
  if player:getDirection()~=plan.direction then A.face(plan.direction) end
  return true -- Preserve the chosen spell facing against normal movement / native Chase.
end

AttackBot.setSpellMovementContext=A.setContext
AttackBot.clearSpellMovement=function() A.reset(true) end
AttackBot.prepareSpellMovement=function()
  -- AttackBot checks the current tile before dispatching each positioning step.
  return A.getPlan()~=nil
end
AttackBot.isSpellMovementCommitted=function()local current=A.getPlan();return current and current.committed==true end
