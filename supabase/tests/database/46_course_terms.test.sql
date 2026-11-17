-- D117: مدة الدورة ومكافأتها، والتاريخ المتوقع للانتهاء يُحسب تلقائياً ويبقى قابلاً للتعديل.
begin;
select plan(6);

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.programs (id, name, type, code, duration_months, reward_amount) values
  ('b0000000-0000-0000-0000-000000000001', 'دورة اختبار المدة', 'course', 'C91', 3, 100);
insert into public.circles (id, center_id, name, type, program_id, start_date) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'دورة اختبار المدة', 'course', 'b0000000-0000-0000-0000-000000000001', '2026-09-01');
insert into public.courses (circle_id, title, pass_mark, start_date) values ('c1000000-0000-0000-0000-00000000000a', 'دورة اختبار المدة', 60, '2026-09-01');

select is((select plan_end_date::text from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), '2026-12-01', 'النهاية = البداية + 3 أشهر');
select is((select end_date::text from public.courses where circle_id = 'c1000000-0000-0000-0000-00000000000a'), '2026-12-01', 'وفي بيانات الدورة كذلك');
update public.circles set start_date = '2026-10-01' where id = 'c1000000-0000-0000-0000-00000000000a';
select is((select plan_end_date::text from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), '2027-01-01', 'تغيير البداية يعيد حساب النهاية المحسوبة');
update public.circles set plan_end_date = '2027-02-15' where id = 'c1000000-0000-0000-0000-00000000000a';
select is((select plan_end_date::text from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), '2027-02-15', 'والتعديل اليدوي يُحترم');
update public.circles set start_date = '2026-10-05' where id = 'c1000000-0000-0000-0000-00000000000a';
select is((select plan_end_date::text from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), '2027-02-15', 'ولا يُستبدل بعد تغيير البداية');
select is((select reward_amount::int || ' ' || reward_currency from public.programs where code = 'C02'), '100 USD', 'مكافأة القراءة العربية من الكتالوج');

select * from finish();
rollback;
