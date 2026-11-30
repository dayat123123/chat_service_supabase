delete from cs.cs_settings
 where key in ('trade_notify.enabled', 'health.trade_relay_stale_seconds', 'health.trade_relay_silent_minutes');

insert into cs.cs_settings (key, value, description) values
  ('health.trade_ingest_sync_minutes', '10',
   'OLT dianggap berhenti menyinkronkan daftar trader bila tidak memanggil API selama sekian menit di jam bursa')
on conflict (key) do nothing;

alter table private.integration_keys drop constraint integration_keys_scopes_check;
alter table private.integration_keys add constraint integration_keys_scopes_check
  check (cardinality(scopes) between 1 and 7
         and scopes <@ array['notify', 'bot_post', 'notify_broadcast', 'health_read', 'research', 'market_data',
                             'order_events']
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
     or not v_scopes <@ array['notify', 'bot_post', 'notify_broadcast', 'health_read', 'research', 'market_data',
                              'order_events'] then
    perform private.api_error(400, 'invalid_scopes',
      'Pilih izin notify, notify_broadcast, bot_post, health_read, research, market_data, order_events, atau gabungannya');
  end if;
  if 'notify_broadcast' = any (v_scopes) and not 'notify' = any (v_scopes) then
    perform private.api_error(400, 'invalid_scopes', 'Izin notify_broadcast harus disertai izin notify');
  end if;
  return v_scopes;
end;
$$;

create table private.trade_ingest_state (
  singleton        boolean primary key default true check (singleton),
  accounts_version bigint not null default 1,
  last_sync_at     timestamptz,
  last_sync_key    uuid,
  last_batch_at    timestamptz,
  last_batch_key   uuid
);
insert into private.trade_ingest_state (singleton, accounts_version)
select true, coalesce((select c.accounts_version + 1 from private.trade_relay_config c where c.singleton), 1);
alter table private.trade_ingest_state enable row level security;
revoke all on private.trade_ingest_state from public, anon, authenticated;

create table private.trade_order_events (
  id            bigint generated always as identity primary key,
  order_ref     text not null references private.trade_orders (order_ref) on delete cascade,
  status        text not null check (status in ('rejected', 'open', 'matched', 'amending', 'withdrawing', 'withdrawn',
                                                'amended')),
  order_price   integer,
  order_shares  bigint,
  remain_shares bigint,
  traded_shares bigint,
  result        text not null check (result in ('accepted', 'ignored')),
  occurred_at   timestamptz,
  received_at   timestamptz not null default now()
);
create index trade_order_events_order_idx on private.trade_order_events (order_ref, id);
alter table private.trade_order_events enable row level security;
revoke all on private.trade_order_events from public, anon, authenticated;

alter table private.trade_relay_daily rename to trade_ingest_daily;
alter index private.trade_relay_daily_pkey rename to trade_ingest_daily_pkey;

update cs.agents set trade_permissions = array_remove(trade_permissions, 'trade_relay.operate')
 where 'trade_relay.operate' = any (trade_permissions);
alter table cs.agents drop constraint agents_trade_permissions_check;
alter table cs.agents add constraint agents_trade_permissions_check
  check (trade_permissions <@ array['trade_share.manage', 'trade_share.review']);

create or replace function cs.trade_permission_codes()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['trade_share.manage', 'trade_share.review'];
$$;

drop trigger account_links_trade_relay_insert on private.account_links;
drop trigger account_links_trade_relay_delete on private.account_links;
drop trigger trade_sharer_accounts_relay on private.trade_sharer_accounts;
drop trigger trade_sharers_relay on private.trade_sharers;
drop trigger cs_settings_trade_relay on cs.cs_settings;

create or replace function private.order_accounts_bump()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'cs_settings' then
    if not exists (select 1 from new_rows n where n.key in ('trade_share.enabled', 'trade_share.boards')) then
      return null;
    end if;
  end if;
  update private.trade_ingest_state set accounts_version = accounts_version + 1 where singleton;
  return null;
end;
$$;

create trigger trade_sharer_accounts_ingest
  after insert or update or delete on private.trade_sharer_accounts
  for each statement execute function private.order_accounts_bump();
create trigger trade_sharers_ingest
  after insert or delete or update of status on private.trade_sharers
  for each statement execute function private.order_accounts_bump();
create trigger cs_settings_trade_ingest
  after update on cs.cs_settings
  referencing new table as new_rows
  for each statement execute function private.order_accounts_bump();

create or replace function private.trade_ingest_accounts()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when private.trade_share_enabled() then coalesce((
    select jsonb_agg(distinct a.cust_id order by a.cust_id)
    from private.trade_sharer_accounts a
    join private.trade_sharers s on s.profile_id = a.profile_id and s.status = 'active'
    where a.state = 'active'), '[]') else '[]' end;
$$;

create or replace function private.trade_ingest_boards()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(cs.setting('trade_share.boards'), '["RG"]');
$$;

create or replace function public.integration_order_accounts(p_key_id uuid, p_known_version bigint default null,
                                                             p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  k private.integration_keys := private.integration_key_for(p_key_id, 'order_events', p_ip);
  s private.trade_ingest_state;
begin
  update private.trade_ingest_state set last_sync_at = now(), last_sync_key = k.id
   where singleton
  returning * into s;
  if p_known_version is not distinct from s.accounts_version then
    return jsonb_build_object('version', s.accounts_version, 'changed', false);
  end if;
  return jsonb_build_object(
    'version', s.accounts_version,
    'changed', true,
    'enabled', private.trade_share_enabled(),
    'boards', private.trade_ingest_boards(),
    'accounts', private.trade_ingest_accounts());
end;
$$;

alter function private.trade_relay_event_error(jsonb) rename to trade_event_error;

create or replace function private.trade_hash(p_parts text[])
returns text
language sql
immutable
set search_path = ''
as $$
  select encode(sha256(convert_to(array_to_string(array(select coalesce(x, '') from unnest(p_parts) x), '|'), 'UTF8')),
                'hex');
$$;

create or replace function private.trade_event_normalize(e jsonb)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  v_type   text;
  v_cust   text;
  v_order  text;
  v_trade  text;
  v_at     timestamptz;
begin
  if jsonb_typeof(e) is distinct from 'object' then
    return jsonb_build_object('error', 'not_object');
  end if;
  v_type := e ->> 'type';
  if v_type is null or v_type not in ('order', 'trade') then
    return jsonb_build_object('error', 'invalid_type');
  end if;
  v_cust := private.integration_cust_id(e -> 'cust_id');
  if v_cust is null then
    return jsonb_build_object('error', 'invalid_cust_id');
  end if;
  v_order := case when jsonb_typeof(e -> 'order_id') in ('string', 'number') then btrim(e ->> 'order_id') end;
  if v_order is null or v_order !~ '^[\x21-\x7e]{1,64}$' then
    return jsonb_build_object('error', 'invalid_order_id');
  end if;
  if v_type = 'order' then
    if jsonb_typeof(e -> 'event_at') is not null and jsonb_typeof(e -> 'event_at') <> 'null' then
      begin
        v_at := (e ->> 'event_at')::timestamptz;
      exception when others then
        v_at := null;
      end;
      if v_at is null
         or e ->> 'event_at' !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})$' then
        return jsonb_build_object('error', 'invalid_event_at');
      end if;
    end if;
    return jsonb_strip_nulls(jsonb_build_object(
      'kind', 'order',
      'cust_id', v_cust,
      'order_ref', private.trade_hash(array['order', v_order, v_cust]),
      'seq', private.trade_hash(array['seq', v_order, e ->> 'status', e ->> 'price', e ->> 'remain_shares',
                                      e ->> 'traded_shares']),
      'status', lower(e ->> 'status'),
      'stock', upper(btrim(e ->> 'stock')),
      'side', lower(e ->> 'side'),
      'board', upper(btrim(e ->> 'board')),
      'order_price', e -> 'price',
      'order_shares', e -> 'order_shares',
      'remain_shares', e -> 'remain_shares',
      'traded_shares', e -> 'traded_shares',
      'order_date', e -> 'order_date',
      'event_at', to_char(v_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')));
  end if;
  v_trade := case when jsonb_typeof(e -> 'trade_id') in ('string', 'number') then btrim(e ->> 'trade_id') end;
  if v_trade is null or v_trade !~ '^[\x21-\x7e]{1,64}$' then
    return jsonb_build_object('error', 'invalid_trade_id');
  end if;
  begin
    v_at := (e ->> 'traded_at')::timestamptz;
  exception when others then
    v_at := null;
  end;
  if v_at is null or e ->> 'traded_at' !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})$' then
    return jsonb_build_object('error', 'invalid_traded_at');
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'kind', 'fill',
    'cust_id', v_cust,
    'order_ref', private.trade_hash(array['order', v_order, v_cust]),
    'key', private.trade_hash(array['trade', to_char(v_at at time zone 'Asia/Jakarta', 'YYYYMMDD'), v_trade, v_cust,
                                    lower(e ->> 'side')]),
    'stock', upper(btrim(e ->> 'stock')),
    'side', lower(e ->> 'side'),
    'board', upper(btrim(e ->> 'board')),
    'traded_at', to_char(v_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'shares', e -> 'shares',
    'price', e -> 'price'));
