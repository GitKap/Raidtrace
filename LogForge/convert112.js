// LogForge 1.12: turns a 1.12 text combat log ("Bob's Fireball hits Lucifron for 500 Fire damage.") into the
// modern format the 1.14 client writes (COMBAT_LOG_VERSION 9), so the rest of LogForge and Warcraft Logs can read it.
// Names have no ids in 1.12: units get stable made-up GUIDs (creatures carry their real NPC id when the name is
// known), spells get the id of a spell with the same name. Pure functions, no I/O.
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory(require("./tables112.js"));
  else root.LogForge112 = factory(root.LogForgeTables112);
})(this, function (TABLES) {
  "use strict";

  // Every combat-log template of the 1.12 English client (GlobalStrings), with the role of each placeholder:
  // S source, D destination, P spell, A amount, K school, W power type, X extra (stack count, fail reason).
  // "|S=ME" etc. fill a role with the log's author; "|S=D" copies another role. Crits end in "!".
  const TEMPLATES = `
SWING_DAMAGE|S D A|%s hits %s for %d.
SWING_DAMAGE!|S D A|%s crits %s for %d.
SWING_DAMAGE|S D A K|%s hits %s for %d %s damage.
SWING_DAMAGE!|S D A K|%s crits %s for %d %s damage.
SWING_DAMAGE|S A|%s hits you for %d.|D=ME
SWING_DAMAGE!|S A|%s crits you for %d.|D=ME
SWING_DAMAGE|S A K|%s hits you for %d %s damage.|D=ME
SWING_DAMAGE!|S A K|%s crits you for %d %s damage.|D=ME
SWING_DAMAGE|D A|You hit %s for %d.|S=ME
SWING_DAMAGE!|D A|You crit %s for %d.|S=ME
SWING_DAMAGE|D A K|You hit %s for %d %s damage.|S=ME
SWING_DAMAGE!|D A K|You crit %s for %d %s damage.|S=ME
SPELL_DAMAGE|S P D A|%s's %s hits %s for %d.
SPELL_DAMAGE!|S P D A|%s's %s crits %s for %d.
SPELL_DAMAGE|S P D A K|%s's %s hits %s for %d %s damage.
SPELL_DAMAGE!|S P D A K|%s's %s crits %s for %d %s damage.
SPELL_DAMAGE|S P A|%s's %s hits you for %d.|D=ME
SPELL_DAMAGE!|S P A|%s's %s crits you for %d.|D=ME
SPELL_DAMAGE|S P A K|%s's %s hits you for %d %s damage.|D=ME
SPELL_DAMAGE!|S P A K|%s's %s crits you for %d %s damage.|D=ME
SPELL_DAMAGE|P D A|Your %s hits %s for %d.|S=ME
SPELL_DAMAGE!|P D A|Your %s crits %s for %d.|S=ME
SPELL_DAMAGE|P D A K|Your %s hits %s for %d %s damage.|S=ME
SPELL_DAMAGE!|P D A K|Your %s crits %s for %d %s damage.|S=ME
SPELL_DAMAGE|P A|Your %s hits you for %d.|S=ME|D=ME
SPELL_DAMAGE!|P A|Your %s crits you for %d.|S=ME|D=ME
SPELL_DAMAGE|P A K|Your %s hits you for %d %s damage.|S=ME|D=ME
SPELL_DAMAGE!|P A K|Your %s crits you for %d %s damage.|S=ME|D=ME
SPELL_DAMAGE|S P D A|%s's %s causes %s %d damage.
SPELL_DAMAGE|S P A|%s's %s causes you %d damage.|D=ME
SPELL_DAMAGE|P D A|Your %s causes %s %d damage.|S=ME
SPELL_PERIODIC_DAMAGE|D A K S P|%s suffers %d %s damage from %s's %s.
SPELL_PERIODIC_DAMAGE|A K S P|You suffer %d %s damage from %s's %s.|D=ME
SPELL_PERIODIC_DAMAGE|D A K P|%s suffers %d %s damage from your %s.|S=ME
SPELL_PERIODIC_DAMAGE|A K P|You suffer %d %s damage from your %s.|S=ME|D=ME
DAMAGE_SHIELD|S A K D|%s reflects %d %s damage to %s.
DAMAGE_SHIELD|S A K|%s reflects %d %s damage to you.|D=ME
DAMAGE_SHIELD|A K D|You reflect %d %s damage to %s.|S=ME
SPELL_HEAL|S P D A|%s's %s heals %s for %d.
SPELL_HEAL!|S P D A|%s's %s critically heals %s for %d.
SPELL_HEAL|S P A|%s's %s heals you for %d.|D=ME
SPELL_HEAL!|S P A|%s's %s critically heals you for %d.|D=ME
SPELL_HEAL|P D A|Your %s heals %s for %d.|S=ME
SPELL_HEAL!|P D A|Your %s critically heals %s for %d.|S=ME
SPELL_HEAL|P A|Your %s heals you for %d.|S=ME|D=ME
SPELL_HEAL!|P A|Your %s critically heals you for %d.|S=ME|D=ME
SPELL_PERIODIC_HEAL|D A S P|%s gains %d health from %s's %s.
SPELL_PERIODIC_HEAL|A S P|You gain %d health from %s's %s.|D=ME
SPELL_PERIODIC_HEAL|D A P|%s gains %d health from your %s.|S=ME
SPELL_PERIODIC_HEAL|A P|You gain %d health from %s.|S=ME|D=ME
SPELL_PERIODIC_HEAL|D A P|%s gains %d health from %s.|S=D
SPELL_ENERGIZE|D A W S P|%s gains %d %s from %s's %s.
SPELL_ENERGIZE|A W S P|You gain %d %s from %s's %s.|D=ME
SPELL_ENERGIZE|D A W P|%s gains %d %s from %s.|S=D
SPELL_ENERGIZE|A W P|You gain %d %s from %s.|S=ME|D=ME
SPELL_DRAIN|S P A W D|%s's %s drains %d %s from %s.
SPELL_DRAIN|S P A W|%s's %s drains %d %s from you.|D=ME
SPELL_DRAIN|P A W D|Your %s drains %d %s from %s.|S=ME
SPELL_DRAIN|S P A W D|%s's %s drains %d %s from %s. %*
SPELL_DRAIN|S P A W|%s's %s drains %d %s from you. %*|D=ME
SPELL_DRAIN|P A W D|Your %s drains %d %s from %s. %*|S=ME
SPELL_AURA_APPLIED+|D P|%s gains %s.
SPELL_AURA_APPLIED-|D P|%s is afflicted by %s.
SPELL_AURA_APPLIED+|P|You gain %s.|D=ME
SPELL_AURA_APPLIED-|P|You are afflicted by %s.|D=ME
SPELL_AURA_APPLIED+|D P X|%s gains %s (%d).
SPELL_AURA_APPLIED-|D P X|%s is afflicted by %s (%d).
SPELL_AURA_APPLIED+|P X|You gain %s (%d).|D=ME
SPELL_AURA_APPLIED-|P X|You are afflicted by %s (%d).|D=ME
SPELL_AURA_REMOVED|P D|%s fades from %s.
SPELL_AURA_REMOVED|P|%s fades from you.|D=ME
SPELL_AURA_REMOVED|D P|%s's %s is removed.
SPELL_AURA_REMOVED|P|Your %s is removed.|D=ME
UNIT_DIED|D|%s dies.
UNIT_DIED|D|%s is destroyed.
UNIT_DIED|D|You die.|D=ME
UNIT_DIED|D|%s dies, %*
PARTY_KILL|D S|%s is slain by %s!
PARTY_KILL|D|You have slain %s!|S=ME
SPELL_INSTAKILL|D P|%s is killed by %s.
SPELL_INSTAKILL|P|You are killed by %s.|D=ME
SPELL_CAST_SUCCESS|S P|%s casts %s.
SPELL_CAST_SUCCESS|S P D|%s casts %s on %s.
SPELL_CAST_SUCCESS|S P|%s casts %s on you.|D=ME
SPELL_CAST_SUCCESS|P|You cast %s.|S=ME
SPELL_CAST_SUCCESS|P D|You cast %s on %s.|S=ME
SPELL_CAST_SUCCESS|S P|%s performs %s.
SPELL_CAST_SUCCESS|S P D|%s performs %s on %s.
SPELL_CAST_SUCCESS|S P|%s performs %s on you.|D=ME
SPELL_CAST_SUCCESS|P|You perform %s.|S=ME
SPELL_CAST_SUCCESS|P D|You perform %s on %s.|S=ME
SPELL_CAST_START|S P|%s begins to cast %s.
SPELL_CAST_START|P|You begin to cast %s.|S=ME
SPELL_CAST_START|S P|%s begins to perform %s.
SPELL_CAST_START|P|You begin to perform %s.|S=ME
SPELL_CAST_FAILED|S P X|%s fails to cast %s: %s.
SPELL_CAST_FAILED|P X|You fail to cast %s: %s.|S=ME
SPELL_CAST_FAILED|S P X|%s fails to perform %s: %s.
SPELL_CAST_FAILED|P X|You fail to perform %s: %s.|S=ME
SPELL_EXTRA_ATTACKS|S A P|%s gains %d extra attacks through %s.|D=S
SPELL_EXTRA_ATTACKS|S A P|%s gains %d extra attack through %s.|D=S
SPELL_EXTRA_ATTACKS|A P|You gain %d extra attacks through %s.|S=ME|D=ME
SPELL_EXTRA_ATTACKS|A P|You gain %d extra attack through %s.|S=ME|D=ME
SPELL_INTERRUPT|S D P|%s interrupts %s's %s.
SPELL_INTERRUPT|S P|%s interrupts your %s.|D=ME
SPELL_INTERRUPT|D P|You interrupt %s's %s.|S=ME
SWING_MISSED:MISS|S D|%s misses %s.
SWING_MISSED:MISS|S|%s misses you.|D=ME
SWING_MISSED:MISS|D|You miss %s.|S=ME
SWING_MISSED:ABSORB|S D|%s attacks. %s absorbs all the damage.
SWING_MISSED:ABSORB|S|%s attacks. You absorb all the damage.|D=ME
SWING_MISSED:ABSORB|D|You attack. %s absorbs all the damage.|S=ME
SWING_MISSED:BLOCK|S D|%s attacks. %s blocks.
SWING_MISSED:BLOCK|S|%s attacks. You block.|D=ME
SWING_MISSED:BLOCK|D|You attack. %s blocks.|S=ME
SWING_MISSED:DEFLECT|S D|%s attacks. %s deflects.
SWING_MISSED:DEFLECT|S|%s attacks. You deflect.|D=ME
SWING_MISSED:DEFLECT|D|You attack. %s deflects.|S=ME
SWING_MISSED:DODGE|S D|%s attacks. %s dodges.
SWING_MISSED:DODGE|S|%s attacks. You dodge.|D=ME
SWING_MISSED:DODGE|D|You attack. %s dodges.|S=ME
SWING_MISSED:EVADE|S D|%s attacks. %s evades.
SWING_MISSED:EVADE|S|%s attacks. You evade.|D=ME
SWING_MISSED:EVADE|D|You attack. %s evades.|S=ME
SWING_MISSED:IMMUNE|S D|%s attacks but %s is immune.
SWING_MISSED:IMMUNE|S|%s attacks but you are immune.|D=ME
SWING_MISSED:IMMUNE|D|You attack but %s is immune.|S=ME
SWING_MISSED:IMMUNE|S D|%s hits %s, who is  immune.
SWING_MISSED:IMMUNE|S|%s hits you, but you are immune.|D=ME
SWING_MISSED:IMMUNE|D|You hit %s, who is immune.|S=ME
SWING_MISSED:IMMUNE|D S K|%s is immune to %s's %s damage.
SWING_MISSED:IMMUNE|S K|You are immune to %s's %s damage.|D=ME
SWING_MISSED:IMMUNE|D K|%s is immune to your %s damage.|S=ME
SWING_MISSED:PARRY|S D|%s attacks. %s parries.
SWING_MISSED:PARRY|S|%s attacks. You parry.|D=ME
SWING_MISSED:PARRY|D|You attack. %s parries.|S=ME
SWING_MISSED:RESIST|S D|%s attacks. %s resists all the damage.
SWING_MISSED:RESIST|S|%s attacks. You resist all the damage.|D=ME
SWING_MISSED:RESIST|D|You attack. %s resists all the damage.|S=ME
SPELL_MISSED:MISS|S P D|%s's %s missed %s.
SPELL_MISSED:MISS|S P|%s's %s misses you.|D=ME
SPELL_MISSED:MISS|P D|Your %s missed %s.|S=ME
SPELL_MISSED:MISS|P|Your %s misses you.|S=ME|D=ME
SPELL_MISSED:RESIST|S P D|%s's %s was resisted by %s.
SPELL_MISSED:RESIST|S P|%s's %s was resisted.|D=ME
SPELL_MISSED:RESIST|P D|Your %s was resisted by %s.|S=ME
SPELL_MISSED:RESIST|P|You resisted your %s.|S=ME|D=ME
SPELL_MISSED:DODGE|S P D|%s's %s was dodged by %s.
SPELL_MISSED:DODGE|S P|%s's %s was dodged.|D=ME
SPELL_MISSED:DODGE|P D|Your %s was dodged by %s.|S=ME
SPELL_MISSED:PARRY|S P D|%s's %s was parried by %s.
SPELL_MISSED:PARRY|S P|%s's %s was parried.|D=ME
SPELL_MISSED:PARRY|P D|Your %s is parried by %s.|S=ME
SPELL_MISSED:BLOCK|S P D|%s's %s was blocked by %s.
SPELL_MISSED:BLOCK|S P|%s's %s was blocked.|D=ME
SPELL_MISSED:BLOCK|P D|Your %s was blocked by %s.|S=ME
SPELL_MISSED:EVADE|S P D|%s's %s was evaded by %s.
SPELL_MISSED:EVADE|S P|%s's %s was evaded.|D=ME
SPELL_MISSED:EVADE|P D|Your %s was evaded by %s.|S=ME
SPELL_MISSED:DEFLECT|S P D|%s's %s was deflected by %s.
SPELL_MISSED:DEFLECT|S P|%s's %s was deflected.|D=ME
SPELL_MISSED:DEFLECT|P D|Your %s was deflected by %s.|S=ME
SPELL_MISSED:ABSORB|S P D|%s's %s is absorbed by %s.
SPELL_MISSED:ABSORB|S P|You absorb %s's %s.|D=ME
SPELL_MISSED:ABSORB|P D|Your %s is absorbed by %s.|S=ME
SPELL_MISSED:ABSORB|P|You absorb your %s.|S=ME|D=ME
SPELL_MISSED:REFLECT|S P D|%s's %s is reflected back by %s.
SPELL_MISSED:REFLECT|S P|You reflect %s's %s.|D=ME
SPELL_MISSED:REFLECT|P D|Your %s is reflected back by %s.|S=ME
SPELL_MISSED:IMMUNE|S P D|%s's %s fails. %s is immune.
SPELL_MISSED:IMMUNE|S P|%s's %s failed. You are immune.|D=ME
SPELL_MISSED:IMMUNE|P D|Your %s failed. %s is immune.|S=ME
SPELL_MISSED:IMMUNE|D S P|%s is immune to %s's %s.
SPELL_MISSED:IMMUNE|S P|You are immune to %s's %s.|D=ME
SPELL_MISSED:IMMUNE|D P|%s is immune to your %s.|S=ME
SPELL_MISSED:IMMUNE|P|You are immune to your %s.|S=ME|D=ME
SPELL_MISSED:RESIST|D S P|%s resists %s's %s.
SPELL_MISSED:RESIST|S P|You resist %s's %s.|D=ME
SPELL_MISSED:RESIST|D P|%s resists your %s.|S=ME
ENVIRONMENTAL_DAMAGE:Drowning|D A|%s is drowning and loses %d health.
ENVIRONMENTAL_DAMAGE:Drowning|A|You are drowning and lose %d health.|D=ME
ENVIRONMENTAL_DAMAGE:Falling|D A|%s falls and loses %d health.
ENVIRONMENTAL_DAMAGE:Falling|A|You fall and lose %d health.|D=ME
ENVIRONMENTAL_DAMAGE:Fatigue|D A|%s is exhausted and loses %d health.
ENVIRONMENTAL_DAMAGE:Fatigue|A|You are exhausted and lose %d health.|D=ME
ENVIRONMENTAL_DAMAGE:Fire|D A|%s suffers %d points of fire damage.
ENVIRONMENTAL_DAMAGE:Fire|A|You suffer %d points of fire damage.|D=ME
ENVIRONMENTAL_DAMAGE:Lava|D A|%s loses %d health for swimming in lava.
ENVIRONMENTAL_DAMAGE:Lava|A|You lose %d health for swimming in lava.|D=ME
ENVIRONMENTAL_DAMAGE:Slime|D A|%s loses %d health for swimming in slime.
ENVIRONMENTAL_DAMAGE:Slime|A|You lose %d health for swimming in slime.|D=ME
IGNORE||%s casts %s on %s's %s.
IGNORE||%s casts %s on your %s.
IGNORE||You cast %s on %s's %s.
IGNORE||You cast %s on your %s.
IGNORE||%s has faded from %s's %s.
IGNORE||%s has faded from your %s.
IGNORE||%s fails to dispel %s's %s.
IGNORE||%s fails to dispel your %s.
IGNORE||You fail to dispel %s's %s.
IGNORE||%s casts %s on %s: %*
IGNORE||%s casts %s on you: %*
IGNORE||You cast %s on %s: %*
IGNORE||%s replaces %s with %s.
IGNORE||%s's %s is dismissed.
IGNORE||%s's %s loses %d happiness.
IGNORE||%s's pet begins eating a %s.
IGNORE||Your pet begins eating the %s.
IGNORE||%s gains %d experience.
IGNORE||You gain %d experience.%*
IGNORE||You have been awarded %d honor points.
IGNORE||%s creates %s.
IGNORE||You create %s.
IGNORE||Your %s reputation has %*
`;

  const SCHOOL = { Physical: 0x1, Holy: 0x2, Fire: 0x4, Nature: 0x8, Frost: 0x10, Shadow: 0x20, Arcane: 0x40 };
  const POWER = { Mana: 0, Rage: 1, Focus: 2, Energy: 3, Happiness: 4, health: -2, Health: -2 };
  const RANGED = new Set(["Auto Shot", "Shoot", "Shoot Bow", "Shoot Gun", "Shoot Crossbow", "Throw"]);
  const INTERRUPTS = new Set(["Kick", "Pummel", "Shield Bash", "Earth Shock", "Counterspell", "Feral Charge"]);
  const PET_SPELLS = new Set(["Bite", "Claw", "Growl", "Furious Howl", "Screech", "Firebolt", "Lash of Pain", "Torment",
    "Suffering", "Consume Shadows", "Fire Shield", "Phase Shift", "Soothing Kiss", "Seduction", "Intercept", "Dash",
    "Prowl", "Cower", "Charge", "Dive", "Spell Lock", "Devour Magic", "Tainted Blood", "Sacrifice", "Scorpid Poison"]);
  const NIL = "0000000000000000,nil,0x80000000,0x80000000";
  const GUARDIAN = / (Trap|Totem)( [IVX]+)?$|^Servant of (Weldon|Alexi) Barov$/;
  const ADV = "0000000000000000,0000000000000000,0,0,0,0,0,-1,0,0,0,0.00,0.00,0,0.0000,0";
  const TRAILER = /(?: \((\d+) (resisted|absorbed|blocked)\)| \((glancing|crushing)\))+$/;
  const LINE112 = /^(\d{1,2}\/\d{1,2} \d{1,2}:\d{2}:\d{2}\.\d{3})  (.*)$/;

  // full absorbs carry the amount and a crit flag, resists and blocks the amount: 1.12 gives neither, so 0
  const missTail = m => m === "ABSORB" ? "ABSORB,nil,0,0" : (m === "RESIST" || m === "BLOCK") ? m + ",nil,0" : m + ",nil";
  const esc = s => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const templates = TEMPLATES.trim().split("\n").map(row => {
    const [kind, roles, fmt, ...fill] = row.split("|");
    let src = "^";
    for (const part of fmt.split(/(%s|%d|%\*)/)) {
      src += part === "%s" ? "(.+?)" : part === "%d" ? "(\\d+)" : part === "%*" ? ".*" : esc(part);
    }
    const lit = fmt.split(/%s|%d|%\*/).sort((a, b) => b.length - a.length)[0];
    const [ev, extra] = kind.split(":");
    return {
      ev: ev.replace(/[!+-]$/, ""), crit: ev.endsWith("!"), aura: ev.endsWith("+") ? "BUFF" : ev.endsWith("-") ? "DEBUFF" : null,
      miss: extra || null, roles: roles ? roles.split(" ") : [], re: new RegExp(src + "$"), lit,
      fill: Object.fromEntries(fill.map(f => f.split("="))), score: fmt.replace(/%s|%d|%\*/g, "").length,
    };
  }).sort((a, b) => b.score - a.score);

  // stable 32-bit hash for made-up ids
  function fnv(s) {
    let h = 0x811c9dc5;
    for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 0x01000193) >>> 0; }
    return h >>> 0;
  }
  const hex = (n, w) => n.toString(16).toUpperCase().padStart(w, "0").slice(-w);

  // one line body -> { t: template, v: {S, D, P, A, K, W, X}, trail } or null
  function match(body, me) {
    let trail = null;
    const tm = TRAILER.exec(body);
    if (tm) { trail = tm[0]; body = body.slice(0, tm.index); }
    for (const t of templates) {
      if (t.lit && !body.includes(t.lit)) continue;
      const m = t.re.exec(body);
      if (!m) continue;
      const v = {};
      t.roles.forEach((r, i) => { v[r] = m[i + 1]; });
      for (const [k, w] of Object.entries(t.fill)) v[k] = w === "ME" ? me : v[w];
      return { t, v, trail };
    }
    return null;
  }

  function trailerFields(trail) {
    const out = { resisted: 0, absorbed: 0, blocked: 0, glancing: false, crushing: false };
    if (!trail) return out;
    for (const m of trail.matchAll(/\((\d+) (resisted|absorbed|blocked)\)|\((glancing|crushing)\)/g)) {
      if (m[2]) out[m[2]] += parseInt(m[1], 10);
      else out[m[3]] = true;
    }
    return out;
  }

  // opts: { me: author's name (the "You" of the log), raidscribe: parsed SavedVariables (roster, pets) }
  function convert112(text, opts) {
    opts = opts || {};
    const eol = "\r\n";   // what the 1.14 client writes, whatever the 1.12 file had
    const lines = (text.charCodeAt(0) === 0xfeff ? text.slice(1) : text).split(/\r?\n/);
    const spells = (TABLES && TABLES.spells) || {}, npcs = (TABLES && TABLES.npcs) || {};

    // who is who: RaidScribe's roster and pets beat guessing
    const players = new Set(), petOwner = new Map();
    const db = opts.raidscribe && (opts.raidscribe.RaidtraceDB || opts.raidscribe.RaidScribeDB);
    const sessions = db && db.sessions;
    // overheal: Raidtrace (v6+) writes every heal with its overheal ("H" lines); the 1.12 log has none.
    // key caster|target|spell|amount -> [{ sec (local time of day), over, used }]
    const overheal = new Map();
    let healsSeen = 0, overFilled = 0;
    let me = opts.me || null;
    for (const s of sessions ? (Array.isArray(sessions) ? sessions : Object.values(sessions)) : []) {
      if (!me && s.char) me = s.char;
      for (const raw of s.ev || []) {
        const p = String(raw).split("|");
        if (p[1] === "ROSTER") for (const e of (p[3] || "").split(";")) { const n = e.split(":")[0]; if (n) players.add(n); }
        else if (p[1] === "JOIN") players.add(p[2]);
        else if (p[1] === "PET" && p[3] && p[3] !== "-") petOwner.set(p[3], p[2]);
        else if (p[1] === "H" && p[6] !== undefined && p[6] !== "") {
          const d = new Date(parseFloat(p[0]) * 1000);
          const key = `${p[2]}|${p[3]}|${p[4]}|${p[5]}`;
          if (!overheal.has(key)) overheal.set(key, []);
          overheal.get(key).push({ sec: d.getHours() * 3600 + d.getMinutes() * 60 + d.getSeconds() + d.getMilliseconds() / 1000,
            over: parseInt(p[6], 10), used: false });
        }
      }
    }
    me = me || "Me";
    players.add(me);
    let stats_overheal = null;
    // the heal's overheal from the addon's record: same caster, target, spell and amount within 3 s (the log's clock
    // and the addon's are the same machine's); 0 when the addon has none (target outside the group, no data)
    function overhealOf(ts, v) {
      const L = overheal.get(`${v.S}|${v.D}|${v.P}|${v.A}`);
      if (!L) return 0;
      const m = /(\d+):(\d+):(\d+)(?:\.(\d+))?/.exec(ts);
      if (!m) return 0;
      const sec = +m[1] * 3600 + +m[2] * 60 + +m[3] + (m[4] ? +("0." + m[4]) : 0);
      let best = null, bd = 3;
      for (const e of L) {
        if (e.used) continue;
        let d = Math.abs(e.sec - sec);
        if (d > 43200) d = 86400 - d;   // across midnight
        if (d <= bd) { best = e; bd = d; }
      }
      if (!best) return 0;
      best.used = true;
      overFilled++;
      return Math.min(best.over, v.A);
    }
    // not real pets: an unnamed one, a player's own name, a mind-controlled creature (it would turn every
    // mob of that name into a pet for the whole night)
    for (const [pet, owner] of [...petOwner]) {
      if (pet === "Unknown" || pet === owner || players.has(pet) || (npcs[pet] !== undefined && /\s/.test(pet))) petOwner.delete(pet);
    }

    // first pass: match every line, learn names
    const parsed = [];
    const unknown = new Map();
    let ignored = 0;
    const actsPet = new Map();   // name -> [pet-only spells, other spells]
    for (const l of lines) {
      const m = LINE112.exec(l);
      if (!m) { parsed.push(null); continue; }
      const r = match(m[2], me);
      if (!r) {
        const key = m[2].replace(/\d+/g, "N").slice(0, 80);
        unknown.set(key, (unknown.get(key) || 0) + 1);
        parsed.push(null);
        continue;
      }
      if (r.t.ev === "IGNORE") { ignored++; parsed.push(null); continue; }
      // "Alzzin's Minion hits X" read as Alzzin casting "Minion": a creature with "'s" in its name
      if (r.v.S && r.v.P && npcs[r.v.S + "'s " + r.v.P] !== undefined && r.t.ev === "SPELL_DAMAGE") {
        r.v.S = r.v.S + "'s " + r.v.P; delete r.v.P;
        r.t = Object.assign({}, r.t, { ev: "SWING_DAMAGE" });
      }
      parsed.push({ ts: m[1], ...r });
      if (r.v.S && r.v.P) {
        const a = actsPet.get(r.v.S) || [0, 0];
        a[PET_SPELLS.has(r.v.P) ? 0 : 1]++;
        actsPet.set(r.v.S, a);
      }
    }

    // units
    const guids = new Map(), spawn = new Map(), used = new Set();
    let spawnSeq = 0;
    const summoned = new Set();
    function kindOf(name) {
      if (players.has(name)) return "player";
      if (petOwner.has(name)) return "pet";
      if (npcs[name] !== undefined) return "npc";
      const a = actsPet.get(name);
      if (a && a[0] && !a[1]) return "pet";
      return /\s/.test(name) ? "npc" : "player";   // unknown one-word names are most likely players
    }
    function unit(name) {
      if (!name || name === "Unknown") return NIL;
      const k = kindOf(name);
      let g;
      if (k === "npc") {
        if (!spawn.has(name)) spawn.set(name, ++spawnSeq);
        const id = npcs[name] !== undefined ? npcs[name] : 900000 + (fnv(name) % 90000);
        g = `Creature-0-1-0-0-${id}-${hex(spawn.get(name), 10)}`;
        // traps, totems and trinket summons fight for the raid: friendly guardians, not enemies to make fights of
        return `${g},"${name}",${GUARDIAN.test(name) ? "0x2114" : "0x10a48"},0x0`;
      }
      if (!guids.has(name)) {
        let h = fnv(name);
        while (used.has(h)) h = (h + 1) >>> 0;
        used.add(h);
        guids.set(name, k === "pet" ? `Pet-0-1-0-0-256-${hex(h, 10)}` : `Player-1-${hex(h, 8)}`);   // 256: as the proxy writes pets
      }
      g = guids.get(name);
      if (k === "pet") return `${g},"${name}",0x1114,0x0`;
      return `${g},"${name}-",${name === me ? "0x511" : "0x514"},0x0`;
    }
    // a dead mob's name belongs to the next one of that name; a boss keeps its guid (its dots tick on after death)
    const bossNpcs = new Set(opts.bossNpcs || []);
    const died = name => { if (kindOf(name) === "npc" && spawn.has(name) && !bossNpcs.has(npcs[name])) spawn.set(name, ++spawnSeq); };
    // ids a real client used beat the database's guess; auras have their own (Bloodthirst's buff is not the attack)
    const real = k => (TABLES && TABLES[k]) || {};
    const REAL = { auras_p: real("auras_p"), auras_n: real("auras_n"), seen_p: real("seen_p"), seen_n: real("seen_n") };
    function spell(name, aura, caster) {
      const side = caster && kindOf(caster) !== "npc" ? "p" : "n";
      const s = (aura && REAL["auras_" + side][name]) || REAL["seen_" + side][name] || spells[name];
      if (s) return `${s[0]},"${name}",0x${s[1].toString(16)}`;
      return `${800000 + (fnv(name) % 100000)},"${name}",0x1`;
    }
    const school = (k, p) => (k && SCHOOL[k]) || (p && spells[p] ? spells[p][1] : 1);

    // second pass: write
    const out = ["COMBAT_LOG_VERSION,9,ADVANCED_LOG_ENABLED,1,BUILD_VERSION,1.14.2,PROJECT_ID,2"];
    const auraKind = new Map();   // dst|spell -> BUFF/DEBUFF
    const lastCast = new Map();   // src -> [t-string, spell]
    let first = null, written = 0;
    for (const r of parsed) {
      if (!r) continue;
      const { t, v } = r;
      if (!first) { first = r.ts; out[0] = r.ts + "  " + out[0]; }
      // pets appear with a summon from their owner, which links them in Warcraft Logs
      for (const who of [v.S, v.D]) {
        if (who && !summoned.has(who) && petOwner.has(who)) {
          summoned.add(who);
          out.push(`${r.ts}  SPELL_SUMMON,${unit(petOwner.get(who))},${unit(who)},883,"Call Pet",0x1`);
        }
      }
      const tr = trailerFields(r.trail);
      const dmgTail = (a, sch) => `${ADV},${a},${a},-1,${sch},${tr.resisted},${tr.blocked},${tr.absorbed},${t.crit ? 1 : "nil"},${tr.glancing ? 1 : "nil"},${tr.crushing ? 1 : "nil"}`;
      let line = null;
      switch (t.ev) {
        case "SWING_DAMAGE":
          line = `SWING_DAMAGE,${unit(v.S)},${unit(v.D)},${dmgTail(v.A, school(v.K))}`; break;
        case "SPELL_DAMAGE": case "SPELL_PERIODIC_DAMAGE": {
          const ev = t.ev === "SPELL_DAMAGE" && RANGED.has(v.P) ? "RANGE_DAMAGE" : t.ev;
          line = `${ev},${unit(v.S)},${unit(v.D)},${spell(v.P, false, v.S)},${dmgTail(v.A, school(v.K, v.P))}`; break;
        }
        case "DAMAGE_SHIELD": {
          const p = { Nature: "Thorns", Holy: "Retribution Aura", Fire: "Fire Shield", Shadow: "Shadow Shield" }[v.K] || "Damage Shield";
          line = `DAMAGE_SHIELD,${unit(v.S)},${unit(v.D)},${spell(p)},${dmgTail(v.A, school(v.K))}`; break;
        }
        case "SPELL_HEAL": case "SPELL_PERIODIC_HEAL": {
          healsSeen++;
          const over = overhealOf(r.ts, v);
          line = `${t.ev},${unit(v.S)},${unit(v.D)},${spell(v.P, false, v.S)},${ADV},${v.A},${v.A},${over},${tr.absorbed},${t.crit ? 1 : "nil"}`; break;
        }
        case "SPELL_ENERGIZE": {
          if (v.W === "Happiness") break;   // pet happiness: no such resource in the newer format (4 = combo points)
          const pt = POWER[v.W] !== undefined ? POWER[v.W] : 0;
          if (pt === -2) { line = `SPELL_PERIODIC_HEAL,${unit(v.S)},${unit(v.D)},${spell(v.P, false, v.S)},${ADV},${v.A},${v.A},0,0,nil`; break; }
          const ev = auraKind.has(v.D + "|" + v.P) ? "SPELL_PERIODIC_ENERGIZE" : "SPELL_ENERGIZE";
          line = `${ev},${unit(v.S)},${unit(v.D)},${spell(v.P, false, v.S)},${ADV},${v.A}.0000,0.0000,${pt},0`; break;
        }
        case "SPELL_DRAIN":
          line = `SPELL_DRAIN,${unit(v.S)},${unit(v.D)},${spell(v.P, false, v.S)},${ADV},${v.A},${POWER[v.W] || 0},0,0`; break;
        case "SPELL_AURA_APPLIED": {
          auraKind.set(v.D + "|" + v.P, t.aura);
          // the 1.12 log never names the caster: for buffs the target stands in (right for consumables and
          // self-buffs), debuffs get no source
          const dose = v.X && parseInt(v.X, 10) > 1;
          const src = t.aura === "BUFF" ? unit(v.D) : NIL;
          line = `${dose ? "SPELL_AURA_APPLIED_DOSE" : "SPELL_AURA_APPLIED"},${src},${unit(v.D)},${spell(v.P, true, t.aura === "BUFF" ? v.D : v.S || v.D)},${t.aura}` + (dose ? `,${v.X}` : "");
          break;
        }
        case "SPELL_AURA_REMOVED": {
          const k = auraKind.get(v.D + "|" + v.P) || "BUFF";
          auraKind.delete(v.D + "|" + v.P);
          line = `SPELL_AURA_REMOVED,${k === "BUFF" ? unit(v.D) : NIL},${unit(v.D)},${spell(v.P, true, k === "BUFF" ? v.D : null)},${k}`; break;
        }
        case "UNIT_DIED":
          line = `UNIT_DIED,${NIL},${unit(v.D)}`; break;
        case "PARTY_KILL":
          line = `PARTY_KILL,${unit(v.S)},${unit(v.D)}`; break;
        case "SPELL_INSTAKILL":
          // the 1.14 client names the victim as both source and target (Demonic Sacrifice, Elemental Fire)
          line = `SPELL_INSTAKILL,${unit(v.D)},${unit(v.D)},${spell(v.P, false, v.S)}`; break;
        case "SPELL_CAST_SUCCESS":
          lastCast.set(v.S, [r.ts, v.P]);
          line = `SPELL_CAST_SUCCESS,${unit(v.S)},${v.D ? unit(v.D) : NIL},${spell(v.P, false, v.S)},${ADV}`; break;
        case "SPELL_CAST_START":
          line = `SPELL_CAST_START,${unit(v.S)},${NIL},${spell(v.P, false, v.S)}`; break;
        case "SPELL_CAST_FAILED":
          line = `SPELL_CAST_FAILED,${unit(v.S)},${NIL},${spell(v.P, false, v.S)},"${(v.X || "").replace(/"/g, "")}"`; break;
        case "SPELL_EXTRA_ATTACKS":
          break;   // not written: proxy-made 1.14 logs never have it, so its Warcraft Logs format is unproven
        case "SPELL_INTERRUPT": {
          // the interrupting spell is not in the 1.12 line; take the source's last interrupt-type spell
          const lc = lastCast.get(v.S);
          if (!lc || !INTERRUPTS.has(lc[1])) break;
          line = `SPELL_INTERRUPT,${unit(v.S)},${unit(v.D)},${spell(lc[1])},${spell(v.P, false, v.S)}`; break;
        }
        case "SWING_MISSED":
          line = `SWING_MISSED,${unit(v.S)},${unit(v.D)},${missTail(t.miss)}`; break;
        case "SPELL_MISSED":
          line = `${RANGED.has(v.P) ? "RANGE_MISSED" : "SPELL_MISSED"},${unit(v.S)},${unit(v.D)},${spell(v.P, false, v.S)},${missTail(t.miss)}`; break;
        case "ENVIRONMENTAL_DAMAGE":
          line = `ENVIRONMENTAL_DAMAGE,${NIL},${unit(v.D)},${ADV},${t.miss},${v.A},${v.A},0,${t.miss === "Lava" || t.miss === "Fire" ? 4 : 1},${tr.resisted},${tr.blocked},${tr.absorbed},nil,nil,nil`; break;
      }
      if (line) { out.push(r.ts + "  " + line); written++; }
      if (t.ev === "UNIT_DIED" || t.ev === "PARTY_KILL") died(v.D);
    }
    const total = parsed.length;
    if (overheal.size) stats_overheal = { heals: healsSeen, filled: overFilled };
    const top = [...unknown.entries()].sort((a, b) => b[1] - a[1]).slice(0, 15);
    return {
      text: out.join(eol) + eol,
      me,
      stats: { lines: total, written, ignored, unknown: [...unknown.values()].reduce((a, b) => a + b, 0),
        players: [...guids.keys()].filter(n => kindOf(n) === "player").length, topUnknown: top,
        overheal: stats_overheal },
    };
  }

  return { convert112, match, _templates: templates };
});
