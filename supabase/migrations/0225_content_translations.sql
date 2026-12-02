create table private.content_translations (
  kind           text not null check (kind in ('banner', 'campaign', 'announcement', 'legal')),
  ref_id         uuid not null,
  lang           text not null default 'en' check (lang = 'en'),
  title          text check (char_length(title) between 1 and 150),
  body           text check (char_length(body) <= 100000),
  cta_label      text check (char_length(cta_label) between 1 and 24),
  change_summary text check (char_length(change_summary) <= 2000),
  updated_by     uuid not null,
  updated_at     timestamptz not null default now(),
  primary key (kind, ref_id, lang)
);
alter table private.content_translations enable row level security;
revoke all on private.content_translations from public, anon, authenticated;

create or replace function private.content_lang(p_language text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when lower(btrim(coalesce(p_language, ''))) ~ '^en([-_][a-z0-9]+)*$' then 'en' else 'id' end;
$$;

create or replace function private.content_translations_view(p_kind text, p_ref uuid, p_with_body boolean)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select jsonb_build_object('en', jsonb_strip_nulls(jsonb_build_object(
      'title', t.title, 'body', case when p_with_body then t.body end, 'cta_label', t.cta_label,
      'change_summary', t.change_summary, 'updated_at', t.updated_at, 'updated_by', cs.staff_ref(t.updated_by))))
    from private.content_translations t
    where t.kind = p_kind and t.ref_id = p_ref and t.lang = 'en'), '{}'::jsonb);
$$;

create or replace function private.legal_translation(p_document uuid, p_lang text)
returns private.content_translations
language sql
stable
security definer
set search_path = ''
as $$
  select t.*
  from cs.legal_drafts d
  join private.content_translations t on t.kind = 'legal' and t.ref_id = d.id and t.lang = 'en'
  where p_lang = 'en' and d.document_id = p_document
  limit 1;
$$;

create or replace function private.content_translations_forget()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from private.content_translations t where t.kind = tg_argv[0] and t.ref_id = old.id;
  return null;
end;
$$;

create trigger app_banners_translations_forget
  after delete on private.app_banners
  for each row execute function private.content_translations_forget('banner');
create trigger community_campaigns_translations_forget
  after delete on cs.community_campaigns
  for each row execute function private.content_translations_forget('campaign');
create trigger community_posts_translations_forget
  after delete on cs.community_posts
  for each row execute function private.content_translations_forget('announcement');
create trigger legal_drafts_translations_forget
  after delete on cs.legal_drafts
  for each row execute function private.content_translations_forget('legal');

