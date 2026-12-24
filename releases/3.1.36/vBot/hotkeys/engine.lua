-- Pure scheduler. No native timers survive a cancelled group or a bot reload.
RinoHotkeyEngine = {}
local M = RinoHotkeyEngine
function M.copy(v)
  if type(v) ~= 'table' then return v end
  local out = {}; for k, x in pairs(v) do out[k] = M.copy(x) end; return out
end
local serial = 0
function M.id()
  serial = serial + 1
  return tostring(os.time()) .. '-' .. tostring(math.random(100000,999999)) .. '-' .. serial
end
local function number(v, default, max)
  v = tonumber(v); if not v or v ~= v then return default end
  return math.floor(math.max(0,math.min(max,v)))
end
function M.step(s)
  s = type(s)=='table' and s or {}
  s.id = s.id or M.id(); s.enabled = s.enabled ~= false
  if s.kind=='cast' then s.kind='say' end
  if not ({say=true,use=true,self=true,target=true,func=true,script=true})[s.kind] then s.kind='say' end
  s.value=tostring(s.value or ''); s.delayMs=number(s.delayMs,0,60000)
  s.readyPolicy = s.readyPolicy=='wait' and 'wait' or 'skip'
  s.timeoutMs=math.max(100,number(s.timeoutMs,5000,60000))
  s.conditions=type(s.conditions)=='table' and s.conditions or {}
  for _,k in ipairs({'hpBelow','mpBelow','mpAbove'}) do
    if s.conditions[k]~=nil then s.conditions[k]=number(s.conditions[k],nil,100) end
  end
  return s
end
function M.group(g, canonical)
  g=type(g)=='table' and g or {}; g.id=g.id or M.id()
  g.name=tostring(g.name or 'Hotkey'):sub(1,80); g.key=canonical(g.key or '')
  g.enabled=g.enabled~=false
  if not ({sequence=true,priority=true,alternate=true})[g.mode] then g.mode='sequence' end
  if not ({ignore=true,restart=true,cancel=true})[g.busy] then g.busy='ignore' end
  g.steps=type(g.steps)=='table' and g.steps or {}
  for i,s in ipairs(g.steps) do g.steps[i]=M.step(s) end
  return g
