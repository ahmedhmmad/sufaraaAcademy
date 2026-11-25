-- D173 (spec/71 م-1): تعديل الطالب وحفظه لكل أدوار الطاقم في نطاقها بصلاحية تُسحب من «الصلاحيات»،
-- ولا قفل للاتجاه بإتمام الجزء (يعاد الاشتقاق)، و«آخر موضع» يدوي يقود «من أين يبدأ»، والسكرتير يرى شاشة الطلاب.
begin;
select plan(19);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, settings) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', '{"juz_quarters": 8, "last_juz_quarters": 8}');
insert into public.profiles (id, full_name, username, account_kind, gender, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير الأكاديمية', 'dir.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000002', 'سكرتير', 'sec.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000004', 'معلم 2', 'teacher.two', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000005', 'محاسب', 'acc.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', 'm', null);
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'academy_director'),
  ('a0000000-0000-0000-0000-000000000002', 'secretary'),
  ('a0000000-0000-0000-0000-000000000005', 'accountant');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ2', 'hifz', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 30);
-- إجماليات مستوردة بالاتجاه الافتراضي (تصاعدي من 1): 16 ربعاً = إتمام الجزأين 1 و2 آلياً، فيُقفل الاتجاه قبل D173
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, note) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000001', current_date - 25, 'new_memorization', 16, 'إجمالي أكتوبر من تقرير الحلقة');

select is((select array_agg(juz order by juz) from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000001'),
  array[1, 2]::smallint[], 'قبل: إتمامات آلية بالاتجاه الافتراضي');
select is((select count(*)::int from public.role_hidden_screens where role = 'secretary' and screen = 'students'), 0, 'D159 ← D173: السكرتير يرى شاشة الطلاب');

-- ===== المعلم في نطاق حلقته =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(public.student_edit_rights('51000000-0000-0000-0000-000000000001') - 'last_idx',
  '{"edit": true, "edit_progress": true, "pii": true}'::jsonb, 'معلم الطالب: تعديل وحفظ واطلاع على البيانات الشخصية');
select is(pg_temp.err($$select public.save_student('51000000-0000-0000-0000-000000000001', 'طالب أول', 'm', p_birth_date => current_date - 4000)$$),
  'no_error', 'المعلم يحفظ بيانات طالبه بالدالة الموحَّدة');
select is((public.get_student_details('51000000-0000-0000-0000-000000000001') ->> 'birth_date')::date, current_date - 4000, 'ويرى الميلاد (يعدّل D148)');
select is(pg_temp.err($$select public.teacher_save_student('51000000-0000-0000-0000-000000000001', 'طالب أول', 'm')$$),
  'no_error', 'الدالة القديمة للتطبيق غلاف للموحَّدة');

-- ===== لا قفل للاتجاه: يُعاد الاشتقاق =====
select is((public.save_student_progress('51000000-0000-0000-0000-000000000001', 'desc', 30) ->> 'direction'), 'desc', 'تنازلي من 30 رغم الإتمامات (يعدّل D78)');
select is((select array_agg(juz order by juz) from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000001'),
  array[29, 30]::smallint[], 'الإتمامات أُعيد اشتقاقها بالاتجاه الصحيح');
select is((public.set_student_start_juz('51000000-0000-0000-0000-000000000001', 30, 'desc') ->> 'start_juz')::int, 30, 'الدالة القديمة لم تعد مقفلة');

-- ===== آخر موضع يدوي يقود «من أين يبدأ» =====
select is((public.save_student_progress('51000000-0000-0000-0000-000000000001', p_last_idx => 6000) ->> 'last_idx')::int, 6000, 'آخر موضع يدوي');
select is((public.next_work_start('51000000-0000-0000-0000-000000000001') ->> 'last_end_idx')::int, 6000, 'ومنه «من أين يبدأ»');
select is(pg_temp.err($$select public.save_student_progress('51000000-0000-0000-0000-000000000001', p_last_idx => 7000)$$),
  'validation_failed', 'موضع خارج المصحف مرفوض');
select is((public.teacher_app_student('51000000-0000-0000-0000-000000000001') -> 'plan' ->> 'locked')::boolean, false, 'التطبيق: غير مقفل لمن له الصلاحية رغم الإتمامات');
select is((public.teacher_app_student('51000000-0000-0000-0000-000000000001') -> 'plan' ->> 'last_idx')::int, 6000, 'والتطبيق يستلم آخر موضع');
reset role;

-- ===== خارج النطاق =====
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.err($$select public.save_student('51000000-0000-0000-0000-000000000001', 'x', 'm')$$),
  'forbidden', 'معلم حلقة أخرى لا يعدّل الطالب');
reset role;

-- ===== الأدوار العامة افتراضياً =====
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select public.save_student_progress('51000000-0000-0000-0000-000000000001', p_memorized_juz => 2)$$),
  'no_error', 'المحاسب أيضاً افتراضياً (كل الأدوار)');
reset role;

-- ===== السحب من «الصلاحيات» يمنع فوراً =====
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(pg_temp.err($$select public.set_role_permission('teacher', 'students.edit_progress', 'revoke', 'تجربة')$$), 'no_error', 'مدير الأكاديمية يسحب الصلاحية من المعلم');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.save_student_progress('51000000-0000-0000-0000-000000000001', 'asc', 1)$$),
  'forbidden', 'بعد السحب: المعلم لا يعدّل الحفظ');
select is(pg_temp.err($$select public.save_student('51000000-0000-0000-0000-000000000001', 'طالب أول', 'm')$$),
  'no_error', 'ويبقى له تعديل البيانات (صلاحية مستقلة)');
reset role;

select * from finish();
rollback;
