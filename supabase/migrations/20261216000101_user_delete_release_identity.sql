-- D271: الحذف الناعم يحرّر معرّفات الحساب (اسم الدخول والجوال والبريد والهوية) كي يمكن إنشاؤه من جديد،
-- مع إتاحة «استعادة» الحساب المحذوف بمعرّفه نفسه (users.restore). قرار المالك 2026-12-12: الخيار أ مع إتاحة الخيار ج.
-- السبب: الملف المؤرشف كان يحتفظ بالقيم فتصطدم القيود الفريدة (profiles_phone_key وغيرها) عند الإنشاء بالرقم نفسه.

alter table public.profiles add column released_identity jsonb;
comment on column public.profiles.released_identity is
  'D271: القيم الأصلية (username/phone/email/national_id_hash) وأدوار الحساب وعضوياته وقت الحذف الناعم؛ تُعاد بالاستعادة.';

-- تحرير معرّفات حساب مؤرشف: تُحفظ الأصول في released_identity ويُستبدل اسم الدخول بقيمة لا تتصادم
create function private.release_profile_identity(p_user uuid) returns void
language plpgsql security definer
set search_path = ''
as $$
begin
  update public.profiles p
     set released_identity = jsonb_strip_nulls(jsonb_build_object(
           'username', p.username, 'phone', p.phone, 'email', p.email, 'national_id_hash', p.national_id_hash,
           'released_at', now())) || coalesce(p.released_identity, '{}'::jsonb),
         username = 'del.' || substr(replace(p.id::text, '-', ''), 1, 26),
         phone = null, email = null, national_id_hash = null
   where p.id = p_user and p.archived_at is not null and p.pseudonymized_at is null
     and not (coalesce(p.released_identity, '{}'::jsonb) ? 'released_at');
end
$$;
revoke all on function private.release_profile_identity(uuid) from public, anon, authenticated;

-- الحذف الناعم القائم (D166) + تحرير المعرّفات + حفظ الأدوار والعضويات للاستعادة
create or replace function private.finish_admin_intent_d166(p_intent uuid, p_result jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v private.admin_intents;
  v_target uuid;
  v_grants jsonb;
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
  v_grants := jsonb_build_object(
    'global_roles', coalesce((select jsonb_agg(r.role) from public.user_global_roles r where r.user_id = v_target), '[]'::jsonb),
    'memberships', coalesce((select jsonb_agg(jsonb_build_object('center_id', m.center_id, 'role', m.role))
                               from public.center_memberships m where m.user_id = v_target and m.active), '[]'::jsonb));
  update public.profiles set active = false, archived_at = now(), released_identity = v_grants where id = v_target;
  delete from public.user_global_roles where user_id = v_target;
  update public.center_memberships set active = false where user_id = v_target and active;
  update public.circle_teachers set valid_to = greatest(valid_from, current_date) where user_id = v_target and valid_to is null;
  perform private.release_profile_identity(v_target);
  perform audit.log('admin_intent_users.delete', 'admin_intents', v.id::text, v.center_id, null,
                    jsonb_build_object('target', v_target, 'reason', v.payload ->> 'reason'));
  update private.admin_intents set status = 'succeeded', completed_at = now(), result = p_result where id = p_intent;
  return p_result;
end
$$;

-- من حُذفوا قبل هذه الهجرة: تحرير معرّفاتهم (الأدوار والعضويات القديمة لا تُعرف، فتُسند من جديد عند الاستعادة)
do $$
declare r record;
begin
  for r in
    select distinct nullif(i.payload ->> 'user_id', '')::uuid as uid
      from private.admin_intents i
     where i.operation = 'users.delete' and i.status = 'succeeded'
  loop
    perform private.release_profile_identity(r.uid);
  end loop;
end
$$;

-- استعادة حساب محذوف (users.restore): لمدير النظام فقط
alter table private.admin_intents drop constraint admin_intents_operation_check;
alter table private.admin_intents add constraint admin_intents_operation_check check (operation in (
  'users.create', 'users.disable', 'users.enable', 'users.reset_password', 'users.reset_mfa',
  'users.change_username', 'devices.revoke', 'users.delete', 'students.erase', 'users.restore'));

alter function private.admin_op_check(uuid, text, text, uuid, jsonb) rename to admin_op_check_d271;
alter function private.finish_admin_intent(uuid, jsonb) rename to finish_admin_intent_d271;

create function private.admin_op_check(
  p_actor uuid, p_aal text, p_op text, p_center uuid, p_payload jsonb
) returns text
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_target uuid;
  v public.profiles;
  i jsonb;
begin
  if p_op <> 'users.restore' then
    return private.admin_op_check_d271(p_actor, p_aal, p_op, p_center, p_payload);
  end if;
  if not exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role = 'admin') then
    return 'forbidden:users.restore';
  end if;
  v_target := nullif(p_payload ->> 'user_id', '')::uuid;
  select * into v from public.profiles where id = v_target;
  if not found then return 'not_found'; end if;
  if v.archived_at is null then return 'forbidden:not_deleted'; end if;
  if v.pseudonymized_at is not null then return 'forbidden:erased'; end if;
  if coalesce(btrim(p_payload ->> 'reason'), '') = '' then return 'validation:reason'; end if;
  i := coalesce(v.released_identity, '{}'::jsonb);
  -- المعرّفات الأصلية لم تعد مأخوذة من حساب آخر
  if (i ->> 'username') is not null and exists (select 1 from public.profiles o where o.username = (i ->> 'username')::extensions.citext and o.id <> v.id) then
    return 'validation:identity_taken';
  end if;
  if (i ->> 'phone') is not null and exists (select 1 from public.profiles o where o.phone = i ->> 'phone' and o.id <> v.id) then
    return 'validation:identity_taken';
  end if;
  if (i ->> 'email') is not null and exists (select 1 from public.profiles o where o.email = (i ->> 'email')::extensions.citext and o.id <> v.id) then
    return 'validation:identity_taken';
  end if;
  if (i ->> 'national_id_hash') is not null and exists (
       select 1 from public.profiles o where o.account_kind = v.account_kind and o.national_id_hash = i ->> 'national_id_hash' and o.id <> v.id) then
    return 'validation:identity_taken';
  end if;
  return null;
