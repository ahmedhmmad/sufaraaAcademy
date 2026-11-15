-- D100: مراكز أونلاين، واقتراح رمز المركز بإضافة رقم أكبر عند التكرار
begin;
select plan(16);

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

insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف', 'sup.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.centers (id, name, code, country_code, currency) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');

-- ======================= الصلاحية =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.next_center_code('ASHR')$$), 'forbidden', 'مشرف المركز لا يقترح رمز مركز جديد');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000001', 'aal2');
set local role authenticated;

-- ======================= اقتراح الرمز =======================
select is(public.next_center_code('ASHR'), 'ASHR', 'رمز شاغر: الأساس نفسه');
select is((public.upsert_center(p_name => 'العاشر من رمضان', p_code => 'ASHR', p_country => 'EG', p_currency => 'EGP') ->> 'code'), 'ASHR', 'إنشاء مركز بالرمز المقترح');
select is(public.next_center_code('ASHR'), 'ASHR2', 'تكرار الرمز: يُضاف رقم أكبر (2)');
select public.upsert_center(p_name => 'العاشر من رمضان 2', p_code => 'ASHR2', p_country => 'EG', p_currency => 'EGP');
select is(public.next_center_code('ASHR'), 'ASHR3', 'ثم 3');
select is(public.next_center_code('ashr'), 'ASHR3', 'الأحرف الصغيرة تُحوَّل إلى كبيرة');
select is(public.next_center_code('مركز'), 'CENTER', 'أساس عربي بلا أحرف لاتينية: CENTER');
select is(public.next_center_code(''), 'CENTER', 'أساس فارغ');
select is(public.next_center_code('A'), 'CENTER', 'أساس أقصر من حرفين');
select is(public.next_center_code('ABCDEFGHIJKLMNOPQRSTUV'), 'ABCDEFGHIJKLM', 'الأساس الطويل يُقصّ (13) ليتسع للرقم');
select is(public.next_center_code('as hr!'), 'ASHR3', 'الرموز غير المسموحة تُحذف');

-- ======================= أونلاين =======================
select is((public.upsert_center(p_name => 'الأكاديمية الإلكترونية', p_code => 'ONL', p_country => 'EG', p_currency => 'EGP', p_is_online => true) ->> 'is_online')::boolean, true, 'مركز أونلاين');
select is((public.upsert_center(p_name => 'مركز حضوري', p_code => 'ONS', p_country => 'EG', p_currency => 'EGP') ->> 'is_online')::boolean, false, 'الافتراضي حضوري (الاستدعاء القديم بلا المعامل يعمل)');
select is((public.upsert_center(p_id => (select id from public.centers where code = 'ONS'), p_is_online => true, p_expected_version => 1) ->> 'is_online')::boolean, true, 'تحويل مركز حضوري إلى أونلاين');
select is((public.upsert_center(p_id => (select id from public.centers where code = 'ONS'), p_name => 'مركز حضوري', p_expected_version => 2) ->> 'is_online')::boolean, true, 'تعديل آخر لا يمسّ النوع');
select is(pg_temp.err($$select public.upsert_center(p_name => 'مكرر', p_code => 'ONL', p_country => 'EG', p_currency => 'EGP')$$), 'conflict', 'الرمز المكرر يُرفض');

select * from finish();
rollback;
