-- spec/127: التقرير الإداري الأسبوعي. نص تكتبه الإدارة، وأرقام تُجلب من السجلات لقطةً وتقبل التعديل داخل التقرير وحده.
-- القراءة والكتابة بالدوال فقط. الصلاحيتان: weekly_report.manage للإعداد، وweekly_report.approve للاعتماد وإعادة الفتح.

create table public.weekly_admin_reports (
  id uuid primary key default gen_random_uuid(),
  week_start date not null unique check (extract(isodow from week_start) = 6),
  week_end date not null,
  summary text check (char_length(summary) <= 2000),
  -- [{title, details, status}] و[{title, owner, due}]: يُكتبان معاً في حفظ واحد
  works jsonb not null default '[]'::jsonb check (jsonb_typeof(works) = 'array'),
  next_steps jsonb not null default '[]'::jsonb check (jsonb_typeof(next_steps) = 'array'),
  notes text check (char_length(notes) <= 2000),
  -- ما لا يظهر في التقرير: «hifz» أو «course» لجدول كامل، و«hifz:<مركز>» لصف
  hidden text[] not null default '{}',
  facts_at timestamptz not null default now(),
  status text not null default 'draft' check (status in ('draft', 'approved')),
  approved_by uuid,
  approved_at timestamptz,
  reopen_reason text check (char_length(reopen_reason) <= 500),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check (week_end = week_start + 6),
  check ((status = 'approved') = (approved_at is not null))
);
create trigger trg_stamp before insert or update on public.weekly_admin_reports for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.weekly_admin_reports for each row execute function private.audit_row();

-- center_id بلا مفتاح أجنبي عمداً: التقرير لقطة تحمل اسم المركز، ولا يمنع حذف مركز ولا يضيع به
create table public.weekly_admin_report_facts (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null references public.weekly_admin_reports (id) on delete cascade,
  center_id uuid not null,
  center_name text not null,
  kind text not null check (kind in ('hifz', 'course')),
  metric text not null check (metric in ('circles', 'students', 'recorded', 'present', 'marks', 'reports_approved', 'reports_draft')),
  site_value int not null check (site_value >= 0),
  edited_value int check (edited_value between 0 and 1000000),
  site_at_edit int,
  edit_note text check (char_length(edit_note) <= 300),
  edited_by uuid,
  edited_at timestamptz,
  unique (report_id, kind, center_id, metric),
  check ((edited_value is null) = (edited_at is null))
);
-- التدقيق لتعديل الإدارة وحده: قيم الموقع مشتقة من سجلات مدقَّقة أصلاً
create trigger trg_audit after update on public.weekly_admin_report_facts for each row
  when (old.edited_value is distinct from new.edited_value) execute function private.audit_row();

alter table public.weekly_admin_reports enable row level security;
alter table public.weekly_admin_reports force row level security;
alter table public.weekly_admin_report_facts enable row level security;
alter table public.weekly_admin_report_facts force row level security;
revoke all on public.weekly_admin_reports, public.weekly_admin_report_facts from anon, authenticated;

