insert into cs.cs_settings (key, value, description) values
  ('price_alerts.config', '{}',
   'Alert harga: aktif, batas alert aktif per nasabah dan per saham, jumlah saham, pilihan masa berlaku, batas data basi, retensi riwayat, dan saham yang dikecualikan')
on conflict (key) do nothing;

insert into private.rate_limits (action, max_count, window_seconds) values ('price_alert', 60, 3600)
on conflict (action, window_seconds) do nothing;

create table private.market_quotes (
  code        text primary key check (code ~ '^[A-Z][A-Z0-9]{1,11}$'),
  trade_date  date not null,
  as_of       timestamptz not null,
  last        numeric(16,2),
  high        numeric(16,2),
  low         numeric(16,2),
  prev_close  numeric(16,2) check (prev_close > 0),
  volume      bigint check (volume >= 0),
  suspended   boolean not null default false,
  received_at timestamptz not null default now(),
  constraint market_quotes_values check (
    suspended or (last > 0 and high > 0 and low > 0 and high >= low and last between low and high))
);
create index market_quotes_date_idx on private.market_quotes (trade_date);
alter table private.market_quotes enable row level security;
revoke all on private.market_quotes from public, anon, authenticated;

create table private.market_quote_state (
  singleton      boolean primary key default true check (singleton),
  last_batch_at  timestamptz,
  last_batch_key uuid,
  last_as_of     timestamptz
);
insert into private.market_quote_state (singleton) values (true);
alter table private.market_quote_state enable row level security;
revoke all on private.market_quote_state from public, anon, authenticated;

create table private.market_quote_daily (
  day    date not null,
  metric text not null,
  count  bigint not null default 0,
  primary key (day, metric)
);
alter table private.market_quote_daily enable row level security;
revoke all on private.market_quote_daily from public, anon, authenticated;

create table private.price_alerts (
  id                  uuid primary key default gen_random_uuid(),
  user_id             uuid not null references public.profiles(id) on delete cascade,
  stock_code          text not null check (stock_code ~ '^[A-Z][A-Z0-9]{1,11}$'),
  kind                text not null check (kind in ('price_above', 'price_below', 'day_change', 'ref_change')),
  target_price        numeric(16,2) check (target_price > 0),
  percent             numeric(5,1) check (percent between 0.5 and 100),
  direction           text check (direction in ('up', 'down', 'both')),
  ref_price           numeric(16,2) check (ref_price > 0),
  note                text check (char_length(note) between 1 and 120),
  expiry_days         smallint not null check (expiry_days in (7, 30, 90, 180)),
  status              text not null default 'active' check (status in ('active', 'triggered', 'expired', 'void')),
  void_reason         text check (void_reason in ('corporate_action')),
  armed_at            timestamptz not null default now(),
  armed_date          date,
  base_high           numeric(16,2),
  base_low            numeric(16,2),
  expires_at          timestamptz not null,
  triggered_at        timestamptz,
  triggered_as_of     timestamptz,
  triggered_direction text check (triggered_direction in ('up', 'down')),
  triggered_price     numeric(16,2),
  triggered_base      numeric(16,2),
  triggered_change    numeric(8,2),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  constraint price_alerts_shape check (case kind
    when 'price_above' then target_price is not null and percent is null and direction is null and ref_price is null
    when 'price_below' then target_price is not null and percent is null and direction is null and ref_price is null
    when 'day_change' then target_price is null and percent is not null and direction is not null and ref_price is null
    else target_price is null and percent is not null and direction is not null and ref_price is not null end),
  constraint price_alerts_void check ((status = 'void') = (void_reason is not null))
);
create index price_alerts_active_stock_idx on private.price_alerts (stock_code) where status = 'active';
create index price_alerts_user_idx on private.price_alerts (user_id, created_at desc, id desc);
create index price_alerts_finished_idx on private.price_alerts (updated_at) where status <> 'active';
alter table private.price_alerts enable row level security;
revoke all on private.price_alerts from public, anon, authenticated;

alter table public.notifications drop constraint notifications_type;
alter table public.notifications add constraint notifications_type
  check (type in ('reply', 'mention', 'like', 'follow', 'message', 'announcement', 'appeal',
                  'followed_post', 'watchlist_digest', 'moderation', 'trade_activity', 'trade_share', 'quote', 'idea',
                  'price_alert'));

create or replace function private.notification_pref_type(p_kind text, p_category text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_kind = 'price_alert' then 'olt.market'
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

create or replace function private.price_alerts_defaults()
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select '{"enabled": false, "max_active": 20, "max_per_stock": 5, "max_stocks": 10, "expiry_days": [7, 30, 90],
           "stale_minutes": 3, "retention_days": 90, "excluded": []}'::jsonb;
$$;

create or replace function private.price_alerts_config()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select private.price_alerts_defaults() || coalesce(
    (select s.value from cs.cs_settings s where s.key = 'price_alerts.config' and jsonb_typeof(s.value) = 'object'), '{}');
$$;

create or replace function private.price_alert_default_expiry(p_config jsonb)
returns integer
language sql
immutable
set search_path = ''
as $$
  select case when p_config -> 'expiry_days' @> '[30]' then 30 else (p_config -> 'expiry_days' ->> 0)::integer end;
$$;