create or replace function cs_api.save_content_translation(
  p_kind           text,
  p_ref_id         uuid,
  p_title          text default null,
  p_body           text default null,
  p_cta_label      text default null,
  p_change_summary text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me      uuid;
  v_title   text := nullif(btrim(coalesce(p_title, '')), '');
  v_body    text := nullif(btrim(coalesce(p_body, '')), '');
  v_cta     text := nullif(btrim(coalesce(p_cta_label, '')), '');
  v_summary text := nullif(btrim(coalesce(p_change_summary, '')), '');
  v_empty   boolean;
  b         private.app_banners;
  m         cs.community_campaigns;
  c         cs.community_posts;
  d         cs.legal_drafts;
begin
  v_empty := v_title is null and v_body is null and v_cta is null and v_summary is null;
  case p_kind
    when 'banner' then
      v_me := cs.require_agent('{cs_super_admin,product}');
      select * into b from private.app_banners x where x.id = p_ref_id for update;
      if b.id is null then
        perform private.api_error(404, 'banner_not_found', 'Banner tidak ditemukan');
      end if;
      if v_summary is not null then
        perform private.api_error(400, 'invalid_translation', 'Ringkasan perubahan hanya untuk dokumen hukum');
      end if;
      if not v_empty then
        if v_title is null or char_length(v_title) > 120 then
          perform private.api_error(400, 'invalid_title', 'Judul bahasa Inggris 1–120 karakter');
        end if;
        if btrim(b.body) <> '' and v_body is null then
          perform private.api_error(400, 'invalid_body', 'Isi bahasa Inggris wajib diisi karena isi bahasa Indonesia terisi');
        end if;
        if char_length(coalesce(v_body, '')) > (case when b.display = 'strip' then 300 else 5000 end) then
          perform private.api_error(400, 'invalid_body',
            format('Isi bahasa Inggris maksimal %s karakter', case when b.display = 'strip' then 300 else 5000 end));
        end if;
        if b.cta_label is null and v_cta is not null then
          perform private.api_error(400, 'invalid_cta', 'Label tombol bahasa Inggris hanya bila label tombol terisi');
        end if;
        if b.cta_label is not null and v_cta is null then
          perform private.api_error(400, 'invalid_cta', 'Label tombol bahasa Inggris wajib diisi');
        end if;
        if char_length(coalesce(v_cta, '')) > 24 then
          perform private.api_error(400, 'invalid_cta', 'Label tombol bahasa Inggris maksimal 24 karakter');
        end if;
      end if;
    when 'campaign' then
      v_me := cs.require_community('{community.post}');
      select * into m from cs.community_campaigns x where x.id = p_ref_id for update;
      if m.id is null then
        perform private.api_error(404, 'campaign_not_found', 'Notifikasi tidak ditemukan');
      end if;
      if m.created_by <> v_me then
        perform private.api_error(403, 'not_campaign_owner', 'Hanya pembuat yang bisa mengubah draf ini');
      end if;
      if m.status not in ('draft', 'rejected') then
        perform private.api_error(409, 'invalid_status', 'Notifikasi ini tidak bisa diubah lagi');
      end if;
      if v_cta is not null or v_summary is not null then
        perform private.api_error(400, 'invalid_translation', 'Notifikasi hanya punya judul dan isi');
      end if;
      if not v_empty then
        if v_title is null or char_length(v_title) not between 3 and 120 then
          perform private.api_error(400, 'invalid_title', 'Judul bahasa Inggris 3–120 karakter');
        end if;
        if v_body is null or char_length(v_body) not between 3 and 500 then
          perform private.api_error(400, 'invalid_body', 'Isi bahasa Inggris 3–500 karakter');
        end if;
        perform private.validate_text(v_title || ' ' || v_body, 'message');
        perform private.apply_content_policy(v_title || ' ' || v_body);
      end if;
    when 'announcement' then
      v_me := cs.require_community('{community.post}');
      select * into c from cs.community_posts x where x.id = p_ref_id for update;
      if c.id is null then
        perform private.api_error(404, 'post_not_found', 'Postingan tidak ditemukan');
      end if;
      if c.kind <> 'announcement' then
        perform private.api_error(400, 'invalid_translation', 'Hanya judul pengumuman yang bisa diterjemahkan');
      end if;
      if c.created_by <> v_me then
        perform private.api_error(403, 'not_post_owner', 'Hanya pembuat yang bisa mengubah draf ini');
      end if;
      if c.status not in ('draft', 'rejected', 'failed') then
        perform private.api_error(409, 'invalid_status', 'Postingan ini tidak bisa diubah lagi');
      end if;
      if v_body is not null or v_cta is not null or v_summary is not null then
        perform private.api_error(400, 'invalid_translation', 'Hanya judul pengumuman yang bisa diterjemahkan');
      end if;
      if not v_empty then
        if char_length(v_title) not between 3 and 80 then
          perform private.api_error(400, 'invalid_title', 'Judul bahasa Inggris 3–80 karakter');
        end if;
        perform private.validate_text(v_title, 'post');
        perform private.apply_content_policy(v_title);
      end if;
    when 'legal' then
      v_me := cs.require_agent('{compliance}');
      select * into d from cs.legal_drafts x where x.id = p_ref_id for update;
      if d.id is null or d.status = 'deleted' then
        perform private.api_error(404, 'legal_draft_not_found', 'Draf tidak ditemukan');
      end if;
      if d.status not in ('draft', 'rejected') then
        perform private.api_error(409, 'legal_draft_locked', 'Draf yang sedang ditinjau atau sudah terbit tidak bisa diubah');
      end if;
      if v_cta is not null then
        perform private.api_error(400, 'invalid_translation', 'Dokumen hukum tidak punya label tombol');
      end if;
      if not v_empty then
        if v_title is null or char_length(v_title) not between 3 and 150 then
          perform private.api_error(400, 'invalid_title', 'Judul bahasa Inggris 3–150 karakter');
        end if;
        if v_body is null or char_length(v_body) not between 50 and 100000 then
          perform private.api_error(400, 'invalid_body', 'Isi bahasa Inggris 50–100.000 karakter');
        end if;
        if char_length(coalesce(v_summary, '')) > 2000 then
          perform private.api_error(400, 'invalid_change_summary', 'Ringkasan perubahan bahasa Inggris maksimal 2.000 karakter');
        end if;
      end if;
      update cs.legal_drafts x set updated_by = v_me, updated_at = now() where x.id = d.id;
    else
      perform private.api_error(400, 'invalid_translation_kind', 'Jenis konten: banner, campaign, announcement, atau legal');
  end case;

  if v_empty then
    delete from private.content_translations t where t.kind = p_kind and t.ref_id = p_ref_id and t.lang = 'en';
  else
    insert into private.content_translations as t (kind, ref_id, lang, title, body, cta_label, change_summary, updated_by)
    values (p_kind, p_ref_id, 'en', v_title, v_body, v_cta, v_summary, v_me)
    on conflict (kind, ref_id, lang) do update
      set title = excluded.title, body = excluded.body, cta_label = excluded.cta_label,
          change_summary = excluded.change_summary, updated_by = excluded.updated_by, updated_at = now();
  end if;
  perform cs.audit('content.translation_save', null, null,
                   jsonb_build_object('kind', p_kind, 'ref', p_ref_id, 'lang', 'en', 'removed', v_empty));

  return case p_kind
    when 'banner' then private.app_banner_view(b)
    when 'campaign' then cs.community_campaign_view(p_ref_id)
    when 'announcement' then cs.community_post_view(p_ref_id)
    else cs.legal_draft_view(p_ref_id, true) end;
end;
$$;

create or replace function cs.community_campaign_view(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', m.id, 'account', cs.community_account_ref(m.account_id), 'title', m.title, 'body', m.body,
    'link_post', case when m.link_post_id is not null then (
                   select jsonb_build_object('id', c.id, 'title', c.title, 'body', left(c.body, 140), 'post_id', c.post_id)
                   from cs.community_posts c where c.id = m.link_post_id) end,
    'link_url', m.link_url, 'audience', m.audience, 'audience_stock', m.audience_stock,
    'audience_days', m.audience_days, 'audience_platform', m.audience_platform,
    'audience_account', case when m.audience_account is not null then cs.community_account_ref(m.audience_account) end,
    'status', m.status, 'send_at', m.send_at,
    'created_by', cs.staff_ref(m.created_by), 'created_at', m.created_at, 'updated_at', m.updated_at,
    'submitted_at', m.submitted_at, 'reviewed_by', cs.staff_ref(m.reviewed_by), 'reviewed_at', m.reviewed_at,
    'review_note', m.review_note, 'started_at', m.started_at, 'finished_at', m.finished_at,
    'recipients', m.recipients, 'version', m.version)
    || private.notification_event_stats('campaign', m.id, m.recipients)
    || jsonb_build_object('translations', private.content_translations_view('campaign', m.id, true))
  from cs.community_campaigns m
  where m.id = p_id;
$$;

create or replace function cs.community_post_view(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', c.id, 'account', cs.community_account_ref(c.account_id), 'kind', c.kind, 'title', c.title,
    'body', c.body, 'attachments', c.attachments,
    'pin_scope', c.pin_scope, 'pin_stock', c.pin_stock, 'pin_until', c.pin_until,
    'pinned', c.status = 'published' and c.pin_scope is not null and c.unpinned_at is null
              and (c.pin_until is null or c.pin_until > now()) and p.deleted_at is null,
    'notify', c.notify, 'status', c.status, 'publish_at', c.publish_at, 'post_id', c.post_id,
    'post', case when p.id is not null then jsonb_build_object(
              'like_count', p.like_count, 'comment_count', p.comment_count,
              'deleted', p.deleted_at is not null, 'moderation_status', p.moderation_status) end,
    'campaign', (select jsonb_build_object('id', m.id, 'status', m.status, 'recipients', m.recipients)
                 from cs.community_campaigns m where m.id = c.campaign_id),
    'created_by', cs.staff_ref(c.created_by), 'created_at', c.created_at, 'updated_at', c.updated_at,
    'submitted_at', c.submitted_at, 'reviewed_by', cs.staff_ref(c.reviewed_by), 'reviewed_at', c.reviewed_at,
    'review_note', c.review_note, 'published_at', c.published_at, 'error', c.error, 'version', c.version)
    || jsonb_build_object('translations', private.content_translations_view('announcement', c.id, true))
  from cs.community_posts c
  left join public.posts p on p.id = c.post_id
  where c.id = p_id;
$$;

create or replace function cs.legal_draft_view(p_id uuid, p_with_body boolean default false)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', d.id, 'kind', d.kind, 'title', d.title,
    'body', case when p_with_body then d.body end,
    'body_length', char_length(d.body),
    'change_summary', d.change_summary, 'effective_at', d.effective_at, 'status', d.status,
    'created_by', cs.agent_name(d.created_by), 'created_by_id', d.created_by, 'created_at', d.created_at,
    'updated_by', cs.agent_name(d.updated_by), 'updated_by_id', d.updated_by, 'updated_at', d.updated_at,
    'submitted_by', cs.agent_name(d.submitted_by), 'submitted_by_id', d.submitted_by, 'submitted_at', d.submitted_at,
    'reviewed_by', cs.agent_name(d.reviewed_by), 'reviewed_at', d.reviewed_at, 'review_note', d.review_note,
    'document_id', d.document_id))
    || jsonb_build_object('translations', private.content_translations_view('legal', d.id, p_with_body))
  from cs.legal_drafts d
  where d.id = p_id;
