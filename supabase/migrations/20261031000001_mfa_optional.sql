-- D77: المصادقة الثنائية اختيارية لكل مستخدم (تَنسخ الشرط الإلزامي في D12 ومفتاح الإدارة في D51).
-- * لا تُشترط aal2 في أي فحص صلاحية: لا للدخول ولا للتفويض ولا لعمليات الإدارة.
-- * لا مفتاح على مستوى النظام يعيدها إلزامية: تُحذف set_mfa_enforcement، و mfa_enforced() ثابتة false.
-- * كل مستخدم يفعّل التحقق بخطوتين لحسابه أو يعطّله من صفحة «أمان الحساب» (Supabase Auth: التعطيل يتطلب
--   جلسة aal2، أي إثبات حيازة العامل). إعادة التعيين بعد فقدان الجهاز تبقى عبر users.reset_mfa (المدير، وبالضبط المزدوج لحساب مدير).
-- توقيع has_permission_for يبقى كما هو (p_aal مقبول ومُهمل) حتى لا تنكسر الدوال التي تمرره.

create or replace function private.has_permission_for(
  p_actor uuid, p_perm text, p_center uuid, p_aal text default null, p_circle_type text default null
) returns boolean
language plpgsql stable security definer
set search_path = ''
as $$
begin
  if p_actor is null then
    return false;
  end if;
  -- حساب معطل، أو بكلمة مرور مؤقتة لم تُغيَّر بعد: لا صلاحيات (spec/11 §3)
  if not exists (
    select 1 from public.profiles where id = p_actor and active and not must_change_password
  ) then
    return false;
  end if;

  if not exists (select 1 from public.permissions pm where pm.code = p_perm) then
    return false;  -- صلاحية غير معرَّفة: رفض
  end if;

  -- 1) دور عام
  if exists (
    select 1
    from public.user_global_roles ur
    join public.role_permissions rp
      on rp.role = ur.role and rp.permission = p_perm and rp.scope = 'global'
    where ur.user_id = p_actor
      and (rp.qualifier is null or rp.qualifier = p_circle_type)
  ) then
    return true;
  end if;

  -- 2) عضوية مركز نشطة
  if p_center is not null and exists (
    select 1
    from public.center_memberships m
    join public.role_permissions rp
      on rp.role = m.role and rp.permission = p_perm and rp.scope = 'center'
    join public.centers c on c.id = m.center_id
    where m.user_id = p_actor
      and m.center_id = p_center
      and m.active
      and m.valid_from <= current_date
      and (m.valid_to is null or m.valid_to >= current_date)
      and c.active
      and (rp.qualifier is null or rp.qualifier = p_circle_type)
      and (rp.requires_setting is null or c.settings ->> rp.requires_setting = 'true')
  ) then
    return true;
  end if;

  -- 3) منحة فردية سارية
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

-- لا سياسة إلزام على مستوى النظام بعد الآن (me().mfa_required = false دائماً)
create or replace function private.mfa_enforced() returns boolean
language sql stable security definer
set search_path = ''
as $$ select false $$;

update public.app_settings
   set value = jsonb_build_object('enabled', false, 'reason', 'D77: المصادقة الثنائية اختيارية لكل مستخدم'),
       updated_at = now()
 where key = 'mfa_enforced';

-- المفتاح الذي كان يعيد الإلزام: يُحذف
drop function public.set_mfa_enforcement(boolean, text);
drop function private.set_mfa_enforcement(boolean, text);

-- قراءة السياسة (لصفحة الإعدادات): تبقى بصلاحية settings.manage، وتعلن أنها اختيارية
create or replace function public.get_security_policy() returns jsonb
language plpgsql stable security invoker
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  return jsonb_build_object('mfa_enforced', false, 'mfa_mode', 'optional_per_user');
end
$$;
