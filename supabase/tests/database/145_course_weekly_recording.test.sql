-- spec/115: التسجيل الأسبوعي للمعلم في الدورات
begin;
select plan(43);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('cb000000-0000-0000-0000-000000000001', 'مركز الدورات الأسبوعية', 'CWK', 'EG', 'EGP', 'UTC');
insert into public.centers (name, code, country_code, currency, timezone)
  select 'الركيزة', 'RKZ3', 'EG', 'EGP', 'UTC' where not exists (select 1 from public.centers where code = 'RKZ3');
insert into public.profiles (id, full_name, username, account_kind) values
  ('cb000000-0000-0000-0000-000000000002', 'معلم الدورة', 'test.cwk.teacher', 'staff'),
  ('cb000000-0000-0000-0000-000000000003', 'مدير الدورة', 'test.cwk.admin', 'staff'),
  ('cb000000-0000-0000-0000-000000000004', 'أحمد', 'test.cwk.a', 'student'),
  ('cb000000-0000-0000-0000-000000000005', 'بلال', 'test.cwk.b', 'student'),
  ('cb000000-0000-0000-0000-000000000006', 'معلم آخر', 'test.cwk.other', 'staff');
insert into public.user_global_roles (user_id, role) values ('cb000000-0000-0000-0000-000000000003', 'admin');
insert into public.students (id, profile_id, home_center_id) values
  ('cb000000-0000-0000-0000-000000000014', 'cb000000-0000-0000-0000-000000000004', 'cb000000-0000-0000-0000-000000000001'),
  ('cb000000-0000-0000-0000-000000000015', 'cb000000-0000-0000-0000-000000000005', 'cb000000-0000-0000-0000-000000000001');
insert into public.circles (id, center_id, name, type, start_date) values
  ('cb000000-0000-0000-0000-000000000021', 'cb000000-0000-0000-0000-000000000001', 'دورة التلاوة', 'course', current_date - 60),
  ('cb000000-0000-0000-0000-000000000022', 'cb000000-0000-0000-0000-000000000001', 'دورة تفسير جزء عم', 'course', current_date - 60),
  ('cb000000-0000-0000-0000-000000000023', 'cb000000-0000-0000-0000-000000000001', 'حلقة الفجر', 'hifz', current_date - 60);
insert into public.circles (id, center_id, name, type)
  select 'cb000000-0000-0000-0000-000000000024', id, 'شعبة الركيزة', 'course' from public.centers where code = 'RKZ3';
insert into public.center_memberships (user_id, center_id, role) values
  ('cb000000-0000-0000-0000-000000000002', 'cb000000-0000-0000-0000-000000000001', 'teacher'),
  ('cb000000-0000-0000-0000-000000000006', 'cb000000-0000-0000-0000-000000000001', 'teacher');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from)
  select c, 'cb000000-0000-0000-0000-000000000002', 'main', current_date - 60
    from unnest(array['cb000000-0000-0000-0000-000000000021', 'cb000000-0000-0000-0000-000000000022']::uuid[]) c;
insert into public.enrollments (student_id, circle_id, start_date)
  select s, c, current_date - 60 from unnest(array['cb000000-0000-0000-0000-000000000014', 'cb000000-0000-0000-0000-000000000015']::uuid[]) s,
    unnest(array['cb000000-0000-0000-0000-000000000021', 'cb000000-0000-0000-0000-000000000022']::uuid[]) c;
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'cb000000-0000-0000-0000-000000000021', d, current_date - 60 from unnest(array[1, 3]::smallint[]) d;

create function pg_temp.items(p1 int, a1 int, p2 int, a2 int) returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('student_id', 'cb000000-0000-0000-0000-000000000014', 'days_present', p1, 'days_absent', a1),
                           jsonb_build_object('student_id', 'cb000000-0000-0000-0000-000000000015', 'days_present', p2, 'days_absent', a2))
