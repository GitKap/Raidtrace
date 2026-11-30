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

Still broken after that: buff uptime. Buffs applied before an encounter are not counted in it. Likely cause
(unverified): the real client writes `COMBATANT_INFO` (each player's stats and active auras, with Advanced Combat
Logging) at `ENCOUNTER_START`, and a vanilla server never triggers that. RaidScribe's `AURAS …|pull` lines hold the
same information. Exact `COMBATANT_INFO` layout: to take from a reference log recorded on an official server.

## Molten Core encounter and NPC IDs

| Boss | encounterID | NPC ID | Adds (NPC ID) |
|---|---|---|---|
| Lucifron | 663 | 12118 | Flamewaker Protector 12119 |
| Magmadar | 664 | 11982 | |
| Gehennas | 665 | 12259 | Flamewaker 11661 |
| Garr | 666 | 12057 | Firesworn 12099 |
| Baron Geddon | 667 | 12056 | |
| Shazzrah | 668 | 12264 | |
| Golemagg the Incinerator | 669 | 11988 | Core Rager 11672 |
| Sulfuron Harbinger | 670 | 12098 | Flamewaker Priest 11662 |
| Majordomo Executus | 671 | 12018 | Flamewaker Healer 11663, Flamewaker Elite 11664 (he yields, never dies) |
| Ragnaros | 672 | 11502 | Son of Flame 12143 |

## 1.12 client

No evidence that WCL accepts 1.12 text logs. A 1.12 → modern-format translation would have to invent GUIDs
(from names, plus RaidScribe's roster and pet data). MVP, to be tested against WCL.
