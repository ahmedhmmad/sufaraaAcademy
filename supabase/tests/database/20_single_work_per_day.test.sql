-- مراجعة 2026-10-31: D69 مفروضة بفهرس فريد جزئي (سجل حفظ جديد واحد ومراجعة واحدة للطالب في الحلقة واليوم)
-- التزامن الحقيقي (جلستان) في scripts/db-concurrency.sql، يشغّله scripts/db-test.sh بعد هذه الاختبارات.
begin;
select plan(10);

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
create function pg_temp.ins(p_kind text, p_import uuid default null) returns void language sql as $$
  insert into public.student_work (student_id, circle_id, center_id, entered_by, work_date, kind, quarters, import_job_id)
  values ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a',
          'a0000000-0000-0000-0000-000000000001', current_date, p_kind, 2, p_import)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب', 'student.one', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة', 'hifz');
insert into public.enrollments (student_id, circle_id, start_date) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'c1000000-0000-0000-0000-00000000000a', d, current_date - 30 from generate_series(1, 7) d;
insert into public.import_jobs (id, kind, center_id, file_sha256, row_count) values
  ('1a000000-0000-0000-0000-000000000001', 'student_work', 'c0000000-0000-0000-0000-00000000000a', repeat('a', 64), 1);

select ok(exists (select 1 from pg_indexes where indexname = 'student_work_one_kind_per_day'), 'الفهرس الفريد موجود');

-- القاعدة على مستوى الجدول (لا تعتمد على فحص الدالة)
select pg_temp.ins('new_memorization');
select is(pg_temp.err($$select pg_temp.ins('new_memorization')$$),
  'duplicate key value violates unique constraint "student_work_one_kind_per_day"', 'حفظ جديد ثانٍ في اليوم: يرفضه الجدول نفسه');
select pg_temp.ins('review');
select is(pg_temp.err($$select pg_temp.ins('review')$$),
  'duplicate key value violates unique constraint "student_work_one_kind_per_day"', 'ومراجعة ثانية كذلك');
select is(pg_temp.err($$select pg_temp.ins('new_assignment'); select pg_temp.ins('new_assignment')$$), 'no_error', 'الواجبات غير مقيَّدة');
select is(pg_temp.err($$select pg_temp.ins('new_memorization', '1a000000-0000-0000-0000-000000000001')$$), 'no_error', 'وسجلات الاستيراد مستثناة (كما في الدالة)');

-- الإلغاء يحرّر اليوم لسجل بديل
update public.student_work set voided_at = now(), void_reason = 'خطأ إدخال'
 where kind = 'review' and voided_at is null and import_job_id is null;
select is(pg_temp.err($$select pg_temp.ins('review')$$), 'no_error', 'بعد إلغاء المراجعة: تُسجَّل بديلتها');

-- عبر الدالة: الخطأ نفسه
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'new_memorization', 4)$$),
  'invalid_state|work_already_recorded_today', 'create_work: invalid_state|work_already_recorded_today');
select is(pg_temp.err($$select public.create_work('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'review', 4)$$),
  'invalid_state|work_already_recorded_today', 'وللمراجعة');
reset role;
select is((select count(*)::int from public.student_work where voided_at is null and import_job_id is null and kind = 'new_memorization'), 1, 'حفظ جديد واحد يدوي في اليوم');
select is((select count(*)::int from public.student_work where voided_at is null and import_job_id is null and kind = 'review'), 1, 'ومراجعة واحدة');

select * from finish();
rollback;
