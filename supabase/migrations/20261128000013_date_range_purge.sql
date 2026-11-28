-- D196: حذف البيانات المدخلة بين تاريخين (طلب المالك 2026-11-28، spec/83).
-- لمدير النظام وحده (الدور العام admin)، ولا تمر بمصفوفة الصلاحيات أصلاً: فلا تظهر في شاشة الصلاحيات (D160)
-- ولا يفتحها منح لدور أو لشخص. البنود: حضور الطلاب، وحضور المعلمين، وأعمال التسميع، والتسجيل في الحلقات.
-- لا يُحذف شيء من شهر عليه تقرير شهري معتمد (يُستثنى ويُعرض). المالية وسجل التدقيق لا تقبلهما الدوال.
-- التنفيذ بعد معاينة (بصمة المجموعة) ونسخة Excel يحفظها الخادم، وعبارة تأكيد؛ وكلمة المرور تُفحص في مسار الويب.

-- ---------------------------------------------------------------- من يملكها
create function private.is_system_admin() returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.actor_ok((select auth.uid()))
     and exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role = 'admin')
$$;

create function private.purge_kinds() returns text[]
language sql immutable set search_path = ''
as $$ select array['student_attendance', 'teacher_attendance', 'student_work', 'enrollments'] $$;

create function private.purge_validate(p_kinds text[], p_from date, p_to date, p_center uuid, p_circle uuid) returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.is_system_admin() then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'system_admin_only'));
  end if;
  if p_kinds is null or cardinality(p_kinds) = 0 or not (p_kinds <@ private.purge_kinds()) then
    perform private.raise_error('validation_failed', jsonb_build_object('field', 'kinds'));
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    perform private.raise_error('validation_failed', jsonb_build_object('field', 'range'));
  end if;
  if p_to - p_from > 366 then
    perform private.raise_error('validation_failed', jsonb_build_object('field', 'range', 'reason', 'max_one_year'));
  end if;
  if p_center is not null and not exists (select 1 from public.centers where id = p_center) then
    perform private.raise_error('not_found', jsonb_build_object('entity', 'center'));
  end if;
  if p_circle is not null and not exists (
    select 1 from public.circles where id = p_circle and (p_center is null or center_id = p_center)) then
    perform private.raise_error('not_found', jsonb_build_object('entity', 'circle'));
  end if;
end
$$;

-- شهر الطالب عليه تقرير شهري معتمد (كحارس D174)
create function private.student_month_approved(p_student uuid, p_day date, p_circle uuid default null) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.monthly_report_rows rr join public.monthly_reports r on r.id = rr.report_id
     where rr.student_id = p_student and r.status = 'approved'
       and r.period = date_trunc('month', p_day)::date
       and (p_circle is null or r.circle_id = p_circle))
$$;

-- ---------------------------------------------------------------- السجلات المستهدفة
-- excluded = في شهر معتمد؛ day = التاريخ الذي تُقاس به المدة
create function private.purge_targets(p_kinds text[], p_from date, p_to date, p_center uuid, p_circle uuid)
returns table (kind text, id uuid, student_id uuid, work_kind text, program text, day date, excluded boolean, active boolean)
language sql stable security definer set search_path = ''
as $$
  select 'student_attendance', a.id, a.student_id, null, null, a.work_date,
         private.student_month_approved(a.student_id, a.work_date), false
    from public.student_attendance a
   where 'student_attendance' = any (p_kinds)
     and a.work_date between p_from and p_to
     and (p_center is null or a.center_id = p_center)
     and (p_circle is null or a.circle_id = p_circle)
  union all
  select 'teacher_attendance', t.id, null, null, null, t.work_date,
         exists (select 1 from public.monthly_reports r
                  where r.teacher_id = t.user_id and r.status = 'approved'
                    and r.period = date_trunc('month', t.work_date)::date), false
    from public.teacher_attendance t
   where 'teacher_attendance' = any (p_kinds)
     and t.work_date between p_from and p_to
     and (p_center is null or t.center_id = p_center)
     and (p_circle is null or exists (
           select 1 from public.circle_teachers ct where ct.circle_id = p_circle and ct.user_id = t.user_id))
  union all
  select 'student_work', w.id, w.student_id, w.kind, w.program, w.work_date,
         private.student_month_approved(w.student_id, w.work_date), false
    from public.student_work w
   where 'student_work' = any (p_kinds)
     and w.work_date between p_from and p_to
     and (p_center is null or w.center_id = p_center)
     and (p_circle is null or w.circle_id = p_circle)
  union all
  -- التسجيل يُستثنى إن كان للطالب تقرير معتمد في حلقته خلال مدة التسجيل
  select 'enrollments', e.id, e.student_id, null, null, e.start_date,
         exists (select 1 from public.monthly_report_rows rr join public.monthly_reports r on r.id = rr.report_id
                  where rr.student_id = e.student_id and r.circle_id = e.circle_id and r.status = 'approved'
                    and r.period between date_trunc('month', e.start_date)::date and coalesce(e.end_date, current_date)),
         e.status = 'active'
    from public.enrollments e
   where 'enrollments' = any (p_kinds)
     and e.start_date between p_from and p_to
     and (p_center is null or e.center_id = p_center)
     and (p_circle is null or e.circle_id = p_circle)
