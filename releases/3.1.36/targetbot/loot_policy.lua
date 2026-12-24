-- Loot rules belong to the character, independently of TargetBot hunt profiles.
TargetBot.LootPolicy={}
local P=TargetBot.LootPolicy
local key='targetBotLootManager'
P.categories={{'unassigned','Sin clasificar'},{'gold','Oro'},{'products','Productos de criaturas'},
 {'weapons','Armas'},{'armor','Armaduras'},{'amulets','Amuletos'},{'boots','Botas'},
 {'helmets','Cascos'},{'legs','Piernas'},{'shields','Escudos'},{'rings','Anillos'},
 {'valuables','Objetos valiosos'},{'potions','Pociones'},{'runes','Runas'},
 {'ammo','Municion'},{'food','Comida'},{'tools','Herramientas'},
 {'containers','Contenedores'},{'decoration','Decoracion'},{'others','Otros'}}
local categoryMap={Armors='armor',Amulets='amulets',Boots='boots',Containers='containers',
 Decoration='decoration',Food='food',HelmetsHats='helmets',Legs='legs',Others='others',
 Potions='potions',Rings='rings',Runes='runes',Shields='shields',Tools='tools',Valuables='valuables',
 Ammunition='ammo',Axes='weapons',Clubs='weapons',DistanceWeapons='weapons',Swords='weapons',
 WandsRods='weapons',Fist='weapons',CreatureProducs='products',CreatureProducts='products',Gold='gold'}
local standard={ [1]='armor',[2]='amulets',[3]='boots',[4]='containers',[5]='decoration',
 [6]='food',[7]='helmets',[8]='legs',[9]='others',[10]='potions',[11]='rings',[12]='runes',
 [13]='shields',[14]='tools',[15]='valuables',[16]='ammo',[17]='weapons',[18]='weapons',
 [19]='weapons',[20]='weapons',[21]='weapons',[24]='products',[25]='containers',[27]='weapons'}
