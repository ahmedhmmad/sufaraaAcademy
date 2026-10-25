-- 07: رموز التفويض أحادية الاستخدام لـ Admin API (الخطة 3.4)
-- المسار: authorize (بصفة المستخدم) ← claim (ذري، مع إعادة فحص الصلاحية) ← تنفيذ خارجي ← complete.
-- رمز التفويض لا يصل إلى المتصفح أو Flutter أبداً: يستلمه خادم Next.js وحده.

create table private.admin_intents (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid not null,
  operation text not null check (operation in (
    'users.create', 'users.disable', 'users.reset_password', 'users.reset_mfa',
    'users.change_username', 'devices.revoke')),
  center_id uuid,
  payload jsonb not null,
  payload_hash text not null,
  idempotency_key uuid not null,
  attempt int not null default 1,
  aal text,
  status text not null default 'authorized'
    check (status in ('authorized', 'executing', 'succeeded', 'failed', 'expired')),
  external_ref text,
  result jsonb,
  error jsonb,
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  completed_at timestamptz,
  unique (actor_id, idempotency_key, attempt)
);
create index admin_intents_status_idx on private.admin_intents (status, claimed_at);

-- رتبة المستخدم: لا يتصرف أحد في حساب بمرتبة مساوية أو أعلى من مرتبته (إلا المدير، ولا على نفسه)
create function private.user_rank(p_user uuid) returns int
language sql stable security definer
set search_path = ''
as $$
  select coalesce(max(r), 0) from (
    select case ur.role
             when 'admin' then 5 when 'general_supervisor' then 4 when 'secretary' then 3 else 2 end as r
    from public.user_global_roles ur where ur.user_id = p_user
    union all
    select case m.role when 'center_supervisor' then 2 else 1 end
    from public.center_memberships m where m.user_id = p_user and m.active
  ) t
$$;

-- مراكز المستخدم. (المرحلة 2 توسّعها لتشمل المركز الأساسي للطالب ومراكز أبناء ولي الأمر.)
create function private.user_center_ids(p_user uuid) returns setof uuid
language sql stable security definer
set search_path = ''
as $$
  select m.center_id from public.center_memberships m where m.user_id = p_user and m.active
$$;

-- فحص صلاحية العملية: يرجع NULL إذا مسموحة، وإلا سبب الرفض ('validation:*' أو 'forbidden:*' أو 'not_found')
create function private.admin_op_check(
  p_actor uuid, p_aal text, p_op text, p_center uuid, p_payload jsonb
) returns text
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_kind text;
  v_perm text;
  v_role text;
  v_target uuid;
  v_tkind text;
  v_has_global boolean;
