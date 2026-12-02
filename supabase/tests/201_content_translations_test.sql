begin;
select plan(31);

select repeat('Pasal 1. Pengguna wajib menjaga kerahasiaan akun. ', 3) as body_id \gset
select repeat('Article 1. Users must keep their account credentials confidential. ', 3) as body_en \gset

select tests.create_agent('Pandu', '{product}', '{}') as pandu \gset
select tests.create_agent('Sinta', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_agent('Maya', '{community}', '{}') as maya \gset
select tests.create_agent('Rudi', '{community}', '{}') as rudi \gset
select tests.create_agent('Kirana', '{compliance}', '{}') as kirana \gset
select tests.create_agent('Dewi', '{compliance}', '{}') as dewi \gset
select tests.create_user('ct_ani') as ani \gset
select tests.create_user('ct_budi') as budi \gset
insert into private.push_devices (user_id, token, platform, locale) values
  (:'ani', 'token-ct-ani-0123456789abcdef', 'android', 'id'),
  (:'budi', 'token-ct-budi-0123456789abcdef', 'ios', 'en');

select tests.authenticate_agent(:'sinta');
select cs_api.admin_set_community_permissions(:'maya', '{community.post}') is not null as ok \gset
select cs_api.admin_set_community_permissions(:'rudi', '{community.publish}') is not null as ok \gset
select cs_api.admin_set_community_permissions(:'sinta', '{community.accounts}') is not null as ok \gset
select cs_api.community_save_account(null, 'ct_resmi', 'Rendezvous Resmi') ->> 'id' as account \gset
reset role;

select tests.authenticate_agent(:'pandu');
select cs_api.admin_save_banner(null, 'Server mock trading', 'Server dipakai mock trading malam ini',
  'rendezvous-olt://mock-trading', p_display => 'popup', p_cta_label => 'Buka simulasi', p_notify => true) as banner \gset
select (:'banner'::jsonb ->> 'id')::uuid as banner_id \gset
select is(:'banner'::jsonb -> 'translations', '{}'::jsonb, 'Banner baru belum punya versi Inggris');
select throws_ok(format($$select cs_api.save_content_translation('banner', %L, 'Mock trading server')$$, :'banner_id'),
  'PT400', 'invalid_body', 'Isi Inggris wajib bila isi Indonesia terisi');
select throws_ok(format($$select cs_api.save_content_translation('banner', %L, 'Mock trading server', 'Tonight only')$$, :'banner_id'),
  'PT400', 'invalid_cta', 'Label tombol Inggris wajib bila label Indonesia terisi');
select is(cs_api.save_content_translation('banner', :'banner_id', 'Mock trading server',
  'The server runs mock trading tonight', 'Open simulator') -> 'translations' -> 'en' ->> 'title', 'Mock trading server',
  'Versi Inggris banner tersimpan dan tampil di Hub');
reset role;

select tests.authenticate_agent(:'maya');
select throws_ok(format($$select cs_api.save_content_translation('banner', %L, 'Hi', 'There', 'Open')$$, :'banner_id'),
  'PT403', null, 'Staf tanpa izin banner tidak bisa menerjemahkan banner');
reset role;

select tests.authenticate_as(:'budi');
select is((select b ->> 'title' || ' | ' || (b ->> 'cta_label') from jsonb_array_elements(
           public.get_client_config('ios', '2.0.0', 'en') -> 'banners') b where b ->> 'id' = :'banner_id'),
  'Mock trading server | Open simulator', 'Aplikasi berbahasa Inggris menerima banner Inggris');
select is((select b ->> 'body' from jsonb_array_elements(public.get_client_config('ios', '2.0.0', 'en-US') -> 'banners') b
           where b ->> 'id' = :'banner_id'), 'The server runs mock trading tonight', 'Kode bahasa en-US dikenali');
select is((select b ->> 'title' from jsonb_array_elements(public.get_client_config('ios', '2.0.0') -> 'banners') b
           where b ->> 'id' = :'banner_id'), 'Server mock trading', 'Tanpa p_language banner tetap bahasa Indonesia');
reset role;

select private.app_notice_tick();
select is((select payload ->> 'title_en' || ' | ' || (payload ->> 'cta_label_en') from public.notifications
            where user_id = :'budi' and payload ->> 'banner_id' = :'banner_id'::text),
  'Mock trading server | Open simulator', 'Notifikasi info menyimpan judul dan label Inggris');
select is((select title || ' | ' || body from private.push_queue where user_id = :'budi' and kind = 'announcement'
            and data ->> 'banner_id' = :'banner_id'::text),
  'Mock trading server | The server runs mock trading tonight', 'Push notifikasi info ke perangkat Inggris memakai teks Inggris');
select is((select title from private.push_queue where user_id = :'ani' and kind = 'announcement'
            and data ->> 'banner_id' = :'banner_id'::text),
  'Server mock trading', 'Push ke perangkat Indonesia tidak berubah');
select ok(not exists (select 1 from private.push_queue where data ? 'title_en'), 'Teks Inggris tidak dikirim ulang di data push');

select tests.authenticate_as(:'budi');
select is(public.get_app_notice((:'banner'::jsonb -> 'notice' ->> 'id')::uuid, 'en') ->> 'language', 'en',
  'Detail info dibuka dalam bahasa Inggris');
select is(public.get_app_notice((:'banner'::jsonb -> 'notice' ->> 'id')::uuid) ->> 'body', 'Server dipakai mock trading malam ini',
  'Detail info tanpa bahasa tetap bahasa Indonesia');
reset role;

select tests.authenticate_agent(:'pandu');
select is(cs_api.save_content_translation('banner', :'banner_id') -> 'translations', '{}'::jsonb,
  'Mengosongkan semua isian menghapus versi Inggris');
reset role;

select tests.authenticate_agent(:'maya');
select cs_api.community_save_campaign(null, :'account', 'Libur bursa', 'Bursa libur pada 25 Desember') ->> 'id' as campaign \gset
select throws_ok(format($$select cs_api.save_content_translation('campaign', %L, 'Holiday')$$, :'campaign'),
  'PT400', 'invalid_body', 'Notifikasi Inggris wajib punya judul dan isi');
select is(cs_api.save_content_translation('campaign', :'campaign', 'Market holiday', 'The exchange is closed on December 25')
  -> 'translations' -> 'en' ->> 'body', 'The exchange is closed on December 25', 'Versi Inggris notifikasi tersimpan');
select cs_api.community_save_post(null, :'account', 'announcement', 'Libur Bursa', 'Bursa libur pada 25 Desember. $BBCA',
  p_pin_scope => 'global') ->> 'id' as ann \gset
select throws_ok(format($$select cs_api.save_content_translation('announcement', %L, 'Market holiday', 'Body')$$, :'ann'),
  'PT400', 'invalid_translation', 'Pengumuman hanya bisa diterjemahkan judulnya');
select is(cs_api.save_content_translation('announcement', :'ann', 'Market Holiday') -> 'translations' -> 'en' ->> 'title',
  'Market Holiday', 'Judul Inggris pengumuman tersimpan');
reset role;

update cs.community_campaigns set status = 'sending', started_at = now() where id = :'campaign';
select cs.community_send_batch(:'campaign') > 0 as sent \gset
select is((select payload ->> 'title_en' from public.notifications where user_id = :'budi' and payload ->> 'campaign_id' = :'campaign'),
  'Market holiday', 'Notifikasi kampanye menyimpan judul Inggris');
select is((select title || ' | ' || body from private.push_queue where user_id = :'budi' and data ->> 'campaign_id' = :'campaign'),
  'Market holiday | The exchange is closed on December 25', 'Push kampanye ke perangkat Inggris memakai teks Inggris');
select tests.authenticate_agent(:'maya');
select throws_ok(format($$select cs_api.save_content_translation('campaign', %L, 'Late', 'Too late to change')$$, :'campaign'),
  'PT409', 'invalid_status', 'Notifikasi yang sudah dikirim tidak bisa diterjemahkan ulang');
reset role;

select tests.authenticate_agent(:'maya');
select cs_api.community_submit_post(:'ann') is not null as ok \gset
reset role;
select tests.authenticate_agent(:'rudi');
select cs_api.community_review_post(:'ann', true) is not null as ok \gset
reset role;
select tests.authenticate_as(:'budi');
select is((select title from public.get_pinned_posts(p_language => 'en') where title in ('Market Holiday', 'Libur Bursa')), 'Market Holiday',
  'Postingan tersemat memakai judul Inggris');
select is((select title from public.get_pinned_posts() where title in ('Market Holiday', 'Libur Bursa')), 'Libur Bursa', 'Tanpa bahasa judul tersemat tetap Indonesia');
reset role;

select tests.authenticate_agent(:'kirana');
select cs_api.legal_draft_save(null, 'terms', 'Syarat dan Ketentuan Komunitas', :'body_id', 'Versi pertama') ->> 'id' as draft \gset
reset role;
select tests.authenticate_agent(:'dewi');
select is(cs_api.save_content_translation('legal', :'draft', 'Community Terms', :'body_en', p_change_summary => 'First version')
  -> 'translations' -> 'en' ->> 'body', btrim(:'body_en'), 'Versi Inggris dokumen hukum tersimpan');
reset role;
select is((select updated_by from cs.legal_drafts where id = :'draft'), :'dewi'::uuid,
  'Penerjemah tercatat sebagai pengubah draf untuk aturan empat mata');
select tests.authenticate_agent(:'kirana');
select cs_api.legal_draft_submit(:'draft') is not null as ok \gset
reset role;
select tests.authenticate_agent(:'dewi');
select throws_ok(format($$select cs_api.legal_draft_approve(%L)$$, :'draft'), 'PT403', 'four_eyes',
  'Penerjemah tidak bisa menyetujui draf yang ikut diubahnya');
select throws_ok(format($$select cs_api.save_content_translation('legal', %L, 'Changed', %L)$$, :'draft', :'body_en'),
  'PT409', 'legal_draft_locked', 'Versi Inggris draf yang sedang ditinjau tidak bisa diubah');
reset role;
update cs.legal_drafts set updated_by = :'kirana' where id = :'draft';
select tests.authenticate_agent(:'dewi');
select cs_api.legal_draft_approve(:'draft') is not null as ok \gset
reset role;

select is((select cs.legal_document_view(d.document_id, true) -> 'translations' -> 'en' ->> 'title'
           from cs.legal_drafts d where d.id = :'draft'), 'Community Terms',
  'Dokumen terbit menampilkan versi Inggris di Hub');
select tests.authenticate_as(:'budi');
select is((select d ->> 'title' || ' | ' || (d ->> 'language') || ' | ' || (d ->> 'change_summary')
           from jsonb_array_elements(public.get_legal_documents('en')) d where d ->> 'kind' = 'terms'),
  'Community Terms | en | First version', 'Dokumen hukum tampil dalam bahasa Inggris');
select is((select title || ' | ' || language from public.get_pending_consents('en') where kind = 'terms'),
  'Community Terms | en', 'Persetujuan dokumen yang tertunda juga berbahasa Inggris');
reset role;

select * from finish();
rollback;
