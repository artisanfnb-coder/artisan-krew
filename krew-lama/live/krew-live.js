/* ======================= DATA SEBENAR · SUPABASE (pangkalan data bersama 3 sistem) ======================= */
const LIVE = true;
const DEMO_LOGIN = false;
const SB_URL = '__SB_URL__', SB_KEY = '__SB_KEY__', SB_DOMAIN = '__SB_DOMAIN__';
const sb = window.supabase.createClient(SB_URL, SB_KEY, { auth: { persistSession: true, storageKey: 'artisan-krew-auth' } });
const AK_LOCAL = ['user','route','outletSel','detail','rosterDay','gps','now','v'];
const AK_LKEY = 'artisankrew-v1';
/* Keadaan kosong: struktur sama seperti reka bentuk, tanpa sebarang data contoh */
function blankState(){
  const s = seed(), out = {};
  for (const [k, v] of Object.entries(s)) {
    if (k === 'bench' || k === 'v') out[k] = v;
    else if (k === 'fin') { out.fin = {}; for (const [fk, fv] of Object.entries(v)) if (typeof fv !== 'object') out.fin[fk] = fk === 'hq' ? 0 : fv; }
    else if (Array.isArray(v)) out[k] = [];
    else if (v && typeof v === 'object') out[k] = {};
    else out[k] = v;
  }
  return Object.assign(out, { user: null, route: 'overview', now: Date.now(), outletSel: null, detail: null });
}
S = blankState();
try { const L = JSON.parse(localStorage.getItem(AK_LKEY) || '{}'); ['route','outletSel','rosterDay'].forEach(k => { if (k in L) S[k] = L[k]; }); } catch {}
let akReady = false, akDeferred = false, akSub = null, KREW_EMPTY = false, KREW_UID = null, KREW_BOOTED = false;
let akSynced = {}, akImgSynced = {}, akWq = Promise.resolve();
const kMail = u => `${String(u).trim().toLowerCase()}@${SB_DOMAIN}`;
function akQ(fn){
  akWq = akWq.then(fn).then(r => { if (r && r.error) throw r.error; }).catch(err => { console.error(err); toast('Gagal menyimpan: ' + (err.message || err), true); });
}
/* Pastikan setiap outlet & pekerja ada struktur yang diperlukan oleh paparan */
function ensureShape(){
  S.grants = S.grants || {}; S.sales = S.sales || {}; S.attHist = S.attHist || {}; S.fin = S.fin || {}; S.bal = S.bal || {}; S.imgs = S.imgs || {};
  (S.outlets || []).forEach(o => {
    o.docs = o.docs || {}; o.radius = +o.radius || 100;
    S.sales[o.id] = S.sales[o.id] || { forecast: 0, month: 0, yesterday: 0 };
    S.attHist[o.id] = S.attHist[o.id] || [0,0,0,0,0,0,0];
    S.fin[o.id] = S.fin[o.id] || { rent: 0, util: 0, other: 0 };
  });
  (S.employees || []).forEach(e => {
    e.rest = e.rest || []; e.salary = +e.salary || 0;
    S.bal[e.id] = S.bal[e.id] || { AL: { used: 0 }, MC: { ent: 14, used: 0 } };
  });
}
const save = () => {
  try { const L = {}; ['route','outletSel','rosterDay'].forEach(k => L[k] = S[k]); localStorage.setItem(AK_LKEY, JSON.stringify(L)); } catch {}
  if (!akReady || !KREW_UID) return;
  Object.keys(S).filter(k => !AK_LOCAL.includes(k) && k !== 'imgs' && S[k] != null).forEach(k => {
    const j = JSON.stringify(S[k]); if (akSynced[k] === j) return; akSynced[k] = j;
    akQ(() => sb.rpc('krew_put', { p_key: k, p_val: JSON.parse(j) }));
  });
  Object.entries(S.imgs || {}).forEach(([k, v]) => { if (!v || akImgSynced[k] === v) return; akImgSynced[k] = v; akQ(() => sb.rpc('krew_put_img', { p_key: k, p_data: v })); });
};
function akApplyRow(r){
  if (!r || !r.key || AK_LOCAL.includes(r.key)) return false;
  const j = JSON.stringify(r.value); if (akSynced[r.key] === j) return false;
  S[r.key] = r.value; akSynced[r.key] = j; return true;
}
async function krewLoad(imgs){
  const st = await sb.rpc('krew_get_state'); if (st.error) throw st.error;
  let ch = false; Object.entries(st.data || {}).forEach(([key, value]) => { ch = akApplyRow({ key, value }) || ch; });
  if (imgs !== false) ch = (await krewLoadImgs()) || ch;
  ensureShape(); return ch;
}
async function krewLoadImgs(){
  const im = await sb.rpc('krew_get_imgs'); let ch = false;
  Object.entries(im.data || {}).forEach(([k, v]) => { if (akImgSynced[k] !== v) { S.imgs[k] = v; akImgSynced[k] = v; ch = true; } });
  return ch;
}
function akBusy(){
  if ($('#modal')?.innerHTML.trim()) return true;
  const a = document.activeElement; if (a && /^(INPUT|TEXTAREA|SELECT)$/.test(a.tagName) && a.closest('#app')) return true;
  return [...document.querySelectorAll('#app input, #app textarea')].some(el => el.type === 'file' ? el.files?.length : (el.type === 'checkbox' ? el.checked !== el.defaultChecked : el.value !== el.defaultValue));
}
function akRender(){ ensureShape(); if (S.user && !emp(S.user)) { krewLogout(); return toast('Akaun anda tiada lagi dalam senarai pekerja', true); } if (akBusy()) akDeferred = true; else render(); }
setInterval(() => { if (akDeferred && !akBusy()) { akDeferred = false; render(); } }, 1500);
function krewSubscribe(){
  if (akSub) return;
  let tmr = null, wantImgs = false;
  akSub = sb.channel('krew-live')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'krew_ping' }, p => {
      if (p.new?.key === 'imgs') wantImgs = true;
      clearTimeout(tmr); tmr = setTimeout(async () => { const wi = wantImgs; wantImgs = false; try { if (await krewLoad(wi)) akRender(); } catch {} }, 400);
    })
    .subscribe();
}
/* Semakan berkala (sandaran jika sambungan masa nyata terputus) */
setInterval(async () => { if (akReady && KREW_UID && document.visibilityState === 'visible') { try { if (await krewLoad(false)) akRender(); } catch {} } }, 60000);

