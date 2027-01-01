-- الختم المؤكَّد لا يبقى «بانتظار التأكيد»، ولا يعود بعد إعادة الحساب
begin;
select plan(8);
create function pg_temp.sp() returns public.student_progress language sql as $$
  select * from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالبة من الناس', 'st.one', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة', 'hifz');
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.student_progress (student_id, center_id, start_juz, direction, current_juz, direction_set) values
  ('51000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 30, 'desc', 30, true);
insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, start_idx, end_idx) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000001', current_date - 2, 'new_memorization', 769, 1328, 7);

select is((pg_temp.sp()).juz_completed_count::int, 29, 'إلى الفاتحة 7: تسعة وعشرون، والأخير ينتظر التأكيد');
select is((pg_temp.sp()).juz_completion_pending, true, 'بانتظار تأكيد الختم');

select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-000000000001","aal":"aal2","role":"authenticated"}', true);
select lives_ok($$ select public.confirm_juz_completion('51000000-0000-0000-0000-000000000001', 0) $$, 'تأكيد الختم');
select is((pg_temp.sp()).completed_quran, true, 'أتمّت القرآن');
select is((pg_temp.sp()).juz_completion_pending, false, 'لا يبقى بانتظار التأكيد');

select private.recompute_student_progress('51000000-0000-0000-0000-000000000001');
select is((pg_temp.sp()).juz_completion_pending, false, 'ولا يعود بعد إعادة الحساب');
-- الشاشة تعرف الختم من الجزء الأخير المكتمل (khatmReached)
select ok((pg_temp.sp()).quarters_in_current_juz >= (pg_temp.sp()).juz_limit_quarters, 'الجزء الأخير مكتمل بعد التأكيد');
select throws_ok($$ select public.confirm_juz_completion('51000000-0000-0000-0000-000000000001', 0) $$, 'P0001', 'conflict', 'لا يُؤكَّد مرتين');
select * from finish();
rollback;
