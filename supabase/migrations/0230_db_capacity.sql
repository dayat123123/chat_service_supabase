create table private.db_size_daily (
  day            date primary key,
  database_bytes bigint not null,
  captured_at    timestamptz not null default now()
);
alter table private.db_size_daily enable row level security;

create table private.db_table_sizes (
  day         date not null,
  schema_name text not null,
  table_name  text not null,
  total_bytes bigint not null,
  table_bytes bigint not null,
  index_bytes bigint not null,
  est_rows    bigint not null,
  primary key (day, schema_name, table_name)
);
alter table private.db_table_sizes enable row level security;
create index db_table_sizes_table_idx on private.db_table_sizes (schema_name, table_name, day desc);

insert into private.settings (key, value, description) values
  ('health.db_rows_warn', '50000000', 'Perkiraan jumlah baris satu tabel yang memicu peringatan'),
  ('health.db_table_growth_7d_bytes', '5368709120', 'Pertumbuhan satu tabel dalam 7 hari (byte) yang memicu peringatan'),
  ('health.db_growth_7d_ratio', '0.25', 'Pertumbuhan database dalam 7 hari (rasio 0–1) yang memicu peringatan'),
  ('health.db_growth_7d_min_bytes', '2147483648', 'Pertumbuhan database minimal (byte) sebelum rasio 7 hari diperhitungkan'),
  ('health.db_dead_rows_min', '5000000', 'Jumlah baris mati satu tabel yang memicu peringatan autovacuum'),
  ('health.db_dead_ratio', '0.2', 'Porsi baris mati (0–1) yang memicu peringatan autovacuum')
on conflict (key) do nothing;

create or replace function private.db_capacity_thresholds()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'rows_warn', private.setting_num('health.db_rows_warn', 50000000),
    'table_growth_7d_bytes', private.setting_num('health.db_table_growth_7d_bytes', 5368709120),
    'db_growth_7d_ratio', private.setting_num('health.db_growth_7d_ratio', 0.25),
    'db_growth_7d_min_bytes', private.setting_num('health.db_growth_7d_min_bytes', 2147483648),
    'dead_rows_min', private.setting_num('health.db_dead_rows_min', 5000000),
    'dead_ratio', private.setting_num('health.db_dead_ratio', 0.2),
    'keep_tables', 200,
    'keep_days', 400);
$$;

create or replace function private.db_capacity_today()
returns date
language sql
stable
set search_path = ''
as $$
  select (now() at time zone 'Asia/Jakarta')::date;
$$;

create or replace function private.db_capacity_snapshot()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_day   date := private.db_capacity_today();
  v_cfg   jsonb := private.db_capacity_thresholds();
  v_count integer;
begin
  insert into private.db_size_daily (day, database_bytes, captured_at)
  values (v_day, pg_catalog.pg_database_size(current_database()), now())
  on conflict (day) do update set database_bytes = excluded.database_bytes, captured_at = excluded.captured_at;

  delete from private.db_table_sizes where day = v_day;

  with roots as (
    select c.oid, n.nspname, c.relname, c.relkind
    from pg_catalog.pg_class c
    join pg_catalog.pg_namespace n on n.oid = c.relnamespace
    where c.relkind in ('r', 'p', 'm')
      and not c.relispartition
      and n.nspname not in ('pg_catalog', 'information_schema', 'pg_toast')
      and n.nspname not like 'pg\_temp\_%'
      and n.nspname not like 'pg\_toast\_temp\_%'
  ),
  leaves as (
    select r.nspname, r.relname, l.relid
    from roots r
    cross join lateral (
      select t.relid from pg_catalog.pg_partition_tree(r.oid) t where r.relkind = 'p' and t.isleaf
      union all
      select r.oid where r.relkind <> 'p'
    ) l
  ),
  sized as (
    select l.nspname, l.relname,
           sum(pg_catalog.pg_total_relation_size(l.relid))::bigint as total_bytes,
           sum(pg_catalog.pg_table_size(l.relid))::bigint as table_bytes,
           sum(pg_catalog.pg_indexes_size(l.relid))::bigint as index_bytes,
           sum(greatest(c.reltuples, 0))::bigint as est_rows
    from leaves l
    join pg_catalog.pg_class c on c.oid = l.relid
    group by l.nspname, l.relname
  )
  insert into private.db_table_sizes (day, schema_name, table_name, total_bytes, table_bytes, index_bytes, est_rows)
  select v_day, s.nspname, s.relname, s.total_bytes, s.table_bytes, s.index_bytes, s.est_rows
  from sized s
  order by s.total_bytes desc, s.nspname, s.relname
  limit (v_cfg ->> 'keep_tables')::integer;
  get diagnostics v_count = row_count;

  delete from private.db_table_sizes where day < v_day - (v_cfg ->> 'keep_days')::integer;
  delete from private.db_size_daily where day < v_day - (v_cfg ->> 'keep_days')::integer;
  return v_count;
