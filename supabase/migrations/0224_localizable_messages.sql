create or replace function private.idea_pct_en(p_value numeric)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_value is null then null
              else case when p_value > 0 then '+' when p_value < 0 then '-' else '' end
                   || to_char(abs(p_value), 'FM9999990D0') || '%' end;
$$;

create or replace function private.idea_day_en(p_day date)
returns text
language sql
immutable
set search_path = ''
as $$
  select (array['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'])
           [extract(month from p_day)::integer] || ' ' || extract(day from p_day)::integer;
$$;

create or replace function private.price_alert_save(p_user uuid, p_id uuid, p_alert jsonb)
returns private.price_alerts
language plpgsql
security definer
set search_path = ''
as $$
declare
  c        jsonb := private.price_alerts_config();
  v_code   text := upper(btrim(coalesce(p_alert ->> 'stock_code', '')));
  v_kind   text := coalesce(p_alert ->> 'kind', '');
  v_note   text := nullif(btrim(regexp_replace(coalesce(p_alert ->> 'note', ''), '[[:cntrl:]]+', ' ', 'g')), '');
  v_today  date := (now() at time zone 'Asia/Jakarta')::date;
  v_target numeric;
  v_pct    numeric;
  v_dir    text;
  v_ref    numeric;
  v_days   integer;
  v_quote  jsonb;
  v_last   numeric;
  v_prev   numeric;
  v_move   numeric;
  v_active integer;
  v_same   integer;
  v_stocks integer;
  q        private.market_quotes;
  v_row    private.price_alerts;
