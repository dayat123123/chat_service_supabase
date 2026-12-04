# Panduan Rendezvous Hub untuk Staf

Panduan pelatihan sebelum rilis untuk staf non-teknis: **CS (agen)**, **Supervisor / Super Admin** bagian operasional CS, **Kepatuhan**, dan **moderator Komunitas**. Nama menu, tab, dan tombol ditulis **tebal**, persis seperti tampil di Hub (bahasa Indonesia).

Bacalah bagian 1 dulu, lalu bagian untuk peran Anda. Bagian 6 (situasi darurat) wajib dibaca semua staf.

## 1. Pendahuluan

### 1.1 Apa itu Rendezvous Hub

Rendezvous Hub (selanjutnya "Hub") adalah aplikasi web internal untuk staf. Dari Hub, staf:

- melayani chat nasabah dari aplikasi OLT lewat **tiket**;
- memantau layanan CS, membuat laporan, dan mengatur Hub;
- mengawasi pengaduan, kasus penipuan, dan kebijakan konten;
- mengelola postingan resmi, notifikasi, dan moderasi komunitas.

Semua tindakan penting tercatat di **Jejak Audit** dan tidak bisa dihapus.

### 1.2 Cara masuk

1. Buka alamat Hub yang diberikan tim IT. Bila tim IT membatasi Hub ke **jaringan kantor** (atau VPN kantor), dari jaringan lain halaman tidak terbuka.
2. Di halaman **Masuk ke Rendezvous Hub**, isi **Email** (email kerja) dan **Password**, lalu klik **Masuk**.
3. **Kode 2FA** (Super Admin, dan peran lain yang diwajibkan Super Admin): setelah password, Hub meminta **Masukkan kode 2FA**.
   - Buka aplikasi authenticator di HP (Google Authenticator, Microsoft Authenticator, atau sejenis).
   - Ketik 6 digit kode untuk Rendezvous Hub, lalu klik **Verifikasi**. Kode berganti setiap 30 detik, jadi pakai kode yang sedang tampil.
4. **Belum pernah mendaftarkan 2FA**: Hub menampilkan **Aktifkan 2FA**.
   - Pindai kode QR dengan aplikasi authenticator. Bila tidak bisa memindai, ketik kunci yang tampil di bawahnya secara manual.
   - Ketik 6 digit kode dari aplikasi, lalu klik **Aktifkan 2FA**. Sejak itu, setiap kali masuk Anda diminta kode.
5. **Login pertama** atau setelah password direset: Hub meminta **Ganti password**.
   - Isi **Password baru** dan **Ulangi password baru**, lalu **Simpan password**.
   - Minimal 12 karakter. Harus berbeda dari password sementara. Jangan pakai ulang password akun lain.
6. Untuk keluar: klik avatar di kanan atas, lalu **Keluar**.

Hal yang perlu diketahui:

- **Lupa password:** minta Super Admin melakukan **Reset password**. Anda mendapat password sementara baru yang wajib diganti saat login berikutnya. Tidak ada reset mandiri lewat email.
- **Keluar otomatis:** bila Hub tidak dipakai beberapa saat (bawaan 30 menit), muncul dialog **Masih di sana?**. Klik **Tetap masuk**, atau Hub keluar otomatis.
- Pesan **Email atau password salah.** berarti salah ketik. Pesan **Terlalu banyak percobaan. Tunggu sebentar.** berarti tunggu sebelum mencoba lagi.
- **Akun terkunci:** setelah 5 kali password salah (bawaan), akun dikunci 15 menit. Hub menampilkan **Akun dikunci sementara…** beserta jam kunci dibuka. Tunggu sampai jam itu, atau minta Super Admin klik **Buka kunci**. Password yang benar pun ditolak selama akun terkunci.
- **HP hilang atau ganti HP:** minta Super Admin lain klik **Reset 2FA** untuk akun Anda. Saat masuk berikutnya, daftarkan 2FA lagi dari HP baru.
- Pesan **Kode 2FA salah atau sudah kedaluwarsa.** berarti kode salah ketik atau sudah berganti. Masukkan kode terbaru. Bila selalu salah, periksa jam HP sudah otomatis (ikuti jaringan).
- Pesan **Akun ini bukan akun CS aktif.** berarti akun Anda nonaktif. Hubungi Super Admin.
- Satu browser boleh membuka beberapa akun berbeda di tab berbeda; masing-masing tab tetap memakai akunnya sendiri.

### 1.3 Peran dan menu

Super Admin memberi setiap akun **peran** dan, bila perlu, **izin tambahan**:

| Peran | Untuk siapa |
|---|---|
| **CS** | Agen yang menangani tiket chat nasabah |
| **Super Admin** | Supervisor / admin operasional CS. Memantau tiket dan CS, tidak membalas nasabah. Mengelola akun staf dan semua pengaturan |
| **Kepatuhan** | Tim kepatuhan: pengaduan, penipuan, audit, kebijakan, dokumen hukum, bukti |
| **Komunitas** | Tim riset/marketing/moderasi yang tidak menangani tiket. Peran ini **tidak dipilih manual**: akun yang hanya diberi **Izin Komunitas** otomatis menjadi staf Komunitas, dan menunya ditentukan izin itu |
| **Fitur & Banner** | Tim produk/marketing yang mengelola fitur sosial, kill switch, versi minimum aplikasi, dan tab Stream (di menu **Komunitas**), serta banner dan popup (menu **Banner & Popup**). Tidak bisa membuka Pengaturan, Dashboard, Laporan, atau tiket |
| **Pusat Bantuan** | Tim yang mengelola isi bantuan untuk nasabah di aplikasi: topik chat CS dan artikel bantuan (FAQ). Tidak bisa membuka Pengaturan, Dashboard, Laporan, atau tiket |

Izin tambahan:

- **Izin Komunitas** (5 izin, bisa diberikan ke peran apa pun) membuka menu **Komunitas**. Lihat bagian 5.
- **Akses Akun Nasabah** (khusus akun berperan CS) membuka menu **Akun Nasabah**. Lihat bagian 2.7.
- **Izin Berbagi Trade** (**Tinjau Berbagi Trade** dan **Kelola Berbagi Trade**, bisa diberikan ke peran apa pun) membuka menu **Berbagi Trade**. Super Admin selalu punya keduanya. Lihat bagian 4.11.

Menu di bar atas mengikuti peran dan izin. Satu akun bisa punya lebih dari satu peran; menunya digabung.

| Menu | CS | Super Admin | Kepatuhan | Komunitas | Fitur & Banner | Pusat Bantuan |
|---|---|---|---|---|---|---|
| **Layanan Nasabah** (tiket) | Ya | Ya, hanya pantau | – | – | – | – |
| **Akun Nasabah** | Bila punya Akses Akun Nasabah | – | – | – | – | – |
| **Pusat Bantuan** | – | Ya | – | – | – | Ya |
| **Komunitas** | Bila punya Izin Komunitas | Ya (tab **Fitur & versi**, **Tab Stream**, **Analitik**; tab lain sesuai Izin Komunitas) | Bila punya Izin Komunitas | Bila punya Izin Komunitas | Ya, hanya tab **Fitur & versi** dan **Tab Stream** | – |
| **Berbagi Trade** | Bila punya Izin Berbagi Trade | Ya | Bila punya Izin Berbagi Trade | Bila punya Izin Berbagi Trade | Bila punya Izin Berbagi Trade | Bila punya Izin Berbagi Trade |
| **Banner & Popup** | – | Ya | – | – | Ya | – |
| **Kepatuhan** ▾: **Ringkasan**, **Kasus**, **Kebijakan konten** (termasuk tab **Kata terlarang**), **Tenggat pengaduan**, **Dokumen hukum**, **Jejak Audit** | – | – | Ya | – | – | – |
| **Bukti** | – | Hanya baca, lewat Ctrl K | Ya | – | – | – |
| **Retensi data** | – | Lewat Ctrl K: menyetujui perubahan, menahan data, dan **Jalankan sekarang** | Ya | – | – | – |
| **Dashboard** | – | Ya | – | – | – | – |
| **Laporan** | – | Ya | – | – | – | – |
| **Pengaturan** | – | Ya | – | – | – | – |

Menu di bilah atas tersusun per bidang dan dipisah garis tipis: layanan nasabah (**Layanan Nasabah**, **Akun Nasabah**, **Pusat Bantuan**), fitur aplikasi (**Komunitas**, **Berbagi Trade**, **Banner & Popup**), **Kepatuhan**, pemantauan (**Dashboard**, **Laporan**), lalu **Pengaturan**. Setiap akun hanya melihat menu yang diizinkan untuknya. **Berbagi Trade** adalah menu sendiri untuk semua peran (alamat `/trade-share`); alamat lama `/compliance/trade-share` dialihkan otomatis.

Akun Kepatuhan yang juga punya menu lain (misalnya Super Admin) melihat menu Kepatuhan sebagai satu menu bertingkat **Kepatuhan ▾** supaya bilah atas tidak terpotong. Isinya dikelompokkan: **Pengaduan nasabah** (Ringkasan, Kasus, Tenggat pengaduan), **Aturan** (Kebijakan konten, Dokumen hukum, Retensi data), dan **Catatan & bukti** (Jejak Audit, Bukti). Akun yang hanya Kepatuhan melihatnya berjajar.

Bila akun tidak punya menu sama sekali, Hub menampilkan **Peran akun ini belum punya menu di web CS. Hubungi Super Admin.**

### 1.4 Tampilan umum

- **Kotak cari di tengah bar atas (Ctrl K):** cari tiket, nasabah, menu, atau perintah. Bagian di dalam menu juga bisa langsung dicari, misalnya **Buka Pengaturan › API Integrasi**, **Buka Komunitas › Riset**, atau **Buka Berbagi Trade › Pemantauan**.
- **Indikator koneksi** di kanan atas: **Terhubung**, **Menyambung ulang…**, atau **Offline**. Bila tidak **Terhubung**, periksa jaringan Anda.
- **Ikon lonceng:** atur **Notifikasi tiket baru** (**Semua tiket**, **Prioritas tinggi saja**, atau **Mati**), **Izinkan notifikasi browser**, dan **Tes suara**.
- **Avatar (menu akun):** **Profil saya**, **Kinerja saya** (khusus staf yang menangani tiket), **Ganti password**, **Tema** (**Terang**, **Gelap**, **Ikuti sistem**), **Kepadatan** (**Nyaman**, **Padat**), **Bahasa**, **Pintasan keyboard**, **Keluar dari semua perangkat**, dan **Keluar**.
  - **Profil saya** (hanya-baca): email login, nama yang dilihat nasabah, kode staf, peran, tim, batas tiket aktif, bahasa layanan, izin Komunitas dan Akun Nasabah, tanggal akun dibuat, dan kapan password terakhir diganti (**Belum tercatat** bila belum pernah diganti lewat Hub sejak fitur ini ada). Untuk mengubah data ini, hubungi Super Admin.
  - **Ganti password:** isi **Password saat ini**, **Password baru**, dan **Ulangi password baru**, lalu **Ganti password**. Aturannya sama dengan ganti password pertama: minimal 12 karakter dan harus berbeda dari password saat ini. Bila password saat ini salah, muncul **Password saat ini salah.** dan Anda tetap masuk. Setelah berhasil, akun ini otomatis keluar di perangkat dan tab lain; tab ini tetap masuk. Penggantian tercatat di Jejak Audit (tanpa isi password).
  - **Keluar dari semua perangkat:** setelah konfirmasi, semua sesi akun ini (perangkat lain dan tab ini) dikeluarkan dan Hub kembali ke halaman masuk. Pakai bila Anda lupa keluar di komputer lain atau curiga akun dipakai orang lain, lalu segera ganti password. Tercatat di Jejak Audit.
  - Kedua aksi di atas hanya memengaruhi **akun Anda sendiri**. Akun lain yang terbuka di tab lain pada browser yang sama tidak ikut keluar. Tab lain yang memakai akun Anda kembali ke halaman masuk dengan pesan sesi berakhir.
- Waktu di Hub memakai **WIB**.

## 2. Untuk CS (agen)

### 2.1 Aturan penting

> **Jangan pernah meminta OTP, PIN, password, CVV, atau nomor kartu nasabah.** Hub menahan pesan seperti itu dengan peringatan **CS tidak boleh meminta OTP, PIN, password, atau nomor kartu. Ubah kalimat sebelum mengirim.** Bila tetap terkirim ke server, pesan ditahan, Super Admin diberi tahu, dan percobaan Anda tercatat di Ringkasan Kepatuhan.

1. Ubah status ke **Online** sebelum mulai bekerja, dan **Keluar** saat selesai.
2. **Nama tampilan** Anda terlihat oleh nasabah. Bersikaplah sebagai "CS Resmi".
3. Informasi untuk sesama staf ditulis di **Catatan internal**, bukan di balasan. Nasabah tidak pernah melihat catatan internal.
4. Jangan menyalin isi chat atau data nasabah ke luar Hub (chat pribadi, email pribadi, foto layar ke grup).
5. Jangan berbagi akun atau password. Setiap aksi tercatat atas nama Anda.
6. Tautan yang dikirim ke nasabah hanya tautan **https://** ke situs bantuan resmi.
7. Data akun nasabah (profil, order, dana, logout paksa) tidak ada di chat. Untuk data dan aksi akun, pakai menu **Akun Nasabah** (bila diberi izin) atau back-office OLT sesuai prosedur kantor.

### 2.2 Status kerja

Klik status Anda di kanan atas (**Ubah status**). Saat login, status selalu dimulai **Offline**.

| Status | Ambil tiket / terima transfer | Membalas nasabah |
|---|---|---|
| **Online** | Ya, selama batas tiket aktif belum penuh | Ya |
| **Sibuk** | Tidak | Ya, untuk menyelesaikan percakapan yang berjalan |
| **Istirahat** | Tidak | Ya, untuk menyelesaikan percakapan yang berjalan |
| **Offline** | Tidak | Tidak. Kotak balas terkunci, draf tidak hilang |

- Untuk **Sibuk**, **Istirahat**, atau **Offline**, Anda bisa memilih alasan: **Makan siang**, **Rapat**, **Ibadah**, **Lainnya**, lalu **Terapkan**.
- Angka **Aktif n/maks** menunjukkan tiket aktif Anda dibanding batas maksimal. Bila penuh, selesaikan atau lepas tiket dulu.
- Saat **Keluar**, status otomatis menjadi **Offline**.
- **Tiket tetap milik Anda walau Anda Offline.** Nasabah diberi tahu bahwa CS sedang tidak aktif. Super Admin bisa memindahkan tiket Anda ke CS lain.

### 2.3 Daftar tiket (menu **Layanan Nasabah**)

Layar dibagi tiga: daftar tiket di kiri, percakapan di tengah, **Info nasabah** di kanan.

Tab daftar tiket:

| Tab | Isi |
|---|---|
| **Terbuka** | Tiket di antrean yang belum diambil CS |
| **Tiket saya** | Tiket yang sedang Anda tangani |
| **Selesai hari ini** | Tiket yang Anda selesaikan hari ini |

- Di atas daftar ada **Transfer masuk** (permintaan dari CS lain) dan **Menunggu diterima** (transfer yang Anda kirim).
- **Filter**: **Topik**, **Prioritas** (P1 paling mendesak sampai P4), **Tanda** (**Pengaduan**, **Fraud**, **VIP**), dan **Label** (muncul bila ada tiket berlabel di daftar).
- **Label tiket** tampil berwarna di baris tiket dan di bawah nama nasabah pada percakapan. Label hanya untuk staf; nasabah tidak pernah melihatnya.
- Kotak **Cari nomor, nama, pesan** mencari tiket.
- Nomor tiket berbentuk `CS-YYYYMMDD-NNNN`. Setiap nasabah paling banyak punya satu tiket aktif.

Status tiket:

| Status | Arti |
|---|---|
| **Terbuka** | Menunggu diambil CS |
| **Ditangani** | Sedang ditangani seorang CS |
| **Menunggu nasabah** | CS menunggu balasan nasabah |
| **Selesai** | CS sudah menyelesaikan; nasabah diminta memberi rating |
| **Ditutup** | Tiket berakhir dan tidak bisa dibalas lagi |

### 2.4 Mengambil tiket dan menerima transfer

**Mengambil tiket (mode bawaan "Ambil tiket"):**

1. Pastikan status **Online**.
2. Di tab **Terbuka**, klik tiket. Anda bisa membaca pesannya (pratinjau, hanya baca) dengan keterangan **Ambil tiket ini untuk membalas**.
3. Klik **Ambil** (atau tekan **A**).
4. Bila CS lain lebih cepat, muncul **Tiket sudah diambil oleh [nama].** Pilih tiket lain.

