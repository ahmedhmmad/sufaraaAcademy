-- D124: الكتب الرسمية: المسودة والتوقيع والترقيم والإصدار والإرسال
begin;
select plan(14);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'LA', 'PS', 'ILS', 'UTC'), ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'LB', 'PS', 'ILS', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'المشرف العام', 'gs.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف ب', 'sup.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'الأمير', 'amir.x', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin'), ('a0000000-0000-0000-0000-000000000002', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select lives_ok($$ select public.save_letter(null, 'circular', 'تعميم', null, null, null, '[{"t":"p","x":"نص"}]', null, null, '[]', null) $$, 'مشرف المركز يكتب كتاباً بالتسلسل (D155؛ كان لا ينشئ كتباً)');
delete from public.letters where created_by = 'a0000000-0000-0000-0000-000000000003';

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
create temp table l as select (public.save_letter(null, 'circular', 'تعميم إداري', 'بشأن الاختبار', 'إلى المشرفين', null,
  '[{"t":"h","x":"أولًا: بند"},{"t":"li","x":"تفصيل"}]', null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000002","title":"المشرف العام"},{"user_id":"a0000000-0000-0000-0000-000000000001","title":"مدير الأكاديمية"}]', null) ->> 'id')::uuid id;
select is((select count(*)::int from public.letter_signers where letter_id = (select id from l)), 2, 'موقّعان من الموقع');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002' and kind = 'letter_sign'), 0, 'D204: الحفظ لا يُشعر الموقّع');
select lives_ok($$ select public.request_letter_signing((select id from l)) $$, 'إرسال للتوقيع');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002' and kind = 'letter_sign'), 1, 'الموقّع يُبلَّغ عند الإرسال للتوقيع');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select throws_ok($$ select public.sign_letter((select id from l)) $$, 'P0001', null, 'غير الموقّع لا يوقّع');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select lives_ok($$ select public.sign_letter((select id from l)) $$, 'الموقّع يعتمد');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is((public.letter_begin_issue((select id from l)) ->> 'ref_number'), extract(year from (now() at time zone 'Asia/Gaza'))::int || '-ع001', 'رقم الأرشيف للتعاميم');
select is((select file_mime from public.archive_documents where id = (select archive_id from public.letters where id = (select id from l))), 'application/pdf', 'محجوز في الأرشيف');
-- الإنهاء من الخادم (service_role)
select private.finalize_letter((select id from l), 'f0000000-0000-4000-8000-000000000001.pdf', 1000, repeat('a', 64), 'seal', 'k1', now(), '8 جمادى الآخرة 1448هـ');
select throws_ok($$ select public.save_letter((select id from l), 'circular', 'تعديل', null, null, null, '[{"t":"p","x":"x"}]', null, null, '[]', null) $$, 'P0001', null, 'لا تعديل بعد الإصدار');

select is((public.send_letter((select id from l), array['c0000000-0000-0000-0000-00000000000a']::uuid[], true, null) ->> 'sent')::int, 2, 'مشرف المركز المختار والمشرف العام (لا المرسل)');
select ok(not exists (select 1 from public.letter_recipients where letter_id = (select id from l) and user_id = 'a0000000-0000-0000-0000-000000000004'), 'مشرف مركز لم يُختر لا يستلم');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is((select count(*)::int from jsonb_array_elements(public.letters_list() -> 'letters')), 1, 'المستلم يرى الكتاب');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is((select count(*)::int from jsonb_array_elements(public.letters_list() -> 'letters')), 0, 'وغيره لا يراه');

select * from finish();
rollback;
