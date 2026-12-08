-- spec/107 المهمة 6: exam_committee_teachers: معلمو مركز الحلقة لمن يملك إنشاء الاختبار فيها.
begin;
select plan(5);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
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
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000003', 'معلم الحلقة', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'عضو ثان', 'teacher.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'معلم مركز آخر', 'teacher.o', 'staff'),
  ('a0000000-0000-0000-0000-000000000007', 'مشرف', 'super.a', 'staff');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000b', 'teacher'),
  ('a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');
insert into public.circles (id, center_id, name, type, programs) values
  ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'حلقة تحفيظ', 'hifz', array['arabic_reading']);
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003', 'main', current_date - 90);

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is((select jsonb_array_length(public.exam_committee_teachers('c1000000-0000-0000-0000-000000000002') -> 'teachers')), 2,
  'معلم الحلقة يرى معلمي مركزها فقط');
select is((select public.exam_committee_teachers('c1000000-0000-0000-0000-000000000002') -> 'teachers' -> 0 ->> 'name'), 'عضو ثان',
  'مرتبون بالاسم');
select is((select public.exam_committee_teachers('c1000000-0000-0000-0000-000000000002') ->> 'center_id'),
  'c0000000-0000-0000-0000-00000000000a', 'ويعاد مركز الحلقة');

select pg_temp.login('a0000000-0000-0000-0000-000000000006');
select is(pg_temp.err($$select public.exam_committee_teachers('c1000000-0000-0000-0000-000000000002')$$), 'forbidden', 'معلم مركز آخر ممنوع');
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.err($$select public.exam_committee_teachers('00000000-0000-0000-0000-000000000099')$$), 'not_found', 'حلقة غير موجودة');

select * from finish();
rollback;