Bila status bukan Online, muncul pesan **Status Anda … Ubah ke Online dulu untuk mengambil tiket.** dengan tombol **Ubah ke Online**.

**Penugasan otomatis:** bila Super Admin memakai mode **Penugasan otomatis**, sistem membagikan tiket ke CS yang Online, sesuai skill, dan masih punya slot. Anda mendapat bunyi dan notifikasi **Tiket baru ditugaskan ke Anda**.

**Menerima transfer dari CS lain:**

1. Permintaan tampil di **Transfer masuk** beserta catatan serah terima dan batas waktunya (**berlaku sampai …**).
2. Klik **Terima** (wajib Online dan punya slot), atau **Tolak** dengan alasan (opsional).
3. Setelah diterima: **Transfer diterima. Tiket sekarang milik Anda.**

### 2.5 Membalas nasabah

**Sebelum membalas, lihat panel kanan tiket:** **Jawaban awal nasabah** (jawaban isian yang diatur per topik, misalnya ID login atau tanggal kejadian) dan **SOP topik** (langkah penanganan internal; klik untuk membuka). Keduanya diatur tim Pusat Bantuan.

**Sisipkan artikel FAQ:** di menu ⋯ kotak balas, pilih **Sisipkan artikel FAQ**, cari, lalu pilih artikel; pertanyaan dan jawabannya masuk ke kotak balas sebagai teks biasa (tautan ditulis lengkap) dan bisa diedit sebelum dikirim. Bila artikel sudah tidak sesuai, klik **Tandai perlu diperbarui** dan tulis catatan; tim Pusat Bantuan melihatnya di Pusat Bantuan.

Kotak balas punya dua mode: **Balas** (terkirim ke nasabah) dan **Catatan internal** (**Tidak terlihat nasabah**).

- **Enter** kirim, **Shift+Enter** baris baru. Tekan **R** untuk ke kotak balas, **N** untuk catatan internal.
- Status pesan Anda: **Mengirim…**, **Terkirim**, **Dibaca**, atau **Gagal terkirim** (pilih **Kirim ulang** atau **Buang**).
- Arahkan ke sebuah pesan lalu pilih **Balas pesan ini** untuk mengutipnya.
- Titik di samping nama nasabah menunjukkan apakah nasabah sedang membuka chat.

**Lampiran:**

1. Klik ikon klip (**Lampirkan file**), seret file ke kotak balas, atau tempel file dengan **Ctrl+V** (misalnya setelah tangkapan layar).
2. Klik thumbnail untuk **Pratinjau lampiran** sebelum mengirim.
3. Yang diterima (bawaan, bisa diubah Super Admin di **Pengaturan → Lampiran chat CS**): gambar JPEG, PNG, WebP, GIF (maks. 10 MB, gambar besar dikecilkan otomatis; chat global tetap 5 MB); dokumen PDF, Word `.docx`, Excel `.xlsx`, PowerPoint `.pptx`, teks `.txt`, dan `.csv` (maks. 10 MB); video MP4, MOV, dan WebM (maks. 25 MB dan 2 menit). Maksimal 4 lampiran per pesan.
4. Dokumen dan video diperiksa dulu: jenisnya dilihat dari isi file (bukan nama), file Office bermakro atau berisi objek berbahaya ditolak, lalu dipindai antivirus. Thumbnail video juga lewat pemeriksaan gambar tidak pantas seperti foto biasa. Selama itu lampiran berstatus **Memeriksa file…**. Bila pemindai sedang mati, unggahan ditolak dan bisa dicoba lagi nanti. Lokasi dan metadata lain di video dihapus.
5. Tetap ditolak: file Office lama (`.doc`, `.xls`, `.ppt`) dan bermakro (`.docm`, `.xlsm`, `.pptm`), arsip (`.zip`, `.rar`), program dan skrip, HTML/SVG, serta voice note.
6. Di percakapan, dokumen tampil sebagai kartu dengan ikon per jenis dan tombol unduh (nama file asli); video tampil dengan thumbnail dan durasi, klik untuk memutar.

**Lampiran chat CS (Super Admin):** di **Pengaturan → Lampiran chat CS**, nyalakan atau matikan tiap jenis (gambar, dokumen, video), atur batas ukuran (gambar dan dokumen maks. 10 MB, video maks. 25 MB), durasi video (5–120 detik), dan format yang diterima. Form terkunci (**Ubah** → **Simpan** → konfirmasi), dan perubahan tercatat di Jejak Audit (aksi `attachments.policy`). Aplikasi nasabah membaca pengaturan ini dari server. Chat global tetap hanya gambar.

**Balasan cepat:** ketik **/** di kotak balas, atau klik **Sisipkan balasan cepat**, lalu pilih (panah atas/bawah, **Enter** atau **Tab**). Daftar dibagi dua grup: **Pribadi** (milik Anda) dan **Bersama** (disiapkan Super Admin di menu **Quick reply**). Pencarian mencakup keduanya.

**Balasan cepat pribadi:** klik **Kelola balasan pribadi** di bawah daftar balasan cepat. Isi **Judul**, **Isi balasan**, dan bila mau **Pintasan** (kosongkan agar dibuat otomatis dari judul). Batas: judul 80 karakter, isi 2.000 karakter, maksimal 50 balasan per staf. Hanya Anda yang melihatnya. Balasan yang meminta OTP/PIN/password ditolak, nomor rekening/kartu disamarkan saat disimpan, dan saat dikirim isinya tetap diperiksa seperti pesan biasa.

**Label tiket:** klik ikon label di kepala percakapan, lalu centang atau hapus centang label. Maksimal 5 label per tiket. Yang bisa mengubah: CS pemegang tiket (selama tiket ditangani/menunggu nasabah) dan Super Admin. Perubahan label tercatat di riwayat tiket dan langsung terlihat oleh staf lain yang membuka tiket yang sama.

**Kirim lainnya** (tombol di kotak balas):

- **Tautan bantuan**: isi **Judul** dan **Alamat (https)**.
- **Pilihan cepat**: isi **Pertanyaan** dan 2–4 pilihan; nasabah tinggal mengetuk salah satu.

**Penyamaran data sensitif:** bila nasabah (atau CS) mengetik OTP, password, nomor kartu, NIK, atau nomor rekening di chat, sistem menyamarkannya otomatis. Pesan diberi keterangan **Disamarkan otomatis** beserta jenis datanya. Ini disengaja; jangan minta nasabah mengirim ulang data tersebut.

**Tautan dari nasabah:** bila Anda membuka tautan ke luar situs bantuan resmi, Hub bertanya **Buka tautan luar?**. Buka hanya bila yakin aman.

### 2.6 Info nasabah

Panel **Info nasabah** di kanan (bisa diciutkan) berisi:

- **Riwayat tiket** nasabah sebelumnya, termasuk rating (**Nilai n/5**).
- **Catatan internal**: klik **Tambah catatan**, pilih **Untuk tiket ini** atau **Untuk nasabah (semua tiket)**. Catatan per nasabah tetap terlihat di tiket berikutnya. Catatan tidak bisa diubah setelah disimpan.
- Bagian **Akun Nasabah** (hanya bila Anda punya Akses Akun Nasabah dan nasabah terdaftar di sistem Akun Nasabah): LoginId, tipe, status, email dan HP, rekening tertaut, serta tautan **Buka di Akun Nasabah**.

Anda bisa membaca seluruh riwayat chat nasabah selama menangani tiketnya, dan sampai 24 jam setelah tiket selesai. Akses ini hilang bila tiket dilepas atau ditransfer.

### 2.7 Menu Akun Nasabah (bila diberi izin)

Menu ini menampilkan dan mengelola Online ID nasabah. Menu hanya tampil bila Super Admin memberi **Akses Akun Nasabah** dan integrasi API Nasabah sudah aktif. Isi menu mengikuti izin Anda:

| Izin (sesuai teks di Hub) | Boleh |
|---|---|
| **Lihat nasabah online** | Lihat daftar nasabah dan rekening tertautnya |
| **Kelola Online ID (pengajuan, rekening tertaut, reset password/PIN)** | **Ajukan Online ID**, **Ajukan perubahan**, **Ajukan hapus**, **Kelola rekening tertaut**, **Reset password**, **Reset PIN** |
| **Kelola akun demo saja** | Pengajuan hanya untuk akun demo |
| **Approval pengajuan Online ID dari CS lain** | **Setujui** / **Tolak** pengajuan CS lain di tab **Approval** |
| **Approve pengajuan sendiri tanpa menunggu CS lain** | Memutuskan pengajuan sendiri |
| **Kirim email pembukaan rekening** | Tab **Pembukaan rekening**: **Kirim email** satu per satu atau beberapa sekaligus |
| **Ubah status Online ID langsung (wajib alasan, tanpa approval)** | Tombol **Ubah status**, alasan 10–200 karakter |

Cara kerja umum:

1. Tab **Online ID**: cari LoginId atau email, klik baris untuk membuka detail.
2. Perubahan data (buat, ubah, hapus, tautan rekening) **diajukan** dulu dan baru berlaku setelah **disetujui**. Sebelum terkirim ada konfirmasi **Kirim pengajuan …?**.
3. Tab **Approval**: pengajuan menunggu keputusan. Secara bawaan pengajuan Anda harus diputuskan CS lain.
4. **Reset password** dan **Reset PIN** langsung membuat kredensial baru dan mengirimnya ke **email terdaftar nasabah**. Kredensial lama langsung tidak berlaku. Lakukan hanya atas permintaan nasabah yang sudah diverifikasi sesuai prosedur kantor.
5. Email pembukaan rekening berisi data rekening beserta password dan PIN aktif nasabah. Periksa alamat email tujuan sebelum mengirim.
6. Sakelar **Hanya data belum lengkap** menandai nasabah tanpa email, nomor HP, atau tanggal lahir. Tombol **Lengkapi data** membuka form pengajuan perubahan.

Semua aksi tulis tercatat dengan kode CS Anda.

### 2.8 Menunggu, melepas, mentransfer, dan menyelesaikan tiket

Tombol di atas percakapan (hanya untuk pemilik tiket):

| Tombol | Kapan dipakai | Yang terjadi |
|---|---|---|
| **Tunggu nasabah** | Anda menunggu nasabah mengirim info/bukti | Status **Menunggu nasabah**. Kembali **Ditangani** saat nasabah membalas |
| **Lepas** | Anda tidak bisa melanjutkan (misalnya pulang, bukan bidang Anda) | Isi **Alasan** (minimal 3 karakter). Tiket kembali ke **Terbuka** dan bisa diambil CS lain |
| **Transfer** | Ingin menyerahkan ke CS tertentu | Pilih **CS tujuan** (hanya CS yang online dan punya slot) dan isi **Catatan serah terima**. **Tiket tetap milik Anda sampai CS tujuan menerima.** Bila tidak diterima sampai batas waktu, transfer kedaluwarsa |
| **Selesaikan** (tombol **E**) | Masalah nasabah sudah tuntas | Pilih **Hasil**, isi **Ringkasan** 5–500 karakter. Ringkasan tidak terlihat nasabah. Nasabah diminta memberi rating |

- Menu **Aksi lainnya** (ikon titik tiga) berisi **Ubah prioritas** (P1–P4).
- Bila Hub menampilkan **Tiket sudah berubah. Data terbaru dimuat ulang.**, berarti tiket diubah orang lain; periksa lagi sebelum melanjutkan.

### 2.9 Rating, tutup otomatis, dan tiket tertutup

1. Setelah **Selesaikan**, nasabah diminta memberi rating 1–5.
2. **Setelah nasabah memberi rating, tiket langsung ditutup.**
3. Bila nasabah membalas **sebelum** memberi rating dan sebelum batas tutup otomatis, tiket dibuka kembali dan kembali ke Anda (atau ke antrean bila Anda tidak aktif atau penuh).
4. Bila nasabah tidak memberi rating, tiket **ditutup otomatis** setelah batas hari yang diatur Super Admin (bawaan 3 hari).
5. **Tiket yang sudah ditutup tidak bisa dibalas.** Nasabah membuat tiket baru untuk chat lagi. Di Hub tampil **Tiket ditutup dan tidak bisa dibalas lagi.** Bila nasabah sudah punya tiket aktif baru, klik **Buka tiket aktif**.

### 2.10 Pengaduan resmi dan laporan CS palsu

**Pengaduan resmi.** Nasabah bisa mengajukan pengaduan dari aplikasi.

- Tiketnya diberi tanda **Pengaduan** dan prioritasnya dinaikkan.
- Sistem mencatat waktu pengaduan diterima dan **tenggat pengaduan** dalam hari kerja (kalender WIB). Nasabah langsung menerima pesan berisi keduanya. Tenggat terlihat di atas percakapan (**tenggat pengaduan …**).
- Tangani seperti biasa, tetapi utamakan sebelum tenggat. Kepatuhan memantau ketepatan waktunya dan bisa memperpanjang tenggat satu kali (bagian 4.2).

**Laporan CS palsu.** Bila nasabah melapor dihubungi orang yang mengaku CS:

- Tiketnya diberi tanda **Fraud** dengan prioritas P1. Cerita nasabah muncul di chat sebagai pesan **Laporan CS palsu: …**.
- Super Admin langsung mendapat notifikasi **Laporan CS palsu**, dan kasusnya masuk register Kepatuhan.
- Tegaskan bahwa CS resmi hanya ada di room CS di aplikasi dan tidak pernah meminta OTP, PIN, atau password. Catat kronologi di **Catatan internal**.

**Menandai sendiri.** Bila nasabah mengeluh atau ada indikasi penipuan tetapi tiketnya belum bertanda, CS pemilik tiket (atau Super Admin) membuka **Aksi lainnya** (⋯) di kepala percakapan lalu memilih **Tandai pengaduan** atau **Tandai penipuan**. Isi **Alasan** (5–300 karakter). Alasan tersimpan di riwayat tiket dan Jejak Audit, dan Kepatuhan langsung menerima notifikasi kasus baru. Tanda yang sudah terpasang tidak muncul lagi di menu.

**Pengaduan tamu (belum login).** Nasabah yang tidak bisa masuk (lupa password/PIN, akun terkunci) bisa mengirim pengaduan dari halaman login aplikasi tanpa login. Tiketnya masuk antrean biasa dengan lencana **Tamu** dan banner kuning **belum terverifikasi**: siapa pun bisa mengaku sebagai pemilik Login ID yang ditulis. Karena itu:

- Panel kanan tiket tamu hanya berisi bagian **Akun Nasabah** dengan keterangan bahwa **data akun tidak ditampilkan** (email, HP, rekening, dan lainnya disembunyikan agar tidak terbaca atau tersebut ke pengadu); **Riwayat tiket** dan **Catatan internal** nasabah juga tidak ditampilkan. Bila perlu, cari sendiri Login ID yang disebutkan di menu **Akun Nasabah**.
- Bantuan akun **hanya** lewat **Reset password/PIN** dari menu **Akun Nasabah**. Kredensial baru selalu dikirim ke **email yang terdaftar** di akun, jadi aman walau pengadunya bukan pemilik akun.
- **Jangan** menyebutkan data akun (email, nomor HP, rekening, saldo, alamat), dan **jangan** mengubah email, nomor HP, atau data lain berdasarkan chat ini. Bila nasabah sudah tidak memakai email terdaftarnya, arahkan ke kantor cabang dengan identitas.
- Jangan meminta atau menerima password, PIN, atau OTP.
- Banner menampilkan jumlah pengaduan tamu untuk Login ID yang sama dalam 24 jam. Jumlah yang tinggi bisa berarti ada yang mencoba-coba; catat di **Catatan internal** dan laporkan ke Super Admin.
- Pengadu hanya bisa chat teks di tiketnya sendiri selama 24 jam. Super Admin bisa mematikan fitur ini di **Pengaturan → Penugasan, tiket & alert → Pengaduan tanpa login**.

### 2.11 Pintasan keyboard

| Tombol | Fungsi |
|---|---|
| **Ctrl K** | Buka command palette |
| **J** / **K** | Tiket berikutnya / sebelumnya |
| **A** | Ambil tiket terpilih |
| **R** | Fokus kolom balas |
| **N** | Tulis catatan internal |
| **E** | Selesaikan tiket |
| **Ctrl Enter** | Kirim pesan |
| **?** | Daftar pintasan |

### 2.12 Kinerja saya

Buka dari avatar → **Kinerja saya**, atau ikon pengukur di samping **Aktif n/maks**. Pilih periode **Hari ini**, **7 hari**, atau **30 hari** (WIB, menurut tanggal tiket dibuat). Yang ditampilkan hanya angka Anda sendiri:

- **Tiket diselesaikan** dari jumlah tiket yang terakhir Anda tangani, dan **Sedang ditangani** (tiket aktif saat ini).
- **Rata-rata respons pertama** (sejak tiket diambil) dan **Rata-rata waktu selesai** (sejak tiket dibuat, untuk tiket yang Anda selesaikan).
- **Rating rata-rata**, jumlah rating, dan **Distribusi rating** 1–5 bintang.
- **Pengaduan** dari tiket Anda.

Definisinya sama dengan baris Anda di **Laporan** Super Admin, jadi angkanya cocok untuk periode yang sama.

## 3. Untuk Supervisor / Super Admin operasional

Super Admin **memantau dan mengelola**, tidak melayani nasabah. Super Admin tidak mengambil, membalas, menyelesaikan, melepas, atau mentransfer tiket, dan tidak pernah menerima tiket.

### 3.1 Memantau tiket (mode pantau)

Di menu **Layanan Nasabah**, Super Admin melihat **Mode pantau**, dengan tab **Semua aktif** dan **Terbuka**. Super Admin bisa:

- membaca semua tiket dan percakapan (hanya baca);
- menulis **Catatan internal**;
- **Ubah prioritas** lewat **Aksi lainnya**;
- **Pindahkan ke…**: memindahkan tiket langsung ke CS lain dengan alasan. Pakai untuk tiket milik CS yang offline agar nasabah tidak menunggu. Pemindahan tercatat di audit.

Notifikasi khusus Super Admin: tiket yang belum diambil melewati batas waktu, **Laporan CS palsu**, dan **CS mencoba meminta data rahasia**.

### 3.2 Dashboard

Diperbarui otomatis. Angka di menu **Dashboard** adalah jumlah tiket yang perlu perhatian.

- Angka utama: **Tiket terbuka**, **Tunggu terlama**, **Sedang ditangani**, **Selesai hari ini**, **CS online**.
- **Perlu perhatian**: tiket belum diambil melewati batas (P1 punya batas lebih pendek), **Fraud / pengaduan belum diambil**, dan tiket **Milik CS yang offline**. Klik tiket untuk membukanya di **Layanan Nasabah**.
- **Status CS hari ini**: status, tiket aktif, selesai hari ini, dan sejak kapan statusnya. Keterangan **Web CS tidak mengirim heartbeat** berarti koneksi CS itu kemungkinan terputus.
- **Antrean per prioritas**.

### 3.3 Laporan

1. Pilih rentang: **Hari ini**, **7 hari**, **30 hari**, atau **Pilih tanggal**.
2. Lihat **Tiket masuk**, **Selesai**, **Rata-rata sampai diambil**, **Respons pertama**, **Durasi sampai selesai**, dan **Rating rata-rata**.
3. Tabel: **Tiket per hari**, **Per CS**, **Topik terbanyak**, **Tiket per label** (jumlah tiket masuk per label dan tiket tanpa label), dan **Per nasabah**.
4. **Per nasabah**: klik nama nasabah untuk membuka **Jejak layanan nasabah**. **Akses ke jejak layanan ini tercatat di audit log.** Buka hanya bila ada keperluan kerja.
5. **Ekspor CSV** per bagian. File berisi data nasabah: simpan di folder kerja yang aman, jangan dikirim ke luar.
6. **Alasan nilai rendah**: alasan yang dipilih nasabah saat memberi nilai rendah, per topik dan per CS, untuk rentang yang sama.
7. **Laporan bantuan**: per topik (jumlah tiket, median respons pertama, median sampai selesai), per artikel FAQ (pembaca, membantu %, tetap buat tiket dalam 24 jam, **tercegah** = pembaca yang tidak membuat tiket), dan **pencarian tanpa hasil**. Tiap tabel punya **Ekspor CSV**.

### 3.4 Pengaturan

Menu **Pengaturan** hanya untuk Super Admin. Setiap perubahan tercatat di Jejak Audit.

**Form penting terkunci.** Integrasi API Nasabah, Integrasi aplikasi (skema deep link), Tautan berbagi, Push notification (kunci Firebase), Keamanan login, Alert, Backup, Penugasan, dan Komunitas tampil terkunci. Klik **Ubah** untuk membuka, lalu **Simpan**: Hub menampilkan konfirmasi yang menjelaskan dampaknya, dan perubahan baru tersimpan setelah dikonfirmasi. **Batal** atau **Esc** mengembalikan nilai semula. Tes koneksi, Kirim uji, dan push uji tetap bisa langsung dijalankan; Backup penuh dan Uji restore meminta konfirmasi.

 Menu samping dikelompokkan dalam empat judul kecil: **Layanan CS**, **Komunitas**, **Integrasi**, dan **Sistem**. Fitur sosial, versi minimum, dan tab Stream ada di menu **Komunitas**, sedangkan banner dan popup di menu **Banner & Popup** (bagian 3.5).

| Kelompok | Bagian | Fungsi | Kapan dipakai |
|---|---|---|---|
| **Layanan CS** | **Akun CS** | Tambah akun staf, peran, tim, batas tiket, izin, reset password, nonaktifkan | Staf baru, pindah tugas, lupa password, staf keluar |
| | **Quick reply** | Balasan cepat untuk semua CS | Jawaban baku baru atau berubah |
| | **Label tiket** | Daftar label yang dipasang CS pada tiket (nama, warna, aktif, urutan) | Pengelompokan kasus baru untuk laporan |
| | **Jam layanan, bursa & libur** | Jam buka CS (WIB), sesi perdagangan bursa, dan hari libur | Awal tahun, perubahan jam kerja atau jadwal BEI |
| | **Pesan otomatis** | Pesan sistem ke nasabah (ID/EN) | Mengubah kata-kata pesan sistem |
| | **Penugasan, tiket & alert** | Mode penugasan, lepas otomatis, tutup otomatis, batas alert | Mengatur alur kerja tim |
| **Persetujuan** | **Aturan empat mata** | Empat mata Komunitas, kebijakan konten, dan notifikasi info Banner & Popup | Jarang; atas permintaan Kepatuhan |
| **Integrasi** | **Integrasi API Nasabah** | Sambungan menu Akun Nasabah | Pemasangan awal bersama IT |
| | **Integrasi aplikasi** | Data untuk tim aplikasi OLT, skema aplikasi, identitas aplikasi (Android/iOS/Mac, tautan unduh), dan status login OLT | Diminta tim aplikasi, rilis aplikasi baru, cek login |
| | **Tautan berbagi** | Tautan publik post dan profil untuk dibagikan ke luar aplikasi: aktif, domain, dan pratinjau isi | Pemasangan awal |
| | **API Integrasi** | API key untuk sistem lain yang mengirim notifikasi, memposting sebagai bot, atau membaca kesehatan sistem | Sistem baru, rotasi key |
| | **Push notification** | Kunci Firebase dan push uji | Pemasangan awal, ganti kunci |
| **Sistem** | **Keamanan login** | Peran yang wajib 2FA, batas password salah, dan lama kunci akun | Pemasangan awal, atas permintaan IT atau Kepatuhan |
| | **Kesehatan sistem** | Peta layanan, status layanan dan alert, restart otomatis | Saat ada alert atau diminta IT |
| | **Backup** | Tujuan, password, jadwal backup, uji restore | Pemasangan awal, cek mingguan |
| | **Alert** | Kanal alert gangguan (Telegram/email) | Pemasangan awal, ganti penerima |

#### Akun CS

1. Klik **Tambah akun**. Isi email kerja dan **Nama tampilan** (2–40 karakter, **terlihat oleh nasabah**).
2. **Peran**: centang semua yang sesuai. Setiap kartu menjelaskan menu yang dibukanya. Menu akun adalah gabungan dari semua peran dan izin.
   - **Super Admin** sudah termasuk **Fitur & Banner** dan **Pusat Bantuan**. Saat Super Admin dicentang, kedua kartu itu tampil tercentang dan terkunci dengan tulisan "Sudah termasuk dalam Super Admin", dan tidak disimpan terpisah.
   - Super Admin tanpa **CS** hanya memantau tiket. Centang CS juga bila Super Admin ikut membalas nasabah.
   - Tidak ada kartu **Komunitas**. Akun yang hanya diberi Izin Komunitas otomatis menjadi staf Komunitas.
   - Akun wajib punya minimal satu peran atau satu Izin Komunitas.
3. **Pengaturan CS** hanya muncul bila peran **CS** dicentang. Isinya **Tim**, **Batas tiket aktif (1–20)**, dan **Akses Akun Nasabah**. Di tabel akun, kolom Tim dan Batas tiket bertanda "–" untuk akun non-CS.
4. **Izin Komunitas** (bagian 5) dan **Izin Berbagi Trade** (bagian 4.11) bisa diberikan ke peran apa pun. Setiap grup izin punya tombol **Pilih semua** dan **Kosongkan** serta hitungan izin yang dipilih.
5. Klik **Buat akun**. **Password sementara hanya ditampilkan sekali.** Serahkan email dan password lewat jalur aman (bukan grup chat). CS wajib menggantinya saat login pertama.
6. **Reset password**: password lama langsung tidak berlaku; password sementara baru hanya ditampilkan sekali.
   - Kolom status juga menampilkan **2FA aktif**, **Belum daftar 2FA** (peran wajib 2FA tetapi belum mendaftar), dan **Terkunci sampai …** bila akun sedang dikunci karena password salah berulang.
   - **Buka kunci**: hitungan password salah dihapus dan staf bisa langsung masuk lagi.
   - **Reset 2FA** (untuk staf yang HP-nya hilang atau ganti HP): staf langsung keluar dari semua perangkat dan wajib mendaftarkan 2FA lagi saat masuk. Pastikan identitasnya dulu, misalnya lewat telepon kantor. Anda tidak bisa mereset 2FA sendiri; minta Super Admin lain.
   - Buka kunci dan Reset 2FA tercatat di Jejak Audit.
7. Menonaktifkan akun (matikan **Akun aktif**): akun langsung tidak bisa login, tiket aktifnya kembali ke antrean dengan tanda "Akun CS dinonaktifkan", dan transfer yang menunggunya dibatalkan. Lakukan di hari terakhir staf bekerja.
8. Anda tidak bisa menonaktifkan akun sendiri atau melepas peran Super Admin Anda sendiri.

#### Quick reply

- **Topik** chat CS kini ada di menu **Pusat Bantuan → Topik chat CS** (Super Admin dan peran Pusat Bantuan). Semua isi halaman pilih topik di aplikasi diambil dari sini, tidak ditulis tetap di aplikasi:
  - **Kode** (tidak bisa diubah setelah dibuat), **Nama** dan **Deskripsi** (Indonesia/Inggris, deskripsi maks. 120 karakter, tampil di bawah nama), **Ikon** (16 pilihan), **Tampilan** (**Biasa** atau **Merah**, misalnya untuk Laporkan Penipuan), **Skill CS**, **Prioritas default**, **Tautan bantuan (opsional)**, urutan, dan **Tampilkan ke nasabah**. **Pratinjau di aplikasi** menunjukkan kartu topik seperti yang dilihat nasabah.
  - **Tanda tiket** (**Pengaduan**/**Penipuan**) hanya bisa diubah Super Admin, karena tiket dari topik bertanda otomatis masuk register Kasus Kepatuhan. Perubahannya tercatat terpisah di Jejak Audit (aksi `topic.flags`).
  - **Teks halaman pilih topik**: judul dan petunjuk di atas daftar topik (Indonesia/Inggris). Form terkunci (**Ubah** → **Simpan** → konfirmasi). **Pratinjau di aplikasi** di sebelahnya menampilkan judul, petunjuk, dan beberapa topik aktif seperti di HP nasabah (bisa diganti ID/EN). Kolom yang kosong memakai teks bawaan aplikasi ("Apa yang bisa kami bantu?" / "How can we help?"), ditandai **bawaan** di pratinjau.
  - Setiap simpan tercatat di Jejak Audit dengan nilai sebelum dan sesudah.
  - **Isian & SOP** per topik: sampai 8 **pertanyaan awal** yang diisi nasabah sebelum chat dimulai (teks, angka, tanggal, atau pilihan; wajib/opsional; label dua bahasa), sampai 6 **saran balasan nasabah** (tombol cepat seperti "Sudah saya coba", maks. 40 karakter), dan **SOP untuk CS** (maks. 4.000 karakter, hanya terlihat CS). Tercatat di Jejak Audit (aksi `topic.extras`).