-- ---------------------------------------------------------------- الأرقام من السجلات (بالمجموعات)
-- «حلقات سجّلت» بتعريف متابعة التسجيل (D248): حضور يومي، أو عمل غير ملغى في التحفيظ، أو أسبوع مرصود ينتهي في الفترة.
create function private.weekly_admin_facts(p_from date, p_to date)
returns table (center_id uuid, center_name text, kind text, metric text, value int)
language sql stable security definer set search_path = ''
as $$
  with cc as (
    select ci.id, ci.type, c.id as center_id, c.name as center_name
      from public.circles ci join public.centers c on c.id = ci.center_id
     where ci.active and ci.deleted_at is null and c.active),
  st as (
    select cc.center_id, cc.type, count(distinct e.student_id) as n
      from cc join public.enrollments e on e.circle_id = cc.id and e.status = 'active' group by 1, 2),
  att as (
    select a.circle_id, count(*) filter (where a.status = 'present') as present, count(*) as marks
      from public.student_attendance a join cc on cc.id = a.circle_id
     where a.work_date between p_from and p_to group by 1
    union all
    select w.circle_id, sum(w.days_present), sum(w.days_present + w.days_absent)
      from public.weekly_attendance w join cc on cc.id = w.circle_id
     where w.week_end between p_from and p_to group by 1),
  rec as (
    select circle_id from att
    union
    select w.circle_id from public.student_work w join cc on cc.id = w.circle_id and cc.type = 'hifz'
     where w.work_date between p_from and p_to and w.voided_at is null),
  a2 as (
    select cc.center_id, cc.type, sum(att.present) as present, sum(att.marks) as marks
      from att join cc on cc.id = att.circle_id group by 1, 2),
  r2 as (select cc.center_id, cc.type, count(*) as n from rec join cc on cc.id = rec.circle_id group by 1, 2),
  m as (
    select cc.center_id, cc.type, count(*) filter (where r.status = 'approved') as approved, count(*) filter (where r.status = 'draft') as draft
      from public.monthly_reports r join cc on cc.id = r.circle_id
     where r.period = date_trunc('month', p_to)::date group by 1, 2),
  base as (select cc.center_id, cc.center_name, cc.type, count(*) as circles from cc group by 1, 2, 3)
  select b.center_id, b.center_name, b.type, v.metric, v.value::int
    from base b
    left join st on st.center_id = b.center_id and st.type = b.type
    left join a2 on a2.center_id = b.center_id and a2.type = b.type
    left join r2 on r2.center_id = b.center_id and r2.type = b.type
    left join m on m.center_id = b.center_id and m.type = b.type
    cross join lateral (values
      ('circles', b.circles), ('students', coalesce(st.n, 0)), ('recorded', coalesce(r2.n, 0)),
      ('present', coalesce(a2.present, 0)), ('marks', coalesce(a2.marks, 0)),
      ('reports_approved', coalesce(m.approved, 0)), ('reports_draft', coalesce(m.draft, 0))) v (metric, value)
$$;

