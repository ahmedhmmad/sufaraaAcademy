-- D303 م-2 (spec/135 ب-4): صفوف تقرير المعلم التي لم تُحفظ تبقى ظاهرة في التقرير الشهري حتى تُستكمل.
-- monthly_reports.sheet_unsaved: [{id, row, name|null, student_id|null, reason, file_name, at}].
-- المربوط بطالب في الحلقة يُحفظ معرّفه بلا اسمه (فلا يبقى اسمه بعد مسح بياناته، D233)، وغير المربوط باسمه في الملف.
-- الدالة السابقة بمعاملاتها الستة باقية في private بقواعدها، والعامة تقبل p_unsaved اختيارياً (نسخة الموقع السابقة تعمل).

alter table public.monthly_reports add column sheet_unsaved jsonb not null default '[]'::jsonb
  check (jsonb_typeof(sheet_unsaved) = 'array');

create function private.import_teacher_month_sheet(p_circle uuid, p_period date, p_file_sha256 text, p_file_name text,
                                                   p_memorization_time text, p_rows jsonb, p_unsaved jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_out jsonb;
  v_new jsonb;
  v_file text := left(coalesce(p_file_name, ''), 200);
begin
  if p_unsaved is not null and (jsonb_typeof(p_unsaved) <> 'array' or jsonb_array_length(p_unsaved) > 300) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('unsaved')));
  end if;
  -- الصلاحية والتقرير المعتمد وكل قواعد الحفظ في الدالة نفسها
  v_out := private.import_teacher_month_sheet(p_circle, p_period, p_file_sha256, p_file_name, p_memorization_time, p_rows);

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', gen_random_uuid(), 'row', u.row_no, 'student_id', e.student_id,
           'name', case when e.student_id is null then left(u.name, 120) end,
           'file_name', v_file, 'at', now(),
           'reason', left(coalesce(nullif(btrim(u.reason), ''), 'لم يُحفظ'), 500)) order by u.n), '[]'::jsonb)
    into v_new
    from (select t.n, case when t.x ->> 'row' ~ '^\d{1,6}$' then (t.x ->> 'row')::int end as row_no,
                 btrim(coalesce(t.x ->> 'name', '')) as name, t.x ->> 'reason' as reason, t.x ->> 'student_id' as sid
            from jsonb_array_elements(coalesce(p_unsaved, '[]'::jsonb)) with ordinality t(x, n)) u
    left join lateral (select x.student_id from public.enrollments x where x.circle_id = p_circle and x.student_id::text = u.sid limit 1) e on true
   where u.name <> '' or e.student_id is not null;

  -- يبقى من السابق ما لم يرد في هذا الرفع: لا ملفه أُعيد رفعه، ولا طالبه حُفظ أو ذُكر، ولا اسمه في الملف
  update public.monthly_reports r
     set sheet_unsaved = coalesce((
           select jsonb_agg(o.x order by o.n) from jsonb_array_elements(r.sheet_unsaved) with ordinality o(x, n)
            where not (v_file <> '' and o.x ->> 'file_name' = v_file)
              and not exists (select 1 from jsonb_array_elements(p_rows) s
                               where s ->> 'student_id' = o.x ->> 'student_id'
                                  or private.norm_ar_name(s ->> 'name') = private.norm_ar_name(o.x ->> 'name'))
              and not exists (select 1 from jsonb_array_elements(v_new) s
                               where s ->> 'student_id' = o.x ->> 'student_id'
                                  or private.norm_ar_name(s ->> 'name') = private.norm_ar_name(o.x ->> 'name'))), '[]'::jsonb) || v_new
   where r.id = (v_out ->> 'report_id')::uuid
     and (r.sheet_unsaved <> '[]'::jsonb or v_new <> '[]'::jsonb);
  return v_out || jsonb_build_object('unsaved', jsonb_array_length(v_new));
end
$$;