$$;

create or replace function cs.legal_document_view(p_id uuid, p_with_body boolean default false)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', d.id, 'kind', d.kind, 'version', d.version, 'title', d.title,
    'body', case when p_with_body then d.body end,
    'change_summary', d.change_summary, 'effective_at', d.effective_at, 'created_at', d.created_at,
    'created_by', cs.agent_name(d.created_by), 'approved_by', cs.agent_name(d.approved_by),
    'in_effect', d.effective_at <= now(),
    'accepted', (select count(*) from public.user_consents c
                 join public.profiles p on p.id = c.user_id and p.deleted_at is null
                 where c.document_id = d.id)))
    || jsonb_build_object('translations', private.content_translations_view('legal',
         (select dr.id from cs.legal_drafts dr where dr.document_id = d.id limit 1), p_with_body))
  from public.legal_documents d
  where d.id = p_id;
$$;

create or replace function private.app_banner_view(b private.app_banners)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', b.id, 'title', b.title, 'body', b.body, 'link_url', b.link_url, 'level', b.level,
    'display', b.display, 'image_path', b.image_path, 'image_url', b.image_url, 'cta_label', b.cta_label,
    'frequency', b.frequency, 'audience', b.audience, 'audience_days', b.audience_days,
    'starts_at', b.starts_at, 'ends_at', b.ends_at, 'platforms', to_jsonb(b.platforms),
    'min_app_version', b.min_app_version, 'max_app_version', b.max_app_version,
    'dismissible', b.dismissible, 'priority', b.priority,
    'status', case when b.ends_at is not null and b.ends_at <= now() then 'ended'
                   when b.starts_at > now() then 'scheduled'
                   else 'active' end,
    'stats', private.app_banner_stats(b.id),
    'created_by', cs.staff_ref(b.created_by), 'updated_by', cs.staff_ref(b.updated_by),
    'created_at', b.created_at, 'updated_at', b.updated_at)
    || jsonb_strip_nulls(jsonb_build_object('image_ratio', b.image_ratio))
    || jsonb_build_object('translations', private.content_translations_view('banner', b.id, true))
    || coalesce((select jsonb_build_object('notice', cs.app_notice_view(x))
                 from private.app_notices x where x.banner_id = b.id
                 order by x.created_at desc limit 1), '{}'::jsonb);
$$;

