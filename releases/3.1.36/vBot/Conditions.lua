setDefaultTab("HP")

local panelName = "ConditionPanel"
local ui = setupUI([[
Panel
  height: 19

  HelperThemePower
    id: title
    anchors.top: parent.top
    anchors.left: parent.left
    text-align: center
    width: 130
    !text: tr('Conditions')

  HelperThemeButton
    id: conditionList
    anchors.top: prev.top
    anchors.left: prev.right
    anchors.right: parent.right
    margin-left: 3
    height: 17
    text: Setup
]])
ui:setId(panelName)

if type(HealBotConfig[panelName]) ~= "table" then HealBotConfig[panelName] = {} end
local config = HealBotConfig[panelName]

local defaults = {
  enabled = false,
  curePoison = false,
  poisonCost = 20,
  cureCurse = false,
  curseCost = 80,
  cureBleed = false,
  bleedCost = 45,
  cureBurn = false,
  burnCost = 30,
  cureElectrify = false,
  electrifyCost = 22,
  cureParalyse = false,
  paralyseCost = 40,
  paralyseSpell = "utani hur",
  paralyseUseHasteFallback = true,
  paralyseHealStanding = true,
  paralyseHealSpell = "exura",
  paralyseHealCost = 20,
  holdHaste = false,
  hasteCost = 40,
  hasteSpell = "utani hur",
  holdUtamo = false,
  utamoCost = 40,
  holdUtana = false,
  utanaCost = 440,
  holdUtura = false,
  uturaType = "Utura",
  uturaCost = 100,
  ignoreInPz = true,
  pauseWhileAttacking = true,
  -- Cures (exana ...) and Recovery have their own combat rule: casting them while
  -- hunting is the whole point, so they no longer wait for the "pause" option.
  cureInCombat = true
}

if config.curePoison == nil and config.curePosion ~= nil then
  config.curePoison = config.curePosion == true
end

-- Preserve the old attack checkbox choice when loading an unmigrated profile.
if config.pauseWhileAttacking == nil and config.stopHaste ~= nil then
  config.pauseWhileAttacking = config.stopHaste == true
end

for key, value in pairs(defaults) do
  if config[key] == nil then config[key] = value end
end

local numericKeys = {
  "poisonCost", "curseCost", "bleedCost", "burnCost", "electrifyCost",
  "paralyseCost", "paralyseHealCost", "hasteCost",
  "utamoCost", "utanaCost", "uturaCost"
}
for _, key in ipairs(numericKeys) do
  config[key] = tonumber(config[key]) or defaults[key]
end

config.paralyseSpell = tostring(config.paralyseSpell or defaults.paralyseSpell)
config.hasteSpell = tostring(config.hasteSpell or defaults.hasteSpell)
config.uturaType = tostring(config.uturaType or defaults.uturaType)

-- Remove only the obsolete thresholds and the renamed attack option.
local removedOldOptions = config.significantDamage ~= nil or config.cureMinHp ~= nil or
  config.stopHaste ~= nil
config.significantDamage = nil
config.cureMinHp = nil
config.stopHaste = nil

local FAST_INTERVAL = 20

local function saveConfig()
  if type(vBotConfigSave) == "function" then vBotConfigSave("heal") end
end

if removedOldOptions then saveConfig() end