$$;
create function pg_temp.save(p_lessons text, p_surah int, p_n int, p_items jsonb, p_base int default null) returns jsonb language sql as $$
  select public.record_course_week('cb000000-0000-0000-0000-000000000021', (public.get_course_week('cb000000-0000-0000-0000-000000000021') ->> 'end')::date,
                                   p_lessons, p_surah, p_n, p_items, p_base)
$$;

-- ---------------------------------------------------------------- الافتراضي
select is((select recording_mode from public.circles where id = 'cb000000-0000-0000-0000-000000000021'), 'weekly', 'الدورة الجديدة أسبوعية');
select is((select recording_mode from public.circles where id = 'cb000000-0000-0000-0000-000000000023'), 'daily', 'وحلقة التحفيظ يومية');
select is((select recording_mode from public.circles where id = 'cb000000-0000-0000-0000-000000000024'), 'daily', 'والركيزة مستثناة');
select ok(private.circle_has_surah('cb000000-0000-0000-0000-000000000021'), 'للدورة سورة حالية');
select ok(not private.circle_has_surah('cb000000-0000-0000-0000-000000000022'), 'ولا سورة للتفسير');

set local role authenticated;
select pg_temp.login('cb000000-0000-0000-0000-000000000002');
select throws_ok($$ select public.set_circle_current_surah('cb000000-0000-0000-0000-000000000021', false) $$, 'forbidden', 'المعلم لا يغيّر خيار السورة');
select pg_temp.login('cb000000-0000-0000-0000-000000000003');
select is((public.set_circle_current_surah('cb000000-0000-0000-0000-000000000022', true) ->> 'has_current_surah')::boolean, true, 'والإدارة تغيّره');
select is((public.set_circle_current_surah('cb000000-0000-0000-0000-000000000022', null) ->> 'has_current_surah')::boolean, false, 'ويعود تلقائياً');

-- ---------------------------------------------------------------- الشاشة قبل التسجيل
select pg_temp.login('cb000000-0000-0000-0000-000000000006');
select throws_ok($$ select public.get_course_week('cb000000-0000-0000-0000-000000000021') $$, 'forbidden', 'معلم آخر لا يفتح الأسبوع');
select pg_temp.login('cb000000-0000-0000-0000-000000000002');
select is((public.get_course_week('cb000000-0000-0000-0000-000000000021') ->> 'end')::date, current_date, 'أسبوع جديد ينتهي اليوم');
select is((public.get_course_week('cb000000-0000-0000-0000-000000000021') ->> 'sessions_default')::int, 2, 'واللقاءات من الجدول');
select ok((public.get_course_week('cb000000-0000-0000-0000-000000000021') ->> 'open')::boolean, 'والتسجيل مفتوح');

-- ---------------------------------------------------------------- الرفض لا يحفظ نصف الأسبوع
select throws_like($$ select pg_temp.save('  ', 2, 2, pg_temp.items(2, 0, 2, 0)) $$, '%validation_failed%', 'الدروس المنجزة إلزامية');
select throws_like($$ select pg_temp.save('المدود', 115, 2, pg_temp.items(2, 0, 2, 0)) $$, '%validation_failed%', 'سورة غير موجودة تُرفض');
select throws_like($$ select pg_temp.save('المدود', 2, 2, pg_temp.items(2, 0, 1, 0)) $$, '%validation_failed%', 'مجموع الطالب يساوي عدد اللقاءات');
select throws_like($$ select pg_temp.save('المدود', 2, 2, pg_temp.items(3, -1, 2, 0)) $$, '%validation_failed%', 'ولا عدد سالباً');
select throws_ok($$ select pg_temp.save('المدود', 2, 2, jsonb_build_array(jsonb_build_object('student_id', gen_random_uuid(), 'days_present', 2, 'days_absent', 0))) $$,
  'invalid_state', 'طالب غير مسجّل يلغي الحفظ');
select is((select count(*)::int from public.course_week_records where circle_id = 'cb000000-0000-0000-0000-000000000021'), 0, 'ولم يُحفظ شيء من المحاولات');

