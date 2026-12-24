-- Escudo de recarga.
--
-- Al recargar el bot, HealBot es de lo ultimo que se carga (unos 3 s). Este modulo se
-- carga justo despues del nucleo y cura con los mismos hechizos y pociones de tu perfil de
-- HealBot (umbrales incluidos) mientras el resto se carga por partes (los demas macros esperan
-- a que termine la carga). El cargador (_Loader.lua) lo apaga al final con RinoReloadGuard.stop().
--
-- Tambien lo usa "Recargar bot" (vBot/Helper.lua): si recargas en peligro, primero se cura.
RinoReloadGuard = {}
local G = RinoReloadGuard
local active = true
local spellAt, itemAt = 0, 0
local SPELL_GAP, ITEM_GAP = 1000, 1000

local function clock() return tonumber(now) or 0 end
local function profile()
  local c = HealBotConfig
  if type(c) ~= 'table' or type(c.healbot) ~= 'table' then return nil end
  local p = c.healbot[tonumber(c.currentHealBotProfile) or 1]
  if type(p) == 'table' and p.enabled then return p end
end
local function stat(origin)
  if origin == 'HP%' then return hppercent()
  elseif origin == 'MP%' then return manapercent()
  elseif origin == 'HP' then return hp()
  elseif origin == 'MP' then return mana() end
end
local function matches(e)
  if type(e) ~= 'table' or not e.enabled then return false end
  local value, limit = stat(e.origin), tonumber(e.value)
  if not value or not limit then return false end
  if e.sign == '<' then return value < limit
  elseif e.sign == '>' then return value > limit
  elseif e.sign == '=' then return value == limit end
  return false
end
-- Curacion de vida aunque todavia no se cumpla el umbral (antes de recargar en peligro).
local function forcedHeal(e)
  return type(e) == 'table' and e.enabled and (e.origin == 'HP%' or e.origin == 'HP')
end

-- Un hechizo y un objeto como mucho, con 1 s entre cada uno. force: curar vida ya.
local function paused()
  if HelperPause and type(HelperPause.isPaused) == 'function' then return HelperPause.isPaused() == true end
  return type(storage.helperUI) == 'table' and storage.helperUI.paused == true
end

function G.tick(force)
  if paused() then return false end
  if not player or (player.getHealthPercent and player:getHealthPercent() <= 0) then return false end
  local p = profile()
  if not p then return false end
  local t, did = clock(), false
  if t >= spellAt then
    for _, e in ipairs(type(p.spellTable) == 'table' and p.spellTable or {}) do
      if type(e.spell) == 'string' and e.spell ~= '' and (matches(e) or force and forcedHeal(e)) and
         (tonumber(e.cost) or 0) <= mana() then
        if pcall(say, e.spell) then spellAt = t + SPELL_GAP; did = true end
        break
      end
    end
  end
  if t >= itemAt and g_game.useInventoryItemWith then
    for _, e in ipairs(type(p.itemTable) == 'table' and p.itemTable or {}) do
      local id = tonumber(e.item)
      if id and id > 0 and (matches(e) or force and forcedHeal(e)) then
        if pcall(g_game.useInventoryItemWith, id, player, tonumber(e.subType) or 0) then itemAt = t + ITEM_GAP; did = true end
        break
      end
    end
  end
  return did
end

-- Peligro: fuera de PZ y con poca vida, monstruos pegados o alguien atacandote.
function G.danger()
  if not player then return false end
  if type(isInPz) == 'function' then
    local ok, pz = pcall(isInPz)
    if ok and pz then return false end
  end
  if hppercent() < 80 then return true end
  local own = player:getPosition()
  if not own or type(getSpectators) ~= 'function' then return false end
  for _, c in ipairs(getSpectators() or {}) do
    local ok, risky = pcall(function()
      if c:isLocalPlayer() then return false end
      local p = c:getPosition()
      if not p or p.z ~= own.z then return false end
      local d = math.max(math.abs(p.x - own.x), math.abs(p.y - own.y))
      if c:isMonster() and d <= 2 then return true end
      return c.isTimedSquareVisible and c:isTimedSquareVisible() and d <= 7 or false
    end)
    if ok and risky then return true end
  end
  return false
end

function G.active() return active end
function G.stop()
  if not active then return end
  active = false
  if G.macro then G.macro.enabled = false end -- sin setOff: un macro sin nombre no se guarda en storage
end

G.macro = macro(100, function()
  if active then G.tick(false) end
end)
