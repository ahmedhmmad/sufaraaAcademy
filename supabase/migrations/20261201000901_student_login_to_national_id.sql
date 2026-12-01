-- D238: تحويل اسم دخول طالب قائم إلى رقم هويته (المعلم أو من يملك كتابة الهوية)، بعد حفظ هويته غير المكررة.
-- مثل complete_student_identity لكن للطالب المكتمل (غير pending_identity): لا تغيير في كلمة المرور ولا في الإيقاف.
-- يُستدعى من الخادم بعد حفظ الهوية المشفرة (بصمتها فريدة) وتغيير بريد الدخول في Auth.

create function private.switch_student_login(p_actor uuid, p_person uuid, p_username text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_student uuid;
  v_old text;
begin
  select s.id into v_student from public.students s where s.profile_id = p_person and not s.pending_identity;
  if v_student is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'not_a_completed_student')); end if;
  if not private.national_id_can_write(p_actor, p_person) then perform private.raise_error('forbidden'); end if;
  if not exists (select 1 from public.profiles p where p.id = p_person and p.national_id_hash is not null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'national_id_missing'));
  end if;
  if p_username is null or p_username !~ '^[a-z0-9._]{4,30}$' or p_username like 'tmp.%' or p_username like 'tel.%' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('username')));
  end if;
  select username into v_old from public.profiles where id = p_person;
  perform private.act_as(p_actor);
  begin
    update public.profiles set username = p_username where id = p_person;
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'username_taken'));
  end;
  perform audit.log('student_login_to_national_id', 'profiles', p_person::text, null,
                    array['username'], jsonb_build_object('old_username', v_old));
  return jsonb_build_object('user_id', p_person, 'student_id', v_student, 'username', p_username, 'old_username', v_old);
end
$$;

revoke all on function private.switch_student_login(uuid, uuid, text) from public, anon, authenticated;
grant execute on function private.switch_student_login(uuid, uuid, text) to service_role;

create function public.admin_switch_student_login(p_actor uuid, p_person uuid, p_username text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.switch_student_login(p_actor, p_person, p_username) $$;
revoke all on function public.admin_switch_student_login(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.admin_switch_student_login(uuid, uuid, text) to service_role;
