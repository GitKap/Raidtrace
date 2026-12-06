// LogForge core: turns a vanilla-server combat log (+ optional RaidScribe data) into logs that
// Warcraft Logs reads. Pure functions, no I/O: used by LogForge.html in the browser and by the
// Node tests. Nothing here talks to the network.
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.LogForge = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  // ---------- encounters ----------
  // DungeonEncounterID (warcraft.wiki.gg/wiki/DungeonEncounterID), boss NPC ids, adds that keep a fight alive
  const ENCOUNTERS = [
    { id: 663, name: "Lucifron", npc: [12118], adds: [12119] },
    { id: 664, name: "Magmadar", npc: [11982] },
    { id: 665, name: "Gehennas", npc: [12259], adds: [11661] },
    { id: 666, name: "Garr", npc: [12057], adds: [12099] },
    { id: 667, name: "Shazzrah", npc: [12264] },
    { id: 668, name: "Baron Geddon", npc: [12056] },
    { id: 669, name: "Sulfuron Harbinger", npc: [12098], adds: [11662] },
    { id: 670, name: "Golemagg the Incinerator", npc: [11988], adds: [11672] },
    // Majordomo yields instead of dying: the kill is his 8 Flamewaker Healers and Elites dead
    { id: 671, name: "Majordomo Executus", npc: [12018], adds: [11663, 11664], startOnAdds: true, killAdds: 8, timeout: 60 },
    { id: 672, name: "Ragnaros", npc: [11502], adds: [12143], timeout: 45 },
    { id: 1084, name: "Onyxia", npc: [10184], adds: [11262, 12129], timeout: 45 },
    { id: 610, name: "Razorgore the Untamed", npc: [12435], timeout: 60 },
    { id: 611, name: "Vaelastrasz the Corrupt", npc: [13020] },
    { id: 612, name: "Broodlord Lashlayer", npc: [12017] },
    { id: 613, name: "Firemaw", npc: [11983] },
    { id: 614, name: "Ebonroc", npc: [14601] },
    { id: 615, name: "Flamegor", npc: [11981] },
    { id: 616, name: "Chromaggus", npc: [14020] },
    { id: 617, name: "Nefarian", npc: [11583, 10162], timeout: 60 },
  ];
  // the instance each encounter is in, for the ZONE_CHANGE line a 1.14 client writes on zoning in
  const ZONE_OF = id => id === 1084 ? [249, "Onyxia's Lair"] : (id >= 610 && id <= 617) ? [469, "Blackwing Lair"]
    : (id >= 663 && id <= 672) ? [409, "Molten Core"] : null;
  const BY_NAME = {};
  const BY_NPC = {};       // npc id -> { enc, isBoss }
  for (const e of ENCOUNTERS) {
    BY_NAME[e.name] = e;
    for (const n of e.npc) BY_NPC[n] = { enc: e, isBoss: true };
    for (const n of e.adds || []) BY_NPC[n] = { enc: e, isBoss: false };
  }
  BY_NAME["Lord Victor Nefarius"] = BY_NAME["Nefarian"];

  // ---------- buffs ----------
  // Known durations (seconds). Anything else is assumed to last at most MAX_AGE after it was applied.
  const DURATION = {
    17626: 7200, 17627: 7200, 17628: 7200, 17629: 7200,   // flasks
    17538: 3600, 11405: 3600, 17539: 3600, 11390: 3600, 11474: 3600, 11406: 3600, 26276: 3600, // elixirs
    16323: 1800, 16329: 1800, 16321: 1200, 16326: 1200,   // juju might/power, ...
    10938: 1800, 21564: 3600, 9885: 1800, 21850: 3600, 10157: 1800, 23028: 3600,
    25898: 900, 25899: 900, 25916: 900, 25918: 900, 25782: 900, 25890: 900, 25895: 900,
  };
  const PULL_LATE = 15;   // s: a player first seen this long after the pull still counts as seen at it
  const MAX_AGE = 7200;
  const KEEP_ON_DEATH = { 17626: 1, 17627: 1, 17628: 1, 17629: 1 };   // flasks persist through death

  // ---------- log lines ----------
  // "11/29 19:11:54.278  SPELL_DAMAGE,..."; times are the client's local clock
  const LINE = /^(\d{1,2})\/(\d{1,2}) (\d{1,2}):(\d{2}):(\d{2})\.(\d{3})  ([A-Z_]+)(,.*)?$/;

  function splitFields(s) {
    // comma-separated, double-quoted strings may contain commas
    const out = [];
    let cur = "", q = false;
    for (let i = 0; i < s.length; i++) {
      const c = s[i];
      if (c === '"') { q = !q; cur += c; }
      else if (c === "," && !q) { out.push(cur); cur = ""; }
      else cur += c;
    }
    out.push(cur);
    return out;
  }

  function unquote(s) { return s && s[0] === '"' ? s.slice(1, -1) : s; }

  function npcOf(guid) {
    // Creature-0-1-0-0-11658-000000DD80
    if (!guid || !(guid.startsWith("Creature-") || guid.startsWith("Vehicle-"))) return null;
    const p = guid.split("-");
    return p.length >= 6 ? parseInt(p[5], 10) : null;
  }

  function stampOf(m, year) {
    return new Date(year, +m[1] - 1, +m[2], +m[3], +m[4], +m[5], +m[6]).getTime() / 1000;
  }

  function fmtStamp(t) {
    const d = new Date(Math.round(t * 1000));
    const p = (n, w) => String(n).padStart(w || 2, "0");
    return `${d.getMonth() + 1}/${d.getDate()} ${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}.${p(d.getMilliseconds(), 3)}`;
  }

  // ---------- SavedVariables (Lua table) ----------
  function parseLuaSaved(text) {
    let i = 0;
    const out = {};
    const ws = () => {
      for (;;) {
        while (i < text.length && /\s/.test(text[i])) i++;
        if (text.startsWith("--", i)) { while (i < text.length && text[i] !== "\n") i++; continue; }
        break;
      }
    };
    const str = () => {
      const qch = text[i++];
      let s = "";
      while (text[i] !== qch) {
        if (text[i] === "\\") {
          const n = text[i + 1];
          if (n === "n") s += "\n"; else if (n === "t") s += "\t";
          else if (/\d/.test(n)) { const m = /^\d{1,3}/.exec(text.slice(i + 1)); s += String.fromCharCode(+m[0]); i += m[0].length - 1; }
          else s += n;
          i += 2;
        } else s += text[i++];
        if (i >= text.length) throw new Error("unterminated string");
      }
      i++;
      return s;
    };
    const value = () => {
      ws();
      const c = text[i];
      if (c === '"' || c === "'") return str();
      if (c === "{") {
        i++;
        const arr = [], obj = {};
        let isArr = true;
        for (;;) {
          ws();
          if (text[i] === "}") { i++; break; }
          if (text[i] === "[") {
            i++; const k = value(); ws(); i++; ws(); i++;   // ] =
            const v = value();
            if (typeof k === "number" && isArr && k === arr.length + 1) arr.push(v);
            else { isArr = false; obj[k] = v; }
          } else {
            const m = /^[A-Za-z_]\w*\s*=/.exec(text.slice(i, i + 80));
            if (m) { const k = m[0].replace(/\s*=$/, ""); i += m[0].length; isArr = false; obj[k] = value(); }
            else arr.push(value());
          }
          ws();
          if (text[i] === "," || text[i] === ";") i++;
        }
        if (isArr) return arr;
        arr.forEach((v, n) => { obj[n + 1] = v; });
        return obj;
      }
      const m = /^(true|false|nil|-?\d+(\.\d+)?(e[+-]?\d+)?)/.exec(text.slice(i, i + 40));
      if (!m) throw new Error("unexpected '" + text.slice(i, i + 20) + "'");
      i += m[0].length;
      if (m[0] === "true") return true;
      if (m[0] === "false") return false;
      if (m[0] === "nil") return null;
      return parseFloat(m[0]);
    };
    for (;;) {
      ws();
      if (i >= text.length) break;
      const m = /^[A-Za-z_]\w*/.exec(text.slice(i, i + 80));
      if (!m) throw new Error("unexpected '" + text.slice(i, i + 20) + "'");
      i += m[0].length; ws(); i++;   // =
      out[m[0]] = value();
    }
    return out;
  }

  // RaidScribe events -> { pulls: [{t, end, boss, enc, kill}], auras: [{t, name, list|null}] }
  function readRaidScribe(db) {
    const sdb = db && (db.RaidtraceDB || db.RaidScribeDB);   // Raidtrace (v6+), or the addon's old name
    const sessions = (sdb && sdb.sessions) || [];
    const pulls = [], snaps = [], yells = [];
    let sid = 0;
    for (const s of Array.isArray(sessions) ? sessions : Object.values(sessions)) {
      sid++;
      let open = null, unseen = null;   // unseen: name -> snap of a player out of sight at the pull
      for (const raw of s.ev || []) {
        const p = String(raw).split("|");
        const t = parseFloat(p[0]), k = p[1];
        const list = () => (p[3] ? p[3].split(";").map(a => a.trim()).filter(Boolean) : []);
        if (k === "PULL") { open = { t, boss: p[2], minHp: parseFloat(p[3]), sid }; pulls.push(open); unseen = new Map(); }
        else if (k === "HP" && open && p[2] === open.boss) open.minHp = Math.min(open.minHp, parseFloat(p[3]));
        else if (k === "END" && open) { open.end = t; open.endPct = parseFloat(p[3]); open = null; unseen = null; }
        else if (k === "AURAS" && p[4] === "pull") {
          const snap = { t, name: p[2], list: p[3] === "?" ? null : list() };
          snaps.push(snap);
          if (!snap.list && unseen) unseen.set(snap.name, snap);
        } else if (k === "AURAS" && unseen && unseen.has(p[2]) && p[3] !== "?") {
          // out of sight at the pull (still loading in, behind a wall) and seen again soon after: what they
          // wear then is what they wore at the pull, except for an aura gained in between, which is rare
          const snap = unseen.get(p[2]);
          if (t - snap.t <= PULL_LATE && p[4] !== "dead") snap.list = list();
          unseen.delete(p[2]);
        } else if (k === "YELL") yells.push({ t, who: p[2], text: p[3] || "" });
      }
    }
    for (const pl of pulls) {
      pl.enc = BY_NAME[pl.boss] || null;
      pl.kill = pl.endPct === 0 ||
        (pl.enc && pl.enc.id === 671 && yells.some(y => y.t >= pl.t && y.t <= (pl.end || pl.t) + 30 && /submit/i.test(y.text)));
    }
    // a boss only targeted (never hurt), or its corpse clicked after the kill, is no fight
    const killed = new Set();
    const real = pulls.filter(p => {
      if (!p.enc || !p.end) return false;
      if (!(p.minHp < 100) && p.endPct !== 0) return false;
      if (killed.has(p.sid + ":" + p.enc.id)) return false;
      if (p.kill) killed.add(p.sid + ":" + p.enc.id);
      return true;
    });
    return { pulls: real, snaps };
  }

  // ---------- encounters from the log alone ----------
  function detectEncounters(recs) {
    const HOSTILE = /^(SWING|RANGE|SPELL|SPELL_PERIODIC)_(DAMAGE|MISSED)$/;
    const found = [], active = new Map(), lockout = new Map();
    const close = (enc, st, kill) => {
      found.push({ enc, t: st.start, end: st.last, kill, iStart: st.iStart, iEnd: st.iLast });
      active.delete(enc.id);
      if (kill) lockout.set(enc.id, st.last);
    };
    for (let i = 0; i < recs.length; i++) {
      const r = recs[i];
      if (!r) continue;
      for (const [id, st] of active) {
        if (r.t - st.last > (st.enc.timeout || 30)) close(st.enc, st, false);
      }
      const f = r.f;
      if (!f || f.length < 6) continue;
      const src = npcOf(f[0]), dst = npcOf(f[4]);
      if (r.ev === "UNIT_DIED") {
        const hit = BY_NPC[dst];
        if (!hit) continue;
        const st = active.get(hit.enc.id);
        if (!st) continue;
        st.last = r.t; st.iLast = i;
        if (hit.isBoss) close(hit.enc, st, true);
        else if (hit.enc.killAdds) {
          st.dead.add(f[4]);
          if (st.dead.size >= hit.enc.killAdds) close(hit.enc, st, true);
        }
        continue;
      }
      for (const n of [src, dst]) {
        const hit = BY_NPC[n];
        if (hit && active.has(hit.enc.id)) { const st = active.get(hit.enc.id); st.last = r.t; st.iLast = i; }
      }
      // a fight starts with the first blow either way between the boss (or an add that starts it) and the raid
      const friendly = g => g.startsWith("Player-") || g.startsWith("Pet-");
      let hit = BY_NPC[dst];
      if (!(hit && friendly(f[0]))) hit = friendly(f[4]) ? BY_NPC[src] : null;
      if (hit && HOSTILE.test(r.ev) && (hit.isBoss || hit.enc.startOnAdds) && !active.has(hit.enc.id)) {
        const lk = lockout.get(hit.enc.id);
        if (lk && r.t - lk < 120) continue;
        active.set(hit.enc.id, { enc: hit.enc, start: r.t, last: r.t, iStart: i, iLast: i, dead: new Set() });
      }
    }
    for (const st of [...active.values()]) close(st.enc, st, false);
    // Majordomo yields: his adds' deaths often never reach the log, but only a beaten Majordomo
    // later casts Summon Ragnaros (19774)
    for (const e of found) {
      if (e.enc.id !== 671 || e.kill) continue;
      for (let i = e.iEnd + 1; i < recs.length; i++) {
        const r = recs[i];
        if (r && r.ev === "SPELL_CAST_SUCCESS" && r.f[8] === "19774" && npcOf(r.f[0]) === 12018) { e.kill = true; break; }
      }
    }
    return found.sort((a, b) => a.t - b.t);
  }

  // ---------- main ----------
  // opts: { realm, year, raidscribe (parsed SavedVariables), size, me (1.12: the log author's name) }
  function forge(text, opts) {
    opts = opts || {};
    let eol = text.includes("\r\n") ? "\r\n" : "\n";
    let body = text.charCodeAt(0) === 0xfeff ? text.slice(1) : text;
    let lines = body.split(/\r?\n/);
    if (lines.length && lines[lines.length - 1] === "") lines.pop();
    const notes = [];
    const modern = /COMBAT_LOG_VERSION/.test(lines[0] || "");
    let client = "1.14";
    if (!modern) {
      // 1.12 text log: rewrite it in the modern format first, then treat it like a 1.14 log
      const C = typeof LogForge112 !== "undefined" ? LogForge112
        : (typeof require === "function" ? require("./convert112.js") : null);
      if (!C) return { client: "1.12", plain: null, enriched: null, notes: ["1.12 converter not loaded."] };
      const conv = C.convert112(body, { me: opts.me, raidscribe: opts.raidscribe, bossNpcs: [].concat(...ENCOUNTERS.map(e => e.npc)) });
      const st = conv.stats;
      notes.push(`1.12 log: ${st.written} of ${st.lines} lines converted (${st.ignored} without combat meaning, ${st.unknown} not understood), ${st.players} players. "You" = ${conv.me}.`);
      for (const [k, n] of st.topUnknown.slice(0, 5)) notes.push(`Not understood (${n}×): ${k}`);
      if (st.overheal) notes.push(`Overheal from Raidtrace on ${st.overheal.filled} of ${st.overheal.heals} heals (the others: targets outside the group, out of range, or no data).`);
      else notes.push("No overheal: the 1.12 log has none; Raidtrace 6+ data from the same night adds it.");
      body = conv.text;
      eol = "\r\n";
      lines = body.split(/\r?\n/);
      if (lines.length && lines[lines.length - 1] === "") lines.pop();
      client = "1.12";
    }
    const year = opts.year || new Date().getFullYear();
    const realm = (opts.realm || "").trim();

    // 1) parse
    const recs = lines.map(l => {
      const m = LINE.exec(l);
      if (!m) return null;
      return { t: stampOf(m, year), ev: m[7], f: m[8] ? splitFields(m[8].slice(1)) : [] };
    });
    const hasEncounters = recs.some(r => r && r.ev === "ENCOUNTER_START");

    // 2) realm on player names: "Name-" -> "Name-Realm"
    const fixName = l => realm ? l.replace(/,"([^",]+)-"(?=,)/g, `,"$1-${realm}"`) : l;
    if (!realm) notes.push("No realm given: names stay \"Name-\" (Warcraft Logs needs a realm).");

    // 3) encounters: the log's own (first hit to boss death) are the most exact; RaidScribe confirms them and adds
    // wipes the log alone cannot tell apart, but never a pull after that boss already died (a clicked corpse)
    let encs = [];
    const rs = opts.raidscribe ? readRaidScribe(opts.raidscribe) : null;
    if (hasEncounters) notes.push("The log already has ENCOUNTER_START lines: kept as they are, none added.");
    else {
      encs = detectEncounters(recs).map(e => Object.assign(e, { from: "log" }));
      if (rs && rs.pulls.length) {
        const live = recs.filter(r => r);
        const t0 = live.length ? live[0].t : 0, t1 = live.length ? live[live.length - 1].t : 0;
        const deaths = live.filter(r => r.ev === "UNIT_DIED").map(r => ({ t: r.t, npc: npcOf(r.f[4]) })).filter(d => d.npc);
        let added = 0, confirmed = 0;
        for (const p of rs.pulls) {
          if (p.t < t0 - 60 || p.t > t1 + 60) continue;
          const same = encs.find(e => e.enc.id === p.enc.id && p.t <= e.end + 5 && p.end >= e.t - 5);
          if (same) { if (!same.from.includes("RaidScribe")) { same.from += "+RaidScribe"; confirmed++; } continue; }
          const npcs = new Set(p.enc.npc);
          if (deaths.some(d => npcs.has(d.npc) && d.t < p.t)) continue;
          const d = deaths.find(x => npcs.has(x.npc) && x.t >= p.t && x.t <= p.end + 5);
          encs.push({ enc: p.enc, t: p.t, end: d ? d.t : p.end, kill: p.kill || !!d, from: "RaidScribe" });
          added++;
        }
        encs.sort((a, b) => a.t - b.t);
        notes.push(`${encs.length} boss fights: ${encs.length - added} found in the log (${confirmed} confirmed by RaidScribe), ${added} more from RaidScribe.`);
      } else notes.push(`${encs.length} boss fights detected from the log (no RaidScribe data for this time).`);
    }
    const size = opts.size || 40;

    // where each marker goes: START before the first line at/after the pull, END after the last line at/before the end
    const startAt = new Map(), endAt = new Map();
    const firstAtOrAfter = t => { for (let i = 0; i < recs.length; i++) if (recs[i] && recs[i].t >= t) return i; return recs.length - 1; };
    const lastAtOrBefore = t => { for (let i = recs.length - 1; i >= 0; i--) if (recs[i] && recs[i].t <= t) return i; return 0; };
    for (const e of encs) {
      const i0 = e.iStart !== undefined ? e.iStart : firstAtOrAfter(e.t);
      const i1 = e.iEnd !== undefined ? e.iEnd : lastAtOrBefore(e.end);
      (startAt.get(i0) || startAt.set(i0, []).get(i0)).push(e);
      (endAt.get(i1) || endAt.set(i1, []).get(i1)).push(e);
    }

    // 4) aura state per player, replayed at each encounter start (enriched only)
    const auras = new Map();   // dstGuid -> Map(spellId -> { line, since, name })
    const unitOf = new Map();  // player name -> 'guid,"Name-",flags,raidFlags' as the log writes it
    const snapsFor = e => rs ? rs.snaps.filter(s => Math.abs(s.t - e.t) < 2) : [];
    const T112 = typeof LogForgeTables112 !== "undefined" ? LogForgeTables112
      : (typeof require === "function" ? (() => { try { return require("./tables112.js"); } catch (err) { return null; } })() : null);
    let reasserted = 0, added = 0;
    const replay = (e, ts) => {
      const out = [];
      const snap = new Map(snapsFor(e).filter(s => s.list).map(s => [s.name, s.list]));
      const tStart = e.t;
      for (const [name, unit] of unitOf) {
        const guid = unit.split(",")[0];
        const known = snap.get(name) || null;   // RaidScribe saw this player at the pull: its list is the truth
        const knownNames = known ? new Map(known.map(a => [a.split("@")[0].trim(), a])) : null;
        const done = new Set();
        for (const [, a] of auras.get(guid) || []) {
          if (tStart - a.since > (DURATION[a.id] || MAX_AGE)) continue;
          if (knownNames && !knownNames.has(a.name)) continue;
          out.push(ts + "  " + a.line);
          done.add(a.name);
          reasserted++;
        }
        // worn at the pull but never seen in the log (drunk before logging or out of range): write it from scratch
        if (!knownNames) continue;
        for (const [an, raw] of knownNames) {
          if (done.has(an) || !an) continue;
          const tbl = T112 && ((T112.auras_p && T112.auras_p[an]) || T112.spells[an]);
          const id = parseInt(raw.split("@")[1], 10) || (tbl ? tbl[0] : 0);
          if (!id) continue;
          out.push(`${ts}  ${fixName(`SPELL_AURA_APPLIED,${unit},${unit},${id},"${an}",0x${(tbl ? tbl[1] : 1).toString(16)},BUFF`)}`);
          added++;
        }
      }
      return out;
    };

    // 5) write
    const plain = [], enriched = [];
    const encLine = (e, ts, end) => `${ts}  ENCOUNTER_${end ? "END" : "START"},${e.enc.id},"${e.enc.name}",1,${size}` + (end ? `,${e.kill ? 1 : 0}` : "");
    // a log without zone lines (any 1.12 log) gets one before each fight in a new zone: Warcraft Logs needs the zone
    const hasZones = recs.some(r => r && r.ev === "ZONE_CHANGE");
    let zoneNow = null, zonesAdded = 0;
    for (let i = 0; i < lines.length; i++) {
      const r = recs[i];
      const line = fixName(lines[i]);
      if (startAt.has(i)) {
        for (const e of startAt.get(i)) {
          const ts = fmtStamp(r ? r.t : e.t);
          const z = !hasZones && ZONE_OF(e.enc.id);
          if (z && z[0] !== zoneNow) {
            zoneNow = z[0]; zonesAdded++;
            plain.push(`${ts}  ZONE_CHANGE,${z[0]},"${z[1]}",1`);
            enriched.push(`${ts}  ZONE_CHANGE,${z[0]},"${z[1]}",1`);
          }
          plain.push(encLine(e, ts));
          enriched.push(encLine(e, ts));
          for (const l of replay(e, ts)) enriched.push(l);
        }
      }
      plain.push(line);
      enriched.push(line);
      // right after the header: the zone of the first fight, so trash before it is in the right place too
      if (i === 0 && !hasZones && encs.length && ZONE_OF(encs[0].enc.id)) {
        const z = ZONE_OF(encs[0].enc.id);
        zoneNow = z[0]; zonesAdded++;
        plain.push(`${fmtStamp(r ? r.t : encs[0].t)}  ZONE_CHANGE,${z[0]},"${z[1]}",1`);
        enriched.push(`${fmtStamp(r ? r.t : encs[0].t)}  ZONE_CHANGE,${z[0]},"${z[1]}",1`);
      }
      if (endAt.has(i)) {
        for (const e of endAt.get(i)) {
          const ts = fmtStamp(r ? r.t : e.end);
          plain.push(encLine(e, ts, true));
          enriched.push(encLine(e, ts, true));
        }
      }
      // track auras after writing the line
      if (!r || !r.f || r.f.length < 12) {
        if (r && r.ev === "UNIT_DIED" && r.f[4] && auras.has(r.f[4])) {
          const m = auras.get(r.f[4]);
          for (const id of [...m.keys()]) if (!KEEP_ON_DEATH[id]) m.delete(id);
        }
        continue;
      }
      for (const k of [0, 4]) {
        if (r.f[k] && r.f[k].startsWith("Player-")) {
          const nm = unquote(r.f[k + 1]).replace(/-.*$/, "");
          if (!unitOf.has(nm)) unitOf.set(nm, r.f.slice(k, k + 4).join(","));
        }
      }
      if (r.ev === "SPELL_AURA_APPLIED" || r.ev === "SPELL_AURA_REMOVED" || r.ev === "SPELL_AURA_REFRESH") {
        const dst = r.f[4], id = parseInt(r.f[8], 10), kind = r.f[11];
        if (kind !== "BUFF" || !dst.startsWith("Player-")) continue;
        if (!auras.has(dst)) auras.set(dst, new Map());
        const m = auras.get(dst);
        if (r.ev === "SPELL_AURA_REMOVED") m.delete(id);
        else {
          const old = m.get(id);
          const body = line.slice(line.indexOf("  ") + 2).replace(/^SPELL_AURA_REFRESH/, "SPELL_AURA_APPLIED");
          // seen again after being out of sight: keep the first time it was applied
          m.set(id, { line: body, since: old ? old.since : r.t, id, name: unquote(r.f[9]).trim() });
        }
      }
    }
    if (zonesAdded) notes.push(`${zonesAdded} zone line(s) added (the log had none).`);
    notes.push(`Enriched: ${reasserted} active buffs written again at the start of ${encs.length} fights` +
      (added ? `, ${added} more that only RaidScribe saw.` : "."));
    return {
      client,
      encounters: encs.map(e => ({ id: e.enc.id, name: e.enc.name, start: fmtStamp(e.t), end: fmtStamp(e.end), kill: !!e.kill, from: e.from })),
      plain: plain.join(eol) + eol,
      enriched: enriched.join(eol) + eol,
      notes,
    };
  }

  return { forge, parseLuaSaved, readRaidScribe, detectEncounters, ENCOUNTERS, _splitFields: splitFields };
});
