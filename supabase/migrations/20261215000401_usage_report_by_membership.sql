-- D269 / spec/112 (تعديل ثانٍ): تقرير استخدام الموقع يعدّ كما تعدّ صفحة الطاقم (طلب المالك 2026-12-12: 65 عضوية ≠ 58 شخصاً).
-- صف لكل «منصب ومركز»: عضوية مركز فعّالة (مشرف مركز، معلم، موظف) بمركزها، ودور عام (بلا مركز)، ومن بلا شيء منهما «بلا منصب».
-- فالشخص يظهر تحت كل مسمّى يشغله وبعدد مراكزه، وحالة الاستخدام له واحدة في كل صفوفه. الفلتر بالمركز يُبقي عضويات ذلك المركز وحدها.

create or replace function private.inactive_users_report(p_from date, p_to date, p_center uuid, p_role text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_to date := coalesce(p_to, current_date);
  v_from date := coalesce(p_from, v_to - 29);
  v_tz text := coalesce((select timezone from public.centers where active group by timezone order by count(*) desc limit 1), 'UTC');
  v_a timestamptz;
  v_b timestamptz;
begin
  if not private.has_permission('audit.read', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'audit.read'));
  end if;
  if v_to < v_from or v_to - v_from + 1 > 366
     or (p_role is not null and p_role not in ('admin', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor',
                                               'accountant', 'center_supervisor', 'teacher', 'staff', 'unassigned')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  v_a := v_from::timestamp at time zone v_tz;
  v_b := (v_to + 1)::timestamp at time zone v_tz;
  return (
    with staff as (
      select p.id, p.full_name, p.active
        from public.profiles p
       where p.account_kind = 'staff' and p.archived_at is null and p.pseudonymized_at is null),
    rows_ as (
      select s.id, s.full_name, s.active, m.role, c.name as centers, c.id as center_id
        from staff s join public.center_memberships m on m.user_id = s.id and m.active
        join public.centers c on c.id = m.center_id
      union all
      select s.id, s.full_name, s.active, g.role, '', null::uuid
        from staff s join public.user_global_roles g on g.user_id = s.id
      union all
      select s.id, s.full_name, s.active, 'unassigned', '', null::uuid
        from staff s
       where not exists (select 1 from public.center_memberships m where m.user_id = s.id and m.active)
         and not exists (select 1 from public.user_global_roles g where g.user_id = s.id)),
    people as (select * from rows_ where (p_center is null or center_id = p_center) and (p_role is null or role = p_role)),
    act as (
      select a.actor_id,
             count(*) filter (where a.action = 'auth_login' and a.at >= v_a and a.at < v_b) as logins,
             count(*) filter (where a.action not like 'auth\_%' and a.at >= v_a and a.at < v_b) as actions,
             max(a.at) filter (where a.action = 'auth_login') as last_login,
             max(a.at) filter (where a.action not like 'auth\_%') as last_action
        from audit.audit_log a
       where a.actor_id in (select id from people) and a.at < v_b
       group by a.actor_id)
    select jsonb_build_object('from', v_from, 'to', v_to, 'users', coalesce((
      select jsonb_agg(jsonb_build_object(
          'user_id', pe.id, 'name', pe.full_name, 'active', pe.active, 'role', pe.role,
          'title', case when pe.role = 'unassigned' then 'بلا منصب' else private.role_title(pe.role) end,
          'centers', pe.centers, 'logins', coalesce(ac.logins, 0), 'actions', coalesce(ac.actions, 0),
          'last_login', greatest(ac.last_login, (select u.last_sign_in_at from auth.users u where u.id = pe.id)),
          'last_action', ac.last_action,
          'status', case when coalesce(ac.actions, 0) > 0 then 'worked' when coalesce(ac.logins, 0) > 0 then 'entered' else 'never' end)
        order by array_position(array['admin', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant',
                                      'center_supervisor', 'teacher', 'staff', 'unassigned'], pe.role), pe.full_name, pe.centers)
        from people pe left join act ac on ac.actor_id = pe.id), '[]'::jsonb))
  );
end
$$;
