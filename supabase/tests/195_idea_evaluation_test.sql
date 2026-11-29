begin;
select plan(36);

update private.rate_limits set max_count = 1000 where action in ('post', 'post_idea');
update private.settings set value = '0' where key = 'safety.new_account_days';
update cs.cs_settings set value = '{"enabled": true}' where key = 'ideas.config';
delete from private.market_daily_prices;
delete from private.market_trading_days;

select tests.create_agent('Sinta', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_agent('Maya', '{community}', '{}') as maya \gset
select tests.create_agent('Rina', '{cs_agent}', '{"general": 1}') as rina \gset
select tests.create_user('ie_ani') as ani \gset
select tests.create_user('ie_budi') as budi \gset

select tests.authenticate_agent(:'sinta');
select cs_api.admin_set_community_permissions(:'maya', '{community.moderate}') is not null as ok \gset
select cs_api.integration_key_create('Harga OLT', '{market_data}', null, '{}', 600) ->> 'id' as market_key \gset
select cs_api.integration_key_create('Notif OLT', '{notify}', null, '{}', 600) ->> 'id' as notify_key \gset
reset role;

select tests.authenticate_as(:'ani');
select (p).id as up from public.create_post('$BBCA tembus', p_idea => '{"stock_code": "BBCA", "direction": "bullish", "horizon_days": 5, "target_price": 10500, "stop_price": 9000}') p \gset
select (p).id as down from public.create_post('$BBCA koreksi', p_idea => '{"stock_code": "BBCA", "direction": "bearish", "horizon_days": 5, "target_price": 9500, "stop_price": 10500}') p \gset
select (p).id as flat from public.create_post('$TLKM pelan', p_idea => '{"stock_code": "TLKM", "direction": "bullish", "horizon_days": 5}') p \gset
select (p).id as closing from public.create_post('$ASII', p_idea => '{"stock_code": "ASII", "direction": "bullish", "horizon_days": 20, "target_price": 6000}') p \gset
select (p).id as gap from public.create_post('$GOTO', p_idea => '{"stock_code": "GOTO", "direction": "bullish", "horizon_days": 5, "target_price": 120}') p \gset
select (p).id as late from public.create_post('$BBRI', p_idea => '{"stock_code": "BBRI", "direction": "bullish", "horizon_days": 5, "target_price": 5000}') p \gset
select (p).id as susp from public.create_post('$UNVR', p_idea => '{"stock_code": "UNVR", "direction": "bearish", "horizon_days": 5}') p \gset
select (p).id as nodata from public.create_post('$XQZW', p_idea => '{"stock_code": "XQZW", "direction": "bullish", "horizon_days": 5}') p \gset
select (p).id as gone from public.create_post('$BBCA hapus', p_idea => '{"stock_code": "BBCA", "direction": "bullish", "horizon_days": 5}') p \gset
reset role;

update private.post_ideas set created_at = '2026-11-02 10:00+07' where author_id = :'ani';
update private.post_ideas set created_at = '2026-11-02 17:00+07' where post_id = :'down';
update private.post_ideas set close_requested_at = '2026-11-03 10:00+07' where post_id = :'closing';

select tests.authenticate_as(:'budi');
select public.follow_post_idea(:'up') is not null as ok \gset
reset role;

update public.posts set deleted_at = now() where id = :'gone';
select is((select status || '/' || void_reason from private.post_ideas where post_id = :'gone'), 'void/post_removed',
  'Postingan dihapus langsung membatalkan idenya');

select tests.authenticate_service();
select throws_ok(format($$select public.integration_market_prices(%L, '[{"code": "BBCA"}]')$$, :'notify_key'),
  'PT403', 'scope_forbidden', 'Key tanpa izin market_data ditolak');
select throws_ok(format($$select public.integration_market_prices(%L, '{}')$$, :'market_key'),
  'PT400', 'invalid_prices', 'Isi selain array ditolak');
select public.integration_market_prices(:'market_key', '[
  {"code": "BBCA", "date": "2026-11-02", "open": 9950, "high": 10050, "low": 9900, "close": 10000, "volume": 1000},
  {"code": "BBCA", "date": "2026-11-03", "open": 10050, "high": 10300, "low": 10000, "close": 10200},
  {"code": "BBCA", "date": "2026-11-04", "open": 10250, "high": 10600, "low": 10200, "close": 10550},
  {"code": "BBCA", "date": "2026-11-05", "open": 10550, "high": 10600, "low": 10400, "close": 10500},
  {"code": "BBCA", "date": "2026-11-06", "open": 10500, "high": 10500, "low": 10500, "close": 10500},
  {"code": "BBCA", "date": "2026-11-09", "open": 10500, "high": 10500, "low": 10500, "close": 10500},
  {"code": "TLKM", "date": "2026-11-02", "open": 3000, "high": 3000, "low": 3000, "close": 3000},
  {"code": "TLKM", "date": "2026-11-03", "open": 3050, "high": 3050, "low": 3050, "close": 3050},
  {"code": "TLKM", "date": "2026-11-04", "open": 3020, "high": 3020, "low": 3020, "close": 3020},
  {"code": "TLKM", "date": "2026-11-05", "open": 3080, "high": 3080, "low": 3080, "close": 3080},
  {"code": "TLKM", "date": "2026-11-06", "open": 3060, "high": 3060, "low": 3060, "close": 3060},
  {"code": "TLKM", "date": "2026-11-09", "open": 3100, "high": 3100, "low": 3100, "close": 3100},
  {"code": "ASII", "date": "2026-11-02", "open": 5000, "high": 5000, "low": 5000, "close": 5000},
  {"code": "ASII", "date": "2026-11-03", "open": 5100, "high": 5100, "low": 5100, "close": 5100},
  {"code": "GOTO", "date": "2026-11-02", "open": 98, "high": 101, "low": 97, "close": 100},
  {"code": "GOTO", "date": "2026-11-03", "open": 20, "high": 21, "low": 19, "close": 20},
  {"code": "BBRI", "date": "2026-11-02", "open": 5100, "high": 5100, "low": 5100, "close": 5100},
  {"code": "UNVR", "date": "2026-11-02", "suspended": true},
  {"code": "TLKM", "date": "2026-11-07", "open": 1, "high": 1, "low": 1, "close": 1},
  {"code": "TLKM", "date": "2026-11-10", "open": 3000, "high": 2900, "low": 3000, "close": 3000},
  {"code": "bad code", "date": "2026-11-02", "open": 1, "high": 1, "low": 1, "close": 1}
]') as ingest \gset
select is((:'ingest'::jsonb ->> 'accepted')::int, 18, 'Baris harga yang valid diterima');
select is(:'ingest'::jsonb -> 'errors', '[{"index": 18, "code": "TLKM", "error": "weekend"},
  {"index": 19, "code": "TLKM", "error": "invalid_price"}, {"index": 20, "code": "BAD CODE", "error": "invalid_code"}]'::jsonb,
  'Baris tidak valid dilaporkan per indeks');
