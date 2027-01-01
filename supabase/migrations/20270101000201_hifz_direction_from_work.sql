-- D310: إصلاح «الحفظ بالكامل» لمن يحفظ من الناس صعوداً (بلاغ المالك 2027-01-01). سببان:
-- (1) صف التقدم يُنشأ بالاتجاه الافتراضي (من الفاتحة، الجزء 1)، والرصد اليومي لا يصححه: فمن رُصد له «من الناس إلى الشمس»
--     حُسبت له الأجزاء 1–29 محفوظة. الآن يُستنتج الاتجاه من تسلسل الرصد ما دام الاتجاه افتراضياً لم يضبطه أحد (D173: المستنتج يسبق الافتراضي).
-- (2) تغيير الاتجاه بلا جزء بداية (رفع تقرير المعلم) كان يُبقي البداية 1 مع «من الناس»، فيُحسب الجزء الأول محفوظاً. الآن تنتقل البداية معه إلى 30.

alter table public.student_progress add column direction_set boolean not null default false;
comment on column public.student_progress.direction_set is 'ضُبط الاتجاه صراحةً (شاشة الطالب أو ملف)؛ وإلا فهو افتراضي يُستنتج من الرصد';

-- هل يدل الرصد على الحفظ من الناس صعوداً؟ الانتقالات بين السور: النازلة في رقم السورة أكثر من الصاعدة.
-- والدوران عند طرفي المصحف (الناس ← الفاتحة والعكس) ليس دليلاً. ومن لم يُرصد له إلا الناس فقد بدأ منها.
-- ولا يُقبل الاستنتاج إن زاد الأجزاء المتمَّة بلا سند: مع أجزاء مصرَّح بها يُقبل إن كان أقرب إليها، وبدونها إن لم يزد العدد.
create function private.work_suggests_desc(p_student uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  with r as (
    select w.work_date d, w.created_at c, w.start_idx s, w.end_idx e from public.student_work w
     where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null
       and w.start_idx is not null and w.end_idx is not null and private.work_counts_as_hifz(w.program)
    union all
    select q.d, null, q.s, q.e from private.quran_map_ranges(p_student) q where q.src = 'imported'
  ), p as (
    select x.surah, lag(x.surah) over (order by r.d, r.c nulls first, r.s, x.k) prev
      from r cross join lateral (values (0, private.surah_of_idx(r.s)), (1, private.surah_of_idx(r.e))) x(k, surah)
  ), n as (
    select count(*) filter (where surah < prev and not (prev >= 78 and surah <= 2)) down,
           count(*) filter (where surah > prev and not (prev = 1 and surah >= 78)) up,
           min(surah) lo
      from p
  )
  , x as (
    select jsonb_array_length(private.position_progress('asc', 1, l.pos) -> 'completed') a,
           jsonb_array_length(private.position_progress('desc', 30, l.pos) -> 'completed') z,
           (select nullif(d.memorized_juz, 0) from public.student_details d where d.student_id = p_student) decl
      from (select private.student_last_idx(p_student) pos) l
  )
  select coalesce((n.down > n.up or (n.down = 0 and n.up = 0 and n.lo = 114))
                  and case when x.decl is null then x.z <= x.a else abs(x.decl - x.z) < abs(x.decl - x.a) end, false)
    from n, x
$$;
revoke all on function private.work_suggests_desc(uuid) from public, anon, authenticated;

do $patch$
declare
  v_def text;
  v_old text;
  v_new text;
  v_step int;
  v_n int;
begin
  for v_step in 1 .. 4 loop
    v_def := pg_get_functiondef((case when v_step <= 2 then 'private.recompute_student_progress(uuid)'
                                      else 'private.save_student_progress_core(uuid, text, int, int, int)' end)::regprocedure);
    if v_step = 1 then
      v_old := '  r := private.position_progress(v_dir, v_start, v_pos);';
      v_new := '  -- الاتجاه الافتراضي (لم يضبطه أحد) يُصحَّح من تسلسل الرصد
  if v_dir = ''asc'' and v_start = 1
     and not coalesce((select direction_set from public.student_progress where student_id = p_student), false)
     and (select count(distinct juz) from public.student_juz_completions where student_id = p_student) < 30
     and private.work_suggests_desc(p_student) then
    v_dir := ''desc'';
    v_start := 30;
  end if;
' || v_old;
    elsif v_step = 2 then
      v_old := '    center_id = excluded.center_id, total_new_quarters = excluded.total_new_quarters,';
      v_new := '    start_juz = excluded.start_juz, direction = excluded.direction,
' || v_old;
    elsif v_step = 3 then
      v_old := '  v_start := coalesce(p_start_juz, v_old_start, case when v_dir = ''desc'' then 30 else 1 end);';
      v_new := '  -- تغيّر الاتجاه بلا بداية جديدة، والبداية هي الافتراضية للاتجاه القديم: تنتقل إلى افتراضية الجديد
  v_start := coalesce(p_start_juz,
                      case when v_dir <> v_old_dir and v_old_start = case when v_old_dir = ''desc'' then 30 else 1 end then null else v_old_start end,
                      case when v_dir = ''desc'' then 30 else 1 end);';
    else
      -- قبل إعادة الحساب في الدالة نفسها، فلا يُستنتج ما ضُبط صراحةً
      v_old := '  if v_old_dir is null or v_dir <> v_old_dir or v_start <> v_old_start then';
      v_new := '  if p_direction is not null then
    insert into public.student_progress (student_id, center_id, start_juz, direction, current_juz, direction_set)
    values (p_student, s.home_center_id, v_start, v_dir, v_start, true)
    on conflict (student_id) do update set direction_set = true;
  end if;
' || v_old;
    end if;
    v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    if v_n <> 1 then raise exception 'hifz_direction: الخطوة % لها % موضعاً والمتوقع 1', v_step, v_n; end if;
    execute replace(v_def, v_old, v_new);
  end loop;
end
$patch$;

-- ---------------------------------------------------------------- الطلاب المتأثرون الآن (مرة واحدة)
-- (أ) «من الناس» ببداية 1 ولا شيء له في الجزء الأول: أثر الخطأ (2)، فبدايته 30. (ب) الافتراضي الذي يدل رصده على «من الناس».
-- من أتمّ الثلاثين لا يُمسّ، ولا التقارير المعتمدة ولا الأجزاء المصرَّح بها في بيانات الطالب. والقبل والبعد في التدقيق.
do $$
declare
  r record;
  v_before jsonb;
  v_n int := 0;
begin
  for r in
    select sp.student_id, sp.direction, s.home_center_id
      from public.student_progress sp join public.students s on s.id = sp.student_id
     where sp.start_juz = 1
       and (select count(distinct c.juz) from public.student_juz_completions c where c.student_id = sp.student_id) < 30
       and ((sp.direction = 'desc' and private.student_last_idx(sp.student_id) is not null
             and private.juz_of_idx(private.student_last_idx(sp.student_id)) <> 1
             and not exists (select 1 from private.quran_map_ranges(sp.student_id) q where private.juz_of_idx(q.s) = 1 or private.juz_of_idx(q.e) = 1))
            or (sp.direction = 'asc' and private.work_suggests_desc(sp.student_id)))
  loop
    v_before := private.student_achievements(r.student_id);
    if r.direction = 'desc' then update public.student_progress set start_juz = 30 where student_id = r.student_id; end if;
    perform private.recompute_student_progress(r.student_id);
    perform audit.log('progress_direction_fixed', 'students', r.student_id::text, r.home_center_id, array['direction', 'start_juz', 'achievements'],
                      jsonb_build_object('before', v_before, 'after', private.student_achievements(r.student_id)));
    v_n := v_n + 1;
  end loop;
  raise notice 'hifz_direction: صُحّح % طالباً', v_n;
end
$$;