end;
$$;

create or replace function public.integration_order_events(p_key_id uuid, p_events jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  k         private.integration_keys := private.integration_key_for(p_key_id, 'order_events', p_ip);
  v_share   boolean := private.trade_share_enabled();
  v_boards  text[] := coalesce((select array_agg(b) from jsonb_array_elements_text(private.trade_ingest_boards()) b),
                               '{RG}');
  v_hide    boolean := private.trade_share_bool('trade_share.force_hide_price');
  v_errors  jsonb := '[]';
  v_counts  jsonb := '{}';
  v_metric  text;
  v_total   integer;
  e         jsonb;
  v_index   bigint;
  v_error   text;
  v_result  text;
  v_sp      uuid;
  v_show    boolean;
  v_price   integer;
begin
  if jsonb_typeof(p_events) is distinct from 'array' or jsonb_array_length(p_events) not between 1 and 500 then
    perform private.api_error(400, 'invalid_events', 'events harus array berisi 1 sampai 500 event');
  end if;
  v_total := jsonb_array_length(p_events);
  for e, v_index in select x.value, x.ord - 1 from jsonb_array_elements(p_events) with ordinality as x(value, ord) loop
    e := private.trade_event_normalize(e);
    v_error := coalesce(e ->> 'error', private.trade_event_error(e));
    if v_error is not null then
      v_errors := v_errors || jsonb_build_object('index', v_index, 'error', v_error);
      v_counts := jsonb_set(v_counts, '{invalid}', to_jsonb(coalesce((v_counts ->> 'invalid')::integer, 0) + 1));
      continue;
    end if;
    v_price := case when jsonb_typeof(e -> 'price') = 'number' then (e ->> 'price')::integer
                    when jsonb_typeof(e -> 'order_price') = 'number' then (e ->> 'order_price')::integer end;
    v_sp := null;
    v_show := null;
    if v_share then
      select s.profile_id, s.show_price into v_sp, v_show
      from private.trade_sharer_accounts a
      join private.trade_sharers s on s.profile_id = a.profile_id
      where a.cust_id = e ->> 'cust_id' and a.state = 'active' and s.status = 'active'
      limit 1;
    end if;
    if v_sp is null then
      v_metric := 'not_shared';
    elsif not (e ->> 'board' = any (v_boards)) then
      v_metric := 'board_not_shared';
    elsif exists (select 1 from private.trade_share_excluded_stocks x
                   where x.stock = e ->> 'stock' and (x.until is null or x.until > now())) then
      v_metric := 'stock_excluded';
    else
      if v_hide or not v_show then
        v_price := null;
      end if;
      if e ->> 'kind' = 'order' then
        v_result := private.trade_order_apply(v_sp, e, v_price);
        if v_result in ('accepted', 'ignored') then
          insert into private.trade_order_events (order_ref, status, order_price, order_shares, remain_shares,
                                                  traded_shares, result, occurred_at)
          values (e ->> 'order_ref', e ->> 'status', v_price, (e ->> 'order_shares')::bigint,
                  (e ->> 'remain_shares')::bigint, (e ->> 'traded_shares')::bigint, v_result,
                  (e ->> 'event_at')::timestamptz);
        end if;
      else
        v_result := private.trade_fill_apply(v_sp, e, v_price);
      end if;
      v_metric := v_result;
    end if;
    v_counts := jsonb_set(v_counts, array[v_metric], to_jsonb(coalesce((v_counts ->> v_metric)::integer, 0) + 1));
  end loop;
  update private.trade_ingest_state set last_batch_at = now(), last_batch_key = k.id where singleton;
  insert into private.trade_ingest_daily (day, metric, count)
  select (now() at time zone 'Asia/Jakarta')::date, c.k, c.v
  from (select x.key as k, x.value::bigint as v from jsonb_each_text(v_counts) x
        union all select 'events', v_total
        union all select 'batches', 1) c
  on conflict (day, metric) do update set count = private.trade_ingest_daily.count + excluded.count;
  return jsonb_build_object(
    'received', v_total,
    'accepted', coalesce((v_counts ->> 'accepted')::integer, 0),
    'duplicate', coalesce((v_counts ->> 'duplicate')::integer, 0),
    'ignored', coalesce((v_counts ->> 'ignored')::integer, 0),
    'dropped', coalesce((v_counts ->> 'not_shared')::integer, 0) + coalesce((v_counts ->> 'board_not_shared')::integer, 0)
               + coalesce((v_counts ->> 'stock_excluded')::integer, 0),
    'invalid', coalesce((v_counts ->> 'invalid')::integer, 0),
    'errors', v_errors);
end;
$$;

create or replace function private.trade_ingest_today()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(d.metric, d.count), '{}')
  from private.trade_ingest_daily d
  where d.day = (now() at time zone 'Asia/Jakarta')::date;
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
  where (select is_on from active) and cs.is_market_hours(now())
    and coalesce((select last_sync_at from st), '-infinity'::timestamptz)
        < now() - make_interval(mins => private.setting_num('health.trade_ingest_sync_minutes', 10)::integer)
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
    union all select * from private.health_checks_retention()
  ) c
  where c.key is not null
  order by c.key, case c.severity when 'critical' then 0 else 1 end;
