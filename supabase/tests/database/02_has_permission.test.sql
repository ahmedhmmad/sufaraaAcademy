-- منطق has_permission_for: الأدوار العامة، والعضويات، والمنح، و MFA، والنطاق، والحالة
begin;
select plan(25);

-- مراكز
insert into public.centers (id, name, code, country_code, currency) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP');

-- مستخدمون
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير النظام', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'معلم أ', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف مركز أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف التحفيظ', 'hifz.sup', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'المحاسب', 'acct.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'موقوف', 'inactive.u', 'staff');
update public.profiles set active = false where id = 'a0000000-0000-0000-0000-000000000006';

insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000004', 'hifz_supervisor'),
  ('a0000000-0000-0000-0000-000000000005', 'accountant'),
  ('a0000000-0000-0000-0000-000000000006', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');

-- الدور العام ومستوى MFA
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000001', 'centers.read', null, 'aal1'),
  'المدير يقرأ المراكز (غير حساسة) بـ aal1');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000001', 'centers.manage', null, 'aal1'),
  'D77: المدير بلا MFA تعمل صلاحيته الحساسة (المصادقة الثنائية اختيارية)');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000001', 'centers.manage', null, 'aal2'),
  'المدير بـ aal2: صلاحية حساسة مسموحة');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000005', 'finance.read', null, 'aal1'),
  'D77: المحاسب بلا MFA يقرأ المالية');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000005', 'finance.read', null, 'aal2'),
  'المحاسب بـ aal2: المالية مسموحة');

-- العضويات والنطاق
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'centers.read',
  'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'المعلم يقرأ مركزه');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'centers.read',
  'c0000000-0000-0000-0000-00000000000b', 'aal1'), 'المعلم لا يقرأ مركزاً آخر');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'centers.read', null, 'aal1'),
  'عضو المركز لا يمر بفحص مستوى الأكاديمية');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'centers.manage',
  'c0000000-0000-0000-0000-00000000000a', 'aal2'), 'المعلم لا يدير المراكز');

-- D101: مشرف المركز يدير مركزه دون أي إعداد (أُلغي مفتاح D4)
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000003', 'staff.manage',
  'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'D101: مشرف المركز يدير الطاقم دون إعداد');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000003', 'staff.read',
  'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'ويقرأ طاقم مركزه');
update public.centers set settings = '{"allow_supervisor_manage": false}'
  where id = 'c0000000-0000-0000-0000-00000000000a';
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000003', 'staff.manage',
  'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'والإعداد القديم (false) لا يؤثر: يدير طاقم مركزه');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000003', 'staff.manage',
  'c0000000-0000-0000-0000-00000000000b', 'aal1'), 'ولا يدير مركزاً آخر');

-- المؤهل: نوع الحلقة
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'circles.manage', null, 'aal1', 'hifz'),
  'مشرف التحفيظ يدير حلقات التحفيظ');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'circles.manage', null, 'aal1', 'course'),
  'ولا يدير حلقات الدورات');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000004', 'circles.manage', null, 'aal1'),
  'بلا نوع حلقة: مرفوض');

-- المنح الفردية
insert into public.user_permission_grants (user_id, permission, center_id, granted_by, reason) values
  ('a0000000-0000-0000-0000-000000000002', 'certificates.grant:hifz',
   'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000001', 'منحة اختبار');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'certificates.grant:hifz',
  'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'منحة لمركز أ سارية في أ');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'certificates.grant:hifz',
  'c0000000-0000-0000-0000-00000000000b', 'aal1'), 'ولا تسري في ب');
update public.user_permission_grants set expires_at = now() - interval '1 minute';
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'certificates.grant:hifz',
  'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'المنحة المنتهية مرفوضة');
update public.user_permission_grants set expires_at = null, revoked_at = now();
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'certificates.grant:hifz',
  'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'المنحة الملغاة مرفوضة');

-- الحالة والمجهول
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000006', 'centers.read', null, 'aal2'),
  'الحساب المعطل مرفوض حتى بدور مدير');
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000001', 'no.such.permission', null, 'aal2'),
  'صلاحية غير معرَّفة: رفض');
select ok(not private.has_permission_for(null, 'centers.read', null, 'aal2'), 'بلا فاعل: رفض');

-- كلمة مرور مؤقتة لم تُغيَّر: لا صلاحيات حتى لمن له دور وعضوية
update public.profiles set must_change_password = true where id = 'a0000000-0000-0000-0000-000000000002';
select ok(not private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'centers.read',
  'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'كلمة مؤقتة لم تُغيَّر: بلا صلاحيات');
update public.profiles set must_change_password = false where id = 'a0000000-0000-0000-0000-000000000002';
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'centers.read',
  'c0000000-0000-0000-0000-00000000000a', 'aal1'), 'بعد تغييرها: تعود صلاحياته');

select * from finish();
rollback;