-- ---------------------------------------------------------------- الحفظ والتعديل
select lives_ok($$ select pg_temp.save(' أحكام المدود ', 2, 2, pg_temp.items(2, 0, 1, 1)) $$, 'أحمد حاضر وبلال جزئي (غاب 1 من 2)');
select results_eq($$ select days_present::int, days_absent::int from public.weekly_attendance where circle_id = 'cb000000-0000-0000-0000-000000000021' order by student_id $$,
  $$ values (2, 0), (1, 1) $$, 'الحضور محفوظ لكل طالب');
select is(public.get_course_week('cb000000-0000-0000-0000-000000000021') -> 'record' ->> 'lessons', 'أحكام المدود', 'والدروس محفوظة');
select is((public.get_course_week('cb000000-0000-0000-0000-000000000021') -> 'record' ->> 'current_surah')::int, 2, 'والسورة');
select throws_ok($$ select pg_temp.save('آخر', 2, 2, pg_temp.items(2, 0, 2, 0)) $$, 'stale_version', 'لا يُكتب فوق أسبوع لم يُقرأ');
select lives_ok($$ select pg_temp.save('المدود والقلقلة', 3, 5, pg_temp.items(5, 0, 0, 5), 1) $$, 'التعديل بعدد لقاءات يفوق الجدول');
select throws_ok($$ select public.record_course_week('cb000000-0000-0000-0000-000000000023', current_date, 'x', null, 1, pg_temp.items(1, 0, 1, 0)) $$,
  'forbidden', 'معلم الدورة لا يسجّل لحلقة ليست له');

-- التفسير: السورة المرسلة تُهمل
select lives_ok($$ select public.record_course_week('cb000000-0000-0000-0000-000000000022', current_date, 'تفسير النبأ', 78, 1, pg_temp.items(1, 0, 1, 0)) $$, 'أسبوع التفسير');
select is((select current_surah from public.course_week_records where circle_id = 'cb000000-0000-0000-0000-000000000022'), null, 'بلا سورة');

-- ---------------------------------------------------------------- الأسبوع يبقى للتعديل حتى موعد التالي
reset role;
update public.weekly_attendance set week_start = current_date - 11, week_end = current_date - 5 where circle_id = 'cb000000-0000-0000-0000-000000000021';
update public.course_week_records set week_start = current_date - 11, week_end = current_date - 5 where circle_id = 'cb000000-0000-0000-0000-000000000021';
set local role authenticated;
select is((public.get_course_week('cb000000-0000-0000-0000-000000000021') ->> 'end')::date, current_date - 5, 'قبل الموعد: يظهر الأسبوع الأخير');
select lives_ok($$ select pg_temp.save('معدّل', 3, 2, pg_temp.items(2, 0, 0, 2),
  (select version from public.course_week_records where circle_id = 'cb000000-0000-0000-0000-000000000021')) $$, 'ويعدّله المعلم بعد 5 أيام');
reset role;
update public.weekly_attendance set week_start = current_date - 13, week_end = current_date - 7 where circle_id = 'cb000000-0000-0000-0000-000000000021';
update public.course_week_records set week_start = current_date - 13, week_end = current_date - 7 where circle_id = 'cb000000-0000-0000-0000-000000000021';
set local role authenticated;
select is((public.get_course_week('cb000000-0000-0000-0000-000000000021') ->> 'end')::date, current_date, 'وبعد 7 أيام أسبوع جديد');
select is((public.get_course_week('cb000000-0000-0000-0000-000000000021') ->> 'previous_surah')::int, 3, 'وسورته من السابق');

-- ---------------------------------------------------------------- التقارير تجمع اليومي والأسبوعي مرة واحدة
reset role;
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by) values
  ('cb000000-0000-0000-0000-000000000015', 'cb000000-0000-0000-0000-000000000021', 'cb000000-0000-0000-0000-000000000001', current_date - 20, 'present', 'cb000000-0000-0000-0000-000000000002');
