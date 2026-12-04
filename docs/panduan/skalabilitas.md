# Skalabilitas: single → cluster

> Status: profil `dev` dan `single` sudah berjalan dan teruji. Profil `cluster` masih **kerangka** dan akan dilengkapi serta diuji di Tahap 7 (lihat [production-audit.md](../archive/production-audit.md)).

## Profil deploy

Ketiga profil memakai **image, nama service, dan nama environment variable yang sama**. Perbedaannya hanya di file override, sehingga pindah profil tidak mengubah kode aplikasi.

| Profil | File | Perintah | Isi khusus |
|---|---|---|---|
| `dev` | `docker/compose.yml` + `compose.dev.yml` | `make up` | HTTP `:8000`, semua path (Studio), CORS `*`, token mock, log debug |
| `single` | `docker/compose.yml` + `compose.prod.yml` | `make up PROFILE=single` | HTTPS Let's Encrypt, hanya path API publik, Studio mati, `APP_ENV=production` |
| `cluster` | `docker/compose.yml` + `stack.cluster.yml` | `make up PROFILE=cluster` | Swarm: replika, rolling update `start-first`, overlay terenkripsi, Realtime cluster, storage S3 |

## Replika di profil dev dan single

Tanpa Swarm pun, service tanpa state yang paling sibuk berjalan 2 replika di satu server: `rest`, `auth-bridge`, `media`, `classifier`, `imgproxy`, dan `integration`. Jumlahnya diatur lewat `*_REPLICAS` di `docker/.env` (lihat `.env.example`), dan setiap replika mendapat batas CPU/memori penuh service-nya. Kong membagi permintaan ke semua replika lewat DNS, sentinel membaca metrik tiap replika, dan healer me-restart replika yang tidak sehat satu per satu.

Yang sengaja tetap 1:
- **Realtime:** butuh clustering Erlang (`CLUSTER_STRATEGIES`), yang hanya diatur di profil cluster.
- **storage:** backend `file` memakai satu volume.
- **Penjadwal:** janitor, sentinel, backup, healer, dan migrate.
- **Service ringan:** notifier dan link-preview. Profil cluster sudah menjalankan notifier 2 replika, jadi notifier aman digandakan bila antrean push menumpuk.
- **Penyimpan data:** db, pgbouncer, dan valkey.

## Yang sudah siap multi-node sejak profil single

- **Edge sama.** Traefik dan Kong dipakai di semua profil dengan konfigurasi dinamis yang sama (`docker/volumes/traefik/`).
- **Pooler.** Aplikasi konek ke Postgres lewat PgBouncer, sehingga menambah replika service tidak melipatgandakan koneksi DB. Pengecualian: Realtime (replikasi logis) dan migrasi.
- **Valkey tersedia** untuk state bersama: rate limit, cache, dan lock (dipakai auth-bridge mulai Tahap 3).
- **Rahasia lewat Docker secrets.** Di compose, sumbernya file `docker/secrets/`. Di Swarm, sumbernya secret yang sama, dibuat saat `docker stack deploy`.
- **Config file lewat `configs`.** Konfigurasi Kong, Traefik, dan init DB dipasang sebagai `configs`, bukan bind mount, sehingga juga jalan di Swarm.
- **Tanpa `container_name`.** Nama tetap Realtime (`realtime-dev.supabase-realtime`) diganti alias network, sehingga service bisa direplikasi.
- **Region Realtime.** Semua node memakai `REGION: us-east-1`, sama dengan region tenant hasil seed self-host. Bila berbeda, Realtime memutus koneksi DB tenant tiap 10 menit ("rebalancing") dan broadcast dari database (tanda terima chat) hilang.
- **Storage S3-ready.** Pindah dari backend `file` cukup lewat env: `STORAGE_BACKEND=s3` dan `GLOBAL_S3_*`.

## Database di server sendiri

Selama hanya ada satu server, semua berjalan di server itu (peran **Semua**). Kalau database mulai berebut CPU dan RAM dengan layanan lain, database bisa dipindah ke server kedua di LAN kantor tanpa mengubah kode. Tanda waktunya di Hub → Kesehatan sistem → **Database**: peringatan `db:*`, query yang makin lambat, atau CPU database sering di atas ±70% saat jam ramai.

