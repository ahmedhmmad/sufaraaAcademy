-- D104: برنامج الطالب لكل تسجيل، وبرامج الحلقة المسموحة، والمقدار الحر
begin;
select plan(11);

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

insert into public.centers (id, name, code, country_code, currency, timezone, active) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', true);
insert into public.profiles (id, full_name, username, account_kind, active) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000007', 'طالب', 'student.one', 'student', true);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'دورة أ2', 'course', 'mixed');
update public.circles set programs = '{}' where type = 'course';
-- D229: حلقة التحفيظ تقدّم كل البرامج النشطة، فالمرفوض برنامج موقوف
insert into public.hifz_programs (code, name, measure, active) values ('t_off', 'برنامج موقوف', 'pages', false);
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a');

insert into public.circle_schedule_slots (circle_id, weekday, valid_from) select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 30 from generate_series(1, 7) d;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is((public.enroll_student('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a') ->> 'program'), 'hifz', 'التسجيل في حلقة تحفيظ برنامجه الافتراضي: تحفيظ');
select is(pg_temp.err($$select public.enroll_student('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', p_program => 'tathbeet')$$), 'no_error', 'الدورة تتجاهل البرنامج');
select is((select program from public.enrollments where circle_id = 'c1000000-0000-0000-0000-00000000000b'), null, 'ولا برنامج لتسجيل الدورة');
select is(pg_temp.err($$select public.set_enrollment_program((select id from public.enrollments where circle_id = 'c1000000-0000-0000-0000-00000000000a'), 't_off', 1)$$), 'invalid_state|program_not_offered_by_circle', 'برنامج موقوف (غير مسموح للحلقة) مرفوض');
select lives_ok($$select public.set_circle_programs('c1000000-0000-0000-0000-00000000000a', array['hifz', 'arabic_reading', 'tathbeet'])$$, 'الإدارة تحدد برامج الحلقة');
select is((public.set_enrollment_program((select id from public.enrollments where circle_id = 'c1000000-0000-0000-0000-00000000000a'), 'arabic_reading', 1) ->> 'program'), 'arabic_reading', 'ويعدَّل برنامج الطالب بعد التسجيل');
select is(pg_temp.err($$select public.set_circle_programs('c1000000-0000-0000-0000-00000000000a', array['hifz'])$$), 'invalid_state|program_in_use', 'لا يُسحب برنامج عليه تسجيل قائم');
select is(pg_temp.err($$select public.set_circle_programs('c1000000-0000-0000-0000-00000000000a', array['arabic_reading', 'x'])$$) || '|' || (select programs from public.circles where id = 'c1000000-0000-0000-0000-00000000000a')::text,
  'no_error|' || private.hifz_circle_programs()::text, 'ولا يدخل برنامج غير معروف: حلقة التحفيظ على القائمة الكاملة (D229)');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 1.2)$$), 'invalid_state|work_kind_not_in_student_program', 'طالب القراءة لا يُرصد له حفظ ولا مراجعة');

select is((public.update_student('51000000-0000-0000-0000-000000000001', p_status => 'expelled', p_expected_version => (select version from public.students where id = '51000000-0000-0000-0000-000000000001')) ->> 'status'), 'expelled', 'فصل طالب');
select is((select count(*)::int from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' and status = 'active'), 0, 'وتنتهي تسجيلاته القائمة');

select * from finish();
rollback;