begin
  if p_op = 'users.create' then
    v_kind := p_payload ->> 'kind';
    if v_kind not in ('staff', 'student', 'guardian') then return 'validation:kind'; end if;
    if coalesce(btrim(p_payload ->> 'full_name'), '') = '' then return 'validation:full_name'; end if;
    v_perm := case v_kind
      when 'staff' then 'users.create_staff'
      when 'student' then 'users.create_student'
      else 'users.create_guardian' end;
    if p_payload ? 'global_roles' and jsonb_typeof(p_payload -> 'global_roles') <> 'array' then
      return 'validation:global_roles';
    end if;
    v_has_global := jsonb_array_length(coalesce(p_payload -> 'global_roles', '[]'::jsonb)) > 0;
    v_role := p_payload ->> 'membership_role';

    if v_has_global then
      if v_kind <> 'staff' then return 'validation:global_roles_only_for_staff'; end if;
      if exists (
        select 1 from jsonb_array_elements_text(p_payload -> 'global_roles') g
        where g not in ('admin', 'general_supervisor', 'secretary', 'hifz_supervisor',
                        'courses_supervisor', 'accountant')
      ) then return 'validation:global_role'; end if;
      if not private.has_permission_for(p_actor, 'roles.assign_global', null, p_aal) then
        return 'forbidden:roles.assign_global';
      end if;
    end if;

    if v_role is not null then
      if v_kind <> 'staff' or p_center is null then return 'validation:membership'; end if;
      if v_role not in ('center_supervisor', 'teacher', 'staff') then return 'validation:membership_role'; end if;
      if v_role = 'center_supervisor'
         and not private.has_permission_for(p_actor, 'centers.assign_supervisor', p_center, p_aal) then
        return 'forbidden:centers.assign_supervisor';
      end if;
    end if;

    if v_kind = 'staff' and v_role is null and not v_has_global then return 'validation:staff_needs_role'; end if;
    if p_center is null and not v_has_global then return 'validation:center_required'; end if;

    if v_kind = 'student' and coalesce(p_payload ->> 'username', '') = '' then return 'validation:username'; end if;
    if v_kind = 'guardian' and coalesce(p_payload ->> 'phone', '') = '' then return 'validation:phone'; end if;
    if v_kind = 'staff' and coalesce(p_payload ->> 'email', p_payload ->> 'username', '') = '' then
      return 'validation:identifier';
    end if;

    if not private.has_permission_for(p_actor, v_perm, p_center, p_aal) then
      return 'forbidden:' || v_perm;
    end if;
    return null;
  end if;

  -- عمليات على حساب أو جهاز قائم
  if p_op = 'devices.revoke' then
    select d.user_id into v_target from public.devices d
    where d.id = nullif(p_payload ->> 'device_id', '')::uuid;
  else
    v_target := nullif(p_payload ->> 'user_id', '')::uuid;
  end if;
  if v_target is null then return 'not_found'; end if;

  select pr.account_kind into v_tkind from public.profiles pr where pr.id = v_target;
  if v_tkind is null then return 'not_found'; end if;

  if v_target = p_actor and p_op in ('users.disable', 'users.reset_password', 'users.reset_mfa') then
    return 'forbidden:self';
  end if;
  if private.user_rank(p_actor) < 5 and private.user_rank(p_actor) <= private.user_rank(v_target) then
    return 'forbidden:rank';
  end if;

  v_perm := case p_op
    when 'users.disable' then 'users.disable'
    when 'users.reset_mfa' then 'users.reset_mfa'
    when 'devices.revoke' then 'devices.revoke'
    when 'users.reset_password' then case v_tkind
      when 'staff' then 'staff.reset_password'
      when 'student' then 'students.reset_password'
      else 'guardians.reset_password' end
    when 'users.change_username' then case v_tkind
      when 'staff' then 'staff.manage'
      when 'student' then 'students.manage'
      else null end
  end;
  if v_perm is null then return 'validation:no_username_for_kind'; end if;

  -- إعادة تعيين MFA لمدير تتطلب رقابة مزدوجة (SoD-9)، وهي غير مفعّلة بعد
  if p_op = 'users.reset_mfa'
     and exists (select 1 from public.user_global_roles ur where ur.user_id = v_target and ur.role = 'admin') then
    return 'forbidden:dual_control_unavailable';
  end if;

  if private.has_permission_for(p_actor, v_perm, null, p_aal)
     or exists (
       select 1 from private.user_center_ids(v_target) c
       where private.has_permission_for(p_actor, v_perm, c, p_aal)
     ) then
    return null;
  end if;
  return 'forbidden:' || v_perm;
end
$$;

create function private.payload_hash(p_payload jsonb) returns text
language sql immutable
set search_path = ''
as $$ select encode(extensions.digest(p_payload::text, 'sha256'), 'hex') $$;

-- التفويض: يُستدعى بصفة المستخدم نفسه (من خادم Next.js بتوكن المستخدم)
create function private.authorize_admin_action(
  p_op text, p_center uuid, p_payload jsonb, p_idempotency_key uuid
) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_aal text := (select auth.jwt() ->> 'aal');
  v_hash text := private.payload_hash(p_payload);
  v_prev private.admin_intents;
  v_reason text;
  v_new private.admin_intents;
begin
  if v_actor is null then
    perform private.raise_error('unauthenticated');
  end if;
  if not private.current_user_active() then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'inactive'));
  end if;
  if p_op is null or p_idempotency_key is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('operation', 'idempotency_key')));
  end if;

  -- التكرار: نفس المفتاح
  select * into v_prev from private.admin_intents
  where actor_id = v_actor and idempotency_key = p_idempotency_key
  order by attempt desc limit 1 for update;

  if found then
    if v_prev.payload_hash <> v_hash or v_prev.operation <> p_op then
      perform private.raise_error('idempotency_key_reused');
    end if;
    if v_prev.status = 'succeeded' then
      return jsonb_build_object('status', 'succeeded', 'intent_id', v_prev.id, 'result', v_prev.result);
    elsif v_prev.status = 'executing' then
      perform private.raise_error('in_progress', jsonb_build_object('intent_status', 'executing'));
    elsif v_prev.status = 'authorized' and v_prev.expires_at > now() then
      return jsonb_build_object('status', 'authorized', 'intent_id', v_prev.id, 'attempt', v_prev.attempt);
    end if;
    -- failed أو expired: محاولة جديدة بعد إعادة التفويض الكامل أدناه
  end if;

  v_reason := private.admin_op_check(v_actor, v_aal, p_op, p_center, p_payload);
  if v_reason is not null then
    if v_reason like 'validation:%' then
      perform private.raise_error('validation_failed', jsonb_build_object('reason', v_reason));
    elsif v_reason = 'not_found' then
      perform private.raise_error('not_found');
    else
      perform private.raise_error('forbidden', jsonb_build_object('reason', v_reason));
    end if;
  end if;

  insert into private.admin_intents (actor_id, operation, center_id, payload, payload_hash,
                                     idempotency_key, attempt, aal, expires_at)
  values (v_actor, p_op, p_center, p_payload, v_hash, p_idempotency_key,
          coalesce(v_prev.attempt, 0) + 1, v_aal, now() + interval '60 seconds')
  returning * into v_new;

  perform audit.log('admin_intent_authorized', 'admin_intents', v_new.id::text, p_center,
                    null, jsonb_build_object('operation', p_op, 'attempt', v_new.attempt));

  return jsonb_build_object('status', 'authorized', 'intent_id', v_new.id, 'attempt', v_new.attempt,
                            'expires_at', v_new.expires_at);
