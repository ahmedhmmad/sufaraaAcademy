-- رموز التفويض أحادية الاستخدام (AC-1.4 إلى AC-1.6، SEC-5 إلى SEC-8)
begin;
select plan(25);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency, settings) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', '{"allow_supervisor_manage": true}'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', '{}');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'سكرتير', 'secretary.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم أ', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'طالب', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000006', 'مدير ثانٍ', 'admin.two', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'secretary'),
  ('a0000000-0000-0000-0000-000000000006', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

-- حمولات
create function pg_temp.teacher_payload(p_user text) returns jsonb language sql as $$
  select jsonb_build_object('kind', 'staff', 'full_name', 'معلم جديد', 'username', p_user,
                            'membership_role', 'teacher')
$$;

-- 1) D77: المدير بلا MFA (aal1) يُفوَّض: المصادقة الثنائية اختيارية ولا تشترطها العمليات الإدارية
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal1');
set local role authenticated;
select is(public.authorize_admin_action('users.create',
  'c0000000-0000-0000-0000-00000000000a', pg_temp.teacher_payload('t.new0'),
  '10000000-0000-0000-0000-000000000001') ->> 'status', 'authorized', 'D77: المدير بلا MFA يُفوَّض');

-- 2) المدير بـ aal2: ينجح، وتكرار نفس المفتاح يرجع نفس النية
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
create temp table r_first as select public.authorize_admin_action('users.create',
  'c0000000-0000-0000-0000-00000000000a', pg_temp.teacher_payload('t.new1'),
  '10000000-0000-0000-0000-000000000002') as j;
create temp table r_second as select public.authorize_admin_action('users.create',
  'c0000000-0000-0000-0000-00000000000a', pg_temp.teacher_payload('t.new1'),
  '10000000-0000-0000-0000-000000000002') as j;
select is((select j ->> 'status' from r_first), 'authorized', 'المدير بـ aal2: التفويض ينجح');
select is((select j ->> 'intent_id' from r_second), (select j ->> 'intent_id' from r_first),
  'نفس المفتاح والبيانات: نفس النية (AC-1.4)');
select throws_ok($$select public.authorize_admin_action('users.create',
  'c0000000-0000-0000-0000-00000000000a', pg_temp.teacher_payload('t.other'),
  '10000000-0000-0000-0000-000000000002')$$, 'P0001', 'idempotency_key_reused',
  'نفس المفتاح بيانات مختلفة (AC-1.5)');
select throws_ok($$select public.authorize_admin_action('users.create',
  'c0000000-0000-0000-0000-00000000000a', jsonb_build_object('kind', 'staff', 'full_name', 'خطأ',
  'username', 'x.y.z1', 'membership_role', 'center_supervisor', 'global_roles', '["ghost"]'::jsonb),
  '10000000-0000-0000-0000-000000000003')$$, 'P0001', 'validation_failed', 'دور عام غير معروف: رفض تحقق');
select throws_ok($$select public.authorize_admin_action('users.create',
  'c0000000-0000-0000-0000-00000000000a', jsonb_build_object('kind', 'staff', 'full_name', 'خطأ',
  'username', 'x.y.z2', 'membership_role', 'teacher', 'global_roles', 'admin'),
  '10000000-0000-0000-0000-00000000000e')$$, 'P0001', 'validation_failed', 'global_roles ليست مصفوفة: رفض تحقق نظيف');

-- 3) السكرتير لا يمنح أدواراً عامة (SEC-8)
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002', 'aal2');
set local role authenticated;
select lives_ok($$select public.authorize_admin_action('users.create', null,
  jsonb_build_object('kind', 'staff', 'full_name', 'مدير جديد', 'email', 'x@example.org',
  'global_roles', '["admin"]'::jsonb), '10000000-0000-0000-0000-000000000004')$$,
  'D87: السكرتير بصلاحيات المدير، فيمنح الأدوار العامة');
