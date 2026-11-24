-- D166: الحذف الناعم ينهي إسناد المعلم إلى حلقاته (circle_teachers.valid_to) كي لا يبقى في قوائم الحلقات.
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
  update public.circle_teachers set valid_to = greatest(valid_from, current_date) where user_id = v_target and valid_to is null;
  perform audit.log('admin_intent_users.delete', 'admin_intents', v.id::text, v.center_id, null,
                    jsonb_build_object('target', v_target, 'reason', v.payload ->> 'reason'));
  update private.admin_intents set status = 'succeeded', completed_at = now(), result = p_result where id = p_intent;
  return p_result;
end
$$;

-- من حُذفوا قبل هذه الهجرة
update public.circle_teachers ct set valid_to = greatest(ct.valid_from, current_date)
 where ct.valid_to is null and exists (select 1 from public.profiles p where p.id = ct.user_id and p.archived_at is not null);