### Cara kerja

Setiap server punya satu peran, dipilih saat `scripts/server-install.sh` atau lewat `make server-role` (Windows: `.\make.ps1 server-role`). Jawabannya disimpan di `docker/.env` (`SERVER_ROLE`, `DB_SERVER`), jadi `make up` berikutnya otomatis mengikuti peran itu.

| Pilihan | Peran | Yang berjalan |
|---|---|---|
| 1 | `all` (bawaan) | Semua layanan, seperti sekarang |
| 2 | `db` | Hanya Postgres, dibuka di IP LAN server itu port 5432. Batas memori dan cache Postgres dihitung otomatis dari RAM (75% untuk database) |
| 3 | `app` | Semua layanan kecuali Postgres. Container `db` diganti penerus koneksi (`socat`) ke IP server database, sehingga PgBouncer, Realtime, migrasi, dan backup tetap menyambung ke `db:5432` seperti biasa |

Pilihan 3 mengecek dulu bahwa port 5432 di server database bisa dihubungi dan password database sama. Kalau gagal, perannya tidak diubah.

**Syarat:**
- Kedua server di LAN kantor yang sama. Server database tidak boleh punya IP publik.
- Folder `docker/secrets/` di kedua server **harus sama persis**.
- Image Postgres sama di kedua server, jadi checkout repo di kedua server di versi yang sama.

### Memindahkan database ke server sendiri

Contoh: server aplikasi `192.168.0.235` (sekarang peran Semua), server database baru `192.168.0.240`. Selama langkah 3–6 aplikasi mati. Lamanya kira-kira waktu menyalin volume database; di LAN 1 Gbps, ±1–2 menit per 10 GB.

1. **Siapkan server database (Ubuntu).**
   1. Salin `docker/secrets/` dari server aplikasi ke server database (`~/chat_service_supabase/docker/secrets/`).
   2. Jalankan `scripts/server-install.sh` di server database, lalu pilih **2) Database only**. Postgres kosong akan berjalan; isinya diganti di langkah 5.
2. **Pastikan backup terbaru ada.** Di Hub → Kesehatan sistem → Backup, jalankan backup penuh dan tunggu sampai selesai.
3. **Hentikan aplikasi** di server aplikasi: `make down` (Windows: `.\make.ps1 down -Profile single -Cs`, dengan opsi yang sama seperti saat `up`).
4. **Kemas volume database** di server aplikasi:
   ```
   docker run --rm -v olt-social_db-data:/db-data -v olt-social_db-config:/db-config -v "$PWD":/out alpine:3.22 \
     tar --numeric-owner -czf /out/db-volumes.tgz /db-data /db-config
   ```
   Di PowerShell ganti `"$PWD"` dengan `"${PWD}"`. Salin `db-volumes.tgz` ke server database, misalnya dengan `scp`.
5. **Pasang volume di server database:**
   ```
   make down
   docker run --rm -v olt-social_db-data:/db-data -v olt-social_db-config:/db-config -v "$PWD":/in alpine:3.22 \
     sh -c 'rm -rf /db-data/* /db-config/* && tar --numeric-owner -xzf /in/db-volumes.tgz -C /'
   make up
   ```
6. **Arahkan server aplikasi** ke server database: `make server-role` (Windows: `.\make.ps1 server-role`), pilih **3**, isi `192.168.0.240`, lalu `make up` (Windows: `.\make.ps1 up -Profile single -Cs`).
7. **Periksa:** Hub → Kesehatan sistem semua hijau, login aplikasi dan kirim pesan berhasil, tab Backup tidak menampilkan peringatan WAL.

**Batal (rollback):** di server aplikasi jalankan `make server-role`, pilih **1**, lalu `make up`. Volume database lama masih utuh di server aplikasi, tetapi semua data yang masuk setelah langkah 6 **tidak ikut**. Jadi putuskan rollback secepatnya, sebelum aplikasi dipakai lagi.

