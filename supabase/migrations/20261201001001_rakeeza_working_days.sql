-- spec/99 المرحلة أ (بطلب المالك 2026-12-01): حلقة مرتبطة بشعبة في الركيزة بلا جدول أيام كان تقريرها الشهري
-- يُظهر «عدد أيام الدوام 0» والحضور 0. أيامها الآن = الأيام التي فيها حضور مسجَّل لطلابها،
-- و«attendance_source» = 'rakeeza' ليأخذ التقرير حضور كل طالب الفعلي بدل (أيام الدوام − الغياب).
-- استبدال في نص الدالة القائم (كما في D171/D189) فلا يُفقد ما عُدّل فيها.
do $patch$
declare
  v_def text;
  v_n int;
  v_rk constant text := '(exists (select 1 from private.rakeeza_links rl where rl.kind = ''section'' and rl.status = ''linked'' and rl.sufraa_id = c.id))';
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'get_circle_month_export' and n.nspname = 'private';
  if v_def is null then raise exception 'spec/99: private.get_circle_month_export غير موجودة'; end if;

  select count(*) into v_n from regexp_matches(v_def, 'where private\.circle_met_on\(c\.id, \(x\.d\)::date\)', 'g');
  if v_n <> 1 then raise exception 'spec/99: موضع circle_met_on % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, 'where private.circle_met_on(c.id, (x.d)::date)',
    'where (case when ' || v_rk || ' then exists (select 1 from public.student_attendance a where a.circle_id = c.id and a.work_date = x.d)'
    || ' else private.circle_met_on(c.id, (x.d)::date) end)');

  select count(*) into v_n from regexp_matches(v_def, '''working_days'', cardinality\(v_days\),', 'g');
  if v_n <> 1 then raise exception 'spec/99: موضع working_days % والمتوقع 1', v_n; end if;
  v_def := replace(v_def, '''working_days'', cardinality(v_days),',
    '''working_days'', cardinality(v_days), ''attendance_source'', case when ' || v_rk || ' then ''rakeeza'' else ''schedule'' end,');

  execute v_def;
end
$patch$;
