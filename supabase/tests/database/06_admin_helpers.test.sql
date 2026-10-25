-- دوال service_role المساعدة: مسح علم كلمة المرور، وإلغاء الجلسات (مسار /api/v1/me/password وتعطيل الحسابات)
begin;
select plan(7);

insert into public.profiles (id, full_name, username, account_kind, must_change_password) values
  ('a0000000-0000-0000-0000-000000000001', 'طالب', 'student.one', 'student', true);

-- authenticated لا ينفذ هذه الدوال (لا يستطيع مسح العلم دون تغيير الكلمة فعلاً)
set local role authenticated;
select throws_ok($$select public.admin_clear_must_change_password('a0000000-0000-0000-0000-000000000001')$$,
  '42501', null, 'authenticated لا يمسح علم الإجبار');
select throws_ok($$select public.admin_revoke_sessions('a0000000-0000-0000-0000-000000000001')$$,
  '42501', null, 'authenticated لا يلغي الجلسات');
reset role;

set local role anon;
select throws_ok($$select public.admin_clear_must_change_password('a0000000-0000-0000-0000-000000000001')$$,
  '42501', null, 'anon لا يمسح علم الإجبار');
reset role;

-- service_role ينفذ
set local role service_role;
select lives_ok($$select public.admin_clear_must_change_password('a0000000-0000-0000-0000-000000000001')$$,
  'service_role يمسح العلم');
select lives_ok($$select public.admin_revoke_sessions('a0000000-0000-0000-0000-000000000001')$$,
  'service_role يلغي الجلسات (لا يفشل حتى بلا جدول auth.sessions)');
reset role;

select is((select must_change_password from public.profiles where id = 'a0000000-0000-0000-0000-000000000001'),
  false, 'العلم مُسح');
select ok(exists (
  select 1 from audit.audit_log
  where entity_type = 'profiles' and actor_id = 'a0000000-0000-0000-0000-000000000001'
    and 'must_change_password' = any(changed_fields)), 'التدقيق باسم صاحب الحساب');

select * from finish();
rollback;