async function krewAfterAuth(user){
  KREW_UID = user.id;
  let m = (await sb.from('krew_members').select('emp_id,username').eq('user_id', user.id).maybeSingle()).data;
  if (!m) {
    const uname = (user.email || '').split('@')[0];
    const c = await sb.rpc('krew_claim_member', { p_username: uname });
    if (c.error) { await sb.auth.signOut(); KREW_UID = null; render(); return toast(c.error.message, true); }
    m = { emp_id: c.data, username: uname };
  }
  try { await krewLoad(); } catch (err) { toast('Data tidak dapat dimuatkan: ' + (err.message || err), true); return; }
  akReady = true; S.user = m.emp_id;
  if (!emp(S.user)) { await krewLogout(); return toast('Akaun anda tiada dalam senarai pekerja', true); }
  krewSubscribe(); save(); render();
}
async function krewBoot(){
  try { const r = await sb.rpc('krew_is_empty'); KREW_EMPTY = r.data === true; } catch {}
  const { data: { session } } = await sb.auth.getSession();
  KREW_BOOTED = true;
  if (session && !KREW_EMPTY) await krewAfterAuth(session.user); else render();
}
async function krewLogout(){
  try { if (akSub) await sb.removeChannel(akSub); } catch {}
  akSub = null; await sb.auth.signOut(); KREW_UID = null; akReady = false; akSynced = {}; akImgSynced = {};
  S = blankState(); render();
}
function kBtnBusy(f, on){ const b = f.querySelector('button.btn-primary, button[type=submit]'); if (b) { b.disabled = on; b.dataset.t = b.dataset.t || b.textContent; b.textContent = on ? 'Sila tunggu…' : b.dataset.t; } }
async function krewLogin(f){
  const idv = f.querySelector('#em').value.trim().toLowerCase(), pw = f.querySelector('#pw').value;
  kBtnBusy(f, true);
  try {
    const lk = await sb.rpc('krew_lookup', { p: idv });
    const uname = lk.data || idv.split('@')[0];
    let r = await sb.auth.signInWithPassword({ email: kMail(uname), password: pw });
    if (r.error) {
      if (!lk.data) return $('#lerr').classList.remove('hidden');
      const s = await sb.auth.signUp({ email: kMail(uname), password: pw });
      if (s.error) { if (/registered|exists/i.test(s.error.message)) return $('#lerr').classList.remove('hidden'); return toast(/least|6/.test(s.error.message) ? 'Log masuk kali pertama: cipta kata laluan sekurang-kurangnya 6 aksara' : s.error.message, true); }
      if (!s.data.session) return toast('Akaun dicipta tetapi belum aktif. Hubungi pemilik sistem.', true);
      toast('Kata laluan anda telah ditetapkan');
    }
    const { data: { user } } = await sb.auth.getUser();
    S.route = 'overview'; S.detail = null;
    await krewAfterAuth(user);
  } finally { kBtnBusy(f, false); }
}

