# Catatan Rilis untuk Operator

Langkah tambahan yang dibutuhkan saat memperbarui server ke rilis tertentu, terbaru di atas. Langkah update biasa ada di [pembaruan-sistem.md](pembaruan-sistem.md). Baca bagian rilis yang akan dipasang **sebelum** menjalankan `make up`.

Rilis yang tidak tercantum di sini cukup mengikuti langkah update biasa.

## 4 Desember 2026

### Impor dan ekspor hari libur (migrasi `0235`, Hub)

- Kartu **Hari libur** di **Pengaturan → Jam layanan, bursa & libur** punya tombol **Impor** dan **Ekspor**, seperti impor kata terlarang.
- **Impor:** unduh template Excel, isi kolom Tanggal, Nama hari libur, dan Jenis (Libur nasional, Cuti bersama, atau Libur bursa), lalu unggah file .xlsx atau .csv, maksimal 500 baris. Lembar kedua template berisi petunjuk pengisian. Pratinjau menunjukkan setiap baris sebelum disimpan. Tanggal yang sudah ada diperbarui, dan baris yang tidak valid dilewati. Setiap impor tercatat di Jejak Audit (`holiday.import`).
- **Ekspor:** mengunduh daftar libur tahun yang sedang dibuka dalam format yang sama dengan template.
- **Cara pasang:** langkah update biasa.

### Daftar hari libur tanpa data bawaan (migrasi `0234`)

- Libur 2026–2027 yang dulu terisi otomatis saat pemasangan dihapus. Daftar **Hari libur** sekarang hanya berisi libur yang ditambahkan atau diubah staf dari Hub.
- **Setelah update:** buka **Pengaturan → Jam layanan, bursa & libur**, lalu isi libur nasional dan cuti bersama (SKB 3 Menteri) serta libur bursa (BEI) untuk tahun ini dan tahun depan. Daftar ini dipakai untuk tutup layanan CS, tenggat pengaduan, sesi perdagangan, dan pemberitahuan libur ke nasabah. Selama daftarnya kosong, semua hari Senin–Jumat dianggap hari kerja dan tidak ada pemberitahuan libur.

### Pemberitahuan libur bursa ke nasabah (migrasi `0233`, Hub)

- **Baru:** di hari bursa terakhir sebelum libur, pada pukul 16.30 WIB (bisa diatur), nasabah otomatis menerima notifikasi push, misalnya "Bursa libur Kamis, 24 Desember 2026 – Jumat, 25 Desember 2026. Cuti Bersama Natal, Natal. Perdagangan dibuka kembali Senin, 28 Desember 2026." Strip banner dengan isi yang sama tampil di aplikasi sampai bursa buka lagi.
- Sumbernya daftar **Hari libur** dan **Sesi perdagangan bursa** di **Pengaturan → Jam layanan, bursa & libur**. Libur yang bersambung dengan akhir pekan atau cuti bersama digabung menjadi satu pemberitahuan, dan setiap penutupan hanya dikirim sekali.
- Pengaturannya ada di kartu baru **Pemberitahuan libur bursa ke nasabah** (Super Admin): saklar, jam kirim, serta judul dan isi bahasa Indonesia dan Inggris. Kartu ini juga menampilkan pratinjau libur berikutnya dan riwayat pengiriman. **Bawaannya menyala.** Matikan dulu bila tidak ingin mengirim ke nasabah, misalnya di server uji.
- Notifikasi mengikuti preferensi **Pengumuman** dan jam tenang nasabah. Banner otomatis tampil di **Banner & Popup** dan bisa dihapus dari sana.
- Kolom jam di Hub sekarang bisa diketik tanpa titik dua: `0930` langsung menjadi `09:30`, dan `930` menjadi `09:30` saat pindah kolom.
- **Cara pasang:** langkah update biasa. Periksa daftar libur tahun ini dan tahun depan sebelum update, karena pemberitahuan berikutnya langsung dijadwalkan dari daftar itu.

### Sesi perdagangan bursa (migrasi `0231`, Hub)

- **Latar belakang:** Kesehatan sistem dan tab **Komunitas → Alert harga** memberi peringatan "Harga intraday berhenti masuk" saat istirahat siang. Pemeriksaan data dari OLT menganggap bursa buka tanpa putus dari 09.00 sampai 16.00.
- **Sekarang:** ada pengaturan baru **Pengaturan → Jam layanan, bursa & libur → Sesi perdagangan bursa (WIB)**, khusus Super Admin. Sesi diatur per hari, paling banyak 3 sesi per hari. Bawaannya:
  - Senin–Kamis: 09.00–12.00 dan 13.30–16.00;
  - Jumat: 08.45–11.30 dan 14.00–16.00;
  - Sabtu dan Minggu: tanpa sesi.

  Hari libur di daftar libur yang sama tidak punya sesi. Cocokkan jadwal ini dengan jadwal BEI yang berlaku setelah update.
- **Yang berubah:**
  - alert `market_quotes:stale` (harga intraday) dan `trade_ingest:no_sync` (sinkron trader Berbagi Trade) hanya muncul di dalam sesi;
  - hitungan menitnya dimulai dari kiriman terakhir atau dari jam mulai sesi, mana yang lebih akhir, jadi alert tidak langsung muncul begitu sesi II dibuka;
  - tab **Alert harga** menulis "Bursa sedang istirahat. Sesi berikutnya mulai 14.00 WIB" atau "Bursa sedang tutup. Buka lagi …" sebagai ganti peringatan.
- **Nilai bawaan baru (migrasi `0232`):** jam layanan CS Sabtu dan Minggu sekarang tutup (Senin–Jumat tetap 08.00–22.00), dan sesi perdagangan memakai jadwal di atas. Server yang pengaturannya masih sama persis dengan bawaan lama ikut diperbarui. Pengaturan yang sudah diubah dari Hub tidak disentuh, jadi periksa lagi kartu **Jam layanan (WIB)** bila CS memang buka di akhir pekan.
- **Tidak berubah:** prioritas tiket "masalah transaksi" tetap memakai jam bursa 09.00–16.00 (`market.hours`), termasuk saat istirahat.
- **Untuk tim OLT:** pengirim harga intraday boleh berhenti saat istirahat siang ([harga-pasar.md](../integration/harga-pasar.md) bagian 5).
- **Cara pasang:** langkah update biasa (`git pull --ff-only` di repo server dan Hub, lalu `make up`, atau `.\make.ps1 up` di Windows). Tidak ada restart database.

### Database memakai core dan RAM sesuai ukuran server

- **Latar belakang:** uji beban di server 4 core menunjukkan database adalah bagian pertama yang penuh. Batasnya 2 core, dan kedua core itu penuh di ±400 pengguna aktif. Sebelumnya batas 2 core ini tertulis mati di `docker/compose.yml`, jadi server yang lebih besar pun tidak bisa memberi database lebih banyak core.
- **Sekarang:** batas CPU database diatur lewat `DB_CPUS` di `docker/.env`. Pilihan **1) Semua** di `make server-role` (Windows: `.\make.ps1 server-role`) mengisi angkanya otomatis sesuai mesin:
  - CPU: setengah dari core server, minimal 2;
  - RAM: 35% dari RAM server, minimal 2 GB;
  - cache Postgres: ±25% dan ±75% dari RAM database.

  Server baru yang dipasang dengan `server-install.sh` langsung mendapat angka ini.
- **Server yang sudah terpasang:** tanpa langkah tambahan, angkanya tetap seperti sebelumnya (2 core, 2 GB). Untuk menyesuaikan dengan ukuran server, jalankan `make server-role`, pilih **1**, lalu `make up` di luar jam ramai, karena **database di-restart sekali** (±20 detik). Jalankan lagi setiap kali CPU atau RAM server ditambah.

## 3 Desember 2026

### Cache Postgres diperbesar, dan database bisa dipindah ke server sendiri

