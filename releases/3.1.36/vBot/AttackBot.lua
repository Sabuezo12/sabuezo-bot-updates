-- Only AttackBot's item calls cooperate; speech and the client's global APIs stay native.
local attackNativeUseWith=useWith
local function useWith(item,thing,...)
  if PushMax and type(PushMax.performItem)=='function'then
    return PushMax.performItem('AttackBot',item,false,attackNativeUseWith,item,thing,...)
  end
  if type(attackNativeUseWith)=='function'then return attackNativeUseWith(item,thing,...)end
  return false
end
-- setDefaultTab(storage.extras.joinBot and "Cave" or "Target")
setDefaultTab("Target")
-- UI.Separator()
--locales
local panelName = "AttackBot"
local currentSettings
local showSettings = false
local showItem = false
local category = 1
local patternCategory = 1
local pattern = 1
local mainWindow
local catalog = AttackSpellCatalog
local catalogEditFields
local catalogAttempts, catalogSecondary = {}, {}
local grenadeHistory, grenadeScene = {}, nil
local empowermentReadyAt, attackGroupReadyAt = 0, 0

-- label library

local categories = {
  "Targeted Spell (exori hur, exori flam, etc)",
  "Area Rune (avalanche, great fireball, etc)",
  "Targeted Rune (sudden death, icycle, etc)",
  "Empowerment (utito tempo, etc)",
  "Absolute Spell (exori, hells core, etc)",
  "Modern Spell (target area, chain, monk)",
}

local function categoryPattern(value)
  return value == 4 and 3 or value == 5 and 4 or value == 6 and 5 or value
end

local patterns = {
  -- targeted spells
  {
    "1 Sqm Range (exori ico)",
    "2 Sqm Range",
    "3 Sqm Range (strike spells)",
    "4 Sqm Range (exori san)",
    "5 Sqm Range (exori hur)",
    "6 Sqm Range",
    "7 Sqm Range (exori con)",
    "8 Sqm Range",
    "9 Sqm Range",
    "10 Sqm Range"
  },
  -- area runes
  {
    "Cross (explosion)",
    "Bomb (fire bomb)",
    "Ball (gfb, avalanche)"
  },
  -- empowerment/targeted rune
  {
    "1 Sqm Range",
    "2 Sqm Range",
    "3 Sqm Range",
    "4 Sqm Range",
    "5 Sqm Range",
    "6 Sqm Range",
    "7 Sqm Range",
    "8 Sqm Range",
    "9 Sqm Range",
    "10 Sqm Range",
  },
  -- absolute
  {
    "Adjacent (exori, exori gran)",
    "3x3 Wave (vis hur, tera hur)", 
    "Small Area (mas san, exori mas)",
    "Medium Area (mas flam, mas frigo)",
    "Large Area (mas vis, mas tera)",
    "Short Beam (vis lux)", 
    "Large Beam (gran vis lux)", 
    "Sweep (exori min)", -- 8
    "Small Wave (gran frigo hur)",
    "Big Wave (flam hur, frigo hur)",
    "Huge Wave (gran flam hur)",
    "Small Wave + Rueda (gran frigo hur)", -- 12: area ampliada por la Rueda (estimada)
  }
}

patterns[5] = catalog.patternNames

  -- spellPatterns[category][pattern][1 - normal, 2 - safe]
local spellPatterns = {
  {}, -- blank, wont be used
  -- Area Runes,
  { 
    {     -- cross
     [[ 
      010
      111
      010
     ]],
     -- cross SAFE
     [[
       01110
       01110
       11111
       11111
       11111
       01110
       01110
     ]]
    },
    { -- bomb
      [[
        111
        111
        111
      ]],
      -- bomb SAFE
      [[
        11111
        11111
        11111
        11111
        11111
      ]]
    },
    { -- ball
      [[
        0011100
        0111110
        1111111
        1111111
        1111111
        0111110
        0011100
      ]],
      -- ball SAFE
      [[
        000111000
        001111100
        011111110
        111111111
        111111111
        111111111
        011111110
        001111100
        000111000
      ]]
    },
  },
  {}, -- blank, wont be used
  -- Absolute
  {
    {-- adjacent
      [[
        111
        111
        111
      ]],
      -- adjacent SAFE
      [[
        11111
        11111
        11111
        11111
        11111
      ]]
    },
    { -- 3x3 Wave
      [[
        0000NNN0000
        0000NNN0000
        0000NNN0000
        00000N00000
        WWW00N00EEE
        WWWWW0EEEEE
        WWW00S00EEE
        00000S00000
        0000SSS0000
        0000SSS0000
        0000SSS0000
      ]],
      -- 3x3 Wave SAFE
      [[
        0000NNNNN0000
        0000NNNNN0000
        0000NNNNN0000
        0000NNNNN0000
        WWWW0NNN0EEEE
        WWWWWNNNEEEEE
        WWWWWW0EEEEEE
        WWWWWSSSEEEEE
        WWWW0SSS0EEEE
        0000SSSSS0000
        0000SSSSS0000
        0000SSSSS0000
        0000SSSSS0000
      ]]
    },
    { -- small area
      [[
        0011100
        0111110
        1111111
        1111111
        1111111
        0111110
        0011100
      ]],
      -- small area SAFE
      [[
        000111000
        001111100
        011111110
        111111111
        111111111
        111111111
        011111110
        001111100
        000111000
      ]]
    },
    { -- medium area
      [[
        00000100000
        00011111000
        00111111100
        01111111110
        01111111110
        11111111111
        01111111110
        01111111110
        00111111100
        00001110000
        00000100000
      ]],
      -- medium area SAFE
      [[
        0000011100000
        0000111110000
        0001111111000
        0011111111100
        0111111111110
        0111111111110
        1111111111111
        0111111111110
        0111111111110
        0011111111100
        0001111111000
        0000111110000
        0000011100000
      ]]
    },
    { -- large area
      [[
        0000001000000
        0000011100000
        0000111110000
        0001111111000
        0011111111100
        0111111111110
        1111111111111
        0111111111110
        0011111111100
        0001111111000
        0000111110000
        0000011100000
        0000001000000
      ]],
      -- large area SAFE
      [[
        000000010000000
        000000111000000
        000001111100000
        000011111110000
        000111111111000
        001111111111100
        011111111111110
        111111111111111
        011111111111110
        001111111111100
        000111111111000
        000011111110000
        000001111100000
        000000111000000
        000000010000000
      ]]
    },
    { -- short beam
      [[
        00000N00000
        00000N00000
        00000N00000
        00000N00000
        00000N00000
        WWWWW0EEEEE
        00000S00000
        00000S00000
        00000S00000
        00000S00000
        00000S00000
      ]],
      -- short beam SAFE
      [[
        00000NNN00000
        00000NNN00000
        00000NNN00000
        00000NNN00000
        00000NNN00000
        WWWWWNNNEEEEE
        WWWWWW0EEEEEE
        00000SSS00000
        00000SSS00000
        00000SSS00000
        00000SSS00000
        00000SSS00000
        00000SSS00000
      ]]
    },
    { -- large beam
      [[
        0000000N0000000
        0000000N0000000
        0000000N0000000
        0000000N0000000
        0000000N0000000
        0000000N0000000
        0000000N0000000
        WWWWWWW0EEEEEEE
        0000000S0000000
        0000000S0000000
        0000000S0000000
        0000000S0000000
        0000000S0000000
        0000000S0000000
        0000000S0000000
      ]],
      -- large beam SAFE
      [[
        0000000NNN0000000
        0000000NNN0000000
        0000000NNN0000000
        0000000NNN0000000
        0000000NNN0000000
        0000000NNN0000000
        0000000NNN0000000
        WWWWWWWNNNEEEEEEE
        WWWWWWWW0EEEEEEEE
        WWWWWWWSSSEEEEEEE
        0000000SSS0000000
        0000000SSS0000000
        0000000SSS0000000
        0000000SSS0000000
        0000000SSS0000000
        0000000SSS0000000
        0000000SSS0000000
      ]],
    },
    {}, -- sweep, wont be used
    { -- small wave
      [[
        00NNN00
        00NNN00
        WW0N0EE
        WWW0EEE
        WW0S0EE
        00SSS00
        00SSS00
      ]],
      -- small wave SAFE
      [[
        00NNNNN00
        00NNNNN00
        WWNNNNNEE
        WWWWNEEEE
        WWWW0EEEE
        WWWWSEEEE
        WWSSSSSEE
        00SSSSS00
        00SSSSS00
      ]]
    },
    { -- large wave
      [[
        000NNNNN000
        000NNNNN000
        0000NNN0000
        WW00NNN00EE
        WWWW0N0EEEE
        WWWWW0EEEEE
        WWWW0S0EEEE
        WW00SSS00EE
        0000SSS0000
        000SSSSS000
        000SSSSS000
      ]],
      [[
        000NNNNNNN000
        000NNNNNNN000
        000NNNNNNN000
        WWWWNNNNNEEEE
        WWWWNNNNNEEEE
        WWWWWNNNEEEEE
        WWWWWW0EEEEEE
        WWWWWSSSEEEEE
        WWWWSSSSSEEEE
        WWWWSSSSSEEEE
        000SSSSSSS000
        000SSSSSSS000
        000SSSSSSS000
      ]]
    },
    { -- huge wave
      [[
        0000NNNNN0000
        0000NNNNN0000
        00000NNN00000
        00000NNN00000
        WW0000N0000EE
        WWWW00N00EEEE
        WWWWWW0EEEEEE
        WWWW00S00EEEE
        WW0000S0000EE
        00000SSS00000
        00000SSS00000
        0000SSSSS0000
        0000SSSSS0000
      ]],
      [[
        0000000NNN0000000
        0000000NNN0000000
        0000000NNN0000000
        0000000NNN0000000
        0000000NNN0000000
        0000000NNN0000000
        0000000NNN0000000
        WWWWWWWNNNEEEEEEE
        WWWWWWWW0EEEEEEEE
        WWWWWWWSSSEEEEEEE
        0000000SSS0000000
        0000000SSS0000000
        0000000SSS0000000
        0000000SSS0000000
        0000000SSS0000000
        0000000SSS0000000
        0000000SSS0000000
      ]]
    },
    { -- small wave + Rueda (Strong Ice Wave con area ampliada; forma estimada)
      [[
        00NNNNN00
        000NNN000
        W00NNN00E
        WWW0N0EEE
        WWWW0EEEE
        WWW0S0EEE
        W00SSS00E
        000SSS000
        00SSSSS00
      ]],
      [[
        00NNNNNNN00
        00NNNNNNN00
        WWNNNNNNNEE
        WWWNNNNNEEE
        WWWNNNNNEEE
        WWWWN0NEEEE
        WWWSSSSSEEE
        WWWSSSSSEEE
        WWSSSSSSSEE
        00SSSSSSS00
        00SSSSSSS00
      ]]
    }
  }
}

-- direction patterns
local ek = (voc() == 1 or voc() == 11) and true

local posN = ek and [[
  111
  000
  000
]] or [[
  00011111000
  00011111000
  00011111000
  00011111000
  00000100000
  00000000000
  00000000000
  00000000000
  00000000000
  00000000000
  00000000000
]]

local posE = ek and [[
  001
  001
  001
]] or   [[
  00000000000
  00000000000
  00000000000
  00000001111
  00000001111
  00000011111
  00000001111
  00000001111
  00000000000
  00000000000
  00000000000
]]
local posS = ek and [[
  000
  000
  111
]] or   [[
  00000000000
  00000000000
  00000000000
  00000000000
  00000000000
  00000000000
  00000100000
  00011111000
  00011111000
  00011111000
  00011111000
]]
local posW = ek and [[
  100
  100
  100
]] or   [[
  00000000000
  00000000000
  00000000000
  11110000000
  11110000000
  11111000000
  11110000000
  11110000000
  00000000000
  00000000000
  00000000000
]]

-- AttackBotConfig
-- Collapse the old five numeric slots once; keep their full saved archive.
dofile('/vBot/attack_profile.lua')
local singleProfileChanged = AttackProfile.single(AttackBotConfig)

local catalogChanged = singleProfileChanged
for _, profile in ipairs(AttackBotConfig[panelName]) do
  for _, entry in ipairs(profile.attackTable or {}) do
    if catalog.migrateEntry(entry) then catalogChanged = true end
  end
  if catalog.normalize(profile.name):find("paladin", 1, true) and not profile.newSpellsImported20261001 then
    local present = {}
    for _, entry in ipairs(profile.attackTable or {}) do present[catalog.normalize(entry.spell)] = true end
    profile.attackTable = profile.attackTable or {}
    for _, data in ipairs(catalog.list("Paladin")) do
      if not present[data.words] then table.insert(profile.attackTable, catalog.makeEntry(data)) end
    end
    profile.newSpellsImported20261001 = true
    catalogChanged = true
  end
  if catalog.bindVocation(profile) then catalogChanged = true end
end
if catalog.applyMythicPaladinRotation and
  catalog.applyMythicPaladinRotation(AttackBotConfig, g_settings.getNumber("profile")) then
  catalogChanged = true
end
if catalog.applyMythicDivineEmpowerment and
  catalog.applyMythicDivineEmpowerment(AttackBotConfig, g_settings.getNumber("profile")) then
  catalogChanged = true
end
-- Add the MS rotation to profile 1's existing vocation selector once. Keep its
-- RP list and settings; later edits to either vocation belong to the user.
if AttackRotation and AttackRotation.installPreset(AttackBotConfig) then catalogChanged = true end
-- JSON restores each vocation shelf separately from attackTable. Migrate the
-- saved shelves too, after any one-time rotation import has populated them.
for _, profile in ipairs(AttackBotConfig[panelName]) do
  local function migrateAimedSpells(entries)
    for _, entry in ipairs(entries or {}) do
      if catalog.migrateEntry(entry) then catalogChanged=true end
    end
  end
  migrateAimedSpells(profile.attackTable)
  for _, entries in pairs(profile.attacksByVocation or {}) do migrateAimedSpells(entries) end
end
if catalogChanged then vBotConfigSave("atk") end

-- create panel UI
ui = UI.createWidget("AttackBotBotPanel")
-- Reorder only this panel; keep the module load order and attack logic intact.
local attackPanelParent = ui:getParent()
if attackPanelParent then
  attackPanelParent:moveChildToIndex(ui, 1)
end

-- finding correct table, manual unfortunately
local setActiveProfile = function()
  local n = AttackBotConfig.currentBotProfile
  currentSettings = AttackBotConfig[panelName][n]
  catalog.bindVocation(currentSettings)
end
setActiveProfile()

if not currentSettings.AntiRsRange then
  currentSettings.AntiRsRange = 5 
end

local setProfileName = function()
  local vocation = currentSettings.selectedVocation
  local name = currentSettings.name
  ui.name:setText(vocation ~= "Personalizado" and catalog.normalize(name) ~= catalog.normalize(vocation) and name .. " / " .. vocation or name)
  if mainWindow then mainWindow.shooterLabel:setText("Spells - " .. vocation) end
end

-- small UI elements
ui.title.onClick = function(widget)
  currentSettings.enabled = not currentSettings.enabled
  local paused = AttackBot and AttackBot.isPaused and AttackBot.isPaused()
  widget:setOn(currentSettings.enabled and not paused)
  vBotConfigSave("atk")
end
  
ui.settings.onClick = function(widget)
  mainWindow:show()
  mainWindow:raise()
  mainWindow:focus()
