-- spec/110: خيارات مزامنة الركيزة: سياسة كل حقل شخصي، وجزء التسجيل، وبدء التشغيل بأجزائه، والضبط بالصلاحية والتدقيق.
begin;
select plan(17);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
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
  ('b2700000-0000-0000-0000-000000000001', 'مدرسة الاختبار', 'TSO', 'EG', 'EGP', 'UTC');
update private.rakeeza_settings set center_id = 'b2700000-0000-0000-0000-000000000001', field_policies = '{}', run_parts = null,
  key_enc = 'v1:x:y:z', key_last4 = 'abcd', base_url = 'https://abc.supabase.co', anon_key = 'anon-public-key-123456', running_since = null;
insert into public.profiles (id, full_name, username, account_kind, birth_date, gender) values
  ('b2700000-0000-0000-0000-0000000000a1', 'مدير', 'test.so.admin', 'staff', null, null),
  ('b2700000-0000-0000-0000-0000000000a2', 'موظف', 'test.so.staff', 'staff', null, null),
  ('b2700000-0000-0000-0000-0000000000b1', 'الاسم في سفراء', 'test.so.s1', 'student', '2015-01-01', 'm');
insert into public.user_global_roles (user_id, role) values ('b2700000-0000-0000-0000-0000000000a1', 'admin');
update private.rakeeza_settings set key_set_by = 'b2700000-0000-0000-0000-0000000000a1';
insert into public.students (id, profile_id, home_center_id) values
  ('b2700000-0000-0000-0000-0000000000d1', 'b2700000-0000-0000-0000-0000000000b1', 'b2700000-0000-0000-0000-000000000001');
insert into public.student_details (student_id) values ('b2700000-0000-0000-0000-0000000000d1');
insert into public.circles (id, center_id, name, type) values
  ('b2700000-0000-0000-0000-000000000c01', 'b2700000-0000-0000-0000-000000000001', 'تحفيظ - الأول', 'hifz');
-- الطالب مربوط، وما طُبِّق من الركيزة سابقاً يختلف عن قيم سفراء الحالية (عُدِّلت هنا)
insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values
  ('student', 'b2700000-0000-0000-0000-00000000ae01', 'b2700000-0000-0000-0000-0000000000d1', 'linked',
   '{"applied":{"full_name":"الاسم القديم","birth_date":"2014-05-05"}}'),
  ('section', 'b2700000-0000-0000-0000-00000000ad01', 'b2700000-0000-0000-0000-000000000c01', 'linked', '{"name":"الأول","target_type":"hifz"}');

create function pg_temp.sync() returns jsonb language sql as $$
  select public.admin_rakeeza_students('b2700000-0000-0000-0000-0000000000a1', $j$[
    {"id":"b2700000-0000-0000-0000-00000000ae01","full_name":"الاسم في الركيزة","birth_date":"2016-02-02","gender":"male",
     "phone":"00966501234567","guardian_phone":null,"id_hash":null,
     "enrollments":[{"id":"b2700000-0000-0000-0000-00000000af01","section_id":"b2700000-0000-0000-0000-00000000ad01","status":"active","enrolled_at":"2026-09-01T06:00:00+00:00"}],
     "deleted":false}
  ]$j$)
$$;

-- ── الضبط ──
select pg_temp.login('b2700000-0000-0000-0000-0000000000a2');
select is(pg_temp.err($$select public.set_rakeeza_sync_options('{}', '{"birth_date":"always"}')$$), 'forbidden', 'بلا settings.rakeeza: مرفوض');
select pg_temp.login('b2700000-0000-0000-0000-0000000000a1');
select isnt(pg_temp.err($$select public.set_rakeeza_sync_options('{}', '{"birth_date":"sometimes"}')$$), 'no_error', 'سياسة غير معروفة مرفوضة');
select isnt(pg_temp.err($$select public.set_rakeeza_sync_options('{"structure":false,"students_new":false,"enrollments":false,"profile":false,"attendance":false}', '{}')$$),
  'no_error', 'أجزاء مجدولة كلها مطفأة مرفوضة');
