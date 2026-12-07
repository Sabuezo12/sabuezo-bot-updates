-- Spell requirements: Tibia library, checked 2026-10-01. Areas: reference OT
-- implementations (Crystal/Canary). Mythic can override them; presets are editable.
AttackSpellCatalog = {}
local C = AttackSpellCatalog
C.version = 20261014
C.vocations = {"Paladin", "Monk", "Sorcerer", "Druid", "Knight"}

C.models = {
  {name="Target diamond (13 tiles)", anchor="target", mask="00100/01110/11@11/01110/00100", range=7},
  {name="Target circle (37 tiles)", anchor="target", mask="0011100/0111110/1111111/111@111/1111111/0111110/0011100", range=7},
  {name="Target square (5x5)", anchor="target", mask="11111/11111/11@11/11111/11111", range=7},
  {name="Caster ring (burst)", anchor="caster", mask="000111000/001111100/011111110/111000111/1110C0111/111000111/011111110/001111100/000111000"},
  {name="Forked Thorns (6 targets)", anchor="target", chain=true, fork=true, range=7, jump=5, maxTargets=6},
  {name="Forked Glacier (7 targets)", anchor="target", chain=true, fork=true, range=7, jump=5, maxTargets=7},
  {name="Chained Penance (nearest chain)", anchor="caster", chain=true, range=4, jump=3, maxTargets=3},
  {name="Spiritual Outburst (nearest chain)", anchor="caster", chain=true, range=3, jump=3, maxTargets=4},
  {name="Flurry of Blows (directional)", anchor="caster", mask="010/111/111/1C1", directional=true, wave=true},
  {name="Greater Flurry (directional)", anchor="caster", mask="00100/01110/01110/11111/01C10", directional=true, wave=true},
  {name="Sweeping Takedown (directional)", anchor="caster", mask="01110/11111/11111/11111/11C11", directional=true, wave=true,
    innerMask="111/111/1C1", outerWeight=0.75},
  {name="Death Beam (5 ahead)", anchor="caster", mask="1/1/1/1/1/C", directional=true, beam=5},
  {name="Death Beam (6 ahead)", anchor="caster", mask="1/1/1/1/1/1/C", directional=true, beam=6},
  {name="Death Beam (7 ahead)", anchor="caster", mask="1/1/1/1/1/1/1/C", directional=true, beam=7},
  {name="Flurry enlarged (Wheel)", anchor="caster", mask="00100/01110/11111/11C11/11011", directional=true, wave=true},
  {name="Target circle (21 tiles)", anchor="target", mask="01110/11111/11@11/11111/01110", range=7},
  {name="Divine Empowerment (5s support)", anchor="caster", support=true, range=3},
  {name="Executioner's Throw (3 targets; Wheel editable)", anchor="target", chain=true, range=5, jump=3, maxTargets=3},
  -- Balanced Brawl (exori mas res): AREA_BALANCED_BRAWL of Canary's register_spells.lua. Its
  -- centre (value 2, not hit) is the tile in front of the caster (Spells::getCasterPosition),
  -- so the half circle reaches 6 SQM ahead and to the sides and skips the 8 adjacent tiles.
  {name="Balanced Brawl (medio circulo delante)", anchor="caster", directional=true, support=true,
    mask="0000001000000/0000111110000/0001111111000/0011111111100/0111111111110/0111100011110/111110C011111"},
}
C.patternNames = {}
for i, model in ipairs(C.models) do C.patternNames[i] = model.name end

local function spell(vocation, name, words, level, mana, cooldown, pattern, note, extra)
  local data = {vocation=vocation, name=name, words=words, level=level, mana=mana,
    cooldown=cooldown, pattern=pattern, note=note, category=pattern and 6 or 1,
    range=7, id=words:gsub(" ", "_")}
  for key, value in pairs(extra or {}) do data[key] = value end
  return data
