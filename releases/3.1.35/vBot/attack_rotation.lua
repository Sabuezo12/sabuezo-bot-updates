-- General level 400+ PvE area presets for five vocations. Weights estimate relative damage on neutral
-- targets; Mythic resistances, gear and Wheel damage bonuses can change them.
-- Native cooldown icons decide availability, not a hard-coded cast sequence.
AttackRotation = {}
local M, C = AttackRotation, AttackSpellCatalog
M.version = 20261007
M.timingVersion = 2026100702
M.selectorVersion = 1
M.presets = {}
M.supported = {Paladin=true,Sorcerer=true,Druid=true,Knight=true,Monk=true}
M.spells, M.items = {}, {}
local function spell(words, name, power, cooldown, mana, level, category, pattern, extra)
  local spec={words=words,name=name,power=power,cooldown=cooldown,mana=mana,level=level,
    category=category,pattern=pattern,range=7,lock=2000}
  for key,value in pairs(extra or {}) do spec[key]=value end
  M.spells[words]=spec
  return spec
end
local ordered = {
  spell('exevo vis hur','Energy Wave',160,8000,170,38,5,2),
  spell('exevo gran flam hur','Great Fire Wave',100,4000,120,38,5,11),
  spell('exevo mort ora','Death Echo',75,6000,150,120,6,3,{echo=true,aimed=true}),
  spell('exevo gran vis lux','Great Energy Beam',155,6000,110,29,5,7,{shared='Great Beams',sharedCd=6000}),
  spell('exevo max mort','Great Death Beam',155,6000,140,300,6,12,{shared='Great Beams',sharedCd=6000}),
  spell('exevo gran mas flam',"Hell's Core",230,40000,1100,60,5,4,{shared='Focus',sharedCd=40000,lock=4000,count=6}),
  spell('exevo gran mas vis','Rage of the Skies',175,40000,600,55,5,5,{shared='Focus',sharedCd=40000,lock=4000,count=6}),
  spell('exori max vis','Ultimate Energy Strike',210,30000,100,100,1,7,{shared='Ultimate Strikes',sharedCd=30000}),
  spell('exori max flam','Ultimate Flame Strike',210,30000,100,90,1,7,{shared='Ultimate Strikes',sharedCd=30000}),
  spell('exori gran vis','Strong Energy Strike',125,8000,60,80,1,7,{shared='Special',sharedCd=8000}),
  spell('exori gran flam','Strong Flame Strike',125,8000,60,70,1,7,{shared='Special',sharedCd=8000}),
  -- Count only the selected target until Mythic's extra Lightning jumps are verified.
  spell('exori amp vis','Lightning',110,8000,60,55,1,7,{shared='Special',sharedCd=8000}),
  spell('exori mort','Death Strike',50,1000,20,16,1,3,{lock=1000}),
  spell('exori vis','Energy Strike',50,2000,20,12,1,3),
  spell('exori flam','Flame Strike',50,2000,20,14,1,3),
  spell('exori frigo','Ice Strike',50,2000,20,15,1,3),
  spell('exori tera','Terra Strike',50,2000,20,13,1,3),
  spell('exevo vis lux','Energy Beam',75,4000,40,23,5,6,{optional=true}),
  spell('exevo flam hur','Fire Wave',30,4000,25,18,5,10,{optional=true}),
  spell('utori mort','Curse',40,40000,30,75,1,3,{optional=true}),
  spell('utori flam','Ignite',30,30000,30,26,1,3,{optional=true}),
  spell('utori vis','Electrify',30,30000,30,34,1,3,{optional=true}),
}
local runeSpecs = {
  {id=3161,name='Avalanche',power=50,category=2,pattern=3,count=2},
  {id=3155,name='Sudden Death',power=120,category=3,pattern=7,count=1,singleOnly=true},
  {id=3191,name='Great Fireball',power=50,category=2,pattern=3,count=2,optional=true},
  {id=3202,name='Thunderstorm',power=50,category=2,pattern=3,count=2,optional=true},
  {id=3175,name='Stone Shower',power=50,category=2,pattern=3,count=2,optional=true},
}
for _,spec in ipairs(runeSpecs) do spec.itemId=spec.id;spec.cooldown=2000;spec.lock=2000;M.items[spec.id]=spec end
-- Relative weights compare spells within each vocation, not across vocations.
-- They are neutral-target estimates, not measured Mythic damage formulas.
M.presets.Knight = {
  spell('exori gran','Fierce Berserk',115,6000,340,90,5,1),
  spell('exori min','Front Sweep',80,6000,200,70,5,8),
  spell('exori','Berserk',60,4000,115,35,5,1),
  spell('exori mas','Groundshaker',42,8000,160,33,5,3),
  spell('exori gran ico','Annihilation',300,30000,300,110,1,1,{lock=4000}),
  spell('exori ico','Brutal Strike',65,6000,30,16,1,1),
  spell('exori hur','Whirlwind Throw',50,6000,40,28,1,5),
  spell('exori amp kor',"Executioner's Throw",180,18000,225,300,6,18,{optional=true}),
  spell('exori scu','Shield Slam',52,6000,110,30,5,1,{optional=true,shield=true}),
}
M.presets.Druid = {
  spell('exevo tera hur','Terra Wave',120,4000,170,38,5,2),
  -- Mythic's public listing still says 8s. Its native icon overrides this fallback.
  spell('exevo gran frigo hur','Strong Ice Wave',140,8000,170,40,5,9),
  spell('exevo fur tera','Forked Thorns',97,6000,180,80,6,5),
  spell('exevo fur frigo','Forked Glacier',90,6000,180,90,6,6),
  -- Mythic permits alternating these UEs after the 4s attack exhaust. Their
  -- individual cooldowns remain 40s; do not invent a 40s Focus lock between them.
  -- Any secondary group actually reported by the client is still checked.
  spell('exevo gran mas frigo','Eternal Winter',250,40000,1050,60,5,4,{lock=4000,count=6}),
  spell('exevo gran mas tera','Wrath of Nature',175,40000,700,55,5,5,{lock=4000,count=6}),
  -- Twin Bursts rewards targets ABOVE60% HP. Use the conservative stage1
  -- bonus; the client does not expose a reliable Wheel stage here.
  spell('exevo ulus frigo','Ice Burst',150,22000,230,0,6,4,{optional=true,shared='Bursts Of Nature',sharedCd=22000,burstHp=60,burstBonus=0.20}),
  spell('exevo ulus tera','Terra Burst',150,22000,230,0,6,4,{optional=true,shared='Bursts Of Nature',sharedCd=22000,burstHp=60,burstBonus=0.20}),
  spell('exori max frigo','Ultimate Ice Strike',195,30000,100,100,1,7,{shared='Ultimate Strikes',sharedCd=30000,lock=4000}),
  spell('exori max tera','Ultimate Terra Strike',195,30000,100,90,1,7,{shared='Ultimate Strikes',sharedCd=30000,lock=4000}),
  spell('exori gran frigo','Strong Ice Strike',115,8000,60,80,1,7,{shared='Special',sharedCd=8000}),
  spell('exori gran tera','Strong Terra Strike',115,8000,60,70,1,7,{shared='Special',sharedCd=8000}),
  spell('exori frigo','Ice Strike',50,2000,20,15,1,3),
  spell('exori tera','Terra Strike',50,2000,20,13,1,3),
  spell('exori flam','Flame Strike',50,2000,20,14,1,3),
  spell('exori vis','Energy Strike',50,2000,20,12,1,3),
  spell('exevo frigo hur','Ice Wave',30,4000,25,18,5,10,{optional=true}),
  spell('utori pox','Envenom',30,30000,30,50,1,3,{optional=true}),
}
M.presets.Monk = {
  spell('exori gran mas pug','Greater Flurry of Blows',86,16000,300,90,6,10,{harmony='builder'}),
  spell('exori mas amp pug','Thousand Fist Blows',62,8000,145,120,6,2,{harmony='builder',aimed=true}),
  spell('exori med pug','Chained Penance',70,4000,180,70,6,7,{harmony='builder'}),
  spell('exori mas pug','Flurry of Blows',55,4000,110,35,6,9,{harmony='builder'}),
  spell('exori mas nia','Sweeping Takedown',72,8000,195,60,6,11,{harmony='spender'}),
  spell('exori gran mas nia','Spiritual Outburst',42,24000,425,0,6,8,{harmony='spender',echo=true,optional=true}),
  -- Fallback cooldowns from Canary's spell scripts (change 140); native icons still decide.
  spell('exori gran nia','Devastating Knockout',62,24000,210,125,1,7,{harmony='spender'}),
  spell('exori gran pug','Forceful Uppercut',130,60000,325,110,1,1,{harmony='builder'}),
  spell('exori amp pug','Mystic Repulse',72,20000,150,30,1,7,{harmony='builder'}),
  spell('exori pug','Double Jab',40,4000,30,14,1,1,{harmony='builder'}),
  spell('exori nia','Greater Tiger Clash',44,8000,50,18,1,1,{harmony='spender'}),
  spell('exori infir amp pug','Lesser Mystic Repulse',25,20000,30,6,1,7,{harmony='builder',optional=true}),
  spell('exori infir pug','Swift Jab',10,2000,3,1,1,1,{harmony='builder',optional=true}),
  spell('exori infir nia','Tiger Clash',25,8000,18,1,1,1,{harmony='spender',optional=true}),
  spell('utamo tio','Focus Serenity',0,600000,500,150,4,7,{support=true,optional=true,count=3}),
}
M.presets.Paladin = {
  spell('exevo mas san','Divine Caldera',150,4000,160,50,5,3),
  spell('exori dir san','Divine Barrage',130,4000,175,70,6,16,{aimed=true}),
  spell('exori dir moe','Ethereal Barrage',110,4000,135,60,6,16,{aimed=true}),
  spell('exevo tempo mas san','Divine Grenade',300,26000,160,0,6,16,{aimed=true,grenade=true}),
  spell('utevo grav san','Divine Empowerment',0,32000,500,300,6,17,{support=true}),
  spell('exori gran con','Strong Ethereal Spear',125,8000,55,90,1,7),
  spell('exori con','Ethereal Spear',65,2000,25,23,1,7),
  spell('exori san','Divine Missile',70,2000,20,40,1,4),
}