-- Canonical client IDs, used ONLY after matching the complete Kratos 8.60 DAT.
-- Provenance: opentibiabr/canary data/items/items.xml; see development report.
local legacyCategoryIds={
 ammo={
  761,762,763,774,3446,3447,3448,3449,3450,6528,7363,7364,7365,
 },
 amulets={
  814,815,816,817,3008,3009,3012,3013,3014,3015,3016,3018,3019,3021,3025,3045,3054,3055,3056,3057,
  3080,3081,3082,3083,3084,3085,3102,3572,5940,7532,7754,9215,9216,9217,9301,9302,9303,9304,9802,9803,
  10412,10457,10476,11468,
 },
 armor={
  811,824,825,826,3357,3358,3359,3360,3361,3366,3370,3377,3378,3379,3380,3381,3383,3386,3388,3394,
  3397,3399,3402,3404,3561,3562,3563,3564,3565,3566,3567,3568,3569,3570,4836,6095,7463,8039,8040,8041,
  8042,8043,8044,8045,8046,8047,8049,8050,8051,8052,8053,8054,8055,8056,8057,8058,8059,8061,8063,8064,
  8862,9015,9379,10384,10439,11651,11686,11687,11701,
 },
 boots={
  813,818,819,820,3079,3246,3549,3550,3551,3552,3553,3554,3555,3556,4033,5461,6529,7457,9017,9018,
  9019,10200,10201,10323,10386,
 },
 decoration={
  895,896,900,2386,2387,2388,2389,2390,2391,2392,2393,2394,2395,2396,2397,2398,2399,2400,2401,2644,
  2647,2650,2653,2656,2659,2664,2667,2668,2932,2974,2977,2978,2980,2994,2995,3005,3020,5615,5799,5805,
  5806,5807,5928,5929,6491,6501,6502,6503,6504,6506,6507,6508,6525,7369,7370,7371,7441,7442,7444,7445,
  7446,8032,8146,8147,8148,8175,8532,8923,9034,9035,9039,9040,9045,9046,9068,10347,10422,10423,10424,10425,
  10427,10428,10429,
 },
 food={
  169,836,841,901,3577,3578,3579,3580,3581,3582,3583,3584,3585,3586,3587,3588,3589,3590,3591,3592,
  3593,3594,3595,3596,3597,3598,3599,3600,3601,3602,3603,3606,3607,3723,3724,3725,3726,3727,3728,3731,
  3732,5096,5678,6277,6278,6393,6500,6569,7158,7159,7885,8010,8011,8012,8013,8014,8015,8016,8017,8019,
  8177,9079,9080,9081,9082,9084,9085,9086,9087,9088,10219,10329,10453,11459,11460,11461,11462,11584,11587,11681,
  11682,11683,11685,
 },
 gold={
  3031,3035,3043,
 },
 helmets={
  139,827,828,829,830,875,894,3011,3022,3226,3351,3352,3353,3354,3355,3356,3365,3367,3368,3369,
  3373,3374,3375,3376,3384,3385,3387,3390,3391,3392,3393,3395,3396,3400,3403,3405,3406,3408,3573,3574,
  3575,5741,5903,5917,6096,6531,7458,7461,7462,7992,8864,9013,9103,9221,9374,9653,10385,10451,11674,11689,
  11700,
 },
 legs={
  645,812,821,822,823,3362,3363,3364,3371,3372,3382,3389,3398,3401,3557,3558,3559,3560,5918,7464,
  8095,8863,9014,9383,10387,
 },
 potions={
  283,284,285,9188,
 },
 products={
  396,647,903,940,941,942,944,945,946,947,954,2933,3044,3058,3492,3735,3736,4839,5804,5809,
  5875,5876,5877,5878,5879,5880,5881,5882,5883,5890,5891,5893,5894,5895,5896,5897,5898,5899,5900,5901,
  5902,5904,5905,5906,5919,5920,5921,5922,5925,5930,5948,5954,6097,6098,6102,6126,6499,7290,7786,7882,
  8031,8143,8775,9611,9631,9632,9633,9634,9635,9636,9637,9638,9639,9640,9642,9643,9644,9645,9647,9649,
  9650,9651,9652,9654,9655,9656,9657,9658,9659,9660,9661,9662,9665,9666,9667,9668,9685,9686,9690,9693,
  9694,10196,10272,10273,10274,10275,10276,10277,10278,10280,10281,10282,10289,10292,10293,10295,10296,10297,10298,10299,
  10300,10301,10302,10303,10304,10307,10308,10310,10311,10312,10313,10314,10315,10316,10317,10318,10319,10321,10404,10407,
  10408,10409,10410,10413,10414,10415,10416,10417,10418,10420,10449,10450,10452,10454,10455,10456,11443,11444,11445,11447,
  11448,11449,11450,11451,11452,11453,11454,11455,11456,11464,11465,11467,11470,11472,11473,11474,11475,11476,11477,11478,
  11479,11480,11481,11485,11486,11487,11488,11489,11490,11491,11492,11493,11511,11513,11514,11515,11539,11652,11658,11659,
  11660,11661,11666,11680,11684,11702,11703,
 },
 rings={
  349,406,907,908,3004,3006,3007,3048,3049,3050,3051,3052,3053,3063,3086,3087,3088,3089,3090,3091,
  3092,3093,3094,3095,3096,3097,3098,3099,3100,3245,6093,6299,6300,7924,8777,9585,9593,
 },
 runes={
  3148,3149,3155,3156,3158,3161,3164,3165,3166,3172,3173,3174,3175,3176,3177,3178,3179,3180,3182,3188,
  3189,3190,3191,3192,3195,3197,3198,3200,3202,3203,
 },
 shields={
  3409,3410,3411,3412,3413,3414,3415,3416,3418,3419,3420,3421,3422,3423,3424,3425,3426,3427,3428,3429,
  3430,3431,3432,3433,3434,3435,3436,3437,3438,3439,3440,3441,3442,3443,3444,3445,6131,6390,6432,7460,
  8077,8078,8079,8080,8081,9372,
 },
 tools={
  127,646,650,939,2906,3003,3211,3304,3308,3330,3451,3452,3454,3455,3456,3457,3459,3460,3461,3462,
  3463,3481,3482,3483,3509,5467,5710,5865,5908,5941,5942,6091,6092,7883,7884,7889,7894,7895,9114,9306,
 },
 valuables={
  675,676,677,678,3010,3017,3023,3026,3027,3028,3029,3030,3032,3033,3036,3037,3038,3039,3040,3041,
  3042,3068,5021,6526,8192,8531,8828,8894,8895,8896,8897,8898,8899,8900,8901,8902,8906,8907,8908,9057,
  9058,9586,
 },
 weapons={
  660,661,662,663,664,665,666,667,668,669,670,671,672,673,674,679,680,681,682,683,
  684,685,686,687,688,689,690,691,692,693,779,780,781,782,783,784,785,786,787,788,
  789,790,791,792,793,794,795,796,797,798,801,802,803,804,805,806,807,808,809,810,
  860,904,1781,2992,3065,3066,3067,3069,3070,3208,3264,3265,3266,3267,3268,3269,3270,3271,3272,3273,
  3274,3275,3276,3277,3278,3279,3280,3281,3282,3283,3284,3285,3286,3287,3288,3289,3290,3291,3292,3293,
  3294,3295,3296,3297,3298,3299,3300,3301,3302,3303,3305,3306,3307,3309,3310,3311,3312,3313,3314,3315,
  3316,3317,3318,3319,3320,3321,3322,3323,3324,3325,3326,3327,3328,3329,3333,3334,3335,3336,3337,3338,
  3339,3340,3341,3342,3343,3344,3345,3346,3347,3348,3349,3350,3453,5803,6107,6553,7366,7367,7368,7378,
  7380,7381,7382,7383,7384,7385,7386,7387,7388,7389,7391,7392,7402,7403,7404,7405,7406,7407,7408,7409,
  7411,7413,7414,7415,7416,7417,7418,7419,7421,7422,7423,7424,7425,7426,7427,7428,7429,7430,7431,7432,
  7433,7434,7435,7436,7437,7438,7449,7451,7452,7453,7454,7455,7456,7773,7774,8021,8022,8023,8026,8027,
  8029,8082,8083,8084,8096,8097,8098,8099,8100,8102,9375,9396,10388,10389,10390,10391,10392,10406,11657,
 },
}

