# image-signals

Pemeriksa sinyal gambar untuk postingan dan chat: membaca **teks di dalam gambar** (OCR dengan Tesseract), **QR code** (ZBar `zbarimg`), dan menghitung **perceptual hash** (dHash 64-bit) untuk mengenali gambar berulang dan gambar yang pernah dihapus moderator. Layanan ini hanya mengekstrak sinyal. Keputusan menahan gambar ada di database (`media_signals_report`, migrasi `0220`) yang mencocokkan teks/QR dengan aturan kata terlarang dan kebijakan konten yang sama dengan postingan.

Semuanya gratis, open source, dan berjalan di server sendiri: tidak ada API berbayar, tidak ada model yang diunduh saat jalan, dan tidak ada koneksi ke luar selain PostgREST dan Storage milik stack ini. Container hanya tersambung ke jaringan `app` (tanpa `egress`).

## Alur

1. Trigger `_70_media_signals_enqueue` di `storage.objects` (migrasi `0220`) membuat job di `private.media_signal_jobs` setiap ada objek baru di bucket `attachments` dengan path `posts/<uid>/...` atau `rooms/<room>/<uid>/...`. Room `support` (chat CS) dilewati. Bila `media.signals.enabled` mati, tidak ada job baru.
2. Worker memanggil `media_signals_claim` (`p_limit` = `CLAIM_LIMIT`, lease `LEASE`). Percobaan dihitung saat claim. Balasannya berisi job dan konfigurasi saat ini (`ocr`, `qr`, dst.).
3. Per job (paralel sampai `CONCURRENCY`):
   1. Unduh objek dengan JWT service-role dari `GET {STORAGE_URL}/object/authenticated/attachments/<path>`, maksimal `MAX_IMAGE_BYTES` (10 MiB). Objek hilang (404/400) → `not_found`.
   2. Decode JPEG, PNG, GIF (frame pertama), dan WebP (termasuk frame pertama WebP animasi). Gambar di atas 40 MP atau sisi > 10000 px, berkas > 10 MiB, atau berkas yang tidak bisa di-decode → `not_image`.
   3. Ubah ke grayscale (bagian transparan dianggap putih) lalu hitung dHash: area-average ke 9×8, bit = piksel kiri > piksel kanan, urut baris, bit paling signifikan dulu, 16 karakter heksa huruf kecil. Hash **selalu** dihitung, juga saat OCR/QR dimatikan.
   4. Simpan satu PNG grayscale di folder sementara privat (`0700`, satu folder per job, dihapus setelah job selesai): sisi terpanjang dikecilkan ke ≤ 2500 px; bila sisi terpanjang < 1000 px, gambar diperbesar 2× (membantu Tesseract membaca screenshot kecil).
   5. QR (bila `config.qr`): `zbarimg --quiet --raw -Sdisable -Sqrcode.enable <png>`, batas waktu `QR_TIMEOUT`. Exit code 4 berarti tidak ada QR (bukan error). Setiap baris keluaran dianggap satu payload: di-trim, baris kosong dibuang, maksimal 10 payload, masing-masing ≤ 1000 karakter.
   6. OCR (bila `config.ocr`): `tesseract <png> stdout -l ind+eng --psm 3` dengan `OMP_THREAD_LIMIT=1`, batas waktu `OCR_TIMEOUT`. Spasi dirapikan (spasi ganda jadi satu, baris kosong beruntun jadi satu), karakter kontrol dan UTF-8 rusak dibuang, maksimal 4000 karakter.
   7. Lapor lewat `media_signals_report` dengan `{"phash", "text", "qr", "error": null}`, atau hanya `{"error": "<kode>"}` bila gagal.
4. Database mengevaluasi sinyal (daftar hash terblokir, QR dan teks lewat `policy_eval`, gambar sama dari banyak akun dalam `duplicate_hours`). Bila ada alasan, gambar masuk antrean tinjauan `private.media_reviews` dengan model `image-signals@1`.

Proses CLI dijalankan dengan environment minimal (`PATH`, `HOME` dan `TMPDIR` ke folder job, `LC_ALL=C.UTF-8`, `OMP_THREAD_LIMIT=1`, `MAGICK_THREAD_LIMIT=1`), jadi secret di environment layanan tidak ikut terbawa. Keluaran dibatasi 1 MiB. Saat batas waktu habis, proses di-kill.

### Kode error

| Kode | Arti | Perlakuan di database |
|---|---|---|
| `not_found` | Objek tidak ada di Storage (sudah dihapus) | Final (`failed`) |
| `not_image` | Bukan gambar yang bisa dibaca, > 40 MP / > 10000 px, atau > 10 MiB | Final (`failed`) |
| `download_failed` | Storage error atau tidak bisa dihubungi | Diulang dengan backoff (30 dtk × 2^percobaan), maksimal 3 percobaan |
| `timeout` | Unduhan, `zbarimg`, atau `tesseract` melewati batas waktu | Diulang |
| `qr_failed`, `ocr_failed` | `zbarimg`/`tesseract` keluar dengan error | Diulang |
| `temp_failed` | Folder/berkas sementara tidak bisa dibuat (tmpfs penuh?) | Diulang |

