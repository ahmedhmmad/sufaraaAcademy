-- D175 (spec/72، مراجعة خارجية 2026-11-25، الملاحظتان 3 و4):
-- (1) تحويل دخول المعلم (D170): فحص كامل في القاعدة قبل أن يغيّر المسار بريد Auth وكلمته، فلا تتغير الكلمة لصف سترفضه القاعدة.
--     الفحص نفسه يجري ثانيةً داخل التطبيق (لا ثقة بالفحص المسبق وحده).
-- (2) حذف set_student_details: آخر مسار لكتابة بيانات الطالب لا يمر بحارس التقرير المعتمد (D174) ولا يدقّقه.
--     لا يستدعيها الويب (نماذجها ميتة) ولا التطبيق؛ والبديل save_student (D173). بند D173-م (1).

-- ---------------------------------------------------------------- (1) فحص تحويل المعلم
create function private.check_teacher_login(p_actor uuid, p_user uuid, p_username text, p_token text, p_last4 text, p_hash text)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.user_global_roles g where g.user_id = p_actor and g.role in ('admin', 'academy_director')) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'actor_not_admin'));
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user and p.active and p.account_kind = 'staff')
     or not exists (select 1 from public.center_memberships m where m.user_id = p_user and m.role = 'teacher' and m.active) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'not_an_active_teacher'));
  end if;
  -- الإدارة مستثناة (D170)
  if exists (select 1 from public.user_global_roles g where g.user_id = p_user) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'has_global_role'));
  end if;
  if p_username is null or p_username !~ '^[a-z0-9._]{4,30}$' or p_username like 'tel.%' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('username')));
  end if;
  if p_token is null or p_token !~ '^v1:' or p_last4 !~ '^[0-9A-Z]{1,4}$' or p_hash !~ '^[0-9a-f]{64}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('national_id')));
  end if;
  if exists (select 1 from public.profiles p where p.username = p_username and p.id <> p_user) then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'username_taken'));
  end if;
  if exists (select 1 from public.profiles p where p.account_kind = 'staff' and p.national_id_hash = p_hash and p.id <> p_user) then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'national_id_taken'));
  end if;
end
$$;

create or replace function private.apply_teacher_login(p_actor uuid, p_user uuid, p_username text, p_token text, p_last4 text, p_hash text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_old text;
begin
  perform private.check_teacher_login(p_actor, p_user, p_username, p_token, p_last4, p_hash);
  select username into v_old from public.profiles where id = p_user for update;
  perform private.act_as(p_actor);
  begin
    update public.profiles
       set username = p_username, must_change_password = true,
           national_id_enc = convert_to(p_token, 'UTF8'), national_id_last4 = p_last4, national_id_hash = p_hash
     where id = p_user;
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason',
      case when exists (select 1 from public.profiles p where p.username = p_username and p.id <> p_user) then 'username_taken' else 'national_id_taken' end));
  end;
  perform audit.log('teacher_login_from_national_id', 'profiles', p_user::text, null,
                    array['username', 'must_change_password', 'national_id_enc'], jsonb_build_object('old_username', v_old));
  return jsonb_build_object('user_id', p_user, 'username', p_username);
end
$$;

create function public.admin_check_teacher_login(p_actor uuid, p_user uuid, p_username text, p_token text, p_last4 text, p_hash text) returns void
language sql stable security invoker set search_path = '' as $$ select private.check_teacher_login(p_actor, p_user, p_username, p_token, p_last4, p_hash) $$;

revoke all on function private.check_teacher_login(uuid, uuid, text, text, text, text),
  public.admin_check_teacher_login(uuid, uuid, text, text, text, text) from public, anon, authenticated;
grant execute on function private.check_teacher_login(uuid, uuid, text, text, text, text),
  public.admin_check_teacher_login(uuid, uuid, text, text, text, text) to service_role;

-- ---------------------------------------------------------------- (2) حذف set_student_details
drop function public.set_student_details(uuid, text, date, text, text, text, text, integer, text, numeric, date, text[]);
drop function private.set_student_details(uuid, text, date, text, text, text, text, integer, text, numeric, date, text[]);
