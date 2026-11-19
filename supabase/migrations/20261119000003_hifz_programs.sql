-- spec/46 (D128، بطلب المالك 2026-11-19): «البرنامج» بدل «المنهج»: نوع (تحفيظ/دورة) وبرنامج فرعي يُحدَّد عند التسجيل، مع سجل التغيير.
-- برامج التحفيظ قائمة تضيفها الإدارة، ولكل برنامج طريقة قياس: بالقرآن، أو بكتاب (اسمه وعدد صفحاته)، أو بصفحات حرة.
-- والدورة برنامجها دورة الكتالوج (D114)، يُحفظ في التسجيل. القراءة العربية = كتاب «القراءة العربية» 1–42 (D104 كما هو).

create table public.hifz_programs (
  code text primary key check (code ~ '^[a-z][a-z0-9_]{1,30}$'),
  name text not null unique check (char_length(btrim(name)) between 2 and 60),
  measure text not null check (measure in ('quran', 'book', 'pages')),
  book_title text check (char_length(btrim(book_title)) between 2 and 100),
  book_pages smallint check (book_pages between 1 and 2000),
  active boolean not null default true,
  position int not null default 100,
  created_at timestamptz not null default now(),
  created_by uuid,
  check (measure <> 'book' or (book_title is not null and book_pages is not null))
);
create trigger trg_audit after insert or update or delete on public.hifz_programs for each row execute function private.audit_row();
alter table public.hifz_programs enable row level security;
alter table public.hifz_programs force row level security;
create policy hifz_programs_select on public.hifz_programs for select to authenticated using (private.current_user_active());
revoke all on public.hifz_programs from public, anon, authenticated;
grant select on public.hifz_programs to authenticated;

insert into public.hifz_programs (code, name, measure, book_title, book_pages, position) values
  ('hifz', 'تحفيظ', 'quran', null, null, 1),
  ('arabic_reading', 'قراءة عربية', 'book', 'القراءة العربية', 42, 2),
  ('tathbeet', 'تثبيت', 'pages', null, null, 3),
  ('tajweed_improvement', 'تحسين تلاوة', 'quran', null, null, 4);

-- البرامج من الجدول بدل القائمة الثابتة
alter table public.circles drop constraint if exists circles_programs_check;
alter table public.enrollments drop constraint if exists enrollments_program_check;
alter table public.enrollments add constraint enrollments_program_fkey foreign key (program) references public.hifz_programs (code);
alter table public.student_program_progress drop constraint if exists student_program_progress_program_check;
alter table public.student_program_progress add constraint student_program_progress_program_fkey foreign key (program) references public.hifz_programs (code);

create function private.circles_programs_check() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from unnest(new.programs) x where not exists (select 1 from public.hifz_programs h where h.code = x)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('programs')));
  end if;
  return new;
end
$$;
create trigger trg_circles_programs before insert or update of programs on public.circles for each row execute function private.circles_programs_check();

create function private.program_measure(p_code text) returns text
language sql stable security definer set search_path = '' as $$ select measure from public.hifz_programs where code = p_code $$;
-- عدد صفحات كتاب برنامج الطالب في الحلقة (القراءة العربية 42)
create function private.student_book_pages(p_student uuid, p_circle uuid) returns int
language sql stable security definer set search_path = ''
as $$
  select coalesce((select h.book_pages from public.enrollments e join public.hifz_programs h on h.code = e.program
                    where e.student_id = p_student and e.circle_id = p_circle and e.status = 'active' order by e.start_date desc limit 1), 42)
$$;

-- ---------------------------------------------------------------- الدورة: برنامجها دورة الكتالوج، يُحفظ في التسجيل
alter table public.enrollments add column course_program_id uuid references public.programs (id);
update public.enrollments e set course_program_id = c.program_id from public.circles c where c.id = e.circle_id and c.type = 'course' and c.program_id is not null;
create function private.enrollments_course_program() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.course_program_id is null then
    new.course_program_id := (select c.program_id from public.circles c where c.id = new.circle_id and c.type = 'course');
  end if;
  return new;
end
$$;
create trigger trg_enrollments_course_program before insert on public.enrollments for each row execute function private.enrollments_course_program();

-- ---------------------------------------------------------------- سجل تغيير البرنامج (لا يُكتب فوق ما سبق بلا أثر)
create table public.enrollment_program_log (
  id bigint generated always as identity primary key,
  enrollment_id uuid not null references public.enrollments (id),
  student_id uuid not null references public.students (id),
  circle_id uuid not null references public.circles (id),
  from_program text references public.hifz_programs (code),
  to_program text references public.hifz_programs (code),
  source text not null default 'manual' check (source in ('manual', 'curriculum')),
  changed_at timestamptz not null default now(),
  changed_by uuid
);
create index enrollment_program_log_student_idx on public.enrollment_program_log (student_id, changed_at);
alter table public.enrollment_program_log enable row level security;
alter table public.enrollment_program_log force row level security;
create policy enrollment_program_log_select on public.enrollment_program_log for select to authenticated using (private.has_student_perm('students.read', student_id));
revoke all on public.enrollment_program_log from public, anon, authenticated;
grant select on public.enrollment_program_log to authenticated;

