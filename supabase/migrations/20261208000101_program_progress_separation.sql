-- spec/106: فصل التقدّم بين البرامج. رصد برنامج غير التحفيظ (تحسين تلاوة وغيره) لا يدخل إنجاز التحفيظ (الأرباع والأجزاء
-- والموضع والخريطة)، ولكل برنامج بدايته (آخر حفظ جديد فيه) وسجله. والعمل بلا برنامج (الصفوف القديمة) تحفيظ: نتائجهم كما هي.
--
-- أثر النشر (spec/106 §أثر): يُشغَّل قبل النشر ويُعرض على المالك، داخل معاملة تُلغى فلا يتغير شيء:
--   begin;
--   \i supabase/migrations/20261208000101_program_progress_separation.sql
--   select student, center, old_new_quarters, new_new_quarters, old_review_quarters, new_review_quarters,
--          completed_juz, uncovered_completions from private.program_separation_impact();
--   rollback;
-- لكل طالب له رصد في برنامج غير التحفيظ: الأرباع قبل الفصل وبعده، وعدد الأجزاء المتمَّة، والإتمامات التي لا يسندها التحفيظ
-- (الجزء، ومن أكّده، ومتى). هذه الإتمامات لا يحذفها الترحيل؛ حذفها قرار المالك.

-- ---------------------------------------------------------------- العمل يحسب في التحفيظ؟
create function private.work_counts_as_hifz(p_program text) returns boolean
language sql immutable set search_path = '' as $$ select p_program is null or p_program = 'hifz' $$;
revoke all on function private.work_counts_as_hifz(text) from public, anon, authenticated;

-- ---------------------------------------------------------------- المحركان: الأرباع من التحفيظ وحده
-- (المحرك بالموضع D174 والمحرك القديم بالأرباع). وآخر تاريخ عمل يبقى من كل البرامج (آخر نشاط)
do $patch$
declare
  v_sig text;
  v_def text;
  v_kind text;
  v_old text;
  v_n int;
begin
  foreach v_sig in array array['private.recompute_student_progress(uuid)', 'private.recompute_progress_by_quarters(uuid)'] loop
    v_def := pg_get_functiondef(v_sig::regprocedure);
    foreach v_kind in array array['new_memorization', 'review'] loop
      v_old := format('sum(quarters) filter (where kind = %L)', v_kind);
      v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
      if v_n <> 1 then raise exception 'spec/106: % فيها % موضعاً لـ% والمتوقع 1', v_sig, v_n, v_kind; end if;
      v_def := replace(v_def, v_old, format('sum(quarters) filter (where kind = %L and private.work_counts_as_hifz(program))', v_kind));
    end loop;
    execute v_def;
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

