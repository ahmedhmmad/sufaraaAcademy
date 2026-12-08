-- مسح حضور طالب في يوم (طلب المالك 2026-12-08، تطبيق المعلم 1.4.7): الضغط على حالة الطالب الحالية مرة ثانية
-- في شاشة الحلقة يلغي حضور ذلك اليوم، فيعود «لم يُسجَّل». يعمل دون اتصال بعملية مزامنة جديدة `student_attendance.clear`.
-- التحقق كتسجيل الحضور (record_student_attendance): الصلاحية، واليوم السابق، واليوم المغلق، وإقرار المعلم.
-- ومن رُصد له عمل في اليوم لا يُمسح حضوره (الرصد يشترط الحضور): يُلغى العمل أولاً. والمسح بلا حضور مسجَّل لا يفشل (إعادة الإرسال آمنة).

create function private.clear_student_attendance(p_circle uuid, p_work_date date, p_students uuid[], p_client_op_id uuid default null)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  v_today date;
  v_date date;
  v_n int;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('attendance.write', p_circle);
  if p_students is null or cardinality(p_students) = 0 or cardinality(p_students) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('students')));
  end if;
  v_today := private.center_today(c.center_id);
  v_date := coalesce(p_work_date, v_today);
  if v_date > v_today then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('work_date')));
  end if;
  if v_date < v_today
     and not (private.teaches_circle_for(v_actor, p_circle)
              and v_today - v_date <= private.teacher_backdate_days(c.center_id)
              and exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in ('present', 'excused'))) then
    perform private.require_perm('work.record_past_day', c.center_id);
  end if;
  if private.is_day_closed(c.center_id, p_circle, v_date) then
    perform private.require_perm('work.correct_closed_day', c.center_id);
  end if;
  if private.teaches_circle_for(v_actor, p_circle)
     and not private.has_circle_perm('recitation.edit_any', p_circle)
     and not private.has_permission('work.record_past_day', c.center_id)
     and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in ('present', 'excused')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'teacher_attendance_required'));
  end if;
  -- عمداً بلا فحص الجدول والإلغاء (circle_not_scheduled، circle_cancelled): يُسمح بتنظيف يوم أُلغي بعد تسجيله.
  -- وبلا فحص إصدار: المسح يحذف ما في الخادم ولو غيّره غيرك بعد قراءتك (الحذف مُدقَّق trg_audit).
  -- p_client_op_id لا يُستعمل: المسح متكرر الأثر (إعادة الإرسال تحذف 0)، ويبقى في التوقيع لتوحيد عمليات المزامنة.
  if exists (select 1 from public.student_work w where w.circle_id = p_circle and w.work_date = v_date
             and w.student_id = any(p_students) and w.voided_at is null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_has_work'));
  end if;

  delete from public.student_attendance a
   where a.circle_id = p_circle and a.work_date = v_date and a.student_id = any(p_students);
  get diagnostics v_n = row_count;
  return jsonb_build_object('circle_id', p_circle, 'work_date', v_date, 'cleared', v_n);
end
$$;

create function public.clear_student_attendance(p_circle uuid, p_students uuid[], p_work_date date default null, p_client_op_id uuid default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.clear_student_attendance(p_circle, p_work_date, p_students, p_client_op_id) $$;

revoke all on function private.clear_student_attendance(uuid, date, uuid[], uuid), public.clear_student_attendance(uuid, uuid[], date, uuid) from public, anon;
grant execute on function private.clear_student_attendance(uuid, date, uuid[], uuid), public.clear_student_attendance(uuid, uuid[], date, uuid) to authenticated;

-- المزامنة دون اتصال: نوع العملية الجديد في التوزيع وفي نطاق المرفوض (كما في D246)
do $patch$
declare
  f record;
  r record;
  v_def text;
  v_n int;
begin
  create temp table clear_patches (ord int, schema_name text, fn text, pat text, rep text, expected int) on commit drop;
  insert into clear_patches values
    (1, 'private', 'sync_dispatch',
        '    when ''enrollment_state.set'' then',
        '    when ''student_attendance.clear'' then' || E'\n'
        || '      return private.clear_student_attendance((p ->> ''p_circle'')::uuid, (p ->> ''p_work_date'')::date,'
        || ' array(select jsonb_array_elements_text(p -> ''p_students''))::uuid[], (p ->> ''p_client_op_id'')::uuid);' || E'\n'
        || '    when ''enrollment_state.set'' then', 1),
    (2, 'private', 'sync_op_scope',
        '    elsif p_type = ''enrollment_state.set'' then',
        '    elsif p_type = ''student_attendance.clear'' then' || E'\n'
        || '      circle_id := (p ->> ''p_circle'')::uuid; work_date := (p ->> ''p_work_date'')::date;' || E'\n'
        || '    elsif p_type = ''enrollment_state.set'' then', 1);

  for f in select distinct schema_name, fn from clear_patches loop
    select pg_get_functiondef(p.oid) into v_def
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where p.proname = f.fn and n.nspname = f.schema_name;
    if v_def is null then raise exception 'clear: الدالة %.% غير موجودة', f.schema_name, f.fn; end if;
    for r in select * from clear_patches where schema_name = f.schema_name and fn = f.fn order by ord loop
      v_n := (length(v_def) - length(replace(v_def, r.pat, ''))) / length(r.pat);
      if v_n <> r.expected then
        raise exception 'clear: %.% فيها % موضعاً للنمط % والمتوقع %', f.schema_name, f.fn, v_n, r.ord, r.expected;
      end if;
      v_def := replace(v_def, r.pat, r.rep);
    end loop;
    execute v_def;
  end loop;
end
$patch$;