create function private.enrollments_program_log() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.program is distinct from old.program then
    insert into public.enrollment_program_log (enrollment_id, student_id, circle_id, from_program, to_program, source, changed_by)
    values (new.id, new.student_id, new.circle_id, old.program, new.program,
            coalesce(nullif(current_setting('app.program_change_source', true), ''), 'manual'), (select auth.uid()));
  end if;
  return new;
end
$$;
create trigger trg_enrollments_program_log after update of program on public.enrollments for each row execute function private.enrollments_program_log();

-- ---------------------------------------------------------------- الأعمال: برنامج كل عمل، وحدّ الكتاب من برنامجه
alter table public.student_work add column program text references public.hifz_programs (code);
alter table public.student_work drop constraint if exists student_work_reading_pages_check;
alter table public.student_work add constraint student_work_reading_pages_check check (kind <> 'reading' or (start_idx is not null and end_idx is not null));
update public.student_work set program = case kind when 'reading' then 'arabic_reading' else 'tathbeet' end where kind in ('reading', 'tathbeet');

create function private.student_work_program() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare v_pages int;
begin
  if new.program is null then
    new.program := (select e.program from public.enrollments e where e.student_id = new.student_id and e.circle_id = new.circle_id
                     and e.start_date <= new.work_date and (e.end_date is null or e.end_date >= new.work_date)
                     order by (e.status = 'active') desc, e.start_date desc limit 1);
    if new.kind in ('reading', 'tathbeet') and private.program_measure(new.program) is distinct from (case new.kind when 'reading' then 'book' else 'pages' end) then
      new.program := case new.kind when 'reading' then 'arabic_reading' else 'tathbeet' end;
    end if;
  end if;
  if new.kind = 'reading' then
    v_pages := (select book_pages from public.hifz_programs where code = new.program);
    if v_pages is null or new.end_idx > v_pages then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx'), 'max', v_pages));
    end if;
  end if;
  return new;
end
$$;
create trigger trg_student_work_program before insert on public.student_work for each row execute function private.student_work_program();

