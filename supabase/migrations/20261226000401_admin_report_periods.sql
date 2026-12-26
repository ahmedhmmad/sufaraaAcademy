-- spec/128 (D290): التقرير الإداري شهري وسنوي بجانب الأسبوعي، بنطاق التحفيظ أو الدورات أو كلاهما،
-- وجدول الدورات على نموذج «حصر إنجازات المراكز». الأسماء weekly_* باقية، والتقارير الموجودة أسبوعية بنطاق «كلاهما».

-- ---------------------------------------------------------------- الدورية والنطاق
-- week_start وweek_end بداية الفترة ونهايتها أياً كانت الدورية
alter table public.weekly_admin_reports
  add column period_type text not null default 'week' check (period_type in ('week', 'month', 'year')),
  add column scope text not null default 'both' check (scope in ('hifz', 'course', 'both'));
do $$
declare c text;
begin
  -- قيود «السبت» و«ستة أيام» و«تقرير واحد للأسبوع» تحل محلها قيود بحسب الدورية
  for c in select conname from pg_constraint
            where conrelid = 'public.weekly_admin_reports'::regclass
              and ((contype = 'c' and pg_get_constraintdef(oid) like '%week_start%') or contype = 'u') loop
    execute format('alter table public.weekly_admin_reports drop constraint %I', c);
  end loop;
end
$$;
alter table public.weekly_admin_reports
  add constraint weekly_admin_reports_period_key unique (period_type, week_start, scope),
  add constraint weekly_admin_reports_period_check check (case period_type
    when 'week' then extract(isodow from week_start) = 6 and week_end = week_start + 6
    when 'month' then extract(day from week_start) = 1 and week_end = (week_start + interval '1 month')::date - 1
    else extract(month from week_start) = 1 and extract(day from week_start) = 1 and week_end = (week_start + interval '1 year')::date - 1 end);

-- c_* عدد الدورات من كل نوع، وg_* خريجوها. وsard_* لا مصدر لها في الموقع فقيمتها null حتى تُكتب
alter table public.weekly_admin_report_facts alter column site_value drop not null;
alter table public.weekly_admin_report_facts drop constraint weekly_admin_report_facts_metric_check;
alter table public.weekly_admin_report_facts add constraint weekly_admin_report_facts_metric_check check (metric in (
  'circles', 'students', 'recorded', 'present', 'marks', 'reports_approved', 'reports_draft', 'sard_events', 'sard_students', 'other_events',
  'c_reading', 'g_reading', 'c_qualifying', 'g_qualifying', 'c_advanced', 'g_advanced', 'c_tafsir', 'g_tafsir',
  'c_sanad_prep', 'g_sanad_prep', 'c_sanad', 'g_sanad', 'c_other', 'g_other'));

-- ---------------------------------------------------------------- الأرقام
-- نوع الدورة في النموذج: بكود الكتالوج (D114) للثماني الأولى، وبالاسم لما بعدها (الكود يُعطى تلقائياً) ولما لا كود له. وما لا يُعرف «دورات أخرى» فلا تسقط دورة
create function private.course_report_type(p_code text, p_name text) returns text
language sql immutable security definer set search_path = ''
as $$
  select case
    when p_code = 'C02' then 'reading' when p_code = 'C04' then 'qualifying' when p_code = 'C05' then 'advanced'
    when p_code = 'C06' then 'sanad_prep' when p_code = 'C07' then 'sanad' when p_code in ('C01', 'C03', 'C08') then 'other'
    when p_name like '%تفسير%' then 'tafsir'
    when p_name like '%سند%' and p_name ~ 'ت[أا]هيل' then 'sanad_prep'
    when p_name like '%سند%' then 'sanad'
    when p_name ~ 'قراءة.*عربية' then 'reading'
    when p_name like '%عليا%' then 'advanced'
    when p_name ~ 'ت[أا]هيلي' then 'qualifying'
    else 'other' end
$$;

