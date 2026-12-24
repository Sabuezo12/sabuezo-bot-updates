-- Reuse the client's own party coordinates. No polling requests, broadcast or
-- invented freshness timestamp. An unchanged native marker may be stationary;
-- Teamhunt's hard recovery deadline bounds how long it can be pursued.
HelperFollowParty={}
local P=HelperFollowParty
function P.state()
 local team=TargetBot and TargetBot.TeamHunt
 return team and team.trackingState and team.trackingState()
end
function P.route(name,time,backup)
 local team=P.state()
 if not team or(team.phase~='visible'and team.phase~='search')or tostring(team.name):lower()~=tostring(name):lower()then return end
 local ctx=HelperPartyContext and HelperPartyContext.snapshot and HelperPartyContext.snapshot()
 local member=ctx and ctx.inParty and ctx.byName and ctx.byName[tostring(name):lower()]
 local pos=member and member.confirmed and member.native and member.pos
 if not pos or type(pos.x)~='number'or type(pos.y)~='number'or type(pos.z)~='number'or
  pos.x%1~=0 or pos.y%1~=0 or pos.z%1~=0 or pos.x<0 or pos.y<0 or pos.x>65535 or pos.y>65535 or pos.z<0 or pos.z>15 then return end
 local at=tonumber(member.positionSeenAt)
 if at and(at>time or at~=at)then return end
 local r={pos={x=pos.x,y=pos.y,z=pos.z},positionSeenAt=at,party=true,trail={},links={}}
 -- Supplements come only from the same leader's already validated Navi route.
 if type(backup)=='table'then r.trail=backup.trail or{};r.links=backup.links or{};r.jump=backup.jump end
 return r
end
return P
