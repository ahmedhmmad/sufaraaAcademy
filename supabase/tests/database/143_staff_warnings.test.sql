-- D266 (spec/111): «تنبيه» و«لفت نظر» لموظف، بسطر «بواسطة مدير المركز»، ويصلان للموظف ومدير مركزه
begin;
select plan(22);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.u(n int) returns uuid language sql immutable as $$
  select ('a0000000-0000-0000-0000-0000000001' || lpad(n::text, 2, '0'))::uuid
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;
-- تنبيه من المستخدم الحالي باسمه موقّعاً
create function pg_temp.warn(p_target int, p_kind text default 'warning', p_id uuid default null) returns jsonb language sql as $$
  select public.save_letter(p_id, p_kind, 'تنبيه', null, null, null, '[{"t":"p","x":"نص"}]', null, null,
    jsonb_build_array(jsonb_build_object('user_id', (select auth.uid()), 'title', 'الصفة')),
    jsonb_build_object('target_user_id', pg_temp.u(p_target), 'target_name', 'اسم مزوّر', 'via_center_name', 'مركز مزوّر'))
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-0000000001aa', 'النور', 'WA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-0000000001bb', 'الهدى', 'WB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  (pg_temp.u(1), 'المدير', 'w.adm', 'staff'),
  (pg_temp.u(2), 'مشرف النور', 'w.supa', 'staff'),
  (pg_temp.u(3), 'معلم النور', 'w.tcha', 'staff'),
  (pg_temp.u(4), 'مشرف الهدى', 'w.supb', 'staff'),
  (pg_temp.u(5), 'معلم الهدى', 'w.tchb', 'staff'),
  (pg_temp.u(6), 'موظف بلا مركز', 'w.free', 'staff');
insert into public.user_global_roles (user_id, role) values (pg_temp.u(1), 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  (pg_temp.u(2), 'c0000000-0000-0000-0000-0000000001aa', 'center_supervisor'),
  (pg_temp.u(3), 'c0000000-0000-0000-0000-0000000001aa', 'teacher'),
  (pg_temp.u(4), 'c0000000-0000-0000-0000-0000000001bb', 'center_supervisor'),
  (pg_temp.u(5), 'c0000000-0000-0000-0000-0000000001bb', 'teacher');

-- ===== المعلم لا يوجّه =====
select pg_temp.login(pg_temp.u(3));
select ok(not (public.letters_counts('letters') ->> 'can_warn')::boolean, 'المعلم لا يوجّه تنبيهاً');
select is(public.letter_warning_targets(), '[]'::jsonb, 'ولا قائمة موظفين له');
select is(pg_temp.err($$ select pg_temp.warn(5) $$), 'forbidden|target_out_of_hierarchy', 'ومحاولته مرفوضة');

-- ===== مشرف المركز: لمن تحته فقط =====
select pg_temp.login(pg_temp.u(2));
select ok((public.letters_counts('letters') ->> 'can_warn')::boolean, 'مشرف المركز يوجّه');
select is((select string_agg(x ->> 'id', ',') from jsonb_array_elements(public.letter_warning_targets()) x), pg_temp.u(3)::text, 'وقائمته معلمو مركزه فقط');
select is(pg_temp.err($$ select pg_temp.warn(5) $$), 'forbidden|target_out_of_hierarchy', 'لا لمعلم مركز آخر');
select is(pg_temp.err($$ select pg_temp.warn(1) $$), 'forbidden|target_out_of_hierarchy', 'ولا لمن فوقه');
select is(pg_temp.warn(3) -> 'meta' ->> 'via_center_name', null, 'وإن كان هو مدير المركز فلا سطر «بواسطة»');

-- ===== الإدارة =====
select pg_temp.login(pg_temp.u(1));
create temp table w as select pg_temp.warn(3) as j;
select is((select j -> 'meta' ->> 'target_name' from w), 'معلم النور', 'اسم الموظف من القاعدة لا من العميل');
select is((select j -> 'meta' ->> 'via_center_name' from w), 'النور', 'وبواسطة مدير مركزه');
select is(pg_temp.warn(2, 'attention') -> 'meta' ->> 'via_center_name', null, 'التنبيه لمدير المركز نفسه بلا «بواسطة»');
select is(pg_temp.warn(6) -> 'meta' ->> 'via_center_name', null, 'ولا لمن لا مركز له');
select is(pg_temp.err($$ select public.save_letter(null, 'warning', 'تنبيه', null, null, null, '[{"t":"p","x":"نص"}]', null, null, '[]', null) $$),
  'validation_failed', 'التنبيه بلا موظف مرفوض');
select is(pg_temp.err(format($$ select public.save_letter(%L, 'letter', 'كتاب', null, null, null, '[{"t":"p","x":"نص"}]', null, null, '[]', null) $$, (select j ->> 'id' from w))),
  'invalid_state|kind_locked', 'ولا يتحول التنبيه كتاباً (نسخة تطبيق قديمة)');

-- ===== الإرسال: للموظف ومدير مركزه فقط =====
update public.letters set status = 'issued', ref_number = '2026-ع901', issued_on = current_date where id = (select (j ->> 'id')::uuid from w);
select lives_ok(format($$ select public.send_letter(%L, array['c0000000-0000-0000-0000-0000000001bb']::uuid[], true, array[%L]::uuid[]) $$,
  (select j ->> 'id' from w), pg_temp.u(5)), 'الإرسال ينجح');
select results_eq(
  format($$ select user_id from public.letter_recipients where letter_id = %L order by user_id $$, (select j ->> 'id' from w)),
  $$ values (pg_temp.u(2)), (pg_temp.u(3)) $$, 'المستلمان الموظف ومدير مركزه، ولا يُلتفت لغيرهما');
select is((select count(*)::int from public.notifications n where n.user_id = pg_temp.u(3) and n.title like 'تنبيه جديد:%'), 1, 'ويصل الموظف إشعار باسم النوع');

-- ===== من يراه =====
select pg_temp.login(pg_temp.u(3));
select is(public.get_letter((select (j ->> 'id')::uuid from w)) ->> 'kind', 'warning', 'الموظف يراه');
select ok(exists (select 1 from jsonb_array_elements(public.letters_page('letters', 'inbox', null, 20, 0) -> 'items') x
  where x ->> 'target_name' = 'معلم النور'), 'وفي وارده باسمه');
select pg_temp.login(pg_temp.u(2));
select is(public.get_letter((select (j ->> 'id')::uuid from w)) ->> 'kind', 'warning', 'ومدير مركزه يراه');
select pg_temp.login(pg_temp.u(4));
select is(public.get_letter((select (j ->> 'id')::uuid from w)), null, 'ومدير مركز آخر لا يراه');
select pg_temp.login(pg_temp.u(5));
select is(public.get_letter((select (j ->> 'id')::uuid from w)), null, 'ولا معلم آخر');

select * from finish();
rollback;
