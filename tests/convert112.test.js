// node tests/convert112.test.js : 1.12 text log -> modern format, on synthetic lines with made-up names
"use strict";
const C = require("../LogForge/convert112.js");
const LF = require("../LogForge/logforge.js");

let ok = true;
const check = (cond, what) => { console.log((cond ? "ok   " : "FAIL ") + what); ok = ok && cond; };

const L = (t, body) => `11/29 21:${t}  ${body}`;
const log = [
  L("00:00.000", "Brannoc gains Flask of Supreme Power."),
  L("00:01.000", "You gain Elixir of the Mongoose."),
  L("10:00.000", "You hit Lucifron for 100."),
  L("10:00.500", "Brannoc's Fireball crits Lucifron for 1500 Fire damage. (300 resisted)"),
  L("10:01.000", "Lucifron's Shadow Shock hits you for 800 Shadow damage."),
  L("10:01.500", "Lucifron is afflicted by Sunder Armor (2)."),
  L("10:02.000", "Fang's Bite hits Lucifron for 50."),
  L("10:02.500", "Alzzin's Minion hits Brannoc for 11. (glancing)"),
  L("10:03.000", "You gain 300 health from Brannoc's Renew."),
  L("10:03.500", "You attack. Lucifron parries."),
  L("10:04.000", "Corvin's Auto Shot hits Lucifron for 400."),
  L("10:04.500", "Brannoc gains 45 Mana from Brannoc's Mana Spring."),
  L("10:05.000", "Elixir of the Mongoose fades from you."),
  L("10:05.500", "Something entirely new happens here."),
  L("10:05.700", "Lucifron attacks. You absorb all the damage."),
  L("10:05.800", "Lucifron's Shadow Shock was resisted by Brannoc."),
  L("10:05.900", "Corvin is killed by Demonic Sacrifice."),
  L("10:05.950", "Fang gains 35 Happiness from Corvin's Feed Pet Effect."),
  L("10:06.000", "Lucifron dies."),
  L("10:06.500", "Lucifron's Shadow Shock hits you for 700 Shadow damage."),
  L("10:07.000", "Explosive Trap III's Explosive Trap Effect hits Flamewaker Protector for 200 Fire damage."),
].join("\r\n") + "\r\n";

const rs = LF.parseLuaSaved(`RaidScribeDB = { ["sessions"] = { { ["char"] = "Ayla", ["client"] = "1.12", ["ev"] = {
  "1.0|ROSTER|enter|Ayla:Priest,1,1,0;Brannoc:Mage,1,1,0;Corvin:Hunter,1,1,0",
  "1.0|PET|Corvin|Fang",
  "1.0|PET|Brannoc|Unknown",
  "1.0|PET|Ayla|Ayla",
  "1.0|PET|Brannoc|Alzzin's Minion",
} } } }`);
const r = C.convert112(log, { raidscribe: rs });
const out = r.text.split("\r\n").filter(Boolean);
const line = re => out.find(l => re.test(l)) || "";

