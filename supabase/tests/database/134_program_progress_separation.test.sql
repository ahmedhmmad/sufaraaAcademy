-- spec/106: فصل التقدّم بين البرامج. رصد «تحسين التلاوة» لا يدخل إنجاز التحفيظ ولا بدايته، ولكل برنامج بدايته وسجله؛
-- والعمل بلا برنامج (الصفوف القديمة) تحفيظ.
begin;
select plan(34);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;
create function pg_temp.idx(p_surah int, p_ayah int) returns int language sql as $$ select idx::int from ref.quran_ayahs where surah = p_surah and ayah = p_ayah $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, gender, phone) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000004', 'موظف بلا مركز', 'staff.none', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', 'm', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student', 'm', null);
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 90),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 90);
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ1', 'hifz', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 60);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 60),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 60);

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

-- سجل لوحة التسجيل بطلب واحد (circle_work_history): أعمال برنامج الطالب الحالي فقط، بحد لكل طالب، ومعها آخر حفظ جديد
select is(jsonb_array_length(public.circle_work_history('c1000000-0000-0000-0000-00000000000a', array['51000000-0000-0000-0000-000000000001']::uuid[], 12, current_date) -> '51000000-0000-0000-0000-000000000001'), 2,
  'سجل اللوحة: عملا التحفيظ وحدهما (لا تحسين التلاوة)');
select is((public.circle_work_history('c1000000-0000-0000-0000-00000000000a', array['51000000-0000-0000-0000-000000000001']::uuid[], 1, current_date) -> '51000000-0000-0000-0000-000000000001' -> 0 ->> 'end_idx')::int, pg_temp.idx(2, 5),
  'بحد 1: آخر عمل تحفيظ البقرة 5 ولو سُجّل تحسين التلاوة بعده');
savepoint hist;
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx, program) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date - 1, 'review', 1, pg_temp.idx(1, 1), pg_temp.idx(1, 7), null);
select is((select array_agg(x ->> 'kind' order by ord) from jsonb_array_elements(public.circle_work_history('c1000000-0000-0000-0000-00000000000a', array['51000000-0000-0000-0000-000000000001']::uuid[], 1, current_date) -> '51000000-0000-0000-0000-000000000001') with ordinality as t(x, ord)),
  array['review', 'new_memorization'], 'بعد مراجعة أحدث: يُضاف آخر حفظ جديد خارج الحد');
rollback to savepoint hist;
savepoint hist2;
reset role;
update public.enrollments set program = 'tajweed_improvement' where student_id = '51000000-0000-0000-0000-000000000001';
set local role authenticated;
select is((public.circle_work_history('c1000000-0000-0000-0000-00000000000a', array['51000000-0000-0000-0000-000000000001']::uuid[], 12, current_date) -> '51000000-0000-0000-0000-000000000001' -> 0 ->> 'program'), 'tajweed_improvement',
  'برنامجه الحالي تحسين التلاوة: سجله تحسين التلاوة');
