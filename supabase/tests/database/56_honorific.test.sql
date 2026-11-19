-- D127 (spec/45): «اللقب» قبل الاسم في الرسميات: يضبطه صاحبه أو الإدارة، ويُحفظ في المستند ولا يتغيّر بعد صدوره
begin;
select plan(10);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'أحمد محمد', 'emp.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'موظف آخر', 'emp.two', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select is(public.set_honorific('a0000000-0000-0000-0000-000000000002', 'د.') ->> 'honorific', 'د.', 'الموظف يضبط لقبه');
select throws_ok($$ select public.set_honorific('a0000000-0000-0000-0000-000000000003', 'الشيخ') $$, 'P0001', null, 'ولا يغيّر لقب غيره');
select throws_ok($$ select public.set_honorific('a0000000-0000-0000-0000-000000000002', 'لقب 2') $$, 'P0001', null, 'لا أرقام في اللقب');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(public.set_honorific('a0000000-0000-0000-0000-000000000003', 'الشيخ') ->> 'honorific', 'الشيخ', 'الإدارة تضبط لقب الموظف');
select is((select full_name from public.profiles where id = 'a0000000-0000-0000-0000-000000000002'), 'أحمد محمد', 'الاسم نفسه لا يتغيّر');

-- الكتاب يحفظ اللقب لحظة كتابته: من الملف، أو من خانة المحرّر
create temp table l as select (public.save_letter(null, 'circular', 'تعميم', null, null, null, '[{"t":"p","x":"نص"}]', null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000002","title":"المدير التنفيذي"},{"user_id":"a0000000-0000-0000-0000-000000000003","title":"المشرف","honorific":"فضيلة الشيخ"}]', null) ->> 'id')::uuid id;
reset role;
select is((select honorific from public.letter_signers where letter_id = (select id from l) and position = 1), 'د.', 'لقب الموقّع من ملفه');
select is((select honorific from public.letter_signers where letter_id = (select id from l) and position = 2), 'فضيلة الشيخ', 'أو لقب خاص بهذا الكتاب');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select lives_ok($$ select public.set_honorific('a0000000-0000-0000-0000-000000000002', null) $$, 'إزالة اللقب');
reset role;
select is((select honorific from public.letter_signers where letter_id = (select id from l) and position = 1), 'د.', 'ولا يتغيّر في الكتاب المحفوظ');

select ok(has_column_privilege('authenticated', 'public.profiles', 'honorific', 'select'), 'اللقب يُقرأ كالاسم (صفحة الموظف وبطاقة «لقبي»)');
select * from finish();
rollback;