local legacyCategories={}
for category,ids in pairs(legacyCategoryIds)do
 for _,id in ipairs(ids)do legacyCategories[id]=category end
end
legacyCategoryIds=nil
local legacyDatMatch
local function legacyCategory(id)
 -- Item IDs can mean different things on custom servers. A protocol number
 -- or DAT header alone cannot establish compatibility: match the full file.
 if type(g_game.getClientVersion)~='function'or g_game.getClientVersion()~=860 then return end
 if legacyDatMatch==nil then
  if type(g_things.isDatLoaded)=='function'and not g_things.isDatLoaded()then return end
  if not g_resources or type(g_resources.readFileContents)~='function'then return end
  local contents
  for _,path in ipairs({'/things/860/Tibia.dat','/data/things/860/Tibia.dat'})do
   local ok,value=pcall(g_resources.readFileContents,path)
   if ok and type(value)=='string'and #value>0 then contents=value;break end
  end
  if not contents then return end -- resources may not be ready yet; retry later
  legacyDatMatch=false
  if #contents==312881 then
   local a,b=1,0
   for i=1,#contents do a=(a+contents:byte(i))%65521;b=(b+a)%65521 end
   legacyDatMatch=b*65536+a==3421809568
  end
 end
 if legacyDatMatch then return legacyCategories[id]end
end
local clothCategories={[1]='helmets',[2]='amulets',[4]='armor',[7]='legs',[8]='boots',[9]='rings'}
local categoryCache,names,validIds={},{},nil
local pending,failures=nil,{}
local managedFrame
local links,openReceipts={},{}
local session=tostring({})
local windowBindings,windowSerial={},0
local destinationBindings,reboundRefs,restartRefs={},{},nil
P.bindingRevision=0
P.message=''
function P.copy(v)
 if type(v)~='table'then return v end
 local out={};for k,x in pairs(v)do out[k]=P.copy(x)end;return out
end
local function call(o,m,...)
 if not o or type(o[m])~='function'then return end
 local ok,v=pcall(o[m],o,...);if ok then return v end
end
P.call=call
local function time()return tonumber(now)or 0 end
local function same(a,b)return a and b and a.x==b.x and a.y==b.y and a.z==b.z end
local function types(id)
 if type(id)~='number'or id~=id or id~=math.floor(id)or id<100 or id>65535 then return end
 if HelperClientCompat and not HelperClientCompat.isValidItemId(id)then return end
 if not(HelperClientCompat and HelperClientCompat.active)then
  if not validIds then
   if type(g_things.isDatLoaded)=='function'and not g_things.isDatLoaded()then return end
   if type(g_things.getThingTypes)~='function'then return end
   local ok,all=pcall(g_things.getThingTypes,0);if not ok or type(all)~='table'then return end
   validIds={};for _,thing in pairs(all)do local n=call(thing,'getId');if n then validIds[n]=true end end
  end
  if not validIds[id]then return end
 end
 local ok,v=pcall(g_things.getThingType,id,0);if ok then return v end
end
function P.validId(id)
 return type(id)=='number'and id==math.floor(id)and id>=100 and types(id)~=nil
end
function P.name(id)
 if names[id]then return names[id]end
 local thing=types(id);if not thing then return 'ID '..tostring(id)end
 local data=call(thing,'getMarketData')
 local name=type(data)=='table'and data.name or nil
 if not name or name==''then name=call(thing,'getName')end
 if type(name)~='string'or name==''then name='ID '..tostring(id)end
 names[id]=name;return name
