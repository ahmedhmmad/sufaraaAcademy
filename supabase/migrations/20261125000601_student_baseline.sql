-- D173 م-3 (spec/71): نقطة الانطلاق (1 يناير 2027). لكل طالب تحفيظ: الاتجاه والبداية وآخر موضع (من م-1 وم-2) تصير
-- «أساساً»: الأجزاء المتمَّة في تسلسله قبل جزء موضعه، وتقدير ما حفظه من جزء موضعه، فتُعاد الإتمامات منها (ويبقى الختم المؤكَّد)،
-- ويُحسب الحفظ الجديد بعدها = الأساس + المسجَّل من تاريخ الانطلاق فقط؛ والإجماليات المستوردة قبله تبقى تاريخاً للتقارير.
-- التطبيق للإدارة العامة (مدير النظام ومدير الأكاديمية) وحدها، بتجربة أولاً، ويُسجَّل في التدقيق.

-- ما حفظه الطالب من جزء موضعه بالأرباع تقديراً، بنسبة الآيات (تتزايد مع الموضع دائماً؛ والرصد بعد الانطلاق بأرباعه الفعلية).
-- التنازلي من الفاتحة (asc): من أول الجزء إلى الموضع. التصاعدي من الناس (desc): السور التالية لسورة الموضع حتى آخر الجزء
-- كاملة، ثم من أول سورة الموضع (داخل الجزء) إلى الموضع.
create function private.quarters_into_juz(p_pos int, p_dir text, p_limit numeric) returns numeric
language plpgsql stable security definer set search_path = '' as $$
declare
  j int := private.juz_of_idx(p_pos);
  v_start int := private.juz_start(j);
  v_next int := case when j = 30 then 6237 else private.juz_start(j + 1) end;
  v_done numeric;
  s ref.surahs;
begin
  if p_dir = 'desc' then
    select * into s from ref.surahs where p_pos between first_index and last_index;
    v_done := ((v_next - 1) - least(s.last_index, v_next - 1)) + (p_pos - greatest(s.first_index, v_start) + 1);
  else
    v_done := p_pos - v_start + 1;
  end if;
  return round(least(greatest(v_done / (v_next - v_start), 0), 1) * p_limit);
end
$$;

-- ---------------------------------------------------------------- الأساس
create table public.student_baselines (
  student_id uuid primary key references public.students (id),
  direction text not null check (direction in ('asc', 'desc')),
  start_juz smallint not null check (start_juz between 1 and 30),
  position_idx smallint not null check (position_idx between 1 and 6236),
  current_juz smallint not null,
  completed_juz smallint not null check (completed_juz between 0 and 29),
  in_juz_quarters numeric(9,3) not null,
  base_quarters numeric(9,3) not null,
  effective_date date not null,
  set_at timestamptz not null default now(),
  set_by uuid
);
alter table public.student_baselines enable row level security;
alter table public.student_baselines force row level security;
create policy student_baselines_read on public.student_baselines for select to authenticated
  using (private.has_student_perm('recitation.read', student_id));
grant select on public.student_baselines to authenticated;

-- المحرك: الحفظ الجديد = الأساس + المسجَّل من تاريخ الانطلاق (يُستبدل التعبير وحده من التعريف الحالي، ويُتحقق من عدد المواضع)
do $patch$
declare
  v_def text := pg_get_functiondef('private.recompute_student_progress(uuid)'::regprocedure);
  v_old constant text := 'coalesce(sum(quarters) filter (where kind = ''new_memorization''), 0)';
  v_new constant text := 'coalesce((select b.base_quarters from public.student_baselines b where b.student_id = p_student), 0)'
    || ' + coalesce(sum(quarters) filter (where kind = ''new_memorization'' and work_date >= coalesce((select b.effective_date from public.student_baselines b where b.student_id = p_student), ''-infinity''::date)), 0)';
  v_n int := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
begin
  if v_n <> 1 then raise exception 'D173: recompute_student_progress فيها % موضعاً والمتوقع 1', v_n; end if;
  execute replace(v_def, v_old, v_new);
end
$patch$;