-- الشهر والسنة: كل حلقة أو دورة عملت خلال الفترة ولو انتهت بعدها (لها طالب مسجَّل فيها في أي يوم منها، أو تسجيل، أو خريج).
-- الخريج بتعريف course_states (D275): ناجح في نهائي معتمد، ويُحسب في فترة تاريخ الاختبار.
create function private.period_admin_facts(p_from date, p_to date)
returns table (center_id uuid, center_name text, kind text, metric text, value int)
language sql stable security definer set search_path = ''
as $$
  with lim as (select least(p_to, (now() at time zone 'Africa/Cairo')::date) as d),
  ci as (
    select c.id, c.type, c.center_id, c.active, c.archived_at::date as archived, coalesce(c.start_date, c.created_at::date) as since, private.course_report_type(p.code, coalesce(p.name, c.name)) as ctype
      from public.circles c left join public.programs p on p.id = c.program_id where c.deleted_at is null),
  en as (
    -- المؤرشفة قد تبقى تسجيلاتها مفتوحة: تنتهي بأرشفتها
    select distinct ci.id as circle_id, e.student_id
      from ci join public.enrollments e on e.circle_id = ci.id cross join lim
     where e.start_date <= lim.d and coalesce(e.end_date, case when ci.active then null else ci.archived end, 'infinity'::date) >= p_from),
  att as (
    select a.circle_id, count(*) filter (where a.status = 'present') as present, count(*) as marks
      from public.student_attendance a where a.work_date between p_from and p_to group by 1
    union all
    select w.circle_id, sum(w.days_present), sum(w.days_present + w.days_absent)
      from public.weekly_attendance w where w.week_end between p_from and p_to group by 1),
  rec as (
    select att.circle_id from att
    union
    select w.circle_id from public.student_work w join ci on ci.id = w.circle_id and ci.type = 'hifz'
     where w.work_date between p_from and p_to and w.voided_at is null),
  finals as (
    select ci.id as circle_id, e.id as exam_id,
           coalesce(e.exam_date, (e.scheduled_at at time zone ce.timezone)::date, (e.approved_at at time zone ce.timezone)::date) as d
      from ci left join public.courses k on k.circle_id = ci.id
      join public.exams e on e.circle_id = ci.id or (e.course_id is not null and e.course_id = k.id)
      join public.centers ce on ce.id = e.center_id
     where ci.type = 'course' and e.kind in ('course_final', 'program_final') and e.status = 'approved'
    union
    select ci.id, e.id, coalesce(e.exam_date, (e.approved_at at time zone ce.timezone)::date)
      from public.exams e join public.centers ce on ce.id = e.center_id
      join public.certificates c on c.related_entity_type = 'exam' and c.related_entity_id = e.id
      join ci on ci.id = private.certificate_circle(c.id) and ci.type = 'course'
     where e.kind = 'program_final' and e.circle_id is null and e.course_id is null and e.status = 'approved'),
  -- من نجح في اختبارين للدورة نفسها خريج مرة واحدة، بتاريخ أولهما
  grad as (
    select g.circle_id, count(*) as n
      from (select f.circle_id, r.student_id, min(f.d) as d from finals f join public.exam_results r on r.exam_id = f.exam_id
             where r.passed and not r.cert_rejected group by 1, 2) g
     where g.d between p_from and p_to group by 1),
  worked as (
    select ci.id, ci.type, ci.center_id, ci.ctype from ci
     where exists (select 1 from en where en.circle_id = ci.id) or exists (select 1 from rec where rec.circle_id = ci.id)
        or exists (select 1 from grad where grad.circle_id = ci.id)
        -- قائمة لم يُسجَّل طلابها في الموقع بعد (كدورات السند): تُحسب من بدايتها ولا تسقط
        or (ci.active and ci.since <= (select d from lim) and not exists (select 1 from public.enrollments e where e.circle_id = ci.id))),
  -- صف لكل مركز نشط كالنموذج، ولكل مركز غير نشط عمل في الفترة
  base as (
    select ce.id as center_id, ce.name as center_name, t.kind
      from public.centers ce cross join (values ('hifz'), ('course')) t (kind)
     where ce.active or exists (select 1 from worked w where w.center_id = ce.id and w.type = t.kind)),
  agg as (
    select w.center_id, w.type as kind, count(*) as circles, count(*) filter (where exists (select 1 from rec where rec.circle_id = w.id)) as recorded
      from worked w group by 1, 2),
  st as (select w.center_id, w.type as kind, count(distinct en.student_id) as n from worked w join en on en.circle_id = w.id group by 1, 2),
  a2 as (select w.center_id, w.type as kind, sum(att.present) as present, sum(att.marks) as marks from worked w join att on att.circle_id = w.id group by 1, 2),
  m as (
    select ci.center_id, ci.type as kind, count(*) filter (where r.status = 'approved') as approved, count(*) filter (where r.status = 'draft') as draft
      from public.monthly_reports r join ci on ci.id = r.circle_id where r.period between p_from and p_to group by 1, 2),
  ev as (
    select ci.center_id, ci.type as kind, count(*) as n
      from public.circle_activities x join ci on ci.id = x.circle_id
     where x.date between p_from and p_to and x.status in ('done_teacher', 'done') group by 1, 2),
  ty as (
    select w.center_id, w.ctype, count(*) as c, coalesce(sum(grad.n), 0) as g
      from worked w left join grad on grad.circle_id = w.id where w.type = 'course' group by 1, 2)
  select b.center_id, b.center_name, b.kind, v.metric, v.value::int
    from base b
    left join agg using (center_id, kind) left join st using (center_id, kind) left join a2 using (center_id, kind)
    left join m using (center_id, kind) left join ev using (center_id, kind)
    cross join lateral (values
      ('circles', coalesce(agg.circles, 0), 'hifz'), ('students', coalesce(st.n, 0), null), ('recorded', coalesce(agg.recorded, 0), null),
      ('present', coalesce(a2.present, 0), null), ('marks', coalesce(a2.marks, 0), null),
      ('reports_approved', coalesce(m.approved, 0), null), ('reports_draft', coalesce(m.draft, 0), null),
      ('other_events', coalesce(ev.n, 0), null), ('sard_events', null, 'hifz'), ('sard_students', null, 'hifz')) v (metric, value, only_kind)
   where v.only_kind is null or v.only_kind = b.kind
  union all
  select b.center_id, b.center_name, b.kind, x.p || t.t, coalesce(case x.p when 'c_' then ty.c else ty.g end, 0)::int
    from base b cross join unnest(array['reading', 'qualifying', 'advanced', 'tafsir', 'sanad_prep', 'sanad', 'other']) t (t)
    cross join (values ('c_'), ('g_')) x (p)
    left join ty on ty.center_id = b.center_id and ty.ctype = t.t
   where b.kind = 'course'
