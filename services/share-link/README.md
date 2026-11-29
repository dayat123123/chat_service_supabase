# share-link

Halaman publik untuk tautan berbagi post dan profil (versi **0.1.8**). Setiap post yang dibagikan mendapat kode pendek 10 karakter, dengan tautan `https://<domain tautan>/p/<kode>`. Profil memakai handle: `https://<domain tautan>/u/<handle>`. Layanan ini hanya memakai Go standard library, berjalan di image distroless nonroot, dan punya subcommand `healthcheck`. Migrasi: `0207_post_share_links.sql`, `0208_share_links_macos.sql` (tautan unduh Mac), `0209_app_identity.sql` (identitas aplikasi dipindah ke Integrasi aplikasi), `0212_share_link_stats.sql` (statistik), `0215_share_link_stats_range.sql` (statistik per rentang tanggal), `0216_share_preview_quotes.sql` (post yang dikutip), dan `0217_profile_share_links.sql` (tautan profil), tes `184_post_share_links_test.sql`, `185_app_identity_test.sql`, `188_share_link_stats_test.sql`, `191_share_link_stats_range_test.sql`, `192_share_preview_quotes_test.sql`, dan `193_profile_share_links_test.sql`.

```
Tautan diklik ──▶ HP dengan aplikasi terpasang: Android App Links / iOS Universal Links langsung membuka aplikasi
             └──▶ selain itu: browser ──HTTPS──▶ Traefik (SHARE_DOMAIN, /p/*, /u/*, /.well-known/…) ──▶ share-link:8080
                                                                         │ share_link_config (cache 30 dtk)
                                                                         │ share_post_preview (cache 30 dtk per kode)
                                                                         ▼ gambar: Storage /render/image (imgproxy)
                                                                 PostgREST (service_role) ──▶ Postgres
```

## Yang dilayani

| Path | Isi |
|---|---|
| `GET /p/<kode>` | Halaman HTML berbahasa Indonesia. Isinya kartu post (nama, @username, label Resmi/Terverifikasi, tanggal WIB, cuplikan teks maks. 300 karakter, gambar pertama, jumlah suka/komentar), tombol **Buka di aplikasi** (`<skema>://p/<kode>`), dan tombol unduh (Play Store, App Store, Windows, Mac) yang diisi di Hub. Tag Open Graph dan Twitter Card dipakai untuk kartu pratinjau di WhatsApp, Telegram, X, dan lainnya. Di Windows dan Mac (Chrome, Edge, Firefox), halaman langsung mencoba membuka aplikasi lewat skema itu, lalu browser menanyakan "Buka aplikasi?". Di Safari Mac pengguna mengetuk tombolnya sendiri, karena Safari menampilkan error bila aplikasinya belum terpasang. HP dan iPad tidak dibuka otomatis |
| `GET /p/<kode>/image` | Gambar pertama post. Diambil dari bucket privat `attachments` lewat `render/image/authenticated` dengan lebar maks. `IMAGE_WIDTH`, lalu di-cache 1 jam |
| `GET /p/<kode>/avatar` | Avatar penulis 160×160 dari bucket publik `avatars` |
| `GET /p/<kode>/quote-image`, `GET /p/<kode>/quote-avatar` | Gambar pertama dan avatar penulis post yang dikutip (bila post ini kutipan). Hanya tersedia bila post yang dikutip masih tampil. Post yang dikutip lalu dihapus, ditahan, atau milik akun ter-ban tampil sebagai "Postingan yang dikutip tidak tersedia" tanpa nama dan isi |
| `GET /p/<kode>/get/<platform>` | `android`, `ios`, `windows`, atau `mac`. Mencatat satu unduhan lalu redirect 302 ke tautan unduh dari Hub. Tautan unduh di halaman post mengarah ke sini; halaman 404 tetap memakai tautan langsung |
| `GET /u/<handle>` | Halaman profil dengan desain yang sama: avatar, nama, label Resmi/Terverifikasi, @handle, bio (maks. 300 karakter), jumlah postingan, pengikut, dan mengikuti (akun resmi tanpa jumlah mengikuti), bulan bergabung, tombol **Buka di aplikasi** (`<skema>://u/<handle>`), dan tautan unduh. Handle tidak peka huruf besar; tautan kanonik selalu huruf kecil. Halaman ini hanya tersedia untuk **akun resmi** dan profil yang **pernah dibagikan dari aplikasi** (`profile_share_link`), supaya profil lain tidak bisa dibuka hanya dengan menebak handle. Profil terhapus, tamu, staf, atau ter-ban tampil sebagai "Profil tidak tersedia" (404). Postingan profil tidak ditampilkan |
| `GET /u/<handle>/avatar` | Avatar profil 160×160 dari bucket publik `avatars` |
| `GET /u/<handle>/get/<platform>`, `POST /u/<handle>/open` | Sama seperti versi `/p/`, dicatat per profil |
| `POST /p/<kode>/open` | Dikirim script halaman (`navigator.sendBeacon`) saat tombol **Buka di …**, **Baca selengkapnya**, atau chip saham diketuk. Dijawab 204. Percobaan buka otomatis di Windows/Mac tidak dihitung |
| `GET /.well-known/assetlinks.json` | Digital Asset Links Android (package + fingerprint SHA-256). Jawabannya 404 bila belum ada aplikasi Android |
| `GET /.well-known/apple-app-site-association` | Universal Links iOS (`appIDs`, path `/p/*` dan `/u/*`, format lama dan baru). Jawabannya 404 bila belum ada App ID |