set local role authenticated;
select pg_temp.login('cb000000-0000-0000-0000-000000000003');
select results_eq($$ select (x ->> 'present')::int, (x ->> 'absent')::int, (x ->> 'last_absent')::date
    from jsonb_array_elements(public.student_attendance_report(null, 'cb000000-0000-0000-0000-000000000021', null, current_date - 30, current_date) -> 'students') x
   order by x ->> 'name' $$, $$ values (2, 0, null::date), (1, 2, current_date - 7) $$, 'سجل حضور الطلاب');
select is((select sum((d ->> 'present')::int + (d ->> 'absent')::int)::int
    from jsonb_array_elements(public.student_attendance_report(null, 'cb000000-0000-0000-0000-000000000021', null, current_date - 30, current_date) -> 'days') d), 5, 'وتجميعه اليومي');
select is(public.get_student_attendance_summary('cb000000-0000-0000-0000-000000000015') ->> 'absent', '2', 'ملخص الطالب');
select is((select (x ->> 'att_present')::int || '/' || (x ->> 'att_total') from jsonb_array_elements(public.center_overview(current_date - 30, current_date) -> 'centers') x
            where x ->> 'id' = 'cb000000-0000-0000-0000-000000000001'), '5/7', 'مؤشر المركز');
select is((private.circle_achievement('cb000000-0000-0000-0000-000000000021') ->> 'attendance_rate')::int, 60, 'نسبة حضور الدورة');
select is((select x ->> 'current_surah' from jsonb_array_elements(private.get_circle_month_export('cb000000-0000-0000-0000-000000000021',
            date_trunc('month', current_date - 7)::date) -> 'rows') x limit 1), (select name_ar from ref.surahs where number = 3), 'سورة الدورة في التقرير الشهري');
select is(private.get_circle_month_export('cb000000-0000-0000-0000-000000000021', date_trunc('month', current_date - 7)::date) -> 'weeks' -> 0 ->> 'lessons', 'معدّل', 'ودروس أسابيعها');

-- رسالة ولي الأمر
reset role;
insert into public.guardian_wa_queue (id, student_id, circle_id, center_id, work_date, due_at, requested_by) values
  ('cb000000-0000-0000-0000-0000000000a1', 'cb000000-0000-0000-0000-000000000015', 'cb000000-0000-0000-0000-000000000021', 'cb000000-0000-0000-0000-000000000001', current_date - 7, now(), 'cb000000-0000-0000-0000-000000000002');
select is(private.guardian_wa_payload('cb000000-0000-0000-0000-0000000000a1') -> 'week' ->> 'days_absent', '2', 'رسالة ولي الأمر تحمل حضور الأسبوع');

-- ---------------------------------------------------------------- أيام سُجّلت يومياً قبل التحويل لا تُحسب مرتين
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by) values
  ('cb000000-0000-0000-0000-000000000014', 'cb000000-0000-0000-0000-000000000021', 'cb000000-0000-0000-0000-000000000001', current_date - 2, 'present', 'cb000000-0000-0000-0000-000000000002');
set local role authenticated;
select pg_temp.login('cb000000-0000-0000-0000-000000000002');
select ok(not (public.get_course_week('cb000000-0000-0000-0000-000000000021') ->> 'open')::boolean, 'الأسبوع المتداخل مع اليومي لم يُفتح');
select is((public.get_course_week('cb000000-0000-0000-0000-000000000021') ->> 'next_due')::date, current_date + 5, 'وموعده بعد 7 أيام من آخر يوم');
select throws_ok($$ select pg_temp.save('مبكر', 3, 2, pg_temp.items(2, 0, 2, 0)) $$, 'invalid_state', 'والحفظ مرفوض');

-- الحذف النهائي يشمل أسابيع الدورة
reset role;
update public.enrollments set status = 'ended', end_date = current_date where circle_id = 'cb000000-0000-0000-0000-000000000022';
set local role authenticated;
select pg_temp.login('cb000000-0000-0000-0000-000000000003');
select lives_ok($$ select private.delete_circle('cb000000-0000-0000-0000-000000000022', true) $$, 'حذف دورة لها أسابيع');
select * from finish();
rollback;
