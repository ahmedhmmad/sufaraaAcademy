-- AC-1.11: حماية الجداول والدوال. الاستثناء الوحيد للزائر هو قراءة الكتالوج المنشور.
begin;
select plan(9);

select is(
  (select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname in ('public', 'ref') and c.relkind in ('r', 'p') and not c.relrowsecurity),
  0, 'كل جدول في public و ref عليه RLS');

select is(
  (select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname in ('public', 'ref') and c.relkind in ('r', 'p') and not c.relforcerowsecurity),
  0, 'وعلى كل جدول FORCE RLS');

select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.prosecdef),
  0, 'لا دالة SECURITY DEFINER في public');

select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('public', 'private', 'audit') and p.prosecdef
     and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')),
  0, 'كل دالة SECURITY DEFINER لها search_path ثابت');

select is(
  (select count(*)::int from information_schema.role_table_grants
   where grantee = 'anon' and table_schema in ('public', 'private', 'audit', 'ref')),
  0, 'anon بلا أي امتياز على الجداول');

select set_eq(
  $$select p.oid::regprocedure
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private', 'audit') and has_function_privilege('anon', p.oid, 'execute')$$,
  $$values ('private.learning_catalog()'::regprocedure), ('public.learning_catalog()'::regprocedure),
    ('public.pre_request()'::regprocedure),
    -- إصدار التطبيق ورسالة الصيانة: يقرؤهما التطبيق قبل الدخول
    ('private.mobile_policy()'::regprocedure), ('public.mobile_policy()'::regprocedure)$$,
  'صلاحية التنفيذ للزائر تقتصر على الكتالوج المنشور وسياسة إصدار التطبيق وغلافيهما وفحص ما قبل الطلب');

select ok(not has_schema_privilege('anon', 'private', 'usage'),
  'لا يستطيع الزائر الوصول مباشرة إلى مخطط private');

select is(
  (select count(*)::int from information_schema.role_table_grants
   where grantee = 'authenticated' and table_schema in ('private', 'audit')),
  0, 'authenticated بلا امتياز على جداول private و audit');

select is(
  (select count(*)::int from information_schema.role_table_grants
   where grantee = 'authenticated' and table_schema = 'public'
     and privilege_type in ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE')),
  0, 'authenticated لا يكتب مباشرة على أي جدول (الكتابة عبر RPC)');

select * from finish();
rollback;
