-- D82 الجزء ب: رقم الهوية مشفر خارج القاعدة. القاعدة تقرر الصلاحية، وتحفظ النص المشفر وآخر أربع، وتعرض المقنَّع.
-- (التشفير نفسه في lib/server/pii.ts ومسار /api/v1/people/{id}/national-id، واختباراتهما وحدة.)
begin;
select plan(27);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;
create function pg_temp.enc(p uuid) returns text language sql security definer as $$
  select convert_from(national_id_enc, 'UTF8') from public.profiles where id = p
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, settings) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', '{"allow_supervisor_manage": true}'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC', '{"allow_supervisor_manage": true}');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teacher.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff', null),
  ('a0000000-0000-0000-0000-000000000008', 'مشرف عام', 'gen.sup', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أ', 'student.a', 'student', null),
  ('a0000000-0000-0000-0000-000000000021', 'ولي أمر', null, 'guardian', '+2010000021');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000008', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a');
-- قيم قديمة غير مشفرة (قبل التحويل)
insert into public.staff_details (user_id, national_id) values ('a0000000-0000-0000-0000-000000000003', '29001011234567');
insert into public.student_details (student_id, national_id) values ('51000000-0000-0000-0000-000000000001', '31205051112223');

-- ======================= الصلاحية بصفة المستخدم =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select ok(public.authorize_national_id('a0000000-0000-0000-0000-000000000003', 'write'), 'مشرف المركز يكتب هوية معلم مركزه');
select is(pg_temp.err($$select public.authorize_national_id('a0000000-0000-0000-0000-000000000003', 'read')$$), 'forbidden', 'ولا يقرؤها كاملة (للمدير والمشرف العام والسكرتير)');
select ok(public.authorize_national_id('a0000000-0000-0000-0000-000000000011', 'write'), 'ويكتب هوية طالب مركزه');
select ok(public.authorize_national_id('a0000000-0000-0000-0000-000000000011', 'read'), 'ويقرؤها كاملة (students.read_pii على مركزه)');
select is(pg_temp.err($$select public.authorize_national_id('a0000000-0000-0000-0000-000000000001', 'write')$$), 'forbidden', 'ولا يكتب هوية المدير (الرتبة)');
select is(pg_temp.err($$select public.authorize_national_id('a0000000-0000-0000-0000-000000000021', 'write')$$), 'forbidden', 'ولي الأمر بلا رقم هوية في النظام');
select is(pg_temp.err($$select public.authorize_national_id('a0000000-0000-0000-0000-000000000003', 'delete')$$), 'validation_failed', 'وضع غير معروف');
select is(pg_temp.err($$select private.national_id_can_write('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003')$$),
  'permission denied for function national_id_can_write', 'دالة الصلاحية بفاعل صريح لا تُنفَّذ من المستخدم');
select is(pg_temp.err($$select public.admin_fetch_national_id('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003')$$),
  'permission denied for function admin_fetch_national_id', 'والحفظ والقراءة لـ service_role وحده');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select public.authorize_national_id('a0000000-0000-0000-0000-000000000003', 'write')$$), 'forbidden', 'مشرف مركز آخر لا يكتب');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
select ok(public.authorize_national_id('a0000000-0000-0000-0000-000000000003', 'read'), 'المشرف العام يقرأ هوية الطاقم كاملة');

-- ======================= الحفظ (service_role) =======================
reset role;
set local role service_role;
select public.admin_store_national_id('a0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003', 'v1:aaa:bbb:ccc', '9999');
reset role;
select is(pg_temp.enc('a0000000-0000-0000-0000-000000000003'), 'v1:aaa:bbb:ccc', 'يُحفظ النص المشفر كما هو');
select is((select national_id_last4 from public.profiles where id = 'a0000000-0000-0000-0000-000000000003'), '9999', 'وآخر أربع للعرض المقنَّع');
select is((select national_id from public.staff_details where user_id = 'a0000000-0000-0000-0000-000000000003'), null, 'والقيمة القديمة غير المشفرة تُمسح');
select is((select count(*)::int from audit.audit_log where action = 'national_id_set' and entity_id = 'a0000000-0000-0000-0000-000000000003'), 1, 'وسطر تدقيق بلا القيمة');
set local role service_role;
select is(pg_temp.err($$select public.admin_store_national_id('a0000000-0000-0000-0000-000000000005', 'a0000000-0000-0000-0000-000000000003', 'v1:x:y:z', '1111')$$),
  'forbidden', 'service_role يعيد فحص الفاعل: مشرف مركز آخر مرفوض');
select is(pg_temp.err($$select public.admin_store_national_id('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'plain-number', '4567')$$),
  'validation_failed', 'لا يُقبل نص غير مشفر (بلا v1:)');

-- ======================= العرض المقنَّع والقراءة الكاملة =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(public.get_staff_details('a0000000-0000-0000-0000-000000000003') ->> 'national_id', '******9999', 'المقنَّع من آخر أربع');
select is((public.get_staff_details('a0000000-0000-0000-0000-000000000003') ->> 'national_id_encrypted')::boolean, true, 'ومعلَّم أنه مشفر');
reset role;
set local role service_role;
select is(public.admin_fetch_national_id('a0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003'), 'v1:aaa:bbb:ccc', 'المدير: يُعاد النص المشفر لفكه في الخادم');
select is(pg_temp.err($$select public.admin_fetch_national_id('a0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003')$$),
  'forbidden', 'مشرف المركز: لا قراءة كاملة لهوية الطاقم');
reset role;
select is((select count(*)::int from audit.audit_log where action = 'national_id_read'), 1, 'كل قراءة كاملة مدقَّقة');

-- ======================= set_*_details لا تمس الرقم =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.set_student_details('51000000-0000-0000-0000-000000000001', 'طالب أ', null, 'm', null, null, null, null, null, null, null, '{}');
reset role;
select is((select national_id from public.student_details where student_id = '51000000-0000-0000-0000-000000000001'), '31205051112223',
  'حفظ بيانات الطالب بلا رقم لا يمسح القيمة القائمة (كان يمسحها)');

-- ======================= التحويل لمرة واحدة =======================
set local role service_role;
select is((select count(*)::int from public.admin_legacy_national_ids()), 1, 'قيمة قديمة واحدة باقية (الطالب)');
select public.admin_migrate_national_id('a0000000-0000-0000-0000-000000000011', 'v1:s:t:u', '2223');
select is((select count(*)::int from public.admin_legacy_national_ids()), 0, 'بعد التحويل: لا قيم غير مشفرة');
select is(pg_temp.err($$select public.admin_migrate_national_id('a0000000-0000-0000-0000-000000000011', 'v1:s:t:u', '2223')$$),
  'invalid_state', 'لا تحويل مرتين');
reset role;
select is((select national_id_last4 from public.profiles where id = 'a0000000-0000-0000-0000-000000000011'), '2223', 'آخر أربع للطالب بعد التحويل');

select * from finish();
rollback;