end;
$$;

create or replace function private.db_capacity_tables(p_limit integer)
returns table (
  schema_name text, table_name text, total_bytes bigint, table_bytes bigint, index_bytes bigint, est_rows bigint,
  growth_7d_bytes bigint, growth_30d_bytes bigint, rows_growth_7d bigint, dead_rows bigint, live_rows bigint,
  last_autovacuum timestamptz, last_autoanalyze timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  with latest as (select max(day) as day from private.db_table_sizes),
  cur as (
    select s.* from private.db_table_sizes s, latest where s.day = latest.day
    order by s.total_bytes desc, s.schema_name, s.table_name
    limit greatest(coalesce(p_limit, 50), 1)
  )
  select c.schema_name, c.table_name, c.total_bytes, c.table_bytes, c.index_bytes, c.est_rows,
         c.total_bytes - w.total_bytes, c.total_bytes - m.total_bytes, c.est_rows - w.est_rows,
         st.n_dead_tup, st.n_live_tup, st.last_autovacuum, st.last_autoanalyze
  from cur c
  left join lateral (
    select p.total_bytes, p.est_rows from private.db_table_sizes p
    where p.schema_name = c.schema_name and p.table_name = c.table_name and p.day <= c.day - 7
    order by p.day desc limit 1
  ) w on true
  left join lateral (
    select p.total_bytes from private.db_table_sizes p
    where p.schema_name = c.schema_name and p.table_name = c.table_name and p.day <= c.day - 30
    order by p.day desc limit 1
  ) m on true
  left join pg_catalog.pg_stat_all_tables st on st.schemaname = c.schema_name and st.relname = c.table_name
  order by c.total_bytes desc, c.schema_name, c.table_name;
$$;

create or replace function private.health_checks_db_capacity()
returns table (key text, severity text, title text, detail text)
language sql
stable
security definer
set search_path = ''
as $$
  with cfg as (select private.db_capacity_thresholds() as c),
  t as (select * from private.db_capacity_tables(200)),
  db_now as (select d.day, d.database_bytes from private.db_size_daily d order by d.day desc limit 1),
  db_week as (
    select d.database_bytes from private.db_size_daily d, db_now
    where d.day <= db_now.day - 7 order by d.day desc limit 1
  )
  select 'db:table_rows:' || t.schema_name || '.' || t.table_name, 'warning',
         'Tabel ' || t.schema_name || '.' || t.table_name || ' sudah sangat besar',
         'Sekitar ' || to_char(t.est_rows, 'FM999G999G999G999') || ' baris ('
           || pg_catalog.pg_size_pretty(t.total_bytes) || '). Pertimbangkan partisi atau arsip data lama.'
  from t, cfg
  where t.est_rows >= (cfg.c ->> 'rows_warn')::bigint
  union all
  select 'db:table_growth:' || t.schema_name || '.' || t.table_name, 'warning',
         'Tabel ' || t.schema_name || '.' || t.table_name || ' tumbuh cepat',
         'Bertambah ' || pg_catalog.pg_size_pretty(t.growth_7d_bytes) || ' dalam 7 hari, sekarang '
           || pg_catalog.pg_size_pretty(t.total_bytes) || '.'
  from t, cfg
  where t.growth_7d_bytes >= (cfg.c ->> 'table_growth_7d_bytes')::bigint
  union all
  select 'db:dead_rows:' || t.schema_name || '.' || t.table_name, 'warning',
         'Autovacuum tertinggal di tabel ' || t.schema_name || '.' || t.table_name,
         to_char(t.dead_rows, 'FM999G999G999G999') || ' baris mati belum dibersihkan ('
           || round(100.0 * t.dead_rows / nullif(t.dead_rows + t.live_rows, 0)) || '%). Vacuum terakhir: '
           || coalesce(private.health_fmt_time(t.last_autovacuum), 'belum pernah') || '.'
  from t, cfg
  where t.dead_rows >= (cfg.c ->> 'dead_rows_min')::bigint
    and t.dead_rows >= (cfg.c ->> 'dead_ratio')::numeric * (t.dead_rows + t.live_rows)
  union all
  select 'db:size_growth', 'warning', 'Ukuran database tumbuh cepat',
         'Bertambah ' || pg_catalog.pg_size_pretty(n.database_bytes - w.database_bytes) || ' dalam 7 hari, sekarang '
           || pg_catalog.pg_size_pretty(n.database_bytes) || '. Periksa tab Database di Kesehatan sistem.'
  from db_now n, db_week w, cfg
  where n.database_bytes - w.database_bytes >= (cfg.c ->> 'db_growth_7d_min_bytes')::bigint
    and n.database_bytes - w.database_bytes >= (cfg.c ->> 'db_growth_7d_ratio')::numeric * w.database_bytes;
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
    union all select * from private.health_checks_db_capacity()
  ) c
  where c.key is not null
  order by c.key, case c.severity when 'critical' then 0 else 1 end;