end
function M.migrate(c, canonical)
  c.enabled=c.enabled~=false
  if c.version~=2 or type(c.groups)~='table' then
    local groups,byKey={},{}
    for _,old in ipairs(type(c.list)=='table' and c.list or {}) do
      if type(old)=='table' then
        local key=canonical(old.key or ''); local g=key~='' and byKey[key] or nil
        if not g then
          g={id=M.id(),name='Hotkey '..(#groups+1),key=key,enabled=false,steps={}}
          groups[#groups+1]=g; if key~='' then byKey[key]=g end
        end
        g.steps[#g.steps+1]=M.step(M.copy(old))
        if old.enabled~=false then g.enabled=true end
      end
    end
    -- list remains an untouched backup; only groups are executed from now on.
    c.groups=groups; c.version=2
  end
  local ids={}
  for i,g in ipairs(c.groups) do
    g=M.group(g,canonical);c.groups[i]=g
    if ids[g.id] then g.id=M.id() end; ids[g.id]=true
  end
  return c
end
function M.clone(g)
  g=M.copy(g); g.id=M.id(); for _,s in ipairs(g.steps or {}) do s.id=M.id() end; return g
end
function M.new(c,a)
  local E={jobs={},states={},cursor={},lastFired={},nextRequest=0,lastClock=nil}
  local function state(g,i,text,ok)
    local s=E.states[g.id] or {steps={}}; E.states[g.id]=s;s.count=#g.steps
    s.text=text; s.ok=ok; s.index=i; if i then s.steps[i]=text end
    E.last={key=g.key,name=g.name,index=i,text=text,ok=ok,at=a.clock()}
  end
  function E.cancel(id,reason)
    local j=E.jobs[id]; E.jobs[id]=nil
    if j then state(j.group,j.index,reason or 'Cancelada',false) end
  end
  function E.cancelAll(reason)
    local ids={}; for id in pairs(E.jobs) do ids[#ids+1]=id end
    for _,id in ipairs(ids) do E.cancel(id,reason) end
  end
  local function context(key)
    if a.allowed then local ok,result=pcall(a.allowed,key); return ok and result==true end
    return true
  end
  local function condition(s)
    local cond=s.conditions
    for _,spec in ipairs({{'hpBelow','hp','below'},{'mpBelow','mp','below'},{'mpAbove','mp','above'}}) do
      local limit=cond[spec[1]]
      if limit~=nil then
        local ok,v=pcall(a.sample,spec[2]); v=ok and tonumber(v)
        if not v then return false,'Sin dato de '..spec[2] end
        if (spec[3]=='below' and v>=limit) or (spec[3]=='above' and v<limit) then return false,'Condicion '..spec[1] end
      end
    end
    if cond.target then
      local ok,v=pcall(a.sample,'target'); if not ok or not v then return false,'Sin objetivo' end
    end
    if cond.itemAvailable then
      local ok,v=pcall(a.sample,'item',s.value)
      if not ok or v~=true then return false,'Objeto no visible o no disponible' end
    end
    return true
  end
  local function advance(j,t)
    j.visited=j.visited+1; j.started=nil; j.due=nil
    if j.group.mode=='alternate' then j.index=j.index % #j.group.steps+1 else j.index=j.index+1 end
  end
  function E.tick()
    local t=a.clock()
    if E.lastClock and t<E.lastClock then E.cancelAll('Reloj reiniciado'); E.lastFired={}; E.nextRequest=0 end
    E.lastClock=t
    local ids={}; for id in pairs(E.jobs) do ids[#ids+1]=id end
    for _,id in ipairs(ids) do
      local j=E.jobs[id]
      if j then
        local live
        for _,g in ipairs(c.groups) do if g.id==id then live=g;break end end
        if not c.enabled or not live or not live.enabled or not context(j.group.key) then
          E.cancel(id,'Cancelada por contexto')
        else
          -- Bound work per tick even if every action is disabled or skipped.
          for _=1,#j.group.steps+1 do
            if not E.jobs[id] then break end
            local s=j.group.steps[j.index]
            if not s or j.visited>=#j.group.steps then
              E.jobs[id]=nil
              if not j.sent then state(j.group,nil,'Sin accion disponible',false) end
              break
            elseif not s.enabled then advance(j,t)
            else
              local good,why=condition(s)
              if not good then state(j.group,j.index,'Omitida: '..why,false); advance(j,t)
              else
                if not j.due then j.due=t+s.delayMs end
                if t<j.due then state(j.group,j.index,'Espera '..math.ceil(j.due-t)..' ms');break end
                local request=s.kind~='func' and s.kind~='script'
                -- Global pacing applies across groups. Native spell/item cooldowns are checked below.
                if request and t<E.nextRequest then state(j.group,j.index,'Esperando canal de accion');break end
                local ok,ready,reason,retry=pcall(a.ready,s)
                if not ok then ready=false;reason='Error al comprobar accion';retry=false end
                if not ready then
                  j.started=j.started or t
                  if retry and s.readyPolicy=='wait' and j.group.mode~='priority' and t-j.started<s.timeoutMs then
                    state(j.group,j.index,'Esperando: '..tostring(reason));break
                  end
                  state(j.group,j.index,(retry and s.readyPolicy=='wait' and j.group.mode~='priority' and 'Tiempo agotado: ' or 'Omitida: ')..tostring(reason),false)
                  advance(j,t)
                else
                  local ran,done,message=pcall(a.execute,s)
                  local success=ran and done==true
                  state(j.group,j.index,success and (request and 'Enviada' or 'Aplicada') or ('Fallo: '..tostring(ran and message or done)),success)
                  if success then
                    j.sent=true
                    if request then E.nextRequest=t+150 end
                    if j.group.mode=='alternate' then E.cursor[id]=j.index % #j.group.steps+1 end
                    if j.group.mode~='sequence' then E.jobs[id]=nil;break end
                  end
                  advance(j,t)
                  -- Never retry a request after it has been sent: the server reply may be delayed.
                  if request and success then break end
                end
              end
            end
          end
        end
      end
    end
  end
  function E.trigger(key)
    if not c.enabled or key=='' or not context(key) then return false end
    local group
    for _,g in ipairs(c.groups) do if g.enabled and g.key==key then group=g;break end end
    if not group then return false end
    local t=a.clock()
    if E.lastFired[key] and t>=E.lastFired[key] and t-E.lastFired[key]<100 then return true end
    E.lastFired[key]=t
    if E.jobs[group.id] then
      if group.busy=='ignore' then return true end
      E.cancel(group.id,'Cancelada por segunda pulsacion')
      if group.busy=='cancel' then return true end
    end
    E.states[group.id]={steps={}}
    E.jobs[group.id]={group=M.copy(group),index=group.mode=='alternate' and (E.cursor[group.id] or 1) or 1,visited=0}
    E.tick();return true
  end
  return E
end