$$;

create or replace function private.trade_share_maintenance()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_days     integer := private.trade_share_int('trade_share.retention_days', 30);
  v_expired  integer;
  v_resumed  integer;
  v_orders   integer;
  v_acts     integer;
  v_flags    integer;
  v_profile  uuid;
begin
  v_expired := private.trade_share_expire_requests();
  v_resumed := private.trade_share_end_suspensions();
  for v_profile in select distinct a.profile_id from private.trade_sharer_accounts a loop
    perform private.trade_share_refresh(v_profile);
  end loop;
  delete from private.trade_orders
   where created_at < now() - make_interval(days => v_days) and report_state <> 'pending';
  get diagnostics v_orders = row_count;
  delete from private.trade_orders where created_at < now() - make_interval(days => v_days + 7);
  delete from private.trade_activities where created_at < now() - make_interval(days => v_days);
  get diagnostics v_acts = row_count;
  delete from private.trade_share_push_caps where day < private.trade_share_local_day() - 2;
  delete from private.trade_ingest_daily where day < current_date - 400;
  delete from private.trade_share_flags where reviewed_at < now() - interval '400 days';
  v_flags := private.trade_share_detect_flags();
  return jsonb_build_object('expired_requests', v_expired, 'ended_suspensions', v_resumed, 'orders_deleted', v_orders,
                            'activities_deleted', v_acts, 'flags', v_flags);