/* ======================= SETUP PERTAMA (sistem kosong) ======================= */
function vSetup(){
  return `<main class="flex min-h-screen items-center justify-center bg-gradient-to-br from-brand-950 via-brand-900 to-brand-800 p-4">
  <div class="fade w-full max-w-md rounded-3xl bg-white p-8 shadow-2xl">
    <div class="mb-6 flex flex-col items-center text-center"><img src="${LOGO.mascot}" alt="Ayam Gepuk Artisan" class="h-28 w-auto" data-splash-target><h1 class="mt-4 text-2xl font-bold text-brand-900">${APP_NAME}</h1><p class="mt-1 text-xs font-semibold uppercase tracking-[.2em] text-gold-700">Persediaan pertama</p></div>
    <p class="mb-4 rounded-xl bg-sage-50 px-3 py-2 text-sm text-brand-900/70">Sistem masih kosong. Daftar akaun <b>Pemilik</b> dahulu, kemudian tambah outlet dan pekerja.</p>
    <form id="k-setup" class="space-y-3">
      <label class="block"><span class="label">Nama penuh</span><input name="name" class="input" required></label>
      <label class="block"><span class="label">Nama pengguna (untuk log masuk)</span><input name="username" class="input" required pattern="[a-z0-9._\\-]{3,30}" title="Huruf kecil, nombor, titik atau sengkang (3–30 aksara)" autocapitalize="none" spellcheck="false"></label>
      <label class="block"><span class="label">E-mel (pilihan)</span><input name="email" type="email" class="input"></label>
      <div class="grid grid-cols-2 gap-3"><label class="block"><span class="label">Kata laluan</span><input name="pw" type="password" minlength="6" class="input" required autocomplete="new-password"></label><label class="block"><span class="label">Ulang kata laluan</span><input name="pw2" type="password" minlength="6" class="input" required autocomplete="new-password"></label></div>
      <button class="btn-primary w-full">Daftar pemilik & mula</button>
    </form>
  </div></main>`;
}

