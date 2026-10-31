-- المرحلة 7د و7هـ: أنواع الطلبيات ومرفقاتها
begin;
select plan(14);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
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

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'معلم ب', 'teacher.b', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'teacher');

-- ======================= الأنواع =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select ok((select count(*) from public.request_types) >= 4, 'الأنواع الافتراضية مقروءة');
select is(pg_temp.err($$select public.save_request_type(null, 'نوع جديد')$$), 'forbidden', 'المعلم لا يدير الأنواع');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.save_request_type(null, 'كتب') ->> 'name', 'كتب', 'المدير يضيف نوعاً');
select is(pg_temp.err($$select public.save_request_type(null, 'كتب')$$), 'conflict', 'الاسم فريد');
reset role;

-- ======================= الطلبية بنوع =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table t on commit drop as
  select (public.create_request('c0000000-0000-0000-0000-00000000000a', 'كتب تجويد', null, null, 'normal', '[{"name": "كتاب", "quantity": 4}]', false,
    (select id from public.request_types where name = 'كتب')) ->> 'id')::uuid as id;
select is((select t2.name from public.requests r join public.request_types t2 on t2.id = r.type_id where r.id = (select id from t)), 'كتب', 'الطلبية تحمل نوعها');
select is((select status from public.requests where id = (select id from t)), 'draft', 'وتبقى مسودة');

-- ======================= المرفقات =======================
select ok(public.can_attach_request((select id from t)), 'صاحب المسودة يرفع مرفقاً');
select is(public.add_request_attachment((select id from t), '11111111-1111-1111-1111-111111111111.pdf', 'عرض سعر.pdf', 100, 'application/pdf') ->> 'file_name',
  'عرض سعر.pdf', 'يُحفظ المرفق');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is((select count(*)::int from public.request_attachments), 0, 'معلم مركز آخر لا يرى المرفق');
select is(pg_temp.err($$select public.add_request_attachment((select id from t), '22222222-2222-2222-2222-222222222222.pdf', 'x.pdf', 10, 'application/pdf')$$),
  'forbidden', 'ولا يرفع');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(public.create_request('c0000000-0000-0000-0000-00000000000a', 'أخرى', null, null, 'normal', '[{"name": "قلم", "quantity": 1}]') ->> 'status', 'in_review',
  'الإرسال مع الإنشاء ما زال يعمل');
select public.save_request((select id from t), 'كتب تجويد', null, null, '[{"name": "كتاب", "quantity": 4}]', true);
select ok(not public.can_attach_request((select id from t)), 'بعد الإرسال: لا رفع');
select is(pg_temp.err($$select public.delete_request_attachment((select id from public.request_attachments limit 1))$$), 'forbidden', 'ولا حذف');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((select count(*)::int from public.request_attachments), 1, 'مشرف المركز (المعتمِد) يرى المرفق');

select * from finish();
rollback;
