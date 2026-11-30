-- Ordered, read-only observation of a route while another controller moves.
-- It never executes actions or crosses an unproven action barrier.
CaveBot.RouteShadow={}
local R=CaveBot.RouteShadow
local function point(e)
 if not e or e.action~='goto'then return end
 local x,y,z=tostring(e.value):match('^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)')
 if z then return{x=tonumber(x),y=tonumber(y),z=tonumber(z)}end
end
local function near(a,b,range)return a and b and a.z==b.z and math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))<=(range or 0)end
function R.new(entries,index,route)
 local S={index=index,route=route,count=#entries,changed=false}
 function S.observe(pos,hint,time)
  if not pos then return S.index end
  local ceiling=S.index;local reported
  if type(hint)=='table'and hint.route==route and hint.count==#entries and tonumber(hint.index)and hint.index>=S.index and
   hint.index<=#entries and tonumber(hint.at)and time>=hint.at and time-hint.at<=60000 then ceiling=hint.index;reported=hint.index end
  -- A same-route leader hint may disambiguate a run of gotos, but never jump
  -- over a use, travel, condition, purchase, delay or another action.
  for i=S.index,math.min(#entries,math.max(S.index+8,ceiling))do
   local e=entries[i]
   if e.action~='goto'and e.action~='label'then break end
   if e.action=='goto'then
    if i>S.index and i>ceiling then break end
    if near(pos,point(e))or i==reported and near(pos,point(e),3)then
     S.index=math.min(#entries,i+1);S.changed=true;ceiling=math.max(ceiling,S.index)
    elseif i>=ceiling then break end
   elseif i==S.index then S.index=math.min(#entries,i+1);S.changed=true end
  end
  return S.index
 end
 return S
end
return R
