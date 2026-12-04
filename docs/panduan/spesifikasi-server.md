# Spesifikasi Server

Kebutuhan server untuk menjalankan server sosial dan Rendezvous Hub. Untuk vendor IT dan tim yang menyiapkan server. Spesifikasi server development untuk tim aplikasi ada di [server-development.md](server-development.md).

Ada dua pola, dan keduanya menjalankan semua layanan di container:

- **Pola A, satu mesin:** aplikasi dan database di server yang sama. Pakai pola ini di awal.
- **Pola B, dua mesin:** database di server sendiri, layanan lain di server aplikasi. Pindah dari A ke B tidak butuh perubahan kode, cukup pilih peran server lewat `make server-role` lalu pindahkan datanya.

Cara memasang dan menjalankan kedua pola ada di [pola-server.md](pola-server.md).

## 1. Dasar perhitungan

- **Batas resource semua container** (profil produksi, 2 replika untuk layanan sibuk, tanpa Studio): sekitar **25 vCPU dan 15 GB RAM**. Ini batas atas tiap container, bukan pemakaian rata-rata. Penyumbang terbesar: database, ClamAV 2 GB, Kong 1 GB, Realtime 1 GB, media 2 × 768 MB, backup 1 GB.
- **Pemakaian saat sepi** sekitar 4 GB RAM dan CPU hampir nol (dari Peta layanan).
- **Uji beban 4 Desember** di server Linux 4 vCPU dan 7,3 GB RAM, skenario "bursa buka". Semua pengguna berada di satu room saham, masing-masing mengirim pesan kira-kira tiap 20 detik dan membuka feed kira-kira tiap 45 detik.
  - Sampai **300 pengguna**: lancar. Error 0%, 95% kiriman pesan selesai dalam 0,6 detik, dan semua pesan sampai.
  - Di **400 pengguna**: mulai kewalahan (error 1,9%). Penyebabnya 2 core database penuh. Jatah koneksi, RAM, dan query bukan penyebabnya.
- **Batas satu room ramai ditentukan Realtime, bukan ukuran server** (uji 3–4 November, [laporan](../testing/report-2026-11-03.md)).
  - Realtime mengantar paling banyak 10.000 pesan per detik ke semua penerima. Jumlahnya adalah pesan per detik × jumlah penerima di room.
  - Kalau semua orang di room mengirim pesan tiap 20 detik, batas itu tercapai di sekitar **450–550 orang di satu room**.
  - Server yang lebih besar tidak menaikkan batas per room ini. Yang naik adalah jumlah room ramai dan jumlah nasabah yang bisa dilayani bersamaan.
- **Nasabah sungguhan jauh lebih ringan** dari skenario uji. Mereka tersebar di banyak room dan kebanyakan hanya membaca. Jadi jumlah nasabah yang bisa online bersamaan beberapa kali lipat dari angka di bawah. Angka pastinya diukur di server produksi itu sendiri (bagian 6).

## 2. Pola A: satu mesin

| Tahap | CPU | RAM | Disk | Jatah database otomatis | Perkiraan pengguna sesibuk uji* |
|---|---|---|---|---|---|
| Minimum (UAT, pilot) | 8 vCPU | 16 GB | 200 GB NVMe | 4 core, ±5,6 GB | ±600 |
| **Produksi awal (disarankan)** | **16 vCPU** | **32 GB** | **500 GB NVMe + disk kedua untuk backup** | **8 core, ±11 GB** | **±1.200** |

\* Perkiraan kasar dari hasil 4 Desember, dengan anggapan kapasitas naik sebanding jumlah core database. Pengguna dianggap tersebar di beberapa room, karena satu room tetap dibatasi ±450–550 orang (bagian 1).

**Jatah database diatur otomatis.** `make server-role` (Windows: `.\make.ps1 server-role`) pilihan **1** memberi database:
- CPU: setengah dari core server (`DB_CPUS`);
- RAM: 35% dari RAM server (`DB_MEMORY`);
- cache Postgres: `DB_SHARED_BUFFERS` dan `DB_EFFECTIVE_CACHE_SIZE`, dihitung dari RAM database.

Sisanya untuk Realtime, Kong, ClamAV, dan layanan lain. `server-install.sh` menjalankannya otomatis. Setelah CPU atau RAM server ditambah, jalankan lagi `make server-role` lalu `make up`. Database akan di-restart sekali.

**Kenapa 16 vCPU / 32 GB:**
- Database adalah bagian yang pertama penuh, jadi core tambahan paling berguna untuk database.
- Dengan RAM database ±11 GB, data yang sering dibaca muat di memori.
- Tidak semua container memakai batasnya bersamaan, jadi masih ada ruang untuk lonjakan.
- Database dan Realtime sensitif terhadap kecepatan disk, karena itu NVMe.

**Kapan pindah ke pola B:**
- CPU database sering di atas ±70% saat jam ramai. Ini terlihat di Hub → Kesehatan sistem → Peta layanan dan tab Database.
- Query di tab Database makin lambat, atau muncul peringatan `db:*`.
- Server sudah di ukuran terbesar yang masuk akal untuk satu mesin, sekitar 32 vCPU / 64 GB.

## 3. Pola B: dua mesin (database di server sendiri)

