-- D174 (بطلب المالك 2026-11-25؛ يعدّل D52 وD53): الإنجاز من الموضع بالصفحات، مصدراً واحداً.
-- (1) position_progress(الاتجاه، جزء البداية، آخر موضع): الأجزاء المتمَّة قبل جزء الموضع في تسلسل الطالب، وما قطعه من جزء الموضع
--     موزوناً بالصفحات (ترقيم ref.quran_ayahs، D174): لكل صفحة في الجزء حصةُ آياته منها، والمحفوظ بحصة الآيات المحفوظة، فمجموع
--     صفحات الأجزاء 604 والصفحة المشتركة بين سورتين أو جزأين لا تُكمل جزءاً قبل أوانه. والموضع شامل. والتصاعدي من الناس (desc):
--     السور التالية لسورة الموضع حتى آخر الجزء كاملة، ثم سورة الموضع من أولها (في الجزء) إلى الموضع.
-- (2) المحرك: إن عُرف موضع الطالب (رصد، أو موضع يدوي، أو نطاق مستورد) فالإنجاز منه؛ والإتمامات تُعاد كلها منه إلا لمن أتمّ الثلاثين،
--     وآخر التسلسل (الختم) يبقى بتأكيد المعلم. وبلا موضع: المحرك القديم بتراكم الأرباع كما هو. ومجموع الأرباع إحصاء وتقارير.
-- (3) students.edit_approved: تعديل طالب له تقرير شهري معتمد (بياناته أو حفظه) يحتاجها، في القاعدة؛ وكل تعديل بها في التدقيق
--     بأشهر التقارير المعتمدة والإنجاز قبل وبعد. والتقارير المعتمدة والإجماليات المستوردة ولوحة الأوائل لا يمسّها الحساب.

