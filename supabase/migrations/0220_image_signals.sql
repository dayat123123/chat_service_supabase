insert into cs.cs_settings (key, value, description) values
  ('media.signals', '{}',
   'Sinyal gambar: teks dalam gambar (OCR), QR code, dan gambar berulang (perceptual hash) yang menahan gambar untuk ditinjau')
on conflict (key) do nothing;

alter table private.media_reviews
  add column signals jsonb check (signals is null or (jsonb_typeof(signals) = 'object' and pg_column_size(signals) <= 8192));

create table private.media_signal_jobs (
  id           bigint generated always as identity primary key,
  bucket       text not null check (bucket = 'attachments'),
  name         text not null check (char_length(name) between 3 and 1024),
  uploader     uuid not null,
  status       text not null default 'pending' check (status in ('pending', 'done', 'failed')),
  attempts     integer not null default 0,
  available_at timestamptz not null default now(),
  locked_until timestamptz,
  locked_by    text,
  error        text check (char_length(error) <= 300),
  created_at   timestamptz not null default now(),
  done_at      timestamptz,
  constraint media_signal_jobs_object unique (bucket, name)
);
create index media_signal_jobs_pending_idx on private.media_signal_jobs (available_at, id) where status = 'pending';
create index media_signal_jobs_done_idx on private.media_signal_jobs (done_at) where status <> 'pending';
alter table private.media_signal_jobs enable row level security;
revoke all on private.media_signal_jobs from public, anon, authenticated;

create table private.media_signals (
  bucket     text not null,
  name       text not null,
  uploader   uuid not null,
  phash      bigint,
  b1         integer generated always as (((phash >> 48) & 65535)::integer) stored,
  b2         integer generated always as (((phash >> 32) & 65535)::integer) stored,
  b3         integer generated always as (((phash >> 16) & 65535)::integer) stored,
  b4         integer generated always as ((phash & 65535)::integer) stored,
  ocr_text   text check (char_length(ocr_text) <= 4000),
  qr         text[] not null default '{}',
  reasons    text[] not null default '{}',
  created_at timestamptz not null default now(),
  primary key (bucket, name)
);
create index media_signals_b1_idx on private.media_signals (b1, created_at) where phash is not null;
create index media_signals_b2_idx on private.media_signals (b2, created_at) where phash is not null;
create index media_signals_b3_idx on private.media_signals (b3, created_at) where phash is not null;
create index media_signals_b4_idx on private.media_signals (b4, created_at) where phash is not null;
create index media_signals_created_idx on private.media_signals (created_at);
alter table private.media_signals enable row level security;
revoke all on private.media_signals from public, anon, authenticated;

create table private.media_hash_blocklist (
  phash      bigint primary key,
  b1         integer generated always as (((phash >> 48) & 65535)::integer) stored,
  b2         integer generated always as (((phash >> 32) & 65535)::integer) stored,
  b3         integer generated always as (((phash >> 16) & 65535)::integer) stored,
  b4         integer generated always as ((phash & 65535)::integer) stored,
  review_id  bigint,
  created_at timestamptz not null default now()
);
create index media_hash_blocklist_b1_idx on private.media_hash_blocklist (b1);
create index media_hash_blocklist_b2_idx on private.media_hash_blocklist (b2);
create index media_hash_blocklist_b3_idx on private.media_hash_blocklist (b3);
create index media_hash_blocklist_b4_idx on private.media_hash_blocklist (b4);
alter table private.media_hash_blocklist enable row level security;
revoke all on private.media_hash_blocklist from public, anon, authenticated;

create or replace function private.media_signals_defaults()
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select '{"enabled": true, "ocr": true, "qr": true, "duplicates": true, "blocklist": true,
           "duplicate_accounts": 3, "duplicate_hours": 24}'::jsonb;
$$;

create or replace function private.media_signals_config()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select private.media_signals_defaults() || coalesce(
    (select s.value from cs.cs_settings s where s.key = 'media.signals' and jsonb_typeof(s.value) = 'object'), '{}');
