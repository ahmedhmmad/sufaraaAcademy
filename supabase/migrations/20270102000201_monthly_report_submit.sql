-- spec/141: إرسال التقرير الشهري للاعتماد، ومتابعته على الحلقات لا على المسودات.
-- المُرسَل = مسودة لها submitted_at؛ فلا تتغير حالتا status (draft/approved) التي تقرؤها التقارير والتصدير والحذف.
create or replace function pg_temp.patch141(p_fn regprocedure, p_old text, p_new text, p_times int default 1) returns void language plpgsql as $$
declare v_def text := replace(pg_get_functiondef(p_fn), E'\r\n', E'\n');
begin
  if (length(v_def) - length(replace(v_def, p_old, ''))) / length(p_old) <> p_times then
    raise exception 'spec/141: موضع الاستبدال في % غير متوقع: %', p_fn, p_old;
  end if;
  execute replace(v_def, p_old, p_new);
end $$;

alter table public.monthly_reports
  add column submitted_at timestamptz,
  add column submitted_by uuid,
  add column returned_at timestamptz,
  add column returned_by uuid,
  add column return_reason text check (char_length(return_reason) between 3 and 500),
  add column ready_notified_at timestamptz,
  add constraint monthly_reports_return_check check ((returned_at is null) = (return_reason is null));

create table public.monthly_report_reminders (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles (id) on delete cascade,
  period date not null check (extract(day from period) = 1),
  user_id uuid not null references public.profiles (id) on delete cascade,
  whatsapp boolean not null default false,
  sent_by uuid,
  sent_at timestamptz not null default now()
);
create index monthly_report_reminders_idx on public.monthly_report_reminders (circle_id, period, sent_at desc);
create index monthly_report_reminders_user on public.monthly_report_reminders (user_id);
alter table public.monthly_report_reminders enable row level security;
alter table public.monthly_report_reminders force row level security;
revoke all on public.monthly_report_reminders from anon, authenticated;

-- ---------------------------------------------------------------- من يعتمد
-- circles.manage بنوع الحلقة: مدير القسم صلاحيته مقيدة بنوعه، وهو صاحب الدور في مركز بلا مشرف (D288)
create function private.can_manage_month_report(p_circle uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.circles c where c.id = p_circle
                    and private.has_permission('circles.manage', c.center_id, case c.type when 'course' then 'course' else 'hifz' end))
$$;
-- حلقات القسم لسياسات القراءة: تُحسب مرة واحدة في الاستعلام
create function private.month_report_dept_circles() returns setof uuid
language sql stable security definer set search_path = ''
as $$
  with k as materialized (select private.has_permission('circles.manage', null, 'hifz') as hifz, private.has_permission('circles.manage', null, 'course') as course)
  select c.id from k join public.circles c on case c.type when 'course' then k.course else k.hifz end
$$;
create policy monthly_reports_select_dept on public.monthly_reports for select to authenticated
  using (circle_id in (select private.month_report_dept_circles()));
create policy monthly_report_rows_select_dept on public.monthly_report_rows for select to authenticated
  using (report_id in (select r.id from public.monthly_reports r where r.circle_id in (select private.month_report_dept_circles())));

create function private.month_ar(p_period date) returns text
language sql immutable set search_path = ''
as $$
  select (array['يناير','فبراير','مارس','أبريل','مايو','يونيو','يوليو','أغسطس','سبتمبر','أكتوبر','نوفمبر','ديسمبر'])[extract(month from p_period)::int]
         || ' ' || extract(year from p_period)::int
$$;

-- المعلم المسؤول عن تقرير الشهر: الرئيسي الحالي (وهو من يستطيع الكتابة)، وإلا معلم الشهر
create function private.month_report_teacher(p_circle uuid, p_period date) returns uuid
language sql stable security definer set search_path = ''
as $$
  select coalesce(
    (select ct.user_id from public.circle_teachers ct where ct.circle_id = p_circle and ct.kind = 'main' and ct.valid_to is null order by ct.valid_from limit 1),
    private.circle_month_main_teacher(p_circle, date_trunc('month', p_period)::date, (date_trunc('month', p_period) + interval '1 month')::date - 1))
