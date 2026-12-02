begin;
select plan(15);

update private.rate_limits set max_count = 1000 where action in ('post', 'post_idea', 'price_alert');
update private.settings set value = '0' where key = 'safety.new_account_days';
update cs.cs_settings set value = '{"enabled": true}' where key = 'ideas.config';
update cs.cs_settings set value = '{"enabled": true}' where key = 'price_alerts.config';
delete from private.market_quotes;
delete from private.market_daily_prices;
delete from private.price_alerts;

insert into private.market_daily_prices (code, trade_date, open, high, low, close, volume) values
  ('BBCA', current_date - 1, 10000, 10050, 9900, 10000, 1000);

create function pg_temp.error_detail(p_sql text)
returns text
language plpgsql
as $$
declare
  v_detail text;
begin
  execute p_sql;
  return null;
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return v_detail;
end;
$$;

select tests.create_agent('Sinta', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_user('lm_ani') as ani \gset
select tests.create_user('lm_budi') as budi \gset
insert into private.push_devices (user_id, token, platform, locale) values
  (:'ani', 'token-lm-ani-0123456789abcdef', 'android', 'id'),
  (:'budi', 'token-lm-budi-0123456789abcdef', 'ios', 'en');

select tests.authenticate_agent(:'sinta');
select cs_api.integration_key_create('Harga OLT', '{market_data}', null, '{}', 600) ->> 'id' as market_key \gset
reset role;

select tests.authenticate_as(:'ani');
select is(pg_temp.error_detail($$select public.create_price_alert('{"stock_code": "BBCA", "kind": "price_below", "target_price": 10000}')$$)::jsonb,
  '{"stock_code": "BBCA", "price": 10000}'::jsonb, 'Alert yang sudah terpenuhi mengirim kode saham dan harga mentah');
reset role;

select tests.authenticate_service();
select public.integration_market_quotes(:'market_key', jsonb_build_object('as_of', now(), 'quotes', '[
  {"code": "BBCA", "last": 10325, "high": 10350, "low": 10000, "prev_close": 10000}]'::jsonb)) is not null as ok \gset
reset role;

select tests.authenticate_as(:'ani');
select is(pg_temp.error_detail($$select public.create_price_alert('{"stock_code": "BBCA", "kind": "day_change", "percent": 2, "direction": "up"}')$$)::jsonb,
  '{"stock_code": "BBCA", "change_pct": 3.25}'::jsonb, 'Perubahan harian yang sudah terpenuhi mengirim persentase mentah');
select ok(pg_temp.error_detail($$select public.create_price_alert('{"stock_code": "BBCA", "kind": "price_above", "target_price": 10300}')$$)::jsonb
  @> '{"price": 10325}', 'Harga dari kiriman intraday dipakai di detail error');
select (p).id as post from public.create_post('$BBCA tembus',
  p_idea => '{"stock_code": "BBCA", "direction": "bullish", "horizon_days": 5, "target_price": 10500, "stop_price": 9000}') p \gset
reset role;

select tests.authenticate_as(:'budi');
select public.follow_post_idea(:'post') is not null as ok \gset
reset role;

update private.post_ideas
   set status = 'open', entry_date = '2026-11-02', entry_price = 10000, days_used = 3, last_evaluated = '2026-11-05'
 where post_id = :'post';
select private.idea_finish(:'post', 'target_hit', null, '2026-11-05', 10500);

select is((select payload - 'post_id' - 'author_id' - 'title' - 'body' from public.notifications
            where user_id = :'budi' and type = 'idea'),
  '{"stock_code": "BBCA", "direction": "bullish", "status": "target_hit", "void_reason": null, "change_pct": 5.00,
    "target_price": 10500, "stop_price": 9000, "resolved_date": "2026-11-05", "days_used": 3, "entry_price": 10000,
    "result_price": 10500}'::jsonb,
  'Notifikasi ide membawa nilai mentah untuk diterjemahkan aplikasi');
select is((select payload ->> 'title' from public.notifications where user_id = :'budi' and type = 'idea'),
  'Ide $BBCA dari @lm_ani tercapai', 'Judul lama tetap ada untuk aplikasi versi lama');
select is((select title || ' | ' || body from private.push_queue where user_id = :'budi' and kind = 'idea'),
  '@lm_ani''s $BBCA idea hit its target | Target 10,500 reached on Nov 5, +5.0% from the reference price.',
  'Push ide ke perangkat berbahasa Inggris memakai teks Inggris');
select is((select title || ' | ' || body from private.push_queue where user_id = :'ani' and kind = 'idea'),
  'Ide $BBCA Anda tercapai | Target 10.500 tercapai pada 5 Nov, +5,0% dari harga acuan.',
  'Push ide ke perangkat berbahasa Indonesia tetap seperti sebelumnya');

update private.post_ideas set status = 'open', resolved_at = null where post_id = :'post';
delete from public.notifications where type = 'idea';
delete from private.push_queue where kind = 'idea';
insert into private.idea_followers (post_id, user_id) values (:'post', :'budi');
select private.idea_finish(:'post', 'void', 'target_at_entry');
select is((select body from private.push_queue where user_id = :'budi' and kind = 'idea'),
  'The target was already passed at the reference price.', 'Alasan ide tidak dinilai diterjemahkan di push');

select private.notify(:'budi', null, 'appeal', jsonb_build_object(
  'appeal_id', gen_random_uuid(), 'status', 'accepted', 'target_type', 'sanction',
  'title', 'Banding Anda diterima', 'body', 'Sanksi Anda telah dicabut.')) is not null as ok \gset
select is((select title || ' | ' || body from private.push_queue where user_id = :'budi' and kind = 'appeal'),
  'Your appeal was accepted | Your sanction has been lifted.', 'Push banding diterjemahkan dari status dan jenis target');
select private.notify(:'ani', null, 'appeal', jsonb_build_object(
  'appeal_id', gen_random_uuid(), 'status', 'rejected', 'target_type', 'post',
  'title', 'Banding Anda ditolak', 'body', 'Keputusan moderasi tetap berlaku.')) is not null as ok \gset
select is((select title || ' | ' || body from private.push_queue where user_id = :'ani' and kind = 'appeal'),
  'Banding Anda ditolak | Keputusan moderasi tetap berlaku.', 'Push banding berbahasa Indonesia tidak berubah');

select private.notify(:'budi', :'ani', 'quote', jsonb_build_object(
  'post_id', gen_random_uuid(), 'quote_post_id', gen_random_uuid(), 'snippet', 'Setuju')) is not null as ok \gset
select ok((select title from private.push_queue where user_id = :'budi' and kind = 'quote') like '% quoted your post',
  'Push kutipan punya judul sendiri, bukan "New notification"');
select is((select body from private.push_queue where user_id = :'budi' and kind = 'quote'), 'Setuju',
  'Push kutipan memuat cuplikan postingan');

insert into private.trade_subscriptions (subscriber_id, trader_id, status, expires_at)
values (:'budi', :'ani', 'pending', now() + interval '7 days');
select is((select payload -> 'title' ->> 'en' from public.notifications
            where user_id = :'ani' and type = 'trade_share' and payload ->> 'action' = 'subscription_request'),
  (select coalesce(nullif(btrim(display_name), ''), username::text) from public.profiles where id = :'budi')
    || ' wants to subscribe to your trades',
  'Notifikasi permintaan langganan menyimpan judul dua bahasa');
update private.trade_subscriptions set status = 'active', decided_at = now(), expires_at = null where subscriber_id = :'budi' and trader_id = :'ani';
select is((select jsonb_typeof(payload -> 'title') from public.notifications
            where user_id = :'budi' and type = 'trade_share' and payload ->> 'action' = 'subscription_approved'),
  'object', 'Notifikasi langganan disetujui menyimpan judul dua bahasa');
select is((select private.trade_share_event_message('approved', null) -> 'title' ->> 'en'), 'Trade sharing approved',
  'Pesan kejadian berbagi trade punya teks Inggris untuk disimpan di kotak masuk');

select * from finish();
rollback;