end
-- Pull support (change 209), from Canary's data/scripts/spells/support: Divine Dazzle and
-- Chivalrous Challenge chain only to monsters whose type fights at range (targetDistance > 1),
-- never summons or reward bosses, and fail with a boss on screen; Balanced Brawl sets melee
-- distance on every monster in its area. While that lasts a monster does not run away either
-- (Monster::isFleeing). pullHold: how long a monster must stay 2+ SQM away without coming
-- closer before it counts. pullLegacy: an old row without that field keeps counting every
-- monster not next to you, as before.
C.spells = {
  spell("Paladin", "Divine Dazzle", "exana amp res", 250, 80, 16000, nil,
    "SOPORTE, sin dano: los monstruos de DISTANCIA alcanzados pelean cuerpo a cuerpo 12 s (no los provoca). Cadena base de 3, salto 6 SQM; Wheel puede ampliarlo. El servidor elige: solo monstruos de distancia, nunca invocaciones; falla si hay un jefe de recompensa en pantalla.",
    {category=4, range=6, support=true, spellId=238, group=3, supportTargets=3, supportJump=6,
      pull=true, rangedOnly=true, pullDuration=12000, pullHold=2000, pullLegacy=true}),
  spell("Knight", "Chivalrous Challenge", "exeta amp res", 150, 80, 2000, nil,
    "SOPORTE: provoca a los monstruos de DISTANCIA alcanzados (te atacan a ti 12 s) y los hace pelear cuerpo a cuerpo 12 s. Cadena base de 5, salto 6 SQM; seleccion final del servidor. Falla si hay un jefe de recompensa en pantalla.",
    {category=4, range=6, support=true, spellId=237, group=3, supportTargets=5, supportJump=6,
      pull=true, rangedOnly=true, pullDuration=12000, pullHold=2000, pullLegacy=true, taunt=true}),
  spell("Monk", "Balanced Brawl", "exori mas res", 175, 80, 10000, nil,
    "SOPORTE, sin dano: medio circulo grande delante de ti (51 SQM; no toca las 8 casillas de tu lado). Durante 16 s los monstruos alcanzados pelean cuerpo a cuerpo: los de distancia se acercan y los que huyen dejan de huir. No los provoca: siguen atacando a quien atacaban. Necesita linea de vision; no se usa en zona protegida. El bot solo cuenta monstruos que no estan al lado de ningun jugador, tienen sitio para acercarse y no se acercan solos (o huyen).",
    {category=4, range=6, support=true, spellId=280, group=3, pull=true, pullArea=19,
      pullDuration=16000, pullHold=2000}),
  spell("Knight", "Challenge", "exeta res", 20, 30, 2000, nil,
    "Provoca monstruos adyacentes que atacan a un aliado a 6 SQM (proyectil, vida o aviso por Navi) y repite si siguen atacandolo. Solo o en party, tambien al que va a huir.",
    {category=4, range=1, support=true, spellId=93, group=3, partyRange=6, refresh=6000}),
  spell("Knight", "Executioner's Throw", "exori amp kor", 300, 225, 18000, 18,
    "Fisico en cadena: objetivo + 2 saltos base; Wheel puede ampliar a 4/5 objetivos. Alcance 5, salto 3 SQM. Ajusta Objetivos a tu Wheel."),
  spell("Paladin", "Ethereal Barrage", "exori dir moe", 60, 135, 4000, 16,
    "Fisico; escala con distance fighting. Apunta a la mejor casilla: 21 SQM (5x5 sin esquinas), radio 2; alcance hasta 7 SQM."),
  spell("Paladin", "Divine Barrage", "exori dir san", 70, 175, 4000, 16,
    "Holy; escala con magic level. Apunta a la mejor casilla: 21 SQM (5x5 sin esquinas), radio 2; alcance hasta 7 SQM."),
  spell("Paladin", "Divine Grenade", "exevo tempo mas san", 0, 160, 26000, 16,
    "Holy; se lanza SIEMPRE en tu casilla, en cuanto hay los monstruos configurados dentro del area (21 SQM a tu alrededor, posiciones actuales, sin prediccion). Explota a los 3 segundos. Requiere Wheel of Destiny.", {wheel=true, delayed=3000}),
  spell("Paladin", "Divine Empowerment", "utevo grav san", 300, 500, 32000, 17,
    "Campo 3x3 durante 5s: aumenta TU dano mientras estes dentro. Espera a estar quieto y a tener un ataque util proximo. Conteo: monstruos cercanos, no casillas del campo. Requiere Wheel.",
    {wheel=true, support=true, duration=5000, spellId=268, group=3}),
  spell("Sorcerer", "Death Echo", "exevo mort ora", 120, 150, 6000, 3,
    "Area 5x5; segundo impacto al segundo (50%). Elemento segun stance.", {delayed=1000}),
  spell("Sorcerer", "Great Death Beam", "exevo max mort", 300, 140, 6000, 12,
    "Beam direccional. Wheel puede aumentar longitud y agregar beams laterales.", {secondary="Great Beams", secondaryCooldown=6000}),
  spell("Druid", "Forked Thorns", "exevo fur tera", 80, 180, 6000, 5,
    "Earth; objetivo + hasta 5 enemigos cercanos. Wheel agrega un objetivo."),
  spell("Druid", "Forked Glacier", "exevo fur frigo", 90, 180, 6000, 6,
    "Ice; objetivo + hasta 6 enemigos cercanos. Wheel agrega un objetivo."),
  spell("Druid", "Ice Burst", "exevo ulus frigo", 0, 230, 22000, 4,
    "Ice; anillo de radio 4: NO golpea el centro ni las 8 casillas adyacentes (1 SQM). Wheel bonifica objetivos con MAS del 60% HP; comparte CD con Terra Burst.", {wheel=true, secondary="Bursts Of Nature", secondaryCooldown=22000}),
  spell("Druid", "Terra Burst", "exevo ulus tera", 0, 230, 22000, 4,
    "Earth; anillo de radio 4: NO golpea el centro ni las 8 casillas adyacentes (1 SQM). Wheel bonifica objetivos con MAS del 60% HP; comparte CD con Ice Burst.", {wheel=true, secondary="Bursts Of Nature", secondaryCooldown=22000}),
  spell("Monk", "Swift Jab", "exori infir pug", 1, 3, 2000, nil,
    "Builder: genera Harmony. Golpea un objetivo adyacente.", {range=1, harmony="builder"}),
  spell("Monk", "Double Jab", "exori pug", 14, 30, 4000, nil,
    "Builder: genera Harmony. Golpea un objetivo adyacente.", {range=1, harmony="builder"}),
  spell("Monk", "Lesser Mystic Repulse", "exori infir amp pug", 6, 30, 20000, nil,
    "Builder a distancia; genera Harmony.", {harmony="builder"}),
  spell("Monk", "Mystic Repulse", "exori amp pug", 30, 150, 8000, nil,
    "Builder a distancia; genera Harmony. CD oficial actualizado en septiembre.", {harmony="builder"}),
  spell("Monk", "Flurry of Blows", "exori mas pug", 35, 110, 4000, 9,
    "Builder direccional; genera Harmony. Selecciona patron Wheel si tienes area ampliada.", {harmony="builder"}),
  spell("Monk", "Greater Flurry of Blows", "exori gran mas pug", 90, 300, 16000, 10,
    "Builder direccional de area mayor; genera Harmony.", {harmony="builder"}),
  spell("Monk", "Forceful Uppercut", "exori gran pug", 110, 325, 60000, nil,
    "Builder; golpe fuerte a un enemigo adyacente. Requiere aprenderlo en shrine.", {range=1, harmony="builder"}),
  spell("Monk", "Tiger Clash", "exori infir nia", 1, 18, 8000, nil,
    "Spender: consume Harmony. Golpea un objetivo adyacente.", {range=1, harmony="spender"}),
  spell("Monk", "Greater Tiger Clash", "exori nia", 18, 50, 8000, nil,
    "Spender: consume Harmony. Golpea un objetivo adyacente.", {range=1, harmony="spender"}),
  spell("Monk", "Chained Penance", "exori med pug", 70, 180, 4000, 7,
    "Builder; inicia cerca del personaje y encadena al enemigo mas cercano. Conteo estimado.", {harmony="builder"}),
  spell("Monk", "Sweeping Takedown", "exori mas nia", 60, 195, 8000, 11,
    "Spender direccional; consume Harmony y alcanza dos zonas consecutivas.", {harmony="spender"}),
  spell("Monk", "Devastating Knockout", "exori gran nia", 125, 210, 8000, nil,
    "Spender a distancia. CD 8s y rango 7 en el ajuste oficial de septiembre.", {harmony="spender"}),
  spell("Monk", "Spiritual Outburst", "exori gran mas nia", 0, 425, 24000, 8,
    "Spender en cadena desde el personaje. Requiere Wheel; con 5 Harmony repite el golpe.", {harmony="spender", wheel=true}),
  spell("Monk", "Thousand Fist Blows", "exori mas amp pug", 120, 145, 8000, 2,
    "Builder; area alrededor del objetivo. CD oficial actualizado en septiembre.", {harmony="builder"}),
}