drop function private.client_banners(text, text, uuid);
drop function public.get_client_config(text, text);
drop function public.get_app_notice(uuid);
drop function public.get_legal_documents();
drop function public.get_pending_consents();
drop function public.get_pinned_posts(text, text);

create or replace function private.client_banners(p_platform text, p_version text, p_user uuid, p_lang text default 'id')
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'title', coalesce(tr.title, x.title), 'body', coalesce(tr.body, x.body),
           'link_url', case when private.banner_link_visible(x.link_url) then x.link_url end,
           'level', x.level, 'dismissible', x.dismissible, 'priority', x.priority,
           'starts_at', x.starts_at, 'ends_at', x.ends_at,
           'display', x.display, 'image_url', x.image_url,
           'cta_label', case when private.banner_link_visible(x.link_url) then coalesce(tr.cta_label, x.cta_label) end,
           'frequency', x.frequency)
           || jsonb_strip_nulls(jsonb_build_object('image_ratio', x.image_ratio, 'seen_at', h.seen_at,
                                                   'dismissed_at', h.dismissed_at))
           order by x.priority desc, x.starts_at desc, x.id), '[]')
  from (
    select b.*
    from private.app_banners b
    where b.starts_at <= now()
      and (b.ends_at is null or b.ends_at > now())
      and (cardinality(b.platforms) = 0 or p_platform = any (b.platforms))
      and (b.min_app_version is null
           or (p_version is not null and private.version_parts(p_version) >= private.version_parts(b.min_app_version)))
      and (b.max_app_version is null
           or (p_version is not null and private.version_parts(p_version) <= private.version_parts(b.max_app_version)))
      and (b.audience = 'all'
           or (p_user is not null
               and exists (select 1 from public.profiles p
                           where p.id = p_user
                             and p.created_at >= now() - make_interval(days => b.audience_days))))
    order by b.priority desc, b.starts_at desc, b.id
    limit 10
  ) x
  left join private.content_translations tr
    on p_lang = 'en' and tr.kind = 'banner' and tr.ref_id = x.id and tr.lang = 'en'
  left join lateral (
    select greatest(max(e.created_at) filter (where e.event = 'impression'),
                    (select max(ne.created_at)
                     from public.notifications nt
                     join private.notification_events ne on ne.notification_id = nt.id and ne.user_id = p_user
                     where p_user is not null
                       and nt.user_id = p_user
                       and nt.payload ? 'banner_id'
                       and nt.payload ->> 'banner_id' = x.id::text
                       and ne.event in ('opened', 'tapped'))) as seen_at,
           max(e.created_at) filter (where e.event = 'dismiss') as dismissed_at
    from private.app_banner_events e
    where p_user is not null
      and e.banner_id = x.id
      and e.user_id = p_user
      and e.event in ('impression', 'dismiss')
  ) h on true;
$$;