-- تقدّم البرنامج حسب طريقة قياسه: كتاب (صفحاته المغطاة من عدد صفحاته) أو صفحات حرة (من 604)
create or replace function private.recompute_program_progress(p_student uuid, p_program text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  s public.students;
  h public.hifz_programs;
  v_done numeric;
  v_total numeric;
  v_last_page smallint;
  v_sessions int;
  v_last date;
  v_prev date;
begin
  select * into s from public.students where id = p_student;
  if not found then return; end if;
  select * into h from public.hifz_programs where code = p_program;
  if not found or h.measure = 'quran' then return; end if;
  if h.measure = 'book' then
    v_total := h.book_pages;
    select count(distinct g), max(g) into v_done, v_last_page
    from public.student_work w, lateral generate_series(w.start_idx::int, w.end_idx::int) g
    where w.student_id = p_student and w.kind = 'reading' and w.program = p_program and w.voided_at is null;
    select count(*), max(work_date) into v_sessions, v_last from public.student_work
     where student_id = p_student and kind = 'reading' and program = p_program and voided_at is null;
  else
    v_total := 604;
    select coalesce(sum(quarters) / 4, 0), count(*), max(work_date) into v_done, v_sessions, v_last from public.student_work
     where student_id = p_student and kind = 'tathbeet' and program = p_program and voided_at is null;
  end if;
  v_done := coalesce(v_done, 0);
  select completed_at into v_prev from public.student_program_progress where student_id = p_student and program = p_program;
  insert into public.student_program_progress (student_id, program, center_id, pages_done, total_pages, percent, last_page, sessions, last_work_date, completed_at, recomputed_at)
  values (p_student, p_program, s.home_center_id, v_done, v_total, least(100, round(v_done * 100 / v_total, 2)), v_last_page, coalesce(v_sessions, 0), v_last,
          case when v_done >= v_total then coalesce(v_prev, v_last, current_date) end, now())
  on conflict (student_id, program) do update set
    center_id = excluded.center_id, pages_done = excluded.pages_done, total_pages = excluded.total_pages, percent = excluded.percent,
    last_page = excluded.last_page, sessions = excluded.sessions, last_work_date = excluded.last_work_date,
    completed_at = excluded.completed_at, recomputed_at = excluded.recomputed_at;
end
$$;

create or replace function private.trg_recompute_program_progress() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.kind in ('reading', 'tathbeet') and new.program is not null then
    perform private.recompute_program_progress(new.student_id, new.program);
  end if;
  return new;
end
$$;

-- ---------------------------------------------------------------- إدارة برامج التحفيظ (الإدارة العامة: settings.manage)
create function private.save_hifz_program(p_code text, p_name text, p_measure text, p_book_title text, p_book_pages int, p_active boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare h public.hifz_programs; v_code text := lower(btrim(coalesce(p_code, '')));
begin
  if not private.has_permission('settings.manage', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage')); end if;
  select * into h from public.hifz_programs where code = v_code for update;
  begin
    if not found then
      if v_code = '' then v_code := 'p_' || substr(md5(random()::text || clock_timestamp()::text), 1, 8); end if;
      insert into public.hifz_programs (code, name, measure, book_title, book_pages, active, position, created_by)
      values (v_code, btrim(p_name), p_measure, case when p_measure = 'book' then nullif(btrim(p_book_title), '') end,
              case when p_measure = 'book' then p_book_pages end, coalesce(p_active, true),
              coalesce((select max(position) from public.hifz_programs), 0) + 1, (select auth.uid()))
      returning * into h;
    else
      -- طريقة القياس لا تتغيّر بعد الإنشاء (الأعمال المسجّلة تعتمد عليها)، وعدد صفحات الكتاب لا ينقص عمّا سُجّل
      if p_measure is distinct from h.measure then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_measure_fixed')); end if;
      if h.measure = 'book' and p_book_pages < coalesce((select max(end_idx) from public.student_work where program = h.code and kind = 'reading' and voided_at is null), 0) then
        perform private.raise_error('invalid_state', jsonb_build_object('reason', 'book_pages_below_recorded'));
      end if;
      update public.hifz_programs set name = btrim(p_name), active = coalesce(p_active, active),
        book_title = case when measure = 'book' then nullif(btrim(p_book_title), '') else null end,
        book_pages = case when measure = 'book' then p_book_pages else null end
       where code = h.code returning * into h;
      if h.measure = 'book' then
        perform private.recompute_program_progress(x.student_id, h.code) from (select distinct student_id from public.student_program_progress where program = h.code) x;
      end if;
    end if;
  exception when check_violation or not_null_violation or unique_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name', 'book_title', 'book_pages')));
  end;
  return to_jsonb(h);
end
$$;
create function public.save_hifz_program(p_code text, p_name text, p_measure text, p_book_title text default null, p_book_pages int default null, p_active boolean default true)
returns jsonb language sql volatile security invoker set search_path = '' as $$ select private.save_hifz_program(p_code, p_name, p_measure, p_book_title, p_book_pages, p_active) $$;

-- سجل برامج الطالب: تسجيلاته (الحلقة والنوع والبرنامج والفترة) وتغييرات البرنامج وتقدّم كل برنامج
create function private.student_programs_history(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_student_perm('students.read', p_student) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'students.read')); end if;
  return jsonb_build_object(
    'enrollments', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'circle_id', c.id, 'circle', c.name, 'sub_code', c.sub_code, 'group_note', c.group_note,
          'type', c.type, 'status', e.status, 'start_date', e.start_date, 'end_date', e.end_date, 'version', e.version,
          'program', e.program, 'program_name', h.name, 'measure', h.measure, 'circle_programs', to_jsonb(c.programs),
          'course_code', pr.code, 'course_name', pr.name) order by (e.status = 'active') desc, e.start_date desc)
      from public.enrollments e join public.circles c on c.id = e.circle_id
      left join public.hifz_programs h on h.code = e.program
      left join public.programs pr on pr.id = coalesce(e.course_program_id, case when c.type = 'course' then c.program_id end)
      where e.student_id = p_student), '[]'::jsonb),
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
create function public.student_programs_history(p_student uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.student_programs_history(p_student) $$;

revoke all on function private.circles_programs_check(), private.program_measure(text), private.student_book_pages(uuid, uuid),
  private.enrollments_course_program(), private.enrollments_program_log(), private.student_work_program(),
  private.save_hifz_program(text, text, text, text, int, boolean), public.save_hifz_program(text, text, text, text, int, boolean),
  private.student_programs_history(uuid), public.student_programs_history(uuid) from public, anon, authenticated;
grant execute on function private.program_measure(text), private.student_book_pages(uuid, uuid),
  private.save_hifz_program(text, text, text, text, int, boolean), public.save_hifz_program(text, text, text, text, int, boolean),
  private.student_programs_history(uuid), public.student_programs_history(uuid) to authenticated;

-- ---------------------------------------------------------------- نقل «المنهج» القديم إلى برنامج التسجيل (ما بقي على الافتراضي فقط)
select set_config('app.program_change_source', 'curriculum', true);
update public.enrollments e set program = m.code
from public.student_details d
join (values ('memorization', 'hifz'), ('reading_arabic', 'arabic_reading'), ('consolidation', 'tathbeet'), ('tajweed_improvement', 'tajweed_improvement')) m(old, code)
  on m.old = d.curriculum,
  public.circles c
where d.student_id = e.student_id and c.id = e.circle_id and c.type = 'hifz' and e.status = 'active'
  and e.program = 'hifz' and m.code <> 'hifz' and m.code = any (c.programs);
select set_config('app.program_change_source', '', true);

-- تسجيل العمل: النوع يطابق طريقة قياس برنامج الطالب، وحدّ صفحات الكتاب من برنامجه (D128)
CREATE OR REPLACE FUNCTION private.create_work_core(p_student uuid, p_circle uuid, p_work_date date, p_kind text, p_quarters numeric, p_start_idx integer, p_end_idx integer, p_note text, p_fulfills uuid, p_teacher uuid, p_client_op_id uuid, p_import_job uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := (select auth.uid());
  c public.circles;
  s public.students;
  w public.student_work;
  v_today date;
  v_date date;
  v_teacher uuid;
  v_max numeric;
  f public.student_work;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  -- الدورات لا تُتابَع بالحفظ والمراجعة (قد تكون تلاوة وأحكاماً وغيرها): الحضور والملاحظة فقط (D62)
  if c.type = 'course' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'course_has_no_work_log'));
  end if;

  -- إعادة الإرسال بنفس المعرّف ترجع السجل الأصلي
  if p_client_op_id is not null then
    select * into w from public.student_work where created_by = v_actor and client_op_id = p_client_op_id;
    if found then return private.work_with_progress(w); end if;
  end if;

  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  if p_kind not in ('new_memorization', 'review', 'new_assignment', 'reading', 'tathbeet') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('kind')));
  end if;
  -- برنامج بكتاب (القراءة العربية 42 وغيره، D128): صفحات كتاب برنامج الطالب من صفحة إلى صفحة، والمقدار = عدد صفحاتها (D104)
  if p_kind = 'reading' then
    if p_start_idx is null or p_end_idx is null or p_start_idx < 1 or p_end_idx > private.student_book_pages(p_student, p_circle) or p_end_idx < p_start_idx then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx'), 'max', private.student_book_pages(p_student, p_circle)));
    end if;
    p_quarters := (p_end_idx - p_start_idx + 1) * 4;
  elsif p_kind = 'tathbeet' and (p_start_idx is not null or p_end_idx is not null) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx')));
  end if;
  v_max := coalesce((select (settings ->> 'max_quarters')::int from public.centers where id = c.center_id), 80);
  if p_quarters is null or p_quarters <= 0 or (p_quarters > v_max and p_kind <> 'reading') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('quarters'), 'max', v_max));
  end if;
  if (p_start_idx is null) <> (p_end_idx is null) or (p_start_idx is not null and (p_start_idx not between 1 and 6236 or p_end_idx not between p_start_idx and 6236)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_idx', 'end_idx')));
  end if;

  -- نوع العمل يطابق برنامج الطالب في هذه الحلقة (D104): حفظ ومراجعة لبرنامج التحفيظ، وقراءة وتثبيت لبرنامجيهما
  if exists (select 1 from public.enrollments e where e.student_id = p_student and e.circle_id = p_circle and e.status = 'active')
     and not exists (
       select 1 from public.enrollments e where e.student_id = p_student and e.circle_id = p_circle and e.status = 'active'
         and coalesce(private.program_measure(e.program), 'quran') = case p_kind when 'reading' then 'book' when 'tathbeet' then 'pages' else 'quran' end) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_kind_not_in_student_program'));
  end if;

  -- التاريخ: اليوم بتوقيت المركز، أو يوم سابق بصلاحية «تسجيل الأعمال للأيام السابقة»، ولا مستقبل
  v_today := private.center_today(c.center_id);
  v_date := coalesce(p_work_date, v_today);
  if v_date > v_today then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('work_date')));
  end if;
  -- يوم سابق: بصلاحية التسجيل للأيام السابقة، أو لمعلم الحلقة الذي أقرّ بحضوره في ذلك اليوم ضمن نافذة المركز (D54)
  if v_date < v_today
     and not (private.teaches_circle_for(v_actor, p_circle)
              and v_today - v_date <= private.teacher_backdate_days(c.center_id)
              and exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in ('present', 'excused'))) then
    perform private.require_perm('work.record_past_day', c.center_id);
  end if;

  -- الطالب مسجَّل في الحلقة في ذلك اليوم
  if not exists (select 1 from public.enrollments e where e.student_id = p_student and e.circle_id = p_circle
                 and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_not_enrolled_on_date'));
  end if;
  -- الطالب الغائب أو المعذور لا يُرصد له حفظ ولا مراجعة ولا واجب (D55)؛ يُسجَّل غيابه فقط
  if p_import_job is null and exists (select 1 from public.student_attendance sa where sa.student_id = p_student and sa.circle_id = p_circle
                                      and sa.work_date = v_date and sa.status in ('absent', 'excused')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'student_absent_or_excused'));
  end if;
  -- اليوم مجدول للحلقة وانعقدت
  if not exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = p_circle and sl.weekday = extract(isodow from v_date)::smallint
                 and sl.valid_from <= v_date and (sl.valid_to is null or sl.valid_to >= v_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_not_scheduled'));
  end if;
  if exists (select 1 from public.circle_cancellations x where x.circle_id = p_circle and x.work_date = v_date) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_cancelled'));
  end if;
  -- يوم مغلق إدارياً
  if private.is_day_closed(c.center_id, p_circle, v_date) then
    perform private.require_perm('work.correct_closed_day', c.center_id);
  end if;

  -- المعلم صاحب العمل: المعطى (يجب أن يدرّس الحلقة)، أو الفاعل إن كان يدرّسها
  v_teacher := coalesce(p_teacher, case when private.teaches_circle_for(v_actor, p_circle) then v_actor end);
  if v_teacher is not null and not exists (
       select 1 from public.circle_teachers ct where ct.circle_id = p_circle and ct.user_id = v_teacher
         and ct.valid_from <= v_date and (ct.valid_to is null or ct.valid_to >= v_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'teacher_not_assigned_to_circle'));
  end if;
  -- سجل واحد لكل نوع (حفظ جديد/مراجعة) للطالب في الحلقة واليوم: التكرار يفسد الكشوف الشهرية والتقدم، فيُعدَّل السجل أو يُلغى (D69)
  if p_import_job is null and p_kind in ('new_memorization', 'review', 'reading', 'tathbeet') and exists (
       select 1 from public.student_work sw
       where sw.student_id = p_student and sw.circle_id = p_circle and sw.work_date = v_date and sw.kind = p_kind and sw.voided_at is null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_already_recorded_today'));
  end if;
  -- لا نموذج أعمال قبل إقرار المعلم بحضوره (إلا لمن يسجّل الأيام السابقة بصلاحيته)
  if v_teacher is null then
    perform private.require_circle_perm('recitation.edit_any', p_circle);
  elsif not private.has_permission('work.record_past_day', c.center_id)
        and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_teacher and ta.work_date = v_date and ta.status in ('present', 'excused')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'teacher_attendance_required'));
  end if;

  -- ربط الإنجاز بواجب
  if p_fulfills is not null then
    select * into f from public.student_work where id = p_fulfills;
    if p_kind <> 'new_memorization' or not found or f.student_id <> p_student or f.kind <> 'new_assignment' or f.voided_at is not null then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'invalid_assignment_reference'));
    end if;
  end if;

  begin
    insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters,
                                     start_idx, end_idx, note, fulfills_id, client_op_id, import_job_id)
    values (p_student, p_circle, c.center_id, v_teacher, v_actor, v_date, p_kind, p_quarters, p_start_idx, p_end_idx,
            nullif(btrim(p_note), ''), p_fulfills, p_client_op_id, p_import_job)
    returning * into w;
  exception
    when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('quarters', 'start_idx', 'end_idx', 'note')));
    when unique_violation then
      -- طلبان متزامنان: إعادة الإرسال بالمعرّف نفسه ترجع السجل الذي سبق؛ وإلا فهو سجل ثانٍ من النوع نفسه في اليوم (D69)
      if p_client_op_id is not null then
        select * into w from public.student_work where created_by = v_actor and client_op_id = p_client_op_id;
        if found then return private.work_with_progress(w); end if;
      end if;
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'work_already_recorded_today'));
  end;
  return private.work_with_progress(w);