select is(pg_temp.err($$select public.set_rakeeza_sync_options('{"structure":false,"students_new":false,"enrollments":false,"profile":false,"attendance":true}',
  '{"full_name":"off","birth_date":"always","whatsapp":"empty","gender":"default"}')$$), 'no_error', 'المدير يضبط الأجزاء والسياسات');
select is(public.rakeeza_sync_options() -> 'field_policies', '{"full_name":"off","birth_date":"always","whatsapp":"empty"}'::jsonb, 'تُحفظ السياسات («الحالية» لا تُخزَّن)');
select is((select count(*)::int from audit.audit_log where action = 'rakeeza_sync_options'), 1, 'الضبط مدقَّق');
reset request.jwt.claims;

-- ── البيانات الشخصية بالسياسات، والتسجيل مطفأ في هذا التشغيل ──
update private.rakeeza_settings set run_parts = '{"structure":true,"students_new":true,"enrollments":false,"profile":true,"attendance":true}';
set local role service_role;
select pg_temp.sync();
reset role;
select is((select full_name from public.profiles where id = 'b2700000-0000-0000-0000-0000000000b1'), 'الاسم في سفراء', '«لا يُحدَّث»: الاسم كما هو');
select is((select birth_date::text from public.profiles where id = 'b2700000-0000-0000-0000-0000000000b1'), '2016-02-02', '«الركيزة دائماً»: الميلاد يُكتب فوق المعدَّل في سفراء');
select ok((select whatsapp is not null from public.student_details where student_id = 'b2700000-0000-0000-0000-0000000000d1'), '«يملأ الفارغ»: الجوال الفارغ يُملأ');
select is((select count(*)::int from private.rakeeza_conflicts where rakeeza_id = 'b2700000-0000-0000-0000-00000000ae01' and status = 'open'), 0, 'ولا تعارض لأي منها');
select is((select count(*)::int from public.enrollments where student_id = 'b2700000-0000-0000-0000-0000000000d1'), 0, 'جزء التسجيل مطفأ: لا تسجيل');

-- «يملأ الفارغ» لا يكتب فوق قيمة قائمة ولا ينشئ تعارضاً؛ و«الحالية» تنشئ التعارض كما كانت
update public.student_details set whatsapp = '+966509999999' where student_id = 'b2700000-0000-0000-0000-0000000000d1';
update private.rakeeza_settings set run_parts = null, field_policies = '{"whatsapp":"empty","full_name":"default"}';
set local role service_role;
select pg_temp.sync();
reset role;
select is((select whatsapp from public.student_details where student_id = 'b2700000-0000-0000-0000-0000000000d1'), '+966509999999', '«يملأ الفارغ»: القيمة القائمة باقية');
select is((select array_agg(field order by field)::text from private.rakeeza_conflicts where rakeeza_id = 'b2700000-0000-0000-0000-00000000ae01' and status = 'open'),
  '{full_name}', 'و«الحالية» للاسم المعدَّل تعارض كما كانت، ولا تعارض للجوال');
select is((select count(*)::int from public.enrollments where student_id = 'b2700000-0000-0000-0000-0000000000d1' and status = 'active'), 1, 'وبلا أجزاء محددة: التسجيل يعمل');

-- ── بدء التشغيل بأجزائه ──
set local role service_role;
select is(public.admin_rakeeza_begin('manual', 'b2700000-0000-0000-0000-0000000000a1', false,
            '{"structure":false,"students_new":false,"enrollments":false,"profile":false,"attendance":true}') -> 'parts' ->> 'profile', 'false',
  'اليدوي يبدأ بالأجزاء المختارة');
reset role;
select is((select r.parts ->> 'attendance' from private.rakeeza_runs r order by r.started_at desc limit 1), 'true', 'والتشغيل يسجّل أجزاءه');
update private.rakeeza_settings set running_since = null, running_run = null;
select is(pg_temp.err($$select private.admin_rakeeza_begin('manual', 'b2700000-0000-0000-0000-0000000000a1', false,
            '{"structure":false,"students_new":false,"enrollments":false,"profile":false,"attendance":false}')$$), 'validation_failed', 'ولا تشغيل بلا جزء');

select * from finish();
rollback;
