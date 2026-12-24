CaveBot.Extensions.SupplyCheck = {}

-- Refill trips for other modules (Auto Party leader relay, kicks while the leader is away):
-- seq grows each time a check sends the character to refill; away stays true until the route
-- reaches that check's hunt label again (label row or go to label). hits[label] = labelSeq of
-- the last time each label was reached, so a missed tick or a reload cannot lose the return.
local refillTrip = {seq = 0, labelSeq = 0, away = false, hits = {}}
CaveBot.Extensions.SupplyCheck.trip = refillTrip
CaveBot.Extensions.SupplyCheck.reachedLabel = function(value)
  if type(value) ~= "string" then return end
  local label = value:trim():lower()
  refillTrip.labelSeq = refillTrip.labelSeq + 1
  refillTrip.lastLabel = label
  refillTrip.hits[label] = refillTrip.labelSeq
  if refillTrip.away and label == refillTrip.label then
    refillTrip.away = false
    -- Change 291: how long this refill took (Teamhunt shows the return of the next ones).
    pcall(CaveBot.Extensions.SupplyCheck.learnTrip, label, (tonumber(now) or 0) - (tonumber(refillTrip.at) or 0))
    -- Back from a team refill: wait here for the others (Teamhunt "Reunir equipo").
    if refillTrip.team then refillTrip.regroup = {at = now, label = label} end
  end
end
-- Change 291: the last 3 refill trips of each route and label (ms), and what is left of the
-- current one in seconds (negative when it takes longer than usual; nil on the first trip).
local function refillTripKey(label)
  local route = CaveBot.getCurrentProfile and CaveBot.getCurrentProfile()
  if type(route) ~= "string" or route == "" then return nil end
  return route:sub(1, 64) .. "|" .. tostring(label or ""):sub(1, 64)
