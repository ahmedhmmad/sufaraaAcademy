-- مراجعة 2026-10-31: حساب الطاقم يُدار في مراكز عضوياته الفعلية فقط، لا عبر علاقة ولي الأمر بطالب في مركز آخر
begin;
select plan(13);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.chk(p_actor text, p_op text, p_payload jsonb) returns text language sql as $$
  select coalesce(private.admin_op_check(p_actor::uuid, 'aal1', p_op, null, p_payload), 'allowed')
$$;

-- مركزان يسمحان لمشرفيهما بإدارة الطاقم والحسابات (C*)
insert into public.centers (id, name, code, country_code, currency, timezone, settings) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', '{"allow_supervisor_manage": true}'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC', '{"allow_supervisor_manage": true}');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ وولي أمر في ب', 'teacher.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff', null),
  ('a0000000-0000-0000-0000-000000000007', 'معلم سابق في ب', 'teacher.old', 'staff', null),
  ('a0000000-0000-0000-0000-000000000008', 'معلم ب مستقبلاً', 'teacher.next', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب ب', 'student.b', 'student', null),
  ('a0000000-0000-0000-0000-000000000021', 'ولي أمر', null, 'guardian', '+2010000021');
insert into public.center_memberships (user_id, center_id, role, active, valid_from) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor', true, current_date - 10),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', true, current_date - 10),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor', true, current_date - 10),
  ('a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000b', 'teacher', false, current_date - 10),
  ('a0000000-0000-0000-0000-000000000008', 'c0000000-0000-0000-0000-00000000000b', 'teacher', true, current_date + 5);
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000b');
-- المعلم (حساب طاقم) ولي أمر طالب في مركز ب، وولي أمر عادي كذلك
insert into public.guardian_students (guardian_id, student_id, is_primary) values
  ('a0000000-0000-0000-0000-000000000003', '51000000-0000-0000-0000-000000000001', true),
  ('a0000000-0000-0000-0000-000000000021', '51000000-0000-0000-0000-000000000001', false);
insert into public.devices (id, user_id, platform, public_key) values
  ('d0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', 'android', '\x01'::bytea);

-- ======================= مشرف مركز ب لا يدير معلم مركز أ =======================
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000005', 'users.disable',
  '{"user_id": "a0000000-0000-0000-0000-000000000003", "reason": "اختبار"}'), 'forbidden:users.disable',
  'علاقة ولي الأمر في ب لا تمنح مشرف ب تعطيل معلم أ');
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000005', 'users.change_username',
  '{"user_id": "a0000000-0000-0000-0000-000000000003", "username": "hijack.me"}'), 'forbidden:staff.manage',
  'ولا تغيير اسم مستخدمه');
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000005', 'devices.revoke',
  '{"device_id": "d0000000-0000-0000-0000-000000000003", "reason": "lost", "wipe": false}'), 'forbidden:devices.revoke',
  'ولا إلغاء جهازه');
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000005', 'users.enable',
  '{"user_id": "a0000000-0000-0000-0000-000000000003", "reason": "اختبار"}'), 'forbidden:users.disable',
  'ولا تفعيله');

-- ======================= مشرف مركزه يديره =======================
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000002', 'users.disable',
  '{"user_id": "a0000000-0000-0000-0000-000000000003", "reason": "اختبار"}'), 'allowed', 'مشرف أ يعطّل معلم مركزه');
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000002', 'devices.revoke',
  '{"device_id": "d0000000-0000-0000-0000-000000000003", "reason": "lost", "wipe": false}'), 'allowed', 'ويلغي جهازه');

-- ======================= العضويات المنتهية والمستقبلية لا تُعدّ =======================
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000005', 'users.disable',
  '{"user_id": "a0000000-0000-0000-0000-000000000007", "reason": "اختبار"}'), 'forbidden:users.disable', 'عضوية منتهية في ب: لا يديره مشرف ب');
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000005', 'users.disable',
  '{"user_id": "a0000000-0000-0000-0000-000000000008", "reason": "اختبار"}'), 'forbidden:users.disable', 'وعضوية لم تبدأ بعد كذلك');

-- ======================= الطالب وولي الأمر كما كانا (مراكز الأبناء) =======================
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000005', 'users.disable',
  '{"user_id": "a0000000-0000-0000-0000-000000000021", "reason": "اختبار"}'), 'allowed', 'ولي الأمر يُدار في مركز ابنه');
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000005', 'users.disable',
  '{"user_id": "a0000000-0000-0000-0000-000000000011", "reason": "اختبار"}'), 'allowed', 'والطالب في مركزه');
select is(pg_temp.chk('a0000000-0000-0000-0000-000000000002', 'users.disable',
  '{"user_id": "a0000000-0000-0000-0000-000000000021", "reason": "اختبار"}'), 'forbidden:users.disable', 'ولا يديره مشرف مركز آخر');

-- ======================= المسار الكامل: التفويض يرفض =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select throws_ok($$select public.authorize_admin_action('users.disable', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000003', 'reason', 'اختبار'), '10000000-0000-0000-0000-000000000005')$$,
  'P0001', 'forbidden', 'authorize_admin_action يرفض مشرف ب');
reset role;
select is((select count(*)::int from private.admin_intents), 0, 'ولا نية مسجَّلة');

select * from finish();
rollback;
