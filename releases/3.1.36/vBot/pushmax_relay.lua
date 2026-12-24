-- The initiator stays the coordinator. It grants the push to one MC at a
-- time and requires that MC to release it before granting another turn.
RinoPushMaxRelay={}
-- Relevos rapidos: se busca MC a los 250 ms sin avance y se cede el turno a los 600 ms.
-- Un MC que ya lo intento vuelve a contar pasados TRIED_TTL (las condiciones cambian).
local SEARCH_AFTER,STALL=250,600
local OFFER_WINDOW,OFFER_TIMEOUT,RETRY=150,500,300
local TRIED_TTL,MAX_MISSES=2500,4
local TICKET_TTL,LEASE,BEAT=1800,1500,300
local ROUTE_BEAT,ROUTE_TTL=100,1000
local function same(a,b)
  return a and b and a.x==b.x and a.y==b.y and a.z==b.z
end
local function key(s) return type(s)=='string' and s:lower() or '' end
local function validDest(p)
  return type(p)=='table' and type(p.x)=='number' and p.x%1==0 and p.x>=0 and p.x<=65535
    and type(p.y)=='number' and p.y%1==0 and p.y>=0 and p.y<=65535
    and type(p.z)=='number' and p.z%1==0 and p.z>=0 and p.z<=15
