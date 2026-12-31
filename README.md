# Artisan Krew (AK)

Sistem HR, kehadiran, roster, cuti & gaji untuk Ayam Gepuk Artisan — v2.0, ikut "Rangka Sistem HR Ayam Gepuk Artisan".

- **Aplikasi:** https://artisanfnb-coder.github.io/artisan-krew/
- **Pangkalan data:** Supabase projek `order-hub` (dikongsi dengan Order Hub & KPI Hub). Jadual AP berawalan `ap_`.
- **Reka bentuk / prototaip:** artifak "Artisan Krew — prototaip" di Claude.
- **Artisan Krew lama:** dipindah ke `krew-lama/` (https://artisanfnb-coder.github.io/artisan-krew/krew-lama/). Jadual `krew_*` tidak disentuh.

## Cara ia dibina

`index.html` dijana oleh `ap/build.py` daripada `ap/design.html` (prototaip, tanpa data contoh). Skrip hanya:

1. menggantikan storan pelayar dengan Supabase (`ap/ap-live.js`) — log masuk sebenar, data dikongsi, kemas kini masa nyata,
2. menambah skrin persediaan pertama (sistem kosong → daftar Pemilik),
3. membuang ciri prototaip (log masuk pantas, data contoh, fail import contoh).

Kemas kini versi: simpan HTML prototaip → `python3 ap/build.py --from prototaip.html` (data contoh dibuang automatik) → commit & push.

## Persediaan (sekali sahaja)

1. Supabase → SQL Editor → jalankan `supabase/ap_schema.sql`.
2. Supabase → Authentication → pastikan **Confirm email** dimatikan (sama seperti Artisan Krew).
3. Buka aplikasi **segera** → daftar akaun Pemilik (orang pertama yang buka sistem kosong menjadi Pemilik).
4. Tetapan → Outlet → daftar cawangan; Pekerja → daftar pekerja; Tetapan → Pengguna → cipta pengguna & pautkan kepada pekerja.

## Log masuk & pendaftaran

- Sistem kosong: orang pertama yang buka app mendaftar sebagai **Pemilik**.
- Selepas itu: skrin log masuk → **Daftar akaun baharu** (nama, telefon, outlet, jawatan, nama pengguna, kata laluan). Akaun aktif hanya selepas diluluskan atasan:
  Staf & Pembantu SV → Supervisor outlet (atau Manager / Pemilik) · Supervisor → Manager · Manager, Area manager & Akauntan → Pemilik.
  Yang meluluskan boleh tukar peranan (ke tahap di bawahnya) dan pautkan ke rekod pekerja sedia ada atau cipta baharu.
- Pengurusan juga boleh cipta pengguna terus di Tetapan → Pengguna; pengguna itu log masuk kali pertama dengan nama pengguna + kata laluan baharu (min. 6 aksara).
- Lupa kata laluan: Tetapan → Pengguna → Ubah → "Set semula log masuk".

## Akses (dikuatkuasakan di pangkalan data)

- **App Staf:** data sendiri sahaja (profil, kehadiran, cuti, slip). Rakan sekerja hanya nama, jawatan & roster. Boleh mohon cuti (status menunggu), hantar sijil MC, kemas kini maklumat hubungan & dokumen sendiri.
- **App Supervisor & Pejabat:** baca semua data; ubah pengguna/peranan perlu kebenaran "Urus pengguna", kadar gaji perlu "Ubah formula gaji", pemangku perlu tahap Manager ke atas.

## Kontrak & borang digital

- Skrin: Dokumen → Kontrak (pejabat), Dokumen saya (pekerja). Data: kunci `edocs` & `docTpl` dalam `ap_state`; tandatangan & salinan MyKad dalam `ap_imgs` (`sg…`, `ek…`).
- Peraturan di pelayan: `supabase/004_edocs.sql` (selamat dijalankan semula; jalankan selepas fail lain, dan semula jika fungsi `ap_upsert` / `ap_get_state` ditulis semula). Pekerja hanya nampak dokumen sendiri, tidak boleh ubah gaji/tarikh; hanya Pemilik meluluskan kontrak; kontrak lulus tidak boleh diubah.
- SV & Area manager: 9 jam (7.5 jam kerja + 1.5 jam rehat) mulai kitaran 26 Dis 2026.
- Prototaip tiada beberapa ciri live. Ubah `ap/design.html` terus; jangan ganti dengan prototaip penuh.

## Had semasa

- Supervisor boleh membaca data gaji semua outlet melalui API (skrin hanya tunjuk outlet sendiri).
- Kadar KWSP / PERKESO / SIP / LINDUNG dikira ikut julat (sepadan dengan kes ujian rangka); semak dengan jadual rasmi.
- KPI Hub belum disambung — elaun KPI diberi secara asal sehingga skor KPI disegerak.
