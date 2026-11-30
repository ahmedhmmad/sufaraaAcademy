-- D225 م-2 (spec/91 §2–§3): حفظ تقرير شهر المعلم المرفوع كما هو. الملف يُقرأ ويُفسَّر في المتصفح (lib/import/teacher-month-sheet.ts)،
-- وهنا التحقق والكتابة في معاملة واحدة للملف:
--   • عمل واحد لكل نوع (حفظ جديد/مراجعة/قراءة/تثبيت) بتاريخ آخر الشهر (أو آخر يوم تسجيل الطالب فيه، أو اليوم)، بسجل import_jobs
--     من نوع teacher_sheet هدفه الحلقة؛ وإعادة الرفع تلغي أعمال الرفع السابق للطالب في الشهر ولا تضيف فوقها.
--   • الطالب ذو الرصد اليومي في الشهر لا يُكتب له شيء بلا اختيار صريح (mode = file_total): يُضاف الفرق فقط، ولا يُحذف شيء.
--   • الموضع من نهاية عمل الحفظ نفسه (student_last_idx)، والاتجاه من النطاق العابر بين سورتين، والأجزاء المحفوظة وخطة الشهر التالي
--     بصلاحية students.edit_progress وإلا تُتخطى وتُذكر؛ وتغيير البرنامج بصلاحية enrollments.manage.
--   • سطر التقرير الشهري (مسودة؛ المعتمد يُرفض): أيام الحضور في sheet_attendance (كما الدورة، D122) والملاحظات.
-- الصلاحية reports.import_teacher_sheet تكفي لأعمال الشهر المستوردة (لا work.record_past_day): هي غرض الميزة.

alter table public.import_jobs drop constraint import_jobs_kind_check;
alter table public.import_jobs add constraint import_jobs_kind_check
  check (kind in ('student_work', 'teacher_attendance', 'exam_results', 'course_grades', 'teacher_sheet'));
alter table public.import_jobs drop constraint import_jobs_target_check;
alter table public.import_jobs add constraint import_jobs_target_check
  check ((kind in ('exam_results', 'course_grades', 'teacher_sheet')) = (target_id is not null));

-- ---------------------------------------------------------------- الرصد اليومي (غير المستورد) للطالب في الشهر
create function private.teacher_sheet_daily(p_student uuid, p_circle uuid, p_start date, p_end date) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'new_quarters', coalesce(sum(w.quarters) filter (where w.kind = 'new_memorization'), 0),
    'review_quarters', coalesce(sum(w.quarters) filter (where w.kind = 'review'), 0),
    'reading_pages', coalesce(sum(w.quarters) filter (where w.kind = 'reading'), 0) / 4,
    'reading_last', max(w.end_idx) filter (where w.kind = 'reading'),
    'tathbeet_quarters', coalesce(sum(w.quarters) filter (where w.kind = 'tathbeet'), 0),
    'attendance', (select count(*) from public.student_attendance a where a.student_id = p_student and a.circle_id = p_circle
                     and a.work_date >= p_start and a.work_date < p_end),
    'works', count(*))
  from public.student_work w
  where w.student_id = p_student and w.circle_id = p_circle and w.voided_at is null and w.import_job_id is null
    and w.kind <> 'new_assignment' and w.work_date >= p_start and w.work_date < p_end
$$;