File `.well-known` tetap dilayani walau tautan dimatikan, supaya verifikasi aplikasi yang sudah terpasang tidak gagal. Metode selain `GET`/`HEAD` dijawab 405 (kecuali `POST /p/<kode>/open` dan `POST /u/<handle>/open`), path lain 404.

## Privasi

- **Isi yang tidak tampil.** Post yang dihapus, ditahan moderasi, milik akun terhapus, akun tamu, atau akun yang sedang di-ban hanya menampilkan "Postingan tidak tersedia" (404), tanpa nama dan tanpa isi. Kode tidak dikenal dan tautan yang dimatikan juga dijawab 404.
- **Saklar pratinjau isi** (Hub). Bila dimatikan, halaman tidak membawa isi post sama sekali, hanya tombol buka aplikasi dan tombol unduh.
- **Indeks mesin pencari.** Halaman mengirim `X-Robots-Tag: noindex, nofollow, noarchive` dan meta robots, jadi tidak diindeks. `robots.txt` tidak memblokir apa pun, karena crawler pratinjau X mematuhi robots.txt.
- **Escape dan CSP.** Semua teks di-escape oleh `html/template`. CSP berbasis hash: hanya satu blok style dan satu script bawaan, gambar hanya dari host sendiri, tanpa form, frame, maupun base. Skema aplikasi divalidasi ulang di layanan sebelum dijadikan link.
- **Yang tidak dibuka di sini.** Kode di tautan tidak membocorkan ID post. Membuka post di aplikasi tetap butuh login, dan RLS (blokir, moderasi) berlaku seperti biasa.
- **Statistik tanpa data pribadi.** Yang disimpan hanya hitungan per post per hari (WIB): dilihat, dipratinjau aplikasi chat/bot (dikenali dari User-Agent), tombol buka diketuk, dibuka lewat aplikasi (`resolve_post_share`), dan unduhan per platform. Tidak ada IP, User-Agent, atau cookie yang disimpan. Hitungan dikumpulkan di memori lalu dikirim ke database tiap `STATS_INTERVAL`. Bila database mati, hitungan disimpan untuk percobaan berikutnya. Data harian dihapus setelah 400 hari (cron `share-stats-purge`).
- **Profil tidak bisa ditebak.** Handle mudah ditebak, jadi `/u/<handle>` hanya terbuka untuk akun resmi dan profil yang pernah dibagikan seseorang dari aplikasi. Profil lain dijawab "Profil tidak tersedia" tanpa membedakan apakah handle itu ada. Bila handle akun resmi diganti dari Hub, tautan lama ikut tidak berlaku.
- **Pembuatan kode** (`post_share_link`) hanya untuk pengguna login, dengan batas `post_share_link` 120 kode baru per jam. Post yang sama selalu mendapat kode yang sama.

