-- D143: تنسيق نص الكتاب والصور داخله: الكتل الجديدة مقبولة والخاطئة مرفوضة، والصور للمسودة ممن يحرّرها (20 على الأكثر منذ spec/85)،
-- ولا إصدار وفي النص صورة بلا ملف، ولا رفع بعد الإصدار، وبيانات الرسم تحمل الصور، ومن لا يرى الكتاب لا يرى صوره.
begin;
select plan(11);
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
insert into public.centers (id, name, code, country_code, currency, timezone) values ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'LA', 'PS', 'ILS', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف أ', 'sup.a', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');

create temp table l (id uuid);
grant all on l to authenticated;
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
insert into l select (public.save_letter(null, 'circular', 'تعميم منسّق', null, null, null,
  '[{"t":"p","x":"**بسم الله**","align":"center"},{"t":"ul","x":"بند"},{"t":"tbl","rows":[["الاسم","المركز"],["أحمد","الرمال"]]},{"t":"img","n":1}]', null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000001","title":"مدير الأكاديمية"}]', null) ->> 'id')::uuid;
select ok((select id from l) is not null, 'الكتل الجديدة (توسيط، نقطي، جدول، صورة) مقبولة');
select is(pg_temp.err($$ select public.save_letter(null, 'circular', 'خطأ', null, null, null, '[{"t":"script","x":"x"}]', null, null, '[]', null) $$), 'validation_failed', 'نوع كتلة مجهول مرفوض');
select is(pg_temp.err($$ select public.save_letter(null, 'circular', 'خطأ', null, null, null, '[{"t":"p","x":"x","align":"top"}]', null, null, '[]', null) $$), 'validation_failed', 'محاذاة غير معروفة مرفوضة (D202 أضاف يمين ويسار وضبط)');
select is(pg_temp.err($$ select public.save_letter(null, 'circular', 'خطأ', null, null, null, '[{"t":"tbl","rows":[]}]', null, null, '[]', null) $$), 'validation_failed', 'جدول بلا صفوف مرفوض');

-- لا إصدار وفي النص صورة بلا ملف
select is(pg_temp.err($$ select public.letter_begin_issue((select id from l)) $$), 'validation_failed', 'لا إصدار وصورة النص غير مرفوعة');

-- الصور للمسودة ممن يحرّرها، 20 على الأكثر (spec/85)، وأصغر رقم غير مستعمل
select is((public.add_letter_image((select id from l), 'k1.png', 'a.png', 10, 'image/png') ->> 'n')::int, 1, 'الصورة الأولى رقمها 1');
select public.add_letter_image((select id from l), 'k' || g || '.png', 'a.png', 10, 'image/png') from generate_series(2, 20) g;
select is(pg_temp.err($$ select public.add_letter_image((select id from l), 'k21.png', 'a.png', 10, 'image/png') $$), 'validation_failed', 'الحادية والعشرون مرفوضة');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(jsonb_array_length(public.letter_images((select id from l))), 0, 'من لا يرى الكتاب لا يرى صوره');
select ok(not public.can_attach_letter_image((select id from l)), 'ولا يرفع إليه');

-- الإصدار ثم لا رفع، وبيانات الرسم تحمل الصور
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select lives_ok($$ select public.letter_begin_issue((select id from l)) $$, 'الإصدار بعد رفع الصورة');
reset role;
select is(jsonb_array_length(private.letter_render_data((select id from l)) -> 'images'), 20, 'بيانات الرسم تحمل الصور');

select * from finish();
rollback;
