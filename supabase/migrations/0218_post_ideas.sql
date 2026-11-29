insert into cs.cs_settings (key, value, description) values
  ('ideas.config', '{}',
   'Jejak ide: aktif, batas ide aktif dan ide yang diikuti, batas waktu harga acuan, pilihan jangka, ambang lonjakan harga, dan saham yang dikecualikan')
on conflict (key) do nothing;

insert into private.rate_limits (action, max_count, window_seconds) values ('post_idea', 10, 86400)
on conflict (action, window_seconds) do nothing;

alter table private.integration_keys drop constraint integration_keys_scopes_check;
alter table private.integration_keys add constraint integration_keys_scopes_check
  check (cardinality(scopes) between 1 and 6
         and scopes <@ array['notify', 'bot_post', 'notify_broadcast', 'health_read', 'research', 'market_data']
         and (not 'notify_broadcast' = any (scopes) or 'notify' = any (scopes)));

create or replace function cs.integration_scopes(p_scopes text[])
returns text[]
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_scopes text[];
begin
  select coalesce(array_agg(distinct btrim(s) order by btrim(s)), '{}') into v_scopes
  from unnest(coalesce(p_scopes, '{}')) s
  where btrim(coalesce(s, '')) <> '';
  if cardinality(v_scopes) = 0
     or not v_scopes <@ array['notify', 'bot_post', 'notify_broadcast', 'health_read', 'research', 'market_data'] then
    perform private.api_error(400, 'invalid_scopes',
      'Pilih izin notify, notify_broadcast, bot_post, health_read, research, market_data, atau gabungannya');
  end if;
  if 'notify_broadcast' = any (v_scopes) and not 'notify' = any (v_scopes) then
    perform private.api_error(400, 'invalid_scopes', 'Izin notify_broadcast harus disertai izin notify');
  end if;
  return v_scopes;
end;
$$;

create table private.market_daily_prices (
  code          text not null check (code ~ '^[A-Z][A-Z0-9]{1,11}$'),
  trade_date    date not null,
  open          numeric(16,2),
  high          numeric(16,2),
  low           numeric(16,2),
  close         numeric(16,2),
  volume        bigint check (volume >= 0),
  suspended     boolean not null default false,
  special_board boolean not null default false,
  received_at   timestamptz not null default now(),
  primary key (code, trade_date),
  constraint market_daily_prices_values check (
    suspended
    or (open > 0 and high > 0 and low > 0 and close > 0
        and high >= low and high >= open and high >= close and low <= open and low <= close))
);
create index market_daily_prices_date_idx on private.market_daily_prices (trade_date);
alter table private.market_daily_prices enable row level security;
revoke all on private.market_daily_prices from public, anon, authenticated;

