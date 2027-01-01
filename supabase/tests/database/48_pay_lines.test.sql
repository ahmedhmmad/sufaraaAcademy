-- D119: بنود الرواتب حسب المراكز، والاستيراد بالمطابقة، والدورية في الكشف، والتحويل للدولار
begin;
select plan(20);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'PA', 'PS', 'ILS', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'PB', 'PS', 'ILS', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المحاسب', 'acc.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'المشرف العام', 'gs.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'محمد إبراهيم كمال بدرية', 'tq.badria', 'staff'),
  ('a0000000-0000-0000-0000-000000000012', 'نور زاهر رفيق شحادة', 'tq.nour', 'staff'),
  ('a0000000-0000-0000-0000-000000000013', 'غائبة عن الملف', 'tq.absent', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'accountant'), ('a0000000-0000-0000-0000-000000000002', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role, active) values
  ('a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', 'teacher', true),
  ('a0000000-0000-0000-0000-000000000012', 'c0000000-0000-0000-0000-00000000000b', 'teacher', true),
  ('a0000000-0000-0000-0000-000000000013', 'c0000000-0000-0000-0000-00000000000a', 'teacher', true);

insert into public.circles (id, center_id, name, type, start_date, plan_end_date) values
  ('cc000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'دورة التجويد', 'course', '2026-09-01', '2026-12-01');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('cc000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'main', '2026-09-01');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