-- ---------------------------------------------------------------- سياق المعاينة
create function private.teacher_sheet_context(p_circle uuid, p_period date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  c public.circles;
  v_start date := date_trunc('month', p_period)::date;
  v_end date := (date_trunc('month', p_period) + interval '1 month')::date;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_circle_perm('reports.import_teacher_sheet', p_circle) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'reports.import_teacher_sheet'));
  end if;
  return jsonb_build_object(
    'report_status', (select r.status from public.monthly_reports r where r.circle_id = p_circle and r.period = v_start),
    'can_change_program', private.has_permission('enrollments.manage', c.center_id),
    -- الذكاء الاصطناعي مفعَّل بمفتاح (D225 م-3): يظهر زر الاقتراح للخلايا غير المفهومة
    'ai_enabled', coalesce((select x.enabled and x.key_enc is not null from private.ai_settings x where x.id), false),
    'circle_programs', coalesce((select jsonb_agg(jsonb_build_object('code', h.code, 'name', h.name, 'measure', h.measure) order by h.position)
                                  from public.hifz_programs h where h.code = any (c.programs)), '[]'::jsonb),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id, 'name', p.full_name, 'program', e.program, 'direction', sp.direction, 'memorized_juz', d.memorized_juz,
        'can_edit_progress', private.has_student_perm('students.edit_progress', s.id),
        'daily', x.daily,
        'has_daily', (x.daily ->> 'works')::int > 0 or (x.daily ->> 'attendance')::int > 0,
        'imported', exists (select 1 from public.student_work w join public.import_jobs j on j.id = w.import_job_id and j.kind = 'teacher_sheet'
                            where w.student_id = s.id and w.circle_id = p_circle and w.voided_at is null and w.work_date >= v_start and w.work_date < v_end))
        order by p.full_name)
      from (select distinct on (e.student_id) e.* from public.enrollments e
             where e.circle_id = p_circle and e.start_date < v_end and (e.end_date is null or e.end_date >= v_start)
             order by e.student_id, (e.status = 'active') desc, e.start_date desc) e
      join public.students s on s.id = e.student_id
      join public.profiles p on p.id = s.profile_id
      left join public.student_progress sp on sp.student_id = s.id
      left join public.student_details d on d.student_id = s.id
      cross join lateral (select private.teacher_sheet_daily(s.id, p_circle, v_start, v_end) as daily) x), '[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- الحفظ
