/* ======================= Artisan People · lapisan data live (Supabase) ======================= */
const sb = window.supabase.createClient('__SB_URL__', '__SB_KEY__', {auth: {persistSession: true, storageKey: 'ap-auth'}});
const apMail = u => `${String(u).toLowerCase()}@__SB_DOMAIN__`;
let AP_EMPTY = false, AP_BOOTED = false, AP_READY = false, apSub = null, apQ = Promise.resolve(), apErrShown = 0;
const AP_OBJ = {att:2, pay:2, roster:2, status:1, payStatus:1, rosterSt:1, kpi:1, notes:1, roles:1};
const AP_ARR = ['employees','users','outlets','leaves','transfers','acting'];
const AP_WHOLE = ['holidays','shifts','rates','items','cfg','company'];
const AP_KEYS = [...Object.keys(AP_OBJ), ...AP_ARR, ...AP_WHOLE, 'log'];
const AP_UI = ['theme','period','outletSel','brush','rbrush','rosterMonth','gview','setTab','docTab','repTab','slipSel','myRP','myRM'];
let apSnap = {}, apLogSeen = new WeakSet(), apImgSeen = {};

function apBlank(){
  const b = seed();
  Object.assign(b, {outlets:[], employees:[], users:[], att:{}, status:{}, pay:{}, payStatus:{}, leaves:[], transfers:[], roster:{}, rosterSt:{}, kpi:{}, log:[], notes:{}, acting:[], imgs:{}, me:null, docSeed:1, company:{name:'', docs:{}}});
  b.rosterMonth = TODAY.slice(0,7); b.period = periodOfBlank(b);
  try { Object.assign(b, JSON.parse(localStorage.getItem('ap-ui') || '{}')); } catch {}
  return b;
}
function periodOfBlank(b){ const d = new Date(), day = d.getDate(); if (day > b.cfg.endDay) d.setMonth(d.getMonth() + 1); return `${d.getFullYear()}-${pad(d.getMonth()+1)}`; }
const apJ = v => JSON.stringify(v ?? null);
function apFlat(k, v){ const d = AP_OBJ[k], m = new Map(); const walk = (o, path, depth) => { if (depth === d) { if (path.length) m.set(JSON.stringify(path), apJ(o)); return; } if (!o || typeof o !== 'object' || Array.isArray(o)) { if (path.length) m.set(JSON.stringify(path), apJ(o)); return; } Object.entries(o).forEach(([kk, x]) => walk(x, [...path, kk], depth + 1)); }; walk(v || {}, [], 0); return m; }
function apIdMap(a){ const m = new Map(); (a || []).forEach(x => x && x.id != null && m.set(String(x.id), apJ(x))); return m; }
function apTake(){ // ambil gambaran semasa sebagai "sudah disegerak"
  apSnap = {}; Object.keys(AP_OBJ).forEach(k => apSnap[k] = apFlat(k, S[k])); AP_ARR.forEach(k => apSnap[k] = apIdMap(S[k])); AP_WHOLE.forEach(k => apSnap[k] = apJ(S[k]));
  apLogSeen = new WeakSet(); (S.log || []).forEach(x => apLogSeen.add(x)); apImgSeen = {}; Object.entries(S.imgs || {}).forEach(([k, v]) => apImgSeen[k] = v);
}
function apOp(fn, args){ apQ = apQ.then(async () => { const r = await sb.rpc(fn, args); if (r.error && Date.now() - apErrShown > 4000) { apErrShown = Date.now(); toast('Tidak disimpan ke pelayan: ' + r.error.message); } }).catch(() => {}); }
function apSync(){
  if (!AP_READY || !S.me) return;
  const staff = app() === 'staff', myE = me()?.emp;
  for (const k of Object.keys(AP_OBJ)) { const cur = apFlat(k, S[k]), old = apSnap[k] || new Map();
    if (!staff) { cur.forEach((j, p) => { if (old.get(p) !== j) apOp('ap_set', {p_key:k, p_path:JSON.parse(p), p_val:JSON.parse(j)}); }); old.forEach((j, p) => { if (!cur.has(p)) apOp('ap_set', {p_key:k, p_path:JSON.parse(p), p_val:null}); }); }
    apSnap[k] = cur; }
  for (const k of AP_ARR) { const cur = apIdMap(S[k]), old = apSnap[k] || new Map();
    cur.forEach((j, id) => { if (old.get(id) === j) return; const it = JSON.parse(j); if (staff && !((k === 'leaves' && it.emp === myE) || (k === 'employees' && it.id === myE))) return; apOp('ap_upsert', {p_key:k, p_item:it}); });
    if (!staff) old.forEach((j, id) => { if (!cur.has(id)) apOp('ap_remove', {p_key:k, p_id:id}); });
    apSnap[k] = cur; }
  for (const k of AP_WHOLE) { const j = apJ(S[k]); if (apSnap[k] !== j && !staff) apOp('ap_put', {p_key:k, p_val:S[k]}); apSnap[k] = j; }
  const nl = (S.log || []).filter(x => !apLogSeen.has(x)); if (nl.length) { nl.forEach(x => apLogSeen.add(x)); apOp('ap_log_add', {p_items:nl}); }
  Object.entries(S.imgs || {}).forEach(([k, v]) => { if (v && apImgSeen[k] !== v) { apImgSeen[k] = v; apOp('ap_put_img', {p_key:k, p_data:v}); } });
}
function apSave(){
  try { const ui = {}; AP_UI.forEach(k => { if (S[k] !== undefined) ui[k] = S[k]; }); localStorage.setItem('ap-ui', JSON.stringify(ui)); } catch {}
  apSync();
}
async function apLoad(withImgs){
  const st = await sb.rpc('ap_get_state'); if (st.error) throw st.error;
  const b = seed(), d = st.data || {};
  AP_KEYS.forEach(k => { S[k] = d[k] !== undefined ? d[k] : (['outlets','employees','users','leaves','transfers','log','acting'].includes(k) ? [] : ['att','status','pay','payStatus','roster','rosterSt','kpi','notes'].includes(k) ? {} : b[k]); });
  S.company ||= {name:'', docs:{}};
  if (withImgs) { const im = await sb.rpc('ap_get_imgs'); if (!im.error) S.imgs = im.data || {}; }
  apTake();
}
const apBusy = () => !!document.querySelector('dialog[open]') || ['INPUT','TEXTAREA','SELECT'].includes(document.activeElement?.tagName) || !!document.getElementById('printv');
let apDefer = false;
function apRerender(){ if (!S.me || !me()) return apLogout(true); if (apBusy()) { apDefer = true; return; } const y = scrollY; render(); scrollTo(0, y); }
setInterval(() => { if (apDefer && !apBusy()) { apDefer = false; apRerender(); } }, 1200);
function apSubscribe(){
  let t = null, imgs = false;
  apSub = sb.channel('ap-ping').on('postgres_changes', {event:'*', schema:'public', table:'ap_ping'}, p => { if (p.new?.key === 'imgs') imgs = true; clearTimeout(t);
    t = setTimeout(async () => { const wi = imgs; imgs = false; try { await apLoad(wi); apRerender(); } catch {} }, 700); }).subscribe();
}
setInterval(async () => { if (AP_READY && document.visibilityState === 'visible' && !apBusy()) { try { await apLoad(false); apRerender(); } catch {} } }, 60000);
async function apAfterAuth(user){
  let m = (await sb.from('ap_members').select('uid,username').eq('user_id', user.id).maybeSingle()).data;
  if (!m) { const uname = (user.email || '').split('@')[0], c = await sb.rpc('ap_claim_member', {p_username: uname});
    if (c.error) { await sb.auth.signOut(); toast(c.error.message); render(); return; } m = {uid: c.data}; }
  try { await apLoad(true); } catch (err) { toast('Data tidak dapat dimuatkan: ' + (err.message || err)); return; }
  S.me = m.uid; AP_READY = true;
  if (!me()) { await apLogout(); return toast('Akaun anda tiada dalam senarai pengguna'); }
  apSubscribe(); history.replaceState(null, '', location.pathname); lastRoute = null; render(); scrollTo(0,0); toast(`Hai ${me().name} · ${role().name}`);
}
async function apBoot(){
  try { const r = await sb.rpc('ap_is_empty'); AP_EMPTY = r.data === true; } catch {}
  const { data: { session } } = await sb.auth.getSession();
  AP_BOOTED = true;
  if (session && !AP_EMPTY) await apAfterAuth(session.user); else render();
}
async function apLogout(quiet){
  try { if (apSub) await sb.removeChannel(apSub); } catch {}
  apSub = null; AP_READY = false; await sb.auth.signOut();
  S = apBlank(); apSnap = {}; loginEnter = true; render(); if (quiet) toast('Akaun anda tiada lagi dalam senarai pengguna');
}
const apBtn = (f, on) => { const b = f.querySelector('button.pri, button.go'); if (b) { b.disabled = on; b.dataset.t ||= b.textContent; b.textContent = on ? 'Sila tunggu…' : b.dataset.t; } };
async function apLogin(f){
  const idv = document.getElementById('lu').value.trim().toLowerCase(), pw = document.getElementById('lp').value;
  if (!idv || !pw) return toast('Isi nama pengguna dan kata laluan');
  apBtn(f, true);
  try {
    const lk = await sb.rpc('ap_lookup', {p: idv}), uname = lk.data || idv.split('@')[0];
    let r = await sb.auth.signInWithPassword({email: apMail(uname), password: pw});
    if (r.error) {
      if (!lk.data) { f.querySelector('.fields')?.animate([{transform:'translateX(0)'},{transform:'translateX(-10px)'},{transform:'translateX(10px)'},{transform:'translateX(0)'}], {duration:300}); return toast('Nama pengguna atau kata laluan salah'); }
      const s2 = await sb.auth.signUp({email: apMail(uname), password: pw});
      if (s2.error) return toast(/registered|exists/i.test(s2.error.message) ? 'Nama pengguna atau kata laluan salah' : /least|6/.test(s2.error.message) ? 'Log masuk kali pertama: cipta kata laluan sekurang-kurangnya 6 aksara' : s2.error.message);
      if (!s2.data.session) return toast('Akaun dicipta tetapi belum aktif. Hubungi pemilik sistem.');
      toast('Kata laluan anda telah ditetapkan');
    }
    const { data: { user } } = await sb.auth.getUser(); await apAfterAuth(user);
  } finally { apBtn(f, false); }
}
function vLogin(){
  if (!AP_BOOTED) return `<div class="lg"><div class="card2"><div class="box"><div class="hd"><img src="${ART_MS}" alt="" style="height:110px"><p>Memuatkan…</p></div></div></div></div>`;
  if (!AP_EMPTY) return vLoginBase().replace('Lupa kata laluan?', 'Lupa kata laluan? / Log masuk kali pertama');
  return `<div class="lg enter"><div class="card2"><div class="box"><div class="hd"><img src="${ART_MS}" alt="Ayam Gepuk Artisan" style="height:110px"><h1>ARTISAN PEOPLE</h1><p>Persediaan pertama — daftar akaun Pemilik</p></div>
    <form id="apSetupF" style="display:grid;gap:12px"><div class="fields"><label>Nama anda<input name="name" required placeholder="cth: Hakim"></label><label>Nama pengguna<input name="user" required pattern="[a-z0-9._\\-]{3,30}" autocapitalize="none" placeholder="huruf kecil, cth: hakim"></label><label>Kata laluan (min. 6 aksara)<input name="pw" type="password" minlength="6" required autocomplete="new-password"></label><label>Nama syarikat<input name="co" value="Artisan Food & Beverages Sdn Bhd"></label></div><button class="btn pri go">Daftar & mula</button></form>
    <p class="note" style="margin:0">Selepas ini, daftar outlet di Tetapan → Outlet, kemudian pekerja dan pengguna.</p></div></div></div>`;
}
async function apSetup(f){
  const fd = new FormData(f), user = String(fd.get('user')).trim().toLowerCase(), pw = String(fd.get('pw')), uid = 'u' + uid0();
  apBtn(f, true);
  try {
    let s2 = await sb.auth.signUp({email: apMail(user), password: pw});
    if (s2.error && /registered|exists/i.test(s2.error.message)) s2 = await sb.auth.signInWithPassword({email: apMail(user), password: pw});
    if (s2.error) return toast(s2.error.message);
    if (!s2.data.session) return toast('Akaun dicipta tetapi belum aktif — matikan "Confirm email" dalam Supabase Auth.');
    const c = await sb.rpc('ap_claim_owner', {p_username: user, p_uid: uid}); if (c.error) return toast(c.error.message);
    S = apBlank(); S.company.name = String(fd.get('co') || '').trim(); S.users = [{id: uid, name: String(fd.get('name')).trim(), user, role: 'owner', outlets: []}];
    AP_READY = true; AP_EMPTY = false; S.me = uid; apSnap = {}; logAct('persediaan pertama — akaun pemilik didaftarkan');
    apSync(); await apQ; await apLoad(true); S.me = uid; S.setTab = 'outlet'; apSubscribe(); location.hash = 'tetapan'; render(); toast('Sistem sedia — daftar outlet dahulu');
  } finally { apBtn(f, false); }
}
const uid0 = () => Math.random().toString(36).slice(2, 9);
async function apResetLogin(username){ const r = await sb.rpc('ap_reset_member', {p_username: username}); toast(r.error ? r.error.message : `Log masuk ${username} diset semula — pengguna cipta kata laluan baharu semasa log masuk`); }
async function apChangePwd(fd){ const a = String(fd.get('a')), b = String(fd.get('b')); const chk = await sb.auth.signInWithPassword({email: apMail(me().user), password: a}); if (chk.error) return toast('Kata laluan semasa salah'); const r = await sb.auth.updateUser({password: b}); toast(r.error ? r.error.message : 'Kata laluan ditukar'); }
document.addEventListener('submit', ev => { const f = ev.target; if (f.id === 'apSetupF') { ev.preventDefault(); ev.v2done = true; apSetup(f); } if (f.id === 'loginF') { ev.preventDefault(); ev.v2done = true; apLogin(f); } }, true);
document.addEventListener('click', ev => { const t = ev.target.closest('[data-act]'); if (!t) return; const a = t.dataset.act;
  if (a === 'kpiSync') { ev.v2done = true; toast('Sambungan KPI Hub belum diaktifkan — skor KPI akan disegerak bila dipautkan'); }
  if (a === 'impSample' || a === 'reset' || a === 'asRole') { ev.v2done = true; toast('Tidak tersedia dalam app sebenar'); }
}, true);
