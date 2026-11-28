begin;
select plan(8);

update private.rate_limits set max_count = 1000 where action in ('post', 'post_share_link');
update private.settings set value = '0' where key = 'safety.new_account_days';
update cs.cs_settings set value = private.share_links_defaults() || '{"enabled": true, "base_url": "https://share.olt.test"}'
 where key = 'share.links';

select tests.create_agent('Sinta', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_agent('Nadia', '{cs_agent}', '{"general": 2}') as nadia \gset
select tests.create_user('sr_ani') as ani \gset

insert into public.posts (author_id, body) values (:'ani', 'Post statistik') returning id as post \gset
select tests.authenticate_as(:'ani');
select public.post_share_link(:'post') ->> 'code' as code \gset
reset role;

insert into private.post_share_daily (post_id, day, views, app_opens, android) values
  (:'post', private.share_stats_day(), 5, 1, 1),
  (:'post', private.share_stats_day() - 10, 7, 0, 2),
  (:'post', private.share_stats_day() - 100, 9, 0, 0);

select private.share_stats_day() as today \gset

select tests.authenticate_agent(:'nadia');
select throws_ok(format('select cs_api.share_link_stats_range(%L, %L)', current_date - 6, current_date),
  'PT403', 'role_forbidden', 'Agen biasa tidak bisa membaca statistik rentang');
reset role;

select tests.authenticate_agent(:'sinta');
select cs_api.share_link_stats_range((:'today'::date - 13), :'today'::date) as two_weeks \gset
select is((:'two_weeks'::jsonb -> 'totals' ->> 'views')::int, 12, 'Rentang 14 hari memuat hari ini dan 10 hari lalu');
select is((:'two_weeks'::jsonb ->> 'days')::int, 14, 'Jumlah hari mengikuti rentang');
select is(jsonb_array_length(:'two_weeks'::jsonb -> 'daily'), 14, 'Deret harian sepanjang rentang');
select is((cs_api.share_link_stats_range(:'today'::date - 120, :'today'::date - 50)
           -> 'totals' ->> 'views')::int, 9, 'Rentang lampau hanya memuat hari di dalamnya');
select throws_ok(format('select cs_api.share_link_stats_range(%L, %L)', current_date, current_date - 1),
  'PT400', 'invalid_range', 'Tanggal awal setelah tanggal akhir ditolak');
select throws_ok(format('select cs_api.share_link_stats_range(%L, %L)', current_date - 400, current_date),
  'PT400', 'invalid_range', 'Rentang lebih dari 366 hari ditolak');
select is((cs_api.share_link_stats(30) -> 'totals' ->> 'views')::int, 12, 'Versi 7/30/90 hari tetap berjalan');
reset role;

select * from finish();
rollback;
