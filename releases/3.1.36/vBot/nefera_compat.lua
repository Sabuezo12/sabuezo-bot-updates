-- Nefera compatibility belongs to this executor, leaving vendor files intact
-- so the updater can verify their original hashes normally.
if not HelperClient or HelperClient.id~='nefera' then return end
local nativeUI,nativeResources=g_ui,g_resources
local compile=loadstring or load
local folder='/bot/'..modules.game_bot.contentsPanel.config:getCurrentOption().text
local fontMap={['sans-bold-16px']='rinobot-nefera-heading',['verdana-16px-rounded']='rinobot-nefera-heading'}
local function replace(source,needle,value)
  local out,start={},1
  while true do
    local first,last=source:find(needle,start,true)
    if not first then out[#out+1]=source:sub(start);return table.concat(out)end
    out[#out+1]=source:sub(start,first-1);out[#out+1]=value;start=last+1
  end
end
local function styleFonts(source)
  return source:gsub('[^\n]+',function(line)
    local prefix,font=line:match('^(%s*font:%s*)(.-)%s*$')
    return fontMap[font] and (prefix..fontMap[font]) or line
  end)
end
local function adaptLua(path,source)
  if path==folder..'/vBot/License.lua' then
    source=replace(source,'  if not pcall(platform.openUrl, script) then return finish(nil) end',
      '  local openProbe=type(platform.openDir)=="function" and platform.openDir or platform.openUrl\n'..
      '  if not pcall(openProbe, script:gsub("/","\\\\")) then return finish(nil) end')
  elseif path==folder..'/vBot/helper_home.lua' then
    source=replace(source,'  card.outfit:setAnimate(false)',"  portraitOption(card.outfit,'setAnimate',false)")
    source=replace(source,'  card.outfit:setDirection(2)',"  portraitOption(card.outfit,'setDirection',2)")
    -- Nefera installs a no-op setFixedCreatureSize shim. Its real size setter
    -- still takes pixels, so 100 overflows this 72x68 portrait; 0 fits its frame.
    source=replace(source,"local scalable=type(widget.setFixedCreatureSize)=='function'",'local scalable=false')
  elseif path==folder..'/vBot/api_compat.lua' then
    source=replace(source,"local scalable = type(widget.setFixedCreatureSize) == 'function'",'local scalable = false')
  end
  source=styleFonts(source)
  for old,new in pairs(fontMap)do
    source=replace(source,"'"..old.."'","'"..new.."'")
    source=replace(source,'"'..old..'"','"'..new..'"')
  end
  return source
end
-- Nefera's executor compiles files through a native closure. Use its context
-- compiler with the in-memory compatibility changes, without rewriting files.
dofile=function(path)
  assert(type(path)=='string'and not path:find('[%c:]'),'Nefera: ruta de modulo invalida.')
  path=path:gsub('\\','/'):gsub('^/+','')
  for part in path:gmatch('[^/]+')do assert(part~='.'and part~='..','Nefera: ruta fuera del bot.')end
  local full=folder..'/'..path
  local source=adaptLua(full,nativeResources.readFileContents(full))
  return assert(compile(source))()
end

g_ui=setmetatable({}, {__index=nativeUI})
g_ui.importStyleFromString=function(source)
  assert(type(source)=='string','Nefera: estilo invalido.')
  source=styleFonts(source)
  if type(nativeUI.importStyleFromString)=='function' then return nativeUI.importStyleFromString(source)end
  assert(type(nativeUI.loadUIFromString)=='function','Nefera: falta el cargador OTUI.')
  local widget=nativeUI.loadUIFromString(source..'\nUIWidget\n  visible: false\n  size: 0 0\n')
  assert(widget,'Nefera: no se pudieron cargar los estilos del bot.')
  widget:destroy()
  return true
end
g_ui.importStyle=function(path,...)
  if type(path)~='string'or path:sub(1,#folder+1)~=folder..'/'then return nativeUI.importStyle(path,...)end
  local parent=path:match('^(.*)/[^/]+$')
  local source=nativeResources.readFileContents(path):gsub('[^\n]+',function(line)
    local prefix,image=line:match('^(%s*image%-source:%s*)(.-)%s*$')
    return image and image~=''and image:sub(1,1)~='/'and(prefix..parent..'/'..image)or line
  end)
  return g_ui.importStyleFromString(source)
end
importStyle=function(source)
  assert(type(source)=='string','Nefera: estilo invalido.')
  if source:find('.otui',1,true)and not source:find('\n',1,true)then
    return g_ui.importStyle(folder..'/'..source:gsub('^/+',''))
  end
  return g_ui.importStyleFromString(source)
end

-- Reuse Nefera's readable bitmap fonts and their exact metrics. The aliases
-- are new names, so no native UI font is changed for the rest of the client.
local styles=modules and modules.client_styles
if styles and type(styles.importResources)=='function'then
  local root=nativeUI.getRootWidget()
  if root._rinoNeferaFontAliases~=2 then
    local directory=folder..'/_helper_client/font-cache'
    if not nativeResources.directoryExists(directory)then nativeResources.makeDir(directory)end
    for _,font in ipairs({{'verdana-9px','verdana-9px'},{'rinobot-nefera-heading','Verdana Bold-13px'}})do
      local path='/fonts/'..font[2]..'.otfont'
      if not nativeResources.fileExists(path)then path='/data'..path end
      assert(nativeResources.fileExists(path),'Nefera: falta la fuente '..font[2])
      local source=nativeResources.readFileContents(path)
      source=source:gsub('(name:%s*)[^\r\n]+',function(prefix)return prefix..font[1]end,1)
      local parent=path:match('^(.*)/[^/]+$')
      source=source:gsub('(texture:%s*)([^\r\n]+)',function(prefix,image)
        image=image:gsub('%s+$','')
        return prefix..(image:sub(1,1)=='/'and image or(parent..'/'..image))
      end,1)
      assert(nativeResources.writeFileContents(directory..'/'..font[1]..'.otfont',source)~=false,'Nefera: no se pudo guardar la fuente.')
    end
    styles.importResources(directory:gsub('^/+',''),'otfont')
    root._rinoNeferaFontAliases=2
  end
end
