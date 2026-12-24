-- Guard this bot's imported IDs against Aurera's loaded DAT. Never rewrite profiles.
local nativeThings, nativeGame, nativeItem = g_things, g_game, Item
local C = {version=1, warningLimit=6, skipped=0, warnings=0}
HelperClientCompat = C

local function isAureraDirectory()
  if not g_resources or type(g_resources.getWriteDir)~="function" then return false end
  local ok,path=pcall(g_resources.getWriteDir)
  if not ok or type(path)~="string" then return false end
  path=path:lower():gsub("\\","/"):gsub("/+","/")
  return (path.."/"):find("/otclientv8/aurera/",1,true)~=nil
end
C.isAurera=HelperClient and HelperClient.id=='aurera'
C.isTorment=HelperClient and HelperClient.id=='torment'
if not HelperClient then C.isAurera=isAureraDirectory() end
C.active=true
C.clientName=HelperClient and HelperClient.name or 'Cliente'

local seen={}
local function notice(key,message)
  C.skipped=C.skipped+1
  if seen[key] then return end
  seen[key]=true
  C.warnings=C.warnings+1
  if type(warn)~="function" then return end
  if C.warnings<=C.warningLimit then
    warn(C.clientName..": "..message..". Se conserva en tus ajustes.")
  elseif C.warnings==C.warningLimit+1 then
    warn(C.clientName..": se omitieron mas valores incompatibles; tus ajustes originales se conservan.")
  end
end

local function integer(value)
  local n=tonumber(value)
  if not n or n~=n or n==math.huge or n==-math.huge or n%1~=0 then return nil end
  return n
end

local catalogs,signature={},nil
local function datState()
  if not nativeThings or type(nativeThings.isDatLoaded)~="function" then return false end
  local ok,loaded=pcall(nativeThings.isDatLoaded)
  if not ok or not loaded then catalogs={};signature=nil;return false end
  if type(nativeThings.getDatSignature)=="function" then
    local read,current=pcall(nativeThings.getDatSignature)
    if read and current~=signature then catalogs={};signature=current end
  end
  return true
end

local function catalog(category)
  if not datState() then return nil end
  if catalogs[category] then return catalogs[category] end
  if type(nativeThings.getThingTypes)~="function" then return nil end
  local ok,types=pcall(nativeThings.getThingTypes,category)
  if not ok or type(types)~="table" then return nil end
  local result={ids={},count=0,maxId=0}
  for _,thing in pairs(types) do
    local read,id=pcall(function() return thing:getId() end)
    id=read and integer(id) or nil
    if id and id>0 and (category~=0 or id>=100) and not result.ids[id] then
      result.ids[id]=true
      result.count=result.count+1
      if id>result.maxId then result.maxId=id end
    end
  end
  if result.count==0 then return nil end
  catalogs[category]=result
  return result
end

local function valid(value,category)
  local id=integer(value)
  if not id or id<=0 or (category==0 and id<100) then return false end
  local known=catalog(category)
  return known~=nil and known.ids[id]==true
end

local function invalid(value,category)
  local known=catalog(category)
  if not known then
    notice("dat-unavailable","el catalogo DAT no esta disponible; se omite la accion")
  else
    notice(tostring(category)..":"..tostring(value),"el ID "..tostring(value).." no existe en el catalogo "..tostring(category))
  end
end

function C.refresh()
  catalogs={};signature=nil
  if not C.active then return true end
  return catalog(0)~=nil
end

function C.isValidItemId(value)
  if not C.active then return true end
  return valid(value,0)
end

-- Aurera's shipped spell catalog uses 6..10 for promotions. Imported Helper
-- profiles also use 11..15; both spellings resolve to the same base vocation.
function C.baseVocation(value)
  local id=tonumber(value)
  if not C.active or not id then return id end
  if C.isTorment and id==9 then return 5 end
  if id>=6 and id<=10 and id%1==0 then return id-5 end
  if id>=11 and id<=15 and id%1==0 then return id-10 end
  return id
end

function C.itemIdForDisplay(value)
  if not C.active then return value end
  local id=integer(value)
  if id==0 or value==nil then return 0 end
  if valid(value,0) then return id end
  invalid(value,0)
  return 0
end