create or replace function public.get_client_config(
  p_platform    text default null,
  p_app_version text default null,
  p_language    text default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user     uuid := case when coalesce(auth.role(), '') = 'authenticated' then auth.uid() end;
  v_platform text := lower(nullif(btrim(coalesce(p_platform, '')), ''));
  v_version  text := nullif(btrim(coalesce(p_app_version, '')), '');
  v_min      text;
begin
  if v_platform is not null and v_platform <> all (private.client_platforms()) then
    perform private.api_error(400, 'invalid_platform', 'Platform harus android, ios, web, windows, macos, atau linux');
  end if;
  if v_version is not null and private.version_parts(v_version) is null then
    perform private.api_error(400, 'invalid_version', 'Versi aplikasi harus berformat angka, mis. 2.4.1');
  end if;
  select v.min_version into v_min from private.client_versions v where v.platform = v_platform;

  return jsonb_build_object(
    'social_enabled', private.social_enabled(),
    'flags', coalesce((select jsonb_object_agg(f.key, private.flag_enabled(f, v_user, v_platform, v_version))
                       from private.feature_flags f), '{}')
             || jsonb_build_object('post_links', private.share_links_ready()),
    'min_version', coalesce((select jsonb_object_agg(v.platform, v.min_version) from private.client_versions v), '{}'),
    'update_required', coalesce(v_min is not null and v_version is not null
                                and private.version_parts(v_version) < private.version_parts(v_min), false),
    'banners', private.client_banners(v_platform, v_version, v_user, private.content_lang(p_language)),
    'config', jsonb_build_object(
      'edit_minutes', private.setting_num('content.edit_minutes', 15),
      'message_reactions', to_jsonb(private.message_reaction_emojis()),
      'post_reactions', to_jsonb(private.message_reaction_emojis()),
      'search_min_length', private.setting_num('search.min_query_length', 2),
      'notification_types', to_jsonb(private.notification_pref_types()),
      'notification_aggregate_minutes', private.setting_num('notifications.aggregate_minutes', 60),
      'trending_windows', '["24h", "7d"]'::jsonb,
      'account_rejoin_cooldown_hours', greatest(private.setting_num('account.rejoin_cooldown_hours', 72), 0),
      'viewer_id', v_user,
      'server_time', now()));
end;
$$;

create or replace function cs.community_send_batch(p_id uuid, p_size integer default 5000)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  m       cs.community_campaigns;
  v_post  uuid;
  v_count integer;
  v_last  text;
  v_tr    private.content_translations;
begin
  select * into m from cs.community_campaigns where id = p_id for update;
  if m.status is distinct from 'sending' then
    return 0;
  end if;
  select c.post_id into v_post from cs.community_posts c where c.id = m.link_post_id;
  select * into v_tr from private.content_translations t
   where t.kind = 'campaign' and t.ref_id = m.id and t.lang = 'en';

  with batch as (
    select p.id
    from public.profiles p
    where p.deleted_at is null
      and p.olt_user_id not like 'official:%' and p.olt_user_id not like 'cs-staff:%'
      and (m.last_user_id is null or p.id > m.last_user_id)
      and cs.community_audience_match(p.id, m.audience, m.audience_stock, m.audience_days, m.audience_platform,
                                      m.audience_account)
    order by p.id
    limit greatest(p_size, 1)
  ), sent as (
    insert into public.notifications (user_id, actor_id, type, payload)
    select b.id, m.account_id, 'announcement',
           jsonb_strip_nulls(jsonb_build_object('campaign_id', m.id, 'title', m.title, 'body', m.body,
                                                'title_en', v_tr.title, 'body_en', v_tr.body,
                                                'post_id', v_post, 'url', m.link_url))
    from batch b
    returning user_id
  )
  select count(*)::integer, max(user_id::text) into v_count, v_last from sent;

  update cs.community_campaigns
     set recipients = recipients + v_count,
         last_user_id = coalesce(v_last::uuid, last_user_id),
         status = case when v_count < greatest(p_size, 1) then 'sent' else status end,
         finished_at = case when v_count < greatest(p_size, 1) then now() end,
         updated_at = now()
   where id = m.id
  returning * into m;
  if m.status = 'sent' then
    perform cs.audit('community.campaign_sent', null, null,
                     jsonb_build_object('campaign', m.id, 'recipients', m.recipients));
  end if;
  return v_count;
end;
$$;

create or replace function private.notification_push(n public.notifications)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name     text;
  v_username text;
  v_id       text;
  v_en       text;
  v_others   integer := n.event_count - 1;
  v_snippet  text := coalesce(n.payload ->> 'snippet', '');
  v_snip_en  text;
  v_room     text := nullif(btrim(coalesce(n.payload ->> 'room_name', '')), '');
  v_place    text;
  v_codes    text;
  v_more     integer;
  v_what_id  text;
  v_what_en  text;
  v_title    jsonb;
  v_body     jsonb;
  v_until    text;
  v_emoji    text;
  v_stock    text;
  v_self     boolean;
  v_subj_id  text;
  v_subj_en  text;
  v_move_en  text;
begin
  if n.type in ('like', 'follow', 'reply') then
    select coalesce(nullif(count(*)::integer, 0) - 1, v_others) into v_others
    from private.notification_actors a where a.notification_id = n.id;
  end if;
  select coalesce(nullif(btrim(p.display_name), ''), p.username::text), p.username::text into v_name, v_username
  from public.profiles p where p.id = n.actor_id;
  v_id := coalesce(v_name, 'Seseorang');
  v_en := coalesce(v_name, 'Someone');
  v_snip_en := case when v_snippet = '[lampiran]' then '[attachment]' else v_snippet end;
  v_body := jsonb_build_object('id', v_snippet, 'en', v_snip_en);

  case n.type
    when 'reply' then
      v_title := case
        when v_others > 0 and n.payload ->> 'scope' = 'comment'
          then jsonb_build_object('id', format('%s dan %s lainnya membalas komentar Anda', v_id, v_others),
                                  'en', format('%s and %s others replied to your comment', v_en, v_others))
        when v_others > 0
          then jsonb_build_object('id', format('%s dan %s lainnya membalas postingan Anda', v_id, v_others),
                                  'en', format('%s and %s others replied to your post', v_en, v_others))
        else jsonb_build_object('id', format('%s membalas Anda', v_id), 'en', format('%s replied to you', v_en)) end;
    when 'mention' then
      if n.payload ? 'room_id' then
        v_place := coalesce('$' || nullif(n.payload ->> 'stock_code', ''), v_room, 'room saham');
        v_title := jsonb_build_object('id', format('%s menyebut Anda di %s', v_id, v_place),
                                      'en', format('%s mentioned you in %s', v_en, v_place));
      else
        v_title := jsonb_build_object('id', format('%s menyebut Anda', v_id), 'en', format('%s mentioned you', v_en));
      end if;
    when 'like' then
      v_emoji := coalesce(nullif(n.payload ->> 'emoji', ''), '👍');
      v_title := case
        when v_others > 0 and v_emoji <> '👍'
          then jsonb_build_object('id', format('%s dan %s lainnya menanggapi konten Anda', v_id, v_others),
                                  'en', format('%s and %s others reacted to your content', v_en, v_others))
        when v_others > 0
          then jsonb_build_object('id', format('%s dan %s lainnya menyukai konten Anda', v_id, v_others),
                                  'en', format('%s and %s others liked your content', v_en, v_others))
        when v_emoji <> '👍'
          then jsonb_build_object('id', format('%s menanggapi konten Anda dengan %s', v_id, v_emoji),
                                  'en', format('%s reacted %s to your content', v_en, v_emoji))
        else jsonb_build_object('id', format('%s menyukai konten Anda', v_id),
                                'en', format('%s liked your content', v_en)) end;
    when 'follow' then
      v_title := jsonb_build_object('id', format('%s mulai mengikuti Anda', v_id),
                                    'en', format('%s started following you', v_en));
      v_body := '""';
    when 'message' then
      if n.payload ->> 'room_type' = 'support' then
        v_title := to_jsonb(coalesce(v_room, cs.setting('brand.support_name') #>> '{}', 'Customer Service'));
      elsif n.payload ->> 'room_type' = 'group' then
        v_title := to_jsonb(coalesce(v_room, v_id));
        v_body := jsonb_build_object('id', format('%s: %s', v_id, v_snippet), 'en', format('%s: %s', v_en, v_snip_en));
      elsif n.event_count > 1 then
        v_title := jsonb_build_object('id', format('%s · %s pesan baru', v_id, n.event_count),
                                      'en', format('%s · %s new messages', v_en, n.event_count));
      else
        v_title := jsonb_build_object('id', v_id, 'en', v_en);
      end if;
    when 'announcement' then
      v_title := case
        when nullif(btrim(coalesce(n.payload ->> 'title', '')), '') is null
          then jsonb_build_object('id', format('%s membuat pengumuman', v_id),
                                  'en', format('%s posted an announcement', v_en))
        else jsonb_build_object('id', n.payload ->> 'title',
                                'en', coalesce(nullif(btrim(coalesce(n.payload ->> 'title_en', '')), ''),
                                               n.payload ->> 'title')) end;
      v_body := jsonb_build_object('id', coalesce(n.payload ->> 'body', ''),
                                   'en', coalesce(nullif(n.payload ->> 'body_en', ''), n.payload ->> 'body', ''));
    when 'followed_post' then
      v_title := jsonb_build_object('id', format('%s membuat postingan baru', v_id),
                                    'en', format('%s shared a new post', v_en));
    when 'watchlist_digest' then
      select string_agg('$' || t.code, ', ' order by t.ord) into v_codes
      from jsonb_array_elements_text(coalesce(n.payload -> 'stocks', '[]')) with ordinality as t(code, ord);
      v_more := greatest(coalesce((n.payload ->> 'stock_count')::integer, 0)
                         - jsonb_array_length(coalesce(n.payload -> 'stocks', '[]')), 0);
      v_title := '{"id": "Ringkasan saham pantauan", "en": "Watchlist digest"}';
      v_body := jsonb_build_object(
        'id', format('%s postingan baru tentang %s', n.payload ->> 'post_count', coalesce(v_codes, 'saham pantauan'))
              || case when v_more > 0 then format(', dan %s saham lainnya', v_more) else '' end,
        'en', format('%s new posts about %s', n.payload ->> 'post_count', coalesce(v_codes, 'your watchlist'))
              || case when v_more > 0 then format(' and %s more', v_more) else '' end);
    when 'moderation' then
      if n.payload ->> 'target_type' = 'room' then
        v_place := coalesce('$' || nullif(n.payload ->> 'stock_code', ''), v_room, 'room saham');
        v_until := to_char((n.payload ->> 'until')::timestamptz at time zone 'Asia/Jakarta', 'DD/MM HH24:MI');
        if n.payload ->> 'state' = 'muted' then
          v_title := jsonb_build_object('id', format('Anda dibisukan moderator di %s', v_place),
                                        'en', format('A moderator muted you in %s', v_place));
          v_body := case when v_until is null then '{"id": "", "en": ""}'::jsonb
            else jsonb_build_object('id', format('Anda bisa mengirim pesan lagi setelah %s WIB', v_until),
                                    'en', format('You can send messages again after %s WIB', v_until)) end;
        else
          v_title := jsonb_build_object('id', format('Bisu Anda di %s dicabut', v_place),
                                        'en', format('Your mute in %s was lifted', v_place));
          v_body := '{"id": "Anda bisa mengirim pesan lagi di room ini", "en": "You can send messages in this room again"}'::jsonb;
        end if;
      else
        v_what_id := case n.payload ->> 'target_type' when 'post' then 'Postingan' when 'comment' then 'Komentar' else 'Pesan' end;
        v_what_en := case n.payload ->> 'target_type' when 'post' then 'post' when 'comment' then 'comment' else 'message' end;
        v_title := case when n.payload ->> 'state' = 'removed'
          then jsonb_build_object('id', v_what_id || ' Anda dihapus moderator',
                                  'en', format('Your %s was removed by a moderator', v_what_en))
          else jsonb_build_object('id', v_what_id || ' Anda disembunyikan moderator',
                                  'en', format('Your %s was hidden by a moderator', v_what_en)) end;
        v_body := case when coalesce((n.payload ->> 'appealable')::boolean, false)
          then '{"id": "Ketuk untuk melihat detail dan mengajukan banding", "en": "Tap to see details and appeal"}'::jsonb
          else '{"id": "Ketuk untuk melihat detail", "en": "Tap to see details"}'::jsonb end;
      end if;
    when 'idea' then
      v_stock := '$' || coalesce(n.payload ->> 'stock_code', '');
      v_self := n.actor_id is null or n.payload ->> 'author_id' = n.user_id::text;
      v_subj_id := format('Ide %s %s', v_stock, case when v_self then 'Anda' else 'dari @' || coalesce(v_username, '') end);
      v_subj_en := case when v_self then format('Your %s idea', v_stock)
                        else format('@%s''s %s idea', coalesce(v_username, ''), v_stock) end;
      v_move_en := coalesce(private.idea_pct_en((n.payload ->> 'change_pct')::numeric), '0.0%') || ' from the reference price';
      v_title := jsonb_build_object(
        'id', coalesce(nullif(n.payload ->> 'title', ''), v_subj_id),
        'en', case n.payload ->> 'status'
                when 'target_hit' then v_subj_en || ' hit its target'
                when 'stop_hit' then v_subj_en || ' hit its stop level'
                when 'expired' then v_subj_en || ' reached the end of its horizon'
                when 'closed' then v_subj_en || ' was closed by its author'
                else v_subj_en || ' was not scored' end);
      v_body := jsonb_build_object(
        'id', coalesce(n.payload ->> 'body', ''),
        'en', case n.payload ->> 'status'
                when 'target_hit' then format('Target %s reached on %s, %s.',
                  private.price_alert_num((n.payload ->> 'target_price')::numeric, 'en'),
                  private.idea_day_en((n.payload ->> 'resolved_date')::date), v_move_en)
                when 'stop_hit' then format('Stop level %s touched on %s, %s.',
                  private.price_alert_num((n.payload ->> 'stop_price')::numeric, 'en'),
                  private.idea_day_en((n.payload ->> 'resolved_date')::date), v_move_en)
                when 'expired' then format('After %s trading days, the price moved %s.', n.payload ->> 'days_used', v_move_en)
                when 'closed' then format('Closed on %s, the price moved %s.',
                  private.idea_day_en((n.payload ->> 'resolved_date')::date), v_move_en)
                else case n.payload ->> 'void_reason'
                  when 'post_removed' then 'The post is no longer available.'
                  when 'suspended' then 'The stock was not traded long enough during the idea horizon.'
                  when 'price_gap' then 'A corporate action or a price move beyond the exchange auto-rejection limit occurred.'
                  when 'no_data' then 'Price data for this stock is not available.'
                  when 'target_at_entry' then 'The target was already passed at the reference price.'
                  when 'stop_at_entry' then 'The stop level was already passed at the reference price.'
                  when 'moderator' then 'Cancelled by a moderator.'
                  when 'author_closed' then 'Closed by the author before the reference price was set.'
                  else '' end end);
    when 'appeal' then
      v_title := case when n.payload ->> 'status' = 'accepted'
        then '{"id": "Banding Anda diterima", "en": "Your appeal was accepted"}'::jsonb
        else '{"id": "Banding Anda ditolak", "en": "Your appeal was rejected"}'::jsonb end;
      v_body := case
        when n.payload ->> 'status' = 'accepted' and n.payload ->> 'target_type' = 'sanction'
          then '{"id": "Sanksi Anda telah dicabut.", "en": "Your sanction has been lifted."}'::jsonb
        when n.payload ->> 'status' = 'accepted'
          then '{"id": "Konten Anda telah dipulihkan.", "en": "Your content has been restored."}'::jsonb
        else '{"id": "Keputusan moderasi tetap berlaku.", "en": "The moderation decision stands."}'::jsonb end;
    when 'quote' then
      v_title := case when v_others > 0
        then jsonb_build_object('id', format('%s dan %s lainnya mengutip postingan Anda', v_id, v_others),
                                'en', format('%s and %s others quoted your post', v_en, v_others))
        else jsonb_build_object('id', format('%s mengutip postingan Anda', v_id),
                                'en', format('%s quoted your post', v_en)) end;
    else
      v_title := case when jsonb_typeof(n.payload -> 'title') = 'object' then n.payload -> 'title'
                      else coalesce(to_jsonb(nullif(btrim(coalesce(n.payload ->> 'title', '')), '')),
                                    '{"id": "Notifikasi baru", "en": "New notification"}'::jsonb) end;
      v_body := case when jsonb_typeof(n.payload -> 'body') = 'object' then n.payload -> 'body'
                     else coalesce(to_jsonb(n.payload ->> 'body'), v_body) end;
  end case;

  return private.push_enqueue(
    n.user_id, n.type, v_title, v_body,
    (select coalesce(jsonb_object_agg(e.key, e.value), '{}') from jsonb_each(n.payload) e
      where e.key not in ('title', 'body', 'snippet', 'excerpt', 'title_en', 'body_en', 'cta_label_en'))
      || jsonb_build_object('source', 'rendezvous_community', 'type', n.type, 'notification_id', n.id,
                            'actor_id', n.actor_id, 'actor_username', v_username),
    jsonb_build_object(
      'collapse_key', n.group_key,
      'priority', case when n.type in ('like', 'follow', 'followed_post', 'watchlist_digest') then 'normal' else 'high' end,
      'ref', case when n.payload ? 'campaign_id' then 'campaign:' || (n.payload ->> 'campaign_id') end,
      'ttl_seconds', case when n.type = 'price_alert' then 3600 end));
end;
$$;

create or replace function private.app_notice_payload(n private.app_notices)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'notice_id', n.id, 'banner_id', n.banner_id, 'title', n.title, 'body', private.notice_preview(n.body),
    'body_truncated', case when char_length(n.body) > 280 or char_length(t.body) > 280 then true end, 'level', n.level,
    'link_url', case when private.banner_link_visible(n.link_url) then n.link_url end,
    'cta_label', case when private.banner_link_visible(n.link_url) then n.cta_label end,
    'title_en', t.title, 'body_en', private.notice_preview(t.body),
    'cta_label_en', case when private.banner_link_visible(n.link_url) then t.cta_label end,
    'image_url', n.image_url, 'sent_at', coalesce(n.started_at, now())))
  from (select 1) one
  left join private.content_translations t
    on t.kind = 'banner' and t.ref_id = n.banner_id and t.lang = 'en';
$$;

create or replace function public.get_app_notice(p_id uuid, p_language text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid  uuid := case when coalesce(auth.role(), '') = 'authenticated' then auth.uid() end;
  v_lang text := private.content_lang(p_language);
  v_note public.notifications;
  v_full private.app_notices;
  v_tr   private.content_translations;
begin
  if v_uid is null then
    perform private.api_error(401, 'not_authenticated');
  end if;
  select * into v_note from public.notifications x
   where x.user_id = v_uid and x.payload ->> 'notice_id' = p_id::text
   order by x.created_at desc
   limit 1;
  if v_note.id is null then
    perform private.api_error(404, 'notice_not_found', 'Informasi ini tidak tersedia');
  end if;
  select * into v_full from private.app_notices a where a.id = p_id;
  if v_lang = 'en' then
    select * into v_tr from private.content_translations t
     where t.kind = 'banner' and t.ref_id = coalesce(v_full.banner_id, (v_note.payload ->> 'banner_id')::uuid)
       and t.lang = 'en';
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'id', p_id, 'notification_id', v_note.id,
    'title', coalesce(v_tr.title, v_full.title, v_note.payload ->> 'title'),
    'body', coalesce(v_tr.body, v_full.body, v_note.payload ->> 'body'),
    'language', case when v_tr.title is not null then 'en' else 'id' end,
    'level', v_note.payload ->> 'level',
    'link_url', case when private.banner_link_visible(v_note.payload ->> 'link_url') then v_note.payload ->> 'link_url' end,
    'cta_label', case when private.banner_link_visible(v_note.payload ->> 'link_url')
                      then coalesce(v_tr.cta_label, v_note.payload ->> 'cta_label') end,
    'image_url', v_note.payload ->> 'image_url', 'sent_at', coalesce(v_note.payload ->> 'sent_at', v_note.created_at::text)));