end
$$;

-- الحجز الذري: يُستدعى بـ service_role. يعيد فحص الصلاحية وقت التنفيذ (سحبها بين التفويض والحجز يمنع العملية).
create function private.claim_admin_intent(p_id uuid, p_actor uuid, p_payload jsonb) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v private.admin_intents;
  v_reason text;
begin
  select * into v from private.admin_intents where id = p_id for update;
  if not found or v.actor_id <> p_actor or v.payload_hash <> private.payload_hash(p_payload) then
    return jsonb_build_object('claimed', false, 'reason', 'mismatch');
  end if;
  if v.status <> 'authorized' then
    return jsonb_build_object('claimed', false, 'reason', 'already_' || v.status);
  end if;
  if v.expires_at <= now() then
    update private.admin_intents set status = 'expired' where id = p_id;
    return jsonb_build_object('claimed', false, 'reason', 'expired');
  end if;

  v_reason := private.admin_op_check(v.actor_id, v.aal, v.operation, v.center_id, v.payload);
  if v_reason is not null then
    update private.admin_intents
       set status = 'failed', error = jsonb_build_object('reason', v_reason, 'stage', 'claim'),
           completed_at = now()
     where id = p_id;
    return jsonb_build_object('claimed', false, 'reason', 'forbidden', 'detail', v_reason);
  end if;

  update private.admin_intents set status = 'executing', claimed_at = now() where id = p_id;
  return jsonb_build_object('claimed', true, 'intent', jsonb_build_object(
    'id', v.id, 'operation', v.operation, 'center_id', v.center_id, 'payload', v.payload, 'actor_id', v.actor_id));
end
$$;

-- نية تنفيذ الفاعل داخل المعاملة: تُسجَّل created_by والتدقيق باسمه
create function private.act_as(p_actor uuid) returns void
language sql
set search_path = ''
as $$ select set_config('request.jwt.claims', jsonb_build_object('sub', p_actor)::text, true) $$;

-- إكمال users.create: ينشئ الـ profile والأدوار والعضوية في معاملة واحدة مع ختم الرمز
create function private.apply_user_create(p_intent uuid, p_user_id uuid) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v private.admin_intents;
  p jsonb;
  r text;
begin
  select * into v from private.admin_intents where id = p_intent for update;
  if not found or v.status <> 'executing' or v.operation <> 'users.create' then
    perform private.raise_error('invalid_state');
  end if;
  p := v.payload;
  perform private.act_as(v.actor_id);

  insert into public.profiles (id, full_name, account_kind, username, phone, email, gender, birth_date,
                               must_change_password)
  values (p_user_id, btrim(p ->> 'full_name'), p ->> 'kind',
          nullif(p ->> 'username', ''), nullif(p ->> 'phone', ''), nullif(p ->> 'email', ''),
          nullif(p ->> 'gender', ''), nullif(p ->> 'birth_date', '')::date, true);

  for r in select jsonb_array_elements_text(coalesce(p -> 'global_roles', '[]'::jsonb)) loop
    insert into public.user_global_roles (user_id, role, granted_by) values (p_user_id, r, v.actor_id);
  end loop;

  if p ->> 'membership_role' is not null then
    insert into public.center_memberships (user_id, center_id, role)
    values (p_user_id, v.center_id, p ->> 'membership_role');
  end if;

  update private.admin_intents
     set status = 'succeeded', external_ref = p_user_id::text, completed_at = now(),
         result = jsonb_build_object('user_id', p_user_id)
   where id = p_intent;
  return jsonb_build_object('user_id', p_user_id);