-- طالب واحد: p_apply = false تجربة بلا كتابة
create function private.apply_student_baseline(p_student uuid, p_effective date, p_apply boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.students;
  v_dir text;
  v_start int;
  v_pos int;
  v_cur int;
  v_k int;
  v_base_limit numeric;
  v_last_limit numeric;
  v_in numeric;
  v_total numeric := 0;
  v_juz int;
  i int;
begin
  select * into s from public.students where id = p_student for update;
  if not found then return jsonb_build_object('student_id', p_student, 'status', 'not_found'); end if;
  select direction, start_juz into v_dir, v_start from public.student_progress where student_id = p_student;
  v_dir := coalesce(v_dir, 'asc');
  v_start := coalesce(v_start, case when v_dir = 'desc' then 30 else 1 end);
  v_pos := private.student_last_idx(p_student);
  if v_pos is null then
    return jsonb_build_object('student_id', p_student, 'status', 'no_position', 'direction', v_dir, 'start_juz', v_start);
  end if;
  v_base_limit := coalesce((select (settings ->> 'juz_quarters')::int from public.centers where id = s.home_center_id), 80);
  v_last_limit := coalesce((select (settings ->> 'last_juz_quarters')::int from public.centers where id = s.home_center_id), 96);
  v_cur := private.juz_of_idx(v_pos);
  v_k := least(private.juz_position(v_start, v_dir, v_cur), 29);
  v_in := private.quarters_into_juz(v_pos, v_dir, case when v_cur = 30 then v_last_limit else v_base_limit end);

  if p_apply then
    -- الإتمامات تُعاد كلها من الأساس؛ إلا من أتمّ الأجزاء الثلاثين (ختمه مؤكَّد) فتبقى إتماماته.
    -- (لا يُعرف الختم بموضعه في التسلسل: إتمام آلي قديم بالاتجاه الخاطئ قد يقع آخرَ التسلسل الصحيح)
    if (select count(distinct juz) from public.student_juz_completions where student_id = p_student) < 30 then
      delete from public.student_juz_completions where student_id = p_student;
    else
      v_k := 0;
    end if;
  end if;
  for i in 0 .. v_k - 1 loop
    v_juz := private.juz_at(v_start, v_dir, i);
    v_total := v_total + case when v_juz = 30 then v_last_limit else v_base_limit end;
    if p_apply then
      insert into public.student_juz_completions (student_id, center_id, juz, at_total_quarters, carry_quarters, confirmed_by)
      values (p_student, s.home_center_id, v_juz, v_total, 0, (select auth.uid()));
    end if;
  end loop;

  if p_apply then
    insert into public.student_baselines (student_id, direction, start_juz, position_idx, current_juz, completed_juz, in_juz_quarters, base_quarters, effective_date, set_by)
    values (p_student, v_dir, v_start, v_pos, v_cur, v_k, v_in, v_total + v_in, p_effective, (select auth.uid()))
    on conflict (student_id) do update set direction = excluded.direction, start_juz = excluded.start_juz, position_idx = excluded.position_idx,
      current_juz = excluded.current_juz, completed_juz = excluded.completed_juz, in_juz_quarters = excluded.in_juz_quarters,
      base_quarters = excluded.base_quarters, effective_date = excluded.effective_date, set_at = now(), set_by = excluded.set_by;
    perform private.recompute_student_progress(p_student);
    perform audit.log('student_baseline_applied', 'students', p_student::text, s.home_center_id, array['juz_completions', 'progress'],
                      jsonb_build_object('direction', v_dir, 'start_juz', v_start, 'position_idx', v_pos, 'completed_juz', v_k,
                                         'in_juz_quarters', v_in, 'effective_date', p_effective));
  end if;
  return jsonb_build_object('student_id', p_student, 'status', case when p_apply then 'applied' else 'would_apply' end,
    'direction', v_dir, 'start_juz', v_start, 'position_idx', v_pos, 'current_juz', v_cur, 'completed_juz', v_k,
    'in_juz_quarters', v_in, 'base_quarters', v_total + v_in);
end
$$;

-- حلقة، أو الأكاديمية كلها (p_circle = null): طلاب التحفيظ القائمون. للإدارة العامة وحدها
create function private.apply_baselines(p_circle uuid, p_effective date, p_apply boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_rows jsonb := '[]';
  r record;
begin
  if not exists (select 1 from public.user_global_roles g where g.user_id = (select auth.uid()) and g.role in ('admin', 'academy_director')) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'actor_not_admin'));
  end if;
  if p_effective is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('effective_date')));
  end if;
  for r in
    select distinct e.student_id from public.enrollments e join public.circles c on c.id = e.circle_id
     where e.status = 'active' and c.active and c.type = 'hifz' and (p_circle is null or c.id = p_circle)
  loop
    v_rows := v_rows || private.apply_student_baseline(r.student_id, p_effective, p_apply);
  end loop;
  return jsonb_build_object(
    'apply', p_apply, 'effective_date', p_effective,
    'counts', (select coalesce(jsonb_object_agg(k, n), '{}') from (select x ->> 'status' k, count(*) n from jsonb_array_elements(v_rows) x group by 1) z),
    'rows', v_rows);
