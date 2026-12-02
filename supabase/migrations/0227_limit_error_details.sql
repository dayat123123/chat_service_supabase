create or replace function private.validate_text(p_text text, p_kind text)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_links integer;
begin
  if p_text is null or p_text = '' then
    return;
  end if;
  if p_text ~ '[\x01-\x08\x0B\x0C\x0E-\x1F\x7F]' then
    perform private.api_error(422, 'invalid_characters', 'Teks mengandung karakter yang tidak diizinkan');
  end if;
  if p_kind not in ('post', 'comment', 'message') then
    return;
  end if;

  select count(*) into v_links
  from regexp_matches(p_text, '(https?://|www\.)[^\s]+', 'gi');
  if v_links > private.setting_num('content.max_links', 3) then
    perform private.api_error(422, 'too_many_links',
      jsonb_build_object('max', private.setting_num('content.max_links', 3)::integer)::text);
  end if;
  if cardinality(private.extract_mentions(p_text)) > private.setting_num('content.max_mentions', 10) then
    perform private.api_error(422, 'too_many_mentions',
      jsonb_build_object('max', private.setting_num('content.max_mentions', 10)::integer)::text);
  end if;
  if cardinality(private.extract_cashtags(p_text)) > private.setting_num('content.max_stock_tags', 10) then
    perform private.api_error(422, 'too_many_stock_tags',
      jsonb_build_object('max', private.setting_num('content.max_stock_tags', 10)::integer)::text);
  end if;
end;
$$;