select is((:'ingest'::jsonb ->> 'gaps')::int, 1, 'Lonjakan harga GOTO di luar batas bursa terdeteksi');
reset role;

select is((select stocks from private.market_trading_days where trade_date = '2026-11-02'), 5,
  'Hari bursa mencatat jumlah saham yang diperdagangkan');
select is(private.evaluate_ideas(), 0, 'Data yang baru masuk belum dinilai selama 20 menit');
update private.market_trading_days set updated_at = now() - interval '1 hour';
select is(private.evaluate_ideas(), 8, 'Semua ide aktif dinilai');

select is((select row(status, entry_price, result_price, change_pct, resolved_date)::text from private.post_ideas where post_id = :'up'),
  '(target_hit,10000.00,10500.00,5.00,2026-11-04)', 'Target bullish tercapai saat harga tertinggi menyentuhnya');
select is((select row(status, entry_date, result_price, change_pct)::text from private.post_ideas where post_id = :'down'),
  '(stop_hit,2026-11-03,10500.00,2.94)', 'Ide setelah 15.50 WIB memakai penutupan hari bursa berikutnya dan menyentuh batas');
select is((select row(status, days_used, result_price, change_pct)::text from private.post_ideas where post_id = :'flat'),
  '(expired,5,3100.00,3.33)', 'Ide tanpa target selesai setelah 5 hari bursa');
select is((select row(status, resolved_date, result_price, change_pct)::text from private.post_ideas where post_id = :'closing'),
  '(closed,2026-11-03,5100.00,2.00)', 'Ide yang ditutup penulis memakai harga penutupan hari itu');
