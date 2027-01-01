-- «الحفظ بالكامل» لمن يحفظ من الناس: الاتجاه من الرصد ما لم يُضبط، والبداية تنتقل مع تغيّر الاتجاه.
begin;
select plan(16);
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000001', 'مدير', 'dir.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'academy_director');
insert into public.profiles (id, full_name, username, account_kind, gender)
  select ('a0000000-0000-0000-0000-0000000000' || n)::uuid, 'طالبة ' || n, 'student.' || n, 'student', 'f' from generate_series(11, 19) n;
insert into public.students (id, profile_id, home_center_id, joined_at)
  select ('51000000-0000-0000-0000-0000000000' || n)::uuid, ('a0000000-0000-0000-0000-0000000000' || n)::uuid,
         'c0000000-0000-0000-0000-00000000000a', current_date - 90 from generate_series(11, 19) n;
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz', 'mixed');
create function pg_temp.sid(n int) returns uuid language sql as $$ select ('51000000-0000-0000-0000-0000000000' || n)::uuid $$;
create function pg_temp.ix(s int, a int) returns int language sql as $$ select idx::int from ref.quran_ayahs where surah = s and ayah = a $$;
create function pg_temp.work(n int, ago int, s1 int, a1 int, s2 int, a2 int) returns void language sql as $$
  insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx)
  values (pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
          'a0000000-0000-0000-0000-000000000001', current_date - ago, 'new_memorization', 4, pg_temp.ix(s1, a1), pg_temp.ix(s2, a2)) $$;
create function pg_temp.st(n int) returns text language sql as $$
  select direction || '/' || start_juz || '/' || juz_completed_count from public.student_progress where student_id = pg_temp.sid(n) $$;
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-000000000001","aal":"aal2","role":"authenticated"}', true);

-- الرصد اليومي وحده
select pg_temp.work(11, 9, 114, 1, 114, 6);
select is(pg_temp.st(11), 'desc/30/0', 'أول رصد الناس: من الناس، ولا جزء تام');
select pg_temp.work(11, 8, 113, 1, 113, 5), pg_temp.work(11, 1, 91, 1, 91, 15);
select is(pg_temp.st(11), 'desc/30/0', 'من الناس إلى الشمس سورةً سورة: لا جزء تام (كان 29)');
select pg_temp.work(12, 3, 114, 1, 91, 15);
select is(pg_temp.st(12), 'desc/30/0', 'ونطاق واحد من الناس إلى الشمس كذلك');
select pg_temp.work(12, 1, 90, 1, 77, 50);
select is(pg_temp.st(12), 'desc/30/1', 'وإذا بلغ المرسلات أتمّ جزء عمّ وحده');

-- من الفاتحة يبقى كما هو
select pg_temp.work(13, 5, 1, 1, 2, 141), pg_temp.work(13, 4, 2, 142, 2, 252);
select is(pg_temp.st(13), 'asc/1/2', 'من الفاتحة: كما كان');
select pg_temp.work(14, 9, 66, 1, 67, 30), pg_temp.work(14, 8, 78, 1, 80, 42), pg_temp.work(14, 7, 79, 1, 79, 46);
select is(pg_temp.st(14), 'asc/1/29', 'تنازلي بلغ جزء عمّ وأعاد سورة: يبقى 29');
select pg_temp.work(15, 9, 78, 1, 114, 6), pg_temp.work(15, 8, 1, 1, 2, 20);
select is(split_part(pg_temp.st(15), '/', 1), 'asc', 'الدوران من الناس إلى الفاتحة ليس دليلاً على العكس');

-- لا يُرفع عدد الأجزاء بلا سند
select pg_temp.work(17, 5, 3, 1, 3, 20), pg_temp.work(17, 4, 2, 1, 2, 20);
select is(split_part(pg_temp.st(17), '/', 1), 'asc', 'آل عمران ثم البقرة بلا تصريح: لا يصير 29 جزءاً');
insert into public.student_details (student_id, memorized_juz) values (pg_temp.sid(18), 29);
select pg_temp.work(18, 5, 3, 1, 3, 20), pg_temp.work(18, 4, 2, 1, 2, 20);
select is(pg_temp.st(18), 'desc/30/29', 'ومع تصريح بـ29 جزءاً: من الناس');

-- تغيير الاتجاه بلا بداية (رفع تقرير المعلم)
select pg_temp.work(16, 3, 91, 1, 91, 15);
select is(pg_temp.st(16), 'asc/30/0', 'سورة واحدة في جزء عمّ لا تدل على الاتجاه، وتبدأ من الجزء 30 (D311)');
select private.save_student_progress_core(pg_temp.sid(16), 'desc', null, null, null);
select is(pg_temp.st(16), 'desc/30/0', 'تغيّر الاتجاه وحده: البداية 30 ولا جزء تام (كان الجزء الأول)');
select private.save_student_progress_core(pg_temp.sid(16), 'asc', null, null, null);
select is(split_part(pg_temp.st(16), '/', 2), '1', 'والعكس يعيد البداية إلى 1');
select private.save_student_progress_core(pg_temp.sid(16), 'desc', 29, null, null);
select is(split_part(pg_temp.st(16), '/', 2), '29', 'والبداية المكتوبة تُحترم');

-- الضبط الصريح لا يغيّره الاستنتاج
select private.save_student_progress_core(pg_temp.sid(12), 'asc', 1, null, null);
select is(split_part(pg_temp.st(12), '/', 1), 'asc', 'ما ضُبط صراحةً لا يُستنتج غيره');
select pg_temp.work(12, 0, 76, 1, 76, 31);
select is(split_part(pg_temp.st(12), '/', 1), 'asc', 'ولا بعد رصد جديد');
select ok(not has_function_privilege('authenticated', 'private.work_suggests_desc(uuid)', 'execute'), 'دالة الاستنتاج داخلية');
select * from finish();
rollback;
