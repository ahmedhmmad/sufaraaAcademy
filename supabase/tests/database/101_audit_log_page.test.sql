-- D197: صفحة «سجل التعديلات» (spec/84): القيم قبل/بعد، والحجب، والدخول والخروج، والقراءة بالصلاحية
begin;
set search_path=public,extensions;
select plan(24);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims',json_build_object('sub',p,'aal','aal2','role','authenticated')::text,true);
$$;

insert into public.centers(id,name,code,country_code,currency,timezone)
values ('97000000-0000-0000-0000-000000000001','Audit Center','T97','EG','EGP','Africa/Cairo');
insert into public.profiles(id,full_name,username,account_kind) values
  ('97000000-0000-0000-0000-000000000002','Audit Admin','test.audit.admin','staff'),
  ('97000000-0000-0000-0000-000000000003','Audit Teacher','test.audit.teacher','staff');
insert into public.user_global_roles(user_id,role) values ('97000000-0000-0000-0000-000000000002','admin');
insert into public.center_memberships(user_id,center_id,role) values
  ('97000000-0000-0000-0000-000000000003','97000000-0000-0000-0000-000000000001','teacher');

-- ---------------------------------------------------------------- القيم قبل/بعد
select pg_temp.login('97000000-0000-0000-0000-000000000002');
update public.centers set name = 'Audit Center Renamed' where id = '97000000-0000-0000-0000-000000000001';
create temp table last_upd as
  select a.id, a.actor_id, v.old, v.new from audit.audit_log a join audit.audit_values v on v.audit_id = a.id
  where a.entity_type = 'centers' and a.action = 'update' and a.entity_id = '97000000-0000-0000-0000-000000000001'
  order by a.id desc limit 1;
select is((select old ->> 'name' from last_upd), 'Audit Center', 'التعديل يحفظ القيمة قبل');
select is((select new ->> 'name' from last_upd), 'Audit Center Renamed', 'وبعد');
select is((select array(select jsonb_object_keys(new)) from last_upd), array['name'], 'الحقول المتغيرة فقط');
select is((select actor_id from last_upd), '97000000-0000-0000-0000-000000000002'::uuid, 'بمنفِّذه');
select ok((select meta::text not like '%Renamed%' from audit.audit_log where id = (select id from last_upd)),
  'سطر السلسلة نفسه بلا قيم (القيم في الجدول المرافق)');

select is((select v.new ->> 'code' from audit.audit_log a join audit.audit_values v on v.audit_id = a.id
  where a.entity_type = 'centers' and a.action = 'insert' and a.entity_id = '97000000-0000-0000-0000-000000000001'),
  'T97', 'الإضافة تحفظ الصف الجديد');

insert into public.circles(id,center_id,name,type) values
  ('97000000-0000-0000-0000-000000000021','97000000-0000-0000-0000-000000000001','Audit Circle','hifz');
delete from public.circles where id = '97000000-0000-0000-0000-000000000021';
select is((select v.old ->> 'name' from audit.audit_log a join audit.audit_values v on v.audit_id = a.id
  where a.entity_type = 'circles' and a.action = 'delete' and a.entity_id = '97000000-0000-0000-0000-000000000021'),
  'Audit Circle', 'الحذف يحفظ الصف المحذوف');

-- ---------------------------------------------------------------- الحجب والاقتطاع
select is(audit.clean_values('{"national_id_enc":"\\x0123456789abcdef0123456789abcdef0123","fcm_token":"abc","name":"x"}'::jsonb),
  '{"national_id_enc":"محجوب","fcm_token":"محجوب","name":"x"}'::jsonb, 'الأسرار والثنائيات محجوبة');
select is(length(audit.clean_values(jsonb_build_object('body', repeat('a', 5000))) ->> 'body'), 1001, 'النص الطويل يُقتطع');

-- ---------------------------------------------------------------- للإضافة فقط
select throws_ok($$update audit.audit_values set old = null$$, 'P0001', 'forbidden', 'تعديل القيم مرفوض');
select throws_ok($$delete from audit.audit_values$$, 'P0001', 'forbidden', 'حذف القيم مرفوض');
select ok(audit.redact_entity_values('centers', '97000000-0000-0000-0000-000000000001') >= 2, 'الحجب بدالته فقط');
select is((select v.new ->> 'name' from audit.audit_values v where v.audit_id = (select id from last_upd)), 'محجوب', 'القيمة صارت محجوبة');
select ok((select count(*) from audit.audit_log where id = (select id from last_upd)) = 1, 'وسطر التدقيق باقٍ');
select is(audit.verify_chain(), null::bigint, 'السلسلة سليمة بعد القيم والحجب');

-- ---------------------------------------------------------------- الدخول والخروج
select lives_ok($$insert into auth.audit_log_entries(instance_id,id,payload,created_at) values
  ('00000000-0000-0000-0000-000000000000', gen_random_uuid(),
   '{"action":"login","actor_id":"97000000-0000-0000-0000-000000000003","actor_username":"t@x","traits":{"provider":"email"}}', now())$$,
  'سجل المصادقة يُكتب كالمعتاد');
select is((select actor_id from audit.audit_log where action = 'auth_login' and entity_id = '97000000-0000-0000-0000-000000000003'),
  '97000000-0000-0000-0000-000000000003'::uuid, 'الدخول الناجح في سجل التعديلات بصاحبه');
select lives_ok($$insert into auth.audit_log_entries(instance_id,id,payload,created_at) values
  ('00000000-0000-0000-0000-000000000000', gen_random_uuid(), '{"action":"login","actor_id":"not-a-uuid"}', now())$$,
  'بيانات غير متوقعة لا تُفشل الدخول');
select ok(not has_function_privilege('anon','public.log_login_failed(text,text,text,text)','execute')
  and not has_function_privilege('authenticated','public.log_login_failed(text,text,text,text)','execute'),
  'تبليغ الدخول الفاشل للخادم وحده');
select public.log_login_failed('someone', '1.2.3.4', 'ua', 'invalid');
select is((select meta ->> 'identifier' from audit.audit_log where action = 'auth_login_failed' order by id desc limit 1),
  'someone', 'الدخول الفاشل مسجَّل');

-- ---------------------------------------------------------------- القراءة بالصلاحية
select pg_temp.login('97000000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok($$select public.audit_log_page()$$, 'P0001', 'forbidden', 'المعلم لا يرى السجل');
reset role;
select pg_temp.login('97000000-0000-0000-0000-000000000002');
set local role authenticated;
select ok(jsonb_array_length(public.audit_log_page(p_center => '97000000-0000-0000-0000-000000000001', p_action => 'update')) >= 1
  and not exists (select 1 from jsonb_array_elements(public.audit_log_page(p_center => '97000000-0000-0000-0000-000000000001', p_action => 'update')) e
                  where e ->> 'action' <> 'update' or e ->> 'center_id' <> '97000000-0000-0000-0000-000000000001'),
  'مدير النظام يقرأ، والمرشحات تعمل');
select is((select count(*)::int from jsonb_array_elements(public.audit_log_page(p_action => 'auth', p_subject => '97000000-0000-0000-0000-000000000003')) e
  where e ->> 'entity_name' = 'Audit Teacher'), 1, 'الدخول باسم صاحبه');
reset role;

select ok('audit' = any(private.screen_codes()), 'شاشة «سجل التعديلات» في كتالوج الشاشات');

select * from finish();
rollback;
