-- D126 (spec/44): «توقيعي»: يرفعه صاحبه، ولا يقرؤه أحد غيره ولا المدير، والإيقاف الطارئ، والاستعمال بعد الاعتماد فقط
begin;
select plan(14);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'المشرف العام', 'gs.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'موظف', 'emp.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000009', 'طالب', 'stu.one', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin'), ('a0000000-0000-0000-0000-000000000002', 'general_supervisor');

-- خادم التطبيق يحفظ توقيع صاحب الجلسة
select is(private.set_user_signature('a0000000-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111.png'), null, 'حفظ توقيع الموظف');
select throws_ok($$ select private.set_user_signature('a0000000-0000-0000-0000-000000000009', '22222222-2222-2222-2222-222222222222.png') $$, 'P0001', null, 'لا توقيع لغير الموظف');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002' and kind = 'signature'), 1, 'صاحبه يُبلَّغ بالتغيير');

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select is((public.my_signature() ->> 'has')::boolean, true, 'صاحبه يرى أن له توقيعاً');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select throws_ok($$ select count(*) from public.user_signatures $$, '42501', null, 'المدير لا يقرأ جدول التواقيع');
select throws_ok($$ select public.admin_signature_key_for_owner('a0000000-0000-0000-0000-000000000002') $$, '42501', null, 'ولا دالة المفتاح');
select throws_ok($$ select public.admin_set_user_signature('a0000000-0000-0000-0000-000000000002', null) $$, '42501', null, 'ولا يغيّر توقيع غيره');
select ok(public.signatures_overview()::text not like '%11111111%', 'قائمة الإدارة بلا مفتاح الصورة');
select is((public.my_signature() ->> 'has')::boolean, false, 'المدير لا يرى إلا توقيعه هو');

-- قائمة موقّعي الشهادات: المفتاح مرآة لا تُكتب يدوياً
reset role;
insert into public.signatories (user_id, title, signature_key) values ('a0000000-0000-0000-0000-000000000003', 'موظف', '33333333-3333-3333-3333-333333333333.png');
select is((select signature_key from public.signatories where user_id = 'a0000000-0000-0000-0000-000000000003'), null, 'لا يُفرض مفتاح على الموقّع من خارج «توقيعي»');
insert into public.signatories (user_id, title) values ('a0000000-0000-0000-0000-000000000002', 'المشرف العام');
select is((select signature_key from public.signatories where user_id = 'a0000000-0000-0000-0000-000000000002'), '11111111-1111-1111-1111-111111111111.png', 'والموقّع يأخذ توقيع صاحبه');

-- الإيقاف الطارئ من الإدارة
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select throws_ok($$ select public.disable_signature('a0000000-0000-0000-0000-000000000002', 'اشتباه') $$, 'P0001', null, 'غير الإدارة لا يوقف');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select lives_ok($$ select public.disable_signature('a0000000-0000-0000-0000-000000000002', 'ترك العمل') $$, 'الإدارة توقف دون رؤيته');
reset role;
select ok(private.signature_key_of('a0000000-0000-0000-0000-000000000002') is null
  and (select signature_key from public.signatories where user_id = 'a0000000-0000-0000-0000-000000000002') is null, 'الموقوف لا يُستعمل في الكتب ولا الشهادات');

select * from finish();
rollback;
