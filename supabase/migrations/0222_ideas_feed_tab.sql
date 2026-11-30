alter table public.feed_filters drop constraint feed_filters_content_check;
alter table public.feed_filters
  add constraint feed_filters_content_check check (content in ('media', 'poll', 'idea'));
alter table public.feed_filters drop constraint feed_filters_builtin;
alter table public.feed_filters
  add constraint feed_filters_builtin check (key in ('latest', 'top', 'media', 'polls', 'ideas'));

insert into public.feed_filters (key, label_en, label_id, sort, content, icon, position) values
  ('ideas', 'Ideas', 'Ide', 'latest', 'idea', 'lightbulb', 4)
on conflict (key) do update
  set label_en = excluded.label_en, label_id = excluded.label_id, sort = excluded.sort,
      content = excluded.content, icon = excluded.icon, position = excluded.position;

create or replace function private.ideas_enabled()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((private.ideas_config() ->> 'enabled')::boolean, false);
$$;

create or replace function private.feed_filter_available(p_content text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_content is distinct from 'idea' or private.ideas_enabled();
$$;

create or replace function private.feed_post_matches(p_post public.posts, p_content text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case p_content
    when 'media' then exists (select 1 from jsonb_array_elements(p_post.attachments) a where a ? 'path')
    when 'poll' then exists (select 1 from public.post_polls pp where pp.post_id = p_post.id)
    when 'idea' then exists (select 1 from private.post_ideas i where i.post_id = p_post.id)
    else p_content is null
  end;
$$;

create or replace function private.feed_filter_def(p_key text)
returns table (sort text, content text)
language sql
stable
security definer
set search_path = ''
as $$
  select f.sort, f.content
  from public.feed_filters f
  where f.key = p_key and f.enabled and private.feed_filter_available(f.content);
$$;

create or replace function public.get_feed_filters()
returns table (key text, label_en text, label_id text, sort text, content text, icon text, "position" integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  return query
  select f.key, f.label_en, f.label_id, f.sort, f.content, f.icon, f.position
  from public.feed_filters f
  where f.enabled and private.feed_filter_available(f.content)
  order by f.position, f.key;
end;
$$;

create or replace function cs.feed_filter_view(f public.feed_filters)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'key', f.key, 'label_en', f.label_en, 'label_id', f.label_id, 'sort', f.sort,
    'content', f.content, 'icon', f.icon, 'position', f.position, 'enabled', f.enabled,
    'available', private.feed_filter_available(f.content),
    'updated_at', f.updated_at, 'updated_by', cs.staff_ref(f.updated_by));
$$;

revoke execute on function private.ideas_enabled() from public, anon, authenticated;
revoke execute on function private.feed_filter_available(text) from public, anon, authenticated;
