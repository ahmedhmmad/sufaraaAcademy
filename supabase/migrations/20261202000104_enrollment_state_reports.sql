-- D243 / spec/100 المرحلة د: حالة التسجيل في التقارير.
-- (١) نسب الحضور على المسجّلين: غياب الطالب في يوم كان فيه متوقفاً أو منقطعاً لا يُحسب (والحضور يُحسب دائماً، وهو يعيده مسجّلاً).
-- (٢) تشكّل الحلقة (D189): عدد المتوقفين والمنقطعين في آخر الشهر.
-- (٣) تصدير الشهر: حالة كل صف في آخر الشهر («state»)، تُعرض رمزاً بعد الاسم كعلامات D189 (لا عمود جديد في قالب D80).

create index enrollment_state_log_student_circle_idx on public.enrollment_state_log (student_id, circle_id, changed_at);

-- ---------------------------------------------------------------- الحالة في تاريخ (من السجل؛ وما قبل أول تغيير «مسجّل»)
create function private.enrollment_state_key(p_label text) returns text
language sql immutable set search_path = ''
as $$
  select case p_label when 'منقطع' then 'lapsed' when 'متوقف (إجازة)' then 'paused/temporary'
                      when 'متوقف (متقطّع)' then 'paused/intermittent' else 'regular' end
$$;

create function private.enrollment_state_at(p_enrollment uuid, p_date date) returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce((select private.enrollment_state_key(l.to_state) from public.enrollment_state_log l
                    where l.enrollment_id = p_enrollment and l.changed_at::date <= p_date and l.source <> 'monthly_end'
                    order by l.changed_at desc, l.id desc limit 1), 'regular')
$$;

-- يُحسب سجل الحضور في النسب؟ الحاضر دائماً، والغائب إن كان «مسجّلاً» يومها
create function private.attendance_counted(p_student uuid, p_circle uuid, p_date date, p_status text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select p_status <> 'absent'
      or not exists (select 1 from public.enrollment_state_log l where l.student_id = p_student and l.circle_id = p_circle)
      or coalesce((select private.enrollment_state_at(e.id, p_date) = 'regular' from public.enrollments e
                    where e.student_id = p_student and e.circle_id = p_circle
                      and e.start_date <= p_date and (e.end_date is null or e.end_date >= p_date)
                    order by e.start_date desc limit 1), true)
$$;

revoke all on function private.enrollment_state_key(text), private.enrollment_state_at(uuid, date),
  private.attendance_counted(uuid, uuid, date, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- (١) النسب
do $patch$
declare
  v_def text;
  v_n int;
  v_old text := 'from public.student_attendance a where a.circle_id = c.id and a.work_date between v_from and v_today;';
begin
  select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'circle_achievement' and n.nspname = 'private';
  select count(*) into v_n from regexp_matches(v_def, regexp_replace(v_old, '([().])', '\\\1', 'g'), 'g');
  if v_n <> 1 then raise exception 'D243: موضع الحضور في circle_achievement % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, v_old,
    'from public.student_attendance a where a.circle_id = c.id and a.work_date between v_from and v_today'
    || ' and private.attendance_counted(a.student_id, a.circle_id, a.work_date, a.status);');
  execute v_def;

  v_old := 'from public.student_attendance where center_id = c.id and work_date between v_from and v_to) a on true';
  select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'center_overview' and n.nspname = 'private';
  select count(*) into v_n from regexp_matches(v_def, regexp_replace(v_old, '([().])', '\\\1', 'g'), 'g');
  if v_n <> 1 then raise exception 'D243: موضع الحضور في center_overview % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, v_old,
    'from public.student_attendance where center_id = c.id and work_date between v_from and v_to'
    || ' and private.attendance_counted(student_id, circle_id, work_date, status)) a on true');
  execute v_def;
end
$patch$;

-- ---------------------------------------------------------------- (٢) تشكّل الحلقة: المتوقفون والمنقطعون في آخر الشهر
create function private.circle_member_state(p_circle uuid, p_student uuid, p_date date) returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce((select private.enrollment_state_at(e.id, p_date) from public.enrollments e
                    where e.student_id = p_student and e.circle_id = p_circle
                      and e.start_date <= p_date and (e.end_date is null or e.end_date >= p_date)
                    order by e.start_date desc limit 1), 'regular')
$$;
revoke all on function private.circle_member_state(uuid, uuid, date) from public, anon, authenticated;

create or replace function private.circle_month_movement(p_circle uuid, p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'start', count(*) filter (where m.kind_in in ('continuing', 'joined')),
    'new', count(*) filter (where m.kind_in = 'new'),
    'from_circle', count(*) filter (where m.kind_in = 'from_circle'),
    'from_center', count(*) filter (where m.kind_in = 'from_center'),
    'returning', count(*) filter (where m.kind_in = 'returning'),
    'transferred', count(*) filter (where m.kind_out = 'transferred'),
    'left', count(*) filter (where m.kind_out = 'left'),
    'end', count(*) filter (where m.kind_out is null),
    'prev', count(*) filter (where m.kind_in = 'continuing'),
    'retained', count(*) filter (where m.kind_in = 'continuing' and m.kind_out is null),
    'studied_elsewhere', count(*) filter (where m.studied_elsewhere),
    'paused', count(*) filter (where m.kind_out is null and private.circle_member_state(p_circle, m.student_id, p_to) like 'paused%'),
    'lapsed', count(*) filter (where m.kind_out is null and private.circle_member_state(p_circle, m.student_id, p_to) = 'lapsed')
  )
  from private.circle_month_membership(p_circle, p_from, p_to) m
$$;


-- ---------------------------------------------------------------- (٣) تصدير الشهر: حالة كل صف في آخر الشهر
do $patch$
declare
  v_def text;
  v_n int;
begin
  select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'get_circle_month_export' and n.nspname = 'private';
  if v_def is null then raise exception 'D243: private.get_circle_month_export غير موجودة'; end if;
  select count(*) into v_n from regexp_matches(v_def, '''student_id'', s\.id,', 'g');
  if v_n <> 1 then raise exception 'D243: موضع student_id في التصدير % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, '''student_id'', s.id,',
    '''student_id'', s.id, ''state'', private.circle_member_state(c.id, s.id, least(v_to, private.center_today(c.center_id))),');
  execute v_def;
end
$patch$;