function C.itemIdFromWidget(widget)
  local actual=widget:getItemId()
  local state=widget._aureraItemDisplay
  if state and actual~=0 then state.missing=nil end
  return state and state.missing or actual
end

-- A foreign item is visually empty, but remains the logical value of this
-- control until the user edits it. Initial painting must not fire handlers
-- which delete a supply/rule when they see an empty item.
function C.setItemIdForDisplay(widget,value)
  if not C.active then return widget:setItemId(value) end
  local displayed=C.itemIdForDisplay(value)
  local missing=value~=nil and tonumber(value)~=0 and displayed==0
  local state=widget._aureraItemDisplay
  if not missing and not state then return widget:setItemId(displayed) end
  if not state then
    state={getter=widget.getItemId,setter=widget.setItemId,epoch=0}
    widget._aureraItemDisplay=state
  end
  local previousMissing=state.missing
  if widget.onItemChange~=state.wrapper then state.callback=widget.onItemChange end
  state.wrapper=function(...)
    state.epoch=state.epoch+1
    state.missing=nil
    if type(state.callback)=='function' then return state.callback(...) end
  end
  state.missing=missing and tonumber(value) or nil
  if missing then
    widget.onItemChange=nil
    local ok,result=pcall(state.setter,widget,displayed)
    widget.onItemChange=state.wrapper
    assert(ok,result)
    return result
  end
  widget.onItemChange=state.wrapper
  local epoch=state.epoch
  local result=state.setter(widget,displayed)
  -- Clearing an empty-looking placeholder is still an intentional logical edit.
  if previousMissing and displayed==0 and epoch==state.epoch then state.wrapper(widget) end
  return result
end

function C.createItem(value,...)
  if not nativeItem or type(nativeItem.create)~="function" then return nil end
  if not C.active then return nativeItem.create(value,...) end
  if not valid(value,0) then invalid(value,0);return nil end
  return nativeItem.create(integer(value),...)
end

function C.getThingType(value,category,...)
  if not nativeThings or type(nativeThings.getThingType)~="function" then return nil end
  if not C.active then return nativeThings.getThingType(value,category,...) end
  category=category==nil and 0 or integer(category)
  if category==nil or category<0 or category>3 then
    notice("category:"..tostring(category),"se omite una categoria de objetos desconocida")
    return nil
  end
  if not valid(value,category) then invalid(value,category);return nil end
  return nativeThings.getThingType(integer(value),category,...)
end

-- Validate before a context helper can construct a native item or send its ID.
-- Exported for helpers whose closure still points to the client's original APIs.
function C.allowItemAction(value)
  if not C.active then return true end
  if valid(value,0) then return true end
  invalid(value,0)
  return false
end

function C.status()
  local known=C.active and catalog(0) or nil
  return {active=C.active,ready=known~=nil,items=known and known.count or 0,
    maxItemId=known and known.maxId or 0,skipped=C.skipped,warnings=C.warnings}
end

if C.active then
  -- Replace only references in this game_bot environment. Native tables/classes
  -- and other bot contexts keep their original function identities.
  local function proxyFor(original,overrides)
    if type(original)=="table" then
      for key,value in pairs(original) do
        -- Native signals must remain on the real game table, including
        -- signals installed after this sandbox was created.
        if overrides[key]==nil and not (type(key)=='string' and key:sub(1,2)=='on') then overrides[key]=value end
      end
    end
    local meta
    meta={__index=original,__newindex=function(self,key,value)
      if type(key)=='string' and key:sub(1,2)=='on' then original[key]=value
      else
        -- rawset is not exported by game_bot; temporarily detach our own
        -- metatable to store sandbox-only fields without changing the client.
        setmetatable(self,nil);self[key]=value;setmetatable(self,meta)
      end
    end}
    return setmetatable(overrides,meta)
  end
  if nativeThings then
    g_things=proxyFor(nativeThings,{getThingType=C.getThingType})
  end
  if nativeItem and type(nativeItem.create)=="function" then
    Item=proxyFor(nativeItem,{create=C.createItem})
  end
  if nativeGame then
    local proxy={}
    local function guard(name,empty)
      local original=nativeGame[name]
      if type(original)~="function" then return end
      proxy[name]=function(value,...)
        if not C.allowItemAction(value) then return empty end
        return original(integer(value),...)
      end
    end
    guard("useInventoryItem",false)
    guard("useInventoryItemWith",false)
    guard("equipItemId",false)
    guard("findPlayerItem",nil)
    guard("requestStashRetrieveItem",false)
    guard("stashWithdraw",false)
    g_game=proxyFor(nativeGame,proxy)
  end
