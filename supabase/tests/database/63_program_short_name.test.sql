-- D136: الاسم المختصر للبرنامج يضبطه من يدير البرامج فقط، والفارغ يمسحه، والطويل يُرفض
begin;
select plan(4);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'موظف', 'emp.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
insert into public.programs (id, name, type) values ('b0000000-0000-0000-0000-000000000001', 'دورة التلاوة والتجويد التأهيلية', 'course');
grant select on public.programs to authenticated;

set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is(public.set_program_short_name('b0000000-0000-0000-0000-000000000001', ' دورة تأهيلية ') ->> 'short_name', 'دورة تأهيلية', 'المدير يضبط الاسم المختصر');
select throws_ok($$ select public.set_program_short_name('b0000000-0000-0000-0000-000000000001', repeat('ا', 41)) $$, 'P0001', 'validation_failed', 'أطول من 40 يُرفض');
select ok(public.set_program_short_name('b0000000-0000-0000-0000-000000000001', '') ->> 'short_name' is null, 'الفارغ يمسحه فيعود الاسم الكامل');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select throws_ok($$ select public.set_program_short_name('b0000000-0000-0000-0000-000000000001', 'دورة') $$, 'P0001', 'forbidden', 'غير المخوَّل لا يضبطه');

select * from finish();
rollback;