Pada **percobaan ke-3** (percobaan terakhir), kegagalan OCR atau QR tidak lagi menggagalkan job: gambar dilaporkan dengan hash dan keluaran alat yang berhasil saja (teks kosong atau QR kosong). Dengan begitu daftar hash terblokir dan deteksi gambar berulang tetap jalan untuk gambar yang selalu membuat Tesseract timeout. Kejadian ini dicatat di log level `WARN` (tanpa isi).

### Shutdown dan lease

SIGTERM menghentikan claim baru. Gambar yang sedang diproses diselesaikan dan dilaporkan sampai `SHUTDOWN_TIMEOUT` (45 dtk; `stop_grace_period` compose 60 dtk). Lewat dari itu, proses dibatalkan tanpa laporan dan job kembali ke antrean saat lease habis. Job yang sudah di-claim tetapi tidak sempat dimulai sebelum `LEASE − (2 × REQUEST_TIMEOUT + QR_TIMEOUT + OCR_TIMEOUT + 15 dtk)` juga dilepas ke lease. Konfigurasi menolak `LEASE` yang lebih pendek dari anggaran satu job itu.

Saat antrean kosong, interval claim mulai dari `POLL_INTERVAL` lalu berlipat dua sampai 15 dtk. Setelah ada pekerjaan, interval kembali ke `POLL_INTERVAL`. Bila claim penuh (`CLAIM_LIMIT` job), worker langsung claim lagi.

## Tinjauan di Hub

Gambar yang ditahan muncul di **Komunitas → Moderasi → gambar** bersama gambar yang ditahan klasifikasi NSFW. Kolom `signals` di tinjauan berisi cuplikan teks (500 karakter), payload QR (300 karakter) dan kategorinya, jumlah akun untuk gambar berulang, atau id tinjauan asal untuk hash terblokir. Saat moderator menghapus gambar (`status = 'removed'`), hash-nya masuk `private.media_hash_blocklist`, sehingga salinan yang diunggah ulang (di-resize, dikompres ulang) ikut tertahan (jarak Hamming ≤ 3).

Saklar `enabled`, `ocr`, `qr`, `duplicates`, `blocklist`, `duplicate_accounts`, dan `duplicate_hours` diatur di Hub (Kepatuhan, `compliance_set_media_signals`, tercatat di audit). Worker membaca konfigurasi dari setiap balasan claim, jadi perubahan berlaku pada claim berikutnya tanpa restart. Bila `enabled` dimatikan saat masih ada job di antrean, job itu tetap diproses tetapi hanya hash yang dihitung.

## Konfigurasi

| Env | Default | Keterangan |
|---|---|---|
| `PORT` | `8080` | Endpoint ops (`/livez`, `/readyz`, `/metrics`) |
| `LOG_LEVEL` | `info` | `debug` menampilkan satu baris per gambar (tanpa isi) |
| `JWT_SECRET` / `JWT_SECRET_FILE` | wajib | Untuk JWT service-role (≥ 32 karakter) |
| `JWT_ISSUER` | `supabase` | |
| `POSTGREST_URL` | `http://rest:3000` | |
| `STORAGE_URL` | `http://storage:5000` | |
| `INSTANCE_ID` | `<hostname>-<acak>` | Nama di claim dan heartbeat (≤ 100 karakter) |
| `CONCURRENCY` | `2` | Gambar yang diproses paralel (1–16). Compose: `IMAGE_SIGNALS_CONCURRENCY` |
| `CLAIM_LIMIT` | = `CONCURRENCY` | Job per claim (1–50) |
| `LEASE` | `2m` | Lease per claim (30 dtk–15 mnt), minimal anggaran satu job |
| `POLL_INTERVAL` | `2s` | Jeda claim saat antrean kosong (berlipat sampai 15 dtk) |
| `REQUEST_TIMEOUT` | `15s` | Batas waktu unduh dan setiap panggilan RPC |
| `QR_TIMEOUT` | `10s` | Batas waktu `zbarimg` |
| `OCR_TIMEOUT` | `20s` | Batas waktu `tesseract` |
| `HEARTBEAT_INTERVAL` | `30s` | `service_heartbeat` (layanan `image-signals`) |
| `SHUTDOWN_TIMEOUT` | `45s` | Waktu menyelesaikan gambar yang sedang diproses saat berhenti |
| `MAX_IMAGE_BYTES` | `10485760` | Batas unduhan (1–50 MiB) |
| `TEMP_DIR` | `/tmp` | Induk folder job (compose: tmpfs 64 MiB) |
| `TESSERACT_BIN` / `ZBARIMG_BIN` | `tesseract` / `zbarimg` | |
| `OCR_LANGUAGES` | `ind+eng` | Diperiksa saat start lewat `tesseract --list-langs`. Bila bahasa atau alat tidak ada, layanan berhenti dengan error |

## Apa yang dicatat di log

