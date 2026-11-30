begin;
select plan(13);

update cs.cs_settings set value = '{"enabled": false}' where key = 'ideas.config';
update public.feed_filters set enabled = true;

select tests.create_user('ift_ani') as ani \gset
select tests.create_user('ift_budi') as budi \gset
select tests.create_agent('ift_product', '{product}') as product \gset

insert into public.posts (id, author_id, body, created_at) values
  ('a1980000-0000-4000-8000-000000000001', :'budi', 'Teks biasa $IFTA', now() - interval '4 minutes'),
  ('a1980000-0000-4000-8000-000000000002', :'budi', 'Ide naik $IFTA', now() - interval '3 minutes'),
  ('a1980000-0000-4000-8000-000000000003', :'budi', 'Ide turun $IFTA', now() - interval '2 minutes');
insert into private.post_ideas (post_id, author_id, stock_code, direction, horizon_days, status) values
  ('a1980000-0000-4000-8000-000000000002', :'budi', 'IFTA', 'bullish', 5, 'open'),
  ('a1980000-0000-4000-8000-000000000003', :'budi', 'IFTA', 'bearish', 5, 'target_hit');

select tests.authenticate_as(:'ani');
select ok(not exists (select 1 from public.get_feed_filters() where key = 'ideas'),
  'Tab Ide tersembunyi selama Jejak ide mati');
select throws_ok($$select * from public.get_feed('stock', 'IFTA', null, 50, null, 'latest', false, null, 'ideas')$$,
  'PT400', 'invalid_filter', 'Filter Ide ditolak selama Jejak ide mati');
reset role;

update cs.cs_settings set value = '{"enabled": true}' where key = 'ideas.config';

select tests.authenticate_as(:'ani');
select results_eq(
  $$select key from public.get_feed_filters()$$,
  $$values ('latest'::text), ('top'), ('media'), ('polls'), ('ideas')$$,
  'Tab Ide tampil paling akhir saat Jejak ide aktif');
select results_eq(
  $$select label_id, label_en, content, icon from public.get_feed_filters() where key = 'ideas'$$,
  $$values ('Ide'::text, 'Ideas'::text, 'idea'::text, 'lightbulb'::text)$$,
  'Tab Ide punya label, isi, dan ikon bawaan');
select results_eq(
  $$select id from public.get_feed('stock', 'IFTA', null, 50, null, 'latest', false, null, 'ideas')$$,
  $$values ('a1980000-0000-4000-8000-000000000003'::uuid), ('a1980000-0000-4000-8000-000000000002'::uuid)$$,
  'Tab Ide hanya memuat postingan jejak ide, terbaru dulu, termasuk yang sudah selesai');
select is((select count(*)::integer from public.get_feed('global', null, null, 50, null, 'latest', false, null, 'ideas')
            where author_id = :'budi'), 2, 'Tab Ide juga menyaring stream global');
select is((select count(*)::integer from public.get_feed('stock', 'IFTA', null, 50, null, 'latest', false, null, 'latest')), 3,
  'Tab Terbaru tetap memuat semua postingan');
reset role;

select tests.authenticate_agent(:'product');
select is((select e ->> 'available' from jsonb_array_elements(cs_api.admin_feed_filters()) e where e ->> 'key' = 'ideas'),
  'true', 'Hub melihat tab Ide tersedia saat Jejak ide aktif');
select is((select e ->> 'enabled' from jsonb_array_elements(cs_api.admin_set_feed_filter_enabled('ideas', false)) e
            where e ->> 'key' = 'ideas'), 'false', 'Hub bisa mematikan tab Ide');
reset role;

select tests.authenticate_as(:'ani');
select ok(not exists (select 1 from public.get_feed_filters() where key = 'ideas'),
  'Tab Ide yang dimatikan Hub tidak tampil di aplikasi');
reset role;

update cs.cs_settings set value = '{"enabled": false}' where key = 'ideas.config';
select tests.authenticate_agent(:'product');
select is((select e ->> 'available' from jsonb_array_elements(cs_api.admin_set_feed_filter_enabled('ideas', true)) e
            where e ->> 'key' = 'ideas'), 'false', 'Hub diberi tahu tab Ide tidak tampil selama Jejak ide mati');
select is((select e ->> 'available' from jsonb_array_elements(cs_api.admin_feed_filters()) e where e ->> 'key' = 'polls'),
  'true', 'Tab lain selalu tersedia');
reset role;

select throws_ok($$insert into public.feed_filters (key, label_en, label_id, content) values ('ideas2', 'X', 'X', 'idea')$$,
  '23514', null, 'Tab baru di luar bawaan tetap ditolak');

select * from finish();
rollback;
