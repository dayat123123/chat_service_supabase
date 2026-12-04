# API Harga Saham

Panduan untuk tim OLT yang mengirim harga saham ke Rendezvous. Ada dua kiriman:

- **Harga harian** (bagian 1–4): harga penutupan semua saham setiap hari bursa. Dipakai untuk menilai **Jejak ide**, yaitu pandangan pengguna atas satu saham (bullish atau bearish, target, harga batas, jangka) yang dinilai server dari harga harian.
- **Harga intraday** (bagian 5): cuplikan harga setiap 30 detik selama jam bursa, hanya saham yang berubah. Dipakai untuk **alert harga**, yaitu notifikasi ke nasabah saat harga saham menyentuh angka yang dia pasang.

Tidak ada data nasabah yang dikirim atau dibutuhkan. Kedua kiriman memakai API key yang sama (izin **Kirim harga harian**, `market_data`).

Alamat di semua contoh: `https://<domain API>` (produksi, selalu https, termasuk bila dipanggil dari jaringan internal). Satu-satunya pengecualian adalah server dev kantor: `http://192.168.0.235:8000`.

| | |
|---|---|
| Endpoint | `POST /integration/v1/market/daily-prices` |
| Autentikasi | `Authorization: Bearer oik_…` (API key dengan izin **Kirim harga harian**, `market_data`) |
| Isi | JSON `{"prices": [ … ]}`, 1–1.000 baris per request |
| Kapan | Setiap hari bursa setelah penutupan, misalnya pukul 16.30–17.00 WIB. Satu kali riwayat 1 tahun ke belakang di awal |
| Kontrak mesin | [integrasi.openapi.yaml](../api/integrasi.openapi.yaml), tag **Harga harian** |
| Tersedia sejak | Server migrasi `0218`, layanan `integration` 0.4.0 |

## 1. Mulai cepat

1. **Buat API key.** Super Admin membuka Hub, **Pengaturan → API Integrasi → Buat API key**, memberi nama (misalnya "Harga harian OLT"), mencentang hanya **Kirim harga harian**, dan sebaiknya mengisi IP server pengirim. Key berawalan `oik_` hanya ditampilkan sekali.
2. **Kirim harga:**

   ```bash
   curl -sS -X POST "https://<domain API>/integration/v1/market/daily-prices" \
     -H "Authorization: Bearer $MARKET_KEY" \
     -H "Content-Type: application/json" \
     -d '{"prices": [
       {"code": "BBCA", "date": "2026-11-27", "open": 9950, "high": 10050, "low": 9900, "close": 10000, "volume": 48210000},
       {"code": "GOTO", "date": "2026-11-27", "open": 64, "high": 66, "low": 63, "close": 65, "volume": 1250000000, "special_board": false},
       {"code": "ABCD", "date": "2026-11-27", "suspended": true}
     ]}'
   ```
3. **Aktifkan fitur.** Setelah data masuk beberapa hari, Super Admin menyalakan **Komunitas → Jejak ide → Pengaturan → Aktifkan jejak ide**. Sebelum aktif, menu pembuat ide tidak tampil di aplikasi.

## 2. Isi baris

| Field | Wajib | Isi |
|---|---|---|
| `code` | ya | Kode saham BEI, huruf besar, `^[A-Z][A-Z0-9]{1,11}$` |
| `date` | ya | Tanggal bursa `YYYY-MM-DD` (WIB). Bukan Sabtu/Minggu, tidak di masa depan, maks. 730 hari ke belakang |
| `open`, `high`, `low`, `close` | ya, kecuali `suspended` | Harga dalam rupiah, > 0, `low ≤ open, close ≤ high` |
| `volume` | tidak | Lembar saham, ≥ 0 |
| `suspended` | tidak | `true` bila saham disuspensi hari itu. Harga boleh dikosongkan |
| `special_board` | tidak | `true` bila saham berada di **Papan Pemantauan Khusus**. Saham ini tidak bisa dijadikan ide baru |

Indeks (misalnya `COMPOSITE`) tidak perlu dikirim. Harga **tidak disesuaikan** (unadjusted), sama dengan yang tampil di bursa hari itu.

## 3. Respons

```json
{
  "accepted": 2,
  "rejected": 1,
  "errors": [{"index": 2, "code": "ABCD", "error": "missing_price"}],
  "days": ["2026-11-27"],
  "gaps": 0
}
```

