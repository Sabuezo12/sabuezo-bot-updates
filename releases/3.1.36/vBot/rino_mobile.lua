-- RinoBot Mobile: personal local spool. No private data is sent to shared Navi rooms.
if RinoMobile and RinoMobile.stop then pcall(RinoMobile.stop) end
local M={alive=true};RinoMobile=M
function M.stop() M.alive=false end
setDefaultTab('Tools')
storage.rinoMobile=type(storage.rinoMobile)=='table' and storage.rinoMobile or {}
local C=storage.rinoMobile
if C.enabled==nil then C.enabled=true end
C.events=type(C.events)=='table' and C.events or {pm=true,pk=true,death=true,lowhp=true,levelup=true,skillup=true}
C.photos=type(C.photos)=='table' and C.photos or {pk=true,death=true}
local DIR='rino_mobile';local boot=os.time();local session=tostring(boot)..'-'..math.random(100000,999999)
local sequence=0;local last={}
local function try(fn,...) if type(fn)~='function' then return nil end;local ok,v=pcall(fn,...);if ok then return v end end
local function safe(s) return tostring(s or ''):gsub('[^%w]',function(c)return string.format('_%02x',string.byte(c))end):sub(1,78) end
local world=try(function()return g_game.getWorldName()end) or (HelperClient and HelperClient.id) or 'servidor'
local charName=try(function()return player:getName()end) or 'personaje'
local localId=(safe(world)..'__'..safe(charName)):sub(1,120)
local function path(folder,name) return DIR..'/'..folder..'/'..name..'.json' end
local function dirs()
  for _,d in ipairs({DIR,DIR..'/states',DIR..'/outbox',DIR..'/commands',DIR..'/acks',DIR..'/ledger'}) do
    if not g_resources.directoryExists(d) then g_resources.makeDir(d) end
  end
end
-- verify=false: sin releer el archivo (estado que se reescribe cada pocos segundos). Avisos, acuses y
-- control de duplicados si se releen: perderlos si importa.
local function write(p,v,verify)
  local data=json.encode(v);if g_resources.writeFileContents(p,data)==false then return false end
  if verify==false then return true end
  return g_resources.fileExists(p) and g_resources.readFileContents(p)==data
end
local function read(p)
  if not g_resources.fileExists(p) then return nil end
  local ok,v=pcall(function()return json.decode(g_resources.readFileContents(p))end);if ok and type(v)=='table' then return v end
end
local function countFiles(folder)
  local list=try(g_resources.listDirectoryFiles,DIR..'/'..folder,false,false) or {};return #list
end
local function uid() sequence=sequence+1;return session..'-'..sequence end
function M.isOn() return M.alive and C.enabled==true end
-- Los avisos de la app siguen las casillas de la ventana "Notificaciones celular" (RinoNotify):
-- Aviso = notificacion en la app, Foto = captura enviada a la app, Guardar = captura solo en la PC.
local function notifyApi(name) return RinoNotify and type(RinoNotify[name])=='function' and RinoNotify[name] end
local function eventConf(key)
  local f=notifyApi('eventConf')
  if f then local ok,c=pcall(f,key);if ok and type(c)=='table' then return c end end
  return {alert=C.events[key]==true,shot=C.photos[key]==true,save=false}
end
function M.wants(key) local c=eventConf(key);return M.isOn() and (c.alert or c.shot or c.save)==true end
local function settingsSnapshot()
  local f=notifyApi('getSettings');if not f then return nil end
  local ok,s=pcall(f);if ok and type(s)=='table' then return s end
end
-- Una sola vez: la configuracion propia anterior de la app se suma a la ventana, para no perder avisos ni fotos.
if not C.mergedIntoNotify and notifyApi('applySettings') then
  local patch={events={}}
  for _,key in ipairs({'pm','pk','death','lowhp','levelup','skillup','player','periodic'}) do
    local p,any={},false;if C.events[key]==true then p.alert=true;any=true end;if C.photos[key]==true then p.shot=true;any=true end
    if any then patch.events[key]=p end
  end
  if pcall(RinoNotify.applySettings,patch) then C.mergedIntoNotify=true end
