insert into cs.cs_settings (key, value, description) values
  ('market.sessions',
   '{"1": [["09:00", "12:00"], ["13:30", "15:50"]], "2": [["09:00", "12:00"], ["13:30", "15:50"]],
     "3": [["09:00", "12:00"], ["13:30", "15:50"]], "4": [["09:00", "12:00"], ["13:30", "15:50"]],
     "5": [["09:00", "11:30"], ["14:00", "15:50"]], "6": [], "7": []}',
   'Sesi perdagangan bursa (WIB) per hari, untuk memantau data harga dan order dari OLT; di luar sesi dan saat libur tidak ada peringatan')
on conflict (key) do nothing;

create or replace function cs.admin_editable(p_key text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_key in ('assignment.mode', 'ticket.auto_release_offline_minutes', 'ticket.auto_close_days', 'service.hours',
                   'alerts.unclaimed_minutes', 'alerts.p1_unclaimed_minutes', 'community.four_eyes',
                   'accounts.max_per_customer', 'ticket.reminder_hours', 'guest.enabled',
                   'notifications.watchlist_digest_time', 'banners.notice_four_eyes',
                   'security.mfa_required_roles', 'security.login_max_failures', 'security.login_lock_minutes',
                   'market.sessions')
      or p_key like 'messages.%';
$$;

create or replace function cs.check_market_setting(p_key text, p_value jsonb)
returns void
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_day      text;
  v_sessions jsonb;
  v_session  jsonb;
  v_prev     text;
begin
  if p_key <> 'market.sessions' then
    return;
  end if;
  if jsonb_typeof(p_value) <> 'object'
     or (select count(*) from jsonb_object_keys(p_value) k where k in ('1', '2', '3', '4', '5', '6', '7')) <> 7
     or (select count(*) from jsonb_object_keys(p_value)) <> 7 then
    perform private.api_error(400, 'invalid_setting', 'Sesi perdagangan harus diisi untuk ketujuh hari');
  end if;
  for v_day in select k from jsonb_object_keys(p_value) k loop
    v_sessions := p_value -> v_day;
    if jsonb_typeof(v_sessions) <> 'array' or jsonb_array_length(v_sessions) > 3 then
      perform private.api_error(400, 'invalid_setting', 'Paling banyak 3 sesi perdagangan per hari');
    end if;
    v_prev := null;
    for v_session in select e from jsonb_array_elements(v_sessions) e loop
      if jsonb_typeof(v_session) <> 'array' or jsonb_array_length(v_session) <> 2
         or jsonb_typeof(v_session -> 0) <> 'string' or jsonb_typeof(v_session -> 1) <> 'string'
         or (v_session ->> 0) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
         or (v_session ->> 1) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
         or (v_session ->> 0) >= (v_session ->> 1) then
        perform private.api_error(400, 'invalid_setting', 'Jam sesi perdagangan harus HH:MM dan jam mulai sebelum jam selesai');
      end if;
      if v_prev is not null and (v_session ->> 0) < v_prev then
        perform private.api_error(400, 'invalid_setting', 'Sesi perdagangan harus berurutan dan tidak boleh bertumpuk');
      end if;
      v_prev := v_session ->> 1;
    end loop;
  end loop;
end;
$$;

create or replace function cs_api.admin_set_setting(p_key text, p_value jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  uuid := cs.require_agent('{cs_super_admin}');
  v_old jsonb := (select s.value from cs.cs_settings s where s.key = p_key);
begin
  if v_old is null or not cs.admin_editable(p_key) then
    perform private.api_error(403, 'setting_locked', 'Pengaturan ini tidak bisa diubah dari console');
  end if;
  if p_key like 'nasabah.%' then
    perform cs.check_integration_setting(p_key, p_value);
  elsif p_key like 'security.%' then
    perform cs.check_security_setting(p_key, p_value);
  elsif p_key like 'market.%' then
    perform cs.check_market_setting(p_key, p_value);
  else
    perform cs.check_setting_value(p_key, p_value, v_old);
  end if;
  perform cs.set_setting(p_key, p_value, v_me);
  perform cs.audit('setting.update', null, null, jsonb_build_object('key', p_key));
  return (select jsonb_build_object('key', s.key, 'value', s.value, 'version', s.version, 'updated_at', s.updated_at)
          from cs.cs_settings s where s.key = p_key);
end;
$$;

create or replace function cs.market_sessions(p_day date)
returns table (opens_at timestamptz, closes_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  with day_value as (
    select cs.setting('market.sessions') -> extract(isodow from p_day)::integer::text as v)
  select (p_day + (e ->> 0)::time) at time zone 'Asia/Jakarta',
         (p_day + (e ->> 1)::time) at time zone 'Asia/Jakarta'
  from day_value d
  cross join lateral jsonb_array_elements(case when jsonb_typeof(d.v) = 'array' then d.v else '[]'::jsonb end) e
  where not exists (select 1 from cs.holidays h where h.day = p_day)
  order by 1;
$$;

create or replace function cs.market_session_at(p_at timestamptz)
returns table (opens_at timestamptz, closes_at timestamptz)
language sql
stable
set search_path = ''
as $$
  select s.opens_at, s.closes_at
  from cs.market_sessions(cs.local_date(p_at)) s
  where p_at >= s.opens_at and p_at < s.closes_at
  limit 1;
$$;

create or replace function cs.is_trading_session(p_at timestamptz)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from cs.market_session_at(p_at));
$$;

create or replace function cs.market_feed_overdue(p_last timestamptz, p_minutes integer, p_at timestamptz)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from cs.market_session_at(p_at) s
    where greatest(coalesce(p_last, '-infinity'::timestamptz), s.opens_at) < p_at - make_interval(mins => p_minutes));
$$;

create or replace function cs.market_status(p_at timestamptz)
returns jsonb
language sql
stable
set search_path = ''
as $$
  with today as (select * from cs.market_sessions(cs.local_date(p_at))),
  current_session as (select * from today t where p_at >= t.opens_at and p_at < t.closes_at limit 1)
  select jsonb_build_object(
    'state', case
               when exists (select 1 from current_session) then 'open'
               when exists (select 1 from today t where t.closes_at <= p_at)
                    and exists (select 1 from today t where t.opens_at > p_at) then 'break'
               else 'closed'
             end,
    'closes_at', (select c.closes_at from current_session c),
    'next_open_at', (select min(s.opens_at)
                     from generate_series(0, 31) i
                     cross join lateral cs.market_sessions(cs.local_date(p_at) + i) s
                     where s.opens_at > p_at));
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
  where s.singleton and (x.c ->> 'enabled')::boolean
    and cs.market_feed_overdue(s.last_batch_at, (x.c ->> 'stale_minutes')::integer, now());
$$;

create or replace function private.health_checks_trade_ingest()
returns table (key text, severity text, title text, detail text)
language sql
stable
security definer
set search_path = ''
as $$
  with st as (select * from private.trade_ingest_state where singleton),
  active as (
    select private.trade_share_enabled()
           and exists (select 1 from private.trade_sharer_accounts a
                         join private.trade_sharers s on s.profile_id = a.profile_id and s.status = 'active'
                        where a.state = 'active') as is_on),
  today as (
    select coalesce(sum(d.count) filter (where d.metric = 'events'), 0) as total,
           coalesce(sum(d.count) filter (where d.metric = 'invalid'), 0) as invalid,
           coalesce(sum(d.count) filter (where d.metric = 'not_shared'), 0) as not_shared
    from private.trade_ingest_daily d
    where d.day = (now() at time zone 'Asia/Jakarta')::date)
  select 'trade_ingest:no_sync', 'warning', 'OLT tidak menyinkronkan daftar trader',
         format('Sinkron terakhir %s', coalesce(to_char((select last_sync_at from st) at time zone 'Asia/Jakarta',
                                                       'YYYY-MM-DD HH24:MI:SS'), 'belum pernah'))
  where (select is_on from active)
    and cs.market_feed_overdue((select last_sync_at from st),
                               private.setting_num('health.trade_ingest_sync_minutes', 10)::integer, now())
  union all
  select 'trade_ingest:invalid', 'warning', 'Banyak event trade dari OLT ditolak',
         format('%s dari %s event hari ini tidak valid', t.invalid, t.total)
  from today t
  where private.trade_share_enabled() and t.invalid > 50 and t.invalid > 0.01 * t.total
  union all
  select 'trade_ingest:unfiltered', 'warning', 'OLT mengirim order nasabah yang bukan trader',
         format('%s dari %s event hari ini dibuang karena nasabahnya tidak ikut Berbagi Trade', t.not_shared, t.total)
  from today t
  where private.trade_share_enabled() and t.not_shared > 1000 and t.not_shared > 0.5 * t.total;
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
  v_market jsonb := cs.market_status(now());
  s       private.market_quote_state;
begin
  select * into s from private.market_quote_state where singleton;
  return jsonb_build_object(
    'config', private.price_alerts_config(),
    'can_configure', cs.has_role('{cs_super_admin}'),
    'data', jsonb_build_object(
      'last_batch_at', s.last_batch_at,
      'last_as_of', s.last_as_of,
      'market_open', v_market ->> 'state' = 'open',
      'market', v_market,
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

revoke execute on function cs.admin_editable(text) from public;
revoke execute on function cs.check_market_setting(text, jsonb) from public;
revoke execute on function cs_api.admin_set_setting(text, jsonb) from public;
revoke execute on function cs.market_sessions(date) from public;
revoke execute on function cs.market_session_at(timestamptz) from public;
revoke execute on function cs.is_trading_session(timestamptz) from public;
revoke execute on function cs.market_feed_overdue(timestamptz, integer, timestamptz) from public;
revoke execute on function cs.market_status(timestamptz) from public;
revoke execute on function private.health_checks_market_quotes() from public;
revoke execute on function private.health_checks_trade_ingest() from public;
revoke execute on function cs_api.price_alerts_overview() from public;

grant execute on function cs_api.admin_set_setting(text, jsonb) to authenticated;
grant execute on function cs_api.price_alerts_overview() to authenticated;