### Setelah dipisah

- **Backup** tetap berjalan di server aplikasi (ikut mencadangkan file Storage) dan menarik WAL dari server database lewat LAN.
- **Restore ke titik waktu** (`make restore-pitr`) dijalankan di server database. Server aplikasi menolak perintah itu. Repositori backup sebaiknya di S3/NAS supaya bisa dibaca dari server database.
- **Disk server database** belum tampil di Kesehatan sistem karena sentinel berjalan di server aplikasi. Pantau ruang disknya secara rutin (`df -h`) atau dengan pemantauan server dari tim IT. Probe `db` dan semua alert database tetap berjalan.
- **Keamanan:** port database hanya dibuka di IP LAN server database, dan login wajib password (`scram-sha-256`). Koneksi di LAN belum dienkripsi TLS, jadi jangan pernah membuka port 5432 ke internet.
- **Update:** jalankan `git pull --ff-only` lalu `make up` di **kedua** server. Migrasi dijalankan dari server aplikasi.

## Ukuran pool PostgREST di belakang PgBouncer

PgBouncer berjalan dalam mode `session`. Artinya satu koneksi klien memegang satu koneksi server sampai klien itu menutupnya. Setiap instance PostgREST memakai hingga `PGRST_DB_POOL` koneksi, ditambah 1 koneksi `LISTEN` untuk reload schema cache. Karena itu, untuk setiap instance PgBouncer berlaku:

```
replika PostgREST × (PGRST_DB_POOL + 1) ≤ PGBOUNCER_DEFAULT_POOL_SIZE
```

`PGBOUNCER_RESERVE_POOL_SIZE` (5) hanya cadangan dan baru dipakai setelah klien menunggu 5 detik.

Bila aturan ini dilanggar, permintaan saat lonjakan menunggu koneksi server lebih lama dari `query_wait_timeout` (30 detik), lalu PostgREST membalas `503 PGRST001`. Contoh nyata dari `make cs-race`: 3 replika tambahan dengan pool bawaan 10 menghasilkan 33 klien untuk pool 20+5, dan 11 dari 50 klaim gagal dengan 503. Karena itu tes tersebut menjalankan replikanya dengan `PGRST_DB_POOL=3`.

Dengan nilai bawaan (`REST_REPLICAS=2`, `PGRST_DB_POOL=10`, `PGBOUNCER_DEFAULT_POOL_SIZE=24`), satu PgBouncer cukup untuk 2 replika PostgREST (2 × 11 = 22 ≤ 24). Untuk lebih banyak replika per PgBouncer, ada dua pilihan:

- Naikkan `PGBOUNCER_DEFAULT_POOL_SIZE`. Total koneksi server dari semua PgBouncer tetap harus di bawah batas role `authenticator` (60) dan `max_connections` Postgres (100).
- Turunkan `PGRST_DB_POOL`.

Profil `cluster` (2 replika `rest`, 2 replika `pgbouncer`) hanya aman bila koneksi terbagi rata. Ini diverifikasi di Tahap 7.

## Garis besar migrasi single → cluster (dirinci di Tahap 7)

1. **Siapkan node.** Inisialisasi Swarm dengan 3 manager. Beri label node DB: `docker node update --label-add olt.db=primary <node>`.
2. **Registry.** Push image buatan sendiri (`auth-bridge`, `pgbouncer`, `tools`) ke registry privat (`REGISTRY`).
3. **Object storage.** Siapkan SeaweedFS (Apache 2.0). Salin isi volume `storage-data` ke bucket. Saat migrasi, profil single tetap melayani baca.
4. **Database.** Buat replica streaming dari primary single, lalu promosikan saat cutover. Downtime hanya sebatas jendela cutover.
5. **Cutover.**
   1. Hentikan tulis sebentar.
   2. Sinkronkan file storage terakhir.
   3. Jalankan `make up PROFILE=cluster`.
   4. Pindahkan DNS ke node manager.
6. **Verifikasi.** Jalankan skenario uji multi-node. Rollback: arahkan DNS kembali ke server single, yang belum dimatikan.
