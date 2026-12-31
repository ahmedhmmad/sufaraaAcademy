-- إصلاح D80: إسناد معلمَين أساسيين في اليوم نفسه: تقرير الشهر باسم المستمر وواتسابه وأيام غيابه، لا باسم من استُبدل.
begin;
select plan(8);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.m0() returns date language sql as $$ select (date_trunc('month', current_date) - interval '1 month')::date $$;
create function pg_temp.ex(p_circle text, p_period date default pg_temp.m0()) returns jsonb language sql as $$
  select public.get_circle_month_export(p_circle::uuid, p_period)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000003', 'محفظ مستبدل', 'teacher.old', 'staff', '+201000000003'),
  ('a0000000-0000-0000-0000-000000000004', 'محفظ مستمر', 'teacher.new', 'staff', '+201000000004');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'استبدال فوري', 'hifz'),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'انتهيا في اليوم نفسه', 'hifz'),
  ('c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'تغيّر منتصف الشهر', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from, valid_to, created_at) values
  -- 1: كما في الإنتاج: مستمر سابق، ثم إسناد خاطئ صُحِّح بعد 9 ثوانٍ
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000004', 'main', pg_temp.m0() - 2, pg_temp.m0() - 1, now() - interval '3 days'),
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'main', pg_temp.m0(), pg_temp.m0(), now() - interval '9 seconds'),
  ('c1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000004', 'main', pg_temp.m0(), null, now()),
  -- 2: بدآ وانتهيا في اليوم نفسه: الأحدث إدخالاً
  ('c1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003', 'main', pg_temp.m0(), pg_temp.m0(), now() - interval '9 seconds'),
  ('c1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004', 'main', pg_temp.m0(), pg_temp.m0(), now()),
  -- 3: القاعدة القائمة لا تتغير: الأحدث بدايةً في الشهر
  ('c1000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', 'main', pg_temp.m0() - 40, pg_temp.m0() + 9, now() - interval '3 days'),
  ('c1000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000004', 'main', pg_temp.m0() + 10, null, now());
insert into public.circle_schedule_slots (circle_id, weekday, valid_from, start_time, end_time)
  select 'c1000000-0000-0000-0000-000000000001', d, current_date - 400, '16:00', '18:00' from generate_series(1, 7) d;
-- المستمر حضر ثلاثة أيام، والمستبدل لم يحضر
insert into public.teacher_attendance (user_id, center_id, work_date, status, source)
  select 'a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', pg_temp.m0() + n, 'present', 'self' from generate_series(0, 2) n;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.ex('c1000000-0000-0000-0000-000000000001') #>> '{teacher,name}', 'محفظ مستمر', 'التقرير باسم المستمر لا من استُبدل في يومه');
select is(pg_temp.ex('c1000000-0000-0000-0000-000000000001') #>> '{teacher,whatsapp}', '+201000000004', 'ورقمه');
select is((pg_temp.ex('c1000000-0000-0000-0000-000000000001') ->> 'teacher_absent_days')::int,
          (pg_temp.ex('c1000000-0000-0000-0000-000000000001') ->> 'working_days')::int - 3, 'وأيام الغياب من حضوره هو');
select is((select x ->> 'teacher' from jsonb_array_elements(public.month_export_circles(pg_temp.m0())) x where x ->> 'name' = 'استبدال فوري'),
          'محفظ مستمر', 'وقائمة تصدير التقارير كذلك');
select is(pg_temp.ex('c1000000-0000-0000-0000-000000000002') #>> '{teacher,name}', 'محفظ مستمر', 'وإن انتهيا في اليوم نفسه فالأحدث إدخالاً');
select is(pg_temp.ex('c1000000-0000-0000-0000-000000000003') #>> '{teacher,name}', 'محفظ مستمر', 'والتغيير منتصف الشهر: الأحدث بدايةً كما كان');
select is(pg_temp.ex('c1000000-0000-0000-0000-000000000003', (pg_temp.m0() - interval '1 month')::date) #>> '{teacher,name}', 'محفظ مستبدل', 'والشهر السابق بمعلمه حينها');
reset role;
select is(has_function_privilege('authenticated', 'private.circle_month_main_teacher(uuid, date, date)', 'execute'), false, 'والدالة الداخلية تبقى بلا صلاحية تنفيذ مباشرة');

select * from finish();
rollback;
