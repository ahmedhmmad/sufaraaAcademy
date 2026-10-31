-- تغيير اسم المستخدم دون انفصال بين Supabase Auth و profiles (مراجعة 2026-10-31):
-- كان Admin API يغيّر بريد الدخول في Auth أولاً ثم يكمل النية؛ فإن كان الاسم محجوزاً في profiles فشل الإكمال (23505
-- كخطأ داخلي) وبقي بريد Auth على الاسم الجديد. الآن: Admin API يتحقق من توفر الاسم قبل Auth، ويعيد البريد القديم إن فشل
-- الإكمال؛ وهنا يتحول انتهاك الفرادة إلى conflict صريح (يغطي سباق التوفر بين الفحص والإكمال).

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
  perform private.act_as(v.actor_id);
  v_target := nullif(v.payload ->> 'user_id', '')::uuid;

  case v.operation
    when 'users.disable' then
      update public.profiles set active = false where id = v_target;
    when 'users.enable' then
      update public.profiles set active = true where id = v_target;
    when 'users.reset_password' then
      update public.profiles set must_change_password = true where id = v_target;
    when 'users.change_username' then
      begin
        update public.profiles set username = v.payload ->> 'username' where id = v_target;
      exception when unique_violation then
        -- يلتقطه Admin API فيعيد بريد Auth إلى ما كان (لا انفصال بين Auth و profiles)
        perform private.raise_error('conflict', jsonb_build_object('field', 'username'));
      end;
    when 'devices.revoke' then
      update public.devices set revoked_at = now(), revoke_reason = v.payload ->> 'reason'
       where id = (v.payload ->> 'device_id')::uuid;
    when 'users.reset_mfa' then
      null;  -- الأثر كله في Auth (حذف عوامل MFA)؛ التدقيق أدناه
    else
      perform private.raise_error('invalid_state');
  end case;

  perform audit.log('admin_intent_' || v.operation, 'admin_intents', v.id::text, v.center_id, null,
                    jsonb_build_object('target', v_target));
  update private.admin_intents
     set status = 'succeeded', completed_at = now(), result = p_result
   where id = p_intent;
  return p_result;
end
$$;
