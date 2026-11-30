begin;
select plan(39);

delete from private.trade_ingest_daily;
update cs.cs_settings set value = 'true' where key = 'trade_share.enabled';
update cs.cs_settings set value = '["RG"]' where key = 'trade_share.boards';
update cs.cs_settings set value = 'false' where key = 'trade_share.force_hide_price';
delete from private.trade_sharers;
delete from private.trade_orders;
delete from private.trade_share_excluded_stocks;

select tests.create_user('trl_budi') as budi \gset
select tests.create_user('trl_sari') as sari \gset
insert into private.account_links (cust_id, profile_id) values ('RB1', :'budi'), ('RS1', :'sari');
insert into private.trade_sharers (profile_id, status, delay_minutes, show_price) values
  (:'budi', 'active', 15, true), (:'sari', 'active', 15, false);
insert into private.trade_sharer_accounts (profile_id, cust_id) values (:'budi', 'RB1'), (:'sari', 'RS1');

select tests.create_agent('Kunci Ingest', '{cs_super_admin}', '{}') as keyadmin \gset
select tests.authenticate_agent(:'keyadmin');
select set_config('tests.trade_key', cs_api.integration_key_create('Order OLT', '{order_events}', null, '{}', 600) ->> 'id',
                  false) as tkey \gset
reset role;

create function pg_temp.ord(p_cust text, p_order text, p_status text, p_price integer, p_shares bigint, p_remain bigint,
                            p_traded bigint, p_board text default 'RG', p_stock text default 'BBCA')
returns jsonb language sql as $$
  select jsonb_build_object('type', 'order', 'cust_id', p_cust, 'order_id', p_order, 'status', p_status,
                            'stock', p_stock, 'side', 'buy', 'board', p_board, 'order_date', '2026-11-16',
                            'order_shares', p_shares, 'remain_shares', p_remain, 'traded_shares', p_traded,
                            'price', p_price)
$$;
create function pg_temp.fill(p_cust text, p_order text, p_trade text, p_price integer, p_shares bigint)
returns jsonb language sql as $$
  select jsonb_build_object('type', 'trade', 'cust_id', p_cust, 'order_id', p_order, 'trade_id', p_trade,
                            'stock', 'BBCA', 'side', 'buy', 'board', 'RG', 'traded_at', '2026-11-16T10:00:00+07:00',
                            'shares', p_shares, 'price', p_price)
$$;
create function pg_temp.send(variadic p_events jsonb[]) returns jsonb language sql as $$
  select public.integration_order_events(current_setting('tests.trade_key')::uuid, to_jsonb(p_events))
$$;
create function pg_temp.o(p_order text, p_cust text) returns private.trade_orders language sql as $$
  select * from private.trade_orders where order_ref = private.trade_hash(array['order', p_order, p_cust])
$$;

select is(pg_temp.send(pg_temp.ord('RB1', 'O1', 'open', 9150, 2500, 2500, 0)) ->> 'accepted', '1',
  'Order baru trader diterima');
select is(pg_temp.send(pg_temp.ord('RB1', 'O1', 'open', 9150, 2500, 2500, 0)) ->> 'duplicate', '1',
  'Update order yang sama persis dianggap duplikat');
select is(pg_temp.send(pg_temp.ord('RB1', 'O1', 'open', 9150, 2500, 1500, 1000)) ->> 'accepted', '1',
  'Match sebagian (status open, traded naik) diterima');
select is((pg_temp.o('O1', 'RB1')).traded_shares, 1000::bigint, 'Volume match tersimpan');
select is(pg_temp.send(pg_temp.ord('RB1', 'O1', 'open', 9150, 2500, 2500, 0)) ->> 'ignored', '1',
  'Event terlambat dengan volume lebih kecil diabaikan');
select is((pg_temp.o('O1', 'RB1')).traded_shares, 1000::bigint, 'Volume match tidak pernah turun');
select is((pg_temp.o('O1', 'RB1')).remain_shares, 1500::bigint, 'Sisa volume mengikuti update dengan match terbesar');
select is(pg_temp.send(pg_temp.ord('RB1', 'O1', 'matched', 9150, 2500, 500, 2000)) ->> 'accepted', '1',
  'Matched dengan sisa (tidak penuh) diterima');
select is(pg_temp.send(pg_temp.ord('RB1', 'O1', 'matched', 9150, 2500, 0, 2500)) ->> 'accepted', '1',
  'Matched berikutnya dengan volume lebih besar diterima');
select is(pg_temp.send(pg_temp.ord('RB1', 'O1', 'open', 9150, 2500, 1500, 1000)) ->> 'ignored', '1',
  'Open yang datang setelah matched diabaikan');
select is((pg_temp.o('O1', 'RB1')).status, 'matched', 'Status tetap matched');
select is((pg_temp.o('O1', 'RB1')).remain_shares, 0::bigint, 'Order penuh tercatat dengan sisa 0');

select is(pg_temp.send(pg_temp.ord('RB1', 'O2', 'open', 1000, 1000, 1000, 0),
                       pg_temp.ord('RB1', 'O2', 'amending', 1000, 1000, 1000, 0),
                       pg_temp.ord('RB1', 'O2', 'open', 1050, 1000, 1000, 0)) ->> 'accepted', '3',
  'Rangkaian amend dalam satu batch diterima');
select is((pg_temp.o('O2', 'RB1')).order_price, 1050, 'Harga order mengikuti amend terakhir');
select is((pg_temp.o('O2', 'RB1')).amend_count, 1, 'Jumlah amend dihitung');
select is(pg_temp.send(pg_temp.ord('RB1', 'O2', 'withdrawn', 1050, 1000, 1000, 0),
                       pg_temp.ord('RB1', 'O2', 'rejected', 1050, 1000, 1000, 0)) ->> 'ignored', '1',
  'Rejected setelah withdrawn diabaikan');

