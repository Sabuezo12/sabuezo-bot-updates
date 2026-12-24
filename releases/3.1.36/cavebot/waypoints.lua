-- Route numbers are a separate label: getText(), action and value remain
-- unchanged for route execution, recovery, extensions and saved .cfg files.
CaveBot.Waypoints = {}
local W = CaveBot.Waypoints
local buckets, marks = {}, {}
local dirty, queued, closed = true, false, false
local displayMacro
local BUCKET_SIZE = 16

-- Keep the existing palette's child descriptors aligned with the added controls.
-- This is presentation metadata only; missing metadata must not block startup.
local function appearanceChild(style,after,kind,id,color)
  local styles=HelperAppearance and HelperAppearance.metadata and HelperAppearance.metadata.styles
  if type(styles)~='table' or type(styles[style])~='table' or type(styles[kind])~='table' then return end
  local function copy(value)
    if type(value)~='table' then return value end
    local result={}
    for k,v in pairs(value) do result[k]=copy(v) end
    return result
  end
  local parent=styles[style]
  parent.children=parent.children or {}
  local index=#parent.children+1
  for i,child in ipairs(parent.children) do
    if child.id==id then return end
    if child.id==after then index=i+1 end
  end
  local child=copy(styles[kind])
  child.id=id
  if color then child.props=child.props or {};child.props.color=color end
  table.insert(parent.children,index,child)
end
appearanceChild('CaveBotAction',nil,'HelperThemeLabel','waypointNumber','#a9bbc6')
appearanceChild('CaveBotPanel','autoRecording','HelperThemePower','showWaypoints')
appearanceChild('HelperCaveBotPanel','autoRecording','HelperThemePower','showWaypoints')

local function key(position)
  return position.x..','..position.y..','..position.z
end

local function chain(widget,event,callback)
  local previous=widget[event]
  widget[event]=function(...)
    if type(previous)=='function' then previous(...)
    elseif type(previous)=='table' then
      for _,fn in ipairs(previous) do fn(...) end
    end
    callback(...)
  end
end

