begin;
select plan(17);

select tests.create_user('waw_ani') as ani \gset
select tests.create_user('waw_budi') as budi \gset

select tests.authenticate_as(:'ani');
select is(public.get_watchlist_auto_watch(), '{"enabled": false}'::jsonb, 'Bawaan mati bila belum pernah diatur');
select is(public.set_watchlist_auto_watch(true), '{"enabled": true}'::jsonb, 'Menyalakan mengembalikan nilai baru');
select is(public.get_watchlist_auto_watch(), '{"enabled": true}'::jsonb, 'Nilai tersimpan dan terbaca lagi');
select throws_ok($$select public.set_watchlist_auto_watch(null)$$, 'PT400', 'invalid_value', 'Nilai kosong ditolak');
select is((public.export_my_data() ->> 'watchlist_auto_watch')::boolean, true, 'Ekspor data memuat pengaturan');
reset role;

select tests.authenticate_as(:'budi');
select is(public.get_watchlist_auto_watch(), '{"enabled": false}'::jsonb, 'Pengaturan pengguna lain tidak ikut');
select is(public.set_watchlist_auto_watch(false), '{"enabled": false}'::jsonb, 'Mematikan tersimpan');
reset role;

select ok(not has_function_privilege('anon', 'public.get_watchlist_auto_watch()', 'execute'), 'Anon tidak bisa membaca');
select ok(not has_function_privilege('anon', 'public.set_watchlist_auto_watch(boolean)', 'execute'), 'Anon tidak bisa mengubah');

insert into public.stock_watchers (user_id, stock_code) values (:'budi', 'ASII');

select tests.authenticate_as(:'ani');
insert into public.stock_watchers (user_id, stock_code)
select :'ani'::uuid, c from unnest(array['BBCA', 'bbca', '$TLKM', 'ASII']) c
on conflict (user_id, stock_code) do nothing;
insert into public.stock_watchers (user_id, stock_code)
select :'ani'::uuid, c from unnest(array['BBCA', 'GOTO']) c
on conflict (user_id, stock_code) do nothing;
select is((select array_agg(stock_code order by stock_code) from public.stock_watchers where user_id = :'ani'),
  array['ASII', 'BBCA', 'GOTO', 'TLKM'], 'Sisipan massal mengabaikan duplikat, termasuk kode yang sama setelah dinormalkan');
select throws_ok(format($$insert into public.stock_watchers (user_id, stock_code)
                          select %L::uuid, c from unnest(array['UNVR', '9X-Y']) c
                          on conflict (user_id, stock_code) do nothing$$, :'ani'),
  '23514', 'invalid_stock_code', 'Satu kode tidak valid menggagalkan seluruh batch');
select ok(not exists (select 1 from public.stock_watchers where user_id = :'ani' and stock_code = 'UNVR'),
  'Batch yang gagal tidak menyisakan baris');
select throws_ok(format($$insert into public.stock_watchers (user_id, stock_code) values (%L, 'ADRO')
                          on conflict (user_id, stock_code) do nothing$$, :'budi'),
  '42501', null, 'Tidak bisa menambah pantauan untuk pengguna lain');
delete from public.stock_watchers where user_id = :'ani' and stock_code in ('BBCA', 'GOTO', 'ZZZZ');
select is((select array_agg(stock_code order by stock_code) from public.stock_watchers where user_id = :'ani'),
  array['ASII', 'TLKM'], 'Hapus massal dengan daftar kode');
delete from public.stock_watchers where stock_code = 'ASII';
reset role;
select ok(exists (select 1 from public.stock_watchers where user_id = :'budi' and stock_code = 'ASII'),
  'Hapus hanya mengenai baris milik sendiri');

select tests.authenticate_as(:'ani');
select public.delete_my_account();
reset role;
select ok(not exists (select 1 from private.watchlist_preferences where user_id = :'ani'),
  'Hapus akun menghapus pengaturan');
select ok(exists (select 1 from private.watchlist_preferences where user_id = :'budi'),
  'Pengaturan pengguna lain tetap ada');

select * from finish();
rollback;
