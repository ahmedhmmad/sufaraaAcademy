-- D312: صفحات الشهر = الفرق بين أول بداية وآخر نهاية، والمكرر بينهما سجل لا يُجمع.
begin;
select plan(17);
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000001', 'مدير', 'dir.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'academy_director');
insert into public.profiles (id, full_name, username, account_kind, gender)
  select ('a0000000-0000-0000-0000-0000000000' || n)::uuid, 'طالبة ' || n, 'student.' || n, 'student', 'f' from generate_series(11, 19) n;
insert into public.students (id, profile_id, home_center_id, joined_at)
  select ('51000000-0000-0000-0000-0000000000' || n)::uuid, ('a0000000-0000-0000-0000-0000000000' || n)::uuid,
         'c0000000-0000-0000-0000-00000000000a', '2026-11-01' from generate_series(11, 19) n;
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz', 'mixed');
create function pg_temp.sid(n int) returns uuid language sql as $$ select ('51000000-0000-0000-0000-0000000000' || n)::uuid $$;
create function pg_temp.ix(s int, a int) returns int language sql as $$ select idx::int from ref.quran_ayahs where surah = s and ayah = a $$;
create function pg_temp.w(n int, d date, s1 int, a1 int, s2 int, a2 int, q numeric) returns void language sql as $$
  insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx)
  values (pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
          'a0000000-0000-0000-0000-000000000001', d, 'new_memorization', q, pg_temp.ix(s1, a1), pg_temp.ix(s2, a2)) $$;
