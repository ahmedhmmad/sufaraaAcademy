-- D175 (spec/72): فحص تحويل المعلم قبل Auth بلا كتابة، وحذف set_student_details (لا مسار لبيانات الطالب خارج حارس D174).
begin;
select plan(10);

create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, gender, phone, national_id_hash) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null, null, null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف عام', 'gs.one', 'staff', null, null, null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null, null, null),
  ('a0000000-0000-0000-0000-000000000005', 'معلم 2', '400000002', 'staff', null, null, repeat('f', 64));
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

-- ======================= (1) فحص التحويل =======================
set local role authenticated;
select is(pg_temp.err($$select public.admin_check_teacher_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003',
  '400000001', 'v1:x:y:z', '0001', repeat('e', 64))$$), 'permission denied for function admin_check_teacher_login', 'الفحص لدور الخدمة وحده');
reset role;

set local role service_role;
select is(pg_temp.err($$select public.admin_check_teacher_login('a0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003',
  '400000001', 'v1:x:y:z', '0001', repeat('e', 64))$$), 'forbidden|actor_not_admin', 'المنفّذ بلا دور المدير يُرفض في الفحص (قبل أي تغيير في Auth)');
select is(pg_temp.err($$select public.admin_check_teacher_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003',
  '400000002', 'v1:x:y:z', '0002', repeat('e', 64))$$), 'conflict|username_taken', 'الاسم المحجوز يُرفض في الفحص');
select is(pg_temp.err($$select public.admin_check_teacher_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003',
  '400000001', 'v1:x:y:z', '0001', repeat('f', 64))$$), 'conflict|national_id_taken', 'والبصمة المحجوزة كذلك');
select is(pg_temp.err($$select public.admin_check_teacher_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003',
  '400000001', 'v1:x:y:z', '0001', repeat('e', 64))$$), 'no_error', 'الصف السليم يمر');
reset role;
select is((select username::text from public.profiles where id = 'a0000000-0000-0000-0000-000000000003'), 'teacher.one', 'والفحص لا يكتب شيئاً');

-- والتطبيق يعيد الفحص نفسه
set local role service_role;
select is(pg_temp.err($$select public.admin_apply_teacher_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003',
  '400000001', 'v1:x:y:z', '0001', repeat('f', 64))$$), 'conflict|national_id_taken', 'التطبيق يرفض ما يرفضه الفحص');
select is(public.admin_apply_teacher_login('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003',
  '400000001', 'v1:x:y:z', '0001', repeat('e', 64)) ->> 'username', '400000001', 'ويطبّق الصف السليم');
reset role;

-- ======================= (2) لا مسار قديم لبيانات الطالب =======================
select hasnt_function('public', 'set_student_details', 'set_student_details محذوفة من الواجهة العامة');
select hasnt_function('private', 'set_student_details', 'ومن الداخلية');

select * from finish();
rollback;