- **Cache Postgres:** sebelumnya Postgres hanya memakai 128 MB cache (`shared_buffers`) walau batas containernya 2 GB. Sekarang bawaannya 512 MB dan perkiraan cache sistem 1,5 GB, diatur lewat `DB_SHARED_BUFFERS` dan `DB_EFFECTIVE_CACHE_SIZE` di `docker/.env`. Kalau `DB_MEMORY` di server Anda lebih besar dari 2G, naikkan keduanya (±25% dan ±75% dari `DB_MEMORY`).
- **Peran server:** perintah baru `make server-role` (Windows: `.\make.ps1 server-role`) dan pertanyaan pertama di `scripts/server-install.sh`: server menjalankan semua (bawaan), hanya database, atau hanya aplikasi dengan database di server lain. Server yang sudah terpasang otomatis tetap **Semua** dan tidak perlu diapa-apakan. Cara memindahkan database ada di [skalabilitas.md](skalabilitas.md#database-di-server-sendiri).
- **Cara pasang:** langkah update biasa. **Database di-restart sekali** (±20 detik) karena pengaturan cache berubah, jadi jalankan `make up` di luar jam ramai.

### Pemantauan kapasitas database (migrasi `0230`, Hub)

- **Hub:** tab baru **Pengaturan → Sistem → Kesehatan sistem → Database** (Super Admin): ukuran database dan pertumbuhannya, grafik ukuran harian, 50 tabel terbesar, dan 20 query paling berat.
- **Peringatan baru di Kesehatan sistem:** tabel di atas ±50 juta baris, tabel bertambah ≥ 5 GB dalam 7 hari, database bertambah ≥ 25% (minimal 2 GB) dalam 7 hari, dan autovacuum yang tertinggal. Semuanya tingkat peringatan, bukan kritis.
- Ukuran tabel dicatat setiap jam oleh job `db-capacity-snapshot` (±30 ms per jalan). Grafik dan kolom pertumbuhan baru terisi setelah beberapa hari.
- `pg_stat_statements` sudah aktif di image database, jadi **tidak perlu restart database**.
- **Cara pasang:** langkah update biasa (`git pull --ff-only` di repo server dan Hub, lalu `make up`, atau `.\make.ps1 up` di Windows).

### Pantau otomatis saham dari watchlist (migrasi `0229`)

- **Aplikasi:** pengguna bisa menyalakan "saham yang ditambahkan ke watchlist ikut dipantau" di pengaturan Komunitas & Privasi. Bawaannya mati, dan pilihannya tersimpan di server sehingga sama di semua perangkat.
- Pengaturan ini ikut dalam ekspor data pengguna dan terhapus saat akun dihapus.
- Perlu library `rendezvous_community` versi berikutnya untuk tampil di aplikasi; aplikasi lama tidak berubah.
- **Cara pasang:** langkah update biasa (`git pull --ff-only`, lalu `make up`).

## 2 Desember 2026

### Angka di pesan error dan pratinjau chat dua bahasa (migrasi `0227`, `0228`)

- **Pesan error batas** (misalnya "maksimal 20 alert", "maksimal 3 chat disematkan", "kata kunci minimal 2 karakter", batas waktu edit, ukuran gambar) kini mengirim angkanya sebagai data. Aplikasi bisa menampilkan angka itu dalam bahasa pengguna; aplikasi lama tetap menampilkan teks umum.
- **Pratinjau daftar chat** kini memberi tahu jenis pesan terakhir: teks, lampiran, pesan dihapus, kejadian grup, atau pesan sistem CS. Aplikasi bisa menulis "Attachment" atau "Message deleted" untuk pengguna berbahasa Inggris, bukan "[lampiran]" dan "[pesan dihapus]". Kejadian grup (anggota ditambahkan, nama grup diubah, dan lainnya) ikut bisa diterjemahkan. Aplikasi lama tidak berubah.
- Perlu library `rendezvous_community` versi berikutnya untuk tampil di aplikasi.
- **Cara pasang:** langkah update biasa (`git pull --ff-only`, lalu `make up`). Migrasi `0228` mengisi jenis pratinjau untuk semua room yang sudah ada dalam satu kali jalan.

### Versi bahasa Inggris untuk konten staf (migrasi `0225`, Hub)

- **Hub:** editor Banner & Popup, Komunitas → Notifikasi, Komunitas → Postingan resmi (judul pengumuman), dan Kepatuhan → Dokumen hukum punya bagian **Versi bahasa Inggris (opsional)**. Peninjau melihat versi Inggris sebelum menyetujui.
- **Aplikasi:** pengguna berbahasa Inggris menerima versi Inggris untuk banner dan popup, notifikasi info, notifikasi kampanye (termasuk push), judul pengumuman tersemat, dan dokumen hukum. Bila versi Inggris kosong, versi bahasa Indonesia yang tampil. Aplikasi perlu library `rendezvous_community` versi berikutnya yang mengirim bahasa pengguna; versi lama tetap menerima bahasa Indonesia.
- **Aturan:** versi Inggris notifikasi, pengumuman, dan dokumen hukum hanya bisa diubah selama masih draf, jadi ikut ditinjau empat mata. Staf yang mengisi versi Inggris dokumen hukum dihitung sebagai pengubah draf dan tidak bisa menyetujuinya sendiri.
- **Belum termasuk:** nama topik tiket (sudah dua bahasa sejak awal) dan syarat Berbagi Trade di layar pengajuan.
- **Cara pasang:** langkah update biasa (`git pull --ff-only` di repo server dan Hub, lalu `make up`).

### Kartu riset dalam bahasa Inggris (migrasi `0226`, layanan `research` 0.4.0)

- Kartu riset laporan keuangan kini dibuat dalam dua bahasa. Pengguna aplikasi berbahasa Inggris melihat judul, kalimat utama, angka, poin, dan disclaimer dalam bahasa Inggris, contohnya "Net profit for Q3 up 18.2% YoY". Notifikasi otomatis untuk pemantau saham ikut punya versi Inggris.
- Pengirim data riset tidak perlu mengubah apa pun. Laporan yang diolah sebelum pembaruan ini tetap hanya berbahasa Indonesia.
- Aplikasi memilih versi kartu sesuai bahasa setelah memakai library `rendezvous_community` versi berikutnya. Aplikasi lama tetap menampilkan versi Indonesia.
- **Cara pasang:** langkah update biasa. `make up` membangun image `olt-social/research:0.4.0` dan menjalankan migrasi.

### Notifikasi dan pesan error bisa dua bahasa (migrasi `0224`)

- **Push ke HP berbahasa Inggris** kini memakai teks Inggris untuk notifikasi Jejak ide, keputusan banding, dan kutipan postingan. Sebelumnya notifikasi ide dan banding terkirim dalam bahasa Indonesia, dan push kutipan hanya berjudul "Notifikasi baru".
- **Notifikasi Jejak ide** di kotak masuk kini juga menyimpan angka mentah (target, harga batas, harga acuan, harga hasil, tanggal selesai, jumlah hari), sehingga aplikasi bisa menyusun kalimatnya sesuai bahasa pengguna. Judul dan isi lama tetap ada untuk aplikasi versi lama.
- **Notifikasi Berbagi Trade** di kotak masuk menyimpan judul dan isi dalam dua bahasa.
- **Pesan error "kondisi alert sudah terpenuhi"** kini berisi kode saham dan harga (atau persentase) sebagai data, bukan kalimat berbahasa Indonesia. Aplikasi dengan library `rendezvous_community` 2.9.2 menampilkannya sesuai bahasa pengguna; versi lama menampilkan teks umum.
- **Cara pasang:** langkah update biasa (`git pull --ff-only`, lalu `make up`). Tidak ada pengaturan baru.

## 1 Desember 2026

### Alert harga (migrasi `0223`, layanan `integration` 0.6.0, Hub, library 2.8.0)

- **Fitur baru untuk nasabah:** alert harga seperti di Stockbit. Nasabah memasangnya di halaman saham: harga naik ke atau turun ke angka tertentu, naik/turun N% hari ini, atau bergerak N% dari harga acuan pribadi (misalnya harga beli). Notifikasi push dan di aplikasi datang ±30 detik setelah harga menyentuhnya, mengikuti preferensi **Pasar** dan jam tenang. Daftar **Alert saya** menampilkan alert aktif dan riwayatnya.
- **Data dari OLT:** endpoint baru `POST /integration/v1/market/quotes` untuk cuplikan harga intraday setiap 30 detik selama jam bursa, hanya saham yang berubah, plus batch kosong sebagai tanda pengirim hidup. Memakai API key yang sama dengan harga harian (izin **Kirim harga harian**). Kontrak: [docs/integration/harga-pasar.md](../integration/harga-pasar.md) bagian 5.
- **Hub:** tab baru **Komunitas → Alert harga** (status data intraday, ringkasan, saham terbanyak, pengaturan Super Admin). Dokumentasi API di **Pengaturan → API Integrasi** memuat endpoint baru.
- **Batas bawaan:** 20 alert aktif per nasabah, 5 per saham, 10 saham berbeda, masa berlaku 7/30/90 hari (bawaan 30), riwayat disimpan 90 hari.
- **Alert baru (peringatan):** `market_quotes:stale` bila fitur aktif dan kiriman intraday berhenti lebih dari 3 menit di jam bursa.
- **Privasi:** alert ikut ekspor data pribadi dan dihapus bersama akun.
- **Bawaan mati.** Tidak ada yang berubah bagi nasabah sampai Super Admin menyalakannya.
- **Cara pasang:**
  1. `git pull --ff-only` di repo server dan Hub.
  2. `make up`. Migrasi `0223` berjalan otomatis dan layanan `integration` 0.6.0 dibangun ulang.
  3. Perbarui Hub.
  4. Minta tim OLT mulai mengirim `POST /integration/v1/market/quotes`. Pastikan kartu **Status data intraday** di **Komunitas → Alert harga** bergerak setiap 30 detik di jam bursa.
  5. Nyalakan **Aktifkan alert harga**. Aplikasi perlu library `rendezvous_community` 2.8.0 untuk menampilkan tombol **Pasang alert** dan daftar **Alert saya**; aplikasi lama tidak terpengaruh.

## 30 November 2026

### Tab Stream Ide (migrasi `0222`, Hub, library 2.4.0)

- Tab bawaan kelima **Ide** di atas stream aplikasi: hanya postingan yang punya jejak ide, terbaru dulu. Bawaannya aktif, tetapi server menyembunyikannya selama **Jejak ide** mati, jadi tidak ada tab kosong.
- Hub: **Komunitas → Tab Stream** menampilkan baris **Ide** dengan isi "Hanya post jejak ide" dan keterangan bila Jejak ide sedang mati.
- Aplikasi: library `rendezvous_community` 2.4.0 menampilkan ikon lampu dan langsung memasukkan postingan ide baru ke tab. Aplikasi dengan library lama tetap mendapat tab Ide (penyaringan di server), hanya ikonnya umum.
- Langkah: migrasi berjalan lewat `make up` (atau `make migrate`), lalu perbarui Hub. Tidak ada pengaturan baru.

### Hub: menu tersusun per bidang, Berbagi Trade jadi menu sendiri (Hub saja)

- Bilah atas kini berurutan per bidang dengan garis pemisah: layanan nasabah (Layanan Nasabah, Akun Nasabah, Pusat Bantuan), fitur aplikasi (Komunitas, Berbagi Trade, Banner & Popup), Kepatuhan, pemantauan (Dashboard, Laporan), lalu Pengaturan.
- **Berbagi Trade** keluar dari **Kepatuhan ▾** dan menjadi menu sendiri untuk semua peran, di alamat `/trade-share`. Alamat lama `/compliance/trade-share` dialihkan otomatis; izin tidak berubah.
- Tab Pengaturan Berbagi Trade punya kartu **Dokumen untuk nasabah** (status S&K dan Pernyataan Risiko, tautan ke Dokumen hukum). Kartu **Data dari OLT** selalu punya tombol **Buka API Integrasi** untuk Super Admin.
- **Ctrl K** bisa langsung membuka setiap bagian Pengaturan (mis. **API Integrasi**, **Keamanan login**) dan setiap tab Berbagi Trade.
- Tidak ada migrasi atau langkah server. Cukup perbarui Hub.

### Berbagi Trade aktif kembali: data order lewat API integrasi (migrasi `0221`, layanan `integration` 0.5.0, Hub)

- **Sumber data berganti.** Relay ZeroMQ ke iProxy (`services/trade-relay`) dan simulator `dummy-iproxy` dihapus. OLT kini mengirim order dan trade nasabah trader ke API integrasi: `GET /integration/v1/orders/accounts` untuk menarik daftar trader (sekitar sekali per menit, `304` bila tidak berubah) dan `POST /integration/v1/orders/events` untuk batch 1–500 event. Server kita tidak memanggil OLT, dan OLT tidak perlu membuka port iProxy atau mendaftarkan identity.
- **Aturannya tetap sama**: trader disetujui Kepatuhan, pelanggan melihat order trader yang sudah match setelah jeda (minimal 15 menit), saham dikecualikan, board, serta sembunyikan harga/lot. Nomor order dan trade hanya disimpan sebagai hash.
- **Hub**: menu **Berbagi Trade** tampil lagi untuk Super Admin dan staf berizin. Tab Pemantauan punya kartu **Data dari OLT** (rekening trader yang disinkronkan, sinkron terakhir, batch terakhir, hitungan event hari ini, peringatan). **Pengaturan → API Integrasi** punya izin key baru **Aktivitas order** (`order_events`), dan Dokumentasi API memuat kedua endpoint.
- **Yang dihapus di Hub**: Pengaturan → Relay Trade (alamat iProxy, identity, heartbeat, kunci AES), Sistem → Relay Trade (sambung ulang/restart), izin staf `trade_relay.operate`, dan notifikasi trade ke pemilik order (`trade_notify.enabled`). Push Trade Confirmation ke pemilik order tetap dikirim notifEngine OLT.
- **Riwayat aktivitas order disimpan.** Selain kondisi terakhir tiap order trader, server kini mencatat setiap perubahannya (order baru, amend, withdraw, ditolak, match), termasuk order yang tidak pernah match, dengan waktu kejadian dari OLT (`event_at`, opsional). Riwayat disimpan selama `trade_share.retention_days` (bawaan 30 hari), ikut dalam ekspor data pribadi trader, dan bisa dipakai untuk fitur berikutnya. Tabel `private.trade_order_events`.
- **Semua POST integrasi menerima `Content-Encoding: gzip`.** Ukuran setelah dibuka tetap dibatasi `MAX_BODY_BYTES`; encoding lain dijawab `415 unsupported_encoding`, gzip rusak `400 invalid_encoding`.
- **Alert baru** (peringatan): `trade_ingest:no_sync` (OLT tidak menyinkronkan daftar trader lebih dari `health.trade_ingest_sync_minutes`, bawaan 10 menit, di jam bursa), `trade_ingest:invalid` (banyak event tidak valid), `trade_ingest:unfiltered` (OLT mengirim nasabah yang bukan trader). Alert `trade_relay:*` dan pengaturan `health.trade_relay_*` dihapus.
- **Bawaan tetap mati.** Tidak ada yang berubah bagi nasabah sampai `trade_share.enabled` dinyalakan.
- **Yang perlu dilakukan OLT:** membangun pengirim sesuai [docs/integration/aktivitas-order.md](../integration/aktivitas-order.md): tarik daftar trader, saring event dengan daftar itu, kirim per batch (≤ 1 detik atau 500 event) dengan gzip. Super Admin membuatkan API key berizin **Aktivitas order** dengan IP server OLT dan batas minimal 120 request per menit. Langkah lengkap: [docs/berbagi-trade/operasional.md](../berbagi-trade/operasional.md).
- **Cara pasang:**
  1. `git pull --ff-only` di repo server dan Hub.
  2. `make up`. Migrasi `0221` berjalan otomatis dan layanan `integration` 0.5.0 dibangun ulang. Migrasi ini juga menghapus kunci dan IV AES relay (`trade_relay.aes_key`, `trade_relay.aes_iv`) dari Vault.
  3. Bila container relay lama pernah dijalankan di server ini, hapus sekali (hanya bila ada di `docker ps -a`):

     ```bash
     docker rm -f olt-social-trade-relay-1 olt-social-dummy-iproxy-1
     ```

## 29 November 2026

### Teks, QR, dan gambar berulang di gambar (migrasi `0220`, layanan baru `image-signals` 0.1.0, Hub)

- Gambar post dan chat (bukan chat CS) kini juga diperiksa untuk **teks dalam gambar** (OCR Tesseract, bahasa Indonesia + Inggris, dicek dengan kebijakan konten yang sama seperti postingan), **QR code** (ZBar), dan **gambar berulang** (perceptual hash: gambar yang sama dari ≥ 3 akun dalam 24 jam, atau mirip gambar yang pernah dihapus moderator).
- Pemeriksaan berjalan di latar setelah unggahan selesai, jadi unggahan tidak melambat. Gambar yang terkena **ditahan** dan masuk antrean **Komunitas → Moderasi → Gambar ditahan** beserta alasannya; tidak ada yang dihapus otomatis.
- Semua komponen open source dan berjalan di server sendiri tanpa internet: Tesseract (Apache-2.0), ZBar (LGPL-2.1), dan hash buatan sendiri.
- Pengaturan di Hub, **Kepatuhan → Kebijakan konten → Ambang gambar**, kartu **Teks, QR & gambar berulang**: aktif/mati per sinyal, jumlah akun dan jendela jam gambar berulang, serta status antrean. Bawaan semua aktif.
- **Kebutuhan server:** container baru `image-signals` (±1 CPU, 768 MB). OCR memakai CPU sekitar 0,5–2 detik per gambar; naikkan `IMAGE_SIGNALS_CONCURRENCY` atau jumlah replika bila antrean menumpuk (terlihat di pengaturan Hub).
- **Cara pasang:** langkah update biasa (`git pull --ff-only` di repo server dan Hub, lalu `make up`). Build image pertama kali mengunduh paket Tesseract dan ZBar dari repositori Debian.

### Tuning performa dan spesifikasi API integrasi (migrasi `0219`, 11 layanan, Hub)

- **Database (`0219`)**: index baru untuk pola yang sebelumnya memindai seluruh tabel: penggabungan notifikasi like dan follow, tandai baca per room, daftar aktor notifikasi, halaman pengikut untuk notifikasi postingan baru, batas pembuatan room, komentar teratas di feed, sapuan tiket selesai, promosi akun baru, dan pembersihan metrik kesehatan. Trigger postingan tidak lagi menjalankan validasi isi saat yang berubah hanya jumlah like atau komentar. Membuka DM yang sudah ada tidak lagi mencoba membuat room baru, sehingga tidak lagi bisa terkena batas pembuatan room.
- **Layanan**:
  - Koneksi HTTP dipakai ulang di semua layanan yang memanggil database atau storage secara paralel.
  - `share-link` tidak lagi tertahan saat database lambat, dan permintaan bersamaan untuk tautan yang sama hanya memanggil database sekali.
  - `notifier` memperlambat polling saat antrean kosong (sampai 15 detik), dan `CREDENTIALS_RELOAD` bawaan menjadi 30 detik.
  - `link-preview` melaporkan hasil secara berkelompok.
  - `nasabah-gateway` tidak lagi menahan permintaan saat memperbarui sesi csAdmin.
  - `auth-bridge` menggabungkan login bersamaan dengan token yang sama.
  - `media` dan `classifier` tidak lagi menyalin ulang buffer unggahan.
  - Versi baru: auth-bridge 0.7.1, notifier 0.2.1, janitor 0.2.1, classifier 0.1.3, media 0.3.1, integration 0.4.1, research 0.3.2, link-preview 0.2.1, share-link 0.1.8, healer 0.2.1, nasabah-gateway 0.1.3.
- **Hub**: daftar tiket tidak lagi dimuat ulang di semua agen untuk setiap pesan nasabah, polling dikurangi saat realtime tersambung, halaman Pengaturan memuat bagian yang dibuka saja, dan tabel kata terlarang tetap ringan walau berisi ribuan kata.
- **Spesifikasi API integrasi**: semua endpoint `/integration/v1` dalam satu file OpenAPI `docs/api/integrasi.openapi.yaml` (dibuat ulang dengan `python scripts/integration-api.py`), dan ringkasannya tampil di Hub **Pengaturan → API Integrasi → Dokumentasi API**: endpoint, izin, contoh body, contoh respons, dan kode error.
- **Cara pasang:** langkah update biasa (`git pull --ff-only` di repo server dan Hub, lalu `make up`). Migrasi `0219` membuat index di tabel notifikasi, yang bisa memakan beberapa detik sampai menit pada data besar; jalankan di luar jam ramai.

### Jejak ide (migrasi `0218`, `integration` 0.4.0, Hub)

- **Jejak ide**: nasabah bisa menambah kartu ide di postingan (saham, bullish/bearish, target dan harga batas opsional, jangka 5/20/60 hari bursa). Server menilai hasilnya dari harga harian: tercapai, menyentuh batas, jangka berakhir, ditutup penulis, atau tidak dinilai. Yang ditampilkan hanya hasil per ide, tanpa skor akurasi atau peringkat. Pengguna lain bisa **mengikuti** ide dan mendapat notifikasi saat ide selesai.
- Aturan pasar Indonesia: target dan batas wajib sesuai fraksi harga BEI, harga acuan memakai penutupan hari bursa (batas waktu 15:50 WIB), saham Papan Pemantauan Khusus dan akun baru tidak bisa membuat ide, lonjakan harga di atas batas auto rejection (aksi korporasi) ditinjau moderator.
- **Data harga** dikirim OLT lewat `POST /integration/v1/market/daily-prices` dengan API key berizin baru **Kirim harga harian** (`market_data`). Panduan untuk tim OLT: `docs/integration/harga-pasar.md`.
- **Hub**: tab baru **Komunitas → Jejak ide** (kelompok Pengawasan) untuk status data harga, tinjauan lonjakan harga, daftar ide, membatalkan ide, dan pengaturan (Super Admin).
- **Bawaan mati.** Jejak ide baru tampil di aplikasi setelah Super Admin mengaktifkannya di Hub. Nyalakan setelah data harga dari OLT sudah masuk beberapa hari.
- **Cara pasang:** langkah update biasa (`git pull --ff-only` di repo server dan Hub, lalu `make up`).

### Tautan berbagi profil (migrasi `0217`, `share-link` 0.1.7, Hub)

- **Tautan profil** `https://<domain tautan>/u/<handle>` dengan desain yang sama dengan halaman post: foto, nama, label resmi/terverifikasi, bio, jumlah postingan, pengikut, dan mengikuti, bulan bergabung, tombol **Buka di aplikasi** (`<skema>://u/<handle>`), dan tautan unduh. Postingan profil tidak ditampilkan.
- **Hanya profil yang boleh tampil.** Halaman profil terbuka untuk akun resmi dan profil yang pernah dibagikan dari aplikasi. Profil lain, terhapus, tamu, staf, atau yang di-ban menampilkan "Profil tidak tersedia".
- **Statistik** di Komunitas → Analitik → Tautan berbagi kini menghitung tautan profil juga, ditambah tabel **Profil paling banyak dibuka**. Pengaturan → Tautan berbagi menampilkan jumlah profil yang pernah dibagikan dan contoh tautan profil.
- **Routing:** Traefik dev dan prod kini meneruskan `/u/*` ke `share-link`, dan file `apple-app-site-association` memuat `/u/*`.
- **Aplikasi:** tombol **Bagikan profil** dan pembukaan tautan `/u/<handle>` di aplikasi menyusul lewat pembaruan aplikasi OLT. Sampai saat itu halaman profil hanya terbuka untuk akun resmi.
- **Cara pasang:** langkah update biasa (`git pull --ff-only` di repo server dan Hub, lalu `make up`). Tidak ada pengaturan baru.

## 28 November 2026

### Hub lebih tertata, statistik tautan pindah ke Analitik, kutipan di halaman tautan (migrasi `0215`–`0216`, `share-link` 0.1.6, Hub)

- **Statistik tautan berbagi** pindah dari Pengaturan ke **Komunitas → Analitik → Tautan berbagi** dan kini mengikuti rentang tanggal halaman Analitik (termasuk rentang kustom, maks. 366 hari; migrasi `0215`). Pengaturan → Tautan berbagi hanya berisi pengaturan dan tombol **Buka Analitik**.
- **Tab Komunitas dikelompokkan**: **Konten** (Postingan resmi, Riset, Notifikasi, Akun resmi), **Pengawasan** (Moderasi, Room saham), **Aplikasi** (Indeks, Fitur & versi, Tab Stream), dan **Analitik**. Ringkasan angka di atas tab hanya tampil di Konten dan Pengawasan.
- **Menu Kepatuhan ▾ dikelompokkan**: Pengaduan nasabah, Aturan, dan Catatan & bukti.
- **Halaman tautan berbagi** kini menampilkan **post yang dikutip** sebagai kartu kecil di dalam post (nama, tanggal, isi, dan gambar pertama; migrasi `0216`). Bila post yang dikutip sudah dihapus atau disembunyikan, yang tampil hanya "Postingan yang dikutip tidak tersedia". Tampilannya juga dirapikan: post berada di satu lembar putih di atas latar abu-abu muda, lebih mudah dibaca di HP.
- **Cara pasang:** langkah update biasa (`git pull --ff-only` di repo server dan Hub, lalu `make up`).

### Kutip post (migrasi `0214`, `rendezvous_community` 1.67.0)

- Nasabah bisa **mengutip** post orang lain: membagikan ulang post itu ke feed sendiri dengan komentar. Post asli tampil sebagai kartu kecil di bawah komentar dan bisa diketuk.
- Tombol **Kutip** ada di bar aksi post, dengan jumlah kutipan. Menu ⋮ punya **Lihat N kutipan**.
- Aturannya mengikuti pengaturan yang sudah ada:
  - post yang dihapus, ditahan moderasi, atau milik akun yang di-ban tidak bisa dikutip;
  - akun yang saling blokir tidak bisa saling mengutip;
  - bila pemilik post membatasi siapa yang bisa membalas (Kontrol komentar), hanya yang boleh membalas yang bisa mengutip.
- Bila post asli kemudian dihapus atau disembunyikan, kartu di post kutipan berubah menjadi "Postingan ini tidak tersedia". Isinya tidak ikut tampil lagi.
- Penulis post asli mendapat notifikasi baru **Kutipan** ("Ani mengutip postingan Anda"). Beberapa kutipan untuk post yang sama digabung. Jenis ini bisa dimatikan di pengaturan notifikasi aplikasi.
- Moderasi tidak berubah: post kutipan adalah post biasa, jadi laporan, penahanan, dan deteksi manipulasi berlaku seperti biasa.
- **Cara pasang:** langkah update biasa. App OLT perlu `rendezvous_community` 1.67.0 agar tombol dan kartu kutipan tampil. App lama tetap berjalan, hanya belum menampilkan kutipan.

### Deteksi sentimen seragam (pompom) dan akun berulang (migrasi `0213`, Hub)

- Jenis alert manipulasi baru **Sentimen seragam (pompom)**. Alert muncul bila dalam 1 jam terakhir hampir semua postingan berlabel sentimen untuk satu saham searah (≥ 90% bullish, atau ≥ 90% bearish), datang dari minimal 8 akun berbeda, minimal 15 postingan berlabel, dan jumlah mention di atas 3× rata-rata per jam saham itu. Aksi otomatisnya sama dengan alert lain: slow mode room saham. Postingan **tidak** ditahan otomatis, karena sentimen saja belum cukup sebagai bukti.
- Ambangnya bisa diubah di **Kepatuhan → Kebijakan konten → Anti-manipulasi saham → Sentimen seragam (pompom)**, dengan alur persetujuan yang sama seperti pengaturan lain.
- Alert **lonjakan mention** dan **konsentrasi akun baru** kini juga membawa daftar postingan (tombol **Postingan 1, 2, …**) dan jumlah akun terkait, sama seperti posting terkoordinasi.
- **Komunitas → Moderasi → Indikasi manipulasi** kini punya bagian **Akun yang berulang muncul**: akun yang ikut di 2 alert atau lebih dalam 30 hari terakhir, beserta saham, tanda akun baru/diblokir, dan tombol untuk membuka akun.
- **Cara pasang:** langkah update biasa.

### Statistik tautan berbagi (migrasi `0212`, `share-link` 0.1.5, Hub)

- **Hub → Pengaturan → Tautan berbagi → Statistik** (Super Admin) menampilkan, untuk 7/30/90 hari terakhir:
  - berapa kali halaman tautan dilihat, dipisah dari pratinjau WhatsApp/Telegram/bot;
  - berapa kali tombol **Buka di …** diketuk;
  - berapa kali tautan langsung membuka aplikasi;
  - unduhan per platform (Android, iPhone, Windows, Mac);
  - grafik per hari dan 10 postingan yang paling banyak dibuka.
- Yang disimpan hanya hitungan per post per hari (WIB). Tidak ada IP, User-Agent, atau cookie yang disimpan. Data harian dihapus otomatis setelah 400 hari.
- Tautan unduh di halaman post kini lewat `/p/<kode>/get/<platform>` (dicatat, lalu diteruskan ke tautan unduh dari Hub). Tidak ada perubahan di Traefik, karena path tetap di bawah `/p/`.
- Variabel baru opsional untuk `share-link`: `STATS_INTERVAL` (bawaan `30s`) dan `STATS_MAX_CODES` (bawaan `20000`). Tidak perlu diisi.
- **Cara pasang:** langkah update biasa (`git pull --ff-only` di repo server dan Hub, lalu `make up`).

### Tampilan baru halaman tautan berbagi (migrasi `0211`, `share-link` 0.1.4)

- Halaman `/p/<kode>` kini satu kolom yang berfokus pada isi post: nama aplikasi di atas, penulis, teks dengan kode saham berwarna, gambar, chip saham yang disebut (maks. 3), jumlah suka/komentar, dan **Salin tautan** (di HP membuka menu bagikan bawaan).
- Di bawahnya satu tombol **Buka di <nama aplikasi>** dan tautan unduh per platform. Catatan "Konten ini pendapat pengguna, bukan rekomendasi investasi" ada di kaki halaman.
- Chip saham hanya menampilkan kodenya, karena nama emiten adalah data klien. Untuk indeks dari **Komunitas → Indeks**, namanya ikut tampil (migrasi `0211` menambah `stocks` ke pratinjau).
- **Nama di halaman** (judul atas, tombol **Buka di …**, kaki halaman) diambil dari **Pengaturan → Integrasi aplikasi → Identitas aplikasi → Nama aplikasi**. Isi `Rendezvous OLT` di sana.
- Nama di dialog browser "Buka Rendezvous OLT?" **tidak** diatur dari Hub. Nama itu milik aplikasi yang terpasang di komputer pengguna (Windows: `FileDescription`/`ProductName` di `windows/runner/Runner.rc` dan registry `URL:Rendezvous OLT`; Mac: `PRODUCT_NAME`).

### Tautan berbagi post (migrasi `0207`–`0209`, layanan baru `share-link` 0.1.2, Hub, `rendezvous_community` 1.66.0)

- **Fitur.** Nasabah bisa menyalin atau membagikan tautan post ke luar aplikasi (WhatsApp, Telegram, email), bentuknya `https://<domain tautan>/p/<kode>`.
  - Di HP yang sudah memasang aplikasi OLT, tautan langsung membuka aplikasi (Android App Links, iOS Universal Links).
  - Selain itu tampil halaman pratinjau: nama penulis, cuplikan teks, gambar pertama, tombol **Buka di aplikasi** (`rendezvous-olt://p/<kode>`), dan tombol unduh.
  - Di Windows dan Mac, halaman itu langsung mencoba membuka aplikasi, lalu browser menanyakan "Buka OLT?". Di Safari Mac, pengguna mengetuk tombol **Buka di aplikasi**.
  - Tombol unduh tersedia untuk Google Play, App Store, Windows, dan Mac (migrasi `0208`).
  - Halaman selalu bertema terang, termasuk di perangkat yang memakai mode gelap (0.1.2).
- **Privasi.** Post yang dihapus, ditahan moderasi, atau milik akun terhapus/di-ban tidak pernah ditampilkan. Halaman tidak diindeks mesin pencari. Pratinjau isi bisa dimatikan dari Hub. Membuka post di aplikasi tetap butuh login.
- **Hub, menu baru Pengaturan → Tautan berbagi (Super Admin).** Isinya: aktif/mati, domain tautan, nama dan skema aplikasi, pratinjau isi, package name + fingerprint SHA-256 Android, App ID iOS, serta tautan Google Play, App Store, dan Windows. Perubahan tercatat di jejak audit (sebelum/sesudah). Bawaannya **mati**: menu Salin tautan di aplikasi baru muncul setelah diaktifkan dan domain diisi.
- **Layanan baru `share-link`.** Traefik merutekan `/p/*`, `/.well-known/assetlinks.json`, dan `/.well-known/apple-app-site-association` ke layanan ini. Di produksi hanya di host `SHARE_DOMAIN` (opsional; kosong = `PROXY_DOMAIN`), dengan sertifikat Let's Encrypt otomatis lewat port 443. Tidak ada port baru.
- **Cara pasang:**
  1. `git pull --ff-only` di repo server dan Hub, lalu `make up`. Perintah ini menjalankan migrasi `0207`, membangun image `share-link`, dan membangun ulang Hub.
  2. Opsional: domain sendiri untuk tautan. Arahkan DNS A `share.<domain>` ke server, isi `SHARE_DOMAIN=share.<domain>` di `docker/.env`, lalu `make up` lagi (Traefik dibuat ulang).
  3. Di Hub **Pengaturan → Tautan berbagi**: isi **Domain tautan** dengan alamat yang sama (`https://share.<domain>`, atau `https://<PROXY_DOMAIN>`), lalu aktifkan. Di server dev/LAN: `http://<IP server>:8000`.
  4. Setelah app OLT siap: isi package name + fingerprint Android, App ID iOS/Mac, dan tautan unduh di **Pengaturan → Integrasi aplikasi → Identitas aplikasi**. Cek `https://<domain>/.well-known/assetlinks.json` (Hub menampilkan alamatnya).
  5. App OLT perlu `rendezvous_community` 1.66.0 dan penerusan tautan masuk ke paket. Di Windows juga perlu registrasi skema `olt` di installer dan app satu instance. Detail: `doc/integration.md` di repo library.
- **Skema dan identitas aplikasi di satu tempat (migrasi `0209`).**
  - Pindah ke **Pengaturan → Integrasi aplikasi**: kartu **Skema aplikasi** (dulu "Skema deep link aplikasi") dan kartu baru **Identitas aplikasi** (nama, Android, iOS & Mac, tautan unduh).
  - Skema **pertama** di daftar menjadi skema utama untuk tombol **Buka di aplikasi**, dan urutan yang diketik kini dipertahankan.
  - **Tautan berbagi** tinggal berisi aktif, domain, dan pratinjau, plus ringkasan aplikasi dan tombol ke Integrasi aplikasi.
  - Nilai yang sudah diisi di Tautan berbagi dipindahkan otomatis oleh migrasi.
- **Traefik dibuat ulang otomatis bila file rutenya berubah.** Sebelumnya rute baru (seperti `/p/...`) baru terbaca setelah `docker restart olt-social-traefik-1`. Gejalanya: membuka `/p/...` memunculkan dialog login Studio. Kini `make up` dan `.\make.ps1 up` mengirim hash file rute ke label Traefik, jadi Traefik dibuat ulang sendiri saat rutenya berubah (jeda ±2 detik).
- **Cek setelah pasang.** **Sistem → Kesehatan sistem** menampilkan layanan "Tautan berbagi". Lalu buka `https://<domain>/p/abcdefghij`; harus tampil "Tautan tidak tersedia" (404).

### Skema aplikasi `rendezvous-olt` (migrasi `0210`)

- **Alasan.** Skema `olt://` bisa bentrok dengan aplikasi lain (OLT juga singkatan Optical Line Terminal di jaringan fiber). App OLT Windows/Mac kini hanya mendaftarkan `rendezvous-olt://`, jadi tombol **Buka di aplikasi** menjadi `rendezvous-olt://p/<kode>`.
- **Otomatis saat `make up`.** Migrasi `0210` mengganti `olt` dengan `rendezvous-olt` di **Pengaturan → Integrasi aplikasi → Skema aplikasi**, baik yang masih bawaan maupun yang pernah disimpan Super Admin. Urutan dan skema lain tetap. Perubahannya tercatat di riwayat pengaturan. Bila daftar skema kosong atau rusak, bawaannya kini `rendezvous-olt`.
- **Banner/popup lama dengan tautan `olt://...`** tetap tersimpan, tetapi tautannya tidak lagi dikirim ke aplikasi karena skemanya sudah tidak diizinkan. Ubah tautannya ke `rendezvous-olt://...` di **Komunitas → Banner & Popup** bila masih dipakai.

## 27 November 2026

### Sertifikat HTTPS lewat port 443 saja

- Let's Encrypt kini memverifikasi domain lewat port 443 (TLS-ALPN-01), bukan port 80. Dari internet cukup port **443** yang dibuka; port 80 publik boleh ditutup. Aplikasi OLT memang hanya memakai 443.
- Port 80 tetap dipakai di LAN/VPN untuk Hub dengan `CS_CONSOLE_SCHEME=http`. Menutupnya dari internet dilakukan di NAT/firewall kantor, karena port Docker melewati ufw.
- Syarat baru: port 443 dari internet harus diteruskan langsung ke server, tidak lewat WAF atau load balancer yang membuka TLS.
- Sertifikat yang sudah ada tetap dipakai dan diperpanjang otomatis dengan cara baru.
- **Cara pasang:** `git pull --ff-only`, lalu `make up` (Traefik dibuat ulang). Tidak ada migrasi.

### Integrasi API Nasabah: audience bisa diatur dari Hub (migrasi `0205` dan `0206`, `nasabah-gateway` 0.1.2, Hub)

- Kolom baru **Audience** di **Pengaturan → Integrasi API Nasabah**, bawaannya `csAdmin`. Isinya harus sama dengan `audience` di config CS Admin service. Sebelumnya gateway selalu mengirim `csAdminEL` yang ditanam di kode, sehingga CS Admin service dengan nama lain menolak dengan log `wrong audience`.
- Blok **Kunci integrasi** kini berisi baris `audience`, jadi config CS Admin service cukup disalin dari Hub. CS Admin service perlu versi yang membaca `audience` dari config; versi lama mengabaikan baris ini dan tetap memakai nama di kodenya.
- Tes koneksi dan **Simpan & aktifkan** memakai audience yang diketik. Nilainya tercatat di jejak audit bersama alamat dan client id. Kolom kosong dan **Putuskan** kembali ke `csAdmin`.
- **Cara pasang:** `git pull --ff-only`, perbarui Hub, lalu `make up` (menjalankan migrasi). Integrasi yang sudah aktif tetap memakai nilai lamanya (`csAdminEL`) agar tidak putus. Untuk beralih: pasang CS Admin service versi baru, isi Audience di Hub, salin blok Kunci integrasi ke config CS Admin service lalu restart service itu, kemudian **Tes koneksi** dan **Simpan & aktifkan**.

### Akses Hub: cukup lewat IP atau domain internal, dan perbaikan build server baru

- `VPN_SOURCE_RANGES` boleh kosong. Kosong berarti Hub hanya bisa dibuka dari IP privat (LAN kantor dan VPN, termasuk `100.64.0.0/10` seperti Tailscale); dari internet tetap 403. Sebelumnya kosong berarti semua IP.
- `CS_CONSOLE_DOMAIN` kini boleh berupa IP LAN server (`10.251.252.243`) atau domain internal (`hub.kantor.local`). Pengaturan baru `CS_CONSOLE_SCHEME`:
  - `https` (bawaan, sama seperti sebelumnya): sertifikat Let's Encrypt, butuh domain publik.
  - `http`: Hub dilayani di port 80 tanpa sertifikat, untuk akses kantor saja. Domain API nasabah tetap HTTPS. Password staf lewat tanpa enkripsi, jadi pakai hanya di LAN tepercaya atau VPN. Rincian: [produksi.md](produksi.md).
- `server-install.sh` menanyakan alamat Hub (IP atau domain) dan protokolnya; alamat IP selalu memakai `http`.
- Build server baru sempat gagal karena dua sumber unduhan berubah. Image `backup` 0.2.1 memakai PostgreSQL client 17.12 (Alpine membuang 17.11). Image `classifier` 0.1.2 mengambil ONNX Runtime dari paket NuGet resmi Microsoft karena repo GitHub-nya dihapus; library-nya identik dan hasil pemeriksaan gambarnya sama.
- **Cara pasang:** `git pull --ff-only`, lalu `make up`. Server lama tidak perlu mengubah apa pun: tanpa `CS_CONSOLE_SCHEME`, Hub tetap HTTPS. Untuk beralih ke HTTP, isi `CS_CONSOLE_DOMAIN=<IP LAN server>` dan `CS_CONSOLE_SCHEME=http` di `docker/.env`, hapus `TLS_SNI_STRICT=false` bila pernah ditambahkan, lalu `make up`.

### Pembersihan otomatis storage, database, dan image Docker (migrasi `0204`, Hub)

- Job baru `housekeeping` berjalan setiap jam:
  - **Storage**: lampiran postingan atau pesan yang dihapus kini ikut dibuang saat arsipnya habis. Foto profil dan foto grup lama dibuang saat diganti. Unggahan yang batal dikirim, lampiran Pusat Bantuan yang tidak dipakai, dan dokumen postingan resmi yang ditolak atau dihapus juga dibersihkan.
  - **Database**: riwayat job terjadwal (puluhan ribu baris per hari) disimpan 7 hari. Jejak audit Hub dan riwayat sesi CS disimpan 5 tahun lalu dibuang per bulan. Catatan buka notifikasi diringkas lalu dihapus setelah 400 hari, tanpa mengubah statistik kampanye. Riwayat status moderasi disimpan 2 tahun.
- Empat batas baru tampil di **Kepatuhan → Retensi data** dan diubah lewat alur persetujuan yang sama.
- `make up` kini membuang image Docker versi lama milik stack ini dan build cache yang lebih tua dari 7 hari. Lewati dengan `NO_PRUNE=1` atau `-NoPrune`; lihat dulu dengan `make prune-images DRY_RUN=1` atau `.\make.ps1 prune-images -DryRun`.
- **Cara pasang:** `git pull --ff-only`, perbarui Hub, lalu `make up` (menjalankan migrasi). Kong tidak berubah.

## 26 November 2026

### Riset: notifikasi ke pemantau saham (migrasi `0203`, Hub)

- Saat postingan riset terbit, nasabah yang memantau saham itu kini menerima notifikasi (lonceng dan push) 2 menit kemudian. Ketuk notifikasinya untuk membuka postingan riset.
- Hanya laporan periode terbaru emiten itu yang dikabarkan. Unggahan laporan periode lama, revisi, dan laporan yang periodenya sudah lewat setengah tahun tidak mengirim notifikasi.
- Notifikasinya berupa kampanye biasa di **Komunitas → Notifikasi**, jadi bisa dibatalkan sebelum terkirim dan statistik bukanya tercatat. Detail laporan riset menampilkan status notifikasinya.
- Super Admin bisa mematikannya di **Riset → Pengaturan posting → Notifikasi ke pemantau saham** (bawaannya menyala).
- Aplikasi tidak perlu diperbarui.
- **Cara pasang:** `git pull --ff-only`, perbarui Hub, lalu `make up` (menjalankan migrasi). Kong tidak berubah.

### Riset: unggah zip bersama dokumennya (migrasi `0202`, layanan `research` 0.3.1, Hub)

- Di **Komunitas → Riset → Unggah laporan**, file yang diseret atau dipilih kini masuk daftar **Siap diunggah** dulu. Zip laporan dan PDF/Excel-nya diperiksa di daftar, dokumen dipasangkan ke laporannya, lalu semuanya dikirim bersama dengan tombol **Unggah**.
- Server menahan zip sampai dokumennya selesai diperiksa, jadi postingan riset langsung membawa lampirannya sejak dibuat, juga saat posting otomatis menyala.
- Nama emiten yang di file XBRL-nya tertulis ganda (misalnya "Tbk  Tbk") kini dirapikan menjadi satu. Laporan yang sudah ada tidak berubah.
- **Cara pasang:** `git pull --ff-only`, perbarui Hub, lalu `make up`. Perintah ini membangun image `olt-social/research:0.3.1` dan menjalankan migrasi. Kong tidak berubah.

### Riset: dokumen sumber ikut di postingan (migrasi `0201`, layanan `research` 0.3.0, Hub)

- Postingan riset kini bisa membawa **laporan aslinya**, berupa PDF atau Excel (`.xlsx`) dari IDX, sampai 3 dokumen per laporan, maksimal 20 MB per file. Nasabah membukanya dari aplikasi dengan library yang sudah mendukung dokumen postingan (v1.61.0).
- Dokumen bisa masuk dari tiga jalur:
  - Pengirim API memakai `POST /integration/v1/research/{id}/documents`.
  - Skrip `kirim-riset.ps1` mengirim PDF/XLSX yang namanya diawali nama zip-nya.
  - Staf menambahkannya di **Komunitas → Riset → detail laporan → Dokumen sumber**.
- Setiap dokumen diperiksa sebelum tampil: isinya harus benar-benar PDF atau XLSX, PDF tidak boleh berisi JavaScript, Excel tidak boleh berisi makro, dan file harus lolos antivirus. Dokumen yang lolos ditambahkan ke postingannya, termasuk postingan yang sudah terbit.
- Batas unggahan di edge untuk rute riset naik dari 8 MiB ke 20 MiB (`EDGE_BODY_MAX_RESEARCH`). Batas file zip tetap 8 MiB.
- **Cara pasang:** `git pull --ff-only`, perbarui Hub, lalu `make up`. Perintah ini membangun image `olt-social/research:0.3.0` dan menjalankan migrasi; Traefik membaca batas barunya sendiri. Kong tidak berubah.

### Dokumen di postingan resmi (migrasi `0200`, Hub)

- Postingan resmi bisa membawa sampai 5 dokumen: PDF, Excel (`.xlsx`), CSV, Word (`.docx`), dan PowerPoint (`.pptx`), maksimal 20 MB per file (CSV 10 MB). Format lama yang bisa memuat makro (`.xls`, `.doc`, `.ppt`, `.xlsm`) tidak diterima.
- Staf menambahkannya di **Komunitas → Postingan resmi → Buat postingan → Dokumen**. Peninjau bisa membuka dokumen sebelum menyetujui.
- Nasabah membuka dokumen dari aplikasi setelah library diperbarui. Aplikasi lama tetap menampilkan postingannya tanpa dokumen.
- File yang diunggah tetapi tidak jadi dipakai dihapus otomatis setiap hari.
- **Cara pasang:** `git pull --ff-only`, perbarui Hub, lalu `make up`. Tidak ada perubahan Kong atau layanan Go.

### Riset: pipeline umum dan kartu riset di aplikasi (migrasi `0199`, layanan `research`, Hub)

- Fitur laporan keuangan dari rilis `0197` kini menjadi fitur **Riset** yang umum. Laporan keuangan emiten adalah jenis pertama; jenis lain menyusul satu per satu dengan alur yang sama.
- Postingan riset sekarang membawa **kartu**: judul, kalimat utama, paragraf pembuka, angka kunci, poin bernomor, kotak "Poin utama", dan disclaimer. Bentuknya ditentukan server, jadi tampilannya bisa diperbaiki tanpa merilis ulang aplikasi. Aplikasi yang belum memperbarui library tetap menampilkan teks biasa seperti sebelumnya.
- Staf juga bisa membuat **postingan resmi berbentuk kartu** di **Komunitas → Postingan resmi → Buat postingan**: pilih tampilan **Kartu**, susun paragraf, daftar, kotak sorotan, dan deretan angka, lalu lihat pratinjaunya. Teks biasa untuk aplikasi lama dibuat otomatis dari isi kartu dan ikut diperiksa daftar kata terlarang.
- Nama-nama berubah:
  - layanan `finreport` → `research`;
  - alamat API `/integration/v1/financial-reports` → `/integration/v1/research`;
  - izin API key **Kirim laporan keuangan** → **Kirim riset** (key yang sudah ada otomatis ikut);
  - tab Hub **Komunitas → Laporan keuangan** → **Komunitas → Riset**;
  - skrip pengirim `scripts/finreport/kirim-laporan.ps1` → `scripts/research/kirim-riset.ps1`, dengan variabel lingkungan `RESEARCH_KEY`.
  Data, pengaturan akun resmi, dan pengaturan posting otomatis tetap terbawa.
- **Cara pasang:**
  1. `git pull --ff-only`, lalu perbarui Hub dan jalankan `make up`. Perintah ini membangun image `olt-social/research:0.2.0`, menjalankan migrasi, dan menghapus container lama `finreport`.
  2. Buat ulang Kong sekali: `docker compose -f docker/compose.yml -f docker/compose.dev.yml up -d --force-recreate kong` (profil produksi: `compose.prod.yml`).
  3. Di **Kesehatan sistem**, layanan **Riset** harus hijau.
- **Untuk pengirim API:** ganti alamat ke `/integration/v1/research`. API key yang sama tetap dipakai.

### Bagikan postingan ke beberapa chat (migrasi `0198`)

- Aplikasi bisa membagikan satu postingan ke beberapa orang, grup, atau room saham sekaligus, termasuk orang yang belum pernah dichat. Batas ditegakkan server: maksimal 10 tujuan sekali kirim dan 60 tujuan per jam per pengguna. Aturan DM, blokir, akun resmi, grup hanya-admin, dan room saham tertutup tetap berlaku per tujuan.
- **Cara pasang:** `git pull --ff-only && make up`. Tidak ada perubahan Kong, layanan Go, atau Hub. Aplikasi lama tetap memakai cara satu chat; fitur baru mengikuti pembaruan library.

### Riset laporan keuangan emiten (migrasi `0197`, layanan `finreport`, Hub)

- File XBRL laporan keuangan dari IDX (`instance.zip`) kini bisa dikirim lewat API `POST /integration/v1/financial-reports` atau diunggah di Hub **Komunitas → Laporan keuangan**. Server mengurainya, menghitung angka dan rasio (template bank, perusahaan umum, dan dasar), menyusun ringkasan berbahasa Indonesia tanpa AI, lalu membuat **postingan resmi berstatus menunggu persetujuan** dengan cashtag emiten. Staf lain menyetujuinya di **Postingan resmi** seperti biasa.
- Layanan baru **`finreport`** berjalan di container sendiri dengan batas ketat (CPU 0,25, memori 128 MB, bobot CPU rendah, satu file sekali jalan, 2 unggahan bersamaan, 8 MiB per file), jadi lonjakan kiriman laporan tidak memperlambat layanan lain. Layanan `integration` tidak berubah; Kong dan Traefik hanya memindahkan rute `/integration/v1/financial-reports`.
- Izin API key baru **Kirim laporan keuangan** (`financial_report`). Bucket storage baru `financial-reports` (privat, zip saja). Pembersihan file yatim dan file terinfeksi berjalan tiap jam (`finreport-maintenance`).
- Kesehatan sistem sekarang mengharapkan heartbeat dari layanan **Riset laporan keuangan**. Bila container belum jalan, akan muncul alert layanan hilang.
- Situs IDX memblokir unduhan otomatis, jadi server **tidak** mengambil laporan sendiri. File dikirim oleh sistem yang punya datanya, atau diunduh staf lewat browser lalu dikirim dengan skrip `scripts/finreport/kirim-laporan.ps1` atau diunggah di Hub.
- **Cara pasang:** `git pull --ff-only && make up` (atau `.\make.ps1 up`) di server, lalu perbarui Hub seperti biasa. `make up` membangun image `olt-social/finreport:0.1.0`; Traefik membaca rute barunya sendiri. Karena konfigurasi Kong berubah, buat ulang Kong sekali sesudahnya: `docker compose -f docker/compose.yml -f docker/compose.dev.yml up -d --force-recreate kong` (profil produksi: `compose.prod.yml`). Aplikasi nasabah tidak perlu diperbarui.
- **Setelah pasang:** Super Admin memilih akun resmi di **Komunitas → Laporan keuangan → Pengaturan posting**, lalu membuat API key berizin **Kirim laporan keuangan** bila ada sistem pengirim. Periksa **Kesehatan sistem**: layanan **Riset laporan keuangan** harus hijau. Panduan pengirim: [docs/integration/laporan-keuangan.md](../integration/laporan-keuangan.md).

## 25 November 2026

### Reaksi emoji pada postingan (migrasi `0196`)

- Postingan Stream kini bisa diberi reaksi emoji seperti pesan chat (👍 ❤️ 😂 😮 😢 🔥), satu reaksi per orang. Like yang sudah ada otomatis menjadi 👍, dan jumlah suka sekarang menghitung semua reaksi.
- Penulis tetap mendapat satu notifikasi per postingan. Mengganti emoji tidak mengirim notifikasi atau push lagi.
- Komentar tetap hanya bisa di-like.
- **Cara pasang:** `git pull --ff-only && make up`. Migrasi mengisi ringkasan reaksi untuk postingan yang sudah punya like. Tidak ada perubahan Kong, layanan Go, atau Hub. Aplikasi lama tetap jalan dan tetap mengirim like; pilihan emoji mengikuti pembaruan library.

## 24 November 2026

### Penjaga retensi data (migrasi `0195`, Hub)

- Post, komentar, chat DM/grup, chat room saham, dan chat CS yang melewati batas umur kini **dihapus permanen otomatis setiap hari pukul 02.41 WIB**, beserta file lampirannya (lewat janitor). Bawaan: konten komunitas dan chat 5 tahun, chat CS 10 tahun sejak tiket terakhir ditutup. Konten yang ditahan, dilaporkan, dibanding, legal hold, dan post resmi perusahaan tidak dihapus.
- Semua batas retensi, termasuk yang sudah ada (notifikasi, arsip, bukti, log), kini diatur di Hub **Kepatuhan → Retensi data**. Setiap perubahan wajib disetujui staf lain dengan 2FA, dan perubahan yang mempercepat penghapusan baru berlaku 7 hari kemudian. Ubahan langsung lewat SQL ditolak.
- **Audit log admin** kini disimpan 5 tahun (sebelumnya 365 hari) bila nilainya belum pernah diubah.
- Menu **Tenggat & retensi** berganti nama menjadi **Tenggat pengaduan**. Retensi chat CS pindah ke **Retensi data**.
- **Sebelum memasang:** Kepatuhan perlu meninjau batas bawaan ([retensi-data.md](retensi-data.md)). Run pertama setelah pemasangan bisa menghapus banyak data lama sekaligus, paling banyak 20.000 baris per jenis per malam; sisanya dilanjutkan malam berikutnya. Bila ingin menunda, hentikan penjaga dari Hub sebelum pukul 02.41 WIB (perlu persetujuan staf kedua; penghentian langsung berlaku).
- **Cara pasang:** `git pull --ff-only && make up` di server, lalu perbarui Hub seperti biasa. Tidak ada perubahan Kong atau layanan Go. Periksa tab **Riwayat run** keesokan harinya.

### Notifikasi chat hanya di daftar chat (migrasi `0194`)

- Pesan chat (DM, grup, balasan CS) dan mention di chat yang diikuti tidak lagi muncul di panel notifikasi dan tidak menambah angka lonceng. Chat cukup terlihat di daftar chat, seperti WhatsApp.
- Push chat tetap dikirim seperti biasa, dan pengaturan push per jenis tidak berubah.
- Mention di room saham yang tidak diikuti tetap muncul di panel notifikasi.
- **Cara pasang:** `git pull --ff-only && make up`. Tidak ada perubahan Kong, layanan Go, Hub, atau aplikasi.

### Sematkan chat (migrasi `0193`)

- Pengguna bisa menyematkan sampai 3 chat di daftar chat, seperti WhatsApp. Chat CS tetap paling atas, lalu chat tersemat, lalu chat lain. Pesan baru tidak mengubah urutan chat tersemat.
- Batasnya bisa diubah lewat pengaturan `rooms.pin_limit` (SQL operasional, tanpa menu Hub).
- Menghapus chat untuk diri sendiri, keluar grup, atau grup dihapus ikut melepas sematannya.
- **Cara pasang:** `git pull --ff-only && make up`. Tidak ada perubahan Kong, layanan Go, atau Hub. Aplikasi lama tetap jalan; tombol sematkan mengikuti pembaruan library.

### Notifikasi dikelompokkan ala Instagram (migrasi `0191` dan `0192`)

- **Like** ke post atau komentar yang sama selalu masuk ke satu notifikasi. Like baru membuat notifikasi itu belum dibaca lagi dan naik ke atas. Unlike menghapus orangnya dari daftar; bila semua unlike, notifikasinya hilang.
- **Follow** digabung selama belum dibaca, tanpa batas waktu. **Komentar** di post digabung per post, **balasan** ke komentar digabung per komentar. Mention tetap satu per kejadian. **Postingan akun yang diikuti** digabung per penulis per hari.
- Daftar notifikasi menampilkan gambar pertama post sebagai thumbnail (perlu versi library yang mendukungnya), termasuk pengumuman kampanye Komunitas yang menautkan postingan (`0192`).
- **Data lama dirapikan saat migrasi:** notifikasi like ganda untuk konten yang sama dilebur menjadi satu (yang terbaru dipertahankan, pelakunya digabung). Push tidak dikirim saat migrasi.
- **Cara pasang:** `git pull --ff-only && make up`. Tidak ada perubahan Kong atau layanan Go. Aplikasi lama tetap jalan; tampilan pengelompokan dan thumbnail mengikuti pembaruan library.

## 23 November 2026

### API kesehatan sistem untuk aplikasi lain (migrasi `0189` dan `0190`, layanan `integration` 0.3.0, Hub)

- **Baru:** aplikasi internal bisa membaca isi **Kesehatan sistem** dan **Peta layanan** Hub lewat `GET /integration/v1/system/health` dan `GET /integration/v1/system/nodes`. Isinya sama dengan Hub karena memakai fungsi database yang sama: status, pemeriksaan, alert, layanan, probe, disk, database, antrean, cron, backup, serta container dengan usage CPU dan memorinya.
- **Yang tidak dikirim keluar:** alamat internal probe, lokasi backup, dan detail kanal alert (email, host SMTP, chat ID Telegram).
- **API key:** di Hub, menu **Pengaturan → API Notifikasi** kini bernama **API Integrasi** dan punya izin baru **Baca kesehatan sistem**. Setelah key dibuat, Hub langsung menampilkan alamat endpoint dan contoh request. Key hanya bisa membaca, bisa dibatasi IP, dan dicabut kapan saja.
- **Kontrak:** tag **Kesehatan sistem** di `docs/api/openapi.yaml` dan bagian 4a [docs/integration/README.md](../integration/README.md).
- **Halaman API Integrasi dirapikan (migrasi `0190`):** tabel API key tetap satu, sedangkan statistik dan panduan dipisah menjadi bagian **Notifikasi & bot** dan **Kesehatan sistem**. Statistik notifikasi hanya menghitung key notifikasi dan bot. Key yang sudah dicabut kini bisa **Dihapus** dari daftar; datanya disembunyikan, bukan dibuang, dan penghapusan tercatat di Jejak Audit.
- **Panduan khusus:** [docs/integration/kesehatan-sistem.md](../integration/kesehatan-sistem.md) (ada versi PDF) dan kontrak [docs/api/kesehatan-sistem.openapi.yaml](../api/kesehatan-sistem.openapi.yaml).
- **Lebih sederhana untuk semua API integrasi:** `/integration/v1` (notifikasi, bot, kesehatan sistem) kini cukup memakai header `Authorization: Bearer oik_…`. Header `apikey` (anon key) tidak wajib lagi. Sistem yang masih mengirimnya, seperti notifEngine OLT, tetap berjalan tanpa perubahan.
- **Cara pasang:** `git pull --ff-only && git -C ~/rendezvous_hub pull --ff-only && make up`. `make up` membangun ulang image `integration` 0.3.0. Karena konfigurasi Kong berubah, buat ulang Kong sekali sesudahnya: `docker compose -f docker/compose.yml -f docker/compose.dev.yml up -d --force-recreate kong` (profil produksi: `compose.prod.yml`). Aplikasi nasabah tidak perlu diperbarui.

## 22 November 2026

### Lampiran PDF, gambar, dan video di artikel Pusat Bantuan (migrasi `0188`, Hub, library 1.49.0)

- **Baru:** di **Pusat Bantuan → Artikel bantuan**, editor artikel punya bagian **Lampiran**. Staf bisa memasang sampai **10 file** per artikel:
  - PDF, maksimal 10 MB;
  - gambar JPEG, PNG, atau WebP, maksimal 5 MB (gambar yang lebih besar diperkecil otomatis);
  - video MP4, WebM, atau MOV, maksimal 25 MB.
- Nama lampiran bisa diubah, urutannya bisa dinaikkan atau diturunkan, dan lampiran bisa dihapus. Lampiran tampil di **Pratinjau di aplikasi** dan di dialog **Sisipkan artikel FAQ** milik agen CS. Lampiran sama untuk kedua bahasa dan ikut tersimpan di riwayat versi, sehingga **Pulihkan** versi lama membawa lampirannya kembali.
- **Di aplikasi nasabah** (library 1.49.0): lampiran tampil di bawah jawaban. Gambar dibuka di layar penuh, video diputar di aplikasi, PDF dibuka dengan aplikasi bawaan perangkat. Aplikasi yang belum diperbarui tetap menampilkan artikel seperti biasa, hanya tanpa lampiran.
- **Keamanan:** file disimpan di bucket publik baru `faq-files` dengan nama acak. Hanya staf Super Admin dan Pusat Bantuan yang bisa mengunggah. Server memeriksa jenis, ukuran, dan keberadaan setiap file saat artikel disimpan, sehingga tautan ke situs lain tidak bisa dipasang sebagai lampiran.
- **Cara pasang:** `git pull --ff-only && git -C ~/rendezvous_hub pull --ff-only && make up`. Agar nasabah bisa melihat lampiran, aplikasi OLT perlu memakai library `v1.49.0`.

## 20 November 2026

### Satu pengaturan untuk semua batasan akun baru (migrasi `0187`, Hub)

- **Sebelumnya:** walaupun **Masa akun baru** diisi 0 hari, akun yang baru daftar atau bergabung lagi tetap dibatasi 24 jam pertama (tingkat kepercayaan 0). Angka 24 jam itu tidak ada di Hub, sehingga misalnya Share P/L dari akun yang baru daftar ditolak sehari.
- **Sekarang:** kartu **Masa akun baru** (Kepatuhan → Kebijakan konten → tab Kategori) mengatur semuanya:
  - gambar di postingan, komentar, DM, grup, dan room saham, termasuk Share P/L;
  - tautan selain domain tepercaya;
  - DM ke orang yang tidak saling mengikuti lewat Permintaan pesan;
  - batas kecepatan kirim separuh dari akun biasa.
- **0 hari** berarti akun baru langsung bebas sejak daftar. Masa dihitung sejak daftar, atau sejak bergabung lagi setelah dihapus. Kartu di Hub kini menyebut semua yang dikendalikan, yang tetap boleh, dan siapa yang tidak terkena.
- **Dampak setelah pasang:**
  - Server dengan masa 0 hari: akun yang sedang tertahan di masa 24 jam langsung bebas.
  - Server dengan masa lebih dari 0 (bawaan 3 hari): batas kecepatan separuh kini berlaku selama masa itu, bukan hanya 24 jam pertama.
- **Cara pasang:** `git pull --ff-only && git -C ~/rendezvous_hub pull --ff-only && make up`. Aplikasi nasabah tidak perlu diperbarui.

### 2FA wajib untuk Super Admin dan kunci akun staf (migrasi `0186`, Hub, nasabah-gateway)

- **Baru:**
  - **2FA (TOTP)** wajib untuk Super Admin. Peran lain bisa ikut diwajibkan dari Hub, di **Pengaturan → Keamanan login**.
  - Staf yang belum mendaftar diminta memindai kode QR saat login berikutnya. Staf yang sudah mendaftar diminta 6 digit kode dari aplikasi authenticator setiap kali masuk.
  - **Kunci akun:** setelah 5 kali password salah (bawaan), akun staf dikunci 15 menit (bawaan), dan password yang benar pun ditolak. Kedua angka bisa diubah di Hub. Setiap penguncian tercatat di Jejak Audit.
  - **Akun CS** menampilkan status 2FA dan akun terkunci, serta tombol **Buka kunci** dan **Reset 2FA** untuk staf lain.
  - 2FA ditegakkan di server, bukan hanya di tampilan Hub: RPC staf dan menu Akun Nasabah menolak sesi Super Admin yang belum memasukkan kode.
- **Dampak setelah pasang:** semua Super Admin, termasuk yang sedang masuk, langsung diminta mendaftarkan 2FA. Siapkan aplikasi authenticator di HP masing-masing sebelum update. Jam server harus tersinkron (NTP), karena kode berganti setiap 30 detik.
- **Darurat** (Super Admin terakhir kehilangan HP): `make cs-mfa-reset EMAIL=nama@perusahaan.co.id` (Windows: `.\make.ps1 cs-mfa-reset -Email ...`, tambahkan `PROFILE=single` / `-Profile single` di produksi). Perintah ini menghapus 2FA dan membuka kunci akun itu, lalu tercatat di audit.
- **Server dev:** jalankan `make cs-staff` lagi setelah update. Akun dev Super Admin (Sinta, Adi) mendapat authenticator dev yang rahasianya ditulis sebagai `totp_secret` di `scripts/cs-demo/runtime/staff.json`, dan E2E Hub memakainya otomatis.
- **Cara pasang:** `git pull --ff-only && git -C ~/rendezvous_hub pull --ff-only && make up`. `make up` sekaligus membangun ulang `nasabah-gateway` dan menyalakan hook kunci akun di layanan login. Aplikasi nasabah tidak perlu diperbarui.

## 19 November 2026

### Popup dan notifikasi info saling terhubung (migrasi `0185`)

- **Perbaikan:** nasabah yang sudah melihat popup Banner & Popup masih melihat notifikasi info untuk banner yang sama sebagai belum dibaca, dan angka di lonceng tidak berkurang.
- **Sekarang:**
  - Popup yang tampil, atau klik tombol pada banner apa pun, menandai notifikasi info banner itu sebagai terbaca, dan angka lonceng langsung berkurang. Strip yang sekadar tayang tidak menandai terbaca.
  - Sebaliknya, nasabah yang sudah membuka notifikasi info dianggap sudah melihat popupnya, jadi popup "Sekali per pengguna" tidak muncul lagi untuknya. **Tandai semua terbaca** tidak dihitung, supaya popup yang belum pernah dilihat tetap muncul.
- **Cara pasang:** `git pull --ff-only && make up`. Tidak perlu memperbarui aplikasi.

### Teks banner dan notifikasi lebih panjang (migrasi `0184`, Hub, library 1.43.0)

- **Batas baru:**

  | Isian | Sebelumnya | Sekarang |
  |---|---|---|
  | Judul banner dan notifikasi info | 80 | 120 |
  | Isi strip | 300 | 300 (tetap) |
  | Isi popup dan notifikasi info | 300 | 5.000 |
  | Judul notifikasi Komunitas | 80 | 120 |
  | Isi notifikasi Komunitas | 240 | 500 |

- Hub memberi tanda bila judul lebih dari 65 karakter, karena bagian setelahnya bisa terpotong di notifikasi ponsel.
- **Notifikasi info dengan isi panjang:** daftar notifikasi dan push hanya membawa cuplikan ±280 karakter. Saat diketuk, aplikasi (library 1.43.0) membuka halaman info dan memuat isi lengkapnya dari server. Aplikasi dengan library lama menampilkan cuplikan yang diakhiri "…". Cara ini menjaga push tetap di bawah batas 1.000 karakter dan database tidak membesar karena isi panjang disalin ke setiap nasabah.
- **Cara pasang:** perbarui server dan Hub lalu `make up`:
  `git pull --ff-only && git -C ~/rendezvous_hub pull --ff-only && make up`
  App OLT pindah ke library `ref: v1.43.0`.

### Frekuensi banner berlaku per akun dan rasio gambar popup (migrasi `0183`, Hub, library 1.41.0)

- **Perbaikan:** banner **Sekali per pengguna** (strip maupun popup) muncul lagi setiap nasabah logout lalu login. Penyebabnya, aplikasi hanya mencatat riwayat tayang di perangkat, dan catatan itu memang dihapus saat logout. Banner yang sudah ditutup nasabah juga muncul lagi dengan cara yang sama.
- **Sekarang:**
  - Server mengirim ke aplikasi kapan banner terakhir tampil dan ditutup untuk nasabah yang login, diambil dari statistik tayang yang sudah dicatat.
  - Frekuensi **Sekali per pengguna** dan **Sekali sehari**, serta strip yang ditutup, berlaku per akun: tetap berlaku setelah login ulang, instal ulang, atau di perangkat lain.
  - Setelah login, aplikasi menunggu data banner milik akun itu sebelum menampilkan strip atau popup.
- **Rasio gambar popup:** pilihan **4:5** atau **1:1** saat memotong gambar kini disimpan dan dikirim ke aplikasi, sehingga bentuk popup mengikuti pilihan itu. Sebelumnya rasio hanya dipakai untuk memotong, dan aplikasi menampilkan kotak gambar dengan bentuk yang sama. Popup lama yang belum punya rasio tersimpan tetap memakai bentuk dari gambarnya; buka dan simpan ulang dengan memilih gambar lagi bila ingin rasionya pasti.
- **Retensi statistik:** event tetap dihapus setelah 180 hari, kecuali tayang dan tutup terakhir tiap nasabah pada banner yang masih aktif, supaya banner **Sekali per pengguna** yang tayang lebih dari 180 hari tidak muncul lagi.
- **Riwayat yang sudah ada ikut terpakai:** nasabah yang sudah melihat banner sebelum pembaruan tidak akan melihatnya lagi, selama tayangannya sudah tercatat di statistik. Tayangan strip baru tercatat sejak library 1.39.0.
- **Cara pasang:**
  1. Perbarui server dan Hub, lalu jalankan `make up`:
     `git pull --ff-only && git -C ~/rendezvous_hub pull --ff-only && make up`
  2. App OLT pindah ke library `ref: v1.41.0`.
  Aplikasi dengan library lama tetap berjalan seperti sebelumnya.

## 18 November 2026

### Notifikasi info dari Banner & Popup (migrasi `0182`, Hub, library 1.40.0)

- **Notifikasi dari banner tidak lagi lewat Komunitas.** Sakelar **Kirim juga sebagai notifikasi** kini mengirim notifikasi info langsung ke daftar notifikasi dan push semua nasabah sasaran banner, tanpa akun resmi dan tanpa persetujuan di Komunitas → Notifikasi. Ajuan lama dari banner yang masih menunggu di Komunitas dibatalkan otomatis oleh migrasi.
- **Konfirmasi dan status:**
  - Sebelum simpan, Hub menampilkan perkiraan jumlah penerima.
  - Baris banner menampilkan status notifikasinya (terjadwal, sedang dikirim, terkirim ke N nasabah, dibuka, diketuk), dengan tombol **Batalkan notifikasi** selama belum selesai.
- **Halaman info di aplikasi:** mengetuk notifikasinya, dari daftar maupun dari push, membuka halaman info berisi judul, waktu, gambar, isi, dan tombol tautan banner (termasuk deep link aplikasi). Tampilannya bisa diganti lewat builder `system.notice` di library.
- **Empat mata opsional:**
  - Ada sakelar baru di **Pengaturan → Persetujuan → Aturan empat mata**, bawaannya mati.
  - Bila dinyalakan, Super Admin atau staf Fitur & Banner lain menyetujui atau menolak dari baris banner.
  - Menu Pengaturan "Aturan persetujuan" kini bernama **Aturan empat mata** di grup **Persetujuan**, dan kartu empat mata Komunitas bernama **Empat mata Komunitas**.
- **Peran:**
  - Tidak ada peran baru. Yang bisa mengirim, menyetujui, dan membatalkan sama dengan yang bisa mengelola banner: Super Admin dan Fitur & Banner.
  - Yang mengubah aturan empat matanya hanya Super Admin. Semua tindakan tercatat di Jejak Audit (`banner.notice_*`).
- **Penerima:** semua nasabah yang pernah membuka fitur komunitas di aplikasi (punya profil), sesuai sasaran banner (semua pengguna atau pengguna baru). Akun resmi dan akun staf tidak menerima.
- **Cara pasang:**
  1. Perbarui server dan Hub, lalu jalankan `make up`:
     `git pull --ff-only && git -C ~/rendezvous_hub pull --ff-only && make up`
  2. App OLT pindah ke library `ref: v1.40.0`.
  App lama tetap menampilkan notifikasinya di daftar notifikasi, tetapi mengetuknya tidak membuka halaman info.

### Frekuensi dan statistik banner strip (migrasi `0181`, Hub, library 1.39.0)

- **Strip punya frekuensi seperti popup:** Sekali per pengguna, Sekali sehari, atau Setiap buka aplikasi. Strip yang sudah muncul tetap tampil sampai aplikasi ditutup, setelah itu mengikuti frekuensinya. Migrasi menyetel strip lama ke **Setiap buka aplikasi** supaya perilakunya tidak berubah diam-diam; ubah lewat Hub bila perlu.
- **Statistik tayang strip kini bertambah:** sebelumnya library hanya mencatat popup, jadi strip selalu 0 tayang. Library 1.39.0 mencatat tayang (sekali per banner per buka aplikasi), klik tombol, dan tutup.
- **Bilah menu atas Hub:** kotak cari mengecil bila menu banyak, lalu menjadi ikon saja. Tanda Ctrl K tidak lagi terpotong. Ctrl K tetap bisa dipakai kapan saja.
- **Cara pasang:**
  1. Perbarui server dan Hub, lalu jalankan `make up`:
     `git pull --ff-only && git -C ~/rendezvous_hub pull --ff-only && make up`
  2. App OLT pindah ke library `v1.39.0` (`ref: v1.39.0`).
  App lama tetap menampilkan strip setiap kali dan tidak mengirim statistik strip.

### Form akun staf dirapikan (Hub)

- Setiap kartu **Peran** kini menjelaskan menu yang dibukanya.
- **Super Admin** sudah termasuk **Fitur & Banner** dan **Pusat Bantuan**. Saat Super Admin dicentang, kedua peran itu tampil terkunci dan tidak disimpan terpisah. Akses tidak berubah, karena server memang sudah menerima Super Admin untuk menu tersebut.
- Kartu **Komunitas** dihapus. Akun yang hanya diberi Izin Komunitas otomatis menjadi staf Komunitas.
- **Tim**, **Batas tiket aktif**, dan **Akses Akun Nasabah** dikelompokkan di **Pengaturan CS** dan hanya muncul untuk peran CS.
- Grup **Akses Akun Nasabah**, **Izin Komunitas**, dan **Izin Berbagi Trade** punya tombol **Pilih semua** dan **Kosongkan**.
- Peran lama yang tersimpan berlebih, misalnya Super Admin yang juga punya Fitur & Banner, dirapikan saat akun itu disimpan lagi.
- Cukup perbarui Hub (`git -C ~/rendezvous_hub pull --ff-only && make up`). Tidak ada perubahan server.

### Banner sekaligus notifikasi, Tab Stream tetap empat tab (migrasi `0180`, Hub)

- **Banner baru bisa sekaligus menjadi notifikasi.** Form Tambah banner punya sakelar **Kirim juga sebagai notifikasi**, bawaan menyala. Saat disimpan, server membuat ajuan kampanye notifikasi dengan judul, isi, tautan `https://`, dan sasaran yang sama. Pengirimnya akun resmi aktif yang paling lama dibuat. Notifikasi baru masuk ke kotak notifikasi dan push nasabah setelah disetujui staf lain di **Komunitas → Notifikasi**. Deep link aplikasi tidak ikut.
  - Perlu minimal satu akun resmi aktif. Bila belum ada, simpan banner ditolak dengan pesan yang menjelaskannya. Buat akun resmi di **Komunitas → Akun resmi**, atau matikan sakelarnya.
  - Mengubah banner lama tidak membuat notifikasi.
- **Tab Stream dikunci ke empat tab bawaan**: Terbaru, Teratas, Grafik & Media, dan Polling, dengan urutan tetap. Di **Komunitas → Tab Stream** tab hanya bisa dinyalakan atau dimatikan.
  - Migrasi menghapus tab tambahan yang pernah dibuat dan mengembalikan nama, isi, ikon, dan urutan keempat tab ke bawaan. Status nyala/mati yang sudah diatur tetap.
  - Instalasi baru langsung berisi empat tab itu.
- **Cara pasang:** perbarui server dan Hub bersamaan, lalu jalankan `make up`, yang memasang migrasi dulu lalu membangun ulang Hub:
  `git pull --ff-only && git -C ~/rendezvous_hub pull --ff-only && make up`
  Hub lama tidak bisa mengubah Tab Stream setelah migrasi ini, dan Hub baru butuh migrasi ini. Aplikasi dan library tidak perlu diperbarui.

### Nama menu Hub disesuaikan dengan isinya (Hub)

- **Konten Layanan** menjadi **Pusat Bantuan** (tab **Topik chat CS** dan **Artikel bantuan**, dulu tab "Pusat Bantuan").
- **Fitur & Kampanye** dipecah supaya sejenis dengan isinya:
  - Tab **Fitur & versi** dan **Tab Stream** pindah ke menu **Komunitas** (tab terakhir sebelum Analitik).
  - Sisanya menjadi menu **Banner & Popup** (kampanye banner strip dan popup promo).
  - Tab **Stream** di Komunitas berganti nama menjadi **Postingan resmi**, supaya tidak tertukar dengan Tab Stream.
- Nama peran staf **Fitur & Kampanye** menjadi **Fitur & Banner**. Hak aksesnya tetap: Super Admin dan peran ini saja yang bisa mengubah fitur, versi minimum, tab Stream, dan banner (server juga menolak peran lain). Peran ini kini bisa membuka menu Komunitas, tetapi hanya melihat dua tab tersebut, tanpa angka moderasi. Staf Komunitas tanpa peran ini tidak melihat kedua tab itu.
- Tautan dan bookmark lama dialihkan otomatis ke letak barunya.
- Cukup perbarui Hub (`git -C ~/rendezvous_hub pull --ff-only && make up`). Tidak ada perubahan server.

### Menu Hub dirapikan (Hub)

- **Kata terlarang** pindah menjadi tab pertama di **Kebijakan konten**. Alamat lama dialihkan otomatis.
- Menu **Kebijakan** berganti nama menjadi **Tenggat & retensi** (tenggat pengaduan, perpanjangan, retensi chat), supaya tidak tertukar dengan Kebijakan konten.
- Untuk akun Kepatuhan yang juga punya menu lain (misalnya Super Admin), semua menu Kepatuhan digabung dalam satu menu bertingkat **Kepatuhan ▾**, sehingga bilah menu atas tidak terpotong. Akun yang hanya Kepatuhan tetap melihat menunya berjajar.
- Cukup perbarui Hub (`git -C ~/rendezvous_hub pull --ff-only && make up`). Tidak ada perubahan server.

### Pratinjau daftar chat setelah pesan dihapus (migrasi `0179`)

- Sebelumnya, setelah pesan terakhir dihapus, di dalam chat tertulis "[pesan dihapus]" tetapi daftar chat masih menampilkan isi pesan lama.
- Sekarang pratinjau di daftar chat berganti menjadi "[pesan dihapus]", dan daftar chat yang sedang terbuka langsung diperbarui. Ini berlaku juga untuk pesan yang dihapus moderator atau ikut terhapus bersama akun.
- Room yang pratinjaunya sudah telanjur memuat pesan terhapus ikut diperbaiki saat migrasi. Aplikasi tidak perlu diperbarui.

### Kata terlarang yang sudah disetujui tetap lolos (migrasi `0178`)

- Pola pencocokan kata terlarang, frasa promosi, pengecualian, dan domain (`private.policy_patterns`, `private.policy_forms`) bisa tertinggal dari isi daftar. Penyebabnya percobaan yang gagal sebelum `0176`, atau data hasil restore/seed. Akibatnya kata yang sudah disetujui tetap lolos di Uji teks dan di app.
- `0178` membangun ulang semua pola saat `make up`. Tes `155` memastikan pola selalu sesuai dengan daftar.
- Untuk memperbaiki tanpa menunggu update: `docker exec olt-social-db-1 psql -U postgres -c "select private.rebuild_policy_patterns(p) from unnest(array['words', 'promo', 'allow', 'domains']) p"`

### Akun yang baru dihapus tidak bisa muncul lagi lewat Coba lagi (migrasi `0177`)

- Sebelumnya, dalam 60 detik setelah hapus akun, menekan Coba lagi di app bisa membuka komunitas lagi dengan akun yang sudah terhapus. Penyebabnya: auth-bridge menyimpan hasil login sebentar di cache (`VERIFY_CACHE_TTL`, 60 detik), jadi masa tunggu baru terasa setelah login ulang.
- Sekarang server menolak setiap request dari akun komunitas yang sudah dihapus (`403 account_rejoin_cooldown`), dari mana pun sesinya didapat. App menampilkan "Akun komunitas Anda baru saja dihapus" dan tombol Hubungi CS sampai masa tunggu habis.
- Migrasi berjalan otomatis lewat `make up`. Aplikasi tidak perlu diperbarui.

### Perbaikan kebijakan konten di Hub (migrasi `0176`, Hub, library 1.38.1)

- **Error "UPDATE requires a WHERE clause" diperbaiki.** Sebelumnya setiap perubahan Kata terlarang, frasa promosi, pengecualian, atau domain dari Hub gagal dengan error ini, jadi daftarnya tidak pernah bertambah. Setelah update, **tambahkan ulang** kata atau domain yang tadi gagal disimpan.
- **Kata terlarang tidak terisi otomatis.** Uji teks dan penyaringan hanya mencocokkan kata yang ada di daftar. Kata kasar, porno, atau judi yang belum dimasukkan ke menu Kata terlarang tetap lolos.
- **Draf belum berlaku.** Semua perubahan kebijakan masuk ke draf. Draf baru berlaku setelah diajukan di tab Versi & persetujuan dan disetujui staf Kepatuhan lain (empat mata). Selama itu, nilai lama tetap berlaku, misalnya jeda 72 jam walaupun draf berisi 0.
- **Tampilan lebih jelas:**
  - kartu Masa akun baru dan Jeda bergabung lagi kini menjelaskan dampaknya bagi nasabah;
  - kartu itu menampilkan nilai yang berlaku sekarang di samping nilai di draf;
  - ada terjemahan jam ke hari (72 jam = 3 hari) dan tombol pilihan cepat;
  - Uji teks menampilkan kesimpulan dalam bahasa biasa, menyebut jumlah kata dan frasa di daftar, dan memberi peringatan bila ada draf yang belum berlaku.
- **App yang sedang terbuka** (library 1.38.2) memeriksa ulang jeda paling lama 30 detik setelah penolakan terakhir, atau saat nasabah menekan Coba lagi setelah itu. Dengan 1.38.1, Coba lagi dalam 5 menit masih memakai penolakan lama. Layar "akun baru dihapus" punya tombol Coba lagi di samping Hubungi CS.
- `make up` memasang migrasi dan membangun ulang Hub. Tidak ada pengaturan baru.

### Jeda bergabung lagi setelah hapus akun (migrasi `0175`, auth-bridge, library 1.38.0, Hub)

- Setelah menghapus akun komunitas, login yang sama baru bisa membuka komunitas lagi setelah **72 jam**. Saat bergabung lagi, akun dimulai sebagai akun baru.
- Lama jeda diatur di Hub: menu **Kebijakan konten** (`/compliance/content`) → tab **Kategori** → kartu **Jeda bergabung lagi setelah hapus akun**, di bawah kartu "Masa akun baru" (0–720 jam, 0 = tanpa jeda). Perubahannya lewat draf dan persetujuan staf Kepatuhan lain, sama seperti kebijakan konten lain.
- Selama jeda, app menampilkan sisa waktunya dan tombol **Hubungi CS** yang membuka pengaduan tamu. Chat CS di dalam app ikut tertutup, sama seperti akun yang di-ban. Akun yang di-ban kini juga mendapat pesan yang jelas, bukan error umum.
- `make up` memasang migrasi dan membangun ulang auth-bridge sekaligus. Tidak ada pengaturan di `docker/.env` atau container baru. Pasang server lebih dulu, baru aplikasi dengan library 1.38.0. Aplikasi lama tetap ditolak selama jeda, hanya saja dengan pesan error umum.
- Jeda berlaku juga untuk akun yang dihapus sebelum rilis ini, dihitung dari waktu hapusnya.

### Blokir tetap berlaku setelah hapus akun (migrasi `0174`)

- Sebelumnya, pengguna yang diblokir bisa menghapus akun komunitas lalu login lagi, dan blokir dari orang lain terhadap dirinya ikut hilang. Sekarang blokir dan mute dari orang lain tetap disimpan dan berlaku lagi saat ia login kembali.
- Blokir yang hilang karena hapus akun sebelum rilis ini tidak bisa dipulihkan. Pengguna yang terdampak perlu memblokir ulang.
- Migrasi berjalan otomatis lewat `make up`. Aplikasi tidak perlu diperbarui.

### Mention di grup (migrasi `0173`, library 1.36.0)

- Di chat grup, pengguna bisa menyebut anggota grup dengan `@`. Saran nama hanya berisi anggota grup itu, dan `$KODE` di grup tetap mati.
- Anggota yang disebut mendapat notifikasi "X menyebut Anda di <grup>" sebagai pengganti notifikasi pesan biasa, walaupun ia membisukan grup itu. Pengaturan "Siapa yang bisa menyebut saya" tetap dihormati.
- Migrasi berjalan otomatis lewat `make up`. Tidak ada pengaturan atau container baru. `0172` dan `0173` boleh terpasang dalam satu kali update.
- Aplikasi dengan library 1.35.0 tetap jalan, hanya tanpa saran `@` di grup.

### Pengaturan mention (migrasi `0172`, library 1.35.0)

- Pengguna bisa memilih siapa yang boleh menyebut dirinya: semua orang (bawaan), hanya yang ia ikuti, atau tidak ada. Mention dari orang yang tidak diizinkan tidak memberi notifikasi, dan namanya tidak muncul di saran `@`. Teks `@nama` di postingan tetap tampil apa adanya.
- Migrasi berjalan otomatis lewat `make up`. Tidak ada pengaturan, container, atau API key baru.
- Pasang server lebih dulu, baru aplikasi dengan library 1.35.0. Aplikasi lama tetap jalan tanpa pilihan ini, dan aturan notifikasi sudah berlaku untuk semua aplikasi karena ditegakkan di server.
- Di library 1.35.0, mention `@` dan `$KODE` hanya aktif di room saham. Di chat langsung, grup, dan chat CS keduanya menjadi teks biasa.

### Notifikasi ke satu login untuk alert harga (migrasi `0171`)

- API notifikasi OLT menerima target baru `{"olt_user_id": "..."}`: satu login, dikirim langsung, cukup izin `notify`, dan tidak kena batas 3 siaran per hari. Dipakai untuk alert harga yang dipasang pengguna di app OLT. Rinciannya untuk tim OLT ada di [docs/integration](../integration/README.md#2c-satu-login-targetolt_user_id-alert-harga).
- Migrasi berjalan otomatis lewat `make up`. Tidak ada pengaturan, container, atau API key baru; key `notify` yang sudah ada langsung bisa dipakai.
- Target lama (`cust_id`, `olt_user_ids`, `audience`) tidak berubah. Aplikasi tidak perlu diperbarui.

## 17 November 2026

### Kontrol komentar (migrasi `0169`, library 1.31.0)

- Pemilik post bisa mematikan komentar atau membatasi siapa yang boleh berkomentar. Semua post lama tetap terbuka untuk semua orang.
- Migrasi berjalan otomatis lewat `make up` (atau `make migrate`). Tidak ada pengaturan baru di `docker/.env` dan tidak ada container baru.
- Pasang server lebih dulu, baru aplikasi dengan library 1.31.0. Aplikasi dengan library lama tetap jalan: pilihan komentar tidak tampil, dan komentar ke post yang dimatikan ditolak dengan pesan error umum.
- Komentar yang disembunyikan tidak dihapus. Hub tetap bisa melihat dan memoderasinya.

### Matikan komentar di semua postingan (migrasi `0170`, library 1.33.0)

- Saklar baru di pengaturan komunitas: pengguna bisa mematikan komentar di semua postingannya sekaligus. Pengaturan per post tidak diubah, jadi saat saklar dimatikan setiap post kembali ke pengaturannya sendiri.
- Migrasi berjalan otomatis lewat `make up`. Tidak ada pengaturan atau container baru. `0169` dan `0170` boleh terpasang dalam satu kali update.
- Aplikasi dengan library 1.31.0–1.32.0 tetap jalan tanpa saklar ini. Post milik pengguna yang menyalakan saklar tetap tertutup untuk semua klien karena aturannya ditegakkan di server.

## 16 November 2026

### Kesehatan sistem pindah ke Pengaturan (Hub)

- Kesehatan sistem kini ada di **Pengaturan → Sistem → Kesehatan sistem** (di atas Backup dan Alert), berisi tab Peta layanan, Status, dan Restart otomatis. Menu "Kesehatan sistem" di bar atas dihapus.
- Bila ada alert gangguan, angka merah tampil di menu **Pengaturan**.
- Alamat lama `/system` dialihkan otomatis untuk Super Admin.
- Cukup `git pull` di `rendezvous_hub` lalu `make up`.

### Peta layanan (migrasi `0168`, healer 0.2.0, sentinel 0.5.0)

- Healer membaca daftar semua container (hanya baca) dan menulis `nodes.json`; sentinel meneruskannya ke database setiap ±10 detik. Hasilnya tampil di tab **Peta layanan**.
- Batas healer naik menjadi 0,25 CPU / 48 MB. Pengaturan baru (opsional) `HEALER_NODES_FILE` dan `HEALER_NODES_SECONDS`; kosongkan `HEALER_NODES_FILE` untuk mematikan.
- `make up` membangun ulang healer dan sentinel. Data peta muncul ±20 detik setelah keduanya berjalan.
- Profil cluster belum didukung (healer tidak berjalan di Swarm).

### Dua replika untuk layanan sibuk

- `rest`, `auth-bridge`, `media`, `classifier`, `imgproxy`, dan `integration` kini berjalan 2 replika. Jumlahnya diatur `*_REPLICAS` di `docker/.env` ([skalabilitas.md](skalabilitas.md#replika-di-profil-dev-dan-single)).
- Batas RAM semua container naik ±2,5 GB. Pastikan server punya ruang ([spesifikasi-server.md](spesifikasi-server.md)).
- Pool PgBouncer bawaan naik dari 20 ke 24. Bila `docker/.env` mengisi `PGBOUNCER_DEFAULT_POOL_SIZE` sendiri, nilainya harus ≥ 22 (2 × 11).

### Jenis notifikasi Berbagi Trade disembunyikan (migrasi `0167`)

- `trade_activity` dan `trade_share` hanya muncul di pengaturan notifikasi aplikasi bila Berbagi Trade dinyalakan. Sebelumnya aplikasi dengan library lama menampilkannya sebagai kode mentah.
- Tidak ada langkah tambahan; migrasi berjalan otomatis.

## 15 November 2026

### Berbagi Trade (migrasi `0160`–`0166`), dijeda

- Fitur Berbagi Trade dan layanan relay trade ada di repo tetapi **tidak aktif**: menu Hub disembunyikan (`SHOW_TRADE_SHARE = false`), container `trade-relay` dan `dummy-iproxy` berada di profil compose `trade-relay` sehingga tidak ikut `make up`, dan tombol darurat `trade_share.enabled` mati.
- Bila server sempat menjalankan relay sebelum dijeda, matikan sekali: `docker stop olt-social-trade-relay-1`.
- Diaktifkan kembali 30 November 2026 tanpa relay (data lewat API integrasi). Lihat bagian **30 November 2026** di atas dan [docs/berbagi-trade/operasional.md](../berbagi-trade/operasional.md).

## Rilis sebelumnya

### 4 November 2026 — Batas CGNAT dan latensi alert (migrasi `0108`, sentinel 0.3.0, PgBouncer `1.24.0-5`)

sebelum `make up`, periksa `docker/.env` server. Baris `AUTH_BRIDGE_RATE_LIMIT_PER_MINUTE` atau `EDGE_WS_PER_IP` yang lebih kecil dari 1.000 (mis. sisa 30/300/150 dari rilis lama) membuat `check-config` profil `single`/`cluster` gagal; hapus barisnya agar default baru (1.500) dipakai. Traefik kini dibatasi 768M (sebelumnya 256M). PgBouncer dan sentinel di-build ulang otomatis oleh `make up`.

### 4 November 2026 — Image pihak ketiga (T5)

Postgres `17.6.1.136` → `17.11.0.008` (PostgreSQL 17.6 → 17.11, major sama, tanpa dump/restore), Realtime `v2.148.6`, Storage `v1.84.32`, Studio `2026.10.26-sha-478bd88`, edge-runtime `v1.77.9`, Kong `3.9.4`, Traefik `v3.7.16`. Rincian dan alasan per image: [laporan uji 12.7](../testing/report-2026-11-03.md#127-t5-versi-image-pihak-ketiga-4-nov).

- Wajib `make backup PROFILE=single` sebelum `make up`. Image `db` berganti, jadi `db` dan layanan yang bergantung padanya dibuat ulang. Di dev, semua service healthy lagi dalam ±2 menit.
- PostgreSQL 17.11 hanya mengizinkan output plugin di `output_plugin_libraries`. `postgresql.conf` image sudah berisi `pgoutput, test_decoding, wal2json`. Bila config Postgres diganti sendiri, `wal2json` wajib ada; tanpa itu `postgres_changes` Realtime berhenti.
- Tidak perlu `REINDEX`: tidak ada `btree_gist`, `comments.path` (ltree) jauh di bawah 14.653 label, dan tidak ada fungsi kita yang memakai PGP pgcrypto.
- Volume `db-config` (`/etc/postgresql-custom`) tidak diperbarui otomatis. Isinya tetap berkas image lama (`supautils.conf`, `extension-custom-scripts/`, tanpa `conf.d/pg_net.conf`), sama seperti upstream. Server baru mendapat versi baru. Jangan hapus volume ini (berisi `pgsodium_root.key`).
- `make up --wait` bisa gagal sekali dengan `rest is unhealthy`: PgBouncer ikut dibuat ulang, listener PostgREST mundur 8 → 16 → 32 dtk, dan `/ready` 503 ±70 dtk. Tunggu sebentar, lalu jalankan `make up` lagi.
- Storage `v1.84.32` tidak menambah migrasi internal (terakhir tetap `74 unlock-object-versioning`), jadi kembali ke `v1.81.0` masih aman.
- Realtime `v2.148.6` memakai Phoenix 1.8.15: pesan WebSocket dengan `join_ref` yang tidak cocok dengan join channel diabaikan diam-diam. Klien Dart (`realtime_client`) dan realtime-js aman. Klien buatan sendiri wajib mengirim `join_ref` = `ref` dari `phx_join` channel itu.

### Alert kapasitas (migrasi `0104`, sentinel 0.2.0, PgBouncer `1.24.0-4`)

rilis ini menambah Docker secret `pgbouncer_stats_password` (user konsol admin PgBouncer `olt_stats` untuk sentinel). Jalankan `make gen-secrets` (Windows: `.\make.ps1 gen-secrets`) sebelum `make up`; secret yang sudah ada dipertahankan dan hanya yang belum ada dibuat. Tanpa secret ini `check-config` gagal dan PgBouncer tidak mau start.

### Realtime Broadcast (migrasi `0098`, `rendezvous_community` 1.5.0)

Rilis ini memutus klien lama. Klien 1.4.x tetap tersambung, tetapi tidak lagi menerima pesan baru secara realtime (hanya saat memuat ulang) dan typing-nya tidak sampai. Urutan rilis:

1. App OLT dengan `rendezvous_community` 1.5.0 sudah tersedia di toko aplikasi / kanal update Windows untuk semua platform.
2. Deploy backend (`git pull`, `make up`).
3. Segera setelahnya, Super Admin atau peran Fitur & Kampanye membuka web CS **Fitur & Kampanye → Fitur & versi → Versi minimum aplikasi** dan mengisi versi app OLT pertama yang membawa 1.5.0 untuk setiap platform yang dipakai OLT (`android`, `windows`, dan `ios`/`macos`/`linux`/`web` bila ada). Yang dibandingkan adalah `appVersion` app OLT yang dikirim ke `initialize(...)`, bukan versi package. Perubahan tercatat di jejak audit. App yang lebih lama menerima `update_required: true` dari `get_client_config` dan callback `onUpdateRequired` mengarahkan nasabah ke update. Detail: [panduan integrasi library](https://github.com/dayat123123/rendezvous_community/blob/main/doc/integration.md#kompatibilitas-server-dan-versi-minimum).
4. Data di database tidak perlu diubah manual.