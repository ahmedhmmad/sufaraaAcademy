-- D185 (7) (بطلب المالك 2026-11-26): «التطبيق موجّه للمعلم، فمن له صلاحيات أخرى لا يُظهر له التطبيق إلا صلاحياته كمعلم».
-- تطبيق المعلم يرسل في كل طلب الترويسة `x-sufraa-role: teacher` (ومسارات الويب التي يستدعيها تمررها)، فتُحصر صلاحيات تلك الجلسة
-- في نقطة واحدة يمر بها RLS والدوال كلها (has_permission_for، ومنها has_circle_perm_for وhas_student_perm_for):
--   - لا أدوار عامة (مدير النظام، مدير الأكاديمية، المشرف العام، ...)؛
--   - ومن عضويات المراكز دور «معلم» وحده (لا مشرف مركز ولا غيره)؛
--   - والمنح الفردية (D160) تبقى لأنها تُمنح للشخص بعينه، والسحب الفردي يبقى أولاً.
-- صلاحيات المعلم على حلقاته (teaches_circle_for) لا تتغير. والويب لا يرسل الترويسة فلا يتغير شيء فيه.
-- بلا ترويسة (النسخة المثبتة من التطبيق قبل هذا التحديث) يبقى السلوك القائم.

create function private.session_role() returns text
language sql stable set search_path = '' as $$
  select nullif(nullif(current_setting('request.headers', true), '')::json ->> 'x-sufraa-role', '')
$$;
revoke all on function private.session_role() from public, anon;
grant execute on function private.session_role() to authenticated, service_role;

-- كما في 20261123000701 مع حصر جلسة المعلم
create or replace function private.has_permission_for(
  p_actor uuid, p_perm text, p_center uuid, p_aal text default null, p_circle_type text default null
) returns boolean
language plpgsql stable security definer
set search_path = ''
as $$
declare
  -- D185: جلسة تطبيق المعلم للمستخدم نفسه
  -- coalesce: بلا ترويسة يكون الشرط null، و«not null» يحجب كل شيء
  v_teacher_only boolean := coalesce(p_actor = (select auth.uid()) and private.session_role() = 'teacher', false);
begin
  if p_actor is null then
    return false;
  end if;
  if not exists (
    select 1 from public.profiles where id = p_actor and active and not must_change_password
  ) then
    return false;
  end if;

  if not exists (select 1 from public.permissions pm where pm.code = p_perm) then
    return false;
  end if;

  -- D160: صلاحية مسحوبة من هذا المستخدم بعينه لا تُمنح بأي طريق
  if exists (select 1 from public.user_permission_denials d where d.user_id = p_actor and d.permission = p_perm) then
    return false;
  end if;

  if not v_teacher_only and exists (
    select 1
    from public.user_global_roles ur
    join private.role_permissions_eff rp
      on rp.role = ur.role and rp.permission = p_perm and rp.scope = 'global'
    where ur.user_id = p_actor
      and (rp.qualifier is null or rp.qualifier = p_circle_type)
  ) then
    return true;
  end if;

  if p_center is not null and exists (
    select 1
    from public.center_memberships m
    join private.role_permissions_eff rp
      on rp.role = m.role and rp.permission = p_perm and rp.scope = 'center'
    join public.centers c on c.id = m.center_id
    where m.user_id = p_actor
      and m.center_id = p_center
      and m.active
      and (not v_teacher_only or m.role = 'teacher')
      and m.valid_from <= (now() at time zone c.timezone)::date
      and (m.valid_to is null or m.valid_to >= (now() at time zone c.timezone)::date)
      and c.active
      and (rp.qualifier is null or rp.qualifier = p_circle_type)
      and (rp.requires_setting is null or c.settings ->> rp.requires_setting = 'true')
  ) then
    return true;
  end if;

  if exists (
    select 1
    from public.user_permission_grants g
    where g.user_id = p_actor
      and g.permission = p_perm
      and g.revoked_at is null
      and (g.expires_at is null or g.expires_at > now())
      and (g.center_id is null or g.center_id = p_center)
  ) then
    return true;
  end if;

  return false;
end
$$;
