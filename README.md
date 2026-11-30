# RaidScribe

Raid recording for WoW 1.12 and 1.14 Classic Era clients on vanilla servers, and **LogForge**, a converter that turns
what you recorded into logs that analysis sites can read.

**Status: early development.** Nothing here is released yet.

## Parts

| Folder | What |
|---|---|
| `RaidScribe/` | The addon. One Lua file for both clients (`RaidScribe.toc` = 1.12, `RaidScribe_Vanilla.toc` = 1.14). |
| `LogForge/` | Offline converter: open `LogForge.html` in a browser. Reads your combat log (1.14, or 1.12 which it rewrites in the newer format) and RaidScribe's saved data, writes a plain and an enriched log. Nothing is uploaded anywhere. Built from `tables112.js` + `convert112.js` + `logforge.js` + `LogForge.src.html` by `python3 tools/build_logforge.py`. |
| `docs/` | [Data format](docs/FORMAT.md), [notes on Warcraft Logs](docs/WCL-NOTES.md). |
| `tests/` | `python tests/rs_sim.py` runs the addon on a stubbed WoW API as both clients (needs `pip install lupa`); `node tests/logforge.test.js` and `node tests/convert112.test.js` test LogForge. |

## What the plain combat log misses (and RaidScribe records)

- Buffs and consumables already active at the pull (flasks, elixirs, food drunk before the fight).
- The difference between a buff that faded and a player who was simply out of range.
- Raid groups, pet owners, boss health and the boss's target, raid health and mana during boss fights.
- Loot, boss yells and emotes, raid warnings.

Chat recording is an option in game and off by default.

## In game

- `/rs cons`: consumables window. Everyone in the group with their flask, elixirs (juju, Zanza, Blasted Lands,
  alcohol included), food, protection potions, scrolls and world buffs, either now (live, also outside instances) or
  at the last recorded pull. **Export** gives a short text block to paste into Discord, ending with who has no flask.
  On 1.12 the game names buffs only, so a few look alike (Mageblood and Nightfin Soup both give "Mana Regeneration").
- `/rs`: recording status and the other commands.

## Planned

- Consumables/buff snapshot at every pull and buff changes during fights, both clients.
- LogForge: confirm that Warcraft Logs accepts logs converted from 1.12.