local conditionsWindow
local rootWidget = g_ui.getRootWidget()
if rootWidget then
  local previousWindow = rootWidget:recursiveGetChildById("ConditionsWindow")
  if previousWindow then previousWindow:destroy() end

  conditionsWindow = UI.createWindow("ConditionsWindow", rootWidget)
  conditionsWindow:hide()

  conditionsWindow.onVisibilityChange = function(widget, visible)
    if not visible then saveConfig() end
  end

  local function bindSpin(widget, key)
    widget:setValue(tonumber(config[key]) or defaults[key] or 0)
    widget.onValueChange = function(changedWidget, value)
      config[key] = tonumber(value) or defaults[key] or 0
    end
  end

  local function bindCheck(widget, key)
    widget:setChecked(config[key] == true)
    widget.onClick = function(changedWidget)
      config[key] = not config[key]
      changedWidget:setChecked(config[key])
    end
  end

  local function bindText(widget, key)
    widget:setText(tostring(config[key] or ""))
    widget.onTextChange = function(changedWidget, text)
      config[key] = tostring(text or "")
    end
  end

  bindCheck(conditionsWindow.Anti.CureParalyse, "cureParalyse")
  bindSpin(conditionsWindow.Anti.ParalyseCost, "paralyseCost")
  bindText(conditionsWindow.Anti.ParalyseSpell, "paralyseSpell")
  bindCheck(conditionsWindow.Anti.UseHasteFallback, "paralyseUseHasteFallback")
  bindCheck(conditionsWindow.Anti.HealStanding, "paralyseHealStanding")
  bindText(conditionsWindow.Anti.HealSpell, "paralyseHealSpell")
  bindSpin(conditionsWindow.Anti.HealCost, "paralyseHealCost")

  bindCheck(conditionsWindow.Cure.CurePoison, "curePoison")
  bindSpin(conditionsWindow.Cure.PoisonCost, "poisonCost")
  bindCheck(conditionsWindow.Cure.CureCurse, "cureCurse")
  bindSpin(conditionsWindow.Cure.CurseCost, "curseCost")
  bindCheck(conditionsWindow.Cure.CureBleed, "cureBleed")
  bindSpin(conditionsWindow.Cure.BleedCost, "bleedCost")
  bindCheck(conditionsWindow.Cure.CureBurn, "cureBurn")
  bindSpin(conditionsWindow.Cure.BurnCost, "burnCost")
  bindCheck(conditionsWindow.Cure.CureElectrify, "cureElectrify")
  bindSpin(conditionsWindow.Cure.ElectrifyCost, "electrifyCost")

  bindCheck(conditionsWindow.Hold.HoldHaste, "holdHaste")
  bindSpin(conditionsWindow.Hold.HasteCost, "hasteCost")
  bindText(conditionsWindow.Hold.HasteSpell, "hasteSpell")
  bindCheck(conditionsWindow.Hold.HoldUtamo, "holdUtamo")
  bindSpin(conditionsWindow.Hold.UtamoCost, "utamoCost")
  bindCheck(conditionsWindow.Hold.HoldUtana, "holdUtana")
  bindSpin(conditionsWindow.Hold.UtanaCost, "utanaCost")
  bindCheck(conditionsWindow.Hold.HoldUtura, "holdUtura")
  bindSpin(conditionsWindow.Hold.UturaCost, "uturaCost")
  conditionsWindow.Hold.UturaType:setOption(config.uturaType)
  conditionsWindow.Hold.UturaType.onOptionChange = function(widget)
    local option = widget:getCurrentOption()
    config.uturaType = option and option.text or "Utura"
  end
  bindCheck(conditionsWindow.Hold.IgnoreInPz, "ignoreInPz")
  bindCheck(conditionsWindow.Hold.PauseWhileAttacking, "pauseWhileAttacking")
  bindCheck(conditionsWindow.Cure.CureInCombat, "cureInCombat")

  conditionsWindow.closeButton.onClick = function()
    conditionsWindow:hide()
  end
end

local lastCastAt = 0
local nextParalyseAttempt = 0
local nextParalyseCandidate = 1
local antiStandingMode
local utanaCast = nil
local nextCureCheck = 0
local nextLongCheck = 0
local controllerRunning = false
local controllerOffReset = false
local hasteStatus = "Esperando comprobacion"
local RECOVERY_DURATION = 60000 -- MythicOT effect duration, not its cooldown
local recoveryEffectUntil = nil
local recoveryPendingUntil = 0
local lastRecoveryConfirmedAt = nil
local observedSpellCooldowns = {}
local observedGroupCooldowns = {}
local unobservedCooldownSince = {}
local latestPlayerStates, latestPlayerStatesAt
local antiStatus = "Esperando comprobacion"
local antiDetail = antiStatus
storage = storage or {}
if type(storage.conditionsAntiParalyze) ~= "table" then storage.conditionsAntiParalyze = {} end
local antiDiagnostic = storage.conditionsAntiParalyze
antiDiagnostic.version = "standing-heal-1"
antiDiagnostic.attempts = {}

local function setAntiStatus(status, detail)
  detail = detail or status
  if status == antiStatus and detail == antiDetail then return end
  antiStatus, antiDetail = status, detail
  antiDiagnostic.status, antiDiagnostic.detail = status, detail
  antiDiagnostic.at = now
  if conditionsWindow and conditionsWindow.Anti.AntiStatus then
    conditionsWindow.Anti.AntiStatus:setText(status)
    conditionsWindow.Anti.AntiStatus:setTooltip(detail)
  end
end

-- What the cures and Recovery are doing right now, shown under "Curar condiciones"
-- so a cure that does not fire always has a visible reason.
local cureStatus, cureDetail = "Curas: esperando", "Curas: esperando"
local recoveryStatus, recoveryDetail = nil, nil

local function refreshStatusLabel()
  if not (conditionsWindow and conditionsWindow.Cure and conditionsWindow.Cure.CureStatus) then return end
  local text, detail = cureStatus, cureDetail
  if recoveryStatus then
    text = text .. "\n" .. recoveryStatus
    detail = detail .. "\n" .. (recoveryDetail or recoveryStatus)
  end
  conditionsWindow.Cure.CureStatus:setText(text)
  conditionsWindow.Cure.CureStatus:setTooltip(detail)
end

local function setCureStatus(status, detail)
  detail = detail or status
  if status == cureStatus and detail == cureDetail then return end
  cureStatus, cureDetail = status, detail
  refreshStatusLabel()
end

local function setRecoveryStatus(status, detail)
  detail = detail or status
  if status == recoveryStatus and detail == recoveryDetail then return end
  recoveryStatus, recoveryDetail = status, detail
  refreshStatusLabel()
end

local function consoleLog(level, message, detail)
  if type(RinoConsole) ~= "table" or type(RinoConsole.valid) ~= "function" then return end
  local ok, valid = pcall(RinoConsole.valid)
  if ok and valid then pcall(RinoConsole.log, level, "Conditions", message, detail) end
end

