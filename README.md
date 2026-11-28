# Artisan Krew

Sistem kehadiran, roster, cuti, tuntutan, disiplin & gaji untuk Ayam Gepuk Artisan.

- **Aplikasi:** https://artisanfnb-coder.github.io/artisan-krew/
- **Pangkalan data:** Supabase projek `order-hub` (dikongsi dengan Order Hub & KPI). Jadual Krew berawalan `krew_`.
- **Reka bentuk:** artifak "Artisan Krew" di Claude → `design/design.html`.

## Cara ia dibina

`index.html` dijana oleh `build.py` daripada `design/design.html`. Reka bentuk tidak diubah; `build.py` hanya:

1. menukar lapisan data kepada Supabase (`live/krew-live.js`) — masa nyata, log masuk Supabase Auth,
2. menambah skrin persediaan pertama (sistem kosong → daftar Pemilik),
3. menambah borang kunci masuk outlet & pekerja,
4. menggantikan nilai statik (telefon, waris, bank) dengan data pekerja.

Kemas kini reka bentuk: muat turun HTML artifak → `design/design.html` → `python3 build.py` → commit & push.

## Log masuk

- Pertama kali sistem dibuka (kosong): daftar akaun **Pemilik**.
- Pengurusan tambah pekerja dengan **nama pengguna**. Pekerja log masuk kali pertama dengan nama pengguna itu + kata laluan baru (min. 6 aksara) — kata laluan itu jadi kata laluan mereka.
- Lupa kata laluan: Pemilik / Manager / Akaun buka profil pekerja → **Set semula log masuk**.

## Pangkalan data

`supabase/schema.sql` — jadual `krew_state`, `krew_imgs`, `krew_members`, fungsi `krew_*`, RLS (hanya ahli berdaftar), masa nyata.

## Had semasa

- Semua ahli berdaftar boleh membaca semua data Krew (termasuk gaji) melalui API. Kawalan ikut peranan dibuat di skrin.
- Jualan outlet dikunci masuk manual sehingga Sistem KPI disambungkan.
