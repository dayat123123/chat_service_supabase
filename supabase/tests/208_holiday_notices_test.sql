begin;
select plan(29);

update cs.cs_settings set value = '100000' where key = 'integration.broadcast_batch_size';
delete from cs.holidays;
insert into cs.holidays (day, name, kind) values
  ('2026-12-24', 'Cuti bersama Kelahiran Yesus Kristus', 'collective_leave'),
  ('2026-12-25', 'Kelahiran Yesus Kristus', 'national'),
  ('2026-12-31', 'Libur bursa akhir tahun', 'exchange'),
  ('2027-01-01', 'Tahun Baru 2027 Masehi', 'national'),
  ('2027-01-05', 'Isra Mikraj Nabi Muhammad SAW', 'national');
delete from private.holiday_notices;

select tests.create_user('hn_ani') as ani \gset
select tests.create_agent('Sinta Libur', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_agent('Rina Libur', '{cs_agent}') as rina \gset

select is(cs.setting('market.holiday_notice') ->> 'enabled', 'true', 'Pemberitahuan libur aktif secara bawaan');
select is(cs.setting('market.holiday_notice') ->> 'push_time', '16:30', 'Jam kirim bawaan 16.30 WIB');
select is(cs.format_day('2026-12-25', 'id'), 'Jumat, 25 Desember 2026', 'Tanggal bahasa Indonesia');
select is(cs.format_day('2026-12-25', 'en'), 'Friday, 25 December 2026', 'Tanggal bahasa Inggris');

select is(private.market_closure('2026-12-24') - 'names',
  '{"start_day": "2026-12-24", "last_day": "2026-12-25", "reopen_day": "2026-12-28", "push_day": "2026-12-23"}'::jsonb,
  'Cuti bersama, Natal, dan akhir pekan digabung; bursa buka lagi Senin');
select is(jsonb_array_length(private.market_closure('2026-12-24') -> 'names'), 2, 'Nama kedua libur ikut');
select is(private.market_closure('2026-12-23'), null, 'Hari bursa biasa bukan penutupan');

select is(private.holiday_notice_tick('2026-12-23 16:00+07'), null, 'Belum dikirim sebelum jam kirim');
select is(private.holiday_notice_tick('2026-12-22 17:00+07'), null, 'Tidak dikirim bila besok bursa buka');
select private.holiday_notice_tick('2026-12-23 16:31+07') as notice \gset
select ok(nullif(:'notice', '') is not null, 'Dikirim di hari bursa terakhir sebelum libur setelah jam kirim');

select is((select reopen_day from private.holiday_notices where start_day = '2026-12-24'), '2026-12-28'::date,
  'Penutupan tercatat sampai bursa buka lagi');
select is((select b.title from private.app_banners b join private.app_notices n on n.banner_id = b.id where n.id = :'notice'),
  'Bursa libur Kamis, 24 Desember 2026 – Jumat, 25 Desember 2026', 'Judul memakai rentang tanggal libur');
select ok((select b.body from private.app_banners b join private.app_notices n on n.banner_id = b.id where n.id = :'notice')
            like '%. Perdagangan dibuka kembali Senin, 28 Desember 2026.', 'Isi menyebut kapan bursa buka lagi');
select is((select b.display || ' ' || b.ends_at::text from private.app_banners b
           join private.app_notices n on n.banner_id = b.id where n.id = :'notice'),
  'strip ' || '2026-12-28 00:00+07'::timestamptz::text, 'Strip banner tampil sampai hari bursa buka');
select is((select t.title from private.content_translations t join private.app_notices n on n.banner_id = t.ref_id
           where n.id = :'notice' and t.kind = 'banner'),
  'Market closed Thursday, 24 December 2026 – Friday, 25 December 2026', 'Teks Inggris ikut dibuat');

select is(private.holiday_notice_tick('2026-12-23 17:00+07'), null, 'Penutupan yang sama tidak dikirim dua kali');
select is(private.holiday_notice_tick('2026-12-24 16:31+07'), null, 'Tidak dikirim di hari libur');

update private.app_notices set send_at = now() - interval '1 minute' where id = :'notice';
select private.app_notice_tick();
select is((select n.payload ->> 'title_en' from public.notifications n
           where n.user_id = :'ani' and n.type = 'announcement' and n.payload ->> 'notice_id' = :'notice'),
  'Market closed Thursday, 24 December 2026 – Friday, 25 December 2026', 'Nasabah menerima notifikasi dua bahasa');

insert into cs.holidays (day, name, kind) values ('2026-12-09', 'Libur uji', 'exchange');
select is(private.holiday_notice_upcoming('2026-12-08 10:00+07') ->> 'start_day', '2026-12-09', 'Pratinjau menemukan libur berikutnya');
select is(private.holiday_notice_upcoming('2026-12-24 10:00+07') ->> 'start_day', '2026-12-31',
  'Saat libur berjalan, pratinjau menunjuk libur sesudahnya');
select private.holiday_notice_tick('2026-12-08 16:31+07') as single \gset
select is((select n.title || ' | ' || n.body from private.app_notices n where n.id = :'single'),
  'Bursa libur Rabu, 9 Desember 2026 | Libur uji. Perdagangan dibuka kembali Kamis, 10 Desember 2026.',
  'Libur satu hari memakai satu tanggal');

update cs.cs_settings set value = jsonb_set(value, '{enabled}', 'false') where key = 'market.holiday_notice';
select is(private.holiday_notice_tick('2026-12-30 16:31+07'), null, 'Tidak dikirim saat dimatikan');
update cs.cs_settings set value = jsonb_set(value, '{enabled}', 'true') where key = 'market.holiday_notice';
select isnt(private.holiday_notice_tick('2026-12-30 16:31+07'), null, 'Dikirim lagi setelah dinyalakan');
select is((select reopen_day from private.holiday_notices where start_day = '2026-12-31'), '2027-01-04'::date,
  'Libur akhir tahun dan Tahun Baru digabung sampai Senin');

select tests.authenticate_agent(:'sinta');
select lives_ok($$select cs_api.admin_set_setting('market.holiday_notice',
  '{"enabled": true, "push_time": "15:15", "title": {"id": "Libur bursa {tanggal}", "en": "Market holiday {tanggal}"},
    "body": {"id": "{libur}. Buka lagi {buka}.", "en": "{libur}. Opens {buka}."}}')$$, 'Super Admin bisa mengubah teks dan jam kirim');
select throws_ok($$select cs_api.admin_set_setting('market.holiday_notice',
  '{"enabled": true, "push_time": "15:15", "title": {"id": "Libur {nama}", "en": "Holiday {tanggal}"},
    "body": {"id": "{libur}", "en": "{libur}"}}')$$, 'PT400', null, 'Isian otomatis yang tidak dikenal ditolak');
select throws_ok($$select cs_api.admin_set_setting('market.holiday_notice',
  '{"enabled": true, "push_time": "25:00", "title": {"id": "Libur {tanggal}", "en": "Holiday {tanggal}"},
    "body": {"id": "{libur}", "en": "{libur}"}}')$$, 'PT400', null, 'Jam kirim harus HH:MM');
select ok(cs_api.holiday_notice_overview() ? 'next' and jsonb_array_length(cs_api.holiday_notice_overview() -> 'recent') = 3,
  'Super Admin melihat libur berikutnya dan pemberitahuan terakhir');
reset role;

select tests.authenticate_agent(:'rina', 'aal1');
select throws_ok($$select cs_api.holiday_notice_overview()$$, null, null, 'Agen biasa tidak bisa melihat pengaturan');
reset role;

select * from finish();
rollback;
