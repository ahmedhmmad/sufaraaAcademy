-- D174: الإنجاز من الموضع بالصفحات (ترقيم ref.quran_ayahs)، والمحرك، وصلاحية تعديل طالب له تقرير معتمد، و«بانتظار إجرائي».
begin;
select plan(27);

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
create function pg_temp.idx(p_surah int, p_ayah int) returns int language sql as $$ select idx::int from ref.quran_ayahs where surah = p_surah and ayah = p_ayah $$;
create function pg_temp.done(p jsonb) returns int language sql as $$ select jsonb_array_length(p -> 'completed') $$;

-- ===== الترقيم =====
select is((select count(*)::int from ref.quran_ayahs), 6236, 'الآيات 6236');
select is((select round(sum(private.juz_page_weight(j)), 6) from generate_series(1, 30) j), 604.000000::numeric, 'مجموع صفحات الأجزاء موزونةً 604');

-- ===== حدود كل جزء: التنازلي من الفاتحة (asc من 1) =====
-- آخر آية في الجزء تُتمّه (وتنقل إلى التالي)، والآية قبلها لا تُتمّه
select is((select count(*)::int from generate_series(1, 29) j
           where pg_temp.done(private.position_progress('asc', 1, (select max(idx) from ref.quran_ayahs where juz = j))) = j
             and pg_temp.done(private.position_progress('asc', 1, (select max(idx) - 1 from ref.quran_ayahs where juz = j))) = j - 1), 29,
  'تنازلي: آخر آية في كل جزء تُتمّه، والتي قبلها لا');
select is((select count(*)::int from generate_series(1, 30) j
           where pg_temp.done(private.position_progress('asc', 1, (select min(idx) from ref.quran_ayahs where juz = j))) = j - 1
             and (private.position_progress('asc', 1, (select min(idx) from ref.quran_ayahs where juz = j)) ->> 'fraction')::numeric between 0.0001 and 0.2), 30,
  'تنازلي: أول آية في كل جزء: ما قبله متمّ، وبدأ جزأه');
select ok((private.position_progress('asc', 1, 6236) ->> 'khatm_pending')::boolean and pg_temp.done(private.position_progress('asc', 1, 6236)) = 29,
  'تنازلي: آخر آية في المصحف = الختم ينتظر تأكيد المعلم');

-- ===== حدود كل جزء: التصاعدي من الناس (desc من 30) =====
-- الجزء يتمّ بآخر آية من أول سوره (في الجزء)، والآية قبلها لا تُتمّه
create temp table jd as
  select j, (select max(q.idx) from ref.quran_ayahs q where q.juz = j and q.surah = (select min(surah) from ref.quran_ayahs where juz = j)) as fin
    from generate_series(1, 30) j;
select is((select count(*)::int from jd where j > 1
           and pg_temp.done(private.position_progress('desc', 30, fin)) = 31 - j
           and pg_temp.done(private.position_progress('desc', 30, fin - 1)) = 30 - j), 29,
  'تصاعدي: إتمام كل جزء بآخر آية من أول سوره، والتي قبلها لا');
select ok((private.position_progress('desc', 30, (select fin from jd where j = 1)) ->> 'khatm_pending')::boolean, 'تصاعدي: إتمام الجزء الأول (آخر التسلسل) = الختم ينتظر التأكيد');
select is(pg_temp.done(private.position_progress('desc', 30, pg_temp.idx(114, 6))), 0, 'تصاعدي: آخر الناس لا يُتمّ جزء عمّ');
select ok((private.position_progress('desc', 30, pg_temp.idx(114, 6)) ->> 'fraction')::numeric < 0.05, 'وما قطعه قليل');

-- ===== الصفحات المشتركة لا تُتمّ جزءاً قبل أوانه =====
select ok(pg_temp.done(private.position_progress('asc', 1, pg_temp.idx(4, 176))) = 5 and (private.position_progress('asc', 1, pg_temp.idx(4, 176)) ->> 'current_juz')::int = 6,
  'آخر النساء (ص 106 مع المائدة): الجزء 6 لم يتمّ');
select ok((private.position_progress('asc', 1, pg_temp.idx(4, 176)) ->> 'fraction')::numeric < 1, 'وما قطعه من الجزء 6 أقل من كله');
select ok((private.position_progress('asc', 1, pg_temp.idx(10, 109)) ->> 'current_juz')::int = 11 and pg_temp.done(private.position_progress('asc', 1, pg_temp.idx(10, 109))) = 10,
  'آخر يونس (ص 221 مع هود): الجزء 11 لم يتمّ');

