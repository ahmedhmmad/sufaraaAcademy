-- spec/94: حذف ناعم للحلقة أو الدورة بطلابها لمدير النظام، والاستعادة، والحذف النهائي من المحذوفات؛ وإيقافها بطلابها.
begin;
select plan(24);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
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
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.a', 'student'),
  ('a0000000-0000-0000-0000-000000000012', 'طالب ثان', 'student.b', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 30),
  ('51000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أُنشئت خطأ', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'حلقة توقف بطلابها', 'hifz');
insert into public.enrollments (id, student_id, circle_id, start_date) values
  ('e5000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 5),
  ('e5000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-00000000000a', current_date - 5),
  ('e5000000-0000-0000-0000-000000000003', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', current_date - 5);
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by) values
  ('51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', current_date - 1, 'present', 'a0000000-0000-0000-0000-000000000003');

-- ---------------------------------------------------------------- الحذف الناعم
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.soft_delete_circle('c1000000-0000-0000-0000-00000000000a', 'أُنشئت خطأ')$$),
  'forbidden|circle_delete_admin_only', 'مشرف المركز لا يحذف حذفاً ناعماً');
select is(pg_temp.err($$select public.deleted_circles()$$), 'forbidden|circle_delete_admin_only', 'ولا يرى المحذوفات');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.soft_delete_circle('c1000000-0000-0000-0000-00000000000a', '  ')$$),
  'validation_failed', 'السبب إلزامي');
select is((public.soft_delete_circle('c1000000-0000-0000-0000-00000000000a', 'أُنشئت خطأ') ->> 'ended_enrollments')::int, 2,
  'المدير يحذفها وفيها طالبان: تُنهى تسجيلاتهما');
reset role;

select is((select count(*)::int from public.enrollments where circle_id = 'c1000000-0000-0000-0000-00000000000a' and status = 'active'), 0, 'لا تسجيل نشط فيها');
select is((select count(*)::int from public.enrollments where circle_id = 'c1000000-0000-0000-0000-00000000000a'), 2, 'والتسجيلات باقية (منتهية لا محذوفة)');
select is((select count(*)::int from public.student_attendance where circle_id = 'c1000000-0000-0000-0000-00000000000a'), 1, 'والحضور محفوظ');
select ok((select not active and archived_at is not null and deleted_at is not null and delete_reason = 'أُنشئت خطأ'
             from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), 'موقوفة ومؤرشفة ومعلَّمة محذوفة بسببها');
select is((select count(*)::int from public.enrollments where id = 'e5000000-0000-0000-0000-000000000003' and status = 'active'), 1,
  'تسجيل الطالب في حلقة أخرى لم يُمس');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(jsonb_array_length(public.deleted_circles()), 1, 'تظهر في المحذوفات');
select is((public.deleted_circles() -> 0 ->> 'students')::int, 2, 'بعدد طلابها');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.archive_circle('c1000000-0000-0000-0000-00000000000a', false)$$),
  'invalid_state|circle_is_deleted', 'لا تُستعاد المحذوفة من الأرشيف');
select is(pg_temp.err($$select public.upsert_circle('c1000000-0000-0000-0000-00000000000a', null, null, null, null, null, null, null, true,
  (select version from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'))$$),
  'invalid_state|circle_is_deleted', 'ولا تُفعَّل من نموذج التعديل');
reset role;

-- ---------------------------------------------------------------- الاستعادة
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((public.restore_deleted_circle('c1000000-0000-0000-0000-00000000000a') ->> 'restored_enrollments')::int, 2, 'الاستعادة تعيد التسجيلين');
reset role;
select ok((select deleted_at is null and not active and archived_at is not null from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'),
  'تعود موقوفة مؤرشفة (لا محذوفة)');
select is((select count(*)::int from public.enrollments where circle_id = 'c1000000-0000-0000-0000-00000000000a' and status = 'active'), 2, 'وطلابها كما كانوا');

-- ---------------------------------------------------------------- الحذف النهائي من المحذوفات
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.soft_delete_circle('c1000000-0000-0000-0000-00000000000a', 'أُنشئت خطأ مرة أخرى');
select is((public.delete_circle('c1000000-0000-0000-0000-00000000000a', true) ->> 'deleted')::boolean, true, 'الحذف النهائي بعد الحذف الناعم');
reset role;
select is((select count(*)::int from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), 0, 'حُذفت نهائياً');
select is((select count(*)::int from private.circle_deleted_enrollments), 0, 'ولا يبقى أثر في جدول الاستعادة');
select is((select count(*)::int from public.students), 2, 'والطلاب باقون');

-- ---------------------------------------------------------------- الإيقاف بطلابها
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.upsert_circle('c1000000-0000-0000-0000-00000000000b', null, null, null, null, null, null, null, false,
  (select version from public.circles where id = 'c1000000-0000-0000-0000-00000000000b'))$$),
  'invalid_state|circle_has_active_enrollments', 'المشرف لا يوقفها وفيها طلاب');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.upsert_circle('c1000000-0000-0000-0000-00000000000b', null, null, null, null, null, null, null, false,
  (select version from public.circles where id = 'c1000000-0000-0000-0000-00000000000b'))$$),
  'no_error', 'المدير يوقفها بطلابها');
reset role;
select is((select count(*)::int from public.enrollments where circle_id = 'c1000000-0000-0000-0000-00000000000b' and status = 'active'), 1,
  'التسجيل باقٍ مجمّداً');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.upsert_circle('c1000000-0000-0000-0000-00000000000b', null, null, null, null, null, null, null, true,
  (select version from public.circles where id = 'c1000000-0000-0000-0000-00000000000b'))$$),
  'no_error', 'وتُعاد فتعود بطالبها');
reset role;

select * from finish();
rollback;