select is((public.authorize_admin_action('users.create', 'c0000000-0000-0000-0000-00000000000b',
  pg_temp.teacher_payload('t.sec1'), '10000000-0000-0000-0000-000000000005')) ->> 'status',
  'authorized', 'السكرتير ينشئ معلماً في أي مركز');

-- 4) مشرف مركز أ (D101: يدير مركزه بلا إعداد، ولا شيء في مركز ب)
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003', 'aal1');
set local role authenticated;
select is((public.authorize_admin_action('users.create', 'c0000000-0000-0000-0000-00000000000a',
  pg_temp.teacher_payload('t.sup1'), '10000000-0000-0000-0000-000000000006')) ->> 'status',
  'authorized', 'مشرف أ ينشئ معلماً في مركزه');
select throws_ok($$select public.authorize_admin_action('users.create',
  'c0000000-0000-0000-0000-00000000000b', pg_temp.teacher_payload('t.sup2'),
  '10000000-0000-0000-0000-000000000007')$$, 'P0001', 'forbidden', 'مشرف أ لا ينشئ في مركز ب');
select throws_ok($$select public.authorize_admin_action('users.create',
  'c0000000-0000-0000-0000-00000000000a', jsonb_build_object('kind', 'staff', 'full_name', 'مشرف جديد',
  'username', 'new.sup', 'membership_role', 'center_supervisor'),
  '10000000-0000-0000-0000-000000000008')$$, 'P0001', 'forbidden', 'مشرف المركز لا يعيّن مشرفين');
select throws_ok($$select public.authorize_admin_action('users.disable', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000002'),
  '10000000-0000-0000-0000-000000000009')$$, 'P0001', 'forbidden', 'لا يعطّل من رتبته أعلى (السكرتير)');
select throws_ok($$select public.authorize_admin_action('users.disable', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000003'),
  '10000000-0000-0000-0000-00000000000a')$$, 'P0001', 'forbidden', 'لا يعطّل نفسه');

-- 5) الحجز الذري (بصفة service_role)
reset role;
select is((private.claim_admin_intent(
  (select id from private.admin_intents where idempotency_key = '10000000-0000-0000-0000-000000000006'),
  'a0000000-0000-0000-0000-000000000003', pg_temp.teacher_payload('t.sup1'))) ->> 'claimed',
  'true', 'الحجز الأول ينجح');
select is((private.claim_admin_intent(
  (select id from private.admin_intents where idempotency_key = '10000000-0000-0000-0000-000000000006'),
  'a0000000-0000-0000-0000-000000000003', pg_temp.teacher_payload('t.sup1'))) ->> 'reason',
  'already_executing', 'الحجز الثاني لنفس الرمز مرفوض');
select is((private.claim_admin_intent(
  (select id from private.admin_intents where idempotency_key = '10000000-0000-0000-0000-000000000005'),
  'a0000000-0000-0000-0000-000000000002', pg_temp.teacher_payload('t.TAMPERED'))) ->> 'reason',
  'mismatch', 'تعديل البيانات بعد التفويض يُرفض');
select is((private.claim_admin_intent(
  (select id from private.admin_intents where idempotency_key = '10000000-0000-0000-0000-000000000005'),
  'a0000000-0000-0000-0000-000000000004', pg_temp.teacher_payload('t.sec1'))) ->> 'reason',
  'mismatch', 'فاعل آخر لا يحجز رمز غيره');

-- 6) سحب الصلاحية بين التفويض والحجز (AC-1.6): إنهاء إشراف المشرف على مركز أ
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003', 'aal1');
set local role authenticated;
select public.authorize_admin_action('users.create', 'c0000000-0000-0000-0000-00000000000a',
  pg_temp.teacher_payload('t.sup3'), '10000000-0000-0000-0000-00000000000b');
