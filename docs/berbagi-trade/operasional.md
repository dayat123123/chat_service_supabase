# Operasional Berbagi Trade

Panduan untuk Super Admin, Kepatuhan, dan tim IT. Desain lengkap ada di [rencana.md](rencana.md). Kontrak API untuk tim backend OLT ada di [docs/integration/aktivitas-order.md](../integration/aktivitas-order.md).

## Status saat ini: aktif, bawaan mati (sejak 30 November 2026)

Fitur terpasang lengkap di server dan Hub. Tombol darurat `trade_share.enabled` bawaannya **mati**, jadi aplikasi nasabah belum menampilkan apa pun sampai fitur dinyalakan.

Data order dan trade dikirim **OLT** ke API integrasi kita. Server kita tidak pernah memanggil OLT:

| Arah | Endpoint | Isi |
|---|---|---|
| OLT → kita, sekitar sekali per menit | `GET /integration/v1/orders/accounts` | Daftar `cust_id` trader aktif dan board yang dibagikan. Membawa `If-None-Match`; dijawab `304` bila daftar belum berubah. Setiap panggilan dicatat sebagai tanda OLT masih hidup |
| OLT → kita, per batch | `POST /integration/v1/orders/events` | 1–500 event `order` atau `trade`, boleh gzip. OLT hanya mengirim rekening yang ada di daftar trader |

Server memeriksa ulang setiap event (trader aktif, board, saham dikecualikan, sembunyikan harga/lot), lalu menjalankan aturan status order, jeda, dan pengiriman yang sama seperti sebelumnya. Nomor order dan trade hanya disimpan sebagai hash.

## 1. Pemasangan pertama

1. **Deploy server dan Hub** seperti biasa (`git pull --ff-only`, lalu `make up`). Migrasi `0221` berjalan otomatis dan layanan `integration` 0.5.0 ikut dibangun ulang. Fitur bawaannya mati, jadi tidak ada yang berubah bagi nasabah.
2. **Buat API key untuk OLT** (Super Admin): Hub → **Pengaturan → API Integrasi → Buat API key**. Beri nama (mis. "Aktivitas order OLT"), centang hanya izin **Aktivitas order**, isi IP server pengirim OLT, dan atur batas request per menit **minimal 120** (satu batch per detik ditambah sinkron daftar). Key `oik_…` hanya tampil sekali; serahkan lewat jalur aman.
3. **Serahkan [aktivitas-order.md](../integration/aktivitas-order.md) ke tim OLT.** Yang mereka bangun: tarik daftar trader tiap ±60 detik, saring event dengan daftar itu, kumpulkan per batch (≤ 1 detik atau 500 event), kirim dengan gzip, dan kirim ulang dengan jeda bertambah bila gagal. OLT tidak perlu membuka port atau mendaftarkan apa pun di sisi mereka.
4. **Hub → Pengaturan → Akun CS:** beri izin `trade_share.review` (meninjau pengajuan, menangguhkan, mencabut, meninjau penanda) dan/atau `trade_share.manage` (pengaturan, tombol darurat, daftar dikecualikan, ekspor) ke staf Kepatuhan. Super Admin selalu punya keduanya.
5. **Hub → Dokumen hukum:** terbitkan **S&K Berbagi Trade** dan **Pernyataan Risiko Berbagi Trade** setelah disetujui Kepatuhan sekuritas. Draf teks Indonesia dan Inggris ada di [draf-dokumen-hukum.md](draf-dokumen-hukum.md). Tanpa kedua dokumen ini, pengajuan trader dan langganan tidak bisa dilakukan.
6. **Pilot:** biarkan `trade_share.pilot_only` menyala, undang beberapa nasabah dari tab **Daftar**, lalu nyalakan `trade_share.enabled` dari tab **Pengaturan**. Sejak saat itu daftar trader yang ditarik OLT berisi rekening trader aktif; selama fitur mati daftarnya kosong (`enabled: false`) dan OLT tidak mengirim apa pun.
7. **Cek di tab Pemantauan**, kartu **Data dari OLT**: jumlah rekening trader yang disinkronkan, waktu sinkron terakhir, batch terakhir, dan hitungan event hari ini. Di dalam sesi perdagangan, sinkron terakhir seharusnya tidak lebih dari beberapa menit.

