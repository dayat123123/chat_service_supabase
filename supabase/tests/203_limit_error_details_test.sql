begin;
select plan(11);

update private.rate_limits set max_count = 1000 where action in ('post', 'message', 'room_create', 'follow');
update private.settings set value = '0' where key = 'safety.new_account_days';

select tests.create_user('led_ani') as ani \gset
select tests.create_user('led_budi') as budi \gset
insert into public.follows (follower_id, following_id) values (:'ani', :'budi'), (:'budi', :'ani');
select private.setting_num('content.max_links', 3)::integer as max_links,
       private.setting_num('content.max_stock_tags', 10)::integer as max_tags,
       private.setting_num('search.min_query_length', 2)::integer as min_query,
       private.setting_num('content.edit_minutes', 15)::integer as edit_minutes,
       private.share_max_targets() as max_targets,
       private.setting_num('rooms.pin_limit', 3)::integer as pin_limit \gset

select tests.authenticate_as(:'ani');
select is(tests.error_detail($$select public.create_post('a https://a.id b https://b.id c https://c.id d https://d.id')$$)::jsonb,
  jsonb_build_object('max', :max_links), 'Batas link mengirim angka maksimal');
select is(tests.error_detail($$select public.create_post('$AALI $ABBA $ABDA $ABMM $ACES $ACST $ADES $ADHI $ADMF $ADMG $ADRO')$$)::jsonb,
  jsonb_build_object('max', :max_tags), 'Batas kode saham mengirim angka maksimal');
select is(tests.error_detail($$select public.search('z')$$)::jsonb,
  jsonb_build_object('min', :min_query), 'Kata kunci pendek mengirim panjang minimal');

select get_or_create_direct_room(:'budi') as dm \gset
select id as old_msg from send_message(:'dm', 'pesan lama') \gset
select (p).id as old_post from public.create_post('postingan lama') p \gset
reset role;
update public.messages set created_at = now() - interval '2 hours' where id = :'old_msg';
update public.posts set created_at = now() - interval '2 hours' where id = :'old_post';

select tests.authenticate_as(:'ani');
select is(tests.error_detail(format($$select * from public.edit_message(%L, 'baru')$$, :'old_msg'))::jsonb,
  jsonb_build_object('minutes', :edit_minutes),
  'Batas waktu edit pesan mengirim jumlah menit');
select is(tests.error_detail(format($$update public.posts set body = 'baru' where id = %L$$, :'old_post'))::jsonb,
  jsonb_build_object('minutes', :edit_minutes),
  'Batas waktu edit postingan mengirim jumlah menit');
select is(tests.error_detail(format($$select public.send_message(%L, '', null, null, '[{"path": "rooms/%s/%s/a.jpg", "mime": "image/jpeg", "size": 6000000}]')$$,
                                    :'dm', :'dm', :'ani'))::jsonb,
  '{"max_bytes": 5242880}'::jsonb, 'Gambar terlalu besar mengirim batas byte');
select is(tests.error_detail(format($$select * from public.share_post_to_targets(%L, %L)$$, :'old_post',
            (select jsonb_agg(jsonb_build_object('kind', 'room', 'room_id', :'dm')) from generate_series(1, :max_targets + 1))))::jsonb,
  jsonb_build_object('max', :max_targets), 'Batas tujuan berbagi mengirim angka maksimal');
select is(tests.error_detail($$select public.get_room_previews(array(select gen_random_uuid() from generate_series(1, 51)))$$)::jsonb,
  '{"max": 50}'::jsonb, 'Batas room pratinjau mengirim angka maksimal');

select create_group_room('Grup 1', array[:'budi']::uuid[]) as g1 \gset
select create_group_room('Grup 2', array[:'budi']::uuid[]) as g2 \gset
select create_group_room('Grup 3', array[:'budi']::uuid[]) as g3 \gset
select set_room_pinned(:'g1', true), set_room_pinned(:'g2', true), set_room_pinned(:'g3', true);
select is(tests.error_detail(format('select set_room_pinned(%L, true)', :'dm'))::jsonb,
  jsonb_build_object('max', :pin_limit), 'Batas sematan chat mengirim angka maksimal');

select ok(tests.error_detail($$select public.create_post('halo')$$) is null, 'Kiriman di bawah batas tetap berhasil');
reset role;

select ok(not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private')
    and p.proname in ('validate_text', 'check_message_media', 'search', 'guard_content_edit', 'guard_message_edit',
                      'edit_message', 'request_trade_subscription', 'set_room_pinned', 'share_post_to_targets',
                      'validate_idea', 'follow_post_idea', 'price_alert_save', 'get_room_previews')
    and p.prosrc ~ 'Maksimal %s|minimal %s karakter|diedit %s menit|maksimal %s (MB|detik)'),
  'Tidak ada lagi angka batas yang hanya tersimpan di dalam kalimat');

select * from finish();
rollback;
