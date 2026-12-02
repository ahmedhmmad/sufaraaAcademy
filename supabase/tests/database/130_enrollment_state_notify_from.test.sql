-- D243 (قرار المالك 2026-12-02): قبل تاريخ بدء الإشعارات تتغيّر الحالة يدوياً وتلقائياً دون إشعار، ولا يُرسَل المؤجَّل لاحقاً.
begin;
select plan(6);

update private.enrollment_state_settings set notify_from = current_date + 30;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000002', 'مشرف المركز', 'sup.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب', 'student.a', 'student');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz');
insert into public.enrollments (student_id, circle_id, program, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'hifz', current_date - 90);

-- يدوي (من الإدارة) ثم تلقائي (لم يحضر منذ 90 يوماً)
select private.apply_enrollment_state((select id from public.enrollments), 'paused', 'temporary', current_date + 5, 'manual', 'سفر', null);
select is((select count(*)::int from public.notifications), 0, 'التغيير اليدوي قبل البدء بلا إشعار');
select is((select attendance_state from public.enrollments), 'paused', 'والحالة تغيّرت');
update public.enrollments set state_manual_at = now() - interval '60 days', attendance_state = 'regular', pause_reason = null, expected_return = null;
select is((private.enrollment_state_tick() ->> 'lapsed'), '1', 'الكشف التلقائي يعمل قبل البدء');
select is((select count(*)::int from public.notifications), 0, 'ولا إشعار يومي');
select is((select count(*)::int from public.enrollment_state_log where notified_at is null), 0, 'والمؤجَّل لا يُرسَل لاحقاً');

-- بعد البدء: الإشعار اليومي يعمل
update private.enrollment_state_settings set notify_from = current_date;
select private.apply_enrollment_state((select id from public.enrollments), 'regular', null, null, 'attendance', 'حضر', null);
select private.enrollment_state_digest();
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002'), 1, 'بعد البدء يصل الإشعار');

select * from finish();
rollback;
