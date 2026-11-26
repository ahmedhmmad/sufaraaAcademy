-- D189 (spec/81): علامات أحوال الطلاب وتشكّل الحلقة في تصدير الشهر.
-- الشهر المختبَر هو الشهر الماضي كاملاً. ثمانية طلاب في «حلقة س» بكل حالة دخول وخروج.
begin;
select plan(19);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.m0() returns date language sql as $$ select (date_trunc('month', current_date) - interval '1 month')::date $$;
create function pg_temp.d(p_day int) returns date language sql as $$ select pg_temp.m0() + (p_day - 1) $$;
create function pg_temp.mem(j jsonb, p_n int) returns jsonb language sql as $$
  select x -> 'membership' from jsonb_array_elements(j -> 'rows') x where x ->> 'student_id' = '89000000-0000-0000-0000-00000000000' || p_n
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c8900000-0000-0000-0000-00000000000a', 'مركز أ', 'MA', 'EG', 'EGP', 'UTC'),
  ('c8900000-0000-0000-0000-00000000000b', 'مركز ب', 'MB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a8900000-0000-0000-0000-000000000001', 'مدير', 'd189.admin', 'staff');
insert into public.user_global_roles (user_id, role) values ('a8900000-0000-0000-0000-000000000001', 'admin');
insert into public.profiles (id, full_name, username, account_kind)
  select ('a8900000-0000-0000-0000-00000000001' || n)::uuid, 'طالب ' || n, 'd189.s' || n, 'student' from generate_series(1, 8) n;
-- الطالب 2 جديد (التحق في الشهر)، والباقون قدامى في الأكاديمية؛ والرابع من مركز ب
insert into public.students (id, profile_id, home_center_id, joined_at)
  select ('89000000-0000-0000-0000-00000000000' || n)::uuid, ('a8900000-0000-0000-0000-00000000001' || n)::uuid,
         case when n = 4 then 'c8900000-0000-0000-0000-00000000000b' else 'c8900000-0000-0000-0000-00000000000a' end::uuid,
         case when n = 2 then pg_temp.d(3) else pg_temp.m0() - 400 end
  from generate_series(1, 8) n;
insert into public.circles (id, center_id, name, type) values
  ('c8910000-0000-0000-0000-00000000000a', 'c8900000-0000-0000-0000-00000000000a', 'حلقة س', 'hifz'),
  ('c8910000-0000-0000-0000-00000000000b', 'c8900000-0000-0000-0000-00000000000a', 'حلقة ي', 'hifz'),
  ('c8910000-0000-0000-0000-00000000000c', 'c8900000-0000-0000-0000-00000000000b', 'حلقة ز', 'hifz');

-- تسجيلات سابقة منتهية
insert into public.enrollments (student_id, circle_id, start_date, end_date, status) values
  ('89000000-0000-0000-0000-000000000003', 'c8910000-0000-0000-0000-00000000000b', pg_temp.m0() - 100, pg_temp.d(5), 'transferred'),   -- 3: من حلقة ي
  ('89000000-0000-0000-0000-000000000004', 'c8910000-0000-0000-0000-00000000000c', pg_temp.m0() - 100, pg_temp.d(6), 'transferred'),   -- 4: من مركز ب
  ('89000000-0000-0000-0000-000000000005', 'c8910000-0000-0000-0000-00000000000a', pg_temp.m0() - 200, pg_temp.m0() - 50, 'ended'),     -- 5: كان في الحلقة
  ('89000000-0000-0000-0000-000000000007', 'c8910000-0000-0000-0000-00000000000a', pg_temp.m0() - 300, pg_temp.d(10), 'transferred'),  -- 7: انتقل إلى ي
  ('89000000-0000-0000-0000-000000000008', 'c8910000-0000-0000-0000-00000000000a', pg_temp.m0() - 300, pg_temp.d(12), 'ended');        -- 8: انقطع
