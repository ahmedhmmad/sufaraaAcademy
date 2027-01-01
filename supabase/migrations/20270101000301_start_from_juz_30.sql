-- D311 (قرار المالك 2027-01-01، يكمل D310): من بدأ رصده في جزء عمّ ولا أجزاء مصرَّح بها تسنده فقد بدأ من الجزء 30،
-- فلا تُحسب له الأجزاء 1–29. كان من يبدأ من النبأ نزولاً (النبأ، النازعات…) يظهر بـ29 جزءاً بالاتجاه الافتراضي.
-- وحين يخرج من جزء عمّ: إلى تبارك وما فوقه فهو صاعد من الناس (desc)، وإلى أول المصحف فهو نازل (asc من 30)؛ يُختار الأقل أجزاءً.
-- لا يمس ما ضُبط صراحةً، ولا من أتمّ الثلاثين، ولا يرفع عدد الأجزاء عمّا كان بالافتراضي.

-- خطة الطالب المستنتجة {dir, start}، أو null إن بقيت كما هي
create function private.inferred_plan(p_student uuid, p_dir text, p_start int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_pos int;
  v_first int;
  v_decl int;
  v_now int;
  v_asc int;
  v_desc int;
begin
  if p_dir <> 'asc' or p_start not in (1, 30)
     or coalesce((select direction_set from public.student_progress where student_id = p_student), false)
     or (select count(distinct juz) from public.student_juz_completions where student_id = p_student) >= 30 then
    return null;
  end if;
  if private.work_suggests_desc(p_student) then return jsonb_build_object('dir', 'desc', 'start', 30); end if;

  v_pos := private.student_last_idx(p_student);
  if v_pos is null then return null; end if;
  -- أول ما رُصد أو استُورد
  select private.juz_of_idx(r.s) into v_first from (
    select w.work_date d, w.created_at c, w.start_idx s from public.student_work w
     where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null
       and w.start_idx is not null and w.end_idx is not null and private.work_counts_as_hifz(w.program)
    union all
    select q.d, null, q.s from private.quran_map_ranges(p_student) q where q.src = 'imported') r
   order by r.d, r.c nulls first, r.s limit 1;
  if v_first is distinct from 30 then return null; end if;

  v_now := jsonb_array_length(private.position_progress(p_dir, p_start, v_pos) -> 'completed');
  v_asc := jsonb_array_length(private.position_progress('asc', 30, v_pos) -> 'completed');
  v_desc := jsonb_array_length(private.position_progress('desc', 30, v_pos) -> 'completed');
  select nullif(d.memorized_juz, 0) into v_decl from public.student_details d where d.student_id = p_student;
  if least(v_asc, v_desc) >= v_now or (v_decl is not null and abs(v_decl - least(v_asc, v_desc)) >= abs(v_decl - v_now)) then return null; end if;
  -- داخل جزء عمّ لا يُعرف الاتجاه بعد: نازل من أوله. وخارجه: الأقل أجزاءً
  return jsonb_build_object('dir', case when private.juz_of_idx(v_pos) = 30 or v_asc <= v_desc then 'asc' else 'desc' end, 'start', 30);
end
$$;
revoke all on function private.inferred_plan(uuid, text, int) from public, anon, authenticated;

do $patch$
declare
  v_def text := pg_get_functiondef('private.recompute_student_progress(uuid)'::regprocedure);
  v_old constant text := '  if v_dir = ''asc'' and v_start = 1
     and not coalesce((select direction_set from public.student_progress where student_id = p_student), false)
     and (select count(distinct juz) from public.student_juz_completions where student_id = p_student) < 30
     and private.work_suggests_desc(p_student) then
    v_dir := ''desc'';
    v_start := 30;
  end if;
';
  v_new constant text := '  r := private.inferred_plan(p_student, v_dir, v_start);
  if r is not null then
    v_dir := r ->> ''dir'';
    v_start := (r ->> ''start'')::int;
  end if;
';
  v_n int := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
begin
  if v_n <> 1 then raise exception 'D311: موضع الاستنتاج % والمتوقع 1', v_n; end if;
  execute replace(v_def, v_old, v_new);
end
$patch$;

-- الطلاب المتأثرون الآن (مرة واحدة)، والقبل والبعد في التدقيق. من له صف تقدم وموضع وخطة مستنتجة غير خطته
do $$
declare
  r record;
  v_before jsonb;
  v_n int := 0;
begin
  for r in
    select sp.student_id, s.home_center_id from public.student_progress sp join public.students s on s.id = sp.student_id
     where sp.direction = 'asc' and private.student_last_idx(sp.student_id) is not null
       and private.inferred_plan(sp.student_id, sp.direction, sp.start_juz) is not null
  loop
    v_before := private.student_achievements(r.student_id);
    perform private.recompute_student_progress(r.student_id);
    perform audit.log('progress_direction_fixed', 'students', r.student_id::text, r.home_center_id, array['direction', 'start_juz', 'achievements'],
                      jsonb_build_object('decision', 'D311', 'before', v_before, 'after', private.student_achievements(r.student_id)));
    v_n := v_n + 1;
  end loop;
  raise notice 'D311: صُحّح % طالباً', v_n;
end
$$;
