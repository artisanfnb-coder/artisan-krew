#!/usr/bin/env python3
"""Bina index.html (aplikasi sebenar) daripada design/design.html (reka bentuk di Claude).

Reka bentuk kekal 100% sama; skrip ini hanya:
  1. menggantikan lapisan data (pangkalan data Claude → Supabase),
  2. menambah skrin persediaan pertama & borang kunci masuk outlet / pekerja,
  3. menggantikan maklumat statik (telefon, waris, bank) dengan data pekerja sebenar.

Guna:  python3 build.py
Bila reka bentuk dikemas kini: muat turun semula ke design/design.html, jalankan build.py, commit & push.
"""
import re, sys, pathlib

ROOT = pathlib.Path(__file__).parent
CFG = {
    "__SB_URL__": "https://baovblilprckjumgkxgx.supabase.co",
    "__SB_KEY__": "sb_publishable_6IdcXqZZWTJOe5T0mROPlw_H9LH0Xsl",
    "__SB_DOMAIN__": "krew.ayamgepukartisan.com",
}

html = (ROOT / "design" / "design.html").read_text(encoding="utf-8")
live = (ROOT / "live" / "krew-live.js").read_text(encoding="utf-8")
for k, v in CFG.items():
    live = live.replace(k, v)


def sub(old, new, count=1, regex=False):
    global html
    if regex:
        html, n = re.subn(old, lambda m: new, html, count=count, flags=re.S)
    else:
        n = html.count(old)
        if n:
            html = html.replace(old, new, count)
    if not n:
        sys.exit(f"TIDAK JUMPA dalam reka bentuk:\n{old[:200]}")


# 1. Pustaka Supabase + meta aplikasi mudah alih
sub('<script src="https://cdn.tailwindcss.com',
    '<meta name="theme-color" content="#0e1a2b">\n<meta name="apple-mobile-web-app-capable" content="yes">\n'
    '<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">\n'
    '<script src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2"></script>\n'
    '<script src="https://cdn.tailwindcss.com')

# 2. Lapisan data: buang lapisan pangkalan data Claude, ganti dengan Supabase
sub(r"/\* =+ DATA SEBENAR.*?(?=/\* ---- GPS sebenar ---- \*/)", live + "\n", regex=True)

# 3. Log masuk, log keluar, but
sub(r"  if \(f\.id==='login'\) \{.*?\n  \}\n(?=  if \(f\.id==='leave'\))", "  if (f.id==='login') return krewLogin(f);\n", regex=True)
sub("if (a==='logout') { S.user = null; S.route='overview'; save(); render(); return; }", "if (a==='logout') { krewLogout(); return; }")
sub("akConnect();", "krewBoot();")
sub("  if (!S.user) { $('#app').innerHTML = vLogin(); return; }",
    "  if (!S.user) { $('#app').innerHTML = !KREW_BOOTED ? `<div class=\"flex min-h-screen items-center justify-center text-sm font-semibold text-brand-900/60\">Memuatkan…</div>` : KREW_EMPTY ? vSetup() : vLogin(); return; }")
sub("  const allowed = NAV.find(n=>n[0]===S.route);",
    "  if (!S.outlets.length && me().role === 'owner') S.route = 'tetapan';\n  const allowed = NAV.find(n=>n[0]===S.route);")

# 4. Kunci masuk outlet
sub("head('Outlet','Outlet disegerakkan secara automatik dari Order System Hub')",
    "head('Outlet','Maklumat outlet, lokasi GPS & dokumen', kOutletAct()) + (myOutlets().length ? '' : card('', empty('Belum ada cawangan. Pemilik mendaftar cawangan di Tetapan.')))")
sub("${o.code} · Hub ${o.hub}", "${esc(o.code)}${o.hub?' · Hub '+esc(o.hub):''}")
sub('<div class="mt-3 text-xs text-brand-900/50">GPS ${o.lat}, ${o.lng}</div>',
    '<div class="mt-3 flex items-center justify-between gap-2 text-xs text-brand-900/50"><span>GPS ${o.lat}, ${o.lng}</span>${kCanOutlet()?`<button class="btn-soft min-h-0 px-3 py-1.5 text-xs" data-a="k-editoutlet" data-id="${o.id}">Kemas kini</button>`:\'\'}</div>')

sub("</span>${badge(...s)}</li>`}).join('')}</ul>", "</span><span class=\"flex items-center\">${badge(...s)}${kDocLink(o,k)}</span></li>`}).join('')}</ul>")
# Pendaftaran cawangan di Tetapan
sub("return head('Tetapan', 'Penanda aras tenaga kerja & kos untuk untung bersih')",
    "return head('Tetapan', 'Cawangan, penanda aras tenaga kerja & kos') + kSettingsOutlets() + '<div class=\"mt-6\"></div>'")

# 5. Kunci masuk pekerja (+ Assistant SV perlu kebenaran SV untuk melihat data staf)
sub("function vStaff(){\n", "function vStaff(){\n  if (kNoStaffAccess()) return kNoAccessView();\n")
sub("orang`) + outletTabs()", "orang`, kEmpAct()) + outletTabs()")
sub("</tbody></table></div>`);\n}\nfunction vStaffDetail", "</tbody></table></div>`) + kHqCard();\n}\nfunction vStaffDetail")
sub('`<button class="btn-ghost mb-3 px-2" data-a="back">← Senarai pekerja</button>`',
    '`<div class="mb-3 flex flex-wrap items-center justify-between gap-2"><button class="btn-ghost px-2" data-a="back">← Senarai pekerja</button>${kEmpDetailAct(e)}</div>`')
sub("${info('Telefon','012-345 6789')}${info('Waris kecemasan','Ibu · 013-222 1100')}",
    "${info('Telefon',e.phone)}${info('Waris kecemasan',[e.kinRel,e.kinName,e.kinPhone].filter(Boolean).join(' · '))}")
sub("${info('Bank','Maybank · 1640••••8812')}", "${info('Bank',[e.bank,e.bankAcc].filter(Boolean).join(' · '))}")

(ROOT / "index.html").write_text(html, encoding="utf-8")
print(f"index.html dibina: {len(html):,} aksara")