$$;

create or replace function private.phash_distance(p_a bigint, p_b bigint)
returns integer
language sql
immutable
set search_path = ''
as $$
  select bit_count((p_a # p_b)::bit(64))::integer;
$$;

create or replace function private.phash_usable(p_hash bigint)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_hash is not null and bit_count(p_hash::bit(64)) between 4 and 60;
$$;

create or replace function private.media_object_uploader(p_name text)
returns uuid
language sql
immutable
set search_path = ''
as $$
  select case
    when p_name ~ '^posts/[0-9a-f-]{36}/[^/]+$' then (string_to_array(p_name, '/'))[2]::uuid
    when p_name ~ '^rooms/[0-9a-f-]{36}/[0-9a-f-]{36}/[^/]+$' then (string_to_array(p_name, '/'))[3]::uuid
  end;
$$;

create or replace function private.media_signals_enqueue()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uploader uuid := private.media_object_uploader(new.name);
begin
  if v_uploader is null or (private.media_signals_config() ->> 'enabled')::boolean is not true then
    return null;
  end if;
  if new.name like 'rooms/%'
     and exists (select 1 from public.chat_rooms r
                 where r.id = (string_to_array(new.name, '/'))[2]::uuid and r.type = 'support') then
    return null;
  end if;
  insert into private.media_signal_jobs (bucket, name, uploader)
  values (new.bucket_id, new.name, v_uploader)
  on conflict (bucket, name) do update
    set status = 'pending', attempts = 0, available_at = now(), locked_until = null, locked_by = null,
        error = null, done_at = null, created_at = now();
  return null;
end;
$$;

create trigger _70_media_signals_enqueue after insert on storage.objects
  for each row when (new.bucket_id = 'attachments') execute function private.media_signals_enqueue();

create or replace function private.media_signals_blocklist_on_remove()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into private.media_hash_blocklist (phash, review_id)
  select s.phash, new.id
  from private.media_signals s
  where s.bucket = new.bucket and s.name = new.name and private.phash_usable(s.phash)
  on conflict (phash) do nothing;
  return null;
end;
$$;

create trigger media_reviews_80_hash_blocklist after update of status on private.media_reviews
  for each row when (new.status = 'removed' and old.status is distinct from 'removed')
  execute function private.media_signals_blocklist_on_remove();

create or replace function public.media_signals_claim(p_instance text, p_limit integer default 4,
                                                      p_lease_seconds integer default 120)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_jobs jsonb;
begin
  if char_length(coalesce(p_instance, '')) not between 1 and 100 then
    perform private.api_error(400, 'invalid_instance', 'Nama instance image-signals tidak valid');
  end if;
  if coalesce(p_limit, 0) not between 1 and 50 or coalesce(p_lease_seconds, 0) not between 30 and 900 then
    perform private.api_error(400, 'invalid_claim', 'Batas claim di luar rentang');
  end if;
  with picked as (
    select j.id
    from private.media_signal_jobs j
    where j.status = 'pending' and j.available_at <= now()
      and (j.locked_until is null or j.locked_until < now())
    order by j.available_at, j.id
    limit p_limit
    for update skip locked
  ), locked as (
    update private.media_signal_jobs j
       set locked_until = now() + make_interval(secs => p_lease_seconds), locked_by = p_instance,
           attempts = j.attempts + 1
      from picked
     where j.id = picked.id
    returning j.id, j.bucket, j.name, j.attempts
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'bucket', l.bucket, 'name', l.name,
                                               'attempts', l.attempts) order by l.id), '[]')
    into v_jobs
  from locked l;
  return jsonb_build_object('jobs', v_jobs, 'config', private.media_signals_config());
end;
$$;

