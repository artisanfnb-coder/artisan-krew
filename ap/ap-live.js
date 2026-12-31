/* ======================= Artisan Krew · lapisan data live (Supabase) ======================= */
const sb = window.supabase.createClient('__SB_URL__', '__SB_KEY__', {auth: {persistSession: true, storageKey: 'ap-auth'}});
const apMail = u => `${String(u).toLowerCase()}@__SB_DOMAIN__`;
let AP_VIEW = '', AP_WAIT = null, AP_OUTS = [], AP_EMPTY = false, AP_BOOTED = false, AP_READY = false, apSub = null, apQ = Promise.resolve(), apErrShown = 0;
const AP_OBJ = {att:2, pay:2, sales:2, roster:2, status:1, payStatus:1, rosterSt:1, kpi:1, notes:1, roles:1, machSum:2};
const AP_ARR = ['employees','users','outlets','leaves','transfers','acting','edocs','docTpl'];
const AP_WHOLE = ['holidays','shifts','rates','items','cfg','company','dupOk','logoutAt'];
const AP_KEYS = [...Object.keys(AP_OBJ), ...AP_ARR, ...AP_WHOLE, 'log'];
const AP_UI = ['theme','period','outletSel','brush','rbrush','rosterMonth','gview','setTab','docTab','repTab','slipSel','myRP','myRM'];
let apSnap = {}, apWhole = {}, apLogSeen = new WeakSet(), apImgSeen = {}, apPend = 0, apGen = 0, apLastJ = '', apNeedLoad = false;

