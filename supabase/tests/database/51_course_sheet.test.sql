-- D122: سجل متابعة الدورة: الاستيراد من ملف المعلم، والأعداد الشهرية تحل محل المحسوب، وسورة القراءة الحالية
begin;
select plan(10);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values ('c0000000-0000-0000-0000-00000000000a', 'أبو الدرداء', 'AD', 'PS', 'ILS', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, birth_date) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000002', 'معلم آخر', 'tch.two', 'staff', null),
  ('a0000000-0000-0000-0000-000000000011', 'طارق كامل العربي', 'ms.ah01', 'student', null),
  ('a0000000-0000-0000-0000-000000000012', 'خالد توفيق أبو عاصي', 'ms.ah04', 'student', null);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type) values ('cc000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'دورة التأهيلية', 'course');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', '2026-05-10'),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', '2026-05-10');
insert into public.enrollments (student_id, circle_id, start_date, status) values
  ('51000000-0000-0000-0000-000000000001', 'cc000000-0000-0000-0000-000000000001', '2026-05-10', 'active'),
  ('51000000-0000-0000-0000-000000000002', 'cc000000-0000-0000-0000-000000000001', '2026-05-10', 'active');

create temp table h as select '{"start_date":"2026-05-10","curriculum":"التيسير في علم التجويد","time_text":"من المغرب إلى العشاء","weekdays":[1,3,6],"lessons_done":"12","meetings_count":"12"}'::jsonb j;
create temp table rr as select '[{"row":9,"name":"طارق كامل العربي","birth_date":null,"attendance":10,"absence":2,"surah":"النساء"},
  {"row":12,"name":"خالد توفيق ابو عاصي","birth_date":"1965-09-19","attendance":12,"absence":0,"surah":"النساء"},
  {"row":13,"name":"طالب ليس في الدورة","birth_date":null,"attendance":12,"absence":0,"surah":"النساء"}]'::jsonb j;

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select throws_ok($$ select public.import_course_sheet('cc000000-0000-0000-0000-000000000001', '2026-10-01', (select j from h), (select j from rr), true) $$, 'P0001', null, 'معلم ليس معلمها لا يستورد');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
create temp table pv as select public.import_course_sheet('cc000000-0000-0000-0000-000000000001', '2026-10-01', (select j from h), (select j from rr), false) j;
select is((select j #>> '{rows,1,status}' from pv), 'match', 'الهمزة لا تمنع المطابقة');
select is((select j #>> '{rows,2,status}' from pv), 'not_found', 'من ليس في الدورة يُبيَّن');
select is((select start_date from public.circles where id = 'cc000000-0000-0000-0000-000000000001'), null, 'المعاينة لا تكتب');

select lives_ok($$ select public.import_course_sheet('cc000000-0000-0000-0000-000000000001', '2026-10-01', (select j from h), (select j from rr), true) $$, 'الحفظ');
select is((select start_date || ' ' || curriculum from public.circles where id = 'cc000000-0000-0000-0000-000000000001'), '2026-05-10 التيسير في علم التجويد', 'الترويسة في الدورة');
select is((select count(*)::int from public.circle_schedule_slots where circle_id = 'cc000000-0000-0000-0000-000000000001' and valid_to is null), 3, 'أيام الدورة الثلاثة');

create temp table ex as select private.get_circle_month_export('cc000000-0000-0000-0000-000000000001', '2026-10-01') j;
select is((select x ->> 'attendance_days' || '/' || (x ->> 'absence_days') || ' ' || (x ->> 'current_surah') from ex, jsonb_array_elements(ex.j -> 'rows') x where x ->> 'name' = 'طارق كامل العربي'),
  '10/2 النساء', 'التقرير يعرض أعداد الملف وسورته');
select is((select (j #>> '{report,lessons_done}') || '/' || (j #>> '{report,meetings_count}') || ' ' || (j ->> 'time') from ex), '12/12 من المغرب إلى العشاء', 'الدروس واللقاءات والوقت');
select is((select birth_date from public.profiles where id = 'a0000000-0000-0000-0000-000000000012'), '1965-09-19'::date, 'تاريخ الميلاد يُكمَّل لمن لا تاريخ له');

select * from finish();
rollback;
