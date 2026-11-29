-- D205: الإشعار عند «إرسال للتوقيع» لا عند الحفظ
begin;
select plan(9);
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'الموقّع', 'sig.two', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-000000000001', 'aal', 'aal2', 'role', 'authenticated')::text, true);
create temp table t_l (id uuid);
grant all on t_l to authenticated;
insert into t_l select (public.save_letter(null, 'circular', 'تعميم', null, null, null, '[{"t":"p","x":"نص"}]'::jsonb, null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000002","title":"المشرف"}]'::jsonb, '{}'::jsonb) ->> 'id')::uuid;
reset role;
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002'), 0, 'الحفظ لا يُشعر الموقّع');
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-000000000002', 'aal', 'aal2', 'role', 'authenticated')::text, true);
select throws_ok($$ select public.sign_letter((select id from t_l)) $$, null, null, 'لا توقيع قبل الإرسال للتوقيع');
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-000000000001', 'aal', 'aal2', 'role', 'authenticated')::text, true);
select lives_ok($$ select public.request_letter_signing((select id from t_l)) $$, 'إرسال للتوقيع');
reset role;
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002' and kind = 'letter_sign'), 1, 'إشعار توقيع عند الإرسال');
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-000000000002', 'aal', 'aal2', 'role', 'authenticated')::text, true);
select lives_ok($$ select public.sign_letter((select id from t_l)) $$, 'التوقيع بعد الإرسال');
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-000000000001', 'aal', 'aal2', 'role', 'authenticated')::text, true);
select lives_ok($$ select public.save_letter((select id from t_l), 'circular', 'تعميم معدّل', null, null, null, '[{"t":"p","x":"نص جديد"}]'::jsonb, null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000002","title":"المشرف"}]'::jsonb, '{}'::jsonb) $$, 'تعديل بعد الإرسال');
reset role;
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002' and kind = 'letter_edited'), 1, 'إشعار «للعلم» بالتعديل');
select is((select signing_requested_at from public.letters where id = (select id from t_l)), null, 'سقطت حالة الإرسال');
select is((select count(*)::int from public.letter_signers where signed_at is not null), 0, 'سقطت التوقيعات');
select * from finish();
rollback;
