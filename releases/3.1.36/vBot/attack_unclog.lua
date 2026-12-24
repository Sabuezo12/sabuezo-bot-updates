-- Emergency area selection for a confirmed route blocker without a usable
-- native target. Reuses the normal masks, safety, names, HP, mana and cooldowns.
AttackRouteUnclog={}
function AttackRouteUnclog.select(entries,origin,blocker,actors,patterns,context)
 local M,C=AttackRotation,AttackSpellCatalog
 local areas={}
 for _,entry in ipairs(entries)do
  local spec=M.find(entry);local model=entry.category==6 and C.models[entry.pattern]
  local area=entry.category==2 or entry.category==5 or model and model.anchor=='caster'and not model.chain and not model.support
  local matches=(blocker.hp or 0)>0 and blocker.hp>=(entry.minHp or 0)and blocker.hp<=(entry.maxHp or 100)
  if matches and type(entry.monsters)=='table'and #entry.monsters>0 then
   matches=false;for _,name in ipairs(entry.monsters)do if C.normalize(name)==C.normalize(blocker.name)then matches=true;break end end
  end
  if entry.enabled and matches and area and not spec.support and not spec.grenade and not spec.echo and(not context.allowed or context.allowed(entry,spec))then
   local copy={};for k,v in pairs(entry)do copy[k]=v end
   copy.count=1;copy.orMore=true;copy.unclogOriginal=entry;areas[#areas+1]=copy
  end
 end
 local ranked=M.rank(areas,origin,blocker,actors,patterns,context);local found={}
 for _,candidate in ipairs(ranked)do
  local center=candidate.aim or origin;local cells=M.shape(candidate.entry,patterns,candidate.direction or 0)or{}
  for _,cell in ipairs(cells)do
   if blocker.pos.z==center.z and blocker.pos.x==center.x+cell.x and blocker.pos.y==center.y+cell.y then
    candidate.entry=candidate.entry.unclogOriginal;found[#found+1]=candidate;break
   end
  end
 end
 table.sort(found,function(a,b)
  local ac,bc=tonumber(a.spec.cooldown)or 2000,tonumber(b.spec.cooldown)or 2000
  if ac~=bc then return ac<bc end
  local am,bm=tonumber(a.spec.mana)or 0,tonumber(b.spec.mana)or 0
  if am~=bm then return am<bm end
  if a.amount~=b.amount then return a.amount>b.amount end
  return a.order<b.order
 end)
 return found
end
return AttackRouteUnclog
