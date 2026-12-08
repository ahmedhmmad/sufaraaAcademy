-- spec/106: فصل التقدّم بين البرامج. رصد برنامج غير التحفيظ (تحسين تلاوة وغيره) لا يدخل إنجاز التحفيظ (الأرباع والأجزاء
-- والموضع والخريطة)، ولكل برنامج بدايته (آخر حفظ جديد فيه) وسجله. والعمل بلا برنامج (الصفوف القديمة) تحفيظ: نتائجهم كما هي.
--
-- أثر النشر (spec/106 §أثر): يُشغَّل قبل النشر ويُعرض على المالك؛ الطلاب الذين لهم رصد في برنامج غير التحفيظ، بالأرباع الحالية
-- (المحسوبة مع ذلك الرصد) والأرباع بعد الفصل (التحفيظ وحده):
--   select p.full_name as student, c.name as center,
--          sp.total_new_quarters as old_new_quarters,
--          coalesce(sum(w.quarters) filter (where w.kind = 'new_memorization' and coalesce(w.program, 'hifz') = 'hifz'), 0) as new_new_quarters,
--          sp.total_review_quarters as old_review_quarters,
--          coalesce(sum(w.quarters) filter (where w.kind = 'review' and coalesce(w.program, 'hifz') = 'hifz'), 0) as new_review_quarters,
--          sp.current_juz as old_current_juz, sp.juz_completed_count as old_completed_juz
--     from public.students s
--     join public.profiles p on p.id = s.profile_id
--     join public.centers c on c.id = s.home_center_id
--     left join public.student_progress sp on sp.student_id = s.id
--     join public.student_work w on w.student_id = s.id and w.voided_at is null
--    where exists (select 1 from public.student_work x where x.student_id = s.id and x.voided_at is null
--                    and coalesce(x.program, 'hifz') <> 'hifz' and x.kind in ('new_memorization', 'review'))
--    group by p.full_name, c.name, sp.total_new_quarters, sp.total_review_quarters, sp.current_juz, sp.juz_completed_count
--    order by c.name, p.full_name;

-- ---------------------------------------------------------------- العمل يحسب في التحفيظ؟
create function private.work_counts_as_hifz(p_program text) returns boolean
language sql immutable set search_path = '' as $$ select p_program is null or p_program = 'hifz' $$;
revoke all on function private.work_counts_as_hifz(text) from public, anon;
grant execute on function private.work_counts_as_hifz(text) to authenticated;

-- ---------------------------------------------------------------- المحركان: الأرباع من التحفيظ وحده
-- (المحرك بالموضع D174 والمحرك القديم بالأرباع؛ جملة المجموع فيهما واحدة)
do $patch$
declare
  v_sig text;
  v_def text;
  v_old constant text := 'from public.student_work where student_id = p_student and voided_at is null;';
  v_new constant text := 'from public.student_work where student_id = p_student and voided_at is null and private.work_counts_as_hifz(program);';
  v_n int;
begin
  foreach v_sig in array array['private.recompute_student_progress(uuid)', 'private.recompute_progress_by_quarters(uuid)'] loop
    v_def := pg_get_functiondef(v_sig::regprocedure);
    v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    if v_n <> 1 then raise exception 'spec/106: % فيها % موضعاً والمتوقع 1', v_sig, v_n; end if;
    execute replace(v_def, v_old, v_new);
  end loop;
end
$patch$;

-- ---------------------------------------------------------------- آخر موضع التحفيظ
create or replace function private.student_last_idx(p_student uuid) returns int
language plpgsql stable security definer set search_path = '' as $$
declare
  v_last int;
  v_last_at timestamptz;
  m public.student_position_marks;
begin
  select w.end_idx, w.created_at into v_last, v_last_at from public.student_work w
   where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null and w.end_idx is not null
     and private.work_counts_as_hifz(w.program)
   order by w.work_date desc, w.created_at desc limit 1;
  select * into m from public.student_position_marks where student_id = p_student;
  if found and (v_last is null or m.set_at > v_last_at) then return m.end_idx; end if;
  if v_last is null then
    select q.e into v_last from private.quran_map_ranges(p_student) q where q.src = 'imported' order by q.d desc limit 1;
  end if;
  return v_last;
end
$$;

-- ---------------------------------------------------------------- خريطة الحفظ: نطاقات التحفيظ
create or replace function private.quran_map_ranges(p_student uuid) returns table (src text, d date, s int, e int)
language sql stable set search_path = '' as $$
  select 'recorded', w.work_date, w.start_idx, w.end_idx from public.student_work w
   where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null and w.start_idx is not null and w.end_idx is not null
     and private.work_counts_as_hifz(w.program)
  union all
  select 'imported', r.period, x.rg[1], x.rg[2] from public.monthly_report_rows mr join public.monthly_reports r on r.id = mr.report_id
   cross join lateral (select private.notes_range(mr.teacher_notes) as rg) x
   where mr.student_id = p_student and x.rg is not null
