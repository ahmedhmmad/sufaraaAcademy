-- D115: المدير (admin) يحذف حلقة أو دورة نهائياً حتى إن كان لها حضور أو أعمال أو تقارير أو اختبارات (بطلب المالك
-- 2026-11-17، بعد رفض حذف «التاسع» لعبد المنعم)، بتحذير في الواجهة. يبقى الشرطان: لا طالب مسجَّل الآن (تُفرَّغ أولاً)،
-- ولا شهادة صادرة مرتبطة بها (الشهادة وثيقة لا تُمحى). يُعاد حساب تقدم الطلاب بعد حذف أعمالهم، والأثر في سجل التدقيق.
-- غير المدير: كما في D113 تماماً.
drop function public.delete_circle(uuid);
drop function private.delete_circle(uuid);

create function private.delete_circle(p_circle uuid, p_force boolean default false) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_course uuid;
  v_exams uuid[];
  v_students uuid[];
  v_has_records boolean;
  s uuid;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if exists (select 1 from public.enrollments where circle_id = p_circle and status = 'active') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_students'));
  end if;
  select id into v_course from public.courses where circle_id = p_circle;
  select coalesce(array_agg(id), '{}') into v_exams from public.exams where circle_id = p_circle or (v_course is not null and course_id = v_course);
  v_has_records := exists (select 1 from public.student_work where circle_id = p_circle)
     or exists (select 1 from public.student_attendance where circle_id = p_circle)
     or cardinality(v_exams) > 0
     or exists (select 1 from public.monthly_reports where circle_id = p_circle)
     or (v_course is not null and (exists (select 1 from public.course_results where course_id = v_course)
                                   or exists (select 1 from public.course_assessments where course_id = v_course)));
  if v_has_records and not coalesce(p_force, false) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_records'));
  end if;
  if v_has_records then
    -- الحذف القسري للمدير وحده
    if not exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role = 'admin') then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'admin', 'reason', 'force_delete_admin_only'));
    end if;
    if exists (select 1 from public.certificates ce
               where ce.related_entity_id = any (v_exams || coalesce(v_course, '00000000-0000-0000-0000-000000000000'::uuid))
                  or ce.related_entity_id in (select er.id from public.exam_results er where er.exam_id = any (v_exams))
                  ) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_certificates'));
    end if;
  end if;

  select coalesce(array_agg(distinct student_id), '{}') into v_students from public.student_work where circle_id = p_circle;
  begin
    if cardinality(v_exams) > 0 then
      delete from public.exam_reopen_log where exam_id = any (v_exams);
      delete from public.exam_results where exam_id = any (v_exams);
      delete from public.exam_candidates where exam_id = any (v_exams);
      delete from public.exams where id = any (v_exams);
    end if;
    if v_course is not null then
      delete from public.course_grades where assessment_id in (select id from public.course_assessments where course_id = v_course);
      delete from public.course_assessments where course_id = v_course;
      delete from public.course_results where course_id = v_course;
      delete from public.course_graders where course_id = v_course;
      delete from public.course_feedback where course_id = v_course;
      delete from public.course_results_reopen_log where course_id = v_course;
      delete from public.courses where id = v_course;
    end if;
    update public.student_work set fulfills_id = null where fulfills_id in (select id from public.student_work where circle_id = p_circle);
    delete from public.student_work_revisions where work_id in (select id from public.student_work where circle_id = p_circle);
    delete from public.student_work where circle_id = p_circle;
    delete from public.student_attendance where circle_id = p_circle;
    delete from public.monthly_reports where circle_id = p_circle;
    delete from public.enrollments where circle_id = p_circle;
    delete from public.circle_teachers where circle_id = p_circle;
    delete from public.circle_schedule_slots where circle_id = p_circle;
    delete from public.circle_cancellations where circle_id = p_circle;
    delete from public.day_closures where circle_id = p_circle;
    delete from public.circles where id = p_circle;
  exception when foreign_key_violation then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_records'));
  end;
  -- تقدم الطلاب يُبنى من أعمالهم: يُعاد حسابه بعد حذف أعمال هذه الحلقة
  foreach s in array v_students loop
    perform private.recompute_student_progress(s);
  end loop;
  return jsonb_build_object('deleted', true, 'id', p_circle, 'center_id', c.center_id, 'type', c.type, 'forced', v_has_records);
end
$$;
create function public.delete_circle(p_circle uuid, p_force boolean default false) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.delete_circle(p_circle, p_force) $$;
revoke all on function private.delete_circle(uuid, boolean), public.delete_circle(uuid, boolean) from public, anon;
grant execute on function private.delete_circle(uuid, boolean), public.delete_circle(uuid, boolean) to authenticated;
