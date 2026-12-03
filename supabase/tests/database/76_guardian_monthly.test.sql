-- D157: زر «إرسال لولي الأمر» الشهري عبر مسار D146 (الطابور والمؤقّت وSendWhats)
begin;
select plan(16);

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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then coalesce(v_detail::jsonb ->> 'reason', v_detail::jsonb ->> 'permission') end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'tch.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'tch.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب', 'stu.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب بلا رقم', 'stu.two', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة ب', 'hifz', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 30);
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a');
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 20),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 20);
insert into public.student_details (student_id, guardian_phone) values ('51000000-0000-0000-0000-000000000001', '+970599000001');
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  select '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', d, s, 'a0000000-0000-0000-0000-000000000003'
  from (values (current_date, 'present'), (current_date - 1, 'absent')) v(d, s)
  where date_trunc('month', d) = date_trunc('month', current_date);
update public.app_settings set value = jsonb_set(value, '{enabled}', 'true') where key = 'guardian_wa';

select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(public.guardian_monthly_status('51000000-0000-0000-0000-000000000001'), null, 'معلم حلقة أخرى لا يرى الزر');
select is(pg_temp.err($$ select public.queue_guardian_monthly('51000000-0000-0000-0000-000000000001') $$), 'forbidden|recitation.write', 'ولا يرسل');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is((public.guardian_monthly_status('51000000-0000-0000-0000-000000000001') ->> 'has_phone')::boolean, true, 'معلم الحلقة يرى الزر مفعّلاً');
select is(pg_temp.err($$ select public.queue_guardian_monthly('51000000-0000-0000-0000-000000000002') $$), 'invalid_state|guardian_wa_no_phone', 'لا رقم: لا إرسال');
select is(public.queue_guardian_monthly('51000000-0000-0000-0000-000000000001') ->> 'status', 'pending', 'يُدرج في الانتظار');
select lives_ok($$ select public.queue_guardian_monthly('51000000-0000-0000-0000-000000000001') $$, 'والضغط مرة ثانية لا يكرره');
select lives_ok($$ select public.queue_guardian_summary('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date) $$, 'واليومي مستقل عنه');
reset role;
select is((select count(*)::int from public.guardian_wa_queue where student_id = '51000000-0000-0000-0000-000000000001' and status = 'pending'), 2, 'شهري واحد ويومي واحد');

-- المؤقّت يحجز الشهري فوراً (اليومي ينتظر مدة التأجيل)
create temp table claimed as select x from jsonb_array_elements(private.guardian_wa_claim('B1')) x;
select is((select count(*)::int from claimed), 1, 'المؤقّت يحجز الشهري وحده الآن');
select is((select x ->> 'kind' from claimed), 'monthly', 'من نوع شهري');
select is((select (x -> 'monthly' -> 'attendance' ->> 'present')::int + (x -> 'monthly' -> 'attendance' ->> 'absent')::int from claimed),
  (select count(*)::int from public.student_attendance where student_id = '51000000-0000-0000-0000-000000000001'), 'بحضور الشهر عدداً');
select is((select x ->> 'phone' from claimed), '+970599000001', 'إلى رقم ولي الأمر');

-- D195: مكوّنات التقرير الشهري بدفتر المعلم (أجزاء محفوظة، مراجعة الشهر، أيام الحضور من أيام الحلقة، المركز، اسم المعلم)
select ok((select x -> 'monthly' ? 'memorized_juz' and x -> 'monthly' ? 'month_review_quarters' and x -> 'monthly' ? 'recorded_days' and x -> 'monthly' ? 'present_days' from claimed), 'الحمولة الشهرية تحمل مكوّنات D195');
select ok((select x -> 'monthly' ? 'month_reading_quarters' and x -> 'monthly' ? 'month_tathbeet_quarters' from claimed), 'D247: وقراءة الشهر وتثبيته');
select cmp_ok((select (x -> 'monthly' ->> 'present_days')::int from claimed), '<=', (select (x -> 'monthly' ->> 'recorded_days')::int from claimed), 'أيام حضوره لا تتجاوز أيام الحلقة');
select ok((select x ->> 'center' is not null from claimed), 'اسم المركز في الحمولة');

select * from finish();
rollback;