create or replace function private.check_message_media(p_attachments jsonb, p_room_id uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_support boolean := exists (select 1 from public.chat_rooms r where r.id = p_room_id and r.type = 'support');
  v_policy  jsonb := case when v_support then cs.attachment_policy_view() end;
  v_item    jsonb;
  v_bucket  text;
  v_mime    text;
  v_kind    text;
  v_rule    jsonb;
  v_format  jsonb;
begin
  for v_item in select value from jsonb_array_elements(coalesce(p_attachments, '[]'::jsonb)) loop
    v_bucket := coalesce(v_item ->> 'bucket', 'attachments');
    v_mime := lower(coalesce(v_item ->> 'mime', ''));
    if v_item ? 'name' and (jsonb_typeof(v_item -> 'name') <> 'string' or char_length(v_item ->> 'name') > 200) then
      perform private.api_error(400, 'invalid_attachments', 'Nama file lampiran tidak valid');
    end if;
    if not v_support then
      if v_bucket = 'attachments' and v_mime in ('', 'image/jpeg', 'image/png', 'image/webp', 'image/gif') then
        if jsonb_typeof(v_item -> 'size') = 'number' and (v_item ->> 'size')::numeric > 5242880 then
          perform private.api_error(400, 'attachment_too_large', jsonb_build_object('max_bytes', 5242880)::text);
        end if;
        continue;
      end if;
      perform private.api_error(400, 'attachment_not_allowed', 'Chat ini hanya menerima gambar (JPEG, PNG, WebP, GIF)');
    end if;

    v_kind := case v_bucket when 'attachments' then 'images' when 'cs-documents' then 'documents'
                            when 'cs-videos' then 'videos' end;
    v_rule := v_policy -> v_kind;
    if v_kind = 'images' and v_mime = '' and (v_rule ->> 'enabled')::boolean then
      continue;
    end if;
    v_format := null;
    select f into v_format from jsonb_array_elements(coalesce(v_rule -> 'formats', '[]')) f where f ->> 'mime' = v_mime;
    if v_rule is null or not (v_rule ->> 'enabled')::boolean or v_format is null
       or (v_kind <> 'images' and (v_item ->> 'path') !~* ('\.' || (v_format ->> 'ext') || '$')) then
      perform private.api_error(400, 'attachment_not_allowed', 'Format lampiran ini tidak diterima di chat CS');
    end if;
    if jsonb_typeof(v_item -> 'size') = 'number' and (v_item ->> 'size')::numeric > (v_rule ->> 'max_bytes')::numeric then
      perform private.api_error(400, 'attachment_too_large',
        jsonb_build_object('max_bytes', (v_rule ->> 'max_bytes')::bigint)::text);
    end if;
    if v_kind = 'videos' then
      if jsonb_typeof(v_item -> 'duration') is distinct from 'number' or (v_item ->> 'duration')::numeric <= 0
         or (v_item ->> 'duration')::numeric > (v_rule ->> 'max_seconds')::numeric then
        perform private.api_error(400, 'attachment_too_long',
          jsonb_build_object('max_seconds', (v_rule ->> 'max_seconds')::numeric)::text);
      end if;
      if v_item ? 'thumbnail' and (jsonb_typeof(v_item -> 'thumbnail') <> 'string'
                                   or (v_item ->> 'thumbnail') !~ ('^rooms/' || p_room_id::text || '/[^/]+/[^/]+\.jpg$')) then
        perform private.api_error(400, 'invalid_attachments', 'Thumbnail video tidak valid');
      end if;
    end if;
  end loop;
end;
$$;

create or replace function public.search(
  p_query  text,
  p_type   text default 'all',
  p_cursor text default null,
  p_limit  integer default 20
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid    uuid := auth.uid();
  v_type   text := coalesce(nullif(btrim(p_type), ''), 'all');
  v_query  text := btrim(regexp_replace(coalesce(p_query, ''), '\s+', ' ', 'g'));
  v_terms  text[];
  v_limit  integer := private.search_page_size(p_limit, 20);
  v_page   jsonb;
begin
  if v_uid is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  if v_type not in ('all', 'posts', 'users', 'stocks', 'hashtags') then
    perform private.api_error(400, 'invalid_type', 'type harus all, posts, users, stocks, atau hashtags');
  end if;
  if char_length(v_query) > 100 then
    perform private.api_error(400, 'query_too_long', 'Kata kunci maksimal 100 karakter');
  end if;
  v_terms := private.search_terms(v_query);
  if char_length(v_query) < private.setting_num('search.min_query_length', 2) or cardinality(v_terms) = 0 then
    perform private.api_error(400, 'query_too_short',
      jsonb_build_object('min', private.setting_num('search.min_query_length', 2)::integer)::text);
  end if;
  if v_type = 'all' and coalesce(p_cursor, '') <> '' then
    perform private.api_error(400, 'invalid_cursor', 'Cursor hanya untuk pencarian per jenis');
  end if;
  perform private.consume_rate_limit(v_uid, 'search');

  if v_type = 'all' then
    return jsonb_build_object(
      'query', v_query, 'type', v_type,
      'posts', private.search_posts(v_uid, v_query, v_terms, null, 5) -> 'items',
      'users', private.search_users(v_uid, v_query, 0, 5) -> 'items',
      'stocks', private.search_stocks(v_uid, v_query, 0, 5) -> 'items',
      'hashtags', private.search_hashtags(v_uid, v_query, 0, 5) -> 'items',
      'next_cursor', null);
  end if;

  v_page := case v_type
    when 'posts' then private.search_posts(v_uid, v_query, v_terms, p_cursor, v_limit)
    when 'users' then private.search_users(v_uid, v_query, private.search_offset(p_cursor), v_limit)
    when 'stocks' then private.search_stocks(v_uid, v_query, private.search_offset(p_cursor), v_limit)
    else private.search_hashtags(v_uid, v_query, private.search_offset(p_cursor), v_limit)
  end;
  return jsonb_build_object('query', v_query, 'type', v_type, v_type, v_page -> 'items',
                            'next_cursor', v_page -> 'next_cursor');
end;
$$;

create or replace function private.guard_content_edit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.deleted_at is not null or new.body is not distinct from old.body then
    return new;
  end if;
  if private.is_end_user() then
    if tg_argv[0] = 'post' and exists (select 1 from public.post_polls pp where pp.post_id = new.id) then
      perform private.api_error(409, 'poll_not_editable', 'Postingan berisi polling tidak bisa diedit');
    end if;
    if old.created_at < now() - make_interval(mins => private.setting_num('content.edit_minutes', 15)::integer) then
      perform private.api_error(403, 'edit_window_expired',
        jsonb_build_object('minutes', private.setting_num('content.edit_minutes', 15)::integer)::text);
    end if;
  end if;
  insert into private.content_edits (target_type, target_id, author_id, body, edited_by, retain_until)
  values (tg_argv[0], old.id, old.author_id, old.body, auth.uid(),
          now() + make_interval(days => private.setting_num('retention.archive_days', 1825)::integer));
  return new;
end;
$$;

create or replace function private.guard_message_edit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
begin
  if new.deleted_at is not null or old.deleted_at is not null or new.body is not distinct from old.body then
    return new;
  end if;
  if private.is_end_user() then
    select r.type into v_type from public.chat_rooms r where r.id = old.room_id;
    if old.session_id is not null or v_type = 'support' then
      perform private.api_error(409, 'support_message_locked', 'Pesan di chat CS tidak bisa diubah');
    end if;
    if old.kind <> 'text' or old.sender_id is null or jsonb_array_length(old.attachments) > 0 then
      perform private.api_error(400, 'not_editable', 'Hanya pesan teks yang bisa diedit');
    end if;
    if old.created_at < now() - make_interval(mins => private.setting_num('content.edit_minutes', 15)::integer) then
      perform private.api_error(409, 'edit_window_closed',
        jsonb_build_object('minutes', private.setting_num('content.edit_minutes', 15)::integer)::text);
    end if;
    if regexp_replace(coalesce(new.body, ''), '^\s+|\s+$', '', 'g') = '' then
      perform private.api_error(400, 'empty_body', 'Pesan tidak boleh kosong');
    end if;
  end if;
  insert into private.content_edits (target_type, target_id, author_id, body, edited_by, retain_until)
  values ('message', old.id, old.sender_id, old.body, auth.uid(),
          now() + make_interval(days => private.setting_num('retention.archive_days', 1825)::integer));
  return new;
end;
$$;

create or replace function public.edit_message(p_message_id uuid, p_body text)
returns setof public.chat_message
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid  uuid := auth.uid();
  v_body text := regexp_replace(coalesce(p_body, ''), '^\s+|\s+$', '', 'g');
  v_msg  public.messages;
  v_type text;
begin
  if v_uid is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  select * into v_msg from public.messages m where m.id = p_message_id for update;
  if not found or not exists (select 1 from public.chat_members cm
                              where cm.room_id = v_msg.room_id and cm.user_id = v_uid) then
    perform private.api_error(404, 'not_found', 'Pesan tidak ditemukan');
  end if;
  if v_msg.sender_id is distinct from v_uid then
    perform private.api_error(403, 'forbidden', 'Hanya pengirim yang bisa mengedit pesan ini');
  end if;
  select r.type into v_type from public.chat_rooms r where r.id = v_msg.room_id;
  if v_msg.session_id is not null or v_type = 'support' then
    perform private.api_error(409, 'support_message_locked', 'Pesan di chat CS tidak bisa diubah');
  end if;
  if v_msg.deleted_at is not null or v_msg.kind <> 'text' or jsonb_array_length(v_msg.attachments) > 0 then
    perform private.api_error(400, 'not_editable', 'Hanya pesan teks yang bisa diedit');
  end if;
  if v_msg.created_at < now() - make_interval(mins => private.setting_num('content.edit_minutes', 15)::integer) then
    perform private.api_error(409, 'edit_window_closed',
      jsonb_build_object('minutes', private.setting_num('content.edit_minutes', 15)::integer)::text);
  end if;
  if v_body = '' then
    perform private.api_error(400, 'empty_body', 'Pesan tidak boleh kosong');
  end if;
  if char_length(v_body) > 4000 then
    perform private.api_error(400, 'body_too_long', 'Pesan maksimal 4000 karakter');
  end if;
  if v_body is distinct from v_msg.body then
    perform private.consume_rate_limit(v_uid, 'content_edit');
    update public.messages set body = v_body where id = v_msg.id;
  end if;
  return query select * from private.chat_messages(array[v_msg.id]);
end;
$$;

create or replace function public.request_trade_subscription(p_trader uuid, p_risk_document_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid   uuid := auth.uid();
  v_block text;
  v_risk  public.legal_documents := private.trade_share_latest_document('trade_share_risk');
  v_mode  text;
  v_max   integer := private.trade_share_int('trade_share.max_subscriptions', 20);
  v_days  integer := private.trade_share_int('trade_share.request_expiry_days', 14);
  s       private.trade_subscriptions;
begin
  if v_uid is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('trade_subscription:' || v_uid::text, 0));
  v_block := private.trade_share_subscribe_block(v_uid, p_trader);
  if v_block is not null then
    perform private.api_error(403, 'cannot_subscribe', v_block);
  end if;
  if v_risk.id is null then
    perform private.api_error(409, 'risk_unavailable', 'Pernyataan risiko belum tersedia');
  end if;
  if p_risk_document_id is distinct from v_risk.id then
    perform private.api_error(409, 'risk_outdated', 'Pernyataan risiko sudah berubah, baca ulang');
  end if;
  select * into s from private.trade_subscriptions where subscriber_id = v_uid and trader_id = p_trader for update;
  if found and (s.status = 'active' or (s.status = 'pending' and s.expires_at > now())) then
    perform private.api_error(409, 'already_subscribed', 'Langganan sudah ada');
  end if;
  if (select count(*) from private.trade_subscriptions x
       where x.subscriber_id = v_uid
         and (x.status = 'active' or (x.status = 'pending' and x.expires_at > now()))) >= v_max then
    perform private.api_error(409, 'subscription_limit', jsonb_build_object('max', v_max)::text);
  end if;
  select t.subscribe_mode into v_mode from private.trade_sharers t where t.profile_id = p_trader;
  insert into public.user_consents (user_id, document_id) values (v_uid, v_risk.id) on conflict do nothing;
  insert into private.trade_subscriptions (subscriber_id, trader_id, status, muted, risk_document_id, requested_at,
                                           decided_at, expires_at)
  values (v_uid, p_trader, case when v_mode = 'approval' then 'pending' else 'active' end, false, v_risk.id, now(),
          case when v_mode = 'approval' then null else now() end,
          case when v_mode = 'approval' then now() + make_interval(days => v_days) end)
  on conflict (subscriber_id, trader_id) do update
     set status = excluded.status, muted = false, risk_document_id = excluded.risk_document_id,
         requested_at = now(), decided_at = excluded.decided_at, expires_at = excluded.expires_at,
         ended_at = null, end_reason = null, updated_at = now();
  return private.trade_share_profile_view(v_uid, p_trader);
end;
$$;

create or replace function public.set_room_pinned(p_room_id uuid, p_pinned boolean)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid    uuid := auth.uid();
  v_type   text;
  v_old    timestamptz;
  v_new    timestamptz;
  v_limit  integer := greatest(private.setting_num('rooms.pin_limit', 3)::integer, 0);
begin
  if v_uid is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  if p_pinned is null then
    perform private.api_error(400, 'invalid_pinned', 'p_pinned wajib true atau false');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('room_pin:' || v_uid::text, 0));

  select r.type, m.pinned_at into v_type, v_old
  from public.chat_members m
  join public.chat_rooms r on r.id = m.room_id
  where m.room_id = p_room_id and m.user_id = v_uid
    and private.room_listed(m.hidden_at, r.last_message_at)
    and (r.type <> 'direct' or not private.dm_request_hidden(r.id, v_uid))
  for update of m;
  if not found then
    perform private.api_error(404, 'not_member', 'Anda bukan anggota room ini');
  end if;
  if v_type = 'support' then
    perform private.api_error(400, 'cannot_pin', 'Chat CS selalu berada di atas');
  end if;

  if p_pinned then
    if v_old is not null then
      return v_old;
    end if;
    if (select count(*) from public.chat_members m
        join public.chat_rooms r on r.id = m.room_id
        where m.user_id = v_uid and m.pinned_at is not null and r.type <> 'support') >= v_limit then
      perform private.api_error(409, 'pin_limit', jsonb_build_object('max', v_limit)::text);
    end if;
    v_new := clock_timestamp();
  else
    if v_old is null then
      return null;
    end if;
    v_new := null;
  end if;

  update public.chat_members set pinned_at = v_new where room_id = p_room_id and user_id = v_uid;

  perform realtime.send(jsonb_build_object('room_id', p_room_id, 'pinned_at', v_new),
                        'room_pinned', 'user:' || v_uid::text, true);
  return v_new;
end;
$$;

create or replace function public.share_post_to_targets(p_post_id uuid, p_targets jsonb, p_body text default null)
returns table (target_index integer, kind text, target text, room_id uuid, status text, error_code text,
               message_id uuid)
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_me      uuid := auth.uid();
  v_max     integer := private.share_max_targets();
  v_attach  jsonb := jsonb_build_array(jsonb_build_object('type', 'post', 'post_id', p_post_id));
  v_seen    uuid[] := '{}';
  v_clients uuid[] := '{}';
  t         jsonb;
  v_index   bigint;
  v_kind    text;
  v_target  text;
  v_client  uuid;
  v_room    uuid;
  v_msg     uuid;
  v_type    text;
  v_state   text;
  v_code    text;
begin
  if v_me is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  if p_post_id is null then
    perform private.api_error(400, 'invalid_post', 'Postingan wajib diisi');
  end if;
  if jsonb_typeof(p_targets) is distinct from 'array' or jsonb_array_length(p_targets) = 0 then
    perform private.api_error(400, 'invalid_targets', 'Pilih minimal satu tujuan');
  end if;
  if jsonb_array_length(p_targets) > v_max then
    perform private.api_error(400, 'too_many_targets', jsonb_build_object('max', v_max)::text);
  end if;

  for t, v_index in select e.value, e.ord - 1 from jsonb_array_elements(p_targets) with ordinality as e(value, ord) loop
    v_kind := case when jsonb_typeof(t) <> 'object' then null
                   when t ? 'room_id' and not (t ? 'user_id') and not (t ? 'stock_code') then 'room'
                   when t ? 'user_id' and not (t ? 'room_id') and not (t ? 'stock_code') then 'user'
                   when t ? 'stock_code' and not (t ? 'room_id') and not (t ? 'user_id') then 'stock' end;
    v_target := case v_kind when 'room' then t ->> 'room_id' when 'user' then t ->> 'user_id'
                            when 'stock' then upper(btrim(t ->> 'stock_code')) end;
    v_room := null;
    v_msg := null;
    begin
      v_client := (t ->> 'client_id')::uuid;
    exception when others then
      v_client := null;
    end;

    if v_kind is null or v_client is null or coalesce(v_target, '') = '' then
      target_index := v_index; kind := v_kind; target := v_target; room_id := null; status := 'failed';
      error_code := 'invalid_target'; message_id := null;
      return next;
      continue;
    end if;
    if v_client = any (v_clients) then
      target_index := v_index; kind := v_kind; target := v_target; room_id := null; status := 'failed';
      error_code := 'duplicate_target'; message_id := null;
      return next;
      continue;
    end if;
    v_clients := v_clients || v_client;

    select s.message_id, s.room_id into v_msg, v_room from private.shared_message(v_client) s;
    if v_msg is not null then
      v_seen := v_seen || v_room;
      target_index := v_index; kind := v_kind; target := v_target; room_id := v_room; status := 'sent';
      error_code := null; message_id := v_msg;
      return next;
      continue;
    end if;

    begin
      case v_kind
        when 'room' then
          v_room := v_target::uuid;
          v_type := private.share_room_kind(v_room);
          if v_type is null then
            perform private.api_error(403, 'not_member', 'Anda bukan anggota chat ini');
          elsif v_type not in ('direct', 'group', 'stock') then
            perform private.api_error(400, 'invalid_target', 'Postingan tidak bisa dibagikan ke chat ini');
          end if;
        when 'user' then
          v_room := public.get_or_create_direct_room(v_target::uuid);
        else
          v_room := public.join_stock_room(v_target);
      end case;
      if v_room = any (v_seen) then
        perform private.api_error(409, 'duplicate_target', 'Chat ini sudah dipilih');
      end if;
      perform private.consume_share_rate();
      perform set_config('olt.share_batch', 'on', true);
      select m.id into v_msg from public.send_message(v_room, coalesce(p_body, ''), v_client, null, v_attach) m;
      perform set_config('olt.share_batch', '', true);
      v_seen := v_seen || v_room;
      target_index := v_index; kind := v_kind; target := v_target; room_id := v_room; status := 'sent';
      error_code := null; message_id := v_msg;
    exception
      when invalid_text_representation then
        target_index := v_index; kind := v_kind; target := v_target; room_id := null; status := 'failed';
        error_code := 'invalid_target'; message_id := null;
      when others then
        get stacked diagnostics v_state = returned_sqlstate, v_code = message_text;
        perform set_config('olt.share_batch', '', true);
        if v_state = 'PGRST' then
          begin
            v_code := coalesce(v_code::jsonb ->> 'message', 'rate_limited');
          exception when others then
            v_code := 'rate_limited';
          end;
        elsif v_state !~ '^PT' then
          raise;
        end if;
        target_index := v_index; kind := v_kind; target := v_target; room_id := null; status := 'failed';
        error_code := v_code; message_id := null;
    end;
    return next;
  end loop;
end;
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
        jsonb_build_object('direction', v_direction, 'last_price', trim_scale(v_last.close))::text);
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
    perform private.api_error(429, 'idea_limit', jsonb_build_object('max', (v_cfg ->> 'max_open')::integer)::text);
  end if;

  return jsonb_build_object('stock_code', v_code, 'direction', v_direction, 'horizon_days', v_horizon,
                            'target_price', v_target, 'stop_price', v_stop);
