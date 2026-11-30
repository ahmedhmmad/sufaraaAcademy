-- D230: طريقة قياس برنامج التحفيظ تتغيّر بعد الإنشاء؛ الأعمال السابقة تبقى، والتقدّم يُعاد حسابه بالطريقة الجديدة
begin;
select plan(10);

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
  ('a0000000-0000-0000-0000-000000000007', 'طالب تثبيت', 'student.one', 'student', true);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed');
insert into public.circle_schedule_slots (circle_id, weekday, valid_from) select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 30 from generate_series(1, 7) d;
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'tathbeet', current_date - 10);

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
-- تثبيت بالصفحات: صفحتان (8 أرباع)
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'tathbeet', 8)$$), 'no_error', 'تثبيت صفحتين');
select is((select pages_done from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000001' and program = 'tathbeet'), 2::numeric, 'تقدّم الصفحات: 2');

-- التثبيت يصير «بالقرآن» رغم أن فيه طالباً وعملاً
select is(pg_temp.err($$select public.save_hifz_program('tathbeet', 'تثبيت', 'quran', null, null)$$), 'no_error', 'تغيير طريقة القياس مسموح (D230)');
select is((select measure from public.hifz_programs where code = 'tathbeet'), 'quran', 'صار بالقرآن');
select is((select count(*)::int from public.student_program_progress where program = 'tathbeet'), 0, 'تقدّم الصفحات القديم حُذف (التقدّم في الأجزاء)');
select is((select count(*)::int from public.student_work where program = 'tathbeet' and kind = 'tathbeet' and voided_at is null), 1, 'العمل السابق باقٍ كما سُجّل');
select is((select program from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001'), 'tathbeet', 'الطالب باقٍ في برنامجه');

-- والعودة إلى الصفحات تعيد حساب التقدّم من الأعمال السابقة
select is(pg_temp.err($$select public.save_hifz_program('tathbeet', 'تثبيت', 'pages', null, null)$$), 'no_error', 'العودة إلى الصفحات');
select is((select pages_done from public.student_program_progress where student_id = '51000000-0000-0000-0000-000000000001' and program = 'tathbeet'), 2::numeric, 'التقدّم أُعيد حسابه: 2');

-- برنامج جديد باسم برنامج موجود (ولو متوقفاً) يُرفض برسالة صريحة
select is(pg_temp.err($$select public.save_hifz_program(null, 'تثبيت', 'quran', null, null)$$), 'invalid_state|program_name_taken', 'الاسم المكرر يُرفض برسالة صريحة');

select * from finish();
rollback;