end
$function$;

-- يوم الحلقة: اسم برنامج كل طالب وطريقة قياسه وكتابه (D128)
CREATE OR REPLACE FUNCTION private.list_circle_day(p_circle uuid, p_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c public.circles;
  v_date date;
  v_actor uuid := (select auth.uid());
  v_blocked boolean;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('recitation.write', p_circle);
  v_date := coalesce(p_date, private.center_today(c.center_id));
  v_blocked := private.teaches_circle_for(v_actor, p_circle)
    and not private.has_permission('work.record_past_day', c.center_id)
    and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_actor and ta.work_date = v_date and ta.status in ('present', 'excused'));
  return jsonb_build_object(
    'circle', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'center_id', c.center_id),
    'date', v_date,
    'attendance_required', v_blocked,
    'scheduled', exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.weekday = extract(isodow from v_date)::smallint
                         and sl.valid_from <= v_date and (sl.valid_to is null or sl.valid_to >= v_date)),
    'cancelled', exists (select 1 from public.circle_cancellations x where x.circle_id = c.id and x.work_date = v_date),
    'closed', private.is_day_closed(c.center_id, c.id, v_date),
    'students', case when v_blocked then '[]'::jsonb else (
      select coalesce(jsonb_agg(jsonb_build_object(
        'student_id', s.id, 'name', p.full_name,
        'program', e.program,
        'program_info', (select jsonb_build_object('name', h.name, 'measure', h.measure, 'book_title', h.book_title, 'book_pages', h.book_pages)
                         from public.hifz_programs h where h.code = e.program),
        'program_progress', (select jsonb_build_object('pages_done', pp.pages_done, 'total_pages', pp.total_pages, 'percent', pp.percent,
                               'last_page', pp.last_page, 'sessions', pp.sessions, 'completed_at', pp.completed_at)
                             from public.student_program_progress pp where pp.student_id = s.id and pp.program = e.program),
        'progress', (select jsonb_build_object('current_juz', sp.current_juz, 'quarters_in_current_juz', sp.quarters_in_current_juz,
                       'juz_limit_quarters', sp.juz_limit_quarters, 'juz_completion_pending', sp.juz_completion_pending,
                       'total_new_quarters', sp.total_new_quarters) from public.student_progress sp where sp.student_id = s.id),
        'attendance', (select jsonb_build_object('status', sa.status, 'note', sa.note) from public.student_attendance sa
                       where sa.student_id = s.id and sa.circle_id = c.id and sa.work_date = v_date),
        'work', (select coalesce(jsonb_agg(to_jsonb(w) order by w.entered_at), '[]') from public.student_work w
                 where w.student_id = s.id and w.circle_id = c.id and w.work_date = v_date and w.voided_at is null),
        'open_assignments', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'work_date', a.work_date, 'quarters', a.quarters, 'note', a.note) order by a.work_date), '[]')
                             from public.student_work a where a.student_id = s.id and a.kind = 'new_assignment' and a.voided_at is null
                             and not exists (select 1 from public.student_work f where f.fulfills_id = a.id and f.voided_at is null))
      ) order by p.full_name), '[]')
      from public.enrollments e
      join public.students s on s.id = e.student_id
      join public.profiles p on p.id = s.profile_id
      where e.circle_id = c.id and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)) end);
