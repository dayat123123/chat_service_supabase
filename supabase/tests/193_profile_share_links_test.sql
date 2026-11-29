begin;
select plan(29);

update private.rate_limits set max_count = 1000 where action in ('post', 'post_share_link', 'profile_share_link');
update private.settings set value = '0' where key = 'safety.new_account_days';

select tests.create_agent('Sinta', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_user('SP_Ani') as ani \gset
select tests.create_user('sp_budi') as budi \gset
select tests.create_user('sp_cici') as cici \gset
select tests.create_user('sp_dodi') as dodi \gset
select tests.create_user('sp_resmi') as resmi \gset
update public.profiles set display_name = 'Budi Trader', bio = E'Trader   swing\n$BBCA',
       avatar_url = 'http://localhost:8000/storage/v1/object/public/avatars/' || id || '/b.jpg',
       follower_count = 12, following_count = 3, post_count = 7
 where id = :'budi';
insert into cs.official_accounts (profile_id) values (:'resmi');
insert into public.blocks (blocker_id, blocked_id) values (:'cici', :'ani');

select tests.authenticate_as(:'ani');
select throws_ok($$select public.profile_share_link()$$, 'PT403', 'share_links_disabled',
  'Tautan profil ditolak saat tautan berbagi belum aktif');
reset role;

update cs.cs_settings set value = private.share_links_defaults() || '{"enabled": true, "base_url": "https://share.olt.test"}'
 where key = 'share.links';

select tests.authenticate_service();
select is(public.share_profile_preview('sp_budi') ->> 'status', 'not_found',
  'Profil biasa yang belum pernah dibagikan tidak tampil di web');
select is(public.share_profile_preview('sp_resmi') ->> 'status', 'ok', 'Akun resmi selalu tampil di web');
select is(public.share_profile_preview('a b') ->> 'status', 'not_found', 'Handle tidak valid ditolak');
reset role;

select tests.authenticate_as(:'ani');
select public.profile_share_link() as mine \gset
select is(:'mine'::jsonb ->> 'handle', 'sp_ani', 'Handle tautan selalu huruf kecil');
select is(:'mine'::jsonb ->> 'url', 'https://share.olt.test/u/sp_ani', 'Tautan profil sendiri memakai /u/<handle>');
select ok(:'mine'::jsonb ->> 'app_url' is null or :'mine'::jsonb ->> 'app_url' like '%://u/sp_ani',
  'Tautan aplikasi memakai skema aplikasi dengan /u/<handle>');
select is(public.profile_share_link(:'budi') ->> 'url', 'https://share.olt.test/u/sp_budi',
  'Pengguna bisa membagikan profil orang lain');
select is(public.profile_share_link(:'budi') ->> 'handle', 'sp_budi', 'Membagikan ulang tetap memberi tautan yang sama');
select throws_ok(format('select public.profile_share_link(%L)', :'cici'), 'PT404', 'profile_not_found',
  'Profil yang memblokir tidak bisa dibagikan');
select throws_ok(format('select public.profile_share_link(%L)', :'sinta'), 'PT404', 'profile_not_found',
  'Profil staf tidak bisa dibagikan');
select throws_ok($$select public.share_profile_preview('sp_budi')$$, '42501', null,
  'Pengguna biasa tidak bisa memanggil pratinjau web');
select is(public.resolve_profile_share('SP_BUDI'), :'budi'::uuid, 'Handle dibuka di aplikasi tanpa peduli huruf besar');
select is(public.resolve_profile_share('sp_dodi'), null, 'Profil yang belum dibagikan tidak dibuka lewat tautan');
reset role;

select is((select count(*)::int from private.profile_share_links), 2, 'Satu baris per profil yang pernah dibagikan');
select is((select app_opens from private.profile_share_daily where profile_id = :'budi'), 1,
  'Pembukaan tautan profil di aplikasi dihitung');

select tests.authenticate_service();
select public.share_profile_preview('SP_Budi') as preview \gset
select is(:'preview'::jsonb ->> 'status', 'ok', 'Profil yang sudah dibagikan tampil di web');
select is(:'preview'::jsonb ->> 'handle', 'sp_budi', 'Pratinjau memberi handle huruf kecil');
select is(:'preview'::jsonb -> 'author' ->> 'display_name', 'Budi Trader', 'Nama tampilan ikut');
select is(:'preview'::jsonb -> 'author' ->> 'avatar_path', :'budi' || '/b.jpg', 'Path avatar ikut');
select is(:'preview'::jsonb ->> 'bio', 'Trader swing $BBCA', 'Bio dirapikan');
select is(:'preview'::jsonb ->> 'follower_count', '12', 'Jumlah pengikut ikut');
select is(public.share_profile_preview('sp_resmi') -> 'author' ->> 'official', 'true', 'Akun resmi ditandai');
select is(public.share_link_record_stats(jsonb_build_array(
    jsonb_build_object('handle', 'sp_budi', 'views', 4, 'previews', 1, 'android', 1),
    jsonb_build_object('handle', 'SP_BUDI', 'views', 1),
    jsonb_build_object('handle', 'tidak_ada', 'views', 9),
    jsonb_build_object('handle', 'sp_resmi', 'opens', 2))), 2,
  'Statistik profil digabung per profil; handle tak dikenal diabaikan');
reset role;

insert into private.user_sanctions (user_id, kind, reason) values (:'budi', 'ban', 'uji');
select tests.authenticate_service();
select is(public.share_profile_preview('sp_budi') ->> 'status', 'not_found', 'Profil yang di-ban tidak tampil lagi');
reset role;

update cs.cs_settings set value = value || '{"preview": false}' where key = 'share.links';
select tests.authenticate_service();
select is(public.share_profile_preview('sp_resmi'), '{"status": "ok", "handle": "sp_resmi", "preview": false}'::jsonb,
  'Pratinjau mati hanya memberi handle');
reset role;

select private.share_stats_day() as today \gset
select tests.authenticate_agent(:'sinta');
select cs_api.share_link_stats_range(:'today'::date - 6, :'today'::date) as stats \gset
select is(:'stats'::jsonb -> 'totals' ->> 'views', '5', 'Total statistik memuat kunjungan profil');
select is(:'stats'::jsonb -> 'top_profiles' -> 0 ->> 'username', 'sp_budi',
  'Profil paling banyak dilihat ada di urutan pertama');
select is(cs_api.share_links() ->> 'profiles', '2', 'Hub melihat jumlah profil yang punya tautan');
reset role;

select * from finish();
rollback;