$$;

create or replace function cs_api.database_capacity()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me    uuid := cs.require_agent('{cs_super_admin}');
  v_cfg   jsonb := private.db_capacity_thresholds();
  v_now   private.db_size_daily;
  v_week  bigint;
  v_month bigint;
begin
  select * into v_now from private.db_size_daily order by day desc limit 1;
  select d.database_bytes into v_week from private.db_size_daily d where d.day <= v_now.day - 7 order by d.day desc limit 1;
  select d.database_bytes into v_month from private.db_size_daily d where d.day <= v_now.day - 30 order by d.day desc limit 1;
  return jsonb_build_object(
    'captured_at', v_now.captured_at,
    'database', jsonb_build_object(
      'size_bytes', pg_catalog.pg_database_size(current_database()),
      'growth_7d_bytes', v_now.database_bytes - v_week,
      'growth_30d_bytes', v_now.database_bytes - v_month),
    'history', coalesce((
      select jsonb_agg(jsonb_build_object('day', d.day, 'bytes', d.database_bytes) order by d.day)
      from private.db_size_daily d where d.day > coalesce(v_now.day, private.db_capacity_today()) - 90), '[]'::jsonb),
    'tables', coalesce((
      select jsonb_agg(jsonb_build_object(
        'schema', t.schema_name, 'name', t.table_name, 'total_bytes', t.total_bytes, 'table_bytes', t.table_bytes,
        'index_bytes', t.index_bytes, 'rows', t.est_rows, 'growth_7d_bytes', t.growth_7d_bytes,
        'growth_30d_bytes', t.growth_30d_bytes, 'rows_growth_7d', t.rows_growth_7d, 'dead_rows', t.dead_rows,
        'last_autovacuum', t.last_autovacuum))
      from private.db_capacity_tables(50) t), '[]'::jsonb),
    'thresholds', jsonb_build_object(
      'rows_warn', (v_cfg ->> 'rows_warn')::bigint,
      'table_growth_7d_bytes', (v_cfg ->> 'table_growth_7d_bytes')::bigint));
end;
$$;