end
$$;

-- إكمال بقية العمليات على الحسابات
create function private.finish_admin_intent(p_intent uuid, p_result jsonb default '{}'::jsonb) returns jsonb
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
    when 'users.reset_password' then
      update public.profiles set must_change_password = true where id = v_target;
    when 'users.change_username' then
      update public.profiles set username = v.payload ->> 'username' where id = v_target;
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

create function private.fail_admin_intent(p_intent uuid, p_error jsonb) returns void
language sql security definer
set search_path = ''
as $$
  update private.admin_intents
     set status = 'failed', error = p_error, completed_at = now()
   where id = p_intent and status = 'executing'
$$;

-- للمصالحة: نيات عالقة في التنفيذ
create function private.stuck_admin_intents(p_older_than interval default interval '5 minutes')
returns setof private.admin_intents
language sql stable security definer
set search_path = ''
as $$
  select * from private.admin_intents where status = 'executing' and claimed_at < now() - p_older_than
$$;

-- واجهات public: التفويض للمستخدم، والباقي لـ service_role فقط
create function public.authorize_admin_action(
  p_operation text, p_center uuid, p_payload jsonb, p_idempotency_key uuid
) returns jsonb
language sql security invoker
set search_path = ''
as $$ select private.authorize_admin_action(p_operation, p_center, p_payload, p_idempotency_key) $$;

create function public.admin_claim_intent(p_id uuid, p_actor uuid, p_payload jsonb) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.claim_admin_intent(p_id, p_actor, p_payload) $$;

create function public.admin_apply_user_create(p_intent uuid, p_user_id uuid) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.apply_user_create(p_intent, p_user_id) $$;

create function public.admin_finish_intent(p_intent uuid, p_result jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.finish_admin_intent(p_intent, p_result) $$;

create function public.admin_fail_intent(p_intent uuid, p_error jsonb) returns void
language sql security invoker set search_path = ''
as $$ select private.fail_admin_intent(p_intent, p_error) $$;

create function public.admin_stuck_intents() returns setof private.admin_intents
language sql stable security invoker set search_path = ''
as $$ select * from private.stuck_admin_intents() $$;

-- الامتيازات
revoke all on table private.admin_intents, private.counters from public, anon, authenticated;
revoke all on function
  private.user_rank(uuid), private.user_center_ids(uuid),
  private.admin_op_check(uuid, text, text, uuid, jsonb), private.payload_hash(jsonb),
  private.authorize_admin_action(text, uuid, jsonb, uuid), private.claim_admin_intent(uuid, uuid, jsonb),
  private.act_as(uuid), private.apply_user_create(uuid, uuid), private.finish_admin_intent(uuid, jsonb),
  private.fail_admin_intent(uuid, jsonb), private.stuck_admin_intents(interval),
  private.next_counter(text, int), private.raise_error(text, jsonb), private.stamp()
  from public, anon, authenticated;
revoke all on function
  public.authorize_admin_action(text, uuid, jsonb, uuid), public.admin_claim_intent(uuid, uuid, jsonb),
  public.admin_apply_user_create(uuid, uuid), public.admin_finish_intent(uuid, jsonb),
  public.admin_fail_intent(uuid, jsonb), public.admin_stuck_intents()
  from public, anon, authenticated;

-- authorize: يستدعيها المستخدم المصادَق (وتصل لدالة private عبر المنح أدناه)
grant execute on function private.authorize_admin_action(text, uuid, jsonb, uuid) to authenticated;
grant execute on function private.raise_error(text, jsonb) to authenticated;  -- تستدعيها دوال invoker
grant execute on function public.authorize_admin_action(text, uuid, jsonb, uuid) to authenticated;

-- بقية مسار التنفيذ: service_role فقط
grant execute on function
  private.claim_admin_intent(uuid, uuid, jsonb), private.apply_user_create(uuid, uuid),
  private.finish_admin_intent(uuid, jsonb), private.fail_admin_intent(uuid, jsonb),
  private.stuck_admin_intents(interval), private.payload_hash(jsonb), private.act_as(uuid),
  public.admin_claim_intent(uuid, uuid, jsonb), public.admin_apply_user_create(uuid, uuid),
  public.admin_finish_intent(uuid, jsonb), public.admin_fail_intent(uuid, jsonb),
  public.admin_stuck_intents()
  to service_role;
grant select, insert, update on private.admin_intents to service_role;