## 2. Arti alert

Alert dikirim sentinel dan tampil di **Kesehatan sistem** serta di kartu Data dari OLT.

| Alert | Kapan | Langkah |
|---|---|---|
| `trade_ingest:no_sync` (peringatan) | Fitur menyala, ada trader aktif, di dalam sesi perdagangan (bukan saat istirahat siang), dan OLT tidak memanggil `GET /orders/accounts` lebih dari `health.trade_ingest_sync_minutes` (bawaan 10 menit) | Tanyakan ke tim OLT apakah pengirim berjalan. Pastikan API key belum dicabut, IP OLT masih sama dengan yang didaftarkan, dan layanan `integration` sehat di Kesehatan sistem |
| `trade_ingest:invalid` (peringatan) | Fitur aktif, lebih dari 50 event tidak valid hari ini dan di atas 1% dari total | Format event dari OLT kemungkinan berubah. Minta tim OLT memeriksa `errors` di respons `POST /orders/events` (kode per event ada di aktivitas-order.md bagian 4) |
| `trade_ingest:unfiltered` (peringatan) | Fitur aktif, lebih dari 1.000 event hari ini dibuang karena rekeningnya bukan trader, dan lebih dari separuh total | OLT tidak menyaring dengan daftar trader. Data itu tidak disimpan, tetapi membebani server. Minta OLT menyaring sesuai aktivitas-order.md bagian 2 |

Event yang dijawab `dropped` dalam jumlah kecil itu normal, misalnya tepat setelah trader dicabut dan sebelum OLT menarik daftar baru.

## 3. Mematikan fitur

| Kebutuhan | Langkah |
|---|---|
| Darurat (sementara) | Hub → Berbagi Trade → Pengaturan → matikan `trade_share.enabled`. UI di aplikasi hilang, order yang belum dilaporkan dan pengiriman yang tertunda langsung dibatalkan, server membuang event baru, dan daftar trader untuk OLT menjadi kosong pada sinkron berikutnya |
| Hentikan kiriman OLT sekarang juga | Hub → Pengaturan → API Integrasi → cabut key Berbagi Trade. Panggilan OLT dijawab `401`. Saat dinyalakan lagi, buat key baru dan serahkan ke OLT |
| Jeda satu trader | Hub → Berbagi Trade → Trader → tangguhkan. Rekeningnya keluar dari daftar trader |
| Pensiun permanen | Matikan `trade_share.enabled`, cabut key Berbagi Trade, dan beri tahu tim OLT supaya pengirimnya dimatikan. Data terhapus sendiri setelah masa simpan (`trade_share.retention_days`, bawaan 30 hari) |

## 4. Pemeliharaan otomatis

| Jadwal | Isi |
|---|---|
| `trade-share-tick` setiap 30 detik | Menentukan order selesai atau sebagian, membuat aktivitas, mengirim notifikasi ke pelanggan |
| `trade-share-maintenance` setiap 15 menit | Kedaluwarsakan permintaan langganan, akhiri penangguhan yang lewat batas, segarkan status rekening, hapus data lewat masa simpan, buat penanda pemantauan. Penghitung harian disimpan 400 hari |

## 5. Pengecekan cepat (psql, Super Admin)

Status sinkron dan batch terakhir dari OLT:

```sql
select accounts_version, last_sync_at, last_batch_at,
       now() - last_sync_at as sejak_sinkron, now() - last_batch_at as sejak_batch
from private.trade_ingest_state;
```

Hitungan event hari ini per alasan (`events`, `batches`, `accepted`, `duplicate`, `ignored`, `invalid`, `not_shared`, `board_not_shared`, `stock_excluded`):

```sql
select metric, count
from private.trade_ingest_daily
where day = (now() at time zone 'Asia/Jakarta')::date
order by metric;
```

Alert Berbagi Trade yang sedang aktif:

```sql
select * from private.health_checks_trade_ingest();
```