create or replace function private.db_query_stats(p_sort text, p_limit integer)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_since timestamptz;
  v_total double precision;
  v_items jsonb;
begin
  if p_sort is null or p_sort not in ('total', 'mean', 'calls', 'rows') then
    perform private.api_error(400, 'invalid_sort', 'Urutan tidak dikenal');
  end if;
  if to_regclass('extensions.pg_stat_statements') is null then
    return jsonb_build_object('available', false, 'stats_since', null, 'total_exec_ms', 0, 'queries', '[]'::jsonb);
  end if;
  select i.stats_reset into v_since from extensions.pg_stat_statements_info i;
  select coalesce(sum(s.total_exec_time), 0) into v_total
  from extensions.pg_stat_statements s
  where s.dbid = (select d.oid from pg_catalog.pg_database d where d.datname = current_database()) and s.toplevel;
  select coalesce(jsonb_agg(q.item order by q.ord), '[]'::jsonb) into v_items
  from (
    select row_number() over (order by case p_sort
             when 'mean' then s.mean_exec_time
             when 'calls' then s.calls::double precision
             when 'rows' then s.rows::double precision
             else s.total_exec_time end desc, s.queryid) as ord,
           jsonb_build_object(
             'query_id', s.queryid::text,
             'query', left(regexp_replace(s.query, '\s+', ' ', 'g'), 4000),
             'role', r.rolname,
             'calls', s.calls,
             'total_ms', round(s.total_exec_time::numeric, 1),
             'mean_ms', round(s.mean_exec_time::numeric, 2),
             'max_ms', round(s.max_exec_time::numeric, 1),
             'rows', s.rows,
             'share', round((s.total_exec_time / nullif(v_total, 0))::numeric, 4),
             'cache_hit_ratio', round((s.shared_blks_hit::numeric / nullif(s.shared_blks_hit + s.shared_blks_read, 0)), 4)) as item
    from extensions.pg_stat_statements s
    left join pg_catalog.pg_roles r on r.oid = s.userid
    where s.dbid = (select d.oid from pg_catalog.pg_database d where d.datname = current_database()) and s.toplevel
    order by ord
    limit least(greatest(coalesce(p_limit, 20), 1), 100)
  ) q;
  return jsonb_build_object('available', true, 'stats_since', v_since, 'total_exec_ms', round(v_total::numeric, 1),
    'queries', v_items);
end;
$$;

create or replace function cs_api.database_queries(p_sort text default 'total', p_limit integer default 20)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := cs.require_agent('{cs_super_admin}');
begin
  return private.db_query_stats(p_sort, p_limit);
end;
$$;

create or replace function cs_api.database_queries_reset()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := cs.require_agent('{cs_super_admin}');
begin
  if to_regclass('extensions.pg_stat_statements') is null then
    perform private.api_error(409, 'query_stats_unavailable', 'Statistik query tidak aktif di database ini');
  end if;
  perform extensions.pg_stat_statements_reset();
  perform cs.audit('system.query_stats_reset', null, null, '{}'::jsonb);
  return private.db_query_stats('total', 20);
end;
$$;

select private.db_capacity_snapshot();
select cron.schedule('db-capacity-snapshot', '13 * * * *', $$select private.db_capacity_snapshot()$$);

revoke execute on function private.db_capacity_thresholds() from public;
revoke execute on function private.db_capacity_today() from public;
revoke execute on function private.db_capacity_snapshot() from public;
revoke execute on function private.db_capacity_tables(integer) from public;
revoke execute on function private.health_checks_db_capacity() from public;
revoke execute on function private.health_current() from public;
revoke execute on function private.db_query_stats(text, integer) from public;
revoke execute on function cs_api.database_capacity() from public;
revoke execute on function cs_api.database_queries(text, integer) from public;
revoke execute on function cs_api.database_queries_reset() from public;

grant execute on function cs_api.database_capacity() to authenticated;
grant execute on function cs_api.database_queries(text, integer) to authenticated;
grant execute on function cs_api.database_queries_reset() to authenticated;
