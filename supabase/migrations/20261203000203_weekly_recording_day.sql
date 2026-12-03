-- spec/101 المرحلتان 2 و3: الرصد الأسبوعي في كشف الحلقة (list_circle_day) ولقطة التطبيق دون اتصال (teacher_offline_snapshot)
-- وفي create_work. استبدال في نص الدالة القائم (كما في D243) فلا يُفقد ما عُدّل فيها.
do $patch$
declare
  v_def text;
  r record;
begin
  for r in select * from (values
    -- list_circle_day: المعلم في الحلقة الأسبوعية لا يُطلب منه إقرار حضور يومي، والتسجيل مفتوح أي يوم
    ('private.list_circle_day(uuid, date)', '  v_blocked := private.teaches_circle_for(v_actor, p_circle)',
     '  v_blocked := c.recording_mode = ''daily'' and private.teaches_circle_for(v_actor, p_circle)'),
    ('private.list_circle_day(uuid, date)', '    ''attendance_required'', v_blocked,',
     '    ''attendance_required'', v_blocked,' || E'\n'
     || '    ''recording_mode'', c.recording_mode,' || E'\n'
     || '    ''week'', case when c.recording_mode = ''weekly'' then jsonb_build_object(''start'', v_date - 6, ''end'', v_date,' || E'\n'
     || '      ''last_week_end'', (select max(wa.week_end) from public.weekly_attendance wa where wa.circle_id = c.id and wa.week_end < v_date),' || E'\n'
     || '      ''scheduled_days'', private.circle_scheduled_days(c.id, v_date - 6, v_date)) end,'),
    ('private.list_circle_day(uuid, date)', '    ''scheduled'', private.circle_open_on(c.id, (v_date)::date),',
     '    ''scheduled'', c.recording_mode = ''weekly'' or private.circle_open_on(c.id, (v_date)::date),'),
    ('private.list_circle_day(uuid, date)', '    ''cancelled'', exists (',
     '    ''cancelled'', c.recording_mode = ''daily'' and exists ('),
    ('private.list_circle_day(uuid, date)', '        ''program'', e.program,',
     '        ''program'', e.program,' || E'\n'
     || '        ''weekly'', (select jsonb_build_object(''days_present'', wa.days_present, ''days_absent'', wa.days_absent, ''note'', wa.note, ''version'', wa.version)' || E'\n'
     || '                     from public.weekly_attendance wa where wa.student_id = s.id and wa.circle_id = c.id and wa.week_end = v_date),'),
    -- اللقطة: وضع الرصد لكل حلقة، وسجلات الأسابيع الأخيرة
    ('private.teacher_offline_snapshot(uuid)', '        ''id'', c.id, ''name'', c.name, ''type'', c.type, ''center_id'', c.center_id,',
     '        ''id'', c.id, ''name'', c.name, ''type'', c.type, ''center_id'', c.center_id, ''recording_mode'', c.recording_mode,' || E'\n'
     || '        ''weekly_attendance'', (select coalesce(jsonb_agg(jsonb_build_object(''student_id'', wa.student_id, ''week_end'', wa.week_end,' || E'\n'
     || '                                ''days_present'', wa.days_present, ''days_absent'', wa.days_absent, ''note'', wa.note, ''version'', wa.version)), ''[]'')' || E'\n'
     || '                              from public.weekly_attendance wa where wa.circle_id = c.id and wa.week_end >= v_from),'),
    ('private.create_work_core(uuid, uuid, date, text, numeric, integer, integer, text, uuid, uuid, uuid, uuid)',
     '  elsif not private.has_permission(''work.record_past_day'', c.center_id)' || E'\n' || '        and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_teacher',
     '  elsif c.recording_mode = ''daily'' and not private.has_permission(''work.record_past_day'', c.center_id)' || E'\n' || '        and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_teacher'),
    -- create_work: رفع إنجاز الأسبوع متأخراً (دون اتصال) لا يشترط إقرار حضور المعلم اليومي في الحلقة الأسبوعية
    ('private.create_work_core(uuid, uuid, date, text, numeric, integer, integer, text, uuid, uuid, uuid, uuid)',
     '              and exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in (''present'', ''excused''))) then',
     '              and (c.recording_mode = ''weekly'' or exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in (''present'', ''excused'')))) then')
  ) t(fn, old, new) loop
    v_def := pg_get_functiondef(r.fn::regprocedure);
    if (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old) <> 1 then
      raise exception 'spec/101: موضع الاستبدال في % غير متوقع: %', r.fn, r.old;
    end if;
    execute replace(v_def, r.old, r.new);
  end loop;
end
$patch$;

-- ---------------------------------------------------------------- مزامنة التطبيق: نوع عملية للحضور الأسبوعي
do $patch$
declare
  v_def text;
  v_old text := '    when ''exam_scores.submit'' then';