end
function P.category(id)
 if categoryCache[id]then return categoryCache[id]end
 local thing=types(id);if not thing then return'unassigned'end
 local category='unassigned'
 local nativeName=P.name(id):lower()
 if nativeName=='gold coin'or nativeName=='platinum coin'or nativeName=='crystal coin'
   or HelperClientCompat and HelperClientCompat.isAurera and(id==3031 or id==3035 or id==3043)then
  categoryCache[id]='gold';return'gold'
 end
 local data=call(thing,'getMarketData');local number=type(data)=='table'and tonumber(data.category)
 -- Keep the loaded client's own market categories authoritative (including v15).
 if number then
  local market=MarketCategory or HelperClient and HelperClient.marketCategories
  if type(market)=='table'then
   for name,value in pairs(market)do if value==number and categoryMap[name]then category=categoryMap[name];break end end
  end
  if category=='unassigned'then category=standard[number]or'unassigned'end
 end
 if category=='unassigned'then
  category=clothCategories[tonumber((call(thing,'getClothSlot')))]or legacyCategory(id)or'unassigned'
 end
 -- Do not poison the cache with missing metadata during client startup.
 if category~='unassigned'then categoryCache[id]=category end
 return category
end
local function entries(list)
 local out,seen={},{}
 for _,v in ipairs(type(list)=='table'and list or{})do
  local id=tonumber(type(v)=='table'and v.id or v)
  if id and id>0 and not seen[id]then seen[id]=true;out[#out+1]={id=id,count=1}end
 end
 return out
end
P.entries=entries
function P.read(seed)
 local saved=storage.extras and storage.extras[key]
 if type(saved)=='table'and(saved.version==2 or saved.version==3)then
  local value=P.copy(saved);value.version=3;value.engine=TargetBot.LootMode.requested(saved);return value
 end
 seed=seed or{}
 return{version=3,engine=TargetBot.LootMode.requested(),
  filter=seed.everyItem and'skip'or'accept',accepted=entries(seed.items),ignored={},categories={},overrides={},
  fallback=true,main={kind='legacy'},legacy=entries(seed.containers),
  minCapacity=tonumber(seed.minCapacity)or 100,maxDanger=tonumber(seed.maxDanger)or 10}
end
function P.current()return storage.extras and storage.extras[key]end
function P.active()
 local cfg=P.current()
 return type(cfg)=='table'and(cfg.version==2 or cfg.version==3)and TargetBot.LootMode.resolve()~='native'
end
function P.ownsContainers()
 if not P.active() then return false end
 if not P.bags then return true end -- The older manager handles legacy session references.
 local restarting=P.bags and P.bags.resetting
 return TargetBot.isOn and TargetBot.isOn() or restarting and not restarting.done or false
end
function P.validate(cfg)
 local supported,reason=TargetBot.LootMode.canSelect(cfg.engine)
 if not supported then return false,reason end
 if cfg.filter~='accept'and cfg.filter~='skip'then return false,'Selecciona un filtro de objetos.'end
 for _,field in ipairs({'minCapacity','maxDanger'})do
  local n=tonumber(cfg[field]);if not n or n~=n or n<0 or n>1000000 or n~=math.floor(n)then return false,'Valor no valido: '..field end
 end
 return true
end
function P.commit(cfg)
 local ok,message=P.validate(cfg);if not ok then return false,message end
 storage.extras=storage.extras or{}
 local value=P.copy(cfg);value.version=3;value.accepted=entries(value.accepted);value.ignored=entries(value.ignored)
 if P.bags then P.bags.normalize(value)end
 storage.extras[key]=value;TargetBot.LootMode.reset()
 pending,failures=nil,{};P.message=''
 return true
end
function P.accepts(id,cfg)
 cfg=cfg or P.current();if not cfg then return false end
 local list=cfg.filter=='skip'and cfg.ignored or cfg.accepted
 local found=false;for _,v in ipairs(list or{})do if tonumber(v.id)==id then found=true;break end end
 return cfg.filter=='skip'and not found or cfg.filter=='accept'and found
end
local function allContainers()return g_game.getContainers()or{}end
local function containerById(open,id)
 for _,c in pairs(open)do if call(c,'getId')==id then return c end end
end
local function inventorySlot(slot)
 local character=g_game.getLocalPlayer and g_game.getLocalPlayer()or player
 return call(character,'getInventoryItem',slot)
end
P.inventoryItem=inventorySlot
local function owner(c)
 local link=links[call(c,'getId')]
 if link and link.container==c and inventorySlot(link.path.root)==link.root then return link.item end
 if P.bags then local item=P.bags.source(c);if item then return item end end
 if ContainerManager and type(ContainerManager.getContainerSource)=='function'then
  local item=ContainerManager.getContainerSource(c);if item then return item end
 end
 return call(c,'getContainerItem')
end
P.containerOwner=owner
-- A carried inventory path distinguishes equal-looking backpacks. Container
-- window IDs alone are not persisted because they can change after reconnect.
local function pathFor(item,open,seen,depth)
 if not item or depth>12 or seen[item]then return end;seen[item]=true
 local p=call(item,'getPosition');local id=call(item,'getId')
 if not p or p.x~=65535 or not id then return end
 if p.y>0 and p.y<64 then
  local root=inventorySlot(p.y)
  if root and call(root,'getId')==id and same(call(root,'getPosition'),p)then return{root=p.y,ids={id},slots={}}end
  return
 end
 local parent=containerById(open,p.y-64);if not parent or parent.lootContainer then return end
 local path=pathFor(owner(parent),open,seen,depth+1)
 if not path then return end
 path.slots[#path.slots+1]=p.z;path.ids[#path.ids+1]=id;return path
end
local function pathKey(path)
 if not path then return end
 local out={tostring(path.root)};for i,slot in ipairs(path.slots or{})do out[#out+1]=tostring(slot)..'@'..tostring(path.ids[i+1])end
 return table.concat(out,'/')..':'..tostring(path.ids[1])
end
P.pathKey=pathKey
function P.refKey(ref)
 if not ref then return end
 if ref.kind=='bag'then return'bag:'..tostring(ref.id)end
 if ref.kind=='path'then return pathKey(ref.path)end
 if ref.kind=='window'then return tostring(ref.session)..':'..tostring(ref.token)end
 return ref.kind
end
local function samePath(a,b)return pathKey(a)~=nil and pathKey(a)==pathKey(b)end
local function containerPath(c,open)
 local path=pathFor(owner(c),open,{},0)
 if path then return path end
 local link=links[call(c,'getId')]
 if link and link.container==c and inventorySlot(link.path.root)==link.root then return P.copy(link.path)end
end
P.carriedPath=function(c)return containerPath(c,allContainers())end
-- Open packets can contain a detached header item. Bind the window only after
-- observing the actual carried item before use and its unambiguous Open reply.
function P.observeUse(position,id)
 for key,receipt in pairs(openReceipts)do if time()>receipt.expires then openReceipts[key]=nil end end
 if not position or position.x~=65535 then return end
 local open=allContainers();local item
 if position.y>0 and position.y<64 then item=inventorySlot(position.y)
 elseif position.y>=64 then
  local parent=containerById(open,position.y-64)
  if parent and containerPath(parent,open)then
   for _,candidate in ipairs(call(parent,'getItems')or{})do
    if call(candidate,'getId')==id and same(call(candidate,'getPosition'),position)then item=candidate;break end
   end
  end
 end
 if not item or call(item,'getId')~=id or call(item,'isContainer')~=true then return end
 local path=pathFor(item,open,{},0);if not path then return end
 local prior=openReceipts[id]
 if prior and(prior.ambiguous or prior.item~=item)then
  openReceipts[id]={ambiguous=true,expires=time()+2500};return
 end
 local before={};for _,c in pairs(open)do before[call(c,'getId')]=c end
 openReceipts[id]={item=item,path=path,root=inventorySlot(path.root),before=before,expires=time()+2500}
end
function P.observeOpen(c,previous)
 if not c or c.lootContainer then return end
 local id=call(call(c,'getContainerItem'),'getId');local receipt=openReceipts[id]
 if receipt and not receipt.ambiguous and time()<=receipt.expires and receipt.before[call(c,'getId')]~=c and inventorySlot(receipt.path.root)==receipt.root then
  links[call(c,'getId')]={container=c,item=receipt.item,path=receipt.path,root=receipt.root}
  openReceipts[id]=nil;managedFrame=nil
 end
end
if type(onUse)=='function'then onUse(P.observeUse)end
if type(onContainerOpen)=='function'then onContainerOpen(P.observeOpen)end
if type(onContainerClose)=='function'then onContainerClose(function(c)
 local id=call(c,'getId');local link=links[id]
 if link and link.container==c then links[id]=nil;managedFrame=nil end
 local binding=windowBindings[id]
 if binding and binding.container==c then windowBindings[id]=nil;managedFrame=nil end
end)end
function P.options()
 local out={{text='Destinos anteriores',ref={kind='legacy'}},{text='Mochila principal',ref={kind='main'}}}
 local open=allContainers();local rows={}
 for _,c in pairs(open)do
  if not c.lootContainer then
   local item=owner(c);local path=containerPath(c,open)
   if path then rows[#rows+1]={container=c,path=path,item=item}
   else
    local position=call(item,'getPosition');local id=call(c,'getId');local itemId=call(item,'getId')
    -- Some clients detach the Open header (position 0,0,0 or 65535,65535,0).
    -- It cannot prove an inventory path, but the user can explicitly choose
    -- this live window. Its session token prevents a later ID from taking over.
    local detached=not position or position.x==0 or position.y==0
    local itemType=itemId and types(itemId)
    if (detached or position.x==65535)and itemId and call(itemType,'isContainer')==true and call(itemType,'isCorpse')~=true then
     local binding=windowBindings[id]
     if not binding or binding.container~=c then
      windowSerial=windowSerial+1;binding={container=c,token=windowSerial};windowBindings[id]=binding
     end
     local label=P.name(itemId)..' # '..id..' (sesion)'
     out[#out+1]={text=label,ref={kind='window',window=id,id=itemId,session=session,token=binding.token,label=label},container=c}
    end
   end
  end
 end
 table.sort(rows,function(a,b)return pathKey(a.path)<pathKey(b.path)end)
 for _,row in ipairs(rows)do
  local label=P.name(call(row.item,'getId'))..' ['..pathKey(row.path)..']'
  out[#out+1]={text=label,ref={kind='path',path=row.path,id=call(row.item,'getId'),label=label},container=row.container}
 end
 return out
end
-- A virtual BotItem reports an item type, not a physical backpack. Never pick
-- the first matching window when two identical backpacks are open.
function P.refForItemId(id)
 if not id or call(types(id),'isContainer')~=true then
  return nil,'El objeto elegido no es una mochila o contenedor valido.'
 end
 local found
 for _,option in ipairs(P.options())do
  if option.ref.id==id then
   if found then return nil,'Hay varias BPs con ese ID. Elige la mochila concreta en la lista de destinos.'end
   found=option.ref
  end
 end
 if not found then return nil,'Abre esa mochila y vuelve a seleccionarla. Solo se puede enviar loot a una BP abierta.'end
 return P.copy(found)
end
function P.optionsStamp()
 local out={}
 for _,option in ipairs(P.options())do
  out[#out+1]=option.text..'='..tostring(P.refKey(option.ref))
 end
 table.sort(out)
 return table.concat(out,'|')
end
function P.refEqual(a,b)
 if not a or not b then return a==b end
 if a.kind~=b.kind then return false end
 return P.refKey(a)==P.refKey(b)
end
function P.refLabel(ref)
 if not ref or ref.kind=='none'then return 'Sin asignar'end
 if ref.kind=='legacy'then return 'Destinos anteriores'end
 if ref.kind=='main'then return 'Mochila principal'end
 return ref.label or('ID '..tostring(ref.id))
end
local function resolve(ref,open,cfg)
 local out={};if not ref then return out end
 if ref.kind=='bag'and P.bags then local c=P.bags.current(ref.id);return c and{c}or{}end
 ref=P.remapReference and P.remapReference(ref)or ref
 local binding=destinationBindings[P.refKey(ref)]
 if binding and containerById(open,call(binding,'getId'))==binding and not binding.lootContainer then return{binding}end
 for _,c in pairs(open)do
  if not c.lootContainer then
   local item=owner(c);local matched=false
   if ref.kind=='path'then matched=samePath(containerPath(c,open),ref.path)
   elseif ref.kind=='window'then
    local binding=windowBindings[ref.window]
    matched=ref.session==session and binding and binding.token==ref.token and binding.container==c and call(c,'getId')==ref.window
   elseif ref.kind=='main'then
    local main=inventorySlot(SlotBack or InventorySlotBack or 3)
    matched=item==main or(main and same(call(item,'getPosition'),call(main,'getPosition'))and call(item,'getId')==call(main,'getId'))
   elseif ref.kind=='legacy'then
    local p=call(item,'getPosition')
    if containerPath(c,open)or p and p.x==65535 then
     for _,entry in ipairs(cfg.legacy or{})do if call(item,'getId')==entry.id then matched=true;break end end
    end
   end
   if matched then out[#out+1]=c end
  end
 end
 table.sort(out,function(a,b)return(call(a,'getId')or 0)<(call(b,'getId')or 0)end)
 return out
end
P.resolve=resolve
-- Display aliases belong to saved Looting categories, independently of CM.
function P.containerLabel(c)
 if not c or c.lootContainer or not P.ownsContainers()then return end
 if P.bags then if not P.bags.carried(c)then return end
 elseif not P.carriedPath(c)then return end
 local cfg=P.current();local labels={};local open=allContainers()
 for _,category in ipairs(P.categories)do
  local ref=(cfg.categories or{})[category[1]];local matched=false
  if ref and ref.kind=='bag'then matched=call(call(c,'getContainerItem'),'getId')==ref.id
  elseif ref and(ref.kind=='path'or ref.kind=='window')then
   for _,candidate in ipairs(resolve(ref,open,cfg))do if candidate==c then matched=true;break end end
  end
  if matched then labels[#labels+1]=category[2]end
 end
 if #labels>0 then return table.concat(labels,' / ')end
end
local function visitReferences(cfg,callback)
 if not cfg then return end
 for _,group in ipairs({'categories','overrides'})do
  for key,ref in pairs(cfg[group]or{})do callback(ref,cfg[group],key)end
 end
 if cfg.main then callback(cfg.main,cfg,'main')end
end
function P.remapReference(ref)
 local seen={}
 while ref do
  local key=P.refKey(ref);if not reboundRefs[key]or seen[key]then break end
  seen[key]=true;ref=reboundRefs[key]
 end
 return ref
end
function P.refreshReferences(cfg)
 visitReferences(cfg,function(ref,group,key)
  local updated=P.remapReference(ref);if updated~=ref then group[key]=P.copy(updated)end
 end)
end
function P.selectedContainerTypes()
 local ids={}
 if P.active()then visitReferences(P.current(),function(ref)if ref.id then ids[ref.id]=true end end)end
 return ids
end
function P.ownedContainerTypes()
 return P.ownsContainers() and P.selectedContainerTypes() or {}
end
function P.captureContainer(container)
 local refs={};local cfg=P.current()
 if not P.active()then return refs end
 visitReferences(cfg,function(ref)
  if not ref.id then return end
  for _,c in ipairs(resolve(ref,allContainers(),cfg))do
   if c==container then refs[P.refKey(P.remapReference(ref))]=true;break end
  end
 end)
 return refs
end
function P.followContainer(refs,container)
 for key in pairs(refs or{})do destinationBindings[key]=container end
 managedFrame=nil;P.bindingRevision=P.bindingRevision+1
end
function P.containerForType(id,notFull)
 if not P.active()then return end
 local cfg=P.current();local found
 visitReferences(cfg,function(ref)
  if ref.id==id and not found then
   for _,c in ipairs(resolve(ref,allContainers(),cfg))do
    if not notFull or(call(c,'getItemsCount')or 0)<(call(c,'getCapacity')or 0)then found=c;break end
   end
  end
 end)
 return found
end
function P.prepareContainerRestart()
 if not P.active()then restartRefs=nil;return end
 restartRefs={};destinationBindings={}
 pending,failures=nil,{}
 visitReferences(P.current(),function(ref)
  if ref.id and(ref.kind=='window'or ref.kind=='path')then restartRefs[P.refKey(ref)]=ref.id end
 end)
 managedFrame=nil
end
function P.restoreContainerDestination(container)
 if not restartRefs then return end
 local ref
 for _,option in ipairs(P.options())do if option.container==container then ref=option.ref;break end end
 if not ref then return end
 local cfg=P.current();local changed=false
 visitReferences(cfg,function(old,group,key)
  local oldKey=P.refKey(old)
  if restartRefs[oldKey]==ref.id then
   reboundRefs[oldKey]=P.copy(ref);group[key]=P.copy(ref);changed=true
  end
 end)
 for key,id in pairs(restartRefs)do if id==ref.id then restartRefs[key]=nil end end
 if changed then managedFrame=nil;P.bindingRevision=P.bindingRevision+1 end
end
function P.finishContainerRestart()restartRefs=nil end
function P.destinationRefs(id,cfg,explicitOnly)
 local refs,used={},{}
 local function add(ref)
  if not ref then return end
  local k=P.refKey(ref)
  if not used[k]then used[k]=true;refs[#refs+1]=ref end
 end
 add((cfg.overrides or{})[tostring(id)])
 add((cfg.categories or{})[P.category(id)])
 add((cfg.categories or{}).unassigned)
 if cfg.fallback and not explicitOnly then add(cfg.main)end
 return refs
end
function P.ownsItem(item)
 if not P.ownsContainers() then return false end
 local cfg=P.current()
 local id=call(item,'getId')
 if not id or not P.accepts(id,cfg) then return false end
 for _,ref in ipairs(P.destinationRefs(id,cfg,true)) do
  if ref.kind=='bag' or ref.kind=='window' or ref.kind=='path' or ref.kind=='main'
    or ref.kind=='legacy' and #(cfg.legacy or {})>0 then return true end
 end
 return false
end
function P.space(ref,cfg)
 local total,found=0,false
 for _,c in ipairs(resolve(ref,allContainers(),cfg))do
  found=true;total=total+math.max(0,(call(c,'getCapacity')or 0)-(call(c,'getItemsCount')or 0))
 end
 return found and tostring(total)or'--'
end
function P.destinationSlot(item,container)
 local id=call(item,'getId')
 if call(item,'isStackable')then
  for slot,other in ipairs(call(container,'getItems')or{})do
   local count=call(other,'getCount')or 0
   if call(other,'getId')==id and count<100 then
    return call(container,'getSlotPosition',slot-1),math.min(call(item,'getCount')or 1,100-count)
   end
  end
 end
 local used=call(container,'getItemsCount')or 0
 if used<(call(container,'getCapacity')or 0)then
  return call(container,'getSlotPosition',used),math.max(1,call(item,'getCount')or 1)
 end
end
function P.destination(item,cfg)
 local id=call(item,'getId');local open=allContainers()
 for _,ref in ipairs(P.destinationRefs(id,cfg))do
  if ref.kind=='bag'and P.bags then
   local _,state=P.bags.ensure(ref.id,item)
   if state=='waiting'then P.message=P.bags.message or'Preparando BP de loot';return end
  end
  for _,c in ipairs(resolve(ref,open,cfg))do
   local position,count=P.destinationSlot(item,c)
   if position then return c,position,count end
   if not P.bags and ContainerManager and type(ContainerManager.advanceLootContainer)=='function'and ContainerManager.advanceLootContainer(c)then return end
  end
 end
 return nil
end
local function itemCount(container,id)
 local amount=0
 for _,item in ipairs(call(container,'getItems')or{})do if call(item,'getId')==id then amount=amount+(call(item,'getCount')or 1)end end
 return amount
end
function P.hasPendingMove()
 return pending~=nil
end
function P.waiting()
 local job=pending
 if not job then return false end
 local open=allContainers()
 local source=containerById(open,job.source)
 local destination=containerById(open,job.destination)
 if source~=job.sourceObject or destination~=job.destObject then
  P.message='Cambio la ventana; movimiento sin confirmar'
 elseif itemCount(source,job.id)<=job.sourceCount-job.amount and
        itemCount(destination,job.id)>=job.destCount+job.amount then
  -- Identical items may shift into the vacated slot. Count both sides instead
  -- of treating the unchanged item ID at that position as a failed move.
  P.message='Movimiento confirmado'
  if job.retryBucket.items[job.retryKey]==job.retryEntry then
   job.retryBucket.items[job.retryKey]=nil
  end
  pending=nil
  if P.bags then P.bags.afterMove(destination)end
  return false
 elseif time()<job.untilAt then
  return true
 else
  P.message='Movimiento sin confirmar; reintento limitado'
 end
 pending=nil
 return false
end
function P.move(item,source,dest,position,count)
 if P.waiting()then return true end
 local id=call(item,'getId');if not id or not P.validId(id)then return false end
 local origin=call(item,'getPosition');local sourceId=call(source,'getId')
 if not origin or origin.x~=65535 or sourceId==nil then return false end
 if not dest then dest,position,count=P.destination(item,P.current())end
 if not dest or not position then P.message=P.bags and P.bags.message or('Sin espacio o destino abierto: '..P.name(id));return false end
 if dest==source then return false end
 local bucket=failures[sourceId]
 if not bucket or bucket.container~=source then bucket={container=source,items={}};failures[sourceId]=bucket end
 local k=id..':'..origin.z..':'..tostring(call(item,'getCount')or 1)
 local retry=bucket.items[k]
 if type(retry)~='table'or retry.item~=item or retry.destination~=dest or time()-(retry.at or 0)>=5000 then
  retry={item=item,destination=dest,attempts=0,at=time()};bucket.items[k]=retry
 end
 if retry.attempts>=3 then P.message='Reintento de recogida en espera: '..P.name(id);return false end
 local snapshot={source=sourceId,sourceObject=source,id=id,sourceCount=itemCount(source,id),untilAt=time()+1200,
  destination=call(dest,'getId'),destObject=dest,destCount=itemCount(dest,id),amount=count,
  retryBucket=bucket,retryKey=k,retryEntry=retry}
 retry.attempts=retry.attempts+1;retry.at=time()
 local ok,result=pcall(g_game.move,item,position,count)
 if not ok or result==false then P.message='El cliente rechazo el movimiento';return false end
 pending=snapshot;P.message='Recogiendo '..P.name(id);return true
end
function P.reset()pending,failures=nil,{};managedFrame=nil;P.message=''end
function P.isManagedItem(item,source,explicitOnly)
 if not P.active()or not P.accepts(call(item,'getId'))then return false end
 local cfg=P.current()
 if not managedFrame or managedFrame.time~=time()or managedFrame.cfg~=cfg then
  managedFrame={time=time(),cfg=cfg,refs={}}
  local open=allContainers()
  local function remember(ref)
   if not ref then return end
   local key=P.refKey(ref)
   if not managedFrame.refs[key]then
    local found={};for _,c in ipairs(resolve(ref,open,cfg))do found[call(c,'getId')]=c end
    managedFrame.refs[key]=found
   end
  end
  for _,ref in pairs(cfg.categories or{})do remember(ref)end
  for _,ref in pairs(cfg.overrides or{})do remember(ref)end
  if cfg.fallback then remember(cfg.main)end
 end
 for _,ref in ipairs(P.destinationRefs(call(item,'getId'),cfg,explicitOnly))do
  local key=P.refKey(ref)
  if managedFrame.refs[key]and managedFrame.refs[key][call(source,'getId')]==source then return true end
 end
 return false
end