end

  mainWindow = UI.createWindow("AttackBotWindow")
  mainWindow:hide()

  local panel = mainWindow.mainPanel
  local settingsUI = mainWindow.settingsPanel
  local pendingEdit
  local updatingVocation = false
  local function restorePendingEdit()
    if not pendingEdit then return end
    local label = UI.createWidget("AttackEntry", panel.entryList)
    label.params = pendingEdit.params
    setupWidget(label)
    panel.entryList:moveChildToIndex(label, pendingEdit.index)
    pendingEdit = nil
  end
  local function saveAttackEntries()
    restorePendingEdit()
    currentSettings.attackTable = {}
    for _, child in ipairs(panel.entryList:getChildren()) do
      table.insert(currentSettings.attackTable, child.params)
    end
    currentSettings.attacksByVocation[currentSettings.selectedVocation] = currentSettings.attackTable
    if AttackRotation then AttackRotation.saveVocationSettings(currentSettings) end
    vBotConfigSave("atk")
  end

  mainWindow.onVisibilityChange = function(widget, visible)
    if not visible then
      saveAttackEntries()
    end
  end

  -- main panel

    -- functions
    function toggleSettings()
      panel:setVisible(not showSettings)
      mainWindow.shooterLabel:setVisible(not showSettings)
      settingsUI:setVisible(showSettings)
      mainWindow.settingsLabel:setVisible(showSettings)
      mainWindow.settings:setText(showSettings and "Back" or "Settings")
    end
    toggleSettings()

    mainWindow.settings.onClick = function()
      showSettings = not showSettings
      toggleSettings()
    end

    function toggleItem()
      panel.monsters:setWidth(showItem and 405 or 341)
      panel.itemId:setVisible(showItem)
      panel.spellName:setVisible(not showItem)
    end
    toggleItem()

    function setCategoryText()
      panel.category.description:setText(categories[category])
    end
    setCategoryText()

    function setPatternText()
      panel.range.description:setText(patterns[patternCategory][pattern])
    end
    setPatternText()

    -- in/de/crementation buttons
    panel.previousCategory.onClick = function()
      if category == 1 then
        category = #categories
      else
        category = category - 1
      end

      showItem = (category == 2 or category == 3) and true or false
      patternCategory = categoryPattern(category)
      pattern = 1
      toggleItem()
      setPatternText()
      setCategoryText()
    end
    panel.nextCategory.onClick = function()
      if category == #categories then
        category = 1 
      else
        category = category + 1
      end

      showItem = (category == 2 or category == 3) and true or false
      patternCategory = categoryPattern(category)
      pattern = 1
      toggleItem()
      setPatternText()
      setCategoryText()
    end
    panel.previousSource.onClick = function()
      warn("[AttackBot] TODO, reserved for future use.")
    end
    panel.nextSource.onClick = function()
      warn("[AttackBot] TODO, reserved for future use.")
    end
    panel.previousRange.onClick = function()
      local t = patterns[patternCategory]
      if pattern == 1 then
        pattern = #t 
      else
        pattern = pattern - 1
      end
      setPatternText()
    end
    panel.nextRange.onClick = function()
      local t = patterns[patternCategory]
      if pattern == #t then
        pattern = 1 
      else
        pattern = pattern + 1
      end
      setPatternText()
    end
    -- eo in/de/crementation

  ------- [[core table function]] -------
    function setupWidget(widget)
      local params = widget.params

      widget:setText(params.description)
      if params.itemId > 0 then
        widget.spell:setVisible(false)
        widget.id:setVisible(true)
        HelperClientCompat.setItemIdForDisplay(widget.id,params.itemId)
      end
      widget:setTooltip(AttackRotation and AttackRotation.tooltip and AttackRotation.tooltip(params) or params.tooltip)
      widget.remove.onClick = function()
        panel.up:setEnabled(false)
        panel.down:setEnabled(false)
        widget:destroy()
      end
      widget.enabled:setChecked(params.enabled)
      widget.enabled.onClick = function()
        params.enabled = not params.enabled
        widget.enabled:setChecked(params.enabled)
      end
      -- will serve as edit
      widget.onDoubleClick = function(widget)
        restorePendingEdit()
        pendingEdit = {params=params, index=panel.entryList:getChildIndex(widget)}
        panel.monsters:setText(params.creatures)
        panel.manaPercent:setValue(params.mana)
        panel.creatures:setValue(params.count)
        panel.minHp:setValue(params.minHp)
        panel.maxHp:setValue(params.maxHp)
        panel.cooldown:setValue(params.cooldown)
        showItem = params.itemId > 100 and true or false
        HelperClientCompat.setItemIdForDisplay(panel.itemId,params.itemId)
        panel.spellName:setText(params.spell or "")
        panel.orMore:setChecked(params.orMore)
        catalogEditFields = {catalogSpell=params.catalogSpell,
          catalogGeometryVersion=params.catalogGeometryVersion,
          spellRange=params.spellRange, chainTargets=params.chainTargets,
          chainJump=params.chainJump, minimumHarmony=params.minimumHarmony,
          secondaryCooldown=params.secondaryCooldown}
        toggleItem()
        category = params.category
        patternCategory = params.patternCategory
        pattern = params.pattern
        setPatternText()
        setCategoryText()
        widget:destroy()
      end
      widget.onClick = function(widget)
        if #panel.entryList:getChildren() == 1 then
          panel.up:setEnabled(false)
          panel.down:setEnabled(false)
        elseif panel.entryList:getChildIndex(widget) == 1 then
          panel.up:setEnabled(false)
          panel.down:setEnabled(true)
        elseif panel.entryList:getChildIndex(widget) == panel.entryList:getChildCount() then
          panel.up:setEnabled(true)
          panel.down:setEnabled(false)
        else
          panel.up:setEnabled(true)
          panel.down:setEnabled(true)
        end
      end
    end


    -- refreshing values
    function refreshAttacks()
      if not currentSettings.attackTable then return end

      panel.entryList:destroyChildren()
      for i, entry in pairs(currentSettings.attackTable) do
        local label = UI.createWidget("AttackEntry", panel.entryList)
        label.params = entry
        setupWidget(label)
      end
    end
    refreshAttacks()
    panel.up:setEnabled(false)
    panel.down:setEnabled(false)

    -- adding values
    panel.addEntry.onClick = function(wdiget)
      -- first variables
      local creatures, monsters = catalog.parseMonsterNames(panel.monsters:getText())
      local mana = panel.manaPercent:getValue()
      local count = panel.creatures:getValue()
      local minHp = panel.minHp:getValue()
      local maxHp = panel.maxHp:getValue()
      local cooldown = panel.cooldown:getValue()
      local itemId = HelperClientCompat.itemIdFromWidget(panel.itemId)
      local spell = panel.spellName:getText()
      local tooltip = monsters ~= true and creatures
      local orMore = panel.orMore:isChecked()

      -- validation
      if showItem and itemId < 100 then
        return warn("[AttackBot]: please fill item ID!")
      elseif not showItem and (spell:lower() == "spell name" or spell:len() == 0) then
        return warn("[AttackBot]: please fill spell name!")
      end
      if not showItem and not catalog.allowed({spell=spell,itemId=0}, currentSettings.selectedVocation) then
        return warn("[AttackBot] Ese spell no corresponde a " .. currentSettings.selectedVocation .. ". Usa Personalizado para spells propios del servidor.")
      end

      local regex = patternCategory ~= 1 and [[^[^\(]+]] or [[^[^R]+]]
      local type = regexMatch(patterns[patternCategory][pattern], regex)[1][1]:trim()
      regex = [[^[^ ]+]]
      local categoryName = regexMatch(categories[category], regex)[1][1]:trim():lower()
      local specificMonsters = monsters == true and "Any Creatures" or "Creatures"
      local attackType = showItem and "rune "..itemId or spell

      local countDescription = orMore and count.."+" or count

      local params = {
        creatures = creatures,
        monsters = monsters,
        mana = mana,
        count = count,
        minHp = minHp,
        maxHp = maxHp,
        cooldown = cooldown,
        itemId = itemId,
        spell = spell,
        enabled = true,
        category = category,
        patternCategory = patternCategory,
        pattern = pattern,
        tooltip = tooltip,
        orMore = orMore,
        description = '['..type..'] '..countDescription.. ' '..specificMonsters..': '..attackType..', '..categoryName..' ('..minHp..'%-'..maxHp..'%)'
      }

      if catalogEditFields then
        for key, value in pairs(catalogEditFields) do params[key] = value end
      end
      if category == 6 and not params.spellRange then
        local model = catalog.models[pattern]
        params.spellRange, params.chainTargets, params.chainJump = model.range or 7, model.maxTargets, model.jump
      end
      catalog.migrateEntry(params)

      local label = UI.createWidget("AttackEntry", panel.entryList)
      label.params = params
      setupWidget(label)
      pendingEdit = nil
      resetFields()
    end

    -- moving values
    -- up
    panel.up.onClick = function(widget)
      local focused = panel.entryList:getFocusedChild()
      local n = panel.entryList:getChildIndex(focused)

      if n-1 == 1 then
        widget:setEnabled(false)
      end
      panel.down:setEnabled(true)
      panel.entryList:moveChildToIndex(focused, n-1)
      panel.entryList:ensureChildVisible(focused)
    end
    -- down
    panel.down.onClick = function(widget)
      local focused = panel.entryList:getFocusedChild()
      local n = panel.entryList:getChildIndex(focused)

      if n + 1 == panel.entryList:getChildCount() then
        widget:setEnabled(false)
      end
      panel.up:setEnabled(true)
      panel.entryList:moveChildToIndex(focused, n+1)
      panel.entryList:ensureChildVisible(focused)
    end

  -- [[settings panel]] --
  settingsUI.profileName.onTextChange = function(widget, text)
    currentSettings.name = text
    setProfileName()
  end
  settingsUI.IgnoreMana.onClick = function(widget)
    currentSettings.ignoreMana = not currentSettings.ignoreMana
    settingsUI.IgnoreMana:setChecked(currentSettings.ignoreMana)
  end
  settingsUI.Rotate.onClick = function(widget)
    currentSettings.Rotate = not currentSettings.Rotate
    settingsUI.Rotate:setChecked(currentSettings.Rotate)
  end
  settingsUI.Kills.onClick = function(widget)
    currentSettings.Kills = not currentSettings.Kills
    settingsUI.Kills:setChecked(currentSettings.Kills)
  end
  settingsUI.Cooldown.onClick = function(widget)
    currentSettings.Cooldown = not currentSettings.Cooldown
    settingsUI.Cooldown:setChecked(currentSettings.Cooldown)
    if not currentSettings.Cooldown then
      currentSettings.ClientCooldowns = false
      settingsUI.ClientCooldowns:setChecked(false)
    end
  end
  settingsUI.ClientCooldowns.onClick = function(widget)
    currentSettings.ClientCooldowns = not currentSettings.ClientCooldowns
    settingsUI.ClientCooldowns:setChecked(currentSettings.ClientCooldowns)
    if currentSettings.ClientCooldowns then
      currentSettings.Cooldown = true
      settingsUI.Cooldown:setChecked(true)
    end
    vBotConfigSave("atk")
  end
  settingsUI.Visible.onClick = function(widget)
    currentSettings.Visible = not currentSettings.Visible
    settingsUI.Visible:setChecked(currentSettings.Visible)
  end
  settingsUI.OldSchool.onClick = function(widget)
    currentSettings.OldSchool = not currentSettings.OldSchool
    settingsUI.OldSchool:setChecked(currentSettings.OldSchool)
  end
  settingsUI.PvpMode.onClick = function(widget)
    currentSettings.pvpMode = not currentSettings.pvpMode
    settingsUI.PvpMode:setChecked(currentSettings.pvpMode)
  end
  settingsUI.PvpSafe.onClick = function(widget)
    currentSettings.PvpSafe = not currentSettings.PvpSafe
    settingsUI.PvpSafe:setChecked(currentSettings.PvpSafe)
  end
  settingsUI.Training.onClick = function(widget)
    currentSettings.Training = not currentSettings.Training
    settingsUI.Training:setChecked(currentSettings.Training)
  end
  settingsUI.BlackListSafe.onClick = function(widget)
    currentSettings.BlackListSafe = not currentSettings.BlackListSafe
    settingsUI.BlackListSafe:setChecked(currentSettings.BlackListSafe)
  end
  settingsUI.KillsAmount.onValueChange = function(widget, value)
    currentSettings.KillsAmount = value
  end
  settingsUI.AntiRsRange.onValueChange = function(widget, value)
    currentSettings.AntiRsRange = value
  end


   -- window elements
  mainWindow.closeButton.onClick = function()
    showSettings = false
    toggleSettings()
    resetFields()
    mainWindow:hide()
  end

  -- core functions
  function resetFields()
    catalogEditFields = nil
    showItem = false
    toggleItem()
    pattern = 1
    patternCategory = 1
    category = 1
    setPatternText()
    setCategoryText()
    panel.manaPercent:setText(1)
    panel.creatures:setText(1)
    panel.minHp:setValue(0)
    panel.maxHp:setValue(100)
    panel.cooldown:setText(2000)
    panel.monsters:setText("")
    HelperClientCompat.setItemIdForDisplay(panel.itemId,0)
    panel.spellName:setText("spell name")
    panel.orMore:setChecked(false)
  end
  resetFields()

  local catalogWindow = UI.createWindow("AttackSpellCatalogWindow")
  catalogWindow:hide()
  local catalogChoices = {}
  local function selectedCatalogSpell()
    local choice = catalogWindow.spellChoice:getCurrentOption()
    return choice and catalogChoices[choice.text]
  end
  local function refreshCatalogDetails()
    local data = selectedCatalogSpell()
    catalogWindow.addSelected:setEnabled(data ~= nil)
    catalogWindow.addVocation:setEnabled(data ~= nil)
    if not data then
      catalogWindow.details:setText("No hay nuevos presets para esta vocacion. Puedes configurar sus ataques en la lista principal.")
      return
    end
    local model = data.pattern and catalog.models[data.pattern]
    local existing
    for _, child in ipairs(panel.entryList:getChildren()) do
      if catalog.normalize(child.params.spell) == data.words then existing = child.params; break end
    end
    catalogWindow.details:setText(catalog.describe(data))
    catalogWindow.spellRange:setValue(existing and existing.spellRange or model and model.range or data.range)
    catalogWindow.chainTargets:setValue(existing and existing.chainTargets or model and model.maxTargets or 1)
    catalogWindow.chainJump:setValue(existing and existing.chainJump or model and model.jump or 1)
    catalogWindow.chainTargets:setEnabled(model and model.chain or false)
    catalogWindow.chainJump:setEnabled(model and model.chain or false)
    catalogWindow.minimumHarmony:setEnabled(data.harmony == "spender")
    catalogWindow.minimumHarmony:setValue(existing and existing.minimumHarmony or 0)
  end
  local function refreshCatalogChoices()
    local vocation = catalogWindow.vocation:getCurrentOption()
    if not vocation then return end
    catalogWindow.spellChoice:clearOptions()
    catalogChoices = {}
    for _, data in ipairs(catalog.list(vocation.text)) do
      catalogChoices[data.name] = data
      catalogWindow.spellChoice:addOption(data.name)
    end
    refreshCatalogDetails()
  end
  catalogWindow.vocation.onOptionChange = refreshCatalogChoices
  catalogWindow.spellChoice.onOptionChange = refreshCatalogDetails
  local function addCatalogSpell(data, overrides)
    if currentSettings.selectedVocation ~= "Personalizado" and data.vocation ~= currentSettings.selectedVocation then return false end
    for _, child in ipairs(panel.entryList:getChildren()) do
      if catalog.normalize(child.params.spell) == data.words then return false end
    end
    local label = UI.createWidget("AttackEntry", panel.entryList)
    label.params = catalog.makeEntry(data, overrides)
    setupWidget(label)
    return true
  end
  catalogWindow.addSelected.onClick = function()
    local data = selectedCatalogSpell()
    if not data then return end
    if currentSettings.selectedVocation ~= "Personalizado" and data.vocation ~= currentSettings.selectedVocation then return end
    local overrides = {spellRange=catalogWindow.spellRange:getValue(),
      minimumHarmony=catalogWindow.minimumHarmony:getValue()}
    local model = data.pattern and catalog.models[data.pattern]
    if model and model.chain then
      overrides.chainTargets, overrides.chainJump = catalogWindow.chainTargets:getValue(), catalogWindow.chainJump:getValue()
    end
    if data.category == 1 then overrides.pattern = overrides.spellRange end
    if addCatalogSpell(data, overrides) then
      saveAttackEntries()
      catalogWindow.status:setText("Agregado desactivado a " .. currentSettings.name .. ". Activalo en la lista y ajusta CD/patron con doble clic.")
    else
      for _, child in ipairs(panel.entryList:getChildren()) do
        if catalog.normalize(child.params.spell) == data.words then
          for key, value in pairs(overrides) do child.params[key] = value end
          saveAttackEntries()
          catalogWindow.status:setText("Ajustes guardados para " .. data.name .. ". Su estado, orden, conteo y CD se conservan.")
          break
        end
      end
    end
  end
  catalogWindow.addVocation.onClick = function()
    local vocation = catalogWindow.vocation:getCurrentOption()
    if not vocation then return end
    local amount = 0
    for _, data in ipairs(catalog.list(vocation.text)) do
      if addCatalogSpell(data) then amount = amount+1 end
    end
    saveAttackEntries()
    catalogWindow.status:setText(amount .. " spells agregados desactivados a " .. currentSettings.name .. ". Activa los que conoces y usa Move Up para ordenar.")
  end
  catalogWindow.closeButton.onClick = function() catalogWindow:hide() end
  mainWindow.spellCatalog.onClick = function()
    if currentSettings.selectedVocation ~= "Personalizado" then
      catalogWindow.vocation:setCurrentOption(currentSettings.selectedVocation)
    end
    catalogWindow.vocation:setEnabled(currentSettings.selectedVocation == "Personalizado")
    refreshCatalogChoices()
    catalogWindow:show()
    catalogWindow:raise()
    catalogWindow:focus()
  end
  refreshCatalogChoices()

  function loadSettings()
    -- BOT panel
    local paused = AttackBot and AttackBot.isPaused and AttackBot.isPaused()
    ui.title:setOn(currentSettings.enabled and not paused)
    setProfileName()
    updatingVocation = true
    mainWindow.vocation:setCurrentOption(currentSettings.selectedVocation)
    updatingVocation = false
    -- main panel
    refreshAttacks()
    -- settings
    settingsUI.profileName:setText(currentSettings.name)
    settingsUI.Visible:setChecked(currentSettings.Visible)
    settingsUI.OldSchool:setChecked(currentSettings.OldSchool)
    settingsUI.Cooldown:setChecked(currentSettings.Cooldown)
    settingsUI.ClientCooldowns:setChecked(currentSettings.ClientCooldowns == true)
    settingsUI.PvpMode:setChecked(currentSettings.pvpMode)
    settingsUI.PvpSafe:setChecked(currentSettings.PvpSafe)
    settingsUI.BlackListSafe:setChecked(currentSettings.BlackListSafe)
    settingsUI.AntiRsRange:setValue(currentSettings.AntiRsRange)
    settingsUI.IgnoreMana:setChecked(currentSettings.ignoreMana)
    settingsUI.Rotate:setChecked(currentSettings.Rotate)
    settingsUI.Kills:setChecked(currentSettings.Kills)
    settingsUI.KillsAmount:setValue(currentSettings.KillsAmount)
    settingsUI.Training:setChecked(currentSettings.Training)
  end
  loadSettings()

  mainWindow.vocation.onOptionChange = function(widget, option)
    if updatingVocation then return end
    local selected = widget:getCurrentOption()
    if not selected or selected.text == currentSettings.selectedVocation then return end
    saveAttackEntries()
    if AttackRotation then
      AttackRotation.selectVocation(currentSettings, selected.text)
    else
      catalog.bindVocation(currentSettings, selected.text)
    end
    catalogWindow:hide()
    resetFields()
    loadSettings()
    vBotConfigSave("atk")
  end

  local profileChange = function()
    saveAttackEntries()
    catalogWindow:hide()
    setActiveProfile()
    loadSettings()
    resetFields()
    vBotConfigSave("atk")
  end

    -- public functions
    AttackBot = {} -- global table
    -- Compatibility for older integrations; spell facing no longer edits Target rules.
    AttackBot.syncTargetFacing = function() return 0 end
    AttackBot.canRepositionSpells = function()
      return currentSettings and currentSettings.enabled and currentSettings.Rotate and
        not currentSettings.pvpMode and AttackRotation and
        AttackRotation.supported[currentSettings.selectedVocation] and not AttackBot.isPaused()
    end
    -- Any vocation qualifies when its list has an enabled wave or beam.
    AttackBot.canAlignWhileFollowing = function()
      if not AttackBot.canRepositionSpells() or not (TargetBot and TargetBot.isOn and TargetBot.isOn()) then return false end
      local alignment = AttackAlignment
      if not alignment or not alignment.isWaveOrBeam then return false end
      for _, entry in ipairs(currentSettings.attackTable or {}) do
        if entry.enabled and alignment.isWaveOrBeam(entry) then return true end
      end
      return false
    end
    AttackBot.pauseReasons = {}

    AttackBot.isPaused = function()
      for _, paused in pairs(AttackBot.pauseReasons) do
        if paused then return true end
      end
      return false
    end

    AttackBot.setPause = function(reason, paused)
      reason = tostring(reason or "default")
      local wasPaused = AttackBot.isPaused()
      AttackBot.pauseReasons[reason] = paused == true or nil
      local isPaused = AttackBot.isPaused()

      if wasPaused ~= isPaused and ui and ui.title then
        ui.title:setOn(currentSettings.enabled and not isPaused)
      end
    end
  
    AttackBot.isOn = function()
      return currentSettings.enabled
    end
    
    AttackBot.isOff = function()
      return not currentSettings.enabled
    end
    
    AttackBot.setOff = function()
      currentSettings.enabled = false
      ui.title:setOn(currentSettings.enabled and not AttackBot.isPaused())
      vBotConfigSave("atk")
    end
    
    AttackBot.setOn = function()
      currentSettings.enabled = true
      ui.title:setOn(currentSettings.enabled and not AttackBot.isPaused())
      vBotConfigSave("atk")
    end

    AttackBot.getActiveProfile = function()
      return 1 -- one configuration per named character profile
    end
  
    AttackBot.setActiveProfile = function(n)
      if tonumber(n)~=1 then return false end
      AttackBotConfig.currentBotProfile=1
      profileChange()
      return true
    end

    AttackBot.show = function()
      mainWindow:show()
      mainWindow:raise()
      mainWindow:focus()
    end

-- The attack engine uses the existing entries independently of its editor.
-- Create the studio, picker and confirmation only on the first open.
local attackEditor
local function createAttackEditor()
  dofile('/vBot/attack_editor.lua')
  return AttackBotEditor.create({
    catalog=catalog, patterns=patterns, spellPatterns=spellPatterns,
    getSettings=function() return currentSettings end,
    getProfile=function() return AttackBotConfig.currentBotProfile end,
    getProfileName=function(n) return AttackBotConfig[panelName][n].name end,
    switchProfile=function(n) AttackBot.setActiveProfile(n) end,
    apply=function(draft, expectedProfile)
      if expectedProfile ~= AttackBotConfig.currentBotProfile then
        return false, 'El perfil activo cambio. Vuelve a abrir el editor.'
      end
      restorePendingEdit()
      draft.enabled=currentSettings.enabled
      for key in pairs(currentSettings) do currentSettings[key]=nil end
      for key, value in pairs(draft) do currentSettings[key]=value end
      currentSettings.attacksByVocation[currentSettings.selectedVocation]=currentSettings.attackTable
      loadSettings()
      saveAttackEntries()
      return true
    end,
  })
end
local function showAttackEditor()
  if not attackEditor then attackEditor=createAttackEditor() end
  attackEditor.show()
end
ui.settings.onClick=showAttackEditor
AttackBot.show=showAttackEditor
-- The vocation the AttackBot attacks as (TargetBot Modo de pelea Dinamico, change 222).
AttackBot.vocation=function() return currentSettings and currentSettings.selectedVocation end
-- Keep Helper's opener bound to the current studio. The retired window remains
-- an internal data model; it must never be selected by a generic UI fallback.
if Helper then Helper.openAttackEditor=showAttackEditor end

-- otui covered, now support functions
function getPattern(category, pattern, safe)
  safe = safe and 2 or 1

  return spellPatterns[category][pattern][safe]
end

-- These snapshots belong only to the current macro call. External callers of
-- the public helpers still read the live client when no cycle is supplied.
local catalogActor
local function attackEntries(cycle)
  return cycle and cycle.entries or panel.entryList:getChildren()
end
local function countOrderedAttackEntries(cycle)
  local entries=attackEntries(cycle)
  if currentSettings.pvpMode or not AttackRotation then return entries end
  local ordered,result={},{}
  for index,child in ipairs(entries)do ordered[#ordered+1]={child=child,index=index}end
  table.sort(ordered,function(a,b)
    local ac,bc=AttackRotation.countPriority(a.child.params),AttackRotation.countPriority(b.child.params)
    if ac~=bc then return ac>bc end
    return a.index<b.index
  end)
  for _,entry in ipairs(ordered)do result[#result+1]=entry.child end
  return result
end
local function attackSpectators(cycle, anchor, pattern)
  if not cycle then return getSpectators(anchor, pattern) end
  local position, direction
  if anchor and anchor.getPosition then
    position, direction = anchor:getPosition(), anchor:getDirection()
  elseif anchor then position, direction = anchor, 8
  else position, direction = pos(), player:getDirection() end
  if not position then return getSpectators(anchor, pattern) end
  local key = position.x..":"..position.y..":"..position.z..":"..direction..":"..(pattern or "")
  if not cycle.spectators[key] then cycle.spectators[key] = getSpectators(anchor, pattern) end
  return cycle.spectators[key]
end
local function attackMonster(spec, cycle)
  if cycle then
    local actor = catalogActor(spec, cycle)
    return actor.hp, actor.name:lower(), actor.monster and not actor.summon
  end
  return spec:getHealthPercent(), spec:getName():lower(), spec:isMonster() and
    (g_game.getClientVersion() < 960 or spec:getType() < 3)
end

local function isFriendlyPlayerUncached(spec)
  if not spec or spec == player then return true end
  if not spec:isPlayer() then return false end
  if spec:isLocalPlayer() then return true end
  if spec:isPartyMember() then return true end

  local name = spec:getName()
  if not name then return false end

  if PlayerList then
    if PlayerList.isFriend then
      local ok, result = pcall(function() return PlayerList.isFriend(name) end)
      if ok and result then return true end
    end
    if PlayerList.isGuildMember then
      local ok, result = pcall(function() return PlayerList.isGuildMember(name) end)
      if ok and result then return true end
    end
  end

  if isFriend then
    local ok, result = pcall(function() return isFriend(spec) end)
    if ok and result then return true end
  end

  return false
end

local function isAttackBotFriendlyPlayer(spec, cycle)
  if not cycle or not spec then return isFriendlyPlayerUncached(spec) end
  local id = spec:getId()
  if cycle.friends[id] == nil then cycle.friends[id] = isFriendlyPlayerUncached(spec) end
  return cycle.friends[id]
end

local function hasUnsafePlayerInAttackBotRange(range, cycle)
  range = range or 10
  for _, spec in pairs(attackSpectators(cycle)) do
    if spec ~= player and spec:isPlayer() and distanceFromPlayer(spec:getPosition()) <= range and
      not isAttackBotFriendlyPlayer(spec, cycle) then
      return true
    end
  end
  return false
end


function getMonstersInArea(category, posOrCreature, pattern, minHp, maxHp, safePattern, monsterNamesTable, cycle)
  -- monsterNamesTable can be nil
  local monsters = 0
  local t = {}
  if monsterNamesTable == true or not monsterNamesTable then
    t = {}
  else
    t = monsterNamesTable
  end

  if safePattern then
    for i, spec in pairs(attackSpectators(cycle, posOrCreature, safePattern)) do
      if spec ~= player and spec:isPlayer() and not isAttackBotFriendlyPlayer(spec, cycle) then
        return 0
      end
    end
  end 

  if category == 1 or category == 3 or category == 4 then
    if category == 1 or category == 3 then
      local name = getTarget() and getTarget():getName()
      if #t ~= 0 and not table.find(t, name, true) then
        return 0
      end
    end
    for i, spec in pairs(attackSpectators(cycle)) do
      local specHp, name, monster = attackMonster(spec, cycle)
      monsters = monster and specHp >= minHp and specHp <= maxHp and (#t == 0 or table.find(t, name, true)) and
                 monsters + 1 or monsters
    end
    return monsters
  end

  for i, spec in pairs(attackSpectators(cycle, posOrCreature, pattern)) do
      if spec ~= player then
        local specHp, name, monster = attackMonster(spec, cycle)
        monsters = monster and specHp >= minHp and specHp <= maxHp and (#t == 0 or table.find(t, name)) and
                   monsters + 1 or monsters
      end
  end

  return monsters
end

-- for area runes only
-- should return valid targets number (int) and position
function getBestTileByPattern(pattern, minHp, maxHp, safePattern, monsterNamesTable, cycle)
  local tiles = cycle and cycle.runeTiles
  if not tiles then
    tiles = {}
    local origin = pos()
    -- Only these 49 squares can satisfy the original distance < 4 rule.
    for x=math.max(0,origin.x-3),math.min(65535,origin.x+3) do
      for y=math.max(0,origin.y-3),math.min(65535,origin.y+3) do
        local position = {x=x,y=y,z=origin.z}
        local tile = g_map.getTile(position)
        if tile and tile:canShoot() and tile:isWalkable() then tiles[#tiles+1] = position end
      end
    end
    if cycle then cycle.runeTiles = tiles end
  end
  local targetTile = {amount=0,pos=false}

  for _, tPos in ipairs(tiles) do
    local amount = getMonstersInArea(2, tPos, pattern, minHp, maxHp, safePattern, monsterNamesTable, cycle)
    if amount > targetTile.amount then
      targetTile = {amount=amount,pos=tPos}
    end
  end

  return targetTile.amount > 0 and targetTile or false
end

-- Client cooldown mode reads the same native spell/group icons as the HUD.
-- Keep the legacy timers as fallback, and never change shared vlib behavior.
local clientSpellCache, clientCastPending, clientSpellReadyAt, clientGroupReadyAt = {}, {}, {}, {}
local clientLearnedSpells, clientLastSpell, clientLastSpellAt, clientLastSpellIcon = {}, nil, 0, false
local clientPendingAcks = {}
local rotationRuntime
local requestAttackWake
local clientCooldownRelevant
local clientSendReadyAt=0

-- Read-only trace ("Acciones", origen AttackBot): why the loop is not casting, how many
-- cooldown events the client really sends, and the real time between casts.
local attackTrace = {castAt=0, why=nil, events={spell=0, group=0}, intervals={}, loggedKey=nil, loggedAt=0, summaryAt=0,
  acks={}, groupDurations={}, otherGroups={},
  -- Ping compensation (see ackCompensation): counters, the compensation of the timer that
  -- gates the next cast, the cast still waiting for its answer, and the self-protection state.
  compApplied=0, compMisses=0, lastComp=0, pendingAck=nil, compOffUntil=0, compOff=false, compLogged=false}
-- The server starts the attack-group cooldown when it ACCEPTS the cast, but the client only
-- learns it when the packet arrives, one round trip later. Counting the cooldown from that
-- arrival adds the whole delay (~90 ms here) to every cast. The packet that answers our own
-- cast carries the same delay we measure, so the cooldown is counted from the moment we sent
-- instead, keeping a safety margin. Used only for attack group 1, only when the answer looks
-- normal, and switched off by checkAck if a compensated cast ever goes unanswered.
local COMP_MARGIN_MS = 25
local COMP_OFF_MS = 120000
local COMP_MAX_MISSES = 3
local function ackCompensation()
  local c = attackTrace
  if c.compOff or now < c.compOffUntil or c.castAt == 0 then return 0 end
  local since = now-c.castAt
  if since < 30 or since > 250 then return 0 end
  local ping = ApiCompat and ApiCompat.ping and ApiCompat.ping() or 0
  -- A slow answer may mean the cast itself was delayed on its way: do not risk an early send.
  if ping <= 0 or since > ping*1.3+15 then return 0 end
  return math.max(0, math.min(since-COMP_MARGIN_MS, 200))
end
local function noteWait(kind, detail, explain)
  attackTrace.why = {kind=kind, detail=detail, explain=explain, at=now}
end
-- expectGroup: this cast belongs to attack group 1, so the server must answer it with a
-- group-1 cooldown packet (checked by checkAck).
local function noteCast(expectGroup)
  if attackTrace.castAt > 0 then
    local ring = attackTrace.intervals
    ring[#ring+1] = now-attackTrace.castAt
    while #ring > 20 do table.remove(ring,1) end
  end
  attackTrace.castAt = now
  attackTrace.pendingAck = expectGroup and {at=now, comp=attackTrace.lastComp or 0} or nil
end
-- A cast that was gated by a compensated timer and got no answer within 900 ms was probably
-- rejected as too early: stop compensating for 2 minutes, and for good after 3 such casts.
local function checkAck()
  local pending = attackTrace.pendingAck
  if not pending or now-pending.at < 900 then return end
  attackTrace.pendingAck = nil
  if pending.comp <= 0 then return end
  attackTrace.compMisses = attackTrace.compMisses + 1
  attackTrace.compOffUntil = now + COMP_OFF_MS
  attackTrace.lastComp = 0
  if attackTrace.compMisses >= COMP_MAX_MISSES then attackTrace.compOff = true end
  if RinoConsole and RinoConsole.valid and RinoConsole.valid() then
    pcall(RinoConsole.log, 'action', 'AttackBot', 'compensacion del ping: un envio sin respuesta tras compensar ('..pending.comp..' ms)',
      attackTrace.compOff and 'desactivada hasta recargar el bot' or ('desactivada '..(COMP_OFF_MS/1000)..' s | fallos: '..attackTrace.compMisses))
  end
end

local function clientCooldownMode()
  return currentSettings.ClientCooldowns and currentSettings.Cooldown and g_game.getClientVersion()>=960
end
local function observeClientCooldown(timers,id,duration)
  id,duration=tonumber(id),tonumber(duration)
  if not id or not duration or duration~=duration or duration<0 or duration==math.huge then return end
  local kind = timers==clientGroupReadyAt and 'group' or 'spell'
  attackTrace.events[kind] = attackTrace.events[kind] + 1
  if kind == 'group' and id ~= 1 and duration > 0 then
    -- Trace only: every other cooldown group the server sends (a longer shared group would
    -- hold spells after group 1 is free).
    local key = id..':'..duration
    attackTrace.otherGroups[key] = (attackTrace.otherGroups[key] or 0) + 1
  end
  if kind == 'group' and id == 1 and duration > 0 then
    -- Trace only: real attack-group length, and how long after sending the server answers.
    local durations = attackTrace.groupDurations
    durations[duration] = (durations[duration] or 0) + 1
    local since = now-attackTrace.castAt
    if attackTrace.castAt > 0 and since >= 0 and since < 1500 then
      local ring = attackTrace.acks
      ring[#ring+1] = since
      while #ring > 20 do table.remove(ring,1) end
    end
  end
  if kind == 'group' and id == 1 and duration > 0 then
    -- This packet answers the pending cast; count the cooldown from the send when it is safe.
    attackTrace.pendingAck = nil
    local comp = duration >= 500 and ackCompensation() or 0
    attackTrace.lastComp = comp
    if comp > 0 then
      duration = duration-comp
      attackTrace.compApplied = attackTrace.compApplied + 1
      if not attackTrace.compLogged and RinoConsole and RinoConsole.valid and RinoConsole.valid() then
        attackTrace.compLogged = true
        pcall(RinoConsole.log, 'action', 'AttackBot', 'compensacion del ping activa: el cooldown de ataque se cuenta desde el envio',
          'primera: -'..comp..' ms | margen '..COMP_MARGIN_MS..' ms | se desactiva sola si un envio compensado no recibe respuesta')
      end
    end
  end
  local timer={at=now+duration,expired=duration==0}
  timers[id]=timer
  local function finish()
    -- A later packet may extend, shorten or reset this exact icon/group.
    if timers[id]~=timer then return end
    timer.expired=true
    if clientCooldownMode() and requestAttackWake and clientCooldownRelevant and
      clientCooldownRelevant(timers==clientGroupReadyAt,id)then requestAttackWake()end
  end
  if duration==0 then finish()
  elseif type(schedule)=='function' then schedule(duration,finish)
  else timer.noScheduler=true end
end
local function clientCooldownWait(timers,id,active)
  local timer=timers[tonumber(id)]
  if timer and not timer.noScheduler then
    -- schedule() measures from packet receipt with the client's own clock.
    -- context.now may be one executor turn old: never expire by that stamp
    -- alone, or by the HUD's coarse visual progress updates.
    return timer.expired and 0 or math.max(1,timer.at-now)
  end
  return active and (timer and math.max(1,timer.at-now)or 2001)or 0
end
local function attackClientGroupWait(id)
  local active=modules.game_cooldown.isGroupCooldownIconActive(id)
  if clientCooldownMode() then return clientCooldownWait(clientGroupReadyAt,id,active)end
  return active and 2001 or 0
end

-- What the attack group (id 1) looks like to the loop right now.
local function describeGroup()
  local ok, icon = pcall(modules.game_cooldown.isGroupCooldownIconActive, 1)
  local timer = clientGroupReadyAt[1]
  local timerText = timer and (timer.noScheduler and 'sin programador' or (timer.expired and 'vencido' or (math.max(0,timer.at-now)..' ms'))) or 'ausente'
  return 'icono del grupo de ataque: '..(ok and (icon and 'ACTIVO' or 'inactivo') or '?')..
    ' | temporizador del servidor: '..timerText..' | modo cooldown del cliente: '..tostring(clientCooldownMode())
end

-- Logs only when no spell has gone out for 2.3 s (a 2 s group cooldown is normal).
local function traceIdle()
  if not (RinoConsole and RinoConsole.valid and RinoConsole.valid()) then return end
  local idle = now-attackTrace.castAt
  local why = attackTrace.why
  if attackTrace.castAt == 0 or idle < 2300 or not why or now-why.at > 300 then return end
  local key = why.kind
  if key == attackTrace.loggedKey and now-attackTrace.loggedAt < 3000 then return end
  attackTrace.loggedKey, attackTrace.loggedAt = key, now
  local lines = {tostring(why.detail or '')}
  if why.explain then
    local ok, result = pcall(why.explain)
    if ok and type(result) == 'table' then lines = result
    elseif ok and result then lines = {tostring(result)} end
  end
  -- Console detail is capped at 180 characters, so long explanations go in several entries.
  pcall(RinoConsole.log, 'action', 'AttackBot', 'sin lanzar hace '..idle..' ms: '..why.kind, lines[1] or '')
  for i = 2, math.min(#lines, 9) do pcall(RinoConsole.log, 'action', 'AttackBot', '  ...continua', lines[i]) end
end

-- Every ~30 s: the real spacing between casts.
local function traceIntervals()
  local ring = attackTrace.intervals
  if #ring < 5 or now-attackTrace.summaryAt < 30000 or not (RinoConsole and RinoConsole.valid and RinoConsole.valid()) then return end
  attackTrace.summaryAt = now
  local sorted, total = {}, 0
  for i, v in ipairs(ring) do sorted[i] = v; total = total+v end
  table.sort(sorted)
  pcall(RinoConsole.log, 'action', 'AttackBot', 'intervalo entre lanzamientos (ultimos '..#ring..')',
    'minimo '..sorted[1]..' ms | mediana '..sorted[math.ceil(#sorted/2)]..' ms | maximo '..sorted[#sorted]..' ms | media '..math.floor(total/#ring)..' ms')
  -- Real attack-group length (as the server sends it) and the delay between sending a
  -- spell and the server's group packet. That delay is added to every cooldown wait.
  local parts = {}
  for duration, times in pairs(attackTrace.groupDurations) do parts[#parts+1] = duration..' ms x'..times end
  table.sort(parts)
  local acks, ackText = {}, 'sin datos'
  for i, v in ipairs(attackTrace.acks) do acks[i] = v end
  table.sort(acks)
  if #acks > 0 then
    ackText = 'minimo '..acks[1]..' | mediana '..acks[math.ceil(#acks/2)]..' | maximo '..acks[#acks]..' ms ('..#acks..' muestras)'
  end
  local ping = ApiCompat and ApiCompat.ping and ApiCompat.ping() or 0
  pcall(RinoConsole.log, 'action', 'AttackBot', 'cooldown del grupo de ataque y respuesta del servidor',
    'duracion recibida: '..(#parts > 0 and table.concat(parts, ', ') or 'ninguna')..' | respuesta tras enviar: '..ackText..' | ping '..ping..' ms')
  pcall(RinoConsole.log, 'action', 'AttackBot', 'compensacion del ping: '..(attackTrace.compOff and 'DESACTIVADA' or
    (now < attackTrace.compOffUntil and 'en pausa' or 'activa')),
    'compensados '..attackTrace.compApplied..' | envios compensados sin respuesta '..attackTrace.compMisses..' | eventos '..
    attackTrace.events.spell..' hechizo / '..attackTrace.events.group..' grupo')
  local others = {}
  for key, times in pairs(attackTrace.otherGroups) do others[#others+1] = key..' ms x'..times end
  if #others > 0 then
    table.sort(others)
    pcall(RinoConsole.log, 'action', 'AttackBot', 'otros grupos de cooldown (grupo:duracion)', table.concat(others, ' | '))
  end
end

-- Pull support (change 209): who stayed away (history), the last cast and what it counted
-- (pending), and a pause after the server refused a chain pull because of a boss.
local pullState = {history={}, pending=nil, bossUntil=-math.huge, noteAt=-3000}

local function confirmAttackBotSpell(words, speech)
  local pending = clientPendingAcks[words]
  local recent = pending and now-pending.at <= 2000
  local duplicate = recent and pending.confirmed and (not speech or not pending.speech)
  if recent then
    pending.confirmed = true
    if speech then pending.speech = true end
  end
  -- A confirmed pull: the monsters it counted are pulled until the effect ends.
  local pull = pullState.pending
  if pull and pull.words == words and now-pull.at <= 2000 then
    pullState.pending = nil
    catalog.markPulled(pullState.history, pull.ids, now+pull.duration)
  end
  if not duplicate and AttackRotation then
    rotationRuntime = rotationRuntime or AttackRotation.newRuntime()
    AttackRotation.confirm(rotationRuntime, words, now, currentSettings.selectedVocation,
      recent and pending.harmony or nil)
  end
end

-- Healing (2) and support (3) cooldowns never apply to damage spells. Groups are learned from
-- the packets that arrive right after a spell is said, and a heal or buff cast by another module
-- a few ms later lands in that window. Unfiltered, every heal froze the damage spells for 769 ms
-- (group 2) and every buff for 1538 ms (group 3): casts ~2.4 s apart instead of ~1.6 s.
local function isKnownDamageSpell(words)
  local spec = AttackRotation and AttackRotation.spells and AttackRotation.spells[words]
  if spec then return not spec.support end
  local data = catalog.find(words)
  return data ~= nil and not data.support
end

local function attackClientSpellInfo(words)
  local cooldowns = modules.game_cooldown
  if not currentSettings.ClientCooldowns or not currentSettings.Cooldown or
    type(cooldowns.isCooldownIconActive) ~= "function" or
    type(cooldowns.isGroupCooldownIconActive) ~= "function" or g_game.getClientVersion() < 960 then return nil end
  words = catalog.normalize(words)
  local data = clientSpellCache[words]
  if not data and getSpellData then
    data = getSpellData(words)
    if type(data) == "table" then clientSpellCache[words] = data else data = nil end
  end
  -- Prefer packets observed after confirmed own spell speech. vlib's learned
  -- IDs remain useful before this AttackBot session has seen the first cast.
  local observed = clientLearnedSpells[words]
  local learned = vBot and vBot.customCooldowns and vBot.customCooldowns[words]
  local id = tonumber(observed and observed.id or learned and learned.id or data and data.id)
  if not id or id <= 0 then return nil end
  local groups, durations, secondary = {}, {}, false
  if observed and observed.group then
    for groupId,duration in pairs(observed.group) do groups[groupId] = true;durations[groupId]=tonumber(duration) end
  else
    for groupId,duration in pairs(data and data.group or {}) do groups[groupId] = true;durations[groupId]=tonumber(duration) end
    for groupId,duration in pairs(learned and learned.group or {}) do groups[groupId] = true;durations[groupId]=tonumber(duration) or durations[groupId] end
  end
  if isKnownDamageSpell(words) then
    for groupId in pairs(groups) do
      local numeric = tonumber(groupId)
      if numeric == 2 or numeric == 3 then groups[groupId] = nil;durations[groupId] = nil end
    end
  end
  for groupId in pairs(groups) do
    if tonumber(groupId) and tonumber(groupId) > 3 then secondary = true end
  end
  return {words=words, id=id, group=groups, durations=durations, secondary=secondary,
    duration=observed and observed.duration,
    level=tonumber(data and data.level) or 0, mana=tonumber(data and data.mana) or 0,
    range=type(data)=="table" and data.needTarget and tonumber(data.range) or nil,
    requirements=data~=nil and not (learned and data.level==1 and data.mana==1)}
end

clientCooldownRelevant=function(isGroup,id)
  -- Healing-only icons do not trigger extra combat scans. The global attack
  -- exhaust also matters for runes and formulas with unknown individual IDs.
  if isGroup and id==1 then return true end
  for _,entry in ipairs(currentSettings.attackTable or{})do
    if entry.enabled and (entry.itemId or 0)<=100 then
      local info=attackClientSpellInfo(entry.spell)
      if info and (not isGroup and info.id==id or isGroup and (info.group[id]or info.group[tostring(id)]))then return true end
    end
  end
  return false
end

local function attackClientSpellWait(info)
  local cooldowns = modules.game_cooldown
  local wait=math.max(0,(clientCastPending[info.words]or 0)-now,clientSendReadyAt-now,
    clientCooldownWait(clientSpellReadyAt,info.id,cooldowns.isCooldownIconActive(info.id)))
  for groupId in pairs(info.group)do
    groupId=tonumber(groupId)
    if groupId then wait=math.max(wait,attackClientGroupWait(groupId))end
  end
  return wait
end

local function attackSpellReady(words, forceCooldown)
  local info = attackClientSpellInfo(words)
  if info then
    if currentSettings.ignoreMana and (level() < info.level or mana() < info.mana) then return false end
    return attackClientSpellWait(info) == 0
  end
  return canCast(words, not currentSettings.ignoreMana, not forceCooldown and not currentSettings.Cooldown)
end

local function setThorniaSpellAim(position)
  g_game.setNextSpellAimPosition(position, 1)
end

local function spellAimSetter(words)
  if HelperClient and HelperClient.id == "thornia" and type(g_game.setNextSpellAimPosition) == "function" then
    -- Thornia backports position spells while keeping client version 1100.
    local info = getSpellData(words)
    -- Grenade keeps needTarget=true in Thornia's legacy spell table, but the
    -- client exposes the same explicit position override used by its Barrages.
    if info and (info.needPosition or catalog.normalize(info.words)=='exevo tempo mas san')then return setThorniaSpellAim end
  end
  if type(g_game.setNextTalkAim) == "function" and g_game.getClientVersion() >= 1525 then
    return g_game.setNextTalkAim
  end
end

local legacySpellAlignment
function executeAttackBotAction(categoryOrPos, idOrFormula, cooldown, aimPosition)
  legacySpellAlignment=nil
  cooldown = cooldown or 0
  if categoryOrPos == 4 or categoryOrPos == 5 or categoryOrPos == 6 or categoryOrPos == 1 then
    local data = catalog.find(idOrFormula)
    local setAim = (aimPosition or data and data.words == "exevo tempo mas san") and spellAimSetter(idOrFormula)
    if data and data.words == "exevo tempo mas san" then
      local caster = pos()
      if not aimPosition and setAim then
        aimPosition = {x=caster.x, y=caster.y, z=caster.z}
      end
      -- Recheck against the current position, including casts selected before
      -- a player step. Unaimed speech cannot guarantee a nearby explosion.
      if not catalog.grenadeAimAllowed(caster, aimPosition) then return false end
    end
    local nativeInfo = attackClientSpellInfo(idOrFormula)
    if nativeInfo and not attackSpellReady(idOrFormula) then return false end
    local function sendSpell()
      noteCast(nativeInfo and (nativeInfo.group[1] or nativeInfo.group['1']) and true or false)
      if nativeInfo then
        -- Wait briefly for the server response instead of spamming failed casts.
        clientCastPending[nativeInfo.words] = now+500
        clientSendReadyAt=now+200
        clientPendingAcks[nativeInfo.words] = {id=nativeInfo.id, at=now, harmony=rotationRuntime and rotationRuntime.harmony}
        cast(idOrFormula)
      else
        cast(idOrFormula, cooldown)
      end
    end
    if aimPosition then
      -- Never leave an aim pending when cast() skips a cooldown or throws.
      local words = catalog.normalize(idOrFormula)
      local recorded = SpellCastTable and SpellCastTable[words]
      if not nativeInfo and cooldown >= 100 and recorded and recorded.d == cooldown and now-recorded.t < cooldown then return false end
      if not setAim then
        if AureraSpellCompat and AureraSpellCompat.canCastAt(idOrFormula,aimPosition) then
          if data then catalogAttempts[data.words] = now end
          sendSpell()
          return true
        end
        return false
      end
      if data then catalogAttempts[data.words] = now end
      local ok, err = pcall(function()
        setAim({x=aimPosition.x, y=aimPosition.y, z=aimPosition.z})
        sendSpell()
      end)
      -- This is the same invalid-position sentinel the native sender resets to.
      pcall(setAim, {x=65535, y=65535, z=255})
      if not ok then print("[AttackBot] No se pudo apuntar " .. words .. ": " .. tostring(err)) end
      return ok
    end
    if data then catalogAttempts[data.words] = now end
    sendSpell()
  elseif categoryOrPos == 3 then
    noteCast()
    if currentSettings.OldSchool then
      local item = findItem(idOrFormula)
      if item then
        useWith(item, target())
      end
    else
      useWith(idOrFormula, target())
    end
  end
end

-- Native spell speech confirms cooldowns for shared groups missing from older
-- client SpellInfo tables. Failed attempts only receive a short retry throttle.
onTalk(function(name, level, mode, text)
  if name ~= player:getName() then return end
  local words = catalog.normalize(text)
  -- Sorcerer elemental stance (change 244): uteta flam / vis / mort sets it; it persists.
  local stanceWord = words:match('^uteta (%a+)$')
  if (stanceWord == 'flam' or stanceWord == 'vis' or stanceWord == 'mort') and type(storage) == 'table' and
    storage.sorcererStance ~= stanceWord then
    storage.sorcererStance = stanceWord
    if rotationRuntime then rotationRuntime.stanceCharge = 0 end
    if RinoConsole and RinoConsole.valid and RinoConsole.valid() then
      pcall(RinoConsole.log, 'action', 'AttackBot', 'Postura elemental: ' ..
        ({flam = 'fuego', vis = 'energia', mort = 'muerte'})[stanceWord], words)
    end
  end
  -- Custom clients can report spell speech in a different talk mode. Only
  -- accept known formulas or a spell we actually sent, never ordinary chat.
  if mode ~= 44 and not (AttackRotation and AttackRotation.spells[words] or
    catalog.find(words) or clientPendingAcks[words]) then return end
  clientLastSpell, clientLastSpellAt, clientLastSpellIcon = words, now, false
  clientCastPending[clientLastSpell] = now+100
  local observed = clientLearnedSpells[clientLastSpell]
  clientLearnedSpells[clientLastSpell] = observed or {}
  clientLearnedSpells[clientLastSpell].refreshGroups = true
  confirmAttackBotSpell(clientLastSpell, true)
  local data = catalog.find(text)
  if data and data.secondary then catalogSecondary[data.secondary] = now end
  if data and data.words=='utevo grav san' then empowermentReadyAt = math.max(empowermentReadyAt, now+32000) end
end)

if onSpellCooldown then
  onSpellCooldown(function(iconId, duration)
    observeClientCooldown(clientSpellReadyAt,iconId,duration)
    -- An individual icon with the exact ID of our pending cast confirms it
    -- even if spell speech is missing. Group icons alone cannot identify it.
    for words, pending in pairs(clientPendingAcks) do
      if now-pending.at > 2000 then
        clientPendingAcks[words] = nil
      elseif pending.id == iconId and duration > 0 and not pending.confirmed then
        confirmAttackBotSpell(words, false)
      end
      if pending.id == iconId and duration > 0 and now-pending.at<=250 then
        local observed=clientLearnedSpells[words] or {}
        observed.id=iconId;observed.duration=duration
        clientLearnedSpells[words]=observed
      end
    end
    if clientLastSpell and not clientLastSpellIcon and now-clientLastSpellAt <= 250 and duration > 0 then
      local observed=clientLearnedSpells[clientLastSpell]
      local native=getSpellData and getSpellData(clientLastSpell)
      local expected=tonumber(observed.id or type(native)=='table' and native.id)
      -- Monk spenders may send several shortened builder icons. They must
      -- never be mistaken for the spender's ID or its original cooldown.
      if not expected or expected==iconId then
        observed.id=iconId;observed.duration=duration
        clientLastSpellIcon = true
      end
    end
    if iconId == 268 then empowermentReadyAt = math.max(empowermentReadyAt, now+math.max(32000, duration)) end
  end)
end
if onGroupSpellCooldown then
  onGroupSpellCooldown(function(groupId, duration)
    observeClientCooldown(clientGroupReadyAt,groupId,duration)
    if clientLastSpell and now-clientLastSpellAt <= 250 and duration > 0 then
      local observed = clientLearnedSpells[clientLastSpell]
      if observed.refreshGroups then observed.group={};observed.refreshGroups=nil end
      observed.group = observed.group or {}
      observed.group[groupId] = duration
    end
    if groupId == 1 then attackGroupReadyAt = now+duration end
  end)
end

local function readCatalogHarmony()
  -- Aurera exposes the same counter as getHarmonies; Mythic calls it getHarmony.
  local reader = player and (type(player.getHarmony) == "function" and player.getHarmony or
    type(player.getHarmonies) == "function" and player.getHarmonies)
  if not reader then
    rotationRuntime=rotationRuntime or AttackRotation and AttackRotation.newRuntime()
    return rotationRuntime and AttackRotation.readHarmony(rotationRuntime,now) or nil
  end
  local ok, value = pcall(reader, player)
  local native=ok and tonumber(value) or nil
  if AttackRotation then
    rotationRuntime=rotationRuntime or AttackRotation.newRuntime()
    return AttackRotation.readHarmony(rotationRuntime,now,native)
  end
  return native
end

local function attackCatalogState(words)
  local info = attackClientSpellInfo(words)
  return {now=now, level=level(), mana=mana(), harmony=readCatalogHarmony(),
    -- A native group table remains authoritative when it has no secondary group.
    secondary=catalogSecondary, attempts=catalogAttempts, nativeSecondary=info~=nil}
end

catalogActor = function(creature, cycle)
  local id = creature:getId()
  if cycle and cycle.actors[id] then return cycle.actors[id] end
  local monster = creature:isMonster()
  local isPlayer = creature:isPlayer()
  local actor = {id=id, name=creature:getName(), pos=creature:getPosition(),
    hp=creature:getHealthPercent(), monster=monster, player=isPlayer,
    summon=g_game.getClientVersion() >= 960 and monster and creature:getType() >= 3,
    unsafePlayer=isPlayer and not isAttackBotFriendlyPlayer(creature, cycle)}
  if cycle then cycle.actors[id] = actor end
  return actor
end

local function canAimDirectionalSpells(follow)
  if not currentSettings.Rotate or AttackAlignment.isManual() then return false end
  if follow and follow.active then return follow.ready == true end
  local explorer = CaveBot and CaveBot.AutoExplorer
  return explorer and explorer.isOn and explorer.isOn() or
    CaveBot and CaveBot.isOn and CaveBot.isOn()
end

local function prepareCatalogAttack(entry, autoAim)
  local model = catalog.models[entry.pattern]
  if not model or not model.directional or not autoAim then return true end
  local creature = target()
  if not creature or not TargetBot or not TargetBot.Creature then return true end
  if model.beam and TargetBot.Creature.alignAndFace then
    return TargetBot.Creature.alignAndFace(creature, {
      desiredRange=math.min(distanceFromPlayer(creature:getPosition()), model.beam),
      maxRange=model.beam, maxPath=10}) == true
  end
  if TargetBot.Creature.faceCreature then return TargetBot.Creature.faceCreature(creature) == true end
  return true
end

local function evaluateCatalogAttack(entry, cycle)
  local creature = target()
  if not creature then return 0, false end
  local direction = player:getDirection()
  local cached = cycle and cycle.evaluations[entry]
  if cached and cached.direction == direction then return cached.amount, cached.unsafe, cached.aim end
  local actors = cycle and cycle.scene or catalog.isDivineGrenade(entry) and grenadeScene or nil
  if not actors then
    actors = {}
    for _, spec in pairs(attackSpectators(cycle)) do
      if spec ~= player then table.insert(actors, catalogActor(spec, cycle)) end
    end
    if cycle then cycle.scene = actors end
  end
  if catalog.isBarrage(entry) or catalog.isDivineGrenade(entry) then
    local function canAim(position)
      local key = position.x..":"..position.y..":"..position.z
      if cycle and cycle.aimable[key] ~= nil then return cycle.aimable[key] end
      local tile = g_map.getTile(position)
      local allowed = tile and tile:getGround() and tile:canShoot() or false
      if cycle then cycle.aimable[key] = allowed end
      return allowed
    end
    if not spellAimSetter(entry.spell) then
      if AureraSpellCompat and AureraSpellCompat.supportsTargetFallback(entry.spell) then
        local amount,unsafe,aim=AureraSpellCompat.evaluateTarget(entry,pos(),catalogActor(creature,cycle),
          actors,currentSettings.PvpSafe,canAim)
        if cycle then cycle.evaluations[entry]={direction=direction,amount=amount,unsafe=unsafe,aim=aim} end
        return amount,unsafe,aim
      end
      return 0,false
    end
    local best
    if catalog.isDivineGrenade(entry) then
      best = catalog.bestGrenade(entry, pos(), catalogActor(creature, cycle), actors,
        currentSettings.PvpSafe, grenadeHistory, now, canAim)
    else
      best = catalog.bestBarrage(entry, pos(), catalogActor(creature, cycle), actors,
        currentSettings.PvpSafe, canAim)
    end
    local amount, aim = best and best.amount or 0, best and best.pos or nil
    if cycle then cycle.evaluations[entry] = {direction=direction,amount=amount,unsafe=false,aim=aim} end
    return amount, false, aim
  end
  local amount, unsafe = catalog.evaluate(entry, pos(), catalogActor(creature, cycle), actors,
    direction, currentSettings.PvpSafe)
  if cycle then cycle.evaluations[entry] = {direction=direction,amount=amount,unsafe=unsafe} end
  return amount, unsafe
end

local function attackEntryMatchesTarget(entry, creature, ignoreNames)
  if not creature then return false end
  local hp = creature:getHealthPercent()
  if hp < entry.minHp or hp > entry.maxHp then return false end
  if ignoreNames or type(entry.monsters) ~= "table" or #entry.monsters == 0 then return true end
  return table.find(entry.monsters, creature:getName():lower(), true) and true or false
end

local function prepareDirectionalAttack(entry, bestDir, bestSide, follow, ignoreNames)
  local pattern = entry.pattern
  if entry.patternCategory ~= 4 or (pattern ~= 2 and pattern < 6) then return true end
  if follow and follow.active then
    -- The bounded planner owns Follow positioning; legacy spells only turn.
    if bestDir~=nil then
      if bestDir~=player:getDirection() then AttackAlignment.face(bestDir) end
      return bestDir==player:getDirection()
    end
    return true
  end

  if entry.pattern == 6 or entry.pattern == 7 then
    local creature = target()
    if not attackEntryMatchesTarget(entry, creature, ignoreNames) then return true end
    if not TargetBot or not TargetBot.Creature or not TargetBot.Creature.alignAndFace then return true end

    local beamRange = entry.pattern == 6 and 5 or 7
    local currentRange = distanceFromPlayer(creature:getPosition())
    -- The legacy dispatcher also keeps a fixed start for this attempted beam.
    local here=pos();local key=tostring(creature:getId())..':'..entry.spell
    if not legacySpellAlignment or legacySpellAlignment.key~=key or legacySpellAlignment.origin.z~=here.z then
      legacySpellAlignment={key=key,origin={x=here.x,y=here.y,z=here.z},last={x=here.x,y=here.y,z=here.z},steps=0,untilAt=now+2000}
    end
    local hold=legacySpellAlignment
    hold.steps=hold.steps+math.max(math.abs(here.x-hold.last.x),math.abs(here.y-hold.last.y))
    hold.last={x=here.x,y=here.y,z=here.z}
    if hold.steps>=2 or now>hold.untilAt then return TargetBot.Creature.faceWithoutMoving(creature)==true end
    local ready = TargetBot.Creature.alignAndFace(creature, {
      desiredRange = math.min(currentRange, beamRange),
      maxRange = beamRange,
      maxPath = 2-hold.steps,
      maxDistanceFrom = {hold.origin,2}
    })
    return ready == true
  end

  local creature = target()
  if not creature or not TargetBot or not TargetBot.Creature then return true end
  if ignoreNames and TargetBot.Creature.faceCreature then
    local ready = TargetBot.Creature.faceCreature(creature)
    return ready == true
  end
  if bestDir and bestSide > 0 and TargetBot.Creature.faceDirection then
    local ready = TargetBot.Creature.faceDirection(creature, bestDir)
    return ready == true
  end
  if TargetBot.Creature.faceCreature then
    local ready = TargetBot.Creature.faceCreature(creature)
    return ready == true
  end
  return true
end

-- A support cast uses group 3, so it can fit between two attack-group casts.
-- Require an attack which can benefit soon, rather than spending the field on
-- an empty/disabled rotation or when every useful attack is still cooling down.
local function hasEmpowermentAttack(cycle)
  local creature = target()
  local groupWait=clientCooldownMode() and attackClientGroupWait(1)or
    (modules.game_cooldown.isGroupCooldownIconActive(1)and math.max(0,attackGroupReadyAt>now and attackGroupReadyAt-now or 2000)or 0)
  for _, child in ipairs(attackEntries(cycle)) do
    local entry = child.params
    if entry.enabled and entry.category ~= 4 and not catalog.isDivineEmpowerment(entry) and
      catalog.allowed(entry, currentSettings.selectedVocation) and manapercent() >= entry.mana and
      (entry.itemId <= 100 or not currentSettings.Visible or findItem(entry.itemId)) then
      local data = catalog.find(entry.spell)
      local nativeData = entry.itemId <= 100 and getSpellData and getSpellData(entry.spell)
      local attackMana = tonumber(nativeData and nativeData.mana or data and data.mana) or 0
      local recorded = SpellCastTable and SpellCastTable[catalog.normalize(entry.spell)]
      local nativeInfo = entry.itemId <= 100 and attackClientSpellInfo(entry.spell)
      local spellWait = nativeInfo and attackClientSpellWait(nativeInfo) or
        currentSettings.Cooldown and recorded and math.max(0, recorded.t+recorded.d-now) or 0
      local wait = math.max(groupWait, spellWait)
      -- Leave a small margin before the 5s field expires; a grenade needs its
      -- additional 3s fuse to land inside the same window.
      local impact = wait+(data and data.delayed or 0)
      if wait <= 2000 and impact < 4800 and mana() >= 500+attackMana and
        (not currentSettings.ignoreMana or not data or level() >= data.level and mana() >= data.mana) then
        local amount, unsafe = 0, false
        if entry.category == 6 then
          amount, unsafe = evaluateCatalogAttack(entry, cycle)
        elseif entry.category == 5 then
          local pCat = entry.patternCategory
          local pattern = spellPatterns[pCat] and spellPatterns[pCat][entry.pattern]
          if pattern then
            local safe = currentSettings.PvpSafe and pattern[2] or false
            amount = getMonstersInArea(5, pos(), pattern[1], entry.minHp, entry.maxHp, safe, entry.monsters, cycle)
          end
        elseif (entry.category == 1 or entry.category == 3) and
          distanceFromPlayer(creature:getPosition()) <= entry.pattern then
          amount = getMonstersInArea(entry.category, nil, nil, entry.minHp, entry.maxHp, false, entry.monsters, cycle)
        elseif entry.category == 2 then
          local pattern = spellPatterns[entry.patternCategory] and spellPatterns[entry.patternCategory][entry.pattern]
          if pattern then
            local tile = getBestTileByPattern(pattern[1], entry.minHp, entry.maxHp,
              currentSettings.PvpSafe and pattern[2] or false, entry.monsters, cycle)
            amount = tile and tile.amount or 0
          end
        end
        if not unsafe and (entry.orMore and amount >= entry.count or not entry.orMore and amount == entry.count) then
          return true
        end
      end
    end
  end
  return false
end

local function tryDivineEmpowerment(cycle)
  local creature = target()
  local nativeInfo = attackClientSpellInfo("utevo grav san")
  if not creature or not creature:isMonster() or not creature:canShoot() or
    (not nativeInfo and now < empowermentReadyAt) or attackClientGroupWait(3)>0 or
    (not nativeInfo and modules.game_cooldown.isCooldownIconActive and modules.game_cooldown.isCooldownIconActive(268)) or
    (currentSettings.BlackListSafe and isBlackListedPlayerInRange(currentSettings.AntiRsRange)) or
    (currentSettings.Kills and killsToRs() <= currentSettings.KillsAmount) then return false end
  for _, child in ipairs(attackEntries(cycle)) do
    local entry = child.params
    if entry.enabled and catalog.isDivineEmpowerment(entry) and
      catalog.allowed(entry, currentSettings.selectedVocation) and manapercent() >= entry.mana and
      mana() >= catalog.find(entry.spell).mana and catalog.ready(entry, currentSettings, attackCatalogState(entry.spell)) and
      attackSpellReady(entry.spell, true) then
      local amount = catalog.evaluateEmpowerment(entry, pos(), grenadeScene or {}, grenadeHistory, now)
      if (entry.orMore and amount >= entry.count or not entry.orMore and amount == entry.count) and
        hasEmpowermentAttack(cycle) then
        executeAttackBotAction(6, entry.spell, math.max(32000, entry.cooldown))
        return true
      end
    end
  end
  return false
end

local function tryMonkSupport(entries,origin,targetActor,actors,context)
  local harmony=context.harmony
  if harmony==nil or harmony>=5 or attackClientGroupWait(3)>0 then return false end
  local support,spenders=nil,{}
  for _,entry in ipairs(entries) do
    if entry.enabled then
      if catalog.normalize(entry.spell)=="utamo tio" then support=entry end
      if AttackRotation.find(entry).harmony=="spender" then spenders[#spenders+1]=entry end
    end
  end
  if not support or #spenders==0 or manapercent()<support.mana then return false end
  local count=0
  for _,actor in ipairs(actors) do
    if actor.monster and not actor.summon and actor.hp>0 and catalog.distance(origin,actor.pos)<=3 then count=count+1 end
  end
  if not (support.orMore and count>=support.count or not support.orMore and count==support.count) then return false end
  rotationRuntime=rotationRuntime or AttackRotation.newRuntime()
  local spec=AttackRotation.find(support)
  local nativeInfo=attackClientSpellInfo(support.spell)
  if mana()<(nativeInfo and nativeInfo.requirements and nativeInfo.mana or spec.mana) or level()<(nativeInfo and nativeInfo.requirements and nativeInfo.level or spec.level) or
    not AttackRotation.ready(rotationRuntime,support,now,false,nativeInfo~=nil) or not attackSpellReady(support.spell,true) then return false end

  -- The buff fills Harmony and resets spenders. Use it where a configured
  -- spender can actually connect, with enough mana left for that follow-up.
  local followup={}
  for key,value in pairs(context) do followup[key]=value end
  followup.harmony=5
  followup.timing=function(entry,spender)
    local info=attackClientSpellInfo(entry.spell)
    local spellLevel=info and info.requirements and info.level or spender.level
    local spellMana=info and info.requirements and info.mana or spender.mana
    local supportMana=nativeInfo and nativeInfo.requirements and nativeInfo.mana or spec.mana
    if level()<spellLevel or mana()<supportMana+spellMana or manapercent()<entry.mana then return nil end
    return {wait=0,ready=true,range=context.useNativeMonkRange and info and info.range or nil}
  end
  if not AttackRotation.rank(spenders,origin,targetActor,actors,spellPatterns,followup)[1] then return false end
  if harmony==4 then
    local ready=AttackRotation.rank(entries,origin,targetActor,actors,spellPatterns,context)[1]
    if ready and ready.spec.harmony then return false end
  end
  AttackRotation.attempt(rotationRuntime,support.spell,now)
  executeAttackBotAction(4,support.spell,support.cooldown)
  return true
end

-- Threats to allies (missiles, health, Navi reports) and learned running-away health.
dofile('/vBot/party_threat.lua')
local challengeNoteAt,chivalrousAt=-3000,-math.huge
local function challengeEntry()
  if not currentSettings.enabled or currentSettings.pvpMode then return nil end
  if currentSettings.selectedVocation~='Knight' and currentSettings.selectedVocation~='Personalizado' then return nil end
  local vocation=HelperClientCompat.baseVocation((HelperClientCompat.selfVocation and HelperClientCompat.selfVocation() or player:getVocation()))
  if vocation~=1 and vocation~=11 then return nil end
  for _,entry in ipairs(currentSettings.attackTable) do
    if entry.enabled and catalog.isChallenge(entry) then return entry end
  end
end

function AttackBot.handlesChallenge()
  return challengeEntry()~=nil
end

local function tryKnightChallenge(cycle,creature)
  local entry=challengeEntry()
  if not entry or creature and not creature:isMonster() or manapercent()<entry.mana or attackClientGroupWait(3)>0 or
    (currentSettings.BlackListSafe and isBlackListedPlayerInRange(currentSettings.AntiRsRange)) or
    (currentSettings.Kills and killsToRs()<=currentSettings.KillsAmount) then return false end

  local data=catalog.find(entry.spell)
  local native=clientSpellCache[data.words] or getSpellData(data.words)
  -- vlib synthesizes level/mana=1 for spells it only learned from a cooldown icon.
  if type(native)=='table' and (native.level~=1 or native.mana~=1) then
    clientSpellCache[data.words]=native
  else
    native=data
  end
  if level()<(tonumber(native.level) or data.level) or mana()<(tonumber(native.mana) or data.mana) or
    not attackSpellReady(entry.spell,true) then return false end

  local actors,monsters,byId={}, {}, {}
  for _,spec in pairs(attackSpectators(cycle)) do
    if spec~=player then
      local actor=catalogActor(spec,cycle)
      actor.party=spec:isPlayer() and not spec:isLocalPlayer() and
        (spec:isPartyMember() or PartyThreat~=nil and PartyThreat.isAlly(spec))
      if actor.monster then actor.shootable=spec:canShoot() end
      actors[#actors+1]=actor;byId[actor.id]=actor
      if actor.monster and not actor.summon then monsters[#monsters+1]=actor end
    end
  end
  local here=pos()
  if PartyThreat then PartyThreat.watchMelee(monsters,here) end
  local ids,party=catalog.challengeScene(entry,here,actors)
  if #ids==0 or (entry.orMore and #ids<entry.count or not entry.orMore and #ids~=entry.count) then return false end

  local rotation=AttackRotation
  rotationRuntime=rotationRuntime or rotation.newRuntime()
  local reason
  local wanted=rotation.challengeSelect(rotationRuntime,ids,now,function(id,challengedAt)
    local actor=byId[id]
    -- A monster about to run away: its learned running-away health (+5), else 10%.
    local flee=actor and PartyThreat and PartyThreat.fleeHealth(actor.name)
    if actor and not challengedAt and (actor.hp or 100)<=(flee and flee+5 or 10) then
      reason=reason or (actor.name..' va a huir');return true
    end
    -- With allies: only a monster hitting an ally, also after its last challenge.
    local threat=party and PartyThreat and PartyThreat.get(id,challengedAt and challengedAt+300,true) or nil
    if threat then reason=reason or ((actor and actor.name or 'monstruo')..' ataca a '..tostring(threat.ally)..' ('..threat.source..')') end
    return threat~=nil
  end)
  local info=attackClientSpellInfo(entry.spell)
  if #wanted==0 or not rotation.ready(rotationRuntime,entry,now,info and info.secondary,info~=nil) then return false end
  rotation.attemptChallenge(rotationRuntime,ids,now)
  if now-challengeNoteAt>=3000 and RinoConsole and RinoConsole.valid and RinoConsole.valid() then
    challengeNoteAt=now
    pcall(RinoConsole.log,'action','AttackBot','Exeta Res: '..tostring(reason),#ids..' monstruo(s) al lado')
  end
  return executeAttackBotAction(4,entry.spell,entry.cooldown)~=false
end

-- Chivalrous Challenge (exeta amp res) with allies near: only monsters out of the Challenge area
-- that hit an ally. Alone it keeps the plain count. Returns the filter for catalog.pullScene
-- (nil: no filter); the rule's names, health and range still apply on top of it.
local function chivalrousFilter(actors)
  if not PartyThreat then return nil end
  local here=pos()
  local monsters,allies,party={}, {}, false
  for _,actor in ipairs(actors) do
    if actor.monster and not actor.summon and (actor.hp or 0)>0 then monsters[#monsters+1]=actor
    elseif actor.ally and actor.pos then
      allies[#allies+1]=actor
      if catalog.distance(here,actor.pos)<=6 then party=true end
    end
  end
  if not party then return nil end
  PartyThreat.scanAdjacent(monsters,allies,here)
  return function(actor) return PartyThreat.get(actor.id,chivalrousAt+300)~=nil end
end
-- Spectators for the other support rows, with allies marked (as before change 209).
local function supportActors(cycle)
  local actors={}
  for _,creature in pairs(attackSpectators(cycle)) do
    if creature~=player then
      local actor=catalogActor(creature,cycle)
      if actor.player then actor.ally=PartyThreat~=nil and PartyThreat.isAlly(creature) end
      actors[#actors+1]=actor
    end
  end
  return actors
end
-- The same for the pull rows, plus line of sight for monsters (the spells need it). Copies,
-- so the shared per-cycle actors of the other rules stay as they were.
local function pullActors(cycle)
  if cycle.pullActors then return cycle.pullActors end
  local actors={}
  for _,creature in pairs(attackSpectators(cycle)) do
    if creature~=player then
      local actor={}
      for key,value in pairs(catalogActor(creature,cycle)) do actor[key]=value end
      if actor.player then actor.ally=PartyThreat~=nil and PartyThreat.isAlly(creature) end
      if actor.monster then actor.shootable=not creature.canShoot or creature:canShoot() end
      actors[#actors+1]=actor
    end
  end
  cycle.pullActors=actors
  return actors
end

-- Pull support (change 209): exori mas res (Monk), exana amp res (Paladin), exeta amp res
-- (Knight). Cast when enough monsters stay away without coming closer or run away, never
-- for monsters next to you or already pulled. Balanced Brawl hits a half circle in front:
-- the facings it may use are the current one and, when the bot may turn for directional
-- spells (Rotate, CaveBot/Explorer or a ready Follow, nothing manual, Antitrap idle), the
-- other three; a walking Monk turns and casts in the same tick (change 126).
local function pullDirections()
  local facing=catalog.cardinal(player:getDirection()) or 0
  local result={facing}
  local follow=ComboFollowCombat and ComboFollowCombat.getState and ComboFollowCombat.getState()
  local antitrap=TargetBot and TargetBot.Antitrap
  if canAimDirectionalSpells(follow) and AttackAlignment.canFace() and
    (not player:isWalking() or currentSettings.selectedVocation=='Monk') and
    not (antitrap and antitrap.ownsMovement and antitrap.ownsMovement()) and
    (type(turn)=='function' or type(g_game.turn)=='function') then
    for direction=0,3 do if direction~=facing then result[#result+1]=direction end end
  end
  return result
end
local function tryPullEntry(entry,cycle)
  local data=catalog.isPull(entry)
  if not data or data.rangedOnly and now<pullState.bossUntil then return false end
  local nativeInfo=attackClientSpellInfo(entry.spell)
  if currentSettings.ignoreMana and (level()<(nativeInfo and nativeInfo.requirements and nativeInfo.level or data.level) or
    mana()<(nativeInfo and nativeInfo.requirements and nativeInfo.mana or data.mana)) then return false end
  rotationRuntime=rotationRuntime or AttackRotation.newRuntime()
  if not AttackRotation.ready(rotationRuntime,entry,now,nativeInfo and nativeInfo.secondary,nativeInfo~=nil) or
    not attackSpellReady(entry.spell,true) then return false end
  local actors=pullActors(cycle)
  local filter=data.words=='exeta amp res' and chivalrousFilter(actors) or nil
  -- Change 284: a monster with no free tile toward a player cannot come closer anyway.
  local function free(p)
    local tile=g_map and g_map.getTile and g_map.getTile(p)
    if not tile then return true end -- unknown tile: as before
    local ok,walkable=pcall(function() return tile:isWalkable(false) end)
    return not ok or walkable==true
  end
  local amount,ids,direction=catalog.pullScene(entry,pos(),actors,pullState.history,now,
    data.pullArea and pullDirections() or nil,{filter=filter,free=free,fleeLimit=function(name)
      local learned=PartyThreat and PartyThreat.fleeHealth(name)
      return learned and learned+5 or nil
    end})
  if amount<=0 or not (entry.orMore and amount>=entry.count or not entry.orMore and amount==entry.count) then return false end
  local facing=catalog.cardinal(player:getDirection())
  if direction~=nil and direction~=facing and not AttackAlignment.face(direction,true,player:isWalking(),true) then
    return false
  end
  AttackRotation.attempt(rotationRuntime,entry.spell,now)
  pullState.pending={words=data.words,at=now,ids=ids,duration=data.pullDuration,rangedOnly=data.rangedOnly}
  if data.words=='exeta amp res' then chivalrousAt=now;if PartyThreat then PartyThreat.resetAdjacent() end end
  if now-pullState.noteAt>=3000 and RinoConsole and RinoConsole.valid and RinoConsole.valid() then
    pullState.noteAt=now
    pcall(RinoConsole.log,'action','AttackBot',data.name..': '..amount..' monstruo(s) lejos o huyendo',
      direction~=nil and ('mirando a '..({'norte','este','sur','oeste'})[direction+1]) or data.words)
  end
  return executeAttackBotAction(4,entry.spell,entry.cooldown)~=false
end
-- Server answers to a chain pull: no ranged monster among them (they all fight in melee),
-- or a reward boss on screen (both spells refuse to work then; pause them 20 s).
if type(onTextMessage)=='function' then
  onTextMessage(function(mode,text)
    local pending=pullState.pending
    if type(text)~='string' or not pending or not pending.rangedOnly or now-pending.at>2000 then return end
    local lower=text:lower()
    if lower:find('no ranged monsters',1,true) then
      catalog.markMelee(pullState.history,pending.ids);pullState.pending=nil
    elseif lower:find("if there's a boss",1,true) then
      pullState.bossUntil=now+20000;pullState.pending=nil
    end
  end)
end

-- Preserve explicitly enabled category-4 buffs in custom vocation lists.
local function tryConfiguredSupport(cycle)
  if not AttackRotation or not AttackRotation.supported[currentSettings.selectedVocation] or currentSettings.pvpMode then return false end
  local creature=target()
  if not creature or not creature:isMonster() or not creature:canShoot() or
    (currentSettings.BlackListSafe and isBlackListedPlayerInRange(currentSettings.AntiRsRange)) or
    (currentSettings.Kills and killsToRs()<=currentSettings.KillsAmount) then return false end
  for _,child in ipairs(attackEntries(cycle)) do
    local entry=child.params
    -- Pull rows (209) follow their own rules, whatever type of attack the row was saved as.
    if entry.enabled and catalog.isPull(entry) then
      if catalog.allowed(entry,currentSettings.selectedVocation) and manapercent()>=entry.mana and
        tryPullEntry(entry,cycle) then return true end
    elseif entry.enabled and entry.category==4 and not catalog.isChallenge(entry) and catalog.normalize(entry.spell)~="utamo tio" and
      catalog.allowed(entry,currentSettings.selectedVocation) and manapercent()>=entry.mana then
      local amount=catalog.supportCount(entry,pos(),supportActors(cycle))
      local nativeInfo=attackClientSpellInfo(entry.spell)
      local data=AttackRotation.find(entry)
      rotationRuntime=rotationRuntime or AttackRotation.newRuntime()
      if (entry.orMore and amount>=entry.count or not entry.orMore and amount==entry.count) and
        (not currentSettings.ignoreMana or level()>=(nativeInfo and nativeInfo.requirements and nativeInfo.level or data.level) and
          mana()>=(nativeInfo and nativeInfo.requirements and nativeInfo.mana or data.mana)) and
        AttackRotation.ready(rotationRuntime,entry,now,nativeInfo and nativeInfo.secondary,nativeInfo~=nil) and
        attackSpellReady(entry.spell,true) then
        AttackRotation.attempt(rotationRuntime,entry.spell,now)
        executeAttackBotAction(4,entry.spell,entry.cooldown)
        return true
      end
    end
  end
  return false
end

-- All five PvE vocations share geometry, conditions and native timing. The
-- Both modes first prefer the highest eligible monster requirement. Automatic
-- mode then compares damage; priority mode uses list order within that tier.
dofile('/vBot/attack_alignment.lua')
-- Modo de pelea Dinamico (change 227): how close a Paladin or mage stands to its target so every
-- enabled area spell around it or in front of it (count 2+) still reaches the pack: the shortest
-- such reach minus 1, from 2 to 4 SQM. nil without one (the TargetBot keeps 3 SQM).
AttackBot.dynamicReach=function()
  if not AttackRotation or not AttackRotation.shape or not AttackAlignment then return nil end
  local shortest
  for _,child in ipairs(attackEntries() or {}) do
    local entry=child.params
    local area=entry and entry.enabled and (tonumber(entry.count) or 1)>=2 and
      (AttackAlignment.isCasterArea(entry,spellPatterns) or AttackRotation.isDirectional(entry,spellPatterns))
    if area then
      local reach=0
      for _,cell in ipairs(AttackRotation.shape(entry,spellPatterns,1) or {}) do
        reach=math.max(reach,math.abs(cell.x),math.abs(cell.y))
      end
      if reach>0 and (not shortest or reach<shortest) then shortest=reach end
    end
  end
  return shortest and math.max(2,math.min(4,shortest-1)) or nil
end
local FOLLOW_WAVE_MAX_WAIT=2000
-- true: in Combo Follow the follower takes one post facing the leader and does
-- not move again (user's choice, change 96). false: the old repositioning for more hits.
local FOLLOW_WAVE_POST=true
local thorniaAimCheckedAt = -math.huge
-- Change 249: ids already sent as "off" on this connection. The client file can say off while
-- the server still aims at the target (new login, setting changed elsewhere), so each enabled
-- wave/beam is sent once per connection whatever the file says.
local thorniaAimSent = {protocol = nil, ids = {}}
local function syncThorniaWaveAim()
  if not HelperClient or HelperClient.id ~= "thornia" or now-thorniaAimCheckedAt < 1000 then return end
  thorniaAimCheckedAt = now

  local cyclopedia = modules and modules.game_cyclopedia
  local archive = cyclopedia and cyclopedia.MagicalArchive
  local aim = archive and archive.autoAimStorageData
  if type(aim) ~= "table" or type(archive.sendSingleAimUpdate) ~= "function" or
    type(archive.saveJson) ~= "function" or type(g_game.getProtocolGame) ~= "function" or
    not g_game.getProtocolGame() then return end
  local protocol = g_game.getProtocolGame()
  if thorniaAimSent.protocol ~= protocol then thorniaAimSent.protocol = protocol; thorniaAimSent.ids = {} end

  local changed = false
  for _, entry in ipairs(currentSettings.attackTable) do
    if entry.enabled and (entry.itemId or 0) <= 100 and AttackAlignment.isWaveOrBeam(entry) then
      local words = catalog.normalize(entry.spell)
      local native = clientSpellCache[words]
      if not native then
        native = getSpellData(words)
        if type(native) == "table" then clientSpellCache[words] = native end
      end
      local id = native and native.words == words and tonumber(native.id)
      local key = id and tostring(id)
      -- Thornia chooses the target's direction on the server while Aim at Target is enabled.
      if key and (aim[key] == true or not thorniaAimSent.ids[key]) and pcall(archive.sendSingleAimUpdate, id, false) then
        thorniaAimSent.ids[key] = true
        if aim[key] ~= false then aim[key] = false; changed = true end
      end
    end
  end
  if changed then pcall(archive.saveJson) end
end

-- Sorcerer elemental stance (change 244): fixed in the editor, or the last uteta flam/vis/mort
-- the character said (storage.sorcererStance). nil = rotate as before.
local function sorcererStance()
  if currentSettings.selectedVocation ~= 'Sorcerer' or currentSettings.pvpMode then return nil end
  local choice = currentSettings.ElementalStance
  if choice == 'none' then return nil end
  if choice == 'flam' or choice == 'vis' or choice == 'mort' then return choice end
  local seen = type(storage) == 'table' and storage.sorcererStance
  return (seen == 'flam' or seen == 'vis' or seen == 'mort') and seen or nil
end
local STANCE_NAMES = {flam = 'fuego', vis = 'energia', mort = 'muerte'}
-- Dinamico (change 245): one move for more hits per cast.
local dynamicMoved = false
local dynamicMovedAt = 0
-- Sorcerer stance (change 246): last console warning about a stance that could not be loaded.
local stanceWarnAt = -30000
local STANCE_PRIMERS = {flam = 'exori flam', vis = 'exori vis', mort = 'exori mort'}
-- Change 249: a wave or beam leaves from the tile the SERVER has. A bot step goes out with no
-- prewalk (g_game.walk(dir,false)), so until the server answers the client still shows the old
-- tile and even isWalking() is false: a wave aimed then was worked out from a tile the server
-- had already left. Same while a native prewalk is unconfirmed. Every vocation but the Monk
-- (126) waits for that answer (the step callback wakes the cycle at once, ~2x ping); a step the
-- server refused stops counting after 2x ping + 300 ms. Never longer than 1.2 s per spell.
local castSettle = {at = 0, since = 0, giveUpUntil = 0}
local function directionSettled()
  if type(player.isPreWalking) == 'function' then
    local ok, value = pcall(player.isPreWalking, player)
    if ok and value == true then return false end
  end
  local step = BotStepSent
  if step and step.from then
    local limit = 600
    local okPing, ping = pcall(function() return g_game.getPing() end)
    ping = okPing and tonumber(ping) or nil
    if ping and ping > 0 then limit = math.max(400, math.min(1200, 2 * ping + 300)) end
    if now - step.at < limit then
      local here = player:getPosition()
      if here and here.x == step.from.x and here.y == step.from.y and here.z == step.from.z then return false end
    end
  end
  return true
end
-- True while it waits for the server; false once it waited too long for this spell (it is then
-- skipped for 1.5 s and the next candidate may go).
local function waitToSettle(entry)
  if now < castSettle.giveUpUntil then return false end
  if now - castSettle.at > 400 then castSettle.since = now end
  castSettle.at = now
  if now - castSettle.since > 1200 then castSettle.giveUpUntil = now + 1500; return false end
  noteWait('espero al servidor para lanzar '..tostring(entry.spell), 'el paso enviado aun no tiene respuesta: el wave saldria de otra casilla')
  return true
end

-- Change 250 (diagnostic): every wave/beam the rotation sends, with what the bot saw in each
-- direction, and a timeline of the turns it asked for, the facings the server sent back and
-- the steps around it. Written to _diagnostics/attackbot-direcciones.txt (at most every 5 s)
-- to compare with what happened in game ("voltea al este y no hay monstruos").
local directionLog = {casts = {}, events = {}, dirty = false, savedAt = 0, start = now}
do
  local NAMES = {[0] = 'norte', 'este', 'sur', 'oeste', 'noreste', 'sureste', 'suroeste', 'noroeste'}
  local function name(direction) return NAMES[direction] or tostring(direction) end
  directionLog.name = name
  function directionLog.event(text)
    local events = directionLog.events
    events[#events + 1] = {at = now, text = text}
    if #events > 400 then table.remove(events, 1) end
  end
  function directionLog.cast(entry, candidate, candidates, origin, actors, patterns)
    local counts, unseen, monsters = {}, 0, {}
    for direction = 0, 3 do
      local cells = AttackRotation.shape(entry, patterns, direction) or {}
      local amount = 0
      for _, actor in ipairs(actors) do
        if actor.monster and not actor.summon and actor.pos and actor.pos.z == origin.z and (actor.hp or 0) > 0 then
          for _, cell in ipairs(cells) do
            if actor.pos.x - origin.x == cell.x and actor.pos.y - origin.y == cell.y then
              if actor.shootable == false then unseen = unseen + 1 else amount = amount + 1 end
              break
            end
          end
        end
      end
      counts[#counts + 1] = ({'N', 'E', 'S', 'O'})[direction + 1] .. ':' .. amount
    end
    for _, actor in ipairs(actors) do
      if actor.monster and not actor.summon and actor.pos and actor.pos.z == origin.z and (actor.hp or 0) > 0 then
        monsters[#monsters + 1] = (actor.pos.x - origin.x) .. ',' .. (actor.pos.y - origin.y) .. (actor.shootable == false and '(sin vista)' or '')
      end
    end
    local others = {}
    for index = 1, math.min(4, #candidates) do
      local other = candidates[index]
      others[#others + 1] = tostring(other.entry and other.entry.spell) .. ' ' .. (other.direction ~= nil and name(other.direction) or 'sin dir') ..
        ' ' .. tostring(other.amount) .. ' (valor ' .. math.floor(tonumber(other.score) or 0) .. ')'
    end
    local creature = target()
    local tp = creature and creature:getPosition()
    local aim = '-'
    pcall(function()
      local archive = modules.game_cyclopedia.MagicalArchive
      local info = getSpellData(catalog.normalize(entry.spell))
      local value = info and archive.autoAimStorageData[tostring(info.id)]
      aim = tostring(value) .. ' (id ' .. tostring(info and info.id) .. ')'
    end)
    local okPing, ping = pcall(function() return g_game.getPing() end)
    local casts = directionLog.casts
    casts[#casts + 1] = {at = now, spell = entry.spell, direction = candidate.direction, amount = candidate.amount,
      counts = table.concat(counts, ' ') .. (unseen > 0 and (' | sin vista ' .. unseen) or ''),
      facing = name(player:getDirection()), walking = player:isWalking(), pos = origin.x .. ',' .. origin.y .. ',' .. origin.z,
      monsters = table.concat(monsters, ' '), target = tp and ((tp.x - origin.x) .. ',' .. (tp.y - origin.y)) or '-',
      others = table.concat(others, ' | '), aim = aim, ping = okPing and tostring(ping) or '?'}
    if #casts > 60 then table.remove(casts, 1) end
    directionLog.event('LANZA ' .. tostring(entry.spell) .. ' hacia ' .. name(candidate.direction))
    directionLog.dirty = true
  end
  function directionLog.save()
    if not directionLog.dirty or now - directionLog.savedAt < 5000 then return end
    directionLog.dirty, directionLog.savedAt = false, now
    local base = type(configDir) == 'string' and configDir:gsub('\\', '/'):gsub('/+$', '')
    if not base or not base:match('^/bot/[^/]+$') or base:find('..', 1, true) then return end
    local lines = {'AttackBot: ultimos waves/beams (cambio 250). Tiempos en segundos desde la carga del bot;',
      'por direccion = monstruos que el bot veia en la forma del spell desde su casilla.', ''}
    for _, item in ipairs(directionLog.casts) do
      lines[#lines + 1] = string.format('[%.1f s] %s -> %s (esperaba %s) | %s | mirando %s%s | pos %s | ping %s | aim cliente %s',
        (item.at - directionLog.start) / 1000, tostring(item.spell), name(item.direction), tostring(item.amount), item.counts,
        item.facing, item.walking and ', andando' or ', quieto', item.pos, item.ping, item.aim)
      lines[#lines + 1] = '   monstruos: ' .. item.monsters .. ' | objetivo: ' .. item.target
      lines[#lines + 1] = '   candidatos: ' .. item.others
      for _, event in ipairs(directionLog.events) do
        local delta = event.at - item.at
        if delta >= -1500 and delta <= 1200 and event.text:sub(1, 6) ~= 'LANZA ' then
          lines[#lines + 1] = string.format('   %+5d ms %s', math.floor(delta), event.text)
        end
      end
      lines[#lines + 1] = ''
    end
    pcall(function()
      local destination = base .. '/_diagnostics'
      if not g_resources.directoryExists(destination) then g_resources.makeDir(destination) end
      g_resources.writeFileContents(destination .. '/attackbot-direcciones.txt', table.concat(lines, '\n'))
    end)
  end
  -- Every turn request that goes through AttackAlignment (AttackBot and TargetBot alike).
  local face = AttackAlignment.face
  AttackAlignment.face = function(direction, inPlace, duringWalk, withCast)
    local sent = face(direction, inPlace, duringWalk, withCast)
    if sent then
      directionLog.event('pide girar a ' .. name(direction) .. (withCast and ' (para lanzar)' or inPlace and
        ' (AttackBot, antes del spell)' or ' (TargetBot o plan de casilla)') .. (player:isWalking() and ', andando' or ''))
    end
    return sent
  end
end

local function tryAdaptiveRotation(cycle, attackCoolingDown)
  local M, creature = AttackRotation, target()
  if not creature or not creature:isMonster() or
    (currentSettings.BlackListSafe and isBlackListedPlayerInRange(currentSettings.AntiRsRange)) or
    (currentSettings.Kills and killsToRs() <= currentSettings.KillsAmount) then
    AttackAlignment.reset(true);return
  end
  local monk=currentSettings.selectedVocation=="Monk"
  -- Monk (126/140/141), Sorcerer and Druid (158) and, since change 210, Knight and Paladin:
  -- turn and cast in the same tick (also while walking) and walk to the tile where an area
  -- spell meets its count. Knight and Paladin also move for areas around them (areaMoves).
  local knightOrPaladin=currentSettings.selectedVocation=="Knight" or currentSettings.selectedVocation=="Paladin"
  local turnCaster=monk or currentSettings.selectedVocation=="Sorcerer" or currentSettings.selectedVocation=="Druid" or knightOrPaladin
  local follow=ComboFollowCombat and ComboFollowCombat.getState and ComboFollowCombat.getState()
  -- A mage following a leader keeps the Follow wave rules (78-99: fixed post, the Follow owns
  -- the route); it only turns and casts at once while standing. The Monk is unchanged.
  local quickMove=monk or turnCaster and not (follow and follow.active)
  local walking=player:isWalking()
  local movingCaster=quickMove and walking
  local canShootTarget=creature:canShoot()
  if not canShootTarget and not movingCaster then AttackAlignment.reset(true);return end
  rotationRuntime = rotationRuntime or M.newRuntime()
  local entries, actors = {}, {}
  for _,child in ipairs(attackEntries(cycle)) do entries[#entries+1]=child.params end
  for _,spec in pairs(attackSpectators(cycle)) do
    if spec ~= player then
      local actor = catalogActor(spec, cycle)
      actor.shootable = not spec.canShoot or spec:canShoot()
      actor.walking = spec.isWalking and spec:isWalking() or false
      actors[#actors+1]=actor
    end
  end
  local canFace=canAimDirectionalSpells(follow) and AttackAlignment.canFace()
  local canReposition=canFace and AttackAlignment.canReposition()
  local prioritizeWave=canReposition and follow and follow.active and follow.wavePositioning
  local turnInPlace=follow and follow.anchor and currentSettings.Rotate and not AttackAlignment.isManual()
  local antitrap=TargetBot and TargetBot.Antitrap
  local canTurn=(canFace or turnInPlace) and (not walking or movingCaster) and
    not (antitrap and antitrap.ownsMovement and antitrap.ownsMovement())
  local rotationContext = {
    priorityOrder=currentSettings.RotationMode=='priority',
    damageFirst=true,
    monkRotation=monk and currentSettings.RotationMode~='priority',
    useNativeMonkRange=monk and HelperClient and HelperClient.id=="thornia",
    -- A walking Monk weighs every direction too (change 126): it turns and casts at once.
    direction=player:getDirection(), rotate=canTurn, areaMoves=knightOrPaladin,
    safe=currentSettings.PvpSafe,
    followWave=prioritizeWave, followAnchor=prioritizeWave and follow.anchor or nil,
    stayWindow=prioritizeWave and FOLLOW_WAVE_MAX_WAIT or nil,
    followDistance=prioritizeWave and follow.desired or nil,
    progression=currentSettings.LevelProgression and M.progression[currentSettings.selectedVocation] or nil,
    harmony=readCatalogHarmony(), level=level(),
    grenade=function(entry)
      return catalog.bestGrenade(entry,pos(),catalogActor(creature,cycle),actors,currentSettings.PvpSafe,grenadeHistory,now,function(position)
        local key=position.x..":"..position.y..":"..position.z
        if cycle.aimable[key]==nil then
          local tile=g_map.getTile(position)
          cycle.aimable[key]=tile and tile:getGround() and tile:canShoot() or false
        end
        return cycle.aimable[key]
      end)
    end,
    canAim=function(position)
      local key=position.x..":"..position.y..":"..position.z
      if cycle.aimable[key]==nil then
        local tile=g_map.getTile(position)
        cycle.aimable[key]=tile and tile:getGround() and tile:canShoot() or false
      end
      return cycle.aimable[key]
    end,
    timing=function(entry,spec)
      if not canShootTarget then
        local model=entry.category==6 and catalog.models[entry.pattern]
        -- A blocked attack target is irrelevant to a spell aimed from the
        -- caster or at a position. Still require shootable victims in its area.
        if spec.itemId or not (spec.aimed or model and model.anchor=="caster") then return nil end
      end
      if not catalog.allowed(entry,currentSettings.selectedVocation) or manapercent()<entry.mana then return nil end
      if spec.itemId then
        if currentSettings.OldSchool or currentSettings.Visible then
          if not findItem(spec.itemId) then return nil end
        elseif type(player.getInventoryCount)=="function" then
          -- Native totals include closed backpacks; visible container counts
          -- alone cannot prove that a rune is missing.
          local ok,amount=pcall(player.getInventoryCount,player,spec.itemId,0)
          if ok and tonumber(amount)==0 then return nil end
        end
        -- Runes share the native attack exhaust too. Without this wait a
        -- ready rune steals every future wave/beam while its group is active.
        local groupWait=clientCooldownMode()and attackClientGroupWait(1)or
          (modules.game_cooldown.isGroupCooldownIconActive(1)and (attackGroupReadyAt>now and attackGroupReadyAt-now or 2001)or 0)
        local wait=math.max(M.wait(rotationRuntime,entry,now,nil,
          currentSettings.ClientCooldowns and currentSettings.Cooldown),groupWait)
        return {wait=wait,ready=wait==0,cooldown=math.max(2000,entry.cooldown or 2000),lock=2000}
      end
      if spec.aimed and not spellAimSetter(entry.spell) and
        not (AureraSpellCompat and AureraSpellCompat.supportsTargetFallback(entry.spell)) then return nil end
      local nativeInfo=attackClientSpellInfo(entry.spell)
      if (currentSettings.ignoreMana or currentSettings.LevelProgression) and (level()<(nativeInfo and nativeInfo.requirements and nativeInfo.level or spec.level) or
        mana()<(nativeInfo and nativeInfo.requirements and nativeInfo.mana or spec.mana)) then return nil end
      if spec.shield and not getLeft() then return nil end
      local state=attackCatalogState(entry.spell)
      -- Native level/mana and group packets are authoritative on this server.
      local conditions=nativeInfo and nativeInfo.requirements and {ignoreMana=false,Cooldown=currentSettings.Cooldown} or currentSettings
      local ready=M.ready(rotationRuntime,entry,now,nativeInfo and nativeInfo.secondary,nativeInfo~=nil) and
        catalog.ready(entry,conditions,state) and attackSpellReady(entry.spell)
      local wait=M.wait(rotationRuntime,entry,now,nativeInfo and nativeInfo.secondary,nativeInfo~=nil)
      local groups={}
      -- 8.60 (change 278): only the 2 s attack exhaust, no shared groups or longer locks.
      local classic=M.classicExhaust and M.classicExhaust()
      local lock=classic and M.CLASSIC_LOCK or spec.lock
      if nativeInfo then
        wait=math.max(wait,attackClientSpellWait(nativeInfo))
        lock=nativeInfo.durations[1] or nativeInfo.durations['1'] or lock
        for id,duration in pairs(nativeInfo.durations) do
          if tonumber(id) and tonumber(id)>3 and duration and duration>0 then groups['native:'..id]=duration end
        end
      end
      local data=catalog.find(entry.spell)
      if not nativeInfo then
        if spec.shared and not classic then groups[spec.shared]=spec.sharedCd end
        if data and data.secondary and catalogSecondary[data.secondary] then
          wait=math.max(wait,catalogSecondary[data.secondary]+(entry.secondaryCooldown or math.min(entry.cooldown,data.secondaryCooldown))-now)
        end
      end
      if not nativeInfo and spec.shared and not classic then
        -- The game_bot sandbox exposes pairs, but not Lua's global next.
        local hasSharedGroup=false
        for _ in pairs(groups) do hasSharedGroup=true;break end
        if not hasSharedGroup then groups[spec.shared]=spec.sharedCd end
      end
      if catalogAttempts[spec.words] then wait=math.max(wait,catalogAttempts[spec.words]+1000-now) end
      -- Unknown external restrictions cannot be scheduled as a future cast.
      if not ready and wait<=0 then return nil end
      return {wait=math.max(0,wait),ready=ready,cooldown=math.max(100,nativeInfo and nativeInfo.duration or entry.cooldown or spec.cooldown),
        lock=math.max(1000,lock),groups=groups,
        range=monk and HelperClient and HelperClient.id=="thornia" and nativeInfo and nativeInfo.range or nil}
    end,
  }
  local origin, actor=pos(),catalogActor(creature,cycle)
  -- Sorcerer stance (change 244): without the charge (the last spell was not of the stance
  -- element) only spells of that element may go, so every hit is of the stance element. It waits
  -- for one when it is ready within 2 s; when none of them can reach its monster count (or the
  -- soonest is further away) the rotation stays as before.
  local stance=sorcererStance()
  rotationRuntime.stance=stance
  if stance then
    rotationContext.stance=stance
    if (rotationRuntime.stanceCharge or 0)==0 then
      -- Change 246: any short-cooldown spell of the element may load it, even on one monster.
      rotationContext.stancePrime=true
      local own={}
      for _,entry in ipairs(entries) do if entry.enabled and M.element(entry)==stance then own[#own+1]=entry end end
      local soonest
      if #own>0 then
        local probe={}
        for key,value in pairs(rotationContext) do probe[key]=value end
        probe.collectCandidates=true
        probe.timing=function(entry,spec)
          local t=rotationContext.timing(entry,spec)
          if not t then return nil end
          return {wait=0,ready=true,cooldown=t.cooldown,lock=t.lock,groups=t.groups,range=t.range,realWait=t.wait}
        end
        for _,candidate in ipairs(M.rank(own,origin,actor,actors,spellPatterns,probe)) do
          local wait=candidate.timing and candidate.timing.realWait or 0
          if not soonest or wait<soonest then soonest=wait end
        end
      end
      rotationContext.stanceGate=soonest~=nil and soonest<=2000
      if not rotationContext.stanceGate and now-stanceWarnAt>=30000 and RinoConsole and RinoConsole.valid and RinoConsole.valid() then
        stanceWarnAt=now
        pcall(RinoConsole.log,'action','AttackBot','Postura de '..STANCE_NAMES[stance]..
          ': ningun spell de ese elemento listo; el siguiente puede salir sin convertir',
          'activa '..STANCE_PRIMERS[stance]..' (2 s) en la lista para cargarla siempre')
      end
    end
  end
  -- Modo de pelea Dinamico (change 245, automatic rotation): damage decides, not the configured
  -- minimum (only a floor); area spells around the character may move too; a long-cooldown
  -- (10 s+) area spell around the character waits for 75% of the monsters it could reach.
  if AttackAlignment.isDynamic and AttackAlignment.isDynamic() and not rotationContext.priorityOrder then
    rotationContext.dynamicDps=true
    rotationContext.areaMoves=true
    local reserveCache={}
    rotationContext.reserve=function(entry,spec,timing)
      local cooldown=tonumber(timing and timing.cooldown or spec.cooldown) or 0
      if cooldown<10000 or not AttackAlignment.isCasterArea(entry,spellPatterns) then return nil end
      if reserveCache[entry]==nil then
        local reach=0
        for _,cell in ipairs(M.shape(entry,spellPatterns,1) or {}) do reach=math.max(reach,math.abs(cell.x),math.abs(cell.y)) end
        local around=0
        for _,other in ipairs(actors) do
          if other.monster and not other.summon and other.pos and other.pos.z==origin.z and (other.hp or 100)>0 and
            math.max(math.abs(other.pos.x-origin.x),math.abs(other.pos.y-origin.y))<=reach+2 then around=around+1 end
        end
        reserveCache[entry]=math.max(1,math.ceil(around*0.75))
      end
      return reserveCache[entry]
    end
  end
  if monk and not movingCaster and canShootTarget and tryMonkSupport(entries,origin,actor,actors,rotationContext) then return end
  local waves={}
  if prioritizeWave and not movingCaster then
    for _,entry in ipairs(entries) do
      if entry.enabled and AttackAlignment.isWaveOrBeam(entry) then waves[#waves+1]=entry end
    end
  end

  local candidates={}
  if not attackCoolingDown then
    -- The current tile wins over an unfinished route or a future cooldown.
    if #waves>0 then candidates=M.rank(waves,origin,actor,actors,spellPatterns,rotationContext) end
    -- Walking Monk (change 126): same ranking as standing, so the spell whose
    -- configured monster count is met goes first, in whatever direction it is.
    if not candidates[1] then candidates=M.rank(entries,origin,actor,actors,spellPatterns,rotationContext) end
  end

  -- Change 286: in Teamhunt a Sorcerer/Druid walks to its wave post on the tank's cross as soon
  -- as the tank stands, before casting from a worse tile; on the post it stays.
  local teamWave=prioritizeWave and FOLLOW_WAVE_POST and #waves>0 and TargetBot and TargetBot.TeamHunt and
    TargetBot.TeamHunt.waveAnchor and TargetBot.TeamHunt.waveAnchor()
  local teamResult=teamWave and AttackAlignment.followPost(creature,origin,actor,actors,rotationContext,waves,spellPatterns,teamWave)
  if teamResult=='walking' then
    local post=AttackAlignment.teamPost()
    noteWait('voy a mi puesto en la cruz del tanque'..(post and (': mis waves pegan a '..post.hits) or ''));return
  end

  -- Dinamico (change 245): before casting, a tile 1-2 steps away where the best spell hits 2+
  -- more monsters and its damage pays for the steps wins. One such move per cast; it casts
  -- on arrival (or here when the move fails).
  -- Change 248: on arrival it casts only once the last step has ended. Cast during the step, the
  -- server could still have the character on the previous tile and the wave went from there.
  local improving=AttackAlignment.getPlan()
  if improving and improving.dynamicImprove then
    if not (origin.x==improving.position.x and origin.y==improving.position.y and origin.z==improving.position.z) then
      if AttackAlignment.move(creature) then
        noteWait('me acomodo para pegar a mas con '..tostring(improving.entry and improving.entry.spell));return
      end
    elseif walking then
      noteWait('termino el paso antes de lanzar');return
    else
      AttackAlignment.reset(false)
    end
  elseif dynamicMoved and walking and now-dynamicMovedAt<1500 then
    noteWait('termino el paso antes de lanzar');return
  elseif candidates[1] and rotationContext.dynamicDps and canReposition and not walking and not dynamicMoved then
    local here=candidates[1]
    local improveContext={}
    for key,value in pairs(rotationContext) do improveContext[key]=value end
    improveContext.dynamicImprove={damage=here.damage or 0,amount=here.amount or 0}
    improveContext.rotate=canFace
    local planned=AttackAlignment.update(entries,origin,actor,actors,spellPatterns,improveContext)
    if planned and planned.dynamicImprove and
      not (origin.x==planned.position.x and origin.y==planned.position.y and origin.z==planned.position.z) and
      AttackAlignment.move(creature) then
      dynamicMoved=true;dynamicMovedAt=now
      noteWait('me acomodo: '..tostring(planned.entry and planned.entry.spell)..' pega a '..tostring(planned.amount)..
        ' en vez de '..tostring(here.amount))
      return
    end
  end
  if candidates[1] then
    if AttackAlignment.getPlan() then AttackAlignment.reset(false) end
  elseif movingCaster then
    -- Monk walking with the CaveBot (change 141, Sabuezo: "si, tambien lureando"; Sorcerer and
    -- Druid since 158): when no
    -- spell meets its count from here, or during the cooldown when the next area spell would
    -- not, stop the route and walk (at most 2 steps, never next to more monsters than now) to
    -- the tile where it does. The route resumes after the cast. Combo Follow keeps its route.
    if canReposition and not (follow and follow.active) then
      if attackCoolingDown then
        if AttackAlignment.prepare(creature,entries,origin,actor,actors,spellPatterns,rotationContext,FOLLOW_WAVE_MAX_WAIT) then
          noteWait('me acomodo para el siguiente spell de area');return
        end
      else
        local alignment=AttackAlignment.update(entries,origin,actor,actors,spellPatterns,rotationContext)
        local destination=alignment and alignment.position
        if destination and not (origin.x==destination.x and origin.y==destination.y and origin.z==destination.z) and
          AttackAlignment.move(creature) then
          noteWait('me acomodo para lanzar '..tostring(alignment.entry and alignment.entry.spell));return
        end
      end
    end
    if monk and canShootTarget then tryMonkSupport(entries,origin,actor,actors,rotationContext) end
    return -- Re-evaluate after the next step or cooldown.
  else
    if teamWave then
      -- Change 286: the Teamhunt wave post was handled above.
    elseif prioritizeWave and FOLLOW_WAVE_POST and #waves>0 then
      local post=AttackAlignment.followPost(creature,origin,actor,actors,rotationContext)
      if post=='walking' then noteWait('yendo al puesto frente al leader');return end
    elseif prioritizeWave and AttackAlignment.followLeaderCross(creature,waves,origin,actor,actors,spellPatterns,rotationContext,false) then
      noteWait('buscando la cruz del leader');return
    end

    if attackCoolingDown then
      if prioritizeWave and not FOLLOW_WAVE_POST and
        AttackAlignment.prepare(creature,waves,origin,actor,actors,spellPatterns,rotationContext,FOLLOW_WAVE_MAX_WAIT) then
        noteWait('preparando la casilla del siguiente wave');return
      end
      -- Monk (change 140): during the 2 s attack cooldown, walk (at most 2 steps, never next
      -- to more monsters than now) to the tile where the next area spell meets its configured
      -- count, so it goes out as soon as the cooldown ends. Also while the CaveBot is luring
      -- (change 141): the route waits for these steps and the cast.
      if quickMove and not prioritizeWave and canReposition and
        AttackAlignment.prepare(creature,entries,origin,actor,actors,spellPatterns,rotationContext,FOLLOW_WAVE_MAX_WAIT) then
        noteWait('me acomodo para el siguiente spell de area');return
      end
      if canTurn then
        rotationContext.collectCandidates=true
        local ranked=M.rank(entries,origin,actor,actors,spellPatterns,rotationContext)
        local direction=AttackAlignment.nextWaveOrBeamDirection(ranked,rotationContext.harmony)
        if direction~=nil and direction~=player:getDirection() then AttackAlignment.face(direction,true) end
      end
      return
    end

    -- A route can use future facing even when this step has already begun.
    rotationContext.rotate=canFace
    -- Change 286: on its Teamhunt post the mage does not walk to another wave tile.
    local alignment=teamResult~='planted' and
      AttackAlignment.update(#waves>0 and waves or entries,origin,actor,actors,spellPatterns,rotationContext)
    if alignment then
      local destination=alignment.position
      if origin.x==destination.x and origin.y==destination.y and origin.z==destination.z then
        AttackAlignment.reset(false)
      elseif AttackAlignment.move(creature) then
        noteWait('reposicionandose para alinear '..tostring(alignment.entry and alignment.entry.spell));return
      end
    end
  end

  if #candidates==0 and rotationContext.stanceGate then
    noteWait('postura de '..STANCE_NAMES[rotationContext.stance]..': primero un spell de ese elemento')
    return
  end
  if #candidates==0 then
    noteWait('ningun hechizo listo que cumpla la cuenta de monstruos', nil, function()
      -- Damage entries only (support buffs are not what is being waited for): the
      -- condition each needs (== exact / >= or more), its state, and the monsters on screen.
      local here,screen=pos(),0
      for _,actor in ipairs(actors) do
        if actor.monster and not actor.summon and actor.pos and actor.pos.z==here.z and (actor.hp or 100)>0 then screen=screen+1 end
      end
      local lines,current={}, 'monstruos en pantalla: '..screen..' | '
      for _,entry in ipairs(entries) do
        local spec=entry.enabled and M.find(entry)
        if spec and not spec.support then
          local ok,timing=pcall(rotationContext.timing,entry,spec)
          local state=(not ok) and 'error' or (not timing and 'no disp.') or (timing.ready and 'LISTO' or (math.floor(timing.wait)..'ms'))
          local item=tostring(entry.spell)..' '..(entry.orMore and '>=' or '==')..tostring(entry.count)..' '..state
          if #current+#item+3>165 then lines[#lines+1]=current;current='' end
          current=current..item..' | '
        end
      end
      lines[#lines+1]=current
      -- What exactly holds each damage spell (ms): send lock client/rotation, pending cast, its own
      -- icon cooldown, rotation timer, and every cooldown group it belongs to as wait/duration.
      pcall(function()
        for _,entry in ipairs(entries) do
          local spec=entry.enabled and M.find(entry)
          local info=spec and not spec.support and attackClientSpellInfo(entry.spell)
          if info then
            local groupIds,groupText={}, {}
            for groupId in pairs(info.group) do
              if tonumber(groupId) then groupIds[#groupIds+1]=tonumber(groupId) end
            end
            table.sort(groupIds)
            for _,groupId in ipairs(groupIds) do
              local duration=info.durations[groupId] or info.durations[tostring(groupId)]
              groupText[#groupText+1]='g'..groupId..'='..math.floor(attackClientGroupWait(groupId))..(duration and ('/'..math.floor(duration)) or '')
            end
            lines[#lines+1]=tostring(entry.spell)..': envio '..math.floor(math.max(0,clientSendReadyAt-now))..'/'..
              math.floor(math.max(0,rotationRuntime.sendReadyAt-now))..' pend '..math.floor(math.max(0,(clientCastPending[info.words] or 0)-now))..
              ' icono '..math.floor(clientCooldownWait(clientSpellReadyAt,info.id,false))..
              ' rot '..math.floor(M.wait(rotationRuntime,entry,now,info.secondary,true))..' '..table.concat(groupText,' ')
          end
        end
      end)
      return lines
    end)
    return
  end
  local directionalSeen={}
  -- Change 249: waves and beams only from a confirmed tile (the Monk keeps change 126).
  local settled=monk or directionSettled()
  for _,candidate in ipairs(candidates) do
    local entry,spec=candidate.entry,candidate.spec
    local unsettled=candidate.direction~=nil and not settled
    if unsettled and waitToSettle(entry) then return end
    -- When it may not wait, this directional candidate is skipped and the next one may go.
    local duplicateDirection=unsettled or candidate.direction~=nil and directionalSeen[entry]
    directionalSeen[entry]=candidate.direction~=nil or directionalSeen[entry]
    local aligned=not duplicateDirection and (candidate.direction==nil or candidate.direction==player:getDirection())
    local canSendTurn=canTurn and (type(turn)=="function" or type(g_game.turn)=="function")
    if turnCaster and canSendTurn and not duplicateDirection and candidate.direction~=nil and
      AttackAlignment.turnCastSafe(entry,origin,actors,spellPatterns,currentSettings.PvpSafe) then
      -- Monk (change 126), Sorcerer and Druid (158): turn and cast in the same tick. The server applies the turn
      -- before the spell sent right after it, but while walking the client only shows a
      -- turn when the step ends and the next step faces the route again, so waiting to
      -- see it delayed the spell for many steps. Sent even when the client already looks
      -- aligned: between two steps it can show a facing the server has already left.
      -- Change 249: while walking, a turn that could not be sent leaves the server facing
      -- unknown (the client shows the walk direction), so the spell waits for it.
      if AttackAlignment.face(candidate.direction,true,movingCaster,true) then aligned=true
      elseif movingCaster then aligned=false end
      if not aligned then
        noteWait('girando para lanzar '..tostring(entry.spell), 'direccion pedida '..tostring(candidate.direction)..' | direccion actual '..tostring(player:getDirection()))
        return
      end
    elseif not duplicateDirection and not aligned then
      -- Walking: a turn only shows when the step ends, so waiting for it never ends. When
      -- the blind turn+cast above is not allowed (PvP safe), skip this spell instead (158).
      if canSendTurn and not movingCaster then
        AttackAlignment.face(candidate.direction,true,movingCaster)
        aligned=candidate.direction==player:getDirection()
        if not aligned then
          noteWait('girando para lanzar '..tostring(entry.spell), 'direccion pedida '..tostring(candidate.direction)..' | direccion actual '..tostring(player:getDirection()))
          return
        end
      end
    end
    if aligned then
      if spec.itemId then
        local thing=creature
        if candidate.aim then
          local tile=g_map.getTile(candidate.aim)
          thing=tile and tile:getTopUseThing()
        end
        local item=(currentSettings.OldSchool or currentSettings.Visible) and findItem(spec.itemId) or spec.itemId
        if item and thing then
          if useWith(item,thing)~=false then
            noteCast()
            rotationRuntime.itemReadyAt=now+math.max(2000,entry.cooldown)
            rotationRuntime.groupReadyAt=math.max(rotationRuntime.groupReadyAt,now+2000)
            rotationRuntime.sendReadyAt=now+200
            -- Sorcerer stance (change 244): a rune may use up the charge; never counts as one.
            if rotationRuntime.stance then rotationRuntime.stanceCharge=0 end
            dynamicMoved=false
            AttackAlignment.consume(entry)
            return
          end
        end
      else
        local previousSend=rotationRuntime.sendReadyAt
        M.attempt(rotationRuntime,entry.spell,now)
        local sent=executeAttackBotAction(entry.category,entry.spell,entry.cooldown,candidate.aim)
        if sent~=false then
          if candidate.direction~=nil then pcall(directionLog.cast,entry,candidate,candidates,origin,actors,spellPatterns) end
          dynamicMoved=false;AttackAlignment.consume(entry);return
        end
        rotationRuntime.attempts[catalog.normalize(entry.spell)]=nil
        -- Nothing was sent: it must not lock every other spell for 200 ms.
        rotationRuntime.sendReadyAt=previousSend
      end
    end
  end
end

dofile('/vBot/attack_unclog.lua')
function AttackBot.tryRouteUnclog(cycle,current)
  if not currentSettings.enabled or currentSettings.pvpMode or
    (currentSettings.BlackListSafe and isBlackListedPlayerInRange(currentSettings.AntiRsRange))or
    (currentSettings.Kills and killsToRs()<=currentSettings.KillsAmount)then return false end
  local B=CaveBot and CaveBot.MonsterBlocker
  if B and B.observe then B.observe(current==nil)end
  local blocked=B and B.get()
  if not blocked then
    if B and B.report and not current then B.report('sin objetivo ni invisible/encierro confirmado')end
    return false
  end
  if current and(not current:isMonster()or not(blocked.invisible or blocked.unselectable or blocked.boxed)and current:canShoot())then return false end
  if attackClientGroupWait(1)>0 then return false end
  rotationRuntime=rotationRuntime or AttackRotation.newRuntime()
  local entries,actors={},{}
  for _,child in ipairs(attackEntries(cycle))do entries[#entries+1]=child.params end
  for _,spec in pairs(attackSpectators(cycle))do
    if spec~=player and spec:getId()~=blocked.id then
      local a=catalogActor(spec,cycle);a.shootable=not spec.canShoot or spec:canShoot();actors[#actors+1]=a
    end
  end
  local anchor={};for k,v in pairs(catalogActor(blocked.creature,cycle))do anchor[k]=v end
  anchor.pos=blocked.pos;anchor.hp=tonumber(anchor.hp)or 100;anchor.shootable=true;actors[#actors+1]=anchor
  local origin=player:getPosition()
  local context={direction=player:getDirection(),rotate=not AttackAlignment.isManual(),safe=true,harmony=readCatalogHarmony(),level=level(),
    allowed=function(entry,spec)
      if spec.itemId then return entry.category==2 end
      local data=getSpellData(entry.spell)
      return not(data and data.needTarget)and catalog.allowed(entry,currentSettings.selectedVocation)
    end,
    canAim=function(p)local t=g_map.getTile(p);return t and t:getGround()and t:canShoot()end,
    ready=function(entry,spec)
      if manapercent()<(entry.mana or 0)or not catalog.ready(entry,currentSettings,attackCatalogState(entry.spell))then return false end
      if spec.itemId then return now>=rotationRuntime.itemReadyAt and now>=rotationRuntime.sendReadyAt end
      local info=attackClientSpellInfo(entry.spell)
      return attackSpellReady(entry.spell)and AttackRotation.ready(rotationRuntime,entry,now,info and info.secondary,info~=nil)
    end}
  local ranked=AttackRouteUnclog.select(entries,origin,anchor,actors,spellPatterns,context)
  if #ranked==0 and B.report then
    local rows={};for _,entry in ipairs(entries)do rows[#rows+1]={spell=entry.spell,item=entry.itemId,enabled=entry.enabled,count=entry.count,mana=entry.mana}end
    B.report('sin area habilitada/lista/segura que alcance al bloqueador',{selected=current and current:getName(),entries=rows})
  end
  for _,candidate in ipairs(ranked)do
    local entry,spec=candidate.entry,candidate.spec
    if candidate.direction~=nil then
      B.prepare()
      if player:isWalking()or not directionSettled()then noteWait('despejando bloqueo: espero confirmar la casilla');return true end
      if not AttackAlignment.face(candidate.direction,true,false,true)then return true end
    end
    local fresh=B.get();if not fresh or fresh.id~=blocked.id then return false end
    if spec.itemId then
      local tile=candidate.aim and g_map.getTile(candidate.aim);local thing=tile and tile:getGround()
      local item=(currentSettings.OldSchool or currentSettings.Visible)and findItem(spec.itemId)or spec.itemId
      if item and thing and useWith(item,thing)~=false then
        if B.report then B.report('runa de area enviada',{item=spec.itemId})end
        noteCast();rotationRuntime.itemReadyAt=now+math.max(2000,entry.cooldown or 0)
        rotationRuntime.groupReadyAt=math.max(rotationRuntime.groupReadyAt,now+2000);rotationRuntime.sendReadyAt=now+200
        AttackAlignment.reset(true);return true
      end
    else
      local previousSend=rotationRuntime.sendReadyAt;AttackRotation.attempt(rotationRuntime,entry.spell,now)
      if executeAttackBotAction(entry.category,entry.spell,entry.cooldown,candidate.aim)~=false then
        if B.report then B.report('hechizo de area enviado',{spell=entry.spell})end
        noteWait('despejando monstruo que bloquea la ruta',entry.spell);AttackAlignment.reset(true);return true
      end
      rotationRuntime.attempts[catalog.normalize(entry.spell)]=nil;rotationRuntime.sendReadyAt=previousSend
    end
  end
  return false
end

-- support function covered, now the main loop
local function runAttackCycle()
  if HelperPartySupport and HelperPartySupport.blocksOffense()then return end
  if CaveBot and CaveBot.Flee and CaveBot.Flee.blocksCombat() then AttackAlignment.reset(true);return end
  AttackAlignment.sync()
  if AttackBot and AttackBot.isPaused and AttackBot.isPaused() then AttackAlignment.reset(true);return end
  if not currentSettings.enabled then AttackAlignment.reset(true);return end
  syncThorniaWaveAim()
  directionLog.save()
  if clientCooldownMode() and now<clientSendReadyAt then noteWait('esperando tras enviar un hechizo', (clientSendReadyAt-now)..' ms'); return end
  if player:getHealthPercent()<=0 then
    AttackAlignment.reset(true)
    if rotationRuntime then rotationRuntime.harmony=0;rotationRuntime.harmonyAt=now end
    return
  end
  if #currentSettings.attackTable == 0 or isInPz() then
    AttackAlignment.reset(true)
    if rotationRuntime then rotationRuntime.harmony=0;rotationRuntime.harmonyAt=now end
    grenadeHistory, grenadeScene = {}, nil
    return
  end
  local cycle = {entries=panel.entryList:getChildren(), spectators={}, actors={}, friends={}, aimable={}, evaluations={}}

  -- Observe during the two-second attack cooldown too. Sampling only when a
  -- spell is ready loses the movements and damage needed for the grenade.
  grenadeScene = nil
  for _, child in ipairs(attackEntries(cycle)) do
    if child.params.enabled and (catalog.isDivineGrenade(child.params) or catalog.isDivineEmpowerment(child.params)) then
      grenadeScene = {}
      for _, spec in pairs(attackSpectators(cycle)) do
        if spec ~= player then grenadeScene[#grenadeScene+1] = catalogActor(spec, cycle) end
      end
      cycle.scene = grenadeScene
      catalog.observeGrenade(grenadeHistory, pos(), grenadeScene, now)
      break
    end
  end
  if not grenadeScene then grenadeHistory = {} end
  -- Pull rows (209): watch who stays away on every cycle, cooldowns included; the hold time
  -- needs continuous samples. Rows with hold 0 count without watching.
  for _, child in ipairs(attackEntries(cycle)) do
    if child.params.enabled and catalog.isPull(child.params) and catalog.pullHold(child.params) > 0 then
      local watched = {}
      for _, spec in pairs(attackSpectators(cycle)) do
        if spec ~= player then watched[#watched+1] = catalogActor(spec, cycle) end
      end
      catalog.observePull(pullState.history, pos(), watched, now)
      break
    end
  end
  local creature=target()
  if currentSettings.Training and creature and creature:getName():lower():find("training") then AttackAlignment.reset(true);return end
  if AttackBot.tryRouteUnclog(cycle,creature)then return end
  if tryKnightChallenge(cycle,creature) then return end
  if not creature then AttackAlignment.reset(true);return end

  -- Send support on its own tick, without consuming or waiting for an attack
  -- cooldown. The normal damage rotation resumes on the next 100ms tick.
  if tryDivineEmpowerment(cycle) or tryConfiguredSupport(cycle) then return end
  local attackCoolingDown=attackClientGroupWait(1)>0
  if attackCoolingDown then noteWait('cooldown del grupo de ataque', nil, describeGroup) end

  -- Prepare the next wave / beam during the shared cooldown, while TargetBot
  -- owns actual walking and its antitrap keeps precedence over offensive moves.
  if AttackRotation and AttackRotation.supported[currentSettings.selectedVocation] and not currentSettings.pvpMode then
    tryAdaptiveRotation(cycle,attackCoolingDown)
    return
  end
  AttackAlignment.reset(true)
  if attackCoolingDown then return end

  if g_game.getClientVersion() < 960 or not currentSettings.Cooldown then
    delay(400)
  end

  local follow = ComboFollowCombat and ComboFollowCombat.getState and ComboFollowCombat.getState()
  local autoAim = canAimDirectionalSpells(follow)
  local sidePatterns = {[0]=posN, posE, posS, posW}
  local monstersByDirection = {}
  local bestSide, bestDir = 0, nil
  for _, child in ipairs(attackEntries(cycle)) do
    local entry = child.params
    if entry.enabled and entry.category == 5 and entry.patternCategory == 4 and
      (autoAim or entry.pattern == 8) then
      for direction=0,3 do
        if autoAim or direction==player:getDirection() then
          local amount = getCreaturesInArea(pos(), sidePatterns[direction], 2)
          monstersByDirection[direction] = amount
          if amount > bestSide then bestSide, bestDir = amount, direction end
        end
      end
      break
    end
  end

  -- support functions done, main spells now
          --[[
           entry = {
              creatures = creatures,
              monsters = monsters, (formatted creatures)
              mana = mana,
              count = count,
              minHp = minHp,
              maxHp = maxHp,
              cooldown = cooldown,
              itemId = itemId,
              spell = spell,
              enabled = true,
              category = category,
              patternCategory = patternCategory,
              pattern = pattern,
              tooltip = tooltip,
              description = '['..type..'] '..count.. 'x '..specificMonsters..': '..attackType..', '..categoryName..' ('..minHp..'%-'..maxHp..'%)'
          }
          ]]

  for i, child in ipairs(countOrderedAttackEntries(cycle)) do
    local entry = child.params
    local attackData = entry.itemId > 100 and entry.itemId or entry.spell
    local catalogReady = entry.enabled and not catalog.isChallenge(entry) and
      (not catalog.find(entry.spell) or catalog.ready(entry, currentSettings, attackCatalogState(entry.spell)))
    if entry.enabled and not catalog.isDivineEmpowerment(entry) and catalog.allowed(entry, currentSettings.selectedVocation) and manapercent() >= entry.mana and catalogReady then
      if (type(attackData) == "string" and attackSpellReady(entry.spell)) or (entry.itemId > 100 and (not currentSettings.Visible or findItem(entry.itemId))) then
        -- first PVP scenario
        if entry.category ~= 6 and currentSettings.pvpMode and target():getHealthPercent() >= entry.minHp and target():getHealthPercent() <= entry.maxHp and target():canShoot() then
          if entry.category == 2 then
            return warn("[AttackBot] Area Runes cannot be used in PVP situation!")
          else
            if autoAim and entry.category == 5 and not prepareDirectionalAttack(entry, bestDir, bestSide, follow, true) then return end
            return executeAttackBotAction(entry.category, attackData, entry.cooldown)
          end
        end
        -- pull support (209), whatever type of attack the row was saved as
        if catalog.isPull(entry) then
          if tryPullEntry(entry, cycle) then return end
        -- empowerment
        elseif entry.category == 6 then
          local aimedSpell = catalog.isBarrage(entry) or catalog.isDivineGrenade(entry)
          if (aimedSpell or target():canShoot()) and prepareCatalogAttack(entry, autoAim) then
            local monsterAmount, unsafe, aimPosition = evaluateCatalogAttack(entry, cycle)
            local countMatches = entry.orMore and monsterAmount >= entry.count or not entry.orMore and monsterAmount == entry.count
            -- Apply the same Anti-RS controls to target areas and chains.
            if countMatches and not unsafe and
              (not currentSettings.BlackListSafe or not isBlackListedPlayerInRange(currentSettings.AntiRsRange)) and
              (not currentSettings.Kills or killsToRs() > currentSettings.KillsAmount) then
              if aimedSpell then
                local minimumCooldown = catalog.isDivineGrenade(entry) and 26000 or 4000
                if aimPosition and executeAttackBotAction(entry.category, attackData, math.max(minimumCooldown, entry.cooldown), aimPosition) then return end
              else
                return executeAttackBotAction(entry.category, attackData, entry.cooldown)
              end
            end
          end
        elseif entry.category == 4 and not isBuffed() then
          local monsterAmount = getMonstersInArea(entry.category, nil, nil, entry.minHp, entry.maxHp, false, entry.monsters, cycle)
          if (entry.orMore and monsterAmount >= entry.count or not entry.orMore and monsterAmount == entry.count) and distanceFromPlayer(target():getPosition()) <= entry.pattern then
            return executeAttackBotAction(entry.category, attackData, entry.cooldown)
          end
        --
        elseif entry.category == 1 or entry.category == 3 then
          local monsterAmount = getMonstersInArea(entry.category, nil, nil, entry.minHp, entry.maxHp, false, entry.monsters, cycle)
          if (entry.orMore and monsterAmount >= entry.count or not entry.orMore and monsterAmount == entry.count) and distanceFromPlayer(target():getPosition()) <= entry.pattern then
            return executeAttackBotAction(entry.category, attackData, entry.cooldown)
          end
        elseif entry.category == 5 then
          local pCat = entry.patternCategory
          local pattern = entry.pattern
          if not autoAim or prepareDirectionalAttack(entry, bestDir, bestSide, follow) then
            local countMatches
            if pCat == 4 and pattern == 8 then
              local monsterAmount = monstersByDirection[player:getDirection()] or 0
              countMatches = monsterAmount >= entry.count and
                (not currentSettings.PvpSafe or not hasUnsafePlayerInAttackBotRange(2, cycle))
            else
              local anchorParam = pCat == 4 and player or pos()
              local shape = spellPatterns[pCat][pattern]
              local safe = currentSettings.PvpSafe and shape[2] or false
              local monsterAmount = getMonstersInArea(entry.category, anchorParam, shape[1], entry.minHp, entry.maxHp, safe, entry.monsters, cycle)
              countMatches = entry.orMore and monsterAmount >= entry.count or not entry.orMore and monsterAmount == entry.count
            end
            if countMatches then
              if (not currentSettings.BlackListSafe or not isBlackListedPlayerInRange(currentSettings.AntiRsRange)) and (not currentSettings.Kills or killsToRs() > currentSettings.KillsAmount) then
                return executeAttackBotAction(entry.category, attackData, entry.cooldown)
              end
            end
          end
        elseif entry.category == 2 then
          local pCat = entry.patternCategory
          local safe = currentSettings.PvpSafe and spellPatterns[pCat][entry.pattern][2] or false
          local data = getBestTileByPattern(spellPatterns[pCat][entry.pattern][1], entry.minHp, entry.maxHp, safe, entry.monsters, cycle)
          local monsterAmount
          local pos
          if data then
            monsterAmount = data.amount
            pos = data.pos
          end
          if monsterAmount and (entry.orMore and monsterAmount >= entry.count or not entry.orMore and monsterAmount == entry.count) then
            if (not currentSettings.BlackListSafe or not isBlackListedPlayerInRange(currentSettings.AntiRsRange)) and (not currentSettings.Kills or killsToRs() > currentSettings.KillsAmount) then
              return useWith(attackData, g_map.getTile(pos):getTopUseThing())
            end
          end
        end
      end
    end
  end
end
local attackCycleBusy, attackWakePending = false, false
local function dispatchAttackCycle()
  if attackCycleBusy then return end
  attackCycleBusy=true
  local ok,err=pcall(runAttackCycle)
  attackCycleBusy=false
  traceIdle()
  traceIntervals()
  checkAck()
  if not ok then error(err) end
end
macro(100,dispatchAttackCycle)
local function wakeAttackCycle()
  if attackWakePending or not currentSettings.enabled then return end
  attackWakePending=true
  schedule(0,function()
    attackWakePending=false
    if g_game and g_game.isOnline and not g_game.isOnline()then return end
    dispatchAttackCycle()
  end)
end
requestAttackWake=wakeAttackCycle
if type(onTurn)=='function' then
  onTurn(function(creature,direction)
    if creature==player then directionLog.event('el personaje mira a '..directionLog.name(direction)) end
    if creature==player and (AttackAlignment.waitingDirection==direction or clientCooldownMode()) then wakeAttackCycle() end
  end)
end
if type(onPlayerPositionChange)=='function' then
  onPlayerPositionChange(function(newPos,oldPos)
    if newPos and oldPos then directionLog.event('paso '..(newPos.x-oldPos.x)..','..(newPos.y-oldPos.y)..' a '..newPos.x..','..newPos.y) end
    local vocation=currentSettings.selectedVocation
    -- Each own step re-evaluates the attack (Monk 126; Sorcerer and Druid 158; Knight and Paladin 210).
    local monkStep=(vocation=="Monk" or vocation=="Sorcerer" or vocation=="Druid" or vocation=="Knight" or vocation=="Paladin") and
      not currentSettings.pvpMode and
      newPos and oldPos and newPos.z==oldPos.z and target()
    if monkStep or AttackAlignment.getPlan() then wakeAttackCycle() end
  end)
end
UI.Separator()