-- Only actions with a defined coordinate schema can create a map marker.
function W.position(action,value)
  local offset,minimum,maximum
  if action=='zonapz'then offset,minimum,maximum=1,3,4
  elseif action=='goto' then offset,minimum,maximum=1,3,4
  elseif action=='use' then offset,minimum,maximum=1,3,3
  elseif action=='usewith' then offset,minimum,maximum=2,4,4
  elseif action=='floorchange' then offset,minimum,maximum=1,8,8
  elseif action=='poscheck' then offset,minimum,maximum=3,5,5
  elseif action=='cleartile' then offset,minimum=1,3
  else return nil end
  if type(value)~='string' then return nil end
  local fields={}
  for part in (value..','):gmatch('(.-),') do fields[#fields+1]=part end
  if #fields<minimum or (maximum and #fields>maximum) then return nil end
  if action=='zonapz'and #fields==4 then
    if not fields[4]:match('^%s*%d+%s*$')or tonumber(fields[4])>10080 then return nil end
  end
  local position={x=tonumber(fields[offset]),y=tonumber(fields[offset+1]),z=tonumber(fields[offset+2])}
  for _,axis in ipairs({'x','y','z'}) do
    local n=position[axis]
    if not n or n~=math.floor(n) or n<0 or n>(axis=='z' and 15 or 65535) then return nil end
  end
  if position.x==65535 then return nil end -- Inventory positions are not map tiles.
  return position
end

-- Color del texto y relleno de la casilla (OTClientV8: setText(texto, color) y setFill).
-- Si el cliente no acepta color, se escribe el texto normal.
local colorText,colorFill=true,true
local NO_FILL='#00000000'
local function paint(tile,text,color)
  if colorText and color then
    local ok=pcall(tile.setText,tile,text,color)
    if ok then return end
    colorText=false
  end
  tile:setText(text)
end
local function fill(tile,color)
  if not colorFill or type(tile.setFill)~='function' then return end
  if not pcall(tile.setFill,tile,color or NO_FILL) then colorFill=false end
end
local function erase(mark)
  local tile=g_map.getTile(mark.position)
  if tile and tile:getText()==mark.text then tile:setText('') end
  if tile and mark.fill then fill(tile,NO_FILL) end
end

function W.clear()
  for _,mark in pairs(marks) do erase(mark) end
  marks={}
end

-- The waypoint the route is on: its number reads "> N." in yellow (the row itself is
-- painted by CaveBotAction's $focus style). Only the number label changes.
local NUMBER_COLOR,CURRENT_COLOR='#a9bbc6','#ffd84d'
local current=nil
function W.markCurrent()
  local list=CaveBot.actionList
  if not list then return end
  local focused=list:getFocusedChild()
  if current and current~=focused then
    local alive=current.waypointNumber and not (current.isDestroyed and current:isDestroyed())
    if alive then
      current.waypointNumber:setText(list:getChildIndex(current)..'.')
      current.waypointNumber:setColor(NUMBER_COLOR)
    end
  end
  current=nil
  if focused and focused.waypointNumber then
    focused.waypointNumber:setText('> '..list:getChildIndex(focused)..'.')
    focused.waypointNumber:setColor(CURRENT_COLOR)
    current=focused
  end
end

-- Que hace cada waypoint, en pocas palabras. Un waypoint seguido de un label (los que pone el
-- grabador al cambiar de piso: "Subir Escalera", "Entrar TP"...) muestra el nombre del label.
local KIND_TEXT={use='use',floorchange='piso',poscheck='poscheck',cleartile='limpiar',zonapz='zona PZ'}
local function describe(widgets,index)
  local widget=widgets[index]
  local after=widgets[index+1]
  if after and after.action=='label' then
    local name=tostring(after.value or ''):gsub('^%s+',''):gsub('%s+$','')
    -- Labels viejos del grabador: "Auto_Subir_001_Piso_10" se muestra como "Subir piso 10".
    local dir,floor=name:match('^Auto_(%a+)_%d+_Piso_(%d+)$')
    if dir then return dir..' piso '..floor end
    if name~='' then return #name>18 and name:sub(1,17)..'.' or name end
  end
  if widget.action=='usewith' then
    local id=tonumber(tostring(widget.value):match('^%s*(%d+)'))
    local extras=storage and storage.extras or {}
    if id and id==tonumber(extras.rope or 3003) then return 'soga' end
    if id and id==tonumber(extras.shovel or 3457) then return 'pala' end
    return 'usewith'
  end
  if widget.action=='goto' and CaveBot.IsStand and CaveBot.IsStand(widget.value) then return 'stand' end
  return KIND_TEXT[widget.action] or ''
end

-- Con CaveBot encendido solo se ven el waypoint actual y los siguientes; apagado (editando la
-- ruta) se ven todos. El actual sale como "> 3 ... <" y el siguiente como "prox 4 ...".
local order={}
local function upcoming(focused)
  local nextIndex,first
  for _,number in ipairs(order) do
    if not first then first=number end
    if focused and number>focused then nextIndex=number;break end
  end
  nextIndex=nextIndex or first
  -- Ya no se ocultan los waypoints pasados: se atenuan (markerColor). Sin ventana: se ven todos.
  return nextIndex,nil
end

local function markerText(cell,focused,nextIndex,window)
  local lines,shown={},0
  local total=0
  for _,number in ipairs(cell.numbers) do if not window or window[number] then total=total+1 end end
  for _,number in ipairs(cell.numbers) do
    if not window or window[number] then
      shown=shown+1
      if #lines==3 then
        lines[3]=lines[3]..' +'..(total-2)
        break
      end
      local kind=cell.kinds[number] or ''
      local part=kind~='' and number..' '..kind or 'WP '..number
      if number==focused then part='> '..part..' <'
      elseif number==nextIndex then part='prox '..part end
      lines[#lines+1]=part
    end
  end
  return table.concat(lines,'\n')
end

-- Solo color de texto (el relleno tapaba escaleras y pozos): todos amarillos, las acciones
-- use/usewith/soga/pala en rojo, los Stand en celeste y el waypoint al que va el bot en verde.
-- Los waypoints que el bot ya paso en esta vuelta (antes del actual) se ven atenuados.
-- Los Stand (goto x,y,z,0: casilla exacta) en celeste.
local COLORS={current='#4dff6a',use='#ff4d4d',plain='#ffd84d',stand='#4fd2ff'}
local DIM={use='#ff4d4d70',plain='#ffd84d70',stand='#4fd2ff70'}
local USE_KINDS={use=true,usewith=true,soga=true,pala=true}
local function kindStyle(kind)
  if USE_KINDS[kind] then return 'use' end
  return kind=='stand' and 'stand' or 'plain'
end
local function markerColor(cell,focused,nextIndex,window)
  local first,dim
  for _,number in ipairs(cell.numbers) do
    if not window or window[number] then
      if number==focused then return COLORS.current end
      local style=kindStyle(cell.kinds[number] or '')
      if focused and number<focused then dim=dim or DIM[style]
      else first=first or COLORS[style] end
    end
  end
  return first or dim or COLORS.plain
end

function W.draw()
  if closed or storage.rinoWaypointPreview~=true then W.clear();return end
  local origin=player and player:getPosition()
  if not origin then W.clear();return end
  local range=type(g_map.getAwareRange)=='function' and g_map.getAwareRange() or {}
  local rx=math.min(32,math.ceil((tonumber(range.width) or 18)/2)+1)
  local ry=math.min(32,math.ceil((tonumber(range.height) or 14)/2)+1)
  local floor=buckets[origin.z] or {}
  local focusedChild=CaveBot.actionList:getFocusedChild()
  local focused=focusedChild and CaveBot.actionList:getChildIndex(focusedChild) or nil
  local nextIndex,window=upcoming(focused)
  local visible={}
  for x=math.floor((origin.x-rx)/BUCKET_SIZE),math.floor((origin.x+rx)/BUCKET_SIZE) do
    for y=math.floor((origin.y-ry)/BUCKET_SIZE),math.floor((origin.y+ry)/BUCKET_SIZE) do
      for _,cell in ipairs(floor[x..','..y] or {}) do
        local position=cell.position
        if math.abs(position.x-origin.x)<=rx and math.abs(position.y-origin.y)<=ry then
          local tile=g_map.getTile(position)
          local id=key(position)
          local old=marks[id]
          local text=tile and tile:getText()
          -- Do not overwrite Push/KeepWall or other scripts' tile annotations.
          local wanted=tile and markerText(cell,focused,nextIndex,window) or ''
          if tile and wanted~='' and (text=='' or (old and text==old.text)) then
            local color=markerColor(cell,focused,nextIndex,window)
            if text~=wanted or not old or old.color~=color then paint(tile,wanted,color) end
            -- Quita el relleno que dejo la version anterior (sigue en el mapa tras recargar).
            if not old then fill(tile,NO_FILL) end
            visible[id]={position=position,text=wanted,color=color}
          end
        end
      end
    end
  end
  for id,mark in pairs(marks) do if not visible[id] then erase(mark) end end
  marks=visible
end

function W.refresh()
  if closed then return end
  buckets={}
  order={}
  local cells={}
  local widgets=CaveBot.actionList:getChildren()
  for index,widget in ipairs(widgets) do
    if widget.waypointNumber then widget.waypointNumber:setText(index..'.') end
    local position=W.position(widget.action,widget.value)
    if position then
      local id=key(position)
      local cell=cells[id]
      if not cell then
        cell={position=position,numbers={},kinds={}}
        cells[id]=cell
        buckets[position.z]=buckets[position.z] or {}
        local bucket=math.floor(position.x/BUCKET_SIZE)..','..math.floor(position.y/BUCKET_SIZE)
        local floor=buckets[position.z]
        floor[bucket]=floor[bucket] or {}
        floor[bucket][#floor[bucket]+1]=cell
      end
      cell.numbers[#cell.numbers+1]=index
      cell.kinds[index]=describe(widgets,index)
      order[#order+1]=index
    end
  end
  dirty=false
  pcall(W.markCurrent) -- renumbering above reset the current waypoint's mark
  W.draw()
end

function W.changed()
  if closed then return end
  dirty=true
  if queued then return end
  queued=true
  schedule(20,function()
    queued=false
    if dirty and not closed then W.refresh() end
  end)
end

function W.track(widget)
  if widget.waypointNumber then widget.waypointNumber:setText(CaveBot.actionList:getChildCount()..'.') end
  chain(widget,'onDestroy',W.changed)
  W.changed()
end

function W.setup(ui)
  local button=ui.showWaypoints
  button:setOn(storage.rinoWaypointPreview==true)
  button:setTooltip('Muestra los waypoints de esta ruta sobre sus casillas, con lo que hace cada uno.\nEl actual aparece en verde como "> 3 <" y el siguiente como "prox 4".\nLos use van en rojo, los Stand (casilla exacta) en celeste y los ya pasados se ven atenuados.')
  displayMacro=macro(250,function()
    if closed then return end
    if dirty then W.refresh() else W.draw() end
  end)
  displayMacro.setOn(storage.rinoWaypointPreview==true)
  -- Also used by the recording bar (cavebot/record_bar.lua): on while recording.
  W.setEnabled=function(enabled)
    enabled=enabled==true
    storage.rinoWaypointPreview=enabled
    button:setOn(enabled)
    displayMacro.setOn(enabled)
    if enabled then
      if dirty then W.refresh() else W.draw() end
    else W.clear() end
  end
  W.isEnabled=function() return storage.rinoWaypointPreview==true end
  button.onClick=function() W.setEnabled(not button:isOn()) end
  chain(ui.list,'onChildFocusChange',function()
    pcall(W.markCurrent)
    if not dirty then W.draw() end
  end)
  chain(ui,'onDestroy',function()
    closed=true
    displayMacro.setOff()
    W.clear()
  end)
end
