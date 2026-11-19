-- D133 (spec/52): واتساب آلي عبر SendWhats: الأرقام لا تُعطى إلا لمن يدير الكتاب، والحجز لا يكرر الإرسال، والنتيجة والحالات بدور الخدمة فقط
begin;
select plan(12);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000003', 'موظف أ', 'emp.a', 'staff', '+970591234561'),
  ('a0000000-0000-0000-0000-000000000004', 'موظف ب', 'emp.b', 'staff', '+970591234562'),
  ('a0000000-0000-0000-0000-000000000005', 'موظف بلا رقم', 'emp.c', 'staff', null);
insert into public.staff_details (user_id, whatsapp) values ('a0000000-0000-0000-0000-000000000004', '00970599111222');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
create temp table l as select (public.save_letter(null, 'circular', 'تعميم', null, null, null, '[{"t":"p","x":"نص"}]', null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000001","title":"المدير"}]', null) ->> 'id')::uuid id;
grant select on l to authenticated;
select throws_ok($$ select public.letter_wa_claim((select id from l), 'new', 'batch-0001') $$, 'P0001', null, 'لا واتساب قبل صدور الكتاب');
select public.letter_begin_issue((select id from l));
select private.finalize_letter((select id from l), 'f0000000-0000-4000-8000-000000000004.pdf', 1000, repeat('a', 64), 'seal', 'k1', now(), '9 جمادى الآخرة 1448هـ');
select public.send_letter((select id from l), '{}'::uuid[], false, array['a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000005']::uuid[]);

-- المستلم لا يحجز ولا يرى الأرقام
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok($$ select public.letter_wa_claim((select id from l), 'new', 'batch-0001') $$, 'P0001', 'forbidden', 'المستلم لا يرسل واتساب ولا يرى أرقام غيره');
select throws_ok($$ select public.admin_letter_wa_result((select id from l), 'batch-0001', '[]', null) $$, '42501', null, 'تسجيل النتيجة لدور الخدمة فقط');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
create temp table c as select public.letter_wa_claim((select id from l), 'new', 'batch-0001') j;
select is(jsonb_array_length((select j -> 'recipients' from c)), 2, 'يحجز من له رقم فقط');
select is((select j -> 'recipients' -> 0 ->> 'phone' from c) || '|' || (select j -> 'recipients' -> 1 ->> 'phone' from c), '+970591234561|00970599111222', 'رقم الواتساب أولاً، وإلا الجوال');
select is(jsonb_array_length(public.letter_wa_claim((select id from l), 'new', 'batch-0002') -> 'recipients'), 0, 'لا يُعاد لمن أُرسل له (لا تكرار بضغطتين)');
select is(jsonb_array_length(public.letter_wa_claim((select id from l), 'pending', 'batch-0003') -> 'recipients'), 0, 'ولا التذكير خلال 10 دقائق');
select throws_ok($$ select public.letter_wa_claim((select id from l), 'all', 'batch-0004') $$, 'P0001', 'validation_failed', 'نمط غير معروف يُرفض');

reset role;
select public.admin_letter_wa_result((select id from l), 'batch-0001', '[{"externalId":"a0000000-0000-0000-0000-000000000004","reason":"bad"}]', null);
select is((select string_agg(wa_status, ',' order by user_id) from public.letter_recipients where letter_id = (select id from l) and wa_batch = 'batch-0001'), 'queued,rejected', 'النتيجة: في الطابور، ومرفوض برقم غير صالح');
select is(public.admin_letter_wa_sync((select id from l), 'batch-0001',
  '[{"externalId":"a0000000-0000-0000-0000-000000000003","status":"delivered","deliveredAt":"2026-11-19T10:00:00Z","error":null},{"externalId":"a0000000-0000-0000-0000-000000000004","status":"sent"},{"externalId":"x","status":"sent"}]'), 1,
  'التحديث يمس رسائل الدفعة الصالحة فقط، ولا يُحيي المرفوض');
select is((select wa_status from public.letter_recipients where letter_id = (select id from l) and user_id = 'a0000000-0000-0000-0000-000000000003'), 'delivered', 'وصلت');

-- الفاشل يُعاد له في التذكير دون انتظار
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((select r ->> 'user_id' from jsonb_array_elements(public.letter_wa_claim((select id from l), 'pending', 'batch-0005') -> 'recipients') r), 'a0000000-0000-0000-0000-000000000004', 'المرفوض يُعاد له في التذكير');

select * from finish();
rollback;
