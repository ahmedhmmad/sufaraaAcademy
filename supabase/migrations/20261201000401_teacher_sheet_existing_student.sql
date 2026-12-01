-- تقرير المعلم (D225/D228، قرار المالك 2026-12-01): الاسم غير المطابَق في الحلقة قد يكون طالباً قائماً في المركز.
-- D118 يمنع حساباً ثانياً له، فيُعرض حسابه القائم ويسجّله رافع التقرير في الحلقة بدل الإنشاء.
-- (1) teacher_sheet_center_students: طلاب مركز الحلقة غير المسجلين فيها، مع حلقتهم النشطة الأخرى إن وُجدت.
-- (2) teacher_sheet_enroll_existing: يسجّل الطالب القائم في الحلقة من أول الشهر ببرنامج من برامجها،
--     وإن كان نشطاً في حلقة معلم آخر يقترح النظام نقله (طلب المالك)، ولا يُنقل إلا بموافقة الرافع الصريحة (p_transfer):
--     يُنهى تسجيله هناك «منقولاً» (transferred) ويبدأ هنا.
-- الصلاحيتان كإنشاء طالب من التقرير: reports.import_teacher_sheet وstudents.create_from_sheet على الحلقة.

create function private.teacher_sheet_center_students(p_circle uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  c public.circles;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_circle_perm('reports.import_teacher_sheet', c.id) or not private.has_circle_perm('students.create_from_sheet', c.id) then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'name', p.full_name, 'other_circle', oc.name) order by p.full_name)
      from public.students s
      join public.profiles p on p.id = s.profile_id
      left join lateral (
        select ci.name from public.enrollments e join public.circles ci on ci.id = e.circle_id
         where e.student_id = s.id and e.status = 'active' and e.circle_id <> c.id and (ci.type = 'course') = (c.type = 'course')
         limit 1
      ) oc on true
     where s.home_center_id = c.center_id
       and not exists (select 1 from public.enrollments e where e.student_id = s.id and e.circle_id = c.id and e.status = 'active')
  ), '[]'::jsonb);
end
$$;

create function private.teacher_sheet_enroll_existing(p_circle uuid, p_student uuid, p_start date, p_program text, p_transfer boolean) returns jsonb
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

revoke all on function private.teacher_sheet_center_students(uuid), private.teacher_sheet_enroll_existing(uuid, uuid, date, text, boolean) from public, anon;
grant execute on function private.teacher_sheet_center_students(uuid), private.teacher_sheet_enroll_existing(uuid, uuid, date, text, boolean) to authenticated;

create function public.teacher_sheet_center_students(p_circle uuid) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.teacher_sheet_center_students(p_circle) $$;
create function public.teacher_sheet_enroll_existing(p_circle uuid, p_student uuid, p_start date, p_program text default null, p_transfer boolean default false) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.teacher_sheet_enroll_existing(p_circle, p_student, p_start, p_program, p_transfer) $$;
revoke all on function public.teacher_sheet_center_students(uuid), public.teacher_sheet_enroll_existing(uuid, uuid, date, text, boolean) from public, anon;
grant execute on function public.teacher_sheet_center_students(uuid), public.teacher_sheet_enroll_existing(uuid, uuid, date, text, boolean) to authenticated;
