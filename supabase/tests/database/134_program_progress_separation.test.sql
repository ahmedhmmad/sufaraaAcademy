-- spec/106: فصل التقدّم بين البرامج. رصد «تحسين التلاوة» لا يدخل إنجاز التحفيظ ولا بدايته، ولكل برنامج بدايته وسجله؛
-- والعمل بلا برنامج (الصفوف القديمة) تحفيظ.
begin;
select plan(15);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.idx(p_surah int, p_ayah int) returns int language sql as $$ select idx::int from ref.quran_ayahs where surah = p_surah and ayah = p_ayah $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, gender, phone) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', 'm', null);
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 90);
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 60);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 60);

-- تحفيظ: الفاتحة (صف قديم بلا برنامج)، ثم البقرة 1–5؛ ثم تحسين تلاوة البقرة 6–156 (يتجاوز آخر الجزء الأول)
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx, program) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date - 3, 'new_memorization', 1, pg_temp.idx(1, 1), pg_temp.idx(1, 7), null);
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx, program) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date - 2, 'new_memorization', 1, pg_temp.idx(2, 1), pg_temp.idx(2, 5), 'hifz');
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx, program) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date - 1, 'new_memorization', 10, pg_temp.idx(2, 6), pg_temp.idx(2, 156), 'tajweed_improvement');

select ok(private.work_counts_as_hifz(null) and private.work_counts_as_hifz('hifz') and not private.work_counts_as_hifz('tajweed_improvement'),
  'العمل بلا برنامج تحفيظ، وتحسين التلاوة ليس تحفيظاً');
select is((select total_new_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 2::numeric,
  'أرباع الحفظ الجديد: التحفيظ وحده (لا يُجمع تحسين التلاوة)');
select is((select count(*)::int from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000001'), 0,
  'رصد تحسين التلاوة بعد آخر الجزء الأول لا يُتمّه');
select is((select current_juz from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 1::smallint, 'والجزء الحالي الأول');
select is(private.student_last_idx('51000000-0000-0000-0000-000000000001'), pg_temp.idx(2, 5), 'آخر موضع التحفيظ البقرة 5');
select is((select count(*)::int from private.quran_map_ranges('51000000-0000-0000-0000-000000000001') where src = 'recorded'), 2,
  'خريطة الحفظ: نطاقات التحفيظ وحدها');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.next_work_start('51000000-0000-0000-0000-000000000001', 'hifz') ->> 'start_idx')::int, pg_temp.idx(2, 6), 'بداية التحفيظ: البقرة 6');
select is((public.next_work_start('51000000-0000-0000-0000-000000000001') ->> 'start_idx')::int, pg_temp.idx(2, 6), 'والاستدعاء القديم بمعامل واحد = التحفيظ');
select is((public.next_work_start('51000000-0000-0000-0000-000000000001', 'tajweed_improvement') ->> 'start_idx')::int, pg_temp.idx(2, 157),
  'بداية تحسين التلاوة: البقرة 157');
select is((public.list_student_work('51000000-0000-0000-0000-000000000001', 30, null, 'tajweed_improvement') -> 'items' -> 0 ->> 'program'),
  'tajweed_improvement', 'سجل تحسين التلاوة: عمله');
select is(jsonb_array_length(public.list_student_work('51000000-0000-0000-0000-000000000001', 30, null, 'tajweed_improvement') -> 'items'), 1, 'وحده');
select is(jsonb_array_length(public.list_student_work('51000000-0000-0000-0000-000000000001', 30, null, 'hifz') -> 'items'), 2,
  'سجل التحفيظ: عملان (ومنهما الصف بلا برنامج)');
select is(jsonb_array_length(public.list_student_work('51000000-0000-0000-0000-000000000001', 30, null) -> 'items'), 3, 'والاستدعاء القديم بثلاثة معاملات: الكل');
reset role;

-- عاد إلى التحفيظ: يكمل من آخر التحفيظ لا من آخر تحسين التلاوة
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx, program) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date, 'new_memorization', 1, pg_temp.idx(2, 6), pg_temp.idx(2, 10), 'hifz');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((public.next_work_start('51000000-0000-0000-0000-000000000001', 'hifz') ->> 'start_idx')::int, pg_temp.idx(2, 11),
  'تحفيظ ← تحسين ← تحفيظ: البداية البقرة 11');
reset role;
select is((select total_new_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 3::numeric,
  'والأرباع: التحفيظ وحده');

select * from finish();
rollback;
