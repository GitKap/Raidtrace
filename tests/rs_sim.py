"""Runs Raidtrace (all its files) against a stubbed WoW API (lupa), as the 1.12 client (Lua 5.0 style
globals, run on Lua 5.5 with shims) and as the 1.14 client (real Lua 5.1, the newer group API,
handler arguments, boolean logging switches), and checks the recorded session.

usage: python tests/rs_sim.py [--print] [--only 1.12|1.14]   (needs: pip install lupa)
"""
import os
import re
import sys

from lupa import lua51, lua55

D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Raidtrace")
ADDON = os.path.join(D, "Raidtrace.lua")
CONS = os.path.join(D, "Consumables.lua")
HEAL = os.path.join(D, "Healing.lua")
OPTS = os.path.join(D, "Options.lua")

STUB = r'''
local _G = _G
if MODERN_SIM then
  math.mod, getglobal = nil, nil
  function GetBuildInfo() return "1.14.2", "42597", "Mar 2022", 11402 end
else
  table.getn = function(t) return #t end
  math.mod = math.fmod
  getglobal = function(n) return _G[n] end
  function GetBuildInfo() return "1.12.1", "5875", "Sep 19 2006" end
end
NOW, CLOCK = 1792000000, 0
time = function() return NOW + math.floor(CLOCK) end
GetTime = function() return CLOCK end
date = function(f) return os.date(f, NOW) end
CHAT = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(self, m) table.insert(CHAT, m) end }
FRAMES = {}
REGISTERED = {}
-- any UI object: unknown methods do nothing; Create* return another one; a few getters answer
function stubobj(o)
  o = o or {}
  setmetatable(o, { __index = function(t, k)
    if k == "GetStringWidth" or k == "GetEffectiveScale" then return function() return 1 end end
    if k == "GetCenter" or k == "GetCursorPosition" then return function() return 0, 0 end end
    if k == "IsShown" then return function() return rawget(t, "shown") end end
    if k == "Show" then return function() rawset(t, "shown", true) end end
    if k == "Hide" then return function() rawset(t, "shown", false) end end
    if k == "GetChecked" then return function() return rawget(t, "checked") end end
    if k == "SetChecked" then return function(_, v) rawset(t, "checked", v) end end
    if k == "SetText" then return function(_, v) rawset(t, "text", v) end end
    if k == "GetText" then return function() return rawget(t, "text") end end
    if string.sub(k, 1, 6) == "Create" then return function() return stubobj() end end
    return function() end
  end })
  return o
end
UIParent, Minimap, GameTooltip, ChatFontNormal = stubobj(), stubobj(), stubobj(), {}
UISpecialFrames = {}
function GetCursorPosition() return 0, 0 end
function CreateFrame(kind, name)
  local f = stubobj({ scripts = {}, events = {} })
  if name then _G[name] = f end
  f.RegisterEvent = function(self, e)
    if MODERN_SIM and (e == "RAID_ROSTER_UPDATE" or e == "PARTY_MEMBERS_CHANGED") then
      error("Attempt to register unknown event \"" .. e .. "\"")
    end
    if not MODERN_SIM and e == "GROUP_ROSTER_UPDATE" then error("unknown event " .. e) end
    self.events[e] = true
  end
  f.SetScript = function(self, s, fn) self.scripts[s] = fn end
  if kind == "GameTooltip" then
    local line = { GetText = function() return TIPTEXT end }
    _G[name .. "TextLeft1"] = line
    f.SetOwner = function() end
    f.ClearLines = function() TIPTEXT = nil end
    f.SetUnitBuff = function(self, u, i)
      TIPCALLS = TIPCALLS + 1
      local b = U(u).buffs[i]
      TIPTEXT = b and b.name
    end
    return f
  end
  table.insert(FRAMES, f)
  return f
end
WorldFrame = {}
TIPCALLS = 0
function UnitIsVisible(u) local d = U(u); return d ~= nil and not d.away end
function UnitBuff(u, i)
  local d = U(u)
  local b = d and d.buffs and d.buffs[i]
  if not b then return nil end
  if MODERN_SIM then return b.name, b.tex, 1, nil, 0, 0, nil, false, false, b.id end
  return b.tex, 1
end
FLASK = { name = "Flask of the Titans", id = 17626, tex = "INV_Potion_62" }
MONGOOSE = { name = "Elixir of the Mongoose", id = 17538, tex = "INV_Potion_32" }
FORT = { name = "Power Word: Fortitude", id = 10938, tex = "Spell_Holy_WordFortitude" }
FEIGN = { name = "Feign Death", id = 5384, tex = "Interface\\Icons\\Ability_Rogue_FeignDeath" }
SlashCmdList = {}

-- group: player (priest), a druid in cat form, a hunter with a pet; UNITS[u] = data
UNITS = {
  player = { name = "Bexley", class = "Priest", hp = 4000, hpmax = 4000, mana = 80, ptype = 0, mmax = 100, buffs = {} },
  raid1 = { alias = "player" },
  raid2 = { name = "Corvin", class = "Druid", hp = 4000, hpmax = 4000, mana = 60, ptype = 3, mmax = 100, group = 1, buffs = {} },
  raid3 = { name = "Aldren", class = "Hunter", hp = 4000, hpmax = 4000, mana = 90, ptype = 0, mmax = 100, group = 2, buffs = {} },
  raidpet3 = { name = "Koda", hp = 100 },
  boss = { name = "Lucifron", hp = 100, hostile = true, classif = "worldboss", level = -1 },
  boss2 = { name = "Lucifron", hp = 100, hostile = true, classif = "worldboss", level = -1 },
  boss3 = { name = "Lucifron", hp = 100, hostile = true, classif = "worldboss", level = -1 },
}
TARGETS = {}   -- unit -> unit id of its target
function U(u)
  local base, rest = string.match(u, "^(.-)(target.*)$")
  if base then
    local t = TARGETS[base]
    if not t then return nil end
    return U(t .. string.sub(rest, 7))
  end
  local d = UNITS[u]
  if d and d.alias then return UNITS[d.alias] end
  return d
end
INRAID = false
function IsInRaid() return INRAID end
function GetNumGroupMembers() return INRAID and 3 or 0 end
function GetNumSubgroupMembers() return 0 end
if not MODERN_SIM then
  function GetNumRaidMembers() return INRAID and 3 or 0 end
  function GetNumPartyMembers() return 0 end
end
function GetRaidRosterInfo(i)
  local d = U("raid" .. i)
  return d.name, 0, d.group or 1, 60, d.class, string.upper(d.class), "Molten Core", true, d.hp == 0
end
function UnitName(u) local d = U(u); return d and d.name end
function UnitExists(u) return U(u) ~= nil end
function UnitClass(u) local d = U(u); if d and d.class then return d.class, string.upper(d.class) end end
function UnitIsConnected(u) return U(u) ~= nil end
function UnitIsDeadOrGhost(u) local d = U(u); return d and d.hp == 0 end
function UnitIsDead(u) local d = U(u); return d and d.hp == 0 end
function UnitHealth(u) return U(u).hp end
function UnitHealthMax(u) return U(u).hpmax or 100 end
function UnitAffectingCombat(u) return COMBAT end
function UnitPlayerControlled(u) return not U(u).hostile end
function UnitCanAttack(a, u) local d = U(u); return d.hostile end   -- 1.12: a corpse stays attackable
function UnitClassification(u) return U(u).classif or "normal" end
function UnitLevel(u) return U(u).level or 60 end
function UnitPowerType(u) return U(u).ptype or 0 end
if MODERN_SIM then
  function UnitPower(u, t) return U(u).mana or 0 end
  function UnitPowerMax(u, t) return U(u).mmax or 0 end
else
  -- 1.12 reports the current power type only: energy for a druid in cat form
  function UnitMana(u) local d = U(u); if d.ptype == 3 then return 100 end return d.mana or 0 end
  function UnitManaMax(u) local d = U(u); if d.ptype == 3 then return 100 end return d.mmax or 0 end
end
INSIDE = false
function IsInInstance() return INSIDE, INSIDE and "raid" or "none" end
function GetRealZoneText() return INSIDE and "Molten Core" or "Blackrock Mountain" end
function GetRealmName() return "Testrealm" end
LOG = { combat = false, chat = false }
LOGCALLS = {}
local function logger(which)
  return function(v)
    if v ~= nil then
      table.insert(LOGCALLS, which .. "=" .. tostring(v))
      LOG[which] = (v and v ~= 0) and true or false
      if MODERN_SIM then LOG[which] = v and true or false end   -- 5.1: 0 is true
    end
    return LOG[which]
  end
end
LoggingCombat, LoggingChat = logger("combat"), logger("chat")
function SendChatMessage() end
CLEU = {}
function CombatLogGetCurrentEventInfo() return unpack(CLEU) end
function death(name)
  if MODERN_SIM then
    CLEU = { 0, "UNIT_DIED", false, "", nil, 0, 0, "Creature-0", name }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
  else
    fire("CHAT_MSG_COMBAT_HOSTILE_DEATH", name .. " dies.")
  end
end
function ReloadUI() RELOADED = true end
-- heals in a boss fight: the same four heals on both clients (1.12 as chat messages, 1.14 as combat log events
-- with the log's own overheal, deliberately 100 below the estimate on the Flash Heal)
function HEALS()
  UNITS.raid2.hp = 3000; fire("UNIT_HEALTH", "raid2")
  UNITS.player.hp = 3500; fire("UNIT_HEALTH", "player")
  if MODERN_SIM then
    CLEU = { 0, "SPELL_HEAL", false, "P-1", "Bexley", 0, 0, "P-2", "Corvin", 0, 0, 2061, "Flash Heal", 2, 1500, 400, 0, false }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
    CLEU = { 0, "SPELL_PERIODIC_HEAL", false, "P-1", "Bexley", 0, 0, "P-2", "Corvin", 0, 0, 139, "Renew", 2, 200, 200, 0, false }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
    CLEU = { 0, "SPELL_HEAL", false, "P-1", "Bexley", 0, 0, "P-1", "Bexley", 0, 0, 2060, "Greater Heal", 2, 2000, 1500, 0, true }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
    CLEU = { 0, "SPELL_PERIODIC_HEAL", false, "P-1", "Bexley", 0, 0, "Pet-9", "Koda", 0, 0, 139, "Renew", 2, 100, 0, 0, false }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
  else
    fire("CHAT_MSG_SPELL_SELF_BUFF", "Your Flash Heal heals Corvin for 1500.")
    fire("CHAT_MSG_SPELL_PERIODIC_FRIENDLYPLAYER_BUFFS", "Corvin gains 200 health from your Renew.")
    fire("CHAT_MSG_SPELL_SELF_BUFF", "Your Greater Heal critically heals you for 2000.")
    fire("CHAT_MSG_SPELL_PERIODIC_FRIENDLYPLAYER_BUFFS", "Koda gains 100 health from your Renew.")
    fire("CHAT_MSG_SPELL_FRIENDLYPLAYER_BUFF", "Stranger's Heal heals Corvin for 300.")   -- not in the group: skipped
  end
  UNITS.raid2.hp = 4000; UNITS.player.hp = 4000
end

function fire(ev, a1, a2)
  for _, f in ipairs(FRAMES) do
    if f.events[ev] and f.scripts.OnEvent then
      if MODERN_SIM then f.scripts.OnEvent(f, ev, a1, a2)
      else event, arg1, arg2 = ev, a1, a2; f.scripts.OnEvent() end
    end
  end
end
function tick(sec)
  for _ = 1, math.floor(sec / 0.5) do
    CLOCK = CLOCK + 0.5
    for _, f in ipairs(FRAMES) do
      if f.scripts.OnUpdate then
        if MODERN_SIM then f.scripts.OnUpdate(f, 0.5) else arg1 = 0.5; f.scripts.OnUpdate() end
      end
    end
  end
end
'''

