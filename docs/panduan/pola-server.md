# Pola Server: Satu Mesin atau Database Terpisah

Panduan menjalankan server sosial dan Rendezvous Hub dalam dua pola. Di kedua pola, semua layanan berjalan di container dan kodenya sama. Yang membedakan hanya **peran server**, yang dipilih sekali lewat `make server-role` lalu disimpan di `docker/.env`. Setelah itu, `make up` biasa otomatis mengikuti perannya.

| Pola | Server | Peran (`make server-role`) | Kapan dipakai |
|---|---|---|---|
| **A. Satu mesin** | 1 server | **1) Everything** | Awal produksi, selama satu server masih cukup |
| **B. Database terpisah** | Server database | **2) Database only** | Database mulai berebut CPU dan RAM dengan layanan lain ([spesifikasi-server.md](spesifikasi-server.md)) |
| | Server aplikasi | **3) Application only** | |

Kebutuhan CPU, RAM, dan disk per pola ada di [spesifikasi-server.md](spesifikasi-server.md). Langkah pemasangan lengkap ada di [instalasi-server.md](instalasi-server.md). Panduan ini membahas perbedaan kedua pola: pemasangan, pekerjaan sehari-hari, dan pengecekan.

Perintah di bawah untuk Linux (`make ...`). Di Windows, pakai `.\make.ps1 ...` dengan nama perintah yang sama. Untuk pola B, kedua server sebaiknya Linux.

## 1. Cara kerja

**Pola A.** Semua layanan, termasuk Postgres (container `db`), berjalan di satu server.

**Pola B.**
- **Server database** hanya menjalankan container `db`. Postgres dibuka di IP LAN server itu, port 5432.
- **Server aplikasi** menjalankan semua layanan lain. Container `db` di server ini diganti **penerus koneksi** ke IP server database. PgBouncer, Realtime, migrasi, backup, dan sentinel tetap menyambung ke alamat `db:5432` seperti biasa, sehingga tidak ada konfigurasi layanan yang berubah.

```
Pola A                          Pola B
┌──────────────────────┐        ┌──────────────────────┐   LAN kantor   ┌────────────────┐
│ Server               │        │ Server aplikasi      │   port 5432    │ Server database│
│  aplikasi + Hub      │        │  aplikasi + Hub      │ ─────────────▶ │  Postgres (db) │
│  Realtime, backup    │        │  Realtime, backup    │                │                │
│  Postgres (db)       │        │  penerus koneksi db  │                │                │
└──────────────────────┘        └──────────────────────┘                └────────────────┘
```

**Jatah database diatur otomatis** saat `make server-role` dijalankan:

| Peran | CPU untuk database | RAM untuk database | Cache Postgres |
|---|---|---|---|
| 1) Everything | Setengah core server (minimal 2) | 35% RAM (minimal 2 GB) | ±25% dan ±75% dari RAM database |
| 2) Database only | Semua core | 75% RAM | ±25% dan ±75% dari RAM database |
| 3) Application only | Tidak ada, database di server lain | | |

Nilainya disimpan di `docker/.env` (`DB_CPUS`, `DB_MEMORY`, `DB_SHARED_BUFFERS`, `DB_EFFECTIVE_CACHE_SIZE`). Jangan ubah dengan tangan. Kalau CPU atau RAM server berubah, jalankan lagi `make server-role` dengan pilihan yang sama, lalu `make up`.

## 2. Pola A: satu mesin

### Pemasangan

Jalankan `scripts/server-install.sh` sesuai [instalasi-server.md](instalasi-server.md). Pada pertanyaan pertama, pilih **1) Everything**. Installer mengatur jatah database lalu melanjutkan ke domain, Hub, kunci OLT, dan start.

### Sehari-hari

| Pekerjaan | Perintah |
|---|---|
| Menyalakan atau menerapkan perubahan | `make up` |
| Mematikan (data tetap ada) | `make down` |
| Update versi | `git pull --ff-only` (repo server dan Hub), lalu `make up` ([pembaruan-sistem.md](pembaruan-sistem.md)) |
| Setelah CPU atau RAM server ditambah | `make server-role` pilih **1**, lalu `make up`. Database restart sekali (±20 detik) |
| Restart server (reboot) | Tidak perlu apa-apa. Semua container menyala sendiri dalam beberapa menit |