-- النقل بين المراكز ينقل المركز الأساسي (D154)
update public.students set home_center_id = 'c8900000-0000-0000-0000-00000000000a' where id = '89000000-0000-0000-0000-000000000004';
insert into public.enrollments (student_id, circle_id, start_date) values
  ('89000000-0000-0000-0000-000000000001', 'c8910000-0000-0000-0000-00000000000a', pg_temp.m0() - 400),  -- 1: مستمر
  ('89000000-0000-0000-0000-000000000002', 'c8910000-0000-0000-0000-00000000000a', pg_temp.d(3)),        -- 2: جديد
  ('89000000-0000-0000-0000-000000000003', 'c8910000-0000-0000-0000-00000000000a', pg_temp.d(5)),
  ('89000000-0000-0000-0000-000000000004', 'c8910000-0000-0000-0000-00000000000a', pg_temp.d(6)),
  ('89000000-0000-0000-0000-000000000005', 'c8910000-0000-0000-0000-00000000000a', pg_temp.d(7)),        -- 5: عائد
  ('89000000-0000-0000-0000-000000000006', 'c8910000-0000-0000-0000-00000000000a', pg_temp.d(8)),        -- 6: قديم بدأ هنا (مستورَد)
  ('89000000-0000-0000-0000-000000000007', 'c8910000-0000-0000-0000-00000000000b', pg_temp.d(10));

select pg_temp.login('a8900000-0000-0000-0000-000000000001');
set local role authenticated;
create temp table x as select public.get_circle_month_export('c8910000-0000-0000-0000-00000000000a', pg_temp.m0()) as j;
reset role;

select is((select jsonb_array_length(j -> 'rows') from x), 8, 'كل من مرّ بالحلقة في الشهر في التقرير (ومنهم من غادرها)');
select is((select pg_temp.mem(j, 1) ->> 'in' from x), 'continuing', 'مسجَّل قبل الشهر: مستمر');
select is((select pg_temp.mem(j, 2) ->> 'in' from x), 'new', 'التحق بالأكاديمية في الشهر: جديد');
select is((select pg_temp.mem(j, 3) ->> 'in' from x), 'from_circle', 'خرج من حلقة في المركز ودخلها: منتقل من حلقة');
select is((select pg_temp.mem(j, 3) ->> 'from' from x), 'حلقة ي', 'ومنها اسم الحلقة');
select is((select pg_temp.mem(j, 4) ->> 'in' from x), 'from_center', 'من حلقة في مركز آخر: منتقل من مركز');
select is((select pg_temp.mem(j, 4) ->> 'from' from x), 'مركز ب', 'واسم المركز');
select is((select pg_temp.mem(j, 5) ->> 'in' from x), 'returning', 'كان فيها وانقطع ثم عاد: عائد');
select is((select pg_temp.mem(j, 6) ->> 'in' from x), 'joined', 'طالب قديم بدأ تسجيله هنا (المستورَد): يُعامل مستمراً لا جديداً');
select is((select pg_temp.mem(j, 7) ->> 'out' from x), 'transferred', 'خرج إلى حلقة أخرى: انتقل منها');
select is((select pg_temp.mem(j, 7) ->> 'to' from x), 'حلقة ي', 'وإلى أين');
select is((select pg_temp.mem(j, 8) ->> 'out' from x), 'left', 'خرج بلا تسجيل بعده: انقطع');
select is((select pg_temp.mem(j, 1) ->> 'out' from x), null, 'الباقي فيها بلا علامة خروج');

select is((select (j -> 'movement' ->> 'start')::int from x), 4, 'أول الشهر: المستمرون ومنهم القديم الذي بدأ هنا');
select is((select (j -> 'movement' ->> 'end')::int from x), 6, 'آخر الشهر = 4 + 4 داخلين − 2 خارجين');
select is((select (j -> 'movement' ->> 'prev')::int from x), 3, 'طلاب آخر الشهر السابق');
select is((select (j -> 'movement' ->> 'retained')::int from x), 1, 'والباقون منهم (الثبات)');
select is((select (j -> 'movement' ->> 'studied_elsewhere')::int from x), 2, 'سبق لهم الدراسة في حلقات أخرى');
select is((select (j -> 'movement' ->> 'returning')::int from x), 1, 'العائدون (تكرار الطالب في الحلقة)');

select * from finish();
rollback;
