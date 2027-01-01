-- D146 (spec/59): ملخص ولي الأمر بواتساب: الإدراج والتأجيل والدمج، والإلغاء، والحد الأقصى، والنتيجة.
begin;
select plan(20);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم آخر', 'teacher.two', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.one', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب ثان', 'student.two', 'student'),
  ('a0000000-0000-0000-0000-000000000013', 'طالب بلا رقم', 'student.three', 'student'),
  ('a0000000-0000-0000-0000-000000000014', 'طالب سحب', 'student.four', 'student');
insert into public.center_memberships (user_id, center_id, role, valid_from) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher', current_date - 400);
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000014', 'c0000000-0000-0000-0000-00000000000a', current_date - 400);
insert into public.student_details (student_id, whatsapp, guardian_phone) values
  ('51000000-0000-0000-0000-000000000001', '+970599000001', '+970599000011'),
  ('51000000-0000-0000-0000-000000000002', '+970599000002', null),
  ('51000000-0000-0000-0000-000000000004', '+970599000004', null);
insert into public.consents (subject_id, type, version, given_by, given_at, withdrawn_at) values
  ('a0000000-0000-0000-0000-000000000014', 'messaging', 'v1', 'a0000000-0000-0000-0000-000000000014', now() - interval '10 days', now() - interval '1 day');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة المعلم', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة غيره', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 400),
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'main', current_date - 400);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a', current_date - 400),
  ('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000a', current_date - 400);
alter table public.student_work disable trigger user;
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters, start_idx, end_idx) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', current_date - 2, 'new_memorization', 4, 8, 12),
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003', current_date - 1, 'review', 8, null, null);
alter table public.student_work enable trigger user;
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
values ('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', current_date - 1, 'absent', 'a0000000-0000-0000-0000-000000000003');

-- الملخص الشهري التلقائي يُدرج رسائله عند الحجز في الأيام 1–3 من كل شهر: يُوقف هنا لأن الاختبار لليومي وحده
update public.app_settings set value = '{"enabled": false}' where key = 'guardian_monthly_auto';

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');

-- ── الإدراج والدمج ──
select lives_ok($$ select public.queue_guardian_summary('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 2) $$, 'المعلم يدرج طالب حلقته');
select lives_ok($$ select public.queue_guardian_summary('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 1) $$, 'حفظ آخر للطالب نفسه');
reset role;
select is((select count(*)::int from public.guardian_wa_queue where student_id = '51000000-0000-0000-0000-000000000001'), 1, 'رسالة واحدة في الانتظار للطالب (الدمج)');
select is((select work_date from public.guardian_wa_queue where student_id = '51000000-0000-0000-0000-000000000001'), current_date - 1, 'بآخر يوم مسجَّل');
set local role authenticated;
select throws_ok($$ select public.queue_guardian_summary('51000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-00000000000a', current_date) $$,
  'P0001', 'invalid_state', 'لا رقم: مرفوض');
select throws_ok($$ select public.queue_guardian_summary('51000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-00000000000a', current_date) $$,
  'P0001', 'invalid_state', 'سحب ولي الأمر موافقة المراسلة: مرفوض');
select lives_ok($$ select public.queue_guardian_summary('51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 1) $$, 'طالب سيُسجَّل غائباً');
select is((select (s ->> 'has_phone')::boolean from jsonb_array_elements(public.guardian_wa_status('c1000000-0000-0000-0000-00000000000a') -> 'students') s
            where s ->> 'student_id' = '51000000-0000-0000-0000-000000000003'), false, 'الحالة: لا رقم للطالب الثالث');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select throws_ok($$ select public.queue_guardian_summary('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date) $$,
  'P0001', 'forbidden', 'معلم حلقة أخرى لا يدرج');

-- ── المرسِل ──
reset role;
select is((select count(*)::int from public.guardian_wa_queue where due_at > now()), 2, 'الموعد بعد مدة التأجيل');
set local role service_role;
select is(jsonb_array_length(public.admin_guardian_wa_claim('B1')), 0, 'لا شيء قبل الموعد');
reset role;
update public.guardian_wa_queue set due_at = now() - interval '1 minute';
set local role service_role;
create temp table c as select jsonb_array_elements(public.admin_guardian_wa_claim('B2')) j;
select is((select count(*)::int from c), 1, 'يُحجز من له ما يُرسل وحده');
select is((select j ->> 'phone' from c), '+970599000011', 'إلى رقم ولي الأمر أولاً');
select is((select jsonb_array_length(j -> 'work') from c), 1, 'بأعمال آخر يوم فقط');
select is(public.admin_guardian_wa_result('B2', '[]'::jsonb, null), 1, 'أُرسل');
reset role;
select is((select status from public.guardian_wa_queue where student_id = '51000000-0000-0000-0000-000000000002'), 'cancelled', 'الغائب يُلغى ملخصه');
select is((select status from public.guardian_wa_queue where student_id = '51000000-0000-0000-0000-000000000001'), 'sent', 'حالته «أُرسل»');

-- ── تعذّر الخدمة يعيد إلى الانتظار، والحد الأقصى ──
reset role;
insert into public.guardian_wa_queue (student_id, circle_id, center_id, work_date, due_at, requested_by)
values ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', current_date - 2, now() - interval '1 minute', 'a0000000-0000-0000-0000-000000000003');
update public.app_settings set value = value || '{"batch_max": 1}' where key = 'guardian_wa';
set local role service_role;
select is(jsonb_array_length(public.admin_guardian_wa_claim('B3')), 1, 'الحد الأقصى للدورة');
select is(public.admin_guardian_wa_result('B3', '[]'::jsonb, 'خدمة الواتساب: متوقفة'), 0, 'تعذّر الإرسال');
reset role;
select is((select status from public.guardian_wa_queue where batch is null and student_id = '51000000-0000-0000-0000-000000000001' and status <> 'sent'), 'pending', 'يعود إلى الانتظار لمحاولة أخرى');

select * from finish();
rollback;
