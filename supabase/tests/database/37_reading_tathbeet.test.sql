-- D104: القراءة العربية (42 صفحة) والتثبيت (كسور حرة) وتقدم كل برنامج تلقائياً
begin;
select plan(15);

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
  ('a0000000-0000-0000-0000-000000000007', 'طالب قراءة', 'student.one', 'student', true),
  ('a0000000-0000-0000-0000-000000000008', 'طالب تثبيت', 'student.two', 'student', true),
  ('a0000000-0000-0000-0000-000000000009', 'طالب حفظ', 'student.three', 'student', true);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.circles (id, center_id, name, type, gender, programs) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed', array['hifz', 'arabic_reading', 'tathbeet']);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from) select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 30 from generate_series(1, 7) d;
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000008', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000009', 'c0000000-0000-0000-0000-00000000000a');
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'arabic_reading', current_date - 10),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'tathbeet', current_date - 10),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 10);

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'reading', 1, null, 1, 43)$$), 'validation_failed', 'صفحة القراءة لا تتجاوز 42');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a', 'reading', 1, null, 1, 2)$$), 'invalid_state|work_kind_not_in_student_program', 'القراءة لطالب برنامجه تحفيظ مرفوضة');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 1)$$), 'invalid_state|work_kind_not_in_student_program', 'والحفظ لطالب القراءة مرفوض');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'reading', 1, null, 1, 2)$$), 'no_error', 'من الصفحة 1 إلى 2 مقبول');
select is((select pages_done from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000001' and program = 'arabic_reading'), 2::numeric, 'صفحتان من الكتاب');
select is((select percent from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000001' and program = 'arabic_reading'), 4.76::numeric, 'نسبة 2 من 42');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'reading', 1, current_date - 1, 2, 5)$$), 'no_error', 'جلسة سابقة تتداخل مع صفحة مسجلة');
select is((select pages_done from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000001' and program = 'arabic_reading'), 5::numeric, 'التغطية بلا تكرار: الصفحات 1..5');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'tathbeet', 1.2)$$), 'no_error', 'تثبيت بكسر حر (0.3 صفحة)');
select is((select pages_done from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000002' and program = 'tathbeet'), 0.3::numeric, 'صفحات التثبيت 0.3');
select is((select percent from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000002' and program = 'tathbeet'), 0.05::numeric, 'نسبتها من القرآن 0.3 / 604');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'tathbeet', 4, current_date - 1, 1, 7)$$), 'no_error', 'تثبيت بموضع (الفاتحة) كالمراجعة');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'tathbeet', 4, current_date - 2, 1, null)$$), 'validation_failed', 'موضع ناقص (بداية بلا نهاية) مرفوض');

-- التقرير الشهري: نطاق التثبيت من أول بداية إلى آخر نهاية في الشهر (موضع الفاتحة 1..7 أعلاه)
select is((select (r ->> 'tathbeet_from_idx')::int from jsonb_array_elements(public.get_circle_month_export('c1000000-0000-0000-0000-00000000000a', date_trunc('month', current_date - 1)::date) -> 'rows') r
            where r ->> 'student_id' = '51000000-0000-0000-0000-000000000002'), 1, 'بداية نطاق التثبيت في تصدير الشهر');
select is((select (r ->> 'tathbeet_to_idx')::int from jsonb_array_elements(public.get_circle_month_export('c1000000-0000-0000-0000-00000000000a', date_trunc('month', current_date - 1)::date) -> 'rows') r
            where r ->> 'student_id' = '51000000-0000-0000-0000-000000000002'), 7, 'ونهايته');

select * from finish();
rollback;
