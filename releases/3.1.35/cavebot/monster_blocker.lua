-- Evidence of a real monster on a route step. No blind casts at walls or
-- guessed creatures; temporary runtime state is never written into profiles.
CaveBot.MonsterBlocker={}
local B=CaveBot.MonsterBlocker
local state,heldRow,heldValue,observed,lastReportAt,attackIntent
local function call(o,k,...)
 if o and type(o[k])=='function'then local ok,v=pcall(o[k],o,...);if ok then return v end end
end
local function same(a,b)return a and b and a.x==b.x and a.y==b.y and a.z==b.z end
local function distance(a,b)return a and b and a.z==b.z and math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))or math.huge end
local function row()
 local list=CaveBot.actionList;return list and(list:getFocusedChild()or list:getFirstChild())
end
local function enabled()
 return player and CaveBot.isOn and CaveBot.isOn()and(not CaveBot.canExecuteRoute or CaveBot.canExecuteRoute())and
  not(type(isInPz)=='function'and isInPz())and not(HelperPause and HelperPause.isPaused())and
  not(CaveBot.Flee and CaveBot.Flee.blocksCombat())and not(TargetBot and TargetBot.Movement and TargetBot.Movement.isManual())and
  not(HelperPartySupport and HelperPartySupport.ownsMovement())and(call(player,'getHealthPercent')or 0)>0
end
local function monster(a)
 if not a or a==player or call(a,'isMonster')~=true or call(a,'isPlayer')==true or call(a,'isRemoved')==true then return false end
 local hp=tonumber(call(a,'getHealthPercent'));local kind=tonumber(call(a,'getType'))
 return hp~=0 and(kind==nil or kind<3)
end
local function invisible(a)
 local outfit=call(a,'getOutfit')or{}
 return call(a,'isInvisible')==true or outfit.type==0 and(tonumber(outfit.typeEx)or 0)==0
end
local offsets={{0,-1},{1,0},{0,1},{-1,0},{1,-1},{1,1},{-1,1},{-1,-1}}
-- Some servers keep an ordinary outfit and canShoot=true while refusing an
-- attack. Prove obstruction from the goto's next square, not those flags alone.
-- Read-only path queries; never choose another waypoint or send a test walk.
local function routeStep(current,own,choices,noTarget)
 if not noTarget or now-observed.since<1200 or #choices==0 or type(findPath)~='function'then observed.route=nil;return end
 if not observed.routeAt or now-observed.routeAt>=500 then
  observed.routeAt=now;observed.route={reason='invalid destination'}
  local x,y,z,precision=tostring(current.value):match('^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*,?%s*(%d*)%s*$')
  x,y,z,precision=tonumber(x),tonumber(y),tonumber(z),tonumber(precision)or 1
  if not x or z~=own.z or x>65535 or y>65535 then return end
  local goal={x=x,y=y,z=z};observed.route.goal=goal
  local color=type(g_map.getMinimapColor)=='function'and g_map.getMinimapColor(goal)or 0
  local stairs=color and color>=210 and color<=213
  if x==own.x and math.abs(y-own.y)<=(stairs and 0 or precision)then observed.route.reason='already arrived';return end
  local limit=tonumber(storage and storage.extras and storage.extras.gotoMaxDistance)or 24
  local distance=math.abs(x-own.x)+math.abs(y-own.y)
  if distance>limit then observed.route.reason='outside goto range';return end
  limit=math.min(limit,math.max(20,distance+10))
  local function search(ignore)
   return pcall(findPath,own,goal,limit,{ignoreFields=true,ignoreNonPathable=true,precision=0,
    ignoreCreatures=ignore,allowUnseen=true,allowOnlyVisibleTiles=false})
  end
  local ok,path=search(false)
  if not ok then observed.route.reason='path query failed';return end
  if not path then ok,path=search(true)end
  if not ok or type(path)~='table'or not offsets[(path[1]or -1)+1]then observed.route.reason='no first route step';return end
  local o=offsets[path[1]+1]
  observed.route.step={x=own.x+o[1],y=own.y+o[2],z=own.z}
  observed.route.reason='first route step';observed.route.steps=#path
 end
 local step=observed.route and observed.route.step
 for _,c in ipairs(choices)do
  -- A real living monster on the first step and passable ground behind it are
  -- required. Unknown geometry, walls, players and a free detour cannot qualify.
  if same(step,c.pos)and call(c.tile,'isWalkable',true)==true then return c end
 end
