-- D244 (يعدّل D243، قرار المالك 2026-12-03): المتوقف إجازةً والمنقطع لا يُسجَّل لهما حضور ولا غياب،
-- ولا يُرجعهما الحضور إلى «مسجّل»؛ تُغيَّر الحالة يدوياً. والمتقطّع يبقى حضوره يُسجَّل (حضوره جزئي بطبيعته).
-- والسبب في التغيير اليدوي اختياري.

-- 1) لا عودة بالحضور
drop trigger if exists trg_enrollment_state_on_attendance on public.student_attendance;
drop function if exists private.enrollment_state_on_attendance();

-- 2) الحضور لا يُكتب للمتوقف إجازةً ولا للمنقطع من تاريخ بدء حالته: يُتخطّى الصف بصمت
--    (فلا يفشل التسجيل الجماعي ولا مزامنة تطبيق قديم بسبب طالب واحد)
create function private.attendance_skip_inactive_state() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (
    select 1 from public.enrollments e
     where e.student_id = new.student_id and e.circle_id = new.circle_id and e.status = 'active'
       and (e.attendance_state = 'lapsed' or e.pause_reason = 'temporary')
       and new.work_date >= coalesce(e.state_since, e.start_date)
  ) then
    return null;
  end if;
  return new;
end
$$;
create trigger trg_attendance_skip_inactive_state before insert or update on public.student_attendance
  for each row execute function private.attendance_skip_inactive_state();
revoke all on function private.attendance_skip_inactive_state() from public, anon, authenticated;

-- 3) السبب اختياري في التغيير اليدوي
do $patch$
declare
  v_def text;
  v_old text := '  if nullif(btrim(coalesce(p_reason, '''')), '''') is null then
    perform private.raise_error(''validation_failed'', jsonb_build_object(''fields'', jsonb_build_array(''reason'')));
  end if;
';
begin
  v_def := pg_get_functiondef('private.set_enrollment_state(uuid, text, text, date, text)'::regprocedure);
  if position(v_old in v_def) = 0 then raise exception 'D244: شرط السبب غير موجود في set_enrollment_state'; end if;
  v_def := replace(v_def, v_old, '');
  v_def := replace(v_def, '''manual'', btrim(p_reason), null)', '''manual'', nullif(btrim(coalesce(p_reason, '''')), ''''), null)');
  execute v_def;
end
$patch$;
