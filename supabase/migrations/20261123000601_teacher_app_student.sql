-- D158 (spec/65، المرحلة م-ب): دالتا قراءة لصفحة الطالب ونموذجه في تطبيق المعلم. لا تغيّران قاعدة.
-- كلتاهما security invoker: تستدعيان الدوال العامة نفسها التي يستدعيها الويب (بفحوصها) وتقرآن الجداول تحت RLS،
-- فلا يرى التطبيق إلا ما يراه المستخدم في صفحة الطالب على الويب.

-- صفحة الطالب للمعلم (D145، D147، D148، D153، D154، D157): الملف، والبيانات، والتقدم، والحضور، والترتيب، والاختبارات،
-- وزر ولي الأمر، والنقل، واتجاه الحفظ.
create function public.teacher_app_student(p_student uuid) returns jsonb
language plpgsql stable security invoker set search_path = '' as $$
declare
  v_student jsonb;
  v_month date := date_trunc('month', current_date)::date;
begin
  select jsonb_build_object('id', s.id, 'name', p.full_name, 'gender', p.gender, 'username', p.username, 'status', s.status,
                            'joined_at', s.joined_at, 'center', ce.name, 'center_id', s.home_center_id)
    into v_student
    from public.students s
    join public.profiles p on p.id = s.profile_id
    left join public.centers ce on ce.id = s.home_center_id
   where s.id = p_student;
  if v_student is null then perform private.raise_error('not_found'); end if;

  return jsonb_build_object(
    'student', v_student,
    'details', public.get_student_details(p_student),
    'progress', public.get_student_progress(p_student),
    'attendance', public.get_student_attendance_summary(p_student),
    'month_new_quarters', coalesce((select sum(w.quarters) from public.student_work w
                                     where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null and w.work_date >= v_month), 0),
    'enrollments', coalesce((select jsonb_agg(jsonb_build_object(
                       'id', e.id, 'circle_id', c.id, 'circle', c.name, 'type', c.type, 'program', e.program,
                       'course_program_id', e.course_program_id, 'start_date', e.start_date,
                       'program_name', (select h.name from public.hifz_programs h where h.code = e.program),
                       'course_name', (select pg.name from public.programs pg where pg.id = e.course_program_id),
                       'teacher', (select pr.full_name from public.circle_teachers ct join public.profiles pr on pr.id = ct.user_id
                                    where ct.circle_id = c.id and ct.kind = 'main' and ct.valid_to is null limit 1)) order by c.name)
                     from public.enrollments e join public.circles c on c.id = e.circle_id
                    where e.student_id = p_student and e.status = 'active'), '[]'),
    'rank', (select r from jsonb_array_elements(coalesce(public.student_circle_rank(p_student), '[]')) r limit 1),
    'guardian', public.guardian_monthly_status(p_student),
    'exams', (select jsonb_build_object('count', count(*),
                       'last', (select jsonb_build_object('title', ex.title, 'grade', r2.grade, 'total', r2.total)
                                  from public.exam_results r2 join public.exams ex on ex.id = r2.exam_id
                                 where r2.student_id = p_student order by r2.created_at desc limit 1))
                from public.exam_results r where r.student_id = p_student),
    'transfers', coalesce(public.student_transfer_requests(p_student), '[]'),
    'plan', (select jsonb_build_object('start_juz', sp.start_juz, 'direction', sp.direction,
                     'locked', exists (select 1 from public.student_juz_completions jc where jc.student_id = p_student))
               from public.student_progress sp where sp.student_id = p_student)
  );
end
$$;

-- خيارات نموذج المعلم لإضافة طلابه وتعديلهم (كـ lib/server/teacher-student-form.ts): حلقاته، وبرامج التحفيظ، والدورات
create function public.teacher_app_form_options() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'circles', coalesce((select jsonb_agg(x order by x ->> 'name') from (
        select distinct jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'center', c.center_id, 'programs', coalesce(to_jsonb(c.programs), '[]')) x
          from public.circle_teachers ct join public.circles c on c.id = ct.circle_id and c.active
         where ct.user_id = (select auth.uid()) and ct.valid_to is null) z), '[]'),
    'hifz_programs', coalesce((select jsonb_agg(jsonb_build_object('code', h.code, 'name', h.name, 'measure', h.measure) order by h.position)
                                 from public.hifz_programs h where h.active and h.course_program_id is null), '[]'),
    'course_programs', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name)
                                   from public.programs p where p.type = 'course' and p.active), '[]'))
$$;

revoke all on function public.teacher_app_student(uuid), public.teacher_app_form_options() from public, anon;
grant execute on function public.teacher_app_student(uuid), public.teacher_app_form_options() to authenticated;
