-- سجل برنامج الطالب بالتاريخ (spec/98، بطلب المالك 2026-12-01؛ اعتمد التوصيات كلها):
-- لكل تسجيل فترات برنامج (البرنامج نافذ من تاريخ حتى بداية الفترة التالية)، وتغيير البرنامج بتاريخ نفاذ اليوم أو بعده (مجدول)،
-- أو قبله للإدارة فقط (settings.manage) ولا قبل بداية التسجيل. منجز الخطة لكل شهر يُقاس ببرنامج آخر يوم فيه.
-- enrollments.program يبقى «البرنامج الحالي» كما هو، فلا تتغير الدوال التي تقرؤه، ومهمة كل ساعة تُنفذ التغييرات المجدولة.
-- الأشهر المعتمدة لا يُعاد حساب شيء محفوظ فيها (القياس يُحسب عند القراءة، والتقارير المعتمدة لا تُعدَّل).

-- ---------------------------------------------------------------- الجدول
create table public.enrollment_program_periods (
  enrollment_id uuid not null references public.enrollments (id) on delete cascade,
  valid_from date not null,
  program text references public.hifz_programs (code),
  course_program_id uuid references public.programs (id),
  student_id uuid not null references public.students (id) on delete cascade,
  set_by uuid,
  set_at timestamptz not null default now(),
  primary key (enrollment_id, valid_from)
);
create index enrollment_program_periods_student_idx on public.enrollment_program_periods (student_id, valid_from);
create trigger trg_audit after insert or update or delete on public.enrollment_program_periods for each row execute function private.audit_row();
alter table public.enrollment_program_periods enable row level security;
alter table public.enrollment_program_periods force row level security;
create policy enrollment_program_periods_select on public.enrollment_program_periods for select to authenticated
  using (private.has_student_perm('students.read', student_id));
revoke all on public.enrollment_program_periods from public, anon, authenticated;
grant select on public.enrollment_program_periods to authenticated;

-- ---------------------------------------------------------------- الترحيل: فترة من بداية التسجيل بالبرنامج الأول، ثم فترة لكل تغيير في السجل (آخر تغيير في اليوم يغلب)
insert into public.enrollment_program_periods (enrollment_id, valid_from, program, course_program_id, student_id, set_at)
select e.id, e.start_date,
       coalesce((select l.from_program from public.enrollment_program_log l where l.enrollment_id = e.id order by l.changed_at, l.id limit 1), e.program),
       e.course_program_id, e.student_id, e.created_at
  from public.enrollments e;

insert into public.enrollment_program_periods (enrollment_id, valid_from, program, course_program_id, student_id, set_by, set_at)
select distinct on (l.enrollment_id, greatest(e.start_date, l.changed_at::date))
       l.enrollment_id, greatest(e.start_date, l.changed_at::date), l.to_program, e.course_program_id, e.student_id, l.changed_by, l.changed_at
  from public.enrollment_program_log l join public.enrollments e on e.id = l.enrollment_id
 order by l.enrollment_id, greatest(e.start_date, l.changed_at::date), l.changed_at desc, l.id desc
on conflict (enrollment_id, valid_from) do update set program = excluded.program, set_by = excluded.set_by, set_at = excluded.set_at;

-- ---------------------------------------------------------------- البرنامج النافذ في تاريخ
create function private.enrollment_program_at(p_enrollment uuid, p_date date) returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce(
    (select p.program from public.enrollment_program_periods p
      where p.enrollment_id = p_enrollment and p.valid_from <= p_date order by p.valid_from desc limit 1),
    (select e.program from public.enrollments e where e.id = p_enrollment))
$$;