function apBlank(){
  const b = seed();
  Object.assign(b, {outlets:[], employees:[], users:[], sales:{}, att:{}, status:{}, pay:{}, payStatus:{}, leaves:[], transfers:[], edocs:[], docTpl:[], roster:{}, rosterSt:{}, kpi:{}, log:[], notes:{}, acting:[], imgs:{}, me:null, docSeed:1, company:{name:'', docs:{}}});
  b.rosterMonth = TODAY.slice(0,7); b.period = periodOfBlank(b);
  try { Object.assign(b, JSON.parse(localStorage.getItem('ap-ui') || '{}')); } catch {}
  return b;
}
function periodOfBlank(b){ const d = new Date(), day = d.getDate(); if (day > b.cfg.endDay) d.setMonth(d.getMonth() + 1); return `${d.getFullYear()}-${pad(d.getMonth()+1)}`; }
const apJ = v => JSON.stringify(v ?? null);
function apFlat(k, v){ const d = AP_OBJ[k], m = new Map(); const walk = (o, path, depth) => { if (depth === d) { if (path.length) m.set(JSON.stringify(path), apJ(o)); return; } if (!o || typeof o !== 'object' || Array.isArray(o)) { if (path.length) m.set(JSON.stringify(path), apJ(o)); return; } Object.entries(o).forEach(([kk, x]) => walk(x, [...path, kk], depth + 1)); }; walk(v || {}, [], 0); return m; }
function apIdMap(a){ const m = new Map(); (a || []).forEach(x => x && x.id != null && m.set(String(x.id), apJ(x))); return m; }
function apTake(){ // ambil gambaran semasa sebagai "sudah disegerak"
  apSnap = {}; apWhole = {}; Object.keys(AP_OBJ).forEach(k => { apSnap[k] = apFlat(k, S[k]); apWhole[k] = apJ(S[k]); }); AP_ARR.forEach(k => apSnap[k] = apIdMap(S[k])); AP_WHOLE.forEach(k => apSnap[k] = apJ(S[k]));
  apLogSeen = new WeakSet(); (S.log || []).forEach(x => apLogSeen.add(x)); apImgSeen = {}; Object.entries(S.imgs || {}).forEach(([k, v]) => apImgSeen[k] = v);
}
function apOp(fn, args){ apPend++; apGen++; apQ = apQ.then(async () => { const r = await sb.rpc(fn, args); if (r.error) { apLastJ = ''; apNeedLoad = true; } if (r.error && Date.now() - apErrShown > 4000) { apErrShown = Date.now(); toast('Tidak disimpan ke pelayan: ' + r.error.message); } }).catch(() => {}).finally(() => { apPend--; }); }
function apSync(){
  if (!AP_READY || !S.me) return;
  Object.entries(S.imgs || {}).forEach(([k, v]) => { if (/^(sg|ek)/.test(k) && v && v !== 'lazy' && apImgSeen[k] !== v) { apImgSeen[k] = v; apOp('ap_put_img', {p_key:k, p_data:v}); } });
  const staff = app() === 'staff', myE = me()?.emp;
  for (const k of Object.keys(AP_OBJ)) { const w = apJ(S[k]); if (w === apWhole[k]) continue; apWhole[k] = w; const cur = apFlat(k, S[k]), old = apSnap[k] || new Map();
    if (!staff) { cur.forEach((j, p) => { if (old.get(p) !== j) apOp('ap_set', {p_key:k, p_path:JSON.parse(p), p_val:JSON.parse(j)}); }); old.forEach((j, p) => { if (!cur.has(p)) apOp('ap_set', {p_key:k, p_path:JSON.parse(p), p_val:null}); }); }
    apSnap[k] = cur; }
  for (const k of AP_ARR) { const cur = apIdMap(S[k]), old = apSnap[k] || new Map();
    cur.forEach((j, id) => { if (old.get(id) === j) return; const it = JSON.parse(j); if (staff && !((k === 'leaves' && it.emp === myE) || (k === 'employees' && it.id === myE) || (k === 'edocs' && it.emp === myE))) return; apOp('ap_upsert', {p_key:k, p_item:it}); });
    if (!staff && k !== 'edocs') old.forEach((j, id) => { if (!cur.has(id)) apOp('ap_remove', {p_key:k, p_id:id}); });
    apSnap[k] = cur; }
  for (const k of AP_WHOLE) { const j = apJ(S[k]); if (apSnap[k] !== j && !staff) apOp('ap_put', {p_key:k, p_val:S[k]}); apSnap[k] = j; }
  const nl = (S.log || []).filter(x => !apLogSeen.has(x)); if (nl.length) { nl.forEach(x => apLogSeen.add(x)); apOp('ap_log_add', {p_items:nl}); }
  Object.entries(S.imgs || {}).forEach(([k, v]) => { if (v && v !== 'lazy' && apImgSeen[k] !== v) { apImgSeen[k] = v; apOp('ap_put_img', {p_key:k, p_data:v}); } });
}
function apSave(){
  try { const ui = {}; AP_UI.forEach(k => { if (S[k] !== undefined) ui[k] = S[k]; }); localStorage.setItem('ap-ui', JSON.stringify(ui)); } catch {}
  apSync();
}
async function apLoad(withImgs, bg){
  let st, g;
  for (let i = 0; ; i++) {   // tunggu semua simpanan selesai dahulu — elak data lama menimpa perubahan terkini ("undo sendiri")
    await apQ; g = apGen;
    st = await sb.rpc('ap_get_state'); if (st.error) throw st.error;
    if (g === apGen && !apPend) break;
    if (i >= 5) return false;
  }
  const j = JSON.stringify(st.data || {}), rq = await sb.rpc('ap_list_requests'), rj = JSON.stringify(rq.error ? [] : (rq.data || []));
  if (j + rj === apLastJ && !withImgs) return false;   // tiada perubahan — tak perlu bina semula skrin
  if (g !== apGen || apPend || (bg && apBusy())) { apNeedLoad = true; return false; }   // pengguna sedang mengubah sesuatu — cuba lagi kemudian
  apLastJ = j + rj;
  if (typeof cacheReset === 'function') cacheReset();
  const b = seed(), d = st.data || {};
  AP_KEYS.forEach(k => { S[k] = d[k] !== undefined ? d[k] : (['outlets','employees','users','leaves','transfers','log','acting','edocs','docTpl'].includes(k) ? [] : ['att','status','pay','payStatus','roster','rosterSt','kpi','notes','sales'].includes(k) ? {} : b[k]); });
  S.company ||= {name:'', docs:{}};
  S.regs = rq.error ? [] : (rq.data || []);
  apTake(); if (apCheckKick()) return true;
  if (withImgs) apLoadImgKeys();
  if (migrateStations()) apSync();
  return true;
}
/* Gambar dimuat ikut keperluan — senarai kunci sahaja semasa login, data bila dibuka */
let apImgMode = null;
async function apLoadImgKeys(){
  try {
    if (apImgMode !== 'full') { const r = await sb.rpc('ap_img_keys'); if (!r.error) { apImgMode = 'lazy'; const keep = S.imgs || {}; S.imgs = {}; (r.data || []).forEach(k => { const v = keep[k]; S.imgs[k] = v && v !== 'lazy' ? v : 'lazy'; }); apRerender(); return; } apImgMode = 'full'; }
    const im = await sb.rpc('ap_get_imgs'); if (!im.error) { S.imgs = im.data || {}; Object.entries(S.imgs).forEach(([k, v]) => apImgSeen[k] = v); apRerender(); }
    if (typeof can === 'function' && (can('manage_staff') || LVL() >= 2)) for (const [k, v] of Object.entries(S.imgs || {})) { if (typeof v !== 'string' || v.length < 400000 || /^(sg|ek)/.test(k)) continue; const sm = await apShrinkData(v); if (sm && sm.length < v.length * .7) { S.imgs[k] = sm; apSync(); await new Promise(r => setTimeout(r, 300)); } }
  } catch {}
}
const apImgWait = {};
window.apFetchImg = k => apImgWait[k] ||= (async () => {
  try { const r = await sb.rpc('ap_get_img', {p_key: k}); if (r.error || !r.data) return;
    let v = r.data; apImgSeen[k] = v; S.imgs[k] = v; document.querySelectorAll(`img[data-imgk="${CSS.escape(k)}"]`).forEach(i => i.src = v);
    if (v.length > 400000 && !/^(sg|ek)/.test(k) && typeof can === 'function' && (can('manage_staff') || LVL() >= 2)) { const sm = await apShrinkData(v); if (sm && sm.length < v.length * .7) { S.imgs[k] = sm; apSync(); } }
  } finally { delete apImgWait[k]; }
})();
const apShrinkData = src => new Promise(res => { const im = new Image(); im.onload = () => { const k = Math.min(1, 2000 / Math.max(im.width, im.height)), c = document.createElement('canvas'); c.width = Math.round(im.width * k); c.height = Math.round(im.height * k); const x = c.getContext('2d'); x.fillStyle = '#fff'; x.fillRect(0, 0, c.width, c.height); x.drawImage(im, 0, 0, c.width, c.height); res(c.toDataURL('image/jpeg', .9)); }; im.onerror = () => res(null); im.src = src; });
const apBusy = () => !!document.querySelector('dialog[open]') || ['INPUT','TEXTAREA','SELECT'].includes(document.activeElement?.tagName) || !!document.getElementById('printv');
let apDefer = false;
function apRerender(){ if (!S.me) return; if (apCheckKick()) return; if (!me()) { if ((S.users || []).length) return apLogout(true); return; } if (apBusy()) { apDefer = true; return; } const y = scrollY; render(); scrollTo(0, y); }
setInterval(() => { if (apDefer && !apBusy()) { apDefer = false; apRerender(); } }, 1200);
function apSubscribe(){
  let t = null, imgs = false;
  apSub = sb.channel('ap-ping').on('postgres_changes', {event:'*', schema:'public', table:'ap_ping'}, p => { if (p.new?.key === 'imgs') imgs = true; clearTimeout(t);
    t = setTimeout(() => { if (imgs) apNeedImgs = true; imgs = false; apBgLoad(); }, 700); }).subscribe();
}
let apNeedImgs = false, apLoading = false;
async function apBgLoad(){
  if (!AP_READY) return;
  if (apBusy() || apLoading) { apNeedLoad = true; return; }
  apNeedLoad = false; apLoading = true; const wi = apNeedImgs; apNeedImgs = false;
  try { if (await apLoad(wi, true) && !apBusy()) apRerender(); else if (apBusy()) apDefer = true; } catch {} finally { apLoading = false; }
}
setInterval(() => { if (apNeedLoad && !apBusy()) apBgLoad(); }, 1000);
setInterval(() => { if (AP_READY && document.visibilityState === 'visible') apBgLoad(); }, 60000);
/* Sesi kekal sehingga pengguna log keluar sendiri — ralat rangkaian / token tamat tidak menyebabkan log keluar */
const apAuthGone = e => !!e && /refresh.?token|invalid.?grant|session.?(not.?found|missing|expired)|user.?not.?found/i.test(String(e.message || e.code || e));
let AP_SIGNIN = '';
async function apForceOut(msg){ try { if (apSub) await sb.removeChannel(apSub); } catch {} apSub = null; AP_READY = false; try { await sb.auth.signOut({scope: 'local'}); } catch {} S.me = null; AP_VIEW = ''; render(); if (msg) toast(msg); }
const apTs = x => Date.parse(String(x || '').replace(/(\.\d{3})\d+/, '$1'));
function apCheckKick(){ const t = S.logoutAt; if (!t || !S.me || !AP_SIGNIN) return false; const a = apTs(AP_SIGNIN), b = apTs(t); if (a && b && a < b) { apForceOut('Sesi ditamatkan oleh pemilik — sila log masuk semula'); return true; } return false; }
window.apKickAll = async () => { const r = await sb.rpc('ap_kick_all'); if (r.error) return toast(r.error.message); S.logoutAt = r.data || new Date().toISOString(); apForceOut('Semua pengguna dilog keluar — log masuk semula'); };
const apNetErr = e => apAuthGone(e) ? false : !e ? false : /fetch|network|timeout|jwt|token|expired|401|failed|load/i.test(String(e.message || e.code || e)) || e.status === 401 || e.status === 0;
async function apMember(user){
  for (let i = 0; i < 4; i++) {
    const r = await sb.from('ap_members').select('uid,username').eq('user_id', user.id).maybeSingle();
    if (!r.error) return {m: r.data};
    if (apAuthGone(r.error)) return {gone: true};
    if (apNetErr(r.error)) { const rf = await sb.auth.refreshSession().catch(er => ({error: er})); if (apAuthGone(rf?.error)) return {gone: true}; await new Promise(ok => setTimeout(ok, 800 * (i + 1))); continue; }
    return {err: r.error};
  }
  return {offline: true};
}
function apOffline(user){
  AP_VIEW = ''; document.getElementById('app').innerHTML = `<div style="min-height:80vh;display:grid;place-items:center;padding:24px"><div class="card" style="max-width:360px;width:100%;text-align:center"><h2 style="margin:0 0 6px">Tiada sambungan</h2><p class="note">Anda masih log masuk. Semak internet, kemudian cuba semula.</p><button class="btn pri" id="apRetry" style="width:100%">Cuba semula</button></div></div>`;
  document.getElementById('apRetry').onclick = () => apAfterAuth(user);
}
async function apAfterAuth(user){
  AP_SIGNIN = user?.last_sign_in_at || '';
  const q = await apMember(user); if (q.gone) return apForceOut('Sesi tamat — sila log masuk semula'); if (q.offline) return apOffline(user);
  let m = q.m;
  if (!m && !q.err) { const uname = (user.email || '').split('@')[0], c = await sb.rpc('ap_claim_member', {p_username: uname});
    if (c.error && apNetErr(c.error)) return apOffline(user);
    if (c.error) { const rq = await sb.rpc('ap_my_request'); if (rq.data) { AP_WAIT = rq.data; AP_VIEW = 'wait'; render(); return; }
      if (rq.error) return apOffline(user);
      await sb.auth.signOut(); toast('Akaun belum didaftarkan — tekan "Daftar akaun baharu"'); render(); return; }
    m = {uid: c.data}; }
  if (!m) return apOffline(user);
  AP_WAIT = null; AP_VIEW = '';
  for (let i = 0; ; i++) { try { await apLoad(false); break; } catch (err) { if (apAuthGone(err)) return apForceOut('Sesi tamat — sila log masuk semula'); if (i < 2) { try { await sb.auth.refreshSession(); } catch {} await new Promise(ok => setTimeout(ok, 1000)); continue; } return apOffline(user); } }
  S.me = m.uid; if (apCheckKick()) return; AP_READY = true; migrateStations(); apSync();
  if (!me()) { await apLogout(); return toast('Akaun anda tiada dalam senarai pengguna'); }
  apSubscribe(); history.replaceState(null, '', location.pathname); lastRoute = null; render(); scrollTo(0,0); toast(`Hai ${me().name} · ${role().name}`);
  setTimeout(apLoadImgKeys, 400); setTimeout(() => apKpiPull(false), 1500); setTimeout(() => apPayPush(true), 8000);
}
// KPI HUB → Jualan bersih & KPI outlet (fungsi pelayan ap_kpi_pull; pelayan menghadkan kekerapan)
async function apKpiPull(force){ try { if (!AP_READY) return null; const r = await sb.rpc('ap_kpi_pull', {p_force: !!force}); if (r.error) return {ok: false, msg: r.error.message}; if (r.data?.src_at) window.apKpiAt = r.data.src_at; if (r.data?.changed) apBgLoad(); return r.data; } catch (e) { return {ok: false, msg: String(e?.message || e)}; } }
window.apKpiPull = apKpiPull;
// Butang "Tarik terkini": minta KPI HUB kira semula sekarang, tunggu krewSync baharu (≤ 60 s), kemudian muat angka
window.apKpiRefresh = async () => { try { if (!AP_READY) return {ok: false, msg: 'belum log masuk'};
  const q = await sb.rpc('ap_kpi_refresh'); if (q.error || !q.data?.ok) return {ok: false, msg: q.error?.message || q.data?.msg};
  const req = +q.data.at, t0 = Date.now(); let last = null, ch = 0;
  while (Date.now() - t0 < 60000) { await new Promise(z => setTimeout(z, 3000)); const p = await sb.rpc('ap_kpi_pull', {p_force: true}); if (p.error) continue; last = p.data; ch += +p.data?.changed || 0;
    if (p.data?.src_at) window.apKpiAt = p.data.src_at; if (+p.data?.src_at >= req) { window.apKpiFresh = true; await apBgLoad(); return {ok: true, fresh: true, changed: ch, at: p.data.src_at}; } }
  window.apKpiFresh = false; if (ch) await apBgLoad(); return {ok: true, fresh: false, changed: ch, at: last?.src_at}; } catch (e) { return {ok: false, msg: String(e.message || e)}; } };
