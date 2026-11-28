create or replace function private.share_preview_author(p_profile uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_row    record;
  v_avatar text;
begin
  select pr.id, pr.username::text as username, pr.display_name, pr.avatar_url, pr.is_verified
    into v_row
  from public.profiles pr
  where pr.id = p_profile;
  if v_row.id is null then
    return null;
  end if;
  v_avatar := substring(coalesce(v_row.avatar_url, '') from '/storage/v1/object/public/avatars/([A-Za-z0-9._/-]{1,200})$');
  if v_avatar like '%..%' then
    v_avatar := null;
  end if;
  return jsonb_build_object(
    'username', v_row.username,
    'display_name', coalesce(nullif(btrim(v_row.display_name), ''), v_row.username),
    'verified', v_row.is_verified,
    'official', private.is_official_account(v_row.id),
    'avatar_path', v_avatar);
end;
$$;

create or replace function private.share_preview_image(p_attachments jsonb)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select jsonb_build_object(
           'path', a ->> 'path',
           'width', case when jsonb_typeof(a -> 'width') = 'number' then a -> 'width' end,
           'height', case when jsonb_typeof(a -> 'height') = 'number' then a -> 'height' end)
  from jsonb_array_elements(case when jsonb_typeof(p_attachments) = 'array' then p_attachments else '[]' end) a
  where a ->> 'mime' like 'image/%'
    and coalesce(a ->> 'path', '') ~ '^posts/[0-9a-f-]{36}/[A-Za-z0-9._-]{1,120}$'
  limit 1;
$$;

create or replace function private.share_preview_quoted(p_post uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_row  record;
  v_text text;
begin
  if p_post is null then
    return null;
  end if;
  if not private.post_shareable(p_post) then
    return jsonb_build_object('available', false);
  end if;
  select p.author_id, p.body, p.created_at, p.attachments into v_row from public.posts p where p.id = p_post;
  v_text := regexp_replace(btrim(v_row.body), '\s+', ' ', 'g');
  return jsonb_build_object(
    'available', true,
    'author', private.share_preview_author(v_row.author_id),
    'body', left(v_text, 280),
    'truncated', char_length(v_text) > 280,
    'created_at', v_row.created_at,
    'image', private.share_preview_image(v_row.attachments));
end;
$$;

create or replace function public.share_post_preview(p_code text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_config jsonb := private.share_links_config();
  v_post   uuid;
  v_row    record;
  v_text   text;
begin
  if not private.share_links_ready() then
    return jsonb_build_object('status', 'disabled');
  end if;
  if p_code is null or p_code !~ '^[A-Za-z0-9]{10}$' then
    return jsonb_build_object('status', 'not_found');
  end if;
  select c.post_id into v_post from private.post_share_codes c where c.code = p_code;
  if v_post is null then
    return jsonb_build_object('status', 'not_found');
  end if;
  if not private.post_shareable(v_post) then
    return jsonb_build_object('status', 'unavailable', 'code', p_code);
  end if;
  if (v_config ->> 'preview')::boolean is not true then
    return jsonb_build_object('status', 'ok', 'code', p_code, 'preview', false);
  end if;

  select p.author_id, p.body, p.created_at, p.attachments, p.like_count, p.comment_count, p.quoted_post_id
    into v_row
  from public.posts p
  where p.id = v_post;
  v_text := regexp_replace(btrim(v_row.body), '\s+', ' ', 'g');

  return jsonb_build_object(
    'status', 'ok',
    'code', p_code,
    'preview', true,
    'author', private.share_preview_author(v_row.author_id),
    'body', left(v_text, 300),
    'truncated', char_length(v_text) > 300,
    'created_at', v_row.created_at,
    'like_count', v_row.like_count,
    'comment_count', v_row.comment_count,
    'image', private.share_preview_image(v_row.attachments),
    'stocks', coalesce((
      select jsonb_agg(jsonb_build_object('code', c.code, 'name', mi.name) order by c.n)
      from unnest((private.extract_cashtags(v_row.body))[1:3]) with ordinality c(code, n)
      left join private.market_instrument_aliases al on al.alias = c.code
      left join private.market_instruments mi on mi.code = coalesce(al.code, c.code) and mi.enabled), '[]'::jsonb),
    'quoted', private.share_preview_quoted(v_row.quoted_post_id));
end;
$$;

revoke execute on function private.share_preview_author(uuid) from public;
revoke execute on function private.share_preview_image(jsonb) from public;
revoke execute on function private.share_preview_quoted(uuid) from public;
revoke execute on function public.share_post_preview(text) from public, anon, authenticated;
grant execute on function public.share_post_preview(text) to service_role;