end
$$;

create function private.finish_admin_intent(p_intent uuid, p_result jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v private.admin_intents;
  v_target uuid;
  p public.profiles;
  i jsonb;
  g text;
begin
  select * into v from private.admin_intents where id = p_intent for update;
  if not found or v.status <> 'executing' then
    perform private.raise_error('invalid_state');
  end if;
  if v.operation <> 'users.restore' then
    return private.finish_admin_intent_d271(p_intent, p_result);
  end if;
  perform private.act_as(v.actor_id);
  v_target := nullif(v.payload ->> 'user_id', '')::uuid;
  select * into p from public.profiles where id = v_target for update;
  i := coalesce(p.released_identity, '{}'::jsonb);
  update public.profiles
     set username = (i ->> 'username')::extensions.citext,
         phone = i ->> 'phone', email = (i ->> 'email')::extensions.citext,
         national_id_hash = i ->> 'national_id_hash',
         active = true, archived_at = null, must_change_password = true, released_identity = null
   where id = v_target;
  -- الأدوار والعضويات وقت الحذف (إن حُفظت)؛ إسناد الحلقات يعاد يدوياً
  for g in select jsonb_array_elements_text(coalesce(i -> 'global_roles', '[]'::jsonb)) loop
    insert into public.user_global_roles (user_id, role, granted_by) values (v_target, g, v.actor_id)
    on conflict do nothing;
  end loop;
  update public.center_memberships m set active = true
   where m.user_id = v_target and exists (
     select 1 from jsonb_array_elements(coalesce(i -> 'memberships', '[]'::jsonb)) e
      where (e ->> 'center_id')::uuid = m.center_id and e ->> 'role' = m.role);
  perform audit.log('admin_intent_users.restore', 'admin_intents', v.id::text, v.center_id, null,
                    jsonb_build_object('target', v_target, 'reason', v.payload ->> 'reason'));
  update private.admin_intents set status = 'succeeded', completed_at = now(), result = p_result where id = p_intent;
  return p_result;
end
$$;

revoke all on function private.admin_op_check(uuid, text, text, uuid, jsonb), private.admin_op_check_d271(uuid, text, text, uuid, jsonb),
  private.finish_admin_intent(uuid, jsonb), private.finish_admin_intent_d271(uuid, jsonb) from public, anon, authenticated;
grant execute on function private.finish_admin_intent(uuid, jsonb), private.finish_admin_intent_d271(uuid, jsonb) to service_role;