end

-- Change 277: old protocols (8.60, Pazzur Ravnica) never send the player's vocation, so
-- getVocation() stays 0, and they send no spell cooldowns. The bot looks at the player once
-- ("You see yourself. You are a master sorcerer.") and keeps the answer per character:
-- C.selfVocation() is the client id (1-5, promoted 11-15). C.creatureVocation(creature)
-- adds the vocation another bot user sends over Navi. C.hasCooldownPackets() is false below 8.70.
local function clientVersion()
  local ok,version=pcall(function() return nativeGame and nativeGame.getClientVersion and nativeGame.getClientVersion() end)
  version=ok and tonumber(version)or nil
  if not version or version<=0 then
    ok,version=pcall(function()return nativeGame.getProtocolVersion()end);version=ok and tonumber(version)or nil
  end
  if version and version>0 and version<100 then version=math.floor(version*100+0.5)end
  return version and version>0 and version or nil
end
function C.hasCooldownPackets()
  local version=clientVersion()
  return not version or version>=870
end
-- Protocols below 9.50 do not tell the client the player's vocation.
local function vocationUnsent()
  local version=clientVersion()
  return version~=nil and version<950
end
local VOCATION_WORDS={
  {3,{"sorcerer","hechicero","hechicera","feiticeiro","feiticeira","wizard","mage"}},
  {4,{"druid","druida","prophet","prohpet","saintes","saintess"}},
  {2,{"paladin","paladina","paladino","guardian","force archer"}},
  {1,{"knight","caballero","caballera","cavaleiro","cavaleira","champion","blader"}},
  {5,{"monk","monje","monja","monge"}}}
local PROMOTION_WORDS={"master","elder","royal","elite","exalted","maestro","anciano","anciana","mayor","real","mestre","exaltado","exaltada",
  "wizard","prophet","prohpet","guardian","champion","blader","saintes","saintess","force archer"}
local function normalizedText(text)
  text=tostring(text or''):lower():gsub('%s+',' ')
  for from,to in pairs({['á']='a',['é']='e',['í']='i',['ó']='o',['ú']='u',['ê']='e',['â']='a',['ã']='a',['õ']='o',['ç']='c',
    ['Á']='a',['É']='e',['Í']='i',['Ó']='o',['Ú']='u',['Ê']='e',['Â']='a',['Ã']='a',['Õ']='o',['Ç']='c'})do text=text:gsub(from,to)end
  return text
end
local function hasWord(text,word)return text:find('%f[%a]'..word..'%f[^%a]')~=nil end
function C.parseVocation(text)
  text=normalizedText(text)
  local codes={ek=11,rp=12,ms=13,ed=14,em=15,mk=5,sorc=3}
  local code=codes[text:match('^%s*(.-)%s*$')]
  if code then return code end
  if text:find('you have no vocation',1,true)or text:find('no tienes vocacion',1,true)or text:find('voce nao tem vocacao',1,true)then return 0 end
  -- Names and guild ranks can also contain vocation words. Read the job sentence.
  local description=text:match("%f[%a]you are ([^%.]+)") or
    text:match("%f[%a]he is ([^%.]+)") or text:match("%f[%a]she is ([^%.]+)")or
    text:match('%f[%a]eres ([^%.]+)')or text:match('%f[%a]voce e ([^%.]+)')or text:match('%f[%a]tu es ([^%.]+)')
  if description then
    text=description:match("^(.-)%s+of%s+") or description
    text=text:match("^([^,]+)") or text
  elseif text:find("you see",1,true)or text:match('^%s*ves ')or text:match('^%s*te ves ')or text:match('^%s*voce ve ')then return nil end
  local detected
  for _,row in ipairs(VOCATION_WORDS) do
    for _,word in ipairs(row[2]) do
      if hasWord(text,word) then
        local id=row[1]
        for _,promotion in ipairs(PROMOTION_WORDS) do
          if hasWord(text,promotion)then id=id+10;break end
        end
        if detected and C.baseVocation(detected)~=row[1]then return nil end
        detected=id;break
      end
    end
  end
  return detected
