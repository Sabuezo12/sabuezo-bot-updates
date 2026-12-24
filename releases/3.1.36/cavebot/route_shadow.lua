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
-- Change 273 (accion compartida): the leader of this same route started action row hint.act
-- (cube, ladder, rope, travel, use, function...) at hint.actAt, at most 2 min ago (the cube may
-- wait that long for the battle sign to go), and then vanished. A follower standing at that
-- action's place (the goto before it, 7 SQM) runs it now with its own CaveBot.
-- Returns the row to continue from: that goto, or the cursor if it is already past it.
function R.shared(entries,index,route,pos,hint,time)
 if type(hint)~='table'or hint.route~=route or hint.count~=#entries or not pos then return end
 local act,at=tonumber(hint.act),tonumber(hint.actAt)
 if not act or act%1~=0 or not at or not index or time<at or time-at>120000 then return end
 if act<index or act>index+40 or act>#entries then return end
 local e=entries[act]
 if not e or e.action=='goto'or e.action=='label'then return end
 local spot,g
 for i=act-1,math.max(1,act-16),-1 do
  if entries[i].action=='goto'then spot=point(entries[i]);g=i;break end
 end
 if not spot or not near(pos,spot,7)then return end
 return g>=index and g or index,act
end
return R