begin
  if p_user is null then
    perform private.api_error(401, 'not_authenticated', 'Silakan masuk terlebih dahulu');
  end if;
  if p_id is not null and not exists (select 1 from private.price_alerts a where a.id = p_id and a.user_id = p_user) then
    perform private.api_error(404, 'price_alert_not_found', 'Alert tidak ditemukan');
  end if;
  if not (c ->> 'enabled')::boolean then
    perform private.api_error(403, 'price_alerts_disabled', 'Alert harga belum tersedia');
  end if;
  if jsonb_typeof(p_alert) is distinct from 'object' then
    perform private.api_error(400, 'invalid_price_alert', 'Isi alert tidak valid');
  end if;
  if v_code !~ '^[A-Z][A-Z0-9]{1,11}$' then
    perform private.api_error(400, 'invalid_alert_stock', 'Kode saham tidak valid');
  end if;
  if exists (select 1 from private.market_instruments m where m.code = v_code)
     or exists (select 1 from private.market_instrument_aliases a where a.alias = v_code) then
    perform private.api_error(400, 'alert_index_not_allowed', 'Indeks tidak bisa dipasangi alert');
  end if;
  if c -> 'excluded' ? v_code then
    perform private.api_error(400, 'alert_stock_excluded', 'Saham ini tidak bisa dipasangi alert');
  end if;
  if v_kind not in ('price_above', 'price_below', 'day_change', 'ref_change') then
    perform private.api_error(400, 'invalid_alert_kind', 'Jenis alert harus price_above, price_below, day_change, atau ref_change');
  end if;

  if v_kind in ('price_above', 'price_below') then
    if jsonb_typeof(p_alert -> 'target_price') is distinct from 'number' then
      perform private.api_error(400, 'invalid_alert_price', 'Isi harga target');
    end if;
    v_target := (p_alert ->> 'target_price')::numeric;
    if not private.idx_price_valid(v_target) or v_target >= 100000000 then
      perform private.api_error(400, 'invalid_alert_price', 'Harga target harus sesuai fraksi harga BEI');
    end if;
  else
    if jsonb_typeof(p_alert -> 'percent') is distinct from 'number' then
      perform private.api_error(400, 'invalid_alert_percent', 'Isi persentase perubahan');
    end if;
    v_pct := (p_alert ->> 'percent')::numeric;
    if v_pct < 0.5 or v_pct > 100 or v_pct <> round(v_pct, 1) then
      perform private.api_error(400, 'invalid_alert_percent', 'Persentase harus 0,5 sampai 100 dengan satu angka desimal');
    end if;
    v_dir := coalesce(nullif(p_alert ->> 'direction', ''), 'both');
    if v_dir not in ('up', 'down', 'both') then
      perform private.api_error(400, 'invalid_alert_direction', 'Arah harus up, down, atau both');
    end if;
  end if;

  v_quote := private.price_alert_quote(v_code);
  v_last := (v_quote ->> 'last')::numeric;
  v_prev := (v_quote ->> 'prev_close')::numeric;

  if v_kind = 'ref_change' then
    if coalesce(jsonb_typeof(p_alert -> 'ref_price'), 'null') = 'null' then
      v_ref := v_last;
      if v_ref is null then
        perform private.api_error(400, 'alert_ref_required', 'Harga saham ini belum tersedia. Isi harga acuan sendiri.');
      end if;
    else
      if jsonb_typeof(p_alert -> 'ref_price') <> 'number' then
        perform private.api_error(400, 'invalid_alert_ref', 'Harga acuan harus berupa angka');
      end if;
      v_ref := (p_alert ->> 'ref_price')::numeric;
      if not private.idx_price_valid(v_ref) or v_ref >= 100000000 then
        perform private.api_error(400, 'invalid_alert_ref', 'Harga acuan harus sesuai fraksi harga BEI');
      end if;
    end if;
  end if;

  if coalesce(jsonb_typeof(p_alert -> 'expiry_days'), 'null') = 'null' then
    v_days := private.price_alert_default_expiry(c);
  else
    if jsonb_typeof(p_alert -> 'expiry_days') <> 'number'
       or (p_alert ->> 'expiry_days')::numeric <> trunc((p_alert ->> 'expiry_days')::numeric)
       or not c -> 'expiry_days' @> jsonb_build_array((p_alert ->> 'expiry_days')::integer) then
      perform private.api_error(400, 'invalid_alert_expiry', 'Pilih masa berlaku yang tersedia');
    end if;
    v_days := (p_alert ->> 'expiry_days')::integer;
  end if;

  if char_length(coalesce(v_note, '')) > 120 then
    perform private.api_error(400, 'invalid_alert_note', 'Catatan maksimal 120 karakter');
  end if;

  if v_last is not null and not coalesce((v_quote ->> 'suspended')::boolean, false) then
    if v_kind = 'price_above' and v_last >= v_target
       or v_kind = 'price_below' and v_last <= v_target
       or v_kind = 'ref_change'
          and (v_dir in ('up', 'both') and v_last >= v_ref * (1 + v_pct / 100)
               or v_dir in ('down', 'both') and v_last <= v_ref * (1 - v_pct / 100)) then
      perform private.api_error(409, 'alert_already_met',
        jsonb_build_object('stock_code', v_code, 'price', trim_scale(v_last))::text);
    end if;
    if v_kind = 'day_change' and v_quote ->> 'source' = 'intraday' and (v_quote ->> 'trade_date')::date = v_today
       and v_prev > 0 then
      v_move := (v_last / v_prev - 1) * 100;
      if v_dir in ('up', 'both') and v_move >= v_pct or v_dir in ('down', 'both') and v_move <= -v_pct then
        perform private.api_error(409, 'alert_already_met',
          jsonb_build_object('stock_code', v_code, 'change_pct', round(v_move, 2))::text);
      end if;
    end if;
  end if;

  perform pg_advisory_xact_lock(hashtextextended('price_alert:' || p_user::text, 0));
  select count(*), count(*) filter (where a.stock_code = v_code),
         count(distinct a.stock_code) filter (where a.stock_code <> v_code)
    into v_active, v_same, v_stocks
  from private.price_alerts a
  where a.user_id = p_user and a.status = 'active' and a.expires_at > now() and a.id is distinct from p_id;
  if v_active >= (c ->> 'max_active')::integer then
    perform private.api_error(429, 'price_alert_limit', format('Maksimal %s alert aktif', c ->> 'max_active'));
  end if;
  if v_same >= (c ->> 'max_per_stock')::integer then
    perform private.api_error(429, 'price_alert_stock_limit',
      format('Maksimal %s alert aktif untuk satu saham', c ->> 'max_per_stock'));
  end if;
  if v_same = 0 and v_stocks >= (c ->> 'max_stocks')::integer then
    perform private.api_error(429, 'price_alert_stocks_limit',
      format('Maksimal %s saham berbeda yang bisa dipasangi alert', c ->> 'max_stocks'));
  end if;
  perform private.consume_rate_limit(p_user, 'price_alert');

  select * into q from private.market_quotes m where m.code = v_code and m.trade_date = v_today and not m.suspended;

  if p_id is null then
    insert into private.price_alerts (user_id, stock_code, kind, target_price, percent, direction, ref_price, note,
                                      expiry_days, armed_at, armed_date, base_high, base_low, expires_at)
    values (p_user, v_code, v_kind, v_target, v_pct, v_dir, v_ref, v_note, v_days, now(),
            q.trade_date, q.high, q.low, now() + make_interval(days => v_days))
    returning * into v_row;
  else
    update private.price_alerts a
       set stock_code = v_code, kind = v_kind, target_price = v_target, percent = v_pct, direction = v_dir,
           ref_price = v_ref, note = v_note, expiry_days = v_days, status = 'active', void_reason = null,
           armed_at = now(), armed_date = q.trade_date, base_high = q.high, base_low = q.low,
           expires_at = now() + make_interval(days => v_days), triggered_at = null, triggered_as_of = null,
           triggered_direction = null, triggered_price = null, triggered_base = null, triggered_change = null,
           updated_at = now()
     where a.id = p_id and a.user_id = p_user
    returning * into v_row;
  end if;
  return v_row;
