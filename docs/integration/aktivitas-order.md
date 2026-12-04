# API Aktivitas Order (order dan trade dari OLT)

Panduan untuk tim backend OLT yang mengirim aktivitas order nasabah **trader** ke Rendezvous: setiap perubahan status order (order baru, amend, withdraw, ditolak, match sebagian, match penuh) dan setiap kejadian match. Saat ini data dipakai fitur **Berbagi Trade**, dan riwayatnya disimpan untuk fitur berikutnya. Di aplikasi, trader yang disetujui Kepatuhan bisa diikuti nasabah lain. Pengikut melihat order trader yang sudah match setelah jeda (minimal 15 menit), dengan harga dan lot yang boleh disembunyikan trader. Semua aturan itu dijalankan server Rendezvous. OLT cukup mengirim data mentah order dan trade, dan **hanya untuk rekening yang ada di daftar trader**.

| | |
|---|---|
| Daftar trader | `GET /integration/v1/orders/accounts`, dipanggil di latar sekitar sekali per menit |
| Kirim event | `POST /integration/v1/orders/events`, batch 1–500 event, boleh gzip |
| Autentikasi | `Authorization: Bearer oik_…` (API key dengan izin **Aktivitas order**, `order_events`) |
| Kontrak mesin | [integrasi.openapi.yaml](../api/integrasi.openapi.yaml), tag **Aktivitas order** |
| Tersedia sejak | Server migrasi `0221`, layanan `integration` 0.5.0 |

Server Rendezvous **tidak pernah memanggil OLT**. Semua koneksi dibuka dari OLT.

Alamat di semua contoh: `https://<domain API>` (produksi, selalu https, termasuk bila dipanggil dari jaringan internal). Satu-satunya pengecualian adalah server dev kantor: `http://192.168.0.235:8000`.

```
OLT order engine ──(status order berubah / trade match)──▶ pengirim OLT
                                                              │ cek cust_id di daftar trader (memori)
                                                              │ kumpulkan ≤ 1 detik atau 500 event
                                                              ▼
                                         POST /integration/v1/orders/events (gzip)
pengirim OLT ──(tiap ±60 detik, If-None-Match)──▶ GET /integration/v1/orders/accounts ──▶ 304 / daftar baru
```

## 1. Mulai cepat

1. **Buat API key.** Super Admin membuka Hub, **Pengaturan → API Integrasi → Buat API key**, memberi nama (misalnya "Aktivitas order OLT"), mencentang hanya **Aktivitas order**, mengisi IP server pengirim, dan mengatur batas request per menit **minimal 120** (satu batch per detik ditambah sinkron daftar). Key berawalan `oik_` hanya ditampilkan sekali.
2. **Ambil daftar trader:**

   ```bash
   curl -sS -i "https://<domain API>/integration/v1/orders/accounts" \
     -H "Authorization: Bearer $TRADE_KEY"
   ```

   ```
   HTTP/1.1 200 OK
   ETag: "42"

   {"version": 42, "changed": true, "enabled": true, "boards": ["RG"], "accounts": ["A1234", "B5678"]}
   ```

   Panggilan berikutnya membawa versi tadi. Bila daftar belum berubah, jawabannya `304` tanpa body:

   ```bash
   curl -sS -i "https://<domain API>/integration/v1/orders/accounts" \
     -H "Authorization: Bearer $TRADE_KEY" -H 'If-None-Match: "42"'
   ```

3. **Kirim event** milik rekening di daftar itu:

   ```bash
   printf '%s' '{"events": [
     {"type": "order", "cust_id": "A1234", "order_id": "20261130-000123", "order_date": "2026-11-30",
      "stock": "BBCA", "side": "buy", "board": "RG", "status": "open", "price": 9150,
      "order_shares": 2500, "remain_shares": 1500, "traded_shares": 1000},
     {"type": "trade", "cust_id": "A1234", "order_id": "20261130-000123", "trade_id": "884120",
      "stock": "BBCA", "side": "buy", "board": "RG", "price": 9150, "shares": 1000,
      "traded_at": "2026-11-30T09:15:02+07:00"}
   ]}' | gzip | curl -sS -X POST "https://<domain API>/integration/v1/orders/events" \
     -H "Authorization: Bearer $TRADE_KEY" \
     -H "Content-Type: application/json" -H "Content-Encoding: gzip" --data-binary @-
   ```

   ```json
   {"received": 2, "accepted": 2, "duplicate": 0, "ignored": 0, "dropped": 0, "invalid": 0, "errors": []}
   ```