create temp table r as select public.import_pay_lines(jsonb_build_array(
  jsonb_build_object('row', 1, 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'section', 'hifz', 'name', 'محمد ابراهيم كمال بدرية', 'job', 'إمام ومحفظ', 'amount', 600, 'currency', 'ILS', 'frequency', 'monthly'),
  jsonb_build_object('row', 2, 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'section', 'hifz', 'name', 'نور زاهر رفيق شحادة', 'job', 'محفظة', 'amount', 300, 'currency', 'ILS', 'frequency', 'monthly'),
  jsonb_build_object('row', 3, 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'section', 'hifz', 'name', 'سامية جمال أبو بيض', 'job', 'مراسلة', 'amount', 400, 'currency', 'ILS', 'frequency', 'monthly'),
  jsonb_build_object('row', 4, 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'section', 'course', 'name', 'محمد إبراهيم كمال بدرية', 'job', 'معلم دورات', 'amount', 350, 'currency', 'ILS', 'frequency', 'every_n', 'every_months', 3),
  jsonb_build_object('row', 5, 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'section', 'course', 'name', 'سامية جمال أبو بيض', 'job', 'دورات سند', 'amount', 350, 'currency', 'ILS', 'frequency', 'per_graduate')
), false) j;
select is((select j #>> '{rows,0,status}' from r), 'match', 'الهمزة لا تمنع المطابقة');
select is((select j #>> '{rows,1,status}' from r), 'other_center', 'في مركز آخر يُبيَّن');
select is((select j #>> '{rows,2,status}' from r), 'not_found', 'غير موجود: يُحفظ باسمه بلا حساب');
select is((select j #>> '{missing,0,name}' from r), 'غائبة عن الملف', 'طاقم المركز غير المذكور في الملف');
select is((select count(*)::int from public.pay_lines), 0, 'المعاينة لا تحفظ');

-- الحفظ بالسطور نفسها (تبدأ بنود كل 3 أشهر من بداية سبتمبر)
select lives_ok($$ select public.import_pay_lines(jsonb_build_array(
  jsonb_build_object('row', 1, 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'section', 'hifz', 'name', 'محمد ابراهيم كمال بدرية', 'job', 'إمام ومحفظ', 'amount', 600, 'currency', 'ILS', 'frequency', 'monthly'),
  jsonb_build_object('row', 3, 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'section', 'hifz', 'name', 'سامية جمال أبو بيض', 'job', 'مراسلة', 'amount', 400, 'currency', 'ILS', 'frequency', 'monthly'),
  jsonb_build_object('row', 4, 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'section', 'course', 'name', 'محمد إبراهيم كمال بدرية', 'job', 'معلم دورات', 'amount', 350, 'currency', 'ILS', 'frequency', 'every_n', 'every_months', 3),
  jsonb_build_object('row', 5, 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'section', 'course', 'name', 'سامية جمال أبو بيض', 'job', 'دورات سند', 'amount', 350, 'currency', 'ILS', 'frequency', 'per_graduate')
), true) $$, 'الحفظ');
-- الاستيراد يبدأ البنود من الشهر الحالي: تُثبَّت كلها على سبتمبر 2026 حتى لا تتغير النتيجة بتاريخ التشغيل
update public.pay_lines set start_month = '2026-09-01' where true;
select is((select count(*)::int from public.pay_lines where user_id is null), 2, 'بندا سامية بلا حساب');

-- إعادة الاستيراد تحدّث ولا تكرر
select lives_ok($$ select public.import_pay_lines(jsonb_build_array(
  jsonb_build_object('row', 1, 'center_id', 'c0000000-0000-0000-0000-00000000000a', 'section', 'hifz', 'name', 'محمد إبراهيم كمال بدرية', 'job', 'إمام ومحفظ', 'amount', 650, 'currency', 'ILS', 'frequency', 'monthly')), true) $$, 'إعادة');
select is((select amount from public.pay_lines where section = 'hifz' and user_id is not null), 650.000, 'تحديث لا تكرار');

-- كشف أكتوبر: الشهري فقط (كل 3 أشهر لم يحن)؛ كشف ديسمبر: معه بند الدورة
create temp table oct as select public.prepare_payroll(2026, 10, 'ILS') j;
select is((select count(*)::int from public.payroll_items i join oct on i.run_id = (oct.j ->> 'id')::uuid where i.frequency = 'every_n'), 0, 'كل 3 أشهر لا يستحق في الشهر الأول');
create temp table dec as select public.prepare_payroll(2026, 12, 'ILS') j;
select is((select count(*)::int from public.payroll_items i join dec on i.run_id = (dec.j ->> 'id')::uuid where i.frequency = 'every_n'), 1, 'ويستحق بعد 3 أشهر');
-- لكل تخريج: صفر ثم العدد × السعر
select lives_ok($$ select public.set_payroll_item_qty((select i.id from public.payroll_items i join dec on i.run_id = (dec.j ->> 'id')::uuid where i.frequency = 'per_graduate'), 2) $$, 'عدد التخريجات');
select is((select i.net from public.payroll_items i join dec on i.run_id = (dec.j ->> 'id')::uuid where i.frequency = 'per_graduate'), 700.000, 'طالبتان × 350');
-- المبلغ بالشيكل مقطوع، وقيمته بالدولار محفوظة: الصرف بالدولار يصرف القيمة نفسها، والعودة تعيد المقطوع (لا سعر صرف)
update public.pay_lines set usd_amount = 100 where frequency = 'per_graduate';
update public.pay_lines set usd_amount = 170 where job = 'إمام ومحفظ';
select is((public.set_pay_currency('PS', 'USD') ->> 'without_usd')::int, 2, 'البنود بلا قيمة دولار تبقى بعملتها');
select is((select amount from public.pay_lines where job = 'إمام ومحفظ'), 170.000, 'يُصرف بقيمة الدولار المكتوبة لا بقسمة 650 على سعر');
select is((select currency from public.pay_lines where frequency = 'per_graduate'), 'USD', 'وصار بالدولار');
select public.set_pay_currency('PS', 'ILS');
select is((select amount from public.pay_lines where job = 'إمام ومحفظ'), 650.000, 'والعودة تعيد المبلغ المقطوع بالشيكل');

-- انتهت الدورة: لا يُتوقع صرف بندها في مارس، ولا يدخل كشفه
select is((select x ->> 'status' from jsonb_array_elements(public.payroll_forecast(2027, 3)) x where x ->> 'frequency' = 'every_n'), 'course_ended', 'الدورة المنتهية لا يُصرف بندها');
select is((select x ->> 'status' from jsonb_array_elements(public.payroll_forecast(2027, 1)) x where x ->> 'frequency' = 'every_n'), 'not_due', 'ليس شهر استحقاقه');
update public.circle_teachers set valid_to = '2026-10-31' where circle_id = 'cc000000-0000-0000-0000-000000000001';
select is((select x ->> 'status' from jsonb_array_elements(public.payroll_forecast(2026, 12)) x where x ->> 'frequency' = 'every_n'), 'no_course', 'نُقلت عنه الدورة: لا بند');
select * from finish();
rollback;