-- A blocked cure is logged once per reason (and at most every 4 s), never per tick.
local lastBlockedKey, lastBlockedLogAt = nil, 0
local function logBlocked(key, message, detail)
  if key == lastBlockedKey or now - lastBlockedLogAt < 4000 then return end
  lastBlockedKey, lastBlockedLogAt = key, now
  consoleLog("info", message, detail)
end

local function currentPing()
  if not g_game or not g_game.getPing then return 0 end
  local ok, value = pcall(function() return g_game.getPing() end)
  return ok and math.max(0, tonumber(value) or 0) or 0
end

local function castDelay(minimum)
  return math.max(tonumber(minimum) or 150, math.min(450, currentPing() + 80))
end

local function spellOnCooldown(spell)
  if type(getSpellCoolDown) ~= "function" then return false end
  local ok, active = pcall(getSpellCoolDown, spell)
  return ok and active == true
end

-- A cooldown icon can keep a stale "active" flag. A deadline received from the
-- server is authoritative; an icon seen active with no deadline only blocks for
-- the time the cooldown is expected to last, so it can never block forever.
local function gateCooldown(key, nativeActive, expiresAt, expectedDuration)
  if expiresAt and now < expiresAt then return true end
  if nativeActive ~= true then unobservedCooldownSince[key] = nil; return false end
  if expiresAt then return false end -- expired server cooldown; stale icon
  unobservedCooldownSince[key] = unobservedCooldownSince[key] or now
  return now - unobservedCooldownSince[key] < math.max(300, tonumber(expectedDuration) or 1000)
end

local function groupCooldownActive(groupId)
  local cooldown = modules and modules.game_cooldown
  local nativeActive
  if cooldown and type(cooldown.isGroupCooldownIconActive) == "function" then
    local ok, active = pcall(function()
      return cooldown.isGroupCooldownIconActive(groupId)
    end)
    if ok then nativeActive = active == true end
  end
  return gateCooldown("group:" .. groupId, nativeActive, observedGroupCooldowns[groupId], 1000)
end

