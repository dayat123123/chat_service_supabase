insert into private.rate_limits (action, max_count, window_seconds) values ('profile_share_link', 120, 3600)
on conflict (action, window_seconds) do nothing;

create table private.profile_share_links (
  profile_id uuid primary key references public.profiles(id) on delete cascade,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index profile_share_links_created_by_idx on private.profile_share_links (created_by);
alter table private.profile_share_links enable row level security;
revoke all on private.profile_share_links from public, anon, authenticated;

create table private.profile_share_daily (
  profile_id uuid not null references public.profiles(id) on delete cascade,
  day        date not null,
  views      integer not null default 0,
  previews   integer not null default 0,
  opens      integer not null default 0,
  app_opens  integer not null default 0,
  android    integer not null default 0,
  ios        integer not null default 0,
  windows    integer not null default 0,
  mac        integer not null default 0,
  primary key (profile_id, day)
);
create index profile_share_daily_day_idx on private.profile_share_daily (day);
alter table private.profile_share_daily enable row level security;
revoke all on private.profile_share_daily from public, anon, authenticated;

create or replace function private.profile_shareable(p_profile uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles pr
    where pr.id = p_profile
      and pr.deleted_at is null
      and not pr.is_guest
      and not private.has_active_sanction(pr.id, '{ban}')
      and (private.is_official_account(pr.id) or not cs.is_staff(pr.id)));
$$;

create or replace function private.profile_share_visible(p_profile uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.profile_shareable(p_profile)
     and (private.is_official_account(p_profile)
          or exists (select 1 from private.profile_share_links l where l.profile_id = p_profile));
$$;

create or replace function private.profile_by_handle(p_handle text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select pr.id
  from public.profiles pr
  where p_handle ~ '^[A-Za-z0-9_]{3,30}$'
    and pr.username operator(extensions.=) p_handle::extensions.citext;
$$;

create or replace function public.profile_share_link(p_user_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me      uuid := auth.uid();
  v_profile uuid := coalesce(p_user_id, auth.uid());
  v_handle  text;
  v_scheme  text := private.app_scheme();
begin
  if v_me is null then
    perform private.api_error(401, 'not_authenticated', 'Silakan masuk terlebih dahulu');
  end if;
  if not private.share_links_ready() then
    perform private.api_error(403, 'share_links_disabled', 'Tautan berbagi belum diaktifkan');
  end if;
  if not private.profile_shareable(v_profile)
     or (v_profile <> v_me and v_profile in (select private.blocked_user_ids())) then
    perform private.api_error(404, 'profile_not_found', 'Profil tidak ditemukan');
  end if;

  if not exists (select 1 from private.profile_share_links l where l.profile_id = v_profile) then
    perform private.consume_rate_limit(v_me, 'profile_share_link');
    insert into private.profile_share_links (profile_id, created_by) values (v_profile, v_me)
    on conflict (profile_id) do nothing;
  end if;

  select lower(pr.username::text) into v_handle from public.profiles pr where pr.id = v_profile;
  return jsonb_build_object(
    'handle', v_handle,
    'url', (private.share_links_config() ->> 'base_url') || '/u/' || v_handle,
    'app_url', case when v_scheme <> '' then v_scheme || '://u/' || v_handle end);
end;
$$;

create or replace function public.resolve_profile_share(p_handle text)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_profile uuid;
begin
  if auth.uid() is null then
    return null;
  end if;
  v_profile := private.profile_by_handle(p_handle);
  if v_profile is null or not private.profile_share_visible(v_profile) then
    return null;
  end if;
  insert into private.profile_share_daily as d (profile_id, day, app_opens)
  values (v_profile, private.share_stats_day(), 1)
  on conflict (profile_id, day) do update set app_opens = least(d.app_opens + 1, 2000000000);
  return v_profile;
end;
$$;

create or replace function public.share_profile_preview(p_handle text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_profile uuid;
  v_row     record;
begin
  if not private.share_links_ready() then
    return jsonb_build_object('status', 'disabled');
  end if;
  v_profile := private.profile_by_handle(p_handle);
  if v_profile is null or not private.profile_share_visible(v_profile) then
    return jsonb_build_object('status', 'not_found');
  end if;

  select lower(pr.username::text) as handle, pr.bio, pr.follower_count, pr.following_count, pr.post_count, pr.created_at
    into v_row
  from public.profiles pr
  where pr.id = v_profile;

  if (private.share_links_config() ->> 'preview')::boolean is not true then
    return jsonb_build_object('status', 'ok', 'handle', v_row.handle, 'preview', false);
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'handle', v_row.handle,
    'preview', true,
    'author', private.share_preview_author(v_profile),
    'bio', nullif(left(regexp_replace(btrim(coalesce(v_row.bio, '')), '\s+', ' ', 'g'), 300), ''),
    'follower_count', v_row.follower_count,
    'following_count', v_row.following_count,
    'post_count', v_row.post_count,
    'created_at', v_row.created_at);
end;
$$;

create or replace function public.share_link_record_stats(p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_posts    integer;
  v_profiles integer;
begin
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 5000 then
    perform private.api_error(400, 'invalid_share_stats', 'Share stats must be an array of at most 5000 rows');
  end if;
  if exists (select 1 from jsonb_array_elements(p_rows) r where jsonb_typeof(r) <> 'object') then
    perform private.api_error(400, 'invalid_share_stats', 'Every share stats row must be an object');
  end if;

  insert into private.post_share_daily as d (post_id, day, views, previews, opens, android, ios, windows, mac)
  select c.post_id, private.share_stats_day(),
         sum(private.share_stat_value(r.views)), sum(private.share_stat_value(r.previews)),
         sum(private.share_stat_value(r.opens)), sum(private.share_stat_value(r.android)),
         sum(private.share_stat_value(r.ios)), sum(private.share_stat_value(r.windows)),
         sum(private.share_stat_value(r.mac))
  from jsonb_to_recordset(p_rows) as r(code text, views integer, previews integer, opens integer,
                                       android integer, ios integer, windows integer, mac integer)
  join private.post_share_codes c on c.code = r.code
  group by c.post_id
  on conflict (post_id, day) do update
    set views    = least(d.views + excluded.views, 2000000000),
        previews = least(d.previews + excluded.previews, 2000000000),
        opens    = least(d.opens + excluded.opens, 2000000000),
        android  = least(d.android + excluded.android, 2000000000),
        ios      = least(d.ios + excluded.ios, 2000000000),
        windows  = least(d.windows + excluded.windows, 2000000000),
        mac      = least(d.mac + excluded.mac, 2000000000);
  get diagnostics v_posts = row_count;

  insert into private.profile_share_daily as d (profile_id, day, views, previews, opens, android, ios, windows, mac)
  select pr.id, private.share_stats_day(),
         sum(private.share_stat_value(r.views)), sum(private.share_stat_value(r.previews)),
         sum(private.share_stat_value(r.opens)), sum(private.share_stat_value(r.android)),
         sum(private.share_stat_value(r.ios)), sum(private.share_stat_value(r.windows)),
         sum(private.share_stat_value(r.mac))
  from jsonb_to_recordset(p_rows) as r(handle text, views integer, previews integer, opens integer,
                                       android integer, ios integer, windows integer, mac integer)
  join public.profiles pr on r.handle ~ '^[A-Za-z0-9_]{3,30}$' and pr.username operator(extensions.=) r.handle::extensions.citext
  group by pr.id
  on conflict (profile_id, day) do update
    set views    = least(d.views + excluded.views, 2000000000),
        previews = least(d.previews + excluded.previews, 2000000000),
        opens    = least(d.opens + excluded.opens, 2000000000),
        android  = least(d.android + excluded.android, 2000000000),
        ios      = least(d.ios + excluded.ios, 2000000000),
        windows  = least(d.windows + excluded.windows, 2000000000),
        mac      = least(d.mac + excluded.mac, 2000000000);
  get diagnostics v_profiles = row_count;

  return v_posts + v_profiles;
end;
$$;

create or replace function cs_api.share_link_stats_range(p_from date, p_to date)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me   uuid := cs.require_agent('{cs_super_admin}');
  v_to   date := coalesce(p_to, private.share_stats_day());
  v_from date := coalesce(p_from, coalesce(p_to, private.share_stats_day()) - 29);
begin
  if v_from > v_to or v_to - v_from > 365 then
    perform private.api_error(400, 'invalid_range', 'Rentang tanggal maksimal 366 hari dan tanggal awal ≤ tanggal akhir');
  end if;

  return (
    with post_rows as (
      select d.* from private.post_share_daily d where d.day between v_from and v_to
    ),
    profile_rows as (
      select d.* from private.profile_share_daily d where d.day between v_from and v_to
    ),
    rows as (
      select r.day, r.views, r.previews, r.opens, r.app_opens, r.android, r.ios, r.windows, r.mac from post_rows r
      union all
      select r.day, r.views, r.previews, r.opens, r.app_opens, r.android, r.ios, r.windows, r.mac from profile_rows r
    ),
    per_post as (
      select r.post_id, sum(r.views)::bigint as views, sum(r.previews)::bigint as previews,
             sum(r.opens)::bigint as opens, sum(r.app_opens)::bigint as app_opens,
             sum(r.android)::bigint as android, sum(r.ios)::bigint as ios,
             sum(r.windows)::bigint as windows, sum(r.mac)::bigint as mac
      from post_rows r
      group by r.post_id
    ),
    per_profile as (
      select r.profile_id, sum(r.views)::bigint as views, sum(r.previews)::bigint as previews,
             sum(r.opens)::bigint as opens, sum(r.app_opens)::bigint as app_opens,
             sum(r.android + r.ios + r.windows + r.mac)::bigint as downloads
      from profile_rows r
      group by r.profile_id
    )
    select jsonb_build_object(
      'days', v_to - v_from + 1,
      'from', v_from,
      'to', v_to,
      'totals', (
        select jsonb_build_object(
          'views', coalesce(sum(r.views), 0), 'previews', coalesce(sum(r.previews), 0),
          'opens', coalesce(sum(r.opens), 0), 'app_opens', coalesce(sum(r.app_opens), 0),
          'android', coalesce(sum(r.android), 0), 'ios', coalesce(sum(r.ios), 0),
          'windows', coalesce(sum(r.windows), 0), 'mac', coalesce(sum(r.mac), 0),
          'posts', (select count(distinct p.post_id) from post_rows p),
          'profiles', (select count(distinct p.profile_id) from profile_rows p))
        from rows r),
      'daily', (
        select jsonb_agg(jsonb_build_object(
                 'day', g.day::date,
                 'views', coalesce(x.views, 0), 'opens', coalesce(x.opens, 0),
                 'app_opens', coalesce(x.app_opens, 0), 'downloads', coalesce(x.downloads, 0))
               order by g.day)
        from generate_series(v_from, v_to, interval '1 day') g(day)
        left join (
          select r.day, sum(r.views) as views, sum(r.opens) as opens, sum(r.app_opens) as app_opens,
                 sum(r.android + r.ios + r.windows + r.mac) as downloads
          from rows r group by r.day) x on x.day = g.day::date),
      'top', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'code', c.code,
                 'post_id', p.post_id,
                 'author_username', pr.username::text,
                 'author_name', coalesce(nullif(btrim(pr.display_name), ''), pr.username::text),
                 'body', left(regexp_replace(btrim(po.body), '\s+', ' ', 'g'), 120),
                 'available', private.post_shareable(p.post_id),
                 'views', p.views, 'previews', p.previews, 'opens', p.opens, 'app_opens', p.app_opens,
                 'downloads', p.android + p.ios + p.windows + p.mac)
               order by p.views + p.app_opens desc, p.opens desc, p.post_id)
        from (select * from per_post order by views + app_opens desc, opens desc, post_id limit 10) p
        join public.posts po on po.id = p.post_id
        join public.profiles pr on pr.id = po.author_id
        left join private.post_share_codes c on c.post_id = p.post_id), '[]'::jsonb),
      'top_profiles', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'profile_id', p.profile_id,
                 'username', pr.username::text,
                 'display_name', coalesce(nullif(btrim(pr.display_name), ''), pr.username::text),
                 'official', private.is_official_account(p.profile_id),
                 'available', private.profile_share_visible(p.profile_id),
                 'views', p.views, 'previews', p.previews, 'opens', p.opens, 'app_opens', p.app_opens,
                 'downloads', p.downloads)
               order by p.views + p.app_opens desc, p.opens desc, p.profile_id)
        from (select * from per_profile order by views + app_opens desc, opens desc, profile_id limit 10) p
        join public.profiles pr on pr.id = p.profile_id), '[]'::jsonb))
  );