SCENARIO = r'''
UNITS.raid2.buffs = { FLASK, FORT }   -- flask drunk before anyone zoned in
UNITS.player.buffs = { FORT }
fire("ADDON_LOADED", "Raidtrace")
fire("VARIABLES_LOADED")
fire("PLAYER_ENTERING_WORLD")
tick(3)
INSIDE = true
INRAID = true
fire("ZONE_CHANGED_NEW_AREA")
fire(MODERN_SIM and "GROUP_ROSTER_UPDATE" or "RAID_ROSTER_UPDATE")
tick(4)
TIPS_AFTER_FIRST = TIPCALLS
tick(6)
TIPS_STEADY = TIPCALLS
UNITS.raid3.buffs = { MONGOOSE }        -- pre-pop
tick(4)
UNITS.raid3.away = true                 -- runs out of sight
tick(4)
UNITS.raid3.away = nil
tick(4)
fire("CHAT_MSG_RAID_LEADER", "pull in 5", "Bexley")
-- pull: everyone targets the boss, the boss targets the druid
for _, u in ipairs({ "raid1", "raid2", "raid3" }) do TARGETS[u] = "boss" end
TARGETS.boss = "raid2"
COMBAT = true
tick(1)
UNITS.boss.hp = 60
UNITS.player.mana = 40
HEALS()
tick(2)
TARGETS.boss = "raid1"
UNITS.boss.hp = 0
tick(2)
COMBAT = false
tick(4)
-- same name again: it dies between two samples, the next one is pulled straight away
for _, u in ipairs({ "raid1", "raid2", "raid3" }) do TARGETS[u] = "boss2" end
COMBAT = true
tick(1)
UNITS.boss2.hp = 50
tick(1)
death("Lucifron")
for _, u in ipairs({ "raid1", "raid2", "raid3" }) do TARGETS[u] = "boss3" end
tick(1)
COMBAT = false
tick(4)
fire("CHAT_MSG_LOOT", "Aldren receives loot: |cffa335ee|Hitem:16800:0:0:0|h[Arcanist Boots]|h|r.")
fire("CHAT_MSG_MONSTER_YELL", "Impudent whelps!", "Ragnaros")
fire("CHAT_MSG_MONSTER_EMOTE", "Molten Giant attempts to run away in fear!", "Molten Giant")
-- the last one dies; its corpse, targeted for loot while trash still fights, is no new pull
for _, u in ipairs({ "raid1", "raid2", "raid3" }) do TARGETS[u] = "boss3" end
COMBAT = true
tick(1)
UNITS.boss3.hp = 0
death("Lucifron")
tick(3)
COMBAT = false
tick(4)
-- the hunter feigns death: reads as dead, but is not
UNITS.raid3.hp = 0
UNITS.raid3.buffs = { MONGOOSE, FEIGN }
tick(4)
UNITS.raid3.hp = 4000
UNITS.raid3.buffs = { MONGOOSE }
tick(4)
UNITS.raid2.hp = 0                      -- dies: buffs gone
tick(4)
INSIDE = false
fire("ZONE_CHANGED_NEW_AREA")
tick(3)
'''