## Database (0207)

| Objek | Isi |
|---|---|
| `cs.cs_settings` `share.links` | `enabled`, `base_url` (http/https + host [+ port], tanpa path), `preview`. Diatur di Hub **Tautan berbagi** |
| `cs.cs_settings` `app.identity` | `app_name`, `android` (maks. 5 × package + 1–5 fingerprint), `ios_app_ids` (maks. 5 × `TEAMID.bundle`, untuk app iOS dan Mac), `android_store_url`, `ios_store_url`, `windows_download_url`, `macos_download_url` (https). Diatur di Hub **Integrasi aplikasi → Identitas aplikasi** (`cs_api.app_identity` / `cs_api.admin_save_app_identity`, audit `setting.app_identity`) |
| Skema aplikasi | Skema pertama di `banners.deep_link_schemes` (Hub **Integrasi aplikasi → Skema aplikasi**; urutan dipertahankan). Kosong = tanpa tombol **Buka di aplikasi** dan `app_url` `null` |
| `private.post_share_codes` | `code` (10 alfanumerik) ↔ `post_id` (unik), `created_by`, `created_at`. Ikut terhapus bila post dihapus permanen |
| `public.post_share_link(p_post_id)` | Untuk pengguna login. Mengembalikan `{code, url, app_url}`. Error `share_links_disabled` (403) atau `post_not_found` (404) |
| `public.resolve_post_share(p_code)` | Untuk pengguna login. Mengembalikan `post_id`, atau `null` bila post tidak tersedia |
| `public.profile_share_link(p_user_id)` (0217) | Untuk pengguna login. `p_user_id` kosong = profil sendiri. Mengembalikan `{handle, url, app_url}` dan membuka halaman `/u/<handle>` untuk profil itu. Batas `profile_share_link` 120 profil baru per jam. Error `share_links_disabled` (403) atau `profile_not_found` (404, termasuk profil yang saling blokir, staf, tamu, terhapus, atau ter-ban) |
| `public.resolve_profile_share(p_handle)` (0217) | Untuk pengguna login. Mengembalikan `profile_id` (dan mencatat pembukaan lewat aplikasi), atau `null` bila profil tidak tersedia |
| `public.share_profile_preview(p_handle)` (0217) | Khusus `service_role`. `{status, handle, preview, author, bio, follower_count, following_count, post_count, created_at}` |
| `public.share_link_config()` / `public.share_post_preview(p_code)` | Khusus `service_role` (layanan ini) |
| `cs_api.share_links()` / `cs_api.admin_save_share_links(p_config)` | Khusus Super Admin (Hub), divalidasi dan tercatat di audit `setting.share_links` (sebelum/sesudah) |
| `private.post_share_daily` (0212) | Hitungan per `post_id` per hari: `views`, `previews`, `opens`, `app_opens`, `android`, `ios`, `windows`, `mac`. Ikut terhapus bila post dihapus permanen |
| `public.share_link_record_stats(p_rows)` (0212) | Khusus `service_role`. Maks. 5000 baris `{code, views, previews, opens, android, ios, windows, mac}`. Kode tak dikenal diabaikan, nilai negatif dianggap 0 |
| `cs_api.share_link_stats_range(p_from, p_to)` (0215) | Khusus Super Admin. Rentang tanggal maks. 366 hari: total, deret harian, dan 10 post teratas. Tampil di Hub **Komunitas → Analitik → Tautan berbagi** dan mengikuti rentang halaman itu. `cs_api.share_link_stats(p_days)` (0212, 7/30/90 hari) tetap ada |
| `private.profile_share_links` / `private.profile_share_daily` (0217) | Profil yang pernah dibagikan (`profile_id`, `created_by`, `created_at`) dan hitungan harian per profil (kolom sama dengan statistik post). `share_link_record_stats` menerima baris `{handle, …}` selain `{code, …}`, dan `share_link_stats_range` menggabungkan keduanya di total dan deret harian, ditambah `totals.profiles` serta `top_profiles` (10 profil teratas). Cron `profile-share-stats-purge` menghapus data lebih dari 400 hari |
| `share_post_preview` → `quoted` (0216) | `null` untuk post biasa. Untuk kutipan: `{available, author, body (maks. 280), truncated, created_at, image}`, atau `{available: false}` bila post yang dikutip tidak boleh tampil |
| `get_client_config` | Flag `post_links` = tautan aktif dan domain sudah diisi. Library hanya menampilkan menu tautan bila flag ini menyala |