- **Artikel bantuan (FAQ)** ada di **Pusat Bantuan → Artikel bantuan** (Super Admin dan peran Pusat Bantuan). Nasabah membacanya di aplikasi sebelum menghubungi CS:
  - **Tambah artikel**: pilih **Kategori**, **Topik chat terkait** (opsional; artikel tampil sebagai saran "Mungkin ini membantu" saat nasabah memilih topik itu sebelum chat CS), isi **Pertanyaan** dan **Jawaban** dalam dua bahasa, **Kata kunci** (dipisah koma), dan urutan. Jawaban boleh memakai **tebal**, *miring*, daftar, dan tautan `https://`; tag HTML dan tautan selain `https://` ditolak. **Sisipkan gambar (ID/EN)** mengunggah gambar JPEG, PNG, atau WebP (maks. 2 MB, diperkecil otomatis bila lebih besar) dan menaruhnya di posisi kursor; gambar dari situs lain ditolak. **Lampiran** (sampai 10 file, sama untuk kedua bahasa): **Tambah lampiran** menerima PDF (maks. 10 MB), gambar JPEG/PNG/WebP (maks. 5 MB, diperkecil otomatis bila lebih besar), dan video MP4/WebM/MOV (maks. 25 MB), boleh beberapa file sekaligus. Nama lampiran bisa diubah (1–120 karakter), urutannya diatur dengan panah naik/turun, dan ikon tempat sampah menghapusnya dari artikel. Di aplikasi, lampiran tampil di bawah jawaban. **Pratinjau di aplikasi** menunjukkan tampilan artikel beserta lampirannya, bisa diganti ID/EN.
  - Artikel baru tersimpan sebagai **Draf** dan belum tampil di aplikasi. Pilih **Terbitkan** dari menu baris (ikon titik tiga) agar tampil, **Jadikan draf** untuk menyembunyikannya lagi, atau **Arsipkan** bila tidak dipakai. Artikel arsip disembunyikan dari daftar kecuali disaring status **Arsip**.
  - Setiap simpan membuat versi baru. **Riwayat versi** menampilkan semua versi; **Pulihkan** (dengan konfirmasi) menyalin isi versi lama sebagai versi baru tanpa mengubah status. Bila dua staf menyimpan artikel yang sama, simpanan kedua ditolak dan diminta memuat ulang.
  - Kolom **Dilihat**, **Membantu** (persen jawaban "Ya" pada "Apakah ini membantu?"), dan **Tetap buat tiket** (nasabah yang membuat tiket CS dalam 24 jam setelah membaca) membantu menemukan artikel yang perlu diperbaiki; urutkan **Paling kurang membantu** untuk melihatnya lebih dulu. **Komentar nasabah** menampilkan komentar tanpa identitas nasabah.
  - **Kategori**: kode, nama dua bahasa, ikon, urutan, dan aktif. Kategori nonaktif beserta artikelnya tidak tampil di aplikasi.
  - **Pencarian tanpa hasil (30 hari)**: kata yang dicari nasabah tanpa menemukan artikel, bahan untuk artikel baru. Angka panjang (mis. nomor rekening) dan email disamarkan sebelum disimpan, dan data lebih dari 90 hari dihapus otomatis.
  - Semua perubahan artikel, status, pemulihan, dan kategori tercatat di Jejak Audit (aksi `faq.*`).
  - **Catatan dari CS**: artikel yang ditandai CS "perlu diperbarui" diberi lencana kuning berisi jumlah catatan. Buka dari menu baris, perbaiki artikelnya, lalu klik **Tandai selesai**.
- **Quick reply**: atur **Pintasan**, **Judul**, **Isi balasan**, dan **Bahasa**. Quick reply yang meminta OTP/PIN/password ditolak. Balasan pribadi CS tidak tampil di sini; tiap CS mengelolanya sendiri dari kotak balas.

#### Label tiket

- Klik **Tambah label**, isi **Nama label** (maksimal 30 karakter, tidak boleh sama dengan label lain) dan pilih **Warna** (abu-abu, biru, hijau, kuning, merah).
- Maksimal 50 label aktif. Label yang **dinonaktifkan** tidak bisa dipasang lagi, tetapi tetap tampil di tiket lama dan di laporan.
- Atur urutan dengan tombol panah; urutan ini dipakai di menu label pada tiket.
- Kolom **Dipakai** menunjukkan jumlah tiket yang berlabel tersebut. Setiap simpan dan perubahan urutan tercatat di Jejak Audit (dengan nilai sebelum dan sesudah).

#### Jam layanan, bursa & libur, dan Pesan otomatis

