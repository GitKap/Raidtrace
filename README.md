# RaidScribe

Raid recording for WoW 1.12 and 1.14 Classic Era clients on vanilla servers, and **LogForge**, a converter that turns
what you recorded into logs that analysis sites can read.

**Status: early development.** Nothing here is released yet.

## Parts

| Folder | What |
|---|---|
| `RaidScribe/` | The addon. One Lua file for both clients (`RaidScribe.toc` = 1.12, `RaidScribe_Vanilla.toc` = 1.14). |
| `LogForge/` | Offline converter: a single HTML file that runs in your browser. Reads your combat log and RaidScribe's saved data, writes a plain and an enriched log. Nothing is uploaded anywhere. |
| `docs/` | [Data format](docs/FORMAT.md), [notes on Warcraft Logs](docs/WCL-NOTES.md). |
| `tests/` | `python tests/rs_sim.py` runs the addon on a stubbed WoW API as both clients (needs `pip install lupa`). |

## What the plain combat log misses (and RaidScribe records)

- Buffs and consumables already active at the pull (flasks, elixirs, food drunk before the fight).
- The difference between a buff that faded and a player who was simply out of range.
- Raid groups, pet owners, boss health and the boss's target, raid health and mana during boss fights.
- Loot, boss yells and emotes, raid warnings.

Chat recording is an option in game and off by default.

## Planned

- Consumables/buff snapshot at every pull and buff changes during fights, both clients.
- In-game consumables window and text export.
- LogForge: 1.14 logs → encounter-start aura state for Warcraft Logs; 1.12 logs → modern combat log format (MVP).
