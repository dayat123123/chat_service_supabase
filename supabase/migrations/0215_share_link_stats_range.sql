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
    with rows as (
      select d.* from private.post_share_daily d where d.day between v_from and v_to
    ),
    per_post as (
      select r.post_id, sum(r.views)::bigint as views, sum(r.previews)::bigint as previews,
             sum(r.opens)::bigint as opens, sum(r.app_opens)::bigint as app_opens,
             sum(r.android)::bigint as android, sum(r.ios)::bigint as ios,
             sum(r.windows)::bigint as windows, sum(r.mac)::bigint as mac
      from rows r
      group by r.post_id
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
          'posts', count(distinct r.post_id))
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
        left join private.post_share_codes c on c.post_id = p.post_id), '[]'::jsonb))
  );
end;
$$;

create or replace function cs_api.share_link_stats(p_days integer default 30)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform cs.require_agent('{cs_super_admin}');
  if p_days is null or p_days not in (7, 30, 90) then
    perform private.api_error(400, 'invalid_share_stats_days', 'Rentang statistik harus 7, 30, atau 90 hari');
  end if;
  return cs_api.share_link_stats_range(private.share_stats_day() - (p_days - 1), private.share_stats_day());
end;
$$;

revoke execute on function cs_api.share_link_stats_range(date, date) from public;
revoke execute on function cs_api.share_link_stats(integer) from public;
grant execute on function cs_api.share_link_stats_range(date, date) to authenticated;
grant execute on function cs_api.share_link_stats(integer) to authenticated;