/* ======================= KUNCI MASUK DATA: OUTLET & PEKERJA ======================= */
const kCanOutlet = () => me()?.role === 'owner';
const kCanEmp = () => ['owner','manager','accountant','oic'].includes(me()?.role);
const kOutletAct = () => me()?.role === 'owner' ? `<button class="btn-soft" data-go="tetapan">Urus cawangan di Tetapan →</button>` : '';
const kEmpAct = () => kCanEmp() ? `<button class="btn-primary" data-a="k-addemp">+ Tambah pekerja</button>` : '';
const kAttr = v => esc(v ?? '');
function kHqCard(){
  if (!['owner','accountant','manager'].includes(me()?.role)) return '';
  const hq = S.employees.filter(e => !e.outlet);
  return `<div class="mt-6">` + card(`Pengurusan HQ (tanpa outlet) <span class="ml-1 text-xs font-medium text-brand-900/50">${hq.length} orang</span>`, hq.length ? `<ul class="divide-y divide-sage-100">${hq.map(e => `<li><button class="flex w-full items-center gap-3 py-2.5 text-left hover:bg-sage-50" data-a="detail" data-id="${e.id}">${av(e.name)}<div><div class="text-sm font-semibold">${esc(e.name)}</div><div class="text-xs text-brand-900/50">${esc(e.pos || '')} · ${ROLE[e.role]}${e.username ? ' · @' + esc(e.username) : ''}</div></div></button></li>`).join('')}</ul>` : empty('Tiada.')) + `</div>`;
}
function kEmpDetailAct(e){
  if (!kCanEmp()) return '';
  return `<div class="flex flex-wrap gap-2">${kGrantBtn(e)}<button class="btn-soft min-h-0 px-3 py-2 text-sm" data-a="k-editemp" data-id="${e.id}">Kemas kini maklumat</button>${e.username && (['owner','manager','accountant'].includes(me().role) || (me().role === 'oic' && e.outlet === me().outlet && ['staff','supervisor'].includes(e.role))) && e.id !== me().id ? `<button class="btn-ghost min-h-0 px-3 py-2 text-sm" data-a="k-resetlogin" data-id="${e.id}">Set semula log masuk</button>` : ''}${me().role === 'owner' && e.id !== me().id ? `<button class="btn-danger min-h-0 px-3 py-2 text-sm" data-a="k-delemp" data-id="${e.id}">Padam</button>` : ''}</div>`;
}
const kTeamOk = () => { const u = me(); return u && (['owner','manager','accountant','oic'].includes(u.role) || (u.role === 'supervisor' && S.grants?.[u.id]?.on)); };
const kNoStaffAccess = () => me()?.role === 'supervisor' && !kTeamOk();
const kNoAccessView = () => head('Pekerja', '') + card('', `<div class="py-6 text-center"><div class="text-3xl">🔒</div><div class="mt-2 font-semibold">Akses data staf memerlukan kebenaran Supervisor (SV)</div><p class="mt-1 text-sm text-brand-900/60">Minta SV outlet anda buka profil anda dan tekan <b>Benarkan akses data staf</b>.</p></div>`);
function kGrantBtn(e){
  const u = me(); if (!(u.role === 'oic' && e.role === 'supervisor' && e.outlet === u.outlet)) return '';
  const on = S.grants?.[e.id]?.on;
  return `<button class="${on ? 'btn-danger' : 'btn-primary'} min-h-0 px-3 py-2 text-sm" data-a="k-grant" data-id="${e.id}">${on ? 'Tarik balik akses data staf' : 'Benarkan akses data staf'}</button>`;
}
function kWide(){ const d = $('#modal > div > div'); if (d) { d.classList.replace('max-w-md', 'max-w-3xl'); d.classList.add('max-h-[90vh]', 'overflow-y-auto'); } }
const kIn = (label, name, val, type = 'text', extra = '') => `<label class="block"><span class="label">${label}</span><input name="${name}" type="${type}" class="input" value="${kAttr(val)}" ${extra}></label>`;
const kSec = t => `<div class="col-span-full mt-2 border-t border-sage-100 pt-3 text-xs font-bold uppercase tracking-wider text-gold-700">${t}</div>`;
const DAYS = ['Ahad','Isnin','Selasa','Rabu','Khamis','Jumaat','Sabtu'];
/* ---- Cawangan: daftar & urus di Tetapan ---- */
const kParseMaps = url => {
  const out = {}; if (!url) return out;
  let u = url; try { u = decodeURIComponent(url); } catch {}
  const nm = u.match(/\/maps\/place\/([^/@?]+)/); if (nm) out.name = nm[1].replace(/\+/g, ' ').trim();
  const pin = u.match(/!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)/) || u.match(/[?&](?:q|query|ll|destination)=(-?\d+\.\d+),\s*(-?\d+\.\d+)/) || u.match(/@(-?\d+\.\d+),(-?\d+\.\d+)/);
  if (pin) { out.lat = (+pin[1]).toFixed(6); out.lng = (+pin[2]).toFixed(6); }
  return out;
};
async function kReadMaps(){
  const f = $('#k-outlet'), st = $('#k-mapst'), url = f.maps.value.trim(); if (!url) return;
  st.className = 'col-span-full text-xs text-brand-900/60'; st.textContent = 'Membaca pautan…';
  let info = kParseMaps(url), full = url;
  if (!info.lat && /goo\.gl/.test(url)) {
    const r = await sb.functions.invoke('krew-maps', { body: { url } });
    if (r.data?.url) { full = r.data.url; info = kParseMaps(full); }
  }
  if (info.lat) { f.lat.value = info.lat; f.lng.value = info.lng; }
  if (info.name && !f.name.value) f.name.value = info.name;
  if (info.name && !f.gname.value) f.gname.value = info.name;
  f.mapsFull.value = full;
  st.className = 'col-span-full rounded-lg px-3 py-2 text-xs ' + (info.lat ? 'bg-emerald-50 text-emerald-800' : 'bg-amber-50 text-amber-900');
  st.innerHTML = info.lat ? `✓ Lokasi diambil: <b>${esc(info.lat)}, ${esc(info.lng)}</b>${info.name ? ' · ' + esc(info.name) : ''}. Sila isi telefon, alamat & waktu operasi di bawah (Google tidak membenarkan maklumat itu dibaca terus).`
    : 'Koordinat tidak dapat dibaca daripada pautan ini. Buka Google Maps → tekan lama pada pintu masuk → salin koordinat, atau guna butang 📍.';
}
const kDocLink = (o, k) => o.files?.[k] ? `<button class="ml-2 text-xs font-semibold text-gold-700 underline" data-a="k-viewdoc" data-o="${o.id}" data-k="${k}">📎 Lihat</button>` : '';
const kHours = o => `${o.open || '—'}–${o.close || '—'}${o.closed?.length ? ' · tutup ' + o.closed.map(i => DAYS[i]).join(', ') : ''}`;
function kSettingsOutlets(){
  const list = S.outlets;
  return card(`Cawangan <span class="ml-1 text-xs font-medium text-brand-900/50">${list.length}</span>`,
    (list.length ? `<ul class="divide-y divide-sage-100">${list.map(o => {
      const req = DOCS.filter(d => d[2]), ok = req.filter(d => { const x = o.docs?.[d[0]]; return x && (x === 'ada' || x >= ymd(TODAY)); }).length, up = Object.keys(o.files || {}).length;
      return `<li class="flex flex-wrap items-start justify-between gap-3 py-3"><div class="min-w-0"><div class="font-semibold">${esc(o.name)} <span class="ml-1 rounded bg-sage-100 px-1.5 py-0.5 text-[11px] font-bold text-brand-900/60">${esc(o.code)}</span>${o.training ? ' ' + badge('blue', 'Latihan') : ''}</div>
        <div class="text-xs text-brand-900/60">${esc(o.addr || o.city || '')}</div>
        <div class="mt-1 flex flex-wrap gap-x-3 gap-y-1 text-xs text-brand-900/60">${o.phone ? `<span>☎ ${esc(o.phone)}</span>` : ''}<span>🕘 ${esc(kHours(o))}</span>${o.maps ? `<a class="font-semibold text-gold-700 underline" href="${/^https:\/\//.test(o.maps) ? esc(o.maps) : '#'}" target="_blank" rel="noopener">Google Maps</a>` : ''}<span>📄 Dokumen ${ok}/${req.length} sah · ${up} dimuat naik</span></div></div>
        <button class="btn-soft min-h-0 px-3 py-1.5 text-xs" data-a="k-editoutlet" data-id="${o.id}">Kemas kini</button></li>`; }).join('')}</ul>` : empty('Belum ada cawangan.'))
    + `<div class="mt-4"><button class="btn-primary" data-a="k-addoutlet">+ Tambah cawangan baru</button></div>`);
}
function kOutletForm(o){
  const n = !o; o = o || { radius: 100, open: '10:00', close: '22:00', docs: {}, files: {}, closed: [] };
  const sd = S.sales[o.id] || {};
  openModal(`<h3 class="mb-1 text-lg font-bold">${n ? 'Tambah cawangan baru' : 'Kemas kini ' + esc(o.name)}</h3><p class="mb-4 text-sm text-brand-900/60">Tampal pautan Google Maps cawangan — lokasi GPS diambil secara automatik.</p>
  <form id="k-outlet" class="grid gap-3 sm:grid-cols-2" data-id="${o.id || ''}">
    ${kSec('1 · Maklumat cawangan')}
    ${kIn('Nama cawangan', 'name', o.name, 'text', 'required placeholder="Cth: Ayam Gepuk Artisan Seremban 2"')}${kIn('Kod ringkas', 'code', o.code, 'text', 'required maxlength="6" placeholder="Cth: SRB2" style="text-transform:uppercase"')}
    <label class="col-span-full block"><span class="label">Pautan Google Maps</span><div class="flex gap-2"><input name="maps" type="url" class="input" value="${kAttr(o.maps)}" placeholder="https://maps.app.goo.gl/…"><button type="button" class="btn-soft shrink-0" data-a="k-readmaps">Baca pautan</button></div></label>
    <input type="hidden" name="mapsFull" value="${kAttr(o.mapsFull)}"><input type="hidden" name="gname" value="${kAttr(o.gname)}">
    <div id="k-mapst" class="col-span-full text-xs text-brand-900/50">Google Maps → cari cawangan → <b>Kongsi</b> → <b>Salin pautan</b>, kemudian tampal di sini.</div>
    ${kSec('2 · Hubungan & waktu operasi')}
    ${kIn('No. telefon cawangan', 'phone', o.phone, 'tel', 'placeholder="06-xxx xxxx"')}${kIn('Waktu buka', 'open', o.open, 'time', 'required')}
    <label class="col-span-full block"><span class="label">Alamat penuh</span><textarea name="addr" rows="2" class="input" required>${kAttr(o.addr || o.city)}</textarea></label>
    ${kIn('Waktu tutup', 'close', o.close, 'time', 'required')}
    <div><span class="label">Hari tutup (jika ada)</span><div class="flex flex-wrap gap-1.5">${DAYS.map((d, i) => `<label class="flex items-center gap-1 rounded-lg bg-sage-50 px-2 py-1 text-xs"><input type="checkbox" name="closed" value="${i}" ${(o.closed || []).includes(i) ? 'checked' : ''}> ${d}</label>`).join('')}</div></div>
    ${kSec('3 · Lokasi GPS (untuk clock in SV)')}
    ${kIn('Latitud', 'lat', o.lat, 'text', 'required inputmode="decimal" placeholder="Diisi daripada pautan"')}${kIn('Longitud', 'lng', o.lng, 'text', 'required inputmode="decimal" placeholder="Diisi daripada pautan"')}
    ${kIn('Radius clock in (meter)', 'radius', o.radius, 'number', 'min="20" max="1000"')}
    <div class="flex items-end"><button type="button" class="btn-ghost w-full" data-a="k-mygps">📍 Guna lokasi saya sekarang</button></div>
    ${kSec('4 · Dokumen cawangan — muat naik & tarikh tamat')}
    <div class="col-span-full divide-y divide-sage-100 rounded-xl ring-1 ring-sage-200">${DOCS.map(([k, l, r]) => { const v = o.docs[k], fl = o.files?.[k];
      return `<div class="grid gap-2 p-3 sm:grid-cols-[1fr_150px_1fr] sm:items-center"><div class="text-sm font-semibold">${l}${r ? '<span class="text-red-500"> *</span>' : ''}${fl ? `<div class="text-[11px] font-normal text-emerald-700">✓ ${esc(fl.name)}${kDocLink(o, k)}</div>` : ''}</div>
        <div><input name="doc_${k}" type="date" class="input min-h-0 py-1.5 text-sm" value="${v && v !== 'ada' ? v : ''}" title="Tarikh tamat"><label class="mt-1 flex items-center gap-1 text-[11px] text-brand-900/60"><input type="checkbox" name="ada_${k}" ${v === 'ada' ? 'checked' : ''}> Tiada tarikh tamat</label></div>
        <input name="file_${k}" type="file" accept="image/*,application/pdf" class="text-xs"></div>`; }).join('')}</div>
    ${kSec('5 · Lain-lain')}
    ${kIn('Jualan bulan ini (RM)', 'sales_month', sd.month || 0, 'number', 'min="0" step="1"')}${kIn('ID Order Hub (pilihan)', 'hub', o.hub)}
    <label class="col-span-full flex items-center gap-2 text-sm"><input type="checkbox" name="training" class="h-4 w-4" ${o.training ? 'checked' : ''}> Outlet latihan (tiada amaran "lebih orang")</label>
    <div class="col-span-full mt-2 flex justify-end gap-2"><button type="button" class="btn-ghost" data-a="close">Batal</button><button class="btn-primary">Simpan cawangan</button></div>
  </form>`); kWide();
  const mf = $('#k-outlet').maps; mf.addEventListener('paste', () => setTimeout(kReadMaps, 50)); mf.addEventListener('change', kReadMaps);
}
function kEmpForm(e){
  const n = !e, u = me();
  e = e || { role: 'staff', outlet: u.outlet || curOutlet() || '', rest: [], join: ymd(TODAY), foreign: false, nat: 'Malaysia', shift: ['10:00', '19:00'] };
  const roles = Object.entries(ROLE).filter(([k]) => u.role === 'owner' || (u.role === 'oic' ? ['staff','supervisor'].includes(k) : k !== 'owner'));
  const outs = u.role === 'oic' ? S.outlets.filter(o => o.id === u.outlet) : S.outlets;
  openModal(`<h3 class="mb-4 text-lg font-bold">${n ? 'Tambah pekerja' : 'Kemas kini ' + esc(e.name)}</h3>
  <form id="k-emp" class="grid gap-3 sm:grid-cols-2" data-id="${e.id || ''}">
    ${kSec('Asas')}
    ${kIn('Nama penuh', 'name', e.name, 'text', 'required')}${kIn('Jawatan', 'pos', e.pos, 'text', 'required placeholder="Cth: Cashier, Kitchen Crew"')}
    <label class="block"><span class="label">Peranan sistem</span><select name="role" class="input">${roles.map(([k, l]) => `<option value="${k}" ${e.role === k ? 'selected' : ''}>${l}</option>`).join('')}</select></label>
    <label class="block"><span class="label">Outlet</span><select name="outlet" class="input">${u.role !== 'oic' ? `<option value="">— HQ / tiada outlet —</option>` : ''}${outs.map(o => `<option value="${o.id}" ${e.outlet === o.id ? 'selected' : ''}>${esc(o.name)}</option>`).join('')}</select></label>
    ${kIn('Nama pengguna (log masuk)', 'username', e.username, 'text', 'pattern="[a-z0-9._\\-]{3,30}" title="Huruf kecil, nombor, titik atau sengkang" autocapitalize="none" spellcheck="false" placeholder="Kosongkan jika tiada akaun"')}${kIn('E-mel (pilihan)', 'email', e.email, 'email')}
    ${kSec('Peribadi')}
    ${kIn('No. IC', 'ic', e.ic)}${kIn('Tarikh lahir', 'dob', e.dob, 'date')}
    ${kIn('Telefon', 'phone', e.phone, 'tel')}${kIn('Alamat', 'addr', e.addr)}
    ${kIn('Waris kecemasan — nama', 'kinName', e.kinName)}${kIn('Hubungan', 'kinRel', e.kinRel, 'text', 'placeholder="Ibu / Suami / ..."')}
    ${kIn('Waris kecemasan — telefon', 'kinPhone', e.kinPhone, 'tel')}
    <label class="flex items-end gap-2 pb-2 text-sm"><input type="checkbox" name="foreign" class="h-4 w-4" ${e.foreign ? 'checked' : ''}> Pekerja asing</label>
    ${kIn('Warganegara', 'nat', e.nat)}${kIn('No. pasport', 'passport', e.passport)}
    ${kIn('Pasport tamat', 'passportExp', e.passportExp, 'date')}${kIn('No. permit (PLKS)', 'permit', e.permit)}
    ${kIn('Permit tamat', 'permitExp', e.permitExp, 'date')}${kIn('FOMEMA tamat', 'fomema', e.fomema, 'date')}
    ${kSec('Kesihatan & kursus — tarikh tamat')}
    ${kIn('Suntikan typhoid', 'typhoid', e.typhoid, 'date')}${kIn('Kursus Pengendali Makanan', 'food', e.food, 'date')}
    ${kSec('Pekerjaan')}
    ${kIn('Tarikh mula kerja', 'join', e.join, 'date', 'required')}${kIn('Skor KPI semasa (pilihan)', 'kpi', e.kpi, 'number', 'min="0" max="100"')}
    ${kIn('Syif biasa — mula', 'shiftS', (e.shift || [])[0], 'time')}${kIn('Syif biasa — tamat', 'shiftE', (e.shift || [])[1], 'time')}
    <div class="col-span-full"><span class="label">Hari rehat mingguan</span><div class="flex flex-wrap gap-2">${DAYS.map((d, i) => `<label class="flex items-center gap-1.5 rounded-lg bg-sage-50 px-2.5 py-1.5 text-sm"><input type="checkbox" name="rest" value="${i}" ${e.rest.includes(i) ? 'checked' : ''}> ${d}</label>`).join('')}</div></div>
    ${kSec('Gaji & bank (sulit)')}
    ${kIn('Gaji pokok (RM)', 'salary', e.salary, 'number', 'min="0" step="0.01"')}${kIn('No. KWSP', 'epf', e.epf)}
    ${kIn('Bank', 'bank', e.bank, 'text', 'placeholder="Maybank"')}${kIn('No. akaun bank', 'bankAcc', e.bankAcc)}
    ${kIn('No. PERKESO', 'socso', e.socso)}${kIn('No. cukai', 'tax', e.tax)}
    <div class="col-span-full mt-2 flex justify-end gap-2"><button type="button" class="btn-ghost" data-a="close">Batal</button><button class="btn-primary">Simpan pekerja</button></div>
  </form>`); kWide();
}
document.addEventListener('click', async ev => {
  const t = ev.target.closest('[data-a^="k-"]'); if (!t) return;
  const a = t.dataset.a, id = t.dataset.id;
  if (a === 'k-addoutlet') return kOutletForm(null);
  if (a === 'k-editoutlet') return kOutletForm(outlet(id));
  if (a === 'k-readmaps') return kReadMaps();
  if (a === 'k-viewdoc') {
    const fl = outlet(t.dataset.o)?.files?.[t.dataset.k]; if (!fl) return;
    const w = window.open('', '_blank'); const r = await sb.storage.from('krew-docs').createSignedUrl(fl.path, 300);
    if (r.error) { w?.close(); return toast('Dokumen tidak dapat dibuka: ' + r.error.message, true); }
    if (w) w.location = r.data.signedUrl; else location.href = r.data.signedUrl; return;
  }
  if (a === 'k-addemp') { if (!S.outlets.length && me().role !== 'owner') return toast('Tambah outlet dahulu', true); return kEmpForm(null); }
  if (a === 'k-editemp') return kEmpForm(emp(id));
  if (a === 'k-mygps') {
    const f = $('#k-outlet'); t.textContent = 'Mengesan lokasi…';
    akGetFixAny(fx => { t.textContent = '📍 Guna lokasi saya sekarang'; if (!fx || fx.err) return toast(fx?.err || 'Lokasi tidak dapat dikesan', true);
      f.lat.value = fx.lat.toFixed(6); f.lng.value = fx.lng.toFixed(6); toast(`Lokasi diambil (ketepatan ±${Math.round(fx.acc)} m)`); });
    return;
  }
  if (a === 'k-grant') {
    const e = emp(id), on = !S.grants?.[id]?.on;
    S.grants = { ...(S.grants || {}), [id]: { on, by: me().id, at: Date.now() } };
    notify([id], on ? 'Akses data staf dibenarkan' : 'Akses data staf ditarik balik', `Oleh ${me().name}`, 'pekerja');
    save(); render(); return toast(on ? `${e.name} kini boleh melihat data staf outlet` : `Akses ${e.name} ditarik balik`);
  }
  if (a === 'k-resetlogin') {
    const e = emp(id); if (!confirm(`Set semula log masuk ${e.name}? Mereka akan cipta kata laluan baru pada log masuk seterusnya.`)) return;
    const r = await sb.rpc('krew_reset_member', { p_username: e.username });
    return r.error ? toast(r.error.message, true) : toast('Log masuk diset semula. Minta pekerja log masuk dengan kata laluan baru.');
  }
  if (a === 'k-delemp') {
    const e = emp(id); if (!confirm(`Padam ${e.name} daripada sistem? Rekod cuti, tuntutan & gaji lama kekal.`)) return;
    if (e.username) await sb.rpc('krew_reset_member', { p_username: e.username });
    S.employees = S.employees.filter(x => x.id !== id); S.detail = null; save(); render(); return toast('Pekerja dipadam');
  }
});
function akGetFixAny(done){
  if (!navigator.geolocation) return done({ err: 'Peranti ini tidak menyokong GPS.' });
  navigator.geolocation.getCurrentPosition(p => done({ lat: p.coords.latitude, lng: p.coords.longitude, acc: p.coords.accuracy }), er => done({ err: er.code === 1 ? 'Akses lokasi ditolak.' : 'Lokasi tidak dapat dikesan.' }), { enableHighAccuracy: true, maximumAge: 0, timeout: 20000 });
}
document.addEventListener('submit', async ev => {
  const f = ev.target; if (!['k-setup','k-outlet','k-emp'].includes(f.id)) return;
  ev.preventDefault(); const fd = new FormData(f), g = k => (fd.get(k) ?? '').toString().trim();
  if (f.id === 'k-setup') {
    const uname = g('username').toLowerCase();
    if (g('pw') !== g('pw2')) return toast('Kata laluan tidak sama', true);
    kBtnBusy(f, true);
    try {
      let r = await sb.auth.signUp({ email: kMail(uname), password: g('pw') });
      if (r.error) r = await sb.auth.signInWithPassword({ email: kMail(uname), password: g('pw') });
      if (r.error || !r.data.session) return toast(r.error?.message || 'Pendaftaran gagal', true);
      const eid = 'e' + uid();
      const c = await sb.rpc('krew_claim_owner', { p_username: uname, p_emp_id: eid });
      if (c.error) { await sb.auth.signOut(); return toast(c.error.message, true); }
      KREW_UID = r.data.session.user.id; KREW_EMPTY = false;
      await krewLoad();
      S.employees = [{ id: eid, name: g('name'), role: 'owner', outlet: null, pos: 'Pemilik', username: uname, email: g('email'), rest: [], join: ymd(TODAY), foreign: false, nat: 'Malaysia', typhoid: null, food: null, salary: 0 }];
      ensureShape(); akReady = true; S.user = eid; S.route = 'tetapan';
      krewSubscribe(); save(); render(); toast('Sistem disediakan. Mula dengan tambah cawangan di Tetapan.');
    } finally { kBtnBusy(f, false); }
    return;
  }
  if (f.id === 'k-outlet') {
    const lat = parseFloat(g('lat')), lng = parseFloat(g('lng'));
    if (!(lat > -90 && lat < 90 && lng > -180 && lng < 180)) return toast('Lokasi GPS belum ada — tampal pautan Google Maps & tekan "Baca pautan"', true);
    const id = f.dataset.id || 'o' + uid(), code = g('code').toUpperCase();
    if (S.outlets.some(x => x.id !== id && (x.code || '').toUpperCase() === code)) return toast('Kod ringkas sudah digunakan', true);
    kBtnBusy(f, true);
    try {
      const files = {};
      for (const [k] of DOCS) {
        const file = f['file_' + k]?.files?.[0]; if (!file) continue;
        if (file.size > 10 * 1024 * 1024) return toast(`${file.name}: melebihi 10 MB`, true);
        const path = `outlets/${id}/${k}-${Date.now()}.${(file.name.split('.').pop() || 'bin').toLowerCase()}`;
        const up = await sb.storage.from('krew-docs').upload(path, file, { contentType: file.type || 'application/octet-stream' });
        if (up.error) return toast(`Gagal muat naik ${file.name}: ${up.error.message}`, true);
        files[k] = { path, name: file.name, at: Date.now() };
      }
      let o = outlet(id); if (!o) { o = { id, docs: {}, files: {} }; S.outlets.push(o); }
      const addr = g('addr');
      Object.assign(o, { name: g('name'), code, maps: g('maps'), mapsFull: g('mapsFull'), gname: g('gname'), phone: g('phone'), addr, city: addr.split(',').slice(-2).join(',').trim() || addr,
        open: g('open'), close: g('close'), closed: fd.getAll('closed').map(Number), hub: g('hub'),
        lat: lat.toFixed(6), lng: lng.toFixed(6), radius: Math.max(20, +g('radius') || 100), training: !!fd.get('training') });
      o.files = { ...(o.files || {}), ...files };
      DOCS.forEach(([k]) => { if (fd.get('ada_' + k)) o.docs[k] = 'ada'; else if (g('doc_' + k)) o.docs[k] = g('doc_' + k); else if (!o.files[k]) delete o.docs[k]; else if (!o.docs[k]) o.docs[k] = 'ada'; });
      ensureShape(); S.sales[id].month = +g('sales_month') || 0;
      if (!S.outletSel) S.outletSel = id;
      save(); closeModal(); render(); return toast(f.dataset.id ? 'Cawangan dikemas kini' : 'Cawangan baru ditambah');
    } finally { kBtnBusy(f, false); }
  }
  if (f.id === 'k-emp') {
    const uname = g('username').toLowerCase(), id = f.dataset.id || 'e' + uid();
    if (uname && S.employees.some(x => x.id !== id && (x.username || '').toLowerCase() === uname)) return toast('Nama pengguna sudah digunakan', true);
    if (!g('outlet') && !['owner','accountant','manager'].includes(g('role'))) return toast('Pilih outlet untuk peranan ini', true);
    let e = emp(id); if (!e) { e = { id }; S.employees.push(e); }
    const num = k => g(k) === '' ? null : +g(k);
    Object.assign(e, { name: g('name'), pos: g('pos'), role: g('role'), outlet: g('outlet') || null, username: uname || null, email: g('email'),
      ic: g('ic'), dob: g('dob'), phone: g('phone'), addr: g('addr'), kinName: g('kinName'), kinRel: g('kinRel'), kinPhone: g('kinPhone'),
      foreign: !!fd.get('foreign'), nat: g('nat') || (fd.get('foreign') ? '' : 'Malaysia'), passport: g('passport'), passportExp: g('passportExp') || null, permit: g('permit'), permitExp: g('permitExp') || null, fomema: g('fomema') || null,
      typhoid: g('typhoid') || null, food: g('food') || null, join: g('join'), kpi: num('kpi'),
      shift: g('shiftS') && g('shiftE') ? [g('shiftS'), g('shiftE')] : null, rest: fd.getAll('rest').map(Number),
      salary: +g('salary') || 0, epf: g('epf'), socso: g('socso'), tax: g('tax'), bank: g('bank'), bankAcc: g('bankAcc') });
    if (!e.shift) delete e.shift;
    ensureShape(); save(); closeModal(); render();
    return toast(f.dataset.id ? 'Maklumat pekerja dikemas kini' : (uname ? `Pekerja ditambah. Log masuk: @${uname} — cipta kata laluan sendiri kali pertama.` : 'Pekerja ditambah'));
  }
});
