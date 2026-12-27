#!/usr/bin/env python3
"""Bina index.html (Artisan Krew live) daripada ap/design.html (prototaip di Claude).

Rupa & sistem kekal sama dengan prototaip; skrip ini hanya:
  1. (pilihan --from) membersihkan fail prototaip: buang data contoh (nama staf, kehadiran, cuti) → ap/design.html
  2. menggantikan storan pelayar dengan Supabase (ap/ap-live.js): log masuk sebenar, data dikongsi masa nyata,
     akses ikut peranan dikuatkuasakan di pangkalan data (supabase/ap_schema.sql)
  3. membuang ciri prototaip sahaja (log masuk pantas, data contoh, fail contoh)

Guna:
  python3 ap/build.py --from /laluan/prototaip.html   # kemas kini daripada prototaip baharu
  python3 ap/build.py                                 # bina semula index.html
"""
import re, sys, pathlib
def strip_data_icons(h):
    return re.sub(r'<link rel="(?:apple-touch-icon|icon)"[^>]*href="data:[^"]*"[^>]*>\n?', '', h)

ROOT = pathlib.Path(__file__).resolve().parent.parent
AP = ROOT / "ap"
CFG = {
    "__SB_URL__": "https://baovblilprckjumgkxgx.supabase.co",
    "__SB_KEY__": "sb_publishable_6IdcXqZZWTJOe5T0mROPlw_H9LH0Xsl",
    "__SB_DOMAIN__": "people.ayamgepukartisan.com",
}


def subber(text):
    def sub(old, new, regex=False, flags=re.S):
        nonlocal_text[0], n = (re.subn(old, lambda m: new, nonlocal_text[0], count=1, flags=flags) if regex
                               else (nonlocal_text[0].replace(old, new, 1), nonlocal_text[0].count(old)))
        if not n:
            sys.exit(f"TIDAK JUMPA:\n{old[:200]}")
    nonlocal_text = [text]
    return sub, nonlocal_text


# 1. Bersihkan prototaip (data contoh tidak masuk repo awam)
if "--from" in sys.argv:
    src = pathlib.Path(sys.argv[sys.argv.index("--from") + 1]).read_text(encoding="utf-8")
    sub, T = subber(src)
    sub(r"  const employees = \[\n.*?\n  \];\n", "  const employees = [];\n", regex=True)
    sub(r"  const users = \[\n.*?\n  \];\n", "  const users = [];\n", regex=True)
    sub(r"  const att = \{\}, put = .*?\n(  put\(.*?\n)+", "  const att = {};\n", regex=True)
    sub(r"  const leaves = \[\n.*?\n  \];\n", "  const leaves = [];\n", regex=True)
    sub(r"  const transfers = \[.*?\];\n", "  const transfers = [];\n", regex=True)
    sub(r"  const kpi = \{.*?\};\n", "  const kpi = {};\n", regex=True)
    sub(r"status:\{'2026-11':\{.*?\}\}\},", "status:{},", regex=True)
    sub(r"payStatus:\{'2026-11':\{.*?, srb:\{st:'draf'\}\}\},", "payStatus:{},", regex=True)
    sub("/BINTI|AMYLIA|ANIS|HUDA|AISYAH|RUDZATUL/", "/BINTI/")
    sub("cth: Anis ganti syif Amylia", "cth: Ali ganti syif Siti petang")
    sub("svUp: e.hist[0].outlet === 'pd' && e.id !== 'e1' ? 'SHAHRIL ADNAN' : e.hist[0].outlet === 'srb' && e.id !== 's1' ? 'HUDA KAMAL' : '',", "svUp: '',")
    sub("{st: pub ? 'terbit' : 'draf', by:'Shahril Adnan'}", "{st: pub ? 'terbit' : 'draf', by:''}")
    sub('\n    <p class="note" style="margin-top:14px">Port Dickson dari PDF kehadiran November. Seremban, gaji pokok dan permohonan ialah data contoh.</p>', "")
    sub(r"\n  window\.__ap = \{.*?\};", "", regex=True)
    out = T[0]
    for name in ["SHAHRIL", "AMYLIA", "ALEXANDER", "IKRAMULLAH", "RUDZATUL", "HUDA", "Huda", "Shahril", "Mira'", "Hakim", "WIRA", "ALIF", "ANIS", "Anis", "Alif", "Siti'", "Faizal", "ERICO", "BUDI", "HAZIQ", "AISYAH", "ZATUL", "ARIA"]:
        if name in out:
            sys.exit(f"Data contoh masih ada: {name}")
    (AP / "design.html").write_text(out, encoding="utf-8")
    print("ap/design.html dikemas kini (data contoh dibuang)")