end;
$$;

create or replace function public.get_legal_documents(p_language text default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', d.id, 'kind', d.kind, 'version', d.version, 'title', coalesce(t.title, d.title),
    'body', coalesce(t.body, d.body), 'change_summary', coalesce(t.change_summary, d.change_summary),
    'language', case when t.title is not null then 'en' else 'id' end,
    'effective_at', d.effective_at,
    'required', d.kind = any (cs.legal_required_kinds()),
    'accepted', exists (select 1 from public.user_consents c where c.user_id = auth.uid() and c.document_id = d.id))
    order by array_position(cs.legal_kinds(), d.kind)), '[]')
  from (
    select distinct on (ld.kind) ld.*
    from public.legal_documents ld
    where ld.effective_at <= now()
    order by ld.kind, ld.version desc
  ) d
  left join lateral private.legal_translation(d.id, private.content_lang(p_language)) t on true;
$$;

create or replace function public.get_pending_consents(p_language text default null)
returns table (id uuid, kind text, version integer, title text, body text, effective_at timestamptz, language text)
language sql
stable
security definer
set search_path = ''
as $$
  select d.id, d.kind, d.version, coalesce(t.title, d.title), coalesce(t.body, d.body), d.effective_at,
         case when t.title is not null then 'en' else 'id' end
  from (
    select distinct on (ld.kind) ld.*
    from public.legal_documents ld
    where ld.effective_at <= now()
    order by ld.kind, ld.version desc
  ) d
  left join lateral private.legal_translation(d.id, private.content_lang(p_language)) t on true
  where d.kind = any (private.missing_consents(auth.uid()));
