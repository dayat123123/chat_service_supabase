# API Harga Harian Saham

Panduan untuk tim OLT yang mengirim harga penutupan harian semua saham ke Rendezvous. Data ini dipakai untuk menilai **Jejak ide**: pengguna mencatat pandangan atas satu saham (bullish atau bearish, target, harga batas, jangka), lalu server menilai hasilnya dari harga harian. Tidak ada data nasabah yang dikirim atau dibutuhkan.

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
