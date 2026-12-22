-- spec/118: «عرض ك»: مدير النظام يعاين موظفاً للقراءة فقط
begin;
select plan(29);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', '', true), set_config('app.view_as', '', true), set_config('request.headers', '', true);
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v text; s text;
begin
  execute p_sql; return 'no_error';
exception when others then
  get stacked diagnostics v = pg_exception_detail, s = returned_sqlstate;
  return case when s = 'P0001' then sqlerrm || coalesce('|' || (nullif(v, '')::jsonb ->> 'reason'), '') else s end;
end $$;
create function pg_temp.header(p text) returns void language sql as $$
  select set_config('request.headers', json_build_object('x-view-as', p)::text, true) $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, national_id_hash, active, must_change_password) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', repeat('1', 64), true, false),
  ('a0000000-0000-0000-0000-000000000002', 'مدير الأكاديمية', 'director.one', 'staff', repeat('2', 64), true, false),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teacher.a', 'staff', repeat('3', 64), true, false),
  ('a0000000-0000-0000-0000-000000000004', 'معلم بلا بصمة', '900000004', 'staff', null, true, false),
  ('a0000000-0000-0000-0000-000000000005', 'موقوف', 'staff.off', 'staff', repeat('5', 64), false, false),
  ('a0000000-0000-0000-0000-000000000006', 'لم يدخل', 'staff.new', 'staff', repeat('6', 64), true, true),
  ('a0000000-0000-0000-0000-000000000007', 'طالب', 'stu.a', 'student', repeat('7', 64), true, false);
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'), ('a0000000-0000-0000-0000-000000000002', 'academy_director');
insert into public.center_memberships (center_id, user_id, role) values
  ('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'teacher');
insert into public.notifications (user_id, kind, title) values
  ('a0000000-0000-0000-0000-000000000003', 'message', 'رسالة جديدة من فلان'),
  ('a0000000-0000-0000-0000-000000000003', 'request', 'طلبية');
create temp table t_s (k text primary key, v text);
grant all on t_s to authenticated;

set local role authenticated;
-- من يفتح المعاينة ومن يُعرض
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.view_as_start('x', repeat('1', 64))$$), 'forbidden|view_as_admin_only', 'المعلم لا يعاين');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select is(pg_temp.err($$select public.view_as_start('x', repeat('3', 64))$$), 'forbidden|view_as_admin_only', 'ولا مدير الأكاديمية');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.err($$select public.view_as_start('x', repeat('9', 64))$$), 'not_found|view_as_not_found', 'رقم غير موجود');
select is(pg_temp.err($$select public.view_as_start('x', repeat('7', 64))$$), 'not_found|view_as_not_found', 'الطالب خارج النطاق');
select is(pg_temp.err($$select public.view_as_start('x', repeat('1', 64))$$), 'validation_failed|view_as_self', 'لا يعاين نفسه');
select is(pg_temp.err($$select public.view_as_start('x', repeat('5', 64))$$), 'validation_failed|view_as_inactive', 'الموقوف');
select is(pg_temp.err($$select public.view_as_start('x', repeat('6', 64))$$), 'validation_failed|view_as_first_login', 'لم يكمل أول دخول');
select is(public.view_as_start('900000004', repeat('9', 64)) ->> 'name', 'معلم بلا بصمة', 'اسم الدخول بديل البصمة');
insert into t_s select 'old', (public.view_as_start('x', repeat('3', 64)) ->> 'session');
insert into t_s select 's', (public.view_as_start('x', repeat('3', 64)) ->> 'session');

-- الترويسة: من يملكها، وصلاحيتها
select lives_ok($$select public.pre_request()$$, 'بلا ترويسة لا يتغير شيء');
select is(public.view_as_target(), null, 'ولا معاينة');
select pg_temp.header('not-a-session');
select is(pg_temp.err($$select public.pre_request()$$), 'forbidden|view_as_invalid', 'ترويسة غير صالحة تُرفض');
select pg_temp.header((select v from t_s where k = 'old'));
select is(pg_temp.err($$select public.pre_request()$$), 'forbidden|view_as_invalid', 'فتح معاينة جديدة ينهي السابقة');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select pg_temp.header((select v from t_s where k = 's'));
select is(pg_temp.err($$select public.pre_request()$$), 'forbidden|view_as_invalid', 'جلسة غيره لا تنفع مدير الأكاديمية');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select pg_temp.header((select v from t_s where k = 's'));
select is(pg_temp.err($$select public.pre_request()$$), 'forbidden|view_as_invalid', 'ولا الموظف نفسه');
reset role;
update private.view_as_sessions set expires_at = now() - interval '1 second' where id::text = (select v from t_s where k = 's');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select pg_temp.header((select v from t_s where k = 's'));
select is(pg_temp.err($$select public.pre_request()$$), 'forbidden|view_as_invalid', 'المنتهية تُرفض');
reset role;
update private.view_as_sessions set expires_at = now() + interval '1 hour' where id::text = (select v from t_s where k = 's');
delete from public.user_global_roles where user_id = 'a0000000-0000-0000-0000-000000000001';
set local role authenticated;
select is(pg_temp.err($$select public.pre_request()$$), 'forbidden|view_as_invalid', 'من فقد دور مدير النظام تتوقف معاينته');
reset role;
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
select is((select count(*)::int from audit.audit_log where action = 'view_as_started' and actor_id = 'a0000000-0000-0000-0000-000000000001'), 3, 'كل معاينة في السجل');
select is((select count(*)::int from audit.audit_log where action like 'view_as%' and (meta ? 'hash' or meta::text ~ '3333')), 0, 'بلا رقم الهوية');
set local role anon;
select is(pg_temp.err($$select public.pre_request()$$), 'forbidden|view_as_invalid', 'الزائر بالترويسة يُرفض');
select set_config('request.headers', '{}', true);
select lives_ok($$select public.pre_request()$$, 'والزائر بلا ترويسة يمر');

-- إنهاء المعاينة (نقطة حفظ: ما بعد التفعيل للقراءة فقط ولا رجوع عنه)
reset role;
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
savepoint a;
select lives_ok($$select public.view_as_end()$$, 'الإنهاء');
select pg_temp.header((select v from t_s where k = 's'));
select is(pg_temp.err($$select public.pre_request()$$), 'forbidden|view_as_invalid', 'وبعده تُرفض الجلسة');
rollback to a;

-- المعاينة نفسها
select pg_temp.header((select v from t_s where k = 's'));
select public.pre_request();
select is(public.me() -> 'profile' ->> 'id', 'a0000000-0000-0000-0000-000000000003', 'الهوية هوية الموظف');
select is(public.me() -> 'global_roles', '[]'::jsonb, 'وأدواره هو لا أدوار المدير');
select is(public.view_as_target(), 'a0000000-0000-0000-0000-000000000003'::uuid, 'والموظف المعروض معروف للخادم');
select is(pg_temp.err($$update public.profiles set full_name = 'x' where id = 'a0000000-0000-0000-0000-000000000003'$$), '25006', 'لا كتابة في الجداول');
select is(pg_temp.err($$select set_config('transaction_read_only', 'off', true)$$), '25001', 'ولا رجوع عن القراءة فقط');
select is(pg_temp.err($$select public.get_conversation(gen_random_uuid())$$), 'forbidden|view_as_messages_hidden', 'الرسائل محجوبة');
select is((select string_agg(kind, ',') from public.notifications), 'request', 'وإشعارات الرسائل كذلك');
select * from finish();
rollback;
