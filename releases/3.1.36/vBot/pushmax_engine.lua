-- Event-driven Push Max. Native requests are never treated as acknowledgements.
-- All deadlines use the injected executor clock; one dependent action is in flight.
RinoPushMaxEngine = {}
local offsets={{0,-1},{1,0},{0,1},{-1,0},{1,-1},{1,1},{-1,1},{-1,-1}}
-- os.clock may be missing in some clients: without it the planning slice just uses its 64-node cap.
local cpu=type(os)=='table' and type(os.clock)=='function' and os.clock or function() return 0 end
local function copy(p) return p and {x=p.x,y=p.y,z=p.z} end
local function same(a,b) return a and b and a.x==b.x and a.y==b.y and a.z==b.z end
local function key(p) return p.x..':'..p.y..':'..p.z end
local function distance(a,b)
  if not a or not b or a.z~=b.z then return 999 end
  return math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))
end
local function adjacent(p,i)
  return {x=p.x+offsets[i][1],y=p.y+offsets[i][2],z=p.z}
end
local function position(p)
  return type(p)=='table' and type(p.x)=='number' and type(p.y)=='number' and type(p.z)=='number'
    and p.x%1==0 and p.y%1==0 and p.z%1==0 and p.x>=0 and p.y>=0 and p.z>=0
    and p.x<=65535 and p.y<=65535 and p.z<=15
end

