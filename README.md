# Raidtrace

Raid recording for **vanilla WoW servers**, for both the 1.12 client and the 1.14 Classic Era client, plus
**LogForge**, which turns what you recorded into a log that [Warcraft Logs](https://vanilla.warcraftlogs.com) can
read. (Raidtrace was called RaidScribe up to version 5.)

The combat log alone misses a lot: overheal (the 1.12 log has none at all), buffs that were already up when the boss
was pulled (flasks, elixirs, food, world buffs), the difference between a buff that faded and a player who was just
out of range, who is in which group, whose pet is whose, the boss's health. Raidtrace records those in game.
LogForge puts them back into the log.

- **Raidtrace** (addon): in every dungeon and raid it records every heal with its overheal, each group member's buffs
  at every boss pull and as they change, the roster and groups, pet owners, boss health and target, raid health and
  mana in boss fights, loot and boss yells. Two windows: **healing** (effective healing and overheal per healer, per
  fight or for the night) and **consumables** (flask, elixirs, food... per player), both with an export for Discord.
- **LogForge** (one offline HTML file): reads your combat log and the addon's data and writes a log for Warcraft
  Logs. From a 1.14 log: realm added to names, boss fights marked. From a 1.12 log: the whole log is rewritten in the
  newer format first, with the overheal Raidtrace measured. The **enriched** version also writes every buff a player
  had at the pull, so consumable uptime is right from the first second of a fight. Nothing leaves your computer.

## Install

1. Download `Raidtrace-v6.zip` from [Releases](../../releases) and unpack it into the game's `Interface/AddOns`
   folder, so that you get `Interface/AddOns/Raidtrace/Raidtrace.toc`.
   - 1.12 client: `World of Warcraft/Interface/AddOns`
   - 1.14 client: `World of Warcraft/_classic_era_/Interface/AddOns`
2. Restart the game (the 1.12 client loads new addons only at startup).
3. If you used RaidScribe before: remove the old `RaidScribe` folder. Its data stays in
   `SavedVariables/RaidScribe.lua`, which LogForge still reads.

The same folder works in both clients: each reads its own `.toc`.

## Use

Nothing to do: on entering a dungeon or raid, Raidtrace starts recording and turns the combat log on (and back
off when you leave, if it was off). It never changes your target and never sends chat.

**`/rtrace`** (or the book button at the minimap) opens the options window: every setting, the status (what is being
recorded right now) and buttons for the two windows.

| Window | What |
|---|---|
| **Healing** (`/rtrace heal`, right-click the minimap button) | Per healer: effective healing, healing and overheal %, as bars, for **this fight**, the **last boss** or the **whole session**. Hover a healer for their spells. *Export* gives a text table for Discord. After each boss fight one line in your own chat sums up the raid's healing and overheal (can be switched off). |
| **Consumables** (`/rtrace cons`) | Everyone in the group with their flask, elixirs, food, protection potions, scrolls and world buffs, either **now** (live, also outside instances) or at the **last pull**. *Export* ends with who has no flask. |

| Option (all in `/rtrace`) | Default |
|---|---|
| Record every heal with its overheal (needed for the healing window's detail and for overheal in LogForge; about 1 MB per raid night) | on |
| One chat line after each boss fight | on |
| Autosave: reload the UI after raid boss fights, so a crash loses less | off |
| Record raid warnings and raid-leader chat (also turns the game's chat log on) | **off** |
| Pull and kill markers in the chat log | off |
| Minimap button | on |
| Raid health and mana snapshots in boss fights: every 0.5 s, 1 s or 2 s | 1 s |

Other commands, for macros: `/rtrace save` (write the data to disk now; reloads the UI: the game writes addon data
only on reload, logout or exit), `/rtrace test` (record anywhere, every mob counts as a boss), `/rtrace status`.

### Overheal on 1.12

The 1.12 combat log has no overheal. Raidtrace measures it: the game tells the addon a group member's exact health
on every change, and the heal message arrives just before the health update it causes, so the health known at the
heal is the health before it: overheal = heal - missing health. Checked against server-side data over a 40-player
raid night, the result matched the server's overheal within 0.1 % for every healer. Limits: only heals the game shows
you (the same range as your combat log), and only on group members (a heal on a pet or on someone outside the group
shows as "overheal unknown"). On 1.14 the overheal comes straight from the combat log.

On 1.12 the game gives buff names only (read from the tooltip), so a few look alike: Mageblood Potion and Nightfin
Soup both show as "Mana Regeneration". On 1.14 every buff has its spell id.

## Logs for Warcraft Logs

1. After the raid, log out (or `/rtrace save`) so the addon data is written.
2. Open `LogForge-v5.html` in a browser (it works offline).
3. Pick:
   - the combat log: `Logs/WoWCombatLog.txt` (1.14: in `_classic_era_/Logs`);
   - optional but recommended: `WTF/Account/<ACCOUNT>/SavedVariables/Raidtrace.lua` from the same night
     (`RaidScribe.lua` for nights recorded with the old version);
   - the realm name, and on a 1.12 log your character's name if you give no addon data.
4. *Forge*, check the list of fights, download the **enriched** log and upload it with the Warcraft Logs uploader.
   A **plain** version (the same, without the buffs written at the pulls) is always offered next to it.

What to expect from a converted **1.12** log: fights, kills, damage, healing **with overheal** (when Raidtrace 6 data
from the same night is given), deaths, buffs and debuffs, pets under their owners. What a 1.12 log cannot give: who
cast a buff or debuff, unit positions, gear (item level stays empty), and which of several mobs with the same name was
hit. Details: [docs/WCL-NOTES.md](docs/WCL-NOTES.md).

The enriched log contains lines the client never wrote: a buff written again at the pull, copied from its last real
line, or from the addon's pull snapshot when the log never showed it. Use the plain version if you only want what the
client wrote.

## For developers

| Folder | What |
|---|---|
| `Raidtrace/` | The addon: `Raidtrace.lua` (recording, overheal), `Healing.lua` (healing window), `Consumables.lua` (consumables window), `Options.lua` (options window, minimap button). Lua 5.0 for 1.12, feature checks for 1.14. |
| `LogForge/` | `logforge.js` (fights, realm, enrichment), `convert112.js` (1.12 → modern format), `tables112.js` (generated names → ids), `LogForge.src.html` (page). `LogForge.html` is built by `python3 tools/build_logforge.py`. |
| `docs/` | [Addon data format](docs/FORMAT.md), [notes on Warcraft Logs](docs/WCL-NOTES.md). |
| `tests/` | `python tests/rs_sim.py` runs the addon on a stubbed WoW API as both clients (`pip install lupa`); `node tests/logforge.test.js`, `node tests/convert112.test.js`. |
| `tools/` | `package.py` builds the release files into `dist/`; `build_tables112.py` regenerates `tables112.js`. |

Bug reports are welcome. Please never attach real combat logs or SavedVariables with other players' names to a
public issue: anonymise them first or describe the problem.

## License

MIT, see [LICENSE](LICENSE).