-- يجدّد قيم الموقع ولا يمس المعدّل. مركز خرج من الأرقام يُحذف صفه، إلا إن عُدّلت فيه قيمة فتصير قيم موقعه أصفاراً
create function private.weekly_admin_load_facts(p_report uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare r public.weekly_admin_reports;
begin
  select * into r from public.weekly_admin_reports where id = p_report;
  create temp table if not exists pg_temp.weekly_facts_new (center_id uuid, center_name text, kind text, metric text, value int) on commit drop;
  delete from pg_temp.weekly_facts_new;
  insert into pg_temp.weekly_facts_new select * from private.weekly_admin_facts(r.week_start, r.week_end);

  delete from public.weekly_admin_report_facts f
   where f.report_id = p_report
     and not exists (select 1 from pg_temp.weekly_facts_new n where n.center_id = f.center_id and n.kind = f.kind)
     and not exists (select 1 from public.weekly_admin_report_facts e
                      where e.report_id = p_report and e.center_id = f.center_id and e.kind = f.kind and e.edited_value is not null);
  update public.weekly_admin_report_facts f set site_value = 0
   where f.report_id = p_report and not exists (select 1 from pg_temp.weekly_facts_new n where n.center_id = f.center_id and n.kind = f.kind);
  insert into public.weekly_admin_report_facts (report_id, center_id, center_name, kind, metric, site_value)
    select p_report, n.center_id, n.center_name, n.kind, n.metric, n.value from pg_temp.weekly_facts_new n
  on conflict (report_id, kind, center_id, metric) do update set site_value = excluded.site_value, center_name = excluded.center_name;
end
$$;

-- ---------------------------------------------------------------- أدوات
create function private.weekly_report_guard(p_perm text) returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.current_user_active() or not private.has_permission(p_perm, null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', p_perm));
  end if;
end
$$;

-- يقفل التقرير ويتحقق من أنه مسودة وأن المستخدم يرى آخر نسخة منه
create function private.weekly_report_lock(p_report uuid, p_version int, p_status text) returns public.weekly_admin_reports
language plpgsql security definer set search_path = ''
as $$
declare r public.weekly_admin_reports;
begin
  select * into r from public.weekly_admin_reports where id = p_report for update;
  if not found then perform private.raise_error('not_found'); end if;
  if p_version is distinct from r.version then perform private.raise_error('stale_version'); end if;
  if r.status <> p_status then perform private.raise_error('invalid_state'); end if;
  return r;
end
$$;

-- صفوف النص: يُسقط الفارغ، ويُرفض الزائد عن الحد أو الحالة المجهولة
create function private.weekly_report_rows(p_rows jsonb, p_keys text[], p_field text) returns jsonb
language plpgsql immutable security definer set search_path = ''
as $$
declare
  v_out jsonb := '[]'::jsonb;
  x jsonb;
  o jsonb;
  k text;
  v text;
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 40 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array(p_field)));
  end if;
  for x in select e from jsonb_array_elements(p_rows) with ordinality t (e, i) order by i loop
    o := '{}'::jsonb;
    foreach k in array p_keys loop
      v := btrim(coalesce(x ->> k, ''));
      if char_length(v) > (case k when 'details' then 1000 when 'title' then 200 when 'owner' then 120 else 60 end) then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array(p_field)));
      end if;
      o := o || jsonb_build_object(k, v);
    end loop;
    continue when o ->> 'title' = '' and coalesce(o ->> 'details', '') = '' and coalesce(o ->> 'owner', '') = '' and coalesce(o ->> 'due', '') = '';
    if o ->> 'title' = '' or (o ? 'status' and o ->> 'status' not in ('done', 'ongoing', 'postponed')) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array(p_field)));
    end if;
    v_out := v_out || jsonb_build_array(o);
  end loop;
  return v_out;
end
$$;

-- ---------------------------------------------------------------- القراءة
create function private.list_weekly_admin_reports() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.weekly_report_guard('weekly_report.manage');
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'week_start', r.week_start, 'week_end', r.week_end, 'status', r.status,
             'works', jsonb_array_length(r.works), 'updated_at', r.updated_at,
             'author', (select p.full_name from public.profiles p where p.id = r.created_by)) order by r.week_start desc)
      from public.weekly_admin_reports r), '[]'::jsonb);
end
$$;