check(r.me === "Ayla", "author taken from RaidScribe");
check(/^11\/29 21:00:00\.000  COMBAT_LOG_VERSION,9,/.test(out[0]), "modern header first, stamped with the first line");
check(r.stats.unknown === 1 && r.stats.topUnknown[0][0].startsWith("Something entirely new"), "unknown line counted, not written");
check(/SWING_DAMAGE,Player-1-[0-9A-F]{8},"Ayla-",0x511,0x0,Creature-0-1-0-0-12118-\w{10},"Lucifron",0x10a48,0x0,.*,100,100,-1,1,0,0,0,nil,nil,nil$/.test(line(/21:10:00\.000/)), "own melee hit: author flags 0x511, Lucifron's NPC id");
check(/SPELL_DAMAGE,.*"Brannoc-",.*,\d+,"Fireball",0x4,.*,1500,1500,-1,4,300,0,0,1,nil,nil$/.test(line(/21:10:00\.500/)), "spell crit with school and resisted trailer");
check(/SPELL_DAMAGE,Creature-.*"Lucifron".*"Ayla-".*,\d+,"Shadow Shock",0x20,/.test(line(/21:10:01\.000/)), "\"you\" as target");
check(/SPELL_AURA_APPLIED_DOSE,0000000000000000,nil,0x80000000,0x80000000,Creature-.*"Lucifron".*"Sunder Armor",0x1,DEBUFF,2$/.test(line(/21:10:01\.500/)), "debuff stack, no source");
check(/SPELL_SUMMON,Player-.*"Corvin-".*,Pet-0-1-0-0-256-\w{10},"Fang",0x1114,0x0,883,"Call Pet",0x1$/.test(line(/SPELL_SUMMON/)), "pet linked to its owner by a summon line");
check(out.filter(l => l.includes("SPELL_SUMMON")).length === 1, "no summon for an unnamed pet, a player or a mind-controlled creature");
check(/SPELL_DAMAGE,Pet-.*"Fang",0x1114,/.test(line(/21:10:02\.000  SPELL_DAMAGE/)), "pet's own attack");
check(/SWING_DAMAGE,Creature-0-1-0-0-11460-\w{10},"Alzzin's Minion",.*,11,11,-1,1,0,0,0,nil,1,nil$/.test(line(/21:10:02\.500/)), "creature named \"X's Y\" swinging, glancing");
check(/SPELL_PERIODIC_HEAL,.*"Brannoc-".*"Ayla-".*,\d+,"Renew",0x2,.*,300,300,0,0,nil$/.test(line(/21:10:03\.000/)), "periodic heal on you");
check(/SWING_MISSED,.*"Ayla-".*"Lucifron".*,PARRY,nil$/.test(line(/21:10:03\.500/)), "your attack parried");
check(/RANGE_DAMAGE,.*"Corvin-".*,75,"Auto Shot",0x1,/.test(line(/21:10:04\.000/)), "Auto Shot as ranged damage");
check(/SPELL_ENERGIZE,.*"Brannoc-".*"Brannoc-".*"Mana Spring".*,45\.0000,0\.0000,0,0$/.test(line(/21:10:04\.500/)), "mana gain");
check(/SPELL_AURA_REMOVED,Player-.*"Ayla-".*"Ayla-".*,17538,"Elixir of the Mongoose",0x1,BUFF$/.test(line(/21:10:05\.000/)), "buff fades from you");
check(/SWING_MISSED,Creature-.*"Lucifron".*"Ayla-",0x511,0x0,ABSORB,nil,0,0$/.test(line(/21:10:05\.700/)), "full absorb carries amount and crit fields");
check(/SPELL_MISSED,.*"Shadow Shock",0x20,RESIST,nil,0$/.test(line(/21:10:05\.800/)), "full resist carries an amount field");
check(/SPELL_INSTAKILL,Player-.*"Corvin-".*,Player-.*"Corvin-".*"Demonic Sacrifice"/.test(line(/21:10:05\.900/)), "instakill names the victim as source too");
check(!line(/21:10:05\.950/), "pet happiness not written");
check(/UNIT_DIED,0000000000000000,nil,0x80000000,0x80000000,Creature-.*"Lucifron"/.test(line(/21:10:06\.000/)), "death");

const lucGuid = l => (/Creature-0-1-0-0-12118-\w{10}/.exec(l) || [""])[0];
const r2 = C.convert112(log, { raidscribe: rs, bossNpcs: [12118] }).text.split("\r\n");
check(lucGuid(r2.find(l => l.includes("21:10:06.500"))) === lucGuid(r2.find(l => l.includes("21:10:01.000"))), "a boss keeps its guid after death");
check(/"Explosive Trap III",0x2114,/.test(line(/21:10:07\.000/)), "a hunter's trap is a friendly guardian");

// the whole pipeline: 1.12 in, fight found, pre-pull buffs written again at the pull
const f = LF.forge(log, { realm: "Testrealm", year: 2026, raidscribe: rs });
check(f.client === "1.12" && f.encounters.length === 1 && f.encounters[0].id === 663 && f.encounters[0].kill, "forge: Lucifron kill from a 1.12 log");
const atPull = f.enriched.split("\r\n").filter(l => l.startsWith("11/29 21:10:00.000  SPELL_AURA_APPLIED")).map(l => l.split(",")[10]);
check(atPull.includes('"Flask of Supreme Power"') && atPull.includes('"Elixir of the Mongoose"'), "forge: pre-pull buffs re-applied " + JSON.stringify(atPull));
check(f.plain.includes('"Ayla-Testrealm"'), "forge: realm added");


// Raidtrace (v6) data: the addon's name for the same SavedVariables, and overheal from its "H" lines
{
  const t0 = new Date(2026, 10, 29, 21, 10, 3).getTime() / 1000;   // 21:10:03 local, the Renew tick above
  const rt = LF.parseLuaSaved(`RaidtraceDB = { ["sessions"] = { { ["char"] = "Ayla", ["client"] = "1.12", ["ev"] = {
    "1.0|ROSTER|enter|Ayla:Priest,1,1,0;Brannoc:Mage,1,1,0;Corvin:Hunter,1,1,0",
    "${t0 + 0.4}|H|Brannoc|Ayla|Renew|300|120||p",
  } } } }`);
  const r2 = C.convert112(log, { raidscribe: rt });
  const o2 = r2.text.split("\r\n").filter(Boolean);
  check(r2.me === "Ayla", "Raidtrace data read under its new name");
  check(/SPELL_PERIODIC_HEAL,.*"Renew",0x2,.*,300,300,120,0,nil$/.test(o2.find(l => /21:10:03\.000/.test(l)) || ""),
    "overheal written from the addon's heal record");
  check(r2.stats.overheal && r2.stats.overheal.filled === 1, "overheal count " + JSON.stringify(r2.stats.overheal));
}
process.exit(ok ? 0 : 1);
