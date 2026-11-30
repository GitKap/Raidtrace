// node tests/logforge.test.js : LogForge core on a small synthetic 1.14 log
"use strict";
const LF = require("../LogForge/logforge.js");

let ok = true;
const check = (cond, what) => { console.log((cond ? "ok   " : "FAIL ") + what); ok = ok && cond; };

const P1 = 'Player-1-00000001,"Ayla-",0x514,0x0';
const P2 = 'Player-1-00000002,"Brannoc-",0x514,0x0';
const LUCI = 'Creature-0-1-0-0-12118-0000000001,"Lucifron",0x10a48,0x0';
const L = (t, rest) => `11/29 ${t}  ${rest}`;
const log = [
  L("19:00:00.000", "COMBAT_LOG_VERSION,9,ADVANCED_LOG_ENABLED,1,BUILD_VERSION,1.14.2,PROJECT_ID,2"),
  L("19:00:01.000", `SPELL_AURA_APPLIED,${P1},${P1},17538,"Elixir of the Mongoose",0x1,BUFF`),
  L("19:00:02.000", `SPELL_AURA_APPLIED,${P2},${P2},17626,"Flask of the Titans",0x1,BUFF`),
  L("19:00:03.000", `SPELL_AURA_APPLIED,${P2},${P2},11405,"Elixir of Giants",0x1,BUFF`),
  L("19:00:04.000", `SPELL_AURA_APPLIED,${P1},${P1},10157,"Arcane Intellect",0x40,BUFF`),
  L("19:00:05.000", `SPELL_AURA_REMOVED,${P1},${P1},10157,"Arcane Intellect",0x40,BUFF`),
  L("19:00:06.000", `UNIT_DIED,0000000000000000,nil,0x80000000,0x80000000,${P2}`),
  // seen again after being out of sight: must not move "since"
  L("19:00:07.000", `SPELL_AURA_APPLIED,${P1},${P1},17538,"Elixir of the Mongoose",0x1,BUFF`),
  L("19:10:00.000", `SWING_DAMAGE,${P1},${LUCI},0000000000000000,0000000000000000,0,0,0,0,0,-1,0,0,0,0.00,0.00,0,0.0000,0,100,100,-1,1,0,0,0,nil,nil,nil`),
  L("19:10:20.000", `SPELL_DAMAGE,${LUCI},${P1},20604,"Dominate Mind",0x20,0000000000000000,0000000000000000,0,0,0,0,0,-1,0,0,0,0.00,0.00,0,0.0000,0,10,10,-1,32,0,0,0,nil,nil,nil`),
  L("19:10:30.000", `UNIT_DIED,0000000000000000,nil,0x80000000,0x80000000,${LUCI}`),
].join("\r\n") + "\r\n";

const r = LF.forge(log, { realm: "Testrealm", year: 2026 });
check(r.client === "1.14", "1.14 log recognised");
check(r.encounters.length === 1 && r.encounters[0].id === 663 && r.encounters[0].kill, "Lucifron found as a kill " + JSON.stringify(r.encounters));
check(r.plain.includes('"Ayla-Testrealm"') && !r.plain.includes('"Ayla-"'), "realm added to names");
check(r.plain.includes("\r\n") && !/[^\r]\n/.test(r.plain), "CRLF line ends kept");
const pl = r.plain.split("\r\n");
const iStart = pl.findIndex(l => l.includes("ENCOUNTER_START,663,\"Lucifron\",1,40"));
const iHit = pl.findIndex(l => l.includes("SWING_DAMAGE"));
check(iStart >= 0 && iStart === iHit - 1, "ENCOUNTER_START right before the first hit");
check(pl.some(l => l.includes("ENCOUNTER_END,663,\"Lucifron\",1,40,1")), "ENCOUNTER_END with success 1");
check(!pl.slice(iStart + 1, iHit).length, "plain log has nothing added at the pull");

const en = r.enriched.split("\r\n");
const atPull = en.slice(en.findIndex(l => l.includes("ENCOUNTER_START")) + 1).filter((l, i, a) => l.startsWith("11/29 19:10:00.000  SPELL_AURA_APPLIED"));
const names = atPull.map(l => l.split(",")[10]);
check(names.includes('"Elixir of the Mongoose"'), "pre-pop re-applied at the pull");
check(names.includes('"Flask of the Titans"'), "flask kept through death");
check(!names.includes('"Elixir of Giants"'), "elixir gone after death");
check(!names.includes('"Arcane Intellect"'), "removed buff not re-applied");
check(atPull.length === 2, "exactly two buffs re-applied (" + atPull.length + ")");

