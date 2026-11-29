-- D213: «إرسال للتوقيع» يعيد للمُعِدّ الموقّعين الآخرين الذين لهم رقم واتساب
begin;
select plan(3);
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff', '+970591234560'),
  ('a0000000-0000-0000-0000-000000000002', 'موقّع برقم', 'sig.two', 'staff', '+970591234561'),
  ('a0000000-0000-0000-0000-000000000003', 'موقّع بلا رقم', 'sig.three', 'staff', null);
insert into public.staff_details (user_id, whatsapp) values ('a0000000-0000-0000-0000-000000000002', '00970599111222');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-000000000001', 'aal', 'aal2', 'role', 'authenticated')::text, true);
create temp table t_l as select (public.save_letter(null, 'circular', 'تعميم', null, null, null, '[{"t":"p","x":"نص"}]'::jsonb, null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000001","title":"المدير"},{"user_id":"a0000000-0000-0000-0000-000000000002","title":"المشرف"},{"user_id":"a0000000-0000-0000-0000-000000000003","title":"الأمين"}]'::jsonb, '{}'::jsonb) ->> 'id')::uuid id;
create temp table t_r as select public.request_letter_signing((select id from t_l)) j;
select is(jsonb_array_length((select j -> 'signers' from t_r)), 1, 'الموقّعون برقم فقط، وبلا المُعِدّ نفسه');
select is((select j -> 'signers' -> 0 ->> 'phone' from t_r), '00970599111222', 'رقم الواتساب أولاً');
select is((select j ->> 'kind' from t_r), 'circular', 'نوع الكتاب للرسالة');
select * from finish();
rollback;
