CaveBot.Extensions.Bank = {}

-- Banker waypoint. Accepted values (commas separate fields; upper/lower case does not matter):
--   deposit                          deposit all, nearest banker
--   deposit all, Naji                deposit all with that NPC
--   withdraw 10000, Naji             also: withdraw, Naji, 10000  /  withdraw 10000
--   withdraw all                     withdraw the whole balance   (withdraw all, keep 5000)
--   transfer all, Name               transfer the whole balance to Name
--   transfer 50000, Name             transfer exactly 50000 (nothing if the balance is lower)
--   transfer all, Name, keep 5000    all but 5000
--   transfer all, Name, deposit      first deposit the gold you carry, then transfer everything
--   transfer all, Name, Naji         with that NPC
--   balance                          only reads the balance into the Rino console
--   transfer, Naji, Name, 5000       old form: all but 5000 to Name (still works)
-- The destination is always the field right after "transfer all"/"transfer 50000" (old form: the
-- third field), taken literally, so a player called "Deposit" or "Keep" is still the destination.
-- Amounts: 50000, 50.000, 50,000, 50k, 1kk. NPC name: optional. Without it, or if that NPC is not
-- in sight, the nearest NPC whose name has "bank" is used, or the only NPC in sight. Every
-- problem is written in the Rino console.

local MAX_REACH_TRIES = 20 -- walking attempts towards the NPC before skipping the waypoint
local NPC_REACH = 3        -- SQM within which the NPC hears the greeting
local MIN_STEP = 300       -- ms between two lines, even with a lower talk delay
local REPLY_WAIT = 3000    -- ms to wait for the balance answer

-- The conversation of the bank waypoint running now:
-- {npc=lowercase name, action=, replies={}, wantBalance=, balance=, done=, result=, deadline=}
local pending = nil

local function log(message, detail)
  if RinoConsole and type(RinoConsole.log) == "function" then
    pcall(RinoConsole.log, "action", "CaveBot", "Bank: " .. message, detail)
  end
end

local function fail(message)
  warn("CaveBot[Bank]: " .. message)
  log(message)
  return false
end

local function trim(text)
  return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clock() return tonumber(now) or 0 end

