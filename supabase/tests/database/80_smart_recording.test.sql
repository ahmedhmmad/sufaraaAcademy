-- D161 (spec/66 س-ب): الموضع التالي بأمثلة المالك، والاتجاهان، ولا حد 20 صفحة، وخريطة المصحف
begin;
select plan(25);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
-- نص الخطأ مع السبب أو الصلاحية، أو 'no_error'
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
-- نداء create_work لطالب ونوع ومعلم ويوم
create function pg_temp.work(p_student int, p_kind text, p_teacher text default null, p_off int default 0) returns text language sql as $$
  select format('select public.create_work(%L, %L, %L, 4, p_teacher => %L, p_work_date => %L)',
                '51000000-0000-0000-0000-00000000000' || p_student, 'c1000000-0000-0000-0000-00000000000a', p_kind, p_teacher,
                (now() at time zone 'UTC')::date + p_off)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم لم يقر', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'زميل أقر', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب 3', 'student.three', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at)
  select ('51000000-0000-0000-0000-00000000000' || n)::uuid, ('a0000000-0000-0000-0000-00000000001' || n)::uuid,
         'c0000000-0000-0000-0000-00000000000a', current_date - 60
  from generate_series(1, 3) n;
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000004', 'assistant', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date)
  select id, 'c1000000-0000-0000-0000-00000000000a', current_date - 30 from public.students where home_center_id = 'c0000000-0000-0000-0000-00000000000a';
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 30 from generate_series(1, 7) d;
-- الزميل أقرّ اليوم وأمس وقبله
insert into public.teacher_attendance (user_id, center_id, work_date) values
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', (now() at time zone 'UTC')::date),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', (now() at time zone 'UTC')::date - 1),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', (now() at time zone 'UTC')::date - 2);

-- الطالب 1 من الفاتحة (asc)، والطالب 2 من الجزء 30 نزولاً (desc)، وحضورهما اليوم وأمس وقبله
insert into public.student_progress (student_id, center_id, start_juz, current_juz, direction) values
  ('51000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 1, 1, 'asc'),
  ('51000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 30, 30, 'desc')
  on conflict (student_id) do update set start_juz = excluded.start_juz, current_juz = excluded.current_juz, direction = excluded.direction;
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  select s, 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', (now() at time zone 'UTC')::date - d, 'present', 'a0000000-0000-0000-0000-000000000004'
  from unnest(array['51000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000002']::uuid[]) s, generate_series(0, 2) d;
insert into public.student_details (student_id, memorized_juz) values ('51000000-0000-0000-0000-000000000002', 3)
  on conflict (student_id) do update set memorized_juz = 3;

-- فهرس (سورة، آية)
create function pg_temp.ix(p_s int, p_a int) returns int language sql as $$ select first_index + p_a - 1 from ref.surahs where number = p_s $$;

select is(private.juz_start(29), 5242, 'الجزء 29 يبدأ بالملك 1');
select is(private.juz_start(30), 5673, 'والجزء 30 بالنبأ 1');
-- أمثلة المالك في «تصاعدي» (desc): الآيات بترتيبها داخل السورة، والسور من الناس صعوداً
select is(private.next_ayah_idx(pg_temp.ix(79, 46), 'desc'), pg_temp.ix(78, 1), 'النازعات 46 ← النبأ 1');
select is(private.next_ayah_idx(pg_temp.ix(78, 21), 'desc'), pg_temp.ix(78, 22), 'النبأ 21 ← النبأ 22');
select is(private.next_ayah_idx(pg_temp.ix(78, 40), 'desc'), pg_temp.ix(77, 1), 'النبأ 40 ← المرسلات 1');
select is(private.next_ayah_idx(pg_temp.ix(76, 25), 'desc'), pg_temp.ix(76, 26), 'الإنسان 25 ← الإنسان 26');
select is(private.next_ayah_idx(pg_temp.ix(2, 26), 'asc'), pg_temp.ix(2, 27), 'وفي «تنازلي»: البقرة 26 ← البقرة 27');
select ok(private.quran_range_ok(pg_temp.ix(100, 11), pg_temp.ix(97, 1)) and not private.quran_range_ok(pg_temp.ix(78, 30), pg_temp.ix(78, 10)),
  'نطاق من العاديات 11 إلى القدر 1 صالح، وداخل السورة بالعكس غير صالح');

select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is((public.next_work_start('51000000-0000-0000-0000-000000000002') ->> 'start_idx')::int, pg_temp.ix(114, 1), 'بلا سجل في «تصاعدي» من الجزء 30: الناس 1');
select lives_ok($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4,
  p_work_date => (now() at time zone 'UTC')::date - 2, p_start_idx => 8, p_end_idx => 33, p_teacher => 'a0000000-0000-0000-0000-000000000004')$$, 'البقرة 1 إلى 26');
select is((public.next_work_start('51000000-0000-0000-0000-000000000001') ->> 'start_idx')::int, 34, 'التالي البقرة 27');
select lives_ok(format($$select public.create_work('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 100,
  p_work_date => (now() at time zone 'UTC')::date - 2, p_start_idx => %s, p_end_idx => %s, p_teacher => 'a0000000-0000-0000-0000-000000000004')$$,
  pg_temp.ix(100, 11), pg_temp.ix(97, 1)), 'من العاديات 11 إلى القدر 1، وبـ25 صفحة (لا حد 20)');
select is((public.next_work_start('51000000-0000-0000-0000-000000000002') ->> 'start_idx')::int, pg_temp.ix(97, 2), 'التالي القدر 2');
select lives_ok(format($$select public.create_work('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4,
  p_work_date => (now() at time zone 'UTC')::date - 1, p_start_idx => %s, p_end_idx => %s, p_teacher => 'a0000000-0000-0000-0000-000000000004')$$,
  pg_temp.ix(97, 2), pg_temp.ix(97, 5)), 'القدر 2 إلى 5');
select is((public.next_work_start('51000000-0000-0000-0000-000000000002') ->> 'start_idx')::int, pg_temp.ix(96, 1), 'بعد آخر القدر: العلق 1');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 2417,
  p_teacher => 'a0000000-0000-0000-0000-000000000004')$$), 'validation_failed', 'وفوق 604 صفحات مرفوض');