create function pg_temp.p(n int, f date default '2026-12-01', t date default '2026-12-31') returns numeric language sql as $$
  select round(private.new_quarters_between(pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000a', f, t) / 4, 2) $$;
create function pg_temp.span(s int, e int) returns int4multirange language sql as $$
  select private.ayah_span(a, b) from ref.ayah_pages a, ref.ayah_pages b where a.idx = s and b.idx = e $$;
insert into public.enrollments (student_id, circle_id, start_date)
  select pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000a', '2026-11-01' from generate_series(11, 19) n;
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-000000000001","aal":"aal2","role":"authenticated"}', true);

select is(round(private.span_pages(pg_temp.span(pg_temp.ix(114, 1), pg_temp.ix(91, 15))), 4), 10.0000, 'الناس ← الشمس: 10 صفحات (595–604)');
select is(round(private.span_pages('{[1,6237)}'), 4), 604.0000, 'والمصحف 604');

-- سجل ديسمبر لطالبة كُرّرت سورها: كان المجموع 13.5
select pg_temp.w(11, v.d::date, v.a, 1, v.b, v.c, v.q) from (values
  ('2026-12-02', 114, 111, 5, 5), ('2026-12-03', 108, 106, 4, 4), ('2026-12-06', 107, 108, 3, 3), ('2026-12-07', 105, 110, 3, 8),
  ('2026-12-09', 102, 101, 11, 4), ('2026-12-13', 101, 100, 11, 4), ('2026-12-15', 99, 98, 8, 4), ('2026-12-22', 98, 97, 5, 4),
  ('2026-12-23', 97, 96, 19, 4), ('2026-12-24', 95, 93, 11, 4), ('2026-12-27', 92, 92, 21, 3), ('2026-12-28', 93, 93, 11, 2),
  ('2026-12-29', 94, 93, 11, 3), ('2026-12-31', 91, 91, 15, 2)) v(d, a, b, c, q);
select is(pg_temp.p(11), 10.00, 'الفرق 10 لا 13.5');
select is((select sum(quarters) / 4 from public.student_work where student_id = pg_temp.sid(11)), 13.5, 'ورصد المعلم كما هو');
select is((select (r ->> 'new_quarters')::numeric from jsonb_array_elements(private.get_circle_month_export('c1000000-0000-0000-0000-00000000000a', '2026-12-01') -> 'rows') r
           where r ->> 'student_id' = pg_temp.sid(11)::text), 40::numeric, 'التقرير المطبوع');
select is(private.student_plan_done(pg_temp.sid(11), '2026-12-15'), 40::numeric, 'وخطة الشهر');

-- من الفاتحة نزولاً
select pg_temp.w(12, '2026-12-02', 2, 1, 2, 76, 48), pg_temp.w(12, '2026-12-09', 2, 50, 2, 141, 60);
select is(pg_temp.p(12), round(round(private.span_pages(pg_temp.span(pg_temp.ix(2, 1), pg_temp.ix(2, 141))) * 4) / 4, 2), 'نطاقان متداخلان: من البداية إلى النهاية');

-- الضمانات: تُحسب الآيات المرصودة مرة واحدة
update public.student_progress set direction = 'desc', start_juz = 30, direction_set = true where student_id in (pg_temp.sid(12));
select pg_temp.w(13, '2026-12-02', 114, 1, 112, 4, 4), pg_temp.w(13, '2026-12-20', 2, 1, 2, 5, 1);
select ok(pg_temp.p(13) < 3, 'قفزة من الناس إلى البقرة: لا يُحسب المصحف كله');
select pg_temp.w(14, '2026-12-02', 114, 1, 110, 3, 6), pg_temp.w(14, '2026-12-20', 114, 1, 114, 6, 2);
select is(pg_temp.p(14), round(round(private.span_pages(pg_temp.span(pg_temp.ix(114, 1), pg_temp.ix(110, 1)) ) * 4) / 4, 2), 'آخر رصد إعادة للناس: لا ينقص ما حُفظ');
select pg_temp.w(15, '2026-12-02', 6, 51, 6, 100, 30), pg_temp.w(15, '2026-12-03', 6, 1, 6, 50, 30);
select is(pg_temp.p(15), round(round(private.span_pages(pg_temp.span(pg_temp.ix(6, 1), pg_temp.ix(6, 100))) * 4) / 4, 2), 'ترتيب معكوس داخل السورة: ما رُصد كله لا صفراً');

-- قبل ديسمبر، وكل شهر على حدة
select pg_temp.w(16, '2026-11-10', 114, 1, 112, 4, 4), pg_temp.w(16, '2026-11-20', 114, 1, 112, 4, 4);
select is(pg_temp.p(16, '2026-11-01', '2026-11-30'), 2.00, 'نوفمبر كما كان');
select is(pg_temp.p(11, '2026-11-01', '2027-01-31'), 10.00, 'والفترة الأطول مجموع أشهرها');

-- المراجعة لا تزيد
select is((select (r ->> 'review_quarters')::numeric from jsonb_array_elements(private.get_circle_month_export('c1000000-0000-0000-0000-00000000000a', '2026-12-01') -> 'rows') r
           where r ->> 'student_id' = pg_temp.sid(11)::text), 0::numeric, 'المكرر لا يُضاف إلى صفحات المراجعة');

-- المسودة تتحدّث، والمعتمد بأرقامه
insert into public.monthly_reports (id, circle_id, center_id, teacher_id, period, status) values
  ('e1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000001', '2026-12-01', 'draft');
select private.refresh_monthly_report_rows('e1000000-0000-0000-0000-000000000001');
select is((select new_quarters from public.monthly_report_rows where student_id = pg_temp.sid(11)), 40.000, 'سطر المسودة');
update public.monthly_report_rows set new_quarters = 54 where student_id = pg_temp.sid(11);
update public.monthly_reports set status = 'approved', approved_by = 'a0000000-0000-0000-0000-000000000001', approved_at = now() where id = 'e1000000-0000-0000-0000-000000000001';
select is((select (r ->> 'new_quarters')::numeric from jsonb_array_elements(private.get_circle_month_export('c1000000-0000-0000-0000-00000000000a', '2026-12-01') -> 'rows') r
           where r ->> 'student_id' = pg_temp.sid(11)::text), 54::numeric, 'المعتمد بما اعتُمد به');
select is((private.teacher_top(array['c1000000-0000-0000-0000-00000000000a']::uuid[], 'new_memorization', '2026-12-01', '2027-01-01') ->> 'student_id'),
  pg_temp.sid(12)::text, 'الأول بالحفظ من الفرق');
select ok(not has_function_privilege('authenticated', 'private.new_quarters_between(uuid, uuid, date, date)', 'execute'), 'الدالة داخلية');
select * from finish();
rollback;