create function private.import_teacher_month_sheet(p_circle uuid, p_period date, p_file_sha256 text, p_file_name text,
                                                   p_memorization_time text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  r public.monthly_reports;
  e public.enrollments;
  v_start date := date_trunc('month', p_period)::date;
  v_end date := (date_trunc('month', p_period) + interval '1 month')::date;
  v_today date;
  v_date date;
  v_job uuid;
  v_teacher uuid;
  v_row jsonb;
  v_n int;
  v_student uuid;
  v_program text;
  v_measure text;
  v_daily jsonb;
  v_has_daily boolean;
  v_total boolean;
  v_q numeric;
  v_s int;
  v_t int;
  v_pos int;
  v_dir text;
  v_skipped jsonb := '[]'::jsonb;
  v_applied int := 0;
  v_seen uuid[] := '{}';
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_circle_perm('reports.import_teacher_sheet', p_circle) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'reports.import_teacher_sheet'));
  end if;
  if c.type <> 'hifz' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'teacher_sheet_hifz_only')); end if;
  v_today := private.center_today(c.center_id);
  if p_period is null or v_start > v_today or p_file_sha256 !~ '^[0-9a-f]{64}$' or jsonb_typeof(p_rows) <> 'array'
     or jsonb_array_length(p_rows) not between 1 and 300 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period', 'file_sha256', 'rows')));
  end if;

  -- التقرير: مسودة تُنشأ إن لم توجد، والمعتمد لا يُمس
  insert into public.monthly_reports (circle_id, center_id, teacher_id, period)
  values (p_circle, c.center_id, coalesce(
            (select ct.user_id from public.circle_teachers ct where ct.circle_id = p_circle and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from limit 1),
            v_actor), v_start)
  on conflict (circle_id, period) do nothing;
  select * into r from public.monthly_reports where circle_id = p_circle and period = v_start for update;
  if r.status = 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_approved')); end if;

  -- الملف نفسه للحلقة نفسها: يُلغى سجل رفعه السابق (وأعماله تُلغى صفاً صفاً أدناه)
  update public.import_jobs set status = 'voided', voided_at = now(), voided_by = v_actor, void_reason = 'أُعيد رفع ملف تقرير الشهر نفسه'
   where kind = 'teacher_sheet' and target_id = p_circle and file_sha256 = p_file_sha256 and status = 'applied';
  insert into public.import_jobs (kind, center_id, target_id, file_sha256, row_count, created_by, prior)
  values ('teacher_sheet', c.center_id, p_circle, p_file_sha256, jsonb_array_length(p_rows), v_actor,
          jsonb_build_object('period', v_start, 'file_name', left(coalesce(p_file_name, ''), 200)))
  returning id into v_job;

  for v_row in select * from jsonb_array_elements(p_rows) loop
    v_n := (v_row ->> 'row')::int;
    v_student := (v_row ->> 'student_id')::uuid;
    if v_student = any (v_seen) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('student_id'), 'row', v_n, 'reason', 'teacher_sheet_duplicate_student'));
    end if;
    v_seen := v_seen || v_student;
    select * into e from public.enrollments x
     where x.student_id = v_student and x.circle_id = p_circle and x.start_date < v_end and (x.end_date is null or x.end_date >= v_start)
     order by (x.status = 'active') desc, x.start_date desc limit 1;
    if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_not_enrolled_on_date', 'row', v_n)); end if;
    v_date := least(v_end - 1, v_today, coalesce(e.end_date, v_end - 1));
    v_date := greatest(v_date, e.start_date, v_start);

    -- البرنامج
    v_program := nullif(v_row ->> 'program', '');
    if v_program is not null and v_program is distinct from e.program then
      if not (v_program = any (c.programs)) then
        perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle', 'row', v_n));
      end if;
      if not private.has_permission('enrollments.manage', c.center_id) then
        perform private.raise_error('forbidden', jsonb_build_object('permission', 'enrollments.manage', 'row', v_n));
      end if;
      update public.enrollments set program = v_program where id = e.id;
    end if;
    v_measure := coalesce(private.program_measure(coalesce(v_program, e.program)), 'quran');
    if (v_row ? 'new' and jsonb_typeof(v_row -> 'new') = 'object' and v_measure <> 'quran')
       or (coalesce((v_row ->> 'review_quarters')::numeric, 0) > 0 and v_measure <> 'quran')
       or (v_row ? 'reading' and jsonb_typeof(v_row -> 'reading') = 'object' and v_measure <> 'book')
       or (v_row ? 'tathbeet' and jsonb_typeof(v_row -> 'tathbeet') = 'object' and v_measure <> 'pages') then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_kind_not_in_student_program', 'row', v_n));
    end if;

    -- الرصد اليومي: لا يُكتب شيء بلا اختيار صريح
    v_daily := private.teacher_sheet_daily(v_student, p_circle, v_start, v_end);
    v_has_daily := (v_daily ->> 'works')::int > 0 or (v_daily ->> 'attendance')::int > 0;
    v_total := coalesce(v_row ->> 'mode' = 'file_total', false);
    if v_has_daily and not v_total then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'teacher_sheet_daily_needs_choice', 'row', v_n));
    end if;

    -- الرفع السابق لهذا الطالب في الشهر يُستبدل
    update public.student_work w set voided_at = now(), voided_by = v_actor, void_reason = 'استُبدل برفع جديد لتقرير الشهر'
     where w.student_id = v_student and w.circle_id = p_circle and w.voided_at is null and w.work_date >= v_start and w.work_date < v_end
       and w.import_job_id in (select j.id from public.import_jobs j where j.kind = 'teacher_sheet' and j.target_id = p_circle);

    v_teacher := (select ct.user_id from public.circle_teachers ct where ct.circle_id = p_circle
                   and ct.valid_from <= v_date and (ct.valid_to is null or ct.valid_to >= v_date)
                   order by (ct.kind = 'main') desc, ct.valid_from limit 1);
    v_pos := null;

    -- الحفظ الجديد بنطاقه: الموضع من نهايته
    if jsonb_typeof(v_row -> 'new') = 'object' then
      v_s := (v_row -> 'new' ->> 'start_idx')::int;
      v_t := (v_row -> 'new' ->> 'end_idx')::int;
      v_q := (v_row -> 'new' ->> 'quarters')::numeric;
      if v_s is null or v_t is null or not private.quran_range_ok(v_s, v_t) or v_q is null or v_q <= 0 or v_q > 2416 then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx', 'quarters'), 'row', v_n));
      end if;
      if v_total then v_q := v_q - (v_daily ->> 'new_quarters')::numeric; end if;
      if v_q > 0 then
        insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters, start_idx, end_idx, import_job_id)
        values (v_student, p_circle, c.center_id, v_teacher, v_actor, v_date, 'new_memorization', v_q, v_s, v_t, v_job);
      else
        v_pos := v_t; -- المنجز يومياً يغطي الملف: الموضع وحده من الملف
      end if;
    end if;
    v_q := coalesce((v_row ->> 'review_quarters')::numeric, 0) - case when v_total then (v_daily ->> 'review_quarters')::numeric else 0 end;
    if v_q > 2416 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('review_quarters'), 'row', v_n)); end if;
    if v_q > 0 then
      insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters, import_job_id)
      values (v_student, p_circle, c.center_id, v_teacher, v_actor, v_date, 'review', v_q, v_job);
    end if;
    -- القراءة من صفحة إلى صفحة (مع الرصد اليومي: ما بعد آخر صفحة رُصدت فقط)
    if jsonb_typeof(v_row -> 'reading') = 'object' then
      v_s := (v_row -> 'reading' ->> 'from')::int;
      v_t := (v_row -> 'reading' ->> 'to')::int;
      if v_s is null or v_t is null or v_s < 1 or v_t < v_s then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx'), 'row', v_n));
      end if;
      if v_total and (v_daily ->> 'reading_last') is not null then v_s := greatest(v_s, (v_daily ->> 'reading_last')::int + 1); end if;
      if v_t >= v_s then
        insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters, start_idx, end_idx, import_job_id)
        values (v_student, p_circle, c.center_id, v_teacher, v_actor, v_date, 'reading', (v_t - v_s + 1) * 4, v_s, v_t, v_job);
      end if;
    end if;
    -- التثبيت بالصفحات (ونطاقه إن كُتب، D200)
    if jsonb_typeof(v_row -> 'tathbeet') = 'object' then
      v_s := (v_row -> 'tathbeet' ->> 'start_idx')::int;
      v_t := (v_row -> 'tathbeet' ->> 'end_idx')::int;
      v_q := (v_row -> 'tathbeet' ->> 'quarters')::numeric;
      if (v_s is null) <> (v_t is null) or (v_s is not null and not private.quran_range_ok(v_s, v_t)) or v_q is null or v_q <= 0 or v_q > 2416 then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx', 'quarters'), 'row', v_n));
      end if;
      if v_total then v_q := v_q - (v_daily ->> 'tathbeet_quarters')::numeric; end if;
      if v_q > 0 then
        insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters, start_idx, end_idx, import_job_id)
        values (v_student, p_circle, c.center_id, v_teacher, v_actor, v_date, 'tathbeet', v_q, v_s, v_t, v_job);
      end if;
    end if;

    -- الاتجاه (إن لم يُضبط) والأجزاء المحفوظة والموضع، وخطة الشهر التالي: بصلاحية students.edit_progress
    v_dir := nullif(v_row ->> 'direction', '');
    if v_dir is not null and v_dir not in ('asc', 'desc') then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('direction'), 'row', v_n));
    end if;
    -- الاتجاه من الملف (spec/91 §3) حين يعبر النطاق سورتين (المتصفح لا يرسله لنطاق داخل سورة)؛ وتغييره يعيد اشتقاق الإتمامات (D173)
    if v_dir is not null and exists (select 1 from public.student_progress sp where sp.student_id = v_student and sp.direction = v_dir) then v_dir := null; end if;
    if v_dir is not null or v_pos is not null or (v_row ->> 'memorized_juz') is not null or (v_row ->> 'plan_quarters') is not null then
      if private.has_student_perm('students.edit_progress', v_student) then
        if v_dir is not null or v_pos is not null or (v_row ->> 'memorized_juz') is not null then
          perform private.save_student_progress_core(v_student, v_dir, null, v_pos, (v_row ->> 'memorized_juz')::int);
        end if;
        if (v_row ->> 'plan_quarters') is not null then
          if (v_row ->> 'plan_quarters')::int not between 0 and 2416 then
            perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('plan_quarters'), 'row', v_n));
          end if;
          perform private.put_month_plan(v_student, v_end, (v_row ->> 'plan_quarters')::int);
        end if;
      else
        v_skipped := v_skipped || jsonb_build_object('row', v_n, 'reason', 'progress_needs_permission');
      end if;
    end if;
    perform private.recompute_student_progress(v_student);

    -- سطر التقرير الشهري
    if (v_row ->> 'attendance') is not null and (v_row ->> 'attendance')::int not between 0 and 31 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('attendance'), 'row', v_n));
    end if;
    insert into public.monthly_report_rows (report_id, student_id, new_quarters, review_quarters, attendance_days, completed_quran, sheet_attendance, teacher_notes)
    select r.id, v_student,
      coalesce((select sum(w.quarters) from public.student_work w where w.student_id = v_student and w.circle_id = p_circle
                and w.kind = 'new_memorization' and w.voided_at is null and w.work_date >= v_start and w.work_date < v_end), 0),
      coalesce((select sum(w.quarters) from public.student_work w where w.student_id = v_student and w.circle_id = p_circle
                and w.kind = 'review' and w.voided_at is null and w.work_date >= v_start and w.work_date < v_end), 0),
      (select count(*) from public.student_attendance a where a.student_id = v_student and a.circle_id = p_circle
         and a.status in ('present', 'late') and a.work_date >= v_start and a.work_date < v_end),
      private.student_completed_quran(v_student),
      (v_row ->> 'attendance')::int,
      left(nullif(btrim(v_row ->> 'notes'), ''), 1000)
    on conflict (report_id, student_id) do update set
      new_quarters = excluded.new_quarters, review_quarters = excluded.review_quarters, attendance_days = excluded.attendance_days,
      completed_quran = excluded.completed_quran, sheet_attendance = coalesce(excluded.sheet_attendance, monthly_report_rows.sheet_attendance),
      teacher_notes = coalesce(excluded.teacher_notes, monthly_report_rows.teacher_notes);
    v_applied := v_applied + 1;
  end loop;

  if nullif(btrim(coalesce(p_memorization_time, '')), '') is not null then
    update public.monthly_reports set memorization_time = left(btrim(p_memorization_time), 120) where id = r.id;
  end if;
  perform audit.log('teacher_sheet_imported', 'circles', p_circle::text, c.center_id, null,
                    jsonb_build_object('period', v_start, 'job', v_job, 'rows', v_applied, 'file_name', left(coalesce(p_file_name, ''), 200), 'skipped', v_skipped));
  return jsonb_build_object('job_id', v_job, 'applied', v_applied, 'skipped', v_skipped, 'report_id', r.id);
end
$$;

revoke all on function private.teacher_sheet_daily(uuid, uuid, date, date), private.teacher_sheet_context(uuid, date),
  private.import_teacher_month_sheet(uuid, date, text, text, text, jsonb) from public, anon, authenticated;
grant execute on function private.teacher_sheet_context(uuid, date), private.import_teacher_month_sheet(uuid, date, text, text, text, jsonb) to authenticated;

create function public.teacher_sheet_context(p_circle uuid, p_period date) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.teacher_sheet_context(p_circle, p_period) $$;
create function public.import_teacher_month_sheet(p_circle uuid, p_period date, p_file_sha256 text, p_file_name text,
                                                  p_memorization_time text, p_rows jsonb) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.import_teacher_month_sheet(p_circle, p_period, p_file_sha256, p_file_name, p_memorization_time, p_rows)
$$;
revoke all on function public.teacher_sheet_context(uuid, date), public.import_teacher_month_sheet(uuid, date, text, text, text, jsonb) from public, anon;
grant execute on function public.teacher_sheet_context(uuid, date), public.import_teacher_month_sheet(uuid, date, text, text, text, jsonb) to authenticated;