end
local TYPES={pm='pm',pk='pk',death='death',lowhp='lowHealth',levelup='level',skillup='skill',player='player',periodic='report',supplies='supplies',cap='capacity'}
local TITLES={pm='Mensaje privado',pk='Ataque de jugador',death='Muerte',lowhp='Vida baja',levelup='Subida de nivel',skillup='Subida de skill',player='Jugador en pantalla',periodic='Reporte',supplies='Pocos suministros',cap='Sin capacidad'}
-- Estadisticas: el servidor calcula XP/hora, niveles, skills, muertes y tiempo en linea con estos contadores.
C.deaths=tonumber(C.deaths) or 0
-- Skills para estadisticas. El porcentaje de progreso distingue una subida real (se reinicia) de un
-- buff (sube el nivel y el porcentaje sigue igual). Algunos clientes dan 0 como skill base: se usa el normal.
local function positive(f) local v=try(f); v=tonumber(v); if v and v>0 then return v end end
local function skillsSnapshot()
  local s={ml=positive(function()return player:getBaseMagicLevel()end) or try(function()return player:getMagicLevel()end),
    pml=try(function()return player:getMagicLevelPercent()end)}
  for i=0,6 do
    s['s'..i]=positive(function()return player:getSkillBaseLevel(i)end) or try(function()return player:getSkillLevel(i)end)
    s['p'..i]=try(function()return player:getSkillLevelPercent(i)end)
  end
  return s
end
-- Skills y ajustes cambian poco: los skills se leen cada 20 s (el servidor toma una muestra por minuto)
-- y los ajustes solo cuando la ventana de avisos dice que cambiaron (o cada 60 s, por si acaso).
local skillsCache,skillsAt,settingsCache,settingsAt,settingsVersion=nil,0,nil,0,nil
local function cachedSkills()
  local t=os.time();if not skillsCache or t-skillsAt>=20 then skillsCache=skillsSnapshot();skillsAt=t end
  return skillsCache
end
local function cachedSettings(force)
  local t=os.time();local v=RinoNotify and RinoNotify.version
  if force or not settingsCache or v~=settingsVersion or t-settingsAt>=60 then
    settingsCache=settingsSnapshot();settingsAt=t;settingsVersion=v
  end
  return settingsCache
end
local function capture(callback,attempt)
  attempt=attempt or 1
  RinoNotify.capture('mobile',function(file,why)
    if not M.alive then return end
    if not file and why=='throttled' and attempt<3 then schedule(3100,function()capture(callback,attempt+1)end);return end
    callback(file,why)
  end)