-- "10000", "10.000", "10,000", "10k", "2kk" -> number; anything else -> nil
local function parseAmount(text)
  text = trim(text):lower()
  local digits, suffix = text:match("^([%d%.,]+)%s*(k*)$")
  if not digits then return nil end
  local n = tonumber((digits:gsub("[%.,]", "")))
  if not n then return nil end
  return n * (1000 ^ #suffix)
end

-- "1", "12", "123", "1,234", "12,345,678": a number written with thousands commas so far.
local function grouped(text)
  local first, rest = text:match("^(%d+)(.*)$")
  if not first or #first > 3 then return false end
  return rest == "" or rest:gsub(",%d%d%d", "") == ""
end

-- Tibia character names: letters, spaces, apostrophes and hyphens, never digits.
local function validName(text)
  return text ~= nil and text:match("^%a[%a%s'%-]*$") ~= nil and #text <= 30
end

-- Returns {action=, npc=, amount=, all=, transferTo=, keep=, depositFirst=} or nil, error text.
local function parse(value)
  local fields = {}
  for field in (tostring(value or "") .. ","):gmatch("([^,]*),") do fields[#fields + 1] = trim(field) end
  while #fields > 1 and fields[#fields] == "" do table.remove(fields) end
  -- "10,000" written with a thousands comma splits into "10" and "000": glue such a piece back,
  -- but only onto a number that is still a valid grouping ("50000" + "123" stays apart). Names
  -- never hold digits, so no name is glued.
  local i = 2
  while i <= #fields do
    local before = fields[i - 1]:match("([%d,]+)$")
    if fields[i]:match("^%d%d%d$") and before and grouped(before) then
      fields[i - 1] = fields[i - 1] .. "," .. fields[i]; table.remove(fields, i)
    else i = i + 1 end
  end
  local head = (fields[1] or ""):lower()
  local action, rest = head:match("^(%a+)%s*(.*)$")
  local known = {deposit = true, withdraw = true, transfer = true, balance = true}
  if not known[action] then
    return nil, "accion desconocida '" .. tostring(fields[1]) .. "': usa deposit, withdraw, transfer o balance"
  end
  local data = {action = action, keep = 0}
  local function badName(name)
    return "nombre de destino no valido '" .. tostring(name) .. "' (solo letras, espacios, ' y -)"
  end

  if action == "transfer" and rest == "" then
    -- Old form: transfer, NPC, Name, balance left   (NPC may be left empty)
    if #fields > 4 then return nil, "transfer (forma antigua): transfer, NPC, Nombre, oro que se queda" end
    data.npc = (fields[2] or "") ~= "" and fields[2] or nil
    data.transferTo = fields[3]
    if not data.transferTo or data.transferTo == "" then
      return nil, "transfer necesita destino: transfer all, NombreDestino  (o transfer 50000, NombreDestino)"
    end
    if not validName(data.transferTo) then return nil, badName(data.transferTo) end
    if (fields[4] or "") ~= "" then
      data.keep = parseAmount(fields[4])
      if not data.keep then return nil, "oro que se queda no valido '" .. fields[4] .. "' (ejemplo: 5000)" end
    end
    data.all = true
    return data
  end

  if rest == "all" or rest == "todo" then data.all = true
  elseif rest ~= "" then
    data.amount = parseAmount(rest)
    if not data.amount then return nil, "cantidad no valida '" .. rest .. "' (ejemplos: 50000, 50k, 1kk, all)" end
  end
  local first = 2
  if action == "transfer" then
    data.transferTo = fields[2]
    if not data.transferTo or data.transferTo == "" then
      return nil, "transfer necesita destino: transfer all, NombreDestino  (o transfer 50000, NombreDestino)"
    end
    if not validName(data.transferTo) then return nil, badName(data.transferTo) end
    first = 3
  end
  for j = first, #fields do
    local f = fields[j]
    local low = f:lower()
    local keepText = low:match("^keep%s+(.+)$") or low:match("^deja%s+(.+)$") or low:match("^dejar%s+(.+)$")
    if f == "" then
      if action == "transfer" then return nil, "campo vacio en el waypoint (sobra una coma)" end
    elseif keepText then
      local keep = parseAmount(keepText)
      if not keep then return nil, "cantidad a dejar no valida '" .. f .. "' (ejemplo: keep 5000)" end
      data.keep = keep
    elseif action == "transfer" and (low == "deposit" or low == "depositar" or low == "deposit all") then
      data.depositFirst = true
    elseif action ~= "transfer" and (low == "all" or low == "todo") and not data.amount then
      data.all = true
    elseif action ~= "transfer" and parseAmount(f) and not data.amount and not data.all then
      data.amount = parseAmount(f)
    elseif not data.npc then
      data.npc = f
    else
      return nil, "no entiendo '" .. f .. "' (el NPC ya es '" .. data.npc .. "')"
    end
  end
  if data.amount and data.amount <= 0 then return nil, action .. ": la cantidad debe ser mayor que 0" end
  if action == "transfer" and not data.amount then data.all = true end
  if action == "withdraw" and not data.amount and not data.all then
    return nil, "withdraw necesita una cantidad o all, por ejemplo: withdraw 10000, NombreNPC"
  end
  if action == "deposit" and not data.amount then data.all = true end
  if data.keep > 0 and not data.all then
    return nil, "keep solo vale con all (transfer all / withdraw all)"
  end
  return data
end
CaveBot.Extensions.Bank.parse = parse -- for tests

local function visibleNpcs()
  local list = {}
  local me = player and player:getPosition()
  for _, spec in pairs(getSpectators() or {}) do
    local ok, isNpc = pcall(function() return spec:isNpc() end)
    if ok and isNpc then
      local pos = spec:getPosition()
      if pos and me and pos.z == me.z then
        list[#list + 1] = {creature = spec, name = spec:getName(),
          dist = math.max(math.abs(pos.x - me.x), math.abs(pos.y - me.y))}
      end
    end
  end
  table.sort(list, function(a, b) return a.dist < b.dist end)
  return list
end

-- The NPC to talk to, or nil and why.
local function findBanker(wanted)
  local list = visibleNpcs()
  local names = {}
  for _, entry in ipairs(list) do names[#names + 1] = entry.name end
  local seen = #names > 0 and (" NPC a la vista: " .. table.concat(names, ", ") .. ".") or " No hay NPC a la vista."
  if wanted then
    local low = wanted:lower()
    for _, entry in ipairs(list) do if entry.name:lower() == low then return entry.creature end end
    for _, entry in ipairs(list) do if entry.name:lower():find(low, 1, true) then return entry.creature end end
  end
  for _, entry in ipairs(list) do if entry.name:lower():find("bank", 1, true) then return entry.creature end end
  if #list == 1 then return list[1].creature end
  if wanted then return nil, "no veo al NPC '" .. wanted .. "'." .. seen end
  return nil, "no se cual es el banquero: escribe su nombre en el waypoint." .. seen
end

local function lineStep()
  return math.max(MIN_STEP, tonumber(storage.extras and storage.extras.talkDelay) or 1000)
end

-- Lines said one after another in the conversation `rev`, from `at` ms on; returns when the
-- last one is said. A line is a string, or a function that says its own line.
local function sayLines(rev, at, lines, step)
  for _, line in ipairs(lines) do
    schedule(at, function()
      if not CaveBot.IsNpcConversationCurrent(rev) then return end
      if type(line) == "function" then line() else NPC.say(line) end
    end)
    at = at + step
  end
  return at - step
end

-- Starts the conversation for `data`; the waypoint then waits (retry) until pending.done.
local function start(data, npcName)
  local step = lineStep()
  local job = {npc = npcName:lower(), action = data.action, replies = {}}
  pending = job
  -- "hi" through CaveBot.Conversation: a new conversation revision, older replies/closings void.
  local _, rev = CaveBot.Conversation("hi")
  job.rev = rev
  local function finish(result, closeIn)
    if job.done then return end
    CaveBot.FinishNpcConversation(closeIn or 0, rev)
    -- Let the last reply and the goodbye arrive before the next waypoint.
    schedule((closeIn or 0) + 500, function()
      local replies = job.replies
      if #replies == 0 then
        log(data.action .. ": " .. npcName .. " no respondio nada (comprueba que es el banquero).")
      else
        log(data.action .. ": respuesta de " .. npcName, replies[#replies])
      end
      job.done, job.result = true, result
    end)
  end
  job.finish = finish

  if data.action == "deposit" or data.action == "withdraw" and data.amount then
    local lines = data.action == "deposit"
      and {"deposit " .. (data.amount and tostring(math.floor(data.amount)) or "all"), "yes"}
      or {"withdraw", tostring(math.floor(data.amount)), "yes"}
    local last = sayLines(rev, step, lines, step)
    log(table.concat(lines, " ", 1, #lines - 1) .. " con " .. npcName)
    schedule(last + 1, function()
      if CaveBot.IsNpcConversationCurrent(rev) then finish(true, step) else job.done, job.result = true, false end
    end)
    job.deadline = clock() + last + step + 5000
    return
  end

  -- balance, withdraw all, transfer: read the balance first (after depositing, if asked).
  local at = step
  if data.depositFirst then
    at = sayLines(rev, at, {"deposit all", "yes"}, step) + step + 800 -- the deposit answer first
    log("deposit all con " .. npcName .. " antes de " .. data.action)
  end
  -- Only a banker line that arrives after this question counts as the balance.
  local asked = sayLines(rev, at, {function() job.wantBalance = true; job.balance = nil; NPC.say("balance") end}, step)
  local function decide()
    local balance = job.balance
    if not balance then
      log(data.action .. ": " .. npcName .. " no respondio el balance; no se hace nada.")
      return finish(false)
    end
    if data.action == "balance" then
      log("saldo en el banco: " .. balance .. " gp (" .. npcName .. ")")
      return finish(true)
    end
    local available = balance - data.keep
    local amount = data.all and available or data.amount
    if amount <= 0 then
      log(data.action .. ": saldo " .. balance .. ", nada que mover (se quedan " .. data.keep .. ").")
      return finish(true)
    end
    if amount > available then
      log(data.action .. ": saldo " .. balance .. " no alcanza para " .. amount .. "; no se hace nada.")
      return finish(true)
    end
    amount = tostring(math.floor(amount))
    local lines
    if data.action == "withdraw" then
      lines = {"withdraw", amount, "yes"}
      log("withdraw " .. amount .. " de " .. balance .. " con " .. npcName)
    else
      lines = {"transfer", amount, data.transferTo, "yes"}
      log("transfer " .. amount .. " de " .. balance .. " a " .. data.transferTo .. " con " .. npcName)
    end
    local last = sayLines(rev, step, lines, step)
    schedule(last + 1, function()
      if CaveBot.IsNpcConversationCurrent(rev) then finish(true, step) else job.done, job.result = true, false end
    end)
    job.deadline = clock() + last + step + 5000
  end
  local waited = 0
  local function check()
    if job.done then return end
    if not CaveBot.IsNpcConversationCurrent(rev) then job.done, job.result = true, false; return end
    if job.balance or waited >= REPLY_WAIT then return decide() end
    waited = waited + 100
    schedule(100, check)
  end
  schedule(asked + 300, check)
  job.deadline = clock() + asked + REPLY_WAIT + 4 * step + 8000
end

CaveBot.Extensions.Bank.setup = function()
  CaveBot.registerAction("bank", "#db5a5a", function(value, retries)
    -- A fresh visit of this waypoint forgets any older conversation.
    if retries == 0 then pending = nil end
    if pending then
      if pending.done then
        local result = pending.result
        if result == false then log("la conversacion con el banquero no termino bien.") end
        pending = nil
        return result ~= false
      end
      if clock() > (pending.deadline or 0) then
        pending = nil
        return fail("la conversacion con el banquero se interrumpio (te alejaste o no respondio).")
      end
      return "retry"
    end

    local data, err = parse(value)
    if not data then return fail(err .. " (waypoint: '" .. tostring(value) .. "')") end

    local npc, why = findBanker(data.npc)
    if not npc then return fail(why .. " Se salta el waypoint.") end
    local npcName = npc:getName()

    if not CaveBot.MatchPosition(npc:getPosition(), NPC_REACH) then
      if retries >= MAX_REACH_TRIES then
        return fail("no consigo llegar junto a " .. npcName .. "; se salta el waypoint.")
      end
      CaveBot.GoTo(npc:getPosition(), NPC_REACH)
      return "retry"
    end

    start(data, npcName)
    return "retry"
  end)

  CaveBot.Editor.registerAction("bank", "bank", {
    value = "deposit all, NombreNPC",
    title = "Banco",
    description = "deposit all  |  withdraw 10000  |  withdraw all  |  balance\n" ..
      "transfer all, Nombre  |  transfer 50000, Nombre  |  transfer all, Nombre, keep 5000\n" ..
      "transfer all, Nombre, deposit  (deposita lo que llevas y transfiere todo)\n" ..
      "Cantidades: 50000, 50k, 1kk. NPC opcional al final; sin el, usa el NPC con 'bank' en el nombre.",
  })
end

onTalk(function(name, level, mode, text, channelId, pos)
  if type(text) ~= "string" or type(name) ~= "string" then return end
  local job = pending
  if not job or job.done or name:lower() ~= job.npc then return end
  -- Only the banker NPC itself: a player with the same name cannot be an NPC.
  local okNpc, isNpc = pcall(function()
    local who = getCreatureByName(name)
    return who and who:isNpc()
  end)
  if okNpc and isNpc == false then return end
  local replies = job.replies
  replies[#replies + 1] = text:sub(1, 200)
  if #replies > 6 then table.remove(replies, 1) end
  if job.wantBalance and not job.balance then
    local amount = text:match("[Bb]alance is ([%d%.,]+)")
    if amount then job.balance = tonumber((amount:gsub("[%.,]", ""))) end
  end
end)