$$;

create or replace function private.weekly_admin_load_facts(p_report uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare r public.weekly_admin_reports;
begin
  select * into r from public.weekly_admin_reports where id = p_report;
  create temp table if not exists pg_temp.weekly_facts_new (center_id uuid, center_name text, kind text, metric text, value int) on commit drop;
  truncate pg_temp.weekly_facts_new;
  insert into pg_temp.weekly_facts_new select f.* from private.weekly_admin_facts(r.week_start, r.week_end) f
     where r.period_type = 'week' and r.scope in ('both', f.kind)
    union all
    select f.* from private.period_admin_facts(r.week_start, r.week_end) f
     where r.period_type <> 'week' and r.scope in ('both', f.kind);

  delete from public.weekly_admin_report_facts f
   where f.report_id = p_report
     and not exists (select 1 from pg_temp.weekly_facts_new n where n.center_id = f.center_id and n.kind = f.kind)
     and not exists (select 1 from public.weekly_admin_report_facts e
                      where e.report_id = p_report and e.center_id = f.center_id and e.kind = f.kind and e.edited_value is not null);
  update public.weekly_admin_report_facts f set site_value = 0
   where f.report_id = p_report and f.site_value is not null and not exists (select 1 from pg_temp.weekly_facts_new n where n.center_id = f.center_id and n.kind = f.kind);
  insert into public.weekly_admin_report_facts (report_id, center_id, center_name, kind, metric, site_value)
    select p_report, n.center_id, n.center_name, n.kind, n.metric, n.value from pg_temp.weekly_facts_new n
  on conflict (report_id, kind, center_id, metric) do update set site_value = excluded.site_value, center_name = excluded.center_name;
end
$$;

-- ---------------------------------------------------------------- القراءة
create or replace function private.list_weekly_admin_reports() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.weekly_report_guard('weekly_report.manage');
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'period_type', r.period_type, 'scope', r.scope, 'week_start', r.week_start, 'week_end', r.week_end, 'status', r.status,
             'works', jsonb_array_length(r.works), 'updated_at', r.updated_at,
             'author', (select p.full_name from public.profiles p where p.id = r.created_by)) order by r.week_end desc, r.period_type, r.scope)
      from public.weekly_admin_reports r), '[]'::jsonb);