end
function M.onNotify(key,detail,sender)
  if key=='death' and M.isOn() then C.deaths=(tonumber(C.deaths) or 0)+1 end -- cuenta siempre, aunque el aviso este apagado
  if not M.wants(key) or not TYPES[key] then return end
  -- Solo con el cliente sin tocar (minutos de RinoNotify.idleMin): mientras juegas aqui no llega nada al celular.
  local away=notifyApi('isAway');if away and try(away)==false then return end
  local conf=eventConf(key)
  local t=os.time();local cd=(key=='pm' or key=='levelup' or key=='skillup') and 0 or 30
  if last[key] and t-last[key]<cd then return end;last[key]=t
  if countFiles('outbox')>=200 then
    C.droppedEvents=(tonumber(C.droppedEvents) or 0)+1
    if not last.queueWarning or t-last.queueWarning>=60 then last.queueWarning=t;try(warn,'RinoBot Mobile: cola de avisos llena. Revisa el enlace de PC; no se pudo guardar un aviso nuevo.') end
    return
  end
  local text=tostring(detail or '')
  if key=='pm' and sender then local prefix=tostring(sender)..': ';if text:sub(1,#prefix)==prefix then text=text:sub(#prefix+1) end end
  local event={id=uid(),localId=localId,session=session,type=TYPES[key],title=TITLES[key],text=text,sender=tostring(sender or ''),at=t*1000}
  if conf.alert and not write(path('outbox',event.id),event) then return end
  -- "Guardar" solo toma la captura aqui si Telegram esta apagado; si esta encendido, RinoNotify ya la guarda.
  local telegramOn=notifyApi('isOn') and try(RinoNotify.isOn)==true
  local wantShot=conf.shot or (conf.save and not telegramOn)
  if wantShot and RinoNotify and type(RinoNotify.capture)=='function' then
    capture(function(file,why)
      if not M.alive or not file then return end
      if not conf.shot then
        -- "Guardar": la captura se queda en la PC; se anota con su alarma para poder borrarla desde el celular
        if conf.alert then local link={id=uid(),localId=localId,session=session,link=file,eventId=event.id,at=os.time()*1000};write(path('outbox',link.id),link) end
        return
      end
      local caption=event.title..(text~='' and (': '..text:sub(1,200)) or '')
      local job={id=uid(),localId=localId,session=session,photo=file,eventId=conf.alert and event.id or nil,caption=caption,at=os.time()*1000}
      write(path('outbox',job.id),job)
    end)
  end
end
local function currentState(freshSettings)
  local naviStatus,naviState
  if GameBotServerTransport and type(GameBotServerTransport.getStatus)=='function' then
    local ok,a,b=pcall(GameBotServerTransport.getStatus);if ok then naviStatus,naviState=a,b end
  end
  return {localId=localId,session=session,sessionStartedAt=boot*1000,name=charName,world=world,
    hp=try(hppercent),mp=try(manapercent),level=try(function()return player:getLevel()end),
    position=try(function()return player:getPosition()end),online=try(function()return g_game.isOnline()end)==true,
    paused=HelperPause and try(HelperPause.isPaused)==true or false,at=os.time()*1000,
    exp=try(function()return player:getExperience()end),skills=cachedSkills(),deaths=tonumber(C.deaths) or 0,
    cap=try(freecap),stamina=try(stamina),
    navi={connected=naviState=='connected',status=naviStatus or 'Sin conexion'},settings=cachedSettings(freshSettings)}
end
-- El enlace de PC da por desconectado al personaje tras 10 s sin estado: se escribe cada 3 s.
-- Apagado (interruptor de la ventana): se escribe una vez como desconectado y no se vuelve a escribir.
local function writeState(freshSettings)
  local s=currentState(freshSettings);if not C.enabled then s.online=false end
  return write(path('states',localId),s,false)
end
local function result(command,status,reason)
  write(path('acks',command.id),{id=command.id,localId=localId,status=status,reason=reason})
end
local function process(command)
  if type(command)~='table' or type(command.id)~='string' or not command.id:match('^[%w%-]+$') then return end
  if command.localId~=localId or command.session~=session then result(command,'failed','Cambio de personaje o sesion');return end
  if not M.isOn() or try(function()return g_game.isOnline()end)~=true then result(command,'failed','Bot movil apagado o personaje desconectado');return end
  if not tonumber(command.expiresAt) or os.time()*1000>=command.expiresAt or (tonumber(command.createdAt) or 0)<boot*1000 then result(command,'expired','Orden vencida o anterior a esta sesion');return end
  local ledgerPath=path('ledger',command.id)
  local prior=read(ledgerPath)
  if prior then result(command,prior.status or 'failed',prior.reason or 'Orden ya procesada; no se repite');return end
  -- Reserve durably BEFORE native action. A crash may make a result unknown, but never sends a PM twice.
  if not write(ledgerPath,{status='failed',reason='Resultado desconocido tras interrupcion; no se repite'}) then result(command,'failed','No se pudo guardar el control de duplicados');return end
  local function finish(status,reason)write(ledgerPath,{status=status,reason=reason});result(command,status,reason)end
  if command.kind=='pm' then
    local recipient,text=tostring(command.recipient or ''),tostring(command.text or '')
    if recipient=='' or recipient:find('[\r\n|]') or text=='' or #text>255 then finish('failed','Destinatario o texto no valido');return end
    local ok,res
    if type(talkPrivate)=='function' then ok,res=pcall(talkPrivate,recipient,text)
    elseif g_game and type(g_game.talkPrivate)=='function' then ok,res=pcall(g_game.talkPrivate,5,recipient,text)
    else finish('failed','Este cliente no expone envio de privados');return end
    finish(ok and res~=false and 'sent' or 'failed',ok and res~=false and 'Solicitado al cliente; no confirma lectura' or 'El cliente rechazo el privado')
  elseif command.kind=='pause' or command.kind=='resume' then
    if not HelperPause or type(HelperPause.setPaused)~='function' then finish('failed','Control de pausa no disponible');return end
    local ok,res=pcall(HelperPause.setPaused,command.kind=='pause');finish(ok and res~=false and 'applied' or 'failed',ok and 'Estado aplicado al bot' or 'Error al pausar')
  elseif command.kind=='photo' then
    if not RinoNotify or type(RinoNotify.capture)~='function' then finish('failed','Capturas no disponibles');return end
    capture(function(file,why)
      if not M.alive then return end
      if not file then finish('failed',tostring(why or 'No se pudo capturar'));return end
      local job={id=uid(),localId=localId,session=session,photo=file,caption='Captura solicitada',at=os.time()*1000}
      if write(path('outbox',job.id),job) then finish('applied','Captura creada; pendiente de transferencia') else finish('failed','No se pudo guardar la captura') end
    end)
  elseif command.kind=='settings' then
    local apply=notifyApi('applySettings')
    if not apply then finish('failed','Este bot no tiene la ventana de avisos (RinoNotify)');return end
    local ok,res,info=pcall(apply,command.settings)
    if ok and res then
      writeState(true)
      finish('applied','Ajustes guardados en el bot')
    else finish('failed',tostring(ok and info or res or 'No se pudieron aplicar los ajustes')) end
  else finish('failed','Orden desconocida') end
end
dirs()
local ui=setupUI([[
Panel
  height: 22
  HelperThemePower
    id: enabled
    anchors.left: parent.left
    anchors.top: parent.top
    width: 170
    height: 20
    text: RinoBot Mobile
  HelperThemeLabel
    id: state
    anchors.left: enabled.right
    anchors.right: parent.right
    anchors.top: parent.top
    margin-left: 6
    height: 20
    text: Enlace PC
]],parent)
ui.enabled:setOn(C.enabled)
ui.enabled.onClick=function() C.enabled=not C.enabled;ui.enabled:setOn(C.enabled);writeState(true) end
ui.enabled:setTooltip('Enlace personal con RinoBot Mobile. Inicia el servidor y el enlace de PC para vincular Android. Los privados no se comparten por Navi. Que avisos y fotos llegan se elige en "Notificaciones celular" o desde la app.')
macro(3000,function()
  if not M.alive or not C.enabled then return end
  writeState()
end)
-- Ordenes del celular: el enlace de PC reescribe este archivo cada ~2 s. Solo se interpreta cuando cambia
-- (casi siempre es la lista vacia); repetir una orden ya hecha no la repite gracias al control de duplicados.
local lastCommands
macro(1000,function()
  if not M.alive or not C.enabled then return end
  local p=path('commands',localId)
  if not g_resources.fileExists(p) then return end
  local raw=try(g_resources.readFileContents,p)
  if type(raw)~='string' or raw==lastCommands then return end
  lastCommands=raw
  local ok,input=pcall(json.decode,raw)
  if ok and type(input)=='table' and type(input.commands)=='table' then for _,command in ipairs(input.commands) do process(command) end end
end)
writeState(true)
