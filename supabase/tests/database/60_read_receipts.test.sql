-- D131 (spec/48): الإرسال لأشخاص، وتتبّع القراءة (الفتح والمدة والوصول إلى الآخر)، والإقرار بالاطلاع، ومتابعة الإدارة
begin;
select plan(11);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'المشرف العام', 'gs.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'موظف أ', 'emp.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'موظف ب', 'emp.b', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin'), ('a0000000-0000-0000-0000-000000000002', 'general_supervisor');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
create temp table l as select (public.save_letter(null, 'circular', 'تعميم', null, null, null, '[{"t":"p","x":"نص"}]', null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000002","title":"المشرف العام"}]', null) ->> 'id')::uuid id;
select public.letter_begin_issue((select id from l));
select private.finalize_letter((select id from l), 'f0000000-0000-4000-8000-000000000003.pdf', 1000, repeat('a', 64), 'seal', 'k1', now(), '9 جمادى الآخرة 1448هـ');
select is((public.send_letter((select id from l), '{}'::uuid[], false, array['a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000004']::uuid[]) ->> 'sent')::int, 2, 'الإرسال لشخصين بأسمائهما');
select is((select count(*)::int from public.notifications where kind = 'letter' and link = '/correspondence/read/' || (select id from l)), 2, 'الإشعار يفتح صفحة الاطلاع');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select ok((public.letter_view_ping((select id from l), 0, false, 1) ->> 'read_complete_at') is null, 'الفتح يُسجَّل ولم يقرأ بعد');
select ok((public.letter_view_ping((select id from l), 99, false, 1) ->> 'read_complete_at') is null, 'المدة وحدها لا تكفي دون الوصول إلى الآخر');
select is((public.letter_view_ping((select id from l), 5, true, 1) ->> 'view_seconds')::int, 35, 'كل نبضة لا تتجاوز 30 ثانية');
select ok((public.my_letter_receipt((select id from l)) ->> 'read_complete_at') is not null, 'قرأه: مدة كافية ووصل إلى آخره');
select throws_ok($$ select public.letter_receipts((select id from l)) $$, 'P0001', null, 'المستلم لا يرى حالة غيره');
select lives_ok($$ select public.acknowledge_letter((select id from l)) $$, 'الإقرار بالاطلاع');

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select throws_ok($$ select public.acknowledge_letter((select id from l)) $$, 'P0001', null, 'لا يُقرّ إلا المستلم');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select lives_ok($$ select public.acknowledge_letter((select id from l)) $$, 'المستلم الثاني يُقرّ');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is((select count(*)::int from jsonb_array_elements(public.letter_receipts((select id from l))) r where r ->> 'acknowledged_at' is not null), 2, 'الإدارة ترى الإقرارين');

select * from finish();
rollback;