- **Jam layanan (WIB)**: atur **Buka**/**Tutup** per hari, lalu **Simpan jam layanan**. Bawaannya Senin–Jumat 08.00–22.00, Sabtu dan Minggu tutup. Di luar jam layanan nasabah menerima pesan otomatis.
- **Sesi perdagangan bursa (WIB)**: jam sesi perdagangan per hari, paling banyak 3 sesi. Bawaannya Senin–Kamis 09.00–12.00 dan 13.30–16.00, Jumat 08.45–11.30 dan 14.00–16.00, Sabtu dan Minggu tanpa sesi. **Tambah sesi** atau ikon silang untuk menghapus, lalu **Simpan sesi perdagangan**. Jadwal ini dipakai untuk memantau kiriman harga intraday dan order dari OLT: saat istirahat siang, di luar sesi, dan pada hari libur, **Kesehatan sistem** tidak memberi peringatan data berhenti. Ubah bila BEI mengganti jadwal perdagangan.
- **Pemberitahuan libur bursa ke nasabah**: bila menyala (bawaan), di hari bursa terakhir sebelum libur pada **Jam kirim** (bawaan 16.30) nasabah menerima notifikasi push, dan strip banner tampil di aplikasi sampai bursa buka lagi. Libur yang bersambung dengan akhir pekan atau cuti bersama dikirim sebagai satu pemberitahuan. Judul dan isi bisa diubah dalam bahasa Indonesia dan Inggris dengan isian otomatis `{libur}`, `{tanggal}`, dan `{buka}`; pratinjau di bawahnya menunjukkan pesan untuk libur berikutnya dan kapan dikirim. Banner yang dibuat otomatis juga tampil di menu **Banner & Popup** dan bisa dihapus dari sana bila perlu. Semua jam di kartu ini bisa diketik tanpa titik dua, misalnya `0930` menjadi `09:30`.
- **Hari libur**: **Libur nasional** dan **Cuti bersama** menutup layanan CS. **Libur bursa** hanya menutup pasar; layanan CS tetap buka. Daftar ini kosong saat server baru dipasang, jadi isi dulu libur tahun ini dan tahun depan dari SKB 3 Menteri dan kalender BEI. Cara tercepat: **Impor** → **Unduh template**, isi kolom Tanggal, Nama hari libur, dan Jenis di Excel (petunjuknya ada di lembar kedua), lalu unggah file itu. Pratinjau menandai setiap baris (baru, diperbarui, tidak berubah, ganda, tidak valid) sebelum disimpan; tanggal yang sudah ada diperbarui. **Ekspor** mengunduh daftar tahun yang sedang dibuka dalam format yang sama, jadi bisa diedit lalu diimpor lagi. Periksa kalender tahun berikutnya sebelum pergantian tahun.
- **Pesan otomatis**: ubah teks Bahasa Indonesia dan Bahasa Inggris. Variabel dalam kurung kurawal diisi otomatis; hanya variabel yang sudah ada yang boleh dipakai. Setiap pesan sistem disimpan dalam kedua bahasa, jadi nasabah dan staf melihatnya mengikuti bahasa aplikasi atau Hub yang sedang dipakai (tanggal ikut diformat sesuai bahasa). Perubahan teks berlaku untuk pesan baru; pesan yang dibuat sebelum 6 Nov 2026 tetap dalam bahasa tiketnya.

#### Penugasan, tiket & alert

- **Mode penugasan**: **Ambil tiket (default)** (CS memilih sendiri) atau **Penugasan otomatis** (sistem membagikan ke CS online yang sesuai skill dan punya slot).
- **Lepas otomatis bila pemilik offline**: default mati. Bila aktif, tiket milik CS yang offline lebih lama dari batas kembali ke antrean.
- **Tutup tiket selesai**: **Batas tanpa rating (hari, 1–30)**. Tiket yang sudah dinilai selalu langsung ditutup.
- **Alert Super Admin**: batas menit tiket belum diambil, dan batas khusus tiket P1.
- **Pengingat tiket menunggu nasabah**: bila aktif (1–72 jam, default 24), nasabah menerima pesan pengingat saat tiket berstatus menunggu nasabah dan belum dibalas lebih lama dari batas ini, sebelum tutup otomatis. Teksnya diubah di **Pesan otomatis**.

#### Status layanan / gangguan

**Pengaturan → Status layanan / gangguan** (Super Admin). Saat ada gangguan (misalnya login lambat), klik **Tambah**, isi judul dan isi (Indonesia/Inggris), **Tingkat** (info, peringatan, kritis), waktu mulai dan selesai (WIB, selesai boleh kosong), dan bila ada artikel FAQ terkait yang sudah terbit. Banner tampil di chat CS, halaman pilih topik, dan Pusat Bantuan aplikasi selama berlaku, lalu hilang sendiri. **Akhiri sekarang** (dengan konfirmasi) menghentikannya lebih awal. Daftar menampilkan jumlah tiket yang masuk selama gangguan. Semua perubahan tercatat di Jejak Audit.

#### Survei kepuasan

**Pengaturan → Survei kepuasan** (Super Admin, form terkunci dengan konfirmasi): pertanyaan (Indonesia/Inggris), **Skala** 3 (wajah) atau 5 (bintang), **Batas nilai rendah** (1–4), dan sampai 8 **Alasan** (kode dan label dua bahasa) yang ditawarkan ke nasabah bila nilainya rendah. Hasilnya di **Laporan → Alasan nilai rendah**.

#### Aturan empat mata (grup Persetujuan)

- **Empat mata Komunitas**: default aktif. Postingan dan notifikasi resmi Komunitas wajib disetujui staf lain, bukan pembuatnya.
- **Empat mata kebijakan konten**: default aktif. Perubahan kebijakan konten wajib disetujui staf Kepatuhan lain.
- **Empat mata notifikasi info Banner & Popup**: default mati. Bila mati, notifikasi info dari banner langsung dikirim setelah pembuatnya mengonfirmasi jumlah penerima. Bila dinyalakan, notifikasi baru dikirim setelah disetujui Super Admin atau staf Fitur & Banner lain, langsung dari baris banner di menu Banner & Popup.
- **Risiko:** mematikan empat mata membuat satu orang bisa langsung menerbitkan ke semua pengguna. Biarkan aktif kecuali tim memang hanya satu orang, dan catat alasannya.

#### Integrasi API Nasabah

Dipakai bersama tim IT saat pemasangan. Isi **Alamat API Nasabah** dan **Client id**, lalu **Simpan & aktifkan**: koneksi dites dulu dan hanya disimpan bila berhasil. **Putuskan** langsung menyembunyikan menu Akun Nasabah untuk semua CS.

#### Integrasi aplikasi

Data koneksi untuk tim aplikasi OLT (URL API, anon key, versi library) dan **Status login OLT** bersifat hanya-baca. Anon key memang publik, bukan rahasia. Bila status bukan **Aktif**, laporkan ke IT. Kunci OLT tidak bisa diganti dari Hub.

**Skema aplikasi** (terkunci, **Ubah** → **Simpan** → konfirmasi): awalan tautan yang membuka aplikasi OLT, mis. `rendezvous-olt://promo/akhir-tahun` dari banner atau popup. Isi sesuai skema yang didaftarkan aplikasi OLT (bawaan `olt`, maksimal 5); biasanya cukup diatur sekali oleh tim IT. Urutan yang diketik dipertahankan: **skema pertama adalah skema utama**, dipakai tombol **Buka di aplikasi** pada tautan berbagi (`olt://p/<kode>`). Bila kosong, halaman tautan berbagi tidak menampilkan tombol itu. Dikosongkan berarti tautan banner hanya boleh `https://`. Skema web dan skema berbahaya (javascript, data, file, intent, content, dan sejenisnya) selalu ditolak. Banner aktif yang memakai skema yang dicabut tetap tampil, tetapi tanpa tautan dan tombol. Hanya Super Admin yang bisa mengubahnya; peran Fitur & Banner hanya melihat daftarnya saat mengisi tautan banner.

**Identitas aplikasi** (terkunci, **Ubah** → **Simpan** → konfirmasi): data aplikasi OLT yang dipakai bersama, diisi sekali oleh tim aplikasi. Hanya Super Admin yang bisa mengubahnya, dan perubahannya tercatat di Jejak Audit (sebelum/sesudah).

- **Nama aplikasi** (bawaan `OLT`): tampil di judul halaman tautan berbagi dan tombolnya.
- **Android (App Links)**: satu aplikasi per baris, package name lalu fingerprint SHA-256.
- **iOS & Mac (Universal Links)**: satu App ID per baris (`TEAMID.bundle.id`), untuk app iOS maupun Mac.
- Tanpa dua kolom di atas, tautan tetap jalan, tetapi perangkat membukanya di browser dulu.
- **Tautan unduh**: tombol Google Play, App Store, Windows, dan Mac di halaman tautan berbagi (harus `https://`).

**Batas rekening per nasabah** (terkunci, **Ubah** → **Simpan** → konfirmasi): jumlah maksimal rekening (cust id) dari token login OLT yang ditautkan ke satu nasabah untuk notifikasi transaksi. Bawaan dan nilai tertinggi 200, paling kecil 1. Rekening di atas batas diabaikan mulai login berikutnya dan tidak menerima notifikasi transaksi. Hanya Super Admin yang bisa mengubahnya, dan perubahannya tercatat di Jejak Audit.

#### Tautan berbagi

Bila aktif, nasabah bisa menyalin atau membagikan tautan post (`https://<domain>/p/<kode>`) dan tautan profil (`https://<domain>/u/<handle>`) ke WhatsApp, Telegram, dan lainnya. Di HP yang sudah memasang aplikasi, tautan langsung membuka aplikasi. Selain itu tampil halaman pratinjau dengan tombol **Buka di aplikasi** dan tombol unduh. Formnya terkunci (**Ubah** → **Simpan** → konfirmasi). Hanya Super Admin yang bisa mengubahnya, dan setiap perubahan tercatat di Jejak Audit.

- **Aktifkan tautan berbagi**: menu **Salin tautan** di aplikasi hanya muncul bila ini aktif dan domain diisi. Bila dimatikan, tautan yang sudah beredar menampilkan "Tautan tidak tersedia".
- **Domain tautan**: alamat publik dari IT, mis. `https://share.perusahaan.co.id`, tanpa path.
- **Tampilkan isi postingan di pratinjau**: nama penulis, cuplikan teks, dan gambar pertama tampil di halaman dan kartu WhatsApp. Post yang dihapus atau disembunyikan tidak pernah ditampilkan. Matikan bila isi post tidak boleh terlihat tanpa login.
- **Aplikasi**: ringkasan nama, skema utama, aplikasi Android/iOS/Mac, dan tautan unduh. Semuanya diatur di **Integrasi aplikasi** (tombol **Atur di Integrasi aplikasi**).
- **Status**: jumlah post yang sudah punya tautan, jumlah profil yang pernah dibagikan, contoh tautan post dan profil, dan alamat file verifikasi untuk dicek tim aplikasi.
- **Tautan profil**: halaman `/u/<handle>` memakai desain yang sama dengan halaman post: foto, nama, label resmi/terverifikasi, bio, jumlah postingan, pengikut, dan mengikuti, serta bulan bergabung. Postingan profil tidak ditampilkan. Halaman ini hanya terbuka untuk **akun resmi** dan profil yang **pernah dibagikan dari aplikasi**, jadi profil orang lain tidak bisa dibuka di internet hanya dengan menebak handle. Profil terhapus, tamu, staf, atau yang sedang di-ban menampilkan "Profil tidak tersedia". Bila handle akun resmi diganti di Komunitas → Akun resmi, tautan profil lama ikut tidak berlaku.
- **Statistik**: ada di **Komunitas → Analitik → Tautan berbagi** (lihat 3.6). Kartu di sini hanya berisi tombol **Buka Analitik**.

#### API Integrasi

API key untuk sistem lain yang mengirim push ke aplikasi (transaksi, pengumuman), memposting sebagai bot resmi, membaca kesehatan sistem untuk ditampilkan di aplikasinya sendiri, atau mengirim order trader untuk Berbagi Trade.

1. **Buat API key**: beri **Nama key**, pilih **Izin** (**Notifikasi per rekening**, **Notifikasi massal**, **Postingan bot**, **Baca kesehatan sistem**, **Kirim riset**, **Kirim harga harian**, **Aktivitas order**), isi **IP atau CIDR yang diizinkan** dan **Batas request per menit**.
2. **Key hanya ditampilkan sekali.** Salin dan serahkan ke pemilik sistem pengirim lewat jalur aman. Jangan tempel di chat, tiket, email, atau dokumen.
3. **Notifikasi massal** bisa mengirim ke SEMUA pengguna. Berikan hanya ke sistem tepercaya dan batasi IP-nya.
4. **Rotasi:** buat key baru, pasang di sistem pengirim, pastikan **Terakhir dipakai** key baru bergerak, baru **Cabut** key lama.
5. **Cabut** bersifat permanen. Untuk berhenti sementara, matikan **Key aktif**. Key yang sudah dicabut bisa dirapikan dengan **Hapus**: key hilang dari daftar dan statistik, sedangkan catatannya tetap ada di Jejak Audit.
6. Di bawah tabel key ada tiga bagian yang bisa dipilih: **Notifikasi & bot** (statistik pengiriman, grafik, dan contoh request notifikasi), **Kesehatan sistem** (alamat dan contoh request untuk aplikasi pemantau), dan **Riset** (alamat, batas, dan contoh pengiriman data riset). Key baca kesehatan sistem dan key riset tidak muncul di statistik notifikasi.
7. **Baca kesehatan sistem** untuk aplikasi internal yang ingin menampilkan isi **Kesehatan sistem** dan **Peta layanan** (dasbor kantor, misalnya). Izin ini hanya membaca, tidak bisa menandai alert atau mengubah pengaturan. Buat key tersendiri untuk keperluan ini. Setelah key dibuat, dialognya menampilkan alamat endpoint dan contoh request yang bisa langsung diserahkan ke tim aplikasi; kartu **API kesehatan sistem** di halaman yang sama juga selalu menampilkan alamatnya.

8. **Kirim riset** untuk sistem yang mengirim data riset, saat ini file XBRL laporan keuangan emiten (backend OLT, vendor data, atau skrip di PC kantor). Key ini hanya bisa mengirim dan membaca status kiriman miliknya sendiri. Setelah key dibuat, dialognya menampilkan alamat dan contoh pengiriman. Panduan untuk pengirim: [riset.md](../integration/riset.md).

9. **Aktivitas order** untuk backend OLT yang mengirim order dan trade nasabah trader. Key ini hanya bisa menarik daftar trader dan mengirim event. Centang izin ini saja, isi IP server pengirim OLT, dan atur batas minimal **120** request per menit. Mencabut key ini langsung menghentikan kiriman OLT. Panduan untuk tim OLT: [aktivitas-order.md](../integration/aktivitas-order.md).

#### Push notification

- Status layanan: **Aktif**, **Belum dipasang**, **Bermasalah**, atau **Layanan mati**. Bila push mati, notifikasi tetap masuk ke kotak notifikasi aplikasi.
- Kunci Firebase diunggah sebagai file JSON (**Pilih file JSON**, lalu **Simpan kunci**). Langkahnya tertulis di layar. **Setelah diunggah, hapus file JSON dari komputer Anda.** Kunci tidak bisa diunduh lagi dari Hub.
- **Hapus kunci** menghentikan push ke HP untuk semua pengguna. Jangan dilakukan tanpa koordinasi IT.
- **Kirim push uji**: cari pengguna, lalu **Kirim uji**, untuk memastikan push sampai.

#### Keamanan login

Dua kartu, keduanya terkunci sampai Anda klik **Ubah**. Setiap perubahan meminta konfirmasi dan tercatat di Jejak Audit.

1. **Wajib 2FA**: centang peran yang harus memasukkan kode authenticator setiap kali masuk.
   - **Super Admin** selalu wajib dan tidak bisa dilepas.
   - Staf dengan peran yang baru dicentang langsung diminta mendaftarkan 2FA, termasuk yang sedang masuk.
   - Staf yang sudah mendaftarkan 2FA tetap diminta kodenya walau perannya tidak dicentang.
2. **Kunci akun**: **Batas password salah (3–20 kali)**, bawaan 5, dan **Lama kunci (1–1440 menit)**, bawaan 15.
   - Password salah dihitung dalam rentang waktu sepanjang lama kunci.
   - Setelah batas tercapai, akun dikunci selama lama kunci. Password yang benar pun ditolak sampai kunci dibuka.
   - Buka kunci lebih cepat dari **Akun CS** → **Buka kunci**.
3. **Bila Super Admin terakhir kehilangan HP**, minta tim IT menjalankan `make cs-mfa-reset EMAIL=...` di server. Perintah ini menghapus 2FA akun itu dan membuka kuncinya, lalu tercatat di Jejak Audit.

#### Backup

Backup database dan file berjalan terus-menerus dan dienkripsi.

1. **Tujuan backup**: pilih **S3** (disarankan, di luar server) atau **Folder lokal di server**. Folder lokal tidak melindungi dari server rusak atau hilang; minta IT menyalinnya ke luar server secara berkala.
2. **Password enkripsi backup**: buat password panjang (minimal 16 karakter).
   - **Simpan password di luar server** (password manager perusahaan atau amplop tersegel di brankas) **sebelum** menyimpan. Centang pernyataan **Saya sudah menyimpan password ini di tempat aman; tanpa password ini backup tidak bisa dipulihkan.**
   - Password tidak pernah ditampilkan lagi dan tidak bisa diganti untuk repositori yang sudah ada.
3. **Jadwal & retensi**: jam backup penuh harian (pilih jam sepi) dan lama penyimpanan. Aktifkan **Jalankan uji restore otomatis** mingguan.
4. **Jalankan sekarang**: **Backup penuh sekarang** (misalnya sebelum update besar) dan **Uji restore sekarang**.
5. **Cek setiap minggu**: **Uji restore terakhir** berhasil. Bila **Gagal**, segera laporkan ke IT.
6. **Restore (pemulihan) dilakukan tim IT**, tidak dari Hub. Restore memundurkan data semua orang ke satu titik waktu.

#### Alert

Ke mana alert gangguan sistem dikirim.

1. **Label & tautan**: label di awal pesan alert dan **Alamat web CS**.
2. **Telegram**: ikuti langkah di layar, isi **Token bot** dan **Chat ID**, aktifkan **Kirim alert ke Telegram**, simpan.
3. **Email**: isi **Host SMTP**, **Port**, **Keamanan**, **Pengirim**, dan **Penerima**, aktifkan **Kirim alert lewat email**, simpan. Data SMTP biasanya dari IT.
4. Klik **Kirim uji Telegram** / **Kirim uji email** dan pastikan pesannya sampai. Status pengiriman tampil di bawahnya.
5. Token bot dan password SMTP tersimpan terenkripsi dan tidak bisa ditampilkan lagi. Jangan menuliskannya di tempat lain.

#### Kesehatan sistem

Kondisi server, diperbarui otomatis. Bila ada alert gangguan, angka merah muncul di menu **Pengaturan**.

1. **Peta layanan**: semua bagian sistem digambar sebagai kartu. Hijau berarti sehat, kuning perlu dicek, merah bermasalah, abu-abu bergaris putus sengaja dimatikan. Klik kartu untuk melihat detailnya. Penanda **Live** di kanan atas menunjukkan kapan data terakhir diperbarui.
2. **Status**: daftar alert terbuka dan yang sudah pulih. Alert **Peringatan** yang pulih sendiri dalam beberapa menit biasanya tidak perlu tindakan; alert **Kritis** segera laporkan ke IT.
3. **Restart otomatis**: riwayat layanan yang dinyalakan ulang otomatis oleh sistem.

Halaman ini hanya untuk melihat. Perbaikan dilakukan IT sesuai [panduan gangguan](gangguan.md).

### 3.5 Fitur aplikasi, Tab Stream, dan Banner & Popup

Untuk Super Admin dan akun berperan **Fitur & Banner**. Setiap perubahan tercatat di Jejak Audit.

| Letak | Fungsi | Kapan dipakai |
|---|---|---|
| **Komunitas → Fitur & versi** | Kill switch, sakelar fitur aplikasi, versi minimum | Insiden, rilis aplikasi |
| **Komunitas → Tab Stream** | Lima tab bawaan di atas stream aplikasi: Terbaru, Teratas, Grafik & Media, Polling, Ide | Menyembunyikan tab yang tidak dipakai |
| **Banner & Popup** | Strip di atas atau popup di tengah aplikasi nasabah, dengan statistik tayang dan klik | Gangguan, pemeliharaan, info, promo |

Peran **Fitur & Banner** yang tidak punya Izin Komunitas hanya melihat dua tab itu di menu Komunitas, tanpa angka moderasi di atasnya. Tab yang terbuka ikut tersimpan di alamat halaman, jadi tautannya bisa dibagikan ke sesama pengelola.

#### Fitur & versi (Komunitas)

- **Kill switch fitur sosial**: lihat bagian 6.
- **Fitur aplikasi** (klik **Ubah** dulu; setiap sakelar meminta konfirmasi, lalu **Selesai** untuk mengunci lagi): nyalakan/matikan fitur seperti **Pencarian**, **Trending**, **Simpan postingan**, **Edit postingan**, **Reaksi pesan**, **Bagikan ke chat**, **Pengaturan notifikasi**, **Analitik aplikasi**. Berlaku saat aplikasi berikutnya membaca pengaturan.
- **Versi minimum aplikasi** per platform (terkunci per baris: **Ubah** → **Simpan** → konfirmasi): pengguna versi lebih lama diminta memperbarui aplikasi. **Risiko:** pastikan versi itu sudah tersedia di toko aplikasi; bila belum, pengguna tidak bisa memakai aplikasi.

#### Tab Stream (Komunitas)

- Isinya selalu lima tab bawaan dengan urutan tetap: **Terbaru**, **Teratas** (urut suka dan komentar), **Grafik & Media** (hanya post bergambar), **Polling** (hanya post polling), dan **Ide** (hanya post jejak ide, termasuk yang sudah selesai). Tab tidak bisa ditambah, dihapus, diubah, atau diurutkan ulang.
- Tab **Ide** hanya tampil di aplikasi selama fitur **Jejak ide** menyala (Komunitas → Jejak ide). Selama Jejak ide mati, barisnya diberi keterangan **Tidak tampil di aplikasi selama Jejak ide mati.** dan tidak muncul di pratinjau, walaupun sakelarnya aktif.
- Yang bisa dilakukan hanya menyalakan atau mematikan sakelar **Aktif**. Tab yang dimatikan disembunyikan dari aplikasi tanpa dihapus. Bila tidak ada tab aktif, aplikasi tidak menampilkan pilihan tab.
- **Pratinjau tab di aplikasi** menampilkan tab yang sedang aktif. Perubahan berlaku saat aplikasi membaca daftar tab berikutnya, tanpa rilis aplikasi.

#### Banner & Popup (menu tersendiri)

Ada dua **Tampilan**: **Strip atas** (pengumuman singkat di bagian atas aplikasi, misalnya gangguan atau pemeliharaan) dan **Popup tengah** (kartu di tengah layar dengan latar gelap, cocok untuk promo).

1. **Tambah banner**, pilih **Tampilan**, lalu isi **Judul**, **Isi (opsional)**, **Tautan (opsional)**, **Label tombol (opsional)**, **Sasaran**, **Tingkat** (**Info**, **Peringatan**, **Kritis**), **Mulai (WIB)**, **Berakhir (WIB)**, **Platform**, versi, **Boleh ditutup pengguna**, dan **Prioritas (0–1000)**. Batas teks: judul 120 karakter (lebih dari 65 karakter bisa terpotong di notifikasi ponsel, Hub memberi tanda), isi strip 300 karakter, isi popup 5.000 karakter. Untuk info panjang pakai popup, atau nyalakan **Kirim juga sebagai notifikasi** supaya isi lengkapnya terbaca di halaman info aplikasi.
2. **Tautan** boleh `https://…` atau deep link aplikasi dengan skema yang diizinkan, misalnya `rendezvous-olt://promo/akhir-tahun` untuk membuka halaman di dalam aplikasi OLT. `http://`, `javascript:`, `intent:`, dan skema yang belum didaftarkan ditolak. **Label tombol** (maksimal 24 karakter) hanya dipakai bila ada tautan; bila kosong, aplikasi memakai label bawaan.
3. Khusus **Popup tengah**:
   - **Gambar (opsional)**: JPEG, PNG, atau WebP. Pilih **Rasio potong** **4:5 (disarankan)** atau **1:1**, geser dan perbesar gambar, lalu **Pakai gambar**. Rasio ini disimpan bersama gambar dan dipakai aplikasi untuk bentuk popup (butuh library 1.41.0). Mengganti rasio setelah gambar dipotong membuka pemotong lagi; untuk gambar yang sudah tersimpan, pilih gambar lagi agar dipotong dengan rasio baru. Gambar dikecilkan otomatis sampai di bawah 2 MB dan baru diunggah saat banner disimpan. **Ganti gambar** atau **Hapus gambar** bisa dilakukan kapan saja; gambar lama dibersihkan otomatis.
4. **Frekuensi** (strip dan popup): **Sekali per pengguna**, **Sekali sehari**, atau **Setiap buka aplikasi**. Popup muncul paling banyak sekali per buka aplikasi. Strip yang sudah muncul tetap tampil sampai aplikasi ditutup, lalu mengikuti frekuensinya; strip yang ditutup pengguna tidak muncul lagi untuknya. Frekuensi berlaku per akun nasabah: tetap berlaku setelah logout lalu login lagi, instal ulang, atau di perangkat lain (butuh library 1.41.0; aplikasi lama hanya mengingat per perangkat sampai logout). Strip lama dari sebelum pembaruan ini diset **Setiap buka aplikasi** supaya perilakunya tidak berubah; ubah bila perlu. Butuh library 1.39.0 di aplikasi; aplikasi lama tetap menampilkan strip setiap kali.
5. **Sasaran**: **Semua pengguna** atau **Pengguna baru ≤ N hari** (1–90 hari sejak profil dibuat). Pengunjung yang belum login hanya melihat banner untuk semua pengguna.
6. **Kirim juga sebagai notifikasi** (khusus banner baru, bawaan menyala): judul, isi, gambar, dan tautan banner dikirim sebagai **notifikasi info** ke daftar notifikasi dan push semua nasabah sasaran banner. Notifikasi info tidak lewat Komunitas, tidak memakai akun resmi, dan tidak terkait Stream.
   - Sebelum disimpan, Hub menampilkan konfirmasi berisi perkiraan jumlah penerima. Notifikasi yang sudah terkirim tidak bisa ditarik.
   - Notifikasi dikirim saat banner mulai berlaku. Banner yang dijadwalkan besok mengirim notifikasinya besok.
   - Bila nasabah mengetuk notifikasinya, aplikasi membuka **halaman info** berisi judul, waktu kirim, gambar, isi, dan tombol tautan banner. Deep link seperti `rendezvous-olt://mock-trading` dan tautan `https://` sama-sama bisa dipakai.
   - Baris banner menampilkan status notifikasinya: menunggu persetujuan, terjadwal, sedang dikirim, **terkirim ke N nasabah · dibuka · diketuk**, ditolak (beserta alasan), dibatalkan, atau gagal.
   - **Batalkan notifikasi** tersedia selama notifikasi belum selesai terkirim. Menghapus banner juga membatalkan notifikasinya yang belum terkirim.
   - Bila **Empat mata notifikasi info** dinyalakan di Pengaturan → Persetujuan → Aturan empat mata, staf lain (Super Admin atau Fitur & Banner) menekan **Setujui** atau **Tolak** (wajib beralasan) di baris banner. Pembuat tidak bisa menyetujui buatannya sendiri.
   - Mengubah banner tidak membuat notifikasi baru. Matikan sakelar ini untuk banner yang tidak perlu masuk notifikasi.
7. Periksa **Pratinjau** di sisi kanan (strip, atau ponsel kecil untuk popup), lalu simpan.
   - **Versi bahasa Inggris (opsional)**: judul, isi, dan label tombol untuk pengguna aplikasi berbahasa Inggris, juga dipakai di notifikasi info dan push-nya. Bila diisi, judul wajib; isi wajib bila isi bahasa Indonesia terisi; label tombol wajib bila label bahasa Indonesia terisi. Bila kosong, versi bahasa Indonesia yang tampil.
8. Daftar banner menampilkan jenis (**Strip**/**Popup**), status (**Terjadwal**, **Aktif**, **Selesai**), dan ringkasan statistik (tayang, klik, CTR). Tombol grafik di setiap baris membuka **Statistik**: tayang, klik, tutup, pengguna unik, CTR, dan rincian 7 hari terakhir. Satu pengguna dihitung paling banyak sekali per hari (WIB) untuk setiap jenis event; data disimpan 180 hari, kecuali tayang dan tutup terakhir tiap pengguna yang disimpan selama banner masih aktif agar frekuensinya tetap berlaku. Statistik strip (tayang, klik tombol, tutup) baru tercatat dari aplikasi dengan library 1.39.0; sebelumnya hanya popup yang tercatat.
9. **Skema deep link**: tautan banner boleh `https://` atau deep link aplikasi dengan skema yang diizinkan (ditampilkan di bawah kolom tautan). Daftar skemanya diatur Super Admin di **Pengaturan → Integrasi → Integrasi aplikasi**.
10. Aplikasi menerima paling banyak 10 banner aktif, urut prioritas. Banner yang sudah ditutup pengguna tidak muncul lagi untuk akun itu; untuk menampilkan ulang ke semua orang, buat banner baru. Menghapus banner ikut menghapus statistik dan gambarnya.