function C.normalize(words)
  return tostring(words or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
end

-- The legacy input stored its hint as text. Never turn that hint into a
-- required monster name when an old rule is opened in the current editor.
function C.parseMonsterNames(value)
  local names = C.normalize(value)
  if names == '' or names == '*' then return '*', true end
  local monsters = {}
  for name in names:gmatch('[^,]+') do
    name = C.normalize(name)
    if name ~= '' and name ~= 'monster names' then monsters[#monsters+1] = name end
  end
  if #monsters == 0 then return '*', true end
  return table.concat(monsters, ', '), monsters
end

local function repairMonsterNames(entry)
  if type(entry.monsters) == 'table' then
    for _, name in ipairs(entry.monsters) do
      if C.normalize(name) == 'monster names' then
        -- Keep real restrictions when the old hint was saved alongside names.
        entry.creatures, entry.monsters = C.parseMonsterNames(table.concat(entry.monsters, ', '))
        return true
      end
    end
  end
  if C.normalize(entry.creatures) == 'monster names' then
    -- A real saved allowlist remains authoritative over stale display text.
    entry.creatures = type(entry.monsters) == 'table' and #entry.monsters > 0 and
      table.concat(entry.monsters, ', ') or '*'
    return true
  end
  return false
end
C.byWords = {}
for _, data in ipairs(C.spells) do C.byWords[data.words] = data end
function C.find(words) return C.byWords[C.normalize(words)] end
function C.isChallenge(entry)
  return (entry.itemId or 0) <= 100 and C.normalize(entry.spell) == 'exeta res'
end
function C.isBarrage(entry)
  local words = C.normalize(entry.spell)
  return (entry.itemId or 0) <= 100 and (words == "exori dir moe" or words == "exori dir san")
end
function C.list(vocation)
  local result = {}
  for _, data in ipairs(C.spells) do
    if data.vocation == vocation then table.insert(result, data) end
  end
  return result
end

function C.describe(data)
  local model = data.pattern and C.models[data.pattern] or data.pullArea and C.models[data.pullArea]
  return data.name .. "\n" .. data.words .. "\n" ..
    "Level: " .. (data.level > 0 and data.level or "Wheel / inicial") ..
    " | Mana: " .. data.mana .. " | CD: " .. data.cooldown / 1000 .. "s\n" ..
    (model and model.name or data.partyRange and 'Soporte en las 8 casillas adyacentes' or "Target, range " .. data.range) .. "\n" .. data.note
end

-- Pull rows (exori mas res, exana amp res, exeta amp res): the catalog data, or nil.
function C.isPull(entry)
  if not entry or (entry.itemId or 0) > 100 then return nil end
  local data = C.find(entry.spell)
  return data and data.pull and data or nil
end
-- Milliseconds a monster must keep away before it counts; 0 counts every monster not next to you.
function C.pullHold(entry, data)
  data = data or C.isPull(entry)
  local hold = tonumber(entry.pullHold)
  if not hold then hold = data and not data.pullLegacy and data.pullHold or 0 end
  return math.max(0, math.min(10000, hold))
end

local GRENADE_AIM_VERSION = 20261110
local function applyGrenadePlacement(entry, data)
  entry.category, entry.patternCategory, entry.pattern = 6, 5, 16
  entry.spellRange = 0
  entry.grenadeAimVersion = GRENADE_AIM_VERSION
  entry.catalogGeometryVersion, entry.catalogSpell = C.version, data.id
  entry.description = "[En ti] " .. entry.spell .. " (" .. entry.count .. (entry.orMore and "+" or "") .. ")"
  entry.tooltip = C.describe(data) .. "\nSiempre se lanza en tu casilla, en cuanto hay los monstruos configurados en el area."
end

local function applyChallengePlacement(entry,data)
  entry.category,entry.patternCategory,entry.pattern=4,3,data.range
  entry.spellRange=data.range
  entry.catalogSpell,entry.catalogGeometryVersion=data.id,C.version
  entry.chainTargets,entry.chainJump=nil,nil
  entry.challengeRulesVersion=20261112
  entry.description='[Challenge] '..data.words..' ('..entry.count..(entry.orMore and '+' or '')..')'
  entry.tooltip=C.describe(data)
end

-- New pull rows start with the hold time; rows saved before keep theirs (see C.pullHold).
local function applyPullPlacement(entry,data)
  entry.category,entry.patternCategory,entry.pattern=4,3,data.range
  entry.spellRange=data.range
  entry.chainTargets,entry.chainJump=nil,nil
  entry.pullHold=entry.pullHold or data.pullHold
  entry.supportGeometryVersion=20261014
  entry.catalogSpell,entry.catalogGeometryVersion=data.id,C.version
  entry.description='[Atraer] '..data.words..' ('..entry.count..(entry.orMore and '+' or '')..')'
  entry.tooltip=C.describe(data)
end

function C.makeEntry(data, overrides)
  local entry = {creatures="*", monsters=true, mana=1, count=1, minHp=0, maxHp=100,
    cooldown=data.cooldown, itemId=0, spell=data.words, enabled=false, category=data.category,
    patternCategory=data.pattern and 5 or 1, pattern=data.pattern or data.range,
    orMore=true, catalogSpell=data.id, catalogGeometryVersion=C.version, spellRange=data.range,
    minimumHarmony=0, tooltip=C.describe(data)}
  local model = data.pattern and C.models[data.pattern]
  if model then
    entry.spellRange = model.range or 7
    entry.chainTargets, entry.chainJump = model.maxTargets, model.jump
  end
  for key, value in pairs(overrides or {}) do entry[key] = value end
  entry.description = "[" .. (model and model.name or "Target") .. "] " .. data.words ..
    " (" .. entry.count .. (entry.orMore and "+" or "") .. ")"
  if data.words == "exevo tempo mas san" then applyGrenadePlacement(entry, data) end
  if data.partyRange then applyChallengePlacement(entry,data) end
  if data.pull then applyPullPlacement(entry,data) end
  return entry
end

-- Convert the old screen-count entry to the target-area category once. Preserve
-- user's thresholds, ordering, enabled state and custom cooldown.
function C.migrateEntry(entry)
  local namesChanged = repairMonsterNames(entry)
  if C.normalize(entry.spell)=='exori scu' and not entry.customGeometry and not entry.shieldSlamGeometry20261014 then
    entry.category,entry.patternCategory,entry.pattern=5,4,1
    entry.shieldSlamGeometry20261014=true
    entry.description='[Area adyacente] '..entry.spell..' ('..entry.count..(entry.orMore and '+' or '')..')'
    return true
  end
  local data = C.find(entry.spell)
  if C.isChallenge(entry) then
    if entry.challengeRulesVersion~=20261112 or entry.category~=4 or entry.patternCategory~=3 or
        entry.pattern~=data.range or entry.spellRange~=data.range then
      applyChallengePlacement(entry,data)
      return true
    end
    return namesChanged
  end
  if data and data.support and entry.supportGeometryVersion ~= 20261014 then
    if data.words == 'exana amp res' or data.words == 'exeta amp res' then
      entry.category, entry.patternCategory, entry.pattern = 4, 3, data.range
      entry.spellRange = data.range
      entry.chainTargets, entry.chainJump = nil, nil
      entry.tooltip = C.describe(data)
      entry.description = '[Soporte] '..entry.spell..' ('..entry.count..(entry.orMore and '+' or '')..')'
      entry.supportGeometryVersion = 20261014
      return true
    end
  end
  -- Canonical Burst/Throw rows from old catalogs need their true footprint.
  -- Respect geometry explicitly edited in the new editor.
  if data and not entry.customGeometry and entry.geometryFix20261014 ~= true and
    (data.words == 'exevo ulus frigo' or data.words == 'exevo ulus tera' or data.words == 'exori amp kor') then
    entry.category, entry.patternCategory, entry.pattern = 6, 5, data.pattern
    local model = C.models[data.pattern]
    entry.spellRange = model.range or 7
    entry.chainTargets = entry.chainTargets or model.maxTargets
    entry.chainJump = entry.chainJump or model.jump
    entry.geometryFix20261014, entry.catalogGeometryVersion = true, C.version
    entry.tooltip = C.describe(data)
    return true
  end
  if data and C.isDivineGrenade(entry) and entry.grenadeAimVersion ~= GRENADE_AIM_VERSION then
    applyGrenadePlacement(entry, data)
    return true
  end
  if data and C.isBarrage(entry) and entry.barrageAimVersion ~= 20261003 then
    entry.category, entry.patternCategory, entry.pattern = 6, 5, 16
    entry.spellRange = math.min(7, tonumber(entry.spellRange) or 7)
    entry.barrageAimVersion = 20261003
    entry.catalogGeometryVersion, entry.catalogSpell = C.version, data.id
    entry.description = "[Mejor casilla: area 21] " .. entry.spell .. " (" .. entry.count .. (entry.orMore and "+" or "") .. ")"
    entry.tooltip = C.describe(data)
    return true
  end
  if not data or not data.pattern or entry.catalogGeometryVersion == C.version then return namesChanged end
  if entry.category ~= 1 and entry.category ~= 5 then return namesChanged end
  entry.category, entry.patternCategory, entry.pattern = 6, 5, data.pattern
  entry.catalogGeometryVersion, entry.catalogSpell = C.version, data.id
  local model = C.models[data.pattern]
  entry.spellRange = model.range or 7
  entry.chainTargets, entry.chainJump = model.maxTargets, model.jump
  entry.description = "[" .. model.name .. "] " .. entry.spell .. " (" .. entry.count .. (entry.orMore and "+" or "") .. ")"
  entry.tooltip = C.describe(data)
  return true
end

-- Geometry is independent of OTC APIs so it can be checked with map fixtures.
local function distance(a, b)
  if not a or not b or a.z ~= b.z then return math.huge end
  return math.max(math.abs(a.x-b.x), math.abs(a.y-b.y))
end
C.distance = distance
local function offsets(mask)
  local rows, originX, originY = {}, 0, 0
  for row in mask:gmatch("[^/]+") do
    rows[#rows+1] = row
    local x = row:find("[@C]")
    if x then originX, originY = x, #rows end
  end
  local result = {}
  for y, row in ipairs(rows) do
    for x=1,#row do
      local cell = row:sub(x,x)
      if cell == "1" or cell == "@" then result[#result+1] = {x=x-originX,y=y-originY} end
    end
  end
  return result
end
for _, model in ipairs(C.models) do if model.mask then model.offsets = offsets(model.mask) end end
local sweeping = C.models[11]
local innerCells = {}
for _, cell in ipairs(offsets(sweeping.innerMask)) do innerCells[cell.x .. ":" .. cell.y] = true end
for _, cell in ipairs(sweeping.offsets) do
  if not innerCells[cell.x .. ":" .. cell.y] then cell.weight = sweeping.outerWeight end
end

local function matches(entry, actor)
  if not actor.monster or actor.summon or actor.shootable==false or (actor.hp or 0)<=0 then return false end
  if actor.hp < entry.minHp or actor.hp > entry.maxHp then return false end
  if type(entry.monsters) ~= "table" or #entry.monsters == 0 then return true end
  for _, name in ipairs(entry.monsters) do
    if C.normalize(name) == C.normalize(actor.name) then return true end
  end
  return false
end
local function rotated(offset, direction)
  if direction == 1 then return -offset.y, offset.x end
  if direction == 2 then return -offset.x, -offset.y end
  if direction == 3 then return offset.y, -offset.x end
  return offset.x, offset.y
end

-- Aimable Barrages hit the same 21-tile area as diamond arrows. Generate
-- only centres which can hit a matching monster, instead of scanning the map.
-- An empty/occupied centre is legal: line of sight matters, walkability does not.
function C.bestBarrage(entry, caster, targetActor, actors, pvpSafe, canAim)
  local area = C.models[16].offsets
  local range = math.max(0, math.min(7, tonumber(entry.spellRange) or 7))
  local candidates, players = {}, {}
  for _, actor in ipairs(actors) do
    if actor.pos and actor.pos.z == caster.z then
      if pvpSafe and actor.unsafePlayer then players[#players+1] = actor.pos end
      if matches(entry, actor) then
        for _, offset in ipairs(area) do
          local x, y = actor.pos.x-offset.x, actor.pos.y-offset.y
          if math.max(math.abs(x-caster.x), math.abs(y-caster.y)) <= range then
            local key = x .. ":" .. y
            local point = candidates[key]
            if not point then
              point = {pos={x=x,y=y,z=caster.z}, amount=0, spread=0, hitsTarget=false}
              candidates[key] = point
            end
            point.amount = point.amount+1
            point.spread = point.spread+math.abs(offset.x)+math.abs(offset.y)
            if targetActor and actor.id == targetActor.id then point.hitsTarget=true end
          end
        end
      end
    end
  end
  local best
  for _, point in pairs(candidates) do
    local enough = entry.orMore and point.amount >= entry.count or not entry.orMore and point.amount == entry.count
    if enough then
      local unsafe = false
      for _, position in ipairs(players) do
        if distance(position, point.pos) <= 4 then
          -- Keep AttackBot's existing two-tile Anti-RS margin around the area.
          for _, offset in ipairs(area) do
            if math.max(math.abs(position.x-point.pos.x-offset.x),
              math.abs(position.y-point.pos.y-offset.y)) <= 2 then unsafe=true; break end
          end
        end
        if unsafe then break end
      end
      if not unsafe then
        point.targetDistance = targetActor and distance(point.pos, targetActor.pos) or math.huge
        point.castDistance = distance(caster, point.pos)
        local better = not best or point.amount > best.amount
        if best and point.amount == best.amount then
          if point.hitsTarget ~= best.hitsTarget then better = point.hitsTarget
          elseif point.spread ~= best.spread then better = point.spread < best.spread
          elseif point.targetDistance ~= best.targetDistance then better = point.targetDistance < best.targetDistance
          elseif point.castDistance ~= best.castDistance then better = point.castDistance < best.castDistance
          elseif point.pos.x ~= best.pos.x then better = point.pos.x < best.pos.x
          else better = point.pos.y < best.pos.y end
        end
        -- A tile which cannot improve the current choice needs no native
        -- line-of-sight query. Retain exactly the same ranking and tie breaks.
        if better and canAim(point.pos) then best=point end
      end
    end
  end
  return best
end

function C.evaluate(entry, caster, targetActor, actors, direction, pvpSafe)
  local model = C.models[entry.pattern]
  if not model then return 0, false end
  local anchor = model.anchor == "target" and targetActor and targetActor.pos or caster
  if not anchor or (model.anchor == "target" and distance(caster, anchor) > (entry.spellRange or model.range or 7)) then return 0, false end
  local count, unsafe = 0, false
  local hit, visited = {}, {}
  local function add(actor)
    visited[actor.id] = true
    hit[#hit+1] = actor
    if matches(entry, actor) then count = count+1 end
    if actor.unsafePlayer then unsafe = true end
  end
  if not model.chain then
    local cells = {}
    for _, offset in ipairs(model.offsets) do
      local x,y = rotated(offset, model.directional and direction or 0)
      cells[(anchor.x+x) .. ":" .. (anchor.y+y)] = true
    end
    for _, actor in ipairs(actors) do
      if actor.pos.z == anchor.z and cells[actor.pos.x .. ":" .. actor.pos.y] then add(actor) end
      -- Delayed areas use the existing two-tile PVP safety margin.
      if pvpSafe and actor.unsafePlayer and actor.pos.z == anchor.z then
        for _, offset in ipairs(model.offsets) do
          local x,y = rotated(offset, model.directional and direction or 0)
          if distance(actor.pos,{x=anchor.x+x,y=anchor.y+y,z=anchor.z}) <= 2 then unsafe=true; break end
        end
      end
    end
  else
    local maxTargets = entry.chainTargets or model.maxTargets
    local jump = entry.chainJump or model.jump
    local current = anchor
    if model.anchor == "target" and targetActor then add(targetActor) end
    while #hit < maxTargets do
      local nearest, nearestDistance
      local range = #hit == 0 and (entry.spellRange or model.range) or jump
      for _, actor in ipairs(actors) do
        local d = distance(current, actor.pos)
        if actor.monster and not actor.summon and actor.shootable~=false and (actor.hp or 0)>0 and not visited[actor.id] and d <= range and
          (not nearestDistance or d < nearestDistance or d == nearestDistance and actor.id < nearest.id) then
          nearest, nearestDistance = actor, d
        end
      end
      if not nearest then break end
      add(nearest)
      if not model.fork then current = nearest.pos end
    end
    -- Server paths and tie-breaking can differ. Check all reachable chain branches
    -- for players, rather than only the predicted route used for the count.
    if pvpSafe then
      local frontier = {{pos=anchor, range=model.anchor == "caster" and (entry.spellRange or model.range) or jump}}
      local reachable = {}
      for depth=1,maxTargets do
        local nextFrontier = {}
        for _, point in ipairs(frontier) do
          for _, actor in ipairs(actors) do
            if distance(point.pos,actor.pos) <= point.range then
              if actor.unsafePlayer then unsafe=true end
              if actor.monster and not actor.summon and not reachable[actor.id] then
                reachable[actor.id]=true
                nextFrontier[#nextFrontier+1]={pos=actor.pos,range=jump}
              end
            end
          end
        end
        if model.fork then break end
        frontier = nextFrontier
      end
    end
  end
  return count, pvpSafe and unsafe or false, hit
end

-- Divine Grenade explodes at its original tile after three seconds. Keep short,
-- copied observations; neither a moving target nor a changing OTC position
-- object may move the predicted explosion centre after the spell is planted.
function C.isDivineGrenade(entry)
  return (entry.itemId or 0) <= 100 and C.normalize(entry.spell) == "exevo tempo mas san"
end

function C.grenadeAimAllowed(caster, position)
  return caster ~= nil and position ~= nil and caster.z == position.z and distance(caster, position) <= 1
end

function C.isDivineEmpowerment(entry)
  return (entry.itemId or 0) <= 100 and C.normalize(entry.spell) == "utevo grav san"
end

function C.observeGrenade(history, caster, actors, time)
  if not history.last or time < history.last or time-history.last > 1000 or
    history.floor ~= caster.z then history.actors = {} end
  history.last, history.floor = time, caster.z
  local seen = {}
  local function observe(key, actor)
    seen[key] = true
    local track = history.actors[key]
    local last = track and track.samples[#track.samples]
    if not last or track.name ~= actor.name or time-last.time > 500 or
      distance(last.pos, actor.pos) > 2 then
      track = {name=actor.name, samples={}, movedAt=time}
      history.actors[key] = track
      last = nil
    end
    if last and distance(last.pos, actor.pos) > 0 then track.movedAt = time end
    if not last or time > last.time then
      track.samples[#track.samples+1] = {time=time, hp=actor.hp,
        pos={x=actor.pos.x, y=actor.pos.y, z=actor.pos.z}}
    end
    -- Retain the sample just before the window boundary for health trends.
    while #track.samples > 2 and track.samples[2].time < time-2000 do
      table.remove(track.samples, 1)
    end
  end
  observe("caster", {name="caster", pos=caster})
  for _, actor in ipairs(actors) do observe(actor.id, actor) end
  for key in pairs(history.actors) do if not seen[key] then history.actors[key] = nil end end
end

local function grenadeVelocity(track, time)
  local samples = track.samples
  local last, first = samples[#samples], samples[1]
  if time-track.movedAt >= 400 then return 0, 0 end
  for _, sample in ipairs(samples) do
    if time-sample.time >= 400 and time-sample.time <= 1000 then first=sample; break end
  end
  local elapsed = last.time-first.time
  if elapsed <= 0 then return 0, 0 end
  return (last.pos.x-first.pos.x)/elapsed, (last.pos.y-first.pos.y)/elapsed
end

-- A monster approaching a stationary character normally stops in the adjacent
-- squares. Clip that forecast at the box instead of extrapolating through it.
local function grenadeApproachTime(position, vx, vy, caster, delay)
  local enter, leave = 0, delay
  for _, axis in ipairs({{position.x, vx, caster.x}, {position.y, vy, caster.y}}) do
    local p, speed, centre = axis[1], axis[2], axis[3]
    if speed == 0 then
      if math.abs(p-centre) > 1 then return delay end
    else
      local a, b = (centre-1-p)/speed, (centre+1-p)/speed
      enter, leave = math.max(enter, math.min(a,b)), math.min(leave, math.max(a,b))
      if enter > leave then return delay end
    end
  end
  return math.max(0, enter)
end

-- Forecast once per decision, then score all possible centres against that same
-- scene. Keep current HP for the user's filters; exclude likely deaths entirely.
local function grenadeForecast(entry, caster, actors, history, time)
  local casterTrack = history.actors and history.actors.caster
  if not casterTrack then return {} end
  local delay = C.find(entry.spell).delayed
  local casterStill = time-casterTrack.movedAt >= 400
  local casterVX, casterVY = grenadeVelocity(casterTrack, time)
  local predicted = {}
  for _, actor in ipairs(actors) do
    local forecast = {}
    for key, value in pairs(actor) do forecast[key] = value end
    forecast.pos = {x=actor.pos.x, y=actor.pos.y, z=actor.pos.z}
    local track = history.actors[actor.id]
    local observed = track and time-track.samples[1].time or 0
    if track and observed >= 400 then
      local vx, vy = grenadeVelocity(track, time)
      local travel = delay
      if actor.monster and not actor.summon then
        if casterStill and (caster.x-actor.pos.x)*vx+(caster.y-actor.pos.y)*vy > 0 then
          travel = grenadeApproachTime(actor.pos, vx, vy, caster, delay)
        elseif not casterStill and distance(caster, actor.pos) <= 1 then
          -- Adjacent monsters are likely to follow a running character even if
          -- their next step has not yet arrived from the server.
          vx, vy = casterVX, casterVY
        end
      end
      forecast.pos.x = math.floor(actor.pos.x+vx*travel+0.5)
      forecast.pos.y = math.floor(actor.pos.y+vy*travel+0.5)
      if actor.monster then
        local first = track.samples[1]
        local remaining
        if observed >= 800 then
          local loss = math.max(0, (first.hp or actor.hp)-actor.hp)
          remaining = actor.hp-loss*delay/observed
        else
          -- With little damage history, save the long cooldown on weak mobs.
          remaining = actor.hp >= 25 and actor.hp or 0
        end
        if remaining <= 5 then forecast.monster = false end
      end
    elseif actor.monster then
      -- Brief observation also avoids firing during a newly arriving pull.
      forecast.monster = false
    end
    predicted[#predicted+1] = forecast
  end
  return predicted
end

-- Divine Grenade is always planted on the caster's own tile and cast as soon as the
-- count is met, the way Divine Empowerment is cast around the caster: it counts the
-- monsters standing in the footprint NOW (no forecast, no waiting to watch the pack
-- move, no "will it be dead in 3 s" filter) and never aims at another tile.
-- `history` and `time` stay in the signature for the existing callers.
function C.bestGrenade(entry, caster, targetActor, actors, pvpSafe, history, time, canAim)
  local own = {}
  for key, value in pairs(entry) do own[key] = value end
  own.spellRange = 0 -- placement radius 0: the only candidate centre is the caster's tile
  return C.bestBarrage(own, caster, targetActor, actors, pvpSafe, canAim)
end

-- Compatibility check for a fixed current-target centre. AttackBot selects
-- new Grenade casts with bestGrenade, which searches the forecast scene.
function C.evaluateGrenade(entry, caster, targetActor, actors, direction, pvpSafe, history, time)
  if not targetActor or not C.grenadeAimAllowed(caster, targetActor.pos) then return 0, false end
  local current, unsafe = C.evaluate(entry, caster, targetActor, actors, direction, pvpSafe)
  local enough = entry.orMore and current >= entry.count or not entry.orMore and current == entry.count
  if not enough then return 0, unsafe end
  local predicted = grenadeForecast(entry, caster, actors, history, time)
  -- The target position deliberately stays CURRENT. Moving it to the predicted
  -- target would incorrectly make the planted grenade follow that creature.
  local count, futureUnsafe = C.evaluate(entry, caster, targetActor, predicted, direction, pvpSafe)
  return count, unsafe or futureUnsafe
end

-- The 3x3 field buffs the caster, rather than damaging monsters on those tiles.
-- Save its long cooldown until the character has stopped and a living pack is
-- close enough for the existing AoE rotation. Movement remains unrestricted.
function C.evaluateEmpowerment(entry, caster, actors, history, time)
  local casterTrack = history.actors and history.actors.caster
  if not casterTrack or time-casterTrack.movedAt < 800 then return 0 end
  local count = 0
  for _, actor in ipairs(actors) do
    if matches(entry, actor) and distance(caster, actor.pos) <= (entry.spellRange or 3) then
      local track = history.actors[actor.id]
      local observed = track and time-track.samples[1].time or 0
      local remaining = 0
      if observed >= 800 then
        local first = track.samples[1]
        local loss = math.max(0, (first.hp or actor.hp)-actor.hp)
        remaining = actor.hp-loss*3000/observed
      elseif observed >= 400 and actor.hp >= 25 then
        remaining = actor.hp
      end
      if remaining > 5 then count = count+1 end
    end
  end
  return count
end

-- Requirements are checked even after vlib has registered the spell's cooldown.
-- Respect the existing RL-conditions switch for custom-server mana/level values.
function C.ready(entry, settings, state)
  local data = C.find(entry.spell)
  if not data then return true end
  if settings.ignoreMana and (state.level < data.level or state.mana < data.mana) then return false end
  if (entry.minimumHarmony or 0) > 0 and (state.harmony == nil or state.harmony < entry.minimumHarmony) then return false end
  if settings.Cooldown and not state.nativeSecondary and data.secondary and state.secondary[data.secondary] and
    state.now-state.secondary[data.secondary] < (entry.secondaryCooldown or math.min(entry.cooldown, data.secondaryCooldown)) then return false end
  return not state.attempts[data.words] or state.now-state.attempts[data.words] >= 1000
end

-- Public geometry: the editor and runtime share the exact mask, including holes.
C.offsets = offsets
-- Adjacent monsters the Challenge would reach, and whether an ally is within partyRange.
function C.challengeScene(entry,caster,actors)
  local data=C.find(entry.spell)
  local party,ids=false,{}
  for _,actor in ipairs(actors) do
    local gap=distance(caster,actor.pos)
    if actor.party and (actor.hp or 0)>0 and gap<=data.partyRange then party=true end
    if gap==data.range and matches(entry,actor) then ids[#ids+1]=actor.id end
  end
  return ids,party
end
function C.challengeTargets(entry,caster,actors)
  local ids,party=C.challengeScene(entry,caster,actors)
  return party and ids or {}
end

function C.supportCount(entry, caster, actors)
  local data = C.find(entry.spell)
  local count = 0
  for _, actor in ipairs(actors) do
    local d = distance(caster, actor.pos)
    if matches(entry, actor) and actor.shootable ~= false and d <= (entry.spellRange or entry.pattern or 7) and
      (not data or not data.supportTargets or d > 1) then count = count+1 end
  end
  return math.min(count, entry.chainTargets or data and data.supportTargets or count)
end

-- Pull support (change 209). Watches every monster on the caster's floor: since when it has
-- been 2+ SQM away (`far`), and its OWN steps measured against the caster's current tile
-- (-1 closer, +1 away), so the caster's own walking never reads as a monster approaching.
-- `pulled` (id -> expiry) and `melee` (id -> true, a server answer "There are no ranged
-- monsters.") survive while the monster stays in sight.
C.PULL_FLEE_HP = 30
C.PULL_FLEE_STEP = 1500
-- Change 284: distance to the nearest player (you included) and whether a monster could come
-- closer to one: a free tile next to it that is nearer. free(p) says if p is walkable now.
function C.nearestPlayer(players, p)
  local best
  for _, q in ipairs(players or {}) do
    local d = distance(q, p)
    if not best or d < best then best = d end
  end
  return best or 99
end
function C.canApproach(players, p, free)
  if not players or not free then return true end
  local here = C.nearestPlayer(players, p)
  for dx = -1, 1 do
    for dy = -1, 1 do
      if dx ~= 0 or dy ~= 0 then
        local q = {x = p.x+dx, y = p.y+dy, z = p.z}
        if C.nearestPlayer(players, q) < here and free(q) then return true end
      end
    end
  end
  return false
end
function C.observePull(history, caster, actors, time)
  if not history.last or time < history.last or time-history.last > 1000 or history.floor ~= caster.z then
    history.actors, history.pulled, history.melee = {}, {}, {}
  end
  history.last, history.floor = time, caster.z
  local players = {{x=caster.x, y=caster.y, z=caster.z}}
  for _, actor in ipairs(actors) do
    if actor.player and actor.pos and actor.pos.z == caster.z then players[#players+1] = actor.pos end
  end
  history.players = players
  local seen = {}
  for _, actor in ipairs(actors) do
    if actor.monster and not actor.summon and actor.pos and actor.pos.z == caster.z and (actor.hp or 0) > 0 then
      seen[actor.id] = true
      local d = distance(caster, actor.pos)
      local n = C.nearestPlayer(players, actor.pos)
      local track = history.actors[actor.id]
      if not track then
        track = {since=time, steps={}, near={}, pos={x=actor.pos.x, y=actor.pos.y, z=actor.pos.z}}
        history.actors[actor.id] = track
      elseif track.pos.x ~= actor.pos.x or track.pos.y ~= actor.pos.y then
        local delta = d-distance(caster, track.pos)
        if delta ~= 0 then track.steps[#track.steps+1] = {at=time, delta=delta} end
        -- The same step against the nearest player now: walking round the pack toward the EK
        -- reads as coming closer, not as keeping away.
        local nearDelta = n-C.nearestPlayer(players, track.pos)
        if nearDelta ~= 0 then track.near[#track.near+1] = {at=time, delta=nearDelta} end
        track.pos = {x=actor.pos.x, y=actor.pos.y, z=actor.pos.z}
      end
      if d <= 1 then track.far = nil elseif not track.far then track.far = time end
      if n <= 1 then track.loose = nil elseif not track.loose then track.loose = time end
      while track.steps[1] and time-track.steps[1].at > 10000 do table.remove(track.steps, 1) end
      while track.near[1] and time-track.near[1].at > 10000 do table.remove(track.near, 1) end
    end
  end
  for id in pairs(history.actors) do
    if not seen[id] then history.actors[id], history.pulled[id], history.melee[id] = nil, nil, nil end
  end
end

-- Why a monster is worth pulling now: 'lejos' (it stays 2+ SQM away and does not come
-- closer), 'huye' (low health and its last own step went away), or nil. fleeLimit: health
-- percent at which this monster runs away (learned or C.PULL_FLEE_HP).
-- Change 284 (Alfonso: Balanced Brawl "lo lanza por lanzar"): a pull only changes a monster
-- that fights at range or runs away. Melee monsters on the EK, or stuck behind others, stayed
-- "away" from the Monk and were counted. Now (rows that do not taunt) a monster counts only
-- while it is next to no player, could come closer (free tile) and its own steps do not bring
-- it nearer to the nearest player. Chivalrous Challenge taunts: it keeps the old count.
function C.pullReason(entry, data, caster, actor, history, time, hold, fleeLimit, free)
  if not matches(entry, actor) or actor.pos.z ~= caster.z then return nil end
  local d = distance(caster, actor.pos)
  if d < 2 or (not data.pullArea and d > (entry.spellRange or data.range)) then return nil end
  if data.rangedOnly and history.melee and history.melee[actor.id] then return nil end
  if hold <= 0 then return 'lejos' end
  if history.pulled and (history.pulled[actor.id] or 0) > time then return nil end
  local track = history.actors and history.actors[actor.id]
  if not track or not track.far then return nil end
  local loose = not data.taunt
  if loose and not track.loose then return nil end
  local since = loose and track.loose or track.far
  local net, away = 0, nil
  for _, step in ipairs(loose and (track.near or {}) or track.steps) do
    if time-step.at <= hold then net = net+step.delta end
    if step.delta > 0 then away = step.at end
  end
  -- A ranged monster that runs away is still ranged: 'lejos' covers it for chain spells.
  if not data.rangedOnly and actor.hp <= (fleeLimit or C.PULL_FLEE_HP) and away and
    time-away <= C.PULL_FLEE_STEP and away >= since then return 'huye' end
  if time-since >= hold and net >= 0 then
    if loose and not C.canApproach(history.players, actor.pos, free) then return nil end
    return 'lejos'
  end
  return nil
end

-- Server facing: a diagonal step leaves the character facing east or west.
function C.cardinal(direction)
  if direction == 4 or direction == 5 then return 1 end
  if direction == 6 or direction == 7 then return 3 end
  if direction and direction >= 0 and direction <= 3 then return direction end
  return nil
end

-- Monsters a pull row would help now. Returns amount (compared with entry.count), the ids
-- counted and, for Balanced Brawl, the direction to face. directions: facings allowed, the
-- current one first (it wins ties). opts.fleeLimit(name), opts.filter(actor) optional.
function C.pullScene(entry, caster, actors, history, time, directions, opts)
  local data = C.isPull(entry)
  if not data then return 0, {}, nil end
  opts = opts or {}
  local hold = C.pullHold(entry, data)
  local eligible = {}
  for _, actor in ipairs(actors) do
    if actor.monster and actor.pos and (not opts.filter or opts.filter(actor)) then
      local limit = opts.fleeLimit and opts.fleeLimit(actor.name)
      if C.pullReason(entry, data, caster, actor, history, time, hold, limit, opts.free) then eligible[#eligible+1] = actor end
    end
  end
  if not data.pullArea then
    local ids = {}
    for i, actor in ipairs(eligible) do ids[i] = actor.id end
    return math.min(#eligible, entry.chainTargets or data.supportTargets or #eligible), ids, nil
  end
  local model = C.models[data.pullArea]
  local bestAmount, bestIds, bestDirection = -1, {}, nil
  for _, direction in ipairs(directions or {0}) do
    local cells = {}
    for _, offset in ipairs(model.offsets) do
      local x, y = rotated(offset, direction)
      cells[(caster.x+x) .. ":" .. (caster.y+y)] = true
    end
    local ids = {}
    for _, actor in ipairs(eligible) do
      if cells[actor.pos.x .. ":" .. actor.pos.y] then ids[#ids+1] = actor.id end
    end
    if #ids > bestAmount then bestAmount, bestIds, bestDirection = #ids, ids, direction end
  end
  return math.max(0, bestAmount), bestIds, bestDirection
end

-- After a confirmed cast: the counted monsters are already pulled until the effect ends.
function C.markPulled(history, ids, until_)
  history.pulled = history.pulled or {}
  for _, id in ipairs(ids or {}) do history.pulled[id] = until_ end
end
-- The server answered "There are no ranged monsters.": every counted monster fights in melee.
function C.markMelee(history, ids)
  local count = 0
  for _ in pairs(history.melee or {}) do count = count+1 end
  -- Without watching (hold 0 rows) nothing prunes it: start over past 256 monsters.
  if count >= 256 then history.melee = {} end
  history.melee = history.melee or {}
  for _, id in ipairs(ids or {}) do history.melee[id] = true end
end
