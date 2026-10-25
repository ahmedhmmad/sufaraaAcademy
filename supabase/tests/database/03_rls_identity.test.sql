-- عزل المراكز والكتابة المباشرة وإخفاء الأعمدة، عبر دور authenticated الفعلي (AC-1.1، AC-2.1)
begin;
select plan(17);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP');
insert into public.profiles (id, full_name, username, account_kind, national_id_last4) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000002', 'معلم أ', 'teacher.a', 'staff', '1234'),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف أ', 'sup.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000004', 'معلم ب', 'teacher.b', 'staff', null),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff', null),
  ('a0000000-0000-0000-0000-000000000006', 'معطل', 'inactive.u', 'staff', null);
update public.profiles set active = false where id = 'a0000000-0000-0000-0000-000000000006';
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000006', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');
insert into public.user_permission_grants (user_id, permission, center_id, granted_by, reason) values
  ('a0000000-0000-0000-0000-000000000004', 'certificates.grant:hifz',
   'c0000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000001', 'منحة اختبار');

-- مشرف مركز أ
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;

select results_eq($$select code from public.centers order by code$$, $$values ('CA')$$,
  'مشرف أ يرى مركزه فقط');
select results_eq($$select count(*)::int from public.center_memberships where center_id = 'c0000000-0000-0000-0000-00000000000b'$$,
  $$values (0)$$, 'لا يرى عضويات مركز ب');
select results_eq($$select count(*)::int from public.center_memberships where center_id = 'c0000000-0000-0000-0000-00000000000a'$$,
  $$values (2)$$, 'يرى عضويات مركزه');
select results_eq($$select username::text from public.profiles order by username$$,
  $$values ('sup.a'), ('teacher.a')$$, 'يرى ملفات طاقم مركزه فقط');
select results_eq($$select count(*)::int from public.user_permission_grants$$, $$values (0)$$,
  'لا يرى منح الآخرين');
select throws_ok($$insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher')$$,
  '42501', null, 'الكتابة المباشرة على العضويات مرفوضة');
select throws_ok($$update public.profiles set full_name = 'x' where id = 'a0000000-0000-0000-0000-000000000003'$$,
  '42501', null, 'تعديل الملف مباشرة مرفوض');
select throws_ok($$select national_id_enc from public.profiles$$, '42501', null,
  'عمود الهوية المشفر محجوب');
select throws_ok($$select count(*) from audit.audit_log$$, '42501', null, 'سجل التدقيق غير مقروء');
select throws_ok($$select count(*) from private.admin_intents$$, '42501', null, 'جدول النيات غير مقروء');

-- معلم أ: لا يرى زملاءه (لا يملك staff.read)
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select results_eq($$select username::text from public.profiles$$, $$values ('teacher.a')$$,
  'المعلم يرى ملفه فقط');
select results_eq($$select code from public.centers$$, $$values ('CA')$$, 'المعلم يرى مركزه فقط');

-- مدير (aal1): يقرأ كل المراكز لأن centers.read غير حساسة
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
set local role authenticated;
select results_eq($$select count(*)::int from public.centers
  where id in ('c0000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000b')$$,
  $$values (2)$$, 'المدير يرى المراكز كلها');

-- حساب معطل: لا يرى شيئاً
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000006', 'aal2');
set local role authenticated;
select results_eq($$select count(*)::int from public.centers$$, $$values (0)$$,
  'الحساب المعطل لا يرى شيئاً (AC SEC-26)');
select results_eq($$select count(*)::int from public.profiles$$, $$values (0)$$,
  'ولا حتى ملفه');

-- anon
reset role;
set local role anon;
select throws_ok($$select count(*) from public.centers$$, '42501', null, 'anon محروم من الجداول');
select throws_ok($$select public.me()$$, '42501', null, 'anon محروم من me()');

select * from finish();
rollback;