$$;

-- ---------------------------------------------------------------- حال كل حلقة في الشهر (داخلية: بلا فحص صلاحية)
-- approved معتمد، submitted ينتظر الاعتماد، returned أُعيد للمعلم، draft أُعدّ ولم يُرسل، none له تسجيلات بلا تقرير، no_records بلا تسجيلات
create function private.month_report_circles(p_period date, p_center uuid)
returns table (circle_id uuid, center_id uuid, type text, name text, report_id uuid, state text, submitted_at timestamptz, approved_at timestamptz)
language sql stable security definer set search_path = ''
as $$
  with d as (select date_trunc('month', p_period)::date as f, (date_trunc('month', p_period) + interval '1 month')::date as t),
  act as materialized (
    select w.circle_id from public.student_work w, d where w.voided_at is null and w.work_date >= d.f and w.work_date < d.t
    union select a.circle_id from public.student_attendance a, d where a.work_date >= d.f and a.work_date < d.t
    union select k.circle_id from public.weekly_attendance k, d where k.week_end >= d.f and k.week_end < d.t
    union select k.circle_id from public.course_week_records k, d where k.week_end >= d.f and k.week_end < d.t)
  select c.id, c.center_id, case c.type when 'course' then 'course' else 'hifz' end, c.name, r.id,
         case when r.status = 'approved' then 'approved' when r.submitted_at is not null then 'submitted'
              when r.returned_at is not null or r.reopened_at is not null then 'returned' when r.id is not null then 'draft'
              when act.circle_id is not null then 'none' else 'no_records' end,
         r.submitted_at, r.approved_at
    from d cross join public.circles c
    left join public.monthly_reports r on r.circle_id = c.id and r.period = d.f
    left join act on act.circle_id = c.id
   where c.deleted_at is null and (p_center is null or c.center_id = p_center)
     and (r.id is not null or act.circle_id is not null
          or (c.active and c.archived_at is null
              and exists (select 1 from public.enrollments e where e.circle_id = c.id and e.start_date < d.t and (e.end_date is null or e.end_date >= d.f))
              and (c.type <> 'course' or c.id not in (select private.finished_course_ids()))))
$$;

