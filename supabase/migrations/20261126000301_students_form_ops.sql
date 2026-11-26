-- D183 (spec/76): تشغيلة المشغّل لاستيراد ملف «بيانات الطلاب» وتحويل دخول الطلاب إلى رقم الهوية (يمدّ D170 إلى الطلاب القائمين).
-- تُستدعى من سكربت على الخادم بدور الخدمة وحده (scripts/students-form-ops.mjs)، ولا تُمنح لـ authenticated:
-- التشفير والبصمة ومفتاحهما في Node (D29/D82)، وإنشاء حساب Auth في GoTrue.
-- المنفّذ مدير عام (admin أو academy_director)، ويُدوَّن في التدقيق.

create function private.assert_ops_actor(p_actor uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.user_global_roles g join public.profiles p on p.id = g.user_id
                  where g.user_id = p_actor and g.role in ('admin', 'academy_director') and p.active) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'actor_not_admin'));
  end if;
end
$$;

-- الاستيراد (التخطيط أو التطبيق) بصفة المنفّذ: الصلاحيات نفسها التي تفحصها students_form_run
create function private.ops_students_form_run(p_actor uuid, p_rows jsonb, p_apply boolean, p_file_sha256 text, p_file_name text, p_total int)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.assert_ops_actor(p_actor);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_actor, 'aal', 'aal2', 'role', 'authenticated')::text, true);
  return private.students_form_run(p_rows, p_apply, p_file_sha256, p_file_name, p_total);
end
$$;

-- إنشاء حساب طالب بعد إنشاء مستخدم Auth (كما يفعل users.create للطالب: profile + صف students، وإلزام تغيير الكلمة)
create function private.ops_create_student(p_actor uuid, p_user uuid, p_center uuid, p_full_name text, p_username text, p_gender text, p_birth date)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_student uuid;
begin
  perform private.assert_ops_actor(p_actor);
  if p_username is null or p_username !~ '^[a-z0-9._]{4,30}$' or p_username like 'tel.%' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('username')));
  end if;
  if not exists (select 1 from public.centers c where c.id = p_center and c.active) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('center')));
  end if;
  -- D118: لا طالب مكرر في المركز
  if private.find_duplicate_student(p_center, p_full_name, p_birth) is not null then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'duplicate_student'));
  end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_actor, 'aal', 'aal2', 'role', 'authenticated')::text, true);
  insert into public.profiles (id, full_name, account_kind, username, gender, birth_date, must_change_password)
  values (p_user, btrim(p_full_name), 'student', p_username, nullif(p_gender, ''), p_birth, true);
  insert into public.students (profile_id, home_center_id) values (p_user, p_center) returning id into v_student;
  perform audit.log('student_created_by_import', 'students', v_student::text, p_center, null, '{}'::jsonb);
  return v_student;
end
$$;

-- تحويل اسم دخول طالب قائم إلى رقم هويته المحفوظ (يجب أن تطابق بصمة الرقم المحفوظ بصمةَ الملف)
create function private.ops_apply_student_login(p_actor uuid, p_user uuid, p_username text, p_hash text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_old text;
begin
  perform private.assert_ops_actor(p_actor);
  if not exists (select 1 from public.profiles p join public.students s on s.profile_id = p.id
                  where p.id = p_user and p.active and p.account_kind = 'student' and p.national_id_hash = p_hash) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'not_matching_student'));
  end if;
  if p_username is null or p_username !~ '^[0-9]{9}$|^[0-9]{14}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('username')));
  end if;
  select username into v_old from public.profiles where id = p_user;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_actor, 'aal', 'aal2', 'role', 'authenticated')::text, true);
  begin
    update public.profiles set username = p_username where id = p_user;
  exception when unique_violation then
    perform private.raise_error('conflict', jsonb_build_object('reason', 'username_taken'));
  end;
  perform audit.log('student_login_from_national_id', 'profiles', p_user::text, null, array['username'], jsonb_build_object('old_username', v_old));
  return jsonb_build_object('user_id', p_user, 'username', p_username, 'old_username', v_old);
end
$$;

-- المرشحون للتحويل: طلاب نشطون بهوية محفوظة، مع ما يحجز اسم الدخول المطلوب
create function private.ops_student_login_candidates(p_hashes text[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'username', p.username, 'hash', p.national_id_hash, 'full_name', p.full_name)), '[]')
    from public.profiles p join public.students s on s.profile_id = p.id
   where p.active and p.account_kind = 'student' and p.national_id_hash = any (p_hashes)
$$;

create function public.admin_ops_students_form_run(p_actor uuid, p_rows jsonb, p_apply boolean, p_file_sha256 text, p_file_name text, p_total int)
returns jsonb language sql volatile security invoker set search_path = '' as $$ select private.ops_students_form_run(p_actor, p_rows, p_apply, p_file_sha256, p_file_name, p_total) $$;
create function public.admin_ops_create_student(p_actor uuid, p_user uuid, p_center uuid, p_full_name text, p_username text, p_gender text, p_birth date)
returns uuid language sql volatile security invoker set search_path = '' as $$ select private.ops_create_student(p_actor, p_user, p_center, p_full_name, p_username, p_gender, p_birth) $$;
create function public.admin_ops_apply_student_login(p_actor uuid, p_user uuid, p_username text, p_hash text)
returns jsonb language sql volatile security invoker set search_path = '' as $$ select private.ops_apply_student_login(p_actor, p_user, p_username, p_hash) $$;
create function public.admin_ops_student_login_candidates(p_hashes text[])
returns jsonb language sql stable security invoker set search_path = '' as $$ select private.ops_student_login_candidates(p_hashes) $$;

revoke all on function private.assert_ops_actor(uuid), private.ops_students_form_run(uuid, jsonb, boolean, text, text, int),
  private.ops_create_student(uuid, uuid, uuid, text, text, text, date), private.ops_apply_student_login(uuid, uuid, text, text),
  private.ops_student_login_candidates(text[]),
  public.admin_ops_students_form_run(uuid, jsonb, boolean, text, text, int), public.admin_ops_create_student(uuid, uuid, uuid, text, text, text, date),
  public.admin_ops_apply_student_login(uuid, uuid, text, text), public.admin_ops_student_login_candidates(text[])
  from public, anon, authenticated;
grant execute on function private.assert_ops_actor(uuid), private.ops_students_form_run(uuid, jsonb, boolean, text, text, int),
  private.ops_create_student(uuid, uuid, uuid, text, text, text, date), private.ops_apply_student_login(uuid, uuid, text, text),
  private.ops_student_login_candidates(text[]),
  public.admin_ops_students_form_run(uuid, jsonb, boolean, text, text, int), public.admin_ops_create_student(uuid, uuid, uuid, text, text, text, date),
  public.admin_ops_apply_student_login(uuid, uuid, text, text), public.admin_ops_student_login_candidates(text[])
  to service_role;