4. **Nyalakan fitur.** Kepatuhan atau Super Admin menyalakan Berbagi Trade di Hub. Selama fitur mati, `accounts` kosong dan `enabled` bernilai `false`, jadi pengirim OLT tidak mengirim apa pun.

## 2. Cara kerja pengirim di OLT

Saran implementasi (bahasa dan framework bebas):

1. **Daftar trader di memori.** Satu thread latar memanggil `GET /orders/accounts` setiap ±60 detik dengan `If-None-Match` dari `ETag` terakhir. Jawaban `200` mengganti isi daftar (`accounts`) dan board (`boards`); `304` berarti tetap. Bila panggilan gagal (jaringan, `503`, `429`), **tetap pakai daftar terakhir** dan coba lagi di putaran berikutnya. Saat proses baru mulai dan belum pernah berhasil mengambil daftar, jangan kirim apa pun.
2. **Saring sebelum mengirim.** Saat status order berubah atau ada trade match, kirim event hanya bila `cust_id` ada di daftar **dan** `board` ada di `boards`. Pemeriksaan ini cukup di memori dan tidak memperlambat jalur order.
3. **Kumpulkan per batch.** Masukkan event ke antrean, lalu kirim setiap 1 detik atau setiap terkumpul 500 event, mana yang lebih dulu. Kompres body dengan gzip.
4. **Kirim ulang dengan aman.** Bila request gagal karena jaringan, `429`, atau `5xx`, kirim ulang batch yang sama dengan jeda bertambah (mis. 1, 2, 4, 8 detik, maks. 60 detik); hormati header `Retry-After`. Server mengenali event yang sudah pernah diterima, jadi pengiriman ulang tidak membuat data ganda. Batasi antrean (mis. 100.000 event); bila penuh, buang event paling lama dan catat di log OLT.
5. **Jangan kirim ulang** batch yang dijawab `400`, `401`, atau `403`. Itu kesalahan format atau key. Catat lalu perbaiki.

Urutan event boleh acak, dan event order boleh datang setelah trade-nya. Server menyusun status order sendiri: event yang lebih lama dari status tersimpan diabaikan (`ignored`), volume match tidak pernah turun, dan trade yang sama tidak dihitung dua kali.

## 3. Isi event

Semua event:

| Field | Wajib | Keterangan |
|---|---|---|
| `type` | ya | `order` atau `trade` |
| `cust_id` | ya | Kode nasabah, sama dengan di token sosial. Huruf, angka, `.` `_` `-`, maks. 32. Huruf kecil disamakan dengan huruf besar |
| `order_id` | ya | Nomor order OLT, maks. 64 karakter. Angka juga diterima. **Harus unik per nasabah.** Bila nomor order OLT berulang setiap hari, gabungkan dengan tanggal (mis. `20261130-000123`) |
| `stock` | ya | Kode saham, mis. `BBCA` |
| `side` | ya | `buy` atau `sell` |
| `board` | ya | `RG`, `NG`, `TN`, … |
| `price` | tidak | Rupiah, bilangan bulat. Event `order`: harga order. Event `trade`: harga match |

Event `order`, dikirim setiap status atau volume order berubah (order baru, amend, withdraw, match sebagian, match penuh, ditolak):

| Field | Wajib | Keterangan |
|---|---|---|
| `status` | ya | `open`, `matched`, `amending`, `amended`, `withdrawing`, `withdrawn`, `rejected`. Dari kode OLT: 0 `rejected`, 1 `open`, 2 `matched`, 3 `amending`, 4 `withdrawing`, 5 `withdrawn`, 6 `amended` |
| `order_shares` | ya | Volume order dalam **lembar** |
| `remain_shares` | ya | Sisa yang belum match, lembar |
| `traded_shares` | ya | Total yang sudah match sejauh ini, lembar (kumulatif) |
| `order_date` | tidak | Tanggal order WIB, `YYYY-MM-DD` |
| `event_at` | tidak, disarankan | Waktu perubahan status ini di OLT, dengan zona waktu (mis. `2026-11-30T09:01:02+07:00`). Disimpan di riwayat order |

Order yang match sebagian tetap berstatus `open` dengan `traded_shares` naik; `matched` dipakai saat order penuh atau sesuai status OLT.

Event `trade`, satu per kejadian match:

| Field | Wajib | Keterangan |
|---|---|---|
| `trade_id` | ya | Nomor trade bursa. Unik per hari |
| `shares` | ya | Volume match kejadian ini, lembar, minimal 1 |
| `traded_at` | ya | Waktu match dengan zona waktu, mis. `2026-11-30T09:15:02+07:00` |

