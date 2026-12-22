-- D277: المعلم يحدّث بياناته بنفسه، وعلم «بيانات ناقصة» لبوابة الموقع، والسيرة الذاتية
begin;
select plan(29);
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v text;
begin
  execute p_sql; return 'no_error';
exception when others then
  get stacked diagnostics v = pg_exception_detail;
  return sqlerrm || case when v like '{%' then coalesce('|' || (v::jsonb ->> 'reason'), '|' || (v::jsonb -> 'fields' ->> 0), '') else '' end;
end $$;
create function pg_temp.save(p_name text, p_phone text, p_wa text, p_birth date default null, p_parts int default null, p_res text default null) returns jsonb language sql as $$
  select public.save_my_staff_details(p_full_name => p_name, p_phone => p_phone, p_whatsapp => p_wa, p_birth_date => p_birth, p_quran_memorized_parts => p_parts, p_residence => p_res)
$$;
create function pg_temp.pending() returns boolean language sql as $$ select (public.me() ->> 'teacher_profile_pending')::boolean $$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teacher.a', 'staff', '+201000000003'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم ب', 'teacher.b', 'staff', '+201000000004'),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف أ', 'sup.a', 'staff', null),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف ب', 'sup.b', 'staff', null),
  ('a0000000-0000-0000-0000-000000000007', 'طالب', 'stu.a', 'student', null);
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (center_id, user_id, role) values
  ('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000003', 'teacher'),
  ('c0000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000004', 'teacher'),
  ('c0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000005', 'center_supervisor'),
  ('c0000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000006', 'center_supervisor');
insert into public.staff_details (user_id, whatsapp, monthly_reward, job_roles, annual_leave_days) values
  ('a0000000-0000-0000-0000-000000000003', '+201000000003', '500', '{teacher}', 21);

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(pg_temp.pending(), false, 'المدير غير المعلم لا يُقفل');
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is(pg_temp.pending(), false, 'ومشرف المركز غير المعلم كذلك');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.pending(), true, 'المعلم مقفل حتى يؤكد بنفسه وإن كان رقمه محفوظاً');

select is(pg_temp.err($$select pg_temp.save('م', '+201000000003', '+201000000003')$$), 'validation_failed|profile_name_invalid', 'الاسم');
select is(pg_temp.err($$select pg_temp.save('معلم أ', ' ', '+201000000003')$$), 'validation_failed|profile_phone_required', 'الجوال فارغ');
select is(pg_temp.err($$select pg_temp.save('معلم أ', '0100', '+201000000003')$$), 'validation_failed|profile_phone_invalid', 'الجوال غير صالح');
select is(pg_temp.err($$select pg_temp.save('معلم أ', '+201000000003', null)$$), 'validation_failed|profile_whatsapp_required', 'الواتساب فارغ');
select is(pg_temp.err($$select pg_temp.save('معلم أ', '+201000000003', '12')$$), 'validation_failed|profile_whatsapp_invalid', 'الواتساب غير صالح');
select is(pg_temp.err($$select pg_temp.save('معلم أ', '+201000000004', '+201000000003')$$), 'conflict|profile_phone_taken', 'جوال مسجل لغيره');
select is(pg_temp.err($$select pg_temp.save('معلم أ', '+201000000003', '+201000000003', '2090-01-01')$$), 'validation_failed|profile_birth_date_invalid', 'ميلاد في المستقبل');
select is(pg_temp.err($$select pg_temp.save('معلم أ', '+201000000003', '+201000000003', null, 31)$$), 'validation_failed|profile_parts_invalid', 'الأجزاء فوق 30');
select is(pg_temp.err($$select pg_temp.save('معلم أ', '+201000000003', '+201000000003', null, 3, repeat('x', 201))$$), 'validation_failed|residence', 'قيد الجدول يسمّي الحقل نفسه');
select is(pg_temp.pending(), true, 'ولم يُحفظ شيء من المرفوض');

select lives_ok($$select pg_temp.save('معلم ألف', '+201000000033', '+970599123456', '1990-05-01', 30, 'غزة')$$, 'الحفظ الصحيح');
select is(pg_temp.pending(), false, 'فتح القفل');
select is(public.get_staff_details('a0000000-0000-0000-0000-000000000003') ->> 'whatsapp', '+970599123456', 'الواتساب محفوظ');
select is(public.get_staff_details('a0000000-0000-0000-0000-000000000003') ->> 'monthly_reward', '500', 'المكافأة لم تُمس');
select is(public.get_staff_details('a0000000-0000-0000-0000-000000000003') -> 'job_roles', '["teacher"]'::jsonb, 'والأدوار الوظيفية لم تُمس');
select is(public.me() -> 'profile' ->> 'full_name', 'معلم ألف', 'والاسم حُدِّث');

select pg_temp.login('a0000000-0000-0000-0000-000000000007');
select is(pg_temp.err($$select pg_temp.save('طالب', '+201000000077', '+201000000077')$$), 'forbidden', 'الطالب لا يستعملها');

select throws_ok($$select public.admin_set_staff_cv('a0000000-0000-0000-0000-000000000003', null, null, null)$$, '42501', null, 'المتصفح لا يكتب مفتاح الملف');
select throws_ok($$select public.admin_staff_cv_key('a0000000-0000-0000-0000-000000000003')$$, '42501', null, 'ولا يقرؤه');

reset role;
select is(private.set_staff_cv('a0000000-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111.pdf', 'cv.pdf', 10), null, 'أول رفع بلا ملف سابق');
select is(private.set_staff_cv('a0000000-0000-0000-0000-000000000003', '22222222-2222-2222-2222-222222222222.pdf', 'cv2.pdf', 12), '11111111-1111-1111-1111-111111111111.pdf', 'والاستبدال يعيد القديم ليُحذف');
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(public.get_staff_cv('a0000000-0000-0000-0000-000000000003') ->> 'name', 'cv2.pdf', 'صاحبها يراها');
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is(public.get_staff_cv('a0000000-0000-0000-0000-000000000003') ->> 'name', 'cv2.pdf', 'ومشرف مركزه');
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
select is(pg_temp.err($$select public.get_staff_cv('a0000000-0000-0000-0000-000000000003')$$), 'forbidden', 'لا مشرف مركز آخر');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(pg_temp.err($$select public.get_staff_cv('a0000000-0000-0000-0000-000000000003')$$), 'forbidden', 'ولا معلم آخر');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
do $$ begin perform public.set_staff_details(p_user => 'a0000000-0000-0000-0000-000000000003', p_full_name => null, p_phone => '+201000000033', p_national_id => null); end $$;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.pending(), true, 'مسح الإدارة للواتساب يعيد طلبه');
select * from finish();
rollback;