$$;

create or replace function public.get_pinned_posts(
  p_scope      text default 'global',
  p_stock_code text default null,
  p_language   text default null
)
returns table (kind text, title text, pinned_until timestamptz, post jsonb)
language sql
stable
security definer
set search_path = ''
as $$
  select c.kind, coalesce(t.title, c.title), c.pin_until, (select to_jsonb(f) from private.feed_posts(array[c.post_id]) f)
  from cs.community_posts c
  join public.posts p on p.id = c.post_id
  left join private.content_translations t
    on private.content_lang(p_language) = 'en' and c.kind = 'announcement'
       and t.kind = 'announcement' and t.ref_id = c.id and t.lang = 'en'
  where auth.uid() is not null
    and c.status = 'published' and c.pin_scope is not null and c.unpinned_at is null
    and (c.pin_until is null or c.pin_until > now())
    and p.deleted_at is null and p.moderation_status = 'visible'
    and ((coalesce(p_scope, 'global') = 'global' and c.pin_scope = 'global')
         or (p_scope = 'stock' and c.pin_scope = 'stock' and c.pin_stock = upper(btrim(coalesce(p_stock_code, '')))))
  order by (c.kind = 'announcement') desc, c.published_at desc
  limit 3;
$$;

revoke execute on function private.content_lang(text) from public;
revoke execute on function private.content_translations_view(text, uuid, boolean) from public;
revoke execute on function private.legal_translation(uuid, text) from public;
revoke execute on function private.content_translations_forget() from public;
revoke execute on function private.client_banners(text, text, uuid, text) from public;
revoke execute on function cs_api.save_content_translation(text, uuid, text, text, text, text) from public, anon;
revoke execute on function public.get_client_config(text, text, text) from public;
revoke execute on function public.get_app_notice(uuid, text) from public, anon;
revoke execute on function public.get_legal_documents(text) from public, anon;
revoke execute on function public.get_pending_consents(text) from public, anon;
revoke execute on function public.get_pinned_posts(text, text, text) from public, anon;

grant execute on function cs_api.save_content_translation(text, uuid, text, text, text, text) to authenticated;
grant execute on function public.get_client_config(text, text, text) to anon, authenticated;
grant execute on function public.get_app_notice(uuid, text) to authenticated;
grant execute on function public.get_legal_documents(text) to authenticated;
grant execute on function public.get_pending_consents(text) to authenticated;
grant execute on function public.get_pinned_posts(text, text, text) to authenticated;
