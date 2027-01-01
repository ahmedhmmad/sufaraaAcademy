-- D311: من بدأ رصده في جزء عمّ بلا أجزاء مصرَّح بها يبدأ من الجزء 30.
begin;
select plan(11);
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


select pg_temp.work(11, 9, 78, 1, 78, 40), pg_temp.work(11, 8, 79, 1, 80, 42);
select is(pg_temp.st(11), 'asc/30/0', 'من النبأ نزولاً: لا جزء تام (كان 29)');
select pg_temp.work(11, 7, 81, 1, 114, 6);
select is(pg_temp.st(11), 'asc/30/1', 'وإذا أتمّ جزء عمّ: جزء واحد');
select pg_temp.work(11, 6, 67, 1, 67, 20);
select is(pg_temp.st(11), 'desc/30/1', 'ثم تبارك: يبقى جزءاً واحداً لا 29');
select pg_temp.work(12, 9, 78, 1, 114, 6), pg_temp.work(12, 8, 1, 1, 2, 20);
select is(pg_temp.st(12), 'asc/30/1', 'ومن أتمّ عمّ ثم بدأ من الفاتحة: جزء عمّ وحده');
select pg_temp.work(13, 9, 92, 1, 92, 21);
select is(pg_temp.st(13), 'asc/30/0', 'سورة واحدة في جزء عمّ: لا جزء تام');
insert into public.student_details (student_id, memorized_juz) values (pg_temp.sid(14), 29), (pg_temp.sid(15), 1);
select pg_temp.work(14, 9, 78, 1, 78, 40), pg_temp.work(15, 9, 78, 1, 78, 40);
select is(pg_temp.st(14), 'asc/1/29', 'المصرَّح له بـ29 جزءاً يبقى كما هو');
select is(pg_temp.st(15), 'asc/30/0', 'والمصرَّح له بجزء واحد لا يسند 29');
select pg_temp.work(16, 9, 67, 1, 67, 30), pg_temp.work(16, 8, 78, 1, 78, 40);
select is(pg_temp.st(16), 'asc/1/29', 'من بلغ جزء عمّ من تبارك نزولاً: لا يُمس');
select private.save_student_progress_core(pg_temp.sid(13), 'asc', 1, null, null);
select is(pg_temp.st(13), 'asc/1/29', 'وما ضُبط صراحةً يُحترم');
select pg_temp.work(17, 9, 114, 1, 110, 3);
select is(pg_temp.st(17), 'desc/30/0', 'ومن الناس صعوداً كما في D310');
select ok(not has_function_privilege('authenticated', 'private.inferred_plan(uuid, text, int)', 'execute'), 'الدالة داخلية');
select * from finish();
rollback;