end
function B.clear()state=nil;observed=nil;attackIntent=nil end
-- Observe TargetBot's existing attack commands. Do not send extra probes. A
-- pending acknowledgement alone proves nothing until the same adjacent actor
-- persists through repeated attempts with no native target for at least 1.2s.
function B.noteAttack(a)
 local own=call(player,'getPosition');local pos=call(a,'getPosition');local current=row()
 if not enabled()or not current or current.action~='goto'or not monster(a)or distance(own,pos)~=1 or
  not g_game or type(g_game.getAttackingCreature)~='function'or g_game.getAttackingCreature()then attackIntent=nil;return end
 local id=call(a,'getId');local s=attackIntent
 if not s or s.id~=id or not same(s.origin,own)or not same(s.pos,pos)or s.row~=current or s.value~=current.value or now<s.since or now-s.lastAt>1500 then
  s={id=id,origin=own,pos=pos,row=current,value=current.value,since=now,attempts=0};attackIntent=s
 end
 if not s.sampleAt or now-s.sampleAt>=300 then s.attempts=s.attempts+1;s.sampleAt=now end
 s.lastAt=now
end
function B.note(tile,expected)
 if not enabled()then B.clear();return end
 local current=row();local own=call(player,'getPosition')
 if not current or current.action~='goto'or not own then return end
 for _,a in ipairs(call(tile,'getCreatures')or{})do
  local pos=call(a,'getPosition')
  if monster(a)and(not expected or call(a,'getId')==expected)and distance(own,pos)<=3 and not same(own,pos)then
   local id=call(a,'getId')
   if not state or state.id~=id or not same(state.origin,own)or not same(state.pos,pos)or state.row~=current or state.value~=current.value or now<state.since then
    state={id=id,origin={x=own.x,y=own.y,z=own.z},pos={x=pos.x,y=pos.y,z=pos.z},row=current,value=current.value,since=now}
   end
   state.lastAt=now;return
  end
 end
