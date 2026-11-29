begin;
select plan(31);

update cs.cs_settings set value = 'false' where key = 'compliance.policy_four_eyes';
delete from private.media_signal_jobs;

select tests.create_user('is_ani') as ani \gset
select tests.create_user('is_budi') as budi \gset
select tests.create_user('is_cici') as cici \gset
select tests.create_user('is_dodi') as dodi \gset
select tests.create_agent('Kirana', '{compliance}', '{}') as kirana \gset
select tests.create_agent('Dodi Mod', '{community}', '{}') as mod \gset
select tests.create_agent('Rina', '{cs_agent}', '{"general": 1}') as rina \gset
update cs.agents set community_permissions = '{community.moderate}' where user_id = :'mod';

insert into public.chat_rooms (type, name, created_by) values ('group', 'Uji sinyal', :'ani') returning id as room \gset
insert into public.chat_rooms (type, customer_id, created_by) values ('support', :'budi', :'budi') returning id as cs_room \gset

insert into storage.objects (bucket_id, name, owner, owner_id) values
  ('attachments', 'posts/' || :'ani' || '/wa.jpg', :'ani', :'ani'),
  ('attachments', 'posts/' || :'ani' || '/qr.jpg', :'ani', :'ani'),
  ('attachments', 'rooms/' || :'room' || '/' || :'ani' || '/chat.jpg', :'ani', :'ani'),
  ('attachments', 'rooms/' || :'cs_room' || '/' || :'budi' || '/bukti.jpg', :'budi', :'budi'),
  ('attachments', 'posts/' || :'ani' || '/dup.jpg', :'ani', :'ani'),
  ('attachments', 'posts/' || :'budi' || '/dup.jpg', :'budi', :'budi'),
  ('attachments', 'posts/' || :'cici' || '/dup.jpg', :'cici', :'cici'),
  ('attachments', 'posts/' || :'dodi' || '/flat.jpg', :'dodi', :'dodi'),
  ('avatars', :'ani' || '/a.jpg', :'ani', :'ani');

select is((select count(*)::int from private.media_signal_jobs), 7, 'Gambar post dan chat masuk antrean, avatar tidak');
select is((select count(*)::int from private.media_signal_jobs where name like 'rooms/' || :'cs_room' || '%'), 0,
  'Gambar di chat CS tidak dipindai');

select tests.authenticate_as(:'ani');
select throws_ok($$select public.media_signals_claim('x')$$, '42501', null, 'Pengguna biasa tidak bisa mengambil antrean');
reset role;

select tests.authenticate_service();
select public.media_signals_claim('signals-1', 50) as claim \gset
select is(jsonb_array_length(:'claim'::jsonb -> 'jobs'), 7, 'Layanan mengambil semua pekerjaan');
select is(:'claim'::jsonb -> 'config' ->> 'ocr', 'true', 'Klaim membawa pengaturan');
select is(jsonb_array_length(public.media_signals_claim('signals-2', 50) -> 'jobs'), 0, 'Pekerjaan yang sedang dikerjakan tidak diambil lagi');
reset role;

select id as wa_job from private.media_signal_jobs where name = 'posts/' || :'ani' || '/wa.jpg' \gset
select id as qr_job from private.media_signal_jobs where name = 'posts/' || :'ani' || '/qr.jpg' \gset
select id as chat_job from private.media_signal_jobs where name like 'rooms/%/chat.jpg' \gset
select id as dup_a from private.media_signal_jobs where name = 'posts/' || :'ani' || '/dup.jpg' \gset
select id as dup_b from private.media_signal_jobs where name = 'posts/' || :'budi' || '/dup.jpg' \gset
select id as dup_c from private.media_signal_jobs where name = 'posts/' || :'cici' || '/dup.jpg' \gset
select id as flat_job from private.media_signal_jobs where name = 'posts/' || :'dodi' || '/flat.jpg' \gset

select tests.authenticate_service();
select public.media_signals_report(:'wa_job', '{"phash": "a1b2c3d4e5f60718", "text": "Gabung grup sinyal saham gratis, hubungi WA 0812-3456-7890 sekarang", "qr": []}') as wa \gset
select is(:'wa'::jsonb ->> 'held', 'true', 'Teks dengan nomor telepon di gambar menahan gambar');
select is(:'wa'::jsonb -> 'reasons', '["text"]'::jsonb, 'Alasan penahanan adalah teks');
select public.media_signals_report(:'qr_job', '{"phash": "0f0f0f0f12345678", "text": "", "qr": ["https://bit.ly/grup-cuan"]}') as qr \gset
select is(:'qr'::jsonb -> 'reasons', '["qr"]'::jsonb, 'QR berisi tautan menahan gambar');
select is(public.media_signals_report(:'chat_job', '{"phash": "1111222233334444", "text": "Laba bersih naik 12% yoy", "qr": []}') ->> 'held',
  'false', 'Teks biasa tidak menahan gambar');
select is(public.media_signals_report(:'dup_a', '{"phash": "f0e1d2c3b4a59687", "text": "", "qr": []}') ->> 'held', 'false',
  'Gambar pertama belum dianggap berulang');
select is(public.media_signals_report(:'dup_b', '{"phash": "f0e1d2c3b4a59686", "text": "", "qr": []}') ->> 'held', 'false',
  'Gambar mirip dari dua akun belum ditahan');
