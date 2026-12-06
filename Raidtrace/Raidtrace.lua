-- Raidtrace: records what the combat log can't show, for after-raid reports and LogForge.
-- In any dungeon or raid (not battlegrounds) it turns the combat log on and writes a session to
-- RaidtraceDB: raid roster with groups, pet owners, every group member's buffs (full list at
-- first sight and at every boss pull, changes in between, and when someone is out of sight),
-- boss health and the boss's target (from the group's targets), raid health and mana every
-- second during boss fights (0.5 s or 2 s in the options), every heal with its overheal (the 1.12
-- combat log has none), loot, boss yells and emotes, and system messages. Players' chat (raid
-- warnings, raid leader) and the chat log only when switched on in the options.
-- SavedVariables reach disk only on /reload, logout or exit. The chat log is buffered too, so
-- the optional self-whisper markers do not survive a crash either.
-- One file for two clients. 1.12 runs Lua 5.0 (no # operator, event args in globals); 1.14
-- Classic Era (on vanilla servers through a proxy) runs Lua 5.1 with the newer group API,
-- handler arguments and boolean logging switches. The code sticks to Lua 5.0.
-- It never changes your target, so target-swap range checks (pfUI) are unaffected.

local VERSION = 6
local MAX_SESSIONS = 30
local TICK = 0.5          -- seconds between boss health/target samples while the group fights
local IDLE_END = 3        -- seconds with nobody in combat that end a fight
local MARK = "[Raidtrace]"
local SNAP_CHOICES = { 0.5, 1, 2 }   -- seconds between raid health/mana snapshots in boss fights (option "snap")
local AURA_PASS = 3      -- seconds for one buff scan over the whole group
local MAX_BUFFS = 32

local _, _, _, TOC = GetBuildInfo()   -- 1.12 returns no interface number
local MODERN = (TOC or 0) >= 11300
local fmod = math.mod or math.fmod
local ON, OFF = 1, 0
if MODERN then ON, OFF = true, false end   -- 0 is true in Lua 5.1 and would switch logging on

local function numRaid()
  if GetNumRaidMembers then return GetNumRaidMembers() end
  return IsInRaid() and GetNumGroupMembers() or 0
end

local function numParty()
  if GetNumPartyMembers then return GetNumPartyMembers() end
  return GetNumSubgroupMembers()
end

-- mana in any form: 1.14 reads a druid's mana in cat or bear form too, 1.12 only in caster form
local function mana(u)
  if MODERN then return UnitPower(u, 0), UnitPowerMax(u, 0) end
  if UnitPowerType(u) ~= 0 then return nil, nil end
  return UnitMana(u), UnitManaMax(u)
end

-- a hunter in Feign Death reads as dead; the buff list still carries the Feign Death aura
-- (1.12 UnitBuff gives the icon path, 1.14 the name)
local function feigning(u)
  if UnitIsFeignDeath then return UnitIsFeignDeath(u) end
  for i = 1, MAX_BUFFS do
    local b = UnitBuff(u, i)
    if not b then return false end
    if string.find(b, "Feign ?Death") then return true end
  end
  return false
end

local function isDead(u)
  return UnitIsDeadOrGhost(u) and not feigning(u)
end

local f = CreateFrame("Frame", "RaidtraceFrame")
local session, fight
local loggingSetByUs = { combat = false, chat = false }
local roster = {}         -- name -> "class,group,online,dead"
local pets = {}           -- owner -> pet name
local petsDirty = false
local rosterDirty = false
local elapsed, idle = 0, 0
local saveAt               -- seconds until an automatic /reload after a boss fight (option "autosave")
local testMode = false    -- /rtrace test: record outside instances and treat every hostile target as a boss
local zoneCheck = 0       -- seconds until the next zone check; the zone name lags the loading screen

-- clock: time() has 1 s resolution, GetTime() has ms; combine them
local baseTime, baseGT = time(), GetTime()
local function now()
  local t = time()
  if t - baseTime > 600 then baseTime, baseGT = t, GetTime() end
  return baseTime + (GetTime() - baseGT)
end

local function say(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffd8b24eRaidtrace:|r " .. msg)
end

local function opt()
  RaidtraceDB.opt = RaidtraceDB.opt or {}
  return RaidtraceDB.opt
end

-- options with their defaults (nil in the saved table = default)
local DEFAULTS = { chat = false, markers = false, autosave = false, heals = true, snap = 1, minimap = true, summary = true }
local function get(k)
  local v = opt()[k]
  if v == nil then return DEFAULTS[k] end
  return v
end

local function add(kind, a, b, c)
  if not session then return end
  local line = string.format("%.1f|%s", now(), kind)
  if a then line = line .. "|" .. a end
  if b then line = line .. "|" .. b end
  if c then line = line .. "|" .. c end
  table.insert(session.ev, line)
end

local function mark(text)
  -- live marker: a whisper to yourself lands in WoWChatLog.txt straight away
  if not get("markers") or not session or not session.raid then return end
  SendChatMessage(MARK .. " " .. text, "WHISPER", nil, UnitName("player"))
end

-- ---------- group ----------
local function groupUnits()
  local u = {}
  local n = numRaid()
  if n > 0 then
    for i = 1, n do table.insert(u, "raid" .. i) end
  else
    table.insert(u, "player")
    for i = 1, numParty() do table.insert(u, "party" .. i) end
  end
  return u
end

local function readRoster()
  local r = {}
  local n = numRaid()
  if n > 0 then
    for i = 1, n do
      local name, _, subgroup, _, class, _, _, online, isDead = GetRaidRosterInfo(i)
      if name then
        r[name] = string.format("%s,%d,%d,%d", class or "?", subgroup or 0, online and 1 or 0, (isDead and not feigning("raid" .. i)) and 1 or 0)
      end
    end
  else
    local units = groupUnits()
    for i = 1, table.getn(units) do
      local u = units[i]
      local name = UnitName(u)
      if name then
        r[name] = string.format("%s,1,%d,%d", UnitClass(u) or "?", UnitIsConnected(u) and 1 or 0, isDead(u) and 1 or 0)
      end
    end
  end
  return r
end

local function petUnit(u)
  if u == "player" then return "pet" end
  local _, _, kind, n = string.find(u, "^(%a+)(%d+)$")
  if kind == "raid" then return "raidpet" .. n end
  if kind == "party" then return "partypet" .. n end
end

local function readPets()
  -- PET|owner|name on every change, "-" when the pet is gone; the combat log never says whose pet it is
  local units = groupUnits()
  local seen = {}
  for i = 1, table.getn(units) do
    local owner = UnitName(units[i])
    local pu = petUnit(units[i])
    if owner and pu and UnitExists(pu) then
      local name = UnitName(pu)
      seen[owner] = true
      if name and pets[owner] ~= name then pets[owner] = name; add("PET", owner, name) end
    end
  end
  for owner in pairs(pets) do
    if not seen[owner] then pets[owner] = nil; add("PET", owner, "-") end
  end
end

local function snapshot(why)
  roster = readRoster()
  local parts = {}
  for name, v in pairs(roster) do table.insert(parts, name .. ":" .. v) end
  table.sort(parts)
  add("ROSTER", why, table.concat(parts, ";"))
  readPets()
end

local function rosterDiff()
  local new = readRoster()
  for name, v in pairs(new) do
    if not roster[name] then add("JOIN", name, v)
    elseif roster[name] ~= v then add("CHANGE", name, v) end
  end
  for name in pairs(roster) do
    if not new[name] then add("LEAVE", name) end
  end
  roster = new
end

local function anyInCombat()
  local units = groupUnits()
  for i = 1, table.getn(units) do
    if UnitAffectingCombat(units[i]) then return true end
  end
  return false
end

-- ---------- buffs ----------
-- AURAS|name|list|why  full state ("a;b;c", "?" out of sight); why = first, back, pull, dead
-- AURA|name|+|aura     gained, AURA|name|-|aura faded (only while the player is in sight)
-- SEEN|name|0          out of sight: nothing is known until the next AURAS
-- On 1.14 an aura is "name@spellId". 1.12's UnitBuff gives textures only, so names come from a
-- hidden tooltip, read again only when that player's textures change.
local auraState = {}      -- name -> { seen = bool, set = {aura = count}, sig = textures, names = list }
local auraQueue, auraPos, auraCarry = {}, 1, 0
local tip

local function tipName(u, i)
  if not tip then
    tip = CreateFrame("GameTooltip", "RaidtraceTip", nil, "GameTooltipTemplate")
  end
  tip:SetOwner(WorldFrame, "ANCHOR_NONE")
  tip:ClearLines()
  tip:SetUnitBuff(u, i)
  local line = getglobal("RaidtraceTipTextLeft1")
  return line and line:GetText()
end

local function readBuffs(u, st)
  local out = {}
  if MODERN then
    for i = 1, MAX_BUFFS do
      local name, _, _, _, _, _, _, _, _, id = UnitBuff(u, i)
      if not name then break end
      table.insert(out, id and (name .. "@" .. id) or name)
    end
    return out
  end
  local tex = {}
  for i = 1, MAX_BUFFS do
    local t = UnitBuff(u, i)
    if not t then break end
    table.insert(tex, t)
  end
  local sig = table.concat(tex, ";")
  if st.sig == sig and st.names then return st.names end
  for i = 1, table.getn(tex) do table.insert(out, tipName(u, i) or tex[i]) end
  st.sig, st.names = sig, out
  return out
end

local function auraList(set)
  local l = {}
  for a, n in pairs(set) do for _ = 1, n do table.insert(l, a) end end
  table.sort(l)
  return table.concat(l, ";")
end

local function scanUnit(u, why)
  local name = UnitName(u)
  if not name then return end
  local st = auraState[name]
  if not st then st = {}; auraState[name] = st end
  if not UnitIsConnected(u) or not UnitIsVisible(u) then
    if st.seen then add("SEEN", name, 0) end
    st.seen, st.set = false, nil
    if why then add("AURAS", name, "?", why) end
    return
  end
  if isDead(u) then
    if st.set and next(st.set) then add("AURAS", name, "", "dead") end
    st.seen, st.set, st.sig, st.names = true, {}, nil, nil
    if why then add("AURAS", name, "", why) end
    return
  end
  local set = {}
  local list = readBuffs(u, st)
  for i = 1, table.getn(list) do set[list[i]] = (set[list[i]] or 0) + 1 end
  if not st.set then
    add("AURAS", name, auraList(set), why or (st.seen == false and "back" or "first"))
  else
    for a, n in pairs(set) do
      for _ = (st.set[a] or 0) + 1, n do add("AURA", name, "+", a) end
    end
    for a, n in pairs(st.set) do
      for _ = (set[a] or 0) + 1, n do add("AURA", name, "-", a) end
    end
    if why then add("AURAS", name, auraList(set), why) end
  end
  st.seen, st.set = true, set
end

local function scanAll(why)
  local units = groupUnits()
  for i = 1, table.getn(units) do scanUnit(units[i], why) end
end

-- a few units per frame so a 40-player raid is covered every AURA_PASS seconds without a spike
local function auraStep(dt)
  if auraPos > table.getn(auraQueue) then
    auraQueue, auraPos = groupUnits(), 1
  end
  auraCarry = auraCarry + table.getn(auraQueue) * dt / AURA_PASS
  while auraCarry >= 1 and auraPos <= table.getn(auraQueue) do
    scanUnit(auraQueue[auraPos])
    auraPos = auraPos + 1
    auraCarry = auraCarry - 1
  end
end

-- ---------- healing and overheal ----------
-- H|caster|target|spell|amount|over|est|flags   one line per heal by a group member (option "heals")
--   over: the overheal ("" when unknown: a target outside the group, whose health the game gives in percent)
--   est:  1.14 only, this addon's own estimate next to the combat log's overheal (a cross-check)
--   flags: c = critical, p = a tick of a heal over time
-- HEALS|boss|name:amount:over:unknown;...       per boss fight, at its end
-- How overheal is known on 1.12: the heal message has no overheal, but UNIT_HEALTH gives a group
-- member's exact health on every change, and the client gets the heal message before the health
-- update that follows it. So the health known at the message is the health before the heal:
-- over = amount - (max - health). The heal is added to the known health, so a second heal in the
-- same instant sees the first. Checked against server-side data over a 40-player raid night: the
-- same overheal as the server's within 0.1 % for every healer.
local hpKnown = {}   -- name -> { cur, max }

local function groupUnit(u)
  return u == "player" or string.find(u or "", "^raid%d+$") or string.find(u or "", "^party%d$")
end

local function noteHealth(u)
  local name = UnitName(u)
  if not name then return end
  local m = UnitHealthMax(u)
  if not m or m <= 100 or not UnitIsConnected(u) then hpKnown[name] = nil; return end   -- percent only
  local st = hpKnown[name]
  if not st then st = {}; hpKnown[name] = st end
  st.cur, st.max = UnitHealth(u), m
end

local function healTotals(t, who, spell, amount, over)
  local r = t[who]
  if not r then r = { 0, 0, 0, 0, sp = {} }; t[who] = r end   -- amount, overheal, amount with unknown overheal, heals
  local sp = r.sp[spell]
  if not sp then sp = { 0, 0, 0, 0 }; r.sp[spell] = sp end
  local x = { r, sp }
  for i = 1, 2 do
    local v = x[i]
    v[1] = v[1] + amount
    if over then v[2] = v[2] + over else v[3] = v[3] + amount end
    v[4] = v[4] + 1
  end
end

local function stripRealm(n)
  if not n then return nil end
  return (string.gsub(n, "%-.*$", ""))
end

-- one heal seen in the combat log; logOver = the log's overheal (1.14), nil on 1.12
local function healed(caster, target, spell, amount, crit, periodic, logOver)
  if not session or not caster or not target or not amount then return end
  caster, target = stripRealm(caster), stripRealm(target)
  if not roster[caster] then return end   -- the group's heals only
  local st, est = hpKnown[target], nil
  if st then
    est = amount - (st.max - st.cur)
    if est < 0 then est = 0 end
    st.cur = st.cur + amount
    if st.cur > st.max then st.cur = st.max end
  end
  local over = est
  if logOver then over = logOver end
  spell = spell or "?"
  healTotals(session.heal, caster, spell, amount, over)
  if fight then healTotals(fight.heal, caster, spell, amount, over) end
  if get("heals") then
    add("H", caster, target, spell .. "|" .. amount .. "|" .. (over or "") .. "|" .. ((logOver and est) or "") .. "|"
      .. (crit and "c" or "") .. (periodic and "p" or ""))
  end
end

-- 1.12: the heal messages, as patterns built from the client's own templates (any language)
local function fmtPattern(fmt)
  local p, order, i, n = "^", {}, 1, 0
  local len = string.len(fmt)
  while i <= len do
    local c = string.sub(fmt, i, i)
    if c == "%" then
      local _, e, pos, kind = string.find(fmt, "^(%d?)%$?([sd])", i + 1)
      if e then
        n = n + 1
        table.insert(order, (pos ~= "" and tonumber(pos)) or n)
        if kind == "d" then p = p .. "(%d+)" else p = p .. "(.-)" end
        i = e + 1
      else
        p = p .. "%%"
        i = i + 2
      end
    else
      if string.find(c, "[%(%)%.%+%-%*%?%[%]%^%$]") then p = p .. "%" .. c else p = p .. c end
      i = i + 1
    end
  end
  return p .. "$", order
end

-- template, English text (when the global is missing), what its arguments are, flags; tried in this order
-- (crits before plain heals, "you" before another name, "X's spell" before a bare spell name)
local HEAL_TEMPLATES = {
  { "HEALEDCRITSELFSELF", "Your %s critically heals you for %d.", { "spell", "amount" }, "c", "me", "me" },
  { "HEALEDCRITSELFOTHER", "Your %s critically heals %s for %d.", { "spell", "target", "amount" }, "c", "me" },
  { "HEALEDCRITOTHERSELF", "%s's %s critically heals you for %d.", { "caster", "spell", "amount" }, "c", nil, "me" },
  { "HEALEDCRITOTHEROTHER", "%s's %s critically heals %s for %d.", { "caster", "spell", "target", "amount" }, "c" },
  { "HEALEDSELFSELF", "Your %s heals you for %d.", { "spell", "amount" }, "", "me", "me" },
  { "HEALEDSELFOTHER", "Your %s heals %s for %d.", { "spell", "target", "amount" }, "", "me" },
  { "HEALEDOTHERSELF", "%s's %s heals you for %d.", { "caster", "spell", "amount" }, "", nil, "me" },
  { "HEALEDOTHEROTHER", "%s's %s heals %s for %d.", { "caster", "spell", "target", "amount" }, "" },
  { "PERIODICAURAHEALOTHERSELF", "You gain %d health from %s's %s.", { "amount", "caster", "spell" }, "p", nil, "me" },
  { "PERIODICAURAHEALSELFSELF", "You gain %d health from %s.", { "amount", "spell" }, "p", "me", "me" },
  { "PERIODICAURAHEALSELFOTHER", "%s gains %d health from your %s.", { "target", "amount", "spell" }, "p", "me" },
  { "PERIODICAURAHEALOTHEROTHER", "%s gains %d health from %s's %s.", { "target", "amount", "caster", "spell" }, "p" },
}
local healPatterns

local function buildHealPatterns()
  healPatterns = {}
  for i = 1, table.getn(HEAL_TEMPLATES) do
    local t = HEAL_TEMPLATES[i]
    local fmt = (getglobal and getglobal(t[1])) or t[2]
    local pat, order = fmtPattern(fmt)
    table.insert(healPatterns, { pat = pat, order = order, roles = t[3], flags = t[4], caster = t[5], target = t[6] })
  end
end

local function parseHeal(msg)
  if not healPatterns then buildHealPatterns() end
  for i = 1, table.getn(healPatterns) do
    local h = healPatterns[i]
    local _, _, a1, a2, a3, a4 = string.find(msg, h.pat)
    if a1 then
      local caps, v = { a1, a2, a3, a4 }, {}
      for k = 1, table.getn(h.order) do v[h.roles[h.order[k]]] = caps[k] end
      local me = UnitName("player")
      return (h.caster and me) or v.caster, (h.target and me) or v.target, v.spell, tonumber(v.amount),
        h.flags == "c", h.flags == "p"
    end
  end
end

local HEAL_EVENTS = {
  CHAT_MSG_SPELL_SELF_BUFF = true, CHAT_MSG_SPELL_PARTY_BUFF = true, CHAT_MSG_SPELL_FRIENDLYPLAYER_BUFF = true,
  CHAT_MSG_SPELL_PERIODIC_SELF_BUFFS = true, CHAT_MSG_SPELL_PERIODIC_PARTY_BUFFS = true,
  CHAT_MSG_SPELL_PERIODIC_FRIENDLYPLAYER_BUFFS = true,
}

local function healRows(t)
  -- "name:amount:over:unknown;..." biggest first
  local l = {}
  for n, r in pairs(t) do table.insert(l, { n, r }) end
  table.sort(l, function(a, b) return a[2][1] > b[2][1] end)
  local out = {}
  for i = 1, table.getn(l) do
    local r = l[i][2]
    table.insert(out, l[i][1] .. ":" .. r[1] .. ":" .. r[2] .. ":" .. r[3])
  end
  return table.concat(out, ";")
end

-- ---------- boss health ----------
local function isBoss(u)
  if testMode then return true end
  return UnitClassification(u) == "worldboss" or UnitLevel(u) == -1
end

local function raidSnap()
  -- health and mana in percent, in the order of the ORDER line written at the pull;
  -- "x" offline or out of the group, mana empty for rage and energy users
  local unit = {}
  local units = groupUnits()
  for i = 1, table.getn(units) do
    local name = UnitName(units[i])
    if name then unit[name] = units[i] end
  end
  local hp, mp = {}, {}
  for i = 1, table.getn(fight.order) do
    local u = unit[fight.order[i]]
    if not u or not UnitIsConnected(u) then
      hp[i] = "x"; mp[i] = ""
    else
      local m = UnitHealthMax(u)
      hp[i] = (isDead(u) or not m or m == 0) and "0" or tostring(math.floor(100 * UnitHealth(u) / m + 0.5))
      local cur, mm = mana(u)
      mp[i] = (mm and mm > 0) and tostring(math.floor(100 * cur / mm + 0.5)) or ""
    end
  end
  add("SNAP", table.concat(hp, ","), table.concat(mp, ","))
end

local function sample()
  -- hostile units the group is targeting; bosses always, otherwise the most-targeted one
  local seen, count, boss, bossTgt = {}, {}, {}, {}
  local units = groupUnits()
  for i = 1, table.getn(units) do
    local t = units[i] .. "target"
    -- a dead boss counts only in the fight that is tracking it (to record its 0%); its corpse, targeted
    -- for loot while the group is still in combat, must not open a new pull (1.12 corpses stay attackable)
    local dead = UnitExists(t) and UnitIsDead(t)
    if UnitExists(t) and not UnitPlayerControlled(t)
       and ((not dead and UnitCanAttack("player", t)) or (dead and fight and fight.bosses[UnitName(t) or ""])) then
      local name = UnitName(t)
      if name then
        local max = UnitHealthMax(t)
        local pct = (max and max > 0) and math.floor(100 * UnitHealth(t) / max + 0.5) or -1
        if UnitIsDead(t) then pct = 0 end
        if not seen[name] or pct < seen[name] then seen[name] = pct end
        count[name] = (count[name] or 0) + 1
        if isBoss(t) then
          boss[name] = true
          if not bossTgt[name] then bossTgt[name] = UnitName(t .. "target") or "-" end
        end
      end
    end
  end
  local track = {}
  for name in pairs(boss) do track[name] = true end
  if not next(track) then
    local best, bestN = nil, 0
    for name, n in pairs(count) do if n > bestN then best, bestN = name, n end end
    if best then track[best] = true end
  end
  for name in pairs(track) do
    local pct = seen[name]
    if boss[name] and not fight.bosses[name] then
      fight.bosses[name] = true
      if not fight.boss then
        fight.boss = name
        snapshot("pull " .. name)
        fight.order, fight.pullT, fight.snapIn = {}, now(), 0
        for n in pairs(roster) do table.insert(fight.order, n) end
        table.sort(fight.order)
        add("ORDER", table.concat(fight.order, ","))
        add("PULL", name, pct)
        scanAll("pull")
        mark("PULL " .. name .. " " .. pct .. "%")
      end
    end
    if fight.last[name] ~= pct then
      fight.last[name] = pct
      add(boss[name] and "HP" or "MOB", name, pct)
    end
    if boss[name] and bossTgt[name] and fight.tgt[name] ~= bossTgt[name] then
      fight.tgt[name] = bossTgt[name]
      add("TGT", name, bossTgt[name])
    end
  end
  if fight.order then
    fight.snapIn = fight.snapIn - TICK
    if fight.snapIn <= 0 then
      fight.snapIn = get("snap")
      raidSnap()
    end
  end
end

local function startFight()
  fight = { bosses = {}, last = {}, tgt = {}, snapIn = 0, heal = {}, t0 = now() }
  add("COMBAT")
end

local function endFight()
  if not fight then return end
  if fight.boss then
    local pct = fight.last[fight.boss] or -1
    add("END", fight.boss, pct)
    if next(fight.heal) then add("HEALS", fight.boss, healRows(fight.heal)) end
    session.lastFight = { boss = fight.boss, start = fight.pullT, len = now() - (fight.pullT or now()), pct = pct,
                          heal = fight.heal }
    mark("END " .. fight.boss .. " " .. (pct == 0 and "dead" or (pct .. "%")))
    if get("summary") and RaidtraceHeal_FightSummary then RaidtraceHeal_FightSummary(session.lastFight) end
    if get("autosave") and session.raid then
      -- SavedVariables only reach disk on reload or logout; a crash loses the whole night otherwise
      saveAt = 8
      say("saving in 8 s with a UI reload (autosave: /rtrace to switch it off).")
    end
  else
    add("COMBAT_END")
  end
  fight = nil
end

-- a death closes the fight at 0%: sampling once a second misses the kill, and the next mob
-- with the same name (chain pulls, test mode) would otherwise continue the same fight
local function died(name)
  if not fight or not name then return end
  if fight.boss == name then
    fight.last[name] = 0
    add("HP", name, 0)
    endFight()
  elseif fight.last[name] and fight.last[name] ~= 0 then
    fight.last[name] = 0
    add(fight.bosses[name] and "HP" or "MOB", name, 0)
  end
end

-- ---------- sessions ----------
local function inInstance()
  if testMode then return true, "test" end
  if IsInInstance then
    local inside, kind = IsInInstance()
    if inside and kind ~= "pvp" and kind ~= "arena" then return true, kind end
    return false
  end
  return false
end

local function startSession()
  local _, kind = inInstance()
  local zone = GetRealZoneText() or "?"
  session = { v = VERSION, zone = zone, kind = kind or "?", char = UnitName("player"),
              realm = GetRealmName(), start = date("%Y-%m-%d %H:%M:%S"), t0 = now(),
              raid = numRaid() > 0, client = MODERN and "1.14" or "1.12", ev = {}, heal = {} }
  table.insert(RaidtraceDB.sessions, session)
  while table.getn(RaidtraceDB.sessions) > MAX_SESSIONS do table.remove(RaidtraceDB.sessions, 1) end
  if not LoggingCombat() then LoggingCombat(ON); loggingSetByUs.combat = true end
  if get("chat") and not LoggingChat() then LoggingChat(ON); loggingSetByUs.chat = true end
  snapshot("enter")
  add("ZONE", zone)
  auraState, auraQueue, auraPos, auraCarry = {}, {}, 1, 0
  hpKnown = {}
  local units = groupUnits()
  for i = 1, table.getn(units) do noteHealth(units[i]) end
  say("recording " .. zone .. " (combat log on" .. (get("chat") and ", chat log on" or "") .. ").")
end

local function stopSession(why)
  if not session then return end
  endFight()
  if table.getn(session.ev) <= 2 then
    -- nothing but the zone-in roster: drop it
    for i = table.getn(RaidtraceDB.sessions), 1, -1 do
      if RaidtraceDB.sessions[i] == session then table.remove(RaidtraceDB.sessions, i) end
    end
  else
    add("STOP", why)
    session.stop = date("%Y-%m-%d %H:%M:%S")
  end
  session = nil
  pets = {}
  auraState, auraQueue, auraPos = {}, {}, 1
  if loggingSetByUs.combat then LoggingCombat(OFF); loggingSetByUs.combat = false end
  if loggingSetByUs.chat then LoggingChat(OFF); loggingSetByUs.chat = false end
end

local function checkZone()
  local inside = inInstance()
  local zone = GetRealZoneText()
  if inside and session and session.zone ~= zone then stopSession("zone change") end
  if inside and not session then startSession()
  elseif not inside and session then stopSession("left instance"); say("stopped recording.") end
end

-- ---------- events ----------
local CHAT = {
  CHAT_MSG_LOOT = "LOOT", CHAT_MSG_MONSTER_YELL = "YELL", CHAT_MSG_MONSTER_EMOTE = "EMOTE",
  CHAT_MSG_MONSTER_SAY = "SAY", CHAT_MSG_RAID_WARNING = "WARN", CHAT_MSG_RAID_LEADER = "LEAD",
  CHAT_MSG_SYSTEM = "SYS",
}
local PLAYER_CHAT = { WARN = true, LEAD = true }   -- recorded only with the option "chat"

f:RegisterEvent("VARIABLES_LOADED")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
-- 1.14 refuses to register events it does not know
if MODERN then
  f:RegisterEvent("GROUP_ROSTER_UPDATE")
  f:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
else
  f:RegisterEvent("RAID_ROSTER_UPDATE")
  f:RegisterEvent("PARTY_MEMBERS_CHANGED")
  f:RegisterEvent("CHAT_MSG_COMBAT_HOSTILE_DEATH")
  for e in pairs(HEAL_EVENTS) do f:RegisterEvent(e) end
end
f:RegisterEvent("UNIT_HEALTH")
f:RegisterEvent("UNIT_MAXHEALTH")
f:RegisterEvent("PLAYER_LOGOUT")
f:RegisterEvent("UNIT_PET")
for e in pairs(CHAT) do f:RegisterEvent(e) end

f:SetScript("OnEvent", function(_, event, arg1, arg2)
  if not event then event, arg1, arg2 = getglobal("event"), getglobal("arg1"), getglobal("arg2") end   -- 1.12
  if event == "VARIABLES_LOADED" or (event == "ADDON_LOADED" and arg1 == "Raidtrace") then
    RaidtraceDB = RaidtraceDB or {}
    RaidtraceDB.sessions = RaidtraceDB.sessions or {}
    if not opt().v3 then opt().markers = false; opt().v3 = true end
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    zoneCheck = 2
  elseif event == "RAID_ROSTER_UPDATE" or event == "PARTY_MEMBERS_CHANGED" or event == "GROUP_ROSTER_UPDATE" then
    if session then
      rosterDirty = true
      if numRaid() > 0 then session.raid = true end
    end
  elseif event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
    if session and groupUnit(arg1) then noteHealth(arg1) end
  elseif HEAL_EVENTS[event] then
    if session then
      local caster, target, spell, amount, crit, periodic = parseHeal(arg1 or "")
      if amount then healed(caster, target, spell, amount, crit, periodic) end
    end
  elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
    local _, sub, _, _, srcName, _, _, _, destName, _, _, _, spellName, _, amount, over, _, crit = CombatLogGetCurrentEventInfo()
    if sub == "UNIT_DIED" then
      if fight then died(destName) end
    elseif session and (sub == "SPELL_HEAL" or sub == "SPELL_PERIODIC_HEAL") then
      healed(srcName, destName, spellName, amount, crit, sub == "SPELL_PERIODIC_HEAL", over)
    end
  elseif event == "CHAT_MSG_COMBAT_HOSTILE_DEATH" then
    -- "Giant Buzzard dies." or "You have slain Giant Buzzard!"
    local _, _, name = string.find(arg1 or "", "^(.+) dies%.$")
    if not name then _, _, name = string.find(arg1 or "", "^You have slain (.+)!$") end
    died(name)
  elseif event == "UNIT_PET" then
    if session then petsDirty = true end
  elseif event == "PLAYER_LOGOUT" then
    if session then endFight(); add("LOGOUT") end
  elseif session and event == "CHAT_MSG_MONSTER_EMOTE" and string.find(arg1 or "", "run away in fear") then
    -- fleeing trash, dozens per AoE pull
  elseif session and CHAT[event] and (not PLAYER_CHAT[CHAT[event]] or get("chat")) then
    if event == "CHAT_MSG_SYSTEM" or event == "CHAT_MSG_LOOT" then add(CHAT[event], arg1)
    else add(CHAT[event], arg2 or "?", arg1) end
  end
end)

f:SetScript("OnUpdate", function(_, dt)
  dt = dt or arg1
  if zoneCheck > 0 then
    zoneCheck = zoneCheck - dt
    if zoneCheck <= 0 and RaidtraceDB then checkZone() end
  end
  if saveAt then
    saveAt = saveAt - dt
    if saveAt <= 0 then
      if anyInCombat() then saveAt = 5 else saveAt = nil; ReloadUI() end
    end
  end
  if not session then return end
  auraStep(dt)
  elapsed = elapsed + dt
  if elapsed < TICK then return end
  elapsed = 0
  if rosterDirty then rosterDirty = false; rosterDiff(); petsDirty = true end
  if petsDirty then petsDirty = false; readPets() end
  if anyInCombat() then
    idle = 0
    if not fight then startFight() end
    sample()
  elseif fight then
    idle = idle + TICK
    if idle >= IDLE_END then endFight() end
  end
end)

-- for the windows (Consumables.lua, Healing.lua, Options.lua)
local function status()
  if not RaidtraceDB then return "loading" end
  if session then
    return string.format("Recording %s since %s: %d events%s.", session.zone, string.sub(session.start, 12, 16),
      table.getn(session.ev), fight and (fight.boss and (", fighting " .. fight.boss) or ", in combat") or "")
  end
  return "Not recording (starts by itself in a dungeon or raid). " .. table.getn(RaidtraceDB.sessions) .. " sessions stored."
end

local function setTest(on)
  testMode = on and true or false
  checkZone()
end

RaidtraceAPI = {
  version = VERSION,
  units = function() return groupUnits() end,
  buffs = function(u, st) return readBuffs(u, st) end,
  db = function() return RaidtraceDB end,
  get = get,
  set = function(k, v)
    opt()[k] = v
    if k == "autosave" and not v then saveAt = nil end
  end,
  snapChoices = SNAP_CHOICES,
  status = status,
  -- healing: the running fight, the last boss fight and the whole session (amount, overheal, unknown, heals, sp)
  heal = function()
    return { current = fight and fight.heal, currentLen = fight and (now() - fight.t0), currentBoss = fight and fight.boss,
             last = session and session.lastFight, session = session and session.heal,
             sessionZone = session and session.zone }
  end,
  lastSession = function()
    local l = RaidtraceDB and RaidtraceDB.sessions
    return l and l[table.getn(l)]
  end,
  recording = function() return session ~= nil end,
  testMode = function() return testMode end,
  setTest = setTest,
  save = function() ReloadUI() end,
  say = say,
  -- for tests
  fmtPattern = fmtPattern,
  parseHeal = parseHeal,
}

-- ---------- slash ----------
SLASH_RAIDTRACE1 = "/rtrace"
SLASH_RAIDTRACE2 = "/raidtrace"
SlashCmdList["RAIDTRACE"] = function(msg)
  msg = string.lower(msg or "")
  local _, _, cmd, arg = string.find(msg, "^(%S*)%s*(.-)$")
  if cmd == "" or cmd == "options" or cmd == "o" then
    if RaidtraceOptions_Toggle then RaidtraceOptions_Toggle() end
  elseif cmd == "cons" or cmd == "c" then
    RaidtraceCons_Toggle(arg == "pull" and "pull" or nil)
  elseif cmd == "heal" or cmd == "h" then
    RaidtraceHeal_Toggle(arg ~= "" and arg or nil)
  elseif cmd == "save" then
    ReloadUI()
  elseif cmd == "test" then
    setTest(not testMode)
    say(testMode and "test mode on: recording here, every hostile mob you fight counts as a boss. /rtrace test again to stop."
      or "test mode off.")
  elseif (cmd == "chat" or cmd == "markers" or cmd == "autosave" or cmd == "heals") and (arg == "on" or arg == "off") then
    RaidtraceAPI.set(cmd, arg == "on")
    say(cmd .. " " .. arg .. ".")
  elseif cmd == "status" then
    say(status())
  else
    say(status())
    say("/rtrace - options window (everything is there)")
    say("/rtrace heal - healing and overheal window (last fight, this fight, the whole session)")
    say("/rtrace cons - consumables window, with an export for Discord")
    say("/rtrace save - write the data to disk now (reloads the UI)")
    say("/rtrace test - record anywhere, every mob counts as a boss (for testing)")
  end
end
