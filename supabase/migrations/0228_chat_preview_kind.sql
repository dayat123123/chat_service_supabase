alter table public.chat_rooms
  add column last_message_kind text,
  add column last_message_payload jsonb;

alter type public.chat_room_summary
  add attribute last_message_kind text,
  add attribute last_message_payload jsonb;

create or replace function private.message_preview_kind(p_kind text, p_body text, p_sender uuid, p_deleted boolean)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
           when p_deleted then 'deleted'
           when p_sender is null and p_kind <> 'text' then p_kind
           when coalesce(p_body, '') = '' then 'attachment'
           else 'text'
         end;
$$;

create or replace function private.room_last_message_kind(p_room uuid, p_at timestamptz, p_sender uuid, p_preview text,
                                                          out kind text, out payload jsonb)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_msg record;
begin
  if p_at is null or p_preview is null then
    return;
  end if;
  if p_preview = '[pesan dihapus]' then
    kind := 'deleted';
    return;
  end if;
  kind := 'text';
  if p_sender is null or p_preview = '[lampiran]' then
    select m.kind, m.body, m.sender_id, m.deleted_at, m.payload into v_msg
    from public.messages m
    where m.room_id = p_room and m.created_at = p_at and m.sender_id is not distinct from p_sender
    order by m.id desc
    limit 1;
    if found then
      kind := private.message_preview_kind(v_msg.kind, v_msg.body, v_msg.sender_id, v_msg.deleted_at is not null);
      payload := case when v_msg.sender_id is null and v_msg.kind <> 'text' then v_msg.payload end;
    end if;
  end if;
end;
$$;

create or replace function private.room_message_kind()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  select k.kind, k.payload into new.last_message_kind, new.last_message_payload
  from private.room_last_message_kind(new.id, new.last_message_at, new.last_message_sender_id,
                                      new.last_message_preview) k;
  return new;
end;
$$;

create trigger chat_rooms_32_message_kind
  before insert or update of last_message_at, last_message_preview, last_message_sender_id on public.chat_rooms
  for each row execute function private.room_message_kind();

update public.chat_rooms r
   set (last_message_kind, last_message_payload) = (
         select k.kind, k.payload
         from private.room_last_message_kind(r.id, r.last_message_at, r.last_message_sender_id,
                                             r.last_message_preview) k)
 where r.last_message_at is not null
   and r.last_message_preview is not null;

create or replace function private.chat_room_summaries(p_room_ids uuid[])
returns setof public.chat_room_summary
language sql
stable
set search_path = public, extensions, pg_temp
as $$
  select r.id, r.type,
         case when r.type = 'support' then coalesce(cs.support_name(), 'CS') else r.name end,
         r.stock_code, r.created_by,
         case when v.shown then r.last_message_at end,
         case when v.shown then r.last_message_preview end,
         case when v.shown then r.last_message_sender_id end,
         case
           when not v.shown or r.last_message_at is null or r.last_message_sender_id is distinct from m.user_id then null
           when r.type = 'stock' or rc.others = 0 then 'sent'
           when rc.unread = 0 then 'read'
           when rc.undelivered = 0 then 'delivered'
           else 'sent'
         end,
         r.created_at,
         m.role, m.muted, m.last_read_at,
         (select count(*)::integer from (
            select 1 from public.messages msg
            where msg.room_id = r.id
              and msg.created_at > m.last_read_at
              and msg.created_at > coalesce(m.cleared_at, '-infinity')
              and msg.sender_id is distinct from m.user_id
              and msg.deleted_at is null
            limit 100
          ) s),
         rc.members,
         o.id, o.username::text, o.display_name, o.avatar_url, o.is_verified,
         private.room_list_cursor(r.type, m.pinned_at, r.last_message_at, r.created_at, r.id),
         r.description, r.avatar_url,
         case when r.type = 'group' then r.only_admins_send end,
         case when r.type = 'group' then r.only_admins_edit end,
         case when r.type <> 'support' then m.pinned_at end,
         case when v.shown then r.last_message_kind end,
         case when v.shown then r.last_message_payload end
  from public.chat_members m
  join public.chat_rooms r on r.id = m.room_id
  cross join lateral (
    select m.cleared_at is null or coalesce(r.last_message_at > m.cleared_at, false) as shown
  ) v
  cross join lateral (
    select count(*)::integer as members,
           count(*) filter (where om.user_id <> m.user_id)::integer as others,
           count(*) filter (where om.user_id <> m.user_id and om.last_read_at < r.last_message_at)::integer as unread,
           count(*) filter (where om.user_id <> m.user_id and om.last_delivered_at < r.last_message_at)::integer as undelivered
    from public.chat_members om
    where om.room_id = r.id
  ) rc
  left join lateral (
    select p.id, p.username, p.display_name, p.avatar_url, p.is_verified
    from public.chat_members om
    join public.profiles p on p.id = om.user_id
    where r.type = 'direct' and om.room_id = r.id and om.user_id <> m.user_id
    limit 1
  ) o on true
  where m.user_id = auth.uid() and m.room_id = any(p_room_ids)
  order by (r.type = 'support') desc,
           case when r.type <> 'support' then m.pinned_at end desc nulls last,
           coalesce(r.last_message_at, r.created_at) desc, r.id desc;
