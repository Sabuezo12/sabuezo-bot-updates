-- Hotkeys v2: grupos multiaccion por perfil. La lista anterior se conserva como respaldo.
setDefaultTab("Main")

local panelName = "customHotkeys"
if type(storage[panelName]) ~= "table" then storage[panelName] = {enabled = true, list = {}} end
local config = storage[panelName]
if type(config.list) ~= "table" then config.list = {} end
if config.enabled == nil then config.enabled = true end
config.enabled = config.enabled == true

-- Name of an item for the window and the "last action" line. nil when the client does not know it.
local function itemName(id)
  if type(vBot) == "table" and type(vBot.ItemCounter) == "table" and type(vBot.ItemCounter.getName) == "function" then
    local ok, name = pcall(vBot.ItemCounter.getName, id)
    if ok and type(name) == "string" and name ~= "" and name ~= tostring(id) then return name end
  end
  if type(Item) == "table" and type(Item.create) == "function" then
    local ok, item = pcall(Item.create, id)
    if ok and item then
      local okData, data = pcall(function() return item:getMarketData() end)
      if okData and type(data) == "table" and type(data.name) == "string" and data.name ~= "" then return data.name end
      local okName, name = pcall(function() return item:getName() end)
      if okName and type(name) == "string" and name ~= "" then return name end
    end
  end
  return nil
end

-- Native adapters shared by legacy and modern clients.
local KIND_LABELS = {say = "Say", use = "Usar objeto", self = "Usar en mi",
  target = "Usar en objetivo", func = "Funcion", script = "Script"}
local KIND_ORDER = {"say", "use", "self", "target", "func", "script"}
-- These three act on an item: the row shows a slot to drop it on (and its ID), not a text box.
local ITEM_KINDS = {use = true, self = true, target = true}
local FUNCTION_LABELS = {pause = "Pausar Bot", resume = "Reanudar Bot", pausetoggle = "Pausar/Reanudar Bot",
  cave_on = "Cave ON", cave_off = "Cave OFF", cave_toggle = "Cave ON/OFF",
  target_on = "Target ON", target_off = "Target OFF", target_toggle = "Target ON/OFF",
  cave_stand = "Marcar Stand aqui", cave_record = "Grabar ruta ON/OFF",
  cave_undo = "Deshacer ultimo waypoint", cave_menu = "Menu de acciones de ruta"}
local FUNCTION_ORDER = {"pause", "resume", "pausetoggle", "cave_on", "cave_off", "cave_toggle",
  "target_on", "target_off", "target_toggle", "cave_stand", "cave_record", "cave_undo", "cave_menu"}


local function trim(text)
  return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Item ID in a stored value, or nil when it is not a valid one (a whole number above 100).
local function itemIdOf(value)
  local id = tonumber(trim(value))
  if id and id > 100 and id == math.floor(id) then return id end
  return nil
end

local function clockMs()
  return tonumber(now) or os.time() * 1000
end

local function consoleLog(level, message, detail)
  if type(RinoConsole) ~= "table" or type(RinoConsole.valid) ~= "function" then return end
  local ok, valid = pcall(RinoConsole.valid)
  if ok and valid then pcall(RinoConsole.log, level, "Hotkeys", message, detail) end
end

local function safeCall(fn, ...)
  if type(fn) ~= "function" then return false end
  local ok, result = pcall(fn, ...)
  return ok and result ~= false
end

