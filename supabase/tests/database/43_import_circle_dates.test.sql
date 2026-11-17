-- D112: استيراد تاريخي البداية والنهاية المتوقعة للحلقات والدورات: الصلاحية، والتحقق، والكتابة في الحلقة والدورة.
begin;
select plan(15);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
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
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.a', 'staff');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.circles (id, center_id, name, type) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة الفجر', 'hifz'),
  ('c1000000-0000-0000-0000-00000000000b', 'c0000000-0000-0000-0000-00000000000a', 'التأهيلية', 'course');
insert into public.courses (circle_id, title, pass_mark) values ('c1000000-0000-0000-0000-00000000000b', 'التأهيلية', 60);

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$select public.import_circle_dates('c0000000-0000-0000-0000-00000000000a', '[{"row":2,"circle":"التأهيلية","start_date":"2026-04-12","end_date":"2026-12-31"}]'::jsonb, false)$$) like '%forbidden%' or
  (select (public.import_circle_dates('c0000000-0000-0000-0000-00000000000a', '[{"row":2,"circle":"التأهيلية","start_date":"2026-04-12","end_date":"2026-12-31"}]'::jsonb, true) -> 'errors' -> 0 ->> 'code') = 'forbidden'), true, 'المعلم لا يستورد');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
create temp table d1 as select public.import_circle_dates('c0000000-0000-0000-0000-00000000000a',
  '[{"row":2,"circle":"غير موجودة","start_date":"2026-04-12","end_date":null},
    {"row":3,"circle":"حلقة الفجر","start_date":"2026-05-01","end_date":"2026-04-01"}]'::jsonb, true) as j;
select is((select jsonb_array_length(j -> 'errors') from d1), 2, 'حلقة مجهولة ونهاية قبل البداية: خطآن');
create temp table d2 as select public.import_circle_dates('c0000000-0000-0000-0000-00000000000a',
  '[{"row":2,"circle":"التأهيلية","start_date":"2026-04-12","end_date":"2026-12-31"},
    {"row":3,"circle":"حلقة الفجر","start_date":"2026-01-10","end_date":null}]'::jsonb, false) as j;
select is((select (j ->> 'applied')::boolean from d2), true, 'طُبِّق الاستيراد');
reset role;
select is((select start_date::text || '|' || end_date::text from public.courses where circle_id = 'c1000000-0000-0000-0000-00000000000b'), '2026-04-12|2026-12-31', 'تاريخا الدورة');
select is((select plan_end_date::text from public.circles where id = 'c1000000-0000-0000-0000-00000000000b'), '2026-12-31', 'وفي ملف الحلقة كذلك');
select is((select start_date::text from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), '2026-01-10', 'بداية حلقة التحفيظ');
select is((select plan_end_date from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), null, 'والخانة الفارغة لا تكتب شيئاً');

-- مطابقة باسم المعلم حين يختلف اسم الدورة في الملف (D112)
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000b', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 30);
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((public.import_circle_dates('c0000000-0000-0000-0000-00000000000a',
  '[{"row":2,"circle":"قراءة عربية","teacher":"معلم","start_date":"2026-09-01","end_date":null}]'::jsonb, false) ->> 'applied')::boolean, true, 'اسم دورة مختلف ومعلم صحيح: تُطابَق دورته');
reset role;
select is((select start_date::text from public.courses where circle_id = 'c1000000-0000-0000-0000-00000000000b'), '2026-09-01', 'وكُتب تاريخها');

-- الحفظ الجزئي: الصحيح يُحفظ والخاطئ يُعاد في الأخطاء
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
create temp table d3 as select public.import_circle_dates('c0000000-0000-0000-0000-00000000000a',
  '[{"row":2,"circle":"حلقة الفجر","start_date":"2026-02-02","end_date":null},
    {"row":3,"circle":"غير موجودة","start_date":"2026-02-02","end_date":null}]'::jsonb, false) as j;
reset role;
select is((select (j ->> 'count')::int || '|' || jsonb_array_length(j -> 'errors') from d3), '1|1', 'حُفظ الصحيح وأُعيد الخاطئ');
select is((select start_date::text from public.circles where id = 'c1000000-0000-0000-0000-00000000000a'), '2026-02-02', 'والصحيح مكتوب');

-- اسم معلم لا يطابق: لا رجوع إلى اسم دورة معلم آخر
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((public.import_circle_dates('c0000000-0000-0000-0000-00000000000a',
  '[{"row":2,"circle":"التأهيلية","teacher":"اسم لا يوجد","start_date":"2026-03-03","end_date":null}]'::jsonb, true) -> 'errors' -> 0 ->> 'reason'), 'teacher_not_found', 'معلم غير مطابق: خطأ لا كتابة على دورة أخرى');
reset role;

-- تطبيع الاسم: الأول والأخير يكفيان، والهمزة والتاء المربوطة لا تمنعان المطابقة
select ok(private.name_matches('سارة أحمد الحلو', 'ساره منذر خميس الحلو'), 'الاسم الأول والأخير يكفيان مع ة/ه');
select ok(private.name_matches('إسراء علي الأشقر', 'اسراء علي أحمد الاشقر'), 'والهمزات لا تمنع');
select ok(not private.name_matches('سارة أحمد الحلو', 'سارة أحمد النجار'), 'واسم أخير مختلف لا يطابق');

select * from finish();
rollback;