-- ---------------------------------------------------------------- سجل لوحة التسجيل بطلب واحد
-- لكل طالب يقرأ المستدعي تسميعه: آخر p_limit عمل قبل p_before في برنامجه الحالي (برنامج تسجيله النشط في حلقة اللوحة p_circle كما في list_circle_day، null = تحفيظ)،
-- ومعها آخر حفظ جديد بنهاية في البرنامج نفسه إن لم يكن بينها. الناتج {student_id: [items]} والأحدث أولاً.
create function private.circle_work_history(p_circle uuid, p_students uuid[], p_limit int, p_before date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_limit int := least(greatest(coalesce(p_limit, 12), 1), 50);
  v_out jsonb := '{}';
  v_sid uuid;
  v_prog text;
  v_items jsonb;
begin
  foreach v_sid in array coalesce(p_students, '{}') loop
    continue when v_out ? v_sid::text or not private.has_student_perm('recitation.read', v_sid);
    v_prog := null;
    select e.program into v_prog from public.enrollments e
     where e.student_id = v_sid and e.circle_id = p_circle and e.status = 'active'
     order by e.start_date desc limit 1;
    v_prog := coalesce(v_prog, 'hifz');
    with mine as (
      select w.* from public.student_work w
       where w.student_id = v_sid and w.voided_at is null
         and (p_before is null or w.work_date < p_before)
         and (case when v_prog = 'hifz' then private.work_counts_as_hifz(w.program) else w.program = v_prog end)),
    recent as (select * from mine order by work_date desc, entered_at desc, id desc limit v_limit),
    last_new as (
      select * from mine where kind = 'new_memorization' and end_idx is not null
         and not exists (select 1 from recent r where r.kind = 'new_memorization' and r.end_idx is not null)
       order by work_date desc, entered_at desc, id desc limit 1),
    x as (select * from recent union all select * from last_new)
    select coalesce(jsonb_agg(jsonb_build_object('work_date', x.work_date, 'kind', x.kind, 'quarters', x.quarters, 'note', x.note,
             'start_idx', x.start_idx, 'end_idx', x.end_idx, 'program', x.program)
             order by x.work_date desc, x.entered_at desc, x.id desc), '[]')
      into v_items from x;
    v_out := v_out || jsonb_build_object(v_sid::text, v_items);
  end loop;
  return v_out;
end
$$;
create function public.circle_work_history(p_circle uuid, p_students uuid[], p_limit int default 12, p_before date default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.circle_work_history(p_circle, p_students, p_limit, p_before) $$;
revoke all on function private.circle_work_history(uuid, uuid[], int, date), public.circle_work_history(uuid, uuid[], int, date) from public, anon, authenticated;
grant execute on function private.circle_work_history(uuid, uuid[], int, date), public.circle_work_history(uuid, uuid[], int, date) to authenticated;


-- ---------------------------------------------------------------- أثر الفصل للمالك (spec/106 §أثر)
-- لكل طالب له رصد قائم في برنامج غير التحفيظ: الأرباع قبل الفصل (كل البرامج) وبعده (التحفيظ وحده)، وعدد الأجزاء المتمَّة،
-- والإتمامات التي لا يسندها التحفيظ: بموضع تحفيظ معروف = ما لا يُتمّه الموضع؛ وبلا موضع = ما سُجِّل عند أرباع تزيد على أرباع التحفيظ.
-- لا تُحذف هذه الإتمامات في الترحيل (قد يكون المعلم أكّدها): القرار للمالك. لا يُمنح لأحد (يُشغَّل من psql).
create function private.program_separation_impact()
returns table (student_id uuid, student text, center text, old_new_quarters numeric, new_new_quarters numeric,
               old_review_quarters numeric, new_review_quarters numeric, completed_juz int, uncovered_completions jsonb)
language sql stable security definer set search_path = '' as $$
  with st as (
    select s.id, p.full_name, c.name as center, private.student_last_idx(s.id) as pos,
           coalesce(sp.direction, 'asc') as dir, coalesce(sp.start_juz, case when sp.direction = 'desc' then 30 else 1 end) as start_juz,
           coalesce(sum(w.quarters) filter (where w.kind = 'new_memorization'), 0) as old_new,
           coalesce(sum(w.quarters) filter (where w.kind = 'new_memorization' and private.work_counts_as_hifz(w.program)), 0) as new_new,
           coalesce(sum(w.quarters) filter (where w.kind = 'review'), 0) as old_rev,
           coalesce(sum(w.quarters) filter (where w.kind = 'review' and private.work_counts_as_hifz(w.program)), 0) as new_rev
      from public.students s
      join public.profiles p on p.id = s.profile_id
      join public.centers c on c.id = s.home_center_id
      left join public.student_progress sp on sp.student_id = s.id
      join public.student_work w on w.student_id = s.id and w.voided_at is null
     where exists (select 1 from public.student_work x where x.student_id = s.id and x.voided_at is null
                     and not private.work_counts_as_hifz(x.program))
     group by s.id, p.full_name, c.name, sp.direction, sp.start_juz)
  select st.id, st.full_name, st.center, st.old_new, st.new_new, st.old_rev, st.new_rev,
         (select count(distinct j.juz)::int from public.student_juz_completions j where j.student_id = st.id),
         (select coalesce(jsonb_agg(jsonb_build_object('juz', j.juz, 'confirmed_by', j.confirmed_by, 'confirmed_at', j.confirmed_at) order by j.juz), '[]')
            from public.student_juz_completions j
           where j.student_id = st.id
             and case when st.pos is not null
                      then not coalesce((private.position_progress(st.dir, st.start_juz, st.pos) -> 'completed') @> to_jsonb(j.juz::int), false)
                      else j.at_total_quarters > st.new_new end)
    from st
   order by st.center, st.full_name
$$;
revoke all on function private.program_separation_impact() from public, anon, authenticated;

-- ---------------------------------------------------------------- إعادة الحساب لمن له رصد في برنامج غير التحفيظ
do $recompute$
declare
  r record;
begin
  for r in select distinct w.student_id from public.student_work w where coalesce(w.program, 'hifz') <> 'hifz' and w.voided_at is null loop
    perform private.recompute_student_progress(r.student_id);
  end loop;
end
$recompute$;
