# Notes: getting vanilla-server logs into Warcraft Logs

Working knowledge for LogForge. Unverified points are marked.

## 1.14 Classic Era client through a proxy

The 1.14 client writes the modern combat log format (GUIDs, `SPELL_AURA_APPLIED`, …). Logs from a vanilla server have
been uploaded to vanilla.warcraftlogs.com after two fixes:

1. **Realm on names.** Names come out as `"Name-"` with an empty realm; WCL needs `"Name-Realm"`. A plain
   replacement of `"([A-Za-z0-9]+)-"` with `"$1-<Realm>"` was enough.
2. **Encounters.** The server sends no encounter events, so the client writes no `ENCOUNTER_START`/`ENCOUNTER_END`.
   Synthetic lines fix the fight list:
   `ENCOUNTER_START,<encounterID>,"<Boss>",<difficultyID>,<groupSize>` and
   `ENCOUNTER_END,<encounterID>,"<Boss>",<difficultyID>,<groupSize>,<success 0|1>`, with difficulty 1 and size 40
   for Molten Core. Detecting pulls and kills from the log alone needs heuristics (timeouts, add deaths for
   Majordomo); RaidScribe's PULL/END/HP events give them directly.

Still broken after that: buff uptime. Buffs applied before an encounter are not counted in it. The real client
writes `COMBATANT_INFO` (each player's stats and active auras, with Advanced Combat Logging) at `ENCOUNTER_START`,
and a vanilla server never triggers that. LogForge's enriched log works around it (below).

## Molten Core encounter and NPC IDs

encounterID = DungeonEncounterID from warcraft.wiki.gg/wiki/DungeonEncounterID (Onyxia 1084, BWL 610–617 are in
`LogForge/logforge.js`). Majordomo's adds' deaths often never reach the log; a later Summon Ragnaros cast (19774)
by Majordomo means he was beaten.

| Boss | encounterID | NPC ID | Adds (NPC ID) |
|---|---|---|---|
| Lucifron | 663 | 12118 | Flamewaker Protector 12119 |
| Magmadar | 664 | 11982 | |
| Gehennas | 665 | 12259 | Flamewaker 11661 |
| Garr | 666 | 12057 | Firesworn 12099 |
| Shazzrah | 667 | 12264 | |
| Baron Geddon | 668 | 12056 | |
| Sulfuron Harbinger | 669 | 12098 | Flamewaker Priest 11662 |
| Golemagg the Incinerator | 670 | 11988 | Core Rager 11672 |
| Majordomo Executus | 671 | 12018 | Flamewaker Healer 11663, Flamewaker Elite 11664 (he yields, never dies) |
| Ragnaros | 672 | 11502 | Son of Flame 12143 |

## LogForge's enriched log

At each `ENCOUNTER_START`, every buff a player had (from the log's applied/removed lines, or RaidScribe's pull
snapshot when given) is written again as `SPELL_AURA_APPLIED` with the pull's timestamp, copied from that buff's last
real line. Rules: a buff seen again after being out of sight keeps its first applied time; known durations expire
buffs that faded out of sight (unknown spells: 2 h at most); a death clears buffs except flasks (checked in game:
Flask of the Titans survives a death, Elixir of the Mongoose and world buffs do not). A player out of sight at the
pull (`?`) who is seen again within 15 s counts as wearing at the pull what they wear then.

With RaidScribe data, a buff in a player's pull snapshot that the log never showed (drunk before logging started,
or out of the log's range) is written from scratch at the pull, and a buff the log suggests but the snapshot lacks
is left out. On our own raid nights the log alone recovers roughly half of the consumables active at a Molten Core
pull and far fewer at Onyxia (drunk before zoning in), almost never a wrong one; the pull snapshot covers the rest.

**Warcraft Logs accepts it** (November 2026): pre-pull consumables then show full uptime in the fight.

## 1.12 client

LogForge rewrites a 1.12 text log in the 1.14 format (`LogForge/convert112.js`), then treats it like a 1.14 log
(realm, encounters, enriched buffs). How:

- **Lines**: every combat-log template of the 1.12 English client (its GlobalStrings) is matched, most specific
  first; "You"/"your" are the author (RaidScribe's character, or the name typed in). Trailers such as
  `(300 resisted)`, `(51 blocked)`, `(glancing)` fill the matching fields. A real 165,000-line Molten Core night:
  every line understood, about 2 s.
- **Units**: players get `Player-1-<hash of the name>`; creatures `Creature-0-1-0-0-<NPC id>-<n>` with the real
  NPC id when the name is in the table (so bosses are recognised), `<n>` changes after each death of that name;
  pets (from RaidScribe's PET events, or names that only use pet spells) get `Pet-…` and a `SPELL_SUMMON` from
  their owner when first seen. Without RaidScribe, an unknown one-word name counts as a player.
- **Spells**: the id of a spell with the same name (class spells first, highest rank), with its school. Where a
  1.14 client on a vanilla server was seen writing a different id for that name, that one wins, separately for
  players' and creatures' spells and for auras: a buff often has its own id (Bloodthirst's buff is not the
  Bloodthirst attack), and Warcraft Logs sorts buffs by id.
- **What 1.12 cannot give**: who cast a buff or debuff (buffs get the target as caster, debuffs none), overheal,
  which of several same-named mobs was hit (they share one GUID per pull), the interrupting spell (taken from the
  source's last Kick/Pummel/… cast), unit health and positions.
- **Fights**: detected from the log (first blow either way between boss and raid, boss death, timeouts);
  RaidScribe confirms them and adds wipes the log cannot tell apart. A boss keeps one GUID for the whole night
  (its damage over time ticks on after death); traps, totems and trinket summons are friendly guardians.

**Warcraft Logs accepts it** (November 2026). A converted Molten Core night (165,000 lines) showed all 10 kills with
the right times, the trash fights, pets under their owners, pre-pull consumables at 100 % uptime, and Ragnaros raid
DPS within 0.3 % of the guild's own report of that night.

What made the uploader fail before the server could build fights ("Unknown Zone", "no fights"), so a converter must
avoid it:

- `SPELL_INSTAKILL` with no source: the source must be the victim itself.
- Missed events without their trailing fields: `ABSORB,nil,<amount>,<critical>`, `RESIST`/`BLOCK` `,nil,<amount>`,
  the rest `,nil`. Ranged misses are `RANGE_MISSED`.
- `SPELL_SUMMON` with an empty target or a player as the summoned pet (a pet named like its owner, a mind-controlled
  mob kept as "pet"): skip those.
- Also needed: a `ZONE_CHANGE` line before the first fight, CRLF line ends, pet GUIDs `Pet-0-1-0-0-256-…`, and no
  `SPELL_ENERGIZE` with power type 4 (pet happiness shows as combo points).

The name tables (`LogForge/tables112.js`) are built by `tools/build_tables112.py` from a vanilla (build 5875)
world database export.
