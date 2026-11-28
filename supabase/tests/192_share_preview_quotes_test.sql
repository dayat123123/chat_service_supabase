begin;
select plan(9);

update private.rate_limits set max_count = 1000 where action in ('post', 'post_share_link');
update private.settings set value = '0' where key = 'safety.new_account_days';
update cs.cs_settings set value = private.share_links_defaults() || '{"enabled": true, "base_url": "https://share.olt.test"}'
 where key = 'share.links';

select tests.create_user('sq_ani') as ani \gset
select tests.create_user('sq_budi') as budi \gset
update public.profiles set display_name = 'Ani Saham',
       avatar_url = 'http://localhost:8000/storage/v1/object/public/avatars/' || id || '/a.jpg'
 where id = :'ani';

insert into public.posts (author_id, body) values (:'ani', E'Analisa   $BBCA\nkuartal ini') returning id as original \gset
set local session_replication_role = replica;
update public.posts set attachments = jsonb_build_array(jsonb_build_object(
    'mime', 'image/png', 'path', 'posts/' || :'ani' || '/b39350f5-4a6b-4909-94cd-11aad7c50088.png', 'width', 800, 'height', 400))
 where id = :'original';
set local session_replication_role = origin;

select tests.authenticate_as(:'budi');
select id as quote from public.create_post('Setuju dengan ini', p_quoted_post_id => :'original') \gset
select public.post_share_link(:'quote') ->> 'code' as code \gset
select public.post_share_link(:'original') ->> 'code' as original_code \gset
reset role;

select tests.authenticate_service();
select public.share_post_preview(:'code') as preview \gset
select is(:'preview'::jsonb ->> 'body', 'Setuju dengan ini', 'Isi post kutipan tetap tampil');
select is(:'preview'::jsonb -> 'quoted' ->> 'available', 'true', 'Post yang dikutip ikut di pratinjau');
select is(:'preview'::jsonb -> 'quoted' -> 'author' ->> 'display_name', 'Ani Saham', 'Penulis post yang dikutip ikut');
select is(:'preview'::jsonb -> 'quoted' -> 'author' ->> 'avatar_path', :'ani' || '/a.jpg', 'Avatar penulis yang dikutip ikut');
select is(:'preview'::jsonb -> 'quoted' ->> 'body', 'Analisa $BBCA kuartal ini', 'Isi post yang dikutip diringkas');
select is(:'preview'::jsonb -> 'quoted' -> 'image' ->> 'width', '800', 'Gambar post yang dikutip ikut');
select is(public.share_post_preview(:'original_code') -> 'quoted', 'null'::jsonb, 'Post biasa tidak membawa kutipan');
reset role;

update public.posts set moderation_status = 'hidden' where id = :'original';
select tests.authenticate_service();
select is(public.share_post_preview(:'code') -> 'quoted', '{"available": false}'::jsonb,
  'Post yang dikutip lalu disembunyikan tampil tanpa isi');
select is(public.share_post_preview(:'code') ->> 'status', 'ok', 'Post kutipannya tetap bisa dibuka');
reset role;

select * from finish();
rollback;