Data koneksi untuk tim aplikasi OLT ada di **Pengaturan → Integrasi → Integrasi aplikasi** (bagian 3.4). Tautan lama ke tab Fitur & versi atau Tab Stream dialihkan otomatis ke tab barunya di Komunitas; tautan lama berawalan `/app` dialihkan ke Komunitas, Banner & Popup, atau Pengaturan.

### 3.6 Analitik komunitas

Super Admin selalu punya tab **Analitik** di menu **Komunitas**: pengguna aktif harian (DAU, WAU, MAU), konten, retensi mingguan, **Saham paling dibahas**, dan **Dari sosial ke order**. Data ini tidak memuat teks pengguna.

Bagian **Tautan berbagi** di tab yang sama mengikuti rentang tanggal di atas halaman. Isinya: jumlah halaman tautan dilihat (pratinjau WhatsApp/Telegram/bot dihitung terpisah), tombol **Buka di …** diketuk, tautan yang langsung membuka aplikasi, unduhan per platform, grafik per hari, 10 postingan yang paling banyak dibuka, dan 10 profil yang paling banyak dibuka. Angka total dan grafik menggabungkan tautan post dan tautan profil. Yang disimpan hanya hitungan per hari, tanpa IP atau data pengunjung.

## 4. Untuk Kepatuhan

Kepatuhan **mengawasi**, tidak menangani tiket. Akun Kepatuhan langsung membuka **Ringkasan**. Akses ke kasus, transkrip, dan bukti tercatat di Jejak Audit.

### 4.1 Ringkasan

- Angka: **Pengaduan aktif**, **Jatuh tempo ≤ 1 hari kerja**, **Lewat tenggat**, **Tepat waktu (30 hari)**, **Penipuan aktif**, **Belum ditinjau**.
- Daftar: **Tenggat pengaduan terdekat**, **Kasus penipuan aktif**, **Selesai, belum ditinjau**.
- **Sinyal keamanan (30 hari)**: **Laporan CS palsu** dan **Permintaan data rahasia diblokir**, dengan tabel CS yang mencoba meminta PIN, OTP, atau password. Klik **Buka di Jejak Audit** untuk detail.
- Bila ada spanduk kebijakan belum dikonfirmasi, klik **Buka Tenggat pengaduan** (bagian 4.4).
- **Notifikasi kasus baru**: ikon perisai di bilah atas (Kepatuhan dan Super Admin) menunjukkan jumlah kasus pengaduan atau penipuan baru yang belum dilihat, termasuk yang ditandai CS beserta alasannya. Klik untuk melihat daftar dan membuka kasusnya.

### 4.2 Kasus

Register pengaduan dan penipuan dari chat CS. Angka merah di menu **Kasus** = pengaduan lewat tenggat atau jatuh tempo ≤ 1 hari kerja.

Untuk memeriksa tiket biasa (bukan pengaduan atau penipuan), pilih **Semua tiket** di jenis kasus lalu cari nomor tiket atau nama nasabah, atau klik nomor tiket di **Jejak Audit**.

1. Saring dengan **Jenis kasus**, **Keadaan**, **Periode tiket dibuat**, atau cari nomor tiket/nasabah. **Ekspor CSV** untuk laporan berkala.
2. Klik kasus untuk membuka detail dengan tab **Transkrip**, **Riwayat**, dan **Tinjauan**. Tiket biasa terbuka hanya-baca dengan tab **Transkrip** dan **Riwayat** (tanpa **Tinjauan** dan **Perpanjang tenggat**). Chat, catatan, dan lampirannya bisa dibaca selama 12 jam sejak dibuka, dan setiap pembukaan tercatat di Jejak Audit sebagai **Buka tiket biasa**.
3. **Unduh transkrip**: sidik SHA-256 file dicatat di Jejak Audit, sehingga keaslian transkrip bisa diperiksa.
4. **Perpanjang tenggat**: hanya untuk pengaduan aktif, **satu kali**, sebelum tenggat lewat. Isi **Alasan perpanjangan** (10–500 karakter, internal). Nasabah langsung menerima pesan berisi tenggat baru.
5. **Tinjauan baru**: pilih **Putusan** (**Sesuai**, **Perlu tindak lanjut**, **Pelanggaran**), isi **Catatan tinjauan**, lalu **Simpan tinjauan**. Tinjauan tidak bisa diubah; tinjauan terbaru menjadi status kasus.

