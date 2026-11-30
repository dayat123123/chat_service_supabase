begin;
select plan(23);

update cs.cs_settings set value = 'true' where key = 'trade_share.enabled';
update cs.cs_settings set value = '["RG"]' where key = 'trade_share.boards';
delete from private.trade_sharers;

select tests.create_user('tea_budi') as budi \gset
select tests.create_user('tea_sari') as sari \gset
select tests.create_user('tea_dodi') as dodi \gset
insert into private.trade_sharers (profile_id, status, delay_minutes) values
  (:'budi', 'active', 15), (:'sari', 'active', 15), (:'dodi', 'suspended', 15);
insert into private.trade_sharer_accounts (profile_id, cust_id) values
  (:'budi', 'AB1'), (:'budi', 'AB2'), (:'sari', 'AS1'), (:'dodi', 'AD1');

select tests.create_agent('Super Trade', '{cs_super_admin}', '{}') as superadmin \gset
select tests.create_agent('Rina', '{cs_agent}', '{"general": 1}') as rina \gset
select tests.authenticate_agent(:'superadmin');
select cs_api.integration_key_create('Order OLT', '{order_events}', null, '{}', 600) ->> 'id' as trade_key \gset
select cs_api.integration_key_create('Notif OLT', '{notify}', null, '{}', 600) ->> 'id' as notify_key \gset
select throws_ok($$select cs_api.integration_key_create('Salah', '{trade_feed}', null, '{}', 600)$$, 'PT400', 'invalid_scopes',
  'Izin yang tidak dikenal ditolak');
reset role;

select tests.authenticate_as(:'budi');
select throws_ok(format($$select public.integration_order_accounts(%L)$$, :'trade_key'), '42501', null,
  'Nasabah tidak bisa memanggil API trade');
reset role;

select tests.authenticate_service();
select throws_ok(format($$select public.integration_order_accounts(%L)$$, :'notify_key'), 'PT403', 'scope_forbidden',
  'Key tanpa izin order_events tidak bisa mengambil daftar trader');
select throws_ok(format($$select public.integration_order_events(%L, '[{"type": "order"}]')$$, :'notify_key'),
  'PT403', 'scope_forbidden', 'Key tanpa izin order_events tidak bisa mengirim event');
select throws_ok(format($$select public.integration_order_events(%L, '[]')$$, :'trade_key'), 'PT400', 'invalid_events',
  'Batch kosong ditolak');
select throws_ok(format($$select public.integration_order_events(%L, %L)$$, :'trade_key',
                        (select jsonb_agg('{}'::jsonb) from generate_series(1, 501))),
  'PT400', 'invalid_events', 'Batch lebih dari 500 event ditolak');

select public.integration_order_accounts(:'trade_key') as acc \gset
select is(:'acc'::jsonb -> 'accounts', '["AB1", "AB2", "AS1"]'::jsonb, 'Daftar berisi rekening trader aktif saja');
select is(:'acc'::jsonb -> 'boards', '["RG"]'::jsonb, 'Daftar memuat board yang dibagikan');
select is(:'acc'::jsonb ->> 'changed', 'true', 'Permintaan pertama menerima daftar lengkap');
select :'acc'::jsonb ->> 'version' as v1 \gset
select is(public.integration_order_accounts(:'trade_key', :'v1'::bigint), jsonb_build_object('version', :'v1'::bigint, 'changed', false),
  'Versi yang sama dijawab tanpa isi daftar');
reset role;
select ok((select last_sync_at from private.trade_ingest_state) > now() - interval '1 minute',
  'Setiap sinkron dicatat sebagai tanda OLT masih aktif');
select is((select last_sync_key from private.trade_ingest_state), :'trade_key'::uuid, 'Key yang sinkron dicatat');

update private.trade_sharers set status = 'active' where profile_id = :'dodi';
select ok((select accounts_version from private.trade_ingest_state) > :'v1'::bigint,
  'Trader yang aktif lagi menaikkan versi daftar');
select (select accounts_version from private.trade_ingest_state) as v2 \gset
update private.trade_sharers set show_price = false where profile_id = :'budi';
select is((select accounts_version from private.trade_ingest_state), :'v2'::bigint,
  'Mengubah tampilan harga tidak menaikkan versi daftar');
update cs.cs_settings set value = 'false' where key = 'trade_share.enabled';
select tests.authenticate_service();
select is(public.integration_order_accounts(:'trade_key', :'v2'::bigint) -> 'accounts', '[]'::jsonb,
  'Saat fitur dimatikan daftar trader kosong dan versinya naik');
reset role;
update cs.cs_settings set value = 'true' where key = 'trade_share.enabled';

select tests.authenticate_agent(:'superadmin');
select is(cs_api.trade_share_dashboard() #>> '{ingest,accounts}', '4', 'Dasbor menampilkan jumlah rekening yang disinkronkan');
select ok(cs_api.trade_share_dashboard() -> 'ingest' ? 'last_sync_at', 'Dasbor menampilkan waktu sinkron terakhir');
select ok(not cs_api.trade_share_dashboard() ? 'relay_today', 'Dasbor tidak lagi memuat data relay');
reset role;

select throws_ok(format($$update cs.agents set trade_permissions = '{trade_relay.operate}' where user_id = %L$$, :'rina'),
  '23514', null, 'Izin operasi relay sudah tidak ada');
select is(cs.trade_permission_codes(), array['trade_share.manage', 'trade_share.review'], 'Izin Berbagi Trade tinggal dua');
select ok(to_regprocedure('public.trade_relay_events(text, jsonb)') is null, 'RPC relay lama sudah dihapus');
select ok(to_regclass('private.trade_relay_config') is null and to_regclass('private.trade_notify_receipts') is null,
  'Tabel konfigurasi relay dan tanda terima push pemilik sudah dihapus');
select ok(not exists (select 1 from cs.cs_settings where key in ('trade_notify.enabled', 'health.trade_relay_stale_seconds')),
  'Pengaturan relay dan push pemilik sudah dihapus');

select * from finish();
rollback;
