begin;
select plan(21);

select tests.create_agent('Sinta Inggris', '{cs_super_admin}', '{}') as sinta \gset
select tests.create_agent('Rina Inggris', '{cs_agent}', '{"general": 1}') as rina \gset
update cs.agents set community_permissions = '{community.post,community.publish}' where user_id = :'rina';
select tests.create_user('re_resmi') as resmi \gset
insert into cs.official_accounts (profile_id) values (:'resmi');
select tests.create_user('re_fan') as fan \gset
insert into public.stock_watchers (user_id, stock_code) values (:'fan', 'ENGA'), (:'fan', 'ENGB'), (:'fan', 'ENGC');

create function pg_temp.qend() returns date language sql as $$
  select (date_trunc('quarter', current_date) - interval '1 day')::date
$$;
create function pg_temp.doc(p_title text, p_headline text) returns jsonb language sql as $$
  select jsonb_build_object('version', 1, 'title', p_title, 'headline', p_headline,
                            'disclaimer', 'Not investment advice.',
                            'blocks', jsonb_build_array(jsonb_build_object('type', 'paragraph', 'text', 'Body')))
$$;
create function pg_temp.payload(p_code text, p_sha text, p_extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object(
    'sha256', p_sha, 'kind', 'financial_report',
    'document', pg_temp.doc('Laporan Keuangan Kuartal', 'Laba naik di ' || p_code),
    'entity_code', p_code, 'entity_name', 'PT Contoh ' || p_code || ' Tbk',
    'period', case extract(month from pg_temp.qend()) when 3 then 'Q1' when 6 then 'Q2' when 9 then 'Q3' else 'FY' end,
    'period_start', date_trunc('year', pg_temp.qend())::date, 'period_end', pg_temp.qend(),
    'audit', 'unaudited', 'currency', 'IDR', 'template', 'general',
    'facts', jsonb_build_object('current', jsonb_build_object('SalesAndRevenue', 10)),
    'metrics', jsonb_build_object('version', 1), 'summary', '$' || p_code || ' — Laporan Keuangan',
    'warnings', '[]'::jsonb) || p_extra
$$;
create function pg_temp.report(p_key uuid, p_report jsonb) returns jsonb language plpgsql as $$
declare
  v_job jsonb;
begin
  perform public.research_submit(p_key, p_report ->> 'sha256', 90000, null);
  v_job := public.research_claim('w1', 120);
  return public.research_complete((v_job ->> 'id')::uuid, 'w1', p_report);
end;
$$;
create function pg_temp.card(p_report uuid) returns jsonb language sql as $$
  select e.value
  from private.research_reports r
  join cs.community_posts c on c.id = r.community_post_id
  cross join jsonb_array_elements(c.attachments) e
  where r.id = p_report and e.value ->> 'type' = 'card'
$$;
create function pg_temp.stream_card(p_report uuid) returns jsonb language sql as $$
  select e.value
  from private.research_reports r
  join cs.community_posts c on c.id = r.community_post_id
  join public.posts p on p.id = c.post_id
  cross join jsonb_array_elements(p.attachments) e
  where r.id = p_report and e.value ->> 'type' = 'card'
$$;
create function pg_temp.translation(p_report uuid) returns private.content_translations language sql as $$
  select t.*
  from private.research_reports r
  join private.content_translations t on t.kind = 'campaign' and t.ref_id = r.notify_campaign_id and t.lang = 'en'
  where r.id = p_report
$$;

create function pg_temp.deliver() returns void language plpgsql as $$
begin
  update cs.community_campaigns set send_at = now() - interval '1 second' where status = 'scheduled';
  perform cs.community_tick();
end;
$$;

select tests.authenticate_agent(:'sinta');
select cs_api.integration_key_create('Riset Inggris', '{research}', null, '{}', 600) ->> 'id' as key_id \gset
select cs_api.research_save_config(:'resmi', true) is not null as configured \gset
reset role;

select tests.authenticate_service();
select pg_temp.report(:'key_id', pg_temp.payload('ENGA', repeat('a', 64), jsonb_build_object(
  'document_en', pg_temp.doc('Q3 Financial Report', 'Net profit for 9 months up 12.5% YoY')))) #>> '{report,id}' as rep_en \gset
select pg_temp.report(:'key_id', pg_temp.payload('ENGB', repeat('b', 64), jsonb_build_object(
  'document_en', jsonb_build_object('version', 1, 'title', 'Broken', 'headline', 'Broken', 'blocks', '[]'::jsonb))))
  as bad_en \gset
select pg_temp.report(:'key_id', pg_temp.payload('ENGC', repeat('c', 64))) #>> '{report,id}' as rep_id \gset
reset role;
select (:'bad_en'::jsonb #>> '{report,id}') as rep_bad \gset

select is((select r.document_en from private.research_reports r where r.id = :'rep_en'),
  pg_temp.doc('Q3 Financial Report', 'Net profit for 9 months up 12.5% YoY'),
  'Versi bahasa Inggris dari worker disimpan di laporan');
select is(pg_temp.card(:'rep_en') #>> '{document_en,headline}', 'Net profit for 9 months up 12.5% YoY',
  'Kartu riset membawa document_en di samping document');
select is(pg_temp.card(:'rep_en') #>> '{document,headline}', 'Laba naik di ENGA',
  'Dokumen bahasa Indonesia tetap utuh di kartu yang sama');
select is(pg_temp.stream_card(:'rep_en') #>> '{document_en,title}', 'Q3 Financial Report',
  'Postingan yang terbit di Stream membawa versi bahasa Inggris');

select is(:'bad_en'::jsonb ->> 'status', 'done', 'Versi bahasa Inggris yang rusak tidak menggagalkan laporan');
select ok((select r.document_en is null from private.research_reports r where r.id = :'rep_bad'),
  'Versi bahasa Inggris yang rusak dibuang');
select ok(not pg_temp.card(:'rep_bad') ? 'document_en' and pg_temp.card(:'rep_bad') ? 'document',
  'Kartu dari versi bahasa Inggris yang rusak hanya membawa bahasa Indonesia');
select ok((select r.document_en is null from private.research_reports r where r.id = :'rep_id')
          and not pg_temp.card(:'rep_id') ? 'document_en'
          and not pg_temp.stream_card(:'rep_id') ? 'document_en',
  'Laporan tanpa versi bahasa Inggris berjalan seperti sebelumnya');

select ok((select t.title = '$ENGA · Q3 Financial Report' and t.body = 'Net profit for 9 months up 12.5% YoY'
                  and t.updated_by = m.created_by
           from private.research_reports r
           join cs.community_campaigns m on m.id = r.notify_campaign_id
           join private.content_translations t on t.kind = 'campaign' and t.ref_id = m.id and t.lang = 'en'
           where r.id = :'rep_en'),
  'Kampanye otomatis mendapat judul dan isi bahasa Inggris dari kartu');
select ok((select m.title like '$ENGA · Laporan Keuangan%' and m.body = 'Laba naik di ENGA'
           from private.research_reports r join cs.community_campaigns m on m.id = r.notify_campaign_id
           where r.id = :'rep_en'),
  'Judul dan isi kampanye bahasa Indonesia tidak berubah');
select is((pg_temp.translation(:'rep_bad')).ref_id, null, 'Tanpa versi bahasa Inggris yang valid, kampanye tanpa terjemahan');
select is((pg_temp.translation(:'rep_id')).ref_id, null, 'Laporan tanpa versi bahasa Inggris, kampanye tanpa terjemahan');

select r.notify_campaign_id as camp_en from private.research_reports r where r.id = :'rep_en' \gset
select tests.authenticate_agent(:'rina');
select is((select x #>> '{translations,en,title}' from jsonb_array_elements(cs_api.community_campaigns()) x
           where x ->> 'id' = :'camp_en'),
  '$ENGA · Q3 Financial Report', 'Terjemahan kampanye otomatis tampil di Hub');
reset role;

select pg_temp.deliver();
select ok((select n.payload ->> 'title_en' = '$ENGA · Q3 Financial Report'
                  and n.payload ->> 'body_en' = 'Net profit for 9 months up 12.5% YoY'
                  and n.payload ->> 'body' = 'Laba naik di ENGA'
           from public.notifications n where n.user_id = :'fan' and n.payload ->> 'body' = 'Laba naik di ENGA'),
  'Notifikasi pemantau membawa judul dan isi bahasa Inggris');
select ok((select not n.payload ? 'title_en' and not n.payload ? 'body_en'
           from public.notifications n where n.user_id = :'fan' and n.payload ->> 'body' = 'Laba naik di ENGC'),
  'Notifikasi riset tanpa versi bahasa Inggris tetap seperti sebelumnya');

select tests.authenticate_service();
select public.research_submit(:'key_id', repeat('d', 64), 90000, null) is not null as submitted \gset
select public.research_claim('w1', 120) ->> 'id' as claimed \gset
select throws_ok(format($$select public.research_complete(%L, 'w1', %L)$$, :'claimed',
                        pg_temp.payload('ENGD', repeat('d', 64), jsonb_build_object(
                          'document', jsonb_build_object('version', 1),
                          'document_en', pg_temp.doc('Q3 Financial Report', 'Net profit up')))),
  'PT400', 'invalid_report', 'Dokumen bahasa Indonesia yang rusak tetap menolak laporan walau versi Inggris valid');
reset role;

select throws_ok(format($$insert into public.posts (author_id, body, attachments) values (%L, 'Kartu', %L)$$,
                        :'resmi', jsonb_build_array(jsonb_build_object('type', 'card',
                          'document', pg_temp.doc('Judul', 'Kalimat'), 'document_en', '{"version": 1}'::jsonb))),
  'PT400', 'invalid_attachments', 'Kartu dengan document_en yang rusak ditolak');
select lives_ok(format($$insert into public.posts (author_id, body, attachments) values (%L, 'Kartu', %L)$$,
                       :'resmi', jsonb_build_array(jsonb_build_object('type', 'card',
                         'document', pg_temp.doc('Judul', 'Kalimat'), 'document_en', pg_temp.doc('Title', 'Sentence')))),
  'Kartu dengan document_en yang valid diterima');

select tests.authenticate_agent(:'rina');
select is(cs_api.community_save_post(null, :'resmi', 'post', null, '', jsonb_build_array(jsonb_build_object('type', 'card',
            'document', pg_temp.doc('Jadwal Libur', 'Bursa libur'), 'document_en', pg_temp.doc('Holiday Schedule', 'Market closed'))))
            #>> '{attachments,0,document_en,headline}',
  'Market closed', 'Kartu manual dari Hub boleh membawa versi bahasa Inggris');
select throws_ok(format($$select cs_api.community_save_post(null, %L, 'post', null, '', %L)$$, :'resmi',
                        jsonb_build_array(jsonb_build_object('type', 'card', 'document', pg_temp.doc('Jadwal Libur', 'Bursa libur'),
                                                             'document_en', '{"version": 1, "title": "Holiday"}'::jsonb))),
  'PT400', 'invalid_card', 'Versi bahasa Inggris kartu manual yang tidak lengkap ditolak');
select ok(not (cs_api.community_save_post(null, :'resmi', 'post', null, '', jsonb_build_array(jsonb_build_object('type', 'card',
                 'document', pg_temp.doc('Jadwal Libur', 'Bursa libur')))) #> '{attachments,0}') ? 'document_en',
  'Kartu manual tanpa versi bahasa Inggris tetap seperti sebelumnya');
reset role;

select * from finish();
rollback;
