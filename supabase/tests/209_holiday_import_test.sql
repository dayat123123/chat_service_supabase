begin;
select plan(12);

delete from cs.holidays;
select tests.create_agent('Sinta Impor', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_agent('Rina Impor', '{cs_agent}') as rina \gset
insert into cs.holidays (day, name, kind) values ('2027-01-01', 'Tahun Baru', 'national');

select tests.authenticate_agent(:'sinta');
select is(cs_api.admin_import_holidays('[
    {"day": "2027-01-01", "name": "Tahun Baru 2027 Masehi", "kind": "national"},
    {"day": "2027-03-10", "name": "Idulfitri 1448 H", "kind": "national"},
    {"day": "2027-03-11", "name": "Cuti bersama Idulfitri", "kind": "collective_leave"},
    {"day": "2027-12-31", "name": "Libur bursa akhir tahun", "kind": "exchange"},
    {"day": "2027-12-31", "name": "Libur bursa akhir tahun", "kind": "exchange"}
  ]'),
  '{"added": 3, "updated": 1, "unchanged": 0}'::jsonb, 'Impor menambah tanggal baru dan memperbarui tanggal yang ada');
select is((select count(*)::int from cs.holidays where extract(year from day) = 2027), 4, 'Baris ganda yang sama dihitung sekali');
select is((select name from cs.holidays where day = '2027-01-01'), 'Tahun Baru 2027 Masehi', 'Nama tanggal yang ada diperbarui');
select is((select updated_by from cs.holidays where day = '2027-03-11'), :'sinta'::uuid, 'Pengimpor tercatat sebagai pengubah');
select is(cs_api.admin_import_holidays('[{"day": "2027-03-10", "name": "Idulfitri 1448 H", "kind": "national"}]'),
  '{"added": 0, "updated": 0, "unchanged": 1}'::jsonb, 'Impor ulang tanpa perubahan tidak mengubah apa pun');

select throws_ok($$select cs_api.admin_import_holidays('[{"day": "2027-02-30", "name": "Salah", "kind": "national"}]')$$,
  'PT400', 'invalid_day', 'Tanggal yang tidak ada ditolak');
select throws_ok($$select cs_api.admin_import_holidays('[{"day": "2027-05-01", "name": "Hari Buruh", "kind": "nasional"}]')$$,
  'PT400', 'invalid_kind', 'Jenis yang tidak dikenal ditolak');
select throws_ok($$select cs_api.admin_import_holidays('[{"day": "2027-05-01", "name": "X", "kind": "national"}]')$$,
  'PT400', 'invalid_name', 'Nama terlalu pendek ditolak');
select throws_ok($$select cs_api.admin_import_holidays('[
    {"day": "2027-05-01", "name": "Hari Buruh", "kind": "national"},
    {"day": "2027-05-01", "name": "Hari Buruh", "kind": "exchange"}]')$$,
  'PT400', 'import_conflict', 'Tanggal sama dengan jenis berbeda ditolak');
select throws_ok($$select cs_api.admin_import_holidays('[]')$$, 'PT400', 'invalid_import', 'File kosong ditolak');
select is((select count(*)::int from cs.cs_audit_log where action = 'holiday.import' and actor_id = :'sinta'), 2, 'Setiap impor tercatat di audit');
reset role;

select tests.authenticate_agent(:'rina', 'aal1');
select throws_ok($$select cs_api.admin_import_holidays('[{"day": "2027-05-01", "name": "Hari Buruh", "kind": "national"}]')$$,
  null, null, 'Agen biasa tidak bisa mengimpor hari libur');
reset role;

select * from finish();
rollback;
