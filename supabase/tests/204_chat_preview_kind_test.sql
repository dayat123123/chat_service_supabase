begin;
select plan(18);

update private.rate_limits set max_count = 1000 where action in ('message', 'room_create', 'follow');

select tests.create_user('cpk_ani') as ani \gset
select tests.create_user('cpk_budi') as budi \gset
select tests.create_user('cpk_cici') as cici \gset
insert into public.follows (follower_id, following_id) values (:'ani', :'budi'), (:'budi', :'ani');

create function pg_temp.room(p_room uuid) returns public.chat_rooms language sql security definer as $$
  select * from public.chat_rooms where id = p_room
$$;

select tests.authenticate_as(:'ani');
select get_or_create_direct_room(:'budi') as dm \gset
select id as first from send_message(:'dm', 'halo budi') \gset
reset role;

select is((pg_temp.room(:'dm')).last_message_kind, 'text', 'Pesan teks ditandai text');
select is((pg_temp.room(:'dm')).last_message_payload, null, 'Pesan teks tidak membawa payload');

insert into public.messages (room_id, sender_id, body, attachments, created_at)
values (:'dm', :'ani', '', jsonb_build_array(jsonb_build_object('path', 'rooms/' || :'dm' || '/' || :'ani' || '/a.jpg',
                                                                 'mime', 'image/jpeg')), clock_timestamp())
returning id as photo \gset
select is((pg_temp.room(:'dm')).last_message_preview, '[lampiran]', 'Pratinjau lama tetap ada untuk klien lama');
select is((pg_temp.room(:'dm')).last_message_kind, 'attachment', 'Pesan tanpa teks ditandai attachment');
select ok(exists (select 1 from realtime.messages where event = 'room_activity' and payload ->> 'message_id' = :'photo'
                  and payload ->> 'preview_kind' = 'attachment'), 'room_activity membawa preview_kind attachment');

select tests.authenticate_as(:'ani');
select delete_message(:'photo');
reset role;
select is((pg_temp.room(:'dm')).last_message_kind, 'deleted', 'Pesan terakhir yang dihapus ditandai deleted');
select ok(exists (select 1 from realtime.messages where event = 'room_activity' and payload ->> 'message_id' = :'photo'
                  and payload ->> 'preview_kind' = 'deleted'), 'room_activity penghapusan membawa preview_kind deleted');

insert into public.messages (room_id, sender_id, body, created_at) values (:'dm', :'ani', '[lampiran]', clock_timestamp());
select is((pg_temp.room(:'dm')).last_message_kind, 'text', 'Teks yang kebetulan berbunyi [lampiran] tetap text');

select tests.authenticate_as(:'ani');
select is((select last_message_kind from get_my_room(:'dm')), 'text', 'get_my_room mengembalikan last_message_kind');
select create_group_room('Investor', array[:'budi']::uuid[]) as grp \gset
select update_group_info(:'grp', p_name => 'Investor Pro');
select is((select last_message_kind from get_my_rooms() where id = :'grp'), 'group_event',
  'Kejadian grup ditandai group_event di daftar chat');
select is((select last_message_payload ->> 'event' from get_my_rooms() where id = :'grp'), 'renamed',
  'Payload kejadian grup membawa kode event');
select is((select last_message_payload ->> 'name' from get_my_rooms() where id = :'grp'), 'Investor Pro',
  'Payload kejadian grup membawa parameternya');
reset role;
select ok(exists (select 1 from realtime.messages where event = 'room_activity' and topic = 'user:' || :'budi'
                  and payload ->> 'room_id' = :'grp' and payload ->> 'preview_kind' = 'group_event'
                  and payload -> 'preview_payload' ->> 'event' = 'renamed'),
  'room_activity kejadian grup membawa kode dan payload');

insert into public.messages (room_id, sender_id, body, created_at) values (:'grp', :'budi', 'mantap', clock_timestamp());

select tests.authenticate_as(:'budi');
select is((select last_message_kind from get_my_rooms() where id = :'grp'), 'text', 'Pesan teks berikutnya kembali text');
select is((select last_message_payload from get_my_rooms() where id = :'grp'), null, 'Payload kosong lagi untuk pesan teks');
reset role;

select tests.authenticate_as(:'cici');
select get_or_create_direct_room(:'ani') as req \gset
select send_message(:'req', 'halo ani');
reset role;
insert into public.messages (room_id, sender_id, body, attachments, created_at)
values (:'req', :'cici', '', jsonb_build_array(jsonb_build_object('path', 'rooms/' || :'req' || '/' || :'cici' || '/b.jpg',
                                                                  'mime', 'image/jpeg')), clock_timestamp());

select tests.authenticate_as(:'ani');
select is((select last_message_kind from get_message_requests() where room_id = :'req'), 'attachment',
  'Permintaan pesan menandai lampiran');
reset role;

update public.chat_rooms set last_message_preview = null, last_message_sender_id = null where id = :'dm';
select is((pg_temp.room(:'dm')).last_message_kind, null, 'Pratinjau yang dikosongkan retensi ikut mengosongkan jenisnya');

select ok(not exists (select 1 from public.chat_rooms r
                      where r.last_message_preview is not null and r.last_message_kind is null),
  'Semua room yang punya pratinjau sudah memiliki jenis');

select * from finish();
rollback;
