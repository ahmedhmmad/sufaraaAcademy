-- D243 / spec/100 المرحلة أ: حالة التسجيل لكل تسجيل — التغيير اليدوي (المعلم لحلقته، والمشرف)، وقيود الإجازة المؤقتة
-- (أقل من شهر)، والسجل، والإشعار لمشرف المركز ومشرف التحفيظ دون موافقة، واستقلال كل تسجيل.
begin;
-- الإشعارات تبدأ من تاريخ في الإعداد (قرار المالك: من 2027-01-01)؛ هنا من الماضي لاختبارها
update private.enrollment_state_settings set notify_from = '2000-01-01';
select plan(21);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'fields' end), '');
end
$$;
create function pg_temp.e1() returns uuid language sql as $$
  select id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' and circle_id = 'c1000000-0000-0000-0000-00000000000a' $$;
create function pg_temp.e2() returns uuid language sql as $$
  select id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' and circle_id = 'c1000000-0000-0000-0000-00000000000b' $$;
create function pg_temp.st(p uuid) returns text language sql as $$
  select attendance_state || coalesce('/' || pause_reason, '') from public.enrollments where id = p $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000002', 'مشرف المركز', 'sup.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم ب', 'teacher.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف التحفيظ', 'hifz.sup', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب', 'student.a', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000005', 'hifz_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة ب', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 90),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 90);
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 90),
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', 'tathbeet', current_date - 90);

select is(pg_temp.st(pg_temp.e1()), 'regular', 'التسجيل يبدأ «مسجّلاً»');
select throws_ok($$update public.enrollments set attendance_state = 'paused' where id = pg_temp.e1()$$, '23514', null,
  'المتوقف بلا سبب يرفضه القيد');

-- المعلم أ: لحلقته فقط
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.set_enrollment_state(pg_temp.e2(), 'lapsed', null, null, 'غياب')$$), 'forbidden', 'المعلم لا يغيّر حالة تسجيل في حلقة غيره');
select is(pg_temp.err($$select public.set_enrollment_state(pg_temp.e1(), 'lapsed', null, null, '  ')$$), 'validation_failed|["reason"]', 'السبب إلزامي');
select is(pg_temp.err($$select public.set_enrollment_state(pg_temp.e1(), 'paused', null, null, 'سفر')$$), 'validation_failed|["state"]', 'المتوقف يحتاج نوعه');
select is(pg_temp.err($$select public.set_enrollment_state(pg_temp.e1(), 'paused', 'temporary', null, 'سفر')$$), 'validation_failed|["expected_return"]', 'الإجازة بلا تاريخ عودة');
select is(pg_temp.err($$select public.set_enrollment_state(pg_temp.e1(), 'paused', 'temporary', (current_date + interval '1 month')::date, 'سفر')$$),
  'validation_failed|["expected_return"]', 'الإجازة شهراً كاملاً تُرفض (المؤقت أقل من شهر)');
select is(pg_temp.err($$select public.set_enrollment_state(pg_temp.e1(), 'paused', 'temporary', current_date, 'سفر')$$),
  'validation_failed|["expected_return"]', 'تاريخ العودة بعد اليوم');
select is(pg_temp.err($$select public.set_enrollment_state(pg_temp.e1(), 'paused', 'temporary', (current_date + interval '1 month')::date - 1, 'سفر')$$),
  'no_error', 'إجازة أقل من شهر يغيّرها المعلم مباشرة دون موافقة');
reset role;

select is(pg_temp.st(pg_temp.e1()), 'paused/temporary', 'الحالة تغيّرت');
select is(pg_temp.st(pg_temp.e2()), 'regular', 'وتسجيله الآخر لم يتغير (لكل تسجيل على حدة)');
select is((select state_since from public.enrollments where id = pg_temp.e1()), current_date, 'تاريخ الحالة');
select ok((select state_manual_at is not null from public.enrollments where id = pg_temp.e1()), 'التغيير اليدوي معلَّم');
select is((select from_state || ' → ' || to_state || ' | ' || source || ' | ' || reason from public.enrollment_state_log where enrollment_id = pg_temp.e1()),
  'مسجّل → متوقف (إجازة) | manual | سفر', 'السجل');
select is((select count(*)::int from public.notifications where kind = 'enrollment_state' and user_id = 'a0000000-0000-0000-0000-000000000002'), 1, 'إشعار لمشرف المركز');
select is((select count(*)::int from public.notifications where kind = 'enrollment_state' and user_id = 'a0000000-0000-0000-0000-000000000005'), 1, 'وإشعار لمشرف التحفيظ');
select is((select count(*)::int from public.notifications where kind = 'enrollment_state' and user_id = 'a0000000-0000-0000-0000-000000000003'), 0, 'ولا يُشعَر المعلم بتغييره');

-- مشرف المركز يعيده مسجّلاً، والتكرار لا يُسجَّل
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(public.set_enrollment_state(pg_temp.e1(), 'regular', null, null, 'عاد') ->> 'changed', 'true', 'المشرف يعيده مسجّلاً');
select is(public.set_enrollment_state(pg_temp.e1(), 'regular', null, null, 'عاد') ->> 'changed', 'false', 'لا تغيير إن كانت الحالة نفسها');
reset role;
select is((select expected_return from public.enrollments where id = pg_temp.e1()), null, 'العودة تمسح تاريخ الإجازة');

delete from public.enrollments where id = pg_temp.e1();
select is((select count(*)::int from public.notifications where kind = 'enrollment_state'), 0, 'حذف التسجيل (مسح الطالب) يحذف إشعارات حالته');

select * from finish();
rollback;
