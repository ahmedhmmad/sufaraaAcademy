-- spec/85: حدود النص بعد الاستيراد من ملف: الجدول حتى 300 صف و15 عموداً مقبول، وما فوقها مرفوض، والخلية فوق 500 حرف مرفوضة.
begin;
select plan(5);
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
create function pg_temp.tbl(p_rows int, p_cols int, p_cell text default 'خ') returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('t', 'tbl', 'rows',
    (select jsonb_agg((select jsonb_agg(p_cell) from generate_series(1, p_cols))) from generate_series(1, p_rows))))
$$;
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
grant execute on function pg_temp.tbl(int, int, text) to authenticated;
set local role authenticated;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');

select is(pg_temp.err($$ select public.save_letter(null, 'circular', 'جدول كبير', null, null, null, pg_temp.tbl(300, 15), null, null, '[]', null) $$), 'no_error', 'جدول 300 صف و15 عموداً مقبول');
select is(pg_temp.err($$ select public.save_letter(null, 'circular', 'جدول كبير', null, null, null, pg_temp.tbl(301, 3), null, null, '[]', null) $$), 'validation_failed', '301 صف مرفوض');
select is(pg_temp.err($$ select public.save_letter(null, 'circular', 'جدول كبير', null, null, null, pg_temp.tbl(2, 16), null, null, '[]', null) $$), 'validation_failed', '16 عموداً مرفوض');
select is(pg_temp.err($$ select public.save_letter(null, 'circular', 'جدول كبير', null, null, null, pg_temp.tbl(2, 2, repeat('خ', 501)), null, null, '[]', null) $$), 'validation_failed', 'خلية فوق 500 حرف مرفوضة');
select is(pg_temp.err($$ select public.save_letter(null, 'circular', 'جدول', null, null, null, pg_temp.tbl(50, 10), null, null, '[]', null) $$), 'no_error', 'الحد القديم (50×10) ما زال مقبولاً');

select * from finish();
rollback;
