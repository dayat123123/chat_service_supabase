insert into cs.cs_settings (key, value, description) values
  ('market.holiday_notice',
   '{"enabled": true, "push_time": "16:30",
     "title": {"id": "Bursa libur {tanggal}", "en": "Market closed {tanggal}"},
     "body": {"id": "{libur}. Perdagangan dibuka kembali {buka}.", "en": "{libur}. Trading resumes {buka}."}}',
   'Pemberitahuan libur bursa ke nasabah: push di hari bursa terakhir sebelum libur pada jam kirim (WIB) dan strip banner sampai bursa buka lagi')
on conflict (key) do nothing;

create table private.holiday_notices (
  start_day  date primary key,
  last_day   date not null,
  reopen_day date not null,
  names      text[] not null,
  banner_id  uuid references private.app_banners (id) on delete set null,
  notice_id  uuid references private.app_notices (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint holiday_notices_days check (start_day <= last_day and last_day < reopen_day)
);
alter table private.holiday_notices enable row level security;
revoke all on private.holiday_notices from public, anon, authenticated;

create or replace function cs.check_market_setting(p_key text, p_value jsonb)
returns void
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_day      text;
  v_sessions jsonb;
  v_session  jsonb;
  v_prev     text;
  v_lang     text;
  v_text     text;
begin
  if p_key = 'market.sessions' then
    if jsonb_typeof(p_value) <> 'object'
       or (select count(*) from jsonb_object_keys(p_value) k where k in ('1', '2', '3', '4', '5', '6', '7')) <> 7
       or (select count(*) from jsonb_object_keys(p_value)) <> 7 then
      perform private.api_error(400, 'invalid_setting', 'Sesi perdagangan harus diisi untuk ketujuh hari');
    end if;
    for v_day in select k from jsonb_object_keys(p_value) k loop
      v_sessions := p_value -> v_day;
      if jsonb_typeof(v_sessions) <> 'array' or jsonb_array_length(v_sessions) > 3 then
        perform private.api_error(400, 'invalid_setting', 'Paling banyak 3 sesi perdagangan per hari');
      end if;
      v_prev := null;
      for v_session in select e from jsonb_array_elements(v_sessions) e loop
        if jsonb_typeof(v_session) <> 'array' or jsonb_array_length(v_session) <> 2
           or jsonb_typeof(v_session -> 0) <> 'string' or jsonb_typeof(v_session -> 1) <> 'string'
           or (v_session ->> 0) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
           or (v_session ->> 1) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
           or (v_session ->> 0) >= (v_session ->> 1) then
          perform private.api_error(400, 'invalid_setting', 'Jam sesi perdagangan harus HH:MM dan jam mulai sebelum jam selesai');
        end if;
        if v_prev is not null and (v_session ->> 0) < v_prev then
          perform private.api_error(400, 'invalid_setting', 'Sesi perdagangan harus berurutan dan tidak boleh bertumpuk');
        end if;
        v_prev := v_session ->> 1;
      end loop;
    end loop;
  elsif p_key = 'market.holiday_notice' then
    if jsonb_typeof(p_value) <> 'object'
       or (select array_agg(k order by k) from jsonb_object_keys(p_value) k) <> array['body', 'enabled', 'push_time', 'title']
       or jsonb_typeof(p_value -> 'enabled') <> 'boolean'
       or jsonb_typeof(p_value -> 'push_time') <> 'string'
       or (p_value ->> 'push_time') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
      perform private.api_error(400, 'invalid_setting', 'Pemberitahuan libur butuh saklar, jam kirim HH:MM, judul, dan isi');
    end if;
    foreach v_lang in array array['id', 'en'] loop
      v_text := p_value -> 'title' ->> v_lang;
      if jsonb_typeof(p_value -> 'title' -> v_lang) is distinct from 'string'
         or char_length(btrim(v_text)) not between 3 and 60 then
        perform private.api_error(400, 'invalid_setting', 'Judul pemberitahuan libur 3–60 karakter untuk bahasa Indonesia dan Inggris');
      end if;
      v_text := p_value -> 'body' ->> v_lang;
      if jsonb_typeof(p_value -> 'body' -> v_lang) is distinct from 'string'
         or char_length(btrim(v_text)) not between 1 and 200 then
        perform private.api_error(400, 'invalid_setting', 'Isi pemberitahuan libur 1–200 karakter untuk bahasa Indonesia dan Inggris');
      end if;
    end loop;
    if (select count(*) from jsonb_object_keys(p_value -> 'title')) <> 2
       or (select count(*) from jsonb_object_keys(p_value -> 'body')) <> 2 then
      perform private.api_error(400, 'invalid_setting', 'Pemberitahuan libur hanya berisi teks Indonesia dan Inggris');
    end if;
    if exists (select 1
               from unnest(array[p_value -> 'title' ->> 'id', p_value -> 'title' ->> 'en',
                                 p_value -> 'body' ->> 'id', p_value -> 'body' ->> 'en']) t,
                    regexp_matches(t, '\{[^}]*\}', 'g') m
               where m[1] not in ('{libur}', '{tanggal}', '{buka}')) then
      perform private.api_error(400, 'invalid_setting', 'Isian otomatis yang bisa dipakai hanya {libur}, {tanggal}, dan {buka}');
    end if;
  end if;
end;
$$;

create or replace function cs.admin_editable(p_key text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_key in ('assignment.mode', 'ticket.auto_release_offline_minutes', 'ticket.auto_close_days', 'service.hours',
                   'alerts.unclaimed_minutes', 'alerts.p1_unclaimed_minutes', 'community.four_eyes',
                   'accounts.max_per_customer', 'ticket.reminder_hours', 'guest.enabled',
                   'notifications.watchlist_digest_time', 'banners.notice_four_eyes',
                   'security.mfa_required_roles', 'security.login_max_failures', 'security.login_lock_minutes',
                   'market.sessions', 'market.holiday_notice')
      or p_key like 'messages.%';
$$;

create or replace function cs.has_regular_sessions(p_day date)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_array_length(
           case when jsonb_typeof(cs.setting('market.sessions') -> extract(isodow from p_day)::integer::text) = 'array'
                then cs.setting('market.sessions') -> extract(isodow from p_day)::integer::text end) > 0, false);
$$;

create or replace function cs.is_market_holiday(p_day date)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select cs.has_regular_sessions(p_day) and exists (select 1 from cs.holidays h where h.day = p_day);
$$;

create or replace function cs.format_day(p_day date, p_language text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_language = 'en'
    then (array['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'])[extract(isodow from p_day)::integer]
         || ', ' || extract(day from p_day)::integer || ' '
         || (array['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
                   'November', 'December'])[extract(month from p_day)::integer]
         || ' ' || extract(year from p_day)::integer
    else (array['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'])[extract(isodow from p_day)::integer]
         || ', ' || extract(day from p_day)::integer || ' '
         || (array['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September',
                   'Oktober', 'November', 'Desember'])[extract(month from p_day)::integer]
         || ' ' || extract(year from p_day)::integer
  end;
$$;

create or replace function private.market_closure(p_start date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_reopen date;
  v_push   date;
  v_last   date;
  v_names  text[];
begin
  if p_start is null or not cs.is_market_holiday(p_start) then
    return null;
  end if;
  select min(d)::date into v_reopen
  from generate_series(p_start + 1, p_start + 60, interval '1 day') d
  where exists (select 1 from cs.market_sessions(d::date));
  if v_reopen is null then
    return null;
  end if;
  select max(d)::date into v_push
  from generate_series(p_start - 60, p_start - 1, interval '1 day') d
  where exists (select 1 from cs.market_sessions(d::date));
  select max(h.day) into v_last
  from cs.holidays h
  where h.day >= p_start and h.day < v_reopen and cs.has_regular_sessions(h.day);
  select array_agg(f.name order by f.first_day) into v_names
  from (select h.name, min(h.day) as first_day
        from cs.holidays h
        where h.day >= p_start and h.day < v_reopen and cs.has_regular_sessions(h.day)
        group by h.name) f;
  return jsonb_build_object(
    'start_day', p_start, 'last_day', v_last, 'reopen_day', v_reopen, 'push_day', v_push, 'names', to_jsonb(v_names));
end;
$$;

create or replace function private.holiday_notice_vars(p_closure jsonb, p_language text)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'libur', array_to_string(array(select jsonb_array_elements_text(p_closure -> 'names')), ', '),
    'tanggal', case when p_closure ->> 'start_day' = p_closure ->> 'last_day'
                    then cs.format_day((p_closure ->> 'start_day')::date, p_language)
                    else cs.format_day((p_closure ->> 'start_day')::date, p_language) || ' – '
                         || cs.format_day((p_closure ->> 'last_day')::date, p_language) end,
    'buka', cs.format_day((p_closure ->> 'reopen_day')::date, p_language));
$$;

create or replace function private.holiday_notice_render(p_template text, p_vars jsonb)
returns text
language sql
immutable
set search_path = ''
as $$
  select btrim(replace(replace(replace(p_template, '{libur}', p_vars ->> 'libur'), '{tanggal}', p_vars ->> 'tanggal'),
                       '{buka}', p_vars ->> 'buka'));
$$;

create or replace function private.holiday_notice_texts(p_closure jsonb, p_config jsonb)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'title', left(private.holiday_notice_render(p_config -> 'title' ->> 'id', v.id), 120),
    'body', left(private.holiday_notice_render(p_config -> 'body' ->> 'id', v.id), 300),
    'title_en', left(private.holiday_notice_render(p_config -> 'title' ->> 'en', v.en), 120),
    'body_en', left(private.holiday_notice_render(p_config -> 'body' ->> 'en', v.en), 300),
    'vars', jsonb_build_object('id', v.id, 'en', v.en))
  from (select private.holiday_notice_vars(p_closure, 'id') as id, private.holiday_notice_vars(p_closure, 'en') as en) v;
$$;

create or replace function private.holiday_notice_tick(p_at timestamptz default now())
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_config  jsonb := cs.setting('market.holiday_notice');
  v_today   date := cs.local_date(p_at);
  v_next    date;
  v_closure jsonb;
  v_texts   jsonb;
  v_banner  uuid;
  v_notice  uuid;
begin
  if v_config is null or not coalesce((v_config ->> 'enabled')::boolean, false)
     or not exists (select 1 from cs.market_sessions(v_today))
     or (p_at at time zone 'Asia/Jakarta')::time < (v_config ->> 'push_time')::time then
    return null;
  end if;
  select min(d)::date into v_next
  from generate_series(v_today + 1, v_today + 14, interval '1 day') d
  where cs.has_regular_sessions(d::date);
  v_closure := private.market_closure(v_next);
  if v_closure is null or exists (select 1 from private.holiday_notices n where n.start_day = v_next) then
    return null;
  end if;
  v_texts := private.holiday_notice_texts(v_closure, v_config);

  insert into private.app_banners (title, body, level, starts_at, ends_at, display, frequency, priority, audience)
  values (v_texts ->> 'title', v_texts ->> 'body', 'info', p_at,
          greatest(((v_closure ->> 'reopen_day')::date)::timestamp at time zone 'Asia/Jakarta', p_at + interval '1 hour'),
          'strip', 'every_open', 100, 'all')
  returning id into v_banner;
  insert into private.content_translations (kind, ref_id, lang, title, body, updated_by)
  values ('banner', v_banner, 'en', v_texts ->> 'title_en', v_texts ->> 'body_en', '00000000-0000-0000-0000-000000000000');
  insert into private.app_notices (banner_id, title, body, level, audience, status, send_at)
  values (v_banner, v_texts ->> 'title', v_texts ->> 'body', 'info', 'all', 'queued', p_at)
  returning id into v_notice;
  insert into private.holiday_notices (start_day, last_day, reopen_day, names, banner_id, notice_id)
  values (v_next, (v_closure ->> 'last_day')::date, (v_closure ->> 'reopen_day')::date,
          array(select jsonb_array_elements_text(v_closure -> 'names')), v_banner, v_notice);
  perform cs.audit('market.holiday_notice', null, null,
                   jsonb_build_object('start_day', v_next, 'reopen_day', v_closure ->> 'reopen_day',
                                      'banner', v_banner, 'notice', v_notice));
  return v_notice;
end;
$$;

create or replace function private.holiday_notice_upcoming(p_at timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_today date := cs.local_date(p_at);
  v_day   date;
  v_prev  date;
begin
  for v_day in
    select d::date from generate_series(v_today + 1, v_today + 400, interval '1 day') d
    where cs.is_market_holiday(d::date)
    order by d
  loop
    select max(d)::date into v_prev
    from generate_series(v_day - 14, v_day - 1, interval '1 day') d
    where cs.has_regular_sessions(d::date);
    if v_prev is null or not cs.is_market_holiday(v_prev) then
      return private.market_closure(v_day);
    end if;
  end loop;
  return null;
end;
$$;

create or replace function cs_api.holiday_notice_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me      uuid := cs.require_agent('{cs_super_admin}');
  v_config  jsonb := cs.setting('market.holiday_notice');
  v_closure jsonb := private.holiday_notice_upcoming(now());
begin
  return jsonb_build_object(
    'next', case when v_closure is not null then
      v_closure || jsonb_build_object(
        'push_at', ((v_closure ->> 'push_day')::date + (v_config ->> 'push_time')::time) at time zone 'Asia/Jakarta',
        'sent', exists (select 1 from private.holiday_notices n where n.start_day = (v_closure ->> 'start_day')::date))
        || private.holiday_notice_texts(v_closure, v_config)
    end,
    'recent', coalesce((
      select jsonb_agg(jsonb_build_object(
               'start_day', n.start_day, 'last_day', n.last_day, 'reopen_day', n.reopen_day, 'names', to_jsonb(n.names),
               'created_at', n.created_at, 'banner_id', n.banner_id, 'notice_id', n.notice_id,
               'status', a.status, 'recipients', coalesce(a.recipients, 0))
             order by n.start_day desc)
      from (select * from private.holiday_notices order by start_day desc limit 5) n
      left join private.app_notices a on a.id = n.notice_id), '[]'));
end;
$$;

select cron.schedule('holiday-notices', '*/5 * * * *', $$select private.holiday_notice_tick()$$);

revoke execute on function cs.check_market_setting(text, jsonb) from public;
revoke execute on function cs.admin_editable(text) from public;
revoke execute on function cs.has_regular_sessions(date) from public;
revoke execute on function cs.is_market_holiday(date) from public;
revoke execute on function cs.format_day(date, text) from public;
revoke execute on function private.market_closure(date) from public;
revoke execute on function private.holiday_notice_vars(jsonb, text) from public;
revoke execute on function private.holiday_notice_render(text, jsonb) from public;
revoke execute on function private.holiday_notice_texts(jsonb, jsonb) from public;
revoke execute on function private.holiday_notice_tick(timestamptz) from public;
revoke execute on function private.holiday_notice_upcoming(timestamptz) from public;
revoke execute on function cs_api.holiday_notice_overview() from public;

grant execute on function cs_api.holiday_notice_overview() to authenticated;
