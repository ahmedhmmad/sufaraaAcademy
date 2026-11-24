-- حذف مستخدم ناعم (D166): عملية users.delete لمدير النظام فقط.
-- يُحذف حساب الدخول من Auth (في Admin API)، ويُؤرشف الملف (active=false, archived_at) فتبقى سجلاته التاريخية سليمة.
-- التنفيذ بتغليف الدالتين القائمتين دون نسخ جسميهما: الأصل يُعاد تسميته، والغلاف يعالج العملية الجديدة ويفوّض الباقي.
alter table private.admin_intents drop constraint admin_intents_operation_check;
alter table private.admin_intents add constraint admin_intents_operation_check check (operation in (
  'users.create', 'users.disable', 'users.enable', 'users.reset_password', 'users.reset_mfa',
  'users.change_username', 'devices.revoke', 'users.delete'));

alter function private.admin_op_check(uuid, text, text, uuid, jsonb) rename to admin_op_check_base;
alter function private.finish_admin_intent(uuid, jsonb) rename to finish_admin_intent_base;

create or replace function private.admin_op_check(
  p_actor uuid, p_aal text, p_op text, p_center uuid, p_payload jsonb
) returns text
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_target uuid;
begin
  if p_op <> 'users.delete' then
    return private.admin_op_check_base(p_actor, p_aal, p_op, p_center, p_payload);
  end if;
  v_target := nullif(p_payload ->> 'user_id', '')::uuid;
  if v_target is null or not exists (select 1 from public.profiles where id = v_target) then return 'not_found'; end if;
  if v_target = p_actor then return 'forbidden:self'; end if;
  if not exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role = 'admin') then
    return 'forbidden:users.delete';
  end if;
  if coalesce(btrim(p_payload ->> 'reason'), '') = '' then return 'validation:reason'; end if;
  -- لا يُحذف آخر مدير نظام فعّال
  if exists (select 1 from public.user_global_roles r where r.user_id = v_target and r.role = 'admin')
     and not exists (
       select 1 from public.user_global_roles r join public.profiles p on p.id = r.user_id
       where r.role = 'admin' and r.user_id <> v_target and p.active and p.archived_at is null) then
    return 'forbidden:last_admin';
  end if;
  return null;
end
$$;

create or replace function private.finish_admin_intent(p_intent uuid, p_result jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v private.admin_intents;
  v_target uuid;
begin
  select * into v from private.admin_intents where id = p_intent for update;
  if not found or v.status <> 'executing' then
    perform private.raise_error('invalid_state');
  end if;
  if v.operation <> 'users.delete' then
    return private.finish_admin_intent_base(p_intent, p_result);
  end if;
  perform private.act_as(v.actor_id);
  v_target := nullif(v.payload ->> 'user_id', '')::uuid;
  update public.profiles set active = false, archived_at = now() where id = v_target;
  delete from public.user_global_roles where user_id = v_target;
  update public.center_memberships set active = false where user_id = v_target and active;
  perform audit.log('admin_intent_users.delete', 'admin_intents', v.id::text, v.center_id, null,
                    jsonb_build_object('target', v_target, 'reason', v.payload ->> 'reason'));
  update private.admin_intents set status = 'succeeded', completed_at = now(), result = p_result where id = p_intent;
  return p_result;
end
$$;

revoke all on function private.admin_op_check(uuid, text, text, uuid, jsonb), private.admin_op_check_base(uuid, text, text, uuid, jsonb),
  private.finish_admin_intent(uuid, jsonb), private.finish_admin_intent_base(uuid, jsonb) from public, anon, authenticated;
grant execute on function private.finish_admin_intent(uuid, jsonb), private.finish_admin_intent_base(uuid, jsonb) to service_role;