select public.media_signals_report(:'dup_c', '{"phash": "f0e1d2c3b4a59684", "text": "", "qr": []}') as dup \gset
select is(:'dup'::jsonb -> 'reasons', '["duplicate"]'::jsonb, 'Gambar mirip dari tiga akun ditahan sebagai berulang');
select is(public.media_signals_report(:'flat_job', '{"phash": "0000000000000000", "text": "", "qr": []}') ->> 'held', 'false',
  'Hash gambar polos diabaikan');
select is(public.media_signals_report(:'wa_job', '{"phash": "a1b2c3d4e5f60718"}') ->> 'status', 'ignored',
  'Laporan ganda diabaikan');
reset role;

select is((select status from private.media_reviews where name = 'posts/' || :'ani' || '/wa.jpg'), 'pending',
  'Gambar yang ditahan masuk antrean tinjauan');
select is((select signals -> 'text' -> 'categories' from private.media_reviews where name = 'posts/' || :'ani' || '/wa.jpg'),
  '["phone"]'::jsonb, 'Tinjauan memuat kategori teks');
select is((select signals -> 'duplicate' ->> 'accounts' from private.media_reviews where name = 'posts/' || :'cici' || '/dup.jpg'),
  '3', 'Tinjauan memuat jumlah akun');
select is((select scores from private.media_reviews where name = 'posts/' || :'ani' || '/qr.jpg'), '{"qr": 1}'::jsonb,
  'Skor tinjauan berisi alasannya');

select tests.authenticate_as(:'budi');
select is((select count(*)::int from storage.objects where name = 'posts/' || :'ani' || '/wa.jpg'), 0,
  'Gambar yang ditahan tidak terlihat oleh orang lain');
reset role;

select id as wa_review from private.media_reviews where name = 'posts/' || :'ani' || '/wa.jpg' \gset
select tests.authenticate_agent(:'mod');
select ok(cs_api.community_media_review_decide(:'wa_review', 'remove', 'Ajakan grup berbayar') is not null,
  'Moderator menghapus gambar yang ditahan');
select is((select r.value -> 'signals' -> 'text' ->> 'action' from jsonb_array_elements(cs_api.community_media_reviews('removed') -> 'items') r
           where (r.value ->> 'id')::bigint = :'wa_review'), 'hold', 'Hub melihat sinyal teks di tinjauan');
reset role;

select is((select count(*)::int from private.media_hash_blocklist where phash = ('x' || 'a1b2c3d4e5f60718')::bit(64)::bigint), 1,
  'Hash gambar yang dihapus masuk daftar blokir');

insert into storage.objects (bucket_id, name, owner, owner_id)
values ('attachments', 'posts/' || :'dodi' || '/ulang.jpg', :'dodi', :'dodi');
select id as again_job from private.media_signal_jobs where name = 'posts/' || :'dodi' || '/ulang.jpg' \gset
select tests.authenticate_service();
select public.media_signals_claim('signals-1', 50) is not null as ok \gset
select is(public.media_signals_report(:'again_job', '{"phash": "a1b2c3d4e5f6071c", "text": "", "qr": []}') -> 'reasons',
  '["blocklisted"]'::jsonb, 'Gambar yang mirip gambar terhapus ditahan otomatis');
reset role;

insert into storage.objects (bucket_id, name, owner, owner_id)
values ('attachments', 'posts/' || :'dodi' || '/gagal.jpg', :'dodi', :'dodi');
select id as fail_job from private.media_signal_jobs where name = 'posts/' || :'dodi' || '/gagal.jpg' \gset
select tests.authenticate_service();
select public.media_signals_claim('signals-1', 50) is not null as ok \gset
select is(public.media_signals_report(:'fail_job', '{"error": "ocr_timeout"}') ->> 'status', 'retry', 'Error sementara dicoba lagi');
select is(public.media_signals_report(:'fail_job', '{"error": "not_found"}') ->> 'status', 'ignored',
  'Pekerjaan yang sedang menunggu jadwal ulang tidak dilaporkan dua kali');
reset role;

select tests.authenticate_agent(:'rina');
select throws_ok($$select cs_api.media_signals()$$, 'PT403', null, 'Agen biasa tidak bisa membuka pengaturan sinyal gambar');
reset role;

select tests.authenticate_agent(:'kirana');
select is(cs_api.media_signals() -> 'held_7d' ->> 'duplicate', '1', 'Kepatuhan melihat jumlah penahanan per alasan');
select throws_ok($$select cs_api.compliance_set_media_signals('{"duplicate_accounts": 1}')$$, 'PT400', 'invalid_media_signals',
  'Jumlah akun gambar berulang minimal 2');
select is(cs_api.compliance_set_media_signals('{"ocr": false}', 'Uji') -> 'config' ->> 'ocr', 'false', 'Kepatuhan mematikan OCR');
reset role;

update cs.cs_settings set value = '{"enabled": false}' where key = 'media.signals';
insert into storage.objects (bucket_id, name, owner, owner_id)
values ('attachments', 'posts/' || :'dodi' || '/mati.jpg', :'dodi', :'dodi');
select is((select count(*)::int from private.media_signal_jobs where name = 'posts/' || :'dodi' || '/mati.jpg'), 0,
  'Saat dimatikan, gambar baru tidak masuk antrean');

select * from finish();
rollback;