create function private.get_weekly_admin_report(p_report uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare r public.weekly_admin_reports;
begin
  perform private.weekly_report_guard('weekly_report.manage');
  select * into r from public.weekly_admin_reports where id = p_report;
  if not found then perform private.raise_error('not_found'); end if;
  return jsonb_build_object(
    'id', r.id, 'week_start', r.week_start, 'week_end', r.week_end, 'summary', r.summary, 'works', r.works, 'next_steps', r.next_steps,
    'notes', r.notes, 'hidden', to_jsonb(r.hidden), 'facts_at', r.facts_at, 'status', r.status, 'version', r.version,
    'approved_at', r.approved_at, 'approved_by', (select p.full_name from public.profiles p where p.id = r.approved_by),
    'reopen_reason', r.reopen_reason,
    'can_approve', private.has_permission('weekly_report.approve', null),
    'previous_steps', coalesce((select q.next_steps from public.weekly_admin_reports q where q.week_start < r.week_start order by q.week_start desc limit 1), '[]'::jsonb),
    'facts', coalesce((
      select jsonb_agg(jsonb_build_object('center_id', f.center_id, 'center', f.center_name, 'kind', f.kind, 'metric', f.metric,
               'site', f.site_value, 'edited', f.edited_value, 'site_at_edit', f.site_at_edit, 'note', f.edit_note,
               'by', (select p.full_name from public.profiles p where p.id = f.edited_by), 'at', f.edited_at)
             order by f.kind desc, f.center_name, f.center_id, f.metric)
        from public.weekly_admin_report_facts f where f.report_id = r.id), '[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- الكتابة
-- تقرير الأسبوع واحد للأكاديمية: إن كان موجوداً يُرجع نفسه
create function private.create_weekly_admin_report(p_week_start date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  perform private.weekly_report_guard('weekly_report.manage');
  if p_week_start is null or extract(isodow from p_week_start) <> 6 or p_week_start > (now() at time zone 'Africa/Cairo')::date then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('week')));
  end if;
  insert into public.weekly_admin_reports (week_start, week_end) values (p_week_start, p_week_start + 6)
    on conflict (week_start) do nothing returning id into v_id;
  if v_id is null then
    return (select jsonb_build_object('id', id, 'created', false) from public.weekly_admin_reports where week_start = p_week_start);
  end if;
  perform private.weekly_admin_load_facts(v_id);
  return jsonb_build_object('id', v_id, 'created', true);
end
$$;

create function private.save_weekly_admin_report(p_report uuid, p_version int, p_summary text, p_works jsonb, p_next_steps jsonb, p_notes text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v int;
begin
  perform private.weekly_report_guard('weekly_report.manage');
  perform private.weekly_report_lock(p_report, p_version, 'draft');
  if char_length(p_summary) > 2000 or char_length(p_notes) > 2000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('body')));
  end if;
  update public.weekly_admin_reports
     set summary = nullif(btrim(p_summary), ''), notes = nullif(btrim(p_notes), ''),
         works = private.weekly_report_rows(p_works, array['title', 'details', 'status'], 'works'),
         next_steps = private.weekly_report_rows(p_next_steps, array['title', 'owner', 'due'], 'next_steps')
   where id = p_report returning version into v;
  return jsonb_build_object('version', v);
end
$$;

create function private.refresh_weekly_admin_facts(p_report uuid, p_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v int;
begin
  perform private.weekly_report_guard('weekly_report.manage');
  perform private.weekly_report_lock(p_report, p_version, 'draft');
  perform private.weekly_admin_load_facts(p_report);
  update public.weekly_admin_reports set facts_at = clock_timestamp() where id = p_report returning version into v;
  return jsonb_build_object('version', v);
end
$$;

-- تعديل صف مركز دفعة واحدة (ليُعدَّل الحاضر والمسجَّل معاً). القيمة null أو المساوية لقيمة الموقع = إرجاع قيمة الموقع.
-- p_seen: ما كان يراه المستخدم في الحقول نفسها؛ إن غيّره غيره رُفض بدل محوه بصمت.
create function private.set_weekly_admin_facts(p_report uuid, p_kind text, p_center uuid, p_values jsonb, p_seen jsonb, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.weekly_admin_reports;
  f public.weekly_admin_report_facts;
  k text;
  v int;
  t jsonb;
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
  select jsonb_object_agg(metric, coalesce(edited_value, site_value)) into t
    from public.weekly_admin_report_facts where report_id = p_report and kind = p_kind and center_id = p_center;
  if (t ->> 'present')::int > (t ->> 'marks')::int or (t ->> 'recorded')::int > (t ->> 'circles')::int then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('facts_consistency')));
  end if;
  return jsonb_build_object('ok', true);
end
$$;

create function private.set_weekly_admin_hidden(p_report uuid, p_version int, p_hidden text[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v int;
begin
  perform private.weekly_report_guard('weekly_report.manage');
  perform private.weekly_report_lock(p_report, p_version, 'draft');
  if p_hidden is null or cardinality(p_hidden) > 500
     or exists (select 1 from unnest(p_hidden) h where h is null or h !~ '^(hifz|course)(:[0-9a-f-]{36})?$') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('facts')));
  end if;
  update public.weekly_admin_reports set hidden = array(select distinct h from unnest(p_hidden) h order by h) where id = p_report returning version into v;
  return jsonb_build_object('version', v);
end
$$;

create function private.approve_weekly_admin_report(p_report uuid, p_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.weekly_admin_reports; v int;
begin
  perform private.weekly_report_guard('weekly_report.approve');
  r := private.weekly_report_lock(p_report, p_version, 'draft');
  if jsonb_array_length(r.works) = 0 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('works')));
  end if;
  update public.weekly_admin_reports set status = 'approved', approved_by = (select auth.uid()), approved_at = now(), reopen_reason = null
   where id = p_report returning version into v;
  return jsonb_build_object('version', v);