$$;

-- ---------------------------------------------------------------- بداية الرصد التالي لكل برنامج
drop function public.next_work_start(uuid);
drop function private.next_work_start(uuid);
create function private.next_work_start(p_student uuid, p_program text default 'hifz') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_dir text;
  v_start_juz int;
  v_last int;
  v_idx int;
begin
  if not private.has_student_perm('recitation.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.read'));
  end if;
  select sp.direction, sp.start_juz into v_dir, v_start_juz from public.student_progress sp where sp.student_id = p_student;
  if private.work_counts_as_hifz(p_program) then
    -- D173: آخر موضع يدوي، أو آخر رصد، أو آخر نطاق مستورد (D161)
    v_last := private.student_last_idx(p_student);
  else
    -- غير التحفيظ: آخر حفظ جديد في البرنامج نفسه (الموضع اليدوي والنطاقات المستوردة للتحفيظ)
    select w.end_idx into v_last from public.student_work w
     where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null and w.end_idx is not null
       and w.program = p_program
     order by w.work_date desc, w.created_at desc limit 1;
  end if;
  v_idx := coalesce(private.next_ayah_idx(v_last, coalesce(v_dir, 'asc')), private.juz_entry_idx(coalesce(v_start_juz, case when v_dir = 'desc' then 30 else 1 end), coalesce(v_dir, 'asc')));
  return jsonb_build_object('start_idx', v_idx, 'juz', private.juz_of_idx(v_idx), 'direction', coalesce(v_dir, 'asc'), 'last_end_idx', v_last);
end
$$;
create function public.next_work_start(p_student uuid, p_program text default 'hifz') returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.next_work_start(p_student, p_program) $$;
revoke all on function private.next_work_start(uuid, text), public.next_work_start(uuid, text) from public, anon;
grant execute on function private.next_work_start(uuid, text), public.next_work_start(uuid, text) to authenticated;

-- ---------------------------------------------------------------- سجل الطالب لبرنامج
drop function public.list_student_work(uuid, int, text);
drop function private.list_student_work(uuid, int, text);
create function private.list_student_work(p_student uuid, p_limit int, p_cursor text, p_program text default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_limit int := least(greatest(coalesce(p_limit, 30), 1), 100);
  v_date date;
  v_at timestamptz;
  v_id uuid;
  v_rows jsonb;
  v_n int;
begin
  if not exists (select 1 from public.students where id = p_student) then perform private.raise_error('not_found'); end if;
  if not private.has_student_perm('recitation.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.read'));
  end if;
  if p_cursor is not null then
    begin
      v_date := split_part(p_cursor, '|', 1)::date;
      v_at := split_part(p_cursor, '|', 2)::timestamptz;
      v_id := split_part(p_cursor, '|', 3)::uuid;
    exception when others then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('cursor')));
    end;
  end if;
  with x as (
    select w.* from public.student_work w
     where w.student_id = p_student and w.voided_at is null
       and (p_program is null or coalesce(w.program, 'hifz') = p_program)
       and (p_cursor is null or (w.work_date, w.entered_at, w.id) < (v_date, v_at, v_id))
     order by w.work_date desc, w.entered_at desc, w.id desc
     limit v_limit + 1)
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'work_date', x.work_date, 'kind', x.kind, 'quarters', x.quarters, 'start_idx', x.start_idx, 'end_idx', x.end_idx,
           'note', x.note, 'program', x.program, 'circle_id', x.circle_id,
           'cursor', x.work_date || '|' || to_char(x.entered_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') || '|' || x.id)
           order by x.work_date desc, x.entered_at desc, x.id desc), '[]'),
         count(*)
    into v_rows, v_n from x;
  if v_n > v_limit then
    v_rows := v_rows - v_limit;
    return jsonb_build_object('items', v_rows, 'next_cursor', v_rows -> (v_limit - 1) ->> 'cursor');
  end if;
  return jsonb_build_object('items', v_rows, 'next_cursor', null);
end
$$;
create function public.list_student_work(p_student uuid, p_limit int default 30, p_cursor text default null, p_program text default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_student_work(p_student, p_limit, p_cursor, p_program) $$;
revoke all on function private.list_student_work(uuid, int, text, text), public.list_student_work(uuid, int, text, text) from public, anon, authenticated;
grant execute on function private.list_student_work(uuid, int, text, text), public.list_student_work(uuid, int, text, text) to authenticated;

-- ---------------------------------------------------------------- إعادة الحساب لمن له رصد في برنامج غير التحفيظ
do $recompute$
declare
  r record;
begin
  for r in select distinct w.student_id from public.student_work w where coalesce(w.program, 'hifz') <> 'hifz' loop
    perform private.recompute_student_progress(r.student_id);
  end loop;
end
$recompute$;
