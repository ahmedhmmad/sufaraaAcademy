-- D195 (بطلب المالك 2026-11-28): التمييز في محتوى رسالتي واتساب لولي الأمر بين «التقرير اليومي للطالب» و«التقرير الشهري للطالب»
-- بمكوّنات دفتر المعلم. اليومي: الحضور، الحفظ المنجز، المراجعة، الواجب، ملاحظات المعلم، المركز؛ بلا سطر «تقرير حلقة… ليوم…» ولا اسم المعلم.
-- الشهري: الجزء الحالي، عدد الأجزاء المحفوظة، مجموع حفظ الشهر ومراجعته، أيام الحضور «من» أيام انعقاد الحلقة، الخطة، ملاحظات المعلم، اسم المعلم، المركز.
-- الحمولة تزيد: center، والواجب (new_assignment) في work، وللشهري memorized_juz وmonth_review_quarters وpresent_days وrecorded_days وteacher_notes.

-- عدد الأجزاء المحفوظة: ما صرّح به الطالب عند الالتحاق، وكل جزء قبل أبكر موضع معروف في اتجاهه، وكل جزء غُطّيت آياته كلها
-- (نفس خريطة المصحف D161 بلا فحص الصلاحية لأن المرسِل خدمة)
create function private.student_memorized_juz(p_student uuid) returns int
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_dir text;
  v_declared int;
  v_edge int;
  v_n int;
begin
  select coalesce(sp.direction, 'asc') into v_dir from public.student_progress sp where sp.student_id = p_student;
  v_dir := coalesce(v_dir, 'asc');
  select least(greatest(coalesce(d.memorized_juz, 0), 0), 30) into v_declared from public.student_details d where d.student_id = p_student;
  select case when v_dir = 'desc' then max(greatest(s, e)) else min(least(s, e)) end into v_edge from private.quran_map_ranges(p_student);
  select count(*) into v_n from generate_series(1, 30) j
   where (v_dir = 'asc' and j <= coalesce(v_declared, 0)) or (v_dir = 'desc' and j >= 31 - coalesce(v_declared, 0))
      or (v_edge is not null and v_dir = 'asc' and private.juz_end(j) < v_edge)
      or (v_edge is not null and v_dir = 'desc' and private.juz_start(j) > v_edge)
      or (select count(distinct a) from private.quran_map_ranges(p_student) q cross join lateral private.range_ayahs(q.s, q.e) a
           where a between private.juz_start(j) and private.juz_end(j)) = private.juz_end(j) - private.juz_start(j) + 1;
  return v_n;
end
$$;
revoke all on function private.student_memorized_juz(uuid) from public, anon, authenticated;

create or replace function private.guardian_wa_payload(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'id', q.id, 'kind', q.kind, 'student', pr.full_name, 'gender', pr.gender, 'circle', c.name, 'circle_type', c.type,
    'center', ce.name,
    -- اليومي بلا اسم المعلم؛ والشهري باسم معلم الحلقة الأساسي (وإلا من طلب الإرسال)
    'teacher', case when q.kind = 'monthly' then coalesce(
        (select tp.full_name from public.circle_teachers ct join public.profiles tp on tp.id = ct.user_id
          where ct.circle_id = q.circle_id and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from limit 1), t.full_name) end,
    'work_date', q.work_date,
    'attendance', (select a.status from public.student_attendance a where a.student_id = q.student_id and a.circle_id = q.circle_id and a.work_date = q.work_date limit 1),
    'missed', coalesce((select to_jsonb(a.missed) from public.student_attendance a where a.student_id = q.student_id and a.circle_id = q.circle_id and a.work_date = q.work_date limit 1), '[]'::jsonb),
    'attendance_note', (select a.note from public.student_attendance a where a.student_id = q.student_id and a.circle_id = q.circle_id and a.work_date = q.work_date limit 1),
    'work', coalesce((select jsonb_agg(jsonb_build_object('kind', w.kind, 'quarters', w.quarters, 'start_idx', w.start_idx, 'end_idx', w.end_idx, 'note', w.note,
                                                          'book', h.book_title) order by w.entered_at)
                      from public.student_work w left join public.hifz_programs h on h.code = w.program
                      where w.student_id = q.student_id and w.circle_id = q.circle_id and w.work_date = q.work_date
                        and w.voided_at is null), '[]'::jsonb))
    || case when q.kind = 'monthly' then jsonb_build_object('monthly', jsonb_build_object(
         'current_juz', sp.current_juz,
         'memorized_juz', private.student_memorized_juz(q.student_id),
         'total_new_quarters', coalesce(sp.total_new_quarters, 0),
         'month_new_quarters', coalesce((select sum(w.quarters) from public.student_work w
                                          where w.student_id = q.student_id and w.kind = 'new_memorization' and w.voided_at is null
                                            and w.work_date >= date_trunc('month', q.work_date)::date and w.work_date <= q.work_date), 0),
         'month_review_quarters', coalesce((select sum(w.quarters) from public.student_work w
                                          where w.student_id = q.student_id and w.kind = 'review' and w.voided_at is null
                                            and w.work_date >= date_trunc('month', q.work_date)::date and w.work_date <= q.work_date), 0),
         'attendance', (select jsonb_build_object('present', count(*) filter (where a.status = 'present'), 'late', count(*) filter (where a.status = 'late'),
                                                  'absent', count(*) filter (where a.status = 'absent'), 'excused', count(*) filter (where a.status = 'excused'))
                          from public.student_attendance a
                         where a.student_id = q.student_id and a.work_date >= date_trunc('month', q.work_date)::date and a.work_date <= q.work_date),
         -- «عدد أيام الحضور: 2 من 15»: أيام حضوره (حاضر أو متأخر) من الأيام التي سُجّل فيها حضور للحلقة هذا الشهر حتى اليوم
         'present_days', (select count(distinct a.work_date) from public.student_attendance a
                           where a.student_id = q.student_id and a.circle_id = q.circle_id and a.status in ('present', 'late')
                             and a.work_date >= date_trunc('month', q.work_date)::date and a.work_date <= q.work_date),
         'recorded_days', (select count(distinct a.work_date) from public.student_attendance a
                            where a.circle_id = q.circle_id
                              and a.work_date >= date_trunc('month', q.work_date)::date and a.work_date <= q.work_date),
         'teacher_notes', (select nullif(btrim(mr.teacher_notes), '') from public.monthly_report_rows mr join public.monthly_reports r on r.id = mr.report_id
                            where mr.student_id = q.student_id and r.circle_id = q.circle_id and r.period = date_trunc('month', q.work_date)::date),
         'plan_kind', private.student_plan_kind(q.student_id),
         'plan_quarters', private.student_plan_for(q.student_id, q.work_date),
         'plan_done', private.student_plan_done(q.student_id, q.work_date)))
       else '{}'::jsonb end
  from public.guardian_wa_queue q
  join public.students s on s.id = q.student_id
  join public.profiles pr on pr.id = s.profile_id
  join public.circles c on c.id = q.circle_id
  join public.centers ce on ce.id = c.center_id
  left join public.profiles t on t.id = q.requested_by
  left join public.student_progress sp on sp.student_id = q.student_id
  where q.id = p_id
$$;