end
$$;

create function private.reopen_weekly_admin_report(p_report uuid, p_version int, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v int;
begin
  perform private.weekly_report_guard('weekly_report.approve');
  if char_length(btrim(coalesce(p_reason, ''))) not between 3 and 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  perform private.weekly_report_lock(p_report, p_version, 'approved');
  update public.weekly_admin_reports set status = 'draft', approved_by = null, approved_at = null, reopen_reason = btrim(p_reason)
   where id = p_report returning version into v;
  return jsonb_build_object('version', v);
end
$$;

-- ---------------------------------------------------------------- الواجهة العامة
create function public.list_weekly_admin_reports() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_weekly_admin_reports() $$;
create function public.get_weekly_admin_report(p_report uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_weekly_admin_report(p_report) $$;
create function public.create_weekly_admin_report(p_week_start date) returns jsonb
language sql security invoker set search_path = '' as $$ select private.create_weekly_admin_report(p_week_start) $$;
create function public.save_weekly_admin_report(p_report uuid, p_version int, p_summary text, p_works jsonb, p_next_steps jsonb, p_notes text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.save_weekly_admin_report(p_report, p_version, p_summary, p_works, p_next_steps, p_notes) $$;
create function public.refresh_weekly_admin_facts(p_report uuid, p_version int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.refresh_weekly_admin_facts(p_report, p_version) $$;
create function public.set_weekly_admin_facts(p_report uuid, p_kind text, p_center uuid, p_values jsonb, p_seen jsonb, p_note text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_weekly_admin_facts(p_report, p_kind, p_center, p_values, p_seen, p_note) $$;
create function public.set_weekly_admin_hidden(p_report uuid, p_version int, p_hidden text[]) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_weekly_admin_hidden(p_report, p_version, p_hidden) $$;
create function public.approve_weekly_admin_report(p_report uuid, p_version int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.approve_weekly_admin_report(p_report, p_version) $$;
create function public.reopen_weekly_admin_report(p_report uuid, p_version int, p_reason text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.reopen_weekly_admin_report(p_report, p_version, p_reason) $$;

revoke all on function private.weekly_admin_facts(date, date), private.weekly_admin_load_facts(uuid), private.weekly_report_guard(text),
  private.weekly_report_lock(uuid, int, text), private.weekly_report_rows(jsonb, text[], text) from public, anon, authenticated;
do $$
declare f text;
begin
  foreach f in array array['list_weekly_admin_reports()', 'get_weekly_admin_report(uuid)', 'create_weekly_admin_report(date)',
    'save_weekly_admin_report(uuid, int, text, jsonb, jsonb, text)', 'refresh_weekly_admin_facts(uuid, int)',
    'set_weekly_admin_facts(uuid, text, uuid, jsonb, jsonb, text)', 'set_weekly_admin_hidden(uuid, int, text[])',
    'approve_weekly_admin_report(uuid, int)', 'reopen_weekly_admin_report(uuid, int, text)'] loop
    execute format('revoke all on function private.%s from public, anon', f);
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function private.%s to authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end
$$;