end
local function selfName()
  local ok,name=pcall(function() return player and player:getName() end)
  return ok and type(name)=="string" and name or nil
end
local function rawSelfVocation()
  local ok,id=pcall(function() return player and player:getVocation() end)
  return ok and tonumber(id) or nil
end
local function learnedVocation()
  local saved=type(storage)=="table" and storage.helperSelfVocation or nil
  local name=selfName()
  if type(saved)=='table'and name and type(saved.name)=='string'and saved.name:lower()==name:lower()then
    if saved.scope and saved.scope~=C.vocationScope()then return nil end
    local id=integer(saved.id);local base=C.baseVocation(id)
    if base and base>=0 and base<=5 then return id end
  end
  return nil
end
function C.vocationScope()
  local ok,path=pcall(function()return g_resources.getWriteDir()end)
  local okWorld,world=pcall(function()return nativeGame.getWorldName()end)
  return(ok and type(path)=='string'and path:lower():gsub('\\','/')or tostring(HelperClient and HelperClient.id or'generic'))..'|'..
    tostring(clientVersion()or'?')..'|'..(okWorld and tostring(world or'')or'')
end
local function listedSelfVocation()
  local name=selfName()
  local list=type(storage)=="table" and storage.playerList or nil
  local vocations=type(list)=="table" and list.vocations or nil
  if not name or type(vocations)~="table" then return nil end
  -- Player List stores base vocations by character; do not turn this fallback into
  -- a confirmed self-look, so the automatic look can still learn the promotion.
  local key=name:gsub("^%s*(.-)%s*$","%1"):lower()
  return C.parseVocation(vocations[key] or vocations[name])
end
function C.selfVocation()
  local raw=rawSelfVocation()
  if C.isTorment and raw==9 then
    local learned=learnedVocation()
    return learned and C.baseVocation(learned)==5 and learned or 5
  end
  if not vocationUnsent()and raw and raw~=0 then return raw end
  return learnedVocation()or listedSelfVocation()or(C.isTorment and raw==9 and 5)or 0
end
-- Retry quickly at login, then every five minutes until a self-look is understood.
-- A manual self-look is accepted at any time, including delayed server replies.
local selfLook={pendingAt=nil,tries=0,nextAt=0,name=nil,scope=nil}
C.selfLook=selfLook
function C.isSelfLook(text)
  local lower=normalizedText(text);local name=selfName()
  local lookedName=lower:match('^%s*you see (.-)[%.%(]')
  lookedName=lookedName and lookedName:gsub('^%s*(.-)%s*$','%1')
  return lookedName=='yourself'or(name and lookedName==normalizedText(name))or
    lower:match('^%s*te ves .-ti mism[oa]')~=nil or lower:match('^%s*ves .-ti mism[oa]')~=nil or
    lower:match('^%s*voce ve .-mesm[oa]')~=nil
end
function C.requestSelfLook()
  local time=tonumber(now)or 0
  if selfLook.lastAt and time>=selfLook.lastAt and time-selfLook.lastAt<3000 then return false end
  local ok,online=pcall(function()return nativeGame.isOnline()end)
  if not ok or not online or not player or type(nativeGame.look)~='function'then return false end
  selfLook.lastAt=time;selfLook.pendingAt=time
  local sent,result=pcall(nativeGame.look,player)
  if not sent or result==false then selfLook.pendingAt=nil;return false end
  return true
end
local VOCATION_LABELS={[0]='Sin vocacion',[1]='Knight',[2]='Paladin',[3]='Sorcerer',[4]='Druid',[5]='Monk',
  [11]='Elite Knight',[12]='Royal Paladin',[13]='Master Sorcerer',[14]='Elder Druid',[15]='Exalted Monk'}
function C.vocationLabel(id)
  id=integer(id)
  if C.isTorment and id==9 then id=5 elseif id and id>=6 and id<=10 then id=id+5 end
  return VOCATION_LABELS[id]or(id and'ID '..id)or'--'