end;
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
        perform private.api_error(429, 'idea_follow_limit', jsonb_build_object('max', v_max)::text);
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
        jsonb_build_object('stock_code', v_code, 'price', trim_scale(v_last))::text);
    end if;
    if v_kind = 'day_change' and v_quote ->> 'source' = 'intraday' and (v_quote ->> 'trade_date')::date = v_today
       and v_prev > 0 then
      v_move := (v_last / v_prev - 1) * 100;
      if v_dir in ('up', 'both') and v_move >= v_pct or v_dir in ('down', 'both') and v_move <= -v_pct then
        perform private.api_error(409, 'alert_already_met',
          jsonb_build_object('stock_code', v_code, 'change_pct', round(v_move, 2))::text);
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
    perform private.api_error(429, 'price_alert_limit', jsonb_build_object('max', (c ->> 'max_active')::integer)::text);
  end if;
  if v_same >= (c ->> 'max_per_stock')::integer then
    perform private.api_error(429, 'price_alert_stock_limit',
      jsonb_build_object('max', (c ->> 'max_per_stock')::integer)::text);
  end if;
  if v_same = 0 and v_stocks >= (c ->> 'max_stocks')::integer then
    perform private.api_error(429, 'price_alert_stocks_limit',
      jsonb_build_object('max', (c ->> 'max_stocks')::integer)::text);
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
