create index if not exists notifications_user_group_idx
  on public.notifications (user_id, group_key, created_at desc) where group_key is not null;
create index if not exists notifications_follow_unread_idx
  on public.notifications (user_id, created_at desc) where type = 'follow' and read_at is null;
create index if not exists notifications_unread_room_idx
  on public.notifications (user_id, (payload ->> 'room_id')) where read_at is null;
create index if not exists notification_actors_recent_idx
  on private.notification_actors (notification_id, updated_at desc);
create index if not exists follows_following_follower_idx on public.follows (following_id, follower_id);
create index if not exists chat_rooms_created_by_idx on public.chat_rooms (created_by, created_at);
create index if not exists comments_top_rank_idx
  on public.comments (post_id, (like_count + reply_count) desc, seq)
  where parent_id is null and deleted_at is null and moderation_status = 'visible';
create index if not exists tickets_resolved_idx on cs.tickets (resolved_at) where status = 'resolved';
create index if not exists profiles_new_accounts_idx on public.profiles (created_at) where trust_level = 0 and deleted_at is null;
create index if not exists health_metric_samples_sampled_idx on private.health_metric_samples (sampled_at);

create or replace function private.posts_before_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_media jsonb := new.attachments;
  v_card  jsonb := '[]';
  v_files jsonb := '[]';
begin
  if tg_op = 'UPDATE'
     and new.body is not distinct from old.body
     and new.attachments is not distinct from old.attachments
     and new.deleted_at is not distinct from old.deleted_at then
    new.updated_at := now();
    return new;
  end if;
  if new.deleted_at is null then
    new.body := regexp_replace(new.body, '^\s+|\s+$', '', 'g');
    if jsonb_typeof(new.attachments) = 'array' then
      select coalesce(jsonb_agg(e.value order by e.ordinality)
                        filter (where coalesce(e.value ->> 'type', '') not in ('card', 'file')), '[]'),
             coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'type' = 'card'), '[]'),
             coalesce(jsonb_agg(e.value order by e.ordinality) filter (where e.value ->> 'type' = 'file'), '[]')
        into v_media, v_card, v_files
      from jsonb_array_elements(new.attachments) with ordinality e;
    end if;
    perform private.validate_attachments(v_media, 'posts/' || new.author_id || '/');
    if (jsonb_array_length(v_card) > 0 or jsonb_array_length(v_files) > 0)
       and (tg_op = 'INSERT' or new.attachments is distinct from old.attachments) then
      if private.is_end_user() then
        perform private.api_error(400, 'invalid_attachments', 'Kartu dan dokumen hanya bisa dibuat staf atau layanan riset');
      end if;
      if jsonb_array_length(v_card) > 1
         or (jsonb_array_length(v_card) = 1 and not private.card_document_valid(v_card -> 0 -> 'document')) then
        perform private.api_error(400, 'invalid_attachments', 'Kartu tidak valid');
      end if;
      if jsonb_array_length(v_files) > 5
         or exists (select 1 from jsonb_array_elements(v_files) f
                    where coalesce(f.value #>> '{file,bucket}', '') <> 'post-files'
                       or coalesce(f.value #>> '{file,path}', '') !~ ('^(' || new.author_id::text || '|research)/')) then
        perform private.api_error(400, 'invalid_attachments', 'Dokumen tidak valid');
      end if;
    end if;
  end if;
  if tg_op = 'UPDATE' then
    new.updated_at := now();
    if new.deleted_at is null and new.body is distinct from old.body then
      new.edited_at := now();
    end if;
  end if;
  return new;
end;
$$;

create or replace function public.get_or_create_direct_room(p_other_user_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_me    uuid := auth.uid();
  v_key   text;
  v_room  uuid;
  v_state text;
begin
  if v_me is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  if p_other_user_id is null or p_other_user_id = v_me then
    perform private.api_error(400, 'invalid_user', 'Tidak bisa membuat DM dengan diri sendiri');
  end if;
  if not exists (select 1 from public.profiles where id = p_other_user_id) then
    perform private.api_error(404, 'user_not_found', 'User tidak ditemukan');
  end if;
  if private.is_blocked_pair(v_me, p_other_user_id) then
    perform private.api_error(403, 'blocked', 'Tidak bisa mengirim pesan ke user ini');
  end if;

  v_key := least(v_me::text, p_other_user_id::text) || ':' || greatest(v_me::text, p_other_user_id::text);
  select id into v_room from public.chat_rooms where direct_key = v_key;
  if v_room is null and private.is_official_account(p_other_user_id) and not private.official_dm_exempt(v_me) then
    perform private.official_no_dm_error();
  end if;
  if v_room is null or not exists (select 1 from private.dm_requests q where q.room_id = v_room) then
    v_state := private.dm_evaluate(v_me, p_other_user_id);
    if v_state = 'denied' then
      perform private.api_error(403, 'dm_not_allowed', 'Pengguna ini tidak menerima pesan langsung dari Anda');
    end if;
  end if;

  if v_room is null then
    insert into public.chat_rooms (type, direct_key, created_by)
    values ('direct', v_key, v_me)
    on conflict (direct_key) where direct_key is not null do nothing
    returning id into v_room;
    if v_room is null then
      select id into v_room from public.chat_rooms where direct_key = v_key;
    end if;
  end if;

  insert into public.chat_members (room_id, user_id)
  values (v_room, v_me), (v_room, p_other_user_id)
  on conflict do nothing;

  update public.chat_members set hidden_at = null
   where room_id = v_room and user_id = v_me and hidden_at is not null;

  if v_state is not null then
    insert into private.dm_requests (room_id, sender_id, recipient_id, status, responded_at)
    values (v_room, v_me, p_other_user_id, v_state, case when v_state = 'accepted' then now() end)
    on conflict (room_id) do nothing;
  end if;
  return v_room;
end;
$$;