end;
$$;

create or replace function cs_api.trade_share_dashboard()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  uuid := cs.require_trade('{trade_share.review,trade_share.manage}');
  v_day date := private.trade_share_local_day();
  st    private.trade_ingest_state;
begin
  select * into st from private.trade_ingest_state where singleton;
  return jsonb_build_object(
    'enabled', private.trade_share_enabled(),
    'pilot_only', private.trade_share_bool('trade_share.pilot_only'),
    'traders', (select jsonb_object_agg(x.status, x.n) from (select status, count(*) as n from private.trade_sharers
                                                             group by status) x),
    'subscriptions', (select jsonb_build_object(
                        'active', count(*) filter (where status = 'active'),
                        'pending', count(*) filter (where status = 'pending' and expires_at > now()),
                        'muted', count(*) filter (where status = 'active' and muted))
                      from private.trade_subscriptions),
    'activities_today', (select count(*) from private.trade_activities where private.trade_share_local_day(created_at) = v_day),
    'activities_7d', (select count(*) from private.trade_activities where created_at > now() - interval '7 days'),
    'deliveries_today', (select jsonb_build_object('recipients', coalesce(sum(j.recipients), 0),
                                                   'pushed', coalesce(sum(j.pushed), 0),
                                                   'capped', coalesce(sum(j.capped), 0))
                         from private.trade_fanout_jobs j where private.trade_share_local_day(j.created_at) = v_day),
    'pending_orders', (select count(*) from private.trade_orders where report_state = 'pending'),
    'open_flags', (select count(*) from private.trade_share_flags where reviewed_at is null),
    'ingest', jsonb_build_object(
      'accounts', jsonb_array_length(private.trade_ingest_accounts()),
      'accounts_version', st.accounts_version,
      'last_sync_at', st.last_sync_at,
      'last_batch_at', st.last_batch_at,
      'today', private.trade_ingest_today(),
      'health', coalesce((select jsonb_agg(jsonb_build_object('key', h.key, 'severity', h.severity, 'title', h.title,
                                                              'detail', h.detail))
                          from private.health_checks_trade_ingest() h), '[]')),
    'top_traders', coalesce((select jsonb_agg(jsonb_build_object('profile', cs.trade_share_profile_ref(t.trader_id),
                                                                 'subscribers', t.n) order by t.n desc)
                             from (select trader_id, count(*) as n from private.trade_subscriptions
                                    where status = 'active' group by trader_id order by count(*) desc limit 10) t), '[]'));