end
$$;

create or replace function private.get_weekly_admin_report(p_report uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare r public.weekly_admin_reports;
begin
  perform private.weekly_report_guard('weekly_report.manage');
  select * into r from public.weekly_admin_reports where id = p_report;
  if not found then perform private.raise_error('not_found'); end if;
  return jsonb_build_object(
    'id', r.id, 'period_type', r.period_type, 'scope', r.scope, 'week_start', r.week_start, 'week_end', r.week_end, 'summary', r.summary, 'works', r.works, 'next_steps', r.next_steps,
    'notes', r.notes, 'hidden', to_jsonb(r.hidden), 'facts_at', r.facts_at, 'status', r.status, 'version', r.version,
    'approved_at', r.approved_at, 'approved_by', (select p.full_name from public.profiles p where p.id = r.approved_by),
    'reopen_reason', r.reopen_reason,
    'can_approve', private.has_permission('weekly_report.approve', null),
    'previous_steps', coalesce((select q.next_steps from public.weekly_admin_reports q where q.period_type = r.period_type and q.scope = r.scope and q.week_start < r.week_start order by q.week_start desc limit 1), '[]'::jsonb),
    -- أعمال التقارير الأقصر داخل الفترة (الأسابيع للشهر، والأشهر للسنة) من النطاق نفسه أو «كلاهما»؛ الأسبوع لشهر نهايته
    'source_works', case when r.period_type = 'week' or r.status <> 'draft' then '[]'::jsonb else coalesce((
      select jsonb_agg(jsonb_build_object('title', x.w ->> 'title', 'details', x.w ->> 'details', 'status', x.w ->> 'status',
               'period_type', q.period_type, 'scope', q.scope, 'start', q.week_start, 'end', q.week_end) order by q.week_start, q.scope, x.i)
        from public.weekly_admin_reports q cross join lateral jsonb_array_elements(q.works) with ordinality x (w, i)
       where q.period_type = case r.period_type when 'month' then 'week' else 'month' end
         and q.week_end between r.week_start and r.week_end
         and (r.scope = 'both' or q.scope in (r.scope, 'both'))), '[]'::jsonb) end,
    'records_from', case when r.period_type = 'year' then (select min(a.work_date) from public.student_attendance a) end,
    'facts', coalesce((
      select jsonb_agg(jsonb_build_object('center_id', f.center_id, 'center', f.center_name, 'kind', f.kind, 'metric', f.metric,
               'site', f.site_value, 'edited', f.edited_value, 'site_at_edit', f.site_at_edit, 'note', f.edit_note,
               'by', (select p.full_name from public.profiles p where p.id = f.edited_by), 'at', f.edited_at)
             order by f.kind desc, f.center_name, f.center_id, f.metric)
        from public.weekly_admin_report_facts f where f.report_id = r.id), '[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- الكتابة
-- تقرير واحد لكل دورية وفترة ونطاق: إن كان موجوداً يُرجع نفسه
drop function public.create_weekly_admin_report(date);
drop function private.create_weekly_admin_report(date);
create function private.create_weekly_admin_report(p_week_start date, p_period_type text, p_scope text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  perform private.weekly_report_guard('weekly_report.manage');
  if p_period_type is null or p_period_type not in ('week', 'month', 'year') or p_scope is null or p_scope not in ('hifz', 'course', 'both') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  if p_week_start is null or p_week_start > (now() at time zone 'Africa/Cairo')::date or p_week_start < date '2000-01-01'
     or (p_period_type = 'week' and extract(isodow from p_week_start) <> 6)
     or (p_period_type <> 'week' and extract(day from p_week_start) <> 1)
     or (p_period_type = 'year' and extract(month from p_week_start) <> 1) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array(p_period_type)));
  end if;
  insert into public.weekly_admin_reports (period_type, scope, week_start, week_end)
    values (p_period_type, p_scope, p_week_start, case p_period_type when 'week' then p_week_start + 6
      when 'month' then (p_week_start + interval '1 month')::date - 1 else (p_week_start + interval '1 year')::date - 1 end)
    on conflict (period_type, week_start, scope) do nothing returning id into v_id;
  if v_id is null then
    return (select jsonb_build_object('id', id, 'created', false) from public.weekly_admin_reports
             where period_type = p_period_type and week_start = p_week_start and scope = p_scope);
  end if;
  perform private.weekly_admin_load_facts(v_id);
  return jsonb_build_object('id', v_id, 'created', true);
end
$$;
-- القيمتان الافتراضيتان تُبقيان نسخة الموقع السابقة عاملة أثناء النشر
create function public.create_weekly_admin_report(p_week_start date, p_period_type text default 'week', p_scope text default 'both') returns jsonb
language sql security invoker set search_path = '' as $$ select private.create_weekly_admin_report(p_week_start, p_period_type, p_scope) $$;

create or replace function private.set_weekly_admin_facts(p_report uuid, p_kind text, p_center uuid, p_values jsonb, p_seen jsonb, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.weekly_admin_reports;
  f public.weekly_admin_report_facts;
  k text;
  v int;
  t jsonb;
  v_courses int;
begin
  perform private.weekly_report_guard('weekly_report.manage');
  select * into r from public.weekly_admin_reports where id = p_report for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status <> 'draft' then perform private.raise_error('invalid_state'); end if;
  if p_values is null or jsonb_typeof(p_values) <> 'object' or char_length(p_note) > 300 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('facts')));
  end if;
  for k in select jsonb_object_keys(p_values) loop
    select * into f from public.weekly_admin_report_facts where report_id = p_report and kind = p_kind and center_id = p_center and metric = k;
    if not found then perform private.raise_error('not_found'); end if;
    if (p_seen ->> k) is distinct from coalesce(f.edited_value, f.site_value)::text then perform private.raise_error('stale_version'); end if;
    if jsonb_typeof(p_values -> k) not in ('number', 'null') or coalesce(p_values ->> k, '0') !~ '^[0-9]{1,6}$' then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('facts')));
    end if;
    v := nullif((p_values ->> k)::int, f.site_value);
    update public.weekly_admin_report_facts
       set edited_value = v,
           site_at_edit = case when v is null then null else f.site_value end,
           edit_note = case when v is null then null else nullif(btrim(p_note), '') end,
           edited_by = case when v is null then null else (select auth.uid()) end,
           edited_at = case when v is null then null else now() end
     where id = f.id;
  end loop;
  -- عدد الدورات في الشهري والسنوي مجموع أنواعها، فلا يُخزَّن ولا يُكتب
  select jsonb_object_agg(metric, coalesce(edited_value, site_value)), sum(coalesce(edited_value, site_value)) filter (where metric like 'c\_%')
    into t, v_courses
    from public.weekly_admin_report_facts where report_id = p_report and kind = p_kind and center_id = p_center;
  if (t ->> 'present')::int > (t ->> 'marks')::int or (t ->> 'recorded')::int > coalesce((t ->> 'circles')::int, v_courses) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('facts_consistency')));
  end if;
  return jsonb_build_object('ok', true);
end
$$;

create or replace function private.set_weekly_admin_hidden(p_report uuid, p_version int, p_hidden text[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v int;
begin
  perform private.weekly_report_guard('weekly_report.manage');
  perform private.weekly_report_lock(p_report, p_version, 'draft');
  if p_hidden is null or cardinality(p_hidden) > 500
     or exists (select 1 from unnest(p_hidden) h where h is null or h !~ '^((hifz|course)(:[0-9a-f-]{36})?|hifz-extra|course-attendance)$') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('facts')));
  end if;
  update public.weekly_admin_reports set hidden = array(select distinct h from unnest(p_hidden) h order by h) where id = p_report returning version into v;
  return jsonb_build_object('version', v);
end
$$;

revoke all on function private.course_report_type(text, text), private.period_admin_facts(date, date) from public, anon, authenticated;
revoke all on function private.create_weekly_admin_report(date, text, text), public.create_weekly_admin_report(date, text, text) from public, anon;
grant execute on function private.create_weekly_admin_report(date, text, text), public.create_weekly_admin_report(date, text, text) to authenticated;
