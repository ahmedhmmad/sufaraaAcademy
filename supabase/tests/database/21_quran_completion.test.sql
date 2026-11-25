-- D78: إتمام القرآن = الأجزاء الثلاثون، ودعم الحفظ التصاعدي والتنازلي (والتسلسل يدور من نقطة البداية)
-- الحدود في هذا المركز صغيرة للاختبار: الجزء 4 أرباع، والجزء 30 ستة أرباع
begin;
select plan(26);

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
-- سجل حفظ جديد مباشر (الـ trigger يعيد الحساب)؛ كل سجل بيوم مختلف (D69)
create function pg_temp.memorize(p_student uuid, p_quarters int, p_days_ago int) returns void language sql as $$
  insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters)
  values (p_student, 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
          'a0000000-0000-0000-0000-000000000001', current_date - p_days_ago, 'new_memorization', p_quarters)
$$;
create function pg_temp.sp(p_student uuid) returns public.student_progress language sql as $$
  select * from public.student_progress where student_id = p_student
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, settings) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', '{"juz_quarters": 4, "last_juz_quarters": 6}');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب تصاعدي من 26', 'st.asc26', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب تنازلي من 30', 'st.desc30', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب تنازلي من 5', 'st.desc5', 'student'),
  ('a0000000-0000-0000-0000-000000000014', 'طالب جديد', 'st.new', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000014', 'c0000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة', 'hifz');
insert into public.enrollments (student_id, circle_id, start_date)
  select id, 'c1000000-0000-0000-0000-00000000000a', current_date - 400 from public.students;
insert into public.student_progress (student_id, center_id, start_juz, direction, current_juz) values
  ('51000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 26, 'asc', 26),
  ('51000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 30, 'desc', 30),
  ('51000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 5, 'desc', 5);

-- ======================= التسلسل =======================
select is(private.juz_at(26, 'asc', 5), 1::smallint, 'تصاعدي من 26: بعد الجزء 30 يأتي الجزء 1');
select is(private.juz_at(5, 'desc', 5), 30::smallint, 'تنازلي من 5: بعد الجزء 1 يأتي الجزء 30');
select is((select count(distinct private.juz_at(17, d, k)) from generate_series(0, 29) k, (values ('asc'), ('desc')) v(d))::int, 30,
  'التسلسل في الاتجاهين يغطي الأجزاء الثلاثين');

-- ======================= تصاعدي من 26: إتمام الجزء 30 ليس ختماً =======================
select pg_temp.memorize('51000000-0000-0000-0000-000000000001', 22, 10); -- 26..29 (4×4) + 30 (6)
select is((pg_temp.sp('51000000-0000-0000-0000-000000000001')).juz_completed_count::int, 5, 'خمسة أجزاء: 26 إلى 30');
select ok(exists (select 1 from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000001' and juz = 30),
  'الجزء 30 أُتم آلياً (ليس آخر التسلسل)');
select is((pg_temp.sp('51000000-0000-0000-0000-000000000001')).current_juz::int, 1, 'ثم ينتقل إلى الجزء 1');
select is((pg_temp.sp('51000000-0000-0000-0000-000000000001')).completed_quran, false, 'وإتمام الجزء 30 لا يعني ختم القرآن');

-- ======================= تنازلي من 30 حتى الختم =======================
select pg_temp.memorize('51000000-0000-0000-0000-000000000002', 6, 20);
select is((pg_temp.sp('51000000-0000-0000-0000-000000000002')).current_juz::int, 29, 'تنازلي: بعد الجزء 30 (حده 6) يأتي 29');
select pg_temp.memorize('51000000-0000-0000-0000-000000000002', 112, 19); -- 29..2 (28 × 4)
select is((pg_temp.sp('51000000-0000-0000-0000-000000000002')).current_juz::int, 1, 'وصل إلى الجزء 1 (آخر التسلسل)');
select is((pg_temp.sp('51000000-0000-0000-0000-000000000002')).juz_completed_count::int, 29, 'تسعة وعشرون جزءاً أُتمّت');
select is((pg_temp.sp('51000000-0000-0000-0000-000000000002')).juz_completion_pending, false, 'الجزء الأخير لم يبلغ حده بعد');
select pg_temp.memorize('51000000-0000-0000-0000-000000000002', 5, 18);
select is((pg_temp.sp('51000000-0000-0000-0000-000000000002')).juz_completion_pending, true, 'بلغ حد الجزء الأخير: بانتظار تأكيد الختم');
select is((pg_temp.sp('51000000-0000-0000-0000-000000000002')).completed_quran, false, 'ولا ختم دون تأكيد');
select is((select count(*)::int from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000002' and juz = 1), 0,
  'الجزء الأخير لا يُتم آلياً');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((public.confirm_juz_completion('51000000-0000-0000-0000-000000000002', 1) ->> 'completed_quran')::boolean, true,
  'تأكيد الجزء 1 (آخر التنازلي) يتم به الختم');
select is((public.get_student_progress('51000000-0000-0000-0000-000000000002') -> 'progress' ->> 'juz_completed_count')::int, 30, 'الثلاثون كلها');
select is(pg_temp.err($$select public.confirm_juz_completion('51000000-0000-0000-0000-000000000002', 0)$$), 'conflict|juz_already_confirmed', 'لا تأكيد بعد الختم');

-- التقرير الشهري يأخذ «أتم القرآن» من الأجزاء الثلاثين
create temp table r_report as select public.build_monthly_report('c1000000-0000-0000-0000-00000000000a', current_date) as j;
select is((select (x ->> 'completed_quran')::boolean from r_report, jsonb_array_elements(j -> 'rows') x where x ->> 'student_id' = '51000000-0000-0000-0000-000000000002'),
  true, 'التقرير: الطالب الذي أتم الثلاثين أتم القرآن');
select is((select (x ->> 'completed_quran')::boolean from r_report, jsonb_array_elements(j -> 'rows') x where x ->> 'student_id' = '51000000-0000-0000-0000-000000000001'),
  false, 'والذي أتم الجزء 30 فقط لم يتمه');
select is((public.build_monthly_report('c1000000-0000-0000-0000-00000000000a', current_date) -> 'report' ->> 'id'), (select j -> 'report' ->> 'id' from r_report),
  'إعادة البناء تحدّث المسودة نفسها');

-- إلغاء ما بُني عليه الختم: يُوسم عدم الاتساق ولا يُعدّ ختماً
reset role;
update public.student_work set voided_at = now(), void_reason = 'تصحيح'
 where student_id = '51000000-0000-0000-0000-000000000002' and quarters = 112;
select is((pg_temp.sp('51000000-0000-0000-0000-000000000002')).completed_quran, false, 'إتمامات غير متسقة لا تُعدّ ختماً');

-- ======================= تنازلي من 5: يدور إلى الجزء 30 بحده الخاص =======================
select pg_temp.memorize('51000000-0000-0000-0000-000000000003', 20, 30); -- 5..1
select is((pg_temp.sp('51000000-0000-0000-0000-000000000003')).current_juz::int, 30, 'بعد الجزء 1 يدور إلى الجزء 30');
select is((pg_temp.sp('51000000-0000-0000-0000-000000000003')).juz_limit_quarters, 6::numeric, 'وحد الجزء 30 هو الخاص به');

-- ======================= ضبط نقطة البداية والاتجاه =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((public.set_student_start_juz('51000000-0000-0000-0000-000000000004', 30, 'desc') ->> 'direction'), 'desc', 'ضبط الاتجاه التنازلي من 30');
select is(pg_temp.err($$select public.set_student_start_juz('51000000-0000-0000-0000-000000000004', 30, 'sideways')$$), 'validation_failed', 'اتجاه غير صالح');
select is(pg_temp.err($$select public.set_student_start_juz('51000000-0000-0000-0000-000000000001', 1, 'desc')$$), 'no_error',
  'D173 (يعدّل D78): التغيير مسموح بعد وجود إتمامات، ويعاد الاشتقاق');

select * from finish();
rollback;