$$;

create or replace function public.get_room_previews(p_room_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  if coalesce(cardinality(p_room_ids), 0) > 50 then
    perform private.api_error(400, 'too_many_rooms', jsonb_build_object('max', 50)::text);
  end if;

  return jsonb_build_object(
    'poll_seconds', private.setting_num('rooms.preview_poll_seconds', 15),
    'rooms', coalesce((
      select jsonb_agg(jsonb_build_object(
               'room_id', r.id,
               'last_message_at', case when v.shown then r.last_message_at end,
               'last_message_preview', case when v.shown then r.last_message_preview end,
               'last_message_sender_id', case when v.shown then r.last_message_sender_id end,
               'last_message_kind', case when v.shown then r.last_message_kind end,
               'last_message_payload', case when v.shown then r.last_message_payload end,
               'unread_count', (select count(*)::integer from (
                                  select 1 from public.messages msg
                                  where msg.room_id = r.id
                                    and msg.created_at > m.last_read_at
                                    and msg.created_at > coalesce(m.cleared_at, '-infinity')
                                    and msg.sender_id is distinct from m.user_id
                                    and msg.deleted_at is null
                                  limit 100) s),
               'cursor', private.room_list_cursor(r.type, m.pinned_at, r.last_message_at, r.created_at, r.id),
               'pinned_at', m.pinned_at)
             order by r.id)
      from public.chat_members m
      join public.chat_rooms r on r.id = m.room_id
      cross join lateral (
        select m.cleared_at is null or coalesce(r.last_message_at > m.cleared_at, false) as shown
      ) v
      where m.user_id = v_uid
        and m.room_id = any(coalesce(p_room_ids, '{}'))
        and r.type = 'stock'), '[]'::jsonb));
end;
$$;

create or replace function private.broadcast_room_activity(p_message public.messages)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type     text;
  v_customer uuid;
  v_activity jsonb;
begin
  select r.type, r.customer_id into v_type, v_customer from public.chat_rooms r where r.id = p_message.room_id;
  if v_type is null or v_type not in ('direct', 'group', 'support') then
    return;
  end if;
  v_activity := jsonb_build_object(
    'room_id', p_message.room_id,
    'room_type', v_type,
    'message_id', p_message.id,
    'sender_id', p_message.sender_id,
    'created_at', p_message.created_at,
    'preview', case when p_message.body = '' then '[lampiran]' else private.snippet(p_message.body, 120) end,
    'preview_kind', private.message_preview_kind(p_message.kind, p_message.body, p_message.sender_id, false),
    'preview_payload', case when p_message.sender_id is null and p_message.kind <> 'text' then p_message.payload end);
  insert into realtime.messages (id, payload, event, topic, private, extension)
  select u.id, v_activity || jsonb_build_object('id', u.id), 'room_activity', 'user:' || u.user_id::text, true, 'broadcast'
  from (
    select gen_random_uuid() as id, m.user_id
    from public.chat_members m
    where v_type <> 'support'
      and m.room_id = p_message.room_id
      and (p_message.sender_id is null
           or m.user_id = p_message.sender_id
           or not exists (select 1 from public.blocks b
                          where (b.blocker_id = m.user_id and b.blocked_id = p_message.sender_id)
                             or (b.blocker_id = p_message.sender_id and b.blocked_id = m.user_id)))
    union all
    select gen_random_uuid(), v_customer
    where v_type = 'support' and v_customer is not null
  ) u;
exception when others then
  raise warning 'room_activity broadcast failed: %', sqlerrm;
end;
$$;

create or replace function private.message_delete_preview()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
begin
  update public.chat_rooms r
     set last_message_preview = '[pesan dihapus]'
   where r.id = new.room_id
     and r.last_message_at = new.created_at
     and r.last_message_sender_id is not distinct from new.sender_id
     and r.last_message_preview is distinct from '[pesan dihapus]'
  returning r.type into v_type;
  if v_type in ('direct', 'group') then
    insert into realtime.messages (id, payload, event, topic, private, extension)
    select u.id,
           jsonb_build_object('id', u.id, 'room_id', new.room_id, 'room_type', v_type, 'message_id', new.id,
                              'sender_id', new.sender_id, 'created_at', new.created_at, 'preview', '[pesan dihapus]',
                              'preview_kind', 'deleted'),
           'room_activity', 'user:' || u.user_id::text, true, 'broadcast'
    from (select gen_random_uuid() as id, m.user_id from public.chat_members m where m.room_id = new.room_id) u;
  end if;
  return null;
end;
$$;

drop function public.get_message_requests(integer, timestamptz);

create or replace function public.get_message_requests(p_limit integer default 50, p_before timestamptz default null)
returns table (
  room_id              uuid,
  sender_id            uuid,
  username             text,
  display_name         text,
  avatar_url           text,
  is_verified          boolean,
  message_count        integer,
  has_image            boolean,
  last_message_preview text,
  last_message_at      timestamptz,
  created_at           timestamptz,
  last_message_kind    text
)
language sql
stable
security definer
set search_path = ''
as $$
  select q.room_id, p.id, p.username::text, p.display_name, p.avatar_url, p.is_verified,
         s.message_count, s.has_image,
         case when s.last_body = '' then '[lampiran]' else private.snippet(s.last_body, 120) end,
         s.last_at, q.created_at,
         case when s.last_body = '' then 'attachment' else 'text' end
  from private.dm_requests q
  join public.profiles p on p.id = q.sender_id
  cross join lateral (
    select count(*)::integer as message_count,
           coalesce(bool_or(private.has_image_attachment(m.attachments)), false) as has_image,
           (array_agg(m.body order by m.created_at desc, m.id desc))[1] as last_body,
           max(m.created_at) as last_at
    from public.messages m
    where m.room_id = q.room_id and m.sender_id = q.sender_id
      and m.deleted_at is null and m.moderation_status = 'visible') s
  where q.recipient_id = auth.uid()
    and q.status = 'pending'
    and not private.is_blocked_pair(q.recipient_id, q.sender_id)
    and (p_before is null or q.created_at < p_before)
  order by q.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 100);
$$;

revoke execute on function private.message_preview_kind(text, text, uuid, boolean) from public;
revoke execute on function private.room_last_message_kind(uuid, timestamptz, uuid, text) from public;
revoke execute on function private.room_message_kind() from public;
revoke execute on function public.get_message_requests(integer, timestamptz) from public, anon;
grant execute on function public.get_message_requests(integer, timestamptz) to authenticated;