Log (bahasa Inggris, JSON) **tidak pernah** memuat teks OCR, payload QR, path objek, atau id pengguna, karena bisa berisi data pribadi (nomor rekening, nomor HP, tautan pembayaran). Yang dicatat: id job, nomor percobaan, status dari database, kode error, ukuran berkas, lebar/tinggi, jumlah QR, jumlah karakter teks, durasi per tahap, serta alasan penahanan (`text`, `qr`, `duplicate`, `blocklisted`). Stderr `tesseract`/`zbarimg` dibuang.

Teks dan QR hanya disimpan di database (`private.media_signals`, dihapus otomatis setelah 30 hari oleh cron `media-signals-purge`; job selesai dihapus setelah 7 hari).

## Endpoint, heartbeat, dan metrik

- `GET /livez`: proses hidup (dipakai `healthcheck` dan sentinel).
- `GET /readyz`: PostgREST dan Storage bisa dihubungi.
- `GET /metrics` (Prometheus): `image_signals_jobs_total{result}`, `image_signals_errors_total{code}`, `image_signals_held_total`, `image_signals_reasons_total{reason}`, `image_signals_stage_duration_seconds{stage=download|decode|qr|ocr}`, `image_signals_download_bytes_total`, `image_signals_claim_errors_total`, `image_signals_report_errors_total`, `image_signals_inflight`, `image_signals_concurrency`, `image_signals_last_claim_timestamp_seconds`, `image_signals_last_heartbeat_timestamp_seconds`.
- Heartbeat `degraded` bila claim gagal 3× berturut-turut atau `tesseract`/`zbarimg` gagal 3× berturut-turut (timeout tidak dihitung). Kesehatan sistem di Hub menampilkannya sebagai "Teks, QR & gambar berulang".

## Operasional

- **Biaya CPU**: OCR adalah bagian termahal. Pada uji lokal, screenshot 1400×500 butuh sekitar 0,4 dtk OCR dan 20 ms QR di satu core; foto besar yang dikecilkan ke 2500 px bisa 2–5 dtk. Setiap Tesseract memakai satu thread (`OMP_THREAD_LIMIT=1`), jadi `CONCURRENCY` ≈ jumlah core yang boleh dipakai.
- **Skala**: naikkan `IMAGE_SIGNALS_CONCURRENCY` bersama `IMAGE_SIGNALS_CPUS` (limit CPU compose, bawaan 1), atau tambah replika (cluster: `replicas` di `stack.cluster.yml`). Claim memakai `FOR UPDATE SKIP LOCKED`, jadi banyak replika aman. Antrean dan job gagal 24 jam terakhir terlihat di Hub (`media_signals_view`).
- **Memori**: limit compose 768 MiB. Gambar 40 MP butuh ±160 MiB saat di-decode ditambah 40 MiB grayscale per job. Dengan `CONCURRENCY` di atas 3, naikkan limit memori juga.
- **Image**: build stage `golang:1.27.3-alpine3.24` (biner statis), runtime `debian:trixie-slim` (di-pin digest) dengan paket `tesseract-ocr`, `tesseract-ocr-ind`, `tesseract-ocr-eng`, `zbar-tools`, `ca-certificates` saja (`--no-install-recommends`), berjalan sebagai uid 65532. `zbar-tools` menarik pustaka ImageMagick (`libmagickcore`) sebagai dependensi wajib untuk membaca PNG. Pembaruan keamanan datang dari rebuild image dengan digest Debian yang baru.
- **Debug**: `docker compose exec image-signals tesseract --list-langs` dan `zbarimg --version`. `LOG_LEVEL=debug` menampilkan durasi per tahap per gambar.

## Lisensi

| Komponen | Lisensi | Cara pakai |
|---|---|---|
| Tesseract OCR 5 (`tesseract-ocr`, `libtesseract5`) | Apache-2.0 | Dipanggil sebagai proses terpisah |
| Data bahasa `ind`, `eng`, `osd` (`tesseract-ocr-*`, tessdata) | Apache-2.0 | Berkas data di image |
| Leptonica | BSD-2-Clause | Pustaka Tesseract |
| ZBar (`zbar-tools`, `libzbar0`) | LGPL-2.1-or-later | Dipanggil sebagai proses terpisah (`zbarimg`), tidak di-link ke biner Go |
| ImageMagick (dependensi `zbarimg`) | ImageMagick License (Apache-2.0 style) | Pustaka `zbarimg` |
| `golang.org/x/image` (decoder WebP) | BSD-3-Clause | Di-link ke biner Go |

Semua berasal dari repositori resmi Debian stable dan Go, tanpa layanan pihak ketiga.

## Tes

```sh
make test-image-signals        # atau: .\make.ps1 test-image-signals
```

Tes unit memakai runner palsu untuk `tesseract`/`zbarimg` (argumen, environment, exit code 4, timeout), server HTTP palsu untuk PostgREST/Storage, dan gambar sintetis untuk dHash: salinan yang di-resize, diregangkan, dan dikompres ulang (JPEG q40–q95) harus berjarak Hamming ≤ 3, sedangkan gambar lain ≥ 16. Tes worker mencakup paralelisme, shutdown yang menyelesaikan gambar di tengah proses, batas waktu shutdown, folder sementara yang selalu dibersihkan, dan log yang tidak memuat teks/QR/path.
