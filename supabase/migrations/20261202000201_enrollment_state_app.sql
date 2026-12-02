-- D243 / spec/100 المرحلة هـ (تطبيق المعلم 1.3.8): حالة التسجيل في كشف اليوم (list_circle_day) ولقطة العمل دون اتصال
-- (teacher_offline_snapshot). استبدال في نص الدالة القائم (كما في D189) فلا يُفقد ما عُدّل فيها.
-- التطبيق 1.3.7 يتجاهل الحقول الجديدة.
do $patch$
declare
  v_def text;
  v_n int;
  v_fn text;
  v_old text := '''student_id'', s.id, ''name'', p.full_name,';
  v_new text := '''student_id'', s.id, ''name'', p.full_name, ''enrollment_id'', e.id, ''attendance_state'', e.attendance_state,'
             || ' ''pause_reason'', e.pause_reason, ''expected_return'', e.expected_return,';
begin
  foreach v_fn in array array['list_circle_day', 'teacher_offline_snapshot'] loop
    select pg_get_functiondef(p.oid) into v_def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where p.proname = v_fn and n.nspname = 'private';
    if v_def is null then raise exception 'D243: private.% غير موجودة', v_fn; end if;
    select count(*) into v_n from regexp_matches(v_def, '''student_id'', s\.id, ''name'', p\.full_name,', 'g');
    if v_n <> 1 then raise exception 'D243: موضع الطالب في private.% عدده % والمتوقع 1', v_fn, v_n; end if;
    execute replace(v_def, v_old, v_new);
  end loop;
end
$patch$;

-- تغيير الحالة من التطبيق دون اتصال: نوع عملية جديد في المزامنة يمر بـ set_enrollment_state نفسها (الصلاحية والتحقق والإشعار)
do $patch$
declare
  v_def text;
  v_old text := '    when ''exam_scores.submit'' then';
begin
  select pg_get_functiondef('private.sync_dispatch(text, jsonb)'::regprocedure) into v_def;
  if (select count(*) from regexp_matches(v_def, 'when ''exam_scores\.submit'' then', 'g')) <> 1 then
    raise exception 'D243: موضع exam_scores.submit في sync_dispatch غير متوقع';
  end if;
  execute replace(v_def, v_old,
    '    when ''enrollment_state.set'' then' || E'\n'
    || '      return private.set_enrollment_state((p ->> ''p_enrollment'')::uuid, p ->> ''p_state'', p ->> ''p_pause_reason'','
    || ' (p ->> ''p_expected_return'')::date, p ->> ''p_reason'');' || E'\n' || v_old);

  v_old := '    elsif p_type = ''exam_scores.submit'' then';
  select pg_get_functiondef('private.sync_op_scope(text, jsonb)'::regprocedure) into v_def;
  if (select count(*) from regexp_matches(v_def, 'elsif p_type = ''exam_scores\.submit'' then', 'g')) <> 1 then
    raise exception 'D243: موضع exam_scores.submit في sync_op_scope غير متوقع';
  end if;
  execute replace(v_def, v_old,
    '    elsif p_type = ''enrollment_state.set'' then' || E'\n'
    || '      select e.circle_id into circle_id from public.enrollments e where e.id = (p ->> ''p_enrollment'')::uuid;' || E'\n' || v_old);
end
$patch$;

-- «طلابي» وصفحة الطالب في التطبيق: الحالة لكل تسجيل
do $patch$
declare
  v_def text;
  r record;
begin
  for r in select * from (values
    ('private.teacher_app_students()', '''student_id'', s.id, ''name'', p.full_name, ''gender''',
     '''student_id'', s.id, ''name'', p.full_name, ''enrollment_id'', e.id, ''attendance_state'', e.attendance_state, ''pause_reason'', e.pause_reason, ''expected_return'', e.expected_return, ''gender'''),
    ('public.teacher_app_student(uuid)', '''id'', e.id, ''circle_id'', c.id, ''circle'', c.name,',
     '''id'', e.id, ''circle_id'', c.id, ''circle'', c.name, ''attendance_state'', e.attendance_state, ''pause_reason'', e.pause_reason, ''expected_return'', e.expected_return, ''state_since'', e.state_since,')
  ) v(fn, old, new) loop
    v_def := pg_get_functiondef(r.fn::regprocedure);
    if (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old) <> 1 then
      raise exception 'D243: موضع التسجيل في % غير متوقع', r.fn;
    end if;
    execute replace(v_def, r.old, r.new);
  end loop;
end
$patch$;
