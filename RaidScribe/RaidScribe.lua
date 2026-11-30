-- RaidScribe: records what the 1.12 combat log can't show, for after-raid reports.
-- In any dungeon or raid (not battlegrounds) it turns the combat and chat logs on and writes a
-- session to RaidScribeDB: raid roster with groups, pet owners, boss health and the boss's
-- target (from the group's targets), raid health and mana every 2 s during boss fights, loot,
-- boss yells and emotes, raid warnings and system messages.
-- SavedVariables reach disk only on /reload, logout or exit. The chat log is buffered too, so
-- the optional self-whisper markers (/rs markers on) do not survive a crash either.
-- One file for two clients. 1.12 runs Lua 5.0 (no # operator, event args in globals); 1.14
-- Classic Era (on vanilla servers through a proxy) runs Lua 5.1 with the newer group API, handler
-- arguments and boolean logging switches. The code sticks to Lua 5.0.
-- It never changes your target, so target-swap range checks (pfUI) are unaffected.

local VERSION = 4
local MAX_SESSIONS = 30
local TICK = 1.0          -- seconds between health samples while the group fights
local SNAP_EVERY = 2      -- ticks between raid health/mana snapshots in boss fights
local IDLE_END = 3        -- seconds with nobody in combat that end a fight
local MARK = "[RS]"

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

local f = CreateFrame("Frame", "RaidScribeFrame")
local session, fight
local loggingSetByUs = { combat = false, chat = false }
local roster = {}         -- name -> "class,group,online,dead"
local pets = {}           -- owner -> pet name
local petsDirty = false
local rosterDirty = false
local elapsed, idle = 0, 0
local saveAt               -- seconds until an automatic /reload after a boss fight (/rs autosave on)
local testMode = false    -- /rs test: record outside instances and treat every hostile target as a boss
local zoneCheck = 0       -- seconds until the next zone check; the zone name lags the loading screen

-- clock: time() has 1 s resolution, GetTime() has ms; combine them
local baseTime, baseGT = time(), GetTime()
local function now()
  local t = time()
  if t - baseTime > 600 then baseTime, baseGT = t, GetTime() end
  return baseTime + (GetTime() - baseGT)
end

local function say(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffd8b24eRaidScribe:|r " .. msg)
end

local function opt()
  RaidScribeDB.opt = RaidScribeDB.opt or {}
  return RaidScribeDB.opt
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
  if not opt().markers or not session or not session.raid then return end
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
        r[name] = string.format("%s,%d,%d,%d", class or "?", subgroup or 0, online and 1 or 0, isDead and 1 or 0)
      end
    end
  else
    local units = groupUnits()
    for i = 1, table.getn(units) do
      local u = units[i]
      local name = UnitName(u)
      if name then
        r[name] = string.format("%s,1,%d,%d", UnitClass(u) or "?", UnitIsConnected(u) and 1 or 0, UnitIsDeadOrGhost(u) and 1 or 0)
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
      hp[i] = (UnitIsDeadOrGhost(u) or not m or m == 0) and "0" or tostring(math.floor(100 * UnitHealth(u) / m + 0.5))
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
    -- a dead mob is no longer attackable, so let a boss we are already tracking through to record its 0%
    if UnitExists(t) and not UnitPlayerControlled(t)
       and (UnitCanAttack("player", t) or (fight and UnitIsDead(t) and fight.bosses[UnitName(t) or ""])) then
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
        fight.order = {}
        for n in pairs(roster) do table.insert(fight.order, n) end
        table.sort(fight.order)
        add("ORDER", table.concat(fight.order, ","))
        add("PULL", name, pct)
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
    fight.ticks = fight.ticks + 1
    if fmod(fight.ticks, SNAP_EVERY) == 1 then raidSnap() end
  end
end

local function startFight()
  fight = { bosses = {}, last = {}, tgt = {}, ticks = 0 }
  add("COMBAT")
end

local function endFight()
  if not fight then return end
  if fight.boss then
    local pct = fight.last[fight.boss] or -1
    add("END", fight.boss, pct)
    mark("END " .. fight.boss .. " " .. (pct == 0 and "dead" or (pct .. "%")))
    if opt().autosave and session.raid then
      -- SavedVariables only reach disk on reload or logout; a crash loses the whole night otherwise
      saveAt = 8
      say("saving in 8 s with a UI reload (/rs autosave off to stop).")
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
              raid = numRaid() > 0, client = MODERN and "1.14" or "1.12", ev = {} }
  table.insert(RaidScribeDB.sessions, session)
  while table.getn(RaidScribeDB.sessions) > MAX_SESSIONS do table.remove(RaidScribeDB.sessions, 1) end
  if not LoggingCombat() then LoggingCombat(ON); loggingSetByUs.combat = true end
  if not LoggingChat() then LoggingChat(ON); loggingSetByUs.chat = true end
  snapshot("enter")
  add("ZONE", zone)
  say("recording " .. zone .. " (combat log and chat log on).")
end

local function stopSession(why)
  if not session then return end
  endFight()
  if table.getn(session.ev) <= 2 then
    -- nothing but the zone-in roster: drop it
    for i = table.getn(RaidScribeDB.sessions), 1, -1 do
      if RaidScribeDB.sessions[i] == session then table.remove(RaidScribeDB.sessions, i) end
    end
  else
    add("STOP", why)
    session.stop = date("%Y-%m-%d %H:%M:%S")
  end
  session = nil
  pets = {}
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
end
f:RegisterEvent("PLAYER_LOGOUT")
f:RegisterEvent("UNIT_PET")
for e in pairs(CHAT) do f:RegisterEvent(e) end

f:SetScript("OnEvent", function(_, event, arg1, arg2)
  if not event then event, arg1, arg2 = getglobal("event"), getglobal("arg1"), getglobal("arg2") end   -- 1.12
  if event == "VARIABLES_LOADED" or (event == "ADDON_LOADED" and arg1 == "RaidScribe") then
    RaidScribeDB = RaidScribeDB or {}
    RaidScribeDB.sessions = RaidScribeDB.sessions or {}
    if not opt().v3 then opt().markers = false; opt().v3 = true end
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    zoneCheck = 2
  elseif event == "RAID_ROSTER_UPDATE" or event == "PARTY_MEMBERS_CHANGED" or event == "GROUP_ROSTER_UPDATE" then
    if session then
      rosterDirty = true
      if numRaid() > 0 then session.raid = true end
    end
  elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
    if fight then
      local _, sub, _, _, _, _, _, _, destName = CombatLogGetCurrentEventInfo()
      if sub == "UNIT_DIED" then died(destName) end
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
  elseif session and CHAT[event] then
    if event == "CHAT_MSG_SYSTEM" or event == "CHAT_MSG_LOOT" then add(CHAT[event], arg1)
    else add(CHAT[event], arg2 or "?", arg1) end
  end
end)

f:SetScript("OnUpdate", function(_, dt)
  dt = dt or arg1
  if zoneCheck > 0 then
    zoneCheck = zoneCheck - dt
    if zoneCheck <= 0 and RaidScribeDB then checkZone() end
  end
  if saveAt then
    saveAt = saveAt - dt
    if saveAt <= 0 then
      if anyInCombat() then saveAt = 5 else saveAt = nil; ReloadUI() end
    end
  end
  if not session then return end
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

-- ---------- slash ----------
SLASH_RAIDSCRIBE1 = "/rs"
SLASH_RAIDSCRIBE2 = "/raidscribe"
SlashCmdList["RAIDSCRIBE"] = function(msg)
  msg = string.lower(msg or "")
  if msg == "markers on" or msg == "markers off" then
    opt().markers = (msg == "markers on")
    say("chat log markers " .. (opt().markers and "on" or "off") .. " (raids only).")
  elseif msg == "save" then
    ReloadUI()
  elseif msg == "test" then
    testMode = not testMode
    if testMode then
      checkZone()
      say("test mode on: recording here, every hostile mob you fight counts as a boss. /rs test again to stop.")
    else
      checkZone()
      say("test mode off.")
    end
  elseif msg == "autosave on" or msg == "autosave off" then
    opt().autosave = (msg == "autosave on")
    if not opt().autosave then saveAt = nil end
    say("autosave " .. (opt().autosave and "on: the UI reloads 8 s after each boss fight in a raid, once nobody is in combat" or "off") .. ".")
  else
    local n = table.getn(RaidScribeDB.sessions)
    if session then
      say(string.format("recording %s since %s, %d events%s. Combat log %s, chat log %s.", session.zone, session.start,
        table.getn(session.ev), fight and (fight.boss and (", fighting " .. fight.boss) or ", in combat") or "",
        LoggingCombat() and "on" or "off", LoggingChat() and "on" or "off"))
    else
      say("not in an instance; " .. n .. " sessions stored.")
    end
    say("/rs markers on|off - whisper pull/end markers to yourself in raids (now " .. (opt().markers and "on" or "off") .. ")")
    say("/rs save - write the data to disk now (reloads the UI)")
    say("/rs test - record anywhere, every mob counts as a boss (for testing)")
    say("/rs autosave on|off - reload the UI after each raid boss fight so a crash loses less (now " .. (opt().autosave and "on" or "off") .. ")")
  end
end