Status tenggat: **Berjalan**, **Segera jatuh tempo**, **Lewat tenggat**, **Tepat waktu**, **Terlambat**. Semua dihitung dalam hari kerja WIB.

### 4.3 Jejak Audit

Catatan semua aksi CS, Super Admin, Kepatuhan, nasabah, dan sistem. **Catatan tidak bisa diubah atau dihapus.**

- Pilih periode (**Hari ini**, **7 hari**, **30 hari**), saring **Aksi**, atau cari pelaku/tiket/nasabah.
- Klik nomor tiket untuk membuka detailnya: kasus terbuka di panel kasus, tiket biasa terbuka hanya-baca.
- **Ekspor CSV** untuk pemeriksaan.
- Dipakai juga saat gangguan: melihat siapa mengubah pengaturan apa dan kapan.

### 4.4 Tenggat pengaduan

Nilai yang wajib dikonfirmasi Kepatuhan. **Super Admin tidak bisa mengubahnya.**

| Kebijakan | Arti |
|---|---|
| **Tenggat pengaduan** | Hari kerja sejak pengaduan diterima (1–20) |
| **Perpanjangan tenggat** | Hari kerja tambahan, paling banyak sekali per pengaduan (0–20; 0 = tidak bisa diperpanjang) |

1. Periksa nilai yang berstatus **Belum dikonfirmasi** (nilai usulan sedang dipakai).
2. Ubah bila perlu, isi **Dasar ketentuan (opsional)**, lalu **Konfirmasi nilai ini** atau **Simpan & konfirmasi**.
3. Perubahan hanya berlaku untuk pengaduan baru. Lihat **Riwayat perubahan** di bawahnya.

Masa simpan riwayat chat CS dan data lain kini diatur di **Retensi data** (bagian 4.10).

### 4.5 Kata terlarang

Tab pertama di **Kebijakan konten** (dulu menu sendiri; alamat lama `/compliance/words` dialihkan ke tab ini). Berlaku untuk post, komentar, polling, dan chat di aplikasi nasabah. Aksi: **Sensor** (kata diganti bintang, konten tetap terkirim) atau **Blokir** (konten ditolak).

- **Tambah kata**: 2–50 karakter, huruf/angka/spasi. Huruf besar/kecil tidak berpengaruh, dan yang cocok hanya kata utuh ("penipu" tidak mengenai "penipuan").
- **Import Excel**:
  1. Klik **Unduh template**.
  2. Kolom A kata atau frasa, kolom B aksinya (**sensor** atau **blokir**; kosong = sensor). Maksimal 1.000 baris per file.
  3. Klik **Import Excel**, pilih file, periksa pratinjau (**Baru**, **Aksi berubah**, **Sudah ada**, **Duplikat**, **Tidak valid**), lalu **Import n kata**.
  4. Import tidak menghapus kata yang sudah ada; hanya menambah atau mengubah aksi.
- **Unduh Excel** untuk mengekspor daftar.
- Bila **Empat mata kebijakan konten** aktif, perubahan masuk draf dulu dan baru berlaku setelah disetujui staf Kepatuhan lain (bagian 4.6).

### 4.6 Kebijakan konten

Aturan keamanan konten komunitas. Tabnya:

| Tab | Isi |
|---|---|
| **Kata terlarang** | Daftar kata dan frasa yang disensor atau diblokir (bagian 4.5) |
| **Kategori** | Aksi per kategori (**Judi**, **Pornografi**, **Phishing & IP logger**, **Pemendek tautan**, **Grup chat & messenger**, **Nomor HP**, **Frasa promosi**, **Tautan lain**, dll.): **Izinkan**, **Sensor**, **Tahan** (ditinjau moderator), atau **Blokir**, dengan cakupan **Publik saja** atau **Publik + DM & grup**. Juga **Masa akun baru**: satu angka hari untuk semua batasan akun yang baru daftar atau bergabung lagi (gambar termasuk Share P/L, tautan, DM lewat Permintaan pesan, batas kecepatan separuh). **0 hari** = akun baru langsung bebas |
| **Domain** | **Domain diblokir** (domain atau kata kunci) dan **Domain tepercaya** (selalu lolos) |
| **Frasa & pengecualian** | **Frasa promosi** dan **Istilah pengecualian** (mis. istilah wajar yang mengandung kata terlarang) |
| **Ambang gambar** | Skor classifier per kategori: **Tahan ≥** dan **Blokir ≥**. Pornografi wajib punya ambang |
| **Anti-manipulasi** | Deteksi manipulasi saham dan slow mode (bagian 4.9) |
| **Versi & persetujuan** | Draf, persetujuan empat mata, simulasi, riwayat, dan pemulihan versi |
| **Uji teks** | Cek perlakuan aturan yang berlaku terhadap sebuah teks, tanpa menyimpan apa pun |

**Alur perubahan (versi, draf, empat mata):**

1. Ubah aturan di tab mana pun, termasuk **Kata terlarang**. Perubahan masuk ke **Draf perubahan Anda** dan **belum berlaku**.
2. Buka tab **Versi & persetujuan**. Klik **Simulasi** → **Jalankan simulasi** untuk melihat konten nyata yang perlakuannya berubah (**Lebih ketat** / **Lebih longgar**). Simulasi tidak menyimpan apa pun.
3. Isi **Alasan perubahan**, lalu **Ajukan untuk persetujuan**. (Bila empat mata dimatikan Super Admin, tombolnya **Aktifkan sekarang**.)
4. Staf Kepatuhan **lain** membuka **Menunggu persetujuan**, membaca alasan, isi perubahan, dan hasil simulasi, lalu **Setujui** atau **Tolak** (alasan penolakan terlihat pembuat). Pengaju bisa **Tarik**.
5. Setiap perubahan yang berlaku menjadi versi bernomor baru (v1, v2, …). Versi tidak pernah dihapus.
6. **Rollback:** di **Riwayat versi**, klik **Pulihkan** pada versi lama. Pemulihan membuat versi baru dengan isi yang sama dan, bila empat mata aktif, juga harus disetujui staf lain.
7. **Buang draf** menghapus draf tanpa mengubah kebijakan yang berlaku.

### 4.7 Dokumen hukum

**Syarat & Ketentuan**, **Pedoman Komunitas**, dan **Kebijakan Privasi** yang disetujui nasabah di aplikasi.

1. **Draf baru** atau **Buat dari versi berlaku**. Isi **Judul**, **Isi dokumen**, **Yang berubah** (ringkasan untuk nasabah), dan **Tanggal berlaku (WIB)** (kosong = berlaku segera setelah disetujui). Cek **Pratinjau**.
   - **Versi bahasa Inggris (opsional)**: judul dan isi wajib diisi bersama, ringkasan perubahan boleh kosong. Versi bahasa Indonesia tetap yang mengikat; versi Inggris hanya tampil untuk pengguna aplikasi berbahasa Inggris. Versi Inggris ikut ditinjau dan hanya bisa diubah selama masih draf. Staf yang mengisinya dihitung sebagai pengubah draf, jadi tidak bisa menyetujuinya sendiri.
2. **Simpan draf**, lalu **Ajukan untuk persetujuan**. Draf yang diajukan tidak bisa diubah; **Tarik kembali** dulu bila perlu.
3. Staf Kepatuhan lain **Tinjau**, lalu **Setujui & terbitkan** / **Setujui & jadwalkan**, atau **Tolak** dengan alasan. Bila hanya ada satu staf Kepatuhan aktif, ia boleh menyetujui sendiri dan Jejak Audit menandainya sebagai persetujuan sendiri.
4. Versi terjadwal bisa dibatalkan dengan **Batalkan jadwal** sebelum berlaku.
5. **Wajibkan** / **Jadikan tidak wajib**: bila dokumen wajib, setiap pengguna harus menyetujui versi baru sebelum bisa posting, berkomentar, atau chat komunitas. **Chat dengan CS tetap bisa.**

Versi yang sudah terbit tidak bisa diubah. Persentase pengguna yang sudah menyetujui tampil di halaman.

### 4.8 Bukti (karantina bukti)

Salinan utuh konten yang dilaporkan atau dihapus, disimpan untuk keperluan hukum (permintaan penyidik, OJK, sengketa). Isi dan file tidak bisa diubah; setiap akses tercatat.

- Bukti direkam otomatis dari **Laporan pengguna**, **Dihapus moderator**, **Dihapus sistem**, **Gambar dihapus**, dan **Toleransi nol**.
- Ringkasan: **Total bukti**, **Legal hold**, **Habis ≤ 30 hari**, **File menunggu disalin**, **File hilang/gagal**, **Masa simpan**. Cari dengan kode **EV-…**, ID, atau username.
- Detail bukti: isi asli, file, sidik SHA-256, laporan terkait, dan **Jejak penanganan**.
- **Periksa integritas**: memastikan isi dan file tidak berubah (**Utuh: semua sidik cocok**). Bila muncul **Ditemukan ketidaksesuaian**, laporkan segera.
- **Pasang legal hold** (alasan 10–500 karakter, mis. nomor surat permintaan penyidik): bukti tidak dihapus walau masa simpan habis. **Lepas legal hold** bila perkara selesai.
- **Ekspor paket bukti** (isi tujuan ekspor): file JSON berisi isi, sidik, dan tautan unduh file yang berlaku 1 jam. Serahkan sesuai prosedur legal.
- Super Admin hanya bisa melihat dan memeriksa; legal hold dan ekspor khusus Kepatuhan.

### 4.9 Deteksi manipulasi pasar dan slow mode

Di **Kebijakan konten → Anti-manipulasi**, Kepatuhan mengatur:

- **Lonjakan mention**, **Konsentrasi akun baru**, dan **Posting terkoordinasi**: ambang deteksi. Deteksi berjalan tiap 5 menit dari postingan yang memuat $KODE.
- **Aksi otomatis** saat alert muncul:
  - **Slow mode otomatis** di room saham yang terkena alert. Jedanya **paling ketat sama dengan jeda jam ramai** (10 detik bila jam ramai mati). Slow mode yang lebih ketat dinyalakan **manual oleh moderator** di **Komunitas → Room saham**.
  - **Tahan posting mirip** sampai alert ditinjau. Menolak alert melepasnya kembali.
- **Slow mode jam ramai**: jeda dan rentang jam ramai (WIB), hanya di hari bursa.

Alert ditinjau moderator di **Komunitas → Moderasi → Indikasi manipulasi** (bagian 5.3).

### 4.10 Retensi data

Batas berapa lama post, komentar, chat, chat CS, arsip, notifikasi, dan log disimpan sebelum dihapus otomatis setiap hari pukul 02.41 WIB. Panduan lengkap: [retensi-data.md](retensi-data.md).

- Tab **Aturan**: nilai yang berlaku, bawaan, rentang, dan perubahan yang sedang menunggu. Klik **Ajukan perubahan**, isi **Nilai baru** dan **Alasan perubahan** (10–500 karakter).
- Tab **Permintaan**: permintaan dari staf lain bisa **Setujui** atau **Tolak** (wajib sesi 2FA). Pengaju tidak bisa menyetujui permintaannya sendiri. Perubahan yang membuat data **terhapus lebih cepat** baru berlaku 7 hari setelah disetujui dan bisa **Dibatalkan** selama masa tunggu. Perubahan yang membuat data **disimpan lebih lama** langsung berlaku.
- Tab **Penahanan**: **Tambah penahanan** untuk akun (`@username`), room, post, komentar, atau pesan yang tidak boleh dihapus, misalnya karena permintaan penyidik. Penahanan hanya bisa dilepas staf lain.
- Tab **Riwayat run**: hasil setiap run dan **Hitung sekarang** untuk melihat berapa data yang akan dihapus. Super Admin bisa **Jalankan sekarang**.
- Konten yang dilaporkan, sedang dibanding, legal hold di Bukti, dan post resmi perusahaan tidak pernah dihapus penjaga.

### 4.11 Berbagi Trade

Nasabah yang disetujui Kepatuhan (**trader**) membagikan order yang sudah match ke pelanggannya, setelah jeda minimal 15 menit. Hanya informasi, tanpa order otomatis. Data order dikirim backend OLT ke server. **Berbagi Trade** adalah menu sendiri di bilah atas, di antara Komunitas dan Banner & Popup. Menu ini terbuka untuk Super Admin dan staf dengan **Tinjau Berbagi Trade** (pengajuan, trader, penanda) atau **Kelola Berbagi Trade** (pengaturan, tombol darurat, daftar dikecualikan, undangan pilot, ekspor). Semua keputusan wajib beralasan dan tercatat di Jejak Audit. Panduan operasional: [berbagi-trade/operasional.md](../berbagi-trade/operasional.md).

- Tab **Pengajuan**: buka pengajuan untuk melihat rekening, syarat, sanksi, dan riwayat, lalu **Setujui** atau **Tolak**. Bila **Empat mata** dinyalakan, persetujuan pertama menjadi usulan dan berlaku setelah staf kedua menyetujui.
- Tab **Trader**: semua trader per status. Buka trader untuk **Tangguhkan**, **Cabut**, atau **Aktifkan kembali**.
- Tab **Pemantauan**: trader aktif, langganan, aktivitas dan penerima hari ini, trader dengan pelanggan terbanyak, **Penanda pemantauan** (tandai sudah ditinjau dengan catatan), dan **Ekspor aktivitas (CSV)**. Kartu **Data dari OLT** menampilkan jumlah rekening trader yang disinkronkan ke OLT, sinkron dan batch terakhir, hitungan event hari ini, serta peringatan bila OLT berhenti mengirim atau mengirim data yang salah. Bila ada peringatan, teruskan ke tim IT. Super Admin melihat tombol **Buka API Integrasi** di kartu ini untuk membuat atau mencabut key OLT (izin **Aktivitas order**).
- Tab **Daftar**: **Rekening dikecualikan** (karyawan, sales, afiliasi), **Saham dikecualikan** (dengan batas waktu opsional), dan **Undangan pilot**.
- Tab **Pengaturan**: **Tombol darurat**, kartu **Dokumen untuk nasabah**, dan batas-batas fitur (jeda, paksa sembunyikan harga/lot, board, batas langganan, masa simpan). Fitur bawaannya **mati**; selama mati, menu Berbagi Trade di aplikasi tersembunyi dan tidak ada order yang diproses.
- Kartu **Dokumen untuk nasabah** menunjukkan apakah **S&K Berbagi Trade** dan **Pernyataan Risiko Berbagi Trade** sudah **Berlaku**, **Terjadwal**, atau **Belum terbit**, dengan tombol **Buka Dokumen hukum** (khusus peran Kepatuhan). Selama S&K belum terbit nasabah tidak bisa mengajukan sebagai trader, dan selama Pernyataan Risiko belum terbit nasabah tidak bisa berlangganan. Staf tanpa peran Kepatuhan hanya melihat keterangan bahwa dokumen diterbitkan staf Kepatuhan.

## 5. Untuk moderator Komunitas

Tab di menu **Komunitas** dikelompokkan supaya mudah dicari. Tab yang tampil tetap mengikuti izin masing-masing staf:

| Kelompok | Tab |
|---|---|
| **Konten** | Postingan resmi, Riset, Notifikasi, Akun resmi |
| **Pengawasan** | Moderasi, Room saham, Jejak ide, Alert harga |
| **Aplikasi** | Indeks, Fitur & versi, Tab Stream |
| **Analitik** | Analitik (Super Admin), termasuk statistik tautan berbagi |

Ringkasan angka di atas tab (postingan menunggu persetujuan, terjadwal, notifikasi menunggu, laporan terbuka) hanya tampil di kelompok **Konten** dan **Pengawasan**.

Menu **Komunitas** mengelola stream komunitas di aplikasi nasabah. Tab yang tampil mengikuti **Izin Komunitas** Anda:

| Izin | Boleh | Tab |
|---|---|---|
| **Tulis postingan resmi** | Membuat draf postingan, pengumuman, dan notifikasi atas nama akun resmi; mengunggah dan memproses ulang data riset | **Postingan resmi**, **Notifikasi**, **Riset** |
| **Setujui & terbitkan** | Menyetujui, menerbitkan, menjadwalkan, menyematkan, dan menghapus postingan resmi; menyetujui notifikasi | **Postingan resmi**, **Notifikasi** |
| **Moderasi konten** | Antrean laporan, konten dan gambar ditahan, indikasi manipulasi, banding konten, serta slow mode dan pin room saham | **Moderasi**, **Room saham** |
| **Sanksi pengguna** | Peringatan, bisukan, blokir, cabut sesi, banding sanksi, dan toleransi nol | **Moderasi** |
| **Kelola akun resmi** | Membuat akun resmi dan memberi badge verifikasi | **Akun resmi** |

Tab **Fitur & versi** dan **Tab Stream** tidak memakai Izin Komunitas; keduanya untuk Super Admin dan peran Fitur & Banner (bagian 3.5).

Di atas tab ada angka: **Postingan menunggu persetujuan**, **Postingan terjadwal**, **Notifikasi menunggu persetujuan**, **Laporan terbuka**.

Semua tindakan yang meminta **Alasan** (5–500 karakter) tercatat di Jejak Audit. Tulis fakta singkat.

### 5.1 Postingan dan pengumuman resmi (tab **Postingan resmi**)

1. Klik **Buat postingan**. Pilih **Jenis**: **Postingan** atau **Pengumuman** (wajib berjudul, selalu disematkan).
2. Pilih **Akun resmi** pengirim. Tulis **Isi**; tulis **$KODE** untuk menautkan saham. Kata terlarang ditolak otomatis. Tambah gambar bila perlu.
3. **Sematkan**: **Tidak disematkan**, **Stream umum**, atau **Stream saham**, dan opsional **Sematkan sampai (WIB)**.
4. Opsional: **Kirim notifikasi saat terbit**.
5. **Waktu terbit**: **Segera setelah disetujui** atau **Jadwalkan**.
6. **Simpan draf** atau **Simpan & ajukan**.

Khusus **Pengumuman**, judul bisa diberi **versi bahasa Inggris (opsional)** (3–80 karakter) untuk pengguna aplikasi berbahasa Inggris. Isi postingan tidak diterjemahkan.

**Postingan berbentuk kartu:** di **Tampilan**, pilih **Kartu** alih-alih **Teks biasa**. Isi **Judul** dan **Kalimat utama** (wajib), lalu **Kode saham**, **Label kecil**, **Subjudul**, dan **Disclaimer** bila perlu. Susun isinya dengan **Tambah blok**:

- **Paragraf**: teks biasa.
- **Daftar**: **Bernomor** atau **Butir**.
- **Kotak sorotan**: judul dan isi, misalnya "Poin utama".
- **Deretan angka**: label, nilai, perubahan, dan arah naik/turun (maks. 6 baris).

Blok bisa dipindah naik/turun dan dihapus. **Tampilan di aplikasi** menunjukkan kartu persis seperti yang dilihat nasabah. **Teks untuk aplikasi lama** adalah teks yang dibuat otomatis dari kartu untuk aplikasi yang belum diperbarui; teks ini ikut diperiksa daftar kata terlarang. Gambar tetap bisa ditambahkan. Peninjau juga melihat pratinjau kartu saat menyetujui.

**Dokumen:** di bagian **Dokumen**, klik **Tambah dokumen** untuk melampirkan PDF, Excel (`.xlsx`), CSV, Word (`.docx`), atau PowerPoint (`.pptx`), maksimal 5 file dan 20 MB per file (CSV 10 MB). Nama tampilan dokumen bisa diubah. Pilih akun resmi **sebelum** mengunggah; bila akunnya diganti, unggah ulang dokumennya. Format lama (`.xls`, `.doc`, `.ppt`) tidak diterima: simpan ulang sebagai format baru.

**Menyetujui (empat mata):**

1. Saring **Perlu ditinjau**. Buka postingan.
2. Klik **Setujui & terbitkan** / **Setujui & jadwalkan**, atau **Tolak** dengan **Catatan untuk pembuat** (draf kembali ke pembuat).
3. **Pembuat tidak bisa menyetujui postingannya sendiri** (**Anda yang membuat ini, jadi persetujuannya harus dari staf lain.**).

Lainnya: **Lepas sematan**, **Sematkan lagi**, **Batalkan** (postingan tidak terbit), dan **Hapus dari stream** (hilang dari aplikasi, diarsipkan untuk audit). Bila status **Gagal terbit**, baca alasannya, perbaiki, lalu ajukan lagi.

### 5.2 Kampanye notifikasi (tab **Notifikasi**)

1. Klik **Buat notifikasi**. Isi **Judul notifikasi** (3–120 karakter) dan **Isi notifikasi** (3–500 karakter). Periksa **Pratinjau** (**Tampilan di layar HP**).
2. **Saat diketuk**: **Buka kotak notifikasi**, **Buka postingan resmi**, atau **Buka tautan** (https).
3. **Segmen penerima**: **Semua pengguna**, **Pemantau saham**, **Pengguna baru**, **Pengguna tidak aktif**, **Platform**, atau **Pengikut akun resmi**. Hub menampilkan perkiraan jumlah penerima.
4. **Waktu kirim**: **Segera setelah disetujui** atau **Jadwalkan**.
5. Opsional: **Versi bahasa Inggris** (judul 3–120 dan isi 3–500 karakter, diisi bersama). Perangkat berbahasa Inggris menerima versi ini; bila kosong, versi bahasa Indonesia yang terkirim. Peninjau melihat kedua versi.
6. **Simpan & ajukan**. Staf lain menyetujui dengan **Setujui & kirim**, atau **Tolak**.
7. Setelah terkirim, detail menampilkan jumlah push **terkirim**, **menunggu**, dan **gagal**.

> Notifikasi ke **Semua pengguna** sampai ke seluruh pengguna aplikasi. Periksa ejaan, tautan, dan jadwal sebelum menyetujui. Notifikasi yang sudah terkirim tidak bisa ditarik.

### 5.3 Moderasi (tab **Moderasi**)

Antrean yang tampil mengikuti izin:

| Antrean | Izin | Isi dan tindakan |
|---|---|---|
| **Laporan** | Moderasi atau Sanksi | Laporan pengguna, diurutkan menurut prioritas (jumlah laporan, jenis: penipuan dan pom-pom saham lebih berat). **Sembunyikan**, **Hapus**, **Pulihkan**, **Setujui**, atau **Abaikan** |
| **Konten ditahan** | Moderasi | Konten yang ditahan kebijakan konten atau deteksi manipulasi. **Loloskan**, **Sembunyikan**, atau **Hapus** |
| **Gambar ditahan** | Moderasi | Gambar yang skornya melewati ambang tahan, atau yang ditahan karena **teks dalam gambar** (nomor WA, ajakan grup, kata terlarang), **QR code**, **gambar berulang** dari banyak akun, atau **mirip gambar yang pernah dihapus**. Kartu menampilkan alasannya: cuplikan teks hasil baca, isi QR, atau jumlah akun. Gambar tampil buram; klik **Tampilkan** hanya bila perlu. **Loloskan** atau **Hapus gambar**. Gambar yang dihapus otomatis masuk daftar blokir, sehingga unggahan ulang yang mirip langsung ditahan |
| **Indikasi manipulasi** | Moderasi | Alert manipulasi saham. **Tandai ditinjau** (aksi otomatis tetap berjalan) atau **Tolak alert** (bukan manipulasi: posting yang ditahan dilepas dan slow mode dari alert dimatikan) |
| **Banding** | Moderasi (banding konten) / Sanksi (banding sanksi) | Banding dari pengguna. **Terima** atau **Tolak** dengan catatan 5–1.000 karakter yang dikirim ke pengguna |

Catatan:

- **Sembunyikan**: konten tersimpan tetapi tidak tampil. **Hapus**: konten dihapus dan diarsipkan. Penulis bisa mengajukan banding.
- Bila Anda pemberi keputusan awal, banding harus ditinjau staf lain.
- Membuka **pesan pribadi** (DM) tercatat di Jejak Audit, dan hanya bisa bila pesan itu dilaporkan, ditandai sistem, atau tidak tampil.

**Sanksi (izin Sanksi pengguna):**

1. **Cari pengguna** (nama atau @username), buka **Detail pengguna**: jumlah konten, laporan, konten terbaru, dan **Riwayat sanksi**.
2. **Beri sanksi**: **Otomatis sesuai tangga sanksi**, **Peringatan**, **Bisukan 24 jam**, **Bisukan 7 hari**, **Blokir 7 hari**, atau **Blokir permanen**, dengan alasan.
3. **Cabut** sanksi bila keliru. **Keluarkan dari semua perangkat** memaksa pengguna login ulang.
4. Akun staf dan akun resmi tidak bisa diberi sanksi.

**Toleransi nol (CSAM, materi eksploitasi seksual anak):**

1. **Jangan membuka, mengunduh, meneruskan, atau menghapus materi.**
2. Di detail pengguna, klik **Toleransi nol**, isi alasan berupa fakta singkat tanpa menyalin materi, centang pernyataan, **Lanjutkan**.
3. Ketik username pengguna, lalu **Terapkan toleransi nol**. Akun diblokir permanen, semua sesi dicabut, dan semua kontennya disembunyikan sebagai bukti. Tidak bisa dibanding.
4. Segera beri tahu Kepatuhan. Pelaporan ke pihak berwenang ditentukan tim legal.

### 5.4 Room saham (tab **Room saham**, izin Moderasi konten)

1. Ketik **Kode saham** (mis. BBCA), klik **Buka**. **Status saat ini** menampilkan slow mode yang berlaku dan sumbernya (**moderator**, **alert manipulasi**, atau **jam ramai**).
2. **Slow mode moderator**: pilih **Pilihan cepat** atau isi **Jeda antarpesan (detik)** (0 mematikan slow mode dari moderator), opsional **Berlaku sampai (WIB)** (maksimal 30 hari; kosong = tanpa batas), lalu **Simpan slow mode**.
3. Slow mode yang berlaku adalah **nilai terbesar** dari pengaturan moderator, alert manipulasi, dan jam ramai. Akun resmi tidak terkena.
4. **Pesan disematkan**: pilih dari **Pilih dari pesan terbaru**, atau **Sematkan dengan ID pesan**. Satu room hanya punya satu pesan disematkan. **Lepas sematan** untuk melepasnya.
5. Bila ada alert terbuka untuk saham itu, klik **Lihat alert**.
6. **Moderator room**: cari nasabah tepercaya lalu klik **Tunjuk** untuk menjadikannya moderator room (bisa menyembunyikan pesan, membisukan anggota sementara, dan eskalasi ke staf). Pantau **Log aksi moderator**; aksi yang keliru bisa **Batalkan**. **Copot** moderator yang menyalahgunakan haknya. Syarat dan batas moderator room hanya diubah Kepatuhan atau Super Admin.

Saat jam ramai atau gangguan kapasitas, moderator bisa menyalakan slow mode di room saham yang ramai.

### 5.4a Jejak ide (tab **Jejak ide**, izin Moderasi konten atau Super Admin)

Nasabah bisa menambah kartu ide di postingan: saham, **bullish** atau **bearish**, target dan harga batas (opsional), dan jangka (bawaan 5, 20, atau 60 hari bursa). Server menilai hasilnya dari harga harian yang dikirim OLT. Di aplikasi yang tampil hanya hasil per ide (tercapai, menyentuh batas, jangka berakhir, ditutup penulis, atau tidak dinilai), tanpa skor akurasi atau peringkat, dengan label "Catatan pengguna, bukan rekomendasi investasi".

- **Data harga**: hari bursa terakhir yang diterima, jumlah saham, dan waktu terima. Bila fitur aktif tetapi data tidak masuk lebih dari 3 hari, ide berhenti dinilai; hubungi tim OLT.
- **Lonjakan harga perlu ditinjau**: perubahan harga ≥45% dalam sehari (di atas batas auto rejection BEI) pada saham yang punya ide aktif. Biasanya stock split, reverse stock split, atau aksi korporasi lain. Cek pengumuman di situs BEI, lalu pilih **Aksi korporasi** (ide yang terkena tidak dinilai) atau **Bukan aksi korporasi** (penilaian lanjut). Bila tidak ditinjau sampai batas waktunya (bawaan 7 hari), ide yang terkena dibatalkan otomatis.
- **Daftar ide**: saring per status atau kode saham. **Batalkan ide** untuk ide yang dipakai memancing pompom atau menyesatkan, dengan alasan yang tercatat di Jejak Audit. Penulis dan pengikut mendapat notifikasi "tidak dinilai". Bila postingannya juga melanggar, tangani lewat **Moderasi** seperti biasa; menyembunyikan atau menghapus postingan otomatis membatalkan idenya.
- **Pengaturan** (Super Admin, terkunci): aktif/mati (bawaan **mati**), batas ide aktif per orang (bawaan 20), batas ide yang diikuti (100), batas waktu harga acuan (15:50 WIB, sebelum pre-closing), pilihan jangka, ambang lonjakan harga (45%), batas tinjau lonjakan (7 hari), dan saham yang dikecualikan. Akun baru dan saham di Papan Pemantauan Khusus tidak bisa membuat ide.

Data harga dikirim OLT dengan API key berizin **Kirim harga harian** (Pengaturan → API Integrasi). Panduan untuk tim OLT ada di `docs/integration/harga-pasar.md`.

### 5.4b Alert harga (tab **Alert harga**, izin Moderasi konten atau Super Admin)

Nasabah memasang alert dari halaman saham di aplikasi, lalu menerima notifikasi saat harga menyentuh kondisinya. Ada empat jenis: **Harga naik ke** (≥ target), **Harga turun ke** (≤ target), **Perubahan harian** (naik/turun N% dari penutupan sebelumnya), dan **Dari harga acuan** (bergerak N% dari harga acuan pribadi, bawaannya harga saat alert dipasang). Setiap alert terpicu sekali, lalu bisa diaktifkan lagi oleh nasabah. Notifikasinya mengikuti preferensi **Pasar** dan jam tenang nasabah.

- **Status data intraday**: kiriman terakhir dari OLT, jumlah saham hari ini, dan hitungan batch, baris, baris tidak valid, dan alert terpicu hari ini. OLT mengirim cuplikan harga setiap 30 detik selama sesi perdagangan. Bila tidak ada kiriman lebih dari batas data basi (bawaan 3 menit) di dalam sesi, halaman ini dan **Kesehatan sistem** menampilkan peringatan dan alert tidak dinilai sampai data masuk lagi; hubungi tim OLT. Saat istirahat siang atau bursa tutup, halaman ini hanya menulis kapan sesi berikutnya dimulai.
- **Ringkasan**: alert aktif, nasabah, saham, terpicu hari ini dan 7 hari, kedaluwarsa, dan dibatalkan karena aksi korporasi, serta saham yang paling banyak dipasangi alert.
- **Aksi korporasi**: bila harga acuan bursa sebuah saham berubah jauh dari penutupan kemarin (≥ ambang lonjakan Jejak ide, bawaan 45%), misalnya karena stock split, alert lama saham itu dibatalkan otomatis dan nasabahnya diberi tahu untuk memasang ulang. Saham yang sedang ditinjau di **Jejak ide → Lonjakan harga** juga tidak dinilai sampai ditinjau.
- **Pengaturan** (Super Admin, terkunci): aktif/mati (bawaan **mati**), maks. alert aktif per nasabah (20), maks. alert aktif per saham (5), maks. saham berbeda yang bisa dipasangi alert per nasabah (10), pilihan masa berlaku (7, 30, 90 hari; bisa ditambah 180), batas data basi (3 menit), retensi riwayat alert (90 hari), dan saham yang dikecualikan. Semua perubahan tercatat di Jejak Audit.

Nyalakan fitur setelah kiriman intraday dari OLT terlihat lancar di kartu status. Data intraday dikirim dengan API key yang sama dengan harga harian (`POST /integration/v1/market/quotes`, panduan di `docs/integration/harga-pasar.md` bagian 5).

### 5.5 Akun resmi (tab **Akun resmi**, izin Kelola akun resmi)

- Akun atas nama perusahaan, tidak bisa login dari aplikasi, selalu tampil dengan badge **Resmi**.
- **Buat akun resmi**: **Nama tampilan**, **Username** (3–30 karakter), **Bio**, dan foto. Foto bisa diseret atau dipilih, lalu dipotong (**Atur foto akun**, **Pakai foto**). Periksa **Tampilan di aplikasi**.
- Mengganti username: mention lama tidak lagi mengarah ke akun ini.
- **Nonaktifkan**: akun tidak bisa dipakai untuk postingan atau notifikasi baru; postingan lamanya tetap tampil. **Aktifkan** untuk memakainya lagi.
- **Badge verifikasi pengguna**: **Verifikasi** atau **Cabut verifikasi** untuk analis/tokoh yang identitasnya sudah diperiksa.