Database tetap berjalan di container, tetapi di server kedua di LAN kantor. Di server aplikasi, container `db` diganti penerus koneksi ke IP server database, sehingga layanan lain tidak berubah.

| Server | Peran (`make server-role`) | CPU | RAM | Disk |
|---|---|---|---|---|
| Server aplikasi | **3) Application only** | 8–16 vCPU | 16–32 GB | 200 GB NVMe + disk kedua untuk backup |
| Server database | **2) Database only** | 8–16 vCPU | 32–64 GB | NVMe, mulai 500 GB, sesuai pertumbuhan database |

- **Server database** memakai hampir seluruh mesin untuk Postgres. Ia otomatis mendapat semua core dan 75% RAM. Database 8 core di pola B kira-kira setara pola A 16 vCPU, tapi tidak lagi berebut dengan Realtime, Kong, dan ClamAV. Database 16 core: perkiraan kasar ±2.400 pengguna sesibuk uji, tersebar di banyak room.
- **Server aplikasi** menjalankan semua layanan lain, termasuk Realtime, Hub, file unggahan (Storage), dan backup. Backup menarik WAL dari server database lewat LAN, jadi disk backup ada di server aplikasi.
- **Syarat:**
  - kedua server di LAN kantor yang sama, minimal 1 Gbps, sebaiknya di switch atau rak yang sama supaya jeda jaringan kecil;
  - server database tidak punya IP publik. Port 5432 hanya dibuka di IP LAN-nya;
  - folder `docker/secrets/` sama persis di kedua server, dan versi repo sama;
  - Linux (Ubuntu LTS) di kedua server.
- **Yang perlu diperhatikan setelah dipisah** ([skalabilitas.md](skalabilitas.md#setelah-dipisah)):
  - restore ke titik waktu dijalankan di server database, jadi repositori backup sebaiknya di NAS atau S3 yang bisa dibaca kedua server;
  - disk server database belum tampil di Kesehatan sistem, jadi pantau dari sisi IT;
  - update dijalankan di kedua server.
- **Belum tersedia:** server database cadangan (standby) yang otomatis mengambil alih bila server database mati. Ini butuh server ketiga dan dikerjakan terpisah.

Setelah pola B pun penuh, langkah berikutnya adalah profil cluster ([skalabilitas.md](skalabilitas.md)).

## 4. Disk

| Pengisi | Perkiraan | Pola B: di server |
|---|---|---|
| Image Docker | 10–15 GB | keduanya |
| Database | Tumbuh mengikuti jumlah pesan, postingan, dan notifikasi | database |
| File unggahan | Lampiran chat CS (gambar dan PDF sampai 10 MB), foto profil, gambar postingan | aplikasi |
| Staging backup | Sekitar satu kali ukuran database ditambah WAL beberapa jam | aplikasi |
| Repositori backup lokal | Beberapa kali ukuran database + file (7 harian, 4 mingguan, 6 bulanan) | aplikasi, atau NAS/S3 |
| Log container | ±1–2 GB (10 MB × 5 file per container) | keduanya |

Repositori backup sebaiknya di **disk terpisah** dari database, dan salinannya di luar server ([backup.md](backup.md)). Kalau database dan backup ada di satu disk lalu disk itu rusak, keduanya hilang bersamaan. Dengan disk terpisah, data yang bisa hilang paling banyak sekitar 1 jam terakhir.

## 5. Sistem operasi dan jaringan

- **Produksi:** Linux, disarankan Ubuntu LTS, sesuai [instalasi-server.md](instalasi-server.md). Docker di Windows (Docker Desktop) berjalan di dalam VM sehingga ada overhead, dan Hyper-V mencadangkan rentang port tertentu. Untuk server lokal atau development, Windows tidak masalah.
- **IP publik** dengan port 443 di server aplikasi, untuk aplikasi nasabah. Sertifikat Let's Encrypt juga lewat 443, jadi port 80 publik boleh ditutup. Port 22 (SSH) hanya dibuka dari IP admin.
- **LAN/VPN kantor** untuk membuka Hub (`VPN_SOURCE_RANGES`, opsional). Kalau kosong, Hub hanya bisa dibuka dari jaringan internal (IP privat LAN kantor dan VPN), dan akses dari internet ditolak (403).
- **Pola B:** server database hanya di LAN kantor, tanpa IP publik dan tanpa akses dari internet.
- **Jaringan keluar (HTTPS)** untuk Let's Encrypt, Firebase (push), pembaruan tanda tangan ClamAV, dan S3 bila dipakai.
- **GPU tidak diperlukan.**

## 6. Setelah server siap

1. Pasang sesuai [instalasi-server.md](instalasi-server.md). Pertanyaan pertama installer adalah peran server: 1 untuk pola A; 2 lalu 3 untuk pola B.
2. Ukur kapasitas server itu sendiri dengan uji beban sebelum dibuka ke nasabah ([testing](../testing/README.md)). Selama uji, server berjalan sementara dalam mode uji dengan OLT dummy. Angka di atas berasal dari server uji, sedangkan kapasitas sesungguhnya bergantung pada mesinnya.
3. Tekan **Uji restore sekarang** di Hub → Pengaturan → Backup, lalu catat lamanya. Angka itu adalah perkiraan lama pemulihan kalau database harus dipulihkan dari backup.