// stale: a 1 h elixir applied 2 h before the pull is not re-applied
const old = log.replace("19:00:01.000  SPELL_AURA_APPLIED", "17:00:01.000  SPELL_AURA_APPLIED").replace("19:00:07.000  SPELL_AURA_APPLIED,", "17:00:07.000  SPELL_AURA_APPLIED,");
const r2 = LF.forge(old, { realm: "Testrealm", year: 2026 });
check(!r2.enriched.includes('19:10:00.000  SPELL_AURA_APPLIED,Player-1-00000001,"Ayla-Testrealm",0x514,0x0,Player-1-00000001,"Ayla-Testrealm",0x514,0x0,17538'), "expired elixir not re-applied");

// RaidScribe: pull snapshot says Ayla has nothing -> the log's Mongoose is not re-applied
const t = new Date(2026, 10, 29, 19, 10, 0).getTime() / 1000;
const saved = `
RaidScribeDB = {
  ["sessions"] = {
    {
      ["client"] = "1.14",
      ["ev"] = {
        "${t.toFixed(1)}|PULL|Lucifron|100", -- [1]
        "${t.toFixed(1)}|AURAS|Ayla||pull", -- [2]
        "${t.toFixed(1)}|AURAS|Brannoc|Flask of the Titans@17626|pull", -- [3]
        "${(t + 30).toFixed(1)}|END|Lucifron|0", -- [4]
      },
    }, -- [1]
  },
  ["opt"] = { ["chat"] = false, },
}`;
const db = LF.parseLuaSaved(saved);
check(db.RaidScribeDB.sessions[0].ev.length === 4 && db.RaidScribeDB.opt.chat === false, "SavedVariables parsed");
const r3 = LF.forge(log, { realm: "Testrealm", year: 2026, raidscribe: db });
check(r3.encounters.length === 1 && r3.encounters[0].from === "log+RaidScribe" && r3.encounters[0].kill, "fight confirmed by RaidScribe " + JSON.stringify(r3.encounters));
const en3 = r3.enriched.split("\r\n").filter(l => l.startsWith("11/29 19:10:00.000  SPELL_AURA_APPLIED")).map(l => l.split(",")[10]);
check(en3.length === 1 && en3[0] === '"Flask of the Titans"', "pull snapshot overrides the log's guess " + JSON.stringify(en3));

// out of sight at the pull: "?" then seen again 5 s later -> that list counts as the pull state;
// "?" and never seen again -> the log's own guess stays
const saved4 = saved
  .replace(`"${t.toFixed(1)}|AURAS|Ayla||pull", -- [2]`, `"${t.toFixed(1)}|AURAS|Ayla|?|pull", -- [2]`)
  .replace(`"${t.toFixed(1)}|AURAS|Brannoc|Flask of the Titans@17626|pull", -- [3]`,
    `"${t.toFixed(1)}|AURAS|Brannoc|?|pull", -- [3]\n        "${(t + 5).toFixed(1)}|AURAS|Brannoc|Flask of the Titans@17626 |back", -- [3b]`);
const r4 = LF.forge(log, { realm: "Testrealm", year: 2026, raidscribe: LF.parseLuaSaved(saved4) });
const en4 = r4.enriched.split("\r\n").filter(l => l.startsWith("11/29 19:10:00.000  SPELL_AURA_APPLIED")).map(l => l.split(",")[10]).sort();
check(JSON.stringify(en4) === JSON.stringify(['"Elixir of the Mongoose"', '"Flask of the Titans"']), "late sight fills a '?' pull snapshot " + JSON.stringify(en4));

// worn at the pull per RaidScribe but never in the log (drunk before logging): written from scratch
const saved5 = saved.replace(`"${t.toFixed(1)}|AURAS|Ayla||pull", -- [2]`, `"${t.toFixed(1)}|AURAS|Ayla|Juju Power@16323;Elixir of the Mongoose@17538|pull", -- [2]`);
const r5 = LF.forge(log, { realm: "Testrealm", year: 2026, raidscribe: LF.parseLuaSaved(saved5) });
const ayla5 = r5.enriched.split("\r\n").filter(l => l.startsWith("11/29 19:10:00.000  SPELL_AURA_APPLIED") && l.includes('"Ayla-Testrealm"'));
check(ayla5.length === 2 && ayla5.some(l => /SPELL_AURA_APPLIED,Player-1-00000001,"Ayla-Testrealm",0x514,0x0,Player-1-00000001,"Ayla-Testrealm",0x514,0x0,16323,"Juju Power",0x8,BUFF$/.test(l)),
  "aura only RaidScribe saw is written at the pull " + JSON.stringify(ayla5.map(l => l.split(",")[10])));

check(LF.forge("10/24 22:41:19.123  You hit Lucifron for 100.\n").client === "1.12", "1.12 log recognised");

process.exit(ok ? 0 : 1);