## Konfigurasi

| Variabel | Default | Keterangan |
|---|---|---|
| `PORT` / `OPS_PORT` | `8080` / `9100` | Halaman (lewat Traefik) / ops internal (`/livez`, `/readyz`, `/metrics`) |
| `JWT_SECRET` / `JWT_SECRET_FILE` | wajib | Untuk JWT `service_role` 1 menit ke PostgREST dan Storage |
| `JWT_ISSUER` | `supabase` | |
| `POSTGREST_URL` / `STORAGE_URL` | `http://rest:3000` / `http://storage:5000` | |
| `CONFIG_TTL` | `30s` | Cache pengaturan. Bila database mati, pengaturan lama tetap dipakai sampai 10 menit |
| `PREVIEW_TTL` / `PREVIEW_CACHE_SIZE` | `30s` / `2000` | Cache pratinjau per kode, untuk menahan lonjakan saat tautan viral |
| `IMAGE_WIDTH` | `1200` | Lebar gambar post (200–2400) |
| `MAX_IMAGE_BYTES` | `5242880` | Gambar yang lebih besar dijawab 404 |
| `REQUEST_TIMEOUT` | `10s` | |
| `HEARTBEAT_INTERVAL` / `SHUTDOWN_TIMEOUT` | `30s` / `15s` | Heartbeat `share-link`. Statusnya `degraded` setelah 3 kegagalan database berturut-turut |
| `STATS_INTERVAL` | `30s` | Jeda pengiriman statistik ke database (5s–5m). Juga dikirim sekali saat berhenti |
| `STATS_MAX_CODES` | `20000` | Batas kode yang hitungannya ditahan di memori (100–200000). Kejadian untuk kode baru di atas batas dibuang dan dihitung di `share_link_stats_dropped_total` |
| `LOG_LEVEL` | `info` | |

Gambar diambil paling banyak 16 sekaligus per instance. Replika diatur lewat `SHARE_LINK_REPLICAS` (dev/single) atau `stack.cluster.yml` (2).

## Routing

- **dev**: semua host di port web dev, mis. `http://192.168.0.235:8000/p/<kode>`.
- **single/cluster**: hanya `Host(SHARE_DOMAIN)`. Bila `SHARE_DOMAIN` kosong, dipakai `PROXY_DOMAIN`. Path yang dilayani hanya `/p/` dan dua file `.well-known`. Middleware: `rate-limit`, `body-api`, `hsts`, `security-headers-share` (tanpa CSP, karena layanan memasang CSP sendiri). Sertifikat Let's Encrypt untuk `SHARE_DOMAIN` diambil otomatis lewat TLS-ALPN di port 443.

Isi **Domain tautan** di Hub dengan alamat yang sama, mis. `https://share.perusahaan.co.id`. Di dev, isi dengan `http://192.168.0.235:8000`.

## Metrik

`share_link_requests_total{route,status}` (`page`, `image`, `avatar`, `open`, `download`, `assetlinks`, `apple_app_site_association`, `other`), `share_link_preview_cache_entries`, `share_link_store_consecutive_failures`, `share_link_stats_pending_codes`, `share_link_stats_sent_rows_total`, `share_link_stats_failed_flushes_total`, `share_link_stats_dropped_total`, `share_link_last_heartbeat_timestamp_seconds`.

## Tes

`make test-share-link`, atau di Windows `.\make.ps1 test-share-link`. Tes halaman memeriksa escape, CSP hash yang cocok dengan blok yang dirender, kode/post tidak tersedia (404 tanpa isi), saklar pratinjau, skema tidak valid, cache, database mati (pengaturan lama tetap dipakai, heartbeat `degraded`), gambar (bukan gambar, terlalu besar, redirect tidak diikuti), `assetlinks.json`, dan AASA. Tes database: `supabase/tests/184_post_share_links_test.sql` dan `185_app_identity_test.sql`.