| Field | Isi |
|---|---|
| `accepted` | Baris yang disimpan (baru atau menimpa baris lama untuk kode dan tanggal yang sama) |
| `rejected` | Baris yang ditolak. Baris lain dalam request tetap disimpan |
| `errors` | Maks. 50 baris pertama yang ditolak: `index` (mulai 0), `code`, `error` = `invalid_code`, `invalid_date`, `date_out_of_range`, `weekend`, `missing_price`, `invalid_price`, `invalid_volume`, `duplicate` (kode dan tanggal sama muncul dua kali; yang terakhir dipakai) |
| `days` | Tanggal yang diterima |
| `gaps` | Jumlah lonjakan harga baru yang perlu ditinjau moderator (lihat bagian 4) |

Error tingkat request mengikuti format gateway integrasi: `400 invalid_json`, `400 invalid_batch` (bukan `{"prices": [...]}`, kosong, atau lebih dari 1.000 baris), `401 missing_key`/`invalid_key`, `403 scope_forbidden` (key tanpa `market_data`), `403 ip_not_allowed`, `413 body_too_large` (lebih dari 2 MB), `429 rate_limited`, `503 unavailable`.

## 4. Yang perlu diperhatikan

- **Kirim ulang aman.** Kode dan tanggal yang sama menimpa data lama, jadi koreksi cukup dikirim ulang. Ide yang sudah selesai dinilai tidak dihitung ulang.
- **Satu hari dikirim lengkap.** Kirim semua saham untuk satu tanggal dalam satu atau beberapa request berurutan. Penilaian ide baru memakai hari yang datanya sudah masuk ≥20 menit, jadi pengiriman bertahap beberapa menit tidak masalah.
- **Libur bursa** tidak perlu dikirim. Hari bursa dihitung dari tanggal yang punya data.
- **Lonjakan harga.** Perubahan penutupan ≥45% dari penutupan sebelumnya (di atas batas auto rejection BEI) biasanya berarti stock split, reverse stock split, atau aksi korporasi lain. Server menandainya untuk ditinjau moderator di Hub; ide yang terkena berhenti dinilai sampai ditinjau. Data aksi korporasi tidak dibutuhkan.
- **Riwayat awal.** Untuk awal pemakaian, kirim harga 1 tahun terakhir (sekitar 240 hari bursa × jumlah saham) dalam beberapa request berisi ≤1.000 baris.

## 5. Harga intraday untuk alert harga: `POST /integration/v1/market/quotes`

Nasabah bisa memasang alert di aplikasi, misalnya "kabari saya kalau BBCA ≥ 10.000", "BBCA naik atau turun 5% hari ini", atau "BBCA bergerak 10% dari harga beli saya". Server Rendezvous mencocokkan alert itu setiap ada kiriman harga intraday, lalu mengirim push dan notifikasi di aplikasi. OLT cukup mengirim harga; daftar alert dan aturannya ada di server Rendezvous.

| | |
|---|---|
| Endpoint | `POST /integration/v1/market/quotes` |
| Autentikasi | API key yang sama dengan harga harian (izin **Kirim harga harian**, `market_data`) |
| Isi | JSON `{"as_of": "...", "quotes": [ … ]}`, 0–1.000 baris per request |
| Kapan | **Setiap 30 detik selama sesi perdagangan.** Saat istirahat siang boleh berhenti. Hanya saham yang berubah sejak kiriman sebelumnya |
| Tersedia sejak | Server migrasi `0223`, layanan `integration` 0.6.0 |

### 5.1 Contoh

```bash
curl -sS -X POST "https://<domain API>/integration/v1/market/quotes" \
  -H "Authorization: Bearer $MARKET_KEY" \
  -H "Content-Type: application/json" \
  -d '{"as_of": "2026-12-01T09:15:30+07:00", "quotes": [
    {"code": "BBCA", "last": 9175, "high": 9200, "low": 9100, "prev_close": 9150, "volume": 12345600},
    {"code": "GOTO", "last": 66, "high": 67, "low": 64, "prev_close": 65, "volume": 980000000},
    {"code": "ABCD", "suspended": true}
  ]}'
```

```json
{"received": 3, "accepted": 3, "ignored": 0, "rejected": 0, "errors": [], "triggered": 2}
```

### 5.2 Isi kiriman

