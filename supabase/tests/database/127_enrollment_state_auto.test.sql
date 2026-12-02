-- D243 / spec/100 المرحلة ب: الكشف اليومي (متقطّع بحد 50%، ومنقطع بعد شهر كامل بلا حضور)، والعودة بالحضور،
-- والإنهاء الشهري للمنقطع، والإشعار اليومي الواحد لكل حلقة دون موافقة.
begin;
-- الإشعارات تبدأ من تاريخ في الإعداد (قرار المالك: من 2027-01-01)؛ هنا من الماضي لاختبارها
update private.enrollment_state_settings set notify_from = '2000-01-01';
select plan(16);

create function pg_temp.sid(n int) returns uuid language sql as $$ select ('51000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.enr(n int) returns uuid language sql as $$ select id from public.enrollments where student_id = pg_temp.sid(n) $$;
create function pg_temp.st(n int) returns text language sql as $$
  select case when status <> 'active' then status else attendance_state || coalesce('/' || pause_reason, '') end
    from public.enrollments where student_id = pg_temp.sid(n) $$;
create function pg_temp.present(n int, d date) returns void language sql as $$
  insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by)
  values (pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', d, 'present',
          'a0000000-0000-0000-0000-000000000003') $$;
create function pg_temp.m0() returns date language sql as $$ select date_trunc('month', current_date)::date $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000002', 'مشرف المركز', 'sup.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 200);
-- الحلقة تنعقد كل يوم: 28 يوم انعقاد في نافذة الأسابيع الأربعة
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
select 'c1000000-0000-0000-0000-00000000000a', w, current_date - 200 from generate_series(1, 7) w;

-- 1: 13 من 28 (أقل من 50%) ← متقطّع. 2: 14 من 28 (50%) ← يبقى. 3: آخر حضور قبل شهر تماماً ← منقطع.
-- 4: آخر حضور قبل شهر إلا يوماً ← ليس منقطعاً. 5: منقطع قبل الشهر الماضي ← يُنهى. 6: منقطع منذ أول الشهر الماضي ← يبقى.
-- 7: متقطّع بلغ 50% ← يعود مسجّلاً. 8: لم يحضر أبداً، ومسجّل اليوم ← لا شيء.
insert into public.profiles (id, full_name, username, account_kind)
select ('a1000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, 'طالب ' || n, 'st.' || n, 'student' from generate_series(1, 8) n;
insert into public.students (id, profile_id, home_center_id)
select pg_temp.sid(n), ('a1000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, 'c0000000-0000-0000-0000-00000000000a' from generate_series(1, 8) n;
insert into public.enrollments (student_id, circle_id, program, start_date)
select pg_temp.sid(n), 'c1000000-0000-0000-0000-00000000000a', 'hifz', case when n = 8 then current_date else current_date - 150 end
  from generate_series(1, 8) n;

select pg_temp.present(1, current_date - d) from generate_series(1, 13) d;
select pg_temp.present(2, current_date - d) from generate_series(1, 14) d;
select pg_temp.present(3, (current_date - interval '1 month')::date);
select pg_temp.present(4, (current_date - interval '1 month')::date + 1);
select pg_temp.present(7, current_date - d) from generate_series(1, 14) d;
update public.enrollments set attendance_state = 'lapsed', state_since = (pg_temp.m0() - interval '1 month')::date - 1 where student_id = pg_temp.sid(5);
update public.enrollments set attendance_state = 'lapsed', state_since = (pg_temp.m0() - interval '1 month')::date where student_id = pg_temp.sid(6);
update public.enrollments set attendance_state = 'paused', pause_reason = 'intermittent', state_since = current_date - 40 where student_id = pg_temp.sid(7);
-- 5 و6 حضرا قبل انقطاعهما (حتى لا يُحسبا من جديد)
select pg_temp.present(5, current_date - 100);
select pg_temp.present(6, current_date - 100);

select is((select r->>'ended' || '/' || (r->>'lapsed') || '/' || (r->>'regular') from (select private.enrollment_state_tick() r) t), '1/1/1', 'نتيجة الكشف');
select is(pg_temp.st(1), 'paused/intermittent', '13 من 28 ← متقطّع');
select is(pg_temp.st(2), 'regular', '14 من 28 (50%) ← يبقى مسجّلاً');
select is(pg_temp.st(3), 'lapsed', 'شهر كامل بلا حضور ← منقطع');
select isnt(pg_temp.st(4), 'lapsed', 'شهر إلا يوماً ← ليس منقطعاً');
select is(pg_temp.st(5), 'ended', 'منقطع لم يحضر طوال الشهر التالي ← يُنهى تسجيله');
select is(pg_temp.st(6), 'lapsed', 'منقطع منذ أول الشهر الماضي ← يبقى في الكشف');
select is(pg_temp.st(7), 'regular', 'المتقطّع يعود مسجّلاً ببلوغ 50%');
select is(pg_temp.st(8), 'regular', 'التسجيل الجديد بلا أيام كافية لا يتغير');
select is((select source || '|' || to_state from public.enrollment_state_log where enrollment_id = pg_temp.enr(5)), 'monthly_end|انتهى التسجيل', 'سجل الإنهاء');

-- الإشعار: واحد لكل حلقة لكل مستلم (المشرف والمعلم)، ولا يتكرر
select is((select count(*)::int from public.notifications where kind = 'enrollment_state' and user_id = 'a0000000-0000-0000-0000-000000000002'), 1, 'إشعار واحد للمشرف');
select is((select count(*)::int from public.notifications where kind = 'enrollment_state' and user_id = 'a0000000-0000-0000-0000-000000000003'), 1, 'وإشعار واحد للمعلم');
select is(private.enrollment_state_tick(), '{"ended": 0, "lapsed": 0, "regular": 0, "intermittent": 0}'::jsonb, 'التشغيل الثاني لا يغيّر شيئاً');
select is((select count(*)::int from public.notifications where kind = 'enrollment_state'), 2, 'ولا يكرر الإشعار');

-- العودة بالحضور: المنقطع يحضر اليوم ← مسجّل فوراً
select pg_temp.present(3, current_date);
select is(pg_temp.st(3), 'regular', 'حضور المنقطع يعيده مسجّلاً');
select is((select count(*)::int from public.enrollment_state_log where enrollment_id = pg_temp.enr(3) and source = 'attendance' and notified_at is null), 1,
  'وينتظر الإشعار اليومي');

select * from finish();
rollback;