-- ---------------------------------------------------------------- المزامنة: كل تعديل مباشر لـ enrollments.program (الاستيراد، وحفظ المعلم…) يفتح فترة من اليوم
create function private.enrollments_program_period() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_from date;
begin
  if coalesce(current_setting('app.program_periods_sync', true), '') = 'off' then return new; end if;
  if tg_op = 'INSERT' then
    v_from := new.start_date;
  else
    if new.program is not distinct from old.program and new.course_program_id is not distinct from old.course_program_id then return new; end if;
    v_from := greatest(new.start_date, private.center_today((select c.center_id from public.circles c where c.id = new.circle_id)));
  end if;
  insert into public.enrollment_program_periods (enrollment_id, valid_from, program, course_program_id, student_id, set_by)
  values (new.id, v_from, new.program, new.course_program_id, new.student_id, (select auth.uid()))
  on conflict (enrollment_id, valid_from) do update
    set program = excluded.program, course_program_id = excluded.course_program_id, set_by = excluded.set_by, set_at = now();
  return new;
end
$$;
create trigger trg_enrollments_program_period after insert or update of program, course_program_id on public.enrollments
  for each row execute function private.enrollments_program_period();

-- يُبقي enrollments.program مطابقاً للفترة النافذة اليوم (بلا فتح فترة جديدة)
create function private.sync_enrollment_program(p_enrollment uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_today date;
  v_program text;
begin
  select private.center_today(c.center_id) into v_today
    from public.enrollments e join public.circles c on c.id = e.circle_id where e.id = p_enrollment;
  v_program := private.enrollment_program_at(p_enrollment, v_today);
  perform set_config('app.program_periods_sync', 'off', true);
  update public.enrollments set program = v_program where id = p_enrollment and program is distinct from v_program;
  perform set_config('app.program_periods_sync', '', true);
end
$$;

-- تنفيذ التغييرات المجدولة التي حلّ تاريخها
create function private.apply_scheduled_programs() returns int
language plpgsql security definer set search_path = ''
as $$
declare
  r record;
  n int := 0;
begin
  for r in
    select e.id from public.enrollments e join public.circles c on c.id = e.circle_id
     where e.status = 'active' and c.type = 'hifz'
       and exists (select 1 from public.enrollment_program_periods p where p.enrollment_id = e.id and p.valid_from <= private.center_today(c.center_id))
       and private.enrollment_program_at(e.id, private.center_today(c.center_id)) is distinct from e.program
  loop
    perform private.sync_enrollment_program(r.id);
    n := n + 1;
  end loop;
  return n;
end
$$;
select cron.schedule('apply-scheduled-programs', '3 * * * *', 'select private.apply_scheduled_programs()');

-- ---------------------------------------------------------------- تغيير البرنامج بتاريخ نفاذ
drop function public.set_enrollment_program(uuid, text, int);
drop function private.set_enrollment_program(uuid, text, int);

create function private.set_enrollment_program(p_enrollment uuid, p_program text, p_expected_version int, p_valid_from date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  e public.enrollments;
  c public.circles;
  v_today date;
  v_from date;
begin
  select * into e from public.enrollments where id = p_enrollment for update;
  if not found then perform private.raise_error('not_found'); end if;
  select * into c from public.circles where id = e.circle_id;
  perform private.require_perm('enrollments.manage', c.center_id, c.type);
  perform private.check_version(p_expected_version, e.version);
  if e.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended')); end if;
  if c.type = 'course' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle')); end if;
  if p_program is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
  end if;
  if not (p_program = any (c.programs)) or not exists (select 1 from public.hifz_programs h where h.code = p_program and h.active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle'));
  end if;
  v_today := private.center_today(c.center_id);
  v_from := coalesce(p_valid_from, v_today);
  if v_from < e.start_date then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('valid_from'), 'reason', 'before_enrollment'));
  end if;
  -- تاريخ ماضٍ للإدارة وحدها (قرار المالك 2026-12-01)
  if v_from < v_today and not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage', 'reason', 'backdated_program'));
  end if;

  insert into public.enrollment_program_periods (enrollment_id, valid_from, program, course_program_id, student_id, set_by)
  values (e.id, v_from, p_program, e.course_program_id, e.student_id, (select auth.uid()))
  on conflict (enrollment_id, valid_from) do update set program = excluded.program, set_by = excluded.set_by, set_at = now();

  perform private.sync_enrollment_program(e.id);
  select * into e from public.enrollments where id = p_enrollment;
  return to_jsonb(e) || jsonb_build_object('valid_from', v_from, 'scheduled', v_from > v_today);
end
$$;
create function public.set_enrollment_program(p_enrollment uuid, p_program text, p_expected_version int default null, p_valid_from date default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.set_enrollment_program(p_enrollment, p_program, p_expected_version, p_valid_from) $$;

-- حذف تغيير مجدول لم يحلّ تاريخه
create function private.cancel_scheduled_program(p_enrollment uuid, p_valid_from date) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
begin
  select c2.* into c from public.enrollments e join public.circles c2 on c2.id = e.circle_id where e.id = p_enrollment;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('enrollments.manage', c.center_id, c.type);
  if p_valid_from <= private.center_today(c.center_id) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_period_started'));
  end if;
  delete from public.enrollment_program_periods where enrollment_id = p_enrollment and valid_from = p_valid_from;
  if not found then perform private.raise_error('not_found'); end if;
end
$$;
create function public.cancel_scheduled_program(p_enrollment uuid, p_valid_from date) returns void
language sql security invoker set search_path = ''
as $$ select private.cancel_scheduled_program(p_enrollment, p_valid_from) $$;

-- ---------------------------------------------------------------- منجز الخطة بالشهر: نوع العمل من برنامج آخر يوم في الشهر
create function private.student_plan_kind_at(p_student uuid, p_date date) returns text
language sql stable security definer set search_path = ''
as $$
  select x.kind from (
    select c.type, e.start_date, e.id,
           case private.program_measure(private.enrollment_program_at(e.id, p_date))
             when 'book' then 'reading'
             when 'pages' then case when c.type = 'hifz' then 'tathbeet' end
             else case when c.type = 'hifz' then 'new_memorization' end
           end as kind
      from public.enrollments e join public.circles c on c.id = e.circle_id
     where e.student_id = p_student and e.start_date <= p_date
       and ((e.status = 'active' and c.active) or e.end_date >= date_trunc('month', p_date)::date)
  ) x
  where x.kind is not null
  order by (x.type = 'hifz') desc, x.start_date desc, x.id
  limit 1
$$;

create function private.month_end(p_date date) returns date
language sql immutable set search_path = ''
as $$ select (date_trunc('month', p_date) + interval '1 month - 1 day')::date $$;

create or replace function private.student_plan_done(p_student uuid, p_month date) returns numeric
language sql stable security definer set search_path = ''
as $$
  select coalesce(sum(w.quarters), 0) from public.student_work w
   where w.student_id = p_student and w.voided_at is null
     and w.kind = coalesce(private.student_plan_kind_at(p_student, private.month_end(p_month)), 'new_memorization')
     and w.work_date >= date_trunc('month', p_month)::date
     and w.work_date < (date_trunc('month', p_month) + interval '1 month')::date
$$;

-- تسمية الخطة بجانب منجزها تتبع الشهر نفسه (بيانات الطالب، ورسالة ولي الأمر الشهرية)
do $patch$
declare
  v_def text;
begin
  v_def := pg_get_functiondef('private.get_student_details(uuid)'::regprocedure);
  if position('''plan_kind'', private.student_plan_kind(p_student),' in v_def) = 0 then
    raise exception 'get_student_details: موضع التعديل غير موجود';
  end if;
  execute replace(v_def, '''plan_kind'', private.student_plan_kind(p_student),',
    '''plan_kind'', private.student_plan_kind_at(p_student, private.month_end(private.center_today(s.home_center_id))),');

  v_def := pg_get_functiondef('private.guardian_wa_payload(uuid)'::regprocedure);
  if position('''plan_kind'', private.student_plan_kind(q.student_id),' in v_def) = 0 then
    raise exception 'guardian_wa_payload: موضع التعديل غير موجود';
  end if;
  execute replace(v_def, '''plan_kind'', private.student_plan_kind(q.student_id),',
    '''plan_kind'', private.student_plan_kind_at(q.student_id, private.month_end(q.work_date)),');
end
$patch$;

-- ---------------------------------------------------------------- سجل البرامج: الفترات بتواريخها (والمجدولة)
create or replace function private.student_programs_history(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_student_perm('students.read', p_student) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.read')); end if;
  return jsonb_build_object(
    'enrollments', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'circle_id', c.id, 'circle', c.name, 'sub_code', c.sub_code, 'group_note', c.group_note,
          'type', c.type, 'status', e.status, 'start_date', e.start_date, 'end_date', e.end_date, 'version', e.version,
          'program', e.program, 'program_name', h.name, 'measure', h.measure, 'circle_programs', to_jsonb(c.programs),
          'course_code', pr.code, 'course_name', pr.name, 'today', private.center_today(c.center_id)) order by (e.status = 'active') desc, e.start_date desc)
      from public.enrollments e join public.circles c on c.id = e.circle_id
      left join public.hifz_programs h on h.code = e.program
      left join public.programs pr on pr.id = coalesce(e.course_program_id, case when c.type = 'course' then c.program_id end)
      where e.student_id = p_student), '[]'::jsonb),
    'periods', coalesce((select jsonb_agg(jsonb_build_object('enrollment_id', p.enrollment_id, 'circle', c.name, 'type', c.type,
          'program', p.program, 'program_name', h.name, 'course_code', pr.code, 'course_name', pr.name,
          'from', p.valid_from,
          'to', coalesce((select min(n.valid_from) - 1 from public.enrollment_program_periods n where n.enrollment_id = p.enrollment_id and n.valid_from > p.valid_from), e.end_date),
          'scheduled', p.valid_from > private.center_today(c.center_id),
          'by', (select full_name from public.profiles where id = p.set_by)) order by p.valid_from desc, c.name)
      from public.enrollment_program_periods p join public.enrollments e on e.id = p.enrollment_id join public.circles c on c.id = e.circle_id
      left join public.hifz_programs h on h.code = p.program
      left join public.programs pr on pr.id = coalesce(p.course_program_id, case when c.type = 'course' then c.program_id end)
      where p.student_id = p_student), '[]'::jsonb),
    'changes', coalesce((select jsonb_agg(jsonb_build_object('circle', c.name, 'from', hf.name, 'to', ht.name, 'source', l.source, 'at', l.changed_at,
          'by', (select full_name from public.profiles where id = l.changed_by)) order by l.changed_at desc)
      from public.enrollment_program_log l join public.circles c on c.id = l.circle_id
      left join public.hifz_programs hf on hf.code = l.from_program left join public.hifz_programs ht on ht.code = l.to_program
      where l.student_id = p_student), '[]'::jsonb),
    'progress', coalesce((select jsonb_agg(jsonb_build_object('program', pp.program, 'name', h.name, 'measure', h.measure, 'book_title', h.book_title,
          'pages_done', pp.pages_done, 'total_pages', pp.total_pages, 'percent', pp.percent, 'last_page', pp.last_page, 'sessions', pp.sessions,
          'last_work_date', pp.last_work_date, 'completed_at', pp.completed_at) order by h.position)
      from public.student_program_progress pp join public.hifz_programs h on h.code = pp.program where pp.student_id = p_student), '[]'::jsonb));
end
$$;

-- ---------------------------------------------------------------- الصلاحيات
revoke all on function private.enrollment_program_at(uuid, date), private.enrollments_program_period(), private.sync_enrollment_program(uuid),
  private.apply_scheduled_programs(), private.student_plan_kind_at(uuid, date), private.month_end(date),
  private.set_enrollment_program(uuid, text, int, date), private.cancel_scheduled_program(uuid, date),
  public.set_enrollment_program(uuid, text, int, date), public.cancel_scheduled_program(uuid, date)
  from public, anon, authenticated;
grant execute on function private.set_enrollment_program(uuid, text, int, date), private.cancel_scheduled_program(uuid, date),
  public.set_enrollment_program(uuid, text, int, date), public.cancel_scheduled_program(uuid, date) to authenticated;
