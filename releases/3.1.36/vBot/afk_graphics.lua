RinoAfkGraphics={}
function RinoAfkGraphics.releasePrevious(host)
 local app=host.app
 if not app then return end
 local previous=app._rinoAfkRuntime
 if type(previous)=='table'and type(previous.dispose)=='function'then pcall(previous.dispose)end
 -- Migrate the first AFK builds, which did not register a runtime owner.
 -- Only recognize our own guard; leave unrelated FPS hooks intact.
 local debug=host.debug;local seen={}
 local function visit(fn,depth)
  if type(fn)~='function'or seen[fn]or depth>6 or not debug or type(debug.getupvalue)~='function'then return end
  seen[fn]=true
  for i=1,24 do
   local ok,name,value=pcall(debug.getupvalue,fn,i)
   if not ok or not name then break end
   if type(value)=='table'and value.fpsGuard==fn and type(value.enter)=='function'and type(value.maintain)=='function'and type(value.saved)=='table'and type(value.restore)=='function'and type(value.fpsSetter)=='function'then
    local normal=value.requestedFps~=1 and value.requestedFps or value.fps
    if type(host.getfenv)=='function'then
     local ok,env=pcall(host.getfenv,fn);local owner=ok and type(env)=='table'and env.AfkMode
     if type(owner)=='table'and owner.graphics==value and type(owner.dispose)=='function'then pcall(owner.dispose)end
    end
    pcall(value.restore)
    if type(normal)=='number'and normal~=1 and type(app.getMaxFps)=='function'and type(app.setMaxFps)=='function'then
     local ok,current=pcall(app.getMaxFps);if ok and current==1 then pcall(app.setMaxFps,normal)end
    end
   elseif type(value)=='function'then visit(value,depth+1)end
  end
 end
 visit(app.setMaxFps,0)
end
function RinoAfkGraphics.new(host)
 local G={saved={},map=nil,active=false}
 local properties={
  {'getDrawFlags','setDrawFlags',0}, {'getShader','setShader',''},
  {'isDrawingLights','setDrawLights',false}, {'isDrawingNames','setDrawNames',false},
  {'isDrawingTexts','setDrawTexts',false}, {'isDrawingHealthBars','setDrawHealthBars',false},
  {'isDrawingManaBar','setDrawManaBar',false}, {'isDrawingHarmony','setDrawHarmony',false}
 }
 local function call(fn,...)
  if type(fn)~='function'then return false end
  return pcall(fn,...)
 end
 local app=host.app
 local function desiredCap()
  if G.active then return 1 end
  if G.backgroundFps and G.normalFps>0 then return math.min(G.backgroundFps,G.normalFps)end
  return G.backgroundFps
 end
 local function updateCap()
  if not app then return end
  if not G.active and not G.backgroundFps then
   if not G.fpsGuard then return end
   if app.setMaxFps==G.fpsGuard then
    app.setMaxFps=G.fpsSetter
    local ok,current=call(app.getMaxFps)
    if ok and current==G.appliedFps then call(G.fpsSetter,G.normalFps)end
   end
   if app._rinoAfkGraphics==G then app._rinoAfkGraphics=nil end
   G.fpsGuard,G.fpsSetter,G.normalFps,G.appliedFps=nil,nil,nil,nil
   return
  end
  if not G.fpsGuard then
   local previous=app._rinoAfkGraphics
   if previous and previous~=G and type(previous.restore)=='function'then pcall(previous.restore)end
   local ok,value=call(app.getMaxFps)
   if not ok or type(value)~='number'or type(app.setMaxFps)~='function'then return end
   local setter=app.setMaxFps
   G.normalFps,G.fpsSetter=value,setter
   local guard
   guard=function(value,...)
    if G.fpsGuard~=guard or app._rinoAfkGraphics~=G then return setter(value,...)end
    -- Some options panels echo the rendered cap while the client is hidden.
    if type(value)=='number'and value~=G.appliedFps then G.normalFps=value end
    local limit=desiredCap()
    local result=setter(limit,...)
    G.appliedFps=limit
    return result
   end
   G.fpsGuard=guard
   app._rinoAfkGraphics=G;app.setMaxFps=guard
  end
  local limit=desiredCap()
  if app.setMaxFps==G.fpsGuard and limit~=G.appliedFps and call(G.fpsSetter,limit)then G.appliedFps=limit end
 end
 function G.setBackgroundCap(fps)
  if G.backgroundFps==fps then return end
  G.backgroundFps=fps
  updateCap()
 end
 function G.enter()
  if G.active then return true end
  G.active=true;G.saved={};G.map=host.map()
  updateCap()
  if G.map then
   for _,p in ipairs(properties)do
    local ok,value=call(G.map[p[1]],G.map)
    if ok and value~=nil and type(G.map[p[2]])=='function'then
     local applied=call(G.map[p[2]],G.map,p[3])
     if applied then G.saved[#G.saved+1]={getter=p[1],setter=p[2],before=value,applied=p[3]}end
    end
   end
  end
  return true
 end
 function G.maintain()
  if not G.fpsGuard or app.setMaxFps~=G.fpsGuard or not G.appliedFps then return end
  local ok,value=call(app.getMaxFps)
  if ok and value==G.normalFps and value~=G.appliedFps then call(G.fpsSetter,G.appliedFps)end
 end
 function G.restore()
  if not G.active then return end
  G.active=false
  updateCap()
  local ok,current=pcall(host.map);if not ok then current=nil end
  -- Only query the current live map; never dereference a cached old widget.
  if current and current==G.map then
   for i=#G.saved,1,-1 do
    local p=G.saved[i];local ok,value=call(current[p.getter],current)
    if ok and value==p.applied then call(current[p.setter],current,p.before)end
   end
  end
  G.map=nil;G.saved={}
 end
 function G.dispose()
  G.backgroundFps=nil
  if G.active then G.restore()else updateCap()end
 end
 return G
end
