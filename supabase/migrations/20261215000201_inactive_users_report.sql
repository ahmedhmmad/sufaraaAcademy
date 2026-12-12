-- D267 / spec/112: تقرير «من لم يستخدم الموقع» في فترة، مجمَّعاً بالمسمّى الوظيفي (قراءة فقط).
-- «الاستخدام» من سجل التدقيق (audit.audit_log، الفاعل actor_id): دخول (auth_login، يكتبه D197 من سجل Auth) أو عمل
-- (أي عملية كتابة بقية الإجراءات: تسجيل، حضور، تعديل). القراءة والتصفح لا تُسجَّل، فمن تصفّح فقط يظهر «دخل ولم يعمل».
-- الحالة: «لم يدخل» (لا دخول ولا عمل في الفترة)، و«دخل ولم يعمل» (دخول بلا أي عملية). من عمل في الفترة لا يظهر.
-- آخر دخول = الأحدث من سجل التدقيق وauth.users.last_sign_in_at (يغطي ما قبل بدء D197). المسمّى الواحد للشخص (لا تكرار):
-- أعلى دور عام (مدير، مشرف عام، سكرتير، مشرف تحفيظ/دورات، محاسب) ثم دور المركز (مشرف مركز، معلم، موظف)، بمسمّاه المعدَّل (D116).
-- الصلاحية: audit.read (المدير والمشرف العام والسكرتير). الاستبعاد: غير النشط والمؤرشف والمُخفاة هويته، وطلاب وأولياء الأمور.

create function private.inactive_users_report(p_from date, p_to date, p_center uuid, p_role text) returns jsonb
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
                                               'accountant', 'center_supervisor', 'teacher', 'staff')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end if;
  v_a := v_from::timestamp at time zone v_tz;
  v_b := (v_to + 1)::timestamp at time zone v_tz;
  return (
    with base as (
      select p.id, p.full_name,
             coalesce(
               (select g.role from public.user_global_roles g where g.user_id = p.id
                 order by array_position(array['admin', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant'], g.role) limit 1),
               (select m.role from public.center_memberships m where m.user_id = p.id and m.active
                 order by array_position(array['center_supervisor', 'teacher', 'staff'], m.role) limit 1)) as role,
             coalesce((select string_agg(distinct c.name, '، ' order by c.name) from public.center_memberships m
                         join public.centers c on c.id = m.center_id where m.user_id = p.id and m.active), '') as centers
        from public.profiles p
       where p.account_kind = 'staff' and p.active and p.archived_at is null and p.pseudonymized_at is null
         and (p_center is null or exists (select 1 from public.center_memberships m where m.user_id = p.id and m.active and m.center_id = p_center))),
    people as (select * from base where role is not null and (p_role is null or role = p_role)),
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
          'user_id', pe.id, 'name', pe.full_name, 'role', pe.role, 'title', private.role_title(pe.role), 'centers', pe.centers,
          'logins', coalesce(ac.logins, 0), 'actions', coalesce(ac.actions, 0),
          'last_login', greatest(ac.last_login, (select u.last_sign_in_at from auth.users u where u.id = pe.id)),
          'last_action', ac.last_action,
          'status', case when coalesce(ac.logins, 0) = 0 then 'never' else 'entered' end)
        order by array_position(array['admin', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant',
                                      'center_supervisor', 'teacher', 'staff'], pe.role), pe.full_name)
        from people pe left join act ac on ac.actor_id = pe.id
       where coalesce(ac.actions, 0) = 0), '[]'::jsonb),
      'totals', coalesce((
        select jsonb_object_agg(t.role, t.n) from (select role, count(*) as n from people group by role) t), '{}'::jsonb))
  );
end
$$;
revoke all on function private.inactive_users_report(date, date, uuid, text) from public, anon;
grant execute on function private.inactive_users_report(date, date, uuid, text) to authenticated;

create function public.inactive_users_report(p_from date default null, p_to date default null, p_center uuid default null, p_role text default null) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.inactive_users_report(p_from, p_to, p_center, p_role) $$;
revoke all on function public.inactive_users_report(date, date, uuid, text) from public, anon;
grant execute on function public.inactive_users_report(date, date, uuid, text) to authenticated;