-- خريطة المصحف: المحفوظ قبل الالتحاق آخر 3 أجزاء لمن يحفظ من الناس، وآيات الجزء 30 من النطاق العابر
create temp table m as select public.student_quran_map('51000000-0000-0000-0000-000000000002') j;
select is((select j -> 'previous' from m), '[28, 29, 30]'::jsonb, 'المحفوظ سابقاً: 28 و29 و30');
select is((select (x ->> 'covered')::int from m, jsonb_array_elements(j -> 'juz') x where (x ->> 'juz')::int = 30),
  1 + 8 + 8 + 5, 'آيات الجزء 30 المسجلة: العاديات 11، والزلزلة والبينة كاملتين، والقدر 1 إلى 5');
reset role;

-- طالبة «تنازلي» من تقرير مستورد: «من النساء 24 إلى النساء 65» (النساء 24 أول الجزء 5)
insert into public.monthly_reports (id, circle_id, center_id, teacher_id, period, status) values
  ('e9000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000004', date_trunc('month', current_date - 40)::date, 'draft');
insert into public.monthly_report_rows (report_id, student_id, new_quarters, teacher_notes) values
  ('e9000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000003', 28, 'من النساء24 إلى النساء 65 · الحفظ بالكامل: 30 · أيام الحضور: 3');
insert into public.student_progress (student_id, center_id, start_juz, current_juz, direction) values
  ('51000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 1, 2, 'asc')
  on conflict (student_id) do update set direction = 'asc', current_juz = 2;
select is(private.notes_range('من النساء24 إلى النساء 65 · الحفظ بالكامل: 30'), array[pg_temp.ix(4, 24), pg_temp.ix(4, 65)], 'نطاق التقرير المستورد يُقرأ من الملاحظة');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
create temp table m3 as select public.student_quran_map('51000000-0000-0000-0000-000000000003') j;
select is((select j -> 'previous' from m3), '[1, 2, 3, 4]'::jsonb, 'من وصلت إلى النساء 24 «تنازلي»: الأجزاء 1 إلى 4 محفوظة سابقاً');
select is((select (x ->> 'imported')::int from m3, jsonb_array_elements(j -> 'juz') x where (x ->> 'juz')::int = 5), 65 - 24 + 1, 'وآيات الجزء 5 من المستورد');
select is((select (x ->> 'recorded')::int from m3, jsonb_array_elements(j -> 'juz') x where (x ->> 'juz')::int = 5), 0, 'ولا مسجَّل فيه بعد');
select is((select (j ->> 'current')::int from m3), 5, 'والحالي جزء الموضع التالي (النساء 66) لا العدّاد القديم');
select is((public.next_work_start('51000000-0000-0000-0000-000000000003') ->> 'start_idx')::int, pg_temp.ix(4, 66), 'وبلا عمل مسجَّل: البداية بعد نطاق التقرير المستورد (النساء 66)');
reset role;

-- ب-5: الإحصائيات تشمل شهراً ليس فيه إلا التقرير المستورد (28 ربعاً = 7 صفحات)
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is((select (x ->> 'new_pages')::numeric from jsonb_array_elements((public.get_leaderboard(date_trunc('month', current_date - 40)::date,
            (date_trunc('month', current_date - 40) + interval '1 month - 1 day')::date, null, null) -> 'rows')) x
          where x ->> 'student_id' = '51000000-0000-0000-0000-000000000003'), 7::numeric, 'شهر التقرير المستورد في «الأكثر حفظاً»');
reset role;

select * from finish();
rollback;