create or replace function private.media_signals_evaluate(p_job private.media_signal_jobs, p_hash bigint, p_text text,
                                                          p_qr text[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg      jsonb := private.media_signals_config();
  v_reasons  text[] := '{}';
  v_text     jsonb;
  v_qr       jsonb := '[]';
  v_eval     jsonb;
  v_payload  text;
  v_block    bigint;
  v_accounts integer;
  v_signals  jsonb := '{}';
begin
  if (v_cfg ->> 'blocklist')::boolean and private.phash_usable(p_hash) then
    select b.review_id into v_block
    from private.media_hash_blocklist b
    where (b.b1 = ((p_hash >> 48) & 65535)::integer or b.b2 = ((p_hash >> 32) & 65535)::integer
           or b.b3 = ((p_hash >> 16) & 65535)::integer or b.b4 = (p_hash & 65535)::integer)
      and private.phash_distance(b.phash, p_hash) <= 3
    limit 1;
    if found then
      v_reasons := array_append(v_reasons, 'blocklisted');
      v_signals := v_signals || jsonb_build_object('blocklist', jsonb_build_object('review_id', v_block));
    end if;
  end if;

  if (v_cfg ->> 'qr')::boolean then
    foreach v_payload in array coalesce(p_qr, '{}') loop
      v_eval := private.policy_eval(left(v_payload, 1000), 'post');
      v_qr := v_qr || jsonb_build_object('payload', left(v_payload, 300), 'action', v_eval ->> 'action',
                                         'categories', v_eval -> 'categories');
      if v_eval ->> 'action' <> 'allow' or jsonb_array_length(v_eval -> 'categories') > 0 then
        if not 'qr' = any (v_reasons) then
          v_reasons := array_append(v_reasons, 'qr');
        end if;
      end if;
    end loop;
    if jsonb_array_length(v_qr) > 0 then
      v_signals := v_signals || jsonb_build_object('qr', v_qr);
    end if;
  end if;

  if (v_cfg ->> 'ocr')::boolean and char_length(btrim(coalesce(p_text, ''))) >= 4 then
    v_text := private.policy_eval(left(p_text, 4000), 'post');
    if v_text ->> 'action' <> 'allow' then
      v_reasons := array_append(v_reasons, 'text');
      v_signals := v_signals || jsonb_build_object('text', jsonb_build_object(
        'excerpt', left(regexp_replace(btrim(p_text), '\s+', ' ', 'g'), 500),
        'action', v_text ->> 'action', 'categories', v_text -> 'categories'));
    end if;
  end if;

  if (v_cfg ->> 'duplicates')::boolean and private.phash_usable(p_hash) then
    select count(distinct s.uploader)::integer into v_accounts
    from private.media_signals s
    where s.created_at > now() - make_interval(hours => (v_cfg ->> 'duplicate_hours')::integer)
      and s.uploader <> p_job.uploader
      and s.phash is not null
      and (s.b1 = ((p_hash >> 48) & 65535)::integer or s.b2 = ((p_hash >> 32) & 65535)::integer
           or s.b3 = ((p_hash >> 16) & 65535)::integer or s.b4 = (p_hash & 65535)::integer)
      and private.phash_distance(s.phash, p_hash) <= 3;
    if v_accounts + 1 >= (v_cfg ->> 'duplicate_accounts')::integer then
      v_reasons := array_append(v_reasons, 'duplicate');
      v_signals := v_signals || jsonb_build_object('duplicate', jsonb_build_object(
        'accounts', v_accounts + 1, 'hours', (v_cfg ->> 'duplicate_hours')::integer));
    end if;
  end if;

  return v_signals || jsonb_build_object('reasons', to_jsonb(v_reasons));
end;
$$;

create or replace function public.media_signals_report(p_id bigint, p_result jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  j         private.media_signal_jobs;
  v_hash    bigint;
  v_text    text;
  v_qr      text[];
  v_error   text;
  v_signals jsonb;
  v_reasons text[];
  v_review  private.media_reviews;
  v_held    boolean := false;
begin
  if jsonb_typeof(p_result) is distinct from 'object' then
    perform private.api_error(400, 'invalid_result', 'Hasil sinyal gambar harus objek');
  end if;
  select * into j from private.media_signal_jobs where id = p_id for update;
  if j.id is null or j.status <> 'pending' or j.locked_until is null then
    return jsonb_build_object('status', 'ignored');
  end if;

  v_error := nullif(left(btrim(coalesce(p_result ->> 'error', '')), 300), '');
  if v_error is not null then
    if v_error in ('not_found', 'not_image') or j.attempts >= 3 then
      update private.media_signal_jobs
         set status = 'failed', error = v_error, done_at = now(), locked_until = null
       where id = j.id;
      return jsonb_build_object('status', 'failed');
    end if;
    update private.media_signal_jobs
       set error = v_error, locked_until = null,
           available_at = now() + make_interval(secs => 30 * power(2, j.attempts)::integer)
     where id = j.id;
    return jsonb_build_object('status', 'retry');
  end if;

  if coalesce(p_result ->> 'phash', '') ~ '^[0-9a-f]{16}$' then
    v_hash := ('x' || (p_result ->> 'phash'))::bit(64)::bigint;
  end if;
  v_text := left(nullif(btrim(coalesce(p_result ->> 'text', '')), ''), 4000);
  select coalesce(array_agg(left(q, 1000)) filter (where btrim(q) <> ''), '{}') into v_qr
  from (select jsonb_array_elements_text(case when jsonb_typeof(p_result -> 'qr') = 'array'
                                              then p_result -> 'qr' else '[]' end) q limit 10) x;

  v_signals := private.media_signals_evaluate(j, v_hash, v_text, v_qr);
  select coalesce(array_agg(r), '{}') into v_reasons from jsonb_array_elements_text(v_signals -> 'reasons') r;

  insert into private.media_signals as s (bucket, name, uploader, phash, ocr_text, qr, reasons)
  values (j.bucket, j.name, j.uploader, v_hash, v_text, v_qr, v_reasons)
  on conflict (bucket, name) do update
    set phash = excluded.phash, ocr_text = excluded.ocr_text, qr = excluded.qr, reasons = excluded.reasons,
        created_at = now();

  select * into v_review from private.media_reviews r where r.bucket = j.bucket and r.name = j.name;
  if v_review.id is not null and v_review.status = 'removed' and private.phash_usable(v_hash) then
    insert into private.media_hash_blocklist (phash, review_id) values (v_hash, v_review.id)
    on conflict (phash) do nothing;
  end if;

  if cardinality(v_reasons) > 0 and v_review.id is null
     and exists (select 1 from storage.objects o where o.bucket_id = j.bucket and o.name = j.name) then
    insert into private.media_reviews (bucket, name, uploader, model, scores, category, score, signals)
    values (j.bucket, j.name, j.uploader, 'image-signals@1',
            (select jsonb_object_agg(r, 1) from unnest(v_reasons) r), v_reasons[1], 1, v_signals - 'reasons');
    v_held := true;
  elsif cardinality(v_reasons) > 0 and v_review.id is not null and v_review.signals is null then
    update private.media_reviews set signals = v_signals - 'reasons' where id = v_review.id;
  end if;

  update private.media_signal_jobs
     set status = 'done', done_at = now(), locked_until = null, error = null
   where id = j.id;
  return jsonb_build_object('status', 'done', 'held', v_held, 'reasons', to_jsonb(v_reasons));
end;
$$;

create or replace function cs.check_media_signals(p_config jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v jsonb := private.media_signals_defaults() || coalesce(p_config, '{}');
  k text;
begin
  foreach k in array array['enabled', 'ocr', 'qr', 'duplicates', 'blocklist'] loop
    if jsonb_typeof(v -> k) <> 'boolean' then
      perform private.api_error(400, 'invalid_media_signals', format('%s harus true atau false', k));
    end if;
  end loop;
  if jsonb_typeof(v -> 'duplicate_accounts') <> 'number' or (v ->> 'duplicate_accounts')::numeric not between 2 and 50
     or (v ->> 'duplicate_accounts')::numeric <> trunc((v ->> 'duplicate_accounts')::numeric) then
    perform private.api_error(400, 'invalid_media_signals', 'Jumlah akun gambar berulang harus 2 sampai 50');
  end if;
  if jsonb_typeof(v -> 'duplicate_hours') <> 'number' or (v ->> 'duplicate_hours')::numeric not between 1 and 168
     or (v ->> 'duplicate_hours')::numeric <> trunc((v ->> 'duplicate_hours')::numeric) then
    perform private.api_error(400, 'invalid_media_signals', 'Jendela gambar berulang harus 1 sampai 168 jam');
  end if;
  return jsonb_build_object(
    'enabled', (v ->> 'enabled')::boolean, 'ocr', (v ->> 'ocr')::boolean, 'qr', (v ->> 'qr')::boolean,
    'duplicates', (v ->> 'duplicates')::boolean, 'blocklist', (v ->> 'blocklist')::boolean,
    'duplicate_accounts', (v ->> 'duplicate_accounts')::integer, 'duplicate_hours', (v ->> 'duplicate_hours')::integer);
end;
$$;

create or replace function cs.media_signals_view()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'config', private.media_signals_config(),
    'version', s.version,
    'updated_at', s.updated_at,
    'updated_by', cs.agent_name(s.updated_by),
    'queue', jsonb_build_object(
      'pending', (select count(*) from private.media_signal_jobs j where j.status = 'pending'),
      'oldest_pending_at', (select min(j.created_at) from private.media_signal_jobs j where j.status = 'pending'),
      'failed_24h', (select count(*) from private.media_signal_jobs j
                     where j.status = 'failed' and j.done_at > now() - interval '24 hours'),
      'done_24h', (select count(*) from private.media_signal_jobs j
                   where j.status = 'done' and j.done_at > now() - interval '24 hours')),
    'held_7d', (select coalesce(jsonb_object_agg(x.reason, x.n), '{}') from (
                  select r.reason, count(*) as n
                  from private.media_signals m cross join unnest(m.reasons) r(reason)
                  where m.created_at > now() - interval '7 days'
                  group by r.reason) x),
    'blocklist', (select count(*) from private.media_hash_blocklist))
  from cs.cs_settings s
  where s.key = 'media.signals';
$$;

create or replace function cs_api.media_signals()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := cs.require_agent('{compliance,cs_super_admin}');
begin
  return cs.media_signals_view();
end;
$$;

create or replace function cs_api.compliance_set_media_signals(p_config jsonb, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me  uuid := cs.require_agent('{compliance,cs_super_admin}');
  v_old jsonb := private.media_signals_config();
  v_new jsonb := cs.check_media_signals(p_config);
begin
  if char_length(coalesce(p_note, '')) > 500 then
    perform private.api_error(400, 'invalid_note', 'Catatan maksimal 500 karakter');
  end if;
  if v_new is distinct from v_old then
    perform cs.set_setting('media.signals', v_new, v_me);
    perform cs.audit('media.signals_set', null, null, jsonb_strip_nulls(jsonb_build_object(
      'from', v_old, 'to', v_new, 'note', nullif(btrim(coalesce(p_note, '')), ''))));
  end if;
  return cs.media_signals_view();
end;
$$;

create or replace function cs.media_review_view(p_id bigint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', r.id, 'bucket', r.bucket, 'path', r.name, 'status', r.status, 'category', r.category,
    'score', r.score, 'scores', r.scores, 'model', r.model, 'thresholds_revision', r.thresholds_revision,
    'signals', r.signals,
    'created_at', r.created_at, 'decided_at', r.decided_at, 'decided_by', cs.agent_name(r.decided_by),
    'note', r.note, 'stripped', r.stripped,
    'object_exists', r.object_deleted_at is null
                     and exists (select 1 from storage.objects o where o.bucket_id = r.bucket and o.name = r.name),
    'uploader', jsonb_build_object('id', r.uploader, 'username', p.username, 'display_name', p.display_name,
                                   'deleted', p.deleted_at is not null),
    'used_in', coalesce((
        select jsonb_agg(jsonb_build_object('type', 'post', 'id', po.id, 'created_at', po.created_at,
                                            'deleted', po.deleted_at is not null) order by po.created_at)
        from public.posts po
        where (string_to_array(r.name, '/'))[1] = 'posts' and po.author_id = r.uploader
          and po.attachments @> jsonb_build_array(jsonb_build_object('path', r.name))), '[]')
      || coalesce((
        select jsonb_agg(jsonb_build_object('type', 'message', 'id', m.id, 'room_id', m.room_id, 'room_type', c.type,
                                            'created_at', m.created_at, 'deleted', m.deleted_at is not null)
                         order by m.created_at)
        from public.messages m
        join public.chat_rooms c on c.id = m.room_id
        where (string_to_array(r.name, '/'))[1] = 'rooms' and m.room_id::text = (string_to_array(r.name, '/'))[2]
          and m.sender_id = r.uploader
          and m.attachments @> jsonb_build_array(jsonb_build_object('path', r.name))), '[]'))
  from private.media_reviews r
  left join public.profiles p on p.id = r.uploader
  where r.id = p_id;
$$;

create or replace function private.health_service_label(p_service text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_service
    when 'media' then 'Upload media'
    when 'sentinel' then 'Pemantau sistem'
    when 'backup' then 'Backup'
    when 'notifier' then 'Notifier push'
    when 'janitor' then 'Pembersih storage'
    when 'auth-bridge' then 'Auth bridge'
    when 'nasabah-gateway' then 'Gateway nasabah'
    when 'rest' then 'API (PostgREST)'
    when 'auth' then 'Login staf (GoTrue)'
    when 'storage' then 'Storage'
    when 'realtime' then 'Realtime'
    when 'functions' then 'Edge Functions'
    when 'imgproxy' then 'Imgproxy'
    when 'kong' then 'Kong'
    when 'valkey' then 'Valkey'
    when 'pgbouncer' then 'PgBouncer'
    when 'db' then 'Database'
    when 'cs-console' then 'Web CS'
    when 'integration' then 'Gateway integrasi'
    when 'link-preview' then 'Pratinjau link'
    when 'classifier' then 'Klasifikasi gambar'
    when 'clamav' then 'Pemindai antivirus'
    when 'research' then 'Riset'
    when 'share-link' then 'Tautan berbagi'
    when 'image-signals' then 'Teks, QR & gambar berulang'
    else p_service
  end;
$$;

update private.settings
   set value = (select jsonb_agg(distinct x order by x)
                from jsonb_array_elements_text(value || '["image-signals"]') x)
 where key = 'health.expected_services';

select cron.schedule('media-signals-purge', '41 3 * * *',
  $$delete from private.media_signal_jobs where status <> 'pending' and done_at < now() - interval '7 days';
    delete from private.media_signals where created_at < now() - interval '30 days'$$);

revoke execute on function private.media_signals_defaults() from public;
revoke execute on function private.media_signals_config() from public;
revoke execute on function private.phash_distance(bigint, bigint) from public;
revoke execute on function private.phash_usable(bigint) from public;
revoke execute on function private.media_object_uploader(text) from public;
revoke execute on function private.media_signals_enqueue() from public;
revoke execute on function private.media_signals_blocklist_on_remove() from public;
revoke execute on function private.media_signals_evaluate(private.media_signal_jobs, bigint, text, text[]) from public;
revoke execute on function public.media_signals_claim(text, integer, integer) from public, anon, authenticated;
revoke execute on function public.media_signals_report(bigint, jsonb) from public, anon, authenticated;
revoke execute on function cs.check_media_signals(jsonb) from public;
revoke execute on function cs.media_signals_view() from public;
revoke execute on function cs_api.media_signals() from public;
revoke execute on function cs_api.compliance_set_media_signals(jsonb, text) from public;

grant execute on function public.media_signals_claim(text, integer, integer) to service_role;
grant execute on function public.media_signals_report(bigint, jsonb) to service_role;
grant execute on function cs_api.media_signals() to authenticated;
grant execute on function cs_api.compliance_set_media_signals(jsonb, text) to authenticated;
