-- spec/95: الحذف الجماعي للحلقات والدورات (حذف ناعم، واستعادة، وحذف نهائي) لمدير النظام، كله أو لا شيء.
begin;
select plan(20);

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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then coalesce(v_detail::jsonb ->> 'reason', v_detail::jsonb -> 'fields' ->> 0) end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'طالب أول', 'student.a', 'student');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'مكررة أولى', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'مكررة ثانية', 'course'),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000a', 'مكررة ثالثة', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000d', 'c0000000-0000-0000-0000-00000000000a', 'قائمة تبقى', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000e', 'c0000000-0000-0000-0000-00000000000a', 'دورة لها شهادة', 'course');
insert into public.courses (id, circle_id, title) values ('cc000000-0000-0000-0000-00000000000e', 'c1000000-0000-0000-0000-00000000000e', 'دورة لها شهادة');
insert into public.course_results (course_id, student_id, final_score, grade, passed) values ('cc000000-0000-0000-0000-00000000000e', '51000000-0000-0000-0000-000000000001', 90, 'ممتاز', true);
insert into public.certificate_templates (id, name, kind, title, body) values ('ce000000-0000-0000-0000-000000000001', 'إتمام', 'course_completion', 'شهادة إتمام', 'نص الشهادة');
insert into public.certificates (cert_year, seq, serial, template_id, template_version, template_snapshot, student_id, center_id, related_entity_type, related_entity_id, data_snapshot, verify_code, requested_by) values
  (2026, 1, 'T-1', 'ce000000-0000-0000-0000-000000000001', 1, '{}', '51000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'course', 'cc000000-0000-0000-0000-00000000000e', '{}', 'AAAAAAAAAAAAAAAAAAAAAAAAAA', 'a0000000-0000-0000-0000-000000000001');
insert into public.enrollments (id, student_id, circle_id, start_date) values
  ('e5000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000a', current_date - 5),
  ('e5000000-0000-0000-0000-000000000002', '51000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-00000000000b', current_date - 5);

-- ---------------------------------------------------------------- الصلاحية والتحقق
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select public.soft_delete_circles(array['c1000000-0000-0000-0000-00000000000a']::uuid[], 'مكررة')$$),
  'forbidden|circle_delete_admin_only', 'المشرف لا يحذف جماعياً');
select is(pg_temp.err($$select public.restore_deleted_circles(array['c1000000-0000-0000-0000-00000000000a']::uuid[])$$),
  'forbidden|circle_delete_admin_only', 'ولا يستعيد جماعياً');
select is(pg_temp.err($$select public.purge_deleted_circles(array['c1000000-0000-0000-0000-00000000000a']::uuid[])$$),
  'forbidden|circle_delete_admin_only', 'ولا يحذف نهائياً جماعياً');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.soft_delete_circles('{}'::uuid[], 'مكررة')$$), 'validation_failed|circles', 'اختيار فارغ مرفوض');
select is(pg_temp.err($$select public.soft_delete_circles(array['c1000000-0000-0000-0000-00000000000a']::uuid[], ' ')$$),
  'validation_failed|reason', 'السبب إلزامي');
select is(pg_temp.err($$select public.soft_delete_circles(array['c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-0000000000ff']::uuid[], 'مكررة')$$),
  'not_found', 'معرّف غير موجود يرفض الدفعة كلها');
reset role;
select is((select count(*)::int from public.circles where deleted_at is not null and center_id = 'c0000000-0000-0000-0000-00000000000a'), 0, 'ولا يُحذف شيء منها (كلها أو لا شيء)');

-- ---------------------------------------------------------------- الحذف الناعم الجماعي
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.soft_delete_circles(array['c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000b',
  'c1000000-0000-0000-0000-00000000000c', 'c1000000-0000-0000-0000-00000000000a']::uuid[], 'أُنشئت مكررة'),
  '{"deleted": 3, "ended_enrollments": 2}'::jsonb, 'تُحذف الثلاث بخطوة واحدة (والمكرر في الاختيار مرة واحدة)، وتُنهى تسجيلاتها');
select is((select count(*)::int from jsonb_array_elements(public.deleted_circles()) d where d ->> 'center' = 'مركز أ'), 3, 'وتظهر الثلاث في المحذوفات');
select is((select count(*)::int from jsonb_array_elements(public.deleted_circles()) d where (d ->> 'has_certificates')::boolean), 0, 'بلا شهادات صادرة');
reset role;
select is((select count(*)::int from public.circles where deleted_at is not null and delete_reason = 'أُنشئت مكررة'), 3, 'بالسبب نفسه');
select ok((select deleted_at is null and active from public.circles where id = 'c1000000-0000-0000-0000-00000000000d'), 'غير المختارة لم تُمس');

-- ---------------------------------------------------------------- الاستعادة الجماعية
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.restore_deleted_circles(array['c1000000-0000-0000-0000-00000000000a', 'c1000000-0000-0000-0000-00000000000b']::uuid[]),
  '{"restored": 2, "restored_enrollments": 2, "skipped_enrollments": 0}'::jsonb, 'تُستعاد اثنتان بتسجيلاتهما');
reset role;
select is((select count(*)::int from public.enrollments where status = 'active' and student_id = '51000000-0000-0000-0000-000000000001'), 2, 'والتسجيلان نشطان');

-- ---------------------------------------------------------------- الحذف النهائي الجماعي
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.purge_deleted_circles(array['c1000000-0000-0000-0000-00000000000c', 'c1000000-0000-0000-0000-00000000000d']::uuid[])$$),
  'invalid_state|circle_not_deleted', 'لا يُحذف نهائياً جماعياً ما ليس في المحذوفات (ولا شيء من الدفعة)');
select is(public.purge_deleted_circles(array['c1000000-0000-0000-0000-00000000000c']::uuid[]), '{"purged": 1}'::jsonb, 'والمحذوفة تُحذف نهائياً');
reset role;
select is((select count(*)::int from public.circles where center_id = 'c0000000-0000-0000-0000-00000000000a'), 4, 'وتبقى الأخرى');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.soft_delete_circles(array['c1000000-0000-0000-0000-00000000000e']::uuid[], 'مكررة');
select ok((select (d ->> 'has_certificates')::boolean from jsonb_array_elements(public.deleted_circles()) d where d ->> 'id' = 'c1000000-0000-0000-0000-00000000000e'),
  'المحذوفات تُعلِّم الدورة التي لها شهادة');
select is(pg_temp.err($$select public.purge_deleted_circles(array['c1000000-0000-0000-0000-00000000000e']::uuid[])$$),
  'invalid_state|circle_has_certificates', 'ولا تُحذف نهائياً جماعياً');
reset role;
select is((select count(*)::int from public.circles where id = 'c1000000-0000-0000-0000-00000000000e'), 1, 'وتبقى محذوفة حذفاً ناعماً');

select * from finish();
rollback;