end
function C.vocationStatus()
  local raw=rawSelfVocation();local learned=learnedVocation()
  if C.isTorment and raw==9 and learned and C.baseVocation(learned)~=5 then learned=nil end
  local source=C.isTorment and raw==9 and not learned and'server-mapping'or not vocationUnsent()and raw and raw~=0 and'native'or learned and'self-look'or listedSelfVocation()and'player-list'or
    C.isTorment and raw==9 and'server-mapping'or'unknown'
  return{build='vocations-2026-12-09-1',name=selfName(),protocol=clientVersion(),raw=raw,id=C.selfVocation(),source=source,
    scope=C.vocationScope(),confirmedAt=selfLook.confirmedAt,pending=selfLook.pendingAt~=nil}
end
local reportAt=-10000
local function reportVocation()
  local time=tonumber(now)or 0
  if time-reportAt<5000 or not ApiCompat or type(ApiCompat.writeDiagnostic)~='function'or not json or type(json.encode)~='function'then return end
  local status=C.vocationStatus();if not status.name then return end
  reportAt=time;pcall(function()ApiCompat.writeDiagnostic('vocation-'..status.name:gsub('[^%w_-]','_')..'.json',json.encode(status,2))end)
end
if type(macro)=="function" and type(onTextMessage)=="function" then
  macro(1000,function()
    local name=selfName()
    local scope=C.vocationScope()
    if selfLook.name~=name or selfLook.scope~=scope then
      selfLook.name=name;selfLook.scope=scope;selfLook.pendingAt=nil;selfLook.tries=0;selfLook.nextAt=0;selfLook.lastAt=nil;selfLook.confirmedAt=nil
    end
    reportVocation()
    if not name or not vocationUnsent() then return end
    local time=tonumber(now) or 0
    if time<selfLook.nextAt then return end
    if C.requestSelfLook()then
      selfLook.tries=selfLook.tries+1
      selfLook.nextAt=time+(selfLook.confirmedAt and 300000 or selfLook.tries<5 and 30000 or 300000)
    end
  end)
  onTextMessage(function(mode,text)
    if not vocationUnsent() or type(text)~="string" then return end
    local name=selfName()
    if not C.isSelfLook(text)or not name then return end
    local id=C.parseVocation(text)
    if not id then return end
    if C.isTorment and rawSelfVocation()==9 and C.baseVocation(id)~=5 then return end
    local time=tonumber(now)or 0
    selfLook.pendingAt=nil;selfLook.confirmedAt=time;selfLook.nextAt=time+300000
    local saved=storage.helperSelfVocation
    if learnedVocation()==id and type(saved)=='table'and saved.scope==C.vocationScope()then return end
    storage.helperSelfVocation={name=name,id=id,at=os.time(),scope=C.vocationScope()}
    if HelperProfiles and type(HelperProfiles.save)=="function" then pcall(HelperProfiles.save) end
    if type(info)=="function" then pcall(info,"Vocacion de "..name.." aprendida: "..id.." (el servidor no la envia).") end
  end)
end
local NAVI_VOCATIONS={EK=11,RP=12,MS=13,ED=14,EM=15,Knight=1,Paladin=2,Sorcerer=3,Druid=4,Monk=5}
local naviCache={at=-10000,byName={}}
local function naviVocation(name)
  if type(name)~="string" or not BotServer or type(BotServer.getMemberSnapshot)~="function" then return nil end
  local time=tonumber(now) or 0
  if time-naviCache.at>=1000 or time<naviCache.at then
    naviCache.at,naviCache.byName=time,{}
    local ok,snapshot=pcall(BotServer.getMemberSnapshot)
    if ok and type(snapshot)=="table" then
      for who,info in pairs(snapshot) do
        if type(who)=="string" and type(info)=="table" then naviCache.byName[who:lower()]=NAVI_VOCATIONS[info.vocation] end
      end
    end
  end
  return naviCache.byName[name:lower()]
end
function C.creatureVocation(creature)
  if not creature then return nil end
  local okLocal,isLocal=pcall(function() return creature:isLocalPlayer() end)
  if okLocal and isLocal then return C.selfVocation() end
  local ok,id=pcall(function() return creature:getVocation() end)
  id=ok and tonumber(id) or nil
  if C.isTorment and id==9 then return 5 end
  if not vocationUnsent()and id and id~=0 then return id end
  local okName,name=pcall(function() return creature:getName() end)
  return(okName and naviVocation(name))or(not vocationUnsent()and id)or 0
end
