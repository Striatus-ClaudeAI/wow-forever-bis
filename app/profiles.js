/* Profile storage for WoW Forever BiS.
   Everyone can read every profile; changing one needs that profile's 4-digit code, which is
   checked by the storage itself (never by the page alone). A group code is needed to create
   a profile, and an admin code can reset a code or delete a profile.

   Two backends with the same interface (all methods return Promises):
   - Supabase (when app/config.js has supabaseUrl + supabaseAnonKey): the checks run inside
     the database (see supabase/setup.sql), so they cannot be bypassed from the browser.
   - Local stand-in (no config): keeps everything in this browser's localStorage. Same rules,
     for trying the features out before the database exists. Not secure - it is just a test double.

   Answers from check / save / admin calls: 'ok' | 'wrong' | 'locked:<seconds>' | 'bad_pin' |
   'bad_group' | 'bad_admin' | 'name_taken' | 'bad_name' | 'not_found' | 'too_big'
*/
(function(){
"use strict";
const cfg = window.BIS_CONFIG || {};
const MAX_FAILS = 5, LOCK_SECONDS = 15 * 60;
const pinOk = p => /^\d{4}$/.test(String(p || ''));
const nameOk = n => typeof n === 'string' && n.trim().length >= 1 && n.trim().length <= 24;

/* ---------------- Supabase ---------------- */
function supabase(url, key){
  url = url.replace(/\/+$/, '');
  // newer projects give a "publishable" key (sb_publishable_...) that goes only in the apikey header;
  // older projects give an "anon" JWT key (eyJ...) that is also sent as the bearer token
  const H = {apikey: key, 'Content-Type': 'application/json'};
  if(/^eyJ/.test(key)) H.Authorization = 'Bearer ' + key;
  const rest = async (path, opt) => {
    const r = await fetch(url + '/rest/v1/' + path, Object.assign({headers: H}, opt || {}));
    if(!r.ok) throw new Error('Database error ' + r.status + ': ' + (await r.text()).slice(0, 200));
    const t = await r.text(); return t ? JSON.parse(t) : null;
  };
  const rpc = (fn, args) => rest('rpc/' + fn, {method: 'POST', body: JSON.stringify(args)});
  return {
    mode: 'online',
    needsSetup: async () => false,          // codes are set by supabase/setup.sql
    list: async () => (await rest('profiles?select=id,name,updated_at&order=name.asc')).map(p => ({id: p.id, name: p.name, updated: p.updated_at})),
    get: async id => { const r = await rest('profiles?select=id,name,data,updated_at&id=eq.' + encodeURIComponent(id)); return r && r[0] ? {id: r[0].id, name: r[0].name, data: r[0].data || {}, updated: r[0].updated_at} : null; },
    create: async (groupCode, name, pin, data) => {
      if(!nameOk(name)) return {status: 'bad_name'};
      if(!pinOk(pin)) return {status: 'bad_pin'};
      return await rpc('bis_create_profile', {group_code: String(groupCode), p_name: name.trim(), p_pin: String(pin), p_data: data || {}});
    },
    check: (id, pin) => rpc('bis_check_pin', {p_id: id, p_pin: String(pin)}),
    save: (id, pin, data) => rpc('bis_save_profile', {p_id: id, p_pin: String(pin), p_data: data}),
    rename: (id, pin, name) => nameOk(name) ? rpc('bis_rename_profile', {p_id: id, p_pin: String(pin), p_name: name.trim()}) : Promise.resolve('bad_name'),
    adminReset: (adminCode, id, newPin) => pinOk(newPin) ? rpc('bis_admin_reset', {admin_code: String(adminCode), p_id: id, p_new_pin: String(newPin)}) : Promise.resolve('bad_pin'),
    adminDelete: (adminCode, id) => rpc('bis_admin_delete', {admin_code: String(adminCode), p_id: id}),
    // keeps a free Supabase project from pausing (called by the scheduled GitHub job too)
    ping: () => rest('profiles?select=id&limit=1')
  };
}

/* ---------------- local stand-in ---------------- */
function local(){
  const KEY = 'bis.localdb';
  const load = () => { try{ return JSON.parse(localStorage.getItem(KEY)) || null; }catch(e){ return null; } };
  const db = () => load() || {settings: null, profiles: {}, secrets: {}};
  const put = d => localStorage.setItem(KEY, JSON.stringify(d));
  // not real security: a quick salted hash so codes are not kept as plain text
  const hash = (s, salt) => { let h = 2166136261 >>> 0; const t = salt + '|' + s; for(let i = 0; i < t.length; i++){ h ^= t.charCodeAt(i); h = Math.imul(h, 16777619) >>> 0; } return h.toString(36); };
  const uid = () => 'p' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7);
  const now = () => Date.now();
  // the same rules the database enforces: 5 wrong codes lock the profile for 15 minutes
  function verify(d, id, pin){
    const s = d.secrets[id]; if(!s) return 'not_found';
    if(s.lockedUntil && s.lockedUntil > now()) return 'locked:' + Math.ceil((s.lockedUntil - now()) / 1000);
    if(s.hash === hash(pin, id)){ s.fails = 0; s.lockedUntil = 0; return 'ok'; }
    s.fails = (s.fails || 0) + 1;
    if(s.fails >= MAX_FAILS){ s.fails = 0; s.lockedUntil = now() + LOCK_SECONDS * 1000; return 'locked:' + LOCK_SECONDS; }
    return 'wrong';
  }
  const done = (d, r) => { put(d); return Promise.resolve(r); };
  return {
    mode: 'local',
    needsSetup: async () => !db().settings,
    setup: async (groupCode, adminCode) => {
      const d = db();
      if(d.settings) return 'ok';
      if(!String(groupCode).trim() || String(adminCode).length < 8) return 'bad_admin';
      d.settings = {group: hash(String(groupCode).trim().toLowerCase(), 'group'), admin: hash(String(adminCode), 'admin')};
      return done(d, 'ok');
    },
    list: async () => Object.entries(db().profiles).map(([id, p]) => ({id, name: p.name, updated: p.updated})).sort((a, b) => a.name.localeCompare(b.name)),
    get: async id => { const p = db().profiles[id]; return p ? {id, name: p.name, data: JSON.parse(JSON.stringify(p.data || {})), updated: p.updated} : null; },
    create: async (groupCode, name, pin, data) => {
      const d = db();
      if(!d.settings || d.settings.group !== hash(String(groupCode).trim().toLowerCase(), 'group')) return {status: 'bad_group'};
      if(!nameOk(name)) return {status: 'bad_name'};
      if(!pinOk(pin)) return {status: 'bad_pin'};
      if(Object.values(d.profiles).some(p => p.name.toLowerCase() === name.trim().toLowerCase())) return {status: 'name_taken'};
      const id = uid();
      d.profiles[id] = {name: name.trim(), data: data || {}, updated: new Date().toISOString()};
      d.secrets[id] = {hash: hash(String(pin), id), fails: 0, lockedUntil: 0};
      put(d); return {status: 'ok', id};
    },
    check: async (id, pin) => { const d = db(); return done(d, verify(d, id, String(pin))); },
    save: async (id, pin, data) => {
      const d = db(); const r = verify(d, id, String(pin)); if(r !== 'ok') return done(d, r);
      if(JSON.stringify(data).length > 200000) return 'too_big';
      d.profiles[id].data = data; d.profiles[id].updated = new Date().toISOString(); return done(d, 'ok');
    },
    rename: async (id, pin, name) => {
      const d = db(); const r = verify(d, id, String(pin)); if(r !== 'ok') return done(d, r);
      if(!nameOk(name)) return 'bad_name';
      if(Object.entries(d.profiles).some(([k, p]) => k !== id && p.name.toLowerCase() === name.trim().toLowerCase())) return 'name_taken';
      d.profiles[id].name = name.trim(); return done(d, 'ok');
    },
    adminReset: async (adminCode, id, newPin) => {
      const d = db(); if(!d.settings || d.settings.admin !== hash(String(adminCode), 'admin')) return 'bad_admin';
      if(!d.secrets[id]) return 'not_found'; if(!pinOk(newPin)) return 'bad_pin';
      d.secrets[id] = {hash: hash(String(newPin), id), fails: 0, lockedUntil: 0}; return done(d, 'ok');
    },
    adminDelete: async (adminCode, id) => {
      const d = db(); if(!d.settings || d.settings.admin !== hash(String(adminCode), 'admin')) return 'bad_admin';
      if(!d.profiles[id]) return 'not_found';
      delete d.profiles[id]; delete d.secrets[id]; return done(d, 'ok');
    },
    ping: async () => true
  };
}

window.BisProfiles = (cfg.supabaseUrl && cfg.supabaseAnonKey) ? supabase(cfg.supabaseUrl, cfg.supabaseAnonKey) : local();
})();
