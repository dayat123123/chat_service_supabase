create or replace function cs_api.admin_import_holidays(p_rows jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me        uuid := cs.require_agent('{cs_super_admin}');
  v_item      record;
  v_day       date;
  v_name      text;
  v_kind      text;
  v_conflict  date;
  v_added     integer;
  v_updated   integer;
  v_unchanged integer;
begin
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then
    perform private.api_error(400, 'invalid_import', 'File tidak berisi hari libur');
  end if;
  if jsonb_array_length(p_rows) > 500 then
    perform private.api_error(400, 'import_too_large', 'Maksimal 500 baris per impor');
  end if;

  drop table if exists pg_temp.holiday_import;
  create temporary table pg_temp.holiday_import (line integer, day date, name text, kind text) on commit drop;
  for v_item in select x.value, x.ordinality as line from jsonb_array_elements(p_rows) with ordinality as x(value, ordinality) loop
    v_name := btrim(coalesce(v_item.value ->> 'name', ''));
    v_kind := coalesce(v_item.value ->> 'kind', '');
    v_day := null;
    if coalesce(v_item.value ->> 'day', '') ~ '^\d{4}-\d{2}-\d{2}$' then
      begin
        v_day := (v_item.value ->> 'day')::date;
      exception when others then
        v_day := null;
      end;
    end if;
    if v_day is null or v_day < date '2000-01-01' or v_day > date '2100-12-31' then
      perform private.api_error(400, 'invalid_day', 'Baris ' || v_item.line || ': tanggal tidak valid');
    end if;
    if char_length(v_name) not between 2 and 120 then
      perform private.api_error(400, 'invalid_name', 'Baris ' || v_item.line || ': nama hari libur 2–120 karakter');
    end if;
    if v_kind not in ('national', 'collective_leave', 'exchange') then
      perform private.api_error(400, 'invalid_kind',
        'Baris ' || v_item.line || ': jenis harus libur nasional, cuti bersama, atau libur bursa');
    end if;
    insert into pg_temp.holiday_import values (v_item.line, v_day, v_name, v_kind);
  end loop;

  select i.day into v_conflict
  from pg_temp.holiday_import i
  group by i.day
  having count(distinct (i.name, i.kind)) > 1
  order by i.day
  limit 1;
  if v_conflict is not null then
    perform private.api_error(400, 'import_conflict',
      'Tanggal ' || to_char(v_conflict, 'DD/MM/YYYY') || ' muncul lebih dari sekali dengan nama atau jenis berbeda');
  end if;

  select count(*) filter (where h.day is null),
         count(*) filter (where h.day is not null and (h.name, h.kind) <> (i.name, i.kind)),
         count(*) filter (where h.day is not null and (h.name, h.kind) = (i.name, i.kind))
    into v_added, v_updated, v_unchanged
  from (select distinct day, name, kind from pg_temp.holiday_import) i
  left join cs.holidays h on h.day = i.day;

  insert into cs.holidays (day, name, kind, verified, updated_at, updated_by)
  select distinct day, name, kind, true, now(), v_me from pg_temp.holiday_import
  on conflict (day) do update
    set name = excluded.name, kind = excluded.kind, verified = true, updated_at = now(), updated_by = v_me
    where (cs.holidays.name, cs.holidays.kind) <> (excluded.name, excluded.kind);

  perform cs.audit('holiday.import', null, null,
                   jsonb_build_object('added', v_added, 'updated', v_updated, 'unchanged', v_unchanged,
                                      'from', (select min(day) from pg_temp.holiday_import),
                                      'to', (select max(day) from pg_temp.holiday_import)));
  return jsonb_build_object('added', v_added, 'updated', v_updated, 'unchanged', v_unchanged);
end;
$$;

revoke execute on function cs_api.admin_import_holidays(jsonb) from public;
grant execute on function cs_api.admin_import_holidays(jsonb) to authenticated;