end;
$$;

create or replace function private.idea_finish(
  p_post   uuid,
  p_status text,
  p_reason text default null,
  p_day    date default null,
  p_price  numeric default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  i          private.post_ideas;
  v_username text;
  v_payload  jsonb;
  v_follower uuid;
  v_day      text := to_char(now() at time zone 'Asia/Jakarta', 'YYYYMMDD');
begin
  update private.post_ideas p
     set status = p_status,
         void_reason = case when p_status = 'void' then p_reason end,
         resolved_date = p_day,
         result_price = p_price,
         change_pct = case when p_price is not null and p.entry_price > 0
                           then round((p_price - p.entry_price) / p.entry_price * 100, 2) end,
         resolved_at = now()
   where p.post_id = p_post and p.status in ('pending', 'open')
  returning * into i;
  if i.post_id is null then
    return;
  end if;

  select pr.username::text into v_username from public.profiles pr where pr.id = i.author_id;
  v_payload := jsonb_build_object('post_id', i.post_id, 'stock_code', i.stock_code, 'direction', i.direction,
                                  'status', i.status, 'void_reason', i.void_reason, 'change_pct', i.change_pct,
                                  'author_id', i.author_id, 'target_price', trim_scale(i.target_price),
                                  'stop_price', trim_scale(i.stop_price), 'resolved_date', i.resolved_date,
                                  'days_used', i.days_used, 'entry_price', trim_scale(i.entry_price),
                                  'result_price', trim_scale(i.result_price));
  if p_reason is distinct from 'post_removed' and p_reason is distinct from 'author_closed' then
    perform private.notify(i.author_id, null, 'idea', v_payload || private.idea_message(i, v_username, true),
                           'ideas:' || v_day);
  end if;
  for v_follower in select f.user_id from private.idea_followers f where f.post_id = i.post_id loop
    perform private.notify(v_follower, i.author_id, 'idea', v_payload || private.idea_message(i, v_username, false),
                           'ideas:' || v_day);
  end loop;
  delete from private.idea_followers f where f.post_id = i.post_id;
  update private.post_ideas set follower_count = 0 where post_id = i.post_id and follower_count <> 0;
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
      v_title := coalesce(to_jsonb(nullif(btrim(coalesce(n.payload ->> 'title', '')), '')),
                          jsonb_build_object('id', format('%s membuat pengumuman', v_id),
                                             'en', format('%s posted an announcement', v_en)));
      v_body := to_jsonb(coalesce(n.payload ->> 'body', ''));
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
      where e.key not in ('title', 'body', 'snippet', 'excerpt'))
      || jsonb_build_object('source', 'rendezvous_community', 'type', n.type, 'notification_id', n.id,
                            'actor_id', n.actor_id, 'actor_username', v_username),
    jsonb_build_object(
      'collapse_key', n.group_key,
      'priority', case when n.type in ('like', 'follow', 'followed_post', 'watchlist_digest') then 'normal' else 'high' end,
      'ref', case when n.payload ? 'campaign_id' then 'campaign:' || (n.payload ->> 'campaign_id') end,
      'ttl_seconds', case when n.type = 'price_alert' then 3600 end));
