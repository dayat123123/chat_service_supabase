begin;
select plan(24);

update private.rate_limits set max_count = 1000 where action in ('post', 'post_idea');
update private.settings set value = '0' where key = 'safety.new_account_days';
delete from private.market_daily_prices;
delete from private.market_trading_days;

select tests.create_user('pi_ani') as ani \gset
select tests.create_user('pi_budi') as budi \gset
select tests.create_user('pi_cici') as cici \gset

select tests.authenticate_as(:'ani');
select throws_ok($$select * from public.create_post('$BBCA naik', p_idea => '{"stock_code": "BBCA", "direction": "bullish", "horizon_days": 5}')$$,
  'PT403', 'ideas_disabled', 'Ide ditolak saat fitur belum aktif');
select is(public.idea_config() ->> 'enabled', 'false', 'Jejak ide mati secara bawaan');
reset role;

update cs.cs_settings set value = '{"enabled": true}' where key = 'ideas.config';

select tests.authenticate_as(:'ani');
select is(public.idea_config() -> 'horizons', '[5, 20, 60]'::jsonb, 'Aplikasi membaca pilihan jangka ide');
select throws_ok($$select * from public.create_post('$IHSG', p_idea => '{"stock_code": "COMPOSITE", "direction": "bullish", "horizon_days": 5}')$$,
  'PT400', 'idea_index_not_allowed', 'Indeks tidak bisa dijadikan ide');
select throws_ok($$select * from public.create_post('$BBCA', p_idea => '{"stock_code": "BB CA", "direction": "bullish", "horizon_days": 5}')$$,
  'PT400', 'invalid_idea_stock', 'Kode saham tidak valid ditolak');
select throws_ok($$select * from public.create_post('$BBCA', p_idea => '{"stock_code": "BBCA", "direction": "naik", "horizon_days": 5}')$$,
  'PT400', 'invalid_idea_direction', 'Arah selain bullish/bearish ditolak');
select throws_ok($$select * from public.create_post('$BBCA', p_idea => '{"stock_code": "BBCA", "direction": "bullish", "horizon_days": 7}')$$,
  'PT400', 'invalid_idea_horizon', 'Jangka di luar pilihan ditolak');
select throws_ok($$select * from public.create_post('$BBCA', p_idea => '{"stock_code": "BBCA", "direction": "bullish", "horizon_days": 5, "target_price": 10010}')$$,
  'PT400', 'invalid_idea_price', 'Target yang tidak sesuai fraksi harga BEI ditolak');
select throws_ok($$select * from public.create_post('$BBCA', p_idea => '{"stock_code": "BBCA", "direction": "bullish", "horizon_days": 5, "target_price": 9000, "stop_price": 9500}')$$,
  'PT400', 'invalid_idea_levels', 'Harga batas di atas target untuk ide bullish ditolak');
select throws_ok($$select * from public.create_post('Bank besar naik', p_idea => '{"stock_code": "BBCA", "direction": "bullish", "horizon_days": 5}')$$,
  'PT400', 'idea_stock_not_mentioned', 'Saham ide harus disebut di isi postingan');
select throws_ok($$select * from public.create_post('$BBCA', p_poll => '{"options": ["a", "b"]}', p_idea => '{"stock_code": "BBCA", "direction": "bullish", "horizon_days": 5}')$$,
  'PT400', 'invalid_idea', 'Ide tidak bisa disertai polling');

select (p).id as post, (p).idea as idea, (p).sentiment as sentiment from (
  select p from public.create_post('Akumulasi $bbca jelang laporan', p_client_id => '7f1f3b5e-1c6c-4f5c-9a62-34d0a0e2c001',
    p_idea => '{"stock_code": "bbca", "direction": "bullish", "horizon_days": 20, "target_price": 10500, "stop_price": 9000}') p) x \gset
select is(:'idea'::jsonb ->> 'status', 'pending', 'Ide baru menunggu harga acuan');
select is(:'idea'::jsonb ->> 'stock_code', 'BBCA', 'Kode saham dinormalisasi huruf besar');
select is(:'idea'::jsonb ->> 'can_close', 'true', 'Penulis bisa menutup idenya');
select is(:'sentiment'::text, 'bullish', 'Sentimen postingan mengikuti arah ide');
select is((select count(*)::int from public.create_post('Akumulasi $bbca jelang laporan', p_client_id => '7f1f3b5e-1c6c-4f5c-9a62-34d0a0e2c001',
    p_idea => '{"stock_code": "BBCA", "direction": "bullish", "horizon_days": 20}')), 1, 'Kirim ulang dengan client_id yang sama tidak membuat ide kedua');
update public.posts set sentiment = 'bearish' where id = :'post';
select is((select sentiment from public.posts where id = :'post'), 'bullish', 'Sentimen postingan ber-ide tidak bisa diubah');
reset role;

select is((select count(*)::int from private.post_ideas where author_id = :'ani'), 1, 'Hanya satu ide tersimpan');

select tests.authenticate_as(:'budi');
select is(public.follow_post_idea(:'post') ->> 'is_following', 'true', 'Pengguna lain bisa mengikuti ide');
select is((select (f).idea ->> 'follower_count' from public.get_feed('user', p_author_id => :'ani') f limit 1), null,
  'Jumlah pengikut tidak ditampilkan ke selain penulis');
reset role;

insert into public.blocks (blocker_id, blocked_id) values (:'cici', :'ani');
select tests.authenticate_as(:'cici');
select throws_ok(format('select public.follow_post_idea(%L)', :'post'), 'PT404', 'idea_not_found',
  'Ide dari akun yang diblokir tidak bisa diikuti');
reset role;

select tests.authenticate_as(:'ani');
select is((select (f).idea ->> 'follower_count' from public.get_feed('user', p_author_id => :'ani') f limit 1), '1',
  'Penulis melihat jumlah pengikut idenya');
reset role;

update cs.cs_settings set value = '{"enabled": true, "max_open": 1}' where key = 'ideas.config';
select tests.authenticate_as(:'ani');
select throws_ok($$select * from public.create_post('$TLKM', p_idea => '{"stock_code": "TLKM", "direction": "bearish", "horizon_days": 5}')$$,
  'PT429', 'idea_limit', 'Batas ide aktif per orang berlaku');
reset role;

update private.settings set value = '30' where key = 'safety.new_account_days';
update public.profiles set trust_level = 0, created_at = now() where id = :'budi';
select tests.authenticate_as(:'budi');
select throws_ok($$select * from public.create_post('$TLKM', p_idea => '{"stock_code": "TLKM", "direction": "bearish", "horizon_days": 5}')$$,
  'PT403', 'idea_new_account', 'Akun baru belum bisa membuat ide');
reset role;

select * from finish();
rollback;