end
local function pathView(from,route,dest)
  if not validDest(from) or from.z~=dest.z then return end
  local view={from={x=from.x,y=from.y,z=from.z},route={}}
  local last=from
  for i=1,type(route)=='table' and math.min(#route,30) or 0 do
    local p=route[i]
    if not validDest(p) or p.z~=from.z or math.max(math.abs(p.x-last.x),math.abs(p.y-last.y))>1 then break end
    if not same(last,p) then
      view.route[#view.route+1]={x=p.x,y=p.y,z=p.z};last=p
    end
    if same(p,dest) then break end
  end
  return view
end
local function pathKey(view)
  if not view then return '' end
  local values={view.from.x,view.from.y,view.from.z}
  for _,p in ipairs(view.route)do
    values[#values+1]=p.x;values[#values+1]=p.y
  end
  return table.concat(values,',')
end
local function track(role,job,time)
  if not role.last or time<(role.progress or time) or not job.ready or role.last.pushed~=job.pushed or
     not same(role.last.pos,job.pos) or job.range<(role.last.range or math.huge) then
    role.progress=time
  end
  local pos=job.pos
  role.last={pushed=job.pushed,range=job.range,pos=pos and {x=pos.x,y=pos.y,z=pos.z}}
  return job.ready and time-(role.progress or time) or 0
end

function RinoPushMaxRelay.new(io)
  local api={}
  local broker,worker
  local tickets={}
  local lastOwn,serial,notice=0,0,''
  local function send(to,kind,turn,more)
    local message=more or{}
    message.relay=kind;message.turn=turn.turn;message.plan=turn.id
    return io.send(to,message)
  end
  local function stopBroker(text)
    if not broker then return end
    notice=text
    if broker.holder then
      if not broker.stopping then
        broker.stopping=io.time()
        send(broker.holder,'stop',broker)
      end
    else broker=nil end
  end
  local function release(reason)
    local old=worker
    if not old then return end
    worker=nil
    if old.job then io.stop(old.job,'Relevo Navi: '..reason) end
    send(old.source,'release',old,{result=reason})
    notice=reason=='blocked' and 'Turno devuelto: bloqueo' or 'Relevo finalizado'
  end
  function api.cancel()
    tickets={}
    stopBroker('Relevo cancelado')
    if worker then release('cancelled') end
  end
  function api.beforeMove()
    if worker then
      local time=io.time()
      if not io.enabled() or not io.connected() or time<worker.beat or time-worker.beat>=LEASE then
        release('expired')
      end
    end
  end
  function api.manualAvailable()
    return not worker and not(broker and (broker.holder or broker.remoteOnly))
  end
  function api.isRemoteCoordinator() return broker and broker.remoteOnly==true or false end
  function api.label() return notice end
  function api.plan()
    if broker and not broker.stopping then
      return {number=broker.id,target=broker.target,dest=broker.dest}
    end
  end
  function api.remotePreview()
    local b=broker
    if not b or not b.remoteOnly or b.stopping then return end
    local age=b.reply and io.time()-b.reply
    local drawing=age and age>=0 and age<=ROUTE_TTL and b.drawing or nil
    return {number=b.id,target=b.target,dest=b.dest,from=drawing and drawing.from,route=drawing and drawing.route}
  end
  function api.isWorker() return worker~=nil end
  function api.isDraining()
    return worker and worker.draining==true or broker and broker.own and broker.draining==true or false
  end
  function api.engineStopped(number,reason,drainUntil)
    if broker and broker.remoteOnly and broker.own==number then
      broker.own=nil;broker.drainUntil=drainUntil;broker.draining=nil
      return
    end
    if reason~='Intentos agotados' and reason~='Fin de los tres pasos'
      and reason~='Limite de tres pasos' then return end
    if worker and worker.job==number then
      worker.drainUntil=drainUntil
    elseif broker and broker.own==number then
      broker.own=nil;broker.drainUntil=drainUntil;broker.retry=nil;broker.draining=nil
    end
  end
  local function request(b,time)
    b.turn=b.turn+1
    b.offers={}
    b.requested=time
    notice='Buscando MC para relevo'
    if not send(nil,'probe',b,{target=b.target,dest=b.dest,remoteOnly=b.remoteOnly}) then
      b.offers=nil;b.requested=nil;b.retry=time+RETRY
    end
  end
  function api.delegate(target,dest,own)
    if not api.manualAvailable() then return false,'Ya hay un relevo en curso' end
    if not io.enabled() or not io.connected() then return false,'Activa el relevo y conecta Navi' end
    if type(target)~='string' or target=='' or #target>64 or not validDest(dest) then
      return false,'Objetivo o destino no valido'
    end
    serial=serial+1
    if own then lastOwn=own end
    broker={id=io.instance..'-'..serial,turn=0,target=target,dest={x=dest.x,y=dest.y,z=dest.z},
      own=own,tried={},remoteOnly=true,draining=own~=nil}
    request(broker,io.time())
    return true
  end
  local function triedRecently(b,who,time)
    local at=b.tried[who]
    if at==true then return true end
    return type(at)=='number' and time>=at and time-at<TRIED_TTL
  end
  local function bestOffer(b)
    local best
    for _,offer in pairs(b.offers)do
      if not best or offer.score<best.score or offer.score==best.score and key(offer.name)<key(best.name) then
        best=offer
      end
    end
    return best
  end
  function api.receive(sender,m)
    local time=io.time()
    if type(m.plan)~='string' or #m.plan>80 or m.plan=='' or type(m.turn)~='number'
      or m.turn%1~=0 or m.turn<1 or m.turn>32 then return end
    local from=key(sender)
    if from=='' then return end
    if m.relay=='probe' then
      if not io.enabled() or worker or broker or type(m.target)~='string' or #m.target>64
        or m.target=='' or not validDest(m.dest) then return end
      local remoteOnly=m.remoteOnly==true
      local score=io.score(m.target,m.dest,remoteOnly)
      if not score then return end
      local ticket={id=m.plan,turn=m.turn,at=time,target=m.target,dest=m.dest,source=sender,remoteOnly=remoteOnly}
      tickets[from]=ticket
      send(sender,'offer',ticket,{score=score})
      return
    end
    if m.relay=='grant' then
      local ticket=tickets[from]
      if not ticket or ticket.id~=m.plan or ticket.turn~=m.turn
        or time<ticket.at or time-ticket.at>TICKET_TTL then return end
      tickets={}
      if not io.enabled() or worker or broker or not io.score(ticket.target,ticket.dest,ticket.remoteOnly) then
        send(sender,'release',ticket,{result='busy'});return
      end
      ticket.beat=time;ticket.sent=time
      worker=ticket
      ticket.job=io.start(ticket.target,ticket.dest,ticket.remoteOnly)
      if not ticket.job then release('busy');return end
      lastOwn=ticket.job
      send(sender,'active',ticket)
      notice='Al mando del empuje de '..sender
      return
    end
    if worker and key(worker.source)==from and worker.id==m.plan and worker.turn==m.turn then
      if m.relay=='keep' then worker.beat=time
      elseif m.relay=='stop' then release('cancelled') end
      return
    end
    local b=broker
    if not b or b.id~=m.plan or b.turn~=m.turn then return end
    if m.relay=='offer' and b.offers and not b.holder and not triedRecently(b,from,time)
      and type(m.score)=='number' and m.score>=0 and m.score<=100 then
      b.offers[from]={name=sender,score=m.score}
    elseif b.holder and key(b.holder)==from then
      if m.relay=='active' and not b.stopping then
        b.reply=time
        if b.remoteOnly then b.drawing=pathView(m.from,m.route,b.dest) end
      elseif m.relay=='release' then
        b.holder=nil;b.drawing=nil
        if not b.stopping and (m.result=='blocked' or m.result=='busy') then
          request(b,time)
        else
          broker=nil;notice='Relevo finalizado'
        end
      end
    end
  end
  function api.tick(job)
    local time=io.time()
    api.beforeMove()
    if worker then
      if worker.drainUntil then
        if time>=worker.drainUntil then release('blocked');return end
      else
        if not job or job.number~=worker.job then release('finished');return end
        worker.draining=track(worker,job,time)>=STALL
        if worker.draining and job.idle then release('blocked');return end
      end
      local elapsed=time-worker.sent
      local drawing,signature
      if worker.remoteOnly and elapsed>=ROUTE_BEAT then
        if job and not worker.drainUntil then drawing=pathView(job.pos,job.route,worker.dest) end
        signature=pathKey(drawing)
      end
      if elapsed>=BEAT or signature~=nil and signature~=worker.drawingKey then
        worker.sent=time;worker.drawingKey=signature
        send(worker.source,'active',worker,drawing)
      end
      return
    end
    if broker and broker.holder then
      local b=broker
      if not io.enabled() or not io.connected() or time-(b.reply or b.granted)>=LEASE then
        stopBroker('Relevo sin confirmacion')
      end
      if b.stopping then
        -- A lost reply ends this manoeuvre. A manual push can be started
        -- after the worker has had time to drop its dead lease.
        if time-b.stopping>=LEASE*2 then broker=nil end
      elseif time-b.keep>=BEAT then
        b.keep=time
        send(b.holder,'keep',b)
      end
      return
    end
    if not io.enabled() or not io.connected() then
      if broker and broker.remoteOnly and broker.own and job and job.number==broker.own then
        if not job.idle or not io.stop(broker.own,'Orden a MCs sin conexion') then return end
        notice='Navi desconectado'
      end
      broker=nil
      if job then lastOwn=job.number end
      return
    end
    if job and job.number~=lastOwn then
      if type(job.target)=='string' and validDest(job.dest) then
        lastOwn=job.number;serial=serial+1
        broker={id=io.instance..'-'..serial,turn=0,target=job.target,dest=job.dest,
          own=job.number,tried={},progress=time}
      else broker=nil end
      notice=''
    end
    local b=broker
    if not b then return end
    local stalled=STALL
    if b.own and b.remoteOnly then
      if not job or job.number~=b.own then
        b.own=nil;b.drainUntil=math.max(b.drainUntil or 0,time+200)
      elseif job.idle and io.stop(b.own,'Turno reservado para los MCs') then
        b.own=nil
      else return end
    elseif b.own then
      if not job or job.number~=b.own then broker=nil;notice='';return end
      stalled=track(b,job,time)
      if stalled<SEARCH_AFTER then
        b.offers=nil;b.requested=nil;b.retry=nil;b.draining=nil
        return
      end
    end
    if not b.offers then
      if not b.retry or time>=b.retry then request(b,time) end
      return
    end
    local waited=time-b.requested
    if waited<OFFER_WINDOW then return end
    local offer=bestOffer(b)
    if not offer and waited<OFFER_TIMEOUT then return end
    if offer and b.remoteOnly and waited>=TICKET_TTL-300 then
      request(b,time)
      return
    end
    if not offer or waited>=TICKET_TTL-300 then
      b.misses=(b.misses or 0)+1
      if b.own or b.misses<MAX_MISSES then
        -- Reintentar: un MC que estaba caminando o en exhaust puede estar libre ahora.
        b.offers=nil;b.requested=nil;b.retry=time+RETRY;b.draining=nil
        notice='Sin MC disponible, reintentando'
      else broker=nil;notice=b.remoteOnly and 'Ningun MC disponible para empujar' or 'Sin otro MC disponible' end
      return
    end
    b.misses=0
    if b.own then
      if stalled<STALL then return end
      -- Let the engine observe the outstanding request without issuing a
      -- replacement. A new owner is granted only after that slot clears.
      b.draining=true
      if not job.idle then return end
      if not io.stop(job.number,'Relevo Navi: '..offer.name) then return end
      b.own=nil
    elseif b.drainUntil and time<b.drainUntil then
      return
    end
    b.tried[key(offer.name)]=time
    b.holder=offer.name;b.offers=nil;b.requested=nil
    b.granted=time;b.keep=time;b.reply=nil
    if send(offer.name,'grant',b) then notice='Empuja '..offer.name
    else stopBroker('No se confirmo el relevo') end
  end
  return api
end
