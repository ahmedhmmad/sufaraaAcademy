-- دوال التطبيق بعد نقلها إلى private: الأغلفة تعمل، والصلاحيات كما كانت
begin;
select plan(9);
insert into public.profiles (id, full_name, username, account_kind, must_change_password) values
  ('a7500000-0000-0000-0000-000000000001', 'مدير', 'm175.admin', 'staff', false),
  ('a7500000-0000-0000-0000-000000000002', 'معلم', 'm175.teacher', 'staff', false);
insert into public.user_global_roles (user_id, role) values ('a7500000-0000-0000-0000-000000000001', 'admin');
insert into public.notifications (id, user_id, kind, title, link) values
  ('a7500000-0000-0000-0000-0000000000a1', 'a7500000-0000-0000-0000-000000000002', 'test', 'تنبيه', '/x');
create function pg_temp.login(p text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'a7500000-0000-0000-0000-00000000000' || p, 'aal', 'aal2', 'role', 'authenticated')::text, true) $$;

set local role anon;
select lives_ok('select public.mobile_policy()', 'الزائر يقرأ سياسة الإصدار');
select throws_ok('select public.mobile_health()', '42501', null, 'ولا يقرأ القياسات');
reset role;
set local role authenticated;
select pg_temp.login('1');
select lives_ok($$ select public.set_mobile_policy('1.5.6', '1.5.2', '', false, '', true) $$, 'المدير يضبط السياسة');
select is(public.mobile_policy() ->> 'latest_app_version', '1.5.6', 'وتُقرأ');
select lives_ok('select public.mobile_health()', 'ويقرأ القياسات');
select pg_temp.login('2');
select throws_ok($$ select public.set_mobile_policy('1.5.6', '1.5.2', '', false, '', true) $$, 'forbidden', 'والمعلم لا يضبطها');
select is(public.open_mobile_notification('a7500000-0000-0000-0000-0000000000a1') ->> 'link', '/x', 'ويفتح إشعاره');
select throws_ok('select * from public.admin_android_claim_v2(gen_random_uuid())', '42501', null, 'ولا يسحب طابور الإشعارات');
reset role;
set local role service_role;
select lives_ok($$ select * from public.admin_android_claim_v2(gen_random_uuid());
  select public.admin_android_finish(gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), 'sent', 'x') $$, 'والخادم يسحبه وينهيه');
select * from finish();
rollback;