end
$function$;

-- كشف الشهر: اسم البرنامج وطريقة قياسه لكل طالب (D128)
create or replace function private.get_circle_month_export(p_circle uuid, p_period date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c public.circles;
  v_from date;
  v_to date;
  v_until date;
  v_today date;
  v_teacher uuid;
  r public.monthly_reports;
  v_days date[];
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_circle_perm('reports.export', p_circle) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'reports.export'));
  end if;
  if p_period is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period'))); end if;

  v_from := date_trunc('month', p_period)::date;
  v_to := (v_from + interval '1 month' - interval '1 day')::date;
  v_today := private.center_today(c.center_id);
  v_until := least(v_to, v_today);
  v_teacher := private.circle_month_main_teacher(p_circle, v_from, v_to);
  select * into r from public.monthly_reports where circle_id = p_circle and period = v_from;

  -- أيام انعقاد الحلقة في الشهر
  select coalesce(array_agg(d order by d), '{}') into v_days
  from generate_series(greatest(v_from, coalesce(c.start_date, v_from)), v_until, interval '1 day') g(dt)
  cross join lateral (select g.dt::date as d) x
  where exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.weekday = extract(isodow from x.d)::smallint
                  and sl.valid_from <= x.d and (sl.valid_to is null or sl.valid_to >= x.d))
    and not exists (select 1 from public.circle_cancellations k where k.circle_id = c.id and k.work_date = x.d);

  return jsonb_build_object(
    'period', v_from,
    'period_end', v_to,
    'circle', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'curriculum', c.curriculum,
                                 'code', (select p.code from public.programs p where p.id = c.program_id), 'sub_code', c.sub_code,
                                 'start_date', c.start_date, 'location', c.location, 'schedule_note', c.schedule_note),
    'center', (select jsonb_build_object('id', ce.id, 'name', ce.name) from public.centers ce where ce.id = c.center_id),
    'teacher', (select jsonb_build_object('id', p.id, 'name', p.full_name,
                         'whatsapp', coalesce(nullif(sd.whatsapp, ''), p.phone))
                from public.profiles p left join public.staff_details sd on sd.user_id = p.id where p.id = v_teacher),
    'report', case when r.id is null then null else jsonb_build_object('id', r.id, 'status', r.status, 'approved_at', r.approved_at, 'lessons_done', r.lessons_done, 'meetings_count', r.meetings_count) end,
    'suggested_meetings', (select count(distinct a.work_date) from public.student_attendance a where a.circle_id = c.id and a.work_date between v_from and v_to),
    'time', coalesce(nullif(btrim(r.memorization_time), ''),
                     (select string_agg(distinct to_char(sl.start_time, 'HH24:MI') || '–' || to_char(sl.end_time, 'HH24:MI'), '، ')
                      from public.circle_schedule_slots sl where sl.circle_id = c.id and sl.valid_to is null and sl.start_time is not null),
                     nullif(btrim(c.schedule_note), '')),
    'working_days', cardinality(v_days),
    'teacher_absent_days', case when v_teacher is null then null else (
        select count(*) from unnest(v_days) d
        where not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_teacher and ta.work_date = d and ta.status = 'present')
          and not (d = v_today and not exists (select 1 from public.teacher_attendance ta where ta.user_id = v_teacher and ta.work_date = d))) end,
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object(
          'student_id', s.id,
          'name', p.full_name,
          'birth_date', p.birth_date,
          'program', (select e2.program from public.enrollments e2 where e2.student_id = s.id and e2.circle_id = c.id
                      order by (e2.status = 'active') desc, e2.start_date desc limit 1),
          'program_info', (select jsonb_build_object('name', h.name, 'measure', h.measure, 'book_title', h.book_title, 'book_pages', h.book_pages)
                           from public.hifz_programs h where h.code = (select e4.program from public.enrollments e4 where e4.student_id = s.id and e4.circle_id = c.id
                                                                       order by (e4.status = 'active') desc, e4.start_date desc limit 1)),
          'reading_from', (select min(w.start_idx) from public.student_work w where w.student_id = s.id and w.circle_id = c.id and w.kind = 'reading'
                             and w.voided_at is null and w.work_date between v_from and v_to),
          'reading_to', (select max(w.end_idx) from public.student_work w where w.student_id = s.id and w.circle_id = c.id and w.kind = 'reading'
                           and w.voided_at is null and w.work_date between v_from and v_to),
          'program_pages', coalesce((select sum(w.quarters) / 4 from public.student_work w where w.student_id = s.id and w.circle_id = c.id
                                      and w.kind in ('reading', 'tathbeet') and w.voided_at is null and w.work_date between v_from and v_to), 0),
          'program_percent', (select pp.percent from public.student_program_progress pp where pp.student_id = s.id
                                and pp.program = (select e3.program from public.enrollments e3 where e3.student_id = s.id and e3.circle_id = c.id
                                                  order by (e3.status = 'active') desc, e3.start_date desc limit 1)),
          'new_quarters', coalesce((select sum(w.quarters) from public.student_work w where w.student_id = s.id and w.circle_id = c.id
                                     and w.kind = 'new_memorization' and w.voided_at is null and w.work_date between v_from and v_to), 0),
          'review_quarters', coalesce((select sum(w.quarters) from public.student_work w where w.student_id = s.id and w.circle_id = c.id
                                     and w.kind = 'review' and w.voided_at is null and w.work_date between v_from and v_to), 0),
          'from_idx', (select w.start_idx from public.student_work w where w.student_id = s.id and w.circle_id = c.id and w.kind = 'new_memorization'
                         and w.voided_at is null and w.start_idx is not null and w.work_date between v_from and v_to
                       order by w.work_date, w.entered_at limit 1),
          'to_idx', (select w.end_idx from public.student_work w where w.student_id = s.id and w.circle_id = c.id and w.kind = 'new_memorization'
                       and w.voided_at is null and w.end_idx is not null and w.work_date between v_from and v_to
                     order by w.work_date desc, w.entered_at desc limit 1),
          'memorized_juz', nullif(greatest(coalesce(sd.memorized_juz, 0), coalesce(sp.juz_completed_count, 0)), 0),
          'completed_quran', coalesce(sp.completed_quran, false),
          'attendance_days', coalesce((select rr.sheet_attendance from public.monthly_report_rows rr where rr.report_id = r.id and rr.student_id = s.id),
                               (select count(*) from public.student_attendance a where a.student_id = s.id and a.circle_id = c.id
                                and a.status in ('present', 'late') and a.work_date between v_from and v_to)),
          'absence_days', coalesce((select rr.sheet_absence from public.monthly_report_rows rr where rr.report_id = r.id and rr.student_id = s.id),
                            (select count(*) from public.student_attendance a where a.student_id = s.id and a.circle_id = c.id
                             and a.status in ('absent', 'excused') and a.work_date between v_from and v_to)),
          'current_surah', (select rr.current_surah from public.monthly_report_rows rr where rr.report_id = r.id and rr.student_id = s.id),
          'notes', (select rr.teacher_notes from public.monthly_report_rows rr where rr.report_id = r.id and rr.student_id = s.id)
        ) order by p.full_name)
      from (select distinct e.student_id from public.enrollments e
            where e.circle_id = c.id and e.start_date <= v_to and (e.end_date is null or e.end_date >= v_from)) en
      join public.students s on s.id = en.student_id
      join public.profiles p on p.id = s.profile_id
      left join public.student_details sd on sd.student_id = s.id
      left join public.student_progress sp on sp.student_id = s.id), '[]'::jsonb)
  );