select is((select row(status, days_used)::text from private.post_ideas where post_id = :'gap'), '(open,0)',
  'Ide berhenti dinilai sampai lonjakan harga ditinjau');
select is((select status || '/' || void_reason from private.post_ideas where post_id = :'late'), 'void/target_at_entry',
  'Target yang sudah terlewati pada harga acuan tidak dinilai');
select is((select status || '/' || void_reason from private.post_ideas where post_id = :'susp'), 'void/suspended',
  'Saham disuspensi pada hari acuan tidak dinilai');
select is((select status || '/' || void_reason from private.post_ideas where post_id = :'nodata'), 'void/no_data',
  'Saham tanpa data harga tidak dinilai');

select is((select payload ->> 'title' from public.notifications where user_id = :'budi' and type = 'idea'),
  'Ide $BBCA dari @ie_ani tercapai', 'Pengikut ide mendapat kabar saat target tercapai');
select is((select count(*)::int from public.notifications where user_id = :'ani' and type = 'idea'), 1,
  'Notifikasi ide penulis digabung per hari');
select ok((select event_count from public.notifications where user_id = :'ani' and type = 'idea') >= 6,
  'Jumlah ide yang selesai tercatat di notifikasi gabungan');
select is((select count(*)::int from private.idea_followers where post_id = :'up'), 0,
  'Mengikuti ide berhenti otomatis saat ide selesai');

select tests.authenticate_as(:'ani');
select is((select (f).idea ->> 'status' from public.get_feed('user', p_author_id => :'ani') f where (f).id = :'up'),
  'target_hit', 'Status ide tampil di feed');
select is((select (f).idea ->> 'change_pct' from public.get_feed('user', p_author_id => :'ani') f where (f).id = :'up'),
  '5.00', 'Perubahan harga tampil di feed');
select throws_ok(format('select public.close_post_idea(%L)', :'up'), 'PT409', 'idea_finished', 'Ide selesai tidak bisa ditutup lagi');
reset role;

select tests.authenticate_agent(:'rina');
select throws_ok($$select cs_api.ideas_overview()$$, 'PT403', null, 'Agen tanpa izin moderasi tidak bisa membuka jejak ide');
reset role;

select tests.authenticate_agent(:'maya');
select cs_api.ideas_overview() as overview \gset
select is(:'overview'::jsonb -> 'data' ->> 'latest_day', '2026-11-09', 'Hub melihat hari bursa terakhir');
select is(jsonb_array_length(:'overview'::jsonb -> 'gaps'), 1, 'Hub melihat lonjakan harga yang perlu ditinjau');
select is(:'overview'::jsonb ->> 'can_configure', 'false', 'Moderator tidak bisa mengubah pengaturan');
select is(jsonb_array_length(cs_api.ideas_list('void') -> 'items'), 4, 'Daftar ide bisa disaring per status');
select is(cs_api.ideas_list('all', null, null, 3) -> 'items' -> 0 ->> 'author_username', 'ie_ani', 'Daftar memuat penulis');
select isnt(cs_api.ideas_list('all', null, null, 3) ->> 'next_cursor', null, 'Daftar punya halaman berikutnya');
select throws_ok($$select cs_api.admin_save_ideas_config('{"enabled": false}')$$, 'PT403', null,
  'Hanya Super Admin yang mengubah pengaturan');
select lives_ok(format($$select cs_api.ideas_review_gap('GOTO', '2026-11-03', 'confirmed')$$), 'Moderator meninjau lonjakan harga');
reset role;

select private.evaluate_ideas() as n \gset
select is((select status || '/' || void_reason from private.post_ideas where post_id = :'gap'), 'void/price_gap',
  'Lonjakan yang dikonfirmasi sebagai aksi korporasi membatalkan ide');

select tests.authenticate_agent(:'sinta');
select throws_ok($$select cs_api.admin_save_ideas_config('{"horizons": [7]}')$$, 'PT400', 'invalid_ideas_config',
  'Jangka di luar pilihan ditolak');
select is(cs_api.admin_save_ideas_config('{"enabled": true, "excluded": ["goto", "GOTO"]}') -> 'config' -> 'excluded',
  '["GOTO"]'::jsonb, 'Daftar saham dikecualikan dinormalisasi');
reset role;

select * from finish();
rollback;
