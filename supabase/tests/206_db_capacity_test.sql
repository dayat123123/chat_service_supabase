begin;
select plan(23);

select tests.create_agent('Sinta', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_agent('Maya', '{community}', '{}') as maya \gset
select tests.create_user('dbc_ani') as ani \gset

select ok(private.db_capacity_snapshot() > 0, 'Snapshot mencatat ukuran tabel');
select ok(exists (select 1 from private.db_table_sizes
                  where day = private.db_capacity_today() and schema_name = 'public' and table_name = 'messages'),
  'Tabel messages ikut tercatat');
select ok(exists (select 1 from private.db_size_daily where day = private.db_capacity_today() and database_bytes > 0),
  'Ukuran database harian tercatat');
select ok(not exists (select 1 from private.db_table_sizes
                      where day = private.db_capacity_today() and schema_name like 'pg\_%'),
  'Tabel sistem Postgres tidak ikut');

select private.db_capacity_snapshot() as again \gset
select is((select count(*)::int from private.db_table_sizes where day = private.db_capacity_today()), :again,
  'Snapshot ulang di hari yang sama tidak menggandakan baris');

select ok(exists (select 1 from private.db_table_sizes
                  where day = private.db_capacity_today() and schema_name = 'cs' and table_name = 'cs_audit_log'
                    and total_bytes >= (select pg_catalog.pg_total_relation_size(p.relid)
                                        from pg_catalog.pg_partition_tree('cs.cs_audit_log') p
                                        where p.isleaf limit 1)),
  'Tabel berpartisi dicatat sebagai satu tabel dengan ukuran semua partisinya');

insert into private.db_table_sizes (day, schema_name, table_name, total_bytes, table_bytes, index_bytes, est_rows)
select private.db_capacity_today() - 7, 'public', 'messages', greatest(s.total_bytes - 1048576, 0), 0, 0, 0
from private.db_table_sizes s
where s.day = private.db_capacity_today() and s.schema_name = 'public' and s.table_name = 'messages';

insert into private.db_table_sizes (day, schema_name, table_name, total_bytes, table_bytes, index_bytes, est_rows) values
  (private.db_capacity_today(), 'public', 'zz_huge', 9e12, 8e12, 1e12, 60000000),
  (private.db_capacity_today() - 8, 'public', 'zz_huge', 1e12, 1e12, 0, 1000);

select is((select growth_7d_bytes from private.db_capacity_tables(200) where schema_name = 'public' and table_name = 'messages'),
  (select total_bytes - greatest(total_bytes - 1048576, 0) from private.db_table_sizes
   where day = private.db_capacity_today() and schema_name = 'public' and table_name = 'messages'),
  'Pertumbuhan 7 hari dihitung dari snapshot seminggu lalu');

select ok(exists (select 1 from private.health_current() where key = 'db:table_rows:public.zz_huge'),
  'Kesehatan sistem memperingatkan tabel di atas 50 juta baris');
select ok(exists (select 1 from private.health_current() where key = 'db:table_growth:public.zz_huge'),
  'Kesehatan sistem memperingatkan tabel yang tumbuh cepat');
select ok(not exists (select 1 from private.health_current() where key = 'db:table_rows:public.messages'),
  'Tabel kecil tidak diperingatkan');
update private.settings set value = '70000000' where key = 'health.db_rows_warn';
select ok(not exists (select 1 from private.health_current() where key = 'db:table_rows:public.zz_huge'),
  'Ambang jumlah baris bisa diubah lewat pengaturan');
update private.settings set value = '50000000' where key = 'health.db_rows_warn';

insert into private.db_size_daily (day, database_bytes) values (private.db_capacity_today() - 7, 1048576);
update private.db_size_daily set database_bytes = 5e9 where day = private.db_capacity_today();
select ok(exists (select 1 from private.health_current() where key = 'db:size_growth'),
  'Kesehatan sistem memperingatkan database yang tumbuh cepat');

select tests.authenticate_agent(:'sinta');
select is((cs_api.database_capacity() -> 'tables' -> 0 ->> 'name'), 'zz_huge', 'Daftar tabel urut dari yang terbesar');
select is((cs_api.database_capacity() -> 'database' ->> 'growth_7d_bytes')::bigint, 5e9::bigint - 1048576,
  'Ringkasan memuat pertumbuhan database 7 hari');
select ok(jsonb_array_length(cs_api.database_capacity() -> 'history') >= 2, 'Riwayat ukuran harian tersedia');
select is((cs_api.database_queries() ->> 'available')::boolean, true, 'Statistik query tersedia');
select ok(jsonb_array_length(cs_api.database_queries('calls', 5) -> 'queries') <= 5, 'Jumlah query dibatasi');
select throws_ok($$select cs_api.database_queries('slowest')$$, 'PT400', 'invalid_sort', 'Urutan yang tidak dikenal ditolak');
select is((cs_api.database_queries_reset() ->> 'available')::boolean, true, 'Super Admin bisa mengatur ulang statistik query');
reset role;
select is((select count(*)::int from cs.cs_audit_log where action = 'system.query_stats_reset'), 1,
  'Pengaturan ulang statistik tercatat di audit');

select tests.authenticate_agent(:'maya');
select throws_ok($$select cs_api.database_capacity()$$, 'PT403', null, 'Staf selain Super Admin tidak bisa melihat');
reset role;

select tests.authenticate_as(:'ani');
select throws_ok($$select cs_api.database_queries()$$, 'PT403', null, 'Nasabah tidak bisa melihat statistik query');
reset role;

select ok(not has_function_privilege('authenticated', 'private.db_capacity_snapshot()', 'execute'),
  'Snapshot hanya dijalankan job terjadwal');

select * from finish();
rollback;
