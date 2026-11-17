-- D112: استيراد تاريخي البداية والنهاية المتوقعة للحلقات والدورات من Excel (البيانات القديمة في ملفات التقارير).
-- p_rows: [{row, circle, start_date, end_date}] بأسماء حلقات المركز المختار. الحلقة: circles.start_date/plan_end_date،
-- والدورة كذلك و courses.start_date/end_date. الصلاحية circles.manage على المركز بنوع الحلقة. الملف كله أو لا شيء،
-- والخانة الفارغة لا تمسح قيمة قائمة، وإعادة الرفع آمنة.
create function private.import_circle_dates(p_center uuid, p_rows jsonb, p_dry_run boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r jsonb;
  v_errors jsonb := '[]';
  v_seen uuid[] := '{}';
  c public.circles;
  v_start date;
  v_end date;
  v_detail text;
  v_n int := 0;
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 1000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows'), 'max', 1000));
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_n := v_n + 1;
    begin
      select * into c from public.circles where center_id = p_center and name = btrim(r ->> 'circle');
      if not found then perform private.raise_error('not_found', jsonb_build_object('reason', 'circle_not_found')); end if;
      perform private.require_perm('circles.manage', p_center, c.type);
      v_start := nullif(r ->> 'start_date', '')::date;
      v_end := nullif(r ->> 'end_date', '')::date;
      if (v_start is null and v_end is null) or (coalesce(v_start, c.start_date) is not null and v_end is not null and v_end < coalesce(v_start, c.start_date)) then
        perform private.raise_error('validation_failed', jsonb_build_object('reason', 'bad_value'));
      end if;
      if c.id = any (v_seen) then perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_row_in_file')); end if;
      v_seen := v_seen || c.id;
    exception
      when others then
        get stacked diagnostics v_detail = pg_exception_detail;
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'row', r -> 'row',
          'code', case when sqlstate = 'P0001' then sqlerrm else 'validation_failed' end,
          'reason', case when sqlstate = 'P0001' then (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end) else 'bad_value' end));
    end;
  end loop;

  if p_dry_run or jsonb_array_length(v_errors) > 0 then
    return jsonb_build_object('applied', false, 'dry_run', p_dry_run, 'errors', v_errors, 'count', v_n);
  end if;

  for r in select * from jsonb_array_elements(p_rows) loop
    select * into c from public.circles where center_id = p_center and name = btrim(r ->> 'circle');
    v_start := nullif(r ->> 'start_date', '')::date;
    v_end := nullif(r ->> 'end_date', '')::date;
    update public.circles set start_date = coalesce(v_start, start_date), plan_end_date = coalesce(v_end, plan_end_date) where id = c.id;
    update public.courses set start_date = coalesce(v_start, start_date), end_date = coalesce(v_end, end_date) where circle_id = c.id;
  end loop;
  return jsonb_build_object('applied', true, 'errors', '[]'::jsonb, 'count', v_n);
end
$$;
create function public.import_circle_dates(p_center uuid, p_rows jsonb, p_dry_run boolean default true) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.import_circle_dates(p_center, p_rows, p_dry_run) $$;

revoke all on function private.import_circle_dates(uuid, jsonb, boolean), public.import_circle_dates(uuid, jsonb, boolean) from public, anon;
grant execute on function private.import_circle_dates(uuid, jsonb, boolean), public.import_circle_dates(uuid, jsonb, boolean) to authenticated;
