# Raidtrace data format (v6)

Saved in `WTF/Account/<ACCOUNT>/SavedVariables/Raidtrace.lua` as `RaidtraceDB`, written by the game only on
`/reload`, logout or exit. The last 30 sessions are kept.

`RaidtraceDB.sessions[i] = {v, zone, kind, char, realm, start, stop, t0, raid, client, ev = {...}}`

`client` is `"1.12"` or `"1.14"`. Every event in `ev` is one string `time|KIND|a|b|c`, where `time` is Unix seconds
with 0.1 s precision (from `time()` + `GetTime()`).

| Kind | Fields | When |
|---|---|---|
| ZONE | zone | session start / zone change |
| ROSTER | why, `name:class,group,online,dead;…` | at entry and at every boss pull |
| JOIN / CHANGE / LEAVE | name, `class,group,online,dead` | roster changes |
| PET | owner, pet name (`-` = gone) | pet changes |
| AURAS | name, `aura;aura;…`, why | a player's full buff list: `first` (first sight), `back` (back in sight), `pull` (every boss pull), `dead`. `?` = out of sight at the pull |
| AURA | name, `+` or `-`, aura | a buff gained or faded, while the player is in sight |
| SEEN | name, `0` | the player went out of sight: nothing is known until the next AURAS |
| COMBAT / COMBAT_END | – | the group enters / leaves combat (3 s idle ends it) |
| PULL | boss, % | a boss (worldboss or level -1) is engaged |
| ORDER | `name,name,…` | at each pull: player order used by SNAP |
| HP | boss, % | boss health, every 0.5 s (v5: 1 s) while it changes; 0 on death |
| MOB | name, % | the most-targeted non-boss mob |
| TGT | boss, target | the boss's target changes |
| SNAP | `hp%,…`, `mana%,…` | in boss fights every 1 s (option: 0.5 / 1 / 2 s; v5: 2 s), in ORDER order; `x` = offline, empty mana = rage/energy |
| H | caster, target, spell, amount, over, est, flags | every heal by a group member (option `heals`, on by default). `over` = overheal, empty when unknown (target outside the group: the game gives its health in percent only). 1.12: measured from the target's health before the heal; 1.14: the combat log's own, and `est` = the addon's estimate next to it. flags: `c` critical, `p` a tick of a heal over time |
| HEALS | boss, `name:amount:over:unknown;…` | at the end of each boss fight: the fight's healing per healer, biggest first; `unknown` = healing whose overheal is unknown |
| END | boss, % | the fight ends |
| LOOT, YELL, EMOTE, SAY, SYS | text (YELL/EMOTE/SAY: speaker, text) | loot, creature speech, system messages (rolls) |
| WARN, LEAD | speaker, text | players' raid warnings and raid-leader chat, **only with the option `chat`** |
| STOP / LOGOUT | why | session ends |

## Auras

- On 1.14 an aura is `Name@spellId` (`Flask of the Titans@17626`). On 1.12 it is the name only, read from the buff
  tooltip (1.12's `UnitBuff` returns textures only); a texture path is written if the tooltip is empty.
- Each group member is rescanned about every 3 s, a few per frame. Changes shorter than that can be missed; the pull
  snapshot is exact for everyone in sight.
- Out of sight is not a fade: a player who leaves sight gets `SEEN|name|0`, and the next `AURAS …|back` is their full
  list again. Buffs gained and lost while away are unknown.

## Session fields (v6)

Besides `ev`, a session keeps `heal` (the session's healing per healer: `{amount, over, unknown, heals, sp = {spell =
{amount, over, unknown, heals}}}`) and `lastFight` (`boss`, `start`, `len`, `pct`, `heal` of the last boss fight), for
the healing window after a UI reload. Options live in `RaidtraceDB.opt` (`heals`, `summary`, `autosave`, `chat`,
`markers`, `minimap`, `minimapAngle`, `snap`); a missing key means the default.