### Pengecekan

```bash
cd ~/chat_service_supabase
grep -E '^(SERVER_ROLE|DB_)' docker/.env
docker inspect olt-social-db-1 --format 'cpu={{.HostConfig.NanoCpus}} mem={{.HostConfig.Memory}}'
docker ps --format '{{.Names}} {{.Status}}' | grep -v healthy
```

| Yang dilihat | Benar bila |
|---|---|
| `docker/.env` | `SERVER_ROLE=all` beserta empat nilai `DB_*` |
| `cpu=` | Sama dengan `DB_CPUS` × 1.000.000.000 |
| `mem=` | Kira-kira `DB_MEMORY` dalam byte |
| Daftar terakhir | Kosong. Container `olt-social-*` semuanya sehat |

## 3. Pola B: database di server sendiri

### Syarat

- Kedua server Linux (Ubuntu LTS) di **LAN kantor yang sama**, minimal 1 Gbps, sebaiknya di switch atau rak yang sama.
- Server database **tanpa IP publik**. Postgres hanya dibuka di IP LAN-nya, dan login wajib password.
- Folder `docker/secrets/` **sama persis** di kedua server. Folder ini berisi password database dan kunci lain. Kalau berbeda, server aplikasi tidak bisa login ke database.
- Versi repo sama di kedua server. Update selalu dijalankan di keduanya.

### Pemasangan baru (dua server sekaligus, belum ada data)

Pasang server database lebih dulu, karena password database dibuat di sana.

1. **Server database:** jalankan `scripts/server-install.sh`, lalu pilih **2) Database only**.
   - Saat ditanya `docker/secrets/`, tekan Enter supaya rahasia baru dibuat.
   - Installer melewati langkah domain, Hub, dan kunci OLT, lalu menyalakan Postgres.
   - Di akhir, installer menampilkan IP LAN database, misalnya `192.168.0.240:5432`. Catat IP ini.
2. **Server aplikasi:** jalankan `scripts/server-install.sh`, lalu pilih **3) Application only**.
   - Setelah kode diunduh, installer berhenti dan meminta folder `docker/secrets/` dari server database. Dari terminal lain di server aplikasi, salin folder itu:
     ```bash
     scp -r <user>@192.168.0.240:~/chat_service_supabase/docker/secrets ~/chat_service_supabase/docker/
     ```
     Lalu kembali ke installer dan tekan Enter.
   - Saat ditanya IP server database, isi IP dari langkah 1. Installer mengecek bahwa port 5432 bisa dihubungi dan password-nya cocok.
   - Setelah itu installer melanjutkan seperti biasa: domain, Hub, kunci OLT, lalu start. Migrasi database dijalankan dari server aplikasi lewat LAN.