local function normalizedSpell(spell)
  return tostring(spell or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
end

-- Cooldown widgets can retain an active flag. Actual protocol durations are
-- authoritative for Anti-Paralyze and Haste; an old flag cannot block them forever.
if type(onSpellCooldown) == "function" then
  onSpellCooldown(function(iconId, duration)
    iconId, duration = tonumber(iconId), tonumber(duration)
    if iconId and duration then observedSpellCooldowns[iconId] = now + math.max(0, duration) end
  end)
end
if type(onGroupSpellCooldown) == "function" then
  onGroupSpellCooldown(function(groupId, duration)
    groupId, duration = tonumber(groupId), tonumber(duration)
    if groupId and duration then observedGroupCooldowns[groupId] = now + math.max(0, duration) end
  end)
end

local function antiSpellOnCooldown(spell)
  local data
  if type(getSpellData) == "function" then
    local ok, value = pcall(getSpellData, spell)
    if ok and type(value) == "table" then data = value end
  end
  local gate = gateCooldown
  local cd = modules and modules.game_cooldown
  if data and tonumber(data.id) and cd and type(cd.isCooldownIconActive) == "function" then
    local id = tonumber(data.id)
    local ok, active = pcall(cd.isCooldownIconActive, id)
    if ok then
      local blocked = gate("icon:" .. id, active, observedSpellCooldowns[id], data.exhaustion)
      if type(data.group) == "table" then
        for groupId, duration in pairs(data.group) do
          groupId = tonumber(groupId)
          if groupId then
            local groupOk, groupActive = false, nil
            if type(cd.isGroupCooldownIconActive) == "function" then
              groupOk, groupActive = pcall(cd.isGroupCooldownIconActive, groupId)
            end
            local groupBlocked = gate("group:" .. groupId, groupActive,
              observedGroupCooldowns[groupId], duration)
            blocked = groupBlocked or blocked
            if not groupOk and not observedGroupCooldowns[groupId] and spellOnCooldown(spell) then
              blocked = gate("spell:" .. spell, true, nil, data.exhaustion) or blocked
            end
          end
        end
      end
      return blocked
    end
  end
  -- Keep received cooldown deadlines effective on clients without the
  -- individual icon/group accessors as well.
  if data then
    local expiresAt = observedSpellCooldowns[tonumber(data.id)]
    if expiresAt and now < expiresAt then return true end
    if type(data.group) == "table" then
      for groupId in pairs(data.group) do
        expiresAt = observedGroupCooldowns[tonumber(groupId)]
        if expiresAt and now < expiresAt then return true end
      end
    end
  end
  return gate("spell:" .. spell, spellOnCooldown(spell), nil, data and data.exhaustion)
end

local function isRecoverySpell(spell)
  spell = normalizedSpell(spell)
  return spell == "utura" or spell == "utura gran"
end

local function recoveryWallTime()
  if not os or type(os.time) ~= "function" then return nil end
  local ok, value = pcall(os.time)
  return ok and tonumber(value) or nil
end

local function confirmRecoveryEffect()
  recoveryEffectUntil = now + RECOVERY_DURATION
  recoveryPendingUntil = 0
  lastRecoveryConfirmedAt = now
  local wallTime = recoveryWallTime()
  if wallTime then
    -- Wall time survives reloading the bot and restarting the client. Allow
    -- one extra second for its lower precision; live timing uses milliseconds.
    config.recoveryEffectExpiresAt = wallTime + RECOVERY_DURATION / 1000 + 1
    saveConfig()
  end
end

local function recoveryEffectActive()
  if recoveryEffectUntil == nil then
    local wallTime = recoveryWallTime()
    local remaining = wallTime and (tonumber(config.recoveryEffectExpiresAt) or 0) - wallTime or 0
    if remaining > 0 and remaining <= RECOVERY_DURATION / 1000 + 1 then
      recoveryEffectUntil = now + remaining * 1000
    else
      recoveryEffectUntil = 0
    end
  end
  return now < recoveryEffectUntil or now < recoveryPendingUntil
end

-- Confirm actual casts, including manual casts and casts while Conditions is
-- off. Sending a phrase alone must not lock Recovery for a full minute if the
-- server rejects it. Both Recovery variants share the same effect timer.
if type(onTalk) == "function" then
  onTalk(function(name, level, mode, text)
    if not isRecoverySpell(text) then return end
    local ok, ownName = pcall(function()
      local localPlayer = player
      if not localPlayer and g_game and g_game.getLocalPlayer then
        localPlayer = g_game.getLocalPlayer()
      end
      return localPlayer and localPlayer:getName()
    end)
    if ok and ownName and name == ownName then confirmRecoveryEffect() end
  end)
end

if type(onSpellCooldown) == "function" then
  onSpellCooldown(function(iconId, duration)
    if type(getSpellData) ~= "function" then return end
    for _, spell in ipairs({"utura", "utura gran"}) do
      local ok, data = pcall(getSpellData, spell)
      if ok and type(data) == "table" and tonumber(data.id) == tonumber(iconId) then
        -- The phrase and cooldown can confirm the same cast almost together.
        if not lastRecoveryConfirmedAt or now - lastRecoveryConfirmedAt > 1500 then
          confirmRecoveryEffect()
        end
        return
      end
    end
  end)
end

local lastMovementPosition = nil
local lastMovementAt = nil
local function playerWalkingNow()
  local ok, walking, position = pcall(function()
    local localPlayer = g_game and g_game.getLocalPlayer and g_game.getLocalPlayer() or player
    return localPlayer and localPlayer:isWalking(), localPlayer and localPlayer:getPosition()
  end)
  if not ok then return false end
  if position then
    if lastMovementPosition and position.z == lastMovementPosition.z then
      if position.x ~= lastMovementPosition.x or position.y ~= lastMovementPosition.y then
        lastMovementAt = now
      end
    else
      lastMovementAt = nil
    end
    lastMovementPosition = {x=position.x, y=position.y, z=position.z}
  end
  -- isWalking can be false between CaveBot steps. Actual movement also counts
  -- for a short interval; standing still never keeps renewing this interval.
  return walking == true or (lastMovementAt ~= nil and now >= lastMovementAt and now-lastMovementAt <= 250)
end

local function isHasteSpell(spell)
  return spell:match("^utani%s") ~= nil or
    spell == normalizedSpell(config.hasteSpell)
end

local combatActive
local hasteConditionsBlocked

local function castManaged(spell, minimumDelay, urgent)
  spell = normalizedSpell(spell)
  if spell == "" then return false end
  -- Recovery is always blocked in PZ, regardless of the general pause option.
  if isRecoverySpell(spell) and isInPz() then return false end
  -- Poison cure and Recovery wait for combat to finish only when the user turned
  -- off "Curas y Recovery en combate"; this guard covers every cast path.
  if config.cureInCombat == false and (spell == "exana pox" or isRecoverySpell(spell)) and
      combatActive() then return false end
  -- A paralyzed character may be unable to walk. Reserve the movement gate
  -- for maintained Haste.
  if not urgent and isHasteSpell(spell) then
    if not playerWalkingNow() or hasteConditionsBlocked() then return false end
  end
  if urgent then
    if type(say) ~= "function" then return false end
    -- No shared spell queue can acknowledge an urgent cast without sending it.
    local ok, sent = pcall(say, spell)
    if ok and sent ~= false then lastCastAt = now; return true end
    return false
  end
  -- Same stale-icon-safe check for every spell: a leftover "active" icon must not
  -- keep a cure or Recovery from being sent.
  if antiSpellOnCooldown(spell) then return false end

  local delay = castDelay(minimumDelay)
  if not urgent and now - lastCastAt < delay then return false end

  if TargetBot and type(TargetBot.saySpell) == "function" then
    local ok, sent = pcall(TargetBot.saySpell, spell, delay)
    if ok and sent == true then
      lastCastAt = now
      return true
    end
    return false
  end

  if type(say) == "function" then
    local ok, sent = pcall(say, spell)
    if ok and sent ~= false then
      lastCastAt = now
      return true
    end
  end
  return false
end

local function conditionActive(check)
  if type(check) ~= "function" then return false end
  local ok, active = pcall(check)
  return ok and active == true
end

local function readPlayerStates()
  -- Use the fresh native event even if the getter is a frame behind it.
  if latestPlayerStatesAt and now - latestPlayerStatesAt < FAST_INTERVAL then return latestPlayerStates end
  local ok, states = pcall(function()
    local localPlayer = g_game and g_game.getLocalPlayer and g_game.getLocalPlayer() or player
    return localPlayer and localPlayer:getStates()
  end)
  if ok and tonumber(states) then return tonumber(states) end
  return latestPlayerStates
end

local function statesHaveParalysis(states)
  local constants = PlayerStates or (modules and modules.gamelib and modules.gamelib.PlayerStates)
  local mask = type(constants) == "table" and tonumber(constants.Paralyze) or 32
  mask = mask and mask > 0 and mask or 32
  return math.floor(states / mask) % 2 == 1
end

local function paralyzedNow(states)
  if type(states) == "number" then return statesHaveParalysis(states) end
  return conditionActive(isParalyzed)
end

-- Cures read the condition bits of the player states directly (names from the
-- client's PlayerStates table, standard bit values as fallback) and also accept
-- the bot's own detector, so a client where one of the two does not report a
-- condition still gets cured.
local CURES = {
  {key = "poison", label = "Veneno", enabled = "curePoison", cost = "poisonCost", spell = "exana pox",
    names = {"Poison"}, mask = 1, native = function() return isPoisioned end},
  {key = "curse", label = "Maldicion", enabled = "cureCurse", cost = "curseCost", spell = "exana mort",
    names = {"Cursed"}, mask = 2048, native = function() return isCursed end},
  {key = "bleed", label = "Sangrado", enabled = "cureBleed", cost = "bleedCost", spell = "exana kor",
    names = {"Bleeding"}, mask = 32768, native = function() return isBleeding end},
  {key = "burn", label = "Fuego", enabled = "cureBurn", cost = "burnCost", spell = "exana flam",
    names = {"Burn", "Burning"}, mask = 2, native = function() return isBurning end},
  {key = "electrify", label = "Energia", enabled = "cureElectrify", cost = "electrifyCost", spell = "exana vis",
    names = {"Energy", "Electrified"}, mask = 4, native = function() return isEnergized end}
}

local function stateBit(states, names, defaultMask)
  local constants = PlayerStates or (modules and modules.gamelib and modules.gamelib.PlayerStates)
  local mask
  if type(constants) == "table" then
    for _, name in ipairs(names) do
      local value = tonumber(constants[name])
      if value and value > 0 then mask = value; break end
    end
  end
  mask = mask or defaultMask
  return math.floor(states / mask) % 2 == 1
end

local function cureConditionPresent(cure, states)
  if type(states) == "number" and stateBit(states, cure.names, cure.mask) then return true end
  return conditionActive(cure.native())
end

local function attackActive()
  local creature
  if g_game and type(g_game.getAttackingCreature) == "function" then
    local ok, value = pcall(g_game.getAttackingCreature)
    if ok then creature = value end
  end
  if not creature and type(target) == "function" then
    local ok, value = pcall(target)
    if ok then creature = value end
  end
  if creature then
    -- PvP and PvE targets count alike. Ignore a dead target left during looting.
    local hpOk, health = pcall(function() return creature:getHealthPercent() end)
    if not hpOk or not tonumber(health) or tonumber(health) > 0 then return true end
  elseif g_game and conditionActive(g_game.isAttacking) then
    return true
  end
  return false
end

combatActive = function()
  -- Poison cure and Recovery retain their stricter incoming-combat protection.
  if conditionActive(isInFight) or conditionActive(hasSwords) then return true end
  local states = readPlayerStates()
  if type(states) == "number" then
    local constants = PlayerStates or (modules and modules.gamelib and modules.gamelib.PlayerStates)
    local mask = type(constants) == "table" and tonumber(constants.Swords) or 128
    mask = mask and mask > 0 and mask or 128
    if math.floor(states / mask) % 2 == 1 then return true end
  end
  if attackActive() then return true end

  -- Cover target switches and being surrounded before the swords state arrives.
  -- The vBot helper uses the current floor and excludes player summons.
  if type(getMonsters) == "function" then
    local ok, amount = pcall(getMonsters, 7, false)
    if ok and (tonumber(amount) or 0) > 0 then return true end
  end
  return false
end

hasteConditionsBlocked = function()
  if config.ignoreInPz and isInPz() then return "Pausado en PZ" end
  -- Swords can outlast a fight, and a nearby monster may never attack us.
  -- Haste follows the attack checkbox rather than the cure/recovery threat scan.
  if config.pauseWhileAttacking and attackActive() then return "Haste pausado: ataque activo" end
  return false
end

-- Buffs (Utamo, Utana): PZ option plus the "pause in combat" option.
local function normalConditionsBlocked()
  if config.ignoreInPz and isInPz() then return "Pausado en PZ" end
  if config.pauseWhileAttacking and combatActive() then return "Pausado en combate (PvE/PvP)" end
  return false
end

-- Cures and Recovery: PZ option plus their own combat option, which is ON by
-- default because curing while hunting is their purpose.
local function cureConditionsBlocked()
  if config.ignoreInPz and isInPz() then return "Pausado en PZ" end
  if config.cureInCombat == false and combatActive() then return "Esperando salir de combate" end
  return false
end

local function resetAntiParalyse()
  nextParalyseAttempt = 0
  nextParalyseCandidate = 1
  antiStandingMode = nil
end

local function tryAntiParalyse()
  if not config.cureParalyse then
    resetAntiParalyse()
    setAntiStatus("Anti desactivado")
    return false
  end
  local states = readPlayerStates()
  if not paralyzedNow(states) then
    resetAntiParalyse()
    setAntiStatus("Sin paralisis")
    return false
  end

  local standing = config.paralyseHealStanding == true and not playerWalkingNow()
  if antiStandingMode ~= standing then
    antiStandingMode = standing
    nextParalyseCandidate = 1
  end
  if now < nextParalyseAttempt then return true end

  local candidates = {
    {spell = normalizedSpell(standing and config.paralyseHealSpell or config.paralyseSpell),
      cost = tonumber(standing and config.paralyseHealCost or config.paralyseCost) or 0}
  }
  -- Stationary mode never falls back to haste, even with low mana or a healing
  -- cooldown. The user's chosen healing spell keeps that turn.
  if standing and not candidates[1].spell:match("^exura%s") and candidates[1].spell ~= "exura" then
    setAntiStatus("Configura una cura (exura...)", "Quieto: escribe exura, exura vita u otra cura exura; no se enviara Haste.")
    return true
  end

  if not standing and config.paralyseUseHasteFallback then
    local fallback = normalizedSpell(config.hasteSpell)
    local cost = tonumber(config.hasteCost) or 0
    if fallback == "" or fallback == candidates[1].spell then
      fallback, cost = defaults.hasteSpell, defaults.hasteCost
    end
    if fallback ~= candidates[1].spell then
      candidates[#candidates + 1] = {spell = fallback, cost = cost}
    end
  end

  -- If the condition remains after a sent spell, try the other candidate on
  -- the next retry instead of assuming that sending the primary cured it.
  local blocked, rejected = {}, false
  local availableMana = tonumber(mana()) or 0
  for offset = 0, #candidates - 1 do
    local index = ((nextParalyseCandidate - 1 + offset) % #candidates) + 1
    local candidate = candidates[index]
    if candidate.spell == "" then
      table.insert(blocked, "Hechizo principal vacio")
    elseif availableMana < candidate.cost then
      table.insert(blocked, candidate.spell .. ": mana " .. availableMana .. "/" .. candidate.cost)
    elseif antiSpellOnCooldown(candidate.spell) then
      table.insert(blocked, candidate.spell .. ": cooldown activo")
    else
      local sent = castManaged(candidate.spell, nil, true)
      table.insert(antiDiagnostic.attempts, {at = now, spell = candidate.spell, sent = sent,
        mana = availableMana, states = states})
      while #antiDiagnostic.attempts > 8 do table.remove(antiDiagnostic.attempts, 1) end
      if sent then
        if not paralyzedNow(readPlayerStates()) then
          resetAntiParalyse()
          setAntiStatus("Sin paralisis")
          return true
        end
        nextParalyseAttempt = now + math.max(90, math.min(500, currentPing() + 40))
        nextParalyseCandidate = (index % #candidates) + 1
        setAntiStatus("Enviado: " .. candidate.spell,
          "Paralisis activa. Enviado " .. candidate.spell .. "; esperando que desaparezca el estado.")
        return true
      end
      rejected = true
      table.insert(blocked, candidate.spell .. ": envio rechazado")
    end
  end
  if rejected then nextParalyseAttempt = now + 90 end
  setAntiStatus(rejected and "Reintentando envio" or "Esperando mana/cooldown", table.concat(blocked, " | "))
  return true
end

local function tryHoldUtamo()
  if not config.holdUtamo then return false end
  if hasManaShield() or mana() < (tonumber(config.utamoCost) or 0) then return false end
  return castManaged("utamo vita", 300)
end

-- Levels of the haste spells (opentibiabr/canary spells/support). Below the level the server
-- refuses the spell: use Haste (utani hur, 14) meanwhile, or wait (change 109).
local hasteLevels = {["utani hur"] = 14, ["utani gran hur"] = 20, ["utani tempo hur"] = 25, ["utamo tempo san"] = 55}
local function tryHoldHaste()
  if not config.holdHaste then hasteStatus = "Mantener Haste desactivado"; return false end
  if not playerWalkingNow() then hasteStatus = "Quieto; esperando movimiento"; return false end
  if hasHaste() then hasteStatus = "Efecto de velocidad activo"; return false end
  local spell, cost = config.hasteSpell, tonumber(config.hasteCost) or 0
  local needed = hasteLevels[normalizedSpell(spell)]
  local okLevel, current = pcall(function() return type(level) == "function" and tonumber(level()) or nil end)
  current = okLevel and current or nil
  if needed and current and current < needed then
    if current >= hasteLevels["utani hur"] then
      spell, cost = "utani hur", 60
    else
      hasteStatus = "Nivel " .. current .. ": el haste pide nivel " .. hasteLevels["utani hur"]; return false
    end
  end
  if mana() < cost then hasteStatus = "Mana insuficiente"; return false end
  local sent = castManaged(spell, 300)
  hasteStatus = sent and "Hechizo enviado; esperando efecto" or "Esperando cooldown o turno para lanzar"
  return sent
end

local cureTracker = {}
local CURE_MAX_TRIES, CURE_TRY_WINDOW, CURE_PAUSE = 5, 4000, 6000

local function anyCureEnabled()
  for _, cure in ipairs(CURES) do
    if config[cure.enabled] then return true end
  end
  return false
end

-- First enabled cure whose condition is present, or nil. Used to explain why a
-- cure is held back (PZ / combat) without logging while nothing needs curing.
local function pendingCure()
  local states = readPlayerStates()
  for _, cure in ipairs(CURES) do
    if config[cure.enabled] and cureConditionPresent(cure, states) then return cure end
  end
  return nil
end

local function tryCureConditions()
  if not anyCureEnabled() then setCureStatus("Curas desactivadas"); return false end

  local states = readPlayerStates()
  local present, firstReason, firstKey = false, nil, nil
  local function hold(key, reason)
    if not firstReason then firstReason, firstKey = reason, key end
  end

  -- Every enabled and present condition gets its turn: one that cannot be sent
  -- right now (cost, cooldown, a refused send) must not starve the next one.
  for _, cure in ipairs(CURES) do
    local tracker = cureTracker[cure.key]
    if config[cure.enabled] and cureConditionPresent(cure, states) then
      present = true
      if not tracker then tracker = {count = 0, first = now, pausedUntil = 0}; cureTracker[cure.key] = tracker end
      local cost = tonumber(config[cure.cost]) or 0
      if now < tracker.pausedUntil then
        hold(cure.key .. ":paused", cure.label .. ": sigue activo tras " .. CURE_MAX_TRIES .. " intentos")
      elseif mana() < cost then
        hold(cure.key .. ":mana", cure.label .. ": mana " .. mana() .. "/" .. cost)
      elseif groupCooldownActive(2) then
        hold(cure.key .. ":group", cure.label .. ": cooldown de curacion")
      elseif antiSpellOnCooldown(cure.spell) then
        hold(cure.key .. ":cooldown", cure.label .. ": cooldown de " .. cure.spell)
      elseif castManaged(cure.spell, 450) then
        if now - tracker.first > CURE_TRY_WINDOW then tracker.count, tracker.first = 0, now end
        tracker.count = tracker.count + 1
        if tracker.count >= CURE_MAX_TRIES then
          -- The condition survived several sends (server refused, or a wrong
          -- detection): stop hammering the server and say so.
          tracker.pausedUntil = now + CURE_PAUSE
          tracker.count, tracker.first = 0, now
          consoleLog("warn", cure.label .. ": " .. cure.spell .. " no la quita tras " .. CURE_MAX_TRIES ..
            " intentos; pauso " .. CURE_PAUSE / 1000 .. " s",
            "Revisa si el servidor permite ese hechizo en combate o si hay mana/cooldown real.")
        end
        setCureStatus("Curando: " .. cure.label, "Enviado " .. cure.spell)
        consoleLog("action", "Enviado " .. cure.spell)
        return true
      else
        hold(cure.key .. ":queue", cure.label .. ": esperando turno de hechizo")
      end
    elseif tracker then
      cureTracker[cure.key] = nil
    end
  end

  if not present then
    setCureStatus("Sin condiciones")
  else
    setCureStatus(firstReason)
    logBlocked(firstKey, "Cura retenida: " .. firstReason)
  end
  return false
end

local recoverySentAt, recoveryAwaitUntil, recoveryMisses, recoveryRetryAt = nil, 0, 0, 0

-- Recovery (Utura / Utura Gran) is renewed when its 60 s effect is gone. The cast
-- no longer depends on canCast(): that helper reads the same stale cooldown icon
-- and the spell-data mana/level, and a false there silently blocked Recovery forever.
local function tryRecovery(blockedReason)
  if not config.holdUtura then setRecoveryStatus(nil); return false end

  -- A send that is neither confirmed by the spoken words nor by its cooldown icon
  -- by the end of the confirmation window counts as a miss; retries back off.
  if recoverySentAt and now >= recoveryAwaitUntil then
    if lastRecoveryConfirmedAt and lastRecoveryConfirmedAt >= recoverySentAt then
      recoveryMisses = 0
    else
      recoveryMisses = recoveryMisses + 1
      recoveryRetryAt = now + math.min(30000, 3000 * recoveryMisses)
      consoleLog("warn", "Recovery enviado sin confirmacion (" .. recoveryMisses .. ")",
        "El servidor no mostro el hechizo ni su cooldown; reintento en " ..
        math.floor((recoveryRetryAt - now) / 1000) .. " s.")
    end
    recoverySentAt = nil
  end

  if blockedReason then setRecoveryStatus("Recovery: " .. blockedReason); return false end
  if isInPz() then setRecoveryStatus("Recovery: no se lanza en PZ"); return false end
  if recoveryEffectActive() then
    local remaining = math.max(0, math.floor(((recoveryEffectUntil or 0) - now) / 1000))
    setRecoveryStatus(remaining > 0 and ("Recovery: activo (" .. remaining .. " s)") or "Recovery: confirmando")
    return false
  end
  if now < recoveryRetryAt then
    setRecoveryStatus("Recovery: sin confirmar, reintento en " .. math.ceil((recoveryRetryAt - now) / 1000) .. " s")
    return false
  end
  local cost = tonumber(config.uturaCost) or 0
  if mana() < cost then setRecoveryStatus("Recovery: mana " .. mana() .. "/" .. cost); return false end
  if antiSpellOnCooldown(config.uturaType) then setRecoveryStatus("Recovery: cooldown"); return false end
  if groupCooldownActive(2) then setRecoveryStatus("Recovery: cooldown de curacion"); return false end

  if castManaged(config.uturaType, 700) then
    local confirmWindow = math.max(1500, math.min(3000, currentPing() * 2 + 300))
    recoverySentAt, recoveryAwaitUntil = now, now + confirmWindow
    if not lastRecoveryConfirmedAt or lastRecoveryConfirmedAt < now then
      recoveryPendingUntil = now + confirmWindow
    end
    if type(onTalk) ~= "function" and type(onSpellCooldown) ~= "function" then
      confirmRecoveryEffect()
    end
    setRecoveryStatus("Recovery: enviado")
    consoleLog("action", "Enviado " .. config.uturaType)
    return true
  end
  setRecoveryStatus("Recovery: esperando turno de hechizo")
  return false
end

local function tryLongConditions(buffBlocked, cureBlocked)
  if tryRecovery(cureBlocked) then return true end

  if not buffBlocked and config.holdUtana and mana() >= (tonumber(config.utanaCost) or 0) and
      (not utanaCast or now - utanaCast > 120000) then
    if castManaged("utana vid", 700) then
      utanaCast = now
      return true
    end
  end

  return false
end

local function runController()
  if controllerRunning or (not config.enabled and controllerOffReset) then return end
  controllerRunning = true

  local ok, err = pcall(function()
    if not config.enabled then
      resetAntiParalyse()
      hasteStatus = "Conditions desactivado"
      setAntiStatus("Conditions desactivado")
      setCureStatus("Conditions desactivado")
      setRecoveryStatus(nil)
      controllerOffReset = true
      return
    end

    controllerOffReset = false
    playerWalkingNow()
    if tryAntiParalyse() then return end
    local buffBlocked = normalConditionsBlocked()
    if not buffBlocked and tryHoldUtamo() then return end
    local hasteBlocked = hasteConditionsBlocked()
    if hasteBlocked then hasteStatus = hasteBlocked
    elseif tryHoldHaste() then return end

    -- Cures and Recovery no longer stop just because the buff pause is on.
    local cureBlocked = cureConditionsBlocked()
    if now >= nextCureCheck then
      nextCureCheck = now + 40
      if not cureBlocked then
        if tryCureConditions() then return end
      elseif anyCureEnabled() then
        local cure = pendingCure()
        if cure then
          setCureStatus(cure.label .. ": " .. cureBlocked)
          logBlocked(cure.key .. ":" .. cureBlocked, "Cura retenida: " .. cure.label .. ": " .. cureBlocked)
        else
          setCureStatus(cureBlocked)
        end
      else
        setCureStatus("Curas desactivadas")
      end
    end

    if now >= nextLongCheck then
      nextLongCheck = now + 250
      tryLongConditions(buffBlocked, cureBlocked)
    end
  end)

  controllerRunning = false
  if not ok then error(err) end
end

local function setEnabled(enabled)
  config.enabled = enabled == true
  lastMovementPosition, lastMovementAt = nil, nil
  ui.title:setOn(config.enabled)
  if config.enabled then
    controllerOffReset = false
    nextCureCheck = now + 100
  end
  saveConfig()
end

ui.title:setOn(config.enabled)
ui.title.onClick = function()
  setEnabled(not config.enabled)
end

ui.conditionList.onClick = function()
  if not conditionsWindow then return end
  conditionsWindow:show()
  conditionsWindow:raise()
  conditionsWindow:focus()
end

Conditions = {
  show = function()
    if ui.conditionList and ui.conditionList.onClick then ui.conditionList.onClick() end
  end,
  getHasteStatus = function()
    if not config.enabled then return "Conditions desactivado" end
    if not config.holdHaste then return "Mantener Haste desactivado" end
    return hasteStatus
  end,
  getAntiParalyseStatus = function() return antiDetail end,
  getCureStatus = function()
    if not config.enabled then return "Conditions desactivado" end
    if recoveryStatus then return cureStatus .. " | " .. recoveryStatus end
    return cureStatus
  end,
  isOn = function() return config.enabled == true end,
  setOn = function() setEnabled(true) end,
  setOff = function() setEnabled(false) end
}

macro(FAST_INTERVAL, function()
  runController()
end)

onPlayerHealthChange(function()
  if config.enabled then runController() end
end)

onManaChange(function()
  if config.enabled then runController() end
end)

if type(onStatesChange) == "function" then
  onStatesChange(function(localPlayer, states, oldStates)
    latestPlayerStates = tonumber(states)
    latestPlayerStatesAt = latestPlayerStates and now or nil
    if latestPlayerStates and not statesHaveParalysis(latestPlayerStates) then
      resetAntiParalyse()
    end
    if config.enabled then runController() end
  end)
end