select is(jsonb_array_length(public.circle_work_history('c1000000-0000-0000-0000-00000000000a', array['51000000-0000-0000-0000-000000000001']::uuid[], 12, current_date) -> '51000000-0000-0000-0000-000000000001'), 1, 'وحده');
rollback to savepoint hist2;
savepoint hist3;
reset role;
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ2', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ3', 'hifz', 'mixed');
insert into public.enrollments (student_id, circle_id, start_date, program, status, end_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', current_date - 5, 'tajweed_improvement', 'active', null),
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000c', current_date - 4, 'tajweed_improvement', 'transferred', current_date);
set local role authenticated;
select is(jsonb_array_length(public.circle_work_history('c1000000-0000-0000-0000-00000000000a', array['51000000-0000-0000-0000-000000000001']::uuid[], 12, current_date) -> '51000000-0000-0000-0000-000000000001'), 2,
  'تسجيلان نشطان ببرنامجين: سجل لوحة الحلقة ببرنامج تسجيله فيها (التحفيظ)');
select is((public.circle_work_history('c1000000-0000-0000-0000-00000000000b', array['51000000-0000-0000-0000-000000000001']::uuid[], 12, current_date) -> '51000000-0000-0000-0000-000000000001' -> 0 ->> 'program'), 'tajweed_improvement',
  'وفي الحلقة الأخرى ببرنامجها (تحسين التلاوة)');
select is(jsonb_array_length(public.circle_work_history('c1000000-0000-0000-0000-00000000000c', array['51000000-0000-0000-0000-000000000001']::uuid[], 12, current_date) -> '51000000-0000-0000-0000-000000000001'), 2,
  'تسجيل منقول ينتهي اليوم لا يُعتمد (القديم كان يقبله): تحفيظ');
rollback to savepoint hist3;
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select ok(not (public.circle_work_history('c1000000-0000-0000-0000-00000000000a', array['51000000-0000-0000-0000-000000000001']::uuid[], 12, current_date) ? '51000000-0000-0000-0000-000000000001'), 'من لا يقرأ تسميع الطالب لا يرى سجله');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');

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

-- مراجعة في تحسين التلاوة لا تدخل أرباع مراجعة التحفيظ
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, program) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date - 1, 'review', 6, 'tajweed_improvement');
select is((select total_review_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 0::numeric,
  'مراجعة تحسين التلاوة لا تُجمع في مراجعة التحفيظ');

-- من لا يقرأ تقدم الطالب: البداية بالمعامل الجديد مرفوضة
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select isnt(pg_temp.err($$select public.next_work_start('51000000-0000-0000-0000-000000000001', 'tajweed_improvement')$$), 'no_error',
  'next_work_start بالبرنامج: مرفوض لمن لا يقرأ تقدم الطالب');
reset role;

-- طالب برصد تحسين تلاوة وحده وله إتمام قائم من قبل الفصل (قد يكون مؤكَّداً): لا يُحذف، ويظهر في تقرير الأثر
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx, program) values
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date - 2, 'new_memorization', 90, pg_temp.idx(1, 1), pg_temp.idx(2, 141), 'tajweed_improvement');
insert into public.student_juz_completions (student_id, center_id, juz, at_total_quarters, carry_quarters, confirmed_by) values
  ('51000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 1, 80, 0, 'a0000000-0000-0000-0000-000000000003');
select private.recompute_student_progress('51000000-0000-0000-0000-000000000002');
select is((select count(*)::int from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000002' and juz = 1), 1,
  'إعادة الحساب لا تحذف الإتمام القائم');
select is((select last_work_date from public.student_progress where student_id = '51000000-0000-0000-0000-000000000002'), current_date - 2,
  'آخر تاريخ عمل من كل البرامج (آخر نشاط)');
-- محرك الموضع: تحفيظ إلى آخر الجزء الثاني، وتحسين تلاوة للجزء الثالث؛ وإتمامات قائمة من قبل النشر (1 و2 و3) أكّدها المعلم
insert into public.profiles (id, full_name, username, account_kind, gender, phone) values
  ('a0000000-0000-0000-0000-000000000013', 'طالب 3', 'student.three', 'student', 'm', null);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a', current_date - 90);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a', current_date - 60);
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx, program) values
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date - 3, 'new_memorization', 16, pg_temp.idx(1, 1), pg_temp.idx(2, 252), 'hifz'),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date - 2, 'new_memorization', 8, pg_temp.idx(3, 1), pg_temp.idx(3, 92), 'tajweed_improvement');
create function pg_temp.seed3() returns void language sql as $$
  delete from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000003';
  insert into public.student_juz_completions (student_id, center_id, juz, at_total_quarters, carry_quarters, confirmed_by, confirmed_at)
  select '51000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', j, 8 * j, 0, 'a0000000-0000-0000-0000-000000000003', '2026-01-01'
    from generate_series(1, 3) j;
$$;
select pg_temp.seed3();
create function pg_temp.c3() returns text language sql as $$
  select string_agg(juz || '@' || to_char(confirmed_at, 'YYYY-MM-DD'), ',' order by juz)
    from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000003'
$$;

select is((select removed_completions -> 0 ->> 'juz' || '/' || jsonb_array_length(removed_completions)
             from private.program_separation_impact() where student_id = '51000000-0000-0000-0000-000000000003'), '3/1',
  'تقرير الأثر: الإتمام الذي يسنده تحسين التلاوة وحده سيُحذف');
select is((select string_agg(x ->> 'juz', ',') || '|' || min(x ->> 'confirmed_by')
             from private.program_separation_impact() i, jsonb_array_elements(i.unconfirmed_completions) x
            where i.student_id = '51000000-0000-0000-0000-000000000003'),
  '1,2|a0000000-0000-0000-0000-000000000003', 'وما أكّده المعلم ويبقى سيفقد تأكيده');
select is((select new_completed_juz from private.program_separation_impact() where student_id = '51000000-0000-0000-0000-000000000003'), 2,
  'وعدد الأجزاء بعد الفصل');
select is(pg_temp.c3(), '1@2026-01-01,2@2026-01-01,3@2026-01-01', 'تقرير الأثر لا يغيّر البيانات');

select private.apply_program_separation(true);
select is(pg_temp.c3(), '1@2026-01-01,2@2026-01-01,3@2026-01-01', 'التطبيق بالإبقاء: الإتمامات القائمة باقية بتأكيدها');
select pg_temp.seed3();
select private.apply_program_separation(false);
select is(pg_temp.c3() like '1@%,2@%' and pg_temp.c3() not like '%3@%', true, 'التطبيق بلا إبقاء: يُحذف ما لا يسنده التحفيظ');

select * from finish();
rollback;