create function private.monthly_report_status(p_period date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_from date := date_trunc('month', p_period)::date;
begin
  if p_period is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period'))); end if;
  if not private.current_user_active() then return '[]'::jsonb; end if;
  return coalesce((
    with x as materialized (select * from private.month_report_circles(v_from, null)),
    scope as materialized (
      select s.center_id, s.type, private.has_permission('circles.manage', s.center_id, s.type) as ok from (select distinct x.center_id, x.type from x) s)
    select jsonb_agg(jsonb_build_object('circle_id', x.circle_id, 'circle', x.name, 'circle_type', x.type, 'center_id', x.center_id, 'center', ce.name,
             'report_id', x.report_id, 'state', x.state, 'teacher', p.full_name, 'submitted_at', x.submitted_at, 'approved_at', x.approved_at,
             'month_ended', private.month_ended(x.center_id, v_from), 'can_manage', s.ok,
             'reminded_at', case when s.ok then rm.at end, 'reminded_whatsapp', case when s.ok then rm.wa end) order by ce.name, x.name)
      from x join scope s on s.center_id = x.center_id and s.type = x.type
      join public.centers ce on ce.id = x.center_id
      left join public.profiles p on p.id = private.month_report_teacher(x.circle_id, v_from)
      left join lateral (select max(m.sent_at) as at, bool_or(m.whatsapp) as wa from public.monthly_report_reminders m
                          where m.circle_id = x.circle_id and m.period = v_from) rm on true
     where s.ok or private.has_circle_perm('recitation.write', x.circle_id)), '[]'::jsonb);
end
$$;

-- ---------------------------------------------------------------- القفل بعد الإرسال
-- في الجدولين نفسيهما، فيشمل كل طريق يكتب فيهما (الملاحظات، والملخص، وملف المعلم، وكشف الدورة). من يعتمد يعدّل.
create function private.month_report_submitted_lock() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare r public.monthly_reports;
begin
  if (select auth.uid()) is null then return coalesce(new, old); end if;
  if tg_table_name = 'monthly_reports' then
    r := old;
  else
    select * into r from public.monthly_reports where id = coalesce(new.report_id, old.report_id);
  end if;
  if r.status = 'draft' and r.submitted_at is not null and not private.can_manage_month_report(r.circle_id) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_submitted'));
  end if;
  return coalesce(new, old);
end
$$;
create trigger trg_submitted_lock before update on public.monthly_reports for each row execute function private.month_report_submitted_lock();
create trigger trg_submitted_lock before insert or update or delete on public.monthly_report_rows for each row execute function private.month_report_submitted_lock();

-- ---------------------------------------------------------------- الإرسال والإعادة والاعتماد
create function private.submit_monthly_report(p_report uuid, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.monthly_reports;
  c public.circles;
  v_me uuid := (select auth.uid());
  v_teacher uuid;
begin
  select * into r from public.monthly_reports where id = p_report for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', r.circle_id);
  if r.status = 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_already_approved')); end if;
  if r.submitted_at is not null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_already_submitted')); end if;
  perform private.check_version(p_expected, r.version);
  if not private.month_ended(r.center_id, r.period) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_submit_early'));
  end if;
  perform private.refresh_monthly_report_rows(p_report);
  update public.monthly_reports set submitted_at = now(), submitted_by = v_me, returned_at = null, returned_by = null, return_reason = null
   where id = p_report;
  select * into c from public.circles where id = r.circle_id;
  v_teacher := coalesce(private.month_report_teacher(r.circle_id, r.period), r.teacher_id);
  perform private.notify(u, 'monthly_report_submitted', 'تقرير شهري بانتظار اعتمادك',
            c.name || ' · ' || private.month_ar(r.period) || coalesce(' · ' || (select p.full_name from public.profiles p where p.id = v_teacher), ''),
            '/reports/monthly/' || r.id, 'monthly_report', r.id)
     from private.center_turn_users(r.center_id, case c.type when 'course' then 'course' else 'hifz' end, v_teacher) u
    where u is distinct from v_me;
  return private.get_monthly_report(p_report);
end
$$;

-- من أرسل التقرير، والمعلم المسؤول عنه
create function private.notify_month_report_teacher(p_report uuid, p_kind text, p_title text, p_note text) returns void
language sql volatile security definer set search_path = ''
as $$
  select private.notify(t.u, p_kind, p_title, c.name || ' · ' || private.month_ar(r.period) || coalesce(' · ' || p_note, ''),
                        '/reports/monthly/' || r.id, 'monthly_report', r.id)
    from public.monthly_reports r join public.circles c on c.id = r.circle_id
    cross join lateral (select r.submitted_by as u union select private.month_report_teacher(r.circle_id, r.period)) t
   where r.id = p_report and t.u is not null and t.u is distinct from (select auth.uid())
$$;

create function private.return_monthly_report(p_report uuid, p_reason text, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.monthly_reports;
begin
  select * into r from public.monthly_reports where id = p_report for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_manage_month_report(r.circle_id) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage')); end if;
  if r.status = 'approved' or r.submitted_at is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_not_submitted')); end if;
  perform private.check_version(p_expected, r.version);
  if char_length(btrim(coalesce(p_reason, ''))) not between 3 and 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason')));
  end if;
  perform private.notify_month_report_teacher(p_report, 'monthly_report_returned', 'أُعيد إليك تقرير شهري', btrim(p_reason));
  update public.monthly_reports set submitted_at = null, submitted_by = null,
         returned_at = now(), returned_by = (select auth.uid()), return_reason = btrim(p_reason)
   where id = p_report;
  return private.get_monthly_report(p_report);
end
$$;

-- اكتمال المركز: لا حلقة لها تسجيلات أو تقرير إلا وقد اعتُمد. إشعار واحد لمدير الأكاديمية.
create function private.month_center_complete(p_center uuid, p_period date) returns void
language plpgsql security definer set search_path = ''
as $$
declare v_hifz int; v_course int; v_left int; v_link text := '/reports/monthly?m=' || to_char(p_period, 'YYYY-MM');
begin
  select count(*) filter (where x.state = 'approved' and x.type = 'hifz'), count(*) filter (where x.state = 'approved' and x.type = 'course'),
         count(*) filter (where x.state not in ('approved', 'no_records'))
    into v_hifz, v_course, v_left from private.month_report_circles(p_period, p_center) x;
  if v_left > 0 or v_hifz + v_course = 0 then return; end if;
  v_link := v_link || case when v_hifz = 0 then '&t=course' else '&t=hifz' end;
  perform private.notify(g.user_id, 'monthly_reports_complete', 'اكتملت تقارير ' || private.month_ar(p_period) || ' في ' || ce.name,
            concat_ws(' · ', case when v_hifz > 0 then 'حلقات التحفيظ: ' || v_hifz end, case when v_course > 0 then 'الدورات: ' || v_course end),
            v_link, 'center', p_center)
     from public.user_global_roles g join public.centers ce on ce.id = p_center
    where g.role = 'academy_director' and private.actor_ok(g.user_id) and g.user_id is distinct from (select auth.uid())
      and not exists (select 1 from public.notifications n where n.user_id = g.user_id and n.kind = 'monthly_reports_complete' and n.entity_id = p_center
                         and n.title = 'اكتملت تقارير ' || private.month_ar(p_period) || ' في ' || ce.name);
end
$$;

select pg_temp.patch141('private.approve_monthly_report(uuid, int)', 'perform private.require_perm(''circles.manage'', r.center_id);',
  'if not private.can_manage_month_report(r.circle_id) then perform private.raise_error(''forbidden'', jsonb_build_object(''permission'', ''circles.manage'')); end if;');
select pg_temp.patch141('private.approve_monthly_report(uuid, int)', '  return private.get_monthly_report(p_report);',
  '  perform private.notify_month_report_teacher(p_report, ''monthly_report_approved'', ''اعتُمد تقرير شهري'', null);
  perform private.month_center_complete(r.center_id, r.period);
  return private.get_monthly_report(p_report);');
select pg_temp.patch141('private.unapprove_monthly_report(uuid, text, int)', 'perform private.require_perm(''circles.manage'', r.center_id);',
  'if not private.can_manage_month_report(r.circle_id) then perform private.raise_error(''forbidden'', jsonb_build_object(''permission'', ''circles.manage'')); end if;');
-- إلغاء الاعتماد يعيد التقرير إلى المعلم، فيعدّله ويرسله من جديد
select pg_temp.patch141('private.unapprove_monthly_report(uuid, text, int)', '  update public.monthly_reports set status = ''draft'',',
  '  perform private.notify_month_report_teacher(p_report, ''monthly_report_returned'', ''أُلغي اعتماد تقرير شهري'', btrim(p_reason));
  update public.monthly_reports set submitted_at = null, submitted_by = null, returned_at = null, returned_by = null, return_reason = null, status = ''draft'',');

select pg_temp.patch141('private.get_monthly_report(uuid)', 'private.has_permission(''circles.manage'', r.center_id)', 'private.can_manage_month_report(r.circle_id)', 2);
select pg_temp.patch141('private.get_monthly_report(uuid)', '''can_edit'', r.status = ''draft'' and private.has_circle_perm(''recitation.write'', r.circle_id)',
  '''can_edit'', r.status = ''draft'' and private.has_circle_perm(''recitation.write'', r.circle_id) and (r.submitted_at is null or private.can_manage_month_report(r.circle_id)),
    ''can_submit'', r.status = ''draft'' and r.submitted_at is null and private.has_circle_perm(''recitation.write'', r.circle_id),
    ''submitted_by_name'', (select p.full_name from public.profiles p where p.id = r.submitted_by)');
select pg_temp.patch141('private.list_monthly_reports(uuid, date)', 'private.has_permission(''circles.manage'', r.center_id)', 'private.can_manage_month_report(r.circle_id)');
select pg_temp.patch141('private.list_monthly_reports(uuid, date)', '''status'', r.status,', '''status'', r.status, ''submitted_at'', r.submitted_at, ''returned'', r.returned_at is not null or r.reopened_at is not null,');

-- ---------------------------------------------------------------- «بانتظار إجرائي»
-- عند من يعتمد: المُرسَل وحده. ومسودات ما قبل ديسمبر 2026 سبقت الإرسال فتبقى كما كانت.
select pg_temp.patch141('private.my_pending_actions()', 'where m.status = ''draft'' and m.teacher_id is distinct from v_actor and private.has_permission(''circles.manage'', m.center_id)',
  'where m.status = ''draft'' and (m.submitted_at is not null or m.period < date ''2026-12-01'') and ci.deleted_at is null and m.teacher_id is distinct from v_actor
       and private.can_manage_month_report(m.circle_id)');
select pg_temp.patch141('private.my_pending_actions()', '''since'', m.updated_at', '''since'', coalesce(m.submitted_at, m.updated_at)');
-- عند المعلم: تقرير شهر انتهى ولم يُرسله
select pg_temp.patch141('private.my_pending_actions()', '    -- التقارير الشهرية المسودة: مشرف المركز
',
  '    select jsonb_build_object(''kind'', ''monthly_report_send'', ''type'', case when m.returned_at is not null or m.reopened_at is not null then ''returned'' else ''draft'' end,
                              ''title'', ''أرسل تقرير '' || private.month_ar(m.period) || '': '' || ci.name,
                              ''detail'', case when m.returned_at is not null then ''أُعيد إليك: '' || m.return_reason when m.reopened_at is not null then ''أُلغي اعتماده: '' || m.reopen_reason else ''راجعه ثم أرسله للاعتماد'' end,
                              ''link'', ''/reports/monthly/'' || m.id, ''since'', coalesce(m.returned_at, m.ready_notified_at, m.updated_at))
      from public.monthly_reports m join public.circles ci on ci.id = m.circle_id
     where m.status = ''draft'' and m.submitted_at is null and m.period >= date ''2026-12-01'' and ci.deleted_at is null and private.month_ended(m.center_id, m.period)
       and private.month_report_teacher(m.circle_id, m.period) = v_actor and private.has_circle_perm(''recitation.write'', m.circle_id)
    union all
    -- التقارير الشهرية المُرسلة: مشرف المركز
');

-- ---------------------------------------------------------------- الإعداد الآلي أول الشهر
create function private.prepare_month_report(p_circle uuid, p_period date) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid; v_teacher uuid := private.month_report_teacher(p_circle, p_period); v_from date := date_trunc('month', p_period)::date;
begin
  select r.id into v_id from public.monthly_reports r where r.circle_id = p_circle and r.period = v_from;
  if v_id is not null or v_teacher is null then return v_id; end if;
  insert into public.monthly_reports (circle_id, center_id, teacher_id, period)
  select c.id, c.center_id, v_teacher, v_from from public.circles c where c.id = p_circle
  on conflict (circle_id, period) do nothing returning id into v_id;
  if v_id is not null then perform private.refresh_monthly_report_rows(v_id);
  else select r.id into v_id from public.monthly_reports r where r.circle_id = p_circle and r.period = v_from;
  end if;
  return v_id;
end
$$;

-- كل يوم، للشهر المنتهي وحده: حلقة تأخر تسجيلها يُعدّ تقريرها في اليوم التالي. لكل تقرير إشعار واحد.
create function private.monthly_report_tick() returns int
language plpgsql security definer set search_path = ''
as $$
declare x record; v_id uuid; v_hit uuid; n int := 0; v_period date := (date_trunc('month', now() at time zone 'UTC') - interval '1 month')::date;
begin
  for x in select m.* from private.month_report_circles(v_period, null) m where m.state in ('none', 'draft') and private.month_ended(m.center_id, v_period) loop
    begin
      v_id := private.prepare_month_report(x.circle_id, v_period);
      v_hit := null;
      update public.monthly_reports set ready_notified_at = now() where id = v_id and ready_notified_at is null returning id into v_hit;
      if v_hit is not null then
        perform private.notify(private.month_report_teacher(x.circle_id, v_period), 'monthly_report_ready', 'تقرير ' || private.month_ar(v_period) || ' جاهز للمراجعة',
                  x.name || ' · راجعه ثم اضغط «إرسال للاعتماد»', '/reports/monthly/' || v_id, 'monthly_report', v_id);
        n := n + 1;
      end if;
    exception when others then
      raise warning 'monthly_report_tick %: %', x.circle_id, sqlerrm;
    end;
  end loop;
  return n;
end
$$;
select cron.schedule('monthly-report-ready', '40 5 * * *', 'select private.monthly_report_tick()');

-- ---------------------------------------------------------------- التذكير (داخل النظام، ومعه واتساب إن طُلب)
-- واتساب بنص ثابت عبر صف D283، فيجوز لمن يعتمد التقرير دون صلاحية whatsapp.send (D298) التي تفتح النص الحر.
create function private.remind_monthly_reports(p_period date, p_circles uuid[], p_whatsapp boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  x record;
  v_from date := date_trunc('month', p_period)::date;
  v_me uuid := (select auth.uid());
  v_wa boolean := coalesce(p_whatsapp, false);
  v_teacher uuid; v_report uuid; v_id uuid; v_body text; v_link text;
  n_ok int := 0; n_wa int := 0; n_phone int := 0; n_teacher int := 0; n_recent int := 0; n_seen int := 0;
begin
  if p_period is null or p_circles is null or cardinality(p_circles) not between 1 and 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('circles')));
  end if;
  if exists (select 1 from unnest(p_circles) c where not private.can_manage_month_report(c)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage'));
  end if;
  -- ضغطتان متزامنتان لا ترسلان مرتين
  perform pg_advisory_xact_lock(hashtext('remind_monthly_reports:' || v_from));
  for x in select m.* from private.month_report_circles(v_from, null) m
            where m.circle_id = any (p_circles) and m.state in ('draft', 'returned', 'none', 'no_records') loop
    if not private.month_ended(x.center_id, v_from) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'report_submit_early'));
    end if;
    n_seen := n_seen + 1;
    v_teacher := private.month_report_teacher(x.circle_id, v_from);
    if v_teacher is null or v_teacher = v_me or not exists (select 1 from public.profiles p where p.id = v_teacher and p.active) then
      n_teacher := n_teacher + 1; continue;
    end if;
    -- تذكير واحد في اليوم لكل وسيلة؛ والواتساب بعد تذكير النظام جائز
    if exists (select 1 from public.monthly_report_reminders m where m.circle_id = x.circle_id and m.period = v_from and m.user_id = v_teacher
                  and m.sent_at > now() - interval '20 hours' and (m.whatsapp or not v_wa)) then
      n_recent := n_recent + 1; continue;
    end if;
    if v_wa and private.recipient_wa_phone(v_teacher) is null then n_phone := n_phone + 1; end if;
    v_report := case when x.state = 'none' then private.prepare_month_report(x.circle_id, v_from) else x.report_id end;
    v_link := coalesce('/reports/monthly/' || v_report, '/reports/monthly?m=' || to_char(v_from, 'YYYY-MM') || '&t=' || x.type);
    v_body := case when x.state = 'no_records' then 'لا تسجيلات في ' || private.month_ar(v_from) || ' لـ«' || x.name || '»، فلا تقرير لها'
                   else 'تقرير ' || private.month_ar(v_from) || ' لـ«' || x.name || '» لم يُرسل بعد للاعتماد' end;
    insert into public.monthly_report_reminders (circle_id, period, user_id, whatsapp, sent_by)
    values (x.circle_id, v_from, v_teacher, v_wa and private.recipient_wa_phone(v_teacher) is not null, v_me) returning id into v_id;
    perform private.notify(v_teacher, 'monthly_report_reminder', 'تذكير بالتقرير الشهري', v_body, v_link, 'monthly_report_reminder', v_id);
    n_ok := n_ok + 1;
    if v_wa and private.recipient_wa_phone(v_teacher) is not null then
      insert into public.staff_wa_queue (user_id, kind, title, body, link, entity_type, entity_id)
      values (v_teacher, 'monthly_report_reminder', 'تذكير بالتقرير الشهري', v_body, v_link, 'monthly_report_reminder', v_id);
      n_wa := n_wa + 1;
    end if;
  end loop;
  return jsonb_build_object('reminded', n_ok, 'whatsapp', n_wa, 'no_phone', n_phone, 'no_teacher', n_teacher, 'recent', n_recent,
                            'done', (select count(distinct c) from unnest(p_circles) c) - n_seen);
end
$$;

-- من أرسل تقريره قبل خروج الرسالة لا تصله
select pg_temp.patch141('private.staff_wa_stale(public.staff_wa_queue)', 'else false end',
  'when q.kind = ''monthly_report_reminder'' then not exists (select 1 from public.monthly_report_reminders m left join public.monthly_reports r on r.circle_id = m.circle_id and r.period = m.period
                                                                  where m.id = q.entity_id and (r.id is null or (r.status = ''draft'' and r.submitted_at is null)))
    else false end');
-- في الأرشيف: مصدر مستقل عن الاختبارات
select pg_temp.patch141('private.wa_archive(int, text, text, text, int, int)', 'select coalesce(q.message_id, q.id)::text, ''exams'',',
  'select coalesce(q.message_id, q.id)::text, case when bool_and(q.kind = ''monthly_report_reminder'') then ''reports'' else ''exams'' end,');

-- ---------------------------------------------------------------- الواجهات العامة
create function public.submit_monthly_report(p_report uuid, p_expected int default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.submit_monthly_report(p_report, p_expected) $$;
create function public.return_monthly_report(p_report uuid, p_reason text, p_expected int default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.return_monthly_report(p_report, p_reason, p_expected) $$;
create function public.monthly_report_status(p_period date) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.monthly_report_status(p_period) $$;
create function public.remind_monthly_reports(p_period date, p_circles uuid[], p_whatsapp boolean default false) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.remind_monthly_reports(p_period, p_circles, p_whatsapp) $$;

revoke all on function private.month_report_teacher(uuid, date), private.month_report_circles(date, uuid), private.month_report_submitted_lock(),
  private.notify_month_report_teacher(uuid, text, text, text), private.month_center_complete(uuid, date), private.prepare_month_report(uuid, date),
  private.monthly_report_tick(), private.month_ar(date) from public, anon, authenticated;
revoke all on function private.can_manage_month_report(uuid), private.month_report_dept_circles(), private.monthly_report_status(date),
  private.submit_monthly_report(uuid, int), private.return_monthly_report(uuid, text, int), private.remind_monthly_reports(date, uuid[], boolean),
  public.submit_monthly_report(uuid, int), public.return_monthly_report(uuid, text, int), public.monthly_report_status(date),
  public.remind_monthly_reports(date, uuid[], boolean) from public, anon;
grant execute on function private.can_manage_month_report(uuid), private.month_report_dept_circles(), private.monthly_report_status(date),
  private.submit_monthly_report(uuid, int), private.return_monthly_report(uuid, text, int), private.remind_monthly_reports(date, uuid[], boolean),
  public.submit_monthly_report(uuid, int), public.return_monthly_report(uuid, text, int), public.monthly_report_status(date),
  public.remind_monthly_reports(date, uuid[], boolean) to authenticated;
notify pgrst, 'reload schema';
