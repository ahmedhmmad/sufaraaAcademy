-- D104: حالة «مفصول» للطالب (تنتهي تسجيلاته القائمة كالمغادرة، ويبقى تاريخه محفوظاً، ويمكن إعادته بتغيير الحالة)

alter table public.students drop constraint students_status_check;
alter table public.students add constraint students_status_check
  check (status = any (array['active', 'suspended', 'left', 'graduated', 'expelled']));
alter table public.students drop constraint students_check;
alter table public.students add constraint students_check check ((status in ('left', 'expelled')) = (left_at is not null));

CREATE OR REPLACE FUNCTION private.update_student(p_student uuid, p_home_center uuid, p_joined_at date, p_status text, p_initial_level text, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.students;
  v_status text;
begin
  select * into s from public.students where id = p_student for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('students.manage', s.home_center_id);
  perform private.check_version(p_expected_version, s.version);
  v_status := coalesce(p_status, s.status);
  if v_status not in ('active', 'suspended', 'left', 'graduated', 'expelled') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('status')));
  end if;

  -- نقل إلى مركز آخر: صلاحية على المركزين، وتُنهى تسجيلاته النشطة (حلقات المركز القديم)
  if p_home_center is not null and p_home_center <> s.home_center_id then
    perform private.require_perm('students.manage', p_home_center);
    if not exists (select 1 from public.centers where id = p_home_center and active) then perform private.raise_error('not_found'); end if;
    update public.enrollments set status = 'transferred', end_date = current_date
    where student_id = s.id and status = 'active';
  end if;
  -- مغادرة أو تخرج أو إيقاف: تنتهي التسجيلات النشطة
  if v_status in ('left', 'graduated', 'suspended', 'expelled') and s.status = 'active' then
    update public.enrollments set status = 'ended', end_date = current_date
    where student_id = s.id and status = 'active';
  end if;

  update public.students set
    home_center_id = coalesce(p_home_center, home_center_id),
    joined_at = coalesce(p_joined_at, joined_at),
    status = v_status,
    left_at = case when v_status in ('left', 'expelled') then coalesce(left_at, current_date) else null end,
    initial_level = case when p_initial_level is null then initial_level else nullif(btrim(p_initial_level), '') end
  where id = s.id returning * into s;
  return to_jsonb(s);
end
$function$;
