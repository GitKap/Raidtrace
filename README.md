# RaidScribe

Raid recording for **vanilla WoW servers**, for both the 1.12 client and the 1.14 Classic Era client, plus
**LogForge**, which turns what you recorded into a log that [Warcraft Logs](https://vanilla.warcraftlogs.com) can
read.

The combat log alone misses a lot: buffs that were already up when the boss was pulled (flasks, elixirs, food,
world buffs), the difference between a buff that faded and a player who was just out of range, who is in which
group, whose pet is whose, the boss's health. RaidScribe records those in game. LogForge puts them back into the log.

- **RaidScribe** (addon): in every dungeon and raid it records each group member's buffs at every boss pull and as
  they change, the roster and groups, pet owners, boss health and target, raid health and mana in boss fights, loot
  and boss yells. `/rs cons` shows a consumables table for the group, with an export for Discord.
- **LogForge** (one offline HTML file): reads your combat log and the addon's data and writes a log for Warcraft
  Logs. From a 1.14 log: realm added to names, boss fights marked. From a 1.12 log: the whole log is rewritten in the
  newer format first. The **enriched** version also writes every buff a player had at the pull, so consumable uptime
  is right from the first second of a fight. Nothing leaves your computer.

## Install

1. Download `RaidScribe-v5.zip` from [Releases](../../releases) and unpack it into the game's `Interface/AddOns`
   folder, so that you get `Interface/AddOns/RaidScribe/RaidScribe.toc`.
   - 1.12 client: `World of Warcraft/Interface/AddOns`
   - 1.14 client: `World of Warcraft/_classic_era_/Interface/AddOns`
2. Restart the game (the 1.12 client loads new addons only at startup).

The same folder works in both clients: each reads its own `.toc`.

## Use

Nothing to do: on entering a dungeon or raid, RaidScribe starts recording and turns the combat log on (and back
off when you leave, if it was off). It never changes your target and never sends chat.

| Command | What |
|---|---|
| `/rs` | Status and all commands. |
| `/rs cons` | Consumables window: everyone in the group with their flask, elixirs, food, protection potions, scrolls and world buffs, either **now** (live, also outside instances) or at the **last pull**. *Export* gives a short text block to paste into Discord, ending with who has no flask. |
| `/rs save` | Write the data to disk now (reloads the UI). The game writes addon data only on reload, logout or exit. |
| `/rs autosave on` | Reload the UI after each raid boss fight, so a crash loses less. |
| `/rs chat on` | Also record players' raid warnings and raid-leader chat, and turn the chat log on in instances. **Off by default.** |

On 1.12 the game gives buff names only (read from the tooltip), so a few look alike: Mageblood Potion and Nightfin
Soup both show as "Mana Regeneration". On 1.14 every buff has its spell id.

## Logs for Warcraft Logs

1. After the raid, log out (or `/rs save`) so the addon data is written.
2. Open `LogForge-v5.html` in a browser (it works offline).
3. Pick:
   - the combat log: `Logs/WoWCombatLog.txt` (1.14: in `_classic_era_/Logs`);
   - optional but recommended: `WTF/Account/<ACCOUNT>/SavedVariables/RaidScribe.lua` from the same night;
   - the realm name, and on a 1.12 log your character's name if you give no addon data.
4. *Forge*, check the list of fights, download the **enriched** log and upload it with the Warcraft Logs uploader.
   A **plain** version (the same, without the buffs written at the pulls) is always offered next to it.

What to expect from a converted **1.12** log: fights, kills, damage, healing, deaths, buffs and debuffs, pets under
their owners. What a 1.12 log cannot give: who cast a buff or debuff, overheal, unit positions, gear (item level
stays empty), and which of several mobs with the same name was hit. Details: [docs/WCL-NOTES.md](docs/WCL-NOTES.md).

The enriched log contains lines the client never wrote: a buff written again at the pull, copied from its last real
line, or from the addon's pull snapshot when the log never showed it. Use the plain version if you only want what the
client wrote.

## For developers

| Folder | What |
|---|---|
| `RaidScribe/` | The addon: `RaidScribe.lua` (recording), `Consumables.lua` (`/rs cons`). Lua 5.0 for 1.12, feature checks for 1.14. |
| `LogForge/` | `logforge.js` (fights, realm, enrichment), `convert112.js` (1.12 → modern format), `tables112.js` (generated names → ids), `LogForge.src.html` (page). `LogForge.html` is built by `python3 tools/build_logforge.py`. |
| `docs/` | [Addon data format](docs/FORMAT.md), [notes on Warcraft Logs](docs/WCL-NOTES.md). |
| `tests/` | `python tests/rs_sim.py` runs the addon on a stubbed WoW API as both clients (`pip install lupa`); `node tests/logforge.test.js`, `node tests/convert112.test.js`. |
| `tools/` | `package.py` builds the release files into `dist/`; `build_tables112.py` regenerates `tables112.js`. |

Bug reports are welcome. Please never attach real combat logs or SavedVariables with other players' names to a
public issue: anonymise them first or describe the problem.

## License

MIT, see [LICENSE](LICENSE).
