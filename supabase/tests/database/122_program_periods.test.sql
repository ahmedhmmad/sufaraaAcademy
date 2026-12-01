-- spec/98: سجل برنامج الطالب بالتاريخ — فترات البرنامج، والتغيير بتاريخ نفاذ (مجدول، أو ماضٍ للإدارة وحدها)،
-- وقياس منجز كل شهر ببرنامج آخر يوم فيه، وتنفيذ المجدول، والسجل في صفحة الطالب.
begin;
select plan(19);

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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;
create function pg_temp.enr() returns uuid language sql as $$ select id from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' $$;
create function pg_temp.ver() returns int language sql as $$ select version from public.enrollments where student_id = '51000000-0000-0000-0000-000000000001' $$;
create function pg_temp.m0() returns date language sql as $$ select date_trunc('month', current_date)::date $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف', 'sup.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب', 'student.a', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', pg_temp.m0() - interval '3 months');
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'hifz', pg_temp.m0() - interval '3 months');

-- الشهر الماضي: حفظ جديد 4 وتثبيت 1
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', pg_temp.m0() - interval '1 month' + interval '4 days', 'new_memorization', 4),
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', pg_temp.m0() - interval '1 month' + interval '5 days', 'tathbeet', 1);

select is((select count(*)::int from public.enrollment_program_periods where enrollment_id = pg_temp.enr()), 1, 'التسجيل يفتح فترته الأولى');
select is((select valid_from from public.enrollment_program_periods where enrollment_id = pg_temp.enr()), (pg_temp.m0() - interval '3 months')::date, 'من بداية التسجيل');

-- المشرف: لا تاريخ ماضٍ، ويجدول تاريخاً قادماً ويلغيه
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.set_enrollment_program(pg_temp.enr(), 'tathbeet', pg_temp.ver(), current_date - 1)$$), 'forbidden|backdated_program', 'التاريخ الماضي للإدارة وحدها');
select is(pg_temp.err($$select public.set_enrollment_program(pg_temp.enr(), 'tathbeet', pg_temp.ver(), current_date + 40)$$), 'no_error', 'تغيير مجدول');
select is((select program from public.enrollments where id = pg_temp.enr()), 'hifz', 'المجدول لا يغيّر البرنامج الحالي');
select is((select count(*)::int from public.enrollment_program_periods where enrollment_id = pg_temp.enr()), 2, 'وتُحفظ فترته');
select is(pg_temp.err($$select public.cancel_scheduled_program(pg_temp.enr(), current_date + 40)$$), 'no_error', 'إلغاء المجدول');
select is(pg_temp.err($$select public.cancel_scheduled_program(pg_temp.enr(), (pg_temp.m0() - interval '3 months')::date)$$), 'invalid_state|program_period_started', 'لا تُلغى فترة بدأت');
reset role;

-- المعلم لا يغيّر البرنامج
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.set_enrollment_program(pg_temp.enr(), 'tathbeet', pg_temp.ver())$$), 'forbidden', 'المعلم لا يغيّر البرنامج');
reset role;

-- الإدارة: تثبيت من أول الشهر الجاري، لا قبل بداية التسجيل
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.set_enrollment_program(pg_temp.enr(), 'tathbeet', pg_temp.ver(), (pg_temp.m0() - interval '4 months')::date)$$), 'validation_failed|before_enrollment', 'لا قبل بداية التسجيل');
select is(pg_temp.err($$select public.set_enrollment_program(pg_temp.enr(), 'tathbeet', pg_temp.ver(), pg_temp.m0())$$), 'no_error', 'الإدارة تغيّر من أول الشهر');
reset role;
select is((select program from public.enrollments where id = pg_temp.enr()), 'tathbeet', 'البرنامج الحالي تثبيت');

-- القياس: الشهر الماضي بالحفظ الجديد (برنامجه وقتها)، والجاري بالتثبيت
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', current_date, 'tathbeet', 2);
select is(private.student_plan_done('51000000-0000-0000-0000-000000000001', (pg_temp.m0() - interval '1 month')::date), 4::numeric, 'الشهر الماضي يُقاس بالتحفيظ');
select is(private.student_plan_done('51000000-0000-0000-0000-000000000001', current_date), 2::numeric, 'الشهر الجاري يُقاس بالتثبيت');
select is(private.student_plan_kind_at('51000000-0000-0000-0000-000000000001', (pg_temp.m0() - interval '1 day')::date), 'new_memorization', 'نوع خطة الشهر الماضي');

-- تعديل مباشر (استيراد أو حفظ المعلم) يفتح فترة من اليوم
update public.enrollments set program = 'hifz' where id = pg_temp.enr();
select is((select program from public.enrollment_program_periods where enrollment_id = pg_temp.enr() and valid_from = current_date), 'hifz', 'التعديل المباشر يُسجَّل فترةً من اليوم');

-- تنفيذ المجدول عند حلول تاريخه
update public.enrollment_program_periods set program = 'tathbeet' where enrollment_id = pg_temp.enr() and valid_from = current_date;
select is(private.apply_scheduled_programs(), 1, 'مهمة المجدول تنفّذ ما حلّ');
select is((select program from public.enrollments where id = pg_temp.enr()), 'tathbeet', 'فصار البرنامج الحالي');

-- السجل في صفحة الطالب
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(jsonb_array_length(public.student_programs_history('51000000-0000-0000-0000-000000000001') -> 'periods'),
          case when pg_temp.m0() = current_date then 2 else 3 end, 'السجل يعرض الفترات');
reset role;

select * from finish();
rollback;