Lot dihitung server dari lembar (bawaan 100 lembar per lot).

## 4. Respons

| Field | Arti |
|---|---|
| `received` | Jumlah event di batch |
| `accepted` | Disimpan atau memperbarui order |
| `duplicate` | Sudah pernah diterima (kirim ulang) |
| `ignored` | Lebih lama dari status yang sudah tersimpan |
| `dropped` | Bukan trader aktif, board tidak dibagikan, atau saham sedang dikecualikan Kepatuhan. Bukan error; biasanya karena daftar di OLT belum diperbarui. Datanya tidak disimpan |
| `invalid` | Event tidak valid |
| `errors` | `[{"index": 3, "error": "invalid_status"}]` untuk tiap event tidak valid (indeks mulai 0) |

Kode `error` per event: `not_object`, `invalid_type`, `invalid_cust_id`, `invalid_order_id`, `invalid_trade_id`, `invalid_traded_at`, `invalid_event_at`, `invalid_stock`, `invalid_side`, `invalid_board`, `invalid_price`, `invalid_status`, `invalid_volume`, `invalid_shares`, `invalid_value`.

Error untuk seluruh request (body `{"error": "...", "message": "..."}`):

| HTTP | `error` | Tindakan |
|---|---|---|
| 400 | `invalid_json`, `invalid_batch`, `invalid_events`, `invalid_encoding` | Perbaiki format. Jangan kirim ulang apa adanya |
| 401 | `missing_key`, `invalid_key` | Periksa key |
| 403 | `scope_forbidden`, `ip_not_allowed` | Key belum punya izin Aktivitas order, atau IP pengirim belum diizinkan |
| 413 | `body_too_large` | Body (setelah gzip dibuka) lebih dari 2 MB. Kecilkan batch |
| 415 | `unsupported_encoding` | `Content-Encoding` hanya boleh `gzip` |
| 429 | `rate_limited` | Tunggu sesuai `Retry-After` |
| 503 | `unavailable`, `busy` | Coba lagi sesuai `Retry-After` |

## 5. Pemantauan

- Hub, **Berbagi Trade → Pemantauan → Data dari OLT**: jumlah rekening trader yang disinkronkan, waktu sinkron dan batch terakhir, serta hitungan event hari ini (diterima, duplikat, dibuang, tidak valid).
- Alert di Kesehatan sistem (dikirim sentinel):

  | Kunci | Kapan | Yang dicek |
  |---|---|---|
  | `trade_ingest:no_sync` | Fitur aktif, ada trader aktif, di dalam sesi perdagangan, dan OLT tidak memanggil `GET /orders/accounts` lebih dari 10 menit (`health.trade_ingest_sync_minutes`, dihitung paling awal dari jam mulai sesi) | Pengirim OLT berhenti atau key dicabut |
  | `trade_ingest:invalid` | Fitur aktif, lebih dari 50 event tidak valid hari ini dan di atas 1% total | Format event dari OLT berubah |
  | `trade_ingest:unfiltered` | Fitur aktif, lebih dari 1.000 event hari ini dibuang karena bukan trader, dan lebih dari separuh total | OLT tidak menyaring dengan daftar trader |

## 6. Privasi dan retensi

- Kirim hanya order milik `cust_id` di daftar trader. Nasabah lain tidak pernah perlu dikirim.
- Event yang dibuang (`dropped`) tidak disimpan.
- Untuk setiap order trader, server menyimpan kondisi terakhirnya **dan riwayat setiap perubahan** (status, harga, lot order/sisa/match, waktu kejadian dari `event_at`, waktu diterima), termasuk order yang tidak pernah match. Kiriman ulang yang sama persis tidak dicatat dua kali. Riwayat ini bisa dipakai untuk fitur berikutnya dan ikut dalam ekspor data pribadi trader.
- Order beserta riwayatnya disimpan 30 hari (`trade_share.retention_days`), aktivitas yang tampil ke pengikut juga 30 hari.
- Nomor order dan nomor trade tidak disimpan apa adanya: server hanya menyimpan hash-nya untuk mengenali kiriman ulang.

## 7. Mencoba di lingkungan dev

1. Buat key dengan izin **Aktivitas order** di Hub dev.
2. Jadikan satu akun uji trader (alur di aplikasi atau Hub), lalu nyalakan Berbagi Trade.
3. Ambil daftar dengan `curl` di bagian 1, lalu kirim event order dan trade untuk `cust_id` akun itu.
4. Setelah jeda trader lewat (bawaan 15 menit), aktivitas tampil di aplikasi pengikut.
