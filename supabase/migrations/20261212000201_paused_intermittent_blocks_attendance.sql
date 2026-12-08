-- قرار المالك 2026-12-08 (يعدّل D244): «متوقف (متقطّع)» لا يُسجَّل له شيء أيضاً، كالمتوقف إجازةً والمنقطع.
-- كل متوقف (paused بأي سبب) والمنقطع: يُتخطّى حضوره بصمت من تاريخ بدء حالته (نمط D244)، ونشاط الحلقة يتخطاه.
-- والرصد يشترط حضوراً محفوظاً (create_work)، فلا عمل يُرصد له.

create or replace function private.attendance_skip_inactive_state() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (
    select 1 from public.enrollments e
     where e.student_id = new.student_id and e.circle_id = new.circle_id and e.status = 'active'
       and e.attendance_state in ('lapsed', 'paused')
       and new.work_date >= coalesce(e.state_since, e.start_date)
  ) then
    return null;
  end if;
  return new;
end
$$;

-- الرصد: create_work لا يشترط حضوراً محفوظاً، فيُرفض صراحةً لكل متوقف والمنقطع من تاريخ بدء حالته
-- (الإدخال فقط؛ تعديل عمل قديم وإلغاؤه يبقيان)
create function private.work_refuse_inactive_state() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (
    select 1 from public.enrollments e
     where e.student_id = new.student_id and e.circle_id = new.circle_id and e.status = 'active'
       and e.attendance_state in ('lapsed', 'paused')
       and new.work_date >= coalesce(e.state_since, e.start_date)
  ) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_not_regular'));
  end if;
  return new;
end
$$;
create trigger trg_work_refuse_inactive_state before insert on public.student_work
  for each row execute function private.work_refuse_inactive_state();
revoke all on function private.work_refuse_inactive_state() from public, anon, authenticated;

do $patch$
declare
  v_def text;
  v_old text := '(e.attendance_state = ''lapsed'' or e.pause_reason is not distinct from ''temporary'')';
begin
  v_def := pg_get_functiondef('private.record_circle_activity(uuid, date, text, uuid[], uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'D244-م: شرط الحالة غير متوقع في record_circle_activity';
  end if;
  execute replace(v_def, v_old, 'e.attendance_state in (''lapsed'', ''paused'')');
end
$patch$;