# 2. Bina app live
html = (AP / "design.html").read_text(encoding="utf-8")
live = (AP / "ap-live.js").read_text(encoding="utf-8")
for k, v in CFG.items():
    live = live.replace(k, v)
sub, T = subber(html)
sub("</head>", '<meta name="apple-mobile-web-app-capable" content="yes">\n<script src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.121.0/dist/umd/supabase.js"></script>\n</head>')
sub("const DEMO = true;", "const DEMO = false;")
sub("<title>Artisan Krew — prototaip</title>", "<title>Artisan Krew</title>")
sub("document.getElementById('lp').value !== 'demo123'", "true")
sub("function vLogin(){", "function vLoginBase(){")
sub("function vApprovals(){", "function vApprovalsBase(){")
sub("const pendingFor = () => ", "const pendingFor = () => (S.regs || []).length + ")
sub(r"const save = \(\) => \{ try \{ (?:cacheReset\(\); )?localStorage\.setItem\(KEY, JSON\.stringify\(S\)\);.*?\};\n", "const save = () => { cacheReset(); apSave(); };\n", regex=True)
sub("S.me = null; IMP = null; save(); history.replaceState(null, '', location.pathname); loginEnter = true; render();",
    "IMP = null; history.replaceState(null, '', location.pathname); apLogout();")
sub("() => { toast('Prototaip: kata laluan tidak disimpan'); }", "fd => { apChangePwd(fd); }")
sub("""${isNew || u.role === 'owner' ? '' : `<label class="row note"><input type="checkbox" name="del" style="width:20px;min-height:0"> Padam pengguna ini</label>`}`,""",
    """<p class="note" style="margin:0">Log masuk kali pertama: pengguna taip nama pengguna ini dan cipta kata laluan sendiri (min. 6 aksara).</p>
    ${isNew || u.role === 'owner' ? '' : `<label class="row note"><input type="checkbox" name="reset" style="width:20px;min-height:0"> Set semula log masuk (lupa kata laluan)</label><label class="row note"><input type="checkbox" name="del" style="width:20px;min-height:0"> Padam pengguna ini</label>`}`,""")
sub("fd => { if (fd.get('del')) {", "fd => { if (!isNew && (fd.get('reset') || fd.get('del')) && u.id !== S.me) apResetLogin(u.user); if (fd.get('del')) {")
sub("/* ============ Mula ============ */", live + "\n/* ============ Mula ============ */")
sub("window.claude?.hot?.ready ? window.claude.hot.ready(d => start(d)) : start(window.claude?.hot?.data);", "start(apBlank()); apBoot();")
# 4. App sebenar — buang perkataan "prototaip" yang kelihatan, tambah manifest (nama & ikon app)
out = T[0]
out = out.replace('<meta name="apple-mobile-web-app-capable" content="yes">',
  '<meta name="apple-mobile-web-app-capable" content="yes">\n<meta name="apple-mobile-web-app-title" content="Artisan Krew">\n<meta name="application-name" content="Artisan Krew">\n<link rel="manifest" href="manifest.webmanifest">\n<link rel="apple-touch-icon" href="ap-icon-180.png?v=3">\n<link rel="icon" type="image/png" href="ap-icon-192.png?v=3">', 1)
out = re.sub(r"(v\d+\.\d+) prototaip", r"\1", out)
out = out.replace("(AK): prototaip sistem", "(AK): sistem")
out = out.replace(">Data prototaip</h2><p class=\"note\">Data prototaip disimpan dalam pelayar ini sahaja.</p>", ">Data</h2><p class=\"note\">Data disimpan dalam pangkalan data syarikat (Supabase) dan dikongsi masa nyata.</p>")
out = out.replace('<button class="btn" data-act="reset">Set semula data contoh</button>', "")
if re.search(r"[Pp]rototaip", re.sub(r"<script>.*?</script>", "", out, flags=re.S)):
    print("AMARAN: masih ada perkataan prototaip dalam HTML")
import hashlib, time as _t
_body = strip_data_icons(out)
BUILD = hashlib.sha1(_body.encode("utf-8")).hexdigest()[:12]
_body = _body.replace("__AP_BUILD__", BUILD)
(ROOT / "index.html").write_text(_body, encoding="utf-8")
(ROOT / "version.json").write_text('{"build":"%s","at":%d}\n' % (BUILD, int(_t.time())), encoding="utf-8")
print("index.html dibina")