def lua50_lint(src):
    code = re.sub(r"--\[\[.*?\]\]", "", src, flags=re.S)
    code = re.sub(r"\[\[.*?\]\]", '""', code, flags=re.S)
    code = re.sub(r'"(\\.|[^"\\])*"' + r"|'(\\.|[^'\\])*'", '""', code)
    code = re.sub(r"--[^\n]*", "", code)
    bad = []
    for n, line in enumerate(code.split("\n"), 1):
        for tok in ("#", "%", "...", "select(", "gmatch", "_G"):
            if tok in line:
                bad.append(f"line {n}: {tok}")
    return bad


def run(flavour):
    print(f"--- {flavour} client")
    modern = flavour == "1.14"
    rt = (lua51 if modern else lua55).LuaRuntime(unpack_returned_tuples=True)
    rt.globals().MODERN_SIM = modern
    rt.execute(STUB)
    rt.execute(open(ADDON).read())
    rt.execute(open(CONS).read())
    rt.execute(open(HEAL).read())
    rt.execute(open(OPTS).read())
    rt.execute(SCENARIO)
    g = rt.globals()
    sessions = g.RaidtraceDB.sessions
    ok = True

    def check(cond, what):
        nonlocal ok
        print(("ok   " if cond else "FAIL ") + what)
        ok = ok and cond

    if not modern:
        bad = lua50_lint(open(ADDON).read())
        check(not bad, "addon source stays Lua 5.0, no _G %s" % bad[:5])
        for path in (CONS, HEAL, OPTS):
            bad = [b for b in lua50_lint(open(path).read()) if not b.endswith("gmatch")]
            check(not bad, "%s stays Lua 5.0 %s" % (os.path.basename(path), bad[:5]))
    check(len(sessions) == 1, "one session recorded")
    s = sessions[1]
    ev = [s.ev[i] for i in range(1, len(s.ev) + 1)]
    kinds = [e.split("|")[1] for e in ev]
    if "--print" in sys.argv:
        print("\n".join(ev))
    check(s.zone == "Molten Core" and s.raid and s.client == flavour, "session zone, raid flag, client")
    roster = [e for e in ev if "|ROSTER|enter|" in e]
    check(roster and "Corvin:Druid,1,1,0" in roster[0] and "Aldren:Hunter,2,1,0" in roster[0], "roster with groups")
    check(any(e.endswith("|PET|Aldren|Koda") for e in ev), "hunter pet owner")
    check(any("|ORDER|Aldren,Bexley,Corvin" in e for e in ev), "pull order")
    check(any("|PULL|Lucifron|100" in e for e in ev), "boss pull at 100%")
    check(any("|HP|Lucifron|60" in e for e in ev), "boss health sample")
    check(any("|END|Lucifron|0" in e for e in ev), "boss kill ends at 0%")
    ends = [e.split("|")[3] for e in ev if "|END|" in e]
    check(ends == ["0", "0", "100", "0"], "death between samples ends at 0%%, next same-name mob is a new fight %s" % ends)
    check(not any("|PULL|Lucifron|0" in e for e in ev), "a boss corpse targeted in combat is no new pull")
    check(not any("|AURAS|Aldren||dead" in e for e in ev) and not any("Aldren:Hunter,2,1,1" in e for e in ev),
          "feign death is not death")
    check(any(e.endswith("|TGT|Lucifron|Corvin") for e in ev) and any(e.endswith("|TGT|Lucifron|Bexley") for e in ev),
          "boss target changes")
    snaps = [e for e in ev if "|SNAP|" in e]
    druid_mana = snaps[0].split("|")[3].split(",")[2] if snaps else None
    check(bool(snaps), "raid health/mana snapshots")
    if modern:
        check(druid_mana == "60", "1.14 reads druid mana in cat form (%s)" % druid_mana)
    else:
        check(druid_mana == "", "1.12 has no mana for a druid in cat form (%s)" % druid_mana)
    check(any("|LOOT|Aldren receives loot" in e for e in ev), "loot")
    check(any(e.endswith("|YELL|Ragnaros|Impudent whelps!") for e in ev), "boss yell with speaker")
    check("EMOTE" not in kinds, "fleeing trash emote skipped")
    check(kinds[-1] == "STOP", "session stops on leaving")
    flask = "Flask of the Titans@17626" if modern else "Flask of the Titans"
    fort = "Power Word: Fortitude@10938" if modern else "Power Word: Fortitude"
    mongoose = "Elixir of the Mongoose@17538" if modern else "Elixir of the Mongoose"
    check(any(e.endswith("|AURAS|Corvin|%s;%s|first" % (flask, fort)) for e in ev), "pre-zone flask in first full list")
    check(any(e.endswith("|AURA|Aldren|+|" + mongoose) for e in ev), "pre-pop gained")
    seen = [i for i, e in enumerate(ev) if "|SEEN|Aldren|0" in e]
    back = [i for i, e in enumerate(ev) if e.endswith("|AURAS|Aldren|%s|back" % mongoose)]
    check(seen and back and back[0] > seen[0], "out of sight, then full list on return")
    check(not any("|AURA|Aldren|-|" + mongoose in e for e in ev), "out of sight is not a fade")
    pulls = [e for e in ev if e.endswith("|pull") and "|AURAS|" in e]
    check(len(pulls) >= 3 and any("|AURAS|Aldren|%s|pull" % mongoose in e for e in pulls), "full list for everyone at the pull")
    check(any(e.endswith("|AURAS|Corvin||dead") for e in ev), "death clears buffs")
    if not modern:
        check(g.TIPCALLS > 0 and g.TIPS_STEADY == g.TIPS_AFTER_FIRST, "1.12 tooltip reads only on texture change (%d, %d)" % (g.TIPS_AFTER_FIRST, g.TIPS_STEADY))
    check("LEAD" not in kinds, "raid leader chat not recorded by default")
    calls = [g.LOGCALLS[i] for i in range(1, len(g.LOGCALLS) + 1)]
    want = ["combat=true", "combat=false"] if modern else ["combat=1", "combat=0"]
    # healing and overheal
    H = [e for e in ev if "|H|" in e]
    if modern:
        check(any(e.endswith("|H|Bexley|Corvin|Flash Heal|1500|400|500|") for e in H), "1.14: log overheal kept, estimate next to it %s" % H[:1])
    else:
        check(any(e.endswith("|H|Bexley|Corvin|Flash Heal|1500|500||") for e in H), "1.12: overheal from the target's health %s" % H[:1])
        check(any(e.endswith("|H|Bexley|Bexley|Greater Heal|2000|1500||c") for e in H), "1.12: crit on yourself")
        check(not any("|Stranger|" in e for e in H), "heals from outside the group skipped")
    check(any(e.endswith("|H|Bexley|Corvin|Renew|200|200|" + ("200" if modern else "") + "|p") for e in H),
          "a second heal sees the first one's health (tick fully over)")
    check(any(e.endswith("|H|Bexley|Koda|Renew|100|" + ("0|" if modern else "|") + "|p") for e in H), "heal on a pet: overheal unknown on 1.12")
    hs = s.heal.Bexley
    want_over = 2100 if modern else 2200
    check(hs[1] == 3800 and hs[2] == want_over and hs[3] == (0 if modern else 100) and hs[4] == 4,
          "session totals amount/over/unknown/n %s" % [hs[1], hs[2], hs[3], hs[4]])
    check(any("|HEALS|Lucifron|Bexley:3800:%d:" % want_over in e for e in ev), "per-fight HEALS line")
    chat = [g.CHAT[i] for i in range(1, len(g.CHAT) + 1)]
    check(any("Lucifron (" in c and "overheal" in c for c in chat), "chat summary after the boss fight")
    if not modern:
        A = g.RaidtraceAPI
        r = A.parseHeal("Ilsa's Flash of Light critically heals Moren's Pet for 12.")
        check(r and r[0] == "Ilsa" and r[1] == "Moren's Pet" and r[2] == "Flash of Light" and r[3] == 12 and r[4],
              "parser: crit, a name with 's %s" % (list(r) if r else r,))
        r = A.parseHeal("You gain 30 health from Ilsa's Renew.")
        check(r and r[0] == "Ilsa" and r[1] == "Bexley" and r[2] == "Renew" and r[5], "parser: periodic on you from another")
        pat = A.fmtPattern("%2$s erhält %1$d Gesundheit.")
        check(pat[0] == "^(.-) erhält (%d+) Gesundheit%.$" and list(pat[1].values()) == [2, 1], "positional templates %s" % (pat[0],))
    # the windows build and show (the look is checked in game)
    g.RaidtraceOptions_Toggle()
    g.RaidtraceHeal_Toggle("session")
    g.tick(2)
    Hh = g.RaidtraceHeal
    rows = Hh.rowsOf(s.heal)
    check(rows[1].name == "Bexley" and rows[1].eff == 3800 - want_over, "healing rows")
    txt = Hh.exportText("session")
    check(txt.startswith("```") and "Bexley" in txt and "overheal" in txt, "healing export " + repr(txt[:120]))
    check(calls == want and not g.LOG.combat and not g.LOG.chat, "combat log on and back off, chat log untouched %s" % calls)
    # consumables window: catalog, last pull, now, export (the UI itself is checked in game)
    C = g.RaidtraceCons
    l1, l2, l3 = C.lookup("Flask of the Titans"), C.lookup("Mana Regeneration@18194"), C.lookup("Health II")
    check(l1[3] == "Flask" and l2[4] == "Nightfin" and l3[4] == "Fortitude", "catalog: by name, by id, aura name differs from item")
    lp = C.rowsLastPull()
    rows = {lp.rows[i].name: lp.rows[i] for i in range(1, len(lp.rows) + 1)}
    check(lp.boss == "Lucifron" and rows["Corvin"].has.Flask[1] == "Titans" and rows["Aldren"].has.Elixir[1] == "Mongoose"
          and rows["Corvin"]["class"] == "DRUID", "last pull: flask, elixir, class from the roster")
    now = C.rowsNow()
    nrows = {now[i].name: now[i] for i in range(1, len(now) + 1)}
    check(nrows["Corvin"].state == "dead" and nrows["Aldren"].has.Elixir[1] == "Mongoose" and nrows["Bexley"].has.Flask is None,
          "now: dead, elixir, no flask")
    text = C.exportText("now", now, "now")
    check("No flask: Aldren, Bexley" in text and "Titans | " not in text and "- | Mongoose | " in text and text.startswith("```"), "export text " + repr(text[-160:]))
    return ok


def main():
    only = sys.argv[sys.argv.index("--only") + 1] if "--only" in sys.argv else None
    sys.exit(0 if all([run(f) for f in ("1.12", "1.14") if only in (None, f)]) else 1)


main()
