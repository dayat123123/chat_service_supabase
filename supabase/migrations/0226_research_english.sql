alter table private.research_reports
  add column document_en jsonb check (document_en is null
                                      or (jsonb_typeof(document_en) = 'object' and pg_column_size(document_en) <= 32768));

create or replace function private.research_attachments(p_report uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select private.research_document_items(r.id)
         || case when private.card_document_valid(r.document)
                 then jsonb_build_array(jsonb_build_object('type', 'card', 'source', 'research', 'research_id', r.id,
                                                           'kind', r.kind, 'stock_code', r.entity_code,
                                                           'document', r.document)
                                        || case when private.card_document_valid(r.document_en)
                                                then jsonb_build_object('document_en', r.document_en)
                                                else '{}'::jsonb end)
                 else '[]'::jsonb end
  from private.research_reports r
  where r.id = p_report;
$$;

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
         or (jsonb_array_length(v_card) = 1 and not private.card_document_valid(v_card -> 0 -> 'document'))
         or (jsonb_array_length(v_card) = 1 and v_card -> 0 ? 'document_en'
             and not coalesce(private.card_document_valid(v_card -> 0 -> 'document_en'), false)) then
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

create or replace function private.manual_card(p_attachments jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_cards jsonb;
  v_card  jsonb;
  v_en    jsonb;
  v_raw   text;
  v_stock text;
begin
  select coalesce(jsonb_agg(e.value), '[]') into v_cards
  from jsonb_array_elements(case when jsonb_typeof(p_attachments) = 'array' then p_attachments else '[]' end) e
  where e.value ->> 'type' = 'card';
  if jsonb_array_length(v_cards) = 0 then
    return null;
  end if;
  v_card := v_cards -> 0;
  if jsonb_array_length(v_cards) > 1 or not private.card_document_valid(v_card -> 'document') then
    perform private.api_error(400, 'invalid_card',
      'Kartu tidak lengkap: isi judul, kalimat utama, dan minimal satu blok');
  end if;
  v_en := case when jsonb_typeof(v_card -> 'document_en') is distinct from 'null' then v_card -> 'document_en' end;
  if v_en is not null then
    if not private.card_document_valid(v_en) then
      perform private.api_error(400, 'invalid_card',
        'Kartu bahasa Inggris tidak lengkap: isi judul, kalimat utama, dan minimal satu blok');
    end if;
    perform private.apply_content_policy(private.card_text(v_en, null));
  end if;
  v_raw := nullif(btrim(coalesce(v_card ->> 'stock_code', '')), '');
  v_stock := private.stock_code(v_raw);
  if v_raw is not null and v_stock is null then
    perform private.api_error(400, 'invalid_stock', 'Kode saham atau indeks tidak valid');
  end if;
  return jsonb_strip_nulls(jsonb_build_object('type', 'card', 'source', 'manual', 'stock_code', v_stock,
                                              'document', v_card -> 'document', 'document_en', v_en));
end;
$$;

create or replace function public.research_complete(p_file uuid, p_instance text, p_report jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  f        private.research_files := private.research_claimed(p_file, p_instance);
  v_sha    text := p_report ->> 'sha256';
  v_code   text := private.research_text(p_report -> 'entity_code', 12);
  v_name   text := private.research_text(p_report -> 'entity_name', 200);
  v_kind   text := p_report ->> 'kind';
  v_doc    jsonb := coalesce(p_report -> 'document', '{}');
  v_doc_en jsonb := case when coalesce(private.card_document_valid(p_report -> 'document_en'), false)
                         then p_report -> 'document_en' end;
  v_start  date := private.research_date(p_report -> 'period_start');
  v_end    date := private.research_date(p_report -> 'period_end');
  v_author uuid;
  v_old    private.research_reports;
  r        private.research_reports;
  v_warn   jsonb := coalesce(p_report -> 'warnings', '[]');
begin
  if coalesce(v_sha, '') !~ '^[0-9a-f]{64}$' or (f.sha256 is not null and f.sha256 <> v_sha) then
    perform private.api_error(400, 'checksum_mismatch', 'Sidik file tidak sama dengan yang diterima');
  end if;

  select * into r from private.research_reports where sha256 = v_sha;
  if found then
    update private.research_files
       set status = 'duplicate', sha256 = v_sha, report_id = r.id, finished_at = now(), locked_until = null,
           locked_by = null, error_code = null, error_detail = null
     where id = f.id;
    perform private.research_sync_post(r.id);
    return jsonb_build_object('status', 'duplicate', 'report_id', r.id);
  end if;

  if coalesce(v_kind, '') not in ('financial_report') or not private.card_document_valid(v_doc)
     or coalesce(v_code, '') !~ '^[A-Z][A-Z0-9]{1,11}$' or v_name is null or v_start is null or v_end is null
     or v_end <= v_start or coalesce(p_report ->> 'period', '') not in ('Q1', 'Q2', 'Q3', 'FY')
     or coalesce(p_report ->> 'audit', '') not in ('audited', 'unaudited', 'unknown')
     or coalesce(p_report ->> 'currency', '') !~ '^[A-Z]{3}$'
     or coalesce(p_report ->> 'template', '') not in ('bank', 'general', 'basic')
     or jsonb_typeof(p_report -> 'facts') is distinct from 'object' or pg_column_size(p_report -> 'facts') > 1048576
     or jsonb_typeof(p_report -> 'metrics') is distinct from 'object' or pg_column_size(p_report -> 'metrics') > 262144
     or private.research_text(p_report -> 'summary', 2000) is null
     or jsonb_typeof(v_warn) is distinct from 'array' or jsonb_array_length(v_warn) > 50 then
    perform private.api_error(400, 'invalid_report', 'Data laporan dari worker tidak lengkap atau tidak valid');
  end if;

  select * into v_old from private.research_reports
   where kind = v_kind and entity_code = v_code and period_start = v_start and period_end = v_end
     and superseded_at is null
   for update;
  if found then
    update private.research_reports set superseded_at = now() where id = v_old.id;
    update cs.community_posts
       set status = 'cancelled', updated_at = now(), version = version + 1
     where id = v_old.community_post_id and status in ('draft', 'pending', 'scheduled');
    v_warn := v_warn || jsonb_build_array(jsonb_build_object('code', 'revision', 'supersedes', v_old.id,
                                                             'received_at', v_old.created_at));
  end if;

  insert into private.research_reports (sha256, kind, entity_code, entity_name, sector, subsector, period,
                                        period_start, period_end, audit, currency, template, facts, metrics, document,
                                        document_en, summary, warnings, supersedes)
  values (v_sha, v_kind, v_code, v_name, private.research_text(p_report -> 'sector', 120),
          private.research_text(p_report -> 'subsector', 120), p_report ->> 'period', v_start, v_end,
          p_report ->> 'audit', p_report ->> 'currency', p_report ->> 'template', p_report -> 'facts',
          p_report -> 'metrics', v_doc, v_doc_en, private.research_text(p_report -> 'summary', 2000), v_warn, v_old.id)
  returning * into r;

  update private.research_files
     set status = 'done', sha256 = v_sha, report_id = r.id, finished_at = now(), locked_until = null, locked_by = null,
         error_code = null, error_detail = null
   where id = f.id;

  if f.source = 'api' then
    select k.created_by into v_author from private.integration_keys k where k.id = f.key_id;
  else
    v_author := f.uploaded_by;
  end if;
  perform private.research_make_post(r.id, v_author);
  perform cs.audit('research.report_ingest', null, null,
                   jsonb_build_object('report', r.id, 'kind', r.kind, 'file', f.id, 'entity', r.entity_code,
                                      'period', r.period,
                                      'period_end', r.period_end, 'source', f.source));
  return jsonb_build_object('status', 'done', 'report', private.research_report_ref(r.id));
end;
$$;

create or replace function private.research_notify(p_post uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  r      private.research_reports;
  c      cs.community_posts;
  v_skip text;
  v_camp uuid;
  v_by   uuid;
  o      record;
begin
  select * into r from private.research_reports where community_post_id = p_post for update;
  if not found or r.notify_campaign_id is not null or r.notify_skipped is not null then
    return null;
  end if;
  select * into c from cs.community_posts where id = p_post;
  v_skip := private.research_notify_skip(r);
  if v_skip is not null then
    update private.research_reports set notify_skipped = v_skip where id = r.id;
    return null;
  end if;

  for o in
    select x.id, m.id as campaign_id
    from private.research_reports x
    join cs.community_campaigns m on m.id = x.notify_campaign_id
    where x.id <> r.id and x.kind = r.kind and x.entity_code = r.entity_code and x.period_end <= r.period_end
      and m.status = 'scheduled'
    for update of m
  loop
    update cs.community_campaigns set status = 'cancelled', updated_at = now(), version = version + 1
     where id = o.campaign_id;
    update private.research_reports set notify_skipped = 'replaced' where id = o.id;
  end loop;

  insert into cs.community_campaigns (account_id, title, body, link_post_id, audience, audience_stock, status, send_at,
                                      created_by, submitted_at, reviewed_by, reviewed_at)
  values (c.account_id,
          left('$' || r.entity_code || ' · ' || coalesce(nullif(btrim(r.document ->> 'title'), ''), 'Riset baru'), 120),
          left(coalesce(nullif(btrim(r.document ->> 'headline'), ''), r.entity_name), 500),
          c.id, 'stock', r.entity_code, 'scheduled',
          now() + make_interval(secs => private.setting_num('research.notify_delay_seconds', 120)),
          c.created_by, c.submitted_at, c.reviewed_by, c.reviewed_at)
  returning id, created_by into v_camp, v_by;
  if coalesce(private.card_document_valid(r.document_en), false) then
    insert into private.content_translations (kind, ref_id, lang, title, body, updated_by)
    values ('campaign', v_camp, 'en',
            left('$' || r.entity_code || ' · ' || coalesce(nullif(btrim(r.document_en ->> 'title'), ''), 'New research'), 120),
            left(coalesce(nullif(btrim(r.document_en ->> 'headline'), ''), r.entity_name), 500),
            v_by);
  end if;
  update private.research_reports set notify_campaign_id = v_camp where id = r.id;
  perform cs.audit('research.notify', null, null,
                   jsonb_build_object('report', r.id, 'campaign', v_camp, 'stock', r.entity_code));
  return v_camp;
end;
$$;

create or replace function cs_api.research_report(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := cs.require_community(cs.community_permission_codes());
  r    private.research_reports;
begin
  select * into r from private.research_reports where id = p_id;
  if not found then
    perform private.api_error(404, 'report_not_found', 'Laporan tidak ditemukan');
  end if;
  return private.research_report_ref(r.id) || jsonb_build_object(
    'sector', r.sector, 'subsector', r.subsector, 'metrics', r.metrics, 'document', r.document, 'document_en', r.document_en,
    'summary', r.summary,
    'warnings', r.warnings, 'created_at', r.created_at, 'superseded_at', r.superseded_at,
    'supersedes', private.research_report_ref(r.supersedes),
    'superseded_by', (select private.research_report_ref(n.id) from private.research_reports n where n.supersedes = r.id),
    'post', case when r.community_post_id is not null then cs.community_post_view(r.community_post_id) end,
    'notification', private.research_notification_view(r),
    'can_create_post', r.superseded_at is null
      and (r.community_post_id is null
           or (select c.status in ('rejected', 'cancelled', 'failed') from cs.community_posts c
               where c.id = r.community_post_id)),
    'files', coalesce((select jsonb_agg(cs.research_file_view(f.id) order by f.created_at)
                       from private.research_files f where f.report_id = r.id), '[]'),
    'documents', coalesce((select jsonb_agg(private.research_document_view(d.id) order by d.created_at, d.id)
                           from private.research_documents d join private.research_files f on f.id = d.file_id
                           where f.report_id = r.id), '[]'),
    'history', coalesce((select jsonb_agg(private.research_report_ref(h.id) order by h.period_end desc)
                         from (select x.id, x.period_end from private.research_reports x
                               where x.entity_code = r.entity_code and x.superseded_at is null and x.id <> r.id
                               order by x.period_end desc limit 12) h), '[]'));
end;
$$;