end;
$$;

create or replace function private.trade_share_event_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_msg jsonb := private.trade_share_event_message(new.action, new.reason);
begin
  if v_msg is null then
    return null;
  end if;
  perform private.notify(new.profile_id, null, 'trade_share',
                         jsonb_strip_nulls(jsonb_build_object('action', new.action, 'status', new.to_status,
                                                              'reason', new.reason, 'title', v_msg -> 'title',
                                                              'body', v_msg -> 'body')),
                         null);
  perform private.trade_share_push(new.profile_id, 'trade_share', v_msg -> 'title', v_msg -> 'body',
                                   jsonb_build_object('action', new.action, 'screen', 'trade_share_settings'),
                                   'trade-share:' || new.profile_id, false);
  return null;
end;
$$;

create or replace function private.trade_subscription_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
begin
  if new.status = 'pending' and (tg_op = 'INSERT' or old.status is distinct from 'pending') then
    v_name := coalesce(private.trade_share_name(new.subscriber_id), 'Seseorang');
    perform private.notify(new.trader_id, new.subscriber_id, 'trade_share',
                           jsonb_build_object('action', 'subscription_request', 'subscriber_id', new.subscriber_id,
                                              'title', jsonb_build_object('id', v_name || ' ingin berlangganan trade Anda',
                                                                          'en', v_name || ' wants to subscribe to your trades')),
                           null);
    perform private.trade_share_push(new.trader_id, 'trade_share',
                                     jsonb_build_object('id', v_name || ' ingin berlangganan trade Anda',
                                                        'en', v_name || ' wants to subscribe to your trades'),
                                     '{"id": "Ketuk untuk menyetujui atau menolak", "en": "Tap to approve or decline"}'::jsonb,
                                     jsonb_build_object('action', 'subscription_request', 'screen', 'trade_subscribers'),
                                     'trade-subscribers:' || new.trader_id, false);
  elsif tg_op = 'UPDATE' and old.status = 'pending' and new.status = 'active' then
    v_name := coalesce(private.trade_share_name(new.trader_id), 'Trader');
    perform private.notify(new.subscriber_id, new.trader_id, 'trade_share',
                           jsonb_build_object('action', 'subscription_approved', 'trader_id', new.trader_id,
                                              'title', jsonb_build_object('id', v_name || ' menyetujui langganan trade Anda',
                                                                          'en', v_name || ' approved your trade subscription')),
                           null);
    perform private.trade_share_push(new.subscriber_id, 'trade_share',
                                     jsonb_build_object('id', v_name || ' menyetujui langganan trade Anda',
                                                        'en', v_name || ' approved your trade subscription'),
                                     '{"id": "", "en": ""}'::jsonb,
                                     jsonb_build_object('action', 'subscription_approved', 'trader_id', new.trader_id),
                                     'trade-subscription:' || new.trader_id, false);
  end if;
  return null;
end;
$$;

revoke execute on function private.idea_pct_en(numeric) from public;
revoke execute on function private.idea_day_en(date) from public;
revoke execute on function private.price_alert_save(uuid, uuid, jsonb) from public;
revoke execute on function private.idea_finish(uuid, text, text, date, numeric) from public;
revoke execute on function private.trade_share_event_notify() from public;
revoke execute on function private.trade_subscription_notify() from public;
