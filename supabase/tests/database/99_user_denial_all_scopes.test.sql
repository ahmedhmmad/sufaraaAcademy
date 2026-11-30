-- إصلاح D160: السحب الفردي يسري على نطاقات الدور المحلية (المعلم في حلقته، والطالب لنفسه، وولي الأمر لأبنائه)
begin;
select plan(12);

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('b9000000-0000-0000-0000-000000000001', 'مركز السحب', 'TDN', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('b9000000-0000-0000-0000-000000000002', 'معلم مسحوب منه', 'test.tdn.t1', 'staff'),
  ('b9000000-0000-0000-0000-000000000003', 'معلم آخر', 'test.tdn.t2', 'staff'),
  ('b9000000-0000-0000-0000-000000000004', 'طالب الحلقة', 'test.tdn.s', 'student'),
  ('b9000000-0000-0000-0000-000000000005', 'مدير التجربة', 'test.tdn.admin', 'staff');
insert into public.user_global_roles (user_id, role) values ('b9000000-0000-0000-0000-000000000005', 'admin');
insert into public.students (id, profile_id, home_center_id) values
  ('b9000000-0000-0000-0000-000000000014', 'b9000000-0000-0000-0000-000000000004', 'b9000000-0000-0000-0000-000000000001');
insert into public.circles (id, center_id, name, type, programs) values
  ('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000001', 'حلقة السحب', 'hifz', '{hifz}');
insert into public.center_memberships (user_id, center_id, role) values
  ('b9000000-0000-0000-0000-000000000002', 'b9000000-0000-0000-0000-000000000001', 'teacher'),
  ('b9000000-0000-0000-0000-000000000003', 'b9000000-0000-0000-0000-000000000001', 'teacher');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000002', 'main', '2026-09-01'),
  ('b9000000-0000-0000-0000-000000000021', 'b9000000-0000-0000-0000-000000000003', 'assistant', '2026-09-01');
insert into public.enrollments (student_id, circle_id, start_date, program) values
  ('b9000000-0000-0000-0000-000000000014', 'b9000000-0000-0000-0000-000000000021', '2026-09-01', 'hifz');

select ok(private.has_circle_perm_for('b9000000-0000-0000-0000-000000000002', 'students.teacher_edit', 'b9000000-0000-0000-0000-000000000021'),
  'قبل السحب: المعلم يملك صلاحية حلقته');
select ok(private.has_student_perm_for('b9000000-0000-0000-0000-000000000002', 'students.edit', 'b9000000-0000-0000-0000-000000000014'),
  'وصلاحية طالب حلقته');
select ok(private.has_circle_perm_for('b9000000-0000-0000-0000-000000000004', 'circles.read', 'b9000000-0000-0000-0000-000000000021'),
  'والطالب يرى حلقته');

insert into public.user_permission_denials (user_id, permission, created_by) values
  ('b9000000-0000-0000-0000-000000000002', 'students.teacher_edit', 'b9000000-0000-0000-0000-000000000005'),
  ('b9000000-0000-0000-0000-000000000002', 'students.edit', 'b9000000-0000-0000-0000-000000000005'),
  ('b9000000-0000-0000-0000-000000000004', 'circles.read', 'b9000000-0000-0000-0000-000000000005');

select ok(not private.has_circle_perm_for('b9000000-0000-0000-0000-000000000002', 'students.teacher_edit', 'b9000000-0000-0000-0000-000000000021'),
  'بعد السحب الفردي: المعلم لا يملكها في حلقته');
select ok(not private.has_student_perm_for('b9000000-0000-0000-0000-000000000002', 'students.edit', 'b9000000-0000-0000-0000-000000000014'),
  'ولا على طالب حلقته');
select ok(not private.has_circle_perm_for('b9000000-0000-0000-0000-000000000004', 'circles.read', 'b9000000-0000-0000-0000-000000000021'),
  'والسحب من الطالب يسري على نطاقه لنفسه');
select ok(private.has_circle_perm_for('b9000000-0000-0000-0000-000000000003', 'students.teacher_edit', 'b9000000-0000-0000-0000-000000000021'),
  'ومعلم آخر في الحلقة نفسها باقٍ على صلاحيته');
select ok(private.has_circle_perm_for('b9000000-0000-0000-0000-000000000002', 'circles.read', 'b9000000-0000-0000-0000-000000000021'),
  'والصلاحيات غير المسحوبة للمعلم نفسه باقية');

select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname in ('private', 'public') and p.prosrc like '%private.role_scope_allows(%'
              and p.proname not in ('actor_scope_allows', 'role_scope_allows')), 0,
  'لا دالة تفحص نطاق الدور بلا المستخدم');
select is((select count(*)::int from pg_proc where proname in ('record_teacher_attendance', 'list_teacher_day', 'teacher_offline_snapshot')
            and prosrc like '%private.actor_scope_allows(v_actor, ''teacher'', ''teacher_attendance.record'', ''self'')%'), 3,
  'وحضور المعلم يحترم السحب الفردي');

insert into public.user_permission_denials (user_id, permission, created_by) values
  ('b9000000-0000-0000-0000-000000000002', 'students.read', 'b9000000-0000-0000-0000-000000000005');
select set_config('request.jwt.claims', json_build_object('sub', 'b9000000-0000-0000-0000-000000000003', 'role', 'authenticated')::text, true);
select is(cardinality(private.small_teacher_roster_ids()), 1, 'قائمة طلاب المعلم الآخر فيها طالب حلقته');
select set_config('request.jwt.claims', json_build_object('sub', 'b9000000-0000-0000-0000-000000000002', 'role', 'authenticated')::text, true);
select is(private.small_teacher_roster_ids(), array[]::uuid[], 'والمسحوب منه «students.read» قائمته فارغة');

select * from finish();
rollback;