end;
$$;

create or replace function private.trade_share_export_user(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'trader', (select jsonb_build_object('status', s.status, 'show_price', s.show_price, 'show_lot', s.show_lot,
                                         'delay_minutes', s.delay_minutes, 'subscribe_mode', s.subscribe_mode,
                                         'applied_at', s.applied_at, 'decided_at', s.decided_at,
                                         'accounts', (select coalesce(jsonb_agg(a.cust_id order by a.cust_id), '[]')
                                                        from private.trade_sharer_accounts a where a.profile_id = s.profile_id))
               from private.trade_sharers s where s.profile_id = p_user),
    'history', coalesce((select jsonb_agg(jsonb_build_object('action', e.action, 'from_status', e.from_status,
                                                             'to_status', e.to_status, 'reason', e.reason,
                                                             'created_at', e.created_at) order by e.id)
                         from private.trade_share_events e where e.profile_id = p_user), '[]'),
    'subscriptions', coalesce((select jsonb_agg(jsonb_build_object('trader_id', s.trader_id, 'status', s.status,
                                                                   'muted', s.muted, 'requested_at', s.requested_at,
                                                                   'ended_at', s.ended_at) order by s.requested_at)
                               from private.trade_subscriptions s where s.subscriber_id = p_user), '[]'),
    'activities', coalesce((select jsonb_agg(private.trade_activity_payload(a) order by a.created_at)
                            from private.trade_activities a where a.trader_id = p_user), '[]'),
    'orders', coalesce((select jsonb_agg(jsonb_build_object(
                          'stock', o.stock, 'side', o.side, 'board', o.board, 'order_date', o.order_date,
                          'status', o.status, 'order_price', o.order_price, 'order_shares', o.order_shares,
                          'remain_shares', o.remain_shares, 'traded_shares', greatest(o.traded_shares, o.fill_shares),
                          'created_at', o.created_at,
                          'events', coalesce((select jsonb_agg(jsonb_build_object(
                                                'status', v.status, 'order_price', v.order_price,
                                                'order_shares', v.order_shares, 'remain_shares', v.remain_shares,
                                                'traded_shares', v.traded_shares, 'occurred_at', v.occurred_at,
                                                'received_at', v.received_at) order by v.id)
                                              from private.trade_order_events v where v.order_ref = o.order_ref), '[]'))
                        order by o.created_at)
                       from private.trade_orders o where o.profile_id = p_user), '[]'));
$$;

drop function public.trade_relay_events(text, jsonb);
drop function public.trade_relay_config(text, bigint, bigint);
drop function public.trade_relay_status(text, jsonb);
drop function cs_api.trade_relay_get();
drop function cs_api.trade_relay_update(text, text, integer, text);
drop function cs_api.trade_relay_set_aes(text, text, text, text);
drop function cs_api.trade_relay_clear_aes(text);
drop function cs_api.trade_relay_command(text, text);
drop function cs_api.trade_notify_set_enabled(boolean, text);
drop function cs.trade_relay_view();
drop function private.trade_relay_accounts();
drop function private.trade_relay_secret(uuid);
drop function private.trade_notify_owner(text, text, text, text, text, bigint, integer);
drop function private.trade_relay_bump_accounts();
drop function private.health_checks_trade_relay();

delete from vault.secrets where name in ('trade_relay.aes_key', 'trade_relay.aes_iv');
drop table private.trade_notify_receipts;
drop table private.trade_relay_status;
drop table private.trade_relay_config;

revoke execute on function private.order_accounts_bump() from public;
revoke execute on function private.trade_ingest_accounts() from public;
revoke execute on function private.trade_ingest_boards() from public;
revoke execute on function private.trade_hash(text[]) from public;
revoke execute on function private.trade_event_normalize(jsonb) from public;
revoke execute on function private.trade_ingest_today() from public;
revoke execute on function private.trade_share_export_user(uuid) from public;
revoke execute on function private.health_checks_trade_ingest() from public;
revoke execute on function private.health_current() from public;
revoke execute on function private.trade_share_maintenance() from public;

revoke execute on function public.integration_order_accounts(uuid, bigint, text) from public, anon, authenticated;
grant execute on function public.integration_order_accounts(uuid, bigint, text) to service_role;
revoke execute on function public.integration_order_events(uuid, jsonb, text) from public, anon, authenticated;
grant execute on function public.integration_order_events(uuid, jsonb, text) to service_role;

revoke execute on function cs_api.trade_share_dashboard() from public;
grant execute on function cs_api.trade_share_dashboard() to authenticated;