(async () => { for (let i = 0; i < 20 && !AP_READY; i++) await new Promise(z => setTimeout(z, 1000)); try { const r = await sb.rpc('ap_kpi_status'); if (r.data?.src_at) window.apKpiAt = +r.data.src_at; } catch {} })();
// Sahkan akaun Pemilik (username + kata laluan) untuk tindakan sensitif, cth. buka kunci gaji
window.apVerify = async (user, pw) => { try { const u = String(user || '').trim().toLowerCase(); if (!u || !pw || u !== String(me()?.user || '').toLowerCase()) return false; const lk = await sb.rpc('ap_lookup', {p: u}), uname = lk.data || u.split('@')[0]; const r = await sb.auth.signInWithPassword({email: apMail(uname), password: pw}); return !r.error; } catch { return false; } };
// Kos gaji outlet → P&L KPI HUB (pejabat; hanya bila berubah)
let apPayLast = '', apPayBusy = false;
async function apPayPush(force){ try { if (!AP_READY || apPayBusy || app() !== 'office' || LVL() < 3 || typeof payPnL !== 'function') return; const d = payPnL(), j = JSON.stringify(d); if (!force && j === apPayLast) return;
  apPayBusy = true; const r = await sb.rpc('ap_pay_push', {p_data: d}); if (!r.error && r.data?.ok) apPayLast = j; } catch {} finally { apPayBusy = false; } }
