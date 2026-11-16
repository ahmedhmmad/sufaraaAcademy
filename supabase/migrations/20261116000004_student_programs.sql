-- D104 (2/3): برنامج الطالب حقل لكل تسجيل (تحفيظ يشمل المراجعة، قراءة عربية، تثبيت القرآن الكريم)، وللحلقة برامج مسموحة.
-- «برنامج» الكتالوج (D65) تعريف حلقة؛ وهذا «برنامج الطالب» داخل الحلقة، فاسم العمود `program` على التسجيل فقط.

alter table public.circles
  add column programs text[] not null default array['hifz']
  check (programs <@ array['hifz', 'arabic_reading', 'tathbeet']::text[]);
-- الدورات لا برامج لها (تُتابَع بالحضور والتقييم، D62)
update public.circles set programs = '{}' where type = 'course';

alter table public.enrollments
  add column program text check (program in ('hifz', 'arabic_reading', 'tathbeet'));
update public.enrollments e set program = 'hifz'
from public.circles c where c.id = e.circle_id and c.type = 'hifz';

-- التسجيل في حلقة تحفيظ يحمل برنامجاً من برامجها المسموحة (الافتراضي: تحفيظ إن سُمح به وإلا أول مسموح)؛ والدورة بلا برنامج
create or replace function private.enrollments_program_check() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
begin
  select * into c from public.circles where id = new.circle_id;
  if c.type = 'course' then
    new.program := null;
    return new;
  end if;
  if new.program is null then
    new.program := case when 'hifz' = any (c.programs) then 'hifz' else c.programs[1] end;
  end if;
  if new.program is null or not (new.program = any (c.programs)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle'));
  end if;
  return new;
end
$$;
create trigger trg_enrollments_program before insert or update of program on public.enrollments
  for each row execute function private.enrollments_program_check();

-- enroll_student: برنامج الطالب عند التسجيل (اختياري)
drop function public.enroll_student(uuid, uuid, date, uuid);
drop function private.enroll_student(uuid, uuid, date, uuid);
create function private.enroll_student(p_student uuid, p_circle uuid, p_start_date date, p_client_op_id uuid, p_program text default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  e public.enrollments;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not exists (select 1 from public.students where id = p_student) then perform private.raise_error('not_found'); end if;
  perform private.require_perm('enrollments.manage', c.center_id, c.type);
  if p_client_op_id is not null then
    select * into e from public.enrollments where created_by = (select auth.uid()) and client_op_id = p_client_op_id;
    if found then return to_jsonb(e); end if;
  end if;
  begin
    insert into public.enrollments (student_id, circle_id, center_id, start_date, client_op_id, program)
    values (p_student, p_circle, c.center_id, coalesce(p_start_date, current_date), p_client_op_id, p_program)
    returning * into e;
  exception
    when unique_violation then
      perform private.raise_error('conflict', jsonb_build_object('reason', 'already_enrolled'));
    when check_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('start_date', 'program')));
  end;
  return to_jsonb(e);
end
$$;
create function public.enroll_student(p_student uuid, p_circle uuid, p_start_date date default null, p_client_op_id uuid default null, p_program text default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.enroll_student(p_student, p_circle, p_start_date, p_client_op_id, p_program) $$;

-- تعديل برنامج الطالب بعد التسجيل
create function private.set_enrollment_program(p_enrollment uuid, p_program text, p_expected_version int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  e public.enrollments;
  c public.circles;
begin
  select * into e from public.enrollments where id = p_enrollment for update;
  if not found then perform private.raise_error('not_found'); end if;
  select * into c from public.circles where id = e.circle_id;
  perform private.require_perm('enrollments.manage', c.center_id, c.type);
  perform private.check_version(p_expected_version, e.version);
  if e.status <> 'active' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_already_ended')); end if;
  if c.type = 'course' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_not_offered_by_circle')); end if;
  update public.enrollments set program = p_program where id = e.id returning * into e;
  return to_jsonb(e);
end
$$;
create function public.set_enrollment_program(p_enrollment uuid, p_program text, p_expected_version int default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.set_enrollment_program(p_enrollment, p_program, p_expected_version) $$;

-- البرامج المسموحة للحلقة (لمن يملك circles.manage)
create function private.set_circle_programs(p_circle uuid, p_programs text[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if c.type <> 'hifz' or p_programs is null or cardinality(p_programs) = 0 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('programs')));
  end if;
  -- لا يُسحب برنامج عليه تسجيل قائم
  if exists (select 1 from public.enrollments e where e.circle_id = p_circle and e.status = 'active' and not (e.program = any (p_programs))) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_in_use'));
  end if;
  begin
    update public.circles set programs = p_programs where id = p_circle returning * into c;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('programs')));
  end;
  return jsonb_build_object('circle_id', c.id, 'programs', to_jsonb(c.programs));
end
$$;
create function public.set_circle_programs(p_circle uuid, p_programs text[])
returns jsonb language sql security invoker set search_path = ''
as $$ select private.set_circle_programs(p_circle, p_programs) $$;

revoke all on function
  private.enroll_student(uuid, uuid, date, uuid, text), private.set_enrollment_program(uuid, text, int), private.set_circle_programs(uuid, text[]),
  public.enroll_student(uuid, uuid, date, uuid, text), public.set_enrollment_program(uuid, text, int), public.set_circle_programs(uuid, text[])
  from public, anon;
grant execute on function
  private.enroll_student(uuid, uuid, date, uuid, text), private.set_enrollment_program(uuid, text, int), private.set_circle_programs(uuid, text[]),
  public.enroll_student(uuid, uuid, date, uuid, text), public.set_enrollment_program(uuid, text, int), public.set_circle_programs(uuid, text[])
  to authenticated;
revoke all on function private.enrollments_program_check() from public, anon, authenticated;