3. **Simpan salinan `docker/secrets/` di luar kedua server** ([backup.md](backup.md#2-persiapan-wajib-sekali-sebelum-ada-masalah)).
4. **Periksa** dengan langkah di bagian "Pengecekan" di bawah.

### Pindah dari satu mesin ke database terpisah (sudah ada data)

Ikuti [skalabilitas.md](skalabilitas.md#memindahkan-database-ke-server-sendiri). Ringkasnya:
1. Siapkan server database dengan rahasia yang disalin dari server lama.
2. Jalankan backup penuh.
3. Matikan aplikasi.
4. Pindahkan volume database ke server baru.
5. Di server lama jalankan `make server-role` pilih **3**, lalu `make up`.

Aplikasi mati selama data dipindah, kira-kira 1–2 menit per 10 GB di LAN 1 Gbps. Kalau harus dibatalkan, jalankan `make server-role` pilih **1** di server lama, lalu `make up`. Data yang masuk setelah pemindahan tidak ikut kembali.

### Sehari-hari

Urutan penting karena server aplikasi bergantung pada server database.

| Pekerjaan | Urutan |
|---|---|
| Menyalakan | 1. Server database: `make up`. 2. Server aplikasi: `make up` |
| Mematikan | 1. Server aplikasi: `make down`. 2. Server database: `make down` |
| Update versi | 1. `git pull --ff-only` di **kedua** server, plus repo Hub di server aplikasi. 2. Server database: `make up`. 3. Server aplikasi: `make up`. Migrasi berjalan dari sini |
| Restart server database | Selama database mati (biasanya 1–3 menit), aplikasi tidak bisa dipakai dan Kesehatan sistem merah. Setelah database hidup, layanan menyambung lagi sendiri. Kalau 3 menit kemudian masih merah, jalankan `make up` di server aplikasi |
| Restart server aplikasi | Database tidak terpengaruh. Layanan menyala sendiri dalam beberapa menit |
| CPU atau RAM server database ditambah | Di server database: `make server-role` pilih **2**, lalu `make up`. Database restart sekali |
| Membuka psql | `make psql` dari server aplikasi. Perintah ini menyambung lewat penerus koneksi |

### Backup dan pemulihan

- **Backup berjalan di server aplikasi.** Layanan backup menarik WAL dari server database lewat LAN dan ikut mencadangkan file unggahan. Disk backup ada di server aplikasi. Pengaturan dan pemantauannya tetap di Hub → Pengaturan → Backup.
- **Restore ke titik waktu** (`make restore-pitr`) dijalankan di **server database**. Server aplikasi menolak perintah itu. Karena itu, repositori backup sebaiknya di NAS atau S3 yang bisa dibaca kedua server ([backup.md](backup.md)).
- **Uji restore** (otomatis setiap minggu, atau tombol **Uji restore sekarang**) tetap berjalan seperti biasa.

### Pemantauan

- Hub → Kesehatan sistem tetap menampilkan probe database, semua alert database, dan tab Database.
- **Disk server database belum tampil** di Kesehatan sistem, karena sentinel berjalan di server aplikasi. Pantau dengan `df -h` di server database, atau dengan pemantauan server dari tim IT.

### Pengecekan

**Di server database:**
```bash
cd ~/chat_service_supabase
grep -E '^(SERVER_ROLE|DB_)' docker/.env
docker ps --format '{{.Names}} {{.Status}}'
```
- `docker/.env` berisi `SERVER_ROLE=db`, `DB_LISTEN_ADDR` berisi IP LAN server ini, dan `DB_CPUS` sama dengan jumlah core.
- Hanya ada satu container, `olt-social-db-1`, dengan status `healthy`.

**Di server aplikasi:**
```bash
cd ~/chat_service_supabase
grep -E '^(SERVER_ROLE|DB_)' docker/.env
docker ps --format '{{.Names}} {{.Status}}' | grep -v healthy
make psql
```
- `docker/.env` berisi `SERVER_ROLE=app` dan `DB_SERVER=<IP server database>`.
- Daftar container yang tidak sehat kosong. Container `olt-social-db-1` di sini adalah penerus koneksi, dan harus berstatus `healthy`.
- `make psql` membuka prompt `postgres=#`. Ketik `\q` untuk keluar.

**Di Hub:** Kesehatan sistem semua hijau, login aplikasi dan kirim pesan berhasil, dan tab Backup tidak menampilkan peringatan WAL.

## 4. Masalah yang sering muncul

| Gejala | Penyebab dan solusi |
|---|---|
| `make server-role` pilihan 3: `Cannot reach <IP>:5432` | Server database belum menyala, IP salah, atau port 5432 diblokir firewall di antara kedua server. Jalankan `make up` di server database, lalu cek dengan `nc -zv <IP> 5432` dari server aplikasi |
| `make server-role` pilihan 3: `the login failed` | Isi `docker/secrets/` berbeda di kedua server. Salin ulang dari server database, lalu ulangi |
| Pilihan 2: `No office LAN IP ... found` | Server database tidak punya IP LAN kantor (10.x, 172.16–31.x, 192.168.x). Server database harus di LAN, bukan di IP publik |
| Semua layanan merah setelah server database restart | Tunggu 3 menit, lalu `make up` di server aplikasi |
| `make restore-pitr` ditolak di server aplikasi | Memang disengaja. Jalankan di server database |