| Field | Wajib | Isi |
|---|---|---|
| `as_of` | ya | Waktu cuplikan di OLT dengan zona waktu, misalnya `2026-12-01T09:15:30+07:00`. Harus dalam 24 jam terakhir dan tidak lebih dari 5 menit di depan jam server |
| `quotes[].code` | ya | Kode saham BEI, huruf besar |
| `quotes[].last` | ya, kecuali `suspended` | Harga terakhir, rupiah |
| `quotes[].high`, `quotes[].low` | ya, kecuali `suspended` | **Tertinggi dan terendah hari itu**, bukan sejak kiriman sebelumnya. `low ≤ last ≤ high` |
| `quotes[].prev_close` | disarankan | Harga penutupan sebelumnya yang dipakai bursa sebagai acuan hari itu. Dipakai untuk alert "naik/turun N% hari ini". Bila kosong, server memakai penutupan harian terakhir yang tersimpan |
| `quotes[].volume` | tidak | Lembar saham, ≥ 0 |
| `quotes[].suspended` | tidak | `true` bila saham disuspensi. Harga boleh dikosongkan; alert saham itu ditahan |

Aturan pengiriman:

1. **Kirim setiap 30 detik, walau tidak ada yang berubah.** Kirim `{"as_of": "...", "quotes": []}`. Tanpa ini server tidak bisa membedakan pasar yang sepi dengan pengirim yang mati. Bila tidak ada kiriman lebih dari 3 menit (bisa diatur) di dalam sesi perdagangan, Kesehatan sistem di Hub memberi alert `market_quotes:stale`. Hitungan 3 menit dimulai dari kiriman terakhir atau dari jam mulai sesi, mana yang lebih akhir. Saat istirahat, di luar sesi, dan pada hari libur tidak ada alert. Jadwal sesi diatur Super Admin di Hub, **Pengaturan → Jam layanan, bursa & libur** (bawaan Senin–Kamis 09.00–12.00 dan 13.30–16.00, Jumat 08.45–11.30 dan 14.00–16.00 WIB).
2. **Kiriman pertama setelah pembukaan berisi semua saham.** Setelah itu cukup saham yang `last`, `high`, `low`, atau `volume`-nya berubah.
3. **`high` dan `low` kumulatif untuk hari itu.** Harga bisa menyentuh target lalu turun lagi dalam 30 detik. Dari `high` yang naik, server tahu target sempat tersentuh. Karena kumulatif, batch yang gagal terkirim tidak membuat alert terlewat; batch berikutnya tetap benar.
4. **Kirim ulang aman.** Baris dengan `as_of` yang sama atau lebih lama dari data tersimpan diabaikan (`ignored`). Bila request gagal karena jaringan, `429`, atau `5xx`, kirim ulang batch yang sama. Tidak perlu antrean panjang: kalau tertinggal, kirim saja cuplikan terbaru.
5. **Harga tidak disesuaikan**, sama seperti harga harian. Saat ada aksi korporasi (stock split, reverse split), `prev_close` hari itu berbeda jauh dari penutupan kemarin. Server mengenalinya (selisih ≥ ambang lonjakan Jejak ide, bawaan 45%) dan membatalkan alert lama saham itu, lalu memberi tahu nasabahnya, supaya tidak ada alert palsu.

### 5.3 Respons

| Field | Isi |
|---|---|
| `received` | Jumlah baris di batch |
| `accepted` | Baris yang disimpan |
| `ignored` | Baris valid yang tidak lebih baru dari data tersimpan |
| `rejected` | Baris tidak valid. Baris lain tetap disimpan |
| `errors` | Maks. 50 baris pertama yang ditolak: `index` (mulai 0), `code`, `error` = `not_object`, `invalid_code`, `missing_price`, `invalid_price`, `invalid_volume`, `duplicate` (kode sama muncul dua kali; yang terakhir dipakai) |
| `triggered` | Jumlah alert nasabah yang terpicu oleh batch ini |

Error tingkat request: `400 invalid_batch` (bukan objek, `quotes` bukan array, atau lebih dari 1.000 baris), `400 invalid_as_of`, `400 as_of_out_of_range`, `401 missing_key`/`invalid_key`, `403 scope_forbidden`, `403 ip_not_allowed`, `413 body_too_large`, `429 rate_limited`, `503 unavailable`. Dua request per menit jauh di bawah batas bawaan key.

### 5.4 Yang terjadi di server

- Alert dinilai hanya dari harga yang terjadi **setelah** alert dipasang. Saat dipasang di tengah hari, tertinggi dan terendah hari itu dicatat sebagai batas awal, jadi harga pagi tidak memicu alert yang baru dipasang siang.
- Setiap alert terpicu sekali lalu selesai. Notifikasinya mengikuti preferensi **Pasar** nasabah dan jam tenang, dengan masa berlaku push 1 jam.
- Saham yang sedang ditinjau karena lonjakan harga (Jejak ide) dan saham yang dikecualikan Super Admin tidak dinilai.
- Super Admin menyalakan fitur dan mengatur batasnya di Hub, **Komunitas → Alert harga**. Halaman yang sama menampilkan status kiriman intraday hari ini.
