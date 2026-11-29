-- 3A: المرجع القرآني (بيانات اختبارية موسومة، والاكتمال TODO)، و AC-3.8: أداء شاشة الحلقة اليومية بحمل كبير
begin;
select plan(12);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;

-- ======================= المرجع القرآني =======================
select is((select is_test from ref.mushaf_meta limit 1), true, 'البيانات الحالية موسومة اختبارية');
select is((select complete from ref.mushaf_meta limit 1), false, 'والمرجع غير مكتمل (لا يُنشر على أنه كامل)');
select is((select count(*)::int from ref.ayahs where surah = 1), 7, 'الفاتحة 7 آيات');
select is((select count(distinct page)::int from ref.ayahs where idx between 8 and 23), 2, 'أول 16 آية من البقرة على صفحتين (2 و3)');
select is((select ayah_count - (last_index - first_index + 1) from ref.surahs where number = 2)::int, 0, 'اتساق حدود السورة');

-- فهرس السور مكتمل. عدد الآيات والصفحات ما زال مرتبطاً بتحميل بيانات المصحف الكاملة (D5-a).
select is((select count(*)::int from ref.surahs), 114, 'عدد السور 114');
select todo(2, 'بيانات المصحف الكاملة المرخّصة غير محمَّلة بعد (D5-a)');
select is((select count(*)::int from ref.ayahs), 6236, 'عدد الآيات 6236');
select is((select count(distinct page)::int from ref.ayahs), 604, 'عدد الصفحات 604');

insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$insert into ref.ayahs (idx, surah, ayah, page, juz, hizb, rub) values (500, 2, 99, 5, 1, 1, 1)$$), 'permission denied for table ayahs', 'المرجع للقراءة فقط');
select ok((select count(*) from ref.surahs) > 0, 'ويقرؤه المصادَق');
reset role;

-- ======================= الأداء: حلقة 30 طالباً بحمل كبير =======================
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.one', 'staff');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة الحمل', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 2000);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 2000 from generate_series(1, 7) d;

insert into public.profiles (id, full_name, username, account_kind)
select ('b0000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'طالب ' || i, 'load.s' || i, 'student' from generate_series(1, 30) i;
insert into public.students (id, profile_id, home_center_id, joined_at)
select ('51000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, ('b0000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid,
       'c0000000-0000-0000-0000-00000000000a', current_date - 2000 from generate_series(1, 30) i;
insert into public.enrollments (student_id, circle_id, start_date)
select ('51000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'c1000000-0000-0000-0000-00000000000a', current_date - 2000 from generate_series(1, 30) i;

-- ألفا سجل لكل طالب (60 ألف سجل)، مع تعطيل الـ trigger أثناء التحميل ثم إعادة الحساب مرة واحدة لكل طالب
alter table public.student_work disable trigger trg_recompute_progress;
alter table public.student_work disable trigger trg_audit; -- سلسلة التدقيق بالهاش بطيئة لـ 60 ألف صف، وليست موضوع القياس
insert into public.student_work (student_id, circle_id, center_id, teacher_id, entered_by, work_date, kind, quarters)
select ('51000000-0000-0000-0000-' || lpad(s::text, 12, '0'))::uuid, 'c1000000-0000-0000-0000-00000000000a',
       'c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000003',
       current_date - d, (array['new_memorization', 'review'])[1 + (d % 2)], 1 + (d % 4)
from generate_series(1, 30) s, generate_series(1, 2000) d;
alter table public.student_work enable trigger trg_recompute_progress;
alter table public.student_work enable trigger trg_audit;
select private.recompute_student_progress(('51000000-0000-0000-0000-' || lpad(s::text, 12, '0'))::uuid) from generate_series(1, 30) s;
analyze public.student_work;
-- D54: شاشة الحلقة تُفتح للمعلم بعد إقرار حضوره اليوم
insert into public.teacher_attendance (user_id, center_id, work_date, status)
values ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', (now() at time zone 'UTC')::date, 'present');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create function pg_temp.time_ms(p_sql text) returns numeric language plpgsql as $$
declare t0 timestamptz; best numeric := 1e9; t numeric;
begin
  for i in 1..3 loop
    t0 := clock_timestamp();
    execute p_sql;
    t := extract(epoch from clock_timestamp() - t0) * 1000;
    if t < best then best := t; end if;
  end loop;
  return best;
end
$$;
select is(jsonb_array_length(public.list_circle_day('c1000000-0000-0000-0000-00000000000a') -> 'students'), 30, 'شاشة الحلقة تعيد 30 طالباً');
select ok(pg_temp.time_ms($$select public.list_circle_day('c1000000-0000-0000-0000-00000000000a')$$) < 300, 'AC-3.8: أقل من 300ms بحمل 60 ألف سجل');

select * from finish();
rollback;