end
-- A lure can hold CaveBot before goto attempts a step. Inspect actual adjacent
-- native creatures too, without needing a selected target or a rejected walk.
function B.observe(noTarget)
 if not enabled()then B.clear();return end
 local current,own=row(),call(player,'getPosition')
 if not current or current.action~='goto'or not own then B.clear();return end
 if not observed or not same(observed.origin,own)or observed.row~=current or observed.value~=current.value or now<observed.since then
  observed={origin={x=own.x,y=own.y,z=own.z},row=current,value=current.value,since=now}
 end
 if now-observed.since<300 then return end -- Ordinary walking does not scan eight tiles per step.
 if observed.scannedAt and now>=observed.scannedAt and now-observed.scannedAt<100 then return end
 if noTarget==nil then noTarget=g_game and type(g_game.getAttackingCreature)=='function'and g_game.getAttackingCreature()==nil end
 observed.noTarget=noTarget==true
 observed.scannedAt=now;observed.near=0;observed.monsters={};observed.tiles={}
 local choices,boxed={},true
 for dx=-1,1 do for dy=-1,1 do if dx~=0 or dy~=0 then
  local pos={x=own.x+dx,y=own.y+dy,z=own.z};local tile=g_map.getTile(pos)
  local walkable=call(tile,'isWalkable',false)
  if not tile or walkable==nil then boxed=false end -- Missing map data is not a wall.
  local occupied=false
  for _,a in ipairs(call(tile,'getCreatures')or{})do
   if a~=player then occupied=true end
   if monster(a)and same(call(a,'getPosition'),pos)then
    local hidden=invisible(a);local shoot=call(a,'canShoot')
    observed.near=observed.near+1
    observed.monsters[#observed.monsters+1]={id=call(a,'getId'),name=call(a,'getName'),pos=pos,hp=call(a,'getHealthPercent'),invisible=hidden,canShoot=shoot,outfit=call(a,'getOutfit')}
    if call(tile,'canShoot')==true and(not g_map.isSightClear or g_map.isSightClear(own,pos)~=false)then
     choices[#choices+1]={actor=a,tile=tile,pos=pos,id=call(a,'getId'),hidden=hidden,unselectable=shoot==false}
    end
   end
  end
  observed.tiles[#observed.tiles+1]={pos=pos,walkable=walkable,groundPassable=call(tile,'isWalkable',true),occupied=occupied,canShoot=call(tile,'canShoot')}
  if walkable==true and not occupied then boxed=false end
 end end end
 local route=routeStep(current,own,choices,noTarget)
 local pending=attackIntent;local unconfirmed
 if pending and noTarget and pending.row==current and pending.value==current.value and same(pending.origin,own)and
  now>=pending.since and now-pending.since>=1200 and now-pending.lastAt<=1500 and pending.attempts>=2 then
  for _,c in ipairs(choices)do if c.id==pending.id and same(c.pos,pending.pos)and call(c.tile,'isWalkable',true)==true then unconfirmed=c;break end end
 elseif not noTarget then attackIntent=nil end
 local chosen;local preferred=state and state.id
 for _,c in ipairs(choices)do
  if c.hidden or c.unselectable or boxed or c==route or c==unconfirmed then
   if not chosen or c.id==preferred then chosen=c
   elseif chosen.id~=preferred then
    local hidden,previous=c.hidden or c.unselectable,chosen.hidden or chosen.unselectable
    if hidden and not previous or hidden==previous and(tonumber(c.id)or 0)<(tonumber(chosen.id)or 0)then chosen=c end
   end
  end
 end
 if not chosen then observed.candidate=nil;if state and state.observed then state=nil end;return end
 local previous=observed.candidate
 if not previous or previous.id~=chosen.id or not same(previous.pos,chosen.pos)then
  observed.candidate={id=chosen.id,pos=chosen.pos,since=now}
 end
 if now-observed.since<600 or now-observed.candidate.since<300 then return end
 B.note(chosen.tile,chosen.id)
 if state and state.id==chosen.id then
  state.since=math.min(state.since,observed.candidate.since)
  state.observed=true;state.boxed=boxed;state.unselectable=chosen.unselectable;state.invisible=chosen.hidden;state.routeBlocked=chosen==route;state.attackUnconfirmed=chosen==unconfirmed
 end
end
-- One bounded local snapshot per character, at most every five seconds while
-- a nearby-monster obstruction is being investigated. No network traffic.
function B.report(reason,extra)
 if not observed or observed.near==0 or now-observed.since<600 or lastReportAt and now>=lastReportAt and now-lastReportAt<5000 then return end
 if type(configDir)~='string'or not configDir:match('^/bot/[%w_ -]+$')or not json or not json.encode or not g_resources then return end
 lastReportAt=now
 pcall(function()
  local name=tostring(call(player,'getName')or'player'):lower():gsub('[^%w_-]','_')
  local report={at=now,reason=reason,origin=observed.origin,stationaryMs=now-observed.since,monsters=observed.monsters,
   row={action=observed.row.action,value=observed.value},noTarget=observed.noTarget,tiles=observed.tiles,route=observed.route,
   attackIntent=attackIntent and{id=attackIntent.id,since=attackIntent.since,lastAt=attackIntent.lastAt,attempts=attackIntent.attempts},
   blocker=state and{id=state.id,pos=state.pos,boxed=state.boxed,invisible=state.invisible,observed=state.observed,routeBlocked=state.routeBlocked,attackUnconfirmed=state.attackUnconfirmed},extra=extra}
  g_resources.makeDir(configDir..'/_diagnostics')
  g_resources.writeFileContents(configDir..'/_diagnostics/route-blocker-'..name..'.json',json.encode(report))
 end)
end
function B.get()
 if state and state.observed then B.observe()end
 local s=state
 if not s then return end
 if not enabled()or row()~=s.row or s.row.action~='goto'or s.row.value~=s.value or not same(call(player,'getPosition'),s.origin)or
  now<s.since or now-s.lastAt>1500 then B.clear();return end
 if call(player,'isWalking')==true and not s.observed then return end
 local tile=g_map.getTile(s.pos)
 for _,a in ipairs(call(tile,'getCreatures')or{})do
  if monster(a)and call(a,'getId')==s.id and same(call(a,'getPosition'),s.pos)then
   if now-s.since<300 then return end
   -- Native canShoot may reject an invisible creature. Check the square's
   -- geometry separately; a wall never becomes shootable by this exception.
   local sight=not g_map.isSightClear or g_map.isSightClear(s.origin,s.pos)
   if not tile or call(tile,'canShoot')~=true or sight==false then return end
   return{creature=a,id=s.id,pos=s.pos,origin=s.origin,
    invisible=invisible(a),boxed=s.boxed,unselectable=s.unselectable,observed=s.observed,routeBlocked=s.routeBlocked,attackUnconfirmed=s.attackUnconfirmed}
  end
 end
 B.clear()
end
function B.prepare()
 local s=state;if not s then return end
 if not s.preparedAt or now-s.preparedAt>1200 then
  s.preparedAt=now;CaveBot.resetWalking();CaveBot.delay(600)
  if call(player,'isWalking')and g_game.stop then pcall(g_game.stop)end
 end
end
function B.holdRoute()
 local s=state
 if not s or now-s.since>30000 or not(AttackBot and AttackBot.isOn and AttackBot.isOn())or not B.get()then return false end
 -- The route still wants this occupied square while its attack cooldown runs.
 -- Revalidate the real creature on every hold; never renew the overall budget.
 s.lastAt=now;CaveBot.delay(100);return true
end
function B.routeCheck()
 if B.holdRoute()then heldRow=row();heldValue=heldRow.value;return true,false end
 if heldRow then
  local current=row();local reset=current==heldRow and current.value==heldValue
  heldRow=nil;heldValue=nil
  if reset and CaveBot.wakeRoute then CaveBot.wakeRoute()end
  return false,reset
 end
 return false,false
end
return B