select is(pg_temp.send(pg_temp.fill('RB1', 'O3', 'T1', 500, 300)) ->> 'accepted', '1',
  'Trade yang datang sebelum event order diterima');
select ok((pg_temp.o('O3', 'RB1')).status is null, 'Baris order sementara dibuat dari trade');
select is(pg_temp.send(pg_temp.fill('RB1', 'O3', 'T1', 500, 300)) ->> 'duplicate', '1',
  'Trade yang dikirim ulang tidak dihitung dua kali');
select is(pg_temp.send(pg_temp.fill('RB1', 'O3', 'T2', 510, 200)) ->> 'accepted', '1', 'Trade kedua diterima');
select is(round((pg_temp.o('O3', 'RB1')).fill_value / (pg_temp.o('O3', 'RB1')).fill_priced), 504::numeric,
  'Harga rata-rata tertimbang dari trade');
select is(pg_temp.send(pg_temp.ord('RB1', 'O3', 'open', 500, 1000, 500, 500)) ->> 'accepted', '1',
  'Event order melengkapi baris sementara');
select is((pg_temp.o('O3', 'RB1')).order_shares, 1000::bigint, 'Lot order diambil dari event order');

select is(pg_temp.send(pg_temp.ord('rs1', 'O4', 'open', 7000, 100, 100, 0)) ->> 'accepted', '1',
  'Kode nasabah huruf kecil disamakan dengan daftar trader');
select ok((pg_temp.o('O4', 'RS1')).order_price is null, 'Harga dibuang bila trader menyembunyikan harga');
select is(pg_temp.send(pg_temp.ord('RB1', 'O5', 'open', 100, 100, 100, 0, 'NG')) ->> 'dropped', '1',
  'Board yang tidak dibagikan dibuang');
insert into private.trade_share_excluded_stocks (stock, reason, created_by) values ('GORE', 'Papan pemantauan', :'budi');
select is(pg_temp.send(pg_temp.ord('RB1', 'O6', 'open', 100, 100, 100, 0, 'RG', 'GORE')) ->> 'dropped', '1',
  'Saham dikecualikan dibuang');
select is(pg_temp.send(pg_temp.ord('ZZZ9', 'O7', 'open', 100, 100, 100, 0)) ->> 'dropped', '1',
  'Nasabah yang bukan trader dibuang');
select ok(not exists (select 1 from private.trade_orders where cust_id = 'ZZZ9'),
  'Order nasabah yang bukan trader tidak disimpan');

select pg_temp.send(pg_temp.ord('RB1', 'O8', 'open', 100, 100, 100, 0), '{"type": "order", "cust_id": "RB1"}'::jsonb,
                    '{"type": "trade", "cust_id": "RB1", "order_id": "O8", "trade_id": "T9", "traded_at": "kemarin"}'::jsonb,
                    '{"type": "cancel"}'::jsonb, pg_temp.ord('RB1', 'O9', 'filled', 100, 100, 100, 0)) as mixed \gset
select is(:'mixed'::jsonb ->> 'accepted', '1', 'Event valid di batch campuran tetap diterima');
select is(:'mixed'::jsonb -> 'errors', '[{"index": 1, "error": "invalid_order_id"}, {"index": 2, "error": "invalid_traded_at"},
                                         {"index": 3, "error": "invalid_type"}, {"index": 4, "error": "invalid_status"}]'::jsonb,
  'Event tidak valid dilaporkan per indeks');
select is((select count from private.trade_ingest_daily
            where day = (now() at time zone 'Asia/Jakarta')::date and metric = 'invalid'), 4::bigint,
  'Jumlah event tidak valid dicatat harian');
select ok((select last_batch_at from private.trade_ingest_state) > now() - interval '1 minute',
  'Waktu batch terakhir dicatat');

select is((select string_agg(v.status || ':' || v.result, ',' order by v.id) from private.trade_order_events v
            where v.order_ref = private.trade_hash(array['order', 'O1', 'RB1'])),
  'open:accepted,open:accepted,open:ignored,matched:accepted,matched:accepted,open:ignored',
  'Setiap perubahan order tercatat berurutan di riwayat, kecuali kiriman duplikat');
select ok(not exists (select 1 from private.trade_order_events v
                       where v.order_ref = private.trade_hash(array['order', 'O7', 'ZZZ9'])),
  'Riwayat order nasabah yang bukan trader tidak disimpan');
select is(pg_temp.send(pg_temp.ord('RB1', 'O10', 'open', 900, 100, 100, 0) || '{"event_at": "2026-11-16T09:01:02+07:00"}')
            ->> 'accepted', '1', 'Event order boleh membawa waktu kejadian');
select is((select v.occurred_at from private.trade_order_events v
            where v.order_ref = private.trade_hash(array['order', 'O10', 'RB1'])),
  '2026-11-16 02:01:02+00'::timestamptz, 'Waktu kejadian dari OLT disimpan di riwayat');
select is(pg_temp.send(pg_temp.ord('RB1', 'O11', 'open', 900, 100, 100, 0) || '{"event_at": "kemarin"}')
            #>> '{errors,0,error}', 'invalid_event_at', 'Waktu kejadian yang tidak valid ditolak');

select tests.authenticate_as(:'budi');
select public.export_my_data() #> '{trade_share,orders}' as orders \gset
reset role;
select ok(jsonb_path_exists(:'orders'::jsonb, '$[*] ? (@.events.size() >= 3 && @.status == "matched")'),
  'Ekspor data pribadi memuat order trader beserta riwayatnya');

select * from finish();
rollback;