local function append(vocation, words, name, power, cd, manaCost, lvl, category, pattern, opts)
  opts = opts or {}; opts.optional = true
  local list = vocation == 'Sorcerer' and ordered or M.presets[vocation]
  list[#list+1] = spell(words,name,power,cd,manaCost,lvl,category,pattern,opts)
end
append('Paladin','exana amp res','Divine Dazzle',0,16000,80,250,4,6,{support=true})
append('Paladin','exori infir con','Lesser Ethereal Spear',25,8000,6,1,1,7)
append('Paladin','utori san','Holy Flash',30,40000,30,70,1,3)
append('Knight','exeta amp res','Chivalrous Challenge',0,2000,80,150,4,6,{support=true})
append('Knight','exeta res','Challenge',0,2000,30,20,4,1,{support=true,range=1})
append('Knight','exori infir min','Lesser Front Sweep',35,6000,6,1,5,8)
append('Knight','exori ico scu','Shield Bash',55,4000,30,18,1,1,{shield=true})
-- Balanced Brawl (change 209): Canary balanced_brawl.lua, support group, needs no target.
append('Monk','exori mas res','Balanced Brawl',0,10000,80,175,4,6,{support=true})
append('Monk','utori kor','Inflict Wound',30,30000,30,40,1,1)
append('Knight','utori kor','Inflict Wound',30,30000,30,40,1,1)
append('Sorcerer','exevo infir flam hur','Scorch',10,4000,8,1,5,10)
append('Sorcerer','exori infir vis','Buzz',10,2000,6,1,1,3)
append('Sorcerer','exori min flam',"Apprentice's Strike",20,2000,6,6,1,3)
append('Druid','exevo infir frigo hur','Chill Out',10,4000,8,1,5,10)
append('Druid','exori infir tera','Mud Attack',10,2000,6,1,1,3)
append('Druid','exori min flam',"Apprentice's Strike",20,2000,6,6,1,3)
append('Druid','exori moe ico','Physical Strike',50,2000,20,16,1,3)

function M.find(entry)
  if (entry.itemId or 0)>100 then
    return M.items[entry.itemId] or {itemId=entry.itemId,power=50,cooldown=entry.cooldown,lock=2000}
  end
  local words=C.normalize(entry.spell)
  return M.spells[words] or {words=words,name=words,power=tonumber(entry.rotationPower) or 50,
    cooldown=entry.cooldown,lock=2000,mana=0,level=0,support=entry.category==4 or C.find(words) and C.find(words).support==true}

end
local function describe(entry,spec)
  return '['..spec.name..'] '..(spec.words or tostring(spec.itemId))..' ('..
    entry.count..(entry.orMore and '+' or '')..')'
end
-- Refresh only the exact old generated policy line when rendering existing
-- rows. Personal notes and saved character data are not rewritten.
M.selectionHelp = 'PvE: primero el requisito de monstruos mas alto entre ataques listos y en alcance; despues dano estimado.'
function M.tooltip(entry)
  local value = entry.tooltip
  if type(value) ~= 'string' then return value end
  for _,previous in ipairs({
    'PvE: primero monstruos alcanzados entre spells disponibles; dano estimado para desempatar.',
    'PvE: dano estimado por turno entre ataques listos que cumplen el minimo.'
  })do
    local at = value:find(previous, 1, true)
    if at then return value:sub(1, at-1) .. M.selectionHelp .. value:sub(at+#previous) end
  end
  return value
end
function M.entries(vocation)
  vocation=vocation or "Sorcerer"
  local result={}
  local function add(spec)
    local data=spec.words and C.find(spec.words)
    -- Challenge and the pull spells (209) carry their own catalog placement and hold time.
    if spec.words=='exeta res' or data and data.pull then
      result[#result+1]=C.makeEntry(data,{rotationPreset=M.version})
      return
    end
    local entry={spell=spec.words or '',itemId=spec.itemId or 0,category=spec.category,
      patternCategory=spec.category==6 and 5 or spec.category==5 and 4 or spec.category==2 and 2 or (spec.category==3 or spec.category==4) and 3 or 1,
      pattern=spec.pattern,spellRange=spec.range or 7,count=spec.count or (vocation=="Sorcerer" and (spec.category==5 or spec.category==6) and 2 or 1),
      orMore=true,mana=1,minHp=0,maxHp=100,monsters=true,creatures='*',cooldown=spec.cooldown,
      enabled=not spec.optional,rotationPreset=M.version,
      msPreset=vocation=="Sorcerer" and M.version or nil,
      minimumHarmony=spec.harmony=="spender" and 5 or 0,
      tooltip=spec.name..'\n'..M.selectionHelp..
        (spec.optional and '\nOpcional: activa si lo conoces / tienes Wheel.' or '')}
    entry.description=describe(entry,spec)
    if spec.category==6 then
      local data=C.find(spec.words)
      entry.catalogGeometryVersion=C.version;entry.catalogSpell=data and data.id
      local model=C.models[spec.pattern]
      if model then entry.chainTargets=model.maxTargets;entry.chainJump=model.jump;entry.spellRange=model.range or 7 end
    end
    result[#result+1]=entry
  end
  for _,spec in ipairs(vocation=="Sorcerer" and ordered or M.presets[vocation] or {}) do add(spec) end
  if vocation=="Sorcerer" or vocation=="Druid" then for _,spec in ipairs(runeSpecs) do add(spec) end end
  return result
end
-- Level progression (change 106). A spell on the left yields when a spell on the
-- right can actually be cast in the current fight. Spells of different roles (waves, UEs, strong/ultimate strikes, beams,
-- runes) never retire each other, so a high level keeps the mid/high rotation, not only the
-- newest spell. Levels: opentibiabr/canary data/scripts/spells/attack (checked 2026-11-14).
local mageBasic={'exori frigo','exori tera','exori flam','exori vis','exori mort','exori moe ico'}
local function with(list,...)
  local result={}
  for _,words in ipairs(list) do result[#result+1]=words end
  for _,words in ipairs({...}) do result[#result+1]=words end
  return result
end
M.progression={
  Druid={
    ['exori infir tera']=with(mageBasic,'exori min flam'),
    ['exori min flam']=with(mageBasic),
    ['exevo infir frigo hur']={'exevo frigo hur','exevo tera hur','exevo gran frigo hur'},
    ['exevo frigo hur']={'exevo tera hur','exevo gran frigo hur'},
  },
  Sorcerer={
    ['exori infir vis']=with(mageBasic,'exori min flam'),
    ['exori min flam']=with(mageBasic),
    ['exevo infir flam hur']={'exevo flam hur','exevo gran flam hur','exevo vis hur'},
    ['exevo flam hur']={'exevo gran flam hur','exevo vis hur'},
    ['exevo vis lux']={'exevo gran vis lux'},
  },
  Paladin={
    ['exori infir con']={'exori con','exori san'},
    ['exori con']={'exori gran con'},
  },
  Knight={
    ['exori infir min']={'exori','exori min'},
  },
  Monk={
    ['exori infir pug']={'exori pug'},
    ['exori infir nia']={'exori nia'},
    ['exori infir amp pug']={'exori amp pug'},
  },
}
-- Basic elemental strikes give way to the strong (exori gran) and ultimate (exori max) strikes.
-- Strong and ultimate keep running together: different cooldowns (8 s and 30 s).
for _,words in ipairs(mageBasic) do
  M.progression.Druid[words]={'exori gran frigo','exori gran tera','exori max frigo','exori max tera'}
  M.progression.Sorcerer[words]={'exori gran vis','exori gran flam','exori max vis','exori max flam'}
end
-- One basic strike per mage: Druid ice (it climbs to exori gran/max frigo, the druid's own
-- strike line); Sorcerer energy (climbs to exori gran/max vis; fewer monsters resist energy than
-- death, which most undead resist).
M.mageStrike={Druid='exori frigo',Sorcerer='exori vis'}

-- "Rotacion por nivel" preset: which checkboxes of the vocation list to change. Only the
-- core rotation (the base list's default ON spells) and the progression spells are touched;
-- thresholds of existing rows, custom spells, optional extras and items stay as they are.
-- Returns the new list (copies) and the changes {on={names},off={names},added={names}}.
function M.levelPreset(vocation,current)
  local wanted,order,base={},{},M.entries(vocation)
  local function key(entry) return (entry.itemId or 0)>100 and 'item:'..entry.itemId or C.normalize(entry.spell) end
  for _,entry in ipairs(base) do
    local words=key(entry)
    local rules=M.progression[vocation] or {}
    if (entry.itemId or 0)>100 then words=nil end -- runes and items keep the user's choice
    local value
    if entry.enabled then value=true end
    if rules[words] then value=true end
    if M.mageStrike[vocation] then
      for _,basic in ipairs(mageBasic) do
        if words==basic then value=words==M.mageStrike[vocation] end
      end
    end
    if words and value~=nil then wanted[words]=value;order[#order+1]=entry end
  end
  local result,present,changes={}, {}, {on={},off={},added={}}
  for _,entry in ipairs(current or {}) do
    local copied=C.copy(entry)
    local words=key(copied)
    present[words]=true
    if wanted[words]~=nil and (copied.enabled==true)~=wanted[words] then
      copied.enabled=wanted[words]
      local list=wanted[words] and changes.on or changes.off
      list[#list+1]=copied.spell~='' and copied.spell or words
    end
    result[#result+1]=copied
  end
  for _,entry in ipairs(order) do
    local words=key(entry)
    if not present[words] then
      entry.enabled=wanted[words]
      result[#result+1]=entry;present[words]=true
      if wanted[words] then changes.added[#changes.added+1]=entry.spell~='' and entry.spell or words end
    end
  end
  return result,changes
end

-- Lists and attack settings follow the vocation selected in the existing
-- profile. Profile name and the main on/off switch still belong to the profile.
local settingKeys={'Cooldown','ClientCooldowns','RotationMode','Rotate','ignoreMana',
  'Visible','OldSchool','pvpMode','PvpSafe','Kills','KillsAmount','BlackListSafe','AntiRsRange','Training',
  'LevelProgression','ElementalStance'}
local msDefaults={Cooldown=true,ClientCooldowns=true,RotationMode='automatic',Rotate=true,
  ignoreMana=true,Visible=false,OldSchool=false,pvpMode=false,PvpSafe=true,Kills=false,
  KillsAmount=1,BlackListSafe=false,AntiRsRange=5,Training=true,LevelProgression=false}
local function captureSettings(profile)
  local settings={}
  for _,key in ipairs(settingKeys) do settings[key]=profile[key] end
  return settings
end
local function applySettings(profile,settings)
  for _,key in ipairs(settingKeys) do profile[key]=settings[key] end
end
function M.saveVocationSettings(profile)
  if not profile.attackSettingsByVocation then return end
  profile.attackSettingsByVocation[profile.selectedVocation]=captureSettings(profile)
end
function M.selectVocation(profile,vocation)
  M.saveVocationSettings(profile)
  C.bindVocation(profile,vocation)
  if profile.attackSettingsByVocation then
    local settings=profile.attackSettingsByVocation[vocation]
    if not settings then
      settings=C.copy(profile.defaultVocationAttackSettings or captureSettings(profile))
      profile.attackSettingsByVocation[vocation]=settings
    end
    applySettings(profile,settings)
  end
end
local function installMSPreset(config)
  local profile=config.AttackBot and config.AttackBot[1]
  if not profile or profile.msVocationRotationVersion==M.selectorVersion then return false end
  C.bindVocation(profile)
  local source
  for _,candidate in ipairs(config.AttackBot) do
    if candidate.msRotationVersion then source=candidate;break end
  end
  local sourceEntries=source and source.attacksByVocation and source.attacksByVocation.Sorcerer or
    source and source.selectedVocation=='Sorcerer' and source.attackTable or M.entries()
  local previous=profile.attacksByVocation.Sorcerer or {}
  local keepExisting=false
  for _,entry in ipairs(previous) do if entry.enabled or entry.msPreset then keepExisting=true;break end end
  local function entryKey(entry)
    return (entry.itemId or 0)>100 and 'item:'..entry.itemId or 'spell:'..C.normalize(entry.spell)
  end
  local oldByKey,present,entries={},{},{}
  for _,entry in ipairs(previous) do oldByKey[entryKey(entry)]=entry end
  for _,entry in ipairs(sourceEntries) do
    local key=entryKey(entry)
    local copied=C.copy(keepExisting and oldByKey[key] or entry)
    local spec=M.find(copied)
    if spec and copied.description=='[MS] '..spec.name then copied.description=describe(copied,spec) end
    entries[#entries+1]=copied;present[key]=true
  end
  for _,entry in ipairs(previous) do
    if not present[entryKey(entry)] then entries[#entries+1]=C.copy(entry) end
  end
  profile.attacksByVocation.Sorcerer=entries
  local original=captureSettings(profile)
  profile.defaultVocationAttackSettings=profile.defaultVocationAttackSettings or C.copy(original)
  profile.attackSettingsByVocation=profile.attackSettingsByVocation or {}
  for vocation in pairs(profile.attacksByVocation) do
    if vocation~='Sorcerer' and not profile.attackSettingsByVocation[vocation] then
      profile.attackSettingsByVocation[vocation]=C.copy(original)
    end
  end
  if not profile.attackSettingsByVocation.Paladin then profile.attackSettingsByVocation.Paladin=C.copy(original) end
  if not profile.attackSettingsByVocation.Sorcerer then
    profile.attackSettingsByVocation.Sorcerer=captureSettings(source or msDefaults)
  end
  profile.msVocationRotationVersion=M.selectorVersion
  C.bindVocation(profile)
  if profile.selectedVocation=='Sorcerer' then applySettings(profile,profile.attackSettingsByVocation.Sorcerer) end
  return true,1
end

-- Import only the three newly requested vocation shelves. Existing RP/MS rows,
-- thresholds, disabled choices and profile 2-5 content remain user-owned.
function M.installPreset(config)
  local changed=installMSPreset(config)
  local profile=config.AttackBot and config.AttackBot[1]
  if not profile then return changed end
  if profile.vocationRotationsVersion~=M.version then
    C.bindVocation(profile)
    M.saveVocationSettings(profile)
    for _,vocation in ipairs({'Knight','Druid','Monk'}) do
      local previous=profile.attacksByVocation[vocation] or {}
      local keep=false
      for _,entry in ipairs(previous) do if entry.enabled or entry.rotationPreset then keep=true;break end end
      local result,present={},{}
      if keep then
        for _,entry in ipairs(previous) do
          result[#result+1]=entry
          present[(entry.itemId or 0)>100 and 'item:'..entry.itemId or C.normalize(entry.spell)]=true
        end
      end
      for _,entry in ipairs(M.entries(vocation)) do
        local key=entry.itemId>100 and 'item:'..entry.itemId or C.normalize(entry.spell)
        if not present[key] then result[#result+1]=entry;present[key]=true end
      end
      if not keep then
        for _,entry in ipairs(previous) do
          local key=(entry.itemId or 0)>100 and 'item:'..entry.itemId or C.normalize(entry.spell)
          if not present[key] then result[#result+1]=entry;present[key]=true end
        end
      end
      profile.attacksByVocation[vocation]=result
      if not keep then profile.attackSettingsByVocation[vocation]=C.copy(msDefaults) end
    end
    profile.vocationRotationsVersion=M.version
    C.bindVocation(profile)
    local settings=profile.attackSettingsByVocation[profile.selectedVocation]
    if settings then applySettings(profile,settings) end
    changed=true
  end
  -- Run inside the client so a live configuration file is never overwritten.
  -- Timing refinement leaves edited thresholds, checkboxes and spell lists alone.
  if profile.rotationTimingVersion~=M.timingVersion then
    C.bindVocation(profile)
    profile.attackSettingsByVocation=profile.attackSettingsByVocation or {}
    M.saveVocationSettings(profile)
    for vocation in pairs(M.supported) do
      local settings=profile.attackSettingsByVocation[vocation] or C.copy(msDefaults)
      settings.Cooldown=true;settings.ClientCooldowns=true
      profile.attackSettingsByVocation[vocation]=settings
    end
    local settings=profile.attackSettingsByVocation[profile.selectedVocation]
    if settings then applySettings(profile,settings) end
    profile.rotationTimingVersion=M.timingVersion
    changed=true
  end
  for _,candidate in ipairs(config.AttackBot or {}) do
    if candidate.MSAdaptive~=nil then candidate.MSAdaptive=nil;changed=true end
    if candidate.defaultVocationAttackSettings and candidate.defaultVocationAttackSettings.MSAdaptive~=nil then
      candidate.defaultVocationAttackSettings.MSAdaptive=nil;changed=true
    end
    for _,settings in pairs(candidate.attackSettingsByVocation or {}) do
      if settings.MSAdaptive~=nil then settings.MSAdaptive=nil;changed=true end
    end
  end
  -- Add newly documented choices once, disabled, to each existing vocation shelf.
  -- Do not resurrect rows deliberately removed after this catalog revision.
  for _, owner in ipairs(config.AttackBot or {}) do
    if owner.attackCatalogVersion ~= 20261014 then
      C.bindVocation(owner)
      for vocation, entries in pairs(owner.attacksByVocation or {}) do
        if M.supported[vocation] then
          local present = {}
          for _, entry in ipairs(entries) do present[C.normalize(entry.spell)] = true end
          for _, entry in ipairs(M.entries(vocation)) do
            if not present[C.normalize(entry.spell)] and entry.itemId == 0 then
              entry.enabled = false; entries[#entries+1] = entry
            end
          end
        end
        for _, entry in ipairs(entries) do C.migrateEntry(entry) end
      end
      C.bindVocation(owner)
      owner.attackCatalogVersion = 20261014; changed = true
    end
  end
  return changed
end

-- Change 278: 8.60 servers (no cooldown packets) have no spell cooldowns or shared groups, only
-- the 2 s attack exhaust. The modern data (Rage of the Skies: 40 s shared with Hell's Core and a
-- 4 s lock) kept "exevo gran mas vis" waiting 40 s although the user's own cooldown said 2 s.
local classicExhaust
function M.classicExhaust()
  if classicExhaust==nil then
    local compat=HelperClientCompat
    if not compat or type(compat.hasCooldownPackets)~='function' then return false end
    local ok,packets=pcall(compat.hasCooldownPackets)
    if not ok then return false end
    classicExhaust=packets==false
  end
  return classicExhaust
end
M.CLASSIC_LOCK=2000
function M.newRuntime() return {attempts={},confirmed={},blocked={},shared={},spellReadyAt={},itemReadyAt=0,sendReadyAt=0,groupReadyAt=0,harmony=0,harmonyAt=0,challenged={}} end
function M.confirm(runtime,words,time,vocation,usedHarmony)
  words=C.normalize(words)
  runtime.confirmed[words]=time;runtime.attempts[words]=nil;runtime.blocked[words]=nil
  local spec=M.spells[words]
  if spec then runtime.spellReadyAt[words]=time+spec.cooldown end
  -- Sorcerer stance (change 244): a confirmed spell of the stance element leaves the charge for
  -- the next spell; any other attack spell uses it up.
  if spec and not spec.support and runtime.stance and vocation=='Sorcerer' then
    runtime.stanceCharge=M.element({spell=words})==runtime.stance and 1 or 0
  end
  if words=='exeta res' then
    local pending=runtime.challengePending
    runtime.challengePending=nil
    if pending and time-pending.at<=spec.cooldown then
      local expiry=time+C.find(words).refresh
      for _,id in ipairs(pending.ids) do runtime.challenged[id]=expiry end
    end
  end
  local classic=M.classicExhaust()
  if spec and spec.shared and not classic then runtime.shared[spec.shared]=time+spec.sharedCd end
  if spec and (not vocation or M.supported[vocation]) then
    if not spec.support then runtime.groupReadyAt=time+(classic and M.CLASSIC_LOCK or spec.lock) end
    if time-runtime.harmonyAt>15000 then runtime.harmony=0 end
    if spec.harmony=='builder' then
      runtime.harmony=math.min(5,runtime.harmony+1);runtime.harmonyAt=time
    elseif spec.harmony=='spender' then
      local reduction=2000*(usedHarmony or runtime.harmony)
      for builder,data in pairs(M.spells) do
        if data.harmony=='builder' and runtime.spellReadyAt[builder] then
          runtime.spellReadyAt[builder]=runtime.spellReadyAt[builder]-reduction
        end
      end
      runtime.harmony=0;runtime.harmonyAt=time
    elseif words=='utamo tio' then
      runtime.harmony=5;runtime.harmonyAt=time
      for spender,data in pairs(M.spells) do
        if data.harmony=='spender' then runtime.spellReadyAt[spender]=time end
      end
    end
  end
end
function M.attempt(runtime,words,time)
  runtime.attempts[C.normalize(words)]=time
  runtime.sendReadyAt=time+200
end
function M.challengeDue(runtime,ids,time)
  local pending=runtime.challengePending
  if pending and time-pending.at<M.spells['exeta res'].cooldown then return false end
  for id,expiry in pairs(runtime.challenged) do
    if expiry<=time then runtime.challenged[id]=nil end
  end
  for _,id in ipairs(ids) do
    if not runtime.challenged[id] then return true end
  end
  return false
end

-- Adjacent monsters that still need a Challenge. wants(id,challengedAt) decides; challengedAt is
-- nil when the monster was not challenged or its challenge already expired.
function M.challengeSelect(runtime,ids,time,wants)
  local pending=runtime.challengePending
  if pending and time-pending.at<M.spells['exeta res'].cooldown then return {} end
  local refresh=C.find('exeta res').refresh
  for id,expiry in pairs(runtime.challenged) do
    if expiry<=time then runtime.challenged[id]=nil end
  end
  local result={}
  for _,id in ipairs(ids) do
    local expiry=runtime.challenged[id]
    if wants(id,expiry and expiry-refresh or nil) then result[#result+1]=id end
  end
  return result
end

function M.attemptChallenge(runtime,ids,time)
  M.attempt(runtime,'exeta res',time)
  runtime.challengePending={at=time,ids=ids}
end
function M.wait(runtime,entry,time,nativeSecondary,nativeKnown)
  local spec=M.find(entry)
  if not spec then return math.huge end
  local readyAt=runtime.sendReadyAt
  if not nativeKnown and not spec.support then readyAt=math.max(readyAt,runtime.groupReadyAt) end
  if spec.itemId then return math.max(0,readyAt-time,runtime.itemReadyAt-time) end
  local words=spec.words
  if runtime.attempts[words] then
    -- A send without confirmation is not a cooldown. Retry this formula after
    -- one second; native icons and confirmed spell/group timers still decide
    -- availability. A transient rejection must not silence it for 30 seconds.
    if time-runtime.attempts[words]<1000 then readyAt=math.max(readyAt,runtime.attempts[words]+1000)
    else runtime.attempts[words]=nil end
  end
  readyAt=math.max(readyAt,runtime.blocked[words] or 0)
  if not nativeKnown and runtime.confirmed[words] then
    local adjusted=runtime.spellReadyAt[words] or runtime.confirmed[words]+spec.cooldown
    -- Preserve a user's fallback timer while applying confirmed Monk resets.
    readyAt=math.max(readyAt,adjusted+(entry.cooldown or spec.cooldown)-spec.cooldown)
  end
  -- Known native spell/group icons supersede inferred shared fallback groups.
  if not nativeKnown and not nativeSecondary and spec.shared and not M.classicExhaust() then
    readyAt=math.max(readyAt,runtime.shared[spec.shared] or 0)
  end
  return math.max(0,readyAt-time)
end
function M.ready(runtime,entry,time,nativeSecondary,nativeKnown)
  return M.wait(runtime,entry,time,nativeSecondary,nativeKnown)==0
end

-- Rank attacks ready NOW; no future cooldown reserves an attack slot.
-- Prefer the highest configured monster requirement among eligible attacks.
-- Geometry, mana and real availability are checked before this preference;
-- unavailable higher requirements never reserve a future attack slot.
function M.countPriority(entry)
  return tonumber(entry and entry.count) or 1
end
-- Change 140: with full Harmony (5) a spender that can be cast goes first, whatever
-- monster count the other spells ask for: a builder would add nothing to a full bar,
-- and a spender's damage grows with each point (Canary: base x 2^(Harmony-1)).
function M.harmonyFirst(candidate,context)
  return context~=nil and context.harmony~=nil and context.harmony>=5 and
    candidate.spec~=nil and candidate.spec.harmony=='spender' or false
end
local function candidateReady(candidate,context)
  return (not candidate.timing or candidate.timing.ready) and
    (candidate.spec.harmony~='spender' or context.harmony~=nil and
      context.harmony>=(candidate.entry.minimumHarmony or 5))
end
function M.plan(candidates,context)
  local ready = {}
  for _, candidate in ipairs(candidates) do
    if candidateReady(candidate,context) then
      ready[#ready+1] = candidate
    end
  end
  table.sort(ready,function(a,b)
    local ah,bh=M.harmonyFirst(a,context),M.harmonyFirst(b,context)
    if ah~=bh then return ah end
    -- Dinamico (change 245): the configured minimum is only a floor, damage decides.
    local ac,bc=M.countPriority(a.entry),M.countPriority(b.entry)
    if ac~=bc and not context.dynamicDps then return ac>bc end
    if context.damageFirst and a.score ~= b.score then return a.score > b.score end
    if a.amount ~= b.amount then return a.amount > b.amount end
    if a.score ~= b.score then return a.score > b.score end
    return (a.rankOrder or a.order or 0) < (b.rankOrder or b.order or 0)
  end)
  return ready
end

local function preferHigherTiers(candidates,context)
  local rules=context.progression
  local ready,filtered={},{}
  for _,candidate in ipairs(candidates) do
    if candidate.spec.words and candidateReady(candidate,context) then ready[candidate.spec.words]=true end
  end
  for _,candidate in ipairs(candidates) do
    local replaced=false
    for _,better in ipairs(rules[candidate.spec.words] or {}) do
      if ready[better] then replaced=true;break end
    end
    if not replaced then filtered[#filtered+1]=candidate end
  end
  return filtered
end

-- Prefer native Harmony. Older Mythic clients do not expose getHarmony:
-- keep a conservative lower bound from confirmed OWN builders/spenders, never
-- from attempts. Forget it after a 15s gap, death/PZ, or a fresh bot load.
-- Sorcerer elemental stance (change 244): casting a spell of the stance element converts the
-- NEXT spell of another element into that element. Element by the spell's words; runes by id
-- (Sudden Death, Great Fireball, Thunderstorm). nil for every other attack and for uteta itself.
local stanceRunes={[3155]='mort',[3191]='flam',[3202]='vis'}
function M.element(entry)
  if type(entry)~='table' then return nil end
  local item=tonumber(entry.itemId)
  if item and item>0 then return stanceRunes[item] end
  local words=' '..C.normalize(entry.spell or '')..' '
  if words:find(' uteta ',1,true) then return nil end
  if words:find(' flam ',1,true) then return 'flam' end
  if words:find(' vis ',1,true) then return 'vis' end
  if words:find(' mort ',1,true) then return 'mort' end
  return nil
end
function M.readHarmony(runtime,time,native)
  if native~=nil then
    runtime.harmony=math.max(0,math.min(5,math.floor(native)));runtime.harmonyAt=time
    return runtime.harmony
  end
  if time-runtime.harmonyAt>15000 then runtime.harmony=0 end
  return runtime.harmony
end

-- Compile the existing AttackBot masks once. Directional candidates are
-- evaluated before turning, so an unaligned beam never causes walking or a stall.
local shapeCache={}
local function shape(entry,patterns,direction)
  if entry.category==5 and entry.pattern==8 then
    local cells={}
    for dx=-1,1 do
      local x,y=dx,-1
      if direction==1 then x,y=-y,x elseif direction==2 then x,y=-x,-y elseif direction==3 then x,y=y,-x end
      cells[#cells+1]={x=x,y=y}
    end
    return cells,true
  end
  if entry.category==6 then
    local model=C.models[entry.pattern]
    if not model or not model.offsets then return nil end
    local cells={}
    for _,offset in ipairs(model.offsets) do
      local x,y=offset.x,offset.y
      if model.directional then
        if direction==1 then x,y=-y,x elseif direction==2 then x,y=-x,-y elseif direction==3 then x,y=y,-x end
      end
      cells[#cells+1]={x=x,y=y,weight=offset.weight}
    end
    return cells,model.directional
  end
  local key=tostring(entry.patternCategory)..':'..tostring(entry.pattern)..':'..direction
  if shapeCache[key] then return shapeCache[key].cells,shapeCache[key].directional end
  local pattern=patterns[entry.patternCategory] and patterns[entry.patternCategory][entry.pattern]
  if not pattern then return nil end
  local rows={}
  for line in pattern[1]:gmatch('[^\n]+') do
    line=line:gsub('%s','');if #line>0 then rows[#rows+1]=line end
  end
  local cells,dir={},false
  local letter=({'N','E','S','W'})[direction+1]
  local cy=math.floor(#rows/2)+1
  for y,row in ipairs(rows) do
    local cx=math.floor(#row/2)+1
    for x=1,#row do
      local value=row:sub(x,x)
      if value=='N' or value=='E' or value=='S' or value=='W' then dir=true end
      if value=='1' or value==letter then cells[#cells+1]={x=x-cx,y=y-cy} end
    end
  end
  shapeCache[key]={cells=cells,directional=dir}
  return cells,dir
end
local function matches(entry,actor)
  if not actor.monster or actor.summon or actor.shootable==false or not actor.pos or (actor.hp or 0)<=0 then return false end
  if actor.hp<entry.minHp or actor.hp>entry.maxHp then return false end
  if type(entry.monsters)=='table' and #entry.monsters>0 then
    for _,name in ipairs(entry.monsters) do if C.normalize(name)==C.normalize(actor.name) then return true end end
    return false
  end
  return true
end
local function inside(position,anchor,cells,margin)
  if position.z~=anchor.z then return false end
  for _,cell in ipairs(cells) do
    if math.max(math.abs(position.x-anchor.x-cell.x),math.abs(position.y-anchor.y-cell.y))<=margin then return cell end
  end
  return false
end
local function countAt(entry,anchor,cells,actors,safe,canHit)
  local count,echo,weighted=0,0,0
  local spec=M.find(entry)
  for _,actor in ipairs(actors) do
    if actor.pos then
      if safe and actor.unsafePlayer and inside(actor.pos,anchor,cells,2) then return 0,0,true end
      local hit=matches(entry,actor) and inside(actor.pos,anchor,cells,0)
      if hit and (not canHit or canHit(anchor,actor.pos)) then
        local bonus=spec.burstBonus and actor.hp>(spec.burstHp or 60)and spec.burstBonus or 0
        count=count+1;echo=echo+(actor.walking and 0.2 or 0.5);weighted=weighted+(hit.weight or 1)*(1+bonus)
      end
    end
  end
  return count,echo,false,weighted
end
M.shape = shape
function M.isDirectionalSafe(entry,caster,actors,patterns,direction,safe)
  local cells,directional=shape(entry,patterns,direction)
  if not cells or not directional then return false end
  local _,_,unsafe=countAt(entry,caster,cells,actors,safe)
  return not unsafe
end
function M.isDirectional(entry,patterns)
  if entry.category~=5 and entry.category~=6 then return false end
  local _,directional=shape(entry,patterns,0)
  return directional==true
end
function M.isSingleTarget(entry)
  return entry~=nil and (entry.category==1 or entry.category==3)
end
function M.rank(entries,caster,targetActor,actors,patterns,context)
  local candidates={}
  local total,screenMonsters=0,0
  for _,actor in ipairs(actors) do
    if actor.monster and not actor.summon and actor.pos and actor.pos.z==caster.z and (actor.hp or 100)>0 then
      -- Individual attacks hit one target, but their count condition describes
      -- the visible scene. Do not hide extra monsters behind HP/name/LOS filters.
      screenMonsters=screenMonsters+1
      if C.distance(caster,actor.pos)<=7 then total=total+1 end
    end
  end
  for order,entry in ipairs(entries) do
    local spec=M.find(entry)
    local harmonyAllowed=spec and (spec.harmony~="spender" or context.harmony~=nil and context.harmony>=(entry.minimumHarmony or 5))
    -- Sorcerer stance (change 244): without the charge, only spells of the stance element.
    if harmonyAllowed and context.stanceGate and M.element(entry)~=context.stance then harmonyAllowed=false end
    local timing=entry.enabled and harmonyAllowed and not spec.support and context.timing and context.timing(entry,spec)
    if entry.enabled and spec and not spec.support and harmonyAllowed and (context.timing and timing or not context.timing and context.ready(entry,spec)) and not (spec.singleOnly and total>2) then
      local function offer(amount,echo,unsafe,direction,aim,weighted)
        local conditionAmount=M.isSingleTarget(entry) and screenMonsters or amount
        local enough=entry.orMore and conditionAmount>=entry.count or not entry.orMore and conditionAmount==entry.count
        -- Sorcerer stance (246, 248): to load the stance, a short-cooldown single-target strike of
        -- its element may go whatever its configured count (never a 10 s+ spell). Waves and beams
        -- keep their minimum: loading with them wasted an Energy Wave on one monster or none.
        if not enough and amount>=1 and context.stancePrime and context.stance and M.isSingleTarget(entry) and
          M.element(entry)==context.stance and (tonumber(timing and timing.cooldown or spec.cooldown) or 0)<10000 then enough=true end
        if amount==0 or not enough or unsafe then return end
        -- Dinamico (change 245): a long-cooldown area spell waits for most of the pack around.
        if context.reserve and not M.isSingleTarget(entry) then
          local need=context.reserve(entry,spec,timing)
          if need and amount<need then return end
        end
        local lock=timing and timing.lock or context.lock and context.lock(entry,spec) or spec.lock
        local power=tonumber(entry.rotationPower or entry.msPower) or spec.power
        local repeatDamage=spec.echo and (spec.harmony~='spender' or (context.harmony or 0)>=5) and echo or 0
        local damage=power*((weighted or amount)+repeatDamage)
        local value=damage*2000/math.max(1000,lock or 2000)
        if spec.harmony=='spender' then
          -- Maximum Harmony is reserved for the strongest available spender.
          value=value*(1+(context.harmony or 0)*(context.harmonyBonus or 0.07+(context.level or 0)*0.00005))
          -- At the cap, spending also releases the builders and makes room for the next point.
          if context.monkRotation and context.harmony>=5 then value=value+35 end
        elseif spec.harmony=='builder' and context.harmony and context.harmony<5 then
          value=value+35 -- value of one generated point, regardless of hits
        end
        candidates[#candidates+1]={entry=entry,spec=spec,score=value,damage=damage,baseDamage=power*amount,timing=timing,amount=amount,order=order,direction=direction,aim=aim}
      end
      local model=entry.category==6 and C.models[entry.pattern]
      if spec.grenade and context.grenade then
        local best=context.grenade(entry)
        if best then offer(best.amount,0,false,nil,best.pos) end
      elseif model and model.chain then
        local chainActors={}
        for _,actor in ipairs(actors) do if actor.shootable~=false or actor.unsafePlayer then chainActors[#chainActors+1]=actor end end
        local amount,unsafe,hit=C.evaluate(entry,caster,targetActor,chainActors,context.direction,context.safe)
        local echo=0
        for _,actor in ipairs(hit or {}) do if matches(entry,actor) then echo=echo+(actor.walking and 0.2 or 0.375) end end
        offer(amount,echo,unsafe)
      elseif entry.category==1 or entry.category==3 then
        local range=math.min(entry.pattern or spec.range,timing and timing.range or math.huge)
        if targetActor and matches(entry,targetActor) and C.distance(caster,targetActor.pos)<=range then offer(1,0,false) end
      elseif entry.category==2 or spec.aimed then
        local cells=shape(entry,patterns,0) or {}
        local centers={}
        for _,actor in ipairs(actors) do
          if matches(entry,actor) and actor.pos.z==caster.z then
            for _,offset in ipairs(cells) do
              local x,y=actor.pos.x-offset.x,actor.pos.y-offset.y
              if x>=0 and x<=65535 and y>=0 and y<=65535 and math.max(math.abs(x-caster.x),math.abs(y-caster.y))<=math.min(7,entry.spellRange or 7) then centers[x..':'..y]={x=x,y=y,z=caster.z} end
            end
          end
        end
        local best
        for _,center in pairs(centers) do
          local amount,echo,unsafe=countAt(entry,center,cells,actors,context.safe)
          local enough=entry.orMore and amount>=entry.count or not entry.orMore and amount==entry.count
          local value=amount+(spec.echo and echo or 0)
          if enough and not unsafe and (not best or value>best.value or value==best.value and C.distance(caster,center)<C.distance(caster,best.pos)) and context.canAim(center) then
            best={pos=center,amount=amount,echo=echo,value=value}
          end
        end
        if best then offer(best.amount,best.echo,false,nil,best.pos) end
      else
        for direction=0,3 do
          local cells,directional=shape(entry,patterns,direction)
          if cells and (context.rotate or not directional or direction==context.direction) then
            local amount,echo,unsafe,weighted=countAt(entry,caster,cells,actors,context.safe,context.canHit)
            offer(amount,echo,unsafe,directional and direction or nil,nil,weighted)
          end
          if not directional then break end
        end
      end
    end
  end
  if context.progression then candidates=preferHigherTiers(candidates,context) end
  table.sort(candidates,function(a,b)
    local ah,bh=M.harmonyFirst(a,context),M.harmonyFirst(b,context)
    if ah~=bh then return ah end
    -- Dinamico (change 245): the configured minimum is only a floor, damage decides.
    local ac,bc=M.countPriority(a.entry),M.countPriority(b.entry)
    if ac~=bc and not context.dynamicDps then return ac>bc end
    if context.priorityOrder and a.order~=b.order then return a.order<b.order end
    if context.damageFirst and a.score~=b.score then return a.score>b.score end
    if a.amount~=b.amount then return a.amount>b.amount end
    if a.score~=b.score then return a.score>b.score end
    local aFacing,bFacing=a.direction==context.direction,b.direction==context.direction
    if aFacing~=bFacing then return aFacing end
    if a.order~=b.order then return a.order<b.order end
    return (a.direction or -1)<(b.direction or -1)
  end)
  for i,candidate in ipairs(candidates) do candidate.rankOrder=i end
  if context.collectCandidates then return candidates end
  if context.priorityOrder then
    -- Monster requirement chooses the tier; list order breaks ties within it.
    -- Area ranking still chooses the best aim for the chosen spell.
    -- Never wait for a preferred spell while a lower entry is ready. Do not
    -- invoke the damage planner, which deliberately reorders automatic casts.
    local available={}
    for _,candidate in ipairs(candidates) do
      if candidateReady(candidate,context) then
        available[#available+1]=candidate
      end
    end
    return available
  end
  return context.timing and M.plan(candidates,context) or candidates
end