-- ---------------------------------------------------------------- nombres de teclas
-- Canonico: Ctrl+Alt+Shift+Base. Las teclas del teclado vienen del cliente ("Ctrl+F1"); el raton y la
-- rueda los pone este modulo: MouseN (N = numero de boton del cliente), WheelUp y WheelDown.
local function canonicalKey(key)
  if type(key) == "number" then key = KeyCodeDescs and KeyCodeDescs[key] or "" end
  local ctrl, alt, shift, base = false, false, false, nil
  for part in tostring(key or ""):gmatch("[^+]+") do
    part = trim(part)
    local name = part:lower():gsub("%s+", ""):gsub("_", "")
    if name == "ctrl" or name == "control" then ctrl = true
    elseif name == "alt" then alt = true
    elseif name == "shift" then shift = true
    elseif part ~= "" then
      local digit = name:match("^keynumpad(%d)$") or name:match("^numpad(%d)$") or
        name:match("^keypad(%d)$") or name:match("^kp(%d)$")
      -- Algunos clientes dan NIns para el 0 del teclado numerico.
      if name == "nins" then digit = "0" end
      if name == "esc" then base = "Escape"
      elseif digit then base = "Numpad" .. digit
      elseif name:match("^f%d%d?$") then base = name:upper()
      elseif #part == 1 then base = part:upper()
      else base = part end
    end
  end
  local out = {}
  if ctrl then out[#out + 1] = "Ctrl" end
  if alt then out[#out + 1] = "Alt" end
  if shift then out[#out + 1] = "Shift" end
  if base then out[#out + 1] = base end
  return table.concat(out, "+"), base
end

local function displayKey(canonical)
  canonical = tostring(canonical or "")
  if canonical == "" then return "Sin tecla" end
  local out = {}
  for part in canonical:gmatch("[^+]+") do
    if part == "WheelUp" then part = "Rueda arriba"
    elseif part == "WheelDown" then part = "Rueda abajo"
    elseif part:match("^Mouse%d+$") then part = "Raton " .. part:match("%d+") end
    out[#out + 1] = part
  end
  return table.concat(out, "+")
end

local function modifierPrefix()
  local prefix = ""
  local kb = g_keyboard
  for _, entry in ipairs({{"isCtrlPressed", "Ctrl+"}, {"isAltPressed", "Alt+"}, {"isShiftPressed", "Shift+"}}) do
    local fn = kb and kb[entry[1]]
    if type(fn) == "function" then
      local ok, value = pcall(fn)
      if ok and value == true then prefix = prefix .. entry[2] end
    end
  end
  return prefix
end

local function mouseKey(button)
  if type(button) ~= "number" or button <= 2 then return nil end -- izquierdo y derecho son del juego
  return modifierPrefix() .. "Mouse" .. tostring(math.floor(button))
end

local function wheelKey(direction)
  local up = type(MouseWheelUp) == "number" and MouseWheelUp or 1
  local down = type(MouseWheelDown) == "number" and MouseWheelDown or 2
  if direction == up then return modifierPrefix() .. "WheelUp" end
  if direction == down then return modifierPrefix() .. "WheelDown" end
  return nil
end

-- Con el foco en un campo de texto solo valen F1 a F12 y lo que lleve Ctrl o Alt.
local function typingFocus()
  local widget = g_ui and g_ui.getRootWidget and g_ui.getRootWidget()
  for _ = 1, 16 do
    if not widget then break end
    local class = widget.getClassName and widget:getClassName() or ""
    if tostring(class):lower():find("textedit", 1, true) and (not widget.isVisible or widget:isVisible()) then return true end
    widget = widget.getFocusedChild and widget:getFocusedChild() or nil
  end
  return false
end

local function allowedWhileTyping(canonical)
  local _, base = canonicalKey(canonical)
  if base and base:match("^F%d%d?$") then return true end
  return canonical:find("Ctrl+", 1, true) ~= nil or canonical:find("Alt+", 1, true) ~= nil
end

-- ---------------------------------------------------------------- acciones
-- Say vale para una frase, una palabra magica o un hechizo. El texto se manda tal cual lo escribiste
-- (sin pasarlo a minusculas). Si es un hechizo conocido que esta en cooldown o sin mana, no se manda:
-- asi mantener la tecla no llena el chat de "You are exhausted". Un texto que no es hechizo siempre sale.
local function safeSay(text)
  text = trim(text)
  if text == "" then return false, "texto vacio" end
  if type(canCast) == "function" then
    local ok, ready = pcall(canCast, text)
    if ok and ready == false then return false, "cooldown" end
  end
  if safeCall(say, text) then return true end
  if g_game and g_game.talk and safeCall(function(words) return g_game.talk(words) end, text) then return true end
  return false, "no se pudo decir"
end

local function visibleItem(itemId)
  if type(findItem) ~= "function" then return nil end
  local ok, item = pcall(findItem, itemId)
  if ok and item then return item end
end

local function useItemId(itemId)
  itemId = tonumber(itemId)
  if not itemId or itemId <= 100 then return false, "id de objeto no valido" end
  local item = visibleItem(itemId)
  if item and (safeCall(use, item) or (g_game and g_game.use and safeCall(function(thing) return g_game.use(thing) end, item))) then
    return true
  end
  if g_game and g_game.useInventoryItem and safeCall(g_game.useInventoryItem, itemId) then return true end
  return false, "objeto no encontrado"
end

local function useItemWith(itemId, targetThing)
  itemId = tonumber(itemId)
  if not itemId or itemId <= 100 then return false, "id de objeto no valido" end
  if not targetThing then return false, "sin destino" end
  if g_game and g_game.useInventoryItemWith and safeCall(g_game.useInventoryItemWith, itemId, targetThing, 0) then return true end
  if safeCall(useWith, itemId, targetThing, 0) then return true end
  local item = visibleItem(itemId)
  if item and g_game and g_game.useWith and
    safeCall(function(source, destination) return g_game.useWith(source, destination, 0) end, item, targetThing) then
    return true
  end
  return false, "no se pudo usar"
end

local function currentTarget()
  if type(target) == "function" then
    local ok, creature = pcall(target)
    if ok and creature then return creature end
  end
  if g_game and g_game.getAttackingCreature then
    local ok, creature = pcall(function() return g_game.getAttackingCreature() end)
    if ok and creature then return creature end
  end
end

local function runFunction(id)
  if id == "pause" or id == "resume" or id == "pausetoggle" then
    if not (HelperPause and type(HelperPause.setPaused) == "function") then return false, "Pausar Bot no esta disponible" end
    local paused = type(HelperPause.isPaused) == "function" and HelperPause.isPaused() == true
    local want = id == "pause" or (id == "pausetoggle" and not paused)
    HelperPause.setPaused(want)
    return true
  end
  if id == "cave_stand" then
    -- Stand en la casilla donde estas (grabando ruta o editandola).
    if not (CaveBot and CaveBot.Editor and type(CaveBot.Editor.markStand) == "function") then
      return false, "el editor del CaveBot no esta disponible"
    end
    if CaveBot.isOn and CaveBot.isOn() then return false, "apaga el CaveBot para editar la ruta" end
    if CaveBot.Editor.markStand() then return true end
    return false, "no se pudo marcar el Stand"
  end
  if id == "cave_record" then
    if not (CaveBot and CaveBot.Recorder and type(CaveBot.Recorder.toggleUi) == "function") then
      return false, "la grabacion de rutas no esta disponible"
    end
    CaveBot.Recorder.toggleUi()
    return true
  end
  if id == "cave_undo" or id == "cave_menu" then
    if not (CaveBot and CaveBot.Recorder and CaveBot.Recorder.isOn and CaveBot.Recorder.isOn()) then
      return false, "no estas grabando una ruta"
    end
    if not RinoRecordBar then return false, "la barra de grabacion no esta disponible" end
    if id == "cave_undo" then RinoRecordBar.undo() else RinoRecordBar.menu() end
    return true
  end
  local engine, action = tostring(id):match("^(%a+)_(%a+)$")
  local api = engine == "cave" and CaveBot or engine == "target" and TargetBot or nil
  if not api then return false, "funcion desconocida" end
  if action == "toggle" then
    local on = type(api.isOn) == "function" and api.isOn() == true
    action = on and "off" or "on"
  end
  local method = action == "on" and "setOn" or action == "off" and "setOff" or nil
  if method and safeCall(api[method]) then return true end
  return false, "control no disponible"
end

local function runScript(code)
  code = trim(code)
  if code == "" then return false, "script vacio" end
  if type(loadstring) ~= "function" then return false, "loadstring no disponible" end
  local chunk, err = loadstring(code)
  if not chunk then return false, tostring(err or "error de Lua") end
  local ok, result = pcall(chunk)
  if not ok then return false, tostring(result or "error de Lua") end
  if result == false then return false, "el script devolvio false" end
  return true
end

local function execute(row)
  local kind, value = row.kind, tostring(row.value or "")
  if kind == "say" then return safeSay(value)
  elseif kind == "use" then return useItemId(value)
  elseif kind == "self" then return useItemWith(value, player)
  elseif kind == "target" then return useItemWith(value, currentTarget())
  elseif kind == "func" then return runFunction(value)
  elseif kind == "script" then return runScript(value) end
  return false, "tipo desconocido"
end

local function describe(row)
  local label = KIND_LABELS[row.kind] or row.kind
  if row.kind == "func" then return label .. " " .. (FUNCTION_LABELS[row.value] or row.value) end
  if row.kind == "script" then return label end
  if ITEM_KINDS[row.kind] then
    local id = itemIdOf(row.value)
    local name = id and itemName(id)
    if name then return label .. " " .. name .. " (" .. id .. ")" end
  end
  return label .. " " .. row.value
end


dofile("/vBot/hotkeys/engine.lua")
-- Multi-action Hotkeys UI. This file is joined to the existing native action adapters by the builder.
local ELib=RinoHotkeyEngine
config=ELib.migrate(config,canonicalKey)
local MODE={sequence='Secuencia',priority='Prioridad',alternate='Alternancia'}
local BUSY={ignore='Ignorar nueva pulsacion',restart='Reiniciar',cancel='Cancelar secuencia'}
local capturing,window,editor,copyWindow,draft,editingId,selected,sync
local refreshRows,renderSteps,paintStep
local groupRows={}
local function sample(which,value)
  if which=='target' then return currentTarget()~=nil end
  if which=='item' then return visibleItem(tonumber(value))~=nil end
  local fn=which=='hp' and hppercent or manapercent
  if type(fn)=='function' then return fn() end
  if player then
    if which=='hp' then return player:getHealthPercent() end
    local max=player:getMaxMana();if max and max>0 then return player:getMana()*100/max end
  end
end
local function allowed(key)
  if capturing or (editor and editor:isVisible()) or (copyWindow and copyWindow:isVisible()) then return false end
  if HelperProfiles and not HelperProfiles.valid() then return false end
  if g_game and type(g_game.isOnline)=='function' and not g_game.isOnline() then return false end
  if KeyCapture and KeyCapture.active() then return false end
  if typingFocus() and not allowedWhileTyping(key) then return false end
  return true
end
local function ready(s)
  if s.kind=='say' then
    if trim(s.value)=='' then return false,'Texto vacio',false end
    if type(canCast)=='function' then
      local ok,v=pcall(canCast,trim(s.value))
      if ok and v==false then return false,'Cooldown, nivel o mana',true end
    end
  elseif ITEM_KINDS[s.kind] then
    if not itemIdOf(s.value) then return false,'ID no valido',false end
    if s.kind=='target' and not currentTarget() then return false,'Sin objetivo',true end
    if s.kind=='self' and not player then return false,'Sin personaje',true end
    -- Potion/rune channel published by the healer, when this client supports it.
    if s.kind~='use' and HealBot and type(HealBot.getItemCooldownState)=='function' then
      local ok,v=pcall(HealBot.getItemCooldownState)
      if ok and type(v)=='table' and ((tonumber(v.pendingRemainingMs) or 0)>0 or (v.enabled and (tonumber(v.remainingMs) or 0)>0)) then return false,'Cooldown de objeto',true end
    end
  end
  return true
end
local engine=ELib.new(config,{clock=clockMs,sample=sample,allowed=allowed,ready=ready,execute=execute})
local function persist()
  if HelperProfiles and HelperProfiles.save then
    local ok,why=HelperProfiles.save()
    if not ok then return false,tostring(why) end
  end
  return true
end
local function activeCount()
  local n=0;for _,g in ipairs(config.groups) do if g.enabled and g.key~='' then n=n+1 end end;return n
end
local function message(text,good)
  if window then window.last:setText(text);window.last:setTooltip(text);window.last:setColor(good and '#9dd1ce' or '#ffd166') end
end
local function saveChange()
  local ok,why=persist();if not ok then message('No se pudo guardar: '..why,false) end;return ok
end
local function conflict(key,id)
  if key=='' then return nil end
  for _,g in ipairs(config.groups) do if g.id~=id and g.key==key then return g.name end end
end
local function summary(g)
  local n=0;for _,s in ipairs(g.steps) do if s.enabled then n=n+1 end end
  return n..' acciones | '..MODE[g.mode]
end
local function registerSkin()
  local A=HelperAppearance;local styles=A and A.metadata and A.metadata.styles
  if not styles or not styles.TimerExecutorWindow then return end
  local function node(kind,id)
    local d=ELib.copy(styles[kind] or {props={},states={}})
    d.style=kind;d.type=kind;d.id=id;d.children={};return d
  end
  local function style(name,base,controls)
    local d=ELib.copy(styles[base] or {props={},states={}});d.style=name;d.type=name;d.children={}
    for _,v in ipairs(controls) do d.children[#d.children+1]=node(v[1],v[2]) end
    styles[name]=d
  end
  style('CustomHotkeysWindow','TimerExecutorWindow',{{'HelperThemeCheck','master'},{'HelperThemeButton','add'},
    {'HelperThemeButton','cancelAll'},{'HelperThemeLabel','summary'},{'HelperThemeScroll','list'},{'HelperThemeLabel','last'},{'HelperThemeLabel','hint'}})
  style('CustomHotkeyRow','Panel',{{'HelperThemeCheck','enabled'},{'HelperThemeButton','key'},{'HelperThemeLabel','name'},
    {'HelperThemeLabel','detail'},{'HelperThemeButton','edit'},{'HelperThemeButton','duplicate'},{'HelperThemeButton','copy'},{'HelperThemeButton','remove'}})
  style('CustomHotkeyStepRow','HelperThemeButton',{})
  style('CustomHotkeyEditor','TimerExecutorWindow',{{'HelperThemeInput','name'},{'HelperThemeButton','key'},
    {'HelperThemeCombo','mode'},{'HelperThemeCombo','busy'},{'HelperThemeScroll','steps'},{'HelperThemeButton','addStep'},
    {'HelperThemeButton','up'},{'HelperThemeButton','down'},{'HelperThemeButton','removeStep'},{'HelperThemeLabel','titleStep'},
    {'HelperThemeCheck','stepOn'},{'HelperThemeCombo','kind'},{'HelperThemeInput','value'},{'HelperThemeCombo','func'},
    {'HelperThemeButton','script'},{'HelperThemeInput','delayMs'},{'HelperThemeCheck','waitReady'},{'HelperThemeInput','timeoutMs'},
    {'HelperThemeInput','hpBelow'},{'HelperThemeInput','mpBelow'},{'HelperThemeInput','mpAbove'},
    {'HelperThemeCheck','targetRequired'},{'HelperThemeCheck','itemAvailable'},{'HelperThemeLabel','notice'},
    {'HelperThemeButton','save'},{'HelperThemeButton','cancel'}})
  style('CustomHotkeyCopyWindow','TimerExecutorWindow',{{'HelperThemeCombo','profile'},{'HelperThemeLabel','notice'},
    {'HelperThemeButton','save'},{'HelperThemeButton','cancel'}})
end
pcall(registerSkin)
local ui=setupUI([[
Panel
  height: 20
  HelperThemePower
    id: enabled
    anchors.left: parent.left
    anchors.top: parent.top
    width: 130
    height: 18
    text: Hotkeys
  HelperThemeButton
    id: setup
    anchors.left: prev.right
    anchors.right: parent.right
    anchors.top: prev.top
    margin-left: 3
    height: 18
    text: Configurar
]],parent)
local function combo(w,map,order)
  w:clearOptions();for _,id in ipairs(order) do w:addOption(map[id],id) end
end
local function choice(w,map)
  local opt=w:getCurrentOption();for id,label in pairs(map) do if opt and opt.text==label then return id end end
end
local function setEnabled(v)
  config.enabled=v==true
  if not config.enabled then engine.cancelAll('Hotkeys apagadas');capturing=nil end
  if window then window.master:setChecked(config.enabled) end
  ui.enabled:setOn(config.enabled);saveChange()
end
local function captureKey(button)
  capturing={widget=button};button:setText('Pulsa tecla...')
end
local function finishCapture(key)
  local c=capturing;capturing=nil
  if not c or not draft then return end
  if key then
    local name=conflict(key,editingId)
    if name then editor.notice:setText('Tecla ocupada por '..name..'. Elige otra o edita ese grupo.')
    else draft.key=key;editor.notice:setText('Tecla asignada. Guarda para aplicar.') end
  end
  c.widget:setText(displayKey(draft.key))
end
local function bindCapture(w)
  w.onClick=function() if capturing then finishCapture(nil) else captureKey(w) end end
  w.onMousePress=function(_,_,button)
    if capturing and button>2 then finishCapture(mouseKey(button));return true end;return false
  end
  w.onMouseWheel=function(_,_,direction)
    if capturing then local key=wheelKey(direction);if key then finishCapture(key);return true end end;return false
  end
  w:setTooltip('Clic y pulsa la tecla. Raton central/laterales o rueda con el cursor aqui. Esc cancela.')
end
local function slotId(w)
  local C=HelperClientCompat
  if C and type(C.itemIdFromWidget)=='function' then local ok,id=pcall(C.itemIdFromWidget,w);if ok then return tonumber(id) or 0 end end
  local ok,id=pcall(function() return w:getItemId() end);return ok and tonumber(id) or 0
end
local function showItem(id)
  sync=true
  if HelperClientCompat and HelperClientCompat.setItemIdForDisplay then pcall(HelperClientCompat.setItemIdForDisplay,editor.item,id or 0)
  else pcall(function() editor.item:setItemId(id or 0) end) end
  sync=false
end
local function currentStep() return draft and draft.steps[selected] end
local function stepCaption(s,i)
  local text=i..'. '..describe(s)
  if not s.enabled then text=text..' [OFF]' end
  if (tonumber(s.delayMs) or 0)>0 then text=text..' | '..s.delayMs..' ms' end
  return text:gsub('[\r\n]+',' ')
end
renderSteps=function()
  editor.steps:destroyChildren()
  for i,s in ipairs(draft.steps) do
    local row=UI.createWidget('CustomHotkeyStepRow',editor.steps)
    row:setText((selected==i and '> ' or '')..stepCaption(s,i));row:setTooltip(stepCaption(s,i))
    row.onClick=function() selected=i;renderSteps();paintStep() end
  end
end
paintStep=function()
  local s=currentStep();if not s then return end
  sync=true
  editor.titleStep:setText('Paso '..selected..' de '..#draft.steps)
  editor.stepOn:setChecked(s.enabled);editor.kind:setOption(KIND_LABELS[s.kind]);editor.value:setText(s.value)
  editor.func:setOption(FUNCTION_LABELS[s.value] or FUNCTION_LABELS.pause)
  editor.value:setVisible(s.kind~='func' and s.kind~='script')
  editor.func:setVisible(s.kind=='func');editor.script:setVisible(s.kind=='script')
  editor.item:setVisible(ITEM_KINDS[s.kind]==true)
  editor.value:setMarginLeft(ITEM_KINDS[s.kind] and 40 or 0)
  editor.value:setWidth(ITEM_KINDS[s.kind] and 526 or 566)
  editor.value:setTooltip(ITEM_KINDS[s.kind] and 'Arrastra el objeto a la casilla o escribe su ID.' or 'Frase, comando o hechizo. Se respeta el cooldown conocido por el cliente.')
  editor.delayMs:setText(tostring(s.delayMs));editor.waitReady:setChecked(s.readyPolicy=='wait');editor.timeoutMs:setText(tostring(s.timeoutMs))
  for _,k in ipairs({'hpBelow','mpBelow','mpAbove'}) do editor[k]:setText(s.conditions[k]~=nil and tostring(s.conditions[k]) or '') end
  editor.targetRequired:setChecked(s.conditions.target==true);editor.itemAvailable:setChecked(s.conditions.itemAvailable==true)
  sync=false;showItem(itemIdOf(s.value));renderSteps()
end
local function closeEditor()
  capturing=nil;draft=nil;editingId=nil;editor:hide()
end
local function openEditor(g,isNew)
  engine.cancelAll('Editando hotkeys');capturing=nil
  draft=ELib.copy(g);editingId=isNew and nil or g.id;selected=1
  if #draft.steps==0 then draft.steps[1]=ELib.step({}) end
  sync=true;editor.name:setText(draft.name);editor.key:setText(displayKey(draft.key))
  editor.mode:setOption(MODE[draft.mode]);editor.busy:setOption(BUSY[draft.busy]);sync=false
  editor.notice:setText('Cambios pendientes. Las condiciones se comprueban al ejecutar cada paso.')
  paintStep();editor:show();editor:raise();editor:focus()
end
local function openCopy(g)
  if not HelperProfiles or not HelperProfiles.appendHotkeyGroup then message('Copia entre perfiles no disponible',false);return end
  engine.cancelAll('Copiando grupo');copyWindow.profile:clearOptions()
  if HelperProfiles.refreshList then HelperProfiles.refreshList() end
  local ids={}
  for _,p in ipairs(HelperProfiles.list()) do
    if p.id~=HelperProfiles.activeId then copyWindow.profile:addOption(p.name);ids[p.name]=p.id end
  end
  local any=false;for _ in pairs(ids) do any=true;break end
  if not any then message('Crea otro perfil antes de copiar una hotkey.',false);return end
  copyWindow.notice:setText('Copia solo este grupo. Si la tecla esta ocupada, la copia queda sin tecla.')
  copyWindow.save.onClick=function()
    local opt=copyWindow.profile:getCurrentOption();local id=opt and ids[opt.text]
    local saved,why=persist();if not saved then copyWindow.notice:setText(tostring(why));return end
    local ok,result=HelperProfiles.appendHotkeyGroup(id,g)
    if not ok then copyWindow.notice:setText(tostring(result));return end
    copyWindow:hide();message(result or 'Grupo copiado',true)
  end
  copyWindow:show();copyWindow:raise();copyWindow:focus()
end
refreshRows=function()
  window.list:destroyChildren()
  groupRows={}
  for _,g in ipairs(config.groups) do
    local row=UI.createWidget('CustomHotkeyRow',window.list)
    groupRows[g.id]=row
    row.enabled:setChecked(g.enabled);row.key:setText(displayKey(g.key));row.name:setText(g.name)
    row.name:setTooltip(g.name);row.detail:setText(summary(g));row.detail:setTooltip(summary(g))
    row.enabled.onClick=function() g.enabled=not g.enabled;engine.cancel(g.id,'Grupo desactivado');refreshRows();saveChange() end
    row.key.onClick=function() openEditor(g) end;row.edit.onClick=function() openEditor(g) end
    row.duplicate.onClick=function()
      local duplicate=ELib.clone(g);duplicate.key='';duplicate.name=(g.name..' (copia)'):sub(1,80);openEditor(duplicate,true)
    end
    row.copy.onClick=function() openCopy(g) end
    row.remove.onClick=function()
      engine.cancel(g.id,'Grupo borrado');engine.cursor[g.id]=nil
      for i,v in ipairs(config.groups) do if v==g then table.remove(config.groups,i);break end end
      refreshRows();saveChange()
    end
  end
  window.master:setChecked(config.enabled);ui.enabled:setOn(config.enabled)
  window.summary:setText(#config.groups..' grupos | '..activeCount()..' activos')
end
local root=g_ui.getRootWidget()
for _,id in ipairs({'CustomHotkeysWindow','CustomHotkeyEditor','CustomHotkeyCopyWindow'}) do
  local old=root:recursiveGetChildById(id);if old then old:destroy() end
end
window=UI.createWindow('CustomHotkeysWindow',root);editor=UI.createWindow('CustomHotkeyEditor',root)
copyWindow=UI.createWindow('CustomHotkeyCopyWindow',root)
for _,w in ipairs({window,editor,copyWindow}) do w.helperOpaque=true;w:hide() end
combo(editor.mode,MODE,{'sequence','priority','alternate'});combo(editor.busy,BUSY,{'ignore','restart','cancel'})
combo(editor.kind,KIND_LABELS,KIND_ORDER);combo(editor.func,FUNCTION_LABELS,FUNCTION_ORDER)
editor.mode:setTooltip('Secuencia: todos los pasos. Prioridad: primera accion disponible. Alternancia: una accion por pulsacion, en orden.')
editor.busy:setTooltip('Que hacer al volver a pulsar mientras el grupo sigue activo. Nunca se acumulan secuencias.')
editor.waitReady:setTooltip('Espera al cooldown u objetivo hasta el limite. Sin marcar, omite ese paso. Prioridad siempre busca otra accion disponible. Las condiciones falsas se omiten.')
editor.itemAvailable:setTooltip('Exige encontrar el objeto en equipo o mochilas abiertas. El cliente puede no ver objetos dentro de mochilas cerradas.')
editor.item:setTooltip('Arrastra el objeto desde tu mochila, o escribe el ID a la derecha.')
bindCapture(editor.key)
editor.name.onTextChange=function(_,v) if not sync and draft then draft.name=v end end
editor.mode.onOptionChange=function(w) if not sync and draft then draft.mode=choice(w,MODE) or 'sequence';renderSteps() end end
editor.busy.onOptionChange=function(w) if not sync and draft then draft.busy=choice(w,BUSY) or 'ignore' end end
editor.stepOn.onClick=function() local s=currentStep();if s then s.enabled=not s.enabled;paintStep() end end
editor.kind.onOptionChange=function(w)
  local s=currentStep();if sync or not s then return end
  s.kind=choice(w,KIND_LABELS) or 'say';s.value=s.kind=='func' and 'pause' or '';paintStep()
end
editor.func.onOptionChange=function(w) local s=currentStep();if not sync and s and s.kind=='func' then s.value=choice(w,FUNCTION_LABELS) or 'pause';renderSteps() end end
editor.value.onTextChange=function(_,v)
  local s=currentStep();if sync or not s then return end;s.value=v
  if ITEM_KINDS[s.kind] then showItem(itemIdOf(v)) end;renderSteps()
end
editor.item.onItemChange=function(w)
  local s=currentStep();if sync or not s or not ITEM_KINDS[s.kind] then return end
  local id=slotId(w);s.value=id>100 and tostring(id) or '';sync=true;editor.value:setText(s.value);sync=false;renderSteps()
end
editor.script.onClick=function()
  local s=currentStep();if not s then return end
  UI.MultilineEditorWindow(s.value,{title='Script: '..draft.name,description='Codigo Lua. Si devuelve false, falla el paso.'},function(text)
    if currentStep()==s then s.value=tostring(text or '');renderSteps() end
  end)
end
for _,k in ipairs({'delayMs','timeoutMs'}) do
  editor[k].onTextChange=function(_,v) local s=currentStep();if not sync and s then s[k]=v end end
end
for _,k in ipairs({'hpBelow','mpBelow','mpAbove'}) do
  editor[k].onTextChange=function(_,v) local s=currentStep();if not sync and s then s.conditions[k]=trim(v)~='' and v or nil end end
end
editor.waitReady.onClick=function() local s=currentStep();if s then s.readyPolicy=s.readyPolicy=='wait' and 'skip' or 'wait';editor.waitReady:setChecked(s.readyPolicy=='wait') end end
editor.targetRequired.onClick=function() local s=currentStep();if s then s.conditions.target=not s.conditions.target;editor.targetRequired:setChecked(s.conditions.target) end end
editor.itemAvailable.onClick=function() local s=currentStep();if s then s.conditions.itemAvailable=not s.conditions.itemAvailable;editor.itemAvailable:setChecked(s.conditions.itemAvailable) end end
editor.addStep.onClick=function() draft.steps[#draft.steps+1]=ELib.step({readyPolicy='wait'});selected=#draft.steps;paintStep() end
local function moveStep(delta)
  local other=selected+delta;if other<1 or other>#draft.steps then return end
  draft.steps[selected],draft.steps[other]=draft.steps[other],draft.steps[selected];selected=other;paintStep()
end
editor.up.onClick=function() moveStep(-1) end;editor.down.onClick=function() moveStep(1) end
editor.removeStep.onClick=function()
  if #draft.steps<=1 then editor.notice:setText('Deja al menos un paso. Puedes desactivarlo.');return end
  table.remove(draft.steps,selected);selected=math.min(selected,#draft.steps);paintStep()
end
editor.save.onClick=function()
  if not draft then return end
  local clash=conflict(draft.key,editingId)
  if clash then editor.notice:setText('La tecla ya pertenece a '..clash);return end
  for i,s in ipairs(draft.steps) do
    for _,k in ipairs({'delayMs','timeoutMs','hpBelow','mpBelow','mpAbove'}) do
      local val=(k=='delayMs' or k=='timeoutMs') and s[k] or s.conditions[k]
      local min=k=='timeoutMs' and 100 or 0;local max=(k=='delayMs' or k=='timeoutMs') and 60000 or 100
      if val~=nil and (not tonumber(val) or tonumber(val)<min or tonumber(val)>max or tonumber(val)%1~=0) then
        editor.notice:setText('Paso '..i..': '..k..' debe ser entero entre '..min..' y '..max);return
      end
    end
    if ITEM_KINDS[s.kind] and not itemIdOf(s.value) then editor.notice:setText('Paso '..i..': escribe o arrastra un objeto valido.');return end
    if s.conditions.itemAvailable and not ITEM_KINDS[s.kind] then editor.notice:setText('Paso '..i..': la condicion de objeto requiere una accion de objeto.');return end
  end
  if trim(draft.name)=='' then draft.name='Hotkey' end
  local g=ELib.group(ELib.copy(draft),canonicalKey);local index,old
  for i,v in ipairs(config.groups) do if v.id==editingId then index=i;old=v;break end end
  engine.cancel(g.id,'Grupo modificado');engine.cursor[g.id]=nil
  if index then config.groups[index]=g else index=#config.groups+1;config.groups[index]=g end
  local ok,why=persist()
  if not ok then config.groups[index]=old;editor.notice:setText('No se pudo guardar: '..tostring(why));return end
  closeEditor();refreshRows();message('Grupo guardado: '..g.name,true)
end
editor.cancel.onClick=closeEditor
editor.onVisibilityChange=function(_,v) if not v then capturing=nil;draft=nil end end
copyWindow.cancel.onClick=function() copyWindow:hide() end
window.master.onClick=function() setEnabled(not config.enabled) end
window.add.onClick=function() openEditor(ELib.group({name='Nueva hotkey',steps={ELib.step({readyPolicy='wait'})}},canonicalKey),true) end
window.cancelAll.onClick=function() engine.cancelAll('Cancelada por el usuario');message('Secuencias detenidas',true) end
ui.enabled.onClick=function() setEnabled(not config.enabled) end
ui.setup.onClick=function() refreshRows();window:show();window:raise();window:focus() end
ui.enabled:setOn(config.enabled);refreshRows()
onKeyDown(function(keys)
  if capturing then local key,base=canonicalKey(keys);if base then finishCapture(key~='Escape' and key or nil) end;return end
  local key=canonicalKey(keys);engine.trigger(key)
end)
do
  local root=modules and modules.game_interface and modules.game_interface.gameRootPanel
  if root and RootHooks then
    RootHooks.wrap(root,'onMousePress',function(previous,w,pos,button)
      local key=mouseKey(button);if key and engine.trigger(key) then return true end
      if previous then return previous(w,pos,button) end;return false
    end)
    RootHooks.wrap(root,'onMouseWheel',function(previous,w,pos,direction)
      local key=wheelKey(direction);if key and engine.trigger(key) then return true end
      if previous then return previous(w,pos,direction) end;return false
    end)
    root.rinoHotkeyHooks=nil
  end
end
local lastSeen
macro(50,function()
  if next(engine.jobs) then
    engine.tick()
  else
    local t=clockMs()
    if engine.lastClock and t<engine.lastClock then engine.tick()
    else engine.lastClock=t end
  end
  if engine.last~=lastSeen then
    lastSeen=engine.last
    if lastSeen then message(displayKey(lastSeen.key)..' | '..lastSeen.name..(lastSeen.index and ' | Paso '..lastSeen.index or '')..': '..lastSeen.text,lastSeen.ok~=false) end
    for id,row in pairs(groupRows) do
      local status=engine.states[id]
      if status then
        row.detail:setText((status.index and 'Paso '..status.index..': ' or '')..status.text)
        local lines={};for i=1,status.count or 0 do if status.steps[i] then lines[#lines+1]='Paso '..i..': '..status.steps[i] end end
        if #lines==0 then lines[1]=status.text end
        row.detail:setTooltip(table.concat(lines,'\n'))
      end
    end
  end
end)
CustomHotkeys={
  isOn=function() return config.enabled end,setOn=function() setEnabled(true) end,setOff=function() setEnabled(false) end,
  show=function() ui.setup.onClick() end,canonicalKey=canonicalKey,cancelAll=function() engine.cancelAll('Cancelada') end,
  getStatus=function() return {enabled=config.enabled,count=#config.groups,active=activeCount(),last=ELib.copy(engine.last),groups=ELib.copy(engine.states)} end,
}