end
$function$;

-- لوحة الأوائل: أي برنامج تحفيظ من القائمة (D128)
create or replace function private.get_leaderboard(p_from date, p_to date, p_center uuid, p_program text, p_limit int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_from date := coalesce(p_from, date_trunc('month', current_date)::date);
  v_to date := coalesce(p_to, current_date);
  v_w jsonb;
  v_rows jsonb;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if v_to < v_from or v_to - v_from > 366 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  if p_program is not null and not exists (select 1 from public.hifz_programs h where h.code = p_program) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('program')));
  end if;
  select weights into v_w from public.ranking_config where id = 1;

  select coalesce(jsonb_agg(x order by (x ->> 'score')::numeric desc, x ->> 'name'), '[]'::jsonb) into v_rows from (
    select jsonb_build_object(
      'student_id', s.id, 'name', p.full_name, 'center', ce.name, 'program', m.program,
      'new_pages', m.new_p, 'review_pages', m.rev_p, 'reading_pages', m.read_p, 'tathbeet_pages', m.tath_p,
      'work_days', m.wdays, 'sessions', m.sessions, 'attendance_days', coalesce(a.days, 0),
      'score', round(
          m.new_p * coalesce((v_w ->> 'new_pages')::numeric, 0) + m.rev_p * coalesce((v_w ->> 'review_pages')::numeric, 0)
        + m.read_p * coalesce((v_w ->> 'reading_pages')::numeric, 0) + m.tath_p * coalesce((v_w ->> 'tathbeet_pages')::numeric, 0)
        + m.wdays * coalesce((v_w ->> 'work_days')::numeric, 0) + coalesce(a.days, 0) * coalesce((v_w ->> 'attendance_days')::numeric, 0), 2)) as x
    from public.students s
    join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = s.home_center_id
    cross join lateral (
      select coalesce(sum(w.quarters) filter (where w.kind = 'new_memorization'), 0) / 4 as new_p,
             coalesce(sum(w.quarters) filter (where w.kind = 'review'), 0) / 4 as rev_p,
             coalesce(sum(w.quarters) filter (where w.kind = 'reading'), 0) / 4 as read_p,
             coalesce(sum(w.quarters) filter (where w.kind = 'tathbeet'), 0) / 4 as tath_p,
             count(distinct w.work_date) as wdays,
             count(*) filter (where w.kind <> 'new_assignment') as sessions,
             (select e.program from public.enrollments e where e.student_id = s.id and e.status = 'active' order by e.start_date desc limit 1) as program
      from public.student_work w
      where w.student_id = s.id and w.voided_at is null and w.kind <> 'new_assignment' and w.work_date between v_from and v_to) m
    left join lateral (select count(*) as days from public.student_attendance sa
                        where sa.student_id = s.id and sa.status in ('present', 'late') and sa.work_date between v_from and v_to) a on true
    where s.status = 'active' and (p_center is null or s.home_center_id = p_center)
      and private.has_permission('stats.read', s.home_center_id)
      and (p_program is null or m.program = p_program)
      and (m.sessions > 0 or coalesce(a.days, 0) > 0)
    order by (m.new_p * coalesce((v_w ->> 'new_pages')::numeric, 0) + m.rev_p * coalesce((v_w ->> 'review_pages')::numeric, 0)
            + m.read_p * coalesce((v_w ->> 'reading_pages')::numeric, 0) + m.tath_p * coalesce((v_w ->> 'tathbeet_pages')::numeric, 0)
            + m.wdays * coalesce((v_w ->> 'work_days')::numeric, 0) + coalesce(a.days, 0) * coalesce((v_w ->> 'attendance_days')::numeric, 0)) desc
    limit greatest(1, least(coalesce(p_limit, 200), 1000))) t;

  return jsonb_build_object('from', v_from, 'to', v_to, 'weights', v_w, 'rows', v_rows);
end
$$;