-- ===== المحرك وصلاحية التقرير المعتمد =====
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
-- إجمالي مستورد كبير بالاتجاه الافتراضي، وتقرير أكتوبر معتمد للطالب الأول
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, note) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000001', current_date - 40, 'new_memorization', 300, 'إجمالي أكتوبر من تقرير الحلقة');
insert into public.monthly_reports (id, circle_id, center_id, teacher_id, period, status, approved_by, approved_at) values
  ('e1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', '2026-10-01', 'approved', 'a0000000-0000-0000-0000-000000000001', now());
insert into public.monthly_report_rows (report_id, student_id, new_quarters) values ('e1000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 300);
select is((select array_agg(juz order by juz) from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000001'),
  array[1, 2, 3]::smallint[], 'قبل: بلا موضع، إتمامات بتراكم الأرباع (المحرك القديم)');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.save_student_progress('51000000-0000-0000-0000-000000000001', 'desc', 30, (select first_index from ref.surahs where number = 58))$$),
  'no_error', 'المعلم يعدّل طالباً له تقرير معتمد (ممنوح افتراضياً في المرحلة التجريبية)');
select is((select array_agg(juz order by juz) from public.student_juz_completions where student_id = '51000000-0000-0000-0000-000000000001'),
  array[29, 30]::smallint[], 'فوراً: الإتمامات من الموضع بالاتجاه الصحيح (لا من الإجمالي المستورد)');
select is((select current_juz from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 28::smallint, 'والجزء الحالي جزء الموضع');
select is((select total_new_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 300::numeric, 'والأرباع إحصاء كما هي');
reset role;
select is((select new_quarters from public.monthly_report_rows where report_id = 'e1000000-0000-0000-0000-000000000001'), 300::numeric, 'والتقرير المعتمد لم يُمس');
select ok((select meta -> 'approved_months' ? '2026-10' and meta -> 'before' ->> 'current_juz' = '4' and meta -> 'after' ->> 'current_juz' = '28'
           from audit.audit_log where action = 'student_edit_with_approved_report' and entity_id = '51000000-0000-0000-0000-000000000001' limit 1),
  'في التدقيق: شهر التقرير المعتمد، والإنجاز قبل وبعد');

-- الرصد بعد ذلك بموضعه: الإنجاز يتبع الموضع
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000003', current_date, 'new_memorization', 4, (select first_index from ref.surahs where number = 57), (select last_index from ref.surahs where number = 57));
select is((select current_juz from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 27::smallint,
  'رصد يومي يصل الحديد (الجزء 27): أُتمّ الجزء 28 من الموضع لا من الأرباع');

-- السحب من «الصلاحيات»: يُرفض برسالة واضحة
select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select is(pg_temp.err($$select public.set_role_permission('teacher', 'students.edit_approved', 'revoke', 'انتهاء المرحلة التجريبية')$$), 'no_error', 'مدير الأكاديمية يسحبها من المعلم');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.save_student('51000000-0000-0000-0000-000000000001', 'طالب أول', 'm')$$), 'forbidden|student_has_approved_report',
  'بعد السحب: تعديل طالب له تقرير معتمد مرفوض');
select is(pg_temp.err($$select public.save_student('51000000-0000-0000-0000-000000000002', 'طالب ثان', 'm')$$), 'no_error',
  'وطالب بلا تقرير معتمد يُعدَّل كما هو');
select ok((select bool_or(x ->> 'kind' = 'student_data' and x ->> 'title' like '%طالب%') from jsonb_array_elements(public.my_pending_actions()) x),
  '«بانتظار إجرائي»: الطالب بلا موضع');
select is(pg_temp.err($$select public.recompute_all_progress()$$), 'forbidden|actor_not_admin', 'المعلم لا يعيد حساب الجميع');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;
select ok((public.recompute_all_progress('c1000000-0000-0000-0000-00000000000a') ->> 'by_position')::int = 1, 'إعادة حساب الحلقة: طالب بموضعه');
select ok((select (c ->> 'percent')::int = 50 from jsonb_array_elements(public.data_quality_summary() -> 'completeness_by_circle') c where c ->> 'id' = 'c1000000-0000-0000-0000-00000000000a'),
  'جودة البيانات: اكتمال الحلقة 50٪');
reset role;

select * from finish();
rollback;
