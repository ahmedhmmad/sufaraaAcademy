-- تقرير المعلم (بلاغ المالك 2026-12-01): طالب مسجل في الحلقة نفسها بتاريخ بعد شهر التقرير (مثلاً سُجِّل اليوم والتقرير للشهر الماضي)
-- لا يظهر في قائمة الحلقة للشهر ولا في طلاب المركز، فيبدو مفقوداً.
-- (1) teacher_sheet_center_students(p_circle, p_period): يُدرج أيضاً من تسجيله النشط في الحلقة يبدأ بعد أول الشهر (later = true).
-- (2) teacher_sheet_enroll_existing: لمن تسجيله النشط في الحلقة يبدأ بعد p_start يُقدَّم بدء تسجيله إلى p_start (لا تسجيل ثانٍ).

drop function public.teacher_sheet_center_students(uuid);
drop function private.teacher_sheet_center_students(uuid);

create function private.teacher_sheet_center_students(p_circle uuid, p_period date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  c public.circles;
  v_start date := date_trunc('month', coalesce(p_period, current_date))::date;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_circle_perm('reports.import_teacher_sheet', c.id) or not private.has_circle_perm('students.create_from_sheet', c.id) then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'name', p.full_name, 'other_circle', case when here.id is null then oc.name end,
                                        'later', here.id is not null) order by p.full_name)
      from public.students s
      join public.profiles p on p.id = s.profile_id
      left join public.enrollments here on here.student_id = s.id and here.circle_id = c.id and here.status = 'active'
      left join lateral (
        select ci.name from public.enrollments e join public.circles ci on ci.id = e.circle_id
         where e.student_id = s.id and e.status = 'active' and e.circle_id <> c.id and (ci.type = 'course') = (c.type = 'course')
         limit 1
      ) oc on true
     where s.home_center_id = c.center_id
       and (here.id is null or here.start_date > v_start)
  ), '[]'::jsonb);
end
$$;

create or replace function private.teacher_sheet_enroll_existing(p_circle uuid, p_student uuid, p_start date, p_program text, p_transfer boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_center uuid;
begin
  select * into c from public.circles where id = p_circle;
  if not found or not c.active then perform private.raise_error('not_found', jsonb_build_object('reason', 'circle')); end if;
  if not private.has_circle_perm('reports.import_teacher_sheet', c.id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'reports.import_teacher_sheet'));
  end if;
  if not private.has_circle_perm('students.create_from_sheet', c.id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.create_from_sheet'));
  end if;
  select s.home_center_id into v_center from public.students s where s.id = p_student;
  if v_center is null or v_center is distinct from c.center_id then
    perform private.raise_error('not_found', jsonb_build_object('reason', 'student_not_in_center'));
  end if;
  if p_start is null or p_start > current_date or p_start < current_date - 400 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_date')));
  end if;
  if exists (select 1 from public.enrollments e where e.student_id = p_student and e.circle_id = c.id and e.status = 'active') then
    -- مسجل في الحلقة بعد أول الشهر: يُقدَّم بدء تسجيله ليشمل شهر التقرير (ولا يتداخل مع تسجيل سابق له فيها)
    update public.enrollments e set start_date = greatest(p_start, coalesce((
        select max(x.end_date) + 1 from public.enrollments x
         where x.student_id = p_student and x.circle_id = c.id and x.status <> 'active'), p_start))
     where e.student_id = p_student and e.circle_id = c.id and e.status = 'active' and e.start_date > p_start;
    return jsonb_build_object('student_id', p_student, 'already', true);
  end if;
  -- النقل من حلقة من النوع نفسه فقط (تحفيظ إلى تحفيظ، دورة إلى دورة)؛ والدورة تبقى مع الحلقة (طلب المالك)
  if exists (select 1 from public.enrollments e join public.circles ci on ci.id = e.circle_id
              where e.student_id = p_student and e.status = 'active' and (ci.type = 'course') = (c.type = 'course')) then
    if not coalesce(p_transfer, false) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'active_in_other_circle'));
    end if;
    update public.enrollments e set status = 'transferred', end_date = greatest(e.start_date, p_start - 1)
      from public.circles ci
     where ci.id = e.circle_id and e.student_id = p_student and e.status = 'active' and (ci.type = 'course') = (c.type = 'course');
  end if;
  begin
    insert into public.enrollments (student_id, circle_id, center_id, start_date, program)
    values (p_student, c.id, c.center_id, p_start, nullif(p_program, ''));
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
  end;
  return jsonb_build_object('student_id', p_student, 'already', false);
end
$$;

revoke all on function private.teacher_sheet_center_students(uuid, date) from public, anon;
grant execute on function private.teacher_sheet_center_students(uuid, date) to authenticated;
create function public.teacher_sheet_center_students(p_circle uuid, p_period date default null) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.teacher_sheet_center_students(p_circle, p_period) $$;
revoke all on function public.teacher_sheet_center_students(uuid, date) from public, anon;
grant execute on function public.teacher_sheet_center_students(uuid, date) to authenticated;