create or replace function private.price_alert_num(p_value numeric, p_lang text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_value is null then null
              when p_lang = 'en' then to_char(round(p_value), 'FM999G999G999G990')
              else replace(to_char(round(p_value), 'FM999G999G999G990'), ',', '.') end;
$$;

create or replace function private.price_alert_pct(p_value numeric, p_lang text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_value is null then null
              when p_lang = 'en' then to_char(abs(p_value), 'FM9999990D0') || '%'
              else replace(to_char(abs(p_value), 'FM9999990D0'), '.', ',') || '%' end;
$$;

create or replace function private.price_alert_time(p_at timestamptz, p_lang text)
returns text
language sql
immutable
set search_path = ''
as $$
  select to_char(p_at at time zone 'Asia/Jakarta', case when p_lang = 'en' then 'HH24:MI' else 'HH24.MI' end);
$$;

create or replace function private.price_alert_quote(p_code text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  q      private.market_quotes;
  d      private.market_daily_prices;
  v_prev numeric;
  v      jsonb;
begin
  select * into q from private.market_quotes m where m.code = p_code;
  select * into d from private.market_daily_prices m
   where m.code = p_code and not m.suspended
   order by m.trade_date desc
   limit 1;
  if q.code is not null and (d.code is null or q.trade_date >= d.trade_date) then
    v_prev := coalesce(q.prev_close, (select m.close from private.market_daily_prices m
                                       where m.code = p_code and not m.suspended and m.trade_date < q.trade_date
                                       order by m.trade_date desc
                                       limit 1));
    v := jsonb_build_object('code', p_code, 'last', q.last, 'high', q.high, 'low', q.low, 'prev_close', v_prev,
                            'trade_date', q.trade_date, 'as_of', q.as_of, 'source', 'intraday', 'suspended', q.suspended);
  elsif d.code is not null then
    v_prev := (select m.close from private.market_daily_prices m
                where m.code = p_code and not m.suspended and m.trade_date < d.trade_date
                order by m.trade_date desc
                limit 1);
    v := jsonb_build_object('code', p_code, 'last', d.close, 'high', d.high, 'low', d.low, 'prev_close', v_prev,
                            'trade_date', d.trade_date, 'as_of', null, 'source', 'daily', 'suspended', false);
  else
    return null;
  end if;
  return v || jsonb_build_object('change_pct',
    case when v_prev > 0 and v ->> 'last' is not null then round(((v ->> 'last')::numeric / v_prev - 1) * 100, 2) end);
end;
$$;

create or replace function private.price_alert_view(a private.price_alerts)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', a.id,
    'stock_code', a.stock_code,
    'kind', a.kind,
    'target_price', a.target_price,
    'percent', a.percent,
    'direction', a.direction,
    'ref_price', a.ref_price,
    'note', a.note,
    'expiry_days', a.expiry_days,
    'status', case when a.status = 'active' and a.expires_at <= now() then 'expired' else a.status end,
    'void_reason', a.void_reason,
    'created_at', a.created_at,
    'armed_at', a.armed_at,
    'expires_at', a.expires_at,
    'triggered_at', a.triggered_at,
    'triggered_as_of', a.triggered_as_of,
    'triggered_direction', a.triggered_direction,
    'triggered_price', a.triggered_price,
    'triggered_base', a.triggered_base,
    'triggered_change', a.triggered_change,
    'quote', x.q,
    'ref_change', case when a.ref_price is not null and x.q ->> 'last' is not null
                       then round(((x.q ->> 'last')::numeric / a.ref_price - 1) * 100, 2) end)
  from (select private.price_alert_quote(a.stock_code) as q) x;
$$;

create or replace function private.price_alert_save(p_user uuid, p_id uuid, p_alert jsonb)
returns private.price_alerts
language plpgsql
security definer
set search_path = ''
as $$
declare
  c        jsonb := private.price_alerts_config();
  v_code   text := upper(btrim(coalesce(p_alert ->> 'stock_code', '')));
  v_kind   text := coalesce(p_alert ->> 'kind', '');
  v_note   text := nullif(btrim(regexp_replace(coalesce(p_alert ->> 'note', ''), '[[:cntrl:]]+', ' ', 'g')), '');
  v_today  date := (now() at time zone 'Asia/Jakarta')::date;
  v_target numeric;
  v_pct    numeric;
  v_dir    text;
  v_ref    numeric;
  v_days   integer;
  v_quote  jsonb;
  v_last   numeric;
  v_prev   numeric;
  v_move   numeric;
  v_active integer;
  v_same   integer;
  v_stocks integer;
  q        private.market_quotes;
  v_row    private.price_alerts;
begin
  if p_user is null then
    perform private.api_error(401, 'not_authenticated', 'Silakan masuk terlebih dahulu');
  end if;
  if p_id is not null and not exists (select 1 from private.price_alerts a where a.id = p_id and a.user_id = p_user) then
    perform private.api_error(404, 'price_alert_not_found', 'Alert tidak ditemukan');
  end if;
  if not (c ->> 'enabled')::boolean then
    perform private.api_error(403, 'price_alerts_disabled', 'Alert harga belum tersedia');
  end if;
  if jsonb_typeof(p_alert) is distinct from 'object' then
    perform private.api_error(400, 'invalid_price_alert', 'Isi alert tidak valid');
  end if;
  if v_code !~ '^[A-Z][A-Z0-9]{1,11}$' then
    perform private.api_error(400, 'invalid_alert_stock', 'Kode saham tidak valid');
  end if;
  if exists (select 1 from private.market_instruments m where m.code = v_code)
     or exists (select 1 from private.market_instrument_aliases a where a.alias = v_code) then
    perform private.api_error(400, 'alert_index_not_allowed', 'Indeks tidak bisa dipasangi alert');
  end if;
  if c -> 'excluded' ? v_code then
    perform private.api_error(400, 'alert_stock_excluded', 'Saham ini tidak bisa dipasangi alert');
  end if;
  if v_kind not in ('price_above', 'price_below', 'day_change', 'ref_change') then
    perform private.api_error(400, 'invalid_alert_kind', 'Jenis alert harus price_above, price_below, day_change, atau ref_change');
  end if;

  if v_kind in ('price_above', 'price_below') then
    if jsonb_typeof(p_alert -> 'target_price') is distinct from 'number' then
      perform private.api_error(400, 'invalid_alert_price', 'Isi harga target');
    end if;
    v_target := (p_alert ->> 'target_price')::numeric;
    if not private.idx_price_valid(v_target) or v_target >= 100000000 then
      perform private.api_error(400, 'invalid_alert_price', 'Harga target harus sesuai fraksi harga BEI');
    end if;
  else
    if jsonb_typeof(p_alert -> 'percent') is distinct from 'number' then
      perform private.api_error(400, 'invalid_alert_percent', 'Isi persentase perubahan');
    end if;
    v_pct := (p_alert ->> 'percent')::numeric;
    if v_pct < 0.5 or v_pct > 100 or v_pct <> round(v_pct, 1) then
      perform private.api_error(400, 'invalid_alert_percent', 'Persentase harus 0,5 sampai 100 dengan satu angka desimal');
    end if;
    v_dir := coalesce(nullif(p_alert ->> 'direction', ''), 'both');
    if v_dir not in ('up', 'down', 'both') then
      perform private.api_error(400, 'invalid_alert_direction', 'Arah harus up, down, atau both');
    end if;
  end if;

  v_quote := private.price_alert_quote(v_code);
  v_last := (v_quote ->> 'last')::numeric;
  v_prev := (v_quote ->> 'prev_close')::numeric;

  if v_kind = 'ref_change' then
    if coalesce(jsonb_typeof(p_alert -> 'ref_price'), 'null') = 'null' then
      v_ref := v_last;
      if v_ref is null then
        perform private.api_error(400, 'alert_ref_required', 'Harga saham ini belum tersedia. Isi harga acuan sendiri.');
      end if;
    else
      if jsonb_typeof(p_alert -> 'ref_price') <> 'number' then
        perform private.api_error(400, 'invalid_alert_ref', 'Harga acuan harus berupa angka');
      end if;
      v_ref := (p_alert ->> 'ref_price')::numeric;
      if not private.idx_price_valid(v_ref) or v_ref >= 100000000 then
        perform private.api_error(400, 'invalid_alert_ref', 'Harga acuan harus sesuai fraksi harga BEI');
      end if;
    end if;
  end if;

  if coalesce(jsonb_typeof(p_alert -> 'expiry_days'), 'null') = 'null' then
    v_days := private.price_alert_default_expiry(c);
  else
    if jsonb_typeof(p_alert -> 'expiry_days') <> 'number'
       or (p_alert ->> 'expiry_days')::numeric <> trunc((p_alert ->> 'expiry_days')::numeric)
       or not c -> 'expiry_days' @> jsonb_build_array((p_alert ->> 'expiry_days')::integer) then
      perform private.api_error(400, 'invalid_alert_expiry', 'Pilih masa berlaku yang tersedia');
    end if;
    v_days := (p_alert ->> 'expiry_days')::integer;
  end if;

  if char_length(coalesce(v_note, '')) > 120 then
    perform private.api_error(400, 'invalid_alert_note', 'Catatan maksimal 120 karakter');
  end if;

  if v_last is not null and not coalesce((v_quote ->> 'suspended')::boolean, false) then
    if v_kind = 'price_above' and v_last >= v_target
       or v_kind = 'price_below' and v_last <= v_target
       or v_kind = 'ref_change'
          and (v_dir in ('up', 'both') and v_last >= v_ref * (1 + v_pct / 100)
               or v_dir in ('down', 'both') and v_last <= v_ref * (1 - v_pct / 100)) then
      perform private.api_error(409, 'alert_already_met',
        format('Harga $%s sekarang %s, kondisi alert sudah terpenuhi', v_code, private.price_alert_num(v_last, 'id')));
    end if;
    if v_kind = 'day_change' and v_quote ->> 'source' = 'intraday' and (v_quote ->> 'trade_date')::date = v_today
       and v_prev > 0 then
      v_move := (v_last / v_prev - 1) * 100;
      if v_dir in ('up', 'both') and v_move >= v_pct or v_dir in ('down', 'both') and v_move <= -v_pct then
        perform private.api_error(409, 'alert_already_met',
          format('$%s sudah bergerak %s hari ini, kondisi alert sudah terpenuhi', v_code, private.idea_pct(round(v_move, 1))));
      end if;
    end if;
  end if;

  perform pg_advisory_xact_lock(hashtextextended('price_alert:' || p_user::text, 0));
  select count(*), count(*) filter (where a.stock_code = v_code),
         count(distinct a.stock_code) filter (where a.stock_code <> v_code)
    into v_active, v_same, v_stocks
  from private.price_alerts a
  where a.user_id = p_user and a.status = 'active' and a.expires_at > now() and a.id is distinct from p_id;
  if v_active >= (c ->> 'max_active')::integer then
    perform private.api_error(429, 'price_alert_limit', format('Maksimal %s alert aktif', c ->> 'max_active'));
  end if;
  if v_same >= (c ->> 'max_per_stock')::integer then
    perform private.api_error(429, 'price_alert_stock_limit',
      format('Maksimal %s alert aktif untuk satu saham', c ->> 'max_per_stock'));
  end if;
  if v_same = 0 and v_stocks >= (c ->> 'max_stocks')::integer then
    perform private.api_error(429, 'price_alert_stocks_limit',
      format('Maksimal %s saham berbeda yang bisa dipasangi alert', c ->> 'max_stocks'));
  end if;
  perform private.consume_rate_limit(p_user, 'price_alert');

  select * into q from private.market_quotes m where m.code = v_code and m.trade_date = v_today and not m.suspended;

  if p_id is null then
    insert into private.price_alerts (user_id, stock_code, kind, target_price, percent, direction, ref_price, note,
                                      expiry_days, armed_at, armed_date, base_high, base_low, expires_at)
    values (p_user, v_code, v_kind, v_target, v_pct, v_dir, v_ref, v_note, v_days, now(),
            q.trade_date, q.high, q.low, now() + make_interval(days => v_days))
    returning * into v_row;
  else
    update private.price_alerts a
       set stock_code = v_code, kind = v_kind, target_price = v_target, percent = v_pct, direction = v_dir,
           ref_price = v_ref, note = v_note, expiry_days = v_days, status = 'active', void_reason = null,
           armed_at = now(), armed_date = q.trade_date, base_high = q.high, base_low = q.low,
           expires_at = now() + make_interval(days => v_days), triggered_at = null, triggered_as_of = null,
           triggered_direction = null, triggered_price = null, triggered_base = null, triggered_change = null,
           updated_at = now()
     where a.id = p_id and a.user_id = p_user
    returning * into v_row;
  end if;
  return v_row;
end;
$$;

create or replace function public.price_alert_config()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'enabled', (c ->> 'enabled')::boolean,
    'max_active', (c ->> 'max_active')::integer,
    'max_per_stock', (c ->> 'max_per_stock')::integer,
    'max_stocks', (c ->> 'max_stocks')::integer,
    'expiry_days', c -> 'expiry_days',
    'default_expiry', private.price_alert_default_expiry(c),
    'excluded', c -> 'excluded',
    'active_count', (select count(*) from private.price_alerts a
                     where a.user_id = auth.uid() and a.status = 'active' and a.expires_at > now()),
    'stock_count', (select count(distinct a.stock_code) from private.price_alerts a
                    where a.user_id = auth.uid() and a.status = 'active' and a.expires_at > now()),
    'can_create', (c ->> 'enabled')::boolean and auth.uid() is not null)
  from (select private.price_alerts_config() as c) x;
$$;

create or replace function public.price_alert_quote(p_code text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_code text := upper(btrim(coalesce(p_code, '')));
begin
  if auth.uid() is null then
    perform private.api_error(401, 'not_authenticated', 'Silakan masuk terlebih dahulu');
  end if;
  if v_code !~ '^[A-Z][A-Z0-9]{1,11}$' then
    perform private.api_error(400, 'invalid_alert_stock', 'Kode saham tidak valid');
  end if;
  return private.price_alert_quote(v_code);
end;
$$;

create or replace function public.create_price_alert(p_alert jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  return private.price_alert_view(private.price_alert_save(auth.uid(), null, p_alert));
end;
$$;

create or replace function public.update_price_alert(p_id uuid, p_alert jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_id is null then
    perform private.api_error(404, 'price_alert_not_found', 'Alert tidak ditemukan');
  end if;
  return private.price_alert_view(private.price_alert_save(auth.uid(), p_id, p_alert));
end;
$$;

create or replace function public.delete_price_alert(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    perform private.api_error(401, 'not_authenticated', 'Silakan masuk terlebih dahulu');
  end if;
  delete from private.price_alerts a where a.id = p_id and a.user_id = auth.uid();
  if not found then
    perform private.api_error(404, 'price_alert_not_found', 'Alert tidak ditemukan');
  end if;
  return jsonb_build_object('id', p_id, 'deleted', true);
end;
$$;

create or replace function public.my_price_alerts(
  p_status text default 'active',
  p_stock  text default null,
  p_cursor text default null,
  p_limit  integer default 50
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me    uuid := auth.uid();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_code  text := nullif(upper(btrim(coalesce(p_stock, ''))), '');
  v_ts    timestamptz;
  v_id    uuid;
  v_items jsonb;
  v_next  text;
begin
  if v_me is null then
    perform private.api_error(401, 'not_authenticated', 'Silakan masuk terlebih dahulu');
  end if;
  if coalesce(p_status, 'active') not in ('active', 'history', 'all') then
    perform private.api_error(400, 'invalid_status', 'Status harus active, history, atau all');
  end if;
  select c.ts, c.id into v_ts, v_id from private.parse_cursor(p_cursor) c;
  select coalesce(jsonb_agg(private.price_alert_view(pa) order by x.created_at desc, x.id desc)
                    filter (where x.rn <= v_limit), '[]'),
         max(private.make_cursor(x.created_at, x.id)) filter (where x.rn = v_limit and x.total > v_limit)
    into v_items, v_next
  from (
    select a.id, a.created_at, row_number() over (order by a.created_at desc, a.id desc) as rn, count(*) over () as total
    from (
      select a.id, a.created_at
      from private.price_alerts a
      where a.user_id = v_me
        and (coalesce(p_status, 'active') = 'all'
             or (p_status = 'active' and a.status = 'active' and a.expires_at > now())
             or (p_status = 'history' and not (a.status = 'active' and a.expires_at > now())))
        and (v_code is null or a.stock_code = v_code)
        and (v_ts is null or (a.created_at, a.id) < (v_ts, v_id))
      order by a.created_at desc, a.id desc
      limit v_limit + 1
    ) a
  ) x
  join private.price_alerts pa on pa.id = x.id;
  return jsonb_build_object('items', v_items, 'next_cursor', v_next);
end;
$$;

create or replace function private.price_alert_message(a private.price_alerts)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  v_up     boolean := a.triggered_direction = 'up';
  v_title  jsonb;
  v_body   jsonb;
  v_time   text := private.price_alert_time(a.triggered_as_of, 'id');
  v_time_e text := private.price_alert_time(a.triggered_as_of, 'en');
begin
  if a.status = 'void' then
    return jsonb_build_object(
      'title', jsonb_build_object('id', format('Alert $%s dibatalkan', a.stock_code),
                                  'en', format('$%s alert cancelled', a.stock_code)),
      'body', jsonb_build_object(
        'id', 'Harga acuan bursa berubah karena aksi korporasi. Pasang ulang alert bila masih diperlukan.',
        'en', 'The exchange adjusted the reference price after a corporate action. Set the alert again if you still need it.'));
  end if;
  case a.kind
    when 'price_above' then
      v_title := jsonb_build_object('id', format('$%s menyentuh %s', a.stock_code, private.price_alert_num(a.target_price, 'id')),
                                    'en', format('$%s reached %s', a.stock_code, private.price_alert_num(a.target_price, 'en')));
      v_body := jsonb_build_object(
        'id', format('Harga mencapai %s pukul %s WIB (target ≥ %s).', private.price_alert_num(a.triggered_price, 'id'),
                     v_time, private.price_alert_num(a.target_price, 'id')),
        'en', format('Price hit %s at %s WIB (target ≥ %s).', private.price_alert_num(a.triggered_price, 'en'),
                     v_time_e, private.price_alert_num(a.target_price, 'en')));
    when 'price_below' then
      v_title := jsonb_build_object('id', format('$%s turun ke %s', a.stock_code, private.price_alert_num(a.target_price, 'id')),
                                    'en', format('$%s fell to %s', a.stock_code, private.price_alert_num(a.target_price, 'en')));
      v_body := jsonb_build_object(
        'id', format('Harga mencapai %s pukul %s WIB (target ≤ %s).', private.price_alert_num(a.triggered_price, 'id'),
                     v_time, private.price_alert_num(a.target_price, 'id')),
        'en', format('Price hit %s at %s WIB (target ≤ %s).', private.price_alert_num(a.triggered_price, 'en'),
                     v_time_e, private.price_alert_num(a.target_price, 'en')));
    when 'day_change' then
      v_title := jsonb_build_object(
        'id', format('$%s %s %s hari ini', a.stock_code, case when v_up then 'naik' else 'turun' end,
                     private.price_alert_pct(a.triggered_change, 'id')),
        'en', format('$%s is %s %s today', a.stock_code, case when v_up then 'up' else 'down' end,
                     private.price_alert_pct(a.triggered_change, 'en')));
      v_body := jsonb_build_object(
        'id', format('Harga %s dari penutupan sebelumnya %s, pukul %s WIB (alert %s).',
                     private.price_alert_num(a.triggered_price, 'id'), private.price_alert_num(a.triggered_base, 'id'),
                     v_time, private.price_alert_pct(a.percent, 'id')),
        'en', format('Price %s vs. previous close %s at %s WIB (alert %s).',
                     private.price_alert_num(a.triggered_price, 'en'), private.price_alert_num(a.triggered_base, 'en'),
                     v_time_e, private.price_alert_pct(a.percent, 'en')));
    else
      v_title := jsonb_build_object(
        'id', format('$%s %s %s dari harga acuan Anda', a.stock_code, case when v_up then 'naik' else 'turun' end,
                     private.price_alert_pct(a.triggered_change, 'id')),
        'en', format('$%s is %s %s from your reference price', a.stock_code, case when v_up then 'up' else 'down' end,
                     private.price_alert_pct(a.triggered_change, 'en')));
      v_body := jsonb_build_object(
        'id', format('%s → %s pukul %s WIB (alert %s).', private.price_alert_num(a.ref_price, 'id'),
                     private.price_alert_num(a.triggered_price, 'id'), v_time, private.price_alert_pct(a.percent, 'id')),
        'en', format('%s → %s at %s WIB (alert %s).', private.price_alert_num(a.ref_price, 'en'),
                     private.price_alert_num(a.triggered_price, 'en'), v_time_e, private.price_alert_pct(a.percent, 'en')));
  end case;
  if a.note is not null then
    v_body := jsonb_build_object('id', (v_body ->> 'id') || ' Catatan: ' || a.note,
                                 'en', (v_body ->> 'en') || ' Note: ' || a.note);
  end if;
  return jsonb_build_object('title', v_title, 'body', v_body);
end;
$$;

create or replace function private.price_alert_notify(p_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_n integer;
begin
  insert into public.notifications (user_id, type, payload)
  select a.user_id, 'price_alert',
         jsonb_build_object('alert_id', a.id, 'event', case when a.status = 'void' then 'void' else 'triggered' end,
                            'stock_code', a.stock_code, 'kind', a.kind, 'direction', a.triggered_direction,
                            'target_price', a.target_price, 'percent', a.percent, 'ref_price', a.ref_price,
                            'price', a.triggered_price, 'base_price', a.triggered_base, 'change_pct', a.triggered_change,
                            'as_of', a.triggered_as_of, 'void_reason', a.void_reason, 'note', a.note)
         || private.price_alert_message(a)
  from private.price_alerts a
  join public.profiles p on p.id = a.user_id and p.deleted_at is null
  where a.id = any (coalesce(p_ids, '{}'));
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

create or replace function private.price_alerts_process(p_codes text[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  c           jsonb := private.price_alerts_config();
  v_threshold numeric := (private.ideas_config() ->> 'gap_threshold')::numeric;
  v_void      uuid[];
  v_hit       uuid[];
begin
  if not (c ->> 'enabled')::boolean or cardinality(coalesce(p_codes, '{}')) = 0 then
    return jsonb_build_object('triggered', 0, 'voided', 0);
  end if;

  with ca as (
    select m.code, m.trade_date
    from private.market_quotes m
    cross join lateral (
      select d.close from private.market_daily_prices d
      where d.code = m.code and not d.suspended and d.trade_date < m.trade_date
      order by d.trade_date desc
      limit 1) d
    where m.code = any (p_codes) and m.prev_close is not null
      and abs(m.prev_close / d.close - 1) * 100 >= v_threshold
  ), voided as (
    update private.price_alerts a
       set status = 'void', void_reason = 'corporate_action', updated_at = now()
      from ca
     where a.stock_code = ca.code and a.status = 'active'
       and a.armed_at < (ca.trade_date::timestamp at time zone 'Asia/Jakarta')
    returning a.id
  )
  select array_agg(v.id) into v_void from voided v;

  with q as (
    select m.code, m.trade_date, m.as_of, m.last, m.high, m.low,
           coalesce(m.prev_close, (select d.close from private.market_daily_prices d
                                    where d.code = m.code and not d.suspended and d.trade_date < m.trade_date
                                    order by d.trade_date desc
                                    limit 1)) as prev
    from private.market_quotes m
    where m.code = any (p_codes) and not m.suspended and m.last is not null
      and not (c -> 'excluded') ? m.code
      and not exists (select 1 from private.market_price_gaps g where g.code = m.code and g.status = 'detected')
  ), cand as (
    select a.id, a.kind, a.target_price, a.percent, a.direction, q.as_of,
           case a.kind when 'day_change' then q.prev when 'ref_change' then a.ref_price end as base,
           case when a.armed_date = q.trade_date and q.high <= a.base_high then q.last else q.high end as hi,
           case when a.armed_date = q.trade_date and q.low >= a.base_low then q.last else q.low end as lo
    from private.price_alerts a
    join q on q.code = a.stock_code
    where a.status = 'active' and a.expires_at > now() and a.armed_at <= q.as_of
  ), hit as (
    select x.*,
           case
             when x.kind = 'price_above' then case when x.hi >= x.target_price then 'up' end
             when x.kind = 'price_below' then case when x.lo <= x.target_price then 'down' end
             when x.base > 0 and x.direction in ('up', 'both') and (x.hi / x.base - 1) * 100 >= x.percent then 'up'
             when x.base > 0 and x.direction in ('down', 'both') and (x.lo / x.base - 1) * 100 <= -x.percent then 'down'
           end as dir
    from cand x
  ), done as (
    update private.price_alerts a
       set status = 'triggered', triggered_at = now(), triggered_as_of = h.as_of, triggered_direction = h.dir,
           triggered_price = case h.dir when 'up' then h.hi else h.lo end,
           triggered_base = h.base,
           triggered_change = case when h.base > 0
                                   then round(((case h.dir when 'up' then h.hi else h.lo end) / h.base - 1) * 100, 2) end,
           updated_at = now()
      from hit h
     where a.id = h.id and h.dir is not null and a.status = 'active'
    returning a.id
  )
  select array_agg(d.id) into v_hit from done d;

  perform private.price_alert_notify(coalesce(v_void, '{}') || coalesce(v_hit, '{}'));
  return jsonb_build_object('triggered', coalesce(cardinality(v_hit), 0), 'voided', coalesce(cardinality(v_void), 0));
end;
$$;

create or replace function private.market_quote_count(p_day date, p_metric text, p_count bigint)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into private.market_quote_daily as d (day, metric, count)
  select p_day, p_metric, p_count
  where p_count > 0
  on conflict (day, metric) do update set count = d.count + excluded.count;
$$;

create or replace function public.integration_market_quotes(p_key_id uuid, p_batch jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  k          private.integration_keys := private.integration_key_for(p_key_id, 'market_data', p_ip);
  v_as_of    timestamptz;
  v_day      date;
  v_total    integer;
  v_valid    integer;
  v_codes    text[];
  v_errors   jsonb;
  v_result   jsonb;
  v_received date := (now() at time zone 'Asia/Jakarta')::date;
begin
  if jsonb_typeof(p_batch) is distinct from 'object' or jsonb_typeof(p_batch -> 'quotes') is distinct from 'array'
     or jsonb_array_length(p_batch -> 'quotes') > 1000 then
    perform private.api_error(400, 'invalid_batch', 'quotes harus array berisi 0 sampai 1000 baris');
  end if;
  if coalesce(p_batch ->> 'as_of', '') !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})$' then
    perform private.api_error(400, 'invalid_as_of', 'as_of harus waktu ISO-8601 dengan zona waktu');
  end if;
  begin
    v_as_of := (p_batch ->> 'as_of')::timestamptz;
  exception when others then
    perform private.api_error(400, 'invalid_as_of', 'as_of harus waktu ISO-8601 dengan zona waktu');
  end;
  if v_as_of > now() + interval '5 minutes' or v_as_of < now() - interval '1 day' then
    perform private.api_error(400, 'as_of_out_of_range', 'as_of harus dalam 24 jam terakhir');
  end if;
  v_day := (v_as_of at time zone 'Asia/Jakarta')::date;
  v_total := jsonb_array_length(p_batch -> 'quotes');

  create temporary table if not exists pg_temp.quote_rows (
    n integer, code text, last numeric, high numeric, low numeric, prev_close numeric, volume numeric,
    suspended boolean, error text
  ) on commit drop;
  truncate pg_temp.quote_rows;

  insert into pg_temp.quote_rows
  select e.n,
         case when jsonb_typeof(e.v) = 'object' then upper(btrim(coalesce(e.v ->> 'code', ''))) else '' end,
         case when jsonb_typeof(e.v -> 'last') = 'number' then (e.v ->> 'last')::numeric end,
         case when jsonb_typeof(e.v -> 'high') = 'number' then (e.v ->> 'high')::numeric end,
         case when jsonb_typeof(e.v -> 'low') = 'number' then (e.v ->> 'low')::numeric end,
         case when jsonb_typeof(e.v -> 'prev_close') = 'number' then (e.v ->> 'prev_close')::numeric end,
         case when jsonb_typeof(e.v -> 'volume') = 'number' then (e.v ->> 'volume')::numeric end,
         coalesce(jsonb_typeof(e.v -> 'suspended') = 'boolean' and (e.v ->> 'suspended')::boolean, false),
         case when jsonb_typeof(e.v) <> 'object' then 'not_object'
              when e.v ? 'prev_close' and jsonb_typeof(e.v -> 'prev_close') not in ('number', 'null') then 'invalid_price'
              when e.v ? 'volume' and jsonb_typeof(e.v -> 'volume') not in ('number', 'null') then 'invalid_volume' end
  from jsonb_array_elements(p_batch -> 'quotes') with ordinality as e(v, n);

  update pg_temp.quote_rows r set error = case
    when r.code !~ '^[A-Z][A-Z0-9]{1,11}$' then 'invalid_code'
    when r.volume is not null and (r.volume < 0 or r.volume <> trunc(r.volume) or r.volume >= 1e18) then 'invalid_volume'
    when r.prev_close is not null and (r.prev_close <= 0 or r.prev_close >= 100000000) then 'invalid_price'
    when r.suspended then null
    when r.last is null or r.high is null or r.low is null then 'missing_price'
    when r.last <= 0 or r.high <= 0 or r.low <= 0 or r.high < r.low or r.last < r.low or r.last > r.high
         or r.high >= 100000000 then 'invalid_price'
  end
  where r.error is null;
  update pg_temp.quote_rows r set error = 'duplicate'
   where r.error is null
     and exists (select 1 from pg_temp.quote_rows o where o.error is null and o.code = r.code and o.n > r.n);
  select count(*) into v_valid from pg_temp.quote_rows r where r.error is null;

  with up as (
    insert into private.market_quotes as m
           (code, trade_date, as_of, last, high, low, prev_close, volume, suspended, received_at)
    select r.code, v_day, v_as_of, r.last, r.high, r.low, r.prev_close, r.volume::bigint, r.suspended, now()
    from pg_temp.quote_rows r
    where r.error is null
    on conflict (code) do update
      set trade_date = excluded.trade_date,
          as_of = excluded.as_of,
          high = case when m.trade_date = excluded.trade_date and m.high is not null
                      then greatest(m.high, coalesce(excluded.high, m.high)) else excluded.high end,
          low = case when m.trade_date = excluded.trade_date and m.low is not null
                     then least(m.low, coalesce(excluded.low, m.low)) else excluded.low end,
          last = case when excluded.last is null and m.trade_date = excluded.trade_date then m.last else excluded.last end,
          prev_close = coalesce(excluded.prev_close, case when m.trade_date = excluded.trade_date then m.prev_close end),
          volume = coalesce(excluded.volume, case when m.trade_date = excluded.trade_date then m.volume end),
          suspended = excluded.suspended,
          received_at = now()
      where m.as_of < excluded.as_of
    returning m.code
  )
  select array_agg(up.code) into v_codes from up;

  update private.market_quote_state
     set last_batch_at = now(), last_batch_key = k.id, last_as_of = greatest(last_as_of, v_as_of)
   where singleton;

  v_result := private.price_alerts_process(coalesce(v_codes, '{}'));

  perform private.market_quote_count(v_received, 'batches', 1);
  perform private.market_quote_count(v_received, 'rows', v_total);
  perform private.market_quote_count(v_received, 'accepted', coalesce(cardinality(v_codes), 0));
  perform private.market_quote_count(v_received, 'invalid', v_total - v_valid);
  perform private.market_quote_count(v_received, 'ignored', v_valid - coalesce(cardinality(v_codes), 0));
  perform private.market_quote_count(v_received, 'triggered', (v_result ->> 'triggered')::bigint);
  perform private.market_quote_count(v_received, 'voided', (v_result ->> 'voided')::bigint);

  select coalesce(jsonb_agg(jsonb_build_object('index', r.n - 1, 'code', nullif(r.code, ''), 'error', r.error)
                            order by r.n), '[]')
    into v_errors
  from (select * from pg_temp.quote_rows where error is not null order by n limit 50) r;

  perform private.integration_touch(k.id, p_ip, jsonb_build_object(
    'received', v_total, 'accepted', coalesce(cardinality(v_codes), 0), 'invalid', v_total - v_valid));
  return jsonb_build_object(
    'received', v_total,
    'accepted', coalesce(cardinality(v_codes), 0),
    'ignored', v_valid - coalesce(cardinality(v_codes), 0),
    'rejected', v_total - v_valid,
    'errors', v_errors,
    'triggered', (v_result ->> 'triggered')::integer);
end;
$$;

create or replace function private.health_checks_market_quotes()
returns table (key text, severity text, title text, detail text)
language sql
stable
security definer
set search_path = ''
as $$
  select 'market_quotes:stale', 'warning', 'Harga intraday untuk alert harga berhenti masuk',
         format('Kiriman terakhir %s', coalesce(to_char(s.last_batch_at at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS'),
                                                'belum pernah'))
  from private.market_quote_state s
  cross join (select private.price_alerts_config() as c) x
  where s.singleton and (x.c ->> 'enabled')::boolean and cs.is_market_hours(now())
    and coalesce(s.last_batch_at, '-infinity'::timestamptz)
        < now() - make_interval(mins => (x.c ->> 'stale_minutes')::integer);
$$;

create or replace function private.health_current()
returns table (key text, severity text, title text, detail text)
language sql
stable
security definer
set search_path = ''
as $$
  select distinct on (c.key) c.key, c.severity, left(c.title, 200), left(c.detail, 500)
  from (
    select * from private.health_checks_services()
    union all select * from private.health_checks_probes()
    union all select * from private.health_checks_disks()
    union all select * from private.health_checks_database()
    union all select * from private.health_checks_queues()
    union all select * from private.health_checks_backup()
    union all select * from private.health_checks_secrets()
    union all select * from private.health_checks_metrics()
    union all select * from private.health_checks_room_preview()
    union all select * from private.health_checks_healer()
    union all select * from private.health_checks_trade_ingest()
    union all select * from private.health_checks_market_quotes()
    union all select * from private.health_checks_retention()
  ) c
  where c.key is not null
  order by c.key, case c.severity when 'critical' then 0 else 1 end;
$$;

create or replace function private.notification_push(n public.notifications)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name     text;
  v_username text;
  v_id       text;
  v_en       text;
  v_others   integer := n.event_count - 1;
  v_snippet  text := coalesce(n.payload ->> 'snippet', '');
  v_snip_en  text;
  v_room     text := nullif(btrim(coalesce(n.payload ->> 'room_name', '')), '');
  v_place    text;
  v_codes    text;
  v_more     integer;
  v_what_id  text;
  v_what_en  text;
  v_title    jsonb;
  v_body     jsonb;
  v_until    text;
  v_emoji    text;
begin
  if n.type in ('like', 'follow', 'reply') then
    select coalesce(nullif(count(*)::integer, 0) - 1, v_others) into v_others
    from private.notification_actors a where a.notification_id = n.id;
  end if;
  select coalesce(nullif(btrim(p.display_name), ''), p.username::text), p.username::text into v_name, v_username
  from public.profiles p where p.id = n.actor_id;
  v_id := coalesce(v_name, 'Seseorang');
  v_en := coalesce(v_name, 'Someone');
  v_snip_en := case when v_snippet = '[lampiran]' then '[attachment]' else v_snippet end;
  v_body := jsonb_build_object('id', v_snippet, 'en', v_snip_en);

  case n.type
    when 'reply' then
      v_title := case
        when v_others > 0 and n.payload ->> 'scope' = 'comment'
          then jsonb_build_object('id', format('%s dan %s lainnya membalas komentar Anda', v_id, v_others),
                                  'en', format('%s and %s others replied to your comment', v_en, v_others))
        when v_others > 0
          then jsonb_build_object('id', format('%s dan %s lainnya membalas postingan Anda', v_id, v_others),
                                  'en', format('%s and %s others replied to your post', v_en, v_others))
        else jsonb_build_object('id', format('%s membalas Anda', v_id), 'en', format('%s replied to you', v_en)) end;
    when 'mention' then
      if n.payload ? 'room_id' then
        v_place := coalesce('$' || nullif(n.payload ->> 'stock_code', ''), v_room, 'room saham');
        v_title := jsonb_build_object('id', format('%s menyebut Anda di %s', v_id, v_place),
                                      'en', format('%s mentioned you in %s', v_en, v_place));
      else
        v_title := jsonb_build_object('id', format('%s menyebut Anda', v_id), 'en', format('%s mentioned you', v_en));
      end if;
    when 'like' then
      v_emoji := coalesce(nullif(n.payload ->> 'emoji', ''), '👍');
      v_title := case
        when v_others > 0 and v_emoji <> '👍'
          then jsonb_build_object('id', format('%s dan %s lainnya menanggapi konten Anda', v_id, v_others),
                                  'en', format('%s and %s others reacted to your content', v_en, v_others))
        when v_others > 0
          then jsonb_build_object('id', format('%s dan %s lainnya menyukai konten Anda', v_id, v_others),
                                  'en', format('%s and %s others liked your content', v_en, v_others))
        when v_emoji <> '👍'
          then jsonb_build_object('id', format('%s menanggapi konten Anda dengan %s', v_id, v_emoji),
                                  'en', format('%s reacted %s to your content', v_en, v_emoji))
        else jsonb_build_object('id', format('%s menyukai konten Anda', v_id),
                                'en', format('%s liked your content', v_en)) end;
    when 'follow' then
      v_title := jsonb_build_object('id', format('%s mulai mengikuti Anda', v_id),
                                    'en', format('%s started following you', v_en));
      v_body := '""';
    when 'message' then
      if n.payload ->> 'room_type' = 'support' then
        v_title := to_jsonb(coalesce(v_room, cs.setting('brand.support_name') #>> '{}', 'Customer Service'));
      elsif n.payload ->> 'room_type' = 'group' then
        v_title := to_jsonb(coalesce(v_room, v_id));
        v_body := jsonb_build_object('id', format('%s: %s', v_id, v_snippet), 'en', format('%s: %s', v_en, v_snip_en));
      elsif n.event_count > 1 then
        v_title := jsonb_build_object('id', format('%s · %s pesan baru', v_id, n.event_count),
                                      'en', format('%s · %s new messages', v_en, n.event_count));
      else
        v_title := jsonb_build_object('id', v_id, 'en', v_en);
      end if;
    when 'announcement' then
      v_title := coalesce(to_jsonb(nullif(btrim(coalesce(n.payload ->> 'title', '')), '')),
                          jsonb_build_object('id', format('%s membuat pengumuman', v_id),
                                             'en', format('%s posted an announcement', v_en)));
      v_body := to_jsonb(coalesce(n.payload ->> 'body', ''));
    when 'followed_post' then
      v_title := jsonb_build_object('id', format('%s membuat postingan baru', v_id),
                                    'en', format('%s shared a new post', v_en));
    when 'watchlist_digest' then
      select string_agg('$' || t.code, ', ' order by t.ord) into v_codes
      from jsonb_array_elements_text(coalesce(n.payload -> 'stocks', '[]')) with ordinality as t(code, ord);
      v_more := greatest(coalesce((n.payload ->> 'stock_count')::integer, 0)
                         - jsonb_array_length(coalesce(n.payload -> 'stocks', '[]')), 0);
      v_title := '{"id": "Ringkasan saham pantauan", "en": "Watchlist digest"}';
      v_body := jsonb_build_object(
        'id', format('%s postingan baru tentang %s', n.payload ->> 'post_count', coalesce(v_codes, 'saham pantauan'))
              || case when v_more > 0 then format(', dan %s saham lainnya', v_more) else '' end,
        'en', format('%s new posts about %s', n.payload ->> 'post_count', coalesce(v_codes, 'your watchlist'))
              || case when v_more > 0 then format(' and %s more', v_more) else '' end);
    when 'moderation' then
      if n.payload ->> 'target_type' = 'room' then
        v_place := coalesce('$' || nullif(n.payload ->> 'stock_code', ''), v_room, 'room saham');
        v_until := to_char((n.payload ->> 'until')::timestamptz at time zone 'Asia/Jakarta', 'DD/MM HH24:MI');
        if n.payload ->> 'state' = 'muted' then
          v_title := jsonb_build_object('id', format('Anda dibisukan moderator di %s', v_place),
                                        'en', format('A moderator muted you in %s', v_place));
          v_body := case when v_until is null then '{"id": "", "en": ""}'::jsonb
            else jsonb_build_object('id', format('Anda bisa mengirim pesan lagi setelah %s WIB', v_until),
                                    'en', format('You can send messages again after %s WIB', v_until)) end;
        else
          v_title := jsonb_build_object('id', format('Bisu Anda di %s dicabut', v_place),
                                        'en', format('Your mute in %s was lifted', v_place));
          v_body := '{"id": "Anda bisa mengirim pesan lagi di room ini", "en": "You can send messages in this room again"}'::jsonb;
        end if;
      else
        v_what_id := case n.payload ->> 'target_type' when 'post' then 'Postingan' when 'comment' then 'Komentar' else 'Pesan' end;
        v_what_en := case n.payload ->> 'target_type' when 'post' then 'post' when 'comment' then 'comment' else 'message' end;
        v_title := case when n.payload ->> 'state' = 'removed'
          then jsonb_build_object('id', v_what_id || ' Anda dihapus moderator',
                                  'en', format('Your %s was removed by a moderator', v_what_en))
          else jsonb_build_object('id', v_what_id || ' Anda disembunyikan moderator',
                                  'en', format('Your %s was hidden by a moderator', v_what_en)) end;
        v_body := case when coalesce((n.payload ->> 'appealable')::boolean, false)
          then '{"id": "Ketuk untuk melihat detail dan mengajukan banding", "en": "Tap to see details and appeal"}'::jsonb
          else '{"id": "Ketuk untuk melihat detail", "en": "Tap to see details"}'::jsonb end;
      end if;
    else
      v_title := case when jsonb_typeof(n.payload -> 'title') = 'object' then n.payload -> 'title'
                      else coalesce(to_jsonb(nullif(btrim(coalesce(n.payload ->> 'title', '')), '')),
                                    '{"id": "Notifikasi baru", "en": "New notification"}'::jsonb) end;
      v_body := case when jsonb_typeof(n.payload -> 'body') = 'object' then n.payload -> 'body'
                     else coalesce(to_jsonb(n.payload ->> 'body'), v_body) end;
  end case;

  return private.push_enqueue(
    n.user_id, n.type, v_title, v_body,
    (select coalesce(jsonb_object_agg(e.key, e.value), '{}') from jsonb_each(n.payload) e
      where e.key not in ('title', 'body', 'snippet', 'excerpt'))
      || jsonb_build_object('source', 'rendezvous_community', 'type', n.type, 'notification_id', n.id,
                            'actor_id', n.actor_id, 'actor_username', v_username),
    jsonb_build_object(
      'collapse_key', n.group_key,
      'priority', case when n.type in ('like', 'follow', 'followed_post', 'watchlist_digest') then 'normal' else 'high' end,
      'ref', case when n.payload ? 'campaign_id' then 'campaign:' || (n.payload ->> 'campaign_id') end,
      'ttl_seconds', case when n.type = 'price_alert' then 3600 end));
end;
$$;

create or replace function private.price_alerts_maintenance()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  c         jsonb := private.price_alerts_config();
  v_expired integer;
  v_purged  integer;
begin
  update private.price_alerts
     set status = 'expired', updated_at = now()
   where status = 'active' and expires_at <= now();
  get diagnostics v_expired = row_count;
  delete from private.price_alerts
   where status <> 'active' and updated_at < now() - make_interval(days => (c ->> 'retention_days')::integer);
  get diagnostics v_purged = row_count;
  delete from private.market_quote_daily where day < current_date - 400;
  delete from private.market_quotes where trade_date < current_date - 30;
  return jsonb_build_object('expired', v_expired, 'purged', v_purged);
end;
$$;

create or replace function private.price_alerts_forget()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.deleted_at is not null and old.deleted_at is null then
    delete from private.price_alerts where user_id = new.id;
  end if;
  return null;
end;
$$;

create trigger profiles_72_price_alerts_forget
  after update of deleted_at on public.profiles
  for each row execute function private.price_alerts_forget();

create or replace function public.export_my_data()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  perform private.consume_rate_limit(v_uid, 'data_export');
  perform private.log_personal_data_access(v_uid, 'self_export', '{all}');

  return jsonb_build_object(
    'exported_at', now(),
    'profile', (select to_jsonb(p) - 'olt_user_id' from public.profiles p where p.id = v_uid),
    'email', (select up.email from private.user_private up where up.user_id = v_uid),
    'posts', coalesce((select jsonb_agg(jsonb_build_object(
        'id', id, 'body', body, 'sentiment', sentiment, 'attachments', attachments,
        'comment_audience', comment_audience, 'created_at', created_at, 'edited_at', edited_at) order by created_at)
      from public.posts where author_id = v_uid and deleted_at is null), '[]'::jsonb),
    'polls', coalesce((select jsonb_agg(jsonb_build_object(
        'post_id', pl.post_id, 'ends_at', pl.ends_at,
        'options', (select jsonb_agg(o.label order by o.position)
                    from public.post_poll_options o where o.post_id = pl.post_id))
        order by pl.created_at)
      from public.post_polls pl join public.posts p on p.id = pl.post_id
      where p.author_id = v_uid and p.deleted_at is null), '[]'::jsonb),
    'poll_votes', coalesce((select jsonb_agg(jsonb_build_object(
        'post_id', v.post_id, 'option', o.label, 'created_at', v.created_at) order by v.created_at)
      from public.post_poll_votes v join public.post_poll_options o on o.id = v.option_id
      where v.user_id = v_uid), '[]'::jsonb),
    'comments', coalesce((select jsonb_agg(jsonb_build_object(
        'id', id, 'post_id', post_id, 'parent_id', parent_id, 'body', body, 'created_at', created_at)
        order by created_at)
      from public.comments where author_id = v_uid and deleted_at is null), '[]'::jsonb),
    'messages', coalesce((select jsonb_agg(jsonb_build_object(
        'id', id, 'room_id', room_id, 'body', body, 'attachments', attachments, 'created_at', created_at)
        order by created_at)
      from public.messages where sender_id = v_uid and deleted_at is null), '[]'::jsonb),
    'reactions', coalesce((select jsonb_agg(to_jsonb(r) - 'user_id') from public.reactions r
      where r.user_id = v_uid), '[]'::jsonb),
    'message_reactions', coalesce((select jsonb_agg(jsonb_build_object(
        'message_id', mr.message_id, 'emoji', mr.emoji, 'created_at', mr.created_at) order by mr.created_at)
      from public.message_reactions mr where mr.user_id = v_uid), '[]'::jsonb),
    'bookmarks', coalesce((select jsonb_agg(jsonb_build_object('post_id', b.post_id, 'created_at', b.created_at)
                                            order by b.created_at)
      from public.bookmarks b where b.user_id = v_uid), '[]'::jsonb),
    'following', coalesce((select jsonb_agg(f.following_id) from public.follows f
      where f.follower_id = v_uid), '[]'::jsonb),
    'blocked', coalesce((select jsonb_agg(b.blocked_id) from public.blocks b
      where b.blocker_id = v_uid), '[]'::jsonb),
    'muted_users', coalesce((select jsonb_agg(m.muted_id) from public.mutes m
      where m.muter_id = v_uid), '[]'::jsonb),
    'muted_keywords', coalesce((select jsonb_agg(k.keyword) from public.muted_keywords k
      where k.user_id = v_uid), '[]'::jsonb),
    'muted_stocks', coalesce((select jsonb_agg(s.stock_code) from public.muted_stocks s
      where s.user_id = v_uid), '[]'::jsonb),
    'watchlist', coalesce((select jsonb_agg(w.stock_code) from public.stock_watchers w
      where w.user_id = v_uid), '[]'::jsonb),
    'reports_made', coalesce((select jsonb_agg(jsonb_build_object(
        'target_type', target_type, 'target_id', target_id, 'reason', reason,
        'status', status, 'created_at', created_at))
      from public.reports where reporter_id = v_uid), '[]'::jsonb),
    'consents', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', d.kind, 'version', d.version, 'title', d.title, 'accepted_at', c.accepted_at)
        order by c.accepted_at)
      from public.user_consents c join public.legal_documents d on d.id = c.document_id
      where c.user_id = v_uid), '[]'::jsonb),
    'sanctions', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', kind, 'category', category, 'reason', reason, 'starts_at', starts_at, 'ends_at', ends_at))
      from private.user_sanctions where user_id = v_uid), '[]'::jsonb),
    'support_tickets', coalesce((select jsonb_agg(jsonb_build_object(
        'ticket_number', t.ticket_number, 'topic', t.topic, 'status', t.status, 'created_at', t.created_at,
        'closed_at', t.closed_at, 'rating', t.rating, 'rating_comment', t.rating_comment)
        order by t.created_at)
      from cs.tickets t where t.customer_id = v_uid), '[]'::jsonb),
    'push_devices', coalesce((select jsonb_agg(jsonb_build_object(
        'platform', d.platform, 'locale', d.locale, 'app_version', d.app_version,
        'created_at', d.created_at, 'last_seen_at', d.last_seen_at) order by d.created_at)
      from private.push_devices d where d.user_id = v_uid), '[]'::jsonb),
    'notification_preferences', private.notification_prefs_view(v_uid),
    'dm_policy', private.dm_policy(v_uid),
    'mention_policy', private.mention_policy(v_uid),
    'comment_audience', private.comment_default_audience(v_uid)::text,
    'comments_all_off', private.comments_all_off(v_uid),
    'linked_accounts', private.export_optional('linked_accounts', v_uid),
    'appeals', private.export_optional('appeals', v_uid),
    'analytics_events', coalesce((select jsonb_agg(jsonb_build_object(
        'event', e.event, 'created_at', e.created_at, 'platform', e.platform, 'app_version', e.app_version,
        'props', e.props) order by e.created_at desc)
      from (select * from private.analytics_events a where a.user_id = v_uid order by a.created_at desc limit 5000) e),
      '[]'::jsonb),
    'post_drafts', coalesce((select jsonb_agg(private.post_draft_view(d) order by d.updated_at desc)
      from public.post_drafts d where d.user_id = v_uid), '[]'::jsonb),
    'notification_events', coalesce((select jsonb_agg(jsonb_build_object(
        'event', e.event, 'source_type', e.source_type, 'source_id', e.source_id,
        'notification_id', e.notification_id, 'created_at', e.created_at) order by e.created_at desc)
      from (select * from private.notification_events ne where ne.user_id = v_uid
            order by ne.created_at desc limit 5000) e), '[]'::jsonb),
    'trade_share', private.trade_share_export_user(v_uid),
    'price_alerts', coalesce((select jsonb_agg(jsonb_build_object(
        'stock_code', a.stock_code, 'kind', a.kind, 'target_price', a.target_price, 'percent', a.percent,
        'direction', a.direction, 'ref_price', a.ref_price, 'note', a.note, 'status', a.status,
        'created_at', a.created_at, 'expires_at', a.expires_at, 'triggered_at', a.triggered_at,
        'triggered_price', a.triggered_price) order by a.created_at)
      from private.price_alerts a where a.user_id = v_uid), '[]'::jsonb)
  );
end;
$$;

create or replace function cs.check_price_alerts_config(p_config jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v        jsonb := private.price_alerts_defaults() || coalesce(p_config, '{}');
  v_expiry jsonb;
  v_excl   jsonb;
begin
  if jsonb_typeof(v -> 'enabled') <> 'boolean' then
    perform private.api_error(400, 'invalid_price_alerts_config', 'enabled harus true atau false');
  end if;
  if jsonb_typeof(v -> 'max_active') <> 'number' or (v ->> 'max_active')::numeric not between 1 and 100
     or (v ->> 'max_active')::numeric <> trunc((v ->> 'max_active')::numeric) then
    perform private.api_error(400, 'invalid_price_alerts_config', 'Batas alert aktif harus 1 sampai 100');
  end if;
  if jsonb_typeof(v -> 'max_per_stock') <> 'number' or (v ->> 'max_per_stock')::numeric not between 1 and 20
     or (v ->> 'max_per_stock')::numeric <> trunc((v ->> 'max_per_stock')::numeric)
     or (v ->> 'max_per_stock')::numeric > (v ->> 'max_active')::numeric then
    perform private.api_error(400, 'invalid_price_alerts_config',
      'Batas alert per saham harus 1 sampai 20 dan tidak lebih dari batas alert aktif');
  end if;
  if jsonb_typeof(v -> 'max_stocks') <> 'number' or (v ->> 'max_stocks')::numeric not between 1 and 50
     or (v ->> 'max_stocks')::numeric <> trunc((v ->> 'max_stocks')::numeric)
     or (v ->> 'max_stocks')::numeric > (v ->> 'max_active')::numeric then
    perform private.api_error(400, 'invalid_price_alerts_config',
      'Batas saham berbeda harus 1 sampai 50 dan tidak lebih dari batas alert aktif');
  end if;
  if jsonb_typeof(v -> 'expiry_days') <> 'array' or jsonb_array_length(v -> 'expiry_days') not between 1 and 4
     or exists (select 1 from jsonb_array_elements(v -> 'expiry_days') e
                where jsonb_typeof(e) <> 'number' or e::text::numeric not in (7, 30, 90, 180)) then
    perform private.api_error(400, 'invalid_price_alerts_config', 'Masa berlaku hanya boleh 7, 30, 90, atau 180 hari');
  end if;
  select jsonb_agg(distinct e::text::integer order by e::text::integer) into v_expiry
  from jsonb_array_elements(v -> 'expiry_days') e;
  if jsonb_typeof(v -> 'stale_minutes') <> 'number' or (v ->> 'stale_minutes')::numeric not between 1 and 15
     or (v ->> 'stale_minutes')::numeric <> trunc((v ->> 'stale_minutes')::numeric) then
    perform private.api_error(400, 'invalid_price_alerts_config', 'Batas data basi harus 1 sampai 15 menit');
  end if;
  if jsonb_typeof(v -> 'retention_days') <> 'number' or (v ->> 'retention_days')::numeric not between 30 and 365
     or (v ->> 'retention_days')::numeric <> trunc((v ->> 'retention_days')::numeric) then
    perform private.api_error(400, 'invalid_price_alerts_config', 'Retensi riwayat harus 30 sampai 365 hari');
  end if;
  if jsonb_typeof(v -> 'excluded') <> 'array' or jsonb_array_length(v -> 'excluded') > 500
     or exists (select 1 from jsonb_array_elements(v -> 'excluded') e
                where jsonb_typeof(e) <> 'string' or upper(btrim(e #>> '{}')) !~ '^[A-Z][A-Z0-9]{1,11}$') then
    perform private.api_error(400, 'invalid_price_alerts_config', 'Daftar saham dikecualikan berisi kode tidak valid (maks. 500)');
  end if;
  select coalesce(jsonb_agg(distinct upper(btrim(e #>> '{}'))), '[]') into v_excl from jsonb_array_elements(v -> 'excluded') e;
  return jsonb_build_object(
    'enabled', (v ->> 'enabled')::boolean,
    'max_active', (v ->> 'max_active')::integer,
    'max_per_stock', (v ->> 'max_per_stock')::integer,
    'max_stocks', (v ->> 'max_stocks')::integer,
    'expiry_days', v_expiry,
    'stale_minutes', (v ->> 'stale_minutes')::integer,
    'retention_days', (v ->> 'retention_days')::integer,
    'excluded', v_excl);
end;
$$;

create or replace function cs_api.price_alerts_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me    uuid := cs.require_ideas_moderator();
  v_today date := (now() at time zone 'Asia/Jakarta')::date;
  v_start timestamptz := (now() at time zone 'Asia/Jakarta')::date::timestamp at time zone 'Asia/Jakarta';
  s       private.market_quote_state;
begin
  select * into s from private.market_quote_state where singleton;
  return jsonb_build_object(
    'config', private.price_alerts_config(),
    'can_configure', cs.has_role('{cs_super_admin}'),
    'data', jsonb_build_object(
      'last_batch_at', s.last_batch_at,
      'last_as_of', s.last_as_of,
      'market_open', cs.is_market_hours(now()),
      'stale', exists (select 1 from private.health_checks_market_quotes()),
      'stocks_today', (select count(*) from private.market_quotes m where m.trade_date = v_today),
      'today', (select coalesce(jsonb_object_agg(d.metric, d.count), '{}') from private.market_quote_daily d
                where d.day = v_today)),
    'counts', jsonb_build_object(
      'active', (select count(*) from private.price_alerts a where a.status = 'active' and a.expires_at > now()),
      'users', (select count(distinct a.user_id) from private.price_alerts a where a.status = 'active' and a.expires_at > now()),
      'stocks', (select count(distinct a.stock_code) from private.price_alerts a
                 where a.status = 'active' and a.expires_at > now()),
      'triggered_today', (select count(*) from private.price_alerts a where a.triggered_at >= v_start),
      'triggered_7d', (select count(*) from private.price_alerts a where a.triggered_at > now() - interval '7 days'),
      'expired_7d', (select count(*) from private.price_alerts a
                     where (a.status = 'expired' and a.updated_at > now() - interval '7 days')
                        or (a.status = 'active' and a.expires_at <= now())),
      'void_7d', (select count(*) from private.price_alerts a
                  where a.status = 'void' and a.updated_at > now() - interval '7 days')),
    'kinds', (select coalesce(jsonb_object_agg(k.kind, k.n), '{}') from (
                select a.kind, count(*) as n from private.price_alerts a
                where a.status = 'active' and a.expires_at > now()
                group by a.kind) k),
    'top_stocks', (select coalesce(jsonb_agg(jsonb_build_object('code', t.stock_code, 'alerts', t.alerts,
                                                                'users', t.users) order by t.alerts desc, t.stock_code), '[]')
                   from (select a.stock_code, count(*) as alerts, count(distinct a.user_id) as users
                         from private.price_alerts a
                         where a.status = 'active' and a.expires_at > now()
                         group by a.stock_code
                         order by count(*) desc, a.stock_code
                         limit 10) t));
end;
$$;

create or replace function cs_api.admin_save_price_alerts_config(p_config jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  uuid := cs.require_agent('{cs_super_admin}');
  v_old jsonb := private.price_alerts_config();
  v_new jsonb := cs.check_price_alerts_config(p_config);
begin
  if v_new is distinct from v_old then
    perform cs.set_setting('price_alerts.config', v_new, v_me);
    perform cs.audit('setting.price_alerts', null, null, jsonb_build_object('before', v_old, 'after', v_new));
  end if;
  return cs_api.price_alerts_overview();
end;
$$;

select cron.schedule('price-alerts-maintenance', '*/5 * * * *', $$select private.price_alerts_maintenance()$$);

revoke execute on function private.price_alerts_defaults() from public;
revoke execute on function private.price_alerts_config() from public;
revoke execute on function private.price_alert_default_expiry(jsonb) from public;
revoke execute on function private.price_alert_num(numeric, text) from public;
revoke execute on function private.price_alert_pct(numeric, text) from public;
revoke execute on function private.price_alert_time(timestamptz, text) from public;
revoke execute on function private.price_alert_quote(text) from public;
revoke execute on function private.price_alert_view(private.price_alerts) from public;
revoke execute on function private.price_alert_save(uuid, uuid, jsonb) from public;
revoke execute on function private.price_alert_message(private.price_alerts) from public;
revoke execute on function private.price_alert_notify(uuid[]) from public;
revoke execute on function private.price_alerts_process(text[]) from public;
revoke execute on function private.market_quote_count(date, text, bigint) from public;
revoke execute on function private.health_checks_market_quotes() from public;
revoke execute on function private.price_alerts_maintenance() from public;
revoke execute on function private.price_alerts_forget() from public;
revoke execute on function public.price_alert_config() from public, anon;
revoke execute on function public.price_alert_quote(text) from public, anon;
revoke execute on function public.create_price_alert(jsonb) from public, anon;
revoke execute on function public.update_price_alert(uuid, jsonb) from public, anon;
revoke execute on function public.delete_price_alert(uuid) from public, anon;
revoke execute on function public.my_price_alerts(text, text, text, integer) from public, anon;
revoke execute on function public.integration_market_quotes(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function cs.check_price_alerts_config(jsonb) from public;
revoke execute on function cs_api.price_alerts_overview() from public;
revoke execute on function cs_api.admin_save_price_alerts_config(jsonb) from public;

grant execute on function public.price_alert_config() to authenticated;
grant execute on function public.price_alert_quote(text) to authenticated;
grant execute on function public.create_price_alert(jsonb) to authenticated;
grant execute on function public.update_price_alert(uuid, jsonb) to authenticated;
grant execute on function public.delete_price_alert(uuid) to authenticated;
grant execute on function public.my_price_alerts(text, text, text, integer) to authenticated;
grant execute on function public.integration_market_quotes(uuid, jsonb, text) to service_role;
grant execute on function cs_api.price_alerts_overview() to authenticated;
grant execute on function cs_api.admin_save_price_alerts_config(jsonb) to authenticated;
