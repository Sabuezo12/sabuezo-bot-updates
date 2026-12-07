-- What a Follow leader tells its followers over Navi, besides its position: protection zone,
-- refill trip of its own supply check, and the CaveBot route and waypoint it is at.
-- collect() reads this character; read() validates what another Helper sent.
-- Followers use it (cavebot/follow_control.lua) to know when CaveBot should take movement
-- (leader in town, gone to refill) and where the route should go on (the leader's waypoint).
HelperFollowState = {}
local S = HelperFollowState

local function safe(fn)
  local ok, value = pcall(fn)
  if ok then return value end
end

function S.collect()
  local state = {}
  if safe(function() return type(isInPz) == "function" and isInPz() == true end) then state.pz = true end
  -- Change 291: on the death screen (the party sees why it left).
  if safe(function() return g_game.isDead() == true end) then state.dead = true end
  local check = CaveBot and CaveBot.Extensions and CaveBot.Extensions.SupplyCheck
  if check and type(check.trip) == "table" and check.trip.away == true then
    state.trip = true
    if check.trip.team == true then state.team = true end
    -- Change 291: seconds left of the refill, from how long this route's trips took
    -- (negative: later than usual). Unknown on the first trip.
    local eta = type(check.tripEta) == "function" and safe(check.tripEta)
    if type(eta) == "number" then state.eta = eta end
    -- Change 292: seconds since this trip started. The others join a team refill only while
    -- it has just started; later it is on its way back.
    local at = tonumber(check.trip.at)
    local age = at and math.floor(((tonumber(now) or 0) - at) / 1000)
    if age and age >= 0 then state.ta = math.min(age, 86400) end
  end
  -- Change 272 (Teamhunt "Refill en equipo"): option on (tr) and own supplies short (need).
  local team = TargetBot and TargetBot.TeamHunt
  if team and safe(function() return team.teamRefillOn() == true end) then
    state.tr = true
    if safe(function() return team.publishesNeed() == true end) then state.need = true end
  end
  -- Only while this character's own route runs (a paused follower is not a leader).
  state.cave = safe(function()
    if not CaveBot or type(CaveBot.isOn) ~= "function" or not CaveBot.isOn() then return nil end
    local list = CaveBot.actionList
    local route = type(CaveBot.getCurrentProfile) == "function" and CaveBot.getCurrentProfile()
    local child = list and list:getFocusedChild()
    if not child or type(route) ~= "string" or route == "" or #route > 64 then return nil end
    local index, count = list:getChildIndex(child), list:getChildCount()
    if type(index) ~= "number" or index < 1 or count < index then return nil end
    local cave = {r = route, i = index, n = count}
    -- Change 273 (accion compartida): the last action row this route started (not goto, label
    -- or delay), its sequence and age in ms. Followers at that place run it too.
    local last = CaveBot.lastAction
    if type(last) == "table" and last.route == route and type(last.index) == "number" and last.index >= 1 and
        last.index <= count and type(last.seq) == "number" and type(last.at) == "number" then
      local age = (tonumber(now) or 0) - last.at
      if age >= 0 then cave.a, cave.s, cave.t = last.index, last.seq, math.min(math.floor(age), 86400000) end
    end
    return cave
  end)
  return state
end

-- nil when the message is not a valid state.
function S.read(value)
  if type(value) ~= "table" then return nil end
  local state = {pz = value.pz == true, trip = value.trip == true}
  -- Change 291: death and the refill return time (older Helpers do not send them).
  state.dead = value.dead == true
  if state.trip and type(value.eta) == "number" and value.eta % 1 == 0 and value.eta >= -3600 and value.eta <= 3600 then
    state.eta = value.eta
  end
  -- Change 292: seconds since its refill trip started (older Helpers do not send it).
  if state.trip and type(value.ta) == "number" and value.ta % 1 == 0 and value.ta >= 0 and value.ta <= 86400 then
    state.ta = value.ta
  end
  -- Change 272: team refill flags (older Helpers do not send them).
  state.team = state.trip and value.team == true
  state.tr = value.tr == true
  state.need = value.need == true
  local cave = value.cave
  if type(cave) == "table" and type(cave.r) == "string" and #cave.r >= 1 and #cave.r <= 64 and
      type(cave.i) == "number" and type(cave.n) == "number" and cave.i % 1 == 0 and cave.n % 1 == 0 and
      cave.i >= 1 and cave.n >= cave.i and cave.n <= 5000 then
    state.cave = {r = cave.r, i = cave.i, n = cave.n}
    -- Change 273: last action row started, sequence and age (older Helpers do not send them).
    if type(cave.a) == "number" and cave.a % 1 == 0 and cave.a >= 1 and cave.a <= cave.n and
        type(cave.s) == "number" and cave.s % 1 == 0 and cave.s >= 1 and cave.s <= 1000000 and
        type(cave.t) == "number" and cave.t % 1 == 0 and cave.t >= 0 and cave.t <= 86400000 then
      state.cave.a, state.cave.s, state.cave.t = cave.a, cave.s, cave.t
    end
  end
  return state
end

return S