end
$$;
create function public.apply_baselines(p_circle uuid default null, p_effective date default null, p_apply boolean default false) returns jsonb
language sql security invoker set search_path = '' as $$ select private.apply_baselines(p_circle, p_effective, p_apply) $$;

revoke all on function private.quarters_into_juz(int, text, numeric), private.apply_student_baseline(uuid, date, boolean),
  private.apply_baselines(uuid, date, boolean), public.apply_baselines(uuid, date, boolean) from public, anon;
grant execute on function private.quarters_into_juz(int, text, numeric), private.apply_student_baseline(uuid, date, boolean),
  private.apply_baselines(uuid, date, boolean), public.apply_baselines(uuid, date, boolean) to authenticated;

-- ---------------------------------------------------------------- جودة البيانات (spec/71 م-3): قائمة إعداد للإدارة
create function private.data_quality_summary(p_period date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_period date := date_trunc('month', coalesce(p_period, current_date))::date;
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  return jsonb_build_object(
    'period', v_period,
    'circles_no_schedule', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'center', ce.name) order by ce.name, c.name), '[]')
      from public.circles c join public.centers ce on ce.id = c.center_id
      where c.active and not exists (select 1 from public.circle_schedule_slots s where s.circle_id = c.id and s.valid_to is null)),
    'circles_no_teacher', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'center', ce.name) order by ce.name, c.name), '[]')
      from public.circles c join public.centers ce on ce.id = c.center_id
      where c.active and not exists (select 1 from public.circle_teachers t where t.circle_id = c.id and t.valid_to is null)),
    'teachers_no_phone', (select coalesce(jsonb_agg(distinct jsonb_build_object('id', p.id, 'name', p.full_name)), '[]')
      from public.circle_teachers t join public.circles c on c.id = t.circle_id and c.active
      join public.profiles p on p.id = t.user_id left join public.staff_details sd on sd.user_id = p.id
      where t.valid_to is null and coalesce(nullif(sd.whatsapp, ''), p.phone) is null),
    'circles_missing_report', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'center', ce.name) order by ce.name, c.name), '[]')
      from public.circles c join public.centers ce on ce.id = c.center_id
      where c.active and exists (select 1 from public.enrollments e where e.circle_id = c.id and e.status = 'active')
        and not exists (select 1 from public.monthly_reports r where r.circle_id = c.id and r.period = v_period)),
    'no_program_by_circle', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'center', x.center, 'count', x.n) order by x.n desc), '[]')
      from (select c.id, c.name, ce.name center, count(*) n from public.enrollments e join public.circles c on c.id = e.circle_id and c.active and c.type = 'hifz'
              join public.centers ce on ce.id = c.center_id where e.status = 'active' and e.program is null group by 1, 2, 3) x),
    'duplicate_names', (select coalesce(jsonb_agg(jsonb_build_object('center', x.center, 'name', x.full_name, 'count', x.n) order by x.center, x.full_name), '[]')
      from (select ce.name center, p.full_name, count(*) n from public.students s join public.profiles p on p.id = s.profile_id and p.active
              join public.centers ce on ce.id = s.home_center_id group by 1, 2 having count(*) > 1) x),
    -- جاهزية نقطة الانطلاق: طلاب تحفيظ قائمون بلا موضع معروف، لكل حلقة
    'no_position_by_circle', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'center', x.center, 'count', x.n, 'total', x.total) order by x.n desc), '[]')
      from (select c.id, c.name, ce.name center, count(*) filter (where private.student_last_idx(e.student_id) is null) n, count(*) total
              from public.enrollments e join public.circles c on c.id = e.circle_id and c.active and c.type = 'hifz'
              join public.centers ce on ce.id = c.center_id where e.status = 'active' group by 1, 2, 3) x where x.n > 0),
    'baselines', (select count(*) from public.student_baselines),
    'draft_reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'circle', c.name, 'center', ce.name, 'period', r.period,
                        'notes', (select coalesce(jsonb_agg(jsonb_build_object('name', p.full_name, 'notes', rr.teacher_notes)), '[]')
                                  from public.monthly_report_rows rr join public.students s on s.id = rr.student_id join public.profiles p on p.id = s.profile_id
                                  where rr.report_id = r.id and nullif(trim(rr.teacher_notes), '') is not null))), '[]')
      from public.monthly_reports r join public.circles c on c.id = r.circle_id join public.centers ce on ce.id = c.center_id
      where r.status = 'draft'));
end
$$;
create function public.data_quality_summary(p_period date default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.data_quality_summary(p_period) $$;
revoke all on function private.data_quality_summary(date), public.data_quality_summary(date) from public, anon;
grant execute on function private.data_quality_summary(date), public.data_quality_summary(date) to authenticated;