create table private.market_trading_days (
  trade_date  date primary key,
  stocks      integer not null default 0,
  received_at timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
alter table private.market_trading_days enable row level security;
revoke all on private.market_trading_days from public, anon, authenticated;

create table private.market_price_gaps (
  code        text not null,
  trade_date  date not null,
  prev_close  numeric(16,2) not null,
  close       numeric(16,2) not null,
  change_pct  numeric(8,2) not null,
  status      text not null default 'detected' check (status in ('detected', 'confirmed', 'dismissed')),
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_at  timestamptz not null default now(),
  primary key (code, trade_date)
);
create index market_price_gaps_detected_idx on private.market_price_gaps (created_at) where status = 'detected';
alter table private.market_price_gaps enable row level security;
revoke all on private.market_price_gaps from public, anon, authenticated;

create table private.post_ideas (
  post_id            uuid primary key references public.posts(id) on delete cascade,
  author_id          uuid not null references public.profiles(id) on delete cascade,
  stock_code         text not null check (stock_code ~ '^[A-Z][A-Z0-9]{1,11}$'),
  direction          text not null check (direction in ('bullish', 'bearish')),
  target_price       numeric(16,2) check (target_price > 0),
  stop_price         numeric(16,2) check (stop_price > 0),
  horizon_days       smallint not null check (horizon_days between 1 and 250),
  status             text not null default 'pending'
                     check (status in ('pending', 'open', 'target_hit', 'stop_hit', 'expired', 'closed', 'void')),
  void_reason        text check (void_reason in ('post_removed', 'suspended', 'price_gap', 'no_data', 'target_at_entry',
                                                 'stop_at_entry', 'moderator', 'author_closed')),
  entry_date         date,
  entry_price        numeric(16,2),
  last_close         numeric(16,2),
  last_close_date    date,
  last_evaluated     date,
  days_used          smallint not null default 0,
  price_days         smallint not null default 0,
  close_requested_at timestamptz,
  resolved_date      date,
  result_price       numeric(16,2),
  change_pct         numeric(8,2),
  follower_count     integer not null default 0 check (follower_count >= 0),
  created_at         timestamptz not null default now(),
  resolved_at        timestamptz,
  constraint post_ideas_void_reason check ((status = 'void') = (void_reason is not null))
);
create index post_ideas_active_idx on private.post_ideas (created_at) where status in ('pending', 'open');
create index post_ideas_author_active_idx on private.post_ideas (author_id) where status in ('pending', 'open');
create index post_ideas_stock_active_idx on private.post_ideas (stock_code) where status in ('pending', 'open');
create index post_ideas_resolved_idx on private.post_ideas (resolved_at desc) where resolved_at is not null;
alter table private.post_ideas enable row level security;
revoke all on private.post_ideas from public, anon, authenticated;

create table private.idea_followers (
  post_id    uuid not null references private.post_ideas(post_id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);
create index idea_followers_user_idx on private.idea_followers (user_id);
alter table private.idea_followers enable row level security;
revoke all on private.idea_followers from public, anon, authenticated;

alter type public.feed_post add attribute idea jsonb;

alter table public.notifications drop constraint notifications_type;
alter table public.notifications add constraint notifications_type
  check (type in ('reply', 'mention', 'like', 'follow', 'message', 'announcement', 'appeal',
                  'followed_post', 'watchlist_digest', 'moderation', 'trade_activity', 'trade_share', 'quote', 'idea'));

alter table private.notification_prefs drop constraint notification_prefs_type_check;
alter table private.notification_prefs add constraint notification_prefs_type_check
  check (type in ('reply', 'mention', 'like', 'follow', 'message', 'announcement', 'appeal',
                  'followed_post', 'watchlist_digest', 'moderation', 'trade_activity', 'trade_share', 'quote', 'idea',
                  'olt.trade', 'olt.funds', 'olt.market', 'olt.info', 'olt.promo'));

create or replace function private.notification_pref_types()
returns text[]
language sql
stable
set search_path = ''
as $$
  select array['reply', 'mention', 'like', 'follow', 'message', 'announcement', 'appeal',
               'followed_post', 'watchlist_digest', 'moderation', 'quote', 'idea']
         || case when private.trade_share_enabled() then array['trade_activity', 'trade_share'] else array[]::text[] end
         || array['olt.trade', 'olt.funds', 'olt.market', 'olt.info', 'olt.promo'];
$$;

create or replace function private.notification_pref_type(p_kind text, p_category text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_kind in ('reply', 'mention', 'like', 'follow', 'message', 'announcement', 'appeal',
                    'followed_post', 'watchlist_digest', 'moderation', 'trade_activity', 'trade_share', 'quote', 'idea')
      then p_kind
    when not starts_with(p_kind, 'olt.') then null
    when p_category = 'promo' then 'olt.promo'
    when starts_with(p_kind, 'olt.trade') or starts_with(p_kind, 'olt.order') then 'olt.trade'
    when starts_with(p_kind, 'olt.deposit') or starts_with(p_kind, 'olt.withdrawal') or starts_with(p_kind, 'olt.rdn')
      then 'olt.funds'
    when starts_with(p_kind, 'olt.price_alert') or starts_with(p_kind, 'olt.ipo')
         or starts_with(p_kind, 'olt.corporate_action') then 'olt.market'
    else 'olt.info'
  end;
$$;

create or replace function private.ideas_defaults()
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select '{"enabled": false, "max_open": 20, "max_follows": 100, "entry_cutoff": "15:50", "horizons": [5, 20, 60],
           "gap_threshold": 45, "gap_review_days": 7, "excluded": []}'::jsonb;
$$;

create or replace function private.ideas_config()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select private.ideas_defaults() || coalesce(
    (select s.value from cs.cs_settings s where s.key = 'ideas.config' and jsonb_typeof(s.value) = 'object'), '{}');
$$;

create or replace function private.idx_tick(p_price numeric)
returns numeric
language sql
immutable
set search_path = ''
as $$
  select case when p_price < 200 then 1 when p_price < 500 then 2 when p_price < 2000 then 5
              when p_price < 5000 then 10 else 25 end;
$$;

create or replace function private.idx_price_valid(p_price numeric)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_price is not null and p_price > 0 and p_price = trunc(p_price) and mod(p_price, private.idx_tick(p_price)) = 0;
$$;

create or replace function private.idea_rupiah(p_value numeric)
returns text
language sql
immutable
set search_path = ''
as $$
  select replace(to_char(p_value, 'FM999G999G999G990'), ',', '.');
$$;

create or replace function private.idea_pct(p_value numeric)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_value is null then null
              else case when p_value > 0 then '+' when p_value < 0 then '−' else '' end
                   || replace(to_char(abs(p_value), 'FM9999990D0'), '.', ',') || '%' end;
$$;

create or replace function private.idea_day(p_day date)
returns text
language sql
immutable
set search_path = ''
as $$
  select extract(day from p_day)::integer || ' '
         || (array['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'])
              [extract(month from p_day)::integer];
$$;

create or replace function private.market_ready_day()
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select max(d.trade_date) from private.market_trading_days d where d.updated_at < now() - interval '20 minutes';
$$;

create or replace function private.idea_entry_day(p_created_at timestamptz, p_cutoff text)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select min(d.trade_date)
  from private.market_trading_days d
  where d.trade_date > (p_created_at at time zone 'Asia/Jakarta')::date
     or (d.trade_date = (p_created_at at time zone 'Asia/Jakarta')::date
         and (p_created_at at time zone 'Asia/Jakarta')::time < p_cutoff::time);
$$;

create or replace function private.validate_idea(p_idea jsonb, p_user uuid, p_body text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_cfg       jsonb := private.ideas_config();
  v_code      text;
  v_direction text;
  v_horizon   integer;
  v_target    numeric;
  v_stop      numeric;
  v_last      record;
begin
  if (v_cfg ->> 'enabled')::boolean is not true then
    perform private.api_error(403, 'ideas_disabled', 'Jejak ide sedang tidak aktif');
  end if;
  if jsonb_typeof(p_idea) is distinct from 'object' then
    perform private.api_error(400, 'invalid_idea', 'Isi ide tidak valid');
  end if;
  v_code := upper(btrim(coalesce(p_idea ->> 'stock_code', '')));
  if v_code !~ '^[A-Z][A-Z0-9]{1,11}$' then
    perform private.api_error(400, 'invalid_idea_stock', 'Kode saham tidak valid');
  end if;
  if exists (select 1 from private.market_instruments m where m.code = v_code)
     or exists (select 1 from private.market_instrument_aliases a where a.alias = v_code) then
    perform private.api_error(400, 'idea_index_not_allowed', 'Jejak ide hanya untuk saham, bukan indeks');
  end if;
  if v_cfg -> 'excluded' ? v_code then
    perform private.api_error(403, 'idea_stock_excluded', 'Saham ini sedang tidak bisa dijadikan ide');
  end if;
  v_direction := p_idea ->> 'direction';
  if v_direction is null or v_direction not in ('bullish', 'bearish') then
    perform private.api_error(400, 'invalid_idea_direction', 'Arah ide harus bullish atau bearish');
  end if;
  if jsonb_typeof(p_idea -> 'horizon_days') is distinct from 'number'
     or not (v_cfg -> 'horizons') @> jsonb_build_array((p_idea ->> 'horizon_days')::numeric) then
    perform private.api_error(400, 'invalid_idea_horizon', 'Jangka ide tidak tersedia');
  end if;
  v_horizon := (p_idea ->> 'horizon_days')::integer;

  if p_idea ? 'target_price' and jsonb_typeof(p_idea -> 'target_price') <> 'null' then
    if jsonb_typeof(p_idea -> 'target_price') <> 'number'
       or not private.idx_price_valid((p_idea ->> 'target_price')::numeric) then
      perform private.api_error(400, 'invalid_idea_price', 'Harga target harus bilangan bulat sesuai fraksi harga BEI');
    end if;
    v_target := (p_idea ->> 'target_price')::numeric;
  end if;
  if p_idea ? 'stop_price' and jsonb_typeof(p_idea -> 'stop_price') <> 'null' then
    if jsonb_typeof(p_idea -> 'stop_price') <> 'number'
       or not private.idx_price_valid((p_idea ->> 'stop_price')::numeric) then
      perform private.api_error(400, 'invalid_idea_price', 'Harga batas harus bilangan bulat sesuai fraksi harga BEI');
    end if;
    v_stop := (p_idea ->> 'stop_price')::numeric;
  end if;
  if v_target is not null and v_stop is not null
     and ((v_direction = 'bullish' and v_stop >= v_target) or (v_direction = 'bearish' and v_stop <= v_target)) then
    perform private.api_error(400, 'invalid_idea_levels', 'Harga batas harus berada di sisi berlawanan dengan target');
  end if;

  select p.close, p.special_board, p.trade_date into v_last
  from private.market_daily_prices p
  where p.code = v_code and not p.suspended
  order by p.trade_date desc
  limit 1;
  if exists (select 1 from private.market_trading_days)
     and (v_last.trade_date is null
          or v_last.trade_date < (select max(d.trade_date) from private.market_trading_days d) - 30) then
    perform private.api_error(404, 'idea_unknown_stock', 'Saham tidak ditemukan atau sedang tidak diperdagangkan');
  end if;
  if v_last.special_board then
    perform private.api_error(403, 'idea_special_board', 'Saham di Papan Pemantauan Khusus tidak bisa dijadikan ide');
  end if;
  if v_last.close is not null then
    if (v_direction = 'bullish' and (v_target <= v_last.close or v_stop >= v_last.close or v_target > v_last.close * 4))
       or (v_direction = 'bearish' and (v_target >= v_last.close or v_stop <= v_last.close or v_target < v_last.close / 10)) then
      perform private.api_error(400, 'invalid_idea_levels',
        format('Untuk ide %s, target harus di %s harga terakhir (%s) dan harga batas di sisi sebaliknya',
               v_direction, case when v_direction = 'bullish' then 'atas' else 'bawah' end, private.idea_rupiah(v_last.close)));
    end if;
  end if;

  if not v_code = any (private.extract_cashtags(p_body)) then
    perform private.api_error(400, 'idea_stock_not_mentioned', format('Sebutkan $%s di isi postingan', v_code));
  end if;
  if private.is_new_account(p_user) then
    perform private.api_error(403, 'idea_new_account', 'Akun baru belum bisa membuat ide');
  end if;
  if (select count(*) from private.post_ideas i where i.author_id = p_user and i.status in ('pending', 'open'))
     >= (v_cfg ->> 'max_open')::integer then
    perform private.api_error(429, 'idea_limit', format('Maksimal %s ide aktif', v_cfg ->> 'max_open'));
  end if;

  return jsonb_build_object('stock_code', v_code, 'direction', v_direction, 'horizon_days', v_horizon,
                            'target_price', v_target, 'stop_price', v_stop);
end;
$$;

create or replace function private.create_idea(p_post uuid, p_author uuid, p_idea jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.consume_rate_limit(p_author, 'post_idea');
  insert into private.post_ideas (post_id, author_id, stock_code, direction, target_price, stop_price, horizon_days)
  values (p_post, p_author, p_idea ->> 'stock_code', p_idea ->> 'direction', (p_idea ->> 'target_price')::numeric,
          (p_idea ->> 'stop_price')::numeric, (p_idea ->> 'horizon_days')::smallint);
end;
$$;

create or replace function private.idea_view(p_post uuid, p_viewer uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  i private.post_ideas;
begin
  select * into i from private.post_ideas where post_id = p_post;
  if i.post_id is null then
    return null;
  end if;
  return jsonb_build_object(
    'stock_code', i.stock_code,
    'direction', i.direction,
    'target_price', i.target_price,
    'stop_price', i.stop_price,
    'horizon_days', i.horizon_days,
    'status', i.status,
    'void_reason', i.void_reason,
    'entry_date', i.entry_date,
    'entry_price', i.entry_price,
    'days_used', i.days_used,
    'last_close', case when i.status = 'open' then i.last_close end,
    'last_close_date', case when i.status = 'open' then i.last_close_date end,
    'last_change_pct', case when i.status = 'open' and i.entry_price > 0 and i.last_close is not null
                            then round((i.last_close - i.entry_price) / i.entry_price * 100, 2) end,
    'resolved_date', i.resolved_date,
    'result_price', i.result_price,
    'change_pct', i.change_pct,
    'close_requested', i.close_requested_at is not null,
    'is_following', p_viewer is not null
                    and exists (select 1 from private.idea_followers f where f.post_id = p_post and f.user_id = p_viewer),
    'follower_count', case when i.author_id = p_viewer then i.follower_count end,
    'can_follow', p_viewer is not null and p_viewer <> i.author_id and i.status in ('pending', 'open'),
    'can_close', p_viewer = i.author_id and i.status in ('pending', 'open') and i.close_requested_at is null,
    'created_at', i.created_at);
end;
$$;

create or replace function private.idea_message(i private.post_ideas, p_username text, p_for_author boolean)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_who   text := case when p_for_author then 'Anda' else 'dari @' || coalesce(p_username, '') end;
  v_title text;
  v_body  text;
  v_move  text := private.idea_pct(i.change_pct) || ' dari harga acuan';
begin
  case i.status
    when 'target_hit' then
      v_title := format('Ide $%s %s tercapai', i.stock_code, v_who);
      v_body := format('Target %s tercapai pada %s, %s.', private.idea_rupiah(i.target_price),
                       private.idea_day(i.resolved_date), v_move);
    when 'stop_hit' then
      v_title := format('Ide $%s %s menyentuh harga batas', i.stock_code, v_who);
      v_body := format('Harga batas %s tersentuh pada %s, %s.', private.idea_rupiah(i.stop_price),
                       private.idea_day(i.resolved_date), v_move);
    when 'expired' then
      v_title := format('Jangka ide $%s %s berakhir', i.stock_code, v_who);
      v_body := format('Setelah %s hari bursa, harga %s.', i.days_used, v_move);
    when 'closed' then
      v_title := format('Ide $%s %s ditutup penulis', i.stock_code, v_who);
      v_body := format('Ditutup pada %s, harga %s.', private.idea_day(i.resolved_date), v_move);
    else
      v_title := format('Ide $%s %s tidak dinilai', i.stock_code, v_who);
      v_body := case i.void_reason
        when 'post_removed' then 'Postingannya sudah tidak tersedia.'
        when 'suspended' then 'Saham tidak diperdagangkan cukup lama selama jangka ide.'
        when 'price_gap' then 'Ada aksi korporasi atau lonjakan harga di luar batas auto rejection bursa.'
        when 'no_data' then 'Data harga saham ini tidak tersedia.'
        when 'target_at_entry' then 'Target sudah terlewati pada harga acuan.'
        when 'stop_at_entry' then 'Harga batas sudah terlewati pada harga acuan.'
        when 'moderator' then 'Dibatalkan moderator.'
        when 'author_closed' then 'Ditutup penulis sebelum harga acuan ditetapkan.'
        else '' end;
  end case;
  return jsonb_build_object('title', v_title, 'body', v_body);
end;
$$;

create or replace function private.idea_finish(
  p_post   uuid,
  p_status text,
  p_reason text default null,
  p_day    date default null,
  p_price  numeric default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  i          private.post_ideas;
  v_username text;
  v_payload  jsonb;
  v_follower uuid;
  v_day      text := to_char(now() at time zone 'Asia/Jakarta', 'YYYYMMDD');
begin
  update private.post_ideas p
     set status = p_status,
         void_reason = case when p_status = 'void' then p_reason end,
         resolved_date = p_day,
         result_price = p_price,
         change_pct = case when p_price is not null and p.entry_price > 0
                           then round((p_price - p.entry_price) / p.entry_price * 100, 2) end,
         resolved_at = now()
   where p.post_id = p_post and p.status in ('pending', 'open')
  returning * into i;
  if i.post_id is null then
    return;
  end if;

  select pr.username::text into v_username from public.profiles pr where pr.id = i.author_id;
  v_payload := jsonb_build_object('post_id', i.post_id, 'stock_code', i.stock_code, 'direction', i.direction,
                                  'status', i.status, 'void_reason', i.void_reason, 'change_pct', i.change_pct,
                                  'author_id', i.author_id);
  if p_reason is distinct from 'post_removed' and p_reason is distinct from 'author_closed' then
    perform private.notify(i.author_id, null, 'idea', v_payload || private.idea_message(i, v_username, true),
                           'ideas:' || v_day);
  end if;
  for v_follower in select f.user_id from private.idea_followers f where f.post_id = i.post_id loop
    perform private.notify(v_follower, i.author_id, 'idea', v_payload || private.idea_message(i, v_username, false),
                           'ideas:' || v_day);
  end loop;
  delete from private.idea_followers f where f.post_id = i.post_id;
  update private.post_ideas set follower_count = 0 where post_id = i.post_id and follower_count <> 0;
end;
$$;

create or replace function private.evaluate_idea(p_post uuid, p_ready date, p_cutoff text, p_review_days integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  i          private.post_ideas;
  v_post     record;
  v_entry    date;
  v_day      date;
  v_row      private.market_daily_prices;
  v_gap      private.market_price_gaps;
  v_req_day  date;
  v_finish   text;
  v_reason   text;
  v_price    numeric;
  v_finish_day date;
begin
  select * into i from private.post_ideas where post_id = p_post for update;
  if i.post_id is null or i.status not in ('pending', 'open') then
    return;
  end if;
  select p.deleted_at, p.moderation_status into v_post from public.posts p where p.id = p_post;
  if v_post.deleted_at is not null or v_post.moderation_status = 'hidden' then
    perform private.idea_finish(p_post, 'void', 'post_removed');
    return;
  end if;
  if v_post.moderation_status <> 'visible' then
    return;
  end if;

  if i.status = 'pending' then
    v_entry := private.idea_entry_day(i.created_at, p_cutoff);
    if v_entry is null or v_entry > p_ready then
      update private.post_ideas set last_evaluated = p_ready where post_id = p_post;
      return;
    end if;
    select * into v_row from private.market_daily_prices m where m.code = i.stock_code and m.trade_date = v_entry;
    if v_row.code is null or v_row.suspended then
      if exists (select 1 from private.market_daily_prices m where m.code = i.stock_code) then
        perform private.idea_finish(p_post, 'void', 'suspended');
      elsif (select count(*) from private.market_trading_days d where d.trade_date between v_entry and p_ready) >= 5 then
        perform private.idea_finish(p_post, 'void', 'no_data');
      else
        update private.post_ideas set last_evaluated = p_ready where post_id = p_post;
      end if;
      return;
    end if;
    if exists (select 1 from private.market_price_gaps g
               where g.code = i.stock_code and g.trade_date = v_entry and g.status <> 'dismissed') then
      perform private.idea_finish(p_post, 'void', 'price_gap');
      return;
    end if;
    if (i.direction = 'bullish' and (i.target_price <= v_row.close or i.stop_price >= v_row.close))
       or (i.direction = 'bearish' and (i.target_price >= v_row.close or i.stop_price <= v_row.close)) then
      update private.post_ideas set entry_date = v_entry, entry_price = v_row.close where post_id = p_post;
      perform private.idea_finish(p_post, 'void',
        case when (i.direction = 'bullish' and i.target_price <= v_row.close)
                  or (i.direction = 'bearish' and i.target_price >= v_row.close)
             then 'target_at_entry' else 'stop_at_entry' end);
      return;
    end if;
    update private.post_ideas
       set status = 'open', entry_date = v_entry, entry_price = v_row.close, last_close = v_row.close,
           last_close_date = v_entry, last_evaluated = v_entry
     where post_id = p_post
    returning * into i;
  end if;

  v_req_day := case when i.close_requested_at is not null then private.idea_entry_day(i.close_requested_at, p_cutoff) end;

  for v_day in
    select d.trade_date from private.market_trading_days d
    where d.trade_date > i.last_evaluated and d.trade_date <= p_ready
    order by d.trade_date
  loop
    select * into v_gap from private.market_price_gaps g where g.code = i.stock_code and g.trade_date = v_day;
    if v_gap.code is not null then
      if v_gap.status = 'confirmed'
         or (v_gap.status = 'detected' and v_gap.created_at < now() - make_interval(days => p_review_days)) then
        v_finish := 'void';
        v_reason := 'price_gap';
        exit;
      elsif v_gap.status = 'detected' then
        exit;
      end if;
    end if;

    i.days_used := i.days_used + 1;
    i.last_evaluated := v_day;
    select * into v_row from private.market_daily_prices m where m.code = i.stock_code and m.trade_date = v_day;
    if v_row.code is not null and not v_row.suspended then
      i.price_days := i.price_days + 1;
      i.last_close := v_row.close;
      i.last_close_date := v_day;
      if i.direction = 'bullish' and i.stop_price is not null and v_row.low <= i.stop_price then
        v_finish := 'stop_hit';
        v_price := least(v_row.open, i.stop_price);
      elsif i.direction = 'bullish' and i.target_price is not null and v_row.high >= i.target_price then
        v_finish := 'target_hit';
        v_price := greatest(v_row.open, i.target_price);
      elsif i.direction = 'bearish' and i.stop_price is not null and v_row.high >= i.stop_price then
        v_finish := 'stop_hit';
        v_price := greatest(v_row.open, i.stop_price);
      elsif i.direction = 'bearish' and i.target_price is not null and v_row.low <= i.target_price then
        v_finish := 'target_hit';
        v_price := least(v_row.open, i.target_price);
      end if;
    end if;

    if v_finish is null and v_req_day is not null and v_day >= v_req_day then
      v_finish := 'closed';
      v_price := i.last_close;
    end if;
    if v_finish is null and i.days_used >= i.horizon_days then
      if i.price_days * 2 < i.horizon_days then
        v_finish := 'void';
        v_reason := 'suspended';
      else
        v_finish := 'expired';
        v_price := i.last_close;
      end if;
    end if;
    if v_finish is not null then
      v_finish_day := case when v_finish = 'void' then null else v_day end;
      exit;
    end if;
  end loop;

  update private.post_ideas
     set days_used = i.days_used, price_days = i.price_days, last_close = i.last_close,
         last_close_date = i.last_close_date, last_evaluated = i.last_evaluated
   where post_id = p_post;
  if v_finish is not null then
    perform private.idea_finish(p_post, v_finish, v_reason, v_finish_day, v_price);
  end if;
end;
$$;

create or replace function private.evaluate_ideas(p_limit integer default 5000)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg    jsonb := private.ideas_config();
  v_ready  date := private.market_ready_day();
  v_post   uuid;
  v_count  integer := 0;
begin
  if v_ready is null then
    return 0;
  end if;
  for v_post in
    select i.post_id
    from private.post_ideas i
    where i.status in ('pending', 'open')
      and (i.last_evaluated is null or i.last_evaluated < v_ready)
    order by i.created_at
    limit greatest(coalesce(p_limit, 5000), 1)
  loop
    perform private.evaluate_idea(v_post, v_ready, v_cfg ->> 'entry_cutoff', (v_cfg ->> 'gap_review_days')::integer);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function private.posts_idea_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.sentiment is distinct from old.sentiment
     and exists (select 1 from private.post_ideas i where i.post_id = new.id) then
    new.sentiment := old.sentiment;
  end if;
  return new;
end;
$$;

create trigger posts_06_idea_guard
  before update of sentiment on public.posts
  for each row execute function private.posts_idea_guard();

create or replace function private.posts_idea_removed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (new.deleted_at is not null or new.moderation_status = 'hidden')
     and exists (select 1 from private.post_ideas i where i.post_id = new.id and i.status in ('pending', 'open')) then
    perform private.idea_finish(new.id, 'void', 'post_removed');
  end if;
  return null;
end;
$$;

create trigger posts_62_idea_removed
  after update of deleted_at, moderation_status on public.posts
  for each row when (old.deleted_at is distinct from new.deleted_at
                     or old.moderation_status is distinct from new.moderation_status)
  execute function private.posts_idea_removed();

create or replace function private.feed_posts(p_ids uuid[])
returns setof public.feed_post
language sql
stable
set search_path = public, extensions, pg_temp
as $$
  select p.id, p.author_id, pr.username::text, pr.display_name, pr.avatar_url, pr.is_verified,
         p.body, p.sentiment, p.attachments, p.like_count,
         case when ea.audience = 'off' and p.author_id is distinct from auth.uid() then null
              else p.comment_count end,
         coalesce((select array_agg(ps.stock_code order by ps.stock_code)
                   from public.post_stocks ps where ps.post_id = p.id), '{}'),
         mr.reaction is not null,
         p.edited_at, p.created_at,
         private.make_cursor(p.created_at, p.id),
         private.poll_view(p.id, p.author_id),
         exists (select 1 from public.bookmarks b where b.user_id = auth.uid() and b.post_id = p.id),
         coalesce((select array_agg(ph.tag order by ph.tag) from public.post_hashtags ph where ph.post_id = p.id), '{}'),
         private.post_is_bot(p.id),
         private.is_official_account(p.author_id),
         case when p.author_id = auth.uid() then p.moderation_status end,
         case when p.comment_count > 0 and ea.audience <> 'off' then (
           select to_jsonb(tc)
           from private.thread_comments(array(
             select c.id from public.comments c
             where c.post_id = p.id
               and c.parent_id is null
               and c.deleted_at is null
               and c.moderation_status = 'visible'
             order by c.like_count + c.reply_count desc, c.seq
             limit 1)) tc)
         end,
         case when p.author_id = auth.uid() then p.comment_audience::text end,
         cr.restriction is null,
         cr.restriction,
         case when p.author_id = auth.uid() then ao.all_off end,
         private.post_reaction_emoji(mr.reaction),
         p.reaction_summary,
         private.quoted_post_view(p.quoted_post_id, auth.uid()),
         p.quote_count,
         auth.uid() is not null and p.deleted_at is null and p.moderation_status = 'visible'
           and (p.author_id = auth.uid() or cr.restriction is null),
         private.idea_view(p.id, auth.uid())
  from unnest(p_ids) with ordinality as u(id, ord)
  join public.posts p on p.id = u.id
  join public.profiles pr on pr.id = p.author_id
  cross join lateral (select private.comments_all_off(p.author_id) as all_off) ao
  cross join lateral (
    select case when ao.all_off then 'off'::public.comment_audience else p.comment_audience end as audience) ea
  cross join lateral (
    select private.comment_restriction(p.author_id, ea.audience, auth.uid()) as restriction) cr
  left join lateral (
    select r.type as reaction from public.reactions r
    where r.user_id = auth.uid() and r.target_type = 'post' and r.target_id = p.id) mr on true
  order by u.ord;
$$;

drop function public.create_post(text, text, jsonb, uuid, jsonb, text, uuid);
create function public.create_post(
  p_body             text,
  p_sentiment        text default null,
  p_attachments      jsonb default '[]'::jsonb,
  p_client_id        uuid default null,
  p_poll             jsonb default null,
  p_comment_audience text default null,
  p_quoted_post_id   uuid default null,
  p_idea             jsonb default null
)
returns setof public.feed_post
language plpgsql
volatile
set search_path = public, extensions, pg_temp
as $$
declare
  v_id        uuid;
  v_audience  public.comment_audience;
  v_idea      jsonb;
  v_sentiment text := p_sentiment;
begin
  if auth.uid() is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  v_audience := case when p_comment_audience is null then private.comment_default_audience(auth.uid())
                     else private.parse_comment_audience(p_comment_audience, true) end;
  if p_quoted_post_id is not null and p_poll is not null then
    perform private.api_error(400, 'invalid_quote', 'Kutipan tidak bisa disertai polling');
  end if;
  if p_poll is not null and p_idea is not null and jsonb_typeof(p_idea) <> 'null' then
    perform private.api_error(400, 'invalid_idea', 'Ide tidak bisa disertai polling');
  end if;
  if p_poll is not null then
    perform private.validate_poll(p_poll, p_attachments);
  end if;
  if p_idea is not null and jsonb_typeof(p_idea) <> 'null' then
    if p_client_id is not null and exists (select 1 from public.posts where author_id = auth.uid() and client_id = p_client_id) then
      v_idea := null;
    else
      v_idea := private.validate_idea(p_idea, auth.uid(), p_body);
      v_sentiment := v_idea ->> 'direction';
    end if;
  end if;

  insert into public.posts (author_id, body, sentiment, attachments, client_id, comment_audience, quoted_post_id)
  values (auth.uid(), coalesce(p_body, ''), v_sentiment, coalesce(p_attachments, '[]'::jsonb), p_client_id, v_audience,
          p_quoted_post_id)
  on conflict (author_id, client_id) where client_id is not null do nothing
  returning id into v_id;

  if v_id is null then
    select id into v_id from public.posts where author_id = auth.uid() and client_id = p_client_id;
  else
    if p_poll is not null then
      perform private.create_poll(v_id, p_poll);
    end if;
    if v_idea is not null then
      perform private.create_idea(v_id, auth.uid(), v_idea);
    end if;
  end if;

  return query select * from private.feed_posts(array[v_id]);
end;
$$;

create or replace function public.idea_config()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'enabled', (c ->> 'enabled')::boolean,
    'horizons', c -> 'horizons',
    'max_open', (c ->> 'max_open')::integer,
    'entry_cutoff', c ->> 'entry_cutoff',
    'open_count', (select count(*) from private.post_ideas i
                   where i.author_id = auth.uid() and i.status in ('pending', 'open')),
    'can_create', (c ->> 'enabled')::boolean and auth.uid() is not null and not private.is_new_account(auth.uid()))
  from (select private.ideas_config() as c) x;
$$;

create or replace function public.follow_post_idea(p_post_id uuid, p_follow boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  uuid := auth.uid();
  i     private.post_ideas;
  v_max integer := (private.ideas_config() ->> 'max_follows')::integer;
  v_n   integer;
begin
  if v_me is null then
    perform private.api_error(401, 'not_authenticated', 'Silakan masuk terlebih dahulu');
  end if;
  select * into i from private.post_ideas where post_id = p_post_id;
  if i.post_id is null
     or not exists (select 1 from public.posts p where p.id = p_post_id and p.deleted_at is null
                                                    and p.moderation_status = 'visible')
     or private.is_blocked_pair(v_me, i.author_id) then
    perform private.api_error(404, 'idea_not_found', 'Ide tidak ditemukan');
  end if;
  if coalesce(p_follow, true) then
    if i.author_id = v_me then
      perform private.api_error(400, 'idea_own', 'Ide sendiri otomatis dipantau');
    end if;
    if i.status not in ('pending', 'open') then
      perform private.api_error(409, 'idea_finished', 'Ide ini sudah selesai');
    end if;
    if not exists (select 1 from private.idea_followers f where f.post_id = p_post_id and f.user_id = v_me) then
      if (select count(*) from private.idea_followers f where f.user_id = v_me) >= v_max then
        perform private.api_error(429, 'idea_follow_limit', format('Maksimal mengikuti %s ide aktif', v_max));
      end if;
      insert into private.idea_followers (post_id, user_id) values (p_post_id, v_me) on conflict do nothing;
      get diagnostics v_n = row_count;
      update private.post_ideas set follower_count = follower_count + v_n where post_id = p_post_id and v_n > 0;
    end if;
  else
    delete from private.idea_followers f where f.post_id = p_post_id and f.user_id = v_me;
    get diagnostics v_n = row_count;
    update private.post_ideas set follower_count = greatest(follower_count - v_n, 0)
     where post_id = p_post_id and v_n > 0;
  end if;
  return private.idea_view(p_post_id, v_me);
end;
$$;

create or replace function public.close_post_idea(p_post_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  i    private.post_ideas;
begin
  if v_me is null then
    perform private.api_error(401, 'not_authenticated', 'Silakan masuk terlebih dahulu');
  end if;
  select * into i from private.post_ideas where post_id = p_post_id for update;
  if i.post_id is null or i.author_id <> v_me then
    perform private.api_error(404, 'idea_not_found', 'Ide tidak ditemukan');
  end if;
  if i.status not in ('pending', 'open') then
    perform private.api_error(409, 'idea_finished', 'Ide ini sudah selesai');
  end if;
  if i.status = 'pending' then
    perform private.idea_finish(p_post_id, 'void', 'author_closed');
  elsif i.close_requested_at is null then
    update private.post_ideas set close_requested_at = now() where post_id = p_post_id;
  end if;
  return private.idea_view(p_post_id, v_me);
end;
$$;

create or replace function public.integration_market_prices(p_key_id uuid, p_prices jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  k           private.integration_keys := private.integration_key_for(p_key_id, 'market_data', p_ip);
  v_today     date := (now() at time zone 'Asia/Jakarta')::date;
  v_threshold numeric := (private.ideas_config() ->> 'gap_threshold')::numeric;
  v_accepted  integer;
  v_total     integer;
  v_errors    jsonb;
  v_gaps      integer;
  v_days      jsonb;
begin
  if jsonb_typeof(p_prices) is distinct from 'array' or jsonb_array_length(p_prices) = 0
     or jsonb_array_length(p_prices) > 1000 then
    perform private.api_error(400, 'invalid_prices', 'prices harus array berisi 1 sampai 1000 baris');
  end if;
  v_total := jsonb_array_length(p_prices);

  create temporary table if not exists pg_temp.market_rows (
    n integer, code text, trade_date date, open numeric, high numeric, low numeric, close numeric,
    volume bigint, suspended boolean, special_board boolean, error text
  ) on commit drop;
  truncate pg_temp.market_rows;

  insert into pg_temp.market_rows
  select e.n, upper(btrim(coalesce(e.v ->> 'code', ''))),
         case when coalesce(e.v ->> 'date', '') ~ '^\d{4}-\d{2}-\d{2}$' then (e.v ->> 'date')::date end,
         case when jsonb_typeof(e.v -> 'open') = 'number' then (e.v ->> 'open')::numeric end,
         case when jsonb_typeof(e.v -> 'high') = 'number' then (e.v ->> 'high')::numeric end,
         case when jsonb_typeof(e.v -> 'low') = 'number' then (e.v ->> 'low')::numeric end,
         case when jsonb_typeof(e.v -> 'close') = 'number' then (e.v ->> 'close')::numeric end,
         case when jsonb_typeof(e.v -> 'volume') = 'number' then (e.v ->> 'volume')::numeric::bigint end,
         coalesce(jsonb_typeof(e.v -> 'suspended') = 'boolean' and (e.v ->> 'suspended')::boolean, false),
         coalesce(jsonb_typeof(e.v -> 'special_board') = 'boolean' and (e.v ->> 'special_board')::boolean, false),
         null
  from jsonb_array_elements(p_prices) with ordinality as e(v, n)
  where jsonb_typeof(e.v) = 'object';

  update pg_temp.market_rows r set error = case
    when r.code !~ '^[A-Z][A-Z0-9]{1,11}$' then 'invalid_code'
    when r.trade_date is null then 'invalid_date'
    when r.trade_date > v_today or r.trade_date < v_today - 730 then 'date_out_of_range'
    when extract(isodow from r.trade_date) > 5 then 'weekend'
    when r.suspended then null
    when r.open is null or r.high is null or r.low is null or r.close is null then 'missing_price'
    when r.open <= 0 or r.high <= 0 or r.low <= 0 or r.close <= 0 or r.high < r.low or r.high < r.open
         or r.high < r.close or r.low > r.open or r.low > r.close or r.close >= 100000000 then 'invalid_price'
    when r.volume is not null and r.volume < 0 then 'invalid_volume'
  end
  where r.n is not null;
  update pg_temp.market_rows r set error = 'duplicate'
   where r.error is null
     and exists (select 1 from pg_temp.market_rows o
                 where o.error is null and o.code = r.code and o.trade_date = r.trade_date and o.n > r.n);

  insert into private.market_daily_prices as m
         (code, trade_date, open, high, low, close, volume, suspended, special_board, received_at)
  select r.code, r.trade_date,
         case when r.suspended and r.open is null then null else r.open end,
         case when r.suspended and r.high is null then null else r.high end,
         case when r.suspended and r.low is null then null else r.low end,
         case when r.suspended and r.close is null then null else r.close end,
         r.volume, r.suspended, r.special_board, now()
  from pg_temp.market_rows r
  where r.error is null
  on conflict (code, trade_date) do update
    set open = excluded.open, high = excluded.high, low = excluded.low, close = excluded.close,
        volume = excluded.volume, suspended = excluded.suspended, special_board = excluded.special_board,
        received_at = excluded.received_at;
  get diagnostics v_accepted = row_count;

  insert into private.market_trading_days as d (trade_date, stocks, received_at, updated_at)
  select r.trade_date, 0, now(), now()
  from pg_temp.market_rows r
  where r.error is null and not r.suspended
  group by r.trade_date
  on conflict (trade_date) do update set updated_at = now();
  update private.market_trading_days d
     set stocks = (select count(*) from private.market_daily_prices m where m.trade_date = d.trade_date and not m.suspended)
   where d.trade_date in (select distinct r.trade_date from pg_temp.market_rows r where r.error is null);

  insert into private.market_price_gaps (code, trade_date, prev_close, close, change_pct)
  select r.code, r.trade_date, prev.close, r.close, round((r.close / prev.close - 1) * 100, 2)
  from pg_temp.market_rows r
  cross join lateral (
    select m.close from private.market_daily_prices m
    where m.code = r.code and m.trade_date < r.trade_date and not m.suspended
    order by m.trade_date desc
    limit 1) prev
  where r.error is null and not r.suspended
    and abs(r.close / prev.close - 1) * 100 >= v_threshold
    and exists (select 1 from private.post_ideas i where i.stock_code = r.code and i.status in ('pending', 'open'))
  on conflict (code, trade_date) do nothing;
  get diagnostics v_gaps = row_count;

  select coalesce(jsonb_agg(jsonb_build_object('index', r.n - 1, 'code', nullif(r.code, ''), 'error', r.error)
                            order by r.n), '[]')
    into v_errors
  from (select * from pg_temp.market_rows where error is not null order by n limit 50) r;
  select coalesce(jsonb_agg(distinct r.trade_date), '[]') into v_days from pg_temp.market_rows r where r.error is null;

  perform private.integration_touch(k.id, p_ip, jsonb_build_object(
    'received', v_total, 'accepted', v_accepted, 'invalid', v_total - v_accepted));
  return jsonb_build_object('accepted', v_accepted, 'rejected', v_total - v_accepted, 'errors', v_errors,
                            'days', v_days, 'gaps', v_gaps);
end;
$$;

create or replace function cs.check_ideas_config(p_config jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_defaults jsonb := private.ideas_defaults();
  v          jsonb := v_defaults || coalesce(p_config, '{}');
  v_horizons jsonb;
  v_excluded jsonb;
begin
  if jsonb_typeof(v -> 'enabled') <> 'boolean' then
    perform private.api_error(400, 'invalid_ideas_config', 'enabled harus true atau false');
  end if;
  if jsonb_typeof(v -> 'max_open') <> 'number' or (v ->> 'max_open')::numeric not between 1 and 100
     or (v ->> 'max_open')::numeric <> trunc((v ->> 'max_open')::numeric) then
    perform private.api_error(400, 'invalid_ideas_config', 'Batas ide aktif harus 1 sampai 100');
  end if;
  if jsonb_typeof(v -> 'max_follows') <> 'number' or (v ->> 'max_follows')::numeric not between 1 and 500
     or (v ->> 'max_follows')::numeric <> trunc((v ->> 'max_follows')::numeric) then
    perform private.api_error(400, 'invalid_ideas_config', 'Batas ide yang diikuti harus 1 sampai 500');
  end if;
  if coalesce(v ->> 'entry_cutoff', '') !~ '^(1[4-6]):[0-5][0-9]$' then
    perform private.api_error(400, 'invalid_ideas_config', 'Batas waktu harga acuan harus antara 14:00 dan 16:59');
  end if;
  if jsonb_typeof(v -> 'gap_threshold') <> 'number' or (v ->> 'gap_threshold')::numeric not between 30 and 90 then
    perform private.api_error(400, 'invalid_ideas_config', 'Ambang lonjakan harga harus 30 sampai 90 persen');
  end if;
  if jsonb_typeof(v -> 'gap_review_days') <> 'number' or (v ->> 'gap_review_days')::numeric not between 1 and 30
     or (v ->> 'gap_review_days')::numeric <> trunc((v ->> 'gap_review_days')::numeric) then
    perform private.api_error(400, 'invalid_ideas_config', 'Batas tinjau lonjakan harga harus 1 sampai 30 hari');
  end if;
  if jsonb_typeof(v -> 'horizons') <> 'array' or jsonb_array_length(v -> 'horizons') not between 1 and 5
     or exists (select 1 from jsonb_array_elements(v -> 'horizons') h
                where jsonb_typeof(h) <> 'number' or h::text::numeric not in (5, 10, 20, 60, 120)) then
    perform private.api_error(400, 'invalid_ideas_config', 'Jangka ide hanya boleh 5, 10, 20, 60, atau 120 hari bursa');
  end if;
  select jsonb_agg(distinct h::text::integer order by h::text::integer) into v_horizons from jsonb_array_elements(v -> 'horizons') h;
  if jsonb_typeof(v -> 'excluded') <> 'array' or jsonb_array_length(v -> 'excluded') > 500
     or exists (select 1 from jsonb_array_elements(v -> 'excluded') e
                where jsonb_typeof(e) <> 'string' or upper(btrim(e #>> '{}')) !~ '^[A-Z][A-Z0-9]{1,11}$') then
    perform private.api_error(400, 'invalid_ideas_config', 'Daftar saham dikecualikan berisi kode tidak valid (maks. 500)');
  end if;
  select coalesce(jsonb_agg(distinct upper(btrim(e #>> '{}'))), '[]') into v_excluded from jsonb_array_elements(v -> 'excluded') e;
  return jsonb_build_object(
    'enabled', (v ->> 'enabled')::boolean,
    'max_open', (v ->> 'max_open')::integer,
    'max_follows', (v ->> 'max_follows')::integer,
    'entry_cutoff', v ->> 'entry_cutoff',
    'horizons', v_horizons,
    'gap_threshold', (v ->> 'gap_threshold')::numeric,
    'gap_review_days', (v ->> 'gap_review_days')::integer,
    'excluded', v_excluded);
end;
$$;

create or replace function cs.require_ideas_moderator()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := cs.require_agent();
begin
  if not (cs.has_role('{cs_super_admin}') or cs.has_community('{community.moderate}')) then
    perform private.api_error(403, 'community_forbidden', 'Izin komunitas Anda tidak cukup untuk aksi ini');
  end if;
  return v_me;
end;
$$;

create or replace function cs.ideas_item(p_post uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'post_id', i.post_id,
    'author_id', i.author_id,
    'author_username', pr.username::text,
    'author_name', coalesce(nullif(btrim(pr.display_name), ''), pr.username::text),
    'body', left(regexp_replace(btrim(coalesce(p.body, '')), '\s+', ' ', 'g'), 160),
    'post_status', case when p.deleted_at is not null then 'deleted' else p.moderation_status end,
    'stock_code', i.stock_code,
    'direction', i.direction,
    'target_price', i.target_price,
    'stop_price', i.stop_price,
    'horizon_days', i.horizon_days,
    'status', i.status,
    'void_reason', i.void_reason,
    'entry_date', i.entry_date,
    'entry_price', i.entry_price,
    'last_close', i.last_close,
    'days_used', i.days_used,
    'resolved_date', i.resolved_date,
    'result_price', i.result_price,
    'change_pct', i.change_pct,
    'follower_count', i.follower_count,
    'created_at', i.created_at)
  from private.post_ideas i
  join public.posts p on p.id = i.post_id
  join public.profiles pr on pr.id = i.author_id
  where i.post_id = p_post;
$$;

create or replace function cs_api.ideas_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me     uuid := cs.require_ideas_moderator();
  v_latest private.market_trading_days;
begin
  select * into v_latest from private.market_trading_days order by trade_date desc limit 1;
  return jsonb_build_object(
    'config', private.ideas_config(),
    'can_configure', cs.has_role('{cs_super_admin}'),
    'data', jsonb_build_object(
      'latest_day', v_latest.trade_date,
      'latest_stocks', v_latest.stocks,
      'latest_received_at', v_latest.updated_at,
      'ready_day', private.market_ready_day(),
      'days_30', (select count(*) from private.market_trading_days d where d.trade_date > current_date - 30),
      'codes', (select count(distinct m.code) from private.market_daily_prices m
                where m.trade_date > coalesce(v_latest.trade_date, current_date) - 30)),
    'counts', jsonb_build_object(
      'pending', (select count(*) from private.post_ideas i where i.status = 'pending'),
      'open', (select count(*) from private.post_ideas i where i.status = 'open'),
      'resolved_30d', (select count(*) from private.post_ideas i where i.resolved_at > now() - interval '30 days'),
      'void_30d', (select count(*) from private.post_ideas i
                   where i.status = 'void' and i.resolved_at > now() - interval '30 days')),
    'gaps', coalesce((
      select jsonb_agg(jsonb_build_object(
               'code', g.code, 'trade_date', g.trade_date, 'prev_close', g.prev_close, 'close', g.close,
               'change_pct', g.change_pct, 'created_at', g.created_at,
               'review_until', g.created_at + make_interval(days => (private.ideas_config() ->> 'gap_review_days')::integer),
               'ideas', (select count(*) from private.post_ideas i
                         where i.stock_code = g.code and i.status = 'open' and i.entry_date < g.trade_date))
             order by g.created_at)
      from private.market_price_gaps g where g.status = 'detected'), '[]'));
end;
$$;

create or replace function cs_api.ideas_list(
  p_status text default 'active',
  p_stock  text default null,
  p_cursor text default null,
  p_limit  integer default 30
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me    uuid := cs.require_ideas_moderator();
  v_limit integer := least(greatest(coalesce(p_limit, 30), 1), 100);
  v_code  text := nullif(upper(btrim(coalesce(p_stock, ''))), '');
  v_ts    timestamptz;
  v_id    uuid;
  v_items jsonb;
  v_next  text;
begin
  if coalesce(p_status, 'active') not in ('active', 'resolved', 'void', 'all') then
    perform private.api_error(400, 'invalid_status', 'Status harus active, resolved, void, atau all');
  end if;
  select c.ts, c.id into v_ts, v_id from private.parse_cursor(p_cursor) c;
  select coalesce(jsonb_agg(cs.ideas_item(x.post_id) order by x.rn) filter (where x.rn <= v_limit), '[]'),
         max(private.make_cursor(x.created_at, x.post_id)) filter (where x.rn = v_limit and x.total > v_limit)
    into v_items, v_next
  from (
    select i.post_id, i.created_at,
           row_number() over (order by i.created_at desc, i.post_id desc) as rn,
           count(*) over () as total
    from (
      select i.post_id, i.created_at
      from private.post_ideas i
      where (coalesce(p_status, 'active') = 'all'
             or (p_status = 'active' and i.status in ('pending', 'open'))
             or (p_status = 'resolved' and i.status in ('target_hit', 'stop_hit', 'expired', 'closed'))
             or (p_status = 'void' and i.status = 'void'))
        and (v_code is null or i.stock_code = v_code)
        and (v_ts is null or (i.created_at, i.post_id) < (v_ts, v_id))
      order by i.created_at desc, i.post_id desc
      limit v_limit + 1
    ) i
  ) x;
  return jsonb_build_object('items', v_items, 'next_cursor', v_next);
end;
$$;

create or replace function cs_api.ideas_void(p_post_id uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := cs.require_ideas_moderator();
  i    private.post_ideas;
begin
  if char_length(btrim(coalesce(p_reason, ''))) not between 5 and 300 then
    perform private.api_error(400, 'reason_required', 'Tulis alasan 5 sampai 300 karakter');
  end if;
  select * into i from private.post_ideas where post_id = p_post_id;
  if i.post_id is null then
    perform private.api_error(404, 'idea_not_found', 'Ide tidak ditemukan');
  end if;
  if i.status not in ('pending', 'open') then
    perform private.api_error(409, 'idea_finished', 'Ide ini sudah selesai');
  end if;
  perform private.idea_finish(p_post_id, 'void', 'moderator');
  perform cs.audit('community.idea_void', null, null,
    jsonb_build_object('post_id', p_post_id, 'author_id', i.author_id, 'stock_code', i.stock_code,
                       'reason', btrim(p_reason)));
  return cs.ideas_item(p_post_id);
end;
$$;

create or replace function cs_api.ideas_review_gap(p_code text, p_date date, p_decision text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  uuid := cs.require_ideas_moderator();
  v_gap private.market_price_gaps;
begin
  if p_decision is null or p_decision not in ('confirmed', 'dismissed') then
    perform private.api_error(400, 'invalid_decision', 'Keputusan harus confirmed atau dismissed');
  end if;
  update private.market_price_gaps g
     set status = p_decision, reviewed_by = v_me, reviewed_at = now()
   where g.code = upper(btrim(coalesce(p_code, ''))) and g.trade_date = p_date and g.status = 'detected'
  returning * into v_gap;
  if v_gap.code is null then
    perform private.api_error(404, 'gap_not_found', 'Lonjakan harga tidak ditemukan atau sudah ditinjau');
  end if;
  perform cs.audit('community.idea_gap_review', null, null,
    jsonb_build_object('code', v_gap.code, 'trade_date', v_gap.trade_date, 'change_pct', v_gap.change_pct,
                       'decision', p_decision));
  return cs_api.ideas_overview();
end;
$$;

create or replace function cs_api.admin_save_ideas_config(p_config jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  uuid := cs.require_agent('{cs_super_admin}');
  v_old jsonb := private.ideas_config();
  v_new jsonb := cs.check_ideas_config(p_config);
begin
  if v_new is distinct from v_old then
    perform cs.set_setting('ideas.config', v_new, v_me);
    perform cs.audit('setting.ideas', null, null, jsonb_build_object('before', v_old, 'after', v_new));
  end if;
  return cs_api.ideas_overview();
end;
$$;

select cron.schedule('ideas-evaluate', '*/10 * * * *', $$select private.evaluate_ideas()$$);
select cron.schedule('market-prices-purge', '23 3 * * *',
  $$delete from private.market_daily_prices where trade_date < (now() at time zone 'Asia/Jakarta')::date - 800;
    delete from private.market_trading_days where trade_date < (now() at time zone 'Asia/Jakarta')::date - 800;
    delete from private.market_price_gaps where trade_date < (now() at time zone 'Asia/Jakarta')::date - 800$$);

revoke execute on function private.ideas_defaults() from public;
revoke execute on function private.ideas_config() from public;
revoke execute on function private.idx_tick(numeric) from public;
revoke execute on function private.idx_price_valid(numeric) from public;
revoke execute on function private.idea_rupiah(numeric) from public;
revoke execute on function private.idea_pct(numeric) from public;
revoke execute on function private.idea_day(date) from public;
revoke execute on function private.market_ready_day() from public;
revoke execute on function private.idea_entry_day(timestamptz, text) from public;
revoke execute on function private.validate_idea(jsonb, uuid, text) from public;
revoke execute on function private.create_idea(uuid, uuid, jsonb) from public;
revoke execute on function private.idea_view(uuid, uuid) from public;
revoke execute on function private.idea_message(private.post_ideas, text, boolean) from public;
revoke execute on function private.idea_finish(uuid, text, text, date, numeric) from public;
revoke execute on function private.evaluate_idea(uuid, date, text, integer) from public;
revoke execute on function private.evaluate_ideas(integer) from public;
revoke execute on function private.posts_idea_guard() from public;
revoke execute on function private.posts_idea_removed() from public;
revoke execute on function public.create_post(text, text, jsonb, uuid, jsonb, text, uuid, jsonb) from public, anon;
revoke execute on function public.idea_config() from public, anon;
revoke execute on function public.follow_post_idea(uuid, boolean) from public, anon;
revoke execute on function public.close_post_idea(uuid) from public, anon;
revoke execute on function public.integration_market_prices(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function cs.check_ideas_config(jsonb) from public;
revoke execute on function cs.require_ideas_moderator() from public;
revoke execute on function cs.ideas_item(uuid) from public;
revoke execute on function cs_api.ideas_overview() from public;
revoke execute on function cs_api.ideas_list(text, text, text, integer) from public;
revoke execute on function cs_api.ideas_void(uuid, text) from public;
revoke execute on function cs_api.ideas_review_gap(text, date, text) from public;
revoke execute on function cs_api.admin_save_ideas_config(jsonb) from public;

grant execute on function private.validate_idea(jsonb, uuid, text) to authenticated;
grant execute on function private.create_idea(uuid, uuid, jsonb) to authenticated;
grant execute on function private.idea_view(uuid, uuid) to authenticated;
grant execute on function public.create_post(text, text, jsonb, uuid, jsonb, text, uuid, jsonb) to authenticated;
grant execute on function public.idea_config() to authenticated;
grant execute on function public.follow_post_idea(uuid, boolean) to authenticated;
grant execute on function public.close_post_idea(uuid) to authenticated;
grant execute on function public.integration_market_prices(uuid, jsonb, text) to service_role;
grant execute on function cs_api.ideas_overview() to authenticated;
grant execute on function cs_api.ideas_list(text, text, text, integer) to authenticated;
grant execute on function cs_api.ideas_void(uuid, text) to authenticated;
grant execute on function cs_api.ideas_review_gap(text, date, text) to authenticated;
grant execute on function cs_api.admin_save_ideas_config(jsonb) to authenticated;
