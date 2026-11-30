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

**Warcraft Logs accepts it** (November 2026): pre-pull consumables then show full uptime in the fight.

## 1.12 client

No evidence that WCL accepts 1.12 text logs. A 1.12 → modern-format translation would have to invent GUIDs
(from names, plus RaidScribe's roster and pet data). MVP, to be tested against WCL.
