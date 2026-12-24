modules = modules or {}

-- Keep compatibility shims inside Helper3 instead of replacing Aurera's
-- walking/console functions for the rest of the client or another bot.
if HelperClientCompat and HelperClientCompat.active then
  local nativeModules=modules
  modules=setmetatable({}, {__index=nativeModules})
  modules.game_walking=setmetatable({}, {__index=nativeModules.game_walking or {}})
  if nativeModules.game_console then
    modules.game_console=setmetatable({}, {__index=nativeModules.game_console})
    if type(nativeModules.game_console.isEnabledWASD)~='function' then
      modules.game_console.isEnabledWASD=function()
        local enabled=g_settings.getBoolean('wsadWalking',false)==true
        local console=nativeModules.game_console
        if type(console.isChatEnabled)=='function' and console.isChatEnabled() then return false end
        return enabled
      end
    end
  end
end

-- Algunos clientes exponen addTab pero omiten getTab. Mantener la
-- compatibilidad de los mensajes privados independientemente de la interfaz.
local gameConsole = modules.game_console
if gameConsole and type(gameConsole.getTab) ~= "function" and type(gameConsole.addTab) == "function" then
  local consoleTabs = {}
  local baseAddConsoleTab = gameConsole.addTab
  gameConsole.addTab = function(tabName, ...)
    local tab = baseAddConsoleTab(tabName, ...)
    if tabName then consoleTabs[tostring(tabName):lower()] = tab end
    return tab
  end
  gameConsole.getTab = function(tabName)
    return tabName and consoleTabs[tostring(tabName):lower()] or nil
  end
end

if not modules.game_walking then
  modules.game_walking = {}
end

if HelperClientCompat and HelperClientCompat.active then
  modules.game_walking.wsadWalking = g_settings.getBoolean('wsadWalking',false)==true
else
  modules.game_walking.wsadWalking = modules.game_walking.wsadWalking or false
end

if not modules.game_walking.bindTurnKeys then
  modules.game_walking.bindTurnKeys = function() end
end

if not modules.game_walking.unbindTurnKeys then
  modules.game_walking.unbindTurnKeys = function() end
end

local originalWalk = sabuezoOriginalWalk or walk
sabuezoOriginalWalk = originalWalk
local safeBotWalking = false

local function offsetByDir(fromPos, dir)
  if not fromPos or dir == nil then return nil end
  local offsets = {
    [0] = {x = 0, y = -1},
    [1] = {x = 1, y = 0},
    [2] = {x = 0, y = 1},
    [3] = {x = -1, y = 0},
    [4] = {x = 1, y = -1},
    [5] = {x = 1, y = 1},
    [6] = {x = -1, y = 1},
    [7] = {x = -1, y = -1}
  }
  local offset = offsets[dir]
  if not offset then return nil end
  return {x = fromPos.x + offset.x, y = fromPos.y + offset.y, z = fromPos.z}
end

-- Change 249: g_game.walk(dir, false) sends the step with no client prewalk, so until the
-- server answers the client still shows the old tile and isWalking() is false. The step is
-- remembered so the AttackBot never aims a wave or beam from a tile the server has left.
BotStepSent = BotStepSent or {at = 0}
local function noteStepSent()
  local clock = type(now) == "number" and now or g_clock.millis()
  BotStepSent.at = clock
  BotStepSent.from = player and player.getPosition and player:getPosition() or nil
end

function safeBotWalk(dir)
  if dir == nil then return false end
  if safeBotWalking then return false end

  safeBotWalking = true

  if g_game and type(g_game.walk) == "function" and g_game.walk ~= safeBotWalk then
    local ok, result = pcall(function()
      return g_game.walk(dir, false)
    end)
    if ok then
      safeBotWalking = false
      if result ~= false then noteStepSent() end
      return result ~= false
    end
  end

  if originalWalk and originalWalk ~= safeBotWalk and originalWalk ~= walk then
    local ok, result = pcall(function()
      return originalWalk(dir)
    end)
    if ok then
      safeBotWalking = false
      return result ~= false
    end
  end

  if player and player.getPosition and player.autoWalk then
    local targetPos = offsetByDir(player:getPosition(), dir)
    if targetPos then
      local ok, result = pcall(function()
        return player:autoWalk(targetPos)
      end)
      if ok then
        safeBotWalking = false
        return result ~= false
      end
    end
  end

  safeBotWalking = false
  return false
end

walk = safeBotWalk
modules.game_walking.walk = safeBotWalk
modules.game_walking.smartWalk = safeBotWalk

if not modules.game_walking.stopSmartWalk then
  modules.game_walking.stopSmartWalk = function() end
end

function tileHasCreature(tile)
  if not tile then
    return false
  end

  if tile.getCreatures then
    local ok, creatures = pcall(function()
      return tile:getCreatures()
    end)
    return ok and creatures and #creatures > 0
  end

  if tile.getTopCreature then
    local ok, creature = pcall(function()
      return tile:getTopCreature()
    end)
    return ok and creature ~= nil
  end

  if tile.getTopThing then
    local ok, thing = pcall(function()
      return tile:getTopThing()
    end)
    if ok and thing and thing.isCreature then
      local creatureOk, isCreature = pcall(function()
        return thing:isCreature()
      end)
      return creatureOk and isCreature == true
    end
  end

  return false
end

-- TargetBot & Combat compatibility
if g_game then
  local nativeCancelAttack = g_game.cancelAttack
  local nativeCancelAttackAndFollow = g_game.cancelAttackAndFollow
  if type(nativeCancelAttackAndFollow) ~= "function" then
    g_game.cancelAttackAndFollow = function()
      if type(nativeCancelAttack) == "function" then pcall(nativeCancelAttack) end
      if type(g_game.cancelFollow) == "function" then pcall(g_game.cancelFollow) end
    end
  end
  if type(nativeCancelAttack) ~= "function" then
    g_game.cancelAttack = function()
      if type(nativeCancelAttackAndFollow) == "function" then
        return pcall(nativeCancelAttackAndFollow)
      end
      return false
    end
  end
  if type(g_game.isAttacking) ~= "function" then
    g_game.isAttacking = function()
      if type(g_game.getAttackingCreature) == "function" then
        local ok, c = pcall(g_game.getAttackingCreature)
        return ok and c ~= nil
      end
      return false
    end
  end
end

