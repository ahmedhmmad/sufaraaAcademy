-- إعداد OpenRouter (D225): المفتاح يُكتب ولا يُقرأ، والضبط لمن يملك settings.ai (المدير افتراضياً)، والمشفَّر لـ service_role وحده
begin;
select plan(20);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;

insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'سكرتير', 'secretary.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000002', 'secretary');

-- السكرتير يملك settings.manage لا settings.ai
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.get_ai_settings()$$, 'P0001', 'forbidden', 'بلا settings.ai: لا يرى الإعداد');
select throws_ok($$select public.set_ai_key('v1:a:b:c', 'abcd')$$, 'P0001', 'forbidden', 'ولا يضبط المفتاح');
select throws_ok($$select private.ai_settings_view()$$, '42501', null, 'ولا يستدعي الدوال الخاصة');
select throws_ok($$select * from private.ai_settings$$, '42501', null, 'ولا يقرأ الجدول');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.get_ai_settings() -> 'has_key', 'false'::jsonb, 'المدير يرى الإعداد: لا مفتاح بعد');
select throws_ok($$select public.set_ai_settings(true, 'meta-llama/llama-3.3-70b-instruct:free', 500)$$, 'P0001', 'invalid_state', 'لا تفعيل بلا مفتاح');
select throws_ok($$select public.set_ai_key('sk-or-v1-plain', 'lain')$$, 'P0001', 'validation_failed', 'المفتاح غير المشفَّر يُرفض');
select is(public.set_ai_key('v1:aXY:dGFn:Y3Q', 'x9Z1') ->> 'key_last4', 'x9Z1', 'يُحفظ المشفَّر ويظهر آخر 4 أحرف');
select ok(not (public.get_ai_settings() ? 'key_enc'), 'الحالة لا تحمل المفتاح المشفَّر');
select is(public.get_ai_settings() ->> 'key_set_by', 'مدير', 'ومن ضبطه');
select throws_ok($$select public.set_ai_settings(true, 'not a model', 500)$$, 'P0001', 'validation_failed', 'اسم نموذج غير صالح يُرفض');
select throws_ok($$select public.set_ai_settings(true, 'openai/gpt-4o-mini', 200)$$, 'P0001', 'validation_failed', 'النموذج المدفوع يُرفض (المجانية فقط)');
select is(public.set_ai_settings(true, 'google/gemma-3-27b-it:free', 200) -> 'enabled', 'true'::jsonb, 'التفعيل مع مفتاح ونموذج مجاني');
select throws_ok($$select public.set_ai_settings(true, 'google/gemma-3-27b-it:free', 200, 'bad model')$$, 'P0001', 'validation_failed', 'اسم احتياطي غير صالح يُرفض');
select is(public.set_ai_settings(true, 'google/gemma-3-27b-it:free', 200, 'openai/gpt-4o-mini') ->> 'fallback_model', 'openai/gpt-4o-mini', 'الاحتياطي المدفوع يُحفظ');
select is(public.set_ai_settings(true, 'google/gemma-3-27b-it:free', 200, '  ') -> 'fallback_model', 'null'::jsonb, 'تفريغه يعني لا طلب مدفوع');
select throws_ok($$select public.admin_ai_runtime()$$, '42501', null, 'المستخدم لا يقرأ المفتاح المشفَّر');
select is(public.set_ai_key(null, null) -> 'enabled', 'false'::jsonb, 'حذف المفتاح يوقف الاستعمال');
reset role;

set local role service_role;
select is(public.admin_ai_runtime() -> 'key_enc', 'null'::jsonb, 'service_role يقرأ المشفَّر (محذوف الآن)');
reset role;

select is((select count(*)::int from audit.audit_log where entity_type = 'ai_settings' and (meta::text like '%v1:%' or meta::text like '%x9Z1%')), 0,
  'سجل التعديلات لا يحمل المفتاح ولا آخر أحرفه');

select * from finish();
rollback;
