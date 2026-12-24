-- Hooks on client widgets that outlive a bot reload (the game panel's mouse events).
--
-- Change 298 (Alfonso: "revisa por que el perfil de chapo bravo sube exageradamente rapido la
-- ram a compraracion de las otras que no"): every bot reload is a new Lua environment, but the
-- client's widgets live on. Bug Map and Hotkeys wrapped "whatever handler is there" on the game
-- panel at every load, so each load wrapped the previous load's hook, and that closure kept the
-- whole previous bot alive (its tables, caches and destroyed windows). Chapo, who died and so
-- reloaded 56 times in one session, reached 5.6 GB against ~2 GB for his teammates.
-- Hooks made here are recorded on the widget with the load that made them: the next load takes
-- the old ones out of the chain before adding its own. Hooks left by loads from before this
-- change are recognized too (Hotkeys' old record, or the upvalue that holds what they wrapped).
RootHooks = {}
local LOAD = {} -- this load: bot globals and locals start empty on every reload
local FIELD = 'rinoHookChain'
local LIMIT = 5000
-- The old Bug Map and Hotkeys hooks, by the upvalues they always have: the handler they wrap
-- (first name) and a function of their own module (second name).
local SIGNATURES = {
  {'previousMousePress', 'matchesMouseHotkey'},  -- Bug Map, click
  {'previousMouseRelease', 'matchesMouseHotkey'}, -- Bug Map, release
  {'previousPress', 'trigger'},                   -- Hotkeys, click
  {'previousWheel', 'trigger'},                   -- Hotkeys, wheel
}
local stats = {removed = 0, legacy = 0}
RootHooks.stats = stats

local host = modules and (modules.corelib or modules.game_bot) or {}
local function hostValue(name)
  local ok, value = pcall(function() return host[name] end)
  if ok then return value end
end
local debugLib, envOf = hostValue('debug'), hostValue('getfenv')
if type(debugLib) ~= 'table' or type(debugLib.getupvalue) ~= 'function' then debugLib = nil end
if type(envOf) ~= 'function' then envOf = nil end
stats.canInspect = debugLib ~= nil

local function get(widget, key)
  local ok, value = pcall(function() return widget[key] end)
  if ok then return value end
end
local function set(widget, key, value)
  return pcall(function() widget[key] = value end)
end

-- hook -> {load, previous}; weak keys: a hook nobody calls any more takes its entry with it.
local function registry(widget)
  local reg = get(widget, FIELD)
  if type(reg) ~= 'table' then
    reg = setmetatable({}, {__mode = 'k'})
    if not set(widget, FIELD, reg) then return nil end
  end
  return reg
end

local ownEnv
if envOf then
  local ok, env = pcall(envOf, registry)
  if ok and type(env) == 'table' then ownEnv = env end
end

-- Upvalue names of a Lua function: list in order, and name -> value (present[name] = true).
local function upvalues(fn)
  local names, values, present = {}, {}, {}
  if not debugLib or type(fn) ~= 'function' then return names, values, present end
  for i = 1, 60 do
    local ok, name, value = pcall(debugLib.getupvalue, fn, i)
    if not ok or name == nil then break end
    names[#names + 1] = name; values[name] = value; present[name] = true
  end
  return names, values, present
end

-- A Bug Map or Hotkeys hook left by a load from before change 298: true and the handler it wraps.
-- Recognized by its upvalues only: in Thornia the old hooks were not told apart by environment
-- (the first 298 build kept them: the RAM stopped growing but did not come down).
local function legacyPrevious(widget, fn)
  if type(fn) ~= 'function' then return false end
  local state = get(widget, 'rinoHotkeyHooks')
  if type(state) == 'table' then
    if fn == state.press then return true, state.previousPress end
    if fn == state.wheel then return true, state.previousWheel end
  end
  if not debugLib then return false end
  local _, values, present = upvalues(fn)
  for _, sig in ipairs(SIGNATURES) do
    local wrapped = values[sig[1]]
    if present[sig[1]] and present[sig[2]] and (wrapped == nil or type(wrapped) == 'function') then
      return true, wrapped
    end
  end
  return false
end

-- The first handler from fn down that is not an old hook of ours.
local function skipOld(widget, reg, fn)
  local count = 0
  while fn ~= nil and count < LIMIT do
    local entry, old, previous = reg[fn], false, nil
    if entry then
      if entry.load == LOAD then break end
      old, previous = true, entry.previous
    else
      old, previous = legacyPrevious(widget, fn)
      if old then stats.legacy = stats.legacy + 1 end
    end
    if not old then break end
    reg[fn] = nil
    stats.removed = stats.removed + 1
    fn, count = previous, count + 1
  end
  return fn
end

-- Takes the hooks of older loads out of widget[event]; hooks of this load keep their place.
function RootHooks.unwrap(widget, event)
  local reg = widget and registry(widget)
  if not reg then return false end
  local top = get(widget, event)
  local first = skipOld(widget, reg, top)
  if first ~= top then set(widget, event, first) end
  local fn, count = first, 0
  while fn ~= nil and count < LIMIT do
    local entry = reg[fn]
    if not entry then break end -- the client's own handler or another module's: left as it is
    entry.previous = skipOld(widget, reg, entry.previous)
    fn, count = entry.previous, count + 1
  end
  return true
end

-- handler(previous, ...) runs for the event; previous is the rest of the chain (or nil).
function RootHooks.wrap(widget, event, handler)
  if not widget or type(handler) ~= 'function' then return nil end
  RootHooks.unwrap(widget, event)
  local reg = registry(widget)
  if not reg then return nil end
  local entry = {load = LOAD, previous = get(widget, event)}
  local function hook(...)
    return handler(entry.previous, ...)
  end
  reg[hook] = entry
  if not set(widget, event, hook) then reg[hook] = nil; return nil end
  if RinoRam then
    RinoRam.onClose(function()
      if get(widget,event)==hook then
        if set(widget,event,entry.previous) then reg[hook]=nil end
      end
    end)
  end
  return hook
end

-- How long the chain is (diagnostics and tests).
function RootHooks.depth(widget, event)
  local reg = widget and get(widget, FIELD)
  local fn, depth = get(widget, event), 0
  while type(reg) == 'table' and fn ~= nil and reg[fn] and depth < LIMIT do
    fn, depth = reg[fn].previous, depth + 1
  end
  return depth
end

-- ---------------------------------------------------------------------------
-- Diagnostics (change 298): _diagnostics/root-hooks-<character>.txt, once after the load and
-- then every minute: what is on the game panel's mouse events and the Lua memory. Read-only.
-- ---------------------------------------------------------------------------
local heapCounter = hostValue('collectgarbage')
if type(collectgarbage) == 'function' then heapCounter = collectgarbage end
local function luaMB()
  if type(heapCounter) ~= 'function' then return nil end
  local ok, kb = pcall(heapCounter, 'count')
  if ok and type(kb) == 'number' then return math.floor(kb / 1024) end
end
local function describe(widget, event)
  local reg = get(widget, FIELD)
  local out, fn = {}, get(widget, event)
  for i = 1, 8 do
    if fn == nil then out[#out + 1] = i .. ') nada (fin)'; break end
    local entry = type(reg) == 'table' and reg[fn] or nil
    if type(fn) ~= 'function' then out[#out + 1] = i .. ') ' .. type(fn); break end
    local names = upvalues(fn)
    local envText = ''
    if envOf then
      local ok, env = pcall(envOf, fn)
      local bot = false
      if ok and type(env) == 'table' then
        local okBot, value = pcall(function() return type(env.storage) == 'table' end)
        bot = okBot and value == true
      end
      envText = (ok and env == ownEnv) and ' entorno=este' or (bot and ' entorno=bot' or ' entorno=otro')
    end
    if entry then
      out[#out + 1] = i .. ') RootHooks, ' .. (entry.load == LOAD and 'esta carga' or 'carga vieja')
      fn = entry.previous
    else
      local old, previous = legacyPrevious(widget, fn)
      out[#out + 1] = i .. ') ' .. (old and 'gancho viejo reconocido' or 'otro') .. envText ..
        ' upvalues=' .. table.concat(names, ','):sub(1, 160)
      if not old then break end
      fn = previous
    end
  end
  return table.concat(out, ' | ')
end
local samples = {}
local function diagFolder()
  local base = type(configDir) == 'string' and configDir:gsub('\\', '/'):gsub('/+$', '') or nil
  if base and base:match('^/bot/[^/]+$') and not base:find('..', 1, true) then return base end
  local ok, config = pcall(function() return modules.game_bot.contentsPanel.config:getCurrentOption().text end)
  if ok and type(config) == 'string' and not config:find('[/\\%c]') then return '/bot/' .. config end
end
local function writeDiag()
  if type(g_resources) ~= 'table' or type(g_resources.writeFileContents) ~= 'function' then return end
  local folder = diagFolder();if not folder then return end
  local who = ''
  pcall(function() who = tostring(player:getName()):gsub('[^%w]', '_') end)
  if who == '' then return end
  samples[#samples + 1] = (os.date and os.date('%H:%M:%S') or '?') .. ' lua ' .. tostring(luaMB()) .. ' MB'
  while #samples > 60 do table.remove(samples, 1) end
  local root = modules and modules.game_interface and modules.game_interface.gameRootPanel
  local lines = {'Ganchos del panel del juego y memoria de Lua (cambio 298). Mas nuevo al final.',
    'Quitados en esta carga: ' .. stats.removed .. ' (de antes de 298: ' .. stats.legacy .. ') | debug ' ..
      tostring(stats.canInspect) .. ' | getfenv ' .. tostring(envOf ~= nil)}
  if root then
    for _, event in ipairs({'onMousePress', 'onMouseRelease', 'onMouseWheel'}) do
      lines[#lines + 1] = event .. ': ' .. describe(root, event)
    end
  end
  for _, line in ipairs(samples) do lines[#lines + 1] = line end
  pcall(function()
    if type(g_resources.makeDir) == 'function' then g_resources.makeDir(folder .. '/_diagnostics') end
    g_resources.writeFileContents(folder .. '/_diagnostics/root-hooks-' .. who .. '.txt', table.concat(lines, '\n') .. '\n')
  end)
end
RootHooks.describe = describe
RootHooks.writeDiag = writeDiag
if type(schedule) == 'function' then schedule(5000, function() pcall(writeDiag) end) end
if type(macro) == 'function' then macro(60000, function() pcall(writeDiag) end) end


-- Per-client lifetime and bounded diagnostics. No shared event listeners.
do
  local root=g_ui.getRootWidget()
  local p=HelperProfiles or {}
  local character=tostring(p.character or '')
  local id=p.activeId
  local light=false
  local last=root._rinoRamOwner
  if last and last.close then pcall(last.close) end
  last=nil
  local state=root._rinoRamState
  if not state then
    state={seq=0,alive=setmetatable({},{__mode='v'}),recent={}}
    root._rinoRamState=state
  end
  state.seq=state.seq+1
  local serial=state.seq
  state.alive[serial]=RootHooks
  local owner={light=light,serial=serial}
  RinoRam=owner
  root._rinoRamOwner=owner
  local cleanup={}
  function owner.onClose(fn) cleanup[#cleanup+1]=fn end
  function owner.valid() return root._rinoRamOwner==owner and not owner.closed end
  function owner.close()
    if owner.closed then return end
    owner.closed=true
    for i=#cleanup,1,-1 do pcall(cleanup[i]);cleanup[i]=nil end
    if root._rinoRamOwner==owner then root._rinoRamOwner=nil end
  end
  local H=Helper
  local perf=HelperPerf
  local registry=state.refs
  if not registry then registry={};state.refs=registry end
  local refs=setmetatable({},{__mode='v'})
  registry[serial]=refs
  registry[serial-33]=nil
  refs.controls=H and H.widgets
  refs.macros=perf and perf.timed
  refs.appearance=HelperAppearance and HelperAppearance.metadata
  refs.profile=p
  refs.listeners=p.listeners
  local release=perf and perf.releaseOldBodies
  owner.onClose(function()
    if release then state.retired=release() end
    if p.disposed then p.listeners={} end
  end)
  local folder=diagFolder()
  local path=folder and (folder..'/_diagnostics/ram-'..character:gsub('[^%w]','_')..'.json')
  local history=state.recent[character] or {}
  state.recent[character]=history
  local function nowMs() return g_clock and g_clock.millis and g_clock.millis() or now or 0 end
  local began=nowMs()
  local nextLog=began+6000
  local nextGC=began+1000+((tonumber(tostring(id or ''):match('%d+')) or 0)%11)*185
  local cycles,steps,slow=0,0,0
  local floorMB,peakMB
  local gc=type(heapCounter)=='function' and heapCounter or nil
  -- Only detach records in a distinct, closed bot environment. Never clear a
  -- shared table in place. The active executor owns its own arrays.
  local cleaned,detached=0,0
  local function retire(hooks)
    if not envOf or type(hooks)~='table' or hooks==RootHooks then return end
    local old=envOf(hooks.wrap)
    local active=envOf(RootHooks.wrap)
    if type(old)~='table' or type(active)~='table' or old==active or
       active.RootHooks~=RootHooks or old.RootHooks~=hooks then return end
    local o,profile,helper=old.RinoRam,old.HelperProfiles,old.Helper
    if not o or o==owner or not o.closed or not profile or profile==p or
       not profile.disposed or profile.character~=character or
       (helper and (helper==H or not helper.disposed)) then return end
    -- Old builds left the scan's strong references behind after disposal.
    if helper then helper._known,helper._knownFingerprint,helper.source=nil,nil,nil end
    if o.swept then return end
    local notify=old.RinoNotify
    if notify and notify~=active.RinoNotify and type(notify.stop)=='function' then pcall(notify.stop) end
    profile.listeners={}
    for _,key in ipairs({'_macros','_hotkeys','_callbacks','_scheduled'}) do
      local t=old[key]
      if type(t)=='table' and type(active[key])=='table' and t~=active[key] then
        local blank={}
        if key=='_callbacks' then
          for event,list in pairs(t) do
            if type(event)=='string' and type(list)=='table' then blank[event]={} end
          end
        end
        old[key]=blank
        detached=detached+1
      end
    end
    o.swept=true
    cleaned=cleaned+1
  end
  -- Native game_bot.clear calls g_http.cancel, not HTTP.cancel; the Lua
  -- registry can keep every old BotServer wrapper (and therefore its bot).
  -- Restrict removal to registrations owned by retired copies of this bot.
  local freed,removed=0,0
  local function obsolete(fn)
    if type(fn)~='function' then return false end
    local e=envOf(fn)
    if type(e)~='table' or e==envOf(RootHooks.wrap) then return false end
    local o,pr=e.RinoRam,e.HelperProfiles
    return type(o)=='table' and o~=owner and o.closed and
      type(pr)=='table' and pr~=p and pr.disposed and pr.character==character and
      e.RootHooks~=nil and state.alive[o.serial]==e.RootHooks
  end
  local function retireOps()
    if not envOf or not HTTP or type(HTTP.operations)~='table' then return end
    local ops=HTTP.operations
    for key,op in pairs(ops) do
      if type(op)=='table' then
        local any,other=false,false
        local function inspect(t,k)
          if type(t[k])~='function' then return end
          if obsolete(t[k]) then
            t[k]=nil;any=true;freed=freed+1
          else other=true end
        end
        if op.type=='ws' and type(op.callbacks)=='table' then
          for k in pairs(op.callbacks) do inspect(op.callbacks,k) end
        elseif op.type=='get' or op.type=='post' or op.type=='download' or op.type=='image' then
          inspect(op,'callback');inspect(op,'progressCallback')
        end
        if any and not other and ops[key]==op then ops[key]=nil;removed=removed+1 end
      end
    end
  end
  local sweepPending=true
  -- Keep the immutable CPU description local to the statistics module.
  -- OTC x86 opens a registry handle on every getCPUName call.
  local function cacheStatsCpu()
    local stats=modules and modules.client_stats
    if not stats or type(stats.sendStats)~='function' then return false end
    local platform=stats.g_platform
    if not platform or type(platform.getCPUName)~='function' then return false end
    local old=state.cpuView
    if old and platform==old then platform=state.platform end
    local model=state.cpuName
    if not model then
      model=platform.getCPUName()
      if type(model)~='string' or model=='' then return false end
    end
    local view=setmetatable({getCPUName=function()return model end},{__index=platform})
    stats.g_platform=view
    state.cpuName,state.cpuView,state.platform=model,view,platform
    return stats.g_platform==view
  end
  local cpuOK,cpuCached=pcall(cacheStatsCpu)

  -- These two OTCv8 loops reschedule the same callback at a fixed interval.
  -- Reuse a native repeating event. All other callbacks pass through unchanged.
  local timers={}
  local function bindLoop(m,name,ms,selfCancel)
    if not m or not envOf or type(m[name])~='function' or envOf(m[name])~=m then return end
    local once,remove,cycle=m.scheduleEvent,m.removeEvent,m.cycleEvent
    if type(once)~='function' or type(remove)~='function' or type(cycle)~='function' then return end
    local cb=m[name]
    local control={count=0,ms=ms}
    local event,entered,renew,skip,disabled
    local install,release
    local function detach()
      disabled=true
      if m.scheduleEvent==install then m.scheduleEvent=once end
      if selfCancel and m.removeEvent==release then m.removeEvent=remove end
    end
    local function beat()
      local current=event
      if not current then return end
      if m[name]~=cb then remove(current);event=nil;detach();return end
      entered=true;renew=false;skip=selfCancel
      control.count=control.count+1
      local ok,why=pcall(cb)
      entered=false;skip=false
      if current==event and not renew then
        remove(current);event=nil
        if not ok then detach();once(cb,ms) end
      end
      if not ok and warn then warn('RinoBot timer '..name..': '..tostring(why)) end
    end
    install=function(fn,delay,...)
      if disabled or fn~=cb or delay~=ms then return once(fn,delay,...) end
      if event and entered then renew=true;return event end
      if event then remove(event);event=nil end
      local ok,ev=pcall(cycle,beat,ms)
      if ok and ev then event=ev;return ev end
      detach();return once(fn,delay,...)
    end
    release=function(ev,...)
      if event and ev==event then
        if entered and skip then skip=false;return end
        event=nil
      end
      return remove(ev,...)
    end
    -- Stats keeps its own event handle until its next beat returns control to
    -- the current scheduler. The previous game_bot executor is already closed.
    owner.onClose(function()
      detach()
      if selfCancel and event then
        local old=event
        event=nil
        remove(old)
      end
    end)
    if selfCancel then m.removeEvent=release end
    m.scheduleEvent=install
    timers[name]=control
  end
  pcall(bindLoop,modules and modules.game_bot,'check',10,true)
  pcall(bindLoop,modules and modules.client_stats,'update',20,false)

  local function sampleSizes(s)
    s.checkBeats=timers.check and timers.check.count
    s.statsBeats=timers.update and timers.update.count
    local function count(t)
      local n=0
      if type(t)=='table' then for _ in pairs(t) do n=n+1;if n>=4096 then break end end end
      return n
    end
    s.cpuCached=cpuOK and cpuCached or false
    s.http=count(HTTP and HTTP.operations)
    s.scheduled=count(_scheduler)
    s.widgets=count(H and H.widgets)
    s.clientSeconds=math.floor(nowMs()/1000)
  end
  local function write(kind)
    if not owner.valid() or not path then return end
    local mem=luaMB()
    local older=0
    for k in pairs(state.alive)do if k~=serial then older=older+1 end end
    local s={event=kind,at=os.date('%Y-%m-%d %H:%M:%S'),unix=os.time(),generation=serial,
      uptime=math.floor((nowMs()-began)/1000),luaMB=mem,minLuaMB=floorMB,peakLuaMB=peakMB,
      priorEnvironments=older,cycles=cycles,steps=steps,slowSteps=slow,removedHooks=stats.removed}
    if type(g_game.getPing)=='function' then local ok,n=pcall(g_game.getPing);if ok then s.ping=tonumber(n)end end
    if HelperPerf and HelperPerf.memory then s.processMB=HelperPerf.memory.processMB end
    if H and type(H.widgets)=='table' then
      local n=0;for _ in pairs(H.widgets) do n=n+1 end;s.controls=n
    end
    if kind=='drop' then
      local prev=state.drop
      if prev and s.unix-prev<12 then return end
      if prev then s.gapSeconds=s.unix-prev end
      state.drop=s.unix
    end
    local retained={}
    for g,objects in pairs(registry)do
      if g~=serial then
        for name in pairs(objects)do retained[name]=(retained[name] or 0)+1 end
      end
    end
    s.build=6;s.expiredCallbacks=freed;s.expiredOperations=removed
    pcall(sampleSizes,s)
    s.swept=cleaned;s.detached=detached
    if perf and perf.liveBodies then
      s.tracked=perf.liveBodies()
      s.hasClock=perf.hasClock
      s.wrapper=macro==perf.macroWrapper
    end
    s.retained=retained;s.retiredMacros=state.retired
    history[#history+1]=s
    while #history>90 do table.remove(history,1) end
    g_resources.writeFileContents(path,json.encode({character=character,light=light,samples=history}))
  end
  function owner.record(kind) pcall(write,kind) end
  owner.record('load')
  local function pulse()
    if not owner.valid() or p.disposed then return end
    local t=nowMs()
    if sweepPending and t>=began+3000 then
      sweepPending=false
      pcall(retireOps)
      for gen,hooks in pairs(state.alive) do if gen~=serial then pcall(retire,hooks) end end
    end
    if t>=nextLog then owner.record('sample');nextLog=t+60000 end
    if not gc or t<nextGC then return end
    local mem=luaMB()
    if not mem then gc=nil;return end
    floorMB=math.min(floorMB or mem,mem)
    peakMB=math.max(peakMB or mem,mem)
    local warm=t-began<18000
    nextGC=t+(warm and 500 or light and 2500 or 6000)
    if not warm and mem<floorMB+6 and t-began>60000 then return end
    local ok,done=pcall(gc,'step',warm and 128 or 64)
    if not ok then gc=nil;return end
    steps=steps+1
    if done then cycles=cycles+1;floorMB=luaMB() or mem end
    if nowMs()-t>12 then slow=slow+1;nextGC=t+12000 end
  end
  macro(250,pulse)
end