-- من يقرأ التقرير يقرأ القائمة (كشرط get_monthly_report)؛ والطالب المربوط باسمه الحالي
create function private.monthly_report_unsaved(p_report uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r public.monthly_reports;
begin
  select * into r from public.monthly_reports where id = p_report;
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_circle_perm('recitation.write', r.circle_id) or private.has_permission('circles.manage', r.center_id)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.write'));
  end if;
  return jsonb_build_object(
    'can_dismiss', r.status = 'draft' and private.has_circle_perm('reports.import_teacher_sheet', r.circle_id),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object('id', o.x ->> 'id', 'row', (o.x ->> 'row')::int, 'name', coalesce(p.full_name, o.x ->> 'name'),
                                          'file_name', o.x ->> 'file_name', 'reason', o.x ->> 'reason') order by o.n)
        from jsonb_array_elements(r.sheet_unsaved) with ordinality o(x, n)
        left join public.students s on s.id = (o.x ->> 'student_id')::uuid
        left join public.profiles p on p.id = s.profile_id
       where coalesce(p.full_name, o.x ->> 'name') is not null), '[]'::jsonb));
end
$$;

-- ما عولج بغير الرفع (أُدخل يدوياً، أو ليس من طلاب الحلقة) يُزال من القائمة بيد من يرفع التقرير
create function private.dismiss_sheet_unsaved(p_report uuid, p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.monthly_reports; v_item jsonb;
begin
  select * into r from public.monthly_reports where id = p_report for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_circle_perm('reports.import_teacher_sheet', r.circle_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'reports.import_teacher_sheet'));
  end if;
  if r.status = 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_approved')); end if;
  select x into v_item from jsonb_array_elements(r.sheet_unsaved) x where x ->> 'id' = p_id::text;
  if v_item is null then perform private.raise_error('not_found'); end if;
  update public.monthly_reports
     set sheet_unsaved = coalesce((select jsonb_agg(o.x order by o.n) from jsonb_array_elements(r.sheet_unsaved) with ordinality o(x, n)
                                    where o.x ->> 'id' <> p_id::text), '[]'::jsonb)
   where id = r.id;
  perform audit.log('sheet_unsaved_dismissed', 'monthly_reports', r.id::text, r.center_id, null,
                    jsonb_build_object('row', v_item -> 'row', 'student_id', v_item -> 'student_id'));
  return jsonb_build_object('id', p_id);
end
$$;

drop function public.import_teacher_month_sheet(uuid, date, text, text, text, jsonb);
create function public.import_teacher_month_sheet(p_circle uuid, p_period date, p_file_sha256 text, p_file_name text,
                                                  p_memorization_time text, p_rows jsonb, p_unsaved jsonb default null) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.import_teacher_month_sheet(p_circle, p_period, p_file_sha256, p_file_name, p_memorization_time, p_rows, p_unsaved)
$$;
create function public.monthly_report_unsaved(p_report uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.monthly_report_unsaved(p_report) $$;
create function public.dismiss_sheet_unsaved(p_report uuid, p_id uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.dismiss_sheet_unsaved(p_report, p_id) $$;

revoke all on function
  private.import_teacher_month_sheet(uuid, date, text, text, text, jsonb, jsonb), private.monthly_report_unsaved(uuid), private.dismiss_sheet_unsaved(uuid, uuid),
  public.import_teacher_month_sheet(uuid, date, text, text, text, jsonb, jsonb), public.monthly_report_unsaved(uuid), public.dismiss_sheet_unsaved(uuid, uuid)
  from public, anon, authenticated;
grant execute on function
  private.import_teacher_month_sheet(uuid, date, text, text, text, jsonb, jsonb), private.monthly_report_unsaved(uuid), private.dismiss_sheet_unsaved(uuid, uuid),
  public.import_teacher_month_sheet(uuid, date, text, text, text, jsonb, jsonb), public.monthly_report_unsaved(uuid), public.dismiss_sheet_unsaved(uuid, uuid)
  to authenticated;
notify pgrst, 'reload schema';
