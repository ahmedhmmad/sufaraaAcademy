-- D128 (spec/46): برامج التحفيظ قائمة تضيفها الإدارة بطريقة قياس، وحدّ الكتاب من البرنامج، وسجل تغيير البرنامج، وبرنامج الدورة من الكتالوج
begin;
select plan(14);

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
  ('a0000000-0000-0000-0000-000000000002', 'مشرف', 'sup.one', 'staff', true),
  ('a0000000-0000-0000-0000-000000000007', 'طالب كتاب', 'student.one', 'student', true),
  ('a0000000-0000-0000-0000-000000000008', 'طالب قراءة', 'student.two', 'student', true),
  ('a0000000-0000-0000-0000-000000000009', 'طالب دورة', 'student.three', 'student', true);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000008', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000009', 'c0000000-0000-0000-0000-00000000000a');

-- الإدارة تضيف برنامجاً بكتاب من 10 صفحات؛ وغيرها لا يضيف
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select is(pg_temp.err($$select public.save_hifz_program('talqeen', 'تلقين', 'book', 'كتاب التلقين', 10)$$), 'forbidden', 'المشرف لا يضيف برنامجاً');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$select public.save_hifz_program('talqeen', 'تلقين', 'book', 'كتاب التلقين', 10)$$), 'no_error', 'الإدارة تضيف برنامجاً بكتاب');
select is(pg_temp.err($$select public.save_hifz_program(null, 'تلقين', 'pages', null, null)$$), 'invalid_state|program_name_taken', 'الاسم المكرر يُرفض برسالة صريحة (D230)');
select is((select book_pages from public.hifz_programs where code = 'arabic_reading'), 42::smallint, 'القراءة العربية كتاب من 42 صفحة');

-- الحلقة تقدّم البرنامج الجديد، ولا تقبل رمزاً غير موجود
insert into public.circles (id, center_id, name, type, gender, programs) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed', array['hifz', 'arabic_reading', 'talqeen']);
-- D229: حلقة التحفيظ تأخذ القائمة الكاملة أياً كان ما أُرسل، فلا يدخلها رمز غير موجود
update public.circles set programs = array['hifz', 'nope'] where id = 'c1000000-0000-0000-0000-00000000000a';
select is((select programs from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), private.hifz_circle_programs(), 'لا برنامج غير موجود في الحلقة (D229: القائمة الكاملة)');
insert into public.circle_schedule_slots (circle_id, weekday, valid_from) select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 30 from generate_series(1, 7) d;
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'talqeen', current_date - 10),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'arabic_reading', current_date - 10);

-- القراءة في كتاب البرنامج: الحدّ من عدد صفحاته
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'reading', 1, null, 1, 11)$$), 'validation_failed', 'لا صفحة بعد آخر الكتاب (10)');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'reading', 1, null, 1, 5)$$), 'no_error', 'من 1 إلى 5 في كتاب التلقين');
select is((select percent from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000001' and program = 'talqeen'), 50::numeric, 'نصف الكتاب (5 من 10)');
select is((select program from public.student_work where student_id = '51000000-0000-0000-0000-000000000001' and kind = 'reading'), 'talqeen', 'العمل يحمل برنامجه');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'reading', 1, null, 30, 42)$$), 'no_error', 'القراءة العربية حتى 42 كما هي');

-- تغيير البرنامج يُسجَّل
select lives_ok($$select public.set_enrollment_program((select id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000002'), 'hifz', (select version from public.enrollments where student_id = '51000000-0000-0000-0000-000000000002'))$$, 'تغيير البرنامج');
reset role;
select is((select from_program || '>' || to_program from public.enrollment_program_log where student_id = '51000000-0000-0000-0000-000000000002'), 'arabic_reading>hifz', 'وسجله محفوظ');
select is((select pages_done from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000002' and program = 'arabic_reading'), 13::numeric, 'وتقدّمه في البرنامج السابق باقٍ');

-- الدورة: برنامجها دورة الكتالوج يُحفظ في التسجيل
insert into public.programs (id, name, type, code) values ('b0000000-0000-0000-0000-000000000001', 'دورة تجريبية', 'course', 'C99');
insert into public.circles (id, center_id, name, type, gender, program_id) values
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'دورة أ', 'course', 'mixed', 'b0000000-0000-0000-0000-000000000001');
insert into public.enrollments (student_id, circle_id, start_date) values ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000b', current_date);
select is((select course_program_id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000003'), 'b0000000-0000-0000-0000-000000000001'::uuid, 'تسجيل الدورة يحفظ دورة الكتالوج');

select * from finish();
rollback;