end
CaveBot.Extensions.SupplyCheck.learnTrip = function(label, ms)
  ms = tonumber(ms)
  local key = refillTripKey(label)
  if not key or not ms or ms < 20000 or ms > 1800000 then return false end
  local all = type(storage.helperRefillTrips) == "table" and storage.helperRefillTrips or {}
  local count = 0
  for _ in pairs(all) do count = count + 1 end
  if count > 60 and not all[key] then all = {} end
  local list = type(all[key]) == "table" and all[key] or {}
  list[#list + 1] = math.floor(ms)
  while #list > 3 do table.remove(list, 1) end
  all[key] = list
  storage.helperRefillTrips = all
  return true
end
CaveBot.Extensions.SupplyCheck.tripEta = function()
  if not refillTrip.away or not refillTrip.at then return nil end
  local all = storage.helperRefillTrips
  local key = refillTripKey(refillTrip.label)
  local list = type(all) == "table" and key and all[key]
  if type(list) ~= "table" or #list == 0 then return nil end
  local sorted = {}
  for i, v in ipairs(list) do sorted[i] = tonumber(v) or 0 end
  table.sort(sorted)
  local typical = sorted[math.floor((#sorted + 1) / 2)]
  local left = (typical - ((tonumber(now) or 0) - refillTrip.at)) / 1000
  return math.max(-3600, math.min(3600, math.floor(left + 0.5)))
end
local function startRefillTrip(label, reason, team)
  refillTrip.seq = refillTrip.seq + 1
  refillTrip.label = tostring(label or ""):trim():lower()
  refillTrip.reason = reason
  refillTrip.at = now
  refillTrip.away = true
  refillTrip.team = team == true
  refillTrip.regroup = nil
end

-- Change 272 (Teamhunt "Refill en equipo"): the whole team goes on refill together. Each
-- character runs the refill part of its own route at the same time (cube, depot, sales,
-- shopping) and they wait for each other at the hunt label before hunting again. The team
-- decisions live in targetbot/teamhunt.lua; these are the CaveBot ends.
local function teamCall(name, ...)
  local T = TargetBot and TargetBot.TeamHunt
  if not T or type(T[name]) ~= "function" then return nil end
  local ok, a, b = pcall(T[name], ...)
  if ok then return a, b end
end
local function teamRefillOn() return teamCall("teamRefillOn") == true end

-- The supply check's own reasons to go on refill, read without running the check (for
-- the Follow/CaveBot coordinator: a follower whose route is paused never reaches its check).
-- The lap limit is left out: it counts laps of the route, not supplies.
CaveBot.Extensions.SupplyCheck.needsRefill = function()
  local ok, reason = pcall(function()
    local flags = storage.caveBot or {}
    if flags.forceRefill then return "refill forzado" end
    if flags.backStop or flags.backTrainers or flags.backOffline then return "vuelta a la ciudad pedida" end
    local info = Supplies.getAdditionalData()
    if info.imbues.enabled and player:getSkillLevel(11) == 0 then return "imbues" end
    if info.stamina.enabled and stamina() < tonumber(info.stamina.value) then return "stamina" end
    if info.softBoots.enabled and itemAmount(6529) + itemAmount(3549) < 1 then return "soft boots" end
    local missing = Supplies.hasEnough()
    if type(missing) == "table" then return "item " .. tostring(missing.id) end
    if info.capacity.enabled and freecap() < tonumber(info.capacity.value) then return "capacidad" end
  end)
  if ok then return reason end
end

local supplyRetries = 0
local missedChecks = 0
local rawRound = 0
local time = now
local CAVEBOT_DATA_LIMIT = 200
vBot.CaveBotData =
  vBot.CaveBotData or
  {
    refills = 0,
    rounds = 0,
    time = {},
    lastRefill = os.time(),
    refillTime = {}
  }
vBot.CaveBotData.time = vBot.CaveBotData.time or {}
vBot.CaveBotData.refillTime = vBot.CaveBotData.refillTime or {}

-- "Limite de vueltas" slider: values above 300 (its last position) mean no limit.
local HUNT_ROUTES_MAX = 300
local function huntRoutesLimit()
  local v = tonumber(storage.extras and storage.extras.huntRoutes) or 50
  if v > HUNT_ROUTES_MAX then return math.huge end
  return v
end
local function huntRoutesText()
  local limit = huntRoutesLimit()
  return limit == math.huge and "inf" or tostring(limit)
end

local function setSupplyStatus(text, color)
  if CaveBot and CaveBot.Diagnostics and CaveBot.Diagnostics.setSupplyStatus then
    CaveBot.Diagnostics.setSupplyStatus(text, color)
  end
end

local function trimData(t)
  while #t > CAVEBOT_DATA_LIMIT do
    table.remove(t, 1)
  end
end

local function setCaveBotData(hunting)
  if hunting then
    supplyRetries = supplyRetries + 1
  else
    supplyRetries = 0
    table.insert(vBot.CaveBotData.refillTime, os.difftime(os.time() - vBot.CaveBotData.lastRefill))
    trimData(vBot.CaveBotData.refillTime)
    vBot.CaveBotData.lastRefill = os.time()
    vBot.CaveBotData.refills = vBot.CaveBotData.refills + 1
  end

  table.insert(vBot.CaveBotData.time, rawRound)
  trimData(vBot.CaveBotData.time)
  vBot.CaveBotData.rounds = vBot.CaveBotData.rounds + 1
  missedChecks = 0
end

-- Change 272: while true the route waits at the hunt label for the team (TargetBot still fights).
CaveBot.Extensions.SupplyCheck.holdsRoute = function()
  local regroup = refillTrip.regroup
  if not regroup then return false end
  local hold, text = teamCall("regroupHold", regroup.at)
  if hold == true then
    if text and text ~= regroup.text then
      regroup.text = text
      if CaveBot and CaveBot.Diagnostics and CaveBot.Diagnostics.setSupplyStatus then CaveBot.Diagnostics.setSupplyStatus(text, "#ffaa00") end
    end
    return true
  end
  refillTrip.regroup = nil
  print("CaveBot[SupplyCheck]: Refill en equipo terminado" .. (text and (" (" .. tostring(text) .. ")") or "") .. "; sigue la caza.")
  return false
end

-- Change 272: the guide left on a team refill next to this character: go too, from the supply
-- check of this route that is right here (same route as the guide). With checks saved without
-- a position, `beside` (next to the guide) accepts the only one of the route.
CaveBot.Extensions.SupplyCheck.joinTeamTrip = function(maxDistance, beside)
  if refillTrip.away or not CaveBot.isOn() or not CaveBot.actionList then return false end
  local list = CaveBot.actionList
  local pos = player:getPosition()
  if not pos then return false end
  local best, bestDistance, bestLabel, blind, blindCount = nil, nil, nil, nil, 0
  for index, row in ipairs(list:getChildren()) do
    if row.action == "supplycheck" then
      local data = string.split(row.value, ",")
      local x, y, z = tonumber(data[2]), tonumber(data[3]), tonumber(data[4])
      if x and y and z then
        local distance = z == pos.z and math.max(math.abs(x - pos.x), math.abs(y - pos.y)) or nil
        if distance and distance <= (maxDistance or 12) and (not bestDistance or distance < bestDistance) then
          best, bestDistance, bestLabel = index, distance, data[1]:trim()
        end
      else
        blind, blindCount = index, blindCount + 1
        if blindCount == 1 then bestLabel = bestLabel or data[1]:trim() end
      end
    end
  end
  if not best and beside == true and blindCount == 1 then
    best = blind
    bestLabel = string.split(list:getChildByIndex(blind).value, ",")[1]:trim()
  end
  if not best then return false end
  local nextRow = list:getChildByIndex(best < list:getChildCount() and best + 1 or 1)
  if not nextRow then return false end
  CaveBot.resetWalking()
  list:focusChild(nextRow)
  setCaveBotData()
  startRefillTrip(bestLabel, "team", true)
  setSupplyStatus("Refill en equipo", "#ffaa00")
  print("CaveBot[SupplyCheck]: Refill en equipo: el guia salio; voy tambien desde el supply check" ..
    (bestDistance and (" a " .. bestDistance .. " SQM") or "") .. ".")
  return true
end

CaveBot.Extensions.SupplyCheck.setup = function()
  CaveBot.registerAction(
    "supplyCheck",
    "#db5a5a",
    function(value)
      local data = string.split(value, ",")
      local round = 0
      rawRound = 0
      local label = data[1]:trim()
      local pos = nil
      if #data == 4 then
        pos = {x = tonumber(data[2]), y = tonumber(data[3]), z = tonumber(data[4])}
      end

      if pos then
        local checkDistance = getDistanceBetween(player:getPosition(), pos)
        if checkDistance and checkDistance > 10 then
          missedChecks = missedChecks + 1
          print("CaveBot[SupplyCheck]: Away from saved check position (" .. checkDistance .. " sqm), checking supplies anyway.")
        else
          missedChecks = 0
        end
      end

      if time then
        rawRound = math.ceil((now - time) / 1000)
        round = rawRound .. "s"
      else
        round = ""
      end
      time = now

      local softCount = itemAmount(6529) + itemAmount(3549)
      local supplyData = Supplies.hasEnough()
      local supplyInfo = Supplies.getAdditionalData()

      if storage.caveBot.forceRefill then
        setSupplyStatus("Forced refill", "#ffaa00")
        print("CaveBot[SupplyCheck]: User forced, going back on refill. Last round took: " .. round)
        storage.caveBot.forceRefill = false
        startRefillTrip(label, "forced", teamRefillOn())
        supplyRetries = 0
        missedChecks = 0
        return false
      elseif storage.caveBot.backStop then
        setSupplyStatus("Back stop", "#ffaa00")
        print("CaveBot[SupplyCheck]: User forced, going back to city and turning off CaveBot. Last round took: " .. round)
        startRefillTrip(label, "backStop")
        supplyRetries = 0
        missedChecks = 0
        return false
      elseif storage.caveBot.backTrainers then
        setSupplyStatus("Back trainers", "#ffaa00")
        print("CaveBot[SupplyCheck]: User forced, going back to city, then on trainers. Last round took: " .. round)
        startRefillTrip(label, "backTrainers")
        supplyRetries = 0
        missedChecks = 0
        return false
      elseif storage.caveBot.backOffline then
        setSupplyStatus("Back offline", "#ffaa00")
        print("CaveBot[SupplyCheck]: User forced, going back to city, then on offline training. Last round took: " .. round)
        startRefillTrip(label, "backOffline")
        supplyRetries = 0
        missedChecks = 0
        return false
      elseif supplyRetries > huntRoutesLimit() then
        setSupplyStatus("Refill: route limit", "#ff7777")
        print("CaveBot[SupplyCheck]: Round limit reached, going back on refill. Last round took: " .. round)
        setCaveBotData()
        startRefillTrip(label, "refill", teamRefillOn())
        return false
      elseif (supplyInfo.imbues.enabled and player:getSkillLevel(11) == 0) then
        setSupplyStatus("Refill: imbues", "#ff7777")
        print("CaveBot[SupplyCheck]: Imbues ran out. Going on refill. Last round took: " .. round)
        setCaveBotData()
        startRefillTrip(label, "refill", teamRefillOn())
        return false
      elseif (supplyInfo.stamina.enabled and stamina() < tonumber(supplyInfo.stamina.value)) then
        setSupplyStatus("Refill: stamina", "#ff7777")
        print("CaveBot[SupplyCheck]: Stamina ran out. Going on refill. Last round took: " .. round)
        setCaveBotData()
        startRefillTrip(label, "refill", teamRefillOn())
        return false
      elseif (supplyInfo.softBoots.enabled and softCount < 1) then
        setSupplyStatus("Refill: soft boots", "#ff7777")
        print("CaveBot[SupplyCheck]: No soft boots left. Going on refill. Last round took: " .. round)
        setCaveBotData()
        startRefillTrip(label, "refill", teamRefillOn())
        return false
      elseif type(supplyData) == "table" then
        setSupplyStatus("Refill: item " .. supplyData.id, "#ff7777")
        print("CaveBot[SupplyCheck]: Not enough item: " .. supplyData.id .. "(only " .. supplyData.amount .. " left; " ..
          tostring(supplyData.source) .. "). Going on refill. Last round took: " .. round)
        setCaveBotData()
        startRefillTrip(label, "refill", teamRefillOn())
        return false
      elseif (supplyInfo.capacity.enabled and freecap() < tonumber(supplyInfo.capacity.value)) then
        setSupplyStatus("Refill: cap", "#ff7777")
        print("CaveBot[SupplyCheck]: Not enough capacity. Going on refill. Last round took: " .. round)
        setCaveBotData()
        startRefillTrip(label, "refill", teamRefillOn())
        return false
      elseif teamCall("teamRefillWanted") then
        -- Change 272: a teammate is short of supplies (or already left on a team refill).
        local why = teamCall("teamRefillWanted")
        setSupplyStatus("Refill en equipo", "#ffaa00")
        print("CaveBot[SupplyCheck]: Refill en equipo (" .. tostring(why) .. "). Last round took: " .. round)
        setCaveBotData()
        startRefillTrip(label, "team", true)
        return false
      else
        setSupplyStatus("Hunting " .. (supplyRetries + 1) .. "/" .. huntRoutesText(), "#66ff66")
        -- Which amounts the decision used, so a wrong count shows in the log.
        local checked = Supplies.describeLastCheck and Supplies.describeLastCheck() or ""
        print("CaveBot[SupplyCheck]: Enough supplies. Hunting. Round (" .. supplyRetries .. "/" .. huntRoutesText() .. "). Last round took: " .. round ..
          (checked ~= "" and (" | " .. checked) or " | sin items de supplies en el perfil"))
        setCaveBotData(true)
        refillTrip.away = false
        return CaveBot.gotoLabel(label)
      end
    end
  )

  CaveBot.Editor.registerAction(
    "supplycheck",
    "supply check",
    {
      value = function()
        return "startHunt," .. posx() .. "," .. posy() .. "," .. posz()
      end,
      title = "Supply check label",
      description = "Insert here hunting start label",
      validation = [[[^,]+,\d{1,5},\d{1,5},\d{1,2}$]]
    }
  )
end