begin
  select pg_get_functiondef('private.sync_dispatch(text, jsonb)'::regprocedure) into v_def;
  if (select count(*) from regexp_matches(v_def, 'when ''exam_scores\.submit'' then', 'g')) <> 1 then
    raise exception 'spec/101: موضع exam_scores.submit في sync_dispatch غير متوقع';
  end if;
  execute replace(v_def, v_old,
    '    when ''weekly_attendance.record'' then' || E'\n'
    || '      return private.record_weekly_attendance((p ->> ''p_circle'')::uuid, (p ->> ''p_week_end'')::date, p -> ''p_items'','
    || ' (p ->> ''p_client_op_id'')::uuid);' || E'\n' || v_old);

  v_old := '    elsif p_type = ''exam_scores.submit'' then';
  select pg_get_functiondef('private.sync_op_scope(text, jsonb)'::regprocedure) into v_def;
  if (select count(*) from regexp_matches(v_def, 'elsif p_type = ''exam_scores\.submit'' then', 'g')) <> 1 then
    raise exception 'spec/101: موضع exam_scores.submit في sync_op_scope غير متوقع';
  end if;
  execute replace(v_def, v_old,
    '    elsif p_type = ''weekly_attendance.record'' then' || E'\n'
    || '      circle_id := (p ->> ''p_circle'')::uuid;' || E'\n' || v_old);
end
$patch$;

-- ---------------------------------------------------------------- الكشف التلقائي لحالة التسجيل (D243) يقرأ الحضور اليومي فقط:
-- تُستثنى الحلقات الأسبوعية حتى لا يُحكم على طلابها بالانقطاع (spec/101)
do $patch$
declare
  v_def text;
  v_old text := '     where e.status = ''active''' || E'\n' || '     order by e.id';
begin
  v_def := pg_get_functiondef('private.enrollment_state_tick()'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'spec/101: موضع الاستثناء في enrollment_state_tick غير متوقع';
  end if;
  execute replace(v_def, v_old, '     where e.status = ''active'' and c.recording_mode = ''daily''' || E'\n' || '     order by e.id');
end
$patch$;

-- ---------------------------------------------------------------- التقرير الشهري: أيام الحضور والغياب تجمع الأسابيع المنتهية في الشهر
do $patch$
declare
  v_def text;
  r record;
begin
  for r in select * from (values
    ('private.get_circle_month_export(uuid, date)',
     'and a.status in (''present'', ''late'') and a.work_date between v_from and v_to)',
     'and a.status in (''present'', ''late'') and a.work_date between v_from and v_to)'
     || ' + (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.student_id = s.id and wa.circle_id = c.id and wa.week_end between v_from and v_to)'),
    ('private.get_circle_month_export(uuid, date)',
     'and a.status in (''absent'', ''excused'') and a.work_date between v_from and v_to)',
     'and a.status in (''absent'', ''excused'') and a.work_date between v_from and v_to)'
     || ' + (select coalesce(sum(wa.days_absent), 0) from public.weekly_attendance wa where wa.student_id = s.id and wa.circle_id = c.id and wa.week_end between v_from and v_to)'),
    ('private.build_monthly_report(uuid, date)',
     'and a.status in (''present'', ''late'') and a.work_date >= v_start and a.work_date < v_end)',
     'and a.status in (''present'', ''late'') and a.work_date >= v_start and a.work_date < v_end)'
     || ' + (select coalesce(sum(wa.days_present), 0) from public.weekly_attendance wa where wa.student_id = e.student_id and wa.circle_id = p_circle and wa.week_end >= v_start and wa.week_end < v_end)')
  ) t(fn, old, new) loop
    v_def := pg_get_functiondef(r.fn::regprocedure);
    if (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old) <> 1 then
      raise exception 'spec/101: موضع الاستبدال في % غير متوقع: %', r.fn, r.old;
    end if;
    execute replace(v_def, r.old, r.new);
  end loop;
end
$patch$;

-- ---------------------------------------------------------------- الرئيسية (الويب والتطبيق): الحلقات الأسبوعية وموعد تسجيلها للتذكير
create function private.teacher_weekly_due(p_ids uuid[])
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('circle_id', x.id, 'name', x.name, 'type', x.type,
           'last_week_end', x.last_end, 'next_due', x.due, 'due', x.today >= x.due, 'days_overdue', greatest(x.today - x.due, 0))
         order by x.due, x.name), '[]')
  from (select c.id, c.name, c.type, l.last_end, private.center_today(c.center_id) as today,
               coalesce(l.last_end + 7, private.center_today(c.center_id)) as due
          from public.circles c
          cross join lateral (select max(wa.week_end) as last_end from public.weekly_attendance wa where wa.circle_id = c.id) l
         where c.id = any (p_ids) and c.active and c.recording_mode = 'weekly') x
$$;
revoke all on function private.teacher_weekly_due(uuid[]) from public, anon, authenticated;
grant execute on function private.teacher_weekly_due(uuid[]) to authenticated;

create function public.my_weekly_due()
returns jsonb language sql stable security invoker set search_path = ''
as $$
  select private.teacher_weekly_due(coalesce((select array_agg(distinct ct.circle_id) from public.circle_teachers ct
                                               where ct.user_id = (select auth.uid()) and ct.valid_to is null), '{}'))
$$;
revoke all on function public.my_weekly_due() from public, anon;
grant execute on function public.my_weekly_due() to authenticated;

do $patch$
declare
  v_def text;
  v_old text := '    ''next_session'', v_next,';
begin
  v_def := pg_get_functiondef('private.teacher_app_home()'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'spec/101: موضع next_session في teacher_app_home غير متوقع';
  end if;
  execute replace(v_def, v_old, v_old || E'\n' || '    ''weekly'', private.teacher_weekly_due(v_ids),');
end
$patch$;
