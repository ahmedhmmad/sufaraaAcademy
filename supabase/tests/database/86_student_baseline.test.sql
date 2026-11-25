-- D173 م-3 (spec/71): نقطة الانطلاق. الأساس من الاتجاه والبداية وآخر موضع؛ الإتمامات تُعاد منه؛ والحفظ الجديد بعده
-- = الأساس + المسجَّل من تاريخ الانطلاق، والإجماليات المستوردة قبله لا تُحسب. للإدارة العامة وحدها، وبتجربة أولاً.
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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, gender, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير الأكاديمية', 'dir.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم 1', 'teacher.one', 'staff', null, null),
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', 'm', null),
  ('a0000000-0000-0000-0000-000000000012', 'طالب 2', 'student.two', 'student', 'm', null);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'academy_director');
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
-- إجمالي مستورد كبير قبل الانطلاق بالاتجاه الافتراضي (تصاعدي من 1): 300 ربع = إتمامات خاطئة
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, note) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000001', current_date - 40, 'new_memorization', 300, 'إجمالي أكتوبر من تقرير الحلقة');
-- الطالب الأول: تصاعدي من الناس (desc من 30)، وآخر موضعه أول سورة المجادلة (الجزء 28): أتمّ 30 و29
insert into public.student_progress (student_id, center_id, start_juz, direction, current_juz) values
  ('51000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 30, 'desc', 30)
  on conflict (student_id) do update set start_juz = 30, direction = 'desc';
insert into public.student_position_marks (student_id, end_idx) values
  ('51000000-0000-0000-0000-000000000001', (select first_index from ref.surahs where number = 58));

create temp table t (k text, v jsonb);
grant all on t to authenticated;

-- ===== المعلم لا يطبّق =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.apply_baselines(null, current_date - 10, false)$$), 'forbidden|actor_not_admin', 'المعلم لا يطبّق نقطة الانطلاق');
reset role;

-- ===== التجربة لا تكتب =====
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into t select 'dry', public.apply_baselines('c1000000-0000-0000-0000-00000000000a', current_date - 10, false);
reset role;
select is((select v -> 'counts' ->> 'would_apply' from t where k = 'dry'), '1', 'التجربة: طالب يُطبَّق عليه');
select is((select v -> 'counts' ->> 'no_position' from t where k = 'dry'), '1', 'وطالب بلا موضع يُذكر ولا يُمس');
select is((select count(*)::int from public.student_baselines), 0, 'التجربة لا تكتب');
select is((select r ->> 'completed_juz' from t, jsonb_array_elements(v -> 'rows') r where k = 'dry' and r ->> 'student_id' = '51000000-0000-0000-0000-000000000001'),
  '2', 'التجربة تحسب: جزءان متمَّان قبل جزء الموضع (30 و29)');

-- ===== التطبيق =====
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into t select 'apply', public.apply_baselines('c1000000-0000-0000-0000-00000000000a', current_date - 10, true);
reset role;
select is((select v -> 'counts' ->> 'applied' from t where k = 'apply'), '1', 'طُبِّق');
select is((select array_agg(juz order by juz) from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000001'),
  array[29, 30]::smallint[], 'الإتمامات من الأساس بالاتجاه الصحيح (لا من الإجمالي المستورد)');
select is((select current_juz from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 28::smallint, 'الجزء الحالي جزء الموضع');
select is((select total_new_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'),
  (select base_quarters from public.student_baselines where student_id = '51000000-0000-0000-0000-000000000001'),
  'الحفظ الجديد = الأساس وحده (الإجمالي المستورد قبل الانطلاق لا يُحسب)');
select ok((select in_juz_quarters between 0 and 80 from public.student_baselines where student_id = '51000000-0000-0000-0000-000000000001'), 'تقدير ما حُفظ من جزء الموضع ضمن حدّه');

-- ===== بعد الانطلاق: الرصد يُضاف إلى الأساس =====
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date - 5, 'new_memorization', 4);
select is((select total_new_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'),
  (select base_quarters + 4 from public.student_baselines where student_id = '51000000-0000-0000-0000-000000000001'),
  'الرصد بعد الانطلاق يُضاف إلى الأساس');
select is((select count(*)::int from public.student_baselines where student_id = '51000000-0000-0000-0000-000000000002'), 0,
  'الطالب بلا موضع: بلا أساس ولا يُمس');
select is((select count(*)::int from audit.audit_log where action = 'student_baseline_applied'), 1, 'في التدقيق');
select is(public.next_work_start('51000000-0000-0000-0000-000000000001') ->> 'last_end_idx',
  (select first_index::text from ref.surahs where number = 58), '«من أين يبدأ» من آخر موضع');

-- ===== جودة البيانات: للإدارة =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.data_quality_summary()$$), 'forbidden', 'المعلم لا يرى قائمة الإعداد');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select ok((public.data_quality_summary() ? 'no_position_by_circle') and (public.data_quality_summary() ->> 'baselines')::int >= 1, 'المدير يرى القائمة وجاهزية نقطة الانطلاق');
reset role;

select * from finish();
rollback;
