# Fitur sosial & produk

Paket fitur komunitas tahap 3 November 2026: pencarian, trending & sentimen saham, edit konten, bookmark, reaksi pesan, bagikan postingan ke chat, preferensi notifikasi, feature flag & kill switch, serta analitik. Semua berada di database (Postgres + PostgREST), tanpa layanan baru.

| Migrasi | Isi | Tes pgTAP |
|---|---|---|
| `0073_search` | pencarian, hashtag, hashtag trending | `053_search_test` |
| `0074_trending` | agregat 5 menit, sentimen saham, trending | `054_trending_test` |
| `0075_post_extras` | edit, bookmark, reaksi pesan, bagikan postingan, baris feed/pesan baru, filter permintaan DM | `055_post_extras_test` |
| `0076_notification_prefs` | preferensi notifikasi, jam tenang, penggabungan like/follow, `push_allowed` | `056_notification_prefs_test` |
| `0077_client_config` | feature flag, kill switch, versi minimum aplikasi | `057_client_config_test` |
| `0078_analytics` | event analitik (partisi bulanan), laporan Super Admin, `export_my_data` | `058_analytics_test` |
| `0081_trending_snapshot` | snapshot hashtag trending di job 5 menit, bobot penulis inline, retensi riwayat edit | `061_trending_snapshot_test` |
| `0083_moderation_status_rows` | `moderation_status` di baris post/komentar/pesan untuk penulis, `dm_policy` di ekspor, jenis preferensi `appeal` | `062_moderation_status_rows_test` |
| `0087_notification_types` | mention di room saham, notifikasi postingan akun yang diikuti, ringkasan saham pantauan, notifikasi moderasi, jenis preferensi baru | `066_notification_types_test` |
| `0088_notification_stats_segments` | statistik dibuka/diketuk notifikasi, segmen kampanye baru, `broadcast_id` di siaran OLT | `067_notification_stats_segments_test` |
| `0089_app_banners` | banner aplikasi di `get_client_config`, RPC Super Admin | `068_app_banners_test` |
| `0090_post_drafts_stock_cards` | sinkron draf postingan, kartu saham di chat, ekspor & hapus akun | `069_post_drafts_stock_cards_test` |
| `0091_fixed_feature_flags` | daftar feature flag tetap (8 kunci), hanya sakelar nyala/mati | `070_fixed_feature_flags_test` |
| `0103_message_gap_index` | indeks id pesan untuk gap-fill (`get_message_ids`) dan ambil pesan per id (`get_messages_by_ids`), lihat [Mengisi celah](#mengisi-celah) | `083_message_gap_index_test` |
| `0119_banner_popup` | popup promo (gambar, label tombol, frekuensi, sasaran pengguna baru), deep link banner, statistik tayang/klik/tutup, lihat [Popup promo](#popup-promo-dan-deep-link-banner-0119) | `099_banner_popup_test` |

Semua pengaturan baru ada di `private.settings` (ubah lewat `update private.settings set value = ... where key = ...`), batas laju di `private.rate_limits`. Kode error memakai pola yang sudah ada: HTTP status dari `PTxxx`, field `message` berisi kode stabil (mis. `query_too_short`), `details` berisi teks bahasa Indonesia. Error `429 rate_limited` membawa header `Retry-After`.

## Kompatibilitas klien lama

Tidak ada parameter atau kolom yang dihapus atau diganti nama. Pemanggilan lama tetap jalan:

- `get_feed`, `get_post`, `create_post`, `get_pinned_posts`: baris `feed_post` hanya **bertambah** kolom `is_bookmarked`, `hashtags`, `is_bot`, `author_is_official` (`edited_at` sudah ada sejak awal).
- `get_messages`, `send_message`, `cs_api.get_messages`: baris `chat_message` bertambah `reactions` dan `shared_post`.
- `get_my_rooms(p_cursor, p_limit)`: parameter sama; permintaan pesan DM yang belum diterima tidak lagi tampil untuk penerimanya.
- `get_notifications(p_cursor, p_limit)`: bertambah `actor_count` dan `actors`.
- `export_my_data()`: bertambah bagian baru (lihat [Ekspor data](#ekspor-data)).

Paket Flutter versi lama mengabaikan field baru, jadi tidak perlu rilis bersamaan.

## Pencarian (`0073`)

- **Postingan**: teks dipecah dengan dua konfigurasi full-text Postgres, `indonesian` (stemming: "penguatan" menemukan "menguat") dan `simple` (kata apa adanya, termasuk kode saham dan hashtag). Kata terakhir dicocokkan sebagai awalan ("zorvexba" menemukan "zorvexbank"). Untuk salah ketik, kata kunci ≥ `search.typo_min_length` (4) karakter juga dicocokkan dengan trigram (`pg_trgm`, `word_similarity` ≥ 0,6). Hasil diurutkan terbaru dulu.
- Vektor pencarian disimpan di tabel terpisah `private.post_search(post_id, search_vector)` dengan indeks GIN, **bukan** kolom di `posts`. Alasannya: `posts` disiarkan Realtime ke semua klien setiap like/komentar, dan kolom stored-generated dihitung ulang setiap update; tabel terpisah menjaga payload Realtime tetap kecil dan like tidak memicu `to_tsvector`. Indeks trigram ada di `posts.body` (parsial, `deleted_at is null`).
- **Hashtag** `#topik`: diekstrak trigger dari isi postingan (`posts_42_search`), huruf kecil, pola `^[a-z0-9_]{2,50}$`, maksimal 10 per postingan, disimpan di `public.post_hashtags(post_id, tag, post_created_at)` (bisa dibaca klien). Fragmen URL (`/halaman#bagian`) dan entitas HTML (`&#39;`) tidak dianggap hashtag. Edit postingan menyinkronkan ulang hashtag.
- **Direktori** kode saham (`private.stock_codes`) dan hashtag (`private.hashtags`) diisi otomatis untuk pencarian awalan yang murah. Data saham induk tetap milik klien (OLT); pencarian saham hanya mengenal kode yang pernah dibahas, di-watch, atau punya room.
- Pencarian menghormati blokir (dua arah), user yang dibisukan (postingan saja), status moderasi (`held`/`hidden` hanya terlihat penulis), akun dihapus, dan akun yang di-ban (tidak muncul di pencarian pengguna). Akun staf CS tidak bisa dicari.

### `search(p_query, p_type = 'all', p_cursor = null, p_limit = 20)` → `jsonb` (authenticated)

| `p_type` | Isi | Cursor |
|---|---|---|
| `all` | 5 teratas tiap jenis: `posts`, `users`, `stocks`, `hashtags`; `next_cursor` selalu null | tidak boleh |
| `posts` | baris `feed_post` (sama dengan feed) | `cursor` baris terakhir (keyset) |
| `users` | `{id, username, display_name, avatar_url, is_verified, follower_count, is_official, is_following, is_me}` | `o:<offset>` |
| `stocks` | `{code, posts_7d, watcher_count, is_watching}`; awalan kode, boleh diawali `$` | `o:<offset>` |
| `hashtags` | `{tag, posts_7d}`; awalan, boleh diawali `#` | `o:<offset>` |

Bentuk: `{"query": "...", "type": "posts", "posts": [...], "next_cursor": "..." | null}`. Batas `p_limit` 1–50, offset maksimal 1000.

Error: `401 not_authenticated`, `400 invalid_type`, `400 query_too_short` (< `search.min_query_length` = 2 karakter atau tanpa huruf/angka), `400 query_too_long` (> 100), `400 invalid_cursor`, `429 rate_limited` (`search`: 30/menit dan 600/jam per user, dikali faktor trust level).

Hasil `users` tidak memuat staf, akun yang diblokir/dibanned, dan sejak `0145` profil tamu pengaduan (`profiles.is_guest`).

### `get_hashtag_feed(p_tag, p_cursor = null, p_limit = 20)` → `setof feed_post`

Feed hashtag (tanpa `#`, tidak peka huruf besar). Keyset sama dengan `get_feed`; menghormati RLS, mute user, dan kata yang dibisukan. Error `400 invalid_hashtag`.

### `get_trending_hashtags(p_window = '24h', p_limit = 10)` → `table(tag, post_count, author_count, score)`

`p_window`: `24h` | `7d` (`400 invalid_window`), `p_limit` maksimal 50. Skor = jumlah bobot penulis berbeda (lihat [bobot akun baru](#trending--sentimen-0074)); hashtag butuh minimal `trending.min_authors` (2) penulis. Sejak `0081` hasil dibaca dari snapshot job `social-trending` (50 teratas per jendela), jadi tertunda maksimal 5 menit.

## Trending & sentimen (`0074`)

- Job pg_cron `social-trending` (tiap 5 menit) menghitung ulang agregat 1 jam terakhir ke `private.stock_mention_buckets(stock_code, bucket 5 menit, posts, authors, weighted, bullish/bearish/neutral, bobot sentimen)` lalu menyusun snapshot ranking `private.trending_snapshot` (saham, rising, postingan, hashtag) untuk jendela `24h` dan `7d`. Job `social-trending-rebuild` (02:40 UTC) membangun ulang 15 hari terakhir (menangkap postingan yang dihapus/ditahan belakangan) dan membuang agregat > `trending.bucket_retention_days` (35).
- **Anti-manipulasi**: satu penulis dihitung sekali per saham per 5 menit. Akun baru (lebih muda dari `trending.new_account_days` = 7 hari) atau `trust_level` 0 berbobot `trending.new_account_weight` (0,2). Saham yang punya alert manipulasi terbuka di `cs.manipulation_alerts` (dibaca bila tabel ada; kolom `stock`, `status = 'open'`) dan postingan yang membahasnya dikali `trending.manipulation_weight` (0,3). Postingan `held`/`hidden`/dihapus tidak dihitung.
- **Postingan populer**: hot score `(like + 2×komentar + 1) × bobot penulis × faktor alert / (umur_jam + 2)^trending.post_gravity` (1,5); 100 teratas per jendela disimpan di snapshot, lalu disaring per penonton (blokir, mute user, saham yang dibisukan).

### `get_stock_sentiment(p_code)` → `jsonb` (authenticated)

```json
{"code": "BBCA",
 "24h": {"posts": 4, "bullish": 2, "bearish": 1, "neutral": 0, "unlabeled": 1,
         "bullish_pct": 67, "bearish_pct": 33, "neutral_pct": 0},
 "7d": {...}, "updated_at": "..."}
```

Persentase dihitung dari postingan berlabel dengan bobot penulis (akun baru tidak bisa menggeser sentimen sendirian); `*_pct` null bila belum ada label. Data tertunda maksimal 5 menit. Error `400 invalid_stock_code`.

### `get_trending(p_window = '24h')` → `jsonb` (authenticated)

`{"window", "computed_at", "stocks": [{code, posts, score, bullish_pct, bearish_pct, neutral_pct, growth_pct}], "rising": [{code, posts, prev_posts, growth_pct}], "posts": [feed_post…], "hashtags": [{tag, post_count, author_count, score}]}` — masing-masing maksimal 10. `rising` = kenaikan skor dibanding jendela sebelumnya yang sama panjang, minimal `trending.rising_min_posts` (5) postingan. Error `400 invalid_window`.

## Edit, bookmark, reaksi, bagikan (`0075`)

### Edit postingan & komentar

- `edit_post(p_post_id, p_body)` → `setof feed_post`; `edit_comment(p_comment_id, p_body)` → `setof thread_comment`.
- Hanya penulis, dalam `content.edit_minutes` (15) menit sejak dibuat. Postingan berpolling tidak bisa diedit. Lampiran dan sentimen tidak berubah. Isi baru melewati validasi dan kebijakan konten yang sama dengan isi baru (kata terlarang, link, mention). Baris memuat `edited_at` → klien menampilkan label "diedit".
- Batas waktu juga ditegakkan untuk `UPDATE` langsung lewat REST (trigger `posts_40_edit`, `comments_40_edit`).
- Versi lama disimpan di `private.content_edits` (arsip, retensi `retention.archive_days`, mendukung `legal_hold`; lihat [Catatan operasional](#catatan-operasional)). Moderator (`community.moderate`) membaca riwayat lewat `cs_api.community_edit_history(p_target_type 'post'|'comment', p_target_id)` → `[{body, edited_at, edited_by}]`.
- Error: `404 post_not_found` / `comment_not_found`, `403 forbidden`, `403 edit_window_expired`, `409 poll_not_editable`, `400 empty_body`, `400 body_too_long`, `422 content_blocked` (dll. dari kebijakan konten), `403 social_disabled` (sebelum `0109`: `503`), `429 rate_limited` (`content_edit` 20/menit).

### Bookmark

- `toggle_bookmark(p_post_id, p_bookmarked = null)` → `boolean` (status baru). `null` = toggle, `true/false` = set idempoten. Postingan harus terlihat (`404 post_not_found`). Batas `bookmark` 120/menit.
- `get_bookmarks(p_cursor = null, p_limit = 20)` → `setof feed_post`, terbaru disimpan dulu; `cursor` di baris memakai waktu bookmark. Postingan yang dihapus/tidak terlihat lagi tidak ditampilkan.
- Tabel `public.bookmarks` hanya bisa dibaca pemiliknya; tulis hanya lewat RPC.

### Reaksi pesan chat

- Emoji tetap: 👍 ❤️ 😂 😮 😢 🔥 (`❤` tanpa variation selector dinormalkan). Satu reaksi per orang per pesan.
- `react_to_message(p_message_id, p_emoji = null)` → `{"message_id", "emoji" (null = dilepas), "reactions": [{emoji, count, me}]}`. Emoji sama dengan yang aktif = lepas; emoji lain = ganti; `null` = lepas.
- Disiarkan seperti tanda baca: `realtime.send` event **`reaction`** ke channel privat `room:<room_id>` dengan payload `{message_id, user_id, emoji, reactions: [{emoji, count}]}` (tanpa `me`; klien menghitung sendiri dari `user_id`).
- Tidak tersedia di chat CS (`400 reactions_not_supported`). Error lain: `400 invalid_emoji`, `404 message_not_found` (bukan anggota, pesan dihapus/tidak terlihat, atau saling blokir), `429 rate_limited` (`message_reaction` 60/menit).

### Kartu di postingan (`0199`)

Postingan resmi dari layanan riset atau dari editor kartu Hub membawa satu lampiran tambahan `{"type": "card", "source": "research" | "manual", "stock_code", "document"}` (riset menambah `research_id` dan `kind`) di `attachments` (lewat `feed_post`, `get_post`, pratinjau bagikan ke chat, dan realtime). `document` versi 1 berisi `badge`, `title`, `subtitle`, `headline`, `blocks` (`paragraph`, `list`, `callout`, `metrics`), dan `disclaimer`; formatnya di [docs/riset](../riset/README.md#2-kartu-riset-dokumen-versi-1). Aplikasi menampilkan kartu itu sebagai pengganti isi postingan; isi teks polos tetap ada untuk aplikasi lama, pencarian, dan notifikasi. Lampiran tanpa `path` ini diabaikan library lama. Hanya layanan riset dan staf yang bisa membuatnya: `posts_before_write` menolak lampiran `card` dari pengguna (`400 invalid_attachments`) dan hanya memeriksanya saat lampiran berubah, sehingga suka dan reaksi tetap jalan.

### Dokumen di postingan resmi (`0200`)

Postingan resmi bisa membawa sampai 5 dokumen: `{"type": "file", "file": {"bucket": "post-files", "path": "<akun>/<uuid>/file.<ext>", "name", "mime", "size"}}`. Jenis yang diterima PDF, XLSX, CSV (≤ 10 MB), DOCX, dan PPTX (≤ 20 MB); format lama yang bisa memuat makro tidak diterima. Bucket `post-files` privat: aplikasi membuka file dengan signed URL, dan semua pengguna yang login boleh membacanya. Elemen ini sengaja tanpa `path` di tingkat atas supaya library lama tidak menganggapnya gambar.

Hanya staf (lewat `cs_api.community_save_post`) yang bisa melampirkannya. Server memeriksa bahwa file ada di folder akun resmi itu, lalu mengambil jenis dan ukurannya dari metadata storage. Kode error: `400 too_many_files`, `400 invalid_file`, `404 file_not_found`, `400 file_too_large`, `400 invalid_file_type`, `400 duplicate_file`, `400 invalid_file_name`. `posts_before_write` menolak lampiran `file` dari pengguna biasa. File yang diunggah tetapi tidak dipakai postingan mana pun dibersihkan job `housekeeping` (setiap jam sejak `0204`, file berumur lebih dari sehari).

### Reaksi emoji pada post (`0196`)

- Satu reaksi per orang per post, dari emoji yang sama dengan reaksi pesan (`get_client_config().config.post_reactions`). `👍` disimpan sebagai `like` di `public.reactions.type`, jadi like dari klien lama otomatis menjadi jempol. `❤` tanpa variation selector dinormalkan. Komentar tetap hanya menerima `like`.
- `set_post_reaction(p_post_id, p_emoji)` → `setof feed_post` (satu baris). `null` atau string kosong melepas reaksi; emoji lain memasang atau mengganti. Memilih emoji yang sedang aktif tidak mengubah apa pun. Error: `400 invalid_reaction`, `404 target_not_found` (post tidak ada, dihapus, atau disembunyikan moderator dan bukan milik sendiri), `403 blocked`, `429 rate_limited` (`reaction`). Melepas reaksi selalu berhasil; bila post sudah tidak terlihat, hasilnya kosong.
- `feed_post` (semua RPC yang mengembalikan post) kini membawa `my_reaction` (emoji saya atau `null`) dan `reaction_summary` (`[{emoji, count}]`, urut jumlah terbanyak lalu urutan daftar emoji, hanya yang `count > 0`). `like_count` = total semua reaksi dan `liked_by_me` = true untuk reaksi apa pun, sehingga klien lama tetap benar.
- `posts.reaction_summary` dipelihara trigger bersama `like_count` dalam satu UPDATE, jadi event Realtime `UPDATE` pada `posts` ikut membawanya.
- `post_reactors(p_post_id, p_emoji = null, p_limit = 30, p_cursor = null)` → `id, username, display_name, avatar_url, is_verified, is_official, is_me, is_following, emoji, reacted_at, cursor`, terbaru dulu (`p_limit` 1–50). Pengguna terhapus, tamu, staf, dibanned, atau saling blokir dengan penonton tidak ditampilkan. Post yang tidak terlihat ditolak `404 target_not_found`.
- Notifikasi tetap tipe `like` dan dikelompokkan per post. Payload membawa `reaction` (`like` atau emoji) dan `emoji` (`👍` untuk like). Mengganti emoji hanya memperbarui `payload.emoji` di notifikasi yang sama tanpa menambah kejadian atau push. Push reaksi selain jempol berbunyi "X menanggapi konten Anda dengan ❤️".
- Masih bisa lewat REST: `INSERT`/`DELETE` `public.reactions`, dan `UPDATE reactions set type` memakai aturan yang sama.

### Kutip post (`0214`)

- `create_post(..., p_quoted_post_id uuid = null)` membuat post yang mengutip post lain. Isi teks tetap wajib, polling tidak boleh (`400 invalid_quote`). Post yang dikutip harus tampil (tidak dihapus atau ditahan moderasi), penulisnya tidak terhapus, tidak di-ban, dan tidak saling blokir dengan pengutip (`404 quoted_post_not_found`). Bila pemilik post membatasi siapa yang bisa membalas (`comment_audience` atau saklar semua komentar mati) dan pengutip tidak termasuk, kutipan ditolak `403 quote_not_allowed`. Post milik sendiri selalu bisa dikutip. `quoted_post_id` tidak bisa diubah setelah post dibuat.
- `feed_post` mendapat tiga kolom baru:
  - `quoted_post` (`jsonb`): `{id, available: true, author_id, username, display_name, avatar_url, is_verified, is_official, body, sentiment, attachments, stocks, created_at, edited_at}`. Bila post asli dihapus, disembunyikan, penulisnya terhapus/di-ban, atau saling blokir dengan pembaca, isinya hanya `{id, available: false}`. Bila post asli dihapus permanen, `quoted_post` menjadi `null`.
  - `quote_count`: jumlah kutipan yang tampil (kutipan yang dihapus atau disembunyikan tidak dihitung).
  - `can_quote`: tombol **Kutip** boleh ditampilkan untuk pembaca ini.
- `post_quotes(p_post_id, p_cursor = null, p_limit = 20)` → `setof feed_post`, kutipan terbaru dulu (keyset `cursor`, `p_limit` 1–50). Visibilitas mengikuti RLS feed.
- Notifikasi baru `quote` untuk penulis post asli: payload `{post_id, quote_post_id, snippet}`, digabung per post (`group_key` `quotes:post:<id>`) selama belum dibaca. Jenis `quote` ikut di preferensi notifikasi (`notification_pref_types`).

### Jejak ide (`0218`)

Pengguna mencatat pandangannya atas satu saham di postingan, lalu server menilai hasilnya dari harga harian yang dikirim OLT. Yang ditampilkan hanya hasil per ide (tidak ada skor akurasi atau peringkat), dengan label "Catatan pengguna, bukan rekomendasi investasi" di kartu ide.

- `idea_config()` → `{enabled, horizons, max_open, entry_cutoff, open_count, can_create}`. Tampilkan pembuat ide hanya bila `can_create` true (fitur aktif dan bukan akun baru).
- `create_post(..., p_idea jsonb = null)`: `{"stock_code": "BBCA", "direction": "bullish"|"bearish", "horizon_days": 5|20|60 (sesuai horizons), "target_price": 10500|null, "stop_price": 9000|null}`. Aturan:
  - Hanya saham, bukan indeks (`400 idea_index_not_allowed`), dan `$KODE` wajib disebut di isi postingan (`400 idea_stock_not_mentioned`). Tidak bisa digabung polling (`400 invalid_idea`).
  - Target dan harga batas bilangan bulat sesuai **fraksi harga BEI** (<200: 1, 200–<500: 2, 500–<2.000: 5, 2.000–<5.000: 10, ≥5.000: 25; `400 invalid_idea_price`). Batas di sisi berlawanan dengan target. Bila harga terakhir sudah ada, target bullish harus di atas harga terakhir (maks. 4×) dan bearish di bawahnya (min. 1/10) (`400 invalid_idea_levels`).
  - Error lain: `403 ideas_disabled`, `403 idea_new_account`, `403 idea_stock_excluded`, `403 idea_special_board` (Papan Pemantauan Khusus), `404 idea_unknown_stock` (tidak ada harga 30 hari terakhir), `429 idea_limit` (ide aktif per orang), rate limit `post_idea` 10 per hari.
  - Sentimen postingan otomatis mengikuti arah ide dan tidak bisa diubah. Ide tidak bisa diedit setelah terbit.
- `feed_post.idea` (`jsonb` atau `null`): `stock_code`, `direction`, `target_price`, `stop_price`, `horizon_days`, `status`, `void_reason`, `entry_date`, `entry_price`, `days_used`, `last_close`/`last_close_date`/`last_change_pct` (hanya saat `open`), `resolved_date`, `result_price`, `change_pct`, `close_requested`, `is_following`, `follower_count` (hanya untuk penulis), `can_follow`, `can_close`, `created_at`.
  - `status`: `pending` (menunggu harga acuan), `open`, `target_hit`, `stop_hit`, `expired`, `closed` (ditutup penulis), `void` (tidak dinilai, alasan di `void_reason`: `post_removed`, `suspended`, `price_gap`, `no_data`, `target_at_entry`, `stop_at_entry`, `moderator`, `author_closed`).
  - `change_pct` adalah perubahan harga dari harga acuan, bukan untung/rugi. Untuk ide bearish, perubahan negatif berarti harga turun sesuai arah ide.
- `follow_post_idea(p_post_id, p_follow = true)` → `idea`. Mengikuti berhenti otomatis saat ide selesai. Error: `404 idea_not_found` (termasuk saling blokir), `400 idea_own`, `409 idea_finished`, `429 idea_follow_limit`.
- `close_post_idea(p_post_id)` → `idea`. Ide `pending` langsung `void/author_closed`. Ide `open` ditutup pada harga penutupan hari bursa berikutnya menurut aturan batas waktu yang sama dengan harga acuan (supaya tidak bisa memilih harga setelah melihat pergerakan intraday).
- Notifikasi baru `idea` saat ide selesai, untuk penulis dan pengikut: payload `{post_id, stock_code, direction, status, void_reason, change_pct, author_id, title, body}`, digabung per hari (`group_key` `ideas:<YYYYMMDD>`, `event_count` = jumlah ide). Jenis `idea` ikut di preferensi notifikasi.

**Cara penilaian** (cron `ideas-evaluate` tiap 10 menit, memakai hari bursa yang datanya sudah masuk ≥20 menit):

- **Harga acuan** = harga penutupan hari bursa saat ide dibuat bila dibuat sebelum `entry_cutoff` (bawaan 15:50 WIB, sebelum pre-closing), atau hari bursa berikutnya bila sesudahnya. Hari bursa diambil dari data harga yang masuk, jadi libur bursa otomatis terlewati.
- **Target tercapai** bila harga tertinggi (bullish) atau terendah (bearish) hari itu menyentuh target. **Batas tersentuh** dengan cara yang sama ke arah sebaliknya. Bila keduanya terjadi di hari yang sama, dianggap **batas tersentuh** karena urutan intraday tidak diketahui. Bila harga dibuka melewati level (gap), harga hasil memakai harga pembukaan.
- **Jangka habis** setelah `horizon_days` hari bursa, dengan harga penutupan terakhir. Bila saham tidak diperdagangkan pada lebih dari separuh jangka, ide **tidak dinilai** (`suspended`).
- **Lonjakan harga** ≥ ambang (bawaan 45%, di atas batas auto rejection BEI) pada saham yang punya ide aktif menghentikan penilaian sampai moderator meninjau di Hub: aksi korporasi → ide `void/price_gap`; bukan → penilaian lanjut. Bila tidak ditinjau dalam `gap_review_days` (bawaan 7), ide dibatalkan otomatis.

### Info pesan (`0122`)

- Seperti "Info pesan" WhatsApp: pengirim melihat kapan pesannya **terkirim** ke perangkat dan **dibaca** tiap penerima. Ada di DM, grup, dan chat CS; room saham tidak.
- Waktu per pesan dicatat di `private.message_receipts` oleh trigger `chat_members_message_receipts` saat watermark `last_delivered_at`/`last_read_at` anggota naik (`mark_rooms_delivered`, `mark_room_read`, `cs_api.mark_read`, dan pesan yang dikirim anggota itu sendiri). Pesan yang dibuka lagi kemudian tidak mengubah waktu pertama. Satu pembaruan watermark mencatat paling banyak 1.000 pesan dari 14 hari terakhir.
- `get_message_info(p_message_id)` → `{"message_id", "sent_at", "room_type", "recipients": [{user_id, username, display_name, avatar_url, delivered, read, delivered_at, read_at}]}`, urut yang terakhir membaca lebih dulu. `delivered`/`read` berasal dari watermark, jadi tetap benar meski waktunya sudah tidak tersimpan (`*_at` = `null`, klien menampilkan "Waktu tidak tercatat"). Hanya pengirim pesan yang masih anggota room; selain itu `404 message_not_found`. Room saham mengembalikan `recipients: []`.
- Retensi 30 hari (cron harian `message-receipts-retention`). Super Admin yang memantau tiket bukan anggota room, jadi tidak pernah muncul sebagai pembaca.

### Bagikan postingan ke chat

- Kirim pesan dengan lampiran `{"type": "post", "post_id": "<uuid>"}` lewat `send_message`, atau `share_post_to_chat(p_room_id, p_post_id, p_body = null, p_client_id = null)` → `setof chat_message`. Maksimal satu postingan per pesan (boleh digabung gambar, total lampiran ≤ 4). Lampiran dinormalkan menjadi persis `{"type": "post", "post_id": ...}`.
- Validasi saat kirim: postingan ada, tidak dihapus, terlihat oleh pengirim, tidak saling blokir dengan penulisnya; tidak bisa ke chat CS (`400 share_not_allowed`). Error lain: `400 invalid_attachments`, `404 post_not_found`.
- `shared_post` di baris pesan dihitung **untuk penonton**: `{"post_id", "available": true, author_*, body (≤ 280 karakter), attachments, sentiment, stock_codes, like_count, comment_count, created_at}` bila postingan terlihat untuknya, atau `{"post_id", "available": false}` bila dihapus/ditahan/disembunyikan/saling blokir. Buka detail dengan `get_post`.
- Pratinjau room (`last_message_preview`) untuk pesan tanpa teks tetap `[lampiran]`.

#### Bagikan ke beberapa tujuan (`0198`)

- `get_share_limits()` -> `{"max_targets": 10, "per_hour": 60}`. `max_targets` konstanta server (`private.share_max_targets()`), tidak bisa diubah dari Hub; `per_hour` mengikuti `private.rate_limits` aksi `post_share`.
- `search_share_targets(p_query, p_limit = 20)` (1–50) → baris campuran `kind` (`user`, `group`, `stock`), `room_id` (chat pemanggil yang sudah ada atau `null`), `user_id`, `username`, `display_name`, `avatar_url`, `is_verified`, `is_official`, `group_name`, `stock_code`, `can_send`, `reason`. Kueri kosong → kosong.
  - **Orang:** username (awalan) atau nama tampilan, tanpa diri sendiri, akun yang saling blokir, tamu, staf, dan profil terhapus. Akun resmi hanya tampil untuk akun resmi/staf atau bila DM-nya sudah ada. `reason`: `dm_not_allowed` (kebijakan DM menolak, `can_send` false), `cannot_send` (DM ada tapi tidak bisa dikirimi), `message_request` (`can_send` true, pesan pertama menjadi permintaan pesan).
  - **Grup:** hanya grup yang diikuti; `group_admins_only` bila grup hanya-admin dan pemanggil anggota biasa.
  - **Saham:** server tidak menyimpan nama saham (milik OLT), jadi yang dicocokkan adalah kueri empat huruf sebagai kode saham, indeks di `private.market_instruments` (kode atau nama), dan room saham yang sudah ada (awalan kode). Pencarian nama saham tetap lewat `stockSearch` aplikasi, lalu dikirim sebagai `stock_code`. `room_disabled` bila room kode itu ditutup.
  - Chat CS tidak pernah ditampilkan.
- `share_post_to_targets(p_post_id, p_targets, p_body = null)`: `p_targets` array 1–`max_targets` objek berisi tepat satu dari `room_id`, `user_id`, `stock_code`, plus `client_id` (uuid). Mengembalikan satu baris per tujuan: `target_index`, `kind` (`room`, `user`, `stock`), `target`, `room_id`, `status` (`sent`/`failed`), `error_code`, `message_id`.
  - `user_id` memakai aturan `get_or_create_direct_room` (blokir, kebijakan DM, permintaan pesan, akun resmi), `stock_code` memakai `join_stock_room`, `room_id` harus chat yang diikuti (bukan chat CS). Setiap tujuan diproses dalam savepoint: gagal di satu tujuan tidak membatalkan yang lain, dan chat yang dibuat untuk tujuan gagal ikut dibatalkan.
  - Idempoten per `client_id` (sama seperti `send_message`): kirim ulang mengembalikan pesan lama tanpa memakai kuota. Chat yang sama dua kali dalam satu panggilan → `duplicate_target`.
  - Setiap tujuan yang terkirim memakai satu kuota `post_share` (60 per jam). Di dalam panggilan ini pemeriksaan konten berulang (`duplicate_content`) dilewati karena catatan yang sama ke banyak tujuan memang disengaja; pesan biasa tetap diperiksa.
  - Error seluruh panggilan: `401 not_authenticated`, `400 invalid_post`, `400 invalid_targets`, `400 too_many_targets`. `error_code` per tujuan: `invalid_target`, `duplicate_target`, `not_member`, `blocked`, `dm_not_allowed`, `official_no_dm`, `user_not_found`, `invalid_stock_code`, `room_disabled`, `group_admins_only`, `post_not_found`, `share_not_allowed`, `rate_limited`, serta error kirim pesan lain (`user_muted`, `consent_required`, `content_blocked`, …).
- `share_post_to_chat` (satu room) tetap ada untuk aplikasi lama.

### Baris baru

- `feed_post`: `is_bookmarked`, `hashtags text[]`, `is_bot` (postingan dari API bot integrasi, dari `private.post_is_bot` milik agen P), `author_is_official`.
- `feed_post`, `thread_comment`, `chat_message` (sejak `0083`): `moderation_status` = `visible` | `held` | `hidden` **hanya bila penulis/pengirim adalah pemanggil**, selain itu null. Konten `held`/`hidden` hanya terlihat oleh penulisnya (RLS), jadi klien menampilkan label "Menunggu tinjauan" (`held`) atau "Disembunyikan moderator" (`hidden`) pada konten miliknya di feed, profil, thread komentar, dan chat.
- `chat_message`: `reactions jsonb` (`[{emoji, count, me}]`, `[]` bila kosong atau pesan dihapus), `shared_post jsonb` (null bila bukan bagikan postingan).

### Permintaan pesan DM

`get_my_rooms` tidak menampilkan room DM yang masih berupa permintaan untuk **penerima**, memakai `private.dm_request_pending(room, user)` dari agen S (dicek saat runtime; bila belum ada, semua room tampil seperti sebelumnya). Pengirim tetap melihat room-nya. `get_my_room(p_room_id)` tidak disaring agar layar permintaan tetap bisa membuka room.

### Akun resmi tidak menerima DM (`0144`)

Akun resmi adalah baris aktif di `cs.official_accounts` (sumber yang sama dengan `get_official_accounts`), dicek lewat `private.is_official_account(uuid)`. Akun yang hanya terverifikasi (`is_verified`) tidak terpengaruh dan tetap bisa di-DM. Pengecualian (`private.official_dm_exempt`): akun resmi itu sendiri, staf (`cs.is_staff`), dan `service_role`.

| Jalur | Perilaku untuk user biasa |
|---|---|
| `get_or_create_direct_room(p_other_user_id)` | DM **baru** ke akun resmi ditolak `403 official_no_dm`, jadi tidak ada permintaan pesan ke akun resmi. Room DM lama tetap dikembalikan agar riwayatnya bisa dibuka |
| `create_group_room`, `add_room_members` | Menyertakan akun resmi ditolak `403 official_no_dm` (seluruh panggilan, tidak ada anggota yang ditambahkan) |
| Kirim pesan ke room DM dengan akun resmi (`send_message`, `share_post_to_chat`, kartu saham, lampiran) | Ditolak trigger `messages_26a_official_no_dm` dengan `403 official_no_dm`. Kirim ulang pesan lama dengan `client_id` yang sama tetap idempoten. Riwayat tetap bisa dibaca |
| Akun resmi sendiri | Tetap boleh memulai DM, mengirim ke DM lama (pengumuman/balasan terakhir), dan membuat grup |
| Chat CS | Tidak berubah (trigger hanya untuk pesan tanpa `session_id`) |

`get_profile` dan `search_profiles` kini mengembalikan kolom `is_official boolean`, sehingga klien tidak perlu menebak dari daftar akun resmi. Akun resmi yang dinonaktifkan (`disabled_at`) tidak lagi dihitung resmi dan kembali bisa di-DM.

### Daftar pengikut dan yang diikuti (`0148`)

`get_follow_list(p_user_id uuid, p_kind text, p_cursor text = null, p_limit integer = 30)` → `table(id, username, display_name, avatar_url, is_verified, is_official, is_me, is_following, follows_me, followed_at, cursor)` (authenticated).

- `p_kind`: `followers` (yang mengikuti `p_user_id`) atau `following` (yang diikuti `p_user_id`). Urutan terbaru mengikuti dulu; `followed_at` = waktu mulai mengikuti.
- Paginasi keyset: kirim `cursor` baris terakhir sebagai `p_cursor`. `p_limit` 1–50.
- Penanda dari sudut pandang pembaca: `is_me` (baris diri sendiri), `is_following` (saya mengikuti orang ini, untuk tombol Ikuti/Mengikuti), `follows_me` (orang ini mengikuti saya, untuk "Ikuti balik").
- Disembunyikan: akun terhapus, tamu, staf CS, akun yang di-ban, dan akun yang saling blokir dengan pembaca. Karena itu jumlah baris bisa lebih sedikit dari `follower_count`/`following_count`.
- Error: `400 invalid_kind`, `400 invalid_cursor`, `404 user_not_found` (pengguna tidak ada, terhapus, tamu, atau saling blokir dengan pembaca), `401 not_authenticated`.

### Popup dan notifikasi info saling terhubung (`0185`)

- `record_banner_event`: event `click` pada banner apa pun, atau `impression` pada banner `popup`, mengisi `read_at` notifikasi `announcement` milik pengguna itu yang payload-nya membawa `banner_id` banner tersebut. Perubahan ini sampai ke klien lewat realtime (UPDATE pada `public.notifications`).
- `seen_at` di `get_client_config().banners` kini memakai waktu terbaru antara impression dan event `opened`/`tapped` (`report_notification_event`) pada notifikasi banner itu. `read_at` tidak dipakai.
- Indeks `notifications_banner_idx` (`user_id`, `payload ->> 'banner_id'`).

### Batas teks banner dan notifikasi (`0184`)

- `admin_save_banner`: judul 1–120 (`invalid_title`), isi strip ≤ 300 dan popup ≤ 5000 (`invalid_body`). Constraint tabel `app_banners_body_length` mengikuti tampilan.
- `community_save_campaign`: judul 3–120, isi 3–500.
- Notifikasi info: `private.app_notices` judul ≤ 120 dan isi ≤ 5000. Payload `public.notifications` dan push hanya membawa `private.notice_preview(body)`, yaitu ≤ 280 karakter dan diakhiri `…` bila dipotong, ditambah `body_truncated: true`. `get_app_notice` mengembalikan judul dan isi lengkap dari `private.app_notices`.

### Riwayat banner per akun dan rasio gambar (`0183`)

- `private.app_banners.image_ratio` (`portrait` 4:5 / `square` 1:1, hanya bila ada gambar). `admin_save_banner(..., p_image_ratio)` menjadi parameter terakhir; nilai lain → `400 invalid_image_ratio`. Bila tidak dikirim dan gambar sama, rasio lama dipertahankan. `admin_banners()` dan `get_client_config().banners` membawa `image_ratio` bila ada.
- `p_app_version` boleh membawa nomor build (`0.1.53+54`); perbandingan min/maks memakai `0.1.53`.

- Bila pemanggil login, setiap banner di `get_client_config().banners` membawa `seen_at` (impression terakhir user itu) dan `dismissed_at` (dismiss terakhir) bila ada, dari `private.app_banner_events`. Kunci tidak dikirim bila kosong, dan tamu tidak pernah menerimanya.
- `get_client_config().config.viewer_id` berisi `auth.uid()` yang dipakai menyusun respons (`null` untuk tamu). Klien memakainya untuk mengabaikan konfigurasi yang disusun untuk user lain, misalnya respons tamu yang tiba setelah login.
- `private.app_banner_maintenance()` tetap menghapus event yang lebih tua dari `banners.events_retention_days` (bawaan 180), kecuali event `impression`/`dismiss` terakhir per user pada banner yang belum berakhir.
- Klien yang memakai riwayat ini: library `rendezvous_community` 1.41.0.

### Notifikasi info Banner & Popup (`0182`)

`admin_save_banner(..., p_notify => true)` pada banner baru membuat baris `private.app_notices` (judul, isi, tautan, label tombol, gambar, level, sasaran). Notifikasi ini terpisah dari kampanye Komunitas: `cs.banner_campaign` dari `0180` dihapus, dan kampanye dari banner yang belum terkirim dibatalkan.

- **Status:** `pending` (bila `banners.notice_four_eyes` = true), `scheduled` (banner belum mulai), `queued`, `sending`, `sent`, `rejected`, `cancelled`, atau `failed`.
- **Pengiriman:** cron `app-notices` (15 detik) mengirim bertahap (`integration.broadcast_batch_size`) ke profil aktif sesuai sasaran (`all`/`new_users`), tanpa akun `official:%` dan `cs-staff:%`.
  - Setiap penerima mendapat `public.notifications` bertipe `announcement` dengan payload `notice_id`, `banner_id`, `title`, `body`, `level`, `link_url`, `cta_label`, `image_url`, dan `sent_at`.
  - Push dikirim lewat pemicu notifikasi biasa (data membawa `notice_id`), dan preferensi notifikasi pengumuman milik nasabah tetap dihormati.
- **RPC Hub** (Super Admin dan `product`):
  - `admin_banner_notices(p_limit)` dan `admin_banner_notice_preview(p_audience, p_audience_days)` → `{recipients, four_eyes}`.
  - `admin_review_banner_notice(p_id, p_approve, p_note)`: bukan pembuatnya; penolakan wajib alasan 5–500 karakter.
  - `admin_cancel_banner_notice(p_id)`.
  - `admin_banners()` memuat `notice` terbaru per banner, termasuk `recipients`, `opened`, dan `tapped`.
  - Menghapus banner membatalkan notifikasinya yang belum terkirim.
- **RPC aplikasi:** `get_app_notice(p_id)` (authenticated) mengembalikan isi info hanya bagi pengguna yang menerimanya; selain itu `404 notice_not_found`.
- **Audit:** `banner.notice_create`, `banner.notice_approve`, `banner.notice_reject`, `banner.notice_cancel`. Pengaturan `banners.notice_four_eyes` hanya bisa diubah Super Admin lewat `admin_set_setting`.

### Tab filter Stream dari server (`0149`, `0152`, `0180`)

Tab Stream disimpan di `public.feed_filters` dan sejak `0180` tetap empat tab bawaan: `latest` (Terbaru), `top` (Teratas), `media` (Grafik & Media), `polls` (Polling), dengan constraint `feed_filters_builtin`. Tab tidak bisa ditambah, dihapus, diubah, atau diurutkan; Hub (**Komunitas → Tab Stream**, peran `cs_super_admin`/`product`) hanya bisa menyalakan atau mematikannya, tanpa rilis library atau aplikasi. Tabel tidak bisa dibaca langsung (RLS, tanpa grant).

| Kolom | Isi |
|---|---|
| `key` | `latest`, `top`, `media`, atau `polls` |
| `label_en`, `label_id` | label tab, 1–40 karakter |
| `sort` | `latest` atau `top` |
| `content` | `media` (lampiran dengan `path`), `poll` (punya polling), atau null (semua post) |
| `icon` | nama ikon huruf kecil, mis. `schedule`, `trending_up`, `image`, `poll` |
| `position`, `enabled` | urutan dan status |

- `get_feed_filters()` → `table(key, label_en, label_id, sort, content, icon, position)` (authenticated): filter aktif urut `position`.
- `get_feed(..., p_filter text = null)`: parameter ke-9 yang baru. Bila diisi, urutan dan isi diambil dari baris filter. `p_sort` dan `p_media_only` diabaikan; filter tidak dikenal atau nonaktif ditolak `400 invalid_filter`. Filter berurutan `top` memakai cursor `o:<offset>` seperti `p_sort = 'top'`. Panggilan lama tanpa `p_filter` (4, 7, atau 8 argumen) tetap jalan.
- RPC Hub (`cs_api`): `admin_feed_filters()` dan `admin_set_feed_filter_enabled(p_key, p_enabled)` (audit `feed_filter.enabled`, hanya bila status berubah; key tak dikenal `404 filter_not_found`). `admin_save_feed_filter`, `admin_reorder_feed_filters`, dan `admin_delete_feed_filter` dihapus di `0180`.
- Analitik (`0152`): `feed_open` kini menyimpan properti `filter`.

### Indeks dan kode berstrip (`0150`, `0151`, `0153`)

Selain kode saham biasa (`^[A-Z][A-Z0-9]{1,11}$`), server mengenal **instrumen** terdaftar di `private.market_instruments`. Saat ini jenisnya `index`. Daftar awalnya sama dengan 46 indeks IDX di OLT, dengan urutan yang sama (`0153`): COMPOSITE, LQ45, JII, MBX, DBX, KOMPAS100, BISNIS-27, SRI-KEHATI, ISSI, IDX30, …, IDXVESTA28, IDXCMDTY20. Alias ada di `private.market_instrument_aliases`, mis. `IHSG` dan `JCI` untuk COMPOSITE, `SRIKEHATI` untuk SRI-KEHATI, dan `IGRADE` untuk I-GRADE.

- **Format kode:** 2–24 karakter `^[A-Z][A-Z0-9]{0,19}(-[A-Z0-9]{1,19})*$`, jadi boleh memakai tanda strip.
- **Kode berstrip harus terdaftar.** Kode berstrip yang tidak terdaftar jatuh ke bagian sebelum strip, sehingga `$BBCA-nya` tetap ditandai `BBCA`, sedangkan `$SRI-KEHATI` dan `$sri-kehati-nya` ditandai `SRI-KEHATI`.
- **Alias selalu diarahkan ke kode utama:** di tag postingan, feed (`get_feed('stock', 'IHSG')` sama dengan COMPOSITE), pantau dan bisukan (trigger mengubah kode sebelum disimpan; kode tidak valid ditolak `23514 invalid_stock_code`), room diskusi, kartu saham di chat, sentimen, statistik, sematan postingan resmi, segmen kampanye, dan target push integrasi.
- **Pencarian:** pencarian saham juga menemukan indeks lewat kode, alias, atau nama. Item hasil kini punya `kind` dan `name` (null untuk saham biasa).
- `get_market_instruments()` → `table(code, kind, name, description, aliases text[], position, room_enabled)` (authenticated): indeks aktif untuk klien, dipakai library untuk label "Indeks", saran `$`, dan alias.
- **Room indeks** dibuat otomatis seperti room saham (`join_stock_room`). Bila `room_enabled = false`, `join_stock_room` menolak `403 room_disabled` dan `get_stock_room_state` mengembalikan `room_enabled: false`. Slow mode, sematan, dan moderator room dikelola dari halaman Room saham di Hub, yang kini menerima kode berstrip dan alias.
- **RPC Hub** (`cs_api`, izin `community.moderate`):
  - `community_instruments()`: daftar beserta pemakaian: jumlah post, post 7 hari, pemantau, room, dan anggota room.
  - `community_instrument_check(p_code, p_aliases)`: cek bentrok sebelum simpan. Hasilnya menandai kode yang sudah punya post, pemantau, atau room, yang sudah jadi kode atau alias instrumen lain, dan yang berformat kode saham.
  - `community_save_instrument(p_code, p_name, p_aliases, p_description, p_position, p_enabled, p_room_enabled)`, `community_reorder_instruments(p_codes)`, dan `community_delete_instrument(p_code)`.
- **Efek simpan dan hapus:** menyimpan menandai ulang postingan lama yang menyebut kode atau aliasnya, lalu memindahkan pemantau, bisuan, room, statistik sebutan, sematan postingan resmi, dan segmen kampanye alias ke kode utama. Menghapus mengembalikan tag ke aturan biasa. Semua tercatat di audit (`community.instrument_save`, `community.instrument_reorder`, `community.instrument_delete`).
- **Arti nonaktif:** instrumen nonaktif tidak muncul di `get_market_instruments` dan pencarian, tetapi kodenya tetap dikenali untuk tag.

### Hapus chat, hapus grup, dan edit pesan (`0154`)

Room CS (`type = 'support'`, termasuk semua pesan yang punya `session_id`) tetap terkunci di server. Pengguna tidak bisa menghapus, menyembunyikan, mengosongkan, meninggalkan, maupun mengedit room atau pesannya.

- **Hapus chat untuk saya:** `hide_room(p_room_id)` mengisi `chat_members.hidden_at` dan `cleared_at` milik pemanggil saja. Room `direct`, `group`, dan `stock` diizinkan. Room CS ditolak `400 cannot_hide_support`, dan bukan anggota ditolak `404 not_member`. Kedua kolom tidak bisa diubah langsung lewat tabel.
  - Room tersembunyi tidak muncul di `get_my_rooms` dan `get_my_room` sampai ada pesan baru.
  - Membuka lagi lewat `get_or_create_direct_room` atau `join_stock_room` memunculkan room, tetapi riwayatnya tetap kosong.
  - Pesan dengan `created_at <= cleared_at` tidak dikirim ke pengguna itu: `get_messages`, `get_message_ids`, `get_messages_by_ids`, preview daftar chat, `get_room_previews`, kutipan balasan, `get_unread_counts`, dan `get_unread_chat_count`.
  - Room saham hanya disembunyikan, keanggotaan tetap. Keluar tetap lewat `leave_room`.
  - Notifikasi pesan room itu ditandai terbaca, dan event `room_removed` (`reason: hidden`) dikirim ke topik `user:<uid>` supaya perangkat lain ikut menghapus room dari daftar.
- **Hapus grup:** `delete_group(p_room_id)` khusus `owner`. Room selain grup ditolak `400 not_group`, dan selain owner (termasuk admin dan bukan anggota) ditolak `403 forbidden`.
  - Pesan diarsipkan ke `private.content_archive` seperti `delete_message`, lalu dicatat di audit `chat.group_delete` dengan nama, jumlah anggota, dan jumlah pesan yang diarsipkan.
  - Event `room_deleted` dikirim ke `room:<id>`, dan `room_removed` (`reason: group_deleted`, `actor_id`, `actor_name`) dikirim ke setiap anggota. Setelah itu room dihapus.
- **Edit pesan:** `edit_message(p_message_id, p_body)` mengembalikan baris `chat_message` terbaru.
  - Hanya pengirim yang boleh (`403 forbidden`).
  - Hanya pesan teks yang belum dihapus, bukan pesan sistem, event grup, atau pesan berlampiran (`400 not_editable`).
  - Pesan CS ditolak `409 support_message_locked`.
  - Batas waktu memakai `content.edit_minutes`, sama dengan edit komentar. Lewat batas ditolak `409 edit_window_closed`.
  - Isi baru melewati validasi yang sama dengan kirim pesan: kosong (`empty_body`), maksimal 4000 karakter (`body_too_long`), kata terlarang, content safety, integritas, dan kill switch. Edit juga memakai rate limit `content_edit`. Mention baru dari edit tidak mengirim notifikasi.
  - Isi lama disimpan di `private.content_edits` (`target_type = 'message'`), dan Hub bisa membacanya lewat `cs_api.community_edit_history('message', id)`. Sejak `0156`, aturannya sama dengan membuka isi pesan: pesan CS ditolak `404 content_not_found`, DM atau grup yang tidak dilaporkan, ditandai, atau dimoderasi ditolak `403 private_message_forbidden`, dan setiap pembukaan riwayat pesan privat tercatat di audit `community.private_message_edits_view`.
  - Aturan yang sama ditegakkan trigger untuk `UPDATE` langsung ke `messages.body`.
  - Event realtime `message` membawa isi baru dan `edited_at`. Bila yang diedit pesan terakhir, preview room ikut berubah dan event `message_edited` (`message_id`, `preview`) dikirim ke `room:<id>`.
- **Pratinjau saat dihapus (`0179`):** trigger `messages_62_delete_preview` mengganti `chat_rooms.last_message_preview` menjadi `[pesan dihapus]` bila pesan yang dihapus adalah pesan terakhir room (dicocokkan lewat `last_message_at` dan pengirim), lalu mengirim `room_activity` ke `user:<uid>` setiap anggota DM/grup supaya daftar chat dimuat ulang. Tes: `supabase/tests/156_deleted_message_preview_test.sql`.
- **Kunci yang dipertahankan:** `delete_message` menolak pesan CS (`409 support_message_locked`), dan `leave_room` menolak room CS (`400 cannot_leave_support`).
- **Keluar room (`0157`):** setelah `leave_room` berhasil, event `room_removed` (`reason: left`) dikirim ke topik `user:<uid>` supaya perangkat lain milik pengguna yang sama ikut membuang room dari daftar.
- **Analitik:** event `hide_room`, `delete_group`, dan `edit_message` diterima.

### Sematkan chat (`0193`)

Sematan bersifat pribadi per anggota (`chat_members.pinned_at`) dan tidak bisa diubah langsung lewat tabel.

- `set_room_pinned(p_room_id, p_pinned boolean)` → `timestamptz`: `pinned_at` baru, atau `null` setelah dilepas.
  - Menyematkan room yang sudah tersemat mengembalikan `pinned_at` awal; melepas yang tidak tersemat mengembalikan `null`. Keduanya tanpa event.
  - Bukan anggota, atau room yang sedang tersembunyi bagi pemanggil, ditolak `404 not_member`. Room CS ditolak `400 cannot_pin` karena selalu di atas. `p_pinned` kosong ditolak `400 invalid_pinned`.
  - Maksimal `rooms.pin_limit` (bawaan 3) room di luar CS. Sematan berikutnya ditolak `409 pin_limit`.
  - Setiap perubahan mengirim event `room_pinned` (`room_id`, `pinned_at`, `null` bila dilepas) ke topik `user:<uid>`.
- `hide_room` melepas sematan. Keluar room, dikeluarkan, hapus grup, dan hapus akun menghapus baris anggotanya, jadi sematannya ikut hilang.
- `chat_room_summary.pinned_at` dikirim oleh `get_my_rooms` dan `get_my_room` (selalu `null` untuk room CS). `get_room_previews` juga membawa `pinned_at` dan `cursor` yang sama.
- **Urutan `get_my_rooms`:** room CS, lalu room tersemat urut `pinned_at` terbaru (tidak naik-turun karena pesan baru), lalu room lain urut `coalesce(last_message_at, created_at)` terbaru dan `id`.
- **Halaman:** tanpa cursor, hasilnya semua room tersemat ditambah paling banyak `p_limit` room CS dan room tak tersemat. Room tersemat tidak memakan limit. Dengan cursor, hanya room CS dan room tak tersemat yang dimuat. Halaman berikutnya tetap memakai `cursor` baris terakhir.
  - Format `cursor`: room CS `1|<waktu>|<id>`, room tak tersemat `0|<waktu>|<id>`, dan room tersemat `1|1970-01-01T00:00:00.000000Z|00000000-0000-0000-0000-000000000000`. Cursor room tersemat berarti "lanjut dari room tak tersemat paling atas", sehingga baris tersemat di posisi terakhir tetap aman dipakai sebagai cursor.
  - Klien sebaiknya mengurutkan sendiri dengan aturan yang sama, bukan dengan string `cursor`.
- Tes: `supabase/tests/171_room_pins_test.sql`.

### Komentar dihapus tanpa jejak (`0155`)

- Komentar yang dihapus, oleh penulis maupun moderator, tidak lagi dikirim ke klien. `get_comment_thread` (semua urutan `0142`) dan `private.thread_comments` tidak memuat placeholder. Membuka thread dari komentar terhapus ditolak `404 comment_not_found`.
- Saat dihapus, balasan langsung naik ke induk terdekat yang masih ada. Bila tidak ada induk, balasan itu menjadi komentar tingkat atas. `parent_id`, `path`, dan `depth` seluruh turunannya disesuaikan. Komentar yang sudah terhapus sebelum migrasi ikut dirapikan.
- `comment_count` post dan `reply_count` komentar induk tidak menghitung komentar terhapus.
- Baris komentar, arsip moderasi (`private.content_archive`), dan audit tetap seperti sebelumnya. Komentar yang dipulihkan moderator kembali sebagai komentar tanpa balasan.

### Kontrol komentar (`0169`)

Pemilik post bisa mematikan komentar atau membatasi siapa yang boleh berkomentar, sebagai pengaturan akun maupun per post, dan bisa mematikan komentar di semua postingan sekaligus (`0170`). Library: `rendezvous_community` 1.31.0 (saklar semua komentar: 1.33.0).

| Nilai `comment_audience` | Yang boleh berkomentar (selain pemilik) |
|---|---|
| `everyone` (bawaan) | Semua orang yang tidak saling memblokir dengan pemilik |
| `following` | Orang yang diikuti pemilik (`follows.follower_id = pemilik`) |
| `followers` | Pengikut pemilik (`follows.following_id = pemilik`) |
| `following_and_followers` | Salah satu dari dua di atas |
| `off` | Tidak ada, termasuk pemilik. Hanya untuk post, tidak untuk pengaturan akun |

- **Penyimpanan:** enum `public.comment_audience`, kolom `public.posts.comment_audience` (not null, bawaan `everyone`, sehingga semua post lama terbuka), dan tabel `private.comment_preferences` (satu baris per user, tidak boleh `off`, RLS aktif, hanya lewat RPC). Pengaturan akun dibaca oleh `create_post` saat `p_comment_audience` kosong. Mengubah pengaturan akun tidak menyentuh post yang sudah terbit.
- **Penegakan:** trigger `comments_25_comment_audience` (BEFORE INSERT, setelah cek post dan blokir di `comments_20_before_insert`) menolak komentar dan balasan di semua tingkat, baik lewat `create_comment` maupun insert REST langsung: `403 comments_off` dan `403 comments_restricted`. Pengguna yang saling memblokir tetap ditolak `403 blocked` oleh trigger lama.
- **Komentar disembunyikan, tidak dihapus:** policy RLS restrictive `comments_hidden_when_off` menyembunyikan semua komentar post yang `off` dari role `authenticated` (termasuk pemilik), sehingga `get_comment_thread` mengembalikan daftar kosong, komentar tidak terbaca lewat REST maupun Realtime, dan `top_comment` kosong. Saat dinyalakan lagi, komentar lama muncul kembali. Fungsi Hub (`cs_api`, security definer) tetap melihat semuanya.
- **Field baru di `feed_post`** (semua RPC yang memakai `private.feed_posts`: `get_feed`, `get_post`, pencarian, bookmark, `create_post`, `edit_post`, dan lainnya):
  - `comment_audience`: pengaturan post, hanya untuk pemilik (null untuk orang lain);
  - `can_comment`: apakah pengguna yang sedang login boleh berkomentar;
  - `comment_restriction`: null bila boleh, `off` saat komentar mati, nama audiens bila dibatasi, `blocked` bila saling memblokir.
  - `comment_count` bernilai null untuk bukan pemilik saat komentar mati. Pratinjau post yang dibagikan ke chat (`private.shared_post_preview`) ikut menyembunyikannya.
- **RPC baru:**
  - `get_comment_settings()` → `{"audience"}`;
  - `set_comment_audience(p_audience)` → `{"audience"}`; `400 invalid_comment_audience` untuk nilai tidak dikenal atau `off`;
  - `set_post_comment_audience(p_post_id, p_audience)` → `setof feed_post`; `404 post_not_found` (termasuk post terhapus), `403 forbidden` bila bukan pemilik, `400 invalid_comment_audience`.
- **`create_post`** mendapat parameter keenam `p_comment_audience text default null` (fungsi 5 parameter diganti). Pemanggilan lama tetap jalan karena parameternya punya default. Kolom `comment_audience` boleh diisi saat insert REST, tetapi tidak bisa diubah lewat REST (`42501`).
- **Matikan semua komentar (`0170`):** kolom `private.comment_preferences.all_off` (bawaan false) mematikan komentar di **semua** post pemilik, lama maupun baru, tanpa menyentuh `posts.comment_audience`.
  - Audiens efektif = `off` bila `all_off`, selain itu nilai per post (`private.effective_comment_audience`). Trigger, policy `comments_hidden_when_off` (lewat `private.comments_off_post_ids`), `feed_post`, dan `shared_post_preview` memakai audiens efektif.
  - Saat `all_off` dimatikan, setiap post kembali ke pengaturannya sendiri: `everyone` terbuka lagi, `off` per post tetap mati, audiens terbatas tetap terbatas. Komentar lama muncul kembali.
  - Post baru selama `all_off` aktif tetap menyimpan audiens akun (`comment_preferences.audience`), jadi terbuka sesuai pilihan itu setelah saklar dimatikan. `set_post_comment_audience` tetap bisa dipanggil, tetapi baru berpengaruh setelah saklar dimatikan.
  - `feed_post.comments_off_by_account` bernilai true/false hanya untuk pemilik (null untuk orang lain). Pembaca melihat `comment_restriction = off` seperti post yang dimatikan biasa.
  - RPC: `get_comment_settings()` → `{"audience", "all_off"}`; `set_all_comments_off(p_off boolean)` → `{"audience", "all_off"}`, `400 invalid_comment_setting` bila `p_off` null. `export_my_data` menyertakan `comments_all_off`.
  - Tes: `supabase/tests/147_comment_controls_account_off_test.sql`.
- **Ekspor data:** `export_my_data` menyertakan `comment_audience` (pengaturan akun) dan `comment_audience` tiap post.
- **Tes:** `supabase/tests/146_comment_controls_test.sql`.

### Siapa yang bisa menyebut saya (`0172`)

Pengguna memilih siapa yang boleh menyebutnya dengan `@`. Library: `rendezvous_community` 1.35.0.

| `policy` | Yang mention-nya memberi notifikasi |
|---|---|
| `everyone` (bawaan) | Semua orang yang tidak saling memblokir |
| `following` | Orang yang diikuti pemilik (`follows.follower_id = pemilik`) |
| `none` | Tidak ada |

- **Penyimpanan:** tabel `private.mention_preferences` (satu baris per user, hanya untuk `following`/`none`; memilih `everyone` menghapus baris), RLS aktif, hanya lewat RPC.
- **Penegakan:** `private.notify` membuang notifikasi bertipe `mention` bila `private.mention_allowed(pelaku, penerima)` false. Ini satu titik untuk semua sumber mention: post (`post_mentions`), komentar, dan room saham. Staf dan akun resmi (`private.safety_exempt`) selalu diizinkan.
- **Teks tidak diubah:** `@nama` tetap tersimpan dan tampil apa adanya, dan baris `post_mentions` tetap dibuat. Yang dicegah hanya notifikasi (in-app dan push). Mention di komentar untuk pemilik post atau penulis komentar induk tetap sampai sebagai notifikasi `reply`.
- **Autocomplete:** `search_profiles` mendapat kolom `can_mention boolean`. Pengguna yang membatasi mention tetap muncul di pencarian (misalnya untuk diajak chat atau ditambahkan ke grup). Saran `@` di klien menyaring baris yang `can_mention = false`.
- **RPC:** `get_mention_policy()` → `{"policy"}`; `set_mention_policy(p_policy text)` → `{"policy"}`, `400 invalid_policy` untuk nilai lain atau null. Keduanya `authenticated`. `export_my_data` menyertakan `mention_policy`.
- **Chat:** di room saham, mention dan cashtag aktif. Di grup (library 1.36.0) hanya mention, dan sarannya hanya anggota grup. Di DM dan chat CS, kolom ketik tidak memberi saran `@`/`$` dan bubble tidak menautkannya (library 1.35.0).
- **Tes:** `supabase/tests/149_mention_policy_test.sql`.

### Mention di grup (`0173`)

`private.messages_after_insert` kini membuat notifikasi `mention` di grup:

- Yang diberi tahu hanya **anggota grup** yang disebut di `body` (maksimal `notifications.mention_room_max` nama pertama, sama dengan room saham), bukan pengirim, tidak terhapus, tidak membisukan pengirim (`public.mutes`), dan mengizinkan mention dari pengirim (`private.mention_allowed`, `0172`). Nama di luar grup diabaikan.
- Anggota yang disebut mendapat notifikasi `mention` (payload `room_id`, `room_type: group`, `room_name`, `message_id`, `snippet`; digabung per room lewat `mention:room:<id>`) **sebagai pengganti** notifikasi `message`, termasuk saat ia membisukan grup itu, seperti di WhatsApp. Push-nya berjudul "X menyebut Anda di <nama grup>".
- Anggota lain tetap mendapat notifikasi `message` biasa bila tidak membisukan grup. Bila mention ditolak pengaturan, atau orang yang disebut membisukan pengirim, ia diperlakukan seperti anggota lain.
- Hanya pesan `visible` yang tidak terhapus. Event grup (`group_event`) dan DM tidak berubah.
- **Tes:** `supabase/tests/150_group_mentions_test.sql`.

### Pantau otomatis dari watchlist trading (`0229`)

Saklar per akun "saham yang ditambahkan ke watchlist ikut dipantau", bawaan mati. Saklarnya disimpan server supaya sama di semua perangkat; yang menambah dan menghapus pantauan adalah aplikasi host, bukan server.

- **Penyimpanan:** tabel `private.watchlist_preferences` (`user_id`, `auto_watch`), RLS aktif, hanya lewat RPC. Ikut terhapus saat akun dihapus (trigger `profiles_73_watchlist_preferences_forget`).
- **RPC:** `get_watchlist_auto_watch()` → `{"enabled"}` (`false` bila belum diatur); `set_watchlist_auto_watch(p_enabled boolean)` → `{"enabled"}`, `400 invalid_value` untuk null. Keduanya `authenticated`. `export_my_data` menyertakan `watchlist_auto_watch`.
- **Tulis pantauan massal:** klien boleh menyisipkan sampai 100 baris `stock_watchers` sekali kirim lewat PostgREST (`on_conflict=user_id,stock_code`, `Prefer: resolution=ignore-duplicates`) dan menghapus dengan `user_id=eq.<saya>&stock_code=in.(...)`. Tidak ada rate limit di tabel ini. Kode dinormalkan trigger (huruf besar, tanpa `$`, alias ke kode utama), jadi `bbca` dan `BBCA` dalam satu batch tetap satu baris. Satu kode tidak valid menggagalkan seluruh batch dengan `23514 invalid_stock_code`. Hapus mencocokkan kode yang sudah tersimpan (kode utama), bukan alias.
- **Tes:** `supabase/tests/205_watchlist_auto_watch_test.sql`.

### Hapus akun lalu login lagi (`0174`)

Hapus akun (`delete_my_account`) boleh dilakukan berkali-kali. Setelah jeda bergabung lagi (`0175`, di bawah), login berikutnya lewat auth-bridge mengaktifkan kembali profil yang sama (ID dari login OLT), dengan `trust_level` 0 dan `created_at` baru, sehingga semua batasan akun baru berlaku lagi.

| Yang terjadi saat akun dihapus | Setelah login lagi |
|---|---|
| Post, komentar, pesan dikosongkan; salinan di `private.content_archive` | Tidak kembali |
| Follow dua arah, reaksi, keanggotaan chat, notifikasi, persetujuan dokumen hukum dihapus | Mulai dari nol; dokumen hukum harus disetujui lagi |
| Blokir dan mute **yang dibuat pengguna itu** dihapus | Tidak kembali |
| Blokir dan mute **dari orang lain terhadap pengguna itu** tetap disimpan (sejak `0174`) | Tetap berlaku: tidak bisa DM, berkomentar, atau tampil ke orang yang memblokirnya |
| Sanksi moderator (`private.user_sanctions`), laporan, dan penghitung rate limit tidak disentuh | Ban dan mute tetap berlaku; `upsert_olt_profile` mengembalikan `banned` |
| Permintaan DM yang ditolak (`private.dm_requests`) tetap ada, karena room DM dicari lewat pasangan ID | Tetap ditolak |

Sebelum `0174`, blokir dan mute dari orang lain ikut terhapus, sehingga orang yang diblokir bisa lolos dengan menghapus akun lalu login lagi. Tidak ada batas jumlah hapus akun karena hapus akun adalah hak privasi pengguna. Login dibatasi per IP dan per pengguna oleh auth-bridge. Tes: `supabase/tests/151_delete_account_keeps_others_blocks_test.sql`.

#### Jeda bergabung lagi (`0175`)

- **Pengaturan:** `account.rejoin_cooldown_hours` di `private.settings`, bawaan 72 jam, `0` = tanpa jeda. Diatur dari Hub: menu Kebijakan konten (`/compliance/content`), tab Kategori, lewat draf dan persetujuan empat mata seperti kebijakan lain (`cs_api.compliance_set_rejoin_cooldown_hours(p_hours)`, 0–720, peran `compliance`, audit `content_rule.rejoin_cooldown_hours`). Nilainya tercatat di riwayat versi kebijakan dan ikut di `compliance_content_rules` sebagai `rejoin_cooldown_hours`.
- **Penegakan:** `upsert_olt_profile` tidak mengaktifkan kembali profil yang `deleted_at + jeda > now()`. Fungsi ini mengembalikan profil yang masih terhapus beserta `rejoin_at`, dan tidak menyimpan ulang email. Auth-bridge lalu menolak login dengan `403 account_rejoin_cooldown` (`retry_at`, header `Retry-After`) tanpa menautkan rekening OLT. Bila akun juga di-ban, yang dikembalikan `user_banned`.
- **Klien:** `get_client_config().config.account_rejoin_cooldown_hours` dipakai library 1.38.0 untuk menyebut lama jeda di dialog hapus akun. Saat login ditolak, library menampilkan sisa waktu dan tombol Hubungi CS (pengaduan tamu), lalu mengingat penolakan itu sampai `retry_at` supaya tidak memanggil auth-bridge berulang kali.
- **CS:** selama jeda, chat CS di dalam app ikut tertutup (sama seperti akun yang di-ban). Nasabah tetap bisa menghubungi CS lewat pengaduan tamu tanpa login.
- **Sesi dari cache (`0177`):** auth-bridge menyimpan hasil penukaran token selama `VERIFY_CACHE_TTL` (60 detik), jadi tepat setelah hapus akun ia masih bisa menerbitkan JWT untuk profil yang sudah terhapus. `private.check_request` menolak setiap request PostgREST (selain `cs_api`) dari profil yang `deleted_at`-nya terisi dengan `403 account_rejoin_cooldown`. Tes: `supabase/tests/154_deleted_profile_requests_test.sql`.
- Tes: `supabase/tests/152_account_rejoin_cooldown_test.sql`, dan tes Go di `services/auth-bridge`.

### Kelola grup (`0146`)

Peran anggota grup ada di `chat_members.role`: `owner` (pembuat), `admin`, `member`. Semua RPC di bawah `authenticated`, hanya untuk room `type = 'group'` (selain itu `404 room_not_found`), dan bukan anggota ditolak `403 not_member`.

| RPC | Siapa | Catatan |
|---|---|---|
| `add_room_members(p_room_id, p_user_ids uuid[])` → `integer` | owner, admin | perilaku lama tetap (blokir, akun resmi `official_no_dm`, maks. 100 anggota); kini menulis pesan sistem `added` |
| `remove_room_member(p_room_id, p_user_id)` | owner: siapa pun selain dirinya; admin: hanya `member` | diri sendiri `400 use_leave_room`; target bukan anggota `404 member_not_found`; selain itu `403 forbidden`. Anggota yang dikeluarkan langsung kehilangan akses `get_messages`/`send_message` |
| `set_room_member_role(p_room_id, p_user_id, p_role)` | jadikan `admin`: owner, admin; jadikan `member`: owner | `p_role` hanya `admin`/`member` (`400 invalid_role`); peran owner tidak bisa diubah lewat RPC ini (`403 forbidden`); peran yang sama tidak menulis event |
| `transfer_room_ownership(p_room_id, p_user_id)` | owner | owner lama menjadi admin |
| `update_group_info(p_room_id, p_name = null, p_description = null, p_avatar_url = null)` | admin/owner, atau semua anggota bila `only_admins_edit = false` (`403 group_admins_only_edit`) | `null` = tidak diubah; `''` untuk deskripsi/foto = hapus. Nama 1–80 (`invalid_name`), deskripsi ≤ 500 (`invalid_description`), foto `http(s)://` ≤ 500 (`invalid_avatar`) |
| `update_group_settings(p_room_id, p_only_admins_send = null, p_only_admins_edit = null)` | owner, admin | bawaan `only_admins_send = false`, `only_admins_edit = true` |
| `leave_room(p_room_id)` | semua | perilaku lama tetap (owner digantikan admin paling lama, lalu anggota paling lama); kini menulis pesan sistem `left` dengan `new_owner_*` bila kepemilikan pindah |

Mengubah nama lewat `update public.chat_rooms` langsung tidak lagi diizinkan (`grant update (name)` dicabut), supaya pengaturan dan pesan sistem selalu berlaku. Trigger `messages_26b_group_admins_only` menolak pesan anggota biasa di grup `only_admins_send` dengan `403 group_admins_only` (kirim ulang `client_id` lama tetap idempoten).

`get_my_rooms`/`get_my_room` mengembalikan kolom tambahan `description`, `avatar_url`, `only_admins_send`, `only_admins_edit` (dua terakhir `null` untuk room selain grup).

**Pesan sistem grup.** Setiap perubahan menulis baris `messages` dengan `kind = 'group_event'`, `sender_id = null`, `body` kalimat bahasa Indonesia (untuk pratinjau daftar chat), dan `payload`:

| `event` | Kunci tambahan |
|---|---|
| `added` | `targets` (`[{id, name}]`, maks. 20), `count` |
| `removed`, `promoted`, `demoted`, `owner_changed` | `target_id`, `target_name` |
| `left` | `new_owner_id`, `new_owner_name` bila kepemilikan pindah |
| `renamed` | `name` |
| `description_changed`, `photo_changed` | `removed` (boolean) |
| `settings_changed` | `setting` (`only_admins_send`/`only_admins_edit`), `value` (boolean) |

Semua event membawa `actor_id` dan `actor_name`. Pesan sistem dibuat dengan klaim JWT dikosongkan sementara (pola `0040`), sehingga tidak terkena rate limit, persetujuan, dan filter pengirim; tetap disiarkan realtime dan dihitung sebagai belum dibaca, tetapi **tidak** membuat notifikasi/push (`messages_after_insert` melewati `kind = 'group_event'`). Klien yang belum mengenal `group_event` melihatnya sebagai teks biasa tanpa pengirim.

## Preferensi notifikasi (`0076`)

- Jenis (urutan = urutan di `get_notification_prefs` dan `config.notification_types`): `reply`, `mention`, `like`, `follow`, `message`, `announcement`, `appeal` (keputusan banding, sejak `0083`), `followed_post`, `watchlist_digest`, `moderation` (sejak `0087`, lihat [Notifikasi baru](#notifikasi-baru-0087)), lalu lima jenis OLT (sejak `0086`): `olt.trade`, `olt.funds`, `olt.market`, `olt.info`, `olt.promo`. Masing-masing `in_app` dan `push` (bawaan **aktif**, kecuali push `olt.promo` dan push `followed_post` yang **mati** sampai pengguna mengaktifkannya; pengguna tanpa pengaturan berperilaku persis seperti sebelumnya). `in_app` jenis `moderation` selalu aktif (`in_app_locked: true`; nilai `false` diabaikan).
- Pemetaan `kind` OLT (`private.notification_pref_type(kind, category)`): `olt.trade*`/`olt.order*` → `olt.trade` (Transaksi); `olt.deposit*`/`olt.withdrawal*`/`olt.rdn*` → `olt.funds` (Dana); `olt.price_alert*`/`olt.ipo*`/`olt.corporate_action*` → `olt.market` (Pasar); `olt.*` lain → `olt.info` (Info); pesan ber-`category` `promo` apa pun jenisnya → `olt.promo` (Promo). Kategori `important` **menembus** preferensi per jenis (in-app dan push) dan jam tenang; tetap hanya ke perangkat yang terdaftar.
- Sebelum `0086` semua `olt.*` memakai satu preferensi `olt.trade` (push saja). Migrasi `0086` menyalin `olt.trade` yang push-nya dimatikan ke `olt.funds`, `olt.market`, dan `olt.info` supaya pengguna yang sudah mematikan push OLT tetap tidak menerimanya. `olt.trade` kini juga punya `in_app` (pesan OLT bisa masuk kotak notifikasi sebagai `announcement` dengan `payload.source = 'olt'`).
- `in_app = false`: notifikasi tidak masuk kotak notifikasi; bila `push = true`, push tetap dikirim. `push = false`: push tidak diantrekan.
- **Chat CS dikecualikan**: notifikasi `message` dari room `support` selalu masuk dan selalu di-push (layanan nasabah, bukan sosial). Push uji Super Admin (`kind = 'test'`) tidak terkena preferensi maupun jam tenang.
- **Jam tenang** (WIB, bawaan mati): push yang dibuat di dalam jam tenang **ditunda** sampai jam tenang selesai (`available_at`), masa berlaku ikut digeser. Push tertunda dengan `collapse_key` sama hanya menyisakan yang terbaru. Notifikasi in-app tetap masuk seketika. Mendukung lintas tengah malam (22:00–06:00).
- Ditegakkan di trigger `push_queue_40_preferences` (BEFORE INSERT `private.push_queue`) dan `notifications_40_preferences`, jadi berlaku untuk semua jalur push (notifikasi, kampanye, API integrasi OLT) tanpa mengubah `push_enqueue`.
- `private.push_allowed(p_profile, p_kind) → boolean` (definer, untuk layanan internal seperti `integration_notify`): `false` hanya bila pengguna mematikan push jenis itu. `private.push_allowed_for(p_profile, p_kind, p_category)` (sejak `0086`) menambahkan kategori OLT: `important` selalu `true`, `promo` memakai `olt.promo`, selain itu sama dengan `push_allowed`. Trigger `push_queue_40_preferences` membaca kategori dari `data.category` baris push `olt.*`, trigger `notifications_40_preferences` dari `payload.kind`/`payload.category` notifikasi OLT, jadi keduanya memakai pemetaan yang sama.
- **Penggabungan like/follow**: like ke konten yang sama, atau follow dari siapa pun, dalam `notifications.aggregate_minutes` (60) menit sejak notifikasi pertama digabung ke satu baris belum dibaca (`event_count` +1, `actor_id` = pelaku terbaru, naik ke atas). Push hanya untuk yang pertama; push memakai `collapse_key` = `group_key`. Setelah lewat jendela atau setelah dibaca, notifikasi baru dibuat. *Diganti `0191`, lihat di bawah.*
- **Pengelompokan notifikasi (sejak `0191`, ala Instagram):**
  - **Like**: satu notifikasi per post/komentar selamanya (`group_key` `like:<target_type>:<target_id>`). Like baru menggabung ke notifikasi itu walau sudah dibaca: `actor_id` dan `payload` jadi yang terbaru, `event_count` +1, `read_at` kembali kosong, dan notifikasi naik ke atas. Push dikirim lagi hanya bila notifikasi yang sudah dibaca hidup kembali; like yang masuk ke notifikasi belum dibaca tetap diam.
  - **Unlike** menghapus pelaku itu dari daftar pelaku. Bila tidak ada pelaku tersisa, notifikasinya dihapus; bila pelaku terbaru yang unlike, `actor_id` pindah ke pelaku terbaru berikutnya.
  - **Follow**: digabung ke notifikasi follow yang belum dibaca, tanpa batas waktu.
  - **Komentar dan balasan** digabung selama belum dibaca: penulis post menerima `comments:post:<post_id>` dengan `payload.scope = "post"`; penulis komentar induk menerima `replies:comment:<parent_id>` dengan `payload.scope = "comment"`. Mention tetap satu notifikasi per kejadian.
  - **Postingan akun yang diikuti** digabung per penulis per hari (WIB).
  - `actor_count` dan `actors` (≤ 3 pelaku terbaru) tersedia untuk `like`, `follow`, dan `reply`. Judul push "X dan N lainnya …" memakai jumlah pelaku, bukan jumlah kejadian.
  - `get_notifications` menambahkan `payload.post_attachment` saat dibaca: objek lampiran gambar pertama post (`{path, mime, …}`) untuk tipe `like`, `reply`, `mention`, `followed_post`, dan (sejak `0192`) `announcement` kampanye Komunitas yang membawa `payload.post_id`, selama post belum dihapus dan masih terlihat. Pakai sebagai thumbnail; tidak ada kunci ini bila post tanpa gambar.
  - `notifications.aggregate_minutes` tidak dipakai lagi (nilainya tetap dikirim di `config` untuk klien lama).
- **Notifikasi chat hanya di daftar chat (sejak `0194`, ala WhatsApp):**
  - Baris notifikasi chat tetap dibuat, sehingga push, toast, dan pembaruan badge chat lewat `postgres_changes` tetap jalan.
  - `get_notifications` dan `get_notification_unread_count` tidak memuat dan tidak menghitung:
    - semua `type = 'message'` (DM, grup, dan balasan CS);
    - `mention` dari room (punya `room_id`, tanpa `post_id`) bila saya anggota room itu.
  - Mention di room saham yang tidak saya ikuti tetap tampil, karena room itu tidak ada di daftar chat saya.
  - Penyaringan terjadi di dalam query, jadi halaman tetap penuh dan cursor tetap berurutan.
  - `mark_room_read` kini juga menandai mention room itu terbaca, tidak hanya pesan.
  - Tidak dihitung ulang: `mark_notifications_read(null)` tetap menandai semua, dan badge ikon aplikasi di push tetap menghitung semua notifikasi belum dibaca, termasuk chat.
  - Tes: `supabase/tests/172_chat_notifications_hidden_test.sql`.

### RPC

- `get_notification_prefs()` → `{"types": [{type, in_app, push, in_app_locked}], "quiet_hours": {enabled, start "HH:MM", end, timezone "Asia/Jakarta"}, "aggregate_minutes": 60, "watchlist_digest": {time "HH:MM", timezone "Asia/Jakarta"}}`. `watchlist_digest.time` = jam kirim ringkasan saham pantauan yang diatur Super Admin (`0147`); tampilkan di keterangan jenis `watchlist_digest`.
- `set_notification_prefs(p_prefs jsonb)` → bentuk yang sama. Parsial: `{"types": {"like": {"push": false}}, "quiet_hours": {"enabled": true, "start": "22:00", "end": "06:00"}}` (atau `types` berupa array `[{type, in_app?, push?}]`). Error: `400 invalid_preferences`, `400 invalid_notification_type`, `400 invalid_quiet_hours`, `429 rate_limited` (`notification_prefs` 30/menit).
- `get_notifications(p_cursor, p_limit)` bertambah `actor_count integer` dan `actors jsonb` (≤ 3 pelaku terbaru `{id, username, display_name, avatar_url}`). Contoh teks: "Budi dan {actor_count−1} lainnya menyukai postingan Anda". Notifikasi lama (sebelum 0076) memiliki `actor_count` 1.

## Feature flag, kill switch, versi minimum (`0077`, `0091`)

Daftar flag **tetap**: aplikasi hanya membaca delapan kunci `search`, `trending`, `bookmarks`, `post_edit`, `message_reactions`, `share_post_to_chat`, `notification_prefs`, `analytics` (`private.known_feature_flags()`). Kunci yang tidak ada di `flags` dianggap **mati** oleh aplikasi. Flag baru tidak bisa dibuat dan flag tidak bisa dihapus; di web CS (Komunitas → Fitur & versi) setiap fitur hanya punya sakelar nyala/mati. Menambah fitur baru = migrasi baru yang memperluas daftar.

### `get_client_config(p_platform = null, p_app_version = null, p_language = null)` → `jsonb` (`anon` dan `authenticated`)

```json
{"social_enabled": true,
 "flags": {"search": true, "trending": true, "bookmarks": true, "post_edit": true, "message_reactions": true,
           "share_post_to_chat": true, "notification_prefs": true, "analytics": true},
 "min_version": {"android": "2.10.0", "ios": null, "web": null},
 "update_required": false,
 "config": {"edit_minutes": 15, "message_reactions": ["👍","❤️","😂","😮","😢","🔥"], "search_min_length": 2,
            "notification_types": [...], "notification_aggregate_minutes": 60,
            "trending_windows": ["24h","7d"], "server_time": "..."}}
```

- Panggil saat aplikasi dibuka (sebelum login boleh). `p_platform`: `android|ios|web` (`400 invalid_platform`), `p_app_version` berformat angka `2.4.1` (boleh akhiran build `+57`; `400 invalid_version`). Perbandingan versi per angka (2.10.0 > 2.9.9).
- Flag aktif bila `enabled` dan cocok platform (kosong = semua) dan versi ≥ `min_app_version`, lalu: persentase 100, **atau** user ada di `user_ids`, **atau** `md5(key:sub)` jatuh di bawah persentase (deterministik per user, berbeda per flag). Pengguna anonim hanya mendapat flag 100%.
- **Kill switch** (`social_enabled = false`): klien menyembunyikan UI sosial. Server menolak postingan, komentar, edit, dan pesan chat **non-CS** baru dari pengguna aplikasi dengan `403 social_disabled` (SQLSTATE `PT403`, migrasi `0109`; sebelumnya `503`, yang membuat PostgREST mengira database putus, T24). Chat CS tetap berjalan. Membaca, like, follow, reaksi tetap jalan. Postingan staf/akun resmi/bot (bukan pengguna aplikasi) tidak diblokir.

### RPC Super Admin (`cs_api`, peran `cs_super_admin` atau `product` sejak `0121`, semua tercatat di audit)

- `admin_feature_flags()` → `{kill_switch: {social_enabled, reason, changed_by, changed_at}, flags: [...], min_versions: [...]}`; `flags` hanya berisi delapan flag tetap dalam urutan di atas.
- `admin_toggle_feature_flag(p_key, p_enabled)` — satu-satunya yang dipakai web CS: hanya mengubah `enabled`, kolom lain tetap; audit `feature_flag.set` (before/after). Error `400 unknown_flag` (kunci di luar daftar), `400 invalid_flag` (`p_enabled` kosong).
- `admin_set_feature_flag(p_key, p_enabled, p_percentage = 100, p_user_ids = '{}', p_platforms = '{}', p_min_app_version = null, p_description = null)` — tetap ada untuk kompatibilitas (rollout persentase/platform/versi), tetapi hanya untuk kunci yang dikenal; audit `feature_flag.set`. Error `400 use_kill_switch` (kunci `social.enabled`), `invalid_flag_key`, `unknown_flag`, `invalid_percentage`, `invalid_platform`, `too_many_users` (> 1000), `invalid_version`.
- `admin_delete_feature_flag(p_key)` — selalu ditolak `400 flag_not_deletable`; matikan fitur alih-alih menghapusnya.
- `admin_set_kill_switch(p_enabled, p_reason)` — alasan wajib 10–500 karakter (`400 reason_required`) untuk mematikan maupun menghidupkan; audit `kill_switch.set`.
- `admin_set_min_version(p_platform, p_min_version | null)` — audit `client.min_version_set`.

Fungsi server lain bisa memakai `private.feature_enabled(key, user)` dan `private.social_enabled()`.

## Analitik (`0078`)

- `private.analytics_events` dipartisi bulanan (pola `cs.ensure_partitions`): job `social-analytics` (02:25 UTC) membuat partisi bulan lalu s.d. 3 bulan ke depan dan **menghapus partisi** lebih tua dari `analytics.retention_months` (12) bulan; baris lama di partisi default ikut dihapus.
- Event yang diizinkan: `feed_open`, `post_create`, `comment_create`, `message_send`, `stock_tap`, `order_tap`, `search`, `share_chart`. **Tanpa teks bebas**: properti selain daftar berikut dibuang diam-diam.

| Properti | Nilai |
|---|---|
| `stock_code` | kode saham (dinormalkan huruf besar) |
| `post_id`, `room_id`, `target_id`, `notification_id` | UUID |
| `hashtag` | `^[a-z0-9_]{2,50}$` |
| `source` | `feed, post, comment, chat, search, profile, notification, stock, hashtag, trending, push, deep_link, share, other` |
| `scope` | `global, following, stock, user, hashtag, bookmarks, trending` |
| `type` | `all, posts, users, stocks, hashtags, direct, group, stock, support, text, image, post` |
| `side` | `buy, sell` |
| `interval` | `intraday, 1d, 1w, 1m, 3m, 6m, 1y, 5y, all` |
| `result_count`, `position`, `query_length`, `duration_ms` | bilangan bulat ≥ 0 |
| `has_attachment`, `has_poll`, `is_reply` | boolean |

### `track_events(p_events jsonb, p_platform = null, p_app_version = null)` → `{"accepted", "dropped"[, "disabled": true]}` (authenticated)

`p_events` = array maksimal `analytics.max_batch` (50) objek `{"event", "ts"?, "props"?}`. `ts` ISO-8601 dipakai bila dalam 7 hari terakhir s.d. 5 menit ke depan, selain itu waktu server. Event tak dikenal dibuang (dihitung `dropped`). Flag `analytics` mati → tidak dicatat, `disabled: true`. Error: `400 invalid_events`, `400 too_many_events`, `400 invalid_platform`, `429 rate_limited` (`analytics` 30/menit, 2000/hari). Klien sebaiknya menampung event dan mengirim per 20–50 event atau saat aplikasi ke latar belakang. Contoh pencarian: kirim `{"event": "search", "props": {"type": "posts", "query_length": 9, "result_count": 12}}`, **jangan** kirim kata kuncinya.

### `cs_api.admin_analytics(p_from date = null, p_to date = null)` → `jsonb` (Super Admin)

Bawaan 30 hari terakhir (WIB), maksimal 366 hari (`400 invalid_range`).

- `active_users`: `dau` (`[{date, users}]` per hari), `avg_dau`, `wau`, `mau` (7/30 hari berakhir di `p_to`), `stickiness_pct`. Aktif = mengirim minimal satu event analitik.
- `retention`: kohort mingguan pengguna baru (minggu Senin–Minggu, dari `profiles.created_at` dalam rentang; tanpa akun resmi/staf): `[{cohort_week, users, weeks: [{week 0..7, active, pct}]}]`.
- `content`: jumlah `posts`, `comments`, `messages` (non-CS), `likes`, serta `daily` posts/komentar.
- `top_stocks`: 10 saham paling dibahas (postingan terlihat, penulis berbeda).
- `events`: jumlah per jenis event.
- `order_taps`: `taps`, `users`, `stock_tap_users`, `conversion_pct` (user order_tap / user stock_tap), `by_source`, `top_stocks`.

## Ekspor data

`export_my_data()` kini juga memuat `bookmarks`, `message_reactions`, `notification_preferences`, `dm_policy` (sejak `0083`), `linked_accounts` (rekening OLT tertaut dari agen P, bila fungsi `private.account_links_export` ada), `appeals` (banding dari agen S, dibaca dari `public.appeals` bila tabel ada; kolom pemilik `user_id`/`appellant_id`/`created_by`), `analytics_events` (5000 terakhir), `post_drafts` (sejak `0090`), dan `notification_events` (event dibuka/diketuk notifikasi, 5000 terakhir: `{event, source_type, source_id, notification_id, created_at}`).

## Hapus akun

Trigger `profiles_40_social_forget` (saat `profiles.deleted_at` terisi) menghapus bookmark, reaksi pesan, preferensi & jam tenang, jejak pelaku notifikasi (`private.notification_actors`), event analitik pengguna, dan draf postingan (sejak `0090`). Event dibuka/diketuk notifikasi dianonimkan (`user_id = null`) agar statistik kampanye/siaran tidak berubah. Riwayat edit (`private.content_edits`) tetap disimpan sebagai arsip regulator, sama seperti `private.content_archive`.

## Catatan untuk pengembang klien

1. Panggil `get_client_config(platform, versi)` saat start dan saat kembali ke foreground; hormati `update_required`, `social_enabled`, dan `flags`. Tangani error dengan kode `social_disabled` dari tulis konten (status `403`, backend lama `503`; kenali dari kodenya, bukan statusnya) dengan pesan "sementara tidak tersedia", bukan error umum.
2. Label "diedit" dari `edited_at`; tombol edit hanya bila `now - created_at < config.edit_minutes` dan bukan postingan polling (server tetap memeriksa).
3. Search-as-you-type: debounce ±300 ms, minimal `config.search_min_length` karakter; `p_type = 'all'` untuk saran, lalu per jenis dengan cursor.
4. Reaksi pesan: optimistic update, lalu sinkron dari event Realtime `reaction` (field `reactions` adalah total terbaru). Baris pesan dari `get_messages` sudah membawa `reactions` dengan `me`.
5. Bagikan postingan: render kartu dari `shared_post`; bila `available = false` tampilkan "Postingan tidak tersedia".
6. Notifikasi: gunakan `actor_count`/`actors` untuk teks gabungan; jangan menghitung dari `event_count` (bisa lebih besar karena like-unlike berulang).
7. Analitik: jangan pernah kirim teks pengguna (isi postingan, kata kunci, nama). Properti tak dikenal dibuang server.

## Catatan operasional

- Semua job baru: `social-trending` (*/5 menit), `social-trending-rebuild` (harian), `social-analytics` (harian), `social-content-edits-retention` (03:35 UTC). Pantau dengan `select * from cron.job_run_details order by start_time desc`.
- Uji beban sintetis (30.000 postingan/7 hari, 200 penulis, dalam transaksi yang di-rollback, setelah `0081`): `get_feed` ±3 ms, `get_hashtag_feed` ±3 ms, `search(... 'posts')` ±80 ms (kata umum yang cocok ribuan postingan), `get_trending('24h')` ±2 ms, `get_trending('7d')` ±4 ms, `get_trending_hashtags` < 1 ms, `get_stock_sentiment` ±1 ms, job 5 menit ±0,3 dtk, rebuild harian ±0,4 dtk. Sebelum `0081`, hashtag trending dihitung langsung (7 hari ±370 ms) dan bobot penulis dipanggil per baris.
- Riwayat edit `private.content_edits` dibersihkan job `social-content-edits-retention` (`private.content_edits_purge()`, maks 50.000 baris per jalan): baris dihapus bila tidak `legal_hold`, `retain_until` sudah lewat, **dan** `edited_at` lebih tua dari `retention.archive_days` (1825) saat ini. Jadi menaikkan setting langsung memperpanjang retensi; menurunkannya berlaku untuk baris yang `retain_until`-nya juga sudah lewat (sama konservatifnya dengan arsip regulator).

## Banner aplikasi (`0089`)

`get_client_config(p_platform, p_app_version)` (anon dan authenticated) kini memuat kunci tingkat atas **`banners`**: maksimal 10 banner yang aktif **saat ini** untuk platform dan versi pemanggil, urut `priority` menurun lalu `starts_at` terbaru.

```json
"banners": [{"id": "uuid", "title": "Pemeliharaan sistem", "body": "Chat dipelihara pukul 22.00 WIB",
             "link_url": "https://olt.example/status", "level": "warning", "dismissible": true, "priority": 10,
             "starts_at": "2026-11-03T10:00:00+00:00", "ends_at": "2026-11-04T10:00:00+00:00"}]
```

- Aktif = `starts_at ≤ now` dan (`ends_at` kosong atau `> now`). `platforms` kosong = semua platform; bila diisi, banner hanya tampil bila `p_platform` termasuk di dalamnya. `min_app_version`/`max_app_version` (inklusif, perbandingan per angka) hanya terpenuhi bila `p_app_version` dikirim. `link_url` boleh `null`; `body` boleh kosong.
- `level`: `info` | `warning` | `critical` (gaya tampilan diserahkan ke klien). `dismissible = false` → jangan tampilkan tombol tutup.
- **Penutupan disimpan klien** (tidak ada status di server): simpan `id` banner yang ditutup di penyimpanan lokal dan sembunyikan id itu. Mengubah banner mempertahankan `id`; untuk menampilkan ulang ke semua orang, Super Admin membuat banner baru.

RPC Super Admin (`cs_api`, peran `cs_super_admin`, semua tercatat di audit dengan isi sebelum/sesudah):

- `admin_banners()` → `[{id, title, body, link_url, level, starts_at, ends_at, platforms, min_app_version, max_app_version, dismissible, priority, status: active|scheduled|ended, created_by {id, name}, updated_by, created_at, updated_at}]` (aktif/terjadwal dulu, yang berakhir di akhir).
- `admin_save_banner(p_id uuid, p_title text, p_body text = '', p_link_url text = null, p_level text = 'info', p_starts_at timestamptz = null, p_ends_at timestamptz = null, p_platforms text[] = '{}', p_min_app_version text = null, p_max_app_version text = null, p_dismissible boolean = true, p_priority integer = 0)` → satu banner (bentuk seperti daftar). `p_id = null` membuat baru; `p_starts_at = null` berarti sekarang (saat membuat) atau tetap (saat mengubah). Audit `banner.save`. Error `400`: `invalid_title` (1–80), `invalid_body` (> 300), `invalid_link` (harus `http(s)://`, ≤ 500), `invalid_level`, `invalid_platform` (android, ios, web, windows, macos, linux), `invalid_version` (format `2.4.0`, min ≤ max), `invalid_priority` (0–1000), `invalid_schedule` (`ends_at` harus setelah `starts_at`); `404 banner_not_found`.
- `admin_delete_banner(p_id)` → `{"id", "deleted": true}`; audit `banner.delete`; `404 banner_not_found`.

## Popup promo dan deep link banner (`0119`)

Banner kini punya dua tampilan: `strip` (bawaan, perilaku `0089`) dan `popup` (kartu di tengah layar). Semua tambahan bersifat aditif; banner lama tetap `strip`, field lama tidak berubah.

```json
"banners": [{"id": "uuid", "title": "Promo akhir tahun", "body": "Diskon biaya transaksi 50%",
             "link_url": "olt://promo/akhir-tahun", "level": "info", "dismissible": true, "priority": 50,
             "starts_at": "2026-11-05T01:00:00+00:00", "ends_at": "2026-11-12T01:00:00+00:00",
             "display": "popup",
             "image_url": "https://api.olt.example/storage/v1/object/public/app-banners/3f2a…c1.jpg",
             "cta_label": "Lihat promo", "frequency": "daily"}]
```

- `display`: `strip` | `popup`. `image_url`: URL publik penuh gambar popup di bucket `app-banners` atau `null` (strip selalu `null`). `cta_label`: label tombol ≤ 24 karakter atau `null`; bila ada `link_url` tanpa label, klien memakai label bawaan. `frequency` (hanya bermakna untuk popup, strip selalu `once`): `once` (sekali per pengguna), `daily` (sekali per hari), `every_open` (setiap aplikasi dibuka). Penjadwalan frekuensi disimpan klien, seperti penutupan banner.
- **Sasaran** disaring server: `audience = all` atau `new_users` (profil dibuat ≤ `audience_days` hari lalu, 1–90). Pemanggil tanpa login hanya menerima banner `all`. Field sasaran tidak dikirim ke klien.
- **`link_url`** boleh `https://…` atau deep link `<skema>://…` dengan skema dari setting `banners.deep_link_schemes` (`cs.cs_settings`, bawaan `["olt"]`, maks 5, `^[a-z][a-z0-9+.-]{0,31}$`; `http`, `https`, `javascript`, `vbscript`, `data`, `file`, `filesystem`, `blob`, `about`, `intent`, `content` ditolak). Server hanya mengirim `link_url` (dan `cta_label`) bila tautan masih valid: `http(s)://` lama tetap dikirim, deep link yang skemanya sudah dicabut dikirim sebagai `null`. Constraint tabel `app_banners_link_url_check` menolak skema berbahaya walau lewat SQL langsung.
- Maksimal tetap 10 banner aktif (strip dan popup bersama), urut prioritas.

### `record_banner_event(p_banner_id uuid, p_event text)` → `{"recorded": boolean}` (authenticated, nasabah)

- `p_event`: `impression` (popup/strip ditampilkan), `click` (tombol/tautan diketuk), `dismiss` (ditutup). Lainnya → `400 invalid_event`.
- Dedupe per (banner, pengguna, event, hari WIB): panggilan berulang menjawab `recorded: false`, tidak pernah error. Banner yang tidak ada, belum mulai, sudah selesai, atau di luar sasaran pengguna juga menjawab `recorded: false` (tidak membocorkan keberadaan banner).
- Tanpa login → `401 not_authenticated` (anon tidak punya hak execute). Akun CS → `403 customer_required`. Rate limit `banner_event` 120/menit (`429 rate_limited`).
- Disimpan di `private.app_banner_events` (RLS, tanpa akses langsung), retensi 180 hari (`banners.events_retention_days` di `private.settings`) lewat job harian `app-banner-maintenance` (03:47 UTC), yang juga membersihkan baris rate limit `banner_event` lama dan memasukkan gambar `app-banners` yatim > 1 hari ke antrean janitor.

### Gambar popup

Bucket `app-banners`: publik baca (`/storage/v1/object/public/app-banners/<uuid>.<jpg|png|webp>`), maks 2 MB, JPEG/PNG/WebP. Tulis dan daftar objek hanya untuk Super Admin (`private.can_manage_banners()`, aal2) lewat upload Storage langsung dari Hub, sama dengan foto akun resmi; kebijakan restriktif `cs_staff_public_edge` (`0105`) tetap menolak staf dari domain publik. Tidak ada kebijakan update/delete; gambar yang diganti, dilepas, atau banner yang dihapus masuk `private.storage_cleanup_queue` dan dihapus janitor. Hub memotong gambar ke 4:5 (960×1200) atau 1:1 (960×960) dan mengecilkannya di bawah 2 MB sebelum unggah.

### RPC Super Admin tambahan (juga peran `product`, `0121`)

- `admin_save_banner(..., p_display text = 'strip', p_image_url text = null, p_cta_label text = null, p_frequency text = 'once', p_audience text = 'all', p_audience_days integer = 7)` (sejak `0181` `p_frequency` juga berlaku untuk strip; sebelumnya strip selalu `once`): `p_image_url` adalah URL publik hasil unggah (path diambil dari URL dan objeknya harus ada di `app-banners`). Error `400` baru: `invalid_display`, `invalid_image` (bukan popup, bukan bucket `app-banners`, atau objek tidak ada), `invalid_cta` (> 24 atau tanpa tautan), `invalid_frequency`, `invalid_audience` (atau hari di luar 1–90); `invalid_link` kini berarti bukan `https://` atau skema deep link terdaftar.
- `admin_banners()` dan hasil `admin_save_banner` bertambah `display`, `image_path`, `image_url`, `cta_label`, `frequency`, `audience`, `audience_days`, dan `stats {impressions, clicks, dismissals, unique_viewers, ctr}` (`ctr` = klik ÷ tayang × 100, satu desimal, `null` bila belum ada tayang).
- `admin_banner_stats(p_id)` → `stats` + `{"id", "days": [{day, impressions, clicks, dismissals, ctr}]}` untuk 7 hari terakhir (WIB, termasuk hari tanpa event); `404 banner_not_found`.
- `admin_banner_settings()` → `{deep_link_schemes, forbidden_schemes, max_schemes, updated_at, updated_by}`; `admin_set_banner_link_schemes(p_schemes text[])` (khusus Super Admin sejak `0124`, dari Pengaturan → Integrasi → Integrasi aplikasi; dinormalkan huruf kecil, unik) → bentuk yang sama, audit `banner.link_schemes` dengan nilai sebelum/sesudah; `400 invalid_link_schemes`.

## Statistik dibuka/diketuk notifikasi (`0088`)

### `report_notification_event(p_event, p_notification_id = null, p_campaign_id = null, p_broadcast_id = null)` → `jsonb` (authenticated)

```json
{"recorded": true, "source": "campaign", "source_id": "uuid", "read": true}
```

- `p_event`: `opened` = pengguna membuka notifikasi (mengetuk push sistem atau membuka item di kotak notifikasi); `tapped` = pengguna mengikuti tujuan notifikasi (tautan/postingan/layar tujuan). `tapped` otomatis juga mencatat `opened`.
- Sumber: kirim `notification_id` bila ada (data push dan baris `get_notifications`); bila tidak ada, kirim `campaign_id` atau `broadcast_id` dari data push. Server mencari kampanye/siaran dari `payload.campaign_id` / `payload.broadcast_id` notifikasi milik pemanggil. Prioritas atribusi: kampanye → siaran OLT → notifikasi itu sendiri (`source = "notification"`). Notifikasi milik orang lain, kampanye yang belum dikirim, atau id yang tidak dikenal → `{"recorded": false, "source": null, ...}` tanpa error.
- **Dedupe** per (pengguna, sumber, event): event kedua dijawab `recorded: false`. `read = true` bila notifikasi milik pemanggil baru saja ditandai dibaca (terjadi untuk `opened` maupun `tapped`).
- Error: `400 invalid_event`, `400 missing_source` (ketiga id kosong), `401 not_authenticated`, `429 rate_limited` (`notification_event` 120/menit). Klien boleh "kirim lalu lupakan"; kegagalan tidak perlu ditampilkan.
- Data push yang relevan (semua nilai string): `notification_id` (push dari kotak notifikasi, termasuk siaran OLT yang masuk kotak masuk), `campaign_id` (kampanye Komunitas), `broadcast_id` (siaran OLT, sejak `0088`; juga ada di `payload` notifikasi kotak masuknya).
- Penyimpanan: `private.notification_events`. Saat akun dihapus, `user_id` dikosongkan sehingga angka statistik tetap.

Web CS: setiap baris `cs_api.community_campaigns()` (dan respons `community_save_campaign`/`submit`/`review`/`cancel`) serta `cs_api.community_campaign_push(id)` kini memuat `opened`, `tapped` (jumlah pengguna unik), `open_rate`, `tap_rate` (persen dari `recipients`, 1 desimal; `null` bila `recipients = 0`). `cs_api.integration_broadcasts()` memuat field yang sama terhadap `recipients` siaran.

## Segmen kampanye notifikasi (`0088`)

`cs.community_campaigns.audience` kini: `all`, `stock` (pemantau saham, seperti sebelumnya), plus:

| Segmen | Parameter | Penerima |
|---|---|---|
| `new_users` | `days` 1–365 | profil dibuat kurang dari N hari lalu |
| `inactive` | `days` 1–365 | aktivitas terakhir ≥ N hari lalu. Aktivitas = nilai terbesar dari login/tukar token terakhir (`private.user_private.last_login_at`), `last_seen_at` perangkat push, dan event analitik terakhir; bila tidak ada, tanggal profil dibuat |
| `platform` | `platform` (android, ios, web, windows, macos, linux) | punya perangkat push terdaftar di platform itu **atau** platform event analitik terakhirnya sama |
| `followers` | `account_id` akun resmi aktif | pengikut akun resmi itu |

Semua segmen tetap mengecualikan profil terhapus, akun resmi, dan staf. Alur empat mata tidak berubah.

- `cs_api.community_audience_size(p_audience, p_stock = null, p_days = null, p_platform = null, p_account_id = null)` → `integer` (izin `community.post` atau `community.publish`). Panggilan lama `(audience, stock)` tetap jalan.
- `cs_api.community_save_campaign(p_id, p_account_id, p_title, p_body, p_link_post_id = null, p_link_url = null, p_audience = 'all', p_audience_stock = null, p_send_at = null, p_version = null, p_audience_days = null, p_audience_platform = null, p_audience_account_id = null)`: tiga parameter baru di akhir (kompatibel). Parameter yang tidak relevan dengan segmen dibersihkan. Audit `community.campaign_save` kini memuat `audience`.
- Error `400 invalid_audience` dengan detail: segmen tidak dikenal, kode saham salah, hari di luar 1–365, platform tidak dikenal, atau akun pengikut bukan akun resmi aktif.
- Bentuk kampanye bertambah `audience_days`, `audience_platform`, `audience_account` (`{id, username, display_name, avatar_url}` atau null) serta statistik di atas.

## Notifikasi baru (`0087`)

Notifikasi masuk lewat `get_notifications` seperti biasa (tipe baru di kolom `type`). Data push memakai pola standar: semua kunci `payload` kecuali `title`/`body`/`snippet`/`excerpt`, ditambah `source = "rendezvous_community"`, `type`, `kind` (= type), `notification_id`, `actor_id`, `actor_username`. Semua nilai data push berupa string (array/boolean diserialisasi JSON, mis. `stocks = "[\"BBCA\"]"`, `appealable = "true"`).

### Mention di room saham (tipe `mention`)

- `@username` di pesan room **saham** memberi notifikasi ke maksimal `notifications.mention_room_max` (5) pengguna pertama yang disebut. Tidak untuk diri sendiri, profil terhapus, pengguna yang sedang di-ban, pengguna yang membisukan pengirim, atau pasangan yang saling blokir. Mute room tidak menahan mention. Pesan yang ditahan (`held`) tidak memberi notifikasi. Preferensi `mention` berlaku.
- `payload`: `{"room_id", "room_type": "stock", "room_name", "stock_code", "message_id", "snippet"}` (bedakan dari mention postingan yang memuat `post_id`/`comment_id`). Buka room saham lalu gulir ke `message_id`.
- Digabung per room per pengguna (`group_key = mention:room:<room_id>`): mention berikutnya sebelum dibaca menaikkan `event_count`. Push: judul "Budi menyebut Anda di $BBCA", isi cuplikan; `collapse_key` sama.

### Postingan baru dari akun yang diikuti (tipe `followed_post`; bawaan in-app aktif, push **mati**)

- Saat pengguna memposting konten yang langsung terlihat (`visible`), pengikutnya diberi notifikasi oleh job `social-followed-posts` (tiap 30 detik, `notifications.followed_post_batch` = 5000 pengikut per putaran). Dilewati: pengikut yang membisukan/saling blokir dengan penulis, profil terhapus, postingan yang ditahan/dihapus sebelum job berjalan, postingan lebih dari 1 hari.
- **Akun resmi, staf, dan postingan bot integrasi tidak memicu notifikasi ini**; mereka memakai pengumuman/kampanye Komunitas (opsi "beri notifikasi") agar pengikut tidak menerima dobel.
- `payload`: `{"post_id", "author_id", "snippet"}`; `actor_id` = penulis. Digabung per penulis per hari (WIB, sejak `0191`; sebelumnya per jam UTC) selama belum dibaca: `event_count` = jumlah postingan, `payload.post_id` = postingan terbaru. Push hanya untuk postingan pertama hari itu ("Budi membuat postingan baru").

### Ringkasan saham pantauan (tipe `watchlist_digest`; bawaan in-app dan push aktif)

- Job `social-watchlist-digest` setiap hari pada jam `notifications.watchlist_digest_time` (bawaan 17.05 WIB = 10.05 UTC), sekali per hari menurut tanggal WIB (`private.watchlist_digest_runs`). Super Admin mengubah jamnya di Hub → Push notification (`admin_set_setting`, tercatat di riwayat pengaturan dan jejak audit); trigger di `cs.cs_settings` langsung menjadwalkan ulang job (`0147`). Bila jam diubah setelah ringkasan hari itu terkirim, ringkasan berikutnya baru besok. Rentang = sejak ringkasan sebelumnya (pertama kali `notifications.digest_lookback_hours` = 24 jam; maksimal 7 hari).
- Satu notifikasi per pengguna yang punya postingan baru **terlihat** tentang saham pantauannya (`stock_watchers`), tidak termasuk postingan sendiri, penulis yang dibisukan/saling blokir, dan saham yang dibisukan (`muted_stocks`). Pengguna tanpa postingan baru tidak diberi notifikasi.
- `payload`: `{"date": "2026-11-03", "post_count": 12, "stock_count": 4, "stocks": ["BBCA", "TLKM", "ASII"], "since", "until"}`; `stocks` = 3 kode dengan postingan terbanyak, `post_count` = postingan unik. Tanpa `actor_id`. Push: "Ringkasan saham pantauan" / "12 postingan baru tentang $BBCA, $TLKM, $ASII, dan 1 saham lainnya". Ketuk → feed saham/watchlist.

### Notifikasi moderasi (tipe `moderation`; in-app selalu aktif, push bawaan aktif)

- Dikirim ke penulis saat postingan/komentar/pesan miliknya **disembunyikan** moderator (`moderation_status` → `hidden`) atau **dihapus** moderator (arsip alasan `moderator_remove`), dari jalur mana pun (web CS, admin, moderator room). Tidak dikirim untuk penahanan otomatis (`held`), konten staf/akun resmi, chat CS, atau sanksi toleransi nol.
- `payload`: `{"target_type": "post"|"comment"|"message", "target_id", "state": "hidden"|"removed", "excerpt" (≤ 140 karakter), "appealable": true|false}` + `post_id` (komentar) atau `room_id` (pesan). `appealable = false` bila banding untuk konten itu sudah pernah diajukan. Tanpa `actor_id` (moderator tidak diungkap). Ketuk → layar konten yang dimoderasi (`get_my_moderated_content`) / `create_appeal`.
- Push: "Postingan Anda disembunyikan moderator" / "Komentar Anda dihapus moderator", isi "Ketuk untuk melihat detail dan mengajukan banding"; data push tanpa `excerpt`.

## Draf postingan (`0090`)

Tabel `public.post_drafts` (hanya bisa dibaca pemiliknya; tulis lewat RPC). Maksimal `drafts.max_per_user` (20) draf.

- `save_post_draft(p_client_draft_id uuid, p_body text = '', p_sentiment text = null, p_stocks text[] = '{}', p_attachments jsonb = '[]', p_poll jsonb = null, p_base_updated_at timestamptz = null)` → draf. Upsert per `client_draft_id` (dibuat klien). Teks dirapikan, kode saham dinormalkan (huruf besar, tanpa duplikat). `p_base_updated_at` = `updated_at` draf yang terakhir diketahui klien; bila draf di server lebih baru → `409 draft_conflict` (muat ulang). Tanpa `p_base_updated_at` = tulis terakhir menang.
- `get_post_drafts()` → `[{id, client_draft_id, body, sentiment, stocks, attachments, poll, created_at, updated_at}]` terbaru dulu.
- `delete_post_draft(p_client_draft_id)` → `boolean` (`false` bila tidak ada).
- `create_post(..., p_client_id => client_draft_id)` menghapus draf dengan id itu secara otomatis.
- Validasi: isi ≤ 2000 (`400 body_too_long`), sentimen `bullish|bearish|neutral` (`400 invalid_sentiment`), ≤ 10 kode `^[A-Z][A-Z0-9]{1,11}$` (`400 invalid_stocks`), lampiran ≤ 4 di folder `posts/<uid>/` (`400 invalid_attachments`), `poll` objek ≤ 4000 byte (`400 invalid_poll`, isinya divalidasi saat terbit), draf kosong (`400 empty_draft`), tanpa id (`400 invalid_draft`), `409 draft_limit`, `429 rate_limited` (`post_draft` 60/menit). Ikut `export_my_data` (`post_drafts`) dan terhapus saat akun dihapus.

## Kartu saham di chat (`0090`)

- Lampiran `{"type": "stock", "code": "BBCA"}` lewat `send_message(..., p_attachments)` di room `direct`, `group`, dan `stock` (bukan chat CS: `400 share_not_allowed`). Maksimal 3 kode unik per pesan (`400 invalid_attachments`), format `^[A-Z][A-Z0-9]{1,11}$` (huruf kecil/spasi dinormalkan). Kunci lain (mis. harga) dibuang; lampiran dinormalkan menjadi persis `{"type", "code"}`.
- Boleh digabung dengan gambar dan satu bagikan postingan. Urutan tersimpan: gambar, postingan, kartu saham. Baris `get_messages` menampilkannya apa adanya di `attachments`; **harga diambil klien dari aplikasi OLT**. Pratinjau room untuk pesan tanpa teks tetap `[lampiran]`.

## Catatan untuk klien (`0087`–`0090`)

1. Render `banners` dari `get_client_config` sesuai `display` (strip atau popup); simpan id yang ditutup dan jadwal `frequency` secara lokal; hormati `dismissible`; laporkan `impression`/`click`/`dismiss` lewat `record_banner_event` (`0119`).
2. Laporkan `opened` saat push dibuka atau item kotak notifikasi dibuka, dan `tapped` saat tujuan diikuti, lewat `report_notification_event` (pakai `notification_id` bila ada, selain itu `campaign_id`/`broadcast_id` dari data push). Server menandai notifikasi dibaca.
3. Tampilkan jenis preferensi baru dari `get_notification_prefs`; nonaktifkan sakelar in-app bila `in_app_locked`.
4. Tangani tipe notifikasi `followed_post`, `watchlist_digest`, `moderation`, dan `mention` ber-`room_id` (lihat payload di atas). Klien lama menampilkan tipe yang belum dikenal sebagai notifikasi umum.
5. Draf: simpan lokal + `save_post_draft` (debounce), gunakan `client_draft_id` sebagai `p_client_id` saat menerbitkan.
6. Kartu saham: render dari `attachments` bertipe `stock`; ambil harga dari aplikasi OLT.

Job baru: `social-followed-posts` (30 detik), `social-watchlist-digest` (bawaan 10.05 UTC; jamnya diatur dari Hub sejak `0147`).

## Moderator room (`0093`)

Nasabah tepercaya bisa ditunjuk staf (izin `community.moderate`) menjadi moderator room saham dari web CS: Komunitas → Room saham → Moderator room. Kuasa mereka terbatas pada room itu saja.

Syarat dan batas (`private.settings`, diubah Kepatuhan/Super Admin lewat `cs_api.community_set_room_moderator_settings`, tercatat di audit):

| Kunci | Bawaan | Rentang |
| --- | --- | --- |
| `room_mods.min_trust_level` | 2 (tepercaya) | 1–3 |
| `room_mods.sanction_free_days` | 90 hari tanpa sanksi (sanksi yang dicabut tidak dihitung; zero tolerance selalu menolak) | 0–365 |
| `room_mods.max_mute_hours` | 24 jam | 1–24 |
| `room_mods.max_per_room` | 10 moderator | 1–50 |
| `room_mods.max_rooms_per_user` | 3 room | 1–20 |

Akun staf CS, akun resmi, dan agen tidak bisa ditunjuk. Moderator yang dikenai sanksi apa pun otomatis dicopot (`community.room_moderator_auto_remove`); trust level yang turun menangguhkan hak (`403 room_moderator_suspended`).

### RPC nasabah (authenticated)

- `room_mod_hide_message(p_message_id, p_reason, p_note = null)` → `{id, action: "hide", room_id, target_user_id, message_id, ...}`. Pesan menjadi `hidden` (bisa dipulihkan staf), pengirim mendapat notifikasi `moderation` dan bisa banding lewat `create_appeal('message', id, ...)` / `get_my_moderated_content`. Disiarkan ke `room:<id>` sebagai event `message_hidden` `{message_id, user_id}`.
- `room_mod_mute_user(p_room_id, p_user_id, p_minutes, p_reason, p_note = null, p_message_id = null)` → `{..., mute_until}`. 5 menit sampai `max_mute_hours`. Anggota yang dibisukan ditolak saat mengirim pesan di room itu: `403 room_muted`, `detail` = batas waktu ISO UTC. Tetap bisa membaca.
- `room_mod_escalate(p_message_id, p_reason, p_note = null)` → `{..., report_id}`. Membuat laporan di antrean staf (`details` diawali `[Moderator room $KODE]`). Boleh untuk pesan moderator lain; tidak untuk pesan sendiri.
- `p_reason`: `spam|abuse|scam|pump_and_dump|misinformation|other` (`400 invalid_mod_reason`), catatan ≤ 500 (`400 invalid_note`).
- Galat: `403 not_room_moderator`, `403 room_moderator_suspended`, `403 protected_account` (akun resmi/staf), `403 moderator_target` (moderator lain), `403 self_target`, `404 message_not_found` (hanya pesan room saham yang tampil), `409 already_moderated|already_muted|already_escalated`, `429 rate_limited` (`room_mod_action` 15/jam dan 50/hari, dikali faktor trust).
- Moderator **tidak** bisa: menghapus akun, melihat DM, mengubah sematan/slow mode, atau menindak akun resmi, staf, dan moderator lain.

`get_stock_room_state` dan siaran `room_state` memuat `moderators` (array user id, untuk lencana). `get_stock_room_state` juga memuat `is_moderator` dan `muted_until` milik pemanggil.

#### Privasi bisu (`0096`)

Siapa yang sedang dibisukan tidak dibagikan ke anggota room (di room saham, itu sama dengan membuka siapa yang sedang ditindak):

- Siaran `room_state` di `room:<id>` tidak pernah memuat `mutes`, `muted_until`, atau `is_moderator`. Membisukan dan mencabut bisu juga tidak memicu siaran `room_state` sama sekali, jadi waktu siaran tidak bisa dipakai menebak.
- `get_stock_room_state` memuat `mutes` (`[{user_id, until}]` yang masih berlaku) **hanya** bila pemanggil moderator room itu (untuk menghindari bisu ganda). Anggota biasa tidak menerima kunci `mutes`; tiap anggota tetap menerima `muted_until` miliknya sendiri. Staf melihat daftar bisu di `cs_api.community_room_state`.
- Anggota yang dibisukan diberi tahu lewat notifikasi pribadinya: baris `public.notifications` jenis `moderation` (in-app tidak bisa dimatikan, push mengikuti preferensi) dengan payload `{target_type: "room", target_id, room_id, stock_code, state: "muted"|"unmuted", until, reason, appealable: false}`, tanpa `actor_id` dan tanpa identitas moderator. Dikirim saat dibisukan (`state: muted`) dan saat staf mencabut bisu lewat `community_undo_room_moderator_action` (`state: unmuted`, atau `muted` dengan `until` baru bila masih ada bisu lain yang berlaku). Bisu yang habis waktunya tidak dikirimi notifikasi: klien memakai `until`, dan server menolak kiriman berdasarkan waktu yang sama.
- Push: "Anda dibisukan moderator di $KODE" / "Anda bisa mengirim pesan lagi setelah DD/MM HH:MI WIB"; pencabutan: "Bisu Anda di $KODE dicabut". Ketukan membuka room.
- Cadangan: `403 room_muted` (`detail` = batas waktu ISO UTC) tetap dikembalikan saat mengirim.


### RPC staf (`cs_api`, izin `community.moderate`)

- `community_room_moderators(p_code)` → `{room_id, stock_code, moderators[], removed[] (20 terakhir), settings}`; tiap moderator memuat `problems` (alasan hak ditangguhkan), `actions_7d`, `undone_7d`.
- `community_room_moderator_candidates(p_code, p_query)` → pengguna dengan `eligible`, `problems`, `is_moderator`, `moderated_rooms`, `member`.
- `community_appoint_room_moderator(p_code, p_user_id, p_note = null)` (room dibuat bila belum ada, nasabah otomatis menjadi anggota; `400 not_eligible` dengan `detail` = daftar masalah, `409 already_moderator|room_moderator_limit|user_moderator_limit`) dan `community_remove_room_moderator(p_code, p_user_id, p_reason)` (alasan 5–500). Keduanya tercatat di `cs.cs_audit_log`.
- `community_room_moderator_actions(p_code = null, p_limit = 50, p_before = null, p_before_id = null)` → `{items}` log aksi (semua room bila `p_code` kosong) beserta cuplikan pesan, status laporan/banding, dan `can_undo`.
- `community_undo_room_moderator_action(p_id, p_note)`: memulihkan pesan tersembunyi (banding yang menunggu ikut diterima dan pengirim diberi tahu) atau mencabut bisu. Eskalasi diselesaikan dari antrean laporan (`400 undo_not_supported`). Tercatat `community.room_moderator_undo`.
- `community_room_moderator_settings()`; `community_set_room_moderator_settings(p_values)` khusus peran `compliance`/`cs_super_admin`.

### Klien Flutter (`rendezvous_community`)

Tanpa kode tambahan di aplikasi host: `CommunityChatRoom` membaca `StockRoomState.moderatorIds`, `viewerMutedUntil` (bisu milik sendiri, dari `muted_until`), dan `mutes` (hanya terisi untuk moderator; kosong untuk anggota biasa). Selama room saham terbuka, koneksi room mendengarkan notifikasi bisu milik pengguna (postgres_changes `notifications` dengan filter `user_id`, satu channel bersama untuk semua room) dan memancarkan `OwnRoomMuteChanged(mutedUntil)`; `ChatRoomCubit` langsung menerapkannya lalu memuat ulang `get_stock_room_state`. Siaran `room_state` tidak mengubah bisu milik sendiri maupun daftar bisu moderator; anggota yang baru ditunjuk moderator memuat ulang status untuk mendapat daftar bisu. Moderator melihat strip pemberitahuan dan aksi tekan-lama (sembunyikan, bisukan, eskalasi) di pesan anggota; pesan moderator berlencana; anggota yang dibisukan melihat banner dan tombol kirim nonaktif sampai waktunya habis. API: `ChatExtrasRepository.hideMessage/muteMember/escalateMessage`, `ChatRoomCubit.hideMessage/muteMember/escalateMessage`, dan `CommunityMessageDetails.senderIsModerator/onHide/onMuteSender/onEscalate` untuk builder kustom.

## Pengiriman pesan realtime (`0098`)

Pesan chat (room saham, DM, grup, dan chat CS) tidak lagi dikirim lewat `postgres_changes`. Database menyiarkannya sendiri lewat Broadcast (`realtime.send`) ke topik privat. Realtime hanya memeriksa izin sekali saat join, bukan RLS per pesan per penerima, sehingga beban DB tidak tumbuh dengan jumlah penerima. Tabel `messages` dikeluarkan dari publikasi `supabase_realtime`; `posts`, `comments`, `reactions`, dan `notifications` tetap di sana.

### Topik dan siapa boleh apa

| Topik | Terima (`SELECT`) | Kirim dari klien (`INSERT`) | Event dari server |
|---|---|---|---|
| `room:<room_id>` | anggota room (`chat_members`; nasabah diblokir hanya untuk room CS miliknya) | **presence saja**, dan tidak di room saham atau room non-CS ≥ 50 anggota (`0106`) | `message`, `message_hidden`, `typing`, `typing_summary`, `receipt`, `reaction`, `room_state` |
| `user:<user_id>` | hanya pemilik | tidak ada | `room_activity` |
| `cs:room:<room_id>` | nasabah pemilik dan staf yang boleh membaca room (`cs.can_read_room`) | tidak ada | `ticket`, `message` |
| `cs:queue`, `cs:agent:<id>` | staf (tidak berubah) | tidak ada | tidak berubah |
| `online` | semua user login yang tidak diblokir | presence saja | — |

Kebijakan `olt_realtime_send` kini hanya mengizinkan `extension = 'presence'`. Broadcast buatan klien, lewat WebSocket maupun `POST /realtime/v1/api/broadcast`, tidak pernah sampai ke anggota lain. Ini menutup temuan T2 ([laporan uji](../testing/report-2026-11-03.md)): anggota tidak bisa lagi memalsukan `message_hidden`, `room_state`, `reaction`, `receipt`, atau typing atas nama orang lain. Kunci presence tetap dipilih klien (Realtime tidak mengikatnya ke JWT). Dampaknya kecil: presence hanya dipakai untuk indikator online di DM, dan pemalsu di DM adalah lawan bicara itu sendiri.

### Isi event

- **`message`** (`room:<id>`), dikirim trigger `messages_60_broadcast` saat pesan baru, diubah, atau dihapus. Isinya bentuk `chat_message` yang sama dengan `get_messages`, tanpa kolom per penonton (`reactions`, `shared_post`, `moderation_status`): `id`, `room_id`, `sender_id`, profil pengirim, `body`, `is_deleted`, balasan, `attachments`, `client_id`, `edited_at`, `created_at`, `cursor`, `kind`, `payload`, `session_id`, `sender_role`.
  - Pesan terhapus dikirim tanpa `body`, `attachments`, dan `payload`.
  - Di room CS, profil pengirim tidak disertakan. Klien membaca pengirim dari anggota room, sehingga lencana resmi CS tetap benar.
  - Pesan `held`/`hidden` tidak pernah disiarkan. Pengirim sudah mendapat barisnya dari RPC kirim.
  - Bila pengirim terlibat blokir (dua arah) dengan anggota mana pun di room, yang disiarkan hanya referensi `{id, room_id, created_at, cursor, ref: true}`. Klien mengambil isinya lewat `get_messages(p_after)`, yang tetap menyaring blokir lewat RLS.
- **`message_hidden`** `{room_id, message_id, user_id}`: pesan berubah dari `visible` ke `held`/`hidden`, oleh siapa pun.
- **`typing`** `{user_id, username, display_name, typing}` hanya lewat RPC `send_typing(p_room_id, p_typing = true)` (nasabah) atau `cs_api.agent_typing(p_room_id, p_typing = true)` (CS, room CS). Identitas diambil dari JWT. Server meredam pengulangan: nilai sama dalam 3 detik dan mulai mengetik lagi dalam 1 detik tidak disiarkan (fungsi mengembalikan `false`). Typing CS memakai nama tampilan agen.
- **`room_activity`** (`user:<id>`) `{room_id, room_type, message_id, sender_id, created_at, preview}`: untuk DM, grup, dan room CS (hanya ke nasabah), satu per anggota yang tidak terlibat blokir dengan pengirim. Room saham sengaja tidak mengirim aktivitas per anggota. Daftar chat dan penanda terkirim memakai event ini.
- **`message`** (`cs:room:<id>`) `{id, room_id, ticket_id, client_id}`: sinyal untuk web CS. Isi pesan diambil lewat `cs_api.get_messages(p_after)`.

### Mengisi celah

Event yang dibuang Realtime (batas tenant, putus sambungan, slot replikasi dibuat ulang setelah Realtime restart) tidak memberi sinyal ke klien. Karena itu klien menambal dari **horizon**, bukan dari pesan terbaru yang terlihat (`0103`, temuan T18/T19 [laporan uji](../testing/report-2026-11-03.md)):

- **Horizon** per room = `(created_at, id)` terbaru yang sudah dikonfirmasi dari server: halaman pertama saat room dibuka, muat ulang, atau gap-fill sebelumnya yang selesai. Pesan yang hanya datang lewat Realtime tidak memajukan horizon, jadi lubang di tengah aliran tetap tertambal walau pesan sesudahnya sudah sampai.
- Setiap gap-fill membaca maju dari `horizon − 10 detik` (id nol), paling banyak 5 halaman, lalu memajukan horizon ke baris terbaru yang dibaca. Overlap 10 detik menutup pesan yang commit belakangan dengan `created_at` lebih awal (misalnya `send_message` yang menunggu kunci baris).
- **Aplikasi (room saham, DM, grup):** `get_message_ids(p_room_id, p_after, p_limit)` mengembalikan `{ids, last, more}` saja (≤ 1.000 id per halaman, urut maju, RLS berlaku). Klien membandingkan dengan pesan yang sudah dimilikinya dan hanya mengambil yang belum ada lewat `get_messages_by_ids(p_room_id, p_ids)` (≤ 100 id per panggilan). Di room ramai biaya gap-fill tetap kecil walau jendelanya 45 detik.
- **Chat CS (aplikasi dan web CS):** `get_messages(p_after)` / `cs_api.get_messages(p_after)` per 100 baris. Web CS tidak memakai isi pesan dari Realtime (hanya sinyal), jadi horizonnya selalu baris terbaru yang diambil dari server.
- Lebih dari 5 halaman: room dimuat ulang dari pesan terbaru; pesan lama tetap bisa dimuat dengan scroll.

Kapan gap-fill berjalan:

- channel room tersambung **pertama kali**: langsung;
- channel tersambung **ulang**: setelah jeda acak 0–5 detik (agar ratusan klien yang sambung ulang serentak setelah Realtime restart tidak memanggil RPC bersamaan), lalu **sekali lagi** 5–10 detik kemudian untuk pesan yang commit saat slot replikasi Realtime dibuat ulang;
- berkala selama room terbuka: 45 detik ± 25% (acak per putaran, web CS hanya saat tab terlihat);
- saat aplikasi kembali ke depan (Flutter `AppLifecycleListener.onResume`, web `visibilitychange`/`focus`): langsung, karena dipicu pengguna dan tidak serentak.

Duplikat digabung lewat `id` dan `client_id`.

### Typing dan presence di room besar (`0106`)

Satu event di `room:<id>` dihitung sekali per subscriber, jadi biayanya ≈ jumlah anggota yang online. Di room saham ramai, typing per orang (±2 siaran per pesan: mulai dan berhenti) lebih mahal dari pesannya sendiri. Contoh: 500 penerima × 25 pesan/dtk menghasilkan ±25.000 event typing/dtk di atas 12.500 event pesan/dtk, padahal batas tenant 10.000. Presence menambah `presence_diff` ke semua anggota setiap kali ada yang join, keluar, atau sambung ulang.

Aturan server (tidak bergantung klien, jadi klien lama tidak bisa membanjiri):

| Setting (`private.settings`) | Bawaan | Arti |
|---|---|---|
| `rooms.typing_aggregate_members` | 50 | Room non-CS dengan anggota sebanyak ini atau lebih memakai ringkasan typing |
| `rooms.typing_summary_seconds` | 3 | Paling sering satu ringkasan per room per interval ini |
| `rooms.typing_off_members` | 2000 | Mulai jumlah anggota ini typing tidak disiarkan sama sekali |
| `rooms.presence_max_members` | 50 | `track` presence ditolak di DM dan grup dengan anggota sebanyak ini atau lebih |
| `rooms.presence_stock_members` | 0 | `track` presence ditolak di room saham dengan anggota sebanyak ini atau lebih (0 = selalu; nilai besar memulihkan perilaku lama untuk uji A/B) |

- **Typing:** `send_typing` di room besar tidak menyiarkan `typing` bernama.
  - Server mencatat user di `private.typing_throttle` (throttle per user tetap berlaku).
  - Paling sering sekali per interval per room, server mengirim **`typing_summary`** `{room_id, count, ttl_ms}`: jumlah yang mengetik dalam 2 × interval, maksimal 99, tanpa identitas.
  - Pengirim ringkasan dipilih lewat `FOR UPDATE SKIP LOCKED` di tabel unlogged `private.typing_rooms`. Tidak ada yang menunggu kunci, jadi tidak ada konvoi seperti T17.
  - Berhenti mengetik (`p_typing = false`) tidak disiarkan; ringkasan kedaluwarsa sendiri setelah `ttl_ms`.
  - User yang dibanned atau dibisukan di room tidak dihitung.
  - Room CS selalu memakai jalur lama (juga `cs_api.agent_typing`).
- **Ukuran room** dihitung dari `chat_members` dengan batas (`private.room_has_members`: paling banyak n baris index). Jumlah subscriber Realtime tidak terlihat dari Postgres, jadi jumlah anggota dipakai sebagai proksi konservatif.
- **Presence:** `olt_realtime_send` (dari `0105`) mendapat syarat tambahan `private.can_track_presence(topic)`.
  - Policy baca tidak berubah: join dan penerimaan broadcast tetap sama.
  - Realtime menjawab `track` yang ditolak dengan reply `error`, dan channel tetap tersambung (sudah diuji ke Realtime v2.143.3 dan v2.148.6).
  - Klien 1.5.0 yang tetap `track` di room saham tidak terganggu.
  - Aplikasi 1.6.0 hanya memakai presence di DM. Web CS tetap memakai presence di room CS.
- **Biaya di room 500 penerima:** typing ±25.000 → ±167 event/dtk; presence room saham → 0.

### Pratinjau room saham di daftar chat (`0107`)

Room saham tidak mengirim `room_activity` per anggota (terlalu mahal). Daftar chat aplikasi karena itu memoll RPC ringan selama daftar terlihat:

- `get_room_previews(p_room_ids uuid[])` (≤ 50 id, read-only, tanpa kunci baris):
  - mengembalikan `{poll_seconds, rooms: [{room_id, last_message_at, last_message_preview, last_message_sender_id, unread_count, cursor}]}`;
  - hanya untuk room saham yang diikuti pemanggil; id lain diabaikan;
  - `unread_count` dan `cursor` sama dengan `get_my_rooms`, tetapi tanpa hitungan anggota.
- `rooms.preview_poll_seconds` (bawaan 15) dikirim di respons. Klien menjepitnya ke 5 dtk–5 mnt dan mengacaknya × 0,75–1,25 per putaran. Interval bisa diperlambat dari server saat beban tinggi tanpa rilis aplikasi.
- **Biaya:** 500 nasabah melihat daftar ≈ 33 req/dtk yang read-only, tanpa event Realtime dan tanpa jalur tulis baru.
  - Alternatif yang ditolak: subscribe `room:<id>` dari daftar (25 × L event/dtk) dan ringkasan ke `user:<id>` tiap anggota (tulis naik sesuai keanggotaan).

### Batas tenant

Event yang diterima setiap klien dihitung ke `REALTIME_MAX_EVENTS_PER_SECOND`, yang bawaannya sekarang 10.000. Lihat [produksi.md](../panduan/produksi.md#batas-realtime).

## Teks dua bahasa (`0224`–`0228`)

Server tidak lagi mengirim kalimat berbahasa Indonesia sebagai satu-satunya isi untuk hal yang dibaca nasabah. Klien menyusun teks dari kode dan nilai, atau memilih versi bahasa.

### Detail error (`0224`)

- `409 alert_already_met`: `details` berisi string JSON, bukan kalimat. Untuk `price_above`, `price_below`, dan `ref_change` isinya `{"stock_code": "BBCA", "price": 8700}`. Untuk `day_change` isinya `{"stock_code": "BBCA", "change_pct": 5.25}` (bertanda, titik desimal). Kode error lain tidak berubah.

### Payload notifikasi (`0224`)

- `idea`: selain `stock_code`, `direction`, `status`, `void_reason`, dan `change_pct`, payload membawa `target_price`, `stop_price`, `entry_price`, `result_price`, `resolved_date` (ISO), dan `days_used`. `title`/`body` berbahasa Indonesia tetap ada untuk klien lama.
- `appeal`: klien menyusun teks dari `status` (`accepted`/`rejected`) dan `target_type`. `title`/`body` lama tetap ada.
- `trade_share`: `title` dan `body` disimpan sebagai objek `{"id": "...", "en": "..."}`.
- Push `idea`, `appeal`, dan `quote` kini punya teks Inggris untuk perangkat berbahasa `en`.

### Konten staf dalam bahasa Inggris (`0225`)

Staf bisa mengisi versi Inggris (opsional) untuk banner/popup, kampanye notifikasi, judul pengumuman, dan dokumen hukum. RPC berikut menerima `p_language` (`en`, `en-US`, `en_GB` → Inggris; selain itu atau kosong → Indonesia). Nama dan bentuk field tidak berubah; isinya diganti versi Inggris bila ada, selain itu tetap bahasa Indonesia.

| RPC | Field yang mengikuti bahasa |
|---|---|
| `get_client_config(p_platform, p_app_version, p_language)` | `banners[].title`, `body`, `cta_label` |
| `get_app_notice(p_id, p_language)` | `title`, `body`, `cta_label`; tambahan `language` (`en`/`id`) |
| `get_legal_documents(p_language)` | `title`, `body`, `change_summary`; tambahan `language` |
| `get_pending_consents(p_language)` | `title`, `body`; tambahan kolom `language` |
| `get_pinned_posts(p_scope, p_stock_code, p_language)` | `title` (pengumuman) |

- Versi Bahasa Indonesia tetap yang mengikat untuk dokumen hukum. Tampilkan `language` bila perlu memberi tahu bahwa versi Inggris belum tersedia.
- Notifikasi info (`announcement` dengan `notice_id`) membawa `title_en`, `body_en` (cuplikan ≤ 280 karakter), dan `cta_label_en` bila ada. Notifikasi kampanye (`announcement` dengan `campaign_id`) membawa `title_en` dan `body_en`. Push memakai keduanya untuk perangkat `en`.
- Klien lama yang tidak mengirim `p_language` tetap menerima bahasa Indonesia.

### Angka di error batas (`0227`)

`details` error berikut kini berisi string JSON, bukan kalimat. `message` (kode) tidak berubah.

| Kode | `details` |
|---|---|
| `too_many_links`, `too_many_mentions`, `too_many_stock_tags` | `{"max": 3}` (angka dari pengaturan) |
| `price_alert_limit`, `price_alert_stock_limit`, `price_alert_stocks_limit` | `{"max": 20}` |
| `idea_limit`, `idea_follow_limit` | `{"max": n}` |
| `pin_limit`, `too_many_targets`, `subscription_limit`, `too_many_rooms` | `{"max": n}` |
| `query_too_short` | `{"min": 2}` |
| `edit_window_expired` (postingan/komentar), `edit_window_closed` (pesan chat) | `{"minutes": 15}` |
| `attachment_too_large` (chat) | `{"max_bytes": 5242880}` |
| `attachment_too_long` (video chat CS) | `{"max_seconds": n}` |
| `invalid_idea_levels` (target di sisi yang salah dari harga terakhir) | `{"direction": "bullish", "last_price": 8700}` |

`invalid_idea_levels` untuk harga batas yang berada di sisi target tetap berupa kalimat (tanpa angka). Error lain yang belum tercantum di sini masih berupa kalimat; klien menampilkan teks sendiri dari kode.

### Jenis pratinjau chat (`0228`)

`last_message_preview` tetap diisi seperti sebelumnya (`[lampiran]`, `[pesan dihapus]`, kalimat kejadian grup) untuk klien lama. Kolom baru memberi tahu klien kapan harus menyusun teksnya sendiri:

- `chat_rooms.last_message_kind`, `get_my_rooms`/`get_my_room` (`last_message_kind`, `last_message_payload`), dan `get_room_previews` (`rooms[].last_message_kind`, `rooms[].last_message_payload`).
- Nilai: `text` (pakai pratinjau apa adanya), `attachment`, `deleted`, `group_event` (payload berisi `event`, `actor_id`, `actor_name`, dan parameter seperti `target_name`, `name`, `setting`, `value`), atau jenis pesan sistem CS (`system`, `quick_reply`, `help_link`, `identity_request`, `csat`; payload berisi `code` dan `texts` `{id, en}`).
- `room_activity` membawa `preview_kind` dan `preview_payload` dengan arti yang sama.
- `get_message_requests` mendapat kolom `last_message_kind` (`text` atau `attachment`).
- Trigger `chat_rooms_32_message_kind` mengisi jenisnya setiap kali pratinjau berubah, jadi semua jalur yang menulis pratinjau (kirim, edit, hapus, antrean room saham, retensi) ikut benar. Pesan teks yang kebetulan berbunyi `[lampiran]` tetap `text`.