end;
$$;

create or replace function cs_api.share_links()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := cs.require_agent('{cs_super_admin}');
begin
  return (
    select jsonb_build_object(
      'config', private.share_links_config(),
      'ready', private.share_links_ready(),
      'version', s.version,
      'updated_at', s.updated_at,
      'updated_by', a.display_name,
      'codes', (select count(*) from private.post_share_codes),
      'codes_7d', (select count(*) from private.post_share_codes c where c.created_at > now() - interval '7 days'),
      'profiles', (select count(*) from private.profile_share_links),
      'profiles_7d', (select count(*) from private.profile_share_links l where l.created_at > now() - interval '7 days'))
    from cs.cs_settings s
    left join cs.agents a on a.user_id = s.updated_by
    where s.key = 'share.links');
end;
$$;

select cron.schedule('profile-share-stats-purge', '19 3 * * *',
  $$delete from private.profile_share_daily where day < (now() at time zone 'Asia/Jakarta')::date - 400$$);

revoke execute on function private.profile_shareable(uuid) from public;
revoke execute on function private.profile_share_visible(uuid) from public;
revoke execute on function private.profile_by_handle(text) from public;
revoke execute on function public.profile_share_link(uuid) from public, anon;
revoke execute on function public.resolve_profile_share(text) from public, anon;
revoke execute on function public.share_profile_preview(text) from public, anon, authenticated;
revoke execute on function public.share_link_record_stats(jsonb) from public, anon, authenticated;
revoke execute on function cs_api.share_link_stats_range(date, date) from public;
revoke execute on function cs_api.share_links() from public;

grant execute on function public.profile_share_link(uuid) to authenticated;
grant execute on function public.resolve_profile_share(text) to authenticated;
grant execute on function public.share_profile_preview(text) to service_role;
grant execute on function public.share_link_record_stats(jsonb) to service_role;
grant execute on function cs_api.share_link_stats_range(date, date) to authenticated;
grant execute on function cs_api.share_links() to authenticated;
