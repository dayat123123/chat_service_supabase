begin;
select plan(48);

update private.rate_limits set max_count = 1000 where action in ('price_alert', 'data_export');
update cs.cs_settings set value = '{}' where key = 'ideas.config';
delete from private.market_quotes;
delete from private.market_daily_prices;
delete from private.price_alerts;
update private.market_quote_state set last_batch_at = null, last_batch_key = null, last_as_of = null;

insert into private.market_daily_prices (code, trade_date, open, high, low, close, volume) values
  ('BBCA', current_date - 1, 10000, 10050, 9900, 10000, 1000),
  ('BBRI', current_date - 1, 5000, 5050, 4950, 5000, 1000),
  ('GOTO', current_date - 1, 100, 101, 99, 100, 1000);

select tests.create_agent('Sinta', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_agent('Maya', '{community}', '{}') as maya \gset
select tests.create_user('pa_ani') as ani \gset
select tests.create_user('pa_budi') as budi \gset

select tests.authenticate_agent(:'sinta');
select cs_api.admin_set_community_permissions(:'maya', '{community.moderate}') is not null as ok \gset
select cs_api.integration_key_create('Harga OLT', '{market_data}', null, '{}', 600) ->> 'id' as market_key \gset
select cs_api.integration_key_create('Notif OLT', '{notify}', null, '{}', 600) ->> 'id' as notify_key \gset
reset role;

select tests.authenticate_as(:'ani');
select is(public.price_alert_config() ->> 'enabled', 'false', 'Alert harga mati secara bawaan');
select throws_ok($$select public.create_price_alert('{"stock_code": "BBCA", "kind": "price_above", "target_price": 10500}')$$,
  'PT403', 'price_alerts_disabled', 'Alert ditolak saat fitur belum aktif');
reset role;

update cs.cs_settings set value = '{"enabled": true, "max_active": 4, "max_per_stock": 2, "max_stocks": 2}'
 where key = 'price_alerts.config';

select tests.authenticate_as(:'ani');
select is(public.price_alert_config() ->> 'default_expiry', '30', 'Masa berlaku bawaan 30 hari');
select is(public.price_alert_quote('bbca') ->> 'last', '10000.00', 'Harga terakhir diambil dari penutupan harian');
select throws_ok($$select public.create_price_alert('{"stock_code": "BBCA", "kind": "price_above", "target_price": 10510}')$$,
  'PT400', 'invalid_alert_price', 'Target di luar fraksi harga BEI ditolak');
select throws_ok($$select public.create_price_alert('{"stock_code": "BBCA", "kind": "price_below", "target_price": 10000}')$$,
  'PT409', 'alert_already_met', 'Alert yang kondisinya sudah terpenuhi ditolak');
select throws_ok($$select public.create_price_alert('{"stock_code": "COMPOSITE", "kind": "price_above", "target_price": 8000}')$$,
  'PT400', 'alert_index_not_allowed', 'Indeks tidak bisa dipasangi alert');
select throws_ok($$select public.create_price_alert('{"stock_code": "BBCA", "kind": "price_above", "target_price": 10500, "expiry_days": 14}')$$,
  'PT400', 'invalid_alert_expiry', 'Masa berlaku di luar pilihan ditolak');
select throws_ok($$select public.create_price_alert('{"stock_code": "BBCA", "kind": "day_change", "percent": 0.25}')$$,
  'PT400', 'invalid_alert_percent', 'Persentase di bawah 0,5 ditolak');

select public.create_price_alert('{"stock_code": "bbca", "kind": "price_above", "target_price": 10500, "note": "ambil untung"}') ->> 'id' as above \gset
select public.create_price_alert('{"stock_code": "BBCA", "kind": "price_below", "target_price": 9500, "expiry_days": 7}') ->> 'id' as below \gset
select throws_ok($$select public.create_price_alert('{"stock_code": "BBCA", "kind": "price_above", "target_price": 11000}')$$,
  'PT429', 'price_alert_stock_limit', 'Batas alert per saham berlaku');
select public.create_price_alert('{"stock_code": "BBRI", "kind": "ref_change", "percent": 5}') as ref_view \gset
select is(:'ref_view'::jsonb ->> 'ref_price', '5000.00', 'Harga acuan bawaan memakai harga terakhir');
select is(:'ref_view'::jsonb ->> 'direction', 'both', 'Arah bawaan naik atau turun');
select throws_ok($$select public.create_price_alert('{"stock_code": "GOTO", "kind": "price_above", "target_price": 120}')$$,
  'PT429', 'price_alert_stocks_limit', 'Batas jumlah saham berbeda berlaku');
select is((public.price_alert_config() ->> 'active_count')::int, 3, 'Aplikasi membaca jumlah alert aktif');
select is(jsonb_array_length(public.my_price_alerts() -> 'items'), 3, 'Daftar alert aktif berisi tiga alert');
select is(jsonb_array_length(public.my_price_alerts('active', 'BBCA') -> 'items'), 2, 'Daftar bisa disaring per saham');
reset role;

select tests.authenticate_as(:'budi');
select public.create_price_alert('{"stock_code": "BBCA", "kind": "day_change", "percent": 3, "direction": "up"}') ->> 'id' as daily \gset
select throws_ok(format($$select public.delete_price_alert(%L)$$, :'above'),
  'PT404', 'price_alert_not_found', 'Alert orang lain tidak bisa dihapus');
reset role;

select tests.authenticate_service();
select throws_ok(format($$select public.integration_market_quotes(%L, '{"as_of": "2026-12-01T09:00:00+07:00", "quotes": []}')$$,
  :'notify_key'), 'PT403', 'scope_forbidden', 'Key tanpa izin harga harian ditolak');
select throws_ok(format($$select public.integration_market_quotes(%L, '{"quotes": []}')$$, :'market_key'),
  'PT400', 'invalid_as_of', 'Batch tanpa as_of ditolak');
select is(public.integration_market_quotes(:'market_key',
  jsonb_build_object('as_of', now(), 'quotes', '[]'::jsonb)) ->> 'received', '0', 'Batch kosong diterima sebagai tanda pengirim hidup');
select public.integration_market_quotes(:'market_key', jsonb_build_object('as_of', now(), 'quotes', '[
  {"code": "BBCA", "last": 10300, "high": 10550, "low": 9950, "prev_close": 10000, "volume": 5000},
  {"code": "BBRI", "last": 5100, "high": 5200, "low": 5000},
  {"code": "GOTO", "suspended": true},
  {"code": "ASII", "last": 6000, "high": 5900, "low": 5800},
  {"code": "UNVR", "last": 2000},
  {"code": "BB CA", "last": 1, "high": 1, "low": 1}]'::jsonb)) as first \gset
select public.integration_market_quotes(:'market_key', jsonb_build_object('as_of', now(), 'quotes', '[
  {"code": "BBCA", "last": 10300, "high": 10550, "low": 9950}]'::jsonb)) as resend \gset
reset role;

select is(:'first'::jsonb ->> 'accepted', '3', 'Baris valid termasuk saham suspensi disimpan');
select is(:'first'::jsonb -> 'errors', '[{"code": "ASII", "error": "invalid_price", "index": 3},
  {"code": "UNVR", "error": "missing_price", "index": 4}, {"code": "BB CA", "error": "invalid_code", "index": 5}]'::jsonb,
  'Baris tidak valid dilaporkan per indeks');
select is(:'first'::jsonb ->> 'triggered', '2', 'Dua alert terpicu oleh batch pertama');
select is(:'resend'::jsonb ->> 'ignored', '1', 'Kiriman ulang dengan as_of yang sama diabaikan');
select is((select status || '/' || triggered_price from private.price_alerts where id = :'above'), 'triggered/10550.00',
  'Alert harga naik terpicu oleh harga tertinggi hari ini');
select is((select status || '/' || triggered_change from private.price_alerts where id = :'daily'), 'triggered/5.50',
  'Alert perubahan harian memakai penutupan sebelumnya');
select is((select status from private.price_alerts where id = :'below'), 'active', 'Alert harga turun belum tersentuh');
select is((select payload -> 'title' ->> 'id' from public.notifications where user_id = :'ani' and type = 'price_alert'),
  '$BBCA menyentuh 10.500', 'Judul notifikasi berbahasa Indonesia');
select is((select payload -> 'body' ->> 'en' from public.notifications where user_id = :'ani' and type = 'price_alert'),
  format('Price hit 10,550 at %s WIB (target ≥ 10,500). Note: ambil untung', to_char(now() at time zone 'Asia/Jakarta', 'HH24:MI')),
  'Isi notifikasi bahasa Inggris memuat harga, jam, dan catatan');

select tests.authenticate_as(:'ani');
select public.update_price_alert(:'above', '{"stock_code": "BBCA", "kind": "price_above", "target_price": 10525}') is not null as ok \gset
reset role;
select is((select armed_date = (now() at time zone 'Asia/Jakarta')::date and base_high = 10550
             from private.price_alerts where id = :'above'), true,
  'Alert yang diaktifkan lagi mencatat harga tertinggi hari ini sebagai batas awal');

select tests.authenticate_service();
select public.integration_market_quotes(:'market_key', jsonb_build_object('as_of', now() + interval '1 minute', 'quotes', '[
  {"code": "BBCA", "last": 10400, "high": 10550, "low": 9950}]'::jsonb)) as second \gset
select public.integration_market_quotes(:'market_key', jsonb_build_object('as_of', now() + interval '2 minutes', 'quotes', '[
  {"code": "BBCA", "last": 10525, "high": 10575, "low": 9950},
  {"code": "BBRI", "last": 4800, "high": 5200, "low": 4700}]'::jsonb)) as third \gset
reset role;
select is(:'second'::jsonb ->> 'triggered', '0', 'Harga tertinggi sebelum alert dipasang tidak memicu alert');
select is(:'third'::jsonb ->> 'triggered', '2', 'Harga baru setelah alert dipasang memicu alert, termasuk alert harga acuan');
select is((select triggered_direction || '/' || triggered_change from private.price_alerts
            where user_id = :'ani' and kind = 'ref_change'), 'down/-6.00', 'Alert harga acuan mencatat arah dan perubahan');
select is((select payload -> 'title' ->> 'id' from public.notifications
            where user_id = :'ani' and type = 'price_alert' and payload ->> 'kind' = 'ref_change'),
  '$BBRI turun 6,0% dari harga acuan Anda', 'Judul notifikasi alert harga acuan');

update private.price_alerts set armed_at = now() - interval '2 days' where id = :'below';
select tests.authenticate_service();
select public.integration_market_quotes(:'market_key', jsonb_build_object('as_of', now() + interval '3 minutes', 'quotes', '[
  {"code": "BBCA", "last": 2100, "high": 2150, "low": 2050, "prev_close": 2000}]'::jsonb)) is not null as ok \gset
reset role;
select is((select status || '/' || void_reason from private.price_alerts where id = :'below'), 'void/corporate_action',
  'Alert dibatalkan saat harga acuan bursa berubah karena aksi korporasi');
select is((select payload ->> 'event' from public.notifications
            where user_id = :'ani' and type = 'price_alert' and payload ->> 'alert_id' = :'below'), 'void',
  'Nasabah diberi tahu alertnya dibatalkan');

insert into private.notification_prefs (user_id, type, in_app, push) values (:'ani', 'olt.market', false, false);
select tests.authenticate_as(:'ani');
select public.create_price_alert('{"stock_code": "BBRI", "kind": "price_above", "target_price": 5000}') ->> 'id' as quiet \gset
reset role;
select tests.authenticate_service();
select public.integration_market_quotes(:'market_key', jsonb_build_object('as_of', now() + interval '4 minutes', 'quotes', '[
  {"code": "BBRI", "last": 5000, "high": 5200, "low": 4700}]'::jsonb)) as fourth \gset
reset role;
select is(:'fourth'::jsonb ->> 'triggered', '1', 'Alert tetap terpicu');
select is((select count(*)::int from public.notifications where payload ->> 'alert_id' = :'quiet'), 0,
  'Notifikasi mengikuti preferensi Pasar nasabah');

update private.price_alerts
   set status = 'active', triggered_at = null, triggered_as_of = null, triggered_direction = null, triggered_price = null,
       triggered_base = null, triggered_change = null, expires_at = now() - interval '1 minute'
 where id = :'quiet';
select is(private.price_alerts_maintenance() ->> 'expired', '1', 'Alert yang lewat masa berlaku ditandai kedaluwarsa');

select tests.authenticate_as(:'ani');
select is(jsonb_array_length(public.my_price_alerts('history') -> 'items'), 4,
  'Riwayat berisi alert yang terpicu, dibatalkan, dan kedaluwarsa');
select is(jsonb_array_length(public.export_my_data() -> 'price_alerts'), 4, 'Alert ikut diekspor di data pribadi');
reset role;

update private.market_quote_state set last_batch_at = now() - interval '1 hour';
select is((select count(*)::int from private.health_checks_market_quotes()),
  case when cs.market_feed_overdue(now() - interval '1 hour', (private.price_alerts_config() ->> 'stale_minutes')::integer, now())
       then 1 else 0 end, 'Kesehatan sistem memberi tahu data intraday berhenti di sesi perdagangan');

select tests.authenticate_agent(:'maya');
select is((cs_api.price_alerts_overview() -> 'counts' ->> 'triggered_today')::int, 3, 'Moderator melihat alert yang terpicu hari ini');
select throws_ok($$select cs_api.admin_save_price_alerts_config('{"enabled": false}')$$, 'PT403', null,
  'Hanya Super Admin yang bisa mengubah pengaturan');
reset role;

select tests.authenticate_agent(:'sinta');
select throws_ok($$select cs_api.admin_save_price_alerts_config('{"enabled": true, "max_active": 3, "max_per_stock": 5}')$$,
  'PT400', 'invalid_price_alerts_config', 'Batas per saham tidak boleh melebihi batas alert aktif');
select is((cs_api.admin_save_price_alerts_config('{"enabled": true, "max_stocks": 15, "expiry_days": [90, 7]}')
           -> 'config' -> 'expiry_days'), '[7, 90]'::jsonb, 'Super Admin menyimpan pengaturan alert');
reset role;
select is((select count(*)::int from cs.cs_audit_log where action = 'setting.price_alerts'), 1, 'Perubahan pengaturan tercatat');

update public.profiles set deleted_at = now() where id = :'budi';
select is((select count(*)::int from private.price_alerts where user_id = :'budi'), 0, 'Hapus akun ikut menghapus alertnya');

select * from finish();
rollback;