reset role;
update public.center_memberships set active = false, valid_to = current_date where user_id = 'a0000000-0000-0000-0000-000000000003' and center_id = 'c0000000-0000-0000-0000-00000000000a' and role = 'center_supervisor';
select is((private.claim_admin_intent(
  (select id from private.admin_intents where idempotency_key = '10000000-0000-0000-0000-00000000000b'),
  'a0000000-0000-0000-0000-000000000003', pg_temp.teacher_payload('t.sup3'))) ->> 'reason',
  'forbidden', 'سحب الصلاحية قبل الحجز يمنع التنفيذ');
select is((select status from private.admin_intents where idempotency_key = '10000000-0000-0000-0000-00000000000b'),
  'failed', 'والنية تُختم failed');

-- 7) انتهاء الصلاحية الزمنية
update public.center_memberships set active = true, valid_to = null where user_id = 'a0000000-0000-0000-0000-000000000003' and center_id = 'c0000000-0000-0000-0000-00000000000a' and role = 'center_supervisor';
select pg_temp.login('a0000000-0000-0000-0000-000000000003', 'aal1');
set local role authenticated;
select public.authorize_admin_action('users.create', 'c0000000-0000-0000-0000-00000000000a',
  pg_temp.teacher_payload('t.sup4'), '10000000-0000-0000-0000-00000000000c');
reset role;
update private.admin_intents set expires_at = now() - interval '1 second'
  where idempotency_key = '10000000-0000-0000-0000-00000000000c';
select is((private.claim_admin_intent(
  (select id from private.admin_intents where idempotency_key = '10000000-0000-0000-0000-00000000000c'),
  'a0000000-0000-0000-0000-000000000003', pg_temp.teacher_payload('t.sup4'))) ->> 'reason',
  'expired', 'الرمز المنتهي لا يُحجز');

-- 8) إكمال إنشاء حساب: profile وعضوية ومنشئ وتدقيق في معاملة واحدة
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select public.authorize_admin_action('users.create', 'c0000000-0000-0000-0000-00000000000a',
  pg_temp.teacher_payload('t.done'), '10000000-0000-0000-0000-00000000000d');
reset role;
select private.claim_admin_intent(
  (select id from private.admin_intents where idempotency_key = '10000000-0000-0000-0000-00000000000d'),
  'a0000000-0000-0000-0000-000000000001', pg_temp.teacher_payload('t.done'));
select private.apply_user_create(
  (select id from private.admin_intents where idempotency_key = '10000000-0000-0000-0000-00000000000d'),
  'b0000000-0000-0000-0000-000000000001');
select ok(exists (select 1 from public.profiles where id = 'b0000000-0000-0000-0000-000000000001'
  and created_by = 'a0000000-0000-0000-0000-000000000001' and must_change_password),
  'الـ profile أُنشئ باسم المنفِّذ مع إجبار تغيير كلمة المرور');
select ok(exists (select 1 from public.center_memberships where user_id = 'b0000000-0000-0000-0000-000000000001'
  and center_id = 'c0000000-0000-0000-0000-00000000000a' and role = 'teacher'), 'والعضوية أُنشئت');
select ok(exists (select 1 from audit.audit_log where entity_type = 'profiles'
  and actor_id = 'a0000000-0000-0000-0000-000000000001'), 'التدقيق باسم المنفِّذ');
-- إعادة الطلب بعد النجاح ترجع النتيجة نفسها
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is((public.authorize_admin_action('users.create', 'c0000000-0000-0000-0000-00000000000a',
  pg_temp.teacher_payload('t.done'), '10000000-0000-0000-0000-00000000000d')) ->> 'status',
  'succeeded', 'إعادة الطلب بعد النجاح ترجع النتيجة المخزنة');

-- 9) authenticated لا ينفذ مسار التنفيذ
select throws_ok($$select public.admin_claim_intent(gen_random_uuid(), gen_random_uuid(), '{}')$$,
  '42501', null, 'authenticated لا يحجز النيات');

select * from finish();
rollback;