function RinoPushMaxEngine.new(world,config)
  local e={job=nil,pending=nil,status='Listo',detail='',sequence=0,attempts={},stats={
    jobs=0,pushSent=0,pushObserved=0,walkSent=0,walkObserved=0,
    destroySent=0,destroyObserved=0,disintegrateSent=0,disintegrateObserved=0,fireSent=0,fireObserved=0,
    wallSent=0,wallObserved=0,proactiveRetreats=0,timeouts=0,refusals=0,cancelled=0,finished=0,pushEarlyTimeouts=0,spellRecoveries=0,cancelReasons={}},timings={},pushByDistance={},responseProfiles={},sameRetry={ok=0,fail=0},
    -- Time between two confirmed pushes in a row (nothing else sent in between), after a straight
    -- and after a diagonal push: what a diagonal really costs on this server, for the route.
    pushGap={straight={n=0,sum=0},diagonal={n=0,sum=0}},
    retreatTimings={direct={},retreat={},opportunities=0}}
  local function clock() return world.time() end
  local function state(text,detail)
    detail=tostring(detail or '')
    if e.status~=text or e.detail~=detail then
      e.status,e.detail=text,detail
      if world.state then world.state(text,detail) end
    end
  end
  local function ping() return math.max(0,math.min(1000,world.ping() or 0)) end
  local function retryDelay() return math.max(10,math.min(2000,tonumber(config.pushDelay) or 190)) end
  -- R153: on 8.60 (and older) clients Disintegrate does nothing while a player stands on
  -- the tile, and the target always stands on its own: there Fire Field is used every
  -- time instead. config.fireOnly=true/false forces it either way.
  local function fireOnly()
    if config.fireOnly~=nil then return config.fireOnly==true end
    local v=world.clientVersion and tonumber(world.clientVersion())
    return v~=nil and v>0 and v<=(tonumber(config.fireOnlyMaxVersion)or 860)
  end
  -- Moving targets get immediate attempts on up to three measured steps.
  local RUN_WINDOW=600
  -- A target that walked away from the destination is pushed back from up to
  -- this far (the start still requires 12 SQM).
  local FAR_LIMIT=20
  local function running(job)
    return config.chaseMoving~=false and job~=nil and job.runAt~=nil and clock()-job.runAt<RUN_WINDOW
  end
  local function sign(n) return n>0 and 1 or n<0 and -1 or 0 end
  local function noteRun(job,from,to)
    job.runAt=clock();job.runSteps=(job.runSteps or 0)+1
    if from and to then job.runDir={x=sign(to.x-from.x),y=sign(to.y-from.y)} end
    e.stats.targetSteps=(e.stats.targetSteps or 0)+1
  end
  function e.isRunning() return running(e.job) end
  -- Stairs or out of view (R148): the job keeps its destination, waits up to
  -- PARK_LIMIT ms and resumes by itself when the target is back on the floor.
  -- config.keepDestination=false restores the cancel.
  local PARK_LIMIT=180000
  function e.isParked() return e.job~=nil and e.job.parkedAt~=nil end
  -- The server follows it for us when chase is on our own attack: no round
  -- trip per step, unlike walking one requested step at a time.
  function e.wantsChase()
    local job=e.job
    return running(job) and not job.finalAt and world.chaseReady~=nil and world.chaseReady(job.id)==true
  end
  local function observedTiming(action,elapsed)
    local t=e.timings[action]
    if not t then t={count=0,total=0,min=elapsed,max=elapsed,recent={}};e.timings[action]=t end
    t.count=t.count+1;t.total=t.total+elapsed;t.min=math.min(t.min,elapsed);t.max=math.max(t.max,elapsed)
    t.recent[#t.recent+1]=elapsed
    if #t.recent>8 then table.remove(t.recent,1) end
  end
  local function acknowledgementWindow(action)
    local base=action=='push' and math.max(1200,ping()*3+300)
      or action=='walk' and math.max(500,ping()*3+250) or math.max(350,ping()*3+200)
    -- A fast sample is not proof of the server's minimum push delay. Only
    -- enlarge the safe deadline after consistently observed slow responses.
    local t=e.timings[action]
    if t and #t.recent>=3 then
      local peak=0;for _,ms in ipairs(t.recent)do peak=math.max(peak,ms)end
      base=math.max(base,math.min(5000,peak*1.5+ping()*2))
    end
    return base
  end
  local function responseProfile(from,extra)
    local sqm=math.min(12,math.max(0,distance(world.player(),from)))
    local anti=e.job and e.job.anti[key(from)]
    local cleanup=extra and(extra.fireSourceField or extra.afterRune)or anti and anti.probe and not anti.blocked
    return sqm..(cleanup and ':cleanup'or ':clear')
  end
  local function pushWindow(from,extra)
    local base=acknowledgementWindow('push')
    if not config.adaptivePushAck then return base end
    local id=responseProfile(from,extra);local profile=e.responseProfiles[id];local n=clock();local latency=ping()
    if not profile or #profile.samples<6 or n<(profile.suspendedUntil or 0)then return base,id,false end
    local peak=0
    for _,sample in ipairs(profile.samples)do
      if n<sample.at or n-sample.at>120000 or math.abs(latency-sample.ping)>math.max(20,sample.ping*0.25)then return base,id,false end
      peak=math.max(peak,sample.ms)
    end
    -- This is a bounded response deadline, not a server cooldown estimate.
    -- Keep jitter/ping headroom and never make a slower profile more aggressive.
    local window=math.ceil(math.max(400,latency*4+100,peak+math.max(200,latency*3)))
    return math.min(base,window),id,window<base
  end
  local function rememberResponse(p,elapsed)
    if not config.adaptivePushAck or p.action~='push'or not p.responseProfile or p.responseDirty then return end
    local profile=e.responseProfiles[p.responseProfile]
    if not profile then profile={samples={}};e.responseProfiles[p.responseProfile]=profile end
    profile.samples[#profile.samples+1]={ms=elapsed,ping=p.sentPing,at=clock()}
    if #profile.samples>8 then table.remove(profile.samples,1)end
  end
  local function tile(p) return world.tile(p,e.job and e.job.id) end
  -- Route cost of a diagonal push, straight = 1000. On TFS a creature stays unmovable longer after
  -- a diagonal step (user's log: 384 ms/SQM with diagonals, ~230 straight), so two straight pushes
  -- can be faster than one diagonal. Learned from the gap between two confirmed pushes in a row
  -- (3+ samples of each kind); until then the value learned in an earlier session
  -- (config.learnedDiagonalCost, saved by pushmax.lua) or the old 1010, so that diagonals still
  -- happen and get measured. config.diagonalCost fixes it.
  local function learnedDiagonal()
    local s,d=e.pushGap.straight,e.pushGap.diagonal
    if s.n>=3 and d.n>=3 and s.sum>0 then
      return math.floor(math.max(1000,math.min(3000,1000*(d.sum/d.n)/(s.sum/s.n))))
    end
  end
  local function diagonalCost()
    local fixed=tonumber(config.diagonalCost)
    if fixed then return math.max(1000,fixed) end
    return learnedDiagonal() or math.max(1000,math.min(3000,tonumber(config.learnedDiagonalCost) or 1010))
  end
  e.diagonalCost=diagonalCost
  local function available(t)
    return t and t.safe and not t.hard and not t.other and (t.walkable or t.field or (t.trash or 0)>0)
  end
  -- R158: a destination blocked only for now: someone standing on it (a teammate, any
  -- creature) or a magic wall / wild growth. Fixed walls and terrain never clear.
  -- config.waitBlockedDest=false restores "Destino bloqueado".
  local function occupied(t)
    return config.waitBlockedDest~=false and t~=nil and t.safe==true and(t.wall==true or t.other==true and not t.hard)
  end
  local function destinationOk(t)
    return available(t) or occupied(t) or(t and t.safe and t.wall and not t.other)
  end
  -- R158: where the server's own walk leaves you before a push from distance (TFS: shortest
  -- path, straight steps first): the square next to the target on your side of it.
  local function landing(own,target)
    if not own or not target or distance(own,target)<=1 then return copy(own) end
    return {x=target.x+math.max(-1,math.min(1,own.x-target.x)),y=target.y+math.max(-1,math.min(1,own.y-target.y)),z=target.z}
  end
  -- Coins/items on a walkable landing square do not by themselves require
  -- a rune. Reserve the anti-push opening for the creature's current square.
  local function destinationNeedsDisintegrate(t)
    return t and (t.trash or 0)>0 and not(config.sourceAntipushPriority and t.walkable)
  end
  -- One line per job: ms per SQM is the number that says how fast a push really was.
  local function summarize(reason)
    local job=e.job
    if not job or not world.summary or (job.pushSent or 0)==0 then return end
    local elapsed=math.max(0,clock()-job.started)
    pcall(world.summary,{reason=reason,elapsed=elapsed,pushed=job.pushed or 0,sent=job.pushSent or 0,
      timeouts=job.pushTimeouts or 0,rejected=job.pushRejected or 0,
      meanAck=(job.pushed or 0)>0 and math.floor((job.ackMs or 0)/job.pushed) or nil,
      msPerSqm=(job.pushed or 0)>0 and job.lastObservedAt and math.floor(math.max(0,job.lastObservedAt-job.started)/job.pushed) or nil,ping=ping(),
      planMs=job.planMs or 0,planTicks=job.planTicks or 0,retreats=job.proactiveRetreats or 0,adaptiveRange=job.adaptiveRange,sameRetries=job.sameRetries or 0,
      walks=job.walkSent or 0,stepWaits=job.stepWaits or 0,noSpot=job.noSpot or 0,
      firstPushMs=job.firstPushAt and math.max(0,job.firstPushAt-job.started) or nil,
      firstConfirmedMs=job.firstConfirmedAt and math.max(0,job.firstConfirmedAt-(job.inputAt or job.started)) or nil,
      firstWalkMs=job.firstWalkAt and math.max(0,job.firstWalkAt-job.started) or nil,
      runSteps=job.runSteps or 0,runPushes=job.runPushes or 0,runWaits=job.runWaits or 0,
      runRefusals=job.runRefusals or 0,chaseTicks=job.chaseTicks or 0,resumes=job.resumes or 0,
      diagonalCost=diagonalCost(),diagonalLearned=learnedDiagonal(),quietTrash=job.quietTrash or 0,
      sideSent=job.sideSent or 0,sideOk=job.sideObserved or 0,diagonalWaits=job.diagonalWaits or 0,carried=job.carried or 0,fireOnly=job.fireOnly or 0,
      attackKept=job.attackKept or 0,armed=job.armed==true,selfMax=job.selfMax or 0,cornerSteps=job.cornerSteps or 0,
      sideSteps=job.sideSteps or 0,landingFallbacks=job.landingFallbacks or 0,destWaits=job.destWaits or 0,
      destWaitMs=(job.destWaitMs or 0)+(job.destBlockedAt and math.max(0,clock()-job.destBlockedAt) or 0),
      freedToSend=job.freedToSend,readySteps=job.readySteps or 0,preparedSteps=job.preparedSteps or 0})
  end
  local function finish(reason)
    summarize(reason)
    e.job=nil;e.pending=nil;e.side=nil;e.stats.finished=e.stats.finished+1
    state(reason)
  end
  local function result(p,text)
    p.record.result=text;p.record.observedAt=clock()
    if world.report then pcall(world.report,p,text)end
    e.pending=nil
  end
  local function park(job,why)
    if not job.parkedAt then
      job.parkedAt=clock();job.route=nil;job.search=nil;job.runAt=nil
      job.prepared=nil;job.retreatTiming=nil
      if e.pending then result(e.pending,'parked: '..tostring(why))end
      e.side=nil
      e.stats.parked=(e.stats.parked or 0)+1
    end
    if clock()-job.parkedAt>PARK_LIMIT then e.cancel('Objetivo no volvio');return end
    state('Destino guardado',why=='own-floor' and 'Vuelve al piso del destino' or 'Esperando que vuelva')
  end
  local function unpark(job,target)
    -- Time away does not count toward the job's 60 s / 3 min limits.
    local away=math.max(0,clock()-job.parkedAt)
    job.parkedAt=nil;job.started=job.started+away
    if job.firstConfirmedAt and not job.inputAt then job.firstConfirmedAt=job.firstConfirmedAt+away end
    if job.lastObservedAt then job.lastObservedAt=job.lastObservedAt+away end
    job.seen=copy(target);job.last=copy(target);job.readyAt=0;job.failures=0
    job.closingAt=nil;job.wallCandidates=nil;job.route=nil;job.search=nil
    job.selfDx,job.selfDy,job.lastPush=0,0,nil -- its own steps count again from here (R156)
    job.runAt=clock();job.runDir=nil -- returning into view is not a measured step
    job.resumedAt=clock();job.resumes=(job.resumes or 0)+1
    e.stats.resumed=(e.stats.resumed or 0)+1
    state('Objetivo de vuelta','Reanudando el push')
  end
  -- Pressing the key again while the target is away moves the kept destination.
  function e.moveDestination(dest)
    local job=e.job
    if not job or not job.parkedAt or not position(dest) or dest.z~=job.floor then return false end
    local t=world.tile(dest,job.id)
    if not destinationOk(t)then return false end
    job.dest=copy(dest);job.route=nil;job.search=nil;job.closingAt=nil;job.wallCandidates=nil
    state('Destino guardado','Nuevo destino marcado');return true
  end
  -- R154: something other than the target was attacked (isPlayer: another player). While
  -- the target is away (stairs) TargetBot or AttackBot may attack a monster or the next enemy,
  -- and the server drops our attack when it leaves: the kept destination survives that. Once
  -- it is back, another player attacked ends the job (tick checks it on the way back); a
  -- monster never does. config.keepDestination=false restores the cancel. True = kept.
  function e.attackChanged(isPlayer)
    local job=e.job
    if not job then return false end
    if config.keepDestination~=false then
      local target,own=world.target(job.id),world.player()
      local away=job.parkedAt~=nil or not target or not own or target.z~=job.floor or own.z~=job.floor
      if away or((job.resumes or 0)>0 and not isPlayer)then
        job.attackKept=(job.attackKept or 0)+1;e.stats.attackKept=(e.stats.attackKept or 0)+1
        return true
      end
    end
    e.cancel('Cambio de objetivo');return false
  end
  function e.cancel(reason)
    if e.job then
      summarize(reason or 'Cancelado')
      e.stats.cancelled=e.stats.cancelled+1
      reason=reason or 'Cancelado'
      e.stats.cancelReasons[reason]=(e.stats.cancelReasons[reason] or 0)+1
      if e.pending then result(e.pending,'cancelled: '..reason) end
    end
    e.job=nil;e.pending=nil;e.side=nil;state(reason or 'Cancelado')
  end
  function e.start(id,destination,inputAt)
    local target=world.target(id)
    local own=world.player()
    -- Repeating the key for the same goal must not discard an outstanding move
    -- or restart the lifetime. A genuinely different goal still replaces it.
    if e.job and e.job.id==id and position(destination) and same(e.job.dest,destination)
      and target and own and target.z==e.job.floor and own.z==e.job.floor then return true end
    -- R153: a push or step already sent still lands on the server after a new key
    -- press. The new job waits for it instead of planning from stale tiles (that made
    -- it step back, then walk 2 SQM back to a target the old push had just moved).
    local carry=e.pending
    if not(carry and e.job and e.job.id==id and config.keepInflight~=false
      and(carry.action=='push' or carry.action=='walk')and clock()<carry.deadline)then carry=nil end
    if carry then e.pending=nil end
    e.cancel('Nuevo destino')
    local function refuse(text,detail)
      if carry then e.pending=carry;result(carry,'cancelled: Nuevo destino')end
      state(text,detail);return false
    end
    if not target or not own or not position(destination) or distance(target,destination)>12
      or target.z~=destination.z or target.z~=own.z then
      return refuse('Destino no valido','Mismo piso, hasta 12 SQM')
    end
    local targetTile=tile(destination)
    if not destinationOk(targetTile) then
      return refuse('Destino bloqueado')
    end
    e.sequence=e.sequence+1;e.stats.jobs=e.stats.jobs+1
    e.job={number=e.sequence,id=id,dest=copy(destination),floor=own.z,started=clock(),
      inputAt=type(inputAt)=='number' and inputAt or nil,
      pushed=0,failures=0,retries={},banned={},avoidedEdges={},anti={},spellRecoveries={},preTried={},readyAt=0,last=copy(target),seen=copy(target)}
    if carry then
      e.pending=carry;carry.record.carried=true;e.job.carried=1
      e.stats.carried=(e.stats.carried or 0)+1
      state('Esperando lo ya enviado',carry.action..' anterior');return true
    end
    state('Calculando ruta');return true
  end
  -- R155: a destination chosen while the target is away (upstairs, downstairs, out of view).
  -- The job starts parked and the push begins as soon as the target is back on this floor.
  function e.arm(id,destination)
    local own=world.player()
    local job=e.job
    if job and job.id==id and job.parkedAt and position(destination) and destination.z==job.floor then
      return e.moveDestination(destination)
    end
    if not own or not position(destination) or destination.z~=own.z or distance(own,destination)>12 then
      state('Destino no valido','En tu piso, hasta 12 SQM');return false
    end
    local targetTile=tile(destination)
    if not destinationOk(targetTile) then
      state('Destino bloqueado');return false
    end
    e.cancel('Nuevo destino')
    e.sequence=e.sequence+1;e.stats.jobs=e.stats.jobs+1;e.stats.armed=(e.stats.armed or 0)+1
    e.job={number=e.sequence,id=id,dest=copy(destination),floor=own.z,started=clock(),parkedAt=clock(),armed=true,
      pushed=0,failures=0,retries={},banned={},avoidedEdges={},anti={},spellRecoveries={},preTried={},readyAt=0}
    state('Destino guardado','Empieza cuando vuelva');return true
  end
  function e.changed(p,kind)
    if e.pending and e.pending.action=='fire' and kind=='fire' and same(p,e.pending.to) then
      e.pending.fireEvent=true
    end
    -- R160: a creature step (kind 'creature') does not end the wall wait: in the user's log any
    -- monster or player stepping on the floor restarted the route search every tick. The 200 ms
    -- retry and the target's own steps still plan again; an item (the wall itself) at once.
    if e.job and e.job.waitingWall and kind~='creature' then
      e.job.readyAt=0;e.job.search=nil;e.job.waitingWall=nil
    end
    if e.job then e.job.wallCandidates=nil end
  end
  function e.refused(action,reason)
    local p=e.pending
    -- Text messages have no request ID. Accept only a narrowly correlated
    -- hint, preserve a grace period, and always observe the map before retrying.
    if not e.job or not p or p.action~=action or p.refusal or world.manual() or world.urgent() then return false end
    local age=clock()-p.at
    if age<0 or age>math.max(250,math.min(600,ping()*3)) then return false end
    p.refusal=tostring(reason or 'Solicitud rechazada'):sub(1,120)
    p.deadline=math.min(p.deadline,clock()+math.max(100,ping()*2))
    return true
  end
  -- The server answered "exhausted" to our rune (R149): not a failure of the push,
  -- no ban for the tile. The rune clock already moved, so it simply goes again.
  function e.retryRune(sentAt,reason)
    local s=e.side
    if s and s.at==sentAt then
      e.side=nil
      if e.job then e.job.preTried[key(s.to)]=nil end
      return true
    end
    local p=e.pending
    if not e.job or not p or p.at~=sentAt or p.action=='push'or p.action=='walk'then return false end
    if p.action=='fire'then
      local anti=e.job.anti[key(p.to)]
      if anti then
        anti.fireTried=nil;anti.probe=false
        if anti.fire==nil and not anti.blocked then e.job.anti[key(p.to)]=nil end
      end
    end
    result(p,'exhausted: '..tostring(reason or ''):sub(1,80))
    e.stats.runeExhausted=(e.stats.runeExhausted or 0)+1
    e.job.readyAt=0
    return true
  end
  local function spellRecoveryKey(p)
    return key(p.from)..'>'..key(p.to)..(p.extra and p.extra.distancePush and ':approach' or ':adjacent')
  end
  function e.spellObserved()
    local job,p=e.job,e.pending
    if not config.recoverAfterSpell or not job or not p or p.action~='push' or p.spellRecoveryAt then return false end
    local edge=spellRecoveryKey(p)
    if job.spellRecoveries[edge] then return false end
    local delay=math.max(100,math.min(300,ping()+50))
    if clock()+delay>=p.deadline then return false end
    -- Own speech can interrupt the server's queued move while approaching.
    -- Keep the old request during a short acknowledgement grace; never turn
    -- speech itself into proof that a push succeeded or definitely failed.
    p.spellRecoveryAt=clock()+delay;p.record.spellRecoveryWaitMs=delay
    return true,delay
  end
  -- Another module's item (AttackBot SD, an urgent potion, your hotkey) while our push
  -- waits in the server's queue: on TFS-based servers it cancels that push. Same short
  -- grace as after a spell; then, if the target has not moved, the push goes again.
  -- Not a failure. At most twice per edge and job.
  function e.itemObserved()
    local job,p=e.job,e.pending
    if not config.recoverAfterSpell or not job or not p or p.action~='push' or p.spellRecoveryAt then return false end
    local edge=spellRecoveryKey(p)
    job.itemRecoveries=job.itemRecoveries or {}
    if (job.itemRecoveries[edge] or 0)>=2 then return false end
    local delay=math.max(100,math.min(300,ping()+50))
    if clock()+delay>=p.deadline then return false end
    p.spellRecoveryAt=clock()+delay;p.itemRecovery=true;p.record.itemRecoveryWaitMs=delay
    return true,delay
  end
  local function record(action,from,to)
    local r={job=e.job.number,target=e.job.id,action=action,from=copy(from),to=copy(to),sentAt=clock(),result='pending'}
    e.attempts[#e.attempts+1]=r
    if #e.attempts>24 then table.remove(e.attempts,1) end
    return r
  end
  local function blockedAnti(p)
    if (config.distanceCleanup or fireOnly()) and p.action=='fire' then
      local anti=e.job.anti[key(p.to)]
      if anti then anti.probe=false;anti.blocked=true end
    end
    if p.action~='push'then return end
    for _,pos in ipairs({p.from,p.to})do
      local anti=e.job.anti[key(pos)]
      if anti then anti.blocked=true end
    end
  end
  local function requestRetreat(p)
    -- Never step away from a target that is walking away.
    if running(e.job) then return end
    if config.retreatOnSlow and p.action=='push' and distance(p.own,p.from)==1
      and e.job.retreatFor~=key(p.from) then e.job.retreatWanted=copy(p.from) end
  end
  -- Learned per session: true when pushes taken right next to the target have been clearly
  -- slower than pushes from 2 SQM (2+ confirmed samples each). Servers where this is not
  -- the case never trigger the proactive retreat.
  local function adjacentIsSlower()
    local near,far=e.pushByDistance[1],e.pushByDistance[2]
    -- No data yet (a fresh session): assume adjacent pushes are slow, as they have been on this
    -- server, so the first job already retreats. Real samples of both distances override it.
    if not near or not far or (near.observed or 0)<2 or (far.observed or 0)<2 then return config.adjacentSlowPrior~=false end
    local nearMean,farMean=near.total/near.observed,far.total/far.observed
    return nearMean>=farMean*1.4+60,math.floor(nearMean),math.floor(farMean)
  end
  -- Median of the last samples of one distance bucket: robust against a single lag spike.
  local function bucketMedian(sqm)
    local b=e.pushByDistance[sqm]
    if not b or #b.recent<3 then return nil end
    local copyOf={};for i,v in ipairs(b.recent)do copyOf[i]=v end
    table.sort(copyOf)
    return copyOf[math.ceil(#copyOf/2)]
  end
  -- Compare confirmed pushes end to end, including the outbound walk for a retreat.
  -- Expire samples so a change of ping or character speed can be learned again.
  local function retreatMedian(mode)
    local values={}
    local n,currentPing=clock(),ping()
    for _,sample in ipairs(e.retreatTimings[mode])do
      if sample.at<=n and n-sample.at<=120000 and math.abs(currentPing-sample.ping)<=math.max(20,sample.ping*0.25)then
        values[#values+1]=sample.ms
      end
    end
    table.sort(values)
    return values[math.ceil(#values/2)]
  end
  local function chooseRetreat()
    local timings=e.retreatTimings
    timings.opportunities=timings.opportunities+1
    local direct=retreatMedian('direct')
    local step=tonumber(world.ownStep and world.ownStep()) or e.stepMs or tonumber(config.stepCostMs) or 200
    local retreat=retreatMedian('retreat') or 2*step+ping()/2
    if not direct then
      -- Kratos starts with its known tactic. Take an occasional direct measurement
      -- so a faster adjacent move can be discovered before the session ends.
      local probe=timings.opportunities%8==2
      return not probe,probe and 'Midiendo empuje pegado' or 'Pegado: esperando una muestra directa'
    end
    local wait=world.moving and world.moving()
      and (tonumber(world.ownWait and world.ownWait()) or step) or 0
    retreat=math.floor(retreat+math.max(0,wait))
    return direct>retreat+30,'Pegado '..direct..' ms / retroceso y push '..retreat..' ms'
  end
  local function recordRetreatTiming(p)
    local sample=p.extra.retreatTiming
    if not sample or p.timingDirty or p.record.carried or p.record.recoveredAfterSpell or p.sameRetry then return end
    local history=e.retreatTimings[sample.mode]
    history[#history+1]={ms=math.max(0,clock()-sample.at),at=clock(),ping=sample.ping}
    if #history>8 then table.remove(history,1)end
  end
  -- Farthest distance worth pushing from. Starts at the configured range and shrinks when
  -- this session's confirmed pushes from a distance were clearly slower than from 2 SQM.
  local function adaptiveRange(maxRange)
    if config.adaptiveRange==false or maxRange<=2 then return maxRange end
    local ref=bucketMedian(2)
    if not ref then return maxRange end
    -- Walking closer by one SQM costs a whole step (~200 ms measured here), so a distance is only
    -- given up when its push is slower than the next-closer one by at least that much.
    local step=e.stepMs or tonumber(config.stepCostMs) or 200
    local cap,why=maxRange,nil
    for d=3,maxRange do
      local m=bucketMedian(d)
      if m then
        local lower=bucketMedian(d-1) or ref+(m-ref)*(d-3)/(d-2)
        if m-lower>=step and d-1<cap then
          cap=d-1;why='a '..d..' SQM '..m..' ms vs '..math.floor(lower)..' ms a '..(d-1)..' SQM (paso ~'..math.floor(step)..' ms)'
        end
      end
    end
    return cap,why
  end
  local function distanceBucket(p)
    if p.action~='push'then return nil end
    local sqm=math.min(12,math.max(0,distance(p.own,p.from)))
    local bucket=e.pushByDistance[sqm]
    if not bucket then
      bucket={sent=0,observed=0,rejected=0,unconfirmed=0,total=0,recent={}}
      e.pushByDistance[sqm]=bucket
    end
    return bucket
  end
  -- Server action slot. On TFS-based servers every rune or other use-with holds the
  -- player's next action for timeBetweenExActions (1000 ms by default): a request that
  -- arrives sooner is queued, and the next request replaces it (a queued push is lost to
  -- a rune; a queued rune is lost to a push). config.actionHoldMs adjusts it per profile.
  local ACTION_HOLD=math.max(0,math.min(2000,tonumber(config.actionHoldMs)or 1000))
  local function slotFreeAt()
    if e.lastRuneAt and e.lastRuneAt>clock()then e.lastRuneAt=nil end
    local free=e.lastRuneAt and e.lastRuneAt+ACTION_HOLD or 0
    -- AttackBot, Hold MW, potions or your hotkeys, as the client saw them go out.
    local other=world.slotFreeAt and tonumber(world.slotFreeAt())
    if other and other>free and other-clock()<=ACTION_HOLD then free=other end
    return free
  end
  local function send(action,from,to,extra)
    if action=='walk' and e.job.finalAt then return false end
    if world.actionReady then
      local ready,reason=world.actionReady(action)
      if not ready then state(reason or 'Espacio tras objeto');return false end
    end
    if action=='fire' and e.job then
      -- Antipush arms race cap (Codex review): a confirmed Fire Field resets job.failures, so the
      -- 8-attempt limit never ended a fire -> refused push -> fire loop. Count per target square.
      local k=key(to);e.job.fireAttempts=e.job.fireAttempts or {}
      local limit=math.max(1,tonumber(config.fireAttemptsPerTile) or 4)
      if (e.job.fireAttempts[k] or 0)>=limit then
        e.cancel('Antipush: '..limit..' Fire Field sin poder empujar');return false
      end
      e.job.fireAttempts[k]=(e.job.fireAttempts[k] or 0)+1
    end
    -- A rune or an approach step between two pushes: that gap says nothing about the diagonal.
    -- The straight step taken WHILE waiting out a diagonal (corner) is part of that wait.
    if action~='push' and not(action=='walk' and extra and extra.corner and e.job and e.job.diagonalAt)
      and e.job and e.job.pushChain then
      e.job.pushChain.clean=false
    end
    if action=='push' and e.job then
      -- A push really goes out from a square where a Fire Field was tried: the next Fire Field
      -- may follow it. Marked here, not when it was planned (a busy destination or a step first
      -- would otherwise let a second Fire Field go without any push in between).
      local anti=e.job.anti[key(from)]
      if anti and anti.fireTried then anti.pushTried=true end
    end
    local n=clock()
    local timeout,profile,adaptive
    -- The server is still holding a rune of ours or another module's item: this request
    -- waits for it there. Give it that long to show up before calling it lost; asking
    -- again would restart the server's queue.
    local held=action~='walk'and math.min(ACTION_HOLD,slotFreeAt()-n)or 0
    if action=='push'and held>0 then extra.afterRune=true end
    if config.adaptiveRetreat then
      local retreat=e.job.retreatTiming
      e.job.retreatTiming=nil
      if action=='walk' and extra.retreat and extra.measureRetreat then
        extra.retreatTiming={mode='retreat',at=n,ping=ping()}
      elseif action=='push' and not extra.running and not extra.afterRune and not extra.fireSourceField
        and not e.side and not e.job.destBlockedAt then
        local own=world.player()
        if retreat and same(retreat.from,from) and same(retreat.dest,to) and same(retreat.own,own)
          and n-retreat.at<=1000 and math.abs(ping()-retreat.ping)<=math.max(20,retreat.ping*0.25)
          and not(world.responseBusy and world.responseBusy(retreat.at))then
          extra.retreatTiming=retreat
        elseif distance(own,from)==1 then
          extra.retreatTiming={mode='direct',at=n,ping=ping()}
        end
      end
    end
    if action=='push'then timeout,profile,adaptive=pushWindow(from,extra)else timeout=acknowledgementWindow(action)end
    if held>0 then timeout=timeout+held;adaptive=false end
    if action~='push'and action~='walk'then e.lastRuneAt=n end
    local pending={action=action,from=copy(from),to=copy(to),own=copy(world.player()),at=n,deadline=n+timeout,
      extra=extra,record=record(action,from,to),responseProfile=profile,adaptiveResponse=adaptive,sentPing=ping()}
    local recovery=e.job.spellRecoveryFor
    if action=='push' and recovery then
      if same(from,recovery.from) and same(to,recovery.to) then
        -- A late answer may belong to the preceding request. It is a real
        -- map acknowledgement, but not a clean latency-training sample.
        pending.responseDirty=true;pending.record.recoveredAfterSpell=true
      end
      e.job.spellRecoveryFor=nil
    end
    if action=='push'and config.adaptivePushAck then
      pending.record.responseWindowMs=timeout;pending.record.adaptiveResponse=adaptive==true
    end
    if action=='push' and e.job.sameRetry and e.job.sameRetry[key(from)..'>'..key(to)]=='queued' then
      pending.sameRetry=true;e.job.sameRetry[key(from)..'>'..key(to)]='sent'
    end
    local bucket=distanceBucket(pending)
    if bucket then
      bucket.sent=bucket.sent+1;pending.bestDistance=distance(pending.own,pending.from)
      pending.record.playerDistance=pending.bestDistance
    end
    if action=='push' then e.job.lastPush=pending end
    e.pending=pending -- register before calling native code (it may emit events synchronously)
    e.stats[action..'Sent']=e.stats[action..'Sent']+1
    if action=='push' then
      if not e.job.firstPushAt and (e.job.walkSent or 0)>=1 and e.job.firstWalkAt and (e.job.proactiveRetreats or 0)==0 then
        local cost=math.max(80,math.min(400,(clock()-e.job.firstWalkAt)/e.job.walkSent))
        e.stepMs=e.stepMs and (e.stepMs+cost)/2 or cost
      end
      e.job.pushSent=(e.job.pushSent or 0)+1;e.job.firstPushAt=e.job.firstPushAt or clock()
    end
    if action=='walk' then e.job.walkSent=(e.job.walkSent or 0)+1;e.job.firstWalkAt=e.job.firstWalkAt or clock();e.lastWalkAt=clock() end
    if action=='wall' then e.job.wallAttempts=(e.job.wallAttempts or 0)+1 end
    if world.report then pcall(world.report,pending,'requested')end
    local ok,sent,reason,kind=pcall(world.send,action,to,e.job.id,extra)
    if not ok or sent==false then
      if e.pending==pending then
        if e.job.lastPush==pending then e.job.lastPush=nil end
        if not ok then pending.record.error=tostring(sent):sub(1,180)end
        if ok and reason then pending.record.reason=tostring(reason):sub(1,160)end
        -- R157: the optional step out of the corner costs nothing when it cannot be taken.
        if action=='walk'and extra and extra.corner then
          result(pending,'corner step skipped');e.job.readyAt=0;return false
        end
        if bucket then bucket.rejected=bucket.rejected+1 end
        if action=='push' then e.job.pushRejected=(e.job.pushRejected or 0)+1 end
        -- 'actor': refused locally before sending because another creature stands on the
        -- square. Stepping closer/farther cannot change that: no distance fallback, no retreat.
        local actorBlock=ok and action=='push' and kind=='actor'
        if action=='push'and extra and extra.distancePush and not actorBlock then e.job.distanceFallback=copy(from)end
        if action=='walk'and ok and kind=='busy'then
          result(pending,'deferred: walk in progress')
          e.job.readyAt=n+math.max(50,math.min(150,ping()))
          state('Esperando mi paso',pending.record.reason);return false
        end
        result(pending,ok and 'request rejected' or 'request error')
        blockedAnti(pending)
        if not actorBlock then requestRetreat(pending) end
        local delay=retryDelay()
        if action=='walk'and world.walkFailed then
          pcall(world.walkFailed,pending.from,pending.to,pending.record.reason or 'request error')
          delay=math.max(delay,math.max(100,math.min(250,ping()*2)))
        end
        e.job.readyAt=n+delay;e.job.failures=e.job.failures+1
        if actorBlock then
          -- Wait for the creature to move on instead of burning the 8 attempts in ~1.5 s:
          -- re-plan with live tiles every 250 ms and give up only after 4 s of it.
          e.job.failures=e.job.failures-1
          e.job.actorSince=e.job.actorSince or n
          e.job.actorRejects=(e.job.actorRejects or 0)+1
          e.job.readyAt=n+math.max(delay,250)
          e.job.route=nil;e.job.search=nil
          if n-e.job.actorSince>4000 then e.job.failures=8 end
        end
        state(actorBlock and 'Esperando que se libere el paso' or 'No se pudo enviar',action..(pending.record.reason and ' / '..pending.record.reason or ''))
      end
      return false
    end
    return true
  end
  local function runeReady(action,to)
    local ready,reason=world.runeReady(action,to)
    if not ready then state(reason or 'Esperando runa',action);return false end
    return true
  end
  local function clean(action,p,t,ready)
    if action=='fire'and config.allowFire==false then return false end
    if not ready and not runeReady(action,p) then return false end
    local from=world.target(e.job.id)
    if not from then return false end
    if config.sourceAntipushPriority and action=='disintegrate' and not same(p,from)then
      -- A genuinely blocked landing may need preparation, but its rune must
      -- never retain permission from an older cleanup under a replenishing player.
      local anti=e.job.anti[key(from)]
      if anti then anti.probe=false end
    end
    state(action=='fire' and 'Fire Field contra antipush' or action=='destroy' and 'Limpiando field' or 'Limpiando objetos')
    return send(action,from,p,{field=t.field,trash=t.trash or 0})
  end
  local function markDisintegrateProbe(p)
    if not config.pairedCleanup then return end
    e.job.anti[key(p.to)]={probe=true,blocked=false,from=copy(p.from),disintegrate=true}
  end
  local function markFireProbe(p,t)
    local anti=e.job.anti[key(p.to)] or {}
    anti.probe=true;anti.blocked=false;anti.fire=true;anti.fireTried=true
    anti.from=copy(p.from);anti.field=t and t.fire and t.field or nil
    e.job.anti[key(p.to)]=anti
  end
  local function ownFire(target,t)
    local anti=e.job.anti[key(target)]
    return config.distanceCleanup and t and t.fire and anti and anti.fire
      and anti.probe and not anti.blocked and same(anti.from,target) and anti.field==t.field
  end
  local function observe(target,own)
    local p=e.pending
    if not p then return end
    local action=p.action
    local observed=false
    if config.pairedCleanup and(action=='disintegrate'or action=='destroy'or config.distanceCleanup and action=='fire')and not same(target,p.from)then
      result(p,'target moved during cleanup');e.job.route=nil;e.job.search=nil
      e.job.last=copy(target);e.job.readyAt=0;return
    end
    if action=='push' then
      local interrupted=world.manual()or world.urgent()or world.paused and world.paused()
        or world.responseBusy and world.responseBusy(p.at)
      local busy=interrupted or not same(own,p.own)
      local unstable=math.abs(ping()-p.sentPing)>math.max(20,p.sentPing*0.25)
      if interrupted or unstable then p.timingDirty=true end
      if busy or unstable then
        p.responseDirty=true
        if p.adaptiveResponse then
          p.adaptiveResponse=false;p.record.adaptiveRestored=true
          p.deadline=math.max(p.deadline,p.at+acknowledgementWindow('push'))
        end
      end
      if p.extra and p.extra.distancePush and same(target,p.from)then
        local remaining=distance(own,target)
        if remaining<(p.bestDistance or math.huge)then
          p.bestDistance=remaining
          p.deadline=math.max(p.deadline,clock()+acknowledgementWindow('push'))
        end
      end
      if not same(target,p.from) then
        e.job.distanceFallback=nil
        if same(target,p.to) then
          observed=true;e.job.pushed=e.job.pushed+1
          e.job.previous=copy(p.from)
          -- R153: a diagonal step keeps it unmovable three times longer on TFS.
          e.job.diagonalAt=(p.to.x~=p.from.x and p.to.y~=p.from.y)and clock()or nil
          -- A clean pair: this push left the square the previous one put him on, with exactly
          -- one push sent in between (no refusal, timeout or retry) and nothing else sent.
          local chain=e.job.pushChain
          if chain and chain.clean and same(p.from,chain.to)and e.job.pushSent==chain.sent+1 then
            local gap=math.max(0,clock()-chain.at)
            if gap<1500 then
              local b=chain.diagonal and e.pushGap.diagonal or e.pushGap.straight
              b.n=b.n+1;b.sum=b.sum+gap
              if b.n>20 then b.sum=b.sum*20/b.n;b.n=20 end
            end
          end
          e.job.pushChain={at=clock(),diagonal=e.job.diagonalAt~=nil,clean=true,to=copy(p.to),sent=e.job.pushSent or 0}
          e.job.prepared=not p.record.carried and p.prepared or nil
          if e.job.route and same(e.job.route[1],p.to) then table.remove(e.job.route,1) end
          e.job.last=copy(target)
        else
          result(p,'target moved elsewhere');e.job.route=nil;e.job.search=nil
          e.job.wallCandidates=nil;e.job.last=copy(target);e.job.readyAt=0
          state('Objetivo se movio','Recalculando');return
        end
      end
    elseif action=='walk' then
      if same(own,p.to) then observed=true
      elseif not same(own,p.from) then result(p,'player moved elsewhere');return end
    else
      local t=tile(p.to)
      -- Any new field confirms it: on some servers/zones the rune makes a fire with another id
      -- (not 2118-2120), and coins do not burn, so before it was never "observed" and the bot
      -- cast Fire Field again and again without pushing.
      if action=='fire' then observed=t~=nil and (p.fireEvent or t.field~=nil and t.field~=p.extra.field or (t.trash or 0)<p.extra.trash)
      elseif action=='destroy' then observed=t~=nil and not t.field
      elseif action=='disintegrate' then observed=t~=nil and (t.trash or 0)<p.extra.trash
      elseif action=='wall' then observed=t~=nil and t.wall==true end
    end
    if observed then
      if action=='disintegrate'then markDisintegrateProbe(p)end
      if (config.distanceCleanup or fireOnly()) and action=='fire'then markFireProbe(p,tile(p.to))end
      observedTiming(action,math.max(0,clock()-p.at))
      rememberResponse(p,math.max(0,clock()-p.at))
      if action=='push' then
        e.job.ackMs=(e.job.ackMs or 0)+math.max(0,clock()-p.at)
        e.job.lastObservedAt=clock()
        if not p.record.carried then e.job.firstConfirmedAt=e.job.firstConfirmedAt or clock() end
        if not p.refusal then recordRetreatTiming(p) end
      elseif action=='walk' and p.extra.retreatTiming and not p.timingDirty and not p.record.carried
        and same(target,p.extra.targetFrom) and not world.manual() and not world.urgent()
        and not(world.paused and world.paused())then
        local sample=p.extra.retreatTiming
        sample.own=copy(own);sample.from=copy(target);sample.dest=copy(p.extra.targetDest)
        e.job.retreatTiming=sample
      end
      local bucket=distanceBucket(p)
      if bucket then
        local elapsed=math.max(0,clock()-p.at)
        bucket.observed=bucket.observed+1;bucket.total=bucket.total+elapsed
        bucket.min=math.min(bucket.min or elapsed,elapsed);bucket.max=math.max(bucket.max or elapsed,elapsed)
        bucket.recent[#bucket.recent+1]=elapsed
        if #bucket.recent>8 then table.remove(bucket.recent,1)end
      end
      if p.sameRetry then e.sameRetry.ok=e.sameRetry.ok+1 end
      result(p,'observed')
      e.stats[action..'Observed']=e.stats[action..'Observed']+1
      e.job.readyAt=0;e.job.failures=0;e.job.actorSince=nil
      if action~='push' and action~='walk' and world.runeObserved then world.runeObserved(action,p.at) end
      if action=='wall' then
        if same(target,p.from) then finish('Wall confirmada');return end
        e.job.wallCandidates=nil
        state('Objetivo se movio','Buscando nuevo cierre');return
      end
    elseif clock()>=p.deadline then
      local bucket=distanceBucket(p)
      if bucket then bucket.unconfirmed=bucket.unconfirmed+1 end
      if action=='push' then
        if p.refusal then e.job.pushRejected=(e.job.pushRejected or 0)+1
        else e.job.pushTimeouts=(e.job.pushTimeouts or 0)+1 end
      end
      if p.adaptiveResponse and p.responseProfile then
        local profile=e.responseProfiles[p.responseProfile]
        if profile then profile.samples={};profile.suspendedUntil=clock()+30000 end
        p.record.adaptiveFallback=true;e.stats.pushEarlyTimeouts=e.stats.pushEarlyTimeouts+1
      end
      if p.sameRetry then e.sameRetry.fail=e.sameRetry.fail+1 end
      if action=='push'and p.extra and p.extra.distancePush then
        -- A refusal from a distance may be momentary (target stepping, own spell). Try the same
        -- distance once before walking next to the target; stop doing so if it keeps failing.
        local edge=key(p.from)..'>'..key(p.to)
        e.job.sameRetry=e.job.sameRetry or {}
        local learned=not(e.sameRetry.fail>=2 and e.sameRetry.ok<e.sameRetry.fail)
        if p.refusal and config.retrySameDistance~=false and learned and not e.job.sameRetry[edge] and distance(world.player(),p.from)>1 then
          e.job.sameRetry[edge]='queued';e.job.sameRetries=(e.job.sameRetries or 0)+1
          e.stats.sameRetries=(e.stats.sameRetries or 0)+1
        else e.job.distanceFallback=copy(p.from) end
      end
      result(p,p.refusal and 'refusal hint: '..p.refusal or 'timeout')
      if p.refusal then e.stats.refusals=e.stats.refusals+1 else e.stats.timeouts=e.stats.timeouts+1 end
      if action=='push' and running(e.job) then
        -- Refused or unconfirmed while the target was mid-step: its motion, not the
        -- edge, the tile or an antipush. Retry when its step ends, without counting
        -- toward "Intentos agotados" and without banning anything.
        e.job.runRefusals=(e.job.runRefusals or 0)+1
        e.job.readyAt=0
        state(p.refusal and 'Rechazado en carrera' or 'Sin confirmacion en carrera','Se reintenta al terminar su paso')
        return
      end
      blockedAnti(p)
      -- A push that reached the server and failed from this square: from now on its items are
      -- treated as an antipush (Fire Field / Disintegrate first).
      if action=='push' then e.job.pushFailedAt=e.job.pushFailedAt or {};e.job.pushFailedAt[key(p.from)]=true end
      requestRetreat(p)
      if action=='walk'and world.walkFailed then pcall(world.walkFailed,p.from,p.to,'Sin confirmacion del paso')end
      e.job.failures=e.job.failures+1
      local edge=key(p.from)..'>'..key(p.to)..':'..action
      e.job.retries[edge]=(e.job.retries[edge] or 0)+1
      if e.job.retries[edge]>=3 then
        if action=='push'and config.avoidFailedPushEdges then
          -- A failed direction does not prove that the tile itself cannot be
          -- reached. Preserve the marked destination and try a different entry.
          e.job.avoidedEdges[key(p.from)..'>'..key(p.to)]=true
          e.job.route=nil;e.job.search=nil
        elseif action=='push' or action=='destroy' or action=='disintegrate' then
          e.job.banned[key(p.to)]=true;e.job.route=nil;e.job.search=nil
        end
      end
      e.job.readyAt=clock()+retryDelay()*math.min(3,e.job.retries[edge])
      state(p.refusal and 'Solicitud no confirmada' or 'Sin confirmacion',action..' / reintento limitado')
    end
  end
  local function newSearch(from)
    local node={pos=copy(from),cost=0,score=distance(from,e.job.dest)*1000}
    -- reach: 12 SQM as always; more only for a target that walked away (up to FAR_LIMIT).
    local far=distance(from,e.job.dest)
    local reach=config.chaseMoving~=false and far>12 and math.min(FAR_LIMIT+2,far+2) or 12
    e.job.search={open={node},best={[key(from)]=node},count=0,origin=copy(from),cache={},
      reach=reach,limit=reach>12 and 512 or 256}
  end
  -- A* is split over ticks. No map-wide scan, recursive search or sleep loop.
  local function search(from)
    local job=e.job
    if not job.search or not same(job.search.origin,from) then newSearch(from) end
    local s=job.search
    local function cached(p)
      local k=key(p)
      if s.cache[k]==nil then
        s.cache[k]=tile(p) or false
        if s.cache[k] and s.cache[k].wall then s.temporary=true end
      end
      return s.cache[k] or nil
    end
    -- At least the old 16 expansions per call, up to 64 while under ~4 ms of CPU, and
    -- the next slice runs on the next frame (world.wake) instead of waiting for the 50 ms observer.
    local sliceStart=cpu()
    local diagCost=diagonalCost()
    for iter=1,64 do
      if iter>16 and cpu()-sliceStart>0.004 then break end
      if #s.open==0 or s.count>=(s.limit or 256) then
        if s.temporary then
          job.search=nil;job.waitingWall=true;job.readyAt=clock()+200
          -- R160: one state while the wall lasts. A running target is followed meanwhile and
          -- pursue() names the wall; before, both states were written on every search.
          if not job.wallBlocked then job.wallBlocked=true;job.wallWaits=(job.wallWaits or 0)+1 end
          if not running(job) then state('Esperando wall','Ruta temporalmente cerrada') end
        elseif running(job) then
          -- A walking target may be in a pocket for a moment: keep after it.
          job.search=nil;job.readyAt=clock()+150;job.wallBlocked=nil
          state('Persiguiendo','Sin ruta por ahora')
        else finish('Sin ruta viable') end
        return nil
      end
      local index=1
      for i=2,#s.open do if s.open[i].score<s.open[index].score then index=i end end
      local node=table.remove(s.open,index)
      -- A node replaced by a cheaper one for the same square is stale: no expansion spent on it
      -- (dearer diagonals replace more nodes; Codex review).
      local best=s.best[key(node.pos)]
      if best and best~=node then node.closed=true end
      if not node.closed then
        node.closed=true;s.count=s.count+1
        if same(node.pos,job.dest) then
          local path={}
          while node.parent do table.insert(path,1,copy(node.pos));node=node.parent end
          job.planTicks=(job.planTicks or 0)+1;job.planMs=(job.planMs or 0)+math.floor((cpu()-sliceStart)*1000+0.5)
          job.route=path;job.search=nil;job.wallBlocked=nil;return path
        end
        for i=1,8 do
          local p=adjacent(node.pos,i)
          local edgeAllowed=not(config.avoidFailedPushEdges and job.avoidedEdges[key(node.pos)..'>'..key(p)])
          -- excludeOwn: the server's chase left us on the next tile of the route.
          local mine=job.excludeOwn and same(p,job.excludeOwn)
          local t=distance(from,p)<=(s.reach or 12) and not job.banned[key(p)] and edgeAllowed and not mine and cached(p) or nil
          -- R158: the destination itself may be occupied for now: plan up to it and wait there.
          local valid=available(t) or same(p,job.dest) and occupied(t)
          if valid and i>=5 then
            local a=cached({x=p.x,y=node.pos.y,z=p.z})
            local b=cached({x=node.pos.x,y=p.y,z=p.z})
            valid=available(a) or available(b)
          end
          if valid then
            -- The wait a diagonal leaves is paid by the NEXT push: none after the last one.
            local cost=node.cost+(i>=5 and not same(p,job.dest) and diagCost or 1000)+(t.field and 2800 or 0)
              +((t.trash or 0)>0 and 2500 or 0)
            local k=key(p);local previous=s.best[k]
            if not previous or cost<previous.cost then
              local nextNode={pos=p,cost=cost,score=cost+distance(p,job.dest)*1000,parent=node}
              s.best[k]=nextNode;s.open[#s.open+1]=nextNode
            end
          end
        end
      end
    end
    job.planTicks=(job.planTicks or 0)+1;job.planMs=(job.planMs or 0)+math.floor((cpu()-sliceStart)*1000+0.5)
    if not job.wallBlocked then state('Calculando ruta') end
    if world.wake then pcall(world.wake) end
    return nil
  end
  local function approach(target,nextPos,range)
    local own=world.player()
    if distance(own,target)<=range and not same(own,nextPos) then return true end
    if world.moving and world.moving() then
      e.job.stepWaits=(e.job.stepWaits or 0)+1
      state('Esperando mi paso')
      -- Re-check soon instead of waiting for the 50 ms observer after my own step ends.
      if world.wakeIn then pcall(world.wakeIn,25) end
      return false
    end
    local direction,to=world.walkStep(target,nextPos,range)
    if direction~=nil and to then
      state('Acercandome al objetivo')
      send('walk',own,to,{direction=direction})
    else e.job.noSpot=(e.job.noSpot or 0)+1;state('Sin posicion para empujar','Acercate al objetivo') end
    return false
  end
  -- R157/R158: a square 2 SQM from the target from which the server walks you one single
  -- step before the push (not the corner) and not onto the destination.
  local function readyAt(p,target,destination)
    if distance(p,target)~=2 or math.abs(p.x-target.x)==2 and math.abs(p.y-target.y)==2 then return false end
    local l=landing(p,target)
    if same(l,destination) then return false end
    local lt=tile(l)
    return lt~=nil and lt.walkable==true and not lt.hard and not lt.other
  end
  local function preparedStep(kind,own,target,destination)
    local plan=e.job.prepared
    if not plan or plan.kind~=kind or not same(plan.own,own) or not same(plan.target,target)
      or not same(plan.dest,destination) or clock()-plan.at>1500 then return end
    e.job.prepared=nil
    local to=plan.to
    local t=tile(to)
    if not t or not t.safe or not t.walkable or t.hard or t.other or t.selected or t.field or t.wall then return end
    if kind=='ready' and not readyAt(to,target,destination) then return end
    if world.preparedStepSafe and not world.preparedStepSafe(own,plan.direction,to,kind) then return end
    return plan.direction,to
  end
  -- Scan only nearby candidate steps while a push is in flight. Confirmation
  -- of the predicted target tile is required before a candidate can be used.
  local function prepareNextStep(p,own)
    local route=e.job.route
    if not config.prepareNextStep or p.action~='push' or p.extra.running or p.record.carried
      or not route or not same(route[1],p.to) or not route[2] or same(p.preparedFrom,own) then return end
    p.preparedFrom=copy(own);p.prepared=nil
    local target,dest=p.to,route[2]
    local d=distance(own,target)
    local kind=d==1 and config.proactiveRetreat~=false and 'retreat' or d==2 and 'ready' or nil
    local step=kind=='retreat' and world.retreatStep or kind=='ready' and (world.readyStep or world.cornerStep)
    if not step then return end
    local direction,to=step(target,dest)
    if direction~=nil and to then
      p.prepared={kind=kind,direction=direction,to=copy(to),own=copy(own),target=copy(target),dest=copy(dest),at=clock()}
    end
  end
  -- One straight step there (world.readyStep, or world.cornerStep from older pushmax.lua).
  -- A refused step costs nothing (send() handles extra.corner).
  local function stepToReady(target,own,destination,text,detail)
    local step=world.readyStep or world.cornerStep
    if not step or(world.moving and world.moving())then return false end
    local direction,to=preparedStep('ready',own,target,destination)
    local prepared=direction~=nil
    if not prepared then direction,to=step(target,destination) end
    local straight=to~=nil and distance(own,to)==1 and(to.x==own.x or to.y==own.y)
    if direction==nil or not straight or distance(to,target)~=2 or same(to,destination)
      or same(landing(to,target),destination)then return false end
    state(text,detail)
    local sent=send('walk',own,to,{direction=direction,corner=true})==true
    if sent and prepared then e.job.preparedSteps=(e.job.preparedSteps or 0)+1 end
    return sent
  end
  -- Keep up with a walking target without pushing yet. The server follows it
  -- when chase is on our attack; otherwise walk toward the tile it is heading to.
  local function pursue(target,own,why)
    local job=e.job
    if job.finalAt then state('Fin de persecucion',why);return end
    if distance(own,target)<=1 then state('Pegado al objetivo',why);return end
    if running(job) and world.chaseReady and world.chaseReady(job.id) then
      job.chaseTicks=(job.chaseTicks or 0)+1
      state('Persiguiendo',why or 'El servidor lo sigue');return
    end
    local aim=target
    if running(job) and job.runDir then
      local ahead={x=target.x+job.runDir.x,y=target.y+job.runDir.y,z=target.z}
      local t=tile(ahead)
      if t and t.safe and t.walkable and not t.hard and not t.wall then aim=ahead end
    end
    approach(aim,job.dest,1)
  end
  local function clearSource(target,t)
    if not t or (t.trash or 0)==0 then return true end
    local k=key(target);local anti=e.job.anti[k]
    -- Items that nobody is dropping right now are not an antipush: push first and spend a rune
    -- only if a push sent from this square really fails (players stacked after a staircase, old
    -- loot). config.pushBeforeFire=false casts it at once as before.
    if config.pushBeforeFire~=false and world.trashActive and not world.trashActive(target,e.job.id)
      and not(e.job.pushFailedAt and e.job.pushFailedAt[k]) and not(anti and anti.fireTried) then
      if not e.job.quietTrashFor or e.job.quietTrashFor~=k then
        e.job.quietTrashFor=k;e.job.quietTrash=(e.job.quietTrash or 0)+1
        e.stats.quietTrash=(e.stats.quietTrash or 0)+1
      end
      return true
    end
    -- Fire is attempted once per source tile. After its observation/deadline,
    -- probe a push without waiting for rune cooldown or for every coin to vanish.
    -- A rejected/unconfirmed probe falls back to Disintegrate, never a fire loop.
    if anti and anti.probe and not anti.blocked then return true end
    if fireOnly() then
      -- 8.60: Fire Field from wherever you are, again after a failed probe; never Disintegrate.
      -- Never two in a row: after a Fire Field whose effect could not be told apart (a field of
      -- an unknown id was already there), try the push once before the next one.
      -- (pushTried is set when that push is really sent, in send(); Codex review.)
      if anti and anti.fireTried and not anti.pushTried and t.field then
        e.job.firePushProbes=(e.job.firePushProbes or 0)+1;return true
      end
      local missing='En 8.6 Disintegrate no sirve con el jugador encima'
      if config.allowFire==false or (tonumber(config.pushMaxRuneId)or 0)<=0 then state('Falta Fire Field',missing);return false end
      local ready,reason,unavailable=world.runeReady('fire',target)
      if ready then
        anti=anti or {};anti.fireTried=true;anti.pushTried=false;anti.probe=false;anti.blocked=false;e.job.anti[k]=anti
        e.job.fireOnly=(e.job.fireOnly or 0)+1
        clean('fire',target,t,true)
      elseif unavailable then state('Falta Fire Field',missing)
      else state(reason or 'Esperando Fire Field','Antipush')end
      return false
    end
    if config.distanceCleanup then
      -- Keep the real melee range of Disintegrate. A distant antipush gets
      -- one Fire request; a refusal/timeout switches to the melee fallback.
      if distance(world.player(),target)>1 then
        if (tonumber(config.pushMaxRuneId)or 0)>0 and not(anti and anti.fireTried) then
          local ready,reason,unavailable=world.runeReady('fire',target)
          if ready then
            anti=anti or {};anti.fireTried=true;anti.probe=false;e.job.anti[k]=anti
            clean('fire',target,t,true)
          elseif unavailable then
            anti=anti or {};anti.fireTried=true;e.job.anti[k]=anti
            state('Fire Field no disponible','Acercamiento para Disintegrate')
          else state(reason or 'Esperando Fire Field','Antipush')end
        end
        return false
      end
      clean('disintegrate',target,t);return false
    end
    if not anti and config.allowFire~=false and (tonumber(config.pushMaxRuneId) or 0)>0 then
      local ready,reason,unavailable=world.runeReady('fire',target)
      if ready then
        anti={probe=true};e.job.anti[k]=anti
        if not clean('fire',target,t,true) then anti.probe=false end
        return false
      elseif not unavailable then
        state(reason or 'Esperando Fire Field','Antipush');return false
      end
    end
    clean('disintegrate',target,t);return false
  end
  local function wallCandidates(target,own)
    local candidates={}
    for i=1,8 do
      local p=adjacent(target,i);local t=tile(p)
      if t and t.safe and t.walkable and not t.hard and not t.other and not t.field and not t.wall
        and (t.trash or 0)==0 and not same(p,own) and t.shootable~=false then
        local score=i<=4 and 20 or 0
        if same(p,e.job.previous) then score=score+35 end
        local walls=0
        for j=1,8 do
          local q=adjacent(p,j);local side=tile(q)
          if side and (side.hard or side.wall) then walls=walls+1 end
        end
        score=score+walls*12-distance(p,own)
        -- Do not close our only immediately available escape square.
        local escape=0
        for j=1,8 do
          local q=adjacent(own,j)
          if not same(q,p) and not same(q,target) then
            local side=tile(q)
            if side and side.safe and side.walkable and not side.hard and not side.other and not side.field then escape=escape+1 end
          end
        end
        if escape>0 then candidates[#candidates+1]={pos=p,score=score} end
      end
    end
    table.sort(candidates,function(a,b)return a.score>b.score end)
    return candidates
  end
  local function close(target,own)
    local job=e.job
    if not job.closingAt then job.closingAt=clock();job.route=nil end
    if clock()-job.closingAt>=8000 or (job.wallAttempts or 0)>=3 then finish('Cierre sin confirmar');return end
    if not job.wallCandidates or not same(job.wallFor,target) or not same(job.wallOwn,own) then
      job.wallCandidates=wallCandidates(target,own);job.wallFor=copy(target);job.wallOwn=copy(own)
    end
    local candidates=job.wallCandidates
    if #candidates==0 then
      job.wallCandidates=nil;state('Sin casilla para wall','Esperando una casilla libre');return
    end
    local validCandidates=0
    for _,candidate in ipairs(candidates) do
      local t=tile(candidate.pos)
      if t and t.safe and t.walkable and not t.hard and not t.other and not t.field and not t.wall
        and (t.trash or 0)==0 and not same(candidate.pos,own) then
        validCandidates=validCandidates+1
        local ready,reason=world.runeReady('wall',candidate.pos)
        if ready then
          state('Cerrando con wall');send('wall',target,candidate.pos,{})
          return
        end
        state(reason or 'Esperando runa','MW final')
      end
    end
    if validCandidates==0 then job.wallCandidates=nil end
  end
  -- Runes ahead (R149). Right before a push, a field (or a blocking pile within
  -- reach) one or two squares further along the route gets its rune now, while
  -- the pushes go on, instead of a stop there later; by the end the exhaust is
  -- long over for the final MW. Proven rune timing only (no tries), and never with
  -- anything in flight: on TFS a rune cancels the server's queued move and stops
  -- your walk. config.preClean=false turns it off.
  local function observeSide()
    local s=e.side
    if not s then return end
    local t=tile(s.to)
    if t and(s.action=='destroy'and not t.field or s.action=='disintegrate'and(t.trash or 0)<s.trash)then
      e.side=nil;e.stats.sideObserved=(e.stats.sideObserved or 0)+1
      if e.job then e.job.sideObserved=(e.job.sideObserved or 0)+1 end
      if world.runeObserved then world.runeObserved(s.action,s.at)end
    elseif clock()>=s.deadline then
      e.side=nil;e.stats.sideTimeouts=(e.stats.sideTimeouts or 0)+1
    end
  end
  local function preClean(route,own,target,slack)
    local job=e.job
    -- Never right behind a step of yours: the rune would stop that step on the server.
    -- Never while the server still holds an earlier rune or item: this one would wait in
    -- its queue, and the push sent right after it would replace it there.
    if config.preClean==false or e.side or e.pending
      or config.pushFirstRunes and ((slack or 0)<ACTION_HOLD+math.max(50,ping()) or world.moving and world.moving())
      or e.lastWalkAt and clock()-e.lastWalkAt<math.max(50,ping()/2+20)
      or clock()<slotFreeAt()then return false end
    for i=2,math.min(3,#route)do
      local p=route[i]
      local t=tile(p)
      local action=t and not same(p,own)and not same(p,target)
        and(t.field and 'destroy'or destinationNeedsDisintegrate(t)and 'disintegrate')or nil
      if action then
        -- The first square that needs a rune decides; never skip it for a later one.
        if job.preTried[key(p)]then return false end
        if world.actionReady and not world.actionReady(action)then return false end
        if not world.runeReady(action,p,true)then return false end
        job.preTried[key(p)]=true
        local n=clock()
        e.side={action=action,to=copy(p),at=n,deadline=n+acknowledgementWindow(action),trash=t.trash or 0}
        e.lastRuneAt=n
        if job.pushChain then job.pushChain.clean=false end
        local ok,sent=pcall(world.send,action,p,job.id,{field=t.field,trash=t.trash or 0,ahead=true})
        if not ok or sent==false then e.side=nil;return false end
        e.stats.sideSent=(e.stats.sideSent or 0)+1;job.sideSent=(job.sideSent or 0)+1
        if world.report then pcall(world.report,{action=action,from=copy(target),to=copy(p),at=n,
          record={reason='adelantada'}},'requested')end
        return true
      end
    end
    return false
  end
  function e.tick()
    local job=e.job
    if not job then return end
    local target,own=world.target(job.id),world.player()
    if not own then e.cancel('Objetivo no disponible');return end
    local why=own.z~=job.floor and 'own-floor' or not target and(world.targetMissing and world.targetMissing(job.id)or 'not-visible')
      or target.z~=job.floor and 'other-floor' or nil
    if why=='dead' or why=='not-player' or why=='self' or why=='invalid-creature' then e.cancel('Objetivo no disponible');return end
    if why and job.finalAt then e.cancel('Fin de los tres pasos');return end
    if why then
      -- Lost from view while it ran: go after its last tile for a moment. Not when it is seen
      -- on another floor, and never against your own keys, healing or a paused bot.
      local recent=(why=='not-visible' or why=='no-selection') and not job.parkedAt and config.chaseMoving~=false and job.runAt
        and (job.lostAt or clock())-job.runAt<1500
        and not(world.manual() or world.urgent() or world.paused and world.paused())
      if recent and job.seen then
        job.lostAt=job.lostAt or clock()
        if clock()-job.lostAt<=2500 then
          local p=e.pending
          if p and p.action=='walk' and not same(own,p.to) and clock()<p.deadline then return end
          if p then result(p,'target out of view') end
          job.route=nil;job.search=nil
          if approach(job.seen,job.dest,1) then state('Buscando objetivo','Fuera de vista') end
          return
        end
      end
      -- Stairs or out of view: keep the destination and wait for it to come back.
      if config.keepDestination~=false then park(job,why);return end
      e.cancel(why=='own-floor' and 'Cambio de piso' or 'Objetivo no disponible');return
    end
    if job.lostAt then
      -- Back in view after a moment away (stairs, edge of the screen): that jump is not its
      -- walking, and its own steps count again from here (R156).
      job.lostAt=nil;job.seen=copy(target);job.selfDx,job.selfDy=0,0
    end
    if job.parkedAt then
      -- Back on the floor: resume, unless another player is being attacked now (R154).
      if world.otherPlayer and world.otherPlayer(job.id) then e.cancel('Cambio de objetivo');return end
      -- Back far from the destination (another stair): wait until it is within reach (R155).
      local far=distance(target,job.dest)
      if far>12 then
        if clock()-job.parkedAt>PARK_LIMIT then e.cancel('Objetivo no volvio');return end
        state('Destino guardado','Objetivo a '..far..' SQM del destino');return
      end
      unpark(job,target)
    end
    if world.attacking()~=job.id then
      -- After stairs our attack is gone and TargetBot may be on a monster: only another
      -- player attacked ends a resumed job (R154).
      local kept=(job.resumes or 0)>0 and config.keepDestination~=false and world.otherPlayer~=nil
        and not world.otherPlayer(job.id)
      if not kept then e.cancel('Cambio de objetivo');return end
    end
    -- Count actual changes of square, even reversals and diagonals. Consume
    -- a push acknowledgement only once and only on the requested edge.
    if not same(target,job.seen) then
      local lp=e.pending and e.pending.action=='push' and e.pending or job.lastPush
      local ours=lp and same(job.seen,lp.from) and same(target,lp.to)
        and (lp==e.pending or clock()-(lp.at or 0)<math.max(450,ping()*2+150))
      job.lastPush=nil
      if not ours and job.seen then
        local delta=distance(job.seen,target)
        if job.finalAt or delta>3-(job.runSteps or 0) then
          e.stats.ranAway=(e.stats.ranAway or 0)+1
          e.cancel('Limite de tres pasos');return
        end
        noteRun(job,job.seen,target)
        job.runSteps=job.runSteps+delta-1
        job.selfMax=job.runSteps
        if job.runSteps==3 then job.finalAt=clock() end
        job.route=nil;job.search=nil;job.prepared=nil;job.wallCandidates=nil
        job.readyAt=0;job.excludeOwn=nil;job.distanceFallback=nil;job.retreatWanted=nil
        job.diagonalAt=nil;job.retreatTiming=nil;job.closingAt=nil
        local old=e.pending
        if old and old.action=='walk' and not same(own,old.to) and distance(own,target)<=5 then
          result(old,'replan on target step')
        end
      end
      job.seen=copy(target)
    end
    local progress=math.max(job.started,job.lastObservedAt or 0)
    if clock()<job.started or clock()-progress>60000 or clock()-job.started>180000 then e.cancel('Tiempo agotado');return end
    observeSide()
    observe(target,own)
    job=e.job
    if not job then return end
    if job.finalAt and not same(target,job.dest) then
      -- Give the last request time to land, but never start a fourth chase.
      local sent=e.pending and e.pending.action=='push' and e.pending.extra.running
      if (job.finalSent and not sent) or clock()-job.finalAt>=(sent and 1200 or 260) then
        e.cancel('Fin de los tres pasos');return
      end
    end
    if world.inPz and world.inPz() and (same(target,job.dest) or job.closingAt) then
      finish('Cierre sin MW (PZ)');return
    end
    local paused=world.paused and world.paused()
    local manual=not paused and world.manual()
    local urgent=not paused and not manual and world.urgent()
    if paused or manual or urgent then
      job.retreatTiming=nil
      if e.pending then e.pending.timingDirty=true end
    end
    if paused then state('Bot en pausa');return end
    -- Observe acknowledgements even during manual motion/healing, but never send then.
    if manual then state('Movimiento manual','Push en pausa');return end
    if urgent then state('Prioridad de curacion');return end
    local pending=e.pending
    if pending and pending.action=='push' and pending.spellRecoveryAt and clock()>=pending.spellRecoveryAt
      and same(target,pending.from) then
      -- Map observations above win the race. Replace only the still unchanged
      -- edge, once per approach/adjacent phase, and let the planner revalidate
      -- current positions, obstacles and item turns before another request.
      local edge=spellRecoveryKey(pending)
      local item=pending.itemRecovery
      if item or not job.spellRecoveries[edge] then
        if item then
          job.itemRecoveries[edge]=(job.itemRecoveries[edge] or 0)+1;e.stats.itemRecoveries=(e.stats.itemRecoveries or 0)+1
        else job.spellRecoveries[edge]=true;e.stats.spellRecoveries=e.stats.spellRecoveries+1 end
        local bucket=distanceBucket(pending);if bucket then bucket.recovered=(bucket.recovered or 0)+1 end
        job.spellRecoveryFor={from=copy(pending.from),to=copy(pending.to)}
        -- Repeating a far native move repeats its interrupted server approach.
        -- Walk to the actual adjacent tile first, then request the push there.
        if pending.extra and pending.extra.distancePush then job.distanceFallback=copy(target) end
        result(pending,item and 'requeued after item' or 'requeued after own spell');job.readyAt=0
        state(item and 'Reanudando tras objeto' or 'Reanudando tras spell','Acercamiento y posiciones revalidados; sin confirmar movimiento')
        pending=nil
      end
    end
    if config.distanceCleanup and pending and pending.action=='fire' and clock()-pending.at>=40
      and same(target,pending.from)and same(own,pending.own)and job.route and job.route[1]then
      local dest=job.route[1];local sourceTile,destTile=tile(target),tile(dest)
      local correlated=sourceTile and (not sourceTile.field
        or pending.fireEvent or sourceTile.field~=pending.extra.field)
      if distance(own,target)>1 and distance(own,target)<=5 and distance(target,dest)==1 and not same(own,dest)
        and sourceTile and sourceTile.safe and not sourceTile.hard and not sourceTile.wall and not sourceTile.other and correlated
        and destTile and destTile.safe and destTile.walkable and not destTile.hard and not destTile.wall
        and not destTile.other and not destTile.field and not destinationNeedsDisintegrate(destTile)then
        markFireProbe(pending,sourceTile)
        result(pending,'paired fire move probe');job.readyAt=0
      end
    end
    if config.pairedCleanup and pending and pending.action=='disintegrate'and clock()-pending.at>=40
      and same(target,pending.from)and same(own,pending.own)and job.route and job.route[1]then
      local dest=job.route[1];local sourceTile,destTile=tile(target),tile(dest)
      local cleansSource=same(pending.to,target)
      if distance(own,target)<=1 and not same(own,dest)and distance(target,dest)==1
        and sourceTile and sourceTile.safe and not sourceTile.hard and not sourceTile.wall and not sourceTile.other and not sourceTile.field
        and destTile and destTile.safe and destTile.walkable and not destTile.hard and not destTile.wall and not destTile.other and not destTile.field
        and(cleansSource or same(pending.to,dest))
        and(cleansSource or (sourceTile.trash or 0)==0)
        and(not cleansSource or not destinationNeedsDisintegrate(destTile))then
        markDisintegrateProbe(pending)
        result(pending,'paired move probe') -- A request is not a rune/map acknowledgement.
        job.readyAt=0
      end
    end
    if e.pending then
      prepareNextStep(e.pending,own)
      if e.pending.action=='push' and same(e.pending.to,job.dest) and not job.wallCandidates then
        job.previous=copy(e.pending.from)
        job.wallCandidates=wallCandidates(job.dest,own)
        job.wallFor=copy(job.dest);job.wallOwn=copy(own)
      end
      if world.wakeIn then pcall(world.wakeIn,math.max(1,e.pending.deadline-clock())) end
      return
    end
    if not job.closingAt and not same(target,job.last) then
      -- A late acknowledgement or another real displacement invalidates the
      -- old retry delay as well as its path. Continue from the observed tile.
      job.route=nil;job.search=nil;job.wallCandidates=nil
      job.last=copy(target);job.readyAt=0
      job.distanceFallback=nil;job.excludeOwn=nil;job.prepared=nil;job.retreatTiming=nil
    end
    if clock()<job.readyAt then
      if world.wakeIn then pcall(world.wakeIn,job.readyAt-clock()) end
      return
    end
    if job.failures>=8 then e.cancel('Intentos agotados');return end
    if same(target,job.dest) or job.closingAt then close(target,own);return end
    local endTile=tile(job.dest)
    -- R158: a wall on the destination no longer stops the job from afar: the target is pushed
    -- up to it and the last push goes the moment it clears (below).
    if endTile and endTile.wall and config.waitBlockedDest==false then
      job.waitingWall=true;state('Esperando wall','Destino temporalmente cerrado');return
    end
    job.waitingWall=nil
    -- Matching acknowledgements already consumed the route in observe(). Any
    -- external displacement was invalidated before the retry gate above.
    if config.chaseMoving~=false and distance(target,job.dest)>FAR_LIMIT then
      -- Beyond any push route: keep up with it while it walks; once it stops
      -- that far away, the job is over.
      job.route=nil;job.search=nil
      if running(job) then pursue(target,own,'Lejos del destino');return end
      finish('Objetivo lejos del destino');return
    end
    if running(job) and not job.route and not job.search and not same(own,job.dest) then
      job.excludeOwn=copy(own)
    end
    local route=job.route or search(target)
    if not e.job or not route or #route==0 then
      if e.job and not route and running(e.job) then pursue(target,own,e.job.wallBlocked and 'Ruta cerrada por wall' or 'Calculando ruta') end
      return
    end
    local destination=route[1]
    if distance(target,destination)~=1 then
      job.route=nil;job.search=nil;state('Ruta desactualizada','Recalculando');return
    end
    local t=tile(destination)
    -- R158: the last square is the destination and someone (or a wall) is on it for now.
    local blocked=same(destination,job.dest) and not available(t) and occupied(t)
    if not available(t) and not blocked then job.route=nil;job.search=nil;state('Ruta obstruida');return end
    if blocked then
      if not job.destBlockedAt then
        job.destBlockedAt=clock();job.destWaits=(job.destWaits or 0)+1;e.stats.destWaits=(e.stats.destWaits or 0)+1
      end
    elseif job.destBlockedAt then
      -- It cleared: count the wait and push now (no retry delay is pending here).
      job.destWaitMs=(job.destWaitMs or 0)+math.max(0,clock()-job.destBlockedAt);job.destBlockedAt=nil
      job.destFreedAt=clock()
    end
    local source=tile(target)
    -- A Fire Field just confirmed under it: push now. No step back, no rune ahead and no other
    -- cleanup first; each of those gives its antipush time to drop items again (Codex review).
    local fireAnti=job.anti[key(target)]
    local firePush=fireAnti and fireAnti.fire and fireAnti.probe and not fireAnti.blocked and same(fireAnti.from,target)
    if running(job) then
      if blocked then pursue(target,own,'Destino ocupado');return end
      if same(own,destination) then
        job.excludeOwn=copy(own);job.route=nil;job.search=nil
        state('Persiguiendo','Cambio de lado');return
      end
      local d=distance(own,target)
      local cap=config.preferDistance and not same(job.distanceFallback,target)
        and adaptiveRange(math.max(1,math.min(5,tonumber(config.distanceRange) or 5))) or 1
      if d>cap then pursue(target,own);return end
      -- A clean route can use the same validated native request as a stationary
      -- target. Do not wait for the visual walking animation. For an obstruction
      -- use the existing rune logic and item cooldowns below.
      if source and not t.field and not destinationNeedsDisintegrate(t)
          and (not source.field or config.destroySourceField~=true) and (source.trash or 0)==0 then
        state('Empujando en carrera '..(job.runSteps or 0)..'/3')
        if send('push',target,destination,{from=copy(target),distancePush=d>1,running=true}) then
          job.runPushes=(job.runPushes or 0)+1
          if job.finalAt then job.finalSent=true end
        end
        return
      end
    end
    -- R152: stuck to a standing target, step back 1 SQM and push from there every
    -- time a free tile allows it: no limit per job and no learned "adjacent is just
    -- as fast". config.retreatAlways=false restores the learned choice (max 3 per job).
    local adaptive=config.adaptiveRetreat==true
    local always=not adaptive and config.retreatAlways~=false
    -- R158: standing ON the destination, a step back puts you in line behind it and the
    -- server walks you back onto it: first step aside (approach below), then step back.
    local edge=key(target)..'>'..key(destination)
    if not running(job) and not firePush and config.proactiveRetreat~=false and config.preferDistance and not job.retreatWanted and distance(own,target)==1
      and not(same(own,destination) and config.avoidLanding~=false)
      and job.retreatFor~=key(target) and (adaptive or always or (job.proactiveRetreats or 0)<3) and not same(job.distanceFallback,target)
      and (not adaptive or job.retreatDecision~=edge)
      and source and not source.field and (source.trash or 0)==0 and not t.field and not destinationNeedsDisintegrate(t)then
      local retreat,note
      if adaptive then
        retreat,note=chooseRetreat()
        job.retreatDecision=edge
        job.strategyNote=note
      else
        local slower,nearMs,farMs=adjacentIsSlower()
        retreat=slower or always
        note=nearMs and('Pegado '..nearMs..' ms vs a 2 SQM '..farMs..' ms')
          or always and 'Pegado: se empuja desde 1 SQM atras' or 'Pegado: aun sin datos, se asume lento'
      end
      if retreat then
        job.retreatWanted=copy(target)
        job.retreatNote=note
        job.measureRetreat=adaptive and not blocked and not job.diagonalAt
        job.proactiveRetreats=(job.proactiveRetreats or 0)+1
        e.stats.proactiveRetreats=e.stats.proactiveRetreats+1
      end
    end
    if job.retreatWanted and firePush then job.retreatWanted=nil;job.measureRetreat=nil end
    if job.retreatWanted then
      local wanted=job.retreatWanted;job.retreatWanted=nil
      local waitFrom=job.retreatWaitSince;job.retreatWaitSince=nil
      if same(wanted,target)and distance(own,target)==1 and job.retreatFor~=key(target)then
        -- Your own step is still on screen (you just walked up to it): wait for it
        -- to end instead of giving the retreat up and pushing from next to it.
        if (always or adaptive) and world.moving and world.moving() then
          waitFrom=waitFrom or clock()
          if clock()-waitFrom<1000 then
            job.retreatWanted=wanted;job.retreatWaitSince=waitFrom
            state('Esperando mi paso','Para retroceder 1 SQM')
            local wait=adaptive and world.ownWait and tonumber(world.ownWait()) or 25
            if world.wakeIn then pcall(world.wakeIn,math.max(1,wait))end
            return
          end
        end
        job.retreatFor=key(target)
        local direction,to=preparedStep('retreat',own,target,destination)
        local prepared=direction~=nil
        if not prepared and world.retreatStep then direction,to=world.retreatStep(target,destination)end
        local back=to and tile(to)
        -- R153: a diagonal step costs three steps of time on TFS; the push after it was
        -- slower than one from next to the target (956 ms seen). Straight only.
        local diagonal=to~=nil and to.x~=own.x and to.y~=own.y and config.retreatDiagonal~=true
        -- R158: never a square from which the server's walk ends on the destination.
        local behind=to~=nil and config.avoidLanding~=false and same(landing(to,target),destination)
        -- Loose items on the tile behind do not stop a step (R152); blocking ones are not walkable.
        if direction~=nil and to and not diagonal and not behind and distance(own,to)==1 and distance(to,target)==2 and not same(to,destination)
          and back and back.safe and back.walkable and not back.hard and not back.other and not back.field and not back.wall
          and(adaptive or always or (back.trash or 0)==0) and not(world.moving and world.moving())then
          job.distanceFallback=nil;state('Retroceso de 1 SQM',job.retreatNote or 'Reintentando desde distancia');job.retreatNote=nil
          local measure=job.measureRetreat and not blocked
          job.measureRetreat=nil
          local sent=send('walk',own,to,{direction=direction,retreat=true,own=copy(own),targetFrom=copy(target),
            targetDest=copy(destination),measureRetreat=measure})
          if sent and prepared then job.preparedSteps=(job.preparedSteps or 0)+1 end
          return
        end
        -- Say why a wanted retreat did not happen, so the log explains a slow adjacent push.
        local why=world.moving and world.moving() and 'tu personaje esta caminando'
          or direction==nil and 'sin casilla libre en linea recta a 2 SQM'
          or diagonal and 'solo en diagonal (mas lento que pegado)'
          or behind and 'solo detras del destino (el servidor te pondria encima)'
          or 'casilla de retroceso no valida'
        state('Sin retroceso',why)
      end
      job.measureRetreat=nil
    end
    -- Nothing under the target is ever destroyed. A fire there is the Fire Field that beats its
    -- antipush; the server does not mind a field on the square a creature is pushed FROM, and an
    -- unknown field stage (not 2118-2120) used to be taken for a field to clean. Destroy Field is
    -- only for the squares it is pushed TO (below and preClean). config.destroySourceField=true
    -- restores the old cleanup of non-fire fields under the target.
    if config.destroySourceField==true and source and source.field and not source.fire and (config.allowFire==false or config.distanceCleanup) then
      if not approach(target,destination,5)then return end
      clean('destroy',target,source);return
    end
    if t.field then
      -- Borrow the stable cleaner's actual Destroy range: do not require
      -- reaching the player before clearing a field already in rune range.
      if not approach(destination,target,5) then return end
      clean('destroy',destination,t);return
    end
    if config.sourceAntipushPriority and not blocked and destinationNeedsDisintegrate(t)then
      -- Prepare an actually non-walkable landing before spending the final
      -- anti-push rune under the player. A walkable landing never enters here.
      if not approach(destination,target,1)then return end
      clean('disintegrate',destination,t);return
    end
    if source and (source.trash or 0)>0 then
      local anti=job.anti[key(target)]
      local probe=anti and anti.probe and not anti.blocked
      local range=config.distanceCleanup and not probe and (tonumber(config.pushMaxRuneId)or 0)>0
        and not(anti and anti.fireTried and not fireOnly()) and not same(job.distanceFallback,target) and 5 or 1
      if not(probe and config.distanceCleanup) and not approach(target,destination,range) then return end
      if not clearSource(target,source) then return end
    end
    local prior=job.anti[key(destination)]
    -- R158: no Disintegrate under someone standing on the destination (8.60: it fails there).
    if not blocked and destinationNeedsDisintegrate(t) and not(config.pairedCleanup and prior and prior.disintegrate and prior.probe and not prior.blocked and same(prior.from,target))then
      -- Disintegrate has a short range on standard servers: stand beside the destination too.
      if not approach(destination,target,1) then return end
      clean('disintegrate',destination,t);return
    end
    local pushRange=config.preferDistance and not same(job.distanceFallback,target)
      and math.max(1,math.min(5,tonumber(config.distanceRange)or 5))or 1
    do
      local narrowed,why=adaptiveRange(pushRange)
      if narrowed<pushRange then
        pushRange=narrowed
        if job.adaptiveRange~=narrowed then
          job.adaptiveRange=narrowed;e.stats.adaptiveRange=(e.stats.adaptiveRange or 0)+1
          state('Rango adaptable '..narrowed..' SQM',why)
        end
      end
    end
    if blocked then
      -- R158: someone (a teammate) or a wall is on the destination. The target is already next
      -- to it: stand where the push is fastest (2 SQM, one server step, not in line behind the
      -- destination) and push the moment it clears; that tile change wakes the tick at once.
      local what=t.wall and 'Wall en el destino' or 'Alguien en el destino'
      if world.moving and world.moving() then
        state('Destino ocupado',what);if world.wakeIn then pcall(world.wakeIn,25)end;return
      end
      if pushRange>1 then
        local d=distance(own,target)
        if d>2 then
          if not approach(target,destination,2) then return end
        elseif d==2 and not readyAt(own,target,destination) and job.readyFor~=key(target)..'/'..key(own) then
          job.readyFor=key(target)..'/'..key(own)
          if stepToReady(target,own,destination,'Destino ocupado','Colocandome a 2 SQM para empujar al liberarse')then
            job.readySteps=(job.readySteps or 0)+1;return
          end
        end
      end
      state('Destino ocupado',what);return
    end
    -- A rune ahead goes before the step or the push: after them it would stop the
    -- step or cancel the queued push on the server.
    if not config.pushFirstRunes and not firePush then preClean(route,own,target) end
    if not approach(target,destination,pushRange) then return end
    -- In-range coordinates suffice for a move request. Walking animations can
    -- outlive position acknowledgements; waiting for them adds a pause per SQM.
    local distancePush=distance(own,target)>1
    -- R153: TFS will not move a creature until its last step ends ("You cannot move
    -- this object.") and a diagonal step lasts three times longer. After a diagonal
    -- push, send the next one so it reaches the server as that step ends. A push from
    -- distance is checked only after your own step to it, so that step counts too.
    if job.diagonalAt and config.waitDiagonalStep~=false then
      local step=world.targetStep and world.targetStep(job.id)
      local left=step and step.walking and tonumber(step.left)
      if left then
        local walkMs=distancePush and world.ownStep and tonumber(world.ownStep()) or 0
        local lead=math.max(0,ping()-20)+math.floor(math.max(0,walkMs)*0.8)
        if left>lead then
          -- R157: diagonal pushes in a row leave you on the corner (2 and 2 SQM away) and
          -- the server then walks you two steps before the push (406 ms instead of ~200 in
          -- the user's log). Spend this wait on one straight step out of it, if it fits.
          -- config.cornerStep=false turns it off. R158: a square in line behind the
          -- destination is left the same way (the step is needed there even without time).
          local corner=math.abs(own.x-target.x)==2 and math.abs(own.y-target.y)==2
          local onDest=config.avoidLanding~=false and same(landing(own,target),destination)
          if distancePush and job.cornerFor~=key(target)
            and(corner and config.cornerStep~=false or onDest)then
            local stepMs=tonumber(world.ownStep and world.ownStep()) or 150
            if onDest or left-lead>=stepMs*0.6 then
              job.cornerFor=key(target)
              if stepToReady(target,own,destination,corner and 'Saliendo de la esquina' or 'Apartandome del destino',
                'Paso recto mientras espera ('..math.floor(left)..' ms)')then
                if corner then job.cornerSteps=(job.cornerSteps or 0)+1;e.stats.cornerSteps=(e.stats.cornerSteps or 0)+1
                else job.sideSteps=(job.sideSteps or 0)+1;e.stats.sideSteps=(e.stats.sideSteps or 0)+1 end
                return
              end
            end
          end
          if config.pushFirstRunes and not firePush then preClean(route,own,target,left-lead) end
          job.diagonalWaits=(job.diagonalWaits or 0)+1
          state('Esperando fin de su paso diagonal',math.floor(left)..' ms')
          if world.wakeIn then pcall(world.wakeIn,math.max(1,math.floor(left-lead)))end
          return
        end
      end
      job.diagonalAt=nil
    end
    -- R158: from a square in line behind the destination the server's walk ends ON the
    -- destination: outside PZ the push is refused ("Sorry, not possible."); inside PZ you
    -- share the tile and the next push goes from it (503-507 ms in the user's log). One
    -- straight step aside first; with none, push from next to it (not from the destination).
    -- config.avoidLanding=false turns it off.
    if distancePush and config.avoidLanding~=false and same(landing(own,target),destination) then
      local k=key(target)..'/'..key(own)
      if job.sideFor~=k then
        job.sideFor=k
        if stepToReady(target,own,destination,'Apartandome del destino','El servidor te pondria encima del destino')then
          job.sideSteps=(job.sideSteps or 0)+1;e.stats.sideSteps=(e.stats.sideSteps or 0)+1;return
        end
      end
      if world.moving and world.moving() then
        state('Esperando mi paso','Para no quedar encima del destino')
        if world.wakeIn then pcall(world.wakeIn,25)end;return
      end
      job.distanceFallback=copy(target);job.landingFallbacks=(job.landingFallbacks or 0)+1
      state('Empuje pegado','Sin paso lateral: el servidor te pondria encima del destino');return
    end
    if job.destFreedAt and same(destination,job.dest) then
      job.freedToSend=math.max(0,clock()-job.destFreedAt);job.destFreedAt=nil
    end
    local note=adaptive and not distancePush and job.strategyNote or nil
    job.strategyNote=nil
    state((distancePush and 'Empujando a distancia 'or 'Empujando ')..(job.pushed+1)..'/'..(job.pushed+#route),note)
    send('push',target,destination,{from=copy(target),distancePush=distancePush,
      fireSourceField=source and config.destroySourceField~=true and source.field or source and source.fire and source.field or nil})
    if e.pending then prepareNextStep(e.pending,own) end
  end
  function e.snapshot()
    local out={engineRevision=config.revision or(config.preferDistance and 'R129-Sabuezo'or config.pairedCleanup and 'R128-Sabuezo'or 'R118'),status=e.status,detail=e.detail,active=e.job~=nil,stats={},attempts={},timings={},pushByDistance={}}
    out.responsePolicy={enabled=config.adaptivePushAck==true,minimumSamples=6,maxSamples=8,maxAgeMs=120000,fallbackPauseMs=30000,profiles={},
      spellRecovery={enabled=config.recoverAfterSpell==true,minimumGraceMs=100,maximumGraceMs=300,maxPerEdge=2,maxPerPhase=1}}
    for id,profile in pairs(e.responseProfiles)do
      out.responsePolicy.profiles[id]={samples=#profile.samples,suspendedUntil=profile.suspendedUntil}
    end
    for sqm,bucket in pairs(e.pushByDistance)do
      local b={};for k,v in pairs(bucket)do
        if k~='recent'then b[k]=v end
      end
      b.recent={};for i,v in ipairs(bucket.recent)do b.recent[i]=v end
      b.mean=b.observed>0 and math.floor(b.total/b.observed)or nil
      out.pushByDistance[sqm]=b
    end
    for action,t in pairs(e.timings)do
      local recent={};for i,ms in ipairs(t.recent)do recent[i]=ms end
      out.timings[action]={count=t.count,min=t.min,max=t.max,mean=math.floor(t.total/t.count),recent=recent,
        acknowledgementWindow=acknowledgementWindow(action)}
    end
    for k,v in pairs(e.stats) do
      if type(v)=='table' then out.stats[k]={};for a,b in pairs(v) do out.stats[k][a]=b end
      else out.stats[k]=v end
    end
    for i,v in ipairs(e.attempts) do
      out.attempts[i]={}
      for k,a in pairs(v) do out.attempts[i][k]=type(a)=='table' and copy(a) or a end
    end
    if e.job then
      out.job={number=e.job.number,target=e.job.id,destination=copy(e.job.dest),pushed=e.job.pushed,
        phase=e.job.closingAt and 'wall' or 'push',started=e.job.started}
    end
    return out
  end
  return e
end