### 5.6 Riset (tab **Riset**)

Ringkasan riset dibuat otomatis dan menjadi postingan resmi yang **menunggu persetujuan** di tab **Postingan resmi**. Di aplikasi nasabah, postingan ini tampil sebagai **kartu riset** (judul, kalimat utama, angka kunci, poin bernomor, poin utama). Tidak ada AI: angka diambil dari sumber terstruktur dan dihitung dengan rumus tetap. Jenis riset saat ini: **laporan keuangan emiten** dari file XBRL bursa (`instance.zip`); kolom **Jenis** di daftar menunjukkan jenisnya. Tab ini tampil untuk semua staf yang punya Izin Komunitas.

**Mengunggah laporan** (izin **Tulis postingan resmi**):

1. Unduh `instance.zip` dari halaman Laporan Keuangan dan Tahunan situs IDX lewat browser, bersama PDF laporan keuangannya (dan file Excel `.xlsx` bila ingin).
2. Di **Unggah laporan**, seret zip beserta PDF/Excel-nya ke kotak, atau klik **Pilih file**. File **belum** diunggah; semuanya masuk daftar **Siap diunggah** dulu. Zip maksimal 8 MiB, dokumen maksimal 20 MB, 3 dokumen per laporan. Kode emiten dan periode dibaca dari isi zip.
3. Periksa daftarnya:
   - Bila hanya satu zip, semua PDF/Excel otomatis menjadi lampirannya.
   - Bila ada beberapa zip, pilih laporan untuk tiap dokumen di kolom pilihan di sampingnya. Dokumen yang namanya diawali nama zip dipasangkan otomatis.
   - File yang bermasalah diberi tanda merah dan tidak ikut diunggah. Klik ✕ untuk membuangnya dari daftar.
4. Klik **Unggah N laporan**. Zip dan dokumennya dikirim bersama. Postingan baru dibuat setelah dokumennya lolos pemeriksaan, jadi postingan langsung membawa lampirannya sejak awal (juga bila posting otomatis menyala).
5. File muncul di **File yang diterima** dengan status **Dalam antrean** → **Diproses** → **Selesai**. Daftar diperbarui otomatis selama ada file yang diproses.
6. Untuk ringkasan yang lengkap, unggah juga laporan kuartal sebelumnya dan laporan periode yang sama tahun lalu satu kali di awal. Setelah itu pembanding tersimpan dengan sendirinya.

File juga bisa masuk lewat API dari sistem lain; kolom **Sumber** menunjukkan **API · nama key** atau **Hub · nama staf**.

**Memeriksa dan menerbitkan:**

1. Klik baris laporan untuk membuka **Detail laporan**: **Tampilan di aplikasi** (kartu riset seperti yang dilihat nasabah), **Ringkasan** (teks biasa untuk aplikasi versi lama), **Peringatan**, tabel **Angka**, **File sumber**, dan laporan lain emiten yang sama.
2. Cocokkan angka penting dengan laporan aslinya bila ada peringatan. Lalu klik **Buka di Postingan resmi** dan setujui seperti postingan resmi biasa (empat mata: bukan pembuat postingan). Postingan dari API dibuat atas nama pembuat API key; postingan dari unggahan Hub atas nama pengunggah.
3. Bila postingan ditolak, dibatalkan, atau belum dibuat (misalnya akun resmi belum diatur saat itu), klik **Buat postingan** di detail laporan.

**Dokumen sumber** (laporan asli untuk dibaca nasabah):

1. Unduh PDF laporan keuangan, atau file `FinancialStatement-….xlsx`, dari halaman yang sama di situs IDX.
2. Di detail laporan, bagian **Dokumen sumber**, klik **Tambah dokumen** dan pilih PDF atau XLSX (maksimal 20 MB, 3 dokumen per laporan). Nama tampilan boleh diubah sebelum mengunggah; bila dikosongkan, nama dibuat dari kode emiten dan periode.
3. Dokumen berstatus **Diperiksa** lalu **Siap**. Pemeriksaannya mencakup jenis file, JavaScript di PDF, makro di Excel, dan antivirus. Dokumen yang **Siap** otomatis ikut di postingan, juga bila postingannya sudah terbit.
4. Dokumen yang **Ditolak** tidak tampil di aplikasi; alasannya tertulis di bawah nama dokumen. Hapus dokumen itu, lalu unggah file yang benar.
5. Klik nama dokumen untuk membukanya, atau ikon tempat sampah untuk menghapusnya dari laporan dan dari postingannya.

Dokumen yang dikirim sistem lain lewat API juga muncul di bagian ini.

| Peringatan | Arti | Yang perlu dilakukan |
|---|---|---|
| **Disajikan ulang** | Angka tahun lalu di laporan ini berbeda lebih dari 0,5% dari laporan tahun lalu yang tersimpan (emiten mereklasifikasi). Ringkasan memakai angka laporan terbaru | Periksa pos yang disebut sebelum menyetujui |
| **Revisi** | Laporan ini menggantikan versi sebelumnya untuk periode yang sama. Postingan versi lama yang belum terbit dibatalkan otomatis | Periksa ringkasan baru. Bila versi lama sudah terbit, pertimbangkan menghapusnya dari stream |
| **Template dasar** | Jenis industri tidak dikenali (misalnya asuransi atau sekuritas), hanya laba, EPS, aset, ekuitas, dan ROE | Pastikan ringkasan masih layak terbit |
| **Pos kurang** | Pos utama tidak ditemukan di file | Periksa file aslinya |
| **Tanpa akun resmi** | Akun resmi belum diatur saat laporan diproses | Minta Super Admin mengatur akun, lalu **Buat postingan** |
| **Teks ditolak** | Teks ditolak pemeriksaan konten | Laporkan ke IT |

**File ditolak:** alasannya tertulis di kolom **Status file** (misalnya **Bukan file zip yang valid** atau **XBRL rusak**). Unggah file yang benar. Bila masalahnya sementara atau sudah diperbaiki IT, klik **Proses ulang** (tidak tersedia untuk file yang ditandai antivirus, karena file itu langsung dihapus).

**Pengaturan posting** (hanya Super Admin; staf lain melihatnya saja):

- **Akun resmi** yang memposting ringkasan. Tanpa akun resmi yang aktif, file tetap diurai tetapi postingan tidak dibuat.
- **Posting otomatis**: ringkasan langsung terbit tanpa persetujuan, **hanya** untuk laporan tanpa peringatan. Bawaannya **Mati**. Nyalakan hanya setelah ringkasan beberapa musim laporan terbukti selalu benar.
- **Notifikasi ke pemantau saham** (bawaannya **Nyala**): 2 menit setelah postingan riset terbit, nasabah yang memantau saham itu menerima notifikasi di lonceng dan push HP. Notifikasi hanya dikirim untuk laporan periode terbaru emiten itu yang periodenya belum lewat 183 hari. Laporan periode lama, revisi periode yang sudah dikabarkan, dan laporan yang tergantikan periode lebih baru dalam 2 menit itu tidak dikabarkan. Jadwalnya muncul di **Komunitas → Notifikasi** dan bisa dibatalkan di sana sebelum waktunya. Status notifikasi tiap laporan tampil di detail laporan, di bagian **Postingan resmi**.
- Setiap perubahan tercatat di Jejak Audit.

## 6. Situasi darurat

### 6.1 Kill switch fitur sosial

**Siapa:** **Super Admin** atau akun berperan **Fitur & Banner**, di **Komunitas → Fitur & versi → Kill switch fitur sosial**.

**Kapan:** insiden besar seperti spam masif, konten berbahaya yang menyebar, atau gangguan yang belum dipahami dan butuh waktu untuk diperbaiki.

**Akibatnya:**

- Postingan, komentar, edit, dan pesan chat non-CS baru ditolak untuk **semua pengguna di semua platform**.
- Membaca, like, follow, dan reaksi tetap jalan.
- **Chat CS dengan nasabah tidak terpengaruh.**
- Postingan staf, akun resmi, dan bot tetap bisa terbit.

**Langkah:**

1. Klik **Matikan fitur sosial**.
2. Isi **Alasan** (10–500 karakter; terlihat oleh Super Admin lain).
3. Ketik **MATIKAN**, lalu klik tombolnya. Hub menampilkan konfirmasi terakhir berisi dampak dan alasannya; konfirmasi untuk menerapkan.
4. Beri tahu tim CS, Kepatuhan, dan IT bahwa kill switch aktif. Pertimbangkan menu **Banner & Popup** untuk memberi tahu pengguna.
5. Setelah masalah beres: **Nyalakan kembali**, isi alasan, ketik **NYALAKAN**, lalu konfirmasi.

Jangan lupa menyalakan kembali; kill switch tidak mati sendiri.

### 6.2 Eskalasi

| Gejala | Yang dilakukan staf |
|---|---|
| Satu-dua nasabah tidak bisa kirim pesan | Biasanya aturan yang bekerja (slow mode, filter konten, dibisukan, versi aplikasi lama). Minta tangkapan layar pesan error, cek di menu terkait |
| Banyak nasabah/semua staf terganggu (chat tidak terkirim, tidak muncul, tidak bisa login) | Segera lapor ke **IT/operasional**. IT mengikuti `docs/panduan/gangguan.md` |
| Indikator Hub **Menyambung ulang…** terus | Periksa jaringan Anda; bila staf lain juga, lapor ke IT |
| Spam masif atau konten berbahaya | Moderator: tindak di **Moderasi**, slow mode di **Room saham**. Super Admin: pertimbangkan kill switch |
| Alert backup gagal | Super Admin: cek **Pengaturan → Sistem → Backup**, lapor ke IT |
| Laporan CS palsu berulang | Super Admin dan Kepatuhan: pantau **Ringkasan**, koordinasi dengan legal |

**Data untuk dilaporkan ke IT:** jam kejadian dan sejak kapan, satu contoh akun yang terkena, tangkapan layar pesan error, dan menu yang dipakai. Kirim lewat kanal resmi kantor; jangan sertakan data pribadi nasabah di grup umum.

### 6.3 Yang tidak boleh dilakukan

- Jangan meminta tim IT melakukan **restore backup** untuk masalah yang bukan kerusakan data. Restore memundurkan data semua orang.
- Jangan mengubah banyak pengaturan sekaligus saat panik. Ubah satu, catat, amati.
- Jangan **Hapus kunci** Firebase, **Putuskan** integrasi API Nasabah, atau **Cabut** API key tanpa koordinasi IT.
- Jangan mematikan **Aturan empat mata** untuk mempercepat penerbitan saat insiden.
- Jangan membuka, mengunduh, atau meneruskan materi CSAM.
- Jangan membagikan password, password sementara, API key, token bot, atau password backup lewat chat atau email.
- Setelah gangguan selesai: nyalakan kembali kill switch, matikan slow mode darurat, dan hapus banner gangguan.

## 7. Glosarium

| Istilah | Arti |
|---|---|
| **Tiket** | Satu percakapan layanan nasabah, bernomor `CS-YYYYMMDD-NNNN` |
| **Ambil / klaim** | CS mengambil tiket dari antrean **Terbuka** menjadi miliknya |
| **Antrean** | Daftar tiket **Terbuka** yang belum diambil |
| **P1–P4** | Prioritas tiket. P1 paling mendesak (mis. fraud), P4 paling rendah |
| **Tanda** | Label tiket: **Pengaduan**, **Fraud**, **VIP** |
| **Batas tiket aktif** | Jumlah maksimal tiket yang boleh ditangani CS bersamaan |
| **Transfer** | Menyerahkan tiket ke CS lain; berpindah setelah CS tujuan menerima |
| **Lepas** | Mengembalikan tiket ke antrean dengan alasan |
| **Pindahkan** | Super Admin memindahkan tiket langsung ke CS lain |
| **Selesai** | CS menyelesaikan tiket; menunggu rating nasabah |
| **Ditutup** | Tiket berakhir (setelah rating, tutup otomatis, atau diakhiri nasabah); tidak bisa dibalas |
| **Tutup otomatis** | Tiket selesai yang tidak dinilai ditutup setelah N hari |
| **Catatan internal** | Catatan antar-staf; tidak pernah terlihat nasabah |
| **Balasan cepat / Quick reply** | Jawaban siap pakai, dipanggil dengan **/** |
| **Mode pantau** | Cara kerja Super Admin di **Layanan Nasabah**: melihat tanpa membalas |
| **Pengaduan** | Keluhan resmi nasabah dengan tenggat hari kerja |
| **Hari kerja** | Senin–Jumat yang tidak tercatat sebagai hari libur di kalender layanan (WIB) |
| **Empat mata** | Perubahan atau terbitan wajib disetujui staf lain, bukan pembuatnya |
| **Draf** | Perubahan yang disimpan tetapi belum berlaku |
| **Simulasi** | Uji draf kebijakan terhadap konten nyata tanpa menyimpan apa pun |
| **Slow mode** | Jeda wajib antarpesan di room saham |
| **Jam ramai** | Rentang jam di hari bursa dengan slow mode otomatis |
| **Room saham** | Ruang diskusi per kode saham di aplikasi |
| **Akun resmi** | Akun perusahaan berbadge **Resmi**, tidak bisa login dari aplikasi |
| **Banding** | Permintaan pengguna agar sanksi atau penindakan konten ditinjau ulang |
| **Toleransi nol** | Tindakan permanen untuk CSAM: blokir, cabut sesi, sembunyikan konten |
| **Kill switch** | Sakelar darurat untuk mematikan fitur sosial bagi semua pengguna |
| **Legal hold** | Penanda agar bukti tidak dihapus walau masa simpannya habis |
| **Sidik (SHA-256)** | "Sidik jari" file atau isi; bila isi berubah, sidiknya berubah |
| **Jejak Audit** | Catatan permanen semua aksi di Hub |
| **Push** | Notifikasi yang muncul di layar HP pengguna |

## 8. FAQ

#### Saya tidak bisa mengambil tiket.

Periksa status: harus **Online**. Periksa juga **Aktif n/maks**; bila penuh, selesaikan atau lepas tiket dulu.

#### Kotak balas terkunci.

Status Anda **Offline**, atau Anda bukan pemilik tiket. Klik **Ubah ke Online**, atau **Ambil** tiketnya.

#### Pesan saya ditahan.

Kalimat Anda terbaca sebagai meminta OTP, PIN, password, atau nomor kartu. Ubah kalimatnya. Contoh aman: "Mohon jangan bagikan OTP atau PIN kepada siapa pun, termasuk CS."

#### Nasabah bilang tidak bisa membalas di tiket lama.

Tiket itu sudah ditutup. Nasabah membuat tiket baru dari aplikasi.

#### Tiket saya dipindah ke CS lain.

Super Admin bisa memindahkan tiket, biasanya karena Anda offline. Pemindahan tercatat di audit.

#### Menu yang saya butuhkan tidak muncul.

Menu mengikuti peran dan izin. Minta Super Admin memeriksa akun Anda di **Pengaturan → Akun CS**. Perubahan izin Akun Nasabah berlaku tanpa login ulang.

#### Saya lupa password.

Minta Super Admin melakukan **Reset password**. Ganti password sementara saat login berikutnya.

#### Akun saya terkunci.

Akun dikunci sementara setelah password salah berulang. Tunggu sampai jam yang tertulis di pesan, atau minta Super Admin klik **Buka kunci** di **Pengaturan → Akun CS**. Bila Anda tidak merasa salah ketik berkali-kali, laporkan ke Super Admin karena mungkin ada yang mencoba masuk ke akun Anda.

#### HP authenticator saya hilang atau ganti HP.

Minta Super Admin lain klik **Reset 2FA** untuk akun Anda. Saat masuk berikutnya, pindai kode QR baru dari HP Anda.

#### Notifikasi atau suara tiket baru tidak muncul.

Klik ikon lonceng: pastikan **Notifikasi tiket baru** tidak **Mati**, klik **Izinkan notifikasi browser**, lalu **Tes suara**.

#### Apakah nasabah bisa melihat catatan internal atau ringkasan penyelesaian?

Tidak. Keduanya hanya untuk staf.

#### Bolehkah Super Admin membalas nasabah?

Tidak. Super Admin memantau, menulis catatan internal, mengubah prioritas, dan memindahkan tiket.

#### Kepatuhan perlu memperpanjang tenggat pengaduan untuk kedua kalinya.

Tidak bisa. Perpanjangan hanya sekali per pengaduan dan harus sebelum tenggat lewat.

#### Perubahan kata terlarang saya belum berlaku.

Perubahan masuk draf dulu. Ajukan di **Kebijakan konten → Versi & persetujuan** dan minta staf Kepatuhan lain menyetujui.

#### Postingan resmi saya tidak bisa saya setujui sendiri.

Itu aturan empat mata. Minta staf lain dengan izin **Setujui & terbitkan**.