-- ---------------------------------------------------------------- (1) الحساب من الموضع
create function private.position_progress(p_dir text, p_start int, p_pos int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  a ref.quran_ayahs;
  j int;
  v_w numeric;
  v_d numeric;
  v_frac numeric;
  v_k int;
  v_done int[] := '{}';
  v_cur int;
  v_pending boolean := false;
  i int;
  v_dir text := coalesce(p_dir, 'asc');
  v_start int := coalesce(p_start, case when p_dir = 'desc' then 30 else 1 end);
begin
  select * into a from ref.quran_ayahs where idx = p_pos;
  if not found then return null; end if;
  j := a.juz;
  select sum(x.in_juz::numeric / x.on_page), sum(x.done::numeric / x.on_page) into v_w, v_d
  from (
    select q.page, count(*) on_page,
           count(*) filter (where q.juz = j) in_juz,
           count(*) filter (where q.juz = j and (
             (v_dir <> 'desc' and q.idx <= p_pos)
             or (v_dir = 'desc' and (q.surah > a.surah or (q.surah = a.surah and q.idx <= p_pos))))) done
      from ref.quran_ayahs q
     where q.page in (select distinct page from ref.quran_ayahs where juz = j)
     group by q.page) x;
  v_frac := least(v_d / v_w, 1);
  v_k := least(private.juz_position(v_start, v_dir, j), 29);
  for i in 0 .. v_k - 1 loop
    v_done := v_done || private.juz_at(v_start, v_dir, i)::int;
  end loop;
  v_cur := j;
  if v_frac >= 1 then
    if v_k >= 29 then
      v_pending := true; -- آخر التسلسل: الختم يؤكده المعلم (D53)
    else
      v_done := v_done || j;
      v_cur := private.juz_at(v_start, v_dir, v_k + 1);
      v_frac := 0;
    end if;
  end if;
  return jsonb_build_object('current_juz', v_cur, 'completed', to_jsonb(v_done), 'fraction', round(v_frac, 6),
    'juz_pages', round(v_w, 6), 'pages_done', case when v_cur = j then round(v_d, 6) else 0 end, 'khatm_pending', v_pending);
end
$$;

-- صفحات الجزء موزونة (لاختبار مجموعها 604)
create function private.juz_page_weight(p_juz int) returns numeric
language sql stable security definer set search_path = '' as $$
  select sum(x.in_juz::numeric / x.on_page) from (
    select q.page, count(*) on_page, count(*) filter (where q.juz = p_juz) in_juz
      from ref.quran_ayahs q where q.page in (select distinct page from ref.quran_ayahs where juz = p_juz) group by q.page) x
$$;

-- ---------------------------------------------------------------- (2) المحرك
-- المحرك القديم بتراكم الأرباع يبقى باسم جديد لمن لا موضع له
do $patch$
declare
  v_def text := pg_get_functiondef('private.recompute_student_progress(uuid)'::regprocedure);
  v_old constant text := 'FUNCTION private.recompute_student_progress(';
begin
  if position(v_old in v_def) = 0 then raise exception 'D174: لم يُعثر على تعريف المحرك'; end if;
  execute replace(v_def, v_old, 'FUNCTION private.recompute_progress_by_quarters(');
end
$patch$;
revoke all on function private.recompute_progress_by_quarters(uuid) from public, anon;

create or replace function private.recompute_student_progress(p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  s public.students;
  v_pos int;
  v_dir text;
  v_start int;
  r jsonb;
  v_base_limit numeric;
  v_last_limit numeric;
  v_limit numeric;
  v_cur int;
  v_total_new numeric;
  v_total_rev numeric;
  v_last date;
  v_want int[];
  v_have int[];
  v_acc numeric := 0;
  v_by uuid;
  v_j int;
begin
  select * into s from public.students where id = p_student;
  if not found then return; end if;
  v_pos := private.student_last_idx(p_student);
  if v_pos is null then
    perform private.recompute_progress_by_quarters(p_student);
    return;
  end if;
  select direction, start_juz into v_dir, v_start from public.student_progress where student_id = p_student;
  v_dir := coalesce(v_dir, 'asc');
  v_start := coalesce(v_start, case when v_dir = 'desc' then 30 else 1 end);
  r := private.position_progress(v_dir, v_start, v_pos);
  if r is null then
    perform private.recompute_progress_by_quarters(p_student);
    return;
  end if;
  v_base_limit := coalesce((select (settings ->> 'juz_quarters')::int from public.centers where id = s.home_center_id), 80);
  v_last_limit := coalesce((select (settings ->> 'last_juz_quarters')::int from public.centers where id = s.home_center_id), 96);
  v_cur := (r ->> 'current_juz')::int;
  v_limit := case when v_cur = 30 then v_last_limit else v_base_limit end;

  -- الأرباع إحصاء (تقارير ولوحة أوائل)، لا تحسب الإنجاز
  select coalesce(sum(quarters) filter (where kind = 'new_memorization'), 0),
         coalesce(sum(quarters) filter (where kind = 'review'), 0),
         max(work_date) filter (where kind in ('new_memorization', 'review'))
    into v_total_new, v_total_rev, v_last
  from public.student_work where student_id = p_student and voided_at is null;

  -- الإتمامات من الموضع، إلا لمن أتمّ الثلاثين (ختمه مؤكَّد). تُعاد فقط إن اختلفت
  if (select count(distinct juz) from public.student_juz_completions where student_id = p_student) < 30 then
    select coalesce(array_agg(x::int order by x::int), '{}') into v_want from jsonb_array_elements_text(r -> 'completed') x;
    select coalesce(array_agg(juz::int order by juz), '{}') into v_have from public.student_juz_completions where student_id = p_student;
    if v_want is distinct from v_have then
      v_by := coalesce((select auth.uid()),
                       (select w.entered_by from public.student_work w where w.student_id = p_student order by w.created_at desc limit 1),
                       s.profile_id);
      delete from public.student_juz_completions where student_id = p_student;
      for v_j in select x::int from jsonb_array_elements_text(r -> 'completed') x loop
        v_acc := v_acc + case when v_j = 30 then v_last_limit else v_base_limit end;
        insert into public.student_juz_completions (student_id, center_id, juz, at_total_quarters, carry_quarters, confirmed_by)
        values (p_student, s.home_center_id, v_j, v_acc, 0, v_by);
      end loop;
    end if;
  end if;

  insert into public.student_progress as sp (student_id, center_id, start_juz, direction, total_new_quarters, total_review_quarters, current_juz,
                                             quarters_in_current_juz, juz_limit_quarters, juz_completion_pending, last_work_date, recomputed_at,
                                             juz_completed_count, completed_quran)
  values (p_student, s.home_center_id, v_start, v_dir, v_total_new, v_total_rev, v_cur,
          round(((r ->> 'fraction')::numeric) * v_limit), v_limit, (r ->> 'khatm_pending')::boolean, v_last, now(),
          (select count(distinct juz) from public.student_juz_completions where student_id = p_student), private.student_completed_quran(p_student))
  on conflict (student_id) do update set
    center_id = excluded.center_id, total_new_quarters = excluded.total_new_quarters,
    total_review_quarters = excluded.total_review_quarters, current_juz = excluded.current_juz,
    quarters_in_current_juz = excluded.quarters_in_current_juz, juz_limit_quarters = excluded.juz_limit_quarters,
    juz_completion_pending = excluded.juz_completion_pending, last_work_date = excluded.last_work_date, recomputed_at = excluded.recomputed_at,
    juz_completed_count = excluded.juz_completed_count, completed_quran = excluded.completed_quran;
end
$$;

-- إعادة حساب الإنجاز لطلاب حلقة أو الأكاديمية كلها (بعد النشر، أو بعد تصحيح دفعة). للإدارة العامة وحدها
create function private.recompute_all_progress(p_circle uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  r record;
  v_pos int := 0;
  v_q int := 0;
begin
  if not exists (select 1 from public.user_global_roles g where g.user_id = (select auth.uid()) and g.role in ('admin', 'academy_director')) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'actor_not_admin'));
  end if;
  for r in
    select distinct e.student_id from public.enrollments e join public.circles c on c.id = e.circle_id
     where e.status = 'active' and c.active and c.type = 'hifz' and (p_circle is null or c.id = p_circle)
  loop
    if private.student_last_idx(r.student_id) is null then v_q := v_q + 1; else v_pos := v_pos + 1; end if;
    perform private.recompute_student_progress(r.student_id);
  end loop;
  perform audit.log('progress_recomputed_all', 'circles', coalesce(p_circle::text, 'all'), null, array['student_progress'],
                    jsonb_build_object('by_position', v_pos, 'by_quarters', v_q));
  return jsonb_build_object('by_position', v_pos, 'by_quarters', v_q);
end
$$;
create function public.recompute_all_progress(p_circle uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.recompute_all_progress(p_circle) $$;

-- ---------------------------------------------------------------- (3) طالب له تقرير معتمد
-- مدير الأكاديمية (لا عمود له في permissions.yaml، ولا يُمنح المشرف العام)
insert into public.role_permissions (role, permission, scope, qualifier, condition, requires_setting)
values ('academy_director', 'students.edit_approved', 'global', null, null, null)
on conflict do nothing;

-- إنجاز الطالب للتدقيق قبل التعديل وبعده
create function private.student_achievements(p_student uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'direction', sp.direction, 'start_juz', sp.start_juz, 'current_juz', sp.current_juz,
    'quarters_in_current_juz', sp.quarters_in_current_juz, 'juz_completed_count', sp.juz_completed_count,
    'completed_quran', sp.completed_quran, 'last_idx', private.student_last_idx(p_student),
    'completed', (select coalesce(jsonb_agg(juz order by juz), '[]') from public.student_juz_completions where student_id = p_student))
  from (select 1) one left join public.student_progress sp on sp.student_id = p_student
$$;

-- بلا تقرير معتمد: null. وبه: الصلاحية لازمة (وإلا رفض برسالة واضحة)، ويعاد الأشهر والإنجاز قبل التعديل
create function private.approved_edit_guard(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_months jsonb;
begin
  select jsonb_agg(distinct to_char(r.period, 'YYYY-MM')) into v_months
    from public.monthly_report_rows rr join public.monthly_reports r on r.id = rr.report_id
   where rr.student_id = p_student and r.status = 'approved';
  if v_months is null then return null; end if;
  if not private.has_student_perm('students.edit_approved', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.edit_approved', 'reason', 'student_has_approved_report', 'months', v_months));
  end if;
  return jsonb_build_object('months', v_months, 'before', private.student_achievements(p_student));
end
$$;

create function private.audit_approved_edit(p_student uuid, p_via text, p_guard jsonb) returns void
language sql security definer set search_path = '' as $$
  select audit.log('student_edit_with_approved_report', 'students', p_student::text,
                   (select home_center_id from public.students where id = p_student), array['achievements'],
                   jsonb_build_object('via', p_via, 'approved_months', p_guard -> 'months',
                                      'before', p_guard -> 'before', 'after', private.student_achievements(p_student)))
$$;

-- الدالتان الموحَّدتان (D173) تمرّان بالحارس: الجسم القائم باسم _core، والاسم القائم غلاف
do $patch$
declare
  v_def text;
begin
  v_def := pg_get_functiondef('private.save_student(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date)'::regprocedure);
  execute replace(v_def, 'FUNCTION private.save_student(', 'FUNCTION private.save_student_core(');
  v_def := pg_get_functiondef('private.save_student_progress(uuid, text, int, int, int)'::regprocedure);
  execute replace(v_def, 'FUNCTION private.save_student_progress(', 'FUNCTION private.save_student_progress_core(');
end
$patch$;

create or replace function private.save_student(
  p_student uuid, p_full_name text, p_gender text, p_program text, p_course_program uuid,
  p_whatsapp text, p_guardian_phone text, p_plan_quarters int,
  p_birth_date date, p_delivery_mode text, p_memorized_juz int, p_ahkam text[], p_start_date date
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_guard jsonb;
  v_out jsonb;
begin
  if not private.has_student_perm('students.edit', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.edit'));
  end if;
  v_guard := private.approved_edit_guard(p_student);
  v_out := private.save_student_core(p_student, p_full_name, p_gender, p_program, p_course_program, p_whatsapp, p_guardian_phone,
                                     p_plan_quarters, p_birth_date, p_delivery_mode, p_memorized_juz, p_ahkam, p_start_date);
  if v_guard is not null then perform private.audit_approved_edit(p_student, 'save_student', v_guard); end if;
  return v_out;
end
$$;

create or replace function private.save_student_progress(p_student uuid, p_direction text, p_start_juz int, p_last_idx int, p_memorized_juz int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_guard jsonb;
  v_out jsonb;
begin
  if not private.has_student_perm('students.edit_progress', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.edit_progress'));
  end if;
  v_guard := private.approved_edit_guard(p_student);
  v_out := private.save_student_progress_core(p_student, p_direction, p_start_juz, p_last_idx, p_memorized_juz);
  -- الموضع الجديد يعيد حساب الإنجاز فوراً (من الموضع بالصفحات)
  perform private.recompute_student_progress(p_student);
  if v_guard is not null then perform private.audit_approved_edit(p_student, 'save_student_progress', v_guard); end if;
  return coalesce((select to_jsonb(x) from public.student_progress x where x.student_id = p_student), '{}'::jsonb)
         || jsonb_build_object('last_idx', private.student_last_idx(p_student));
end
$$;

revoke all on function private.position_progress(text, int, int), private.juz_page_weight(int), private.recompute_all_progress(uuid),
  public.recompute_all_progress(uuid), private.student_achievements(uuid), private.approved_edit_guard(uuid), private.audit_approved_edit(uuid, text, jsonb),
  private.save_student_core(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date),
  private.save_student_progress_core(uuid, text, int, int, int) from public, anon;
grant execute on function private.position_progress(text, int, int), private.juz_page_weight(int), private.recompute_all_progress(uuid),
  public.recompute_all_progress(uuid), private.student_achievements(uuid), private.approved_edit_guard(uuid), private.audit_approved_edit(uuid, text, jsonb),
  private.save_student_core(uuid, text, text, text, uuid, text, text, int, date, text, int, text[], date),
  private.save_student_progress_core(uuid, text, int, int, int) to authenticated;

-- ---------------------------------------------------------------- (4) «بانتظار إجرائي»: طلاب المعلم بلا اتجاه أو موضع
do $patch$
declare
  v_def text := pg_get_functiondef('private.my_pending_actions()'::regprocedure);
  v_old constant text := '  ) t), ''[]''::jsonb);';
  v_new constant text := '    union all
    -- D174: طلاب حلقات المعلم الذين لا اتجاه لهم أو لا يُعرف آخر موضعهم: يكملها من شاشة الطالب أو ملف بيانات الطلاب
    select jsonb_build_object(''kind'', ''student_data'', ''type'', ''student_progress'', ''title'', ''أكمل بيانات الحفظ: '' || p.full_name,
                              ''detail'', concat_ws('' و'', case when sp.direction is null then ''بلا اتجاه'' end,
                                                         case when private.student_last_idx(s.id) is null then ''بلا آخر موضع'' end) || '' · '' || ci.name,
                              ''link'', ''/students/'' || s.id || ''/edit'', ''since'', e.start_date)
      from public.circle_teachers ct join public.circles ci on ci.id = ct.circle_id and ci.active and ci.type = ''hifz''
      join public.enrollments e on e.circle_id = ci.id and e.status = ''active''
      join public.students s on s.id = e.student_id join public.profiles p on p.id = s.profile_id
      left join public.student_progress sp on sp.student_id = s.id
     where ct.user_id = v_actor and ct.valid_to is null
       and (sp.direction is null or private.student_last_idx(s.id) is null)
  ) t), ''[]''::jsonb);';
  v_n int := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
begin
  if v_n <> 1 then raise exception 'D174: my_pending_actions فيها % موضعاً والمتوقع 1', v_n; end if;
  execute replace(v_def, v_old, v_new);
end
$patch$;
