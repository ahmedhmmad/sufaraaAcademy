-- تعديل D284: قائمة التقارير الشهرية بلا تقارير الحلقات المحذوفة، والموقوفة باقية.
begin;
select plan(3);
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'نشطة', 'hifz'),
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'موقوفة', 'hifz'),
  ('c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'محذوفة', 'course');
insert into public.monthly_reports (circle_id, center_id, teacher_id, period)
  select id, center_id, 'a0000000-0000-0000-0000-000000000001', '2026-10-01' from public.circles where center_id = 'c0000000-0000-0000-0000-00000000000a';
update public.circles set active = false, archived_at = now() where name <> 'نشطة';
select set_config('request.jwt.claims', '{"sub": "a0000000-0000-0000-0000-000000000001", "aal": "aal1", "role": "authenticated"}', true);
select is(jsonb_array_length(public.list_monthly_reports(null, '2026-10-01')), 3, 'قبل الحذف: الثلاثة');
update public.circles set deleted_at = now(), delete_reason = 'تجربة' where name = 'محذوفة';
select is((select string_agg(x ->> 'circle', '،' order by x ->> 'circle') from jsonb_array_elements(public.list_monthly_reports(null, '2026-10-01')) x), 'موقوفة،نشطة', 'المحذوفة تخرج والموقوفة تبقى');
update public.circles set deleted_at = null, delete_reason = null where name = 'محذوفة';
select is(jsonb_array_length(public.list_monthly_reports(null, '2026-10-01')), 3, 'وتعود مع استعادتها');
select * from finish();
rollback;