$$;

-- بصمة ما سيُحذف: تتغير بأي إضافة أو حذف في المجموعة بعد المعاينة
create function private.purge_token(p_kinds text[], p_from date, p_to date, p_center uuid, p_circle uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select md5(coalesce(string_agg(t.kind || ':' || t.id::text, ',' order by t.kind, t.id), ''))
    from private.purge_targets(p_kinds, p_from, p_to, p_center, p_circle) t
   where not t.excluded
$$;

-- ---------------------------------------------------------------- المعاينة
create function private.admin_purge_preview(p_kinds text[], p_from date, p_to date, p_center uuid, p_circle uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_items jsonb;
begin
  perform private.purge_validate(p_kinds, p_from, p_to, p_center, p_circle);
  select coalesce(jsonb_agg(jsonb_build_object(
           'kind', k.kind,
           'count', (select count(*) from private.purge_targets(array[k.kind], p_from, p_to, p_center, p_circle) t where not t.excluded),
           'excluded', (select count(*) from private.purge_targets(array[k.kind], p_from, p_to, p_center, p_circle) t where t.excluded),
           'excluded_months', coalesce((select jsonb_agg(distinct to_char(t.day, 'YYYY-MM'))
                                          from private.purge_targets(array[k.kind], p_from, p_to, p_center, p_circle) t where t.excluded), '[]'::jsonb),
           'active', (select count(*) from private.purge_targets(array[k.kind], p_from, p_to, p_center, p_circle) t where not t.excluded and t.active)
         ) order by array_position(private.purge_kinds(), k.kind)), '[]'::jsonb)
    into v_items
    from unnest(p_kinds) as k(kind);
  return jsonb_build_object('items', v_items, 'token', private.purge_token(p_kinds, p_from, p_to, p_center, p_circle));
end
$$;

-- ---------------------------------------------------------------- سجلات النسخة (Excel): كل ما سيُحذف بأسمائه
create function private.admin_purge_rows(p_kinds text[], p_from date, p_to date, p_center uuid, p_circle uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.purge_validate(p_kinds, p_from, p_to, p_center, p_circle);
  return jsonb_build_object(
    'token', private.purge_token(p_kinds, p_from, p_to, p_center, p_circle),
    'student_attendance', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'date', a.work_date, 'student', sp.full_name, 'circle', c.name,
                                          'center', ce.name, 'status', a.status, 'note', a.note,
                                          'entered_by', ep.full_name, 'entered_at', a.entered_at)
                       order by a.work_date, ce.name, c.name, sp.full_name)
        from private.purge_targets(p_kinds, p_from, p_to, p_center, p_circle) t
        join public.student_attendance a on a.id = t.id
        join public.students s on s.id = a.student_id join public.profiles sp on sp.id = s.profile_id
        join public.circles c on c.id = a.circle_id join public.centers ce on ce.id = a.center_id
        left join public.profiles ep on ep.id = a.entered_by
       where t.kind = 'student_attendance' and not t.excluded), '[]'::jsonb),
    'teacher_attendance', coalesce((
      select jsonb_agg(jsonb_build_object('id', ta.id, 'date', ta.work_date, 'teacher', p.full_name, 'center', ce.name,
                                          'status', ta.status, 'source', ta.source, 'reason', ta.correction_reason,
                                          'entered_at', ta.entered_at)
                       order by ta.work_date, ce.name, p.full_name)
        from private.purge_targets(p_kinds, p_from, p_to, p_center, p_circle) t
        join public.teacher_attendance ta on ta.id = t.id
        join public.profiles p on p.id = ta.user_id join public.centers ce on ce.id = ta.center_id
       where t.kind = 'teacher_attendance' and not t.excluded), '[]'::jsonb),
    'student_work', coalesce((
      select jsonb_agg(jsonb_build_object('id', w.id, 'date', w.work_date, 'student', sp.full_name, 'circle', c.name,
                                          'center', ce.name, 'kind', w.kind, 'program', w.program, 'quarters', w.quarters,
                                          'start_idx', w.start_idx, 'end_idx', w.end_idx, 'note', w.note,
                                          'teacher', tp.full_name, 'voided', w.voided_at is not null, 'entered_at', w.entered_at)
                       order by w.work_date, ce.name, c.name, sp.full_name)
        from private.purge_targets(p_kinds, p_from, p_to, p_center, p_circle) t
        join public.student_work w on w.id = t.id
        join public.students s on s.id = w.student_id join public.profiles sp on sp.id = s.profile_id
        join public.circles c on c.id = w.circle_id join public.centers ce on ce.id = w.center_id
        left join public.profiles tp on tp.id = w.teacher_id
       where t.kind = 'student_work' and not t.excluded), '[]'::jsonb),
    'enrollments', coalesce((
      select jsonb_agg(jsonb_build_object('id', e.id, 'student', sp.full_name, 'circle', c.name, 'center', ce.name,
                                          'start_date', e.start_date, 'end_date', e.end_date, 'status', e.status,
                                          'program', e.program)
                       order by e.start_date, ce.name, c.name, sp.full_name)
        from private.purge_targets(p_kinds, p_from, p_to, p_center, p_circle) t
        join public.enrollments e on e.id = t.id
        join public.students s on s.id = e.student_id join public.profiles sp on sp.id = s.profile_id
        join public.circles c on c.id = e.circle_id join public.centers ce on ce.id = e.center_id
       where t.kind = 'enrollments' and not t.excluded), '[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- فك ربط «أنجز واجب كذا» عند الحذف وحده
-- fulfills_id ثابت (لا يُعدَّل)، إلا أن يُفَك لأن العمل المشار إليه يُحذف بـ admin_purge_execute
create or replace function private.student_work_immutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.student_id <> old.student_id or new.circle_id <> old.circle_id or new.center_id <> old.center_id
     or new.kind <> old.kind or new.work_date <> old.work_date or new.entered_by <> old.entered_by
     or (new.fulfills_id is distinct from old.fulfills_id
         and not (new.fulfills_id is null and current_setting('sufraa.purge', true) = 'on')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_core_fields_are_immutable'));
  end if;
  return new;
end
$$;

-- ---------------------------------------------------------------- التنفيذ
create function private.admin_purge_execute(
  p_kinds text[], p_from date, p_to date, p_center uuid, p_circle uuid,
  p_token text, p_confirm text, p_snapshot text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_preview jsonb;
  v_att uuid[];
  v_tatt uuid[];
  v_work uuid[];
  v_enr uuid[];
  v_counts jsonb;
  r record;
  v_students int := 0;
begin
  perform private.purge_validate(p_kinds, p_from, p_to, p_center, p_circle);
  if btrim(coalesce(p_confirm, '')) <> 'حذف نهائي' then
    perform private.raise_error('validation_failed', jsonb_build_object('field', 'confirm'));
  end if;
  if p_snapshot is null or p_snapshot !~ '^[0-9a-f-]{36}\.xlsx$' then
    perform private.raise_error('validation_failed', jsonb_build_object('field', 'snapshot'));
  end if;
  -- قفل يمنع عمليتي حذف متزامنتين
  perform pg_advisory_xact_lock(hashtext('sufraa.data_purge'));
  if p_token is distinct from private.purge_token(p_kinds, p_from, p_to, p_center, p_circle) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'stale_preview'));
  end if;
  v_preview := private.admin_purge_preview(p_kinds, p_from, p_to, p_center, p_circle);

  create temp table purge_set on commit drop as
    select * from private.purge_targets(p_kinds, p_from, p_to, p_center, p_circle) t where not t.excluded;

  select array_agg(id) filter (where kind = 'student_attendance'),
         array_agg(id) filter (where kind = 'teacher_attendance'),
         array_agg(id) filter (where kind = 'student_work'),
         array_agg(id) filter (where kind = 'enrollments')
    into v_att, v_tatt, v_work, v_enr
    from purge_set;

  if v_att is not null then
    delete from public.student_attendance where id = any (v_att);
  end if;
  if v_tatt is not null then
    delete from public.teacher_attendance where id = any (v_tatt);
  end if;
  if v_work is not null then
    perform set_config('sufraa.purge', 'on', true);
    update public.student_work set fulfills_id = null
     where fulfills_id = any (v_work) and not (id = any (v_work));
    perform set_config('sufraa.purge', 'off', true);
    delete from public.student_work_revisions where work_id = any (v_work);
    delete from public.student_work where id = any (v_work);
    for r in select distinct student_id from purge_set where kind = 'student_work' loop
      perform private.recompute_student_progress(r.student_id);
      v_students := v_students + 1;
    end loop;
    for r in select distinct student_id, program from purge_set
              where kind = 'student_work' and work_kind in ('reading', 'tathbeet') and program is not null loop
      perform private.recompute_program_progress(r.student_id, r.program);
    end loop;
  end if;
  if v_enr is not null then
    delete from public.transfer_requests where from_enrollment_id = any (v_enr);
    delete from public.enrollment_program_log where enrollment_id = any (v_enr);
    delete from public.enrollments where id = any (v_enr);
  end if;

  v_counts := jsonb_build_object(
    'student_attendance', coalesce(cardinality(v_att), 0), 'teacher_attendance', coalesce(cardinality(v_tatt), 0),
    'student_work', coalesce(cardinality(v_work), 0), 'enrollments', coalesce(cardinality(v_enr), 0));

  perform audit.log('data_purge', 'data_purge', p_snapshot, p_center, p_kinds,
                    jsonb_build_object('from', p_from, 'to', p_to, 'center_id', p_center, 'circle_id', p_circle,
                                       'deleted', v_counts, 'preview', v_preview -> 'items',
                                       'students_recomputed', v_students, 'snapshot', p_snapshot));
  return jsonb_build_object('deleted', v_counts, 'students_recomputed', v_students, 'items', v_preview -> 'items');
end
$$;

-- ---------------------------------------------------------------- الواجهات العامة (بهوية المستخدم)
create function public.admin_purge_preview(p_kinds text[], p_from date, p_to date, p_center uuid default null, p_circle uuid default null) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.admin_purge_preview(p_kinds, p_from, p_to, p_center, p_circle) $$;

create function public.admin_purge_rows(p_kinds text[], p_from date, p_to date, p_center uuid default null, p_circle uuid default null) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.admin_purge_rows(p_kinds, p_from, p_to, p_center, p_circle) $$;

create function public.admin_purge_execute(
  p_kinds text[], p_from date, p_to date, p_center uuid, p_circle uuid, p_token text, p_confirm text, p_snapshot text
) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.admin_purge_execute(p_kinds, p_from, p_to, p_center, p_circle, p_token, p_confirm, p_snapshot) $$;

revoke all on function private.is_system_admin(), private.purge_kinds(),
  private.purge_validate(text[], date, date, uuid, uuid), private.student_month_approved(uuid, date, uuid),
  private.purge_targets(text[], date, date, uuid, uuid), private.purge_token(text[], date, date, uuid, uuid),
  private.admin_purge_preview(text[], date, date, uuid, uuid), private.admin_purge_rows(text[], date, date, uuid, uuid),
  private.admin_purge_execute(text[], date, date, uuid, uuid, text, text, text)
  from public, anon, authenticated;
grant execute on function private.admin_purge_preview(text[], date, date, uuid, uuid),
  private.admin_purge_rows(text[], date, date, uuid, uuid),
  private.admin_purge_execute(text[], date, date, uuid, uuid, text, text, text) to authenticated;
revoke all on function public.admin_purge_preview(text[], date, date, uuid, uuid),
  public.admin_purge_rows(text[], date, date, uuid, uuid),
  public.admin_purge_execute(text[], date, date, uuid, uuid, text, text, text) from public, anon;
grant execute on function public.admin_purge_preview(text[], date, date, uuid, uuid),
  public.admin_purge_rows(text[], date, date, uuid, uuid),
  public.admin_purge_execute(text[], date, date, uuid, uuid, text, text, text) to authenticated;