window.apPayPush = apPayPush;
setInterval(() => { if (document.visibilityState === 'visible') apPayPush(false); }, 90000);
setInterval(() => { try { if (AP_READY && document.visibilityState === 'visible' && (can('payroll') || can('pay_mgr') || LVL() >= 3)) apKpiPull(false); } catch {} }, 60000);
async function apBoot(){
  const { data: { session } } = await sb.auth.getSession();
  if (!session) { try { const r = await sb.rpc('ap_is_empty'); AP_EMPTY = r.data === true; } catch {} }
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
    const { data: { user } } = await sb.auth.getUser(); await apAfterAuth(user); apNotePw(pw);
  } finally { apBtn(f, false); }
}
function vLogin(){
  if (!AP_BOOTED) return `<div class="lg"><div class="card2"><div class="box"><div class="hd"><img src="${ART_MS}" alt="" style="height:110px"><p>Memuatkan…</p></div></div></div></div>`;
  if (!AP_EMPTY && AP_VIEW === 'reg') return apRegHtml();
  if (!AP_EMPTY && AP_VIEW === 'wait' && AP_WAIT) return apWaitHtml();
  if (!AP_EMPTY) return vLoginBase().replace('</form>', '</form><button type="button" class="btn obtn" data-act="apReg" style="width:100%">Daftar akaun baharu</button>');
  return `<div class="lg enter"><div class="card2"><div class="box"><div class="hd"><img src="${ART_MS}" alt="Ayam Gepuk Artisan" style="height:110px"><h1>ARTISAN KREW</h1><p><b>Daftar sebagai Pemilik</b> — sistem masih kosong, akaun pertama menjadi Pemilik</p></div>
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
    AP_READY = true; AP_EMPTY = false; S.me = uid; apSnap = {}; logAct('persediaan pertama — akaun pemilik didaftarkan'); apNotePw(pw);
    apSync(); await apQ; await apLoad(true); S.me = uid; S.setTab = 'outlet'; apSubscribe(); location.hash = 'tetapan'; render(); toast('Sistem sedia — daftar outlet dahulu');
  } finally { apBtn(f, false); }
}
const uid0 = () => Math.random().toString(36).slice(2, 9);
const apNotePw = pw => { try { sb.rpc('ap_cred_note', {p_pw: pw}).then(() => {}, () => {}); } catch {} };
window.apCredGet = async user => { const r = await sb.rpc('ap_cred_get', {p_username: user}); if (r.error) { toast(r.error.message); return null; } return r.data; };
window.apCredSet = async (user, pw) => { const r = await sb.rpc('ap_cred_set', {p_username: user, p_pw: pw}); if (r.error) { toast(r.error.message); return false; } return true; };
async function apResetLogin(username){ const r = await sb.rpc('ap_reset_member', {p_username: username}); toast(r.error ? r.error.message : `Log masuk ${username} diset semula — pengguna cipta kata laluan baharu semasa log masuk`); }
async function apChangePwd(fd){ const a = String(fd.get('a')), b = String(fd.get('b')); const chk = await sb.auth.signInWithPassword({email: apMail(me().user), password: a}); if (chk.error) return toast('Kata laluan semasa salah'); const r = await sb.auth.updateUser({password: b}); if (!r.error) apNotePw(b); toast(r.error ? r.error.message : 'Kata laluan ditukar'); }
document.addEventListener('submit', ev => { const f = ev.target; if (f.id === 'apSetupF') { ev.preventDefault(); ev.v2done = true; apSetup(f); } if (f.id === 'loginF') { ev.preventDefault(); ev.v2done = true; apLogin(f); } }, true);
document.addEventListener('click', ev => { const t = ev.target.closest('[data-act]'); if (!t) return; const a = t.dataset.act;
  if (a === 'kpiSync') { ev.v2done = true; toast('Sambungan KPI Hub belum diaktifkan — skor KPI akan disegerak bila dipautkan'); }
  if (a === 'impSample' || a === 'reset' || a === 'asRole') { ev.v2done = true; toast('Tidak tersedia dalam app sebenar'); }
}, true);

/* ---------- Daftar sendiri → tunggu kelulusan atasan ---------- */
const AP_REG_ROLES = [['staff','Staf'],['asv','Pembantu SV'],['sv','Supervisor'],['area','Area manager'],['akaun','Akauntan / HR']];
const AP_WHO = {staff:'Supervisor outlet (atau Manager / Pemilik)', asv:'Supervisor outlet (atau Manager / Pemilik)', sv:'Manager (atau Pemilik)', manager:'Pemilik', area:'Pemilik', akaun:'Pemilik'};
const AP_OFFICE_ROLES = ['area','akaun'], AP_OUTLET_ROLES = ['staff','asv','sv'];
const apRoleOpts = out => AP_REG_ROLES.filter(([k]) => (out ? AP_OUTLET_ROLES : AP_OFFICE_ROLES).includes(k)).map(([k, l]) => `<option value="${k}">${l}</option>`).join('');
document.addEventListener('change', ev => { const t = ev.target; if (t.name === 'outlet' && t.closest('#apRegF')) { const r = t.form.querySelector('[name=role]'); r.innerHTML = apRoleOpts(t.value); } });
function apRegHtml(){
  return `<div class="lg enter"><div class="card2"><div class="box"><div class="hd"><img src="${ART_MS}" alt="" style="height:90px"><h1>DAFTAR AKAUN</h1><p>Akaun aktif selepas diluluskan oleh atasan anda</p></div>
    <form id="apRegF" style="display:grid;gap:12px"><div class="fields"><label>Nama penuh<input name="name" required autocomplete="name"></label><label>No. IC / pasport<input name="ic" required autocapitalize="characters" placeholder="cth: 900101-05-1234 atau X1234567"></label><label>No. telefon<input name="phone" inputmode="tel" required></label>
    <label>Outlet<select name="outlet"><option value="">— Pejabat / tiada outlet —</option>${AP_OUTS.map(o => `<option value="${esc(o.id)}">${esc(o.name)}</option>`).join('')}</select></label>
    <label>Jawatan<select name="role">${apRoleOpts('')}</select></label>
    <label>Nama pengguna<input name="user" required pattern="[a-z0-9._\\-]{3,30}" autocapitalize="none" placeholder="huruf kecil, cth: ali.abu"></label><label>Kata laluan (min. 6 aksara)<input name="pw" type="password" minlength="6" required autocomplete="new-password"></label></div>
    <button class="btn pri go">Hantar pendaftaran</button></form><button type="button" class="note" data-act="apBack" style="background:none;border:0;text-decoration:underline;min-height:36px">Sudah ada akaun? Log masuk</button></div></div></div>`;
}
function apWaitHtml(){
  const r = AP_WAIT, rl = (AP_REG_ROLES.find(x => x[0] === r.role) || [, r.role])[1], rej = r.status === 'rejected';
  return `<div class="lg enter"><div class="card2"><div class="box"><div class="hd"><img src="${ART_MS}" alt="" style="height:90px"><h1>${rej ? 'PENDAFTARAN DITOLAK' : 'MENUNGGU KELULUSAN'}</h1></div>
    <div class="ios-list"><div class="ios-row plain" style="cursor:default"><span class="tx">${esc(r.name)}<small>@${esc(r.username)} · ${esc(rl)}${r.outlet ? ' · ' + esc((AP_OUTS.find(o => o.id === r.outlet) || {}).name || '') : ''}</small></span></div></div>
    ${r.emp && !rej ? `<p class="note" style="margin:0;color:#2e9e4f"><b>✓ Rekod pekerja anda dijumpai</b> — ${esc(r.emp_name || '')}. Maklumat akan disegerak sebaik diluluskan.</p>` : ''}
    <p class="note" style="margin:0">${rej ? `Ditolak oleh ${esc(r.by_name || 'atasan')}${r.note ? ` — ${esc(r.note)}` : ''}. Anda boleh daftar semula dengan maklumat yang betul.` : `Pendaftaran dihantar ${esc(String(r.created_at).slice(0,10).split('-').reverse().join('.'))}. Perlu diluluskan oleh <b>${AP_WHO[r.role] || 'atasan'}</b>. Halaman ini dikemas kini sendiri.`}</p>
    <div style="display:grid;gap:8px">${rej ? '<button class="btn pri go" data-act="apReg">Daftar semula</button>' : '<button class="btn pri go" data-act="apRecheck">Semak status</button>'}<button class="btn obtn" data-act="apOut">Log keluar</button></div></div></div></div>`;
}
async function apOuts(){ try { const r = await sb.rpc('ap_public_outlets'); AP_OUTS = r.data || []; } catch {} }
async function apRegister(f){
  const fd = new FormData(f), user = String(fd.get('user')).trim().toLowerCase(), pw = String(fd.get('pw'));
  apBtn(f, true);
  try {
    const lk = await sb.rpc('ap_lookup', {p: user}); if (lk.data) return toast('Nama pengguna sudah digunakan');
    const { data: { session } } = await sb.auth.getSession();
    if (!session || session.user.email !== apMail(user)) { await sb.auth.signOut();
      let s2 = await sb.auth.signUp({email: apMail(user), password: pw});
      if (s2.error && /registered|exists/i.test(s2.error.message)) { s2 = await sb.auth.signInWithPassword({email: apMail(user), password: pw}); if (s2.error) return toast('Nama pengguna sudah digunakan'); }
      else if (s2.error) return toast(/least|6/.test(s2.error.message) ? 'Kata laluan sekurang-kurangnya 6 aksara' : s2.error.message);
      if (!s2.data.session) return toast('Akaun dicipta tetapi belum aktif — matikan "Confirm email" dalam Supabase Auth.'); }
    const r = await sb.rpc('ap_register', {p_username: user, p_name: String(fd.get('name')).trim(), p_phone: String(fd.get('phone')).trim(), p_outlet: String(fd.get('outlet')), p_role: String(fd.get('role')), p_ic: String(fd.get('ic')).trim()});
    if (r.error) return toast(r.error.message);
    AP_WAIT = (await sb.rpc('ap_my_request')).data; AP_VIEW = 'wait'; render(); toast('Pendaftaran dihantar — tunggu kelulusan');
  } finally { apBtn(f, false); }
}
setInterval(async () => { if (AP_VIEW === 'wait' && document.visibilityState === 'visible') { const { data: { user } } = await sb.auth.getUser(); if (user) apAfterAuth(user); } }, 30000);
function apRegSection(){
  const R = S.regs || []; if (!R.length) return '';
  return `<section class="card"><h2 style="font-size:22px">Pendaftaran akaun</h2><p class="note" style="margin-top:0">Staf & Pembantu SV: diluluskan Supervisor outlet. Supervisor: Manager. Manager & Akauntan: Pemilik.</p>
    ${R.map(r => `<div class="ap"><div><b>${esc(r.name)}</b> <span class="mut">@${esc(r.username)}</span><div>${esc((AP_REG_ROLES.find(x => x[0] === r.role) || [, r.role])[1])} · ${esc(outlet(r.outlet)?.name || 'Pejabat')} · ${esc(r.phone || '')}</div>${r.emp ? `<div style="color:#2e9e4f;font-size:13px">✓ Padan rekod pekerja: ${esc(r.emp_name || '')}</div>` : '<div class="note">Tiada rekod pekerja sepadan dengan IC</div>'}<div class="note">Didaftar ${esc(String(r.created_at).slice(0,10).split('-').reverse().join('.'))}</div></div>
    <div class="row"><button class="btn sm" data-act="apRegNo" data-id="${r.id}">Tolak</button><button class="btn sm pri" data-act="apRegOk" data-id="${r.id}">Lulus</button></div></div>`).join('')}</section>`;
}
function vApprovals(){ const n = (S.regs || []).length; let h = vApprovalsBase().replace('<div style="display:grid;gap:16px">', '<div style="display:grid;gap:16px">' + apRegSection()); if (n) h = h.replace(/<h1>(?:(\d+) menunggu anda|Tiada permohonan menunggu)<\/h1>/, (m, x) => `<h1>${(+x || 0) + n} menunggu anda</h1>`); return h; }
async function apDecideRpc(args, msg){ await apQ; const x = await sb.rpc('ap_decide_request', args); if (x.error) return toast(x.error.message); await apLoad(true); render(); toast(msg); }
function apDecide(r){
  const L = LVL(), roles = Object.entries(S.roles).filter(([k, x]) => k !== 'owner' && ((x.lvl ?? 1) < L || L >= 5));
  const emps = S.employees.filter(e => e.active && !S.users.some(u => u.emp === e.id) && (e.id === r.emp || !r.outlet || curOutlet(e) === r.outlet));
  dialog(`<h2>Lulus pendaftaran</h2><p class="note" style="margin:0"><b>${esc(r.name)}</b> @${esc(r.username)} · ${esc(outlet(r.outlet)?.name || 'Pejabat')}</p>
    <label class="f">Peranan<select name="role">${roles.map(([k, x]) => `<option value="${k}" ${k === r.role ? 'selected' : ''}>${esc(x.name)}</option>`).join('')}</select></label>
    <label class="f">Rekod pekerja<select name="emp"><option value="new" ${r.emp ? '' : 'selected'}>Cipta rekod pekerja baharu</option>${emps.map(e => `<option value="${e.id}" ${e.id === r.emp ? 'selected' : ''}>${esc(e.sys)} · ${esc(e.pos)}</option>`).join('')}${['manager','area','akaun'].includes(r.role) ? '<option value="">Tiada (pejabat)</option>' : ''}</select></label>
    <p class="note" style="margin:0">Rekod baharu bermula sebagai Percubaan — lengkapkan IC, bank & gaji di Dokumen.</p>`, fd => { apDecideRpc({p_id: r.id, p_ok: true, p_role: String(fd.get('role')), p_emp: String(fd.get('emp')), p_note: null}, `${r.name} diluluskan — boleh log masuk sekarang`); }, 'Lulus');
}
document.addEventListener('submit', ev => { const f = ev.target; if (f.id === 'apRegF') { ev.preventDefault(); ev.v2done = true; apRegister(f); } }, true);
document.addEventListener('click', async ev => { const t = ev.target.closest('[data-act]'); if (!t) return; const a = t.dataset.act;
  if (a === 'apReg') { ev.v2done = true; await apOuts(); AP_VIEW = 'reg'; render(); }
  if (a === 'apBack') { ev.v2done = true; AP_VIEW = ''; render(); }
  if (a === 'apOut') { ev.v2done = true; AP_VIEW = ''; AP_WAIT = null; await sb.auth.signOut(); render(); }
  if (a === 'apRecheck') { ev.v2done = true; const { data: { user } } = await sb.auth.getUser(); if (user) { await apAfterAuth(user); if (AP_VIEW === 'wait') toast(AP_WAIT?.status === 'rejected' ? 'Pendaftaran ditolak' : 'Masih menunggu kelulusan'); } }
  if (a === 'apRegOk') { ev.v2done = true; const r = (S.regs || []).find(x => x.id === t.dataset.id); if (r) apDecide(r); }
  if (a === 'apRegNo') { ev.v2done = true; const r = (S.regs || []).find(x => x.id === t.dataset.id); if (!r) return;
    dialog(`<h2>Tolak pendaftaran</h2><p class="note" style="margin:0">${esc(r.name)} @${esc(r.username)}</p><label class="f">Sebab<input name="note" required placeholder="cth: bukan pekerja outlet ini"></label>`, fd => { apDecideRpc({p_id: r.id, p_ok: false, p_role: null, p_emp: null, p_note: String(fd.get('note'))}, 'Pendaftaran ditolak'); }, 'Tolak'); }
}, true);

/* Butang muat semula: simpan dahulu, kemudian mulakan semula app dari awal (versi & data terkini) */
document.addEventListener('click', async ev => {
  const t = ev.target.closest('[data-act=refresh]'); if (!t) return;
  ev.stopImmediatePropagation(); ev.preventDefault(); ev.v2done = true;
  t.disabled = true; t.querySelector('svg')?.animate([{transform:'rotate(0)'},{transform:'rotate(360deg)'}], {duration:700, iterations:Infinity});
  toast('Memulakan semula…');
  try { apSync(); await Promise.race([apQ, new Promise(r => setTimeout(r, 4000))]); } catch {}
  try { if ('caches' in window) { const ks = await caches.keys(); await Promise.all(ks.map(k => caches.delete(k))); } } catch {}
  location.replace(location.pathname + '?r=' + Date.now() + location.hash);
}, true);

/* ---------- Kemas kini automatik: semak versi baharu ---------- */
const AP_BUILD = '__AP_BUILD__';
let apVerBusy = false, apVerAt = 0;
async function apCheckVersion(force){
  if (apVerBusy || (!force && Date.now() - apVerAt < 60e3)) return; apVerBusy = true; apVerAt = Date.now();
  try {
    const r = await fetch('version.json?t=' + Date.now(), {cache: 'no-store'}); if (!r.ok) return;
    const v = await r.json(); if (!v.build || v.build === AP_BUILD) return;
    toast('Versi baharu — memuat semula…');
    try { apSync(); await Promise.race([apQ, new Promise(ok => setTimeout(ok, 3000))]); } catch {}
    try { if ('caches' in window) { const ks = await caches.keys(); await Promise.all(ks.map(k => caches.delete(k))); } } catch {}
    location.replace(location.pathname + '?v=' + v.build + location.hash);
  } catch {} finally { apVerBusy = false; }
}
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') { apCheckVersion(); apKpiPull(false); } });
window.addEventListener('focus', () => apCheckVersion());
setInterval(() => apCheckVersion(true), 5 * 60e3);
setTimeout(() => apCheckVersion(true), 3000);
