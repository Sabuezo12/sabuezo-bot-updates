RinoFollowArrival={}
local H=RinoFollowArrival
local hold

local function valid(pos)
  return type(pos)=='table' and type(pos.x)=='number' and type(pos.y)=='number' and type(pos.z)=='number'
end

local function copy(pos) return {x=pos.x,y=pos.y,z=pos.z} end

local function equal(a,b)
  return a.x==b.x and a.y==b.y and a.z==b.z
end

local function near(a,b)
  return a.z==b.z and math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))<=24
end

function H.crossed(old,pos)
  return valid(old) and valid(pos) and
    (old.z~=pos.z or math.max(math.abs(old.x-pos.x),math.abs(old.y-pos.y))>1)
end

function H.clear()
  local previous=hold
  hold=nil
  if previous and H.onClear then H.onClear(previous) end
end

function H.current(name,enabled)
  if hold and (not enabled or name~=hold.name) then H.clear() end
  return hold
end

function H.begin(name,landing,time,visible)
  if name=='' or not valid(landing) then return end
  if hold and hold.name==name and equal(hold.landing,landing) and time-hold.started<200 then return end
  H.clear()
  hold={name=name,landing=copy(landing),started=time}
  if valid(visible) and near(landing,visible) then hold.leader=copy(visible);hold.sampleAt=time end
  return hold
end

-- Appearance alone only supplies a baseline. A real movement event from the
-- landing floor, or a later confirmed position, releases the wait.
function H.observe(name,pos,time,old,trusted)
  if not hold or name~=hold.name or not valid(pos) or type(time)~='number' or time<hold.started then return end
  if valid(old) and near(hold.landing,old) and not equal(old,pos) then H.clear();return true end
  if hold.sampleAt and time<=hold.sampleAt then return end
  if not hold.leader then
    if trusted or near(hold.landing,pos) then hold.leader=copy(pos);hold.sampleAt=time end
  elseif not equal(hold.leader,pos) then
    H.clear();return true
  else hold.sampleAt=time end
end
