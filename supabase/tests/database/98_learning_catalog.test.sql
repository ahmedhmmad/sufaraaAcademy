begin;
set search_path=public,extensions;
select plan(13);

insert into public.profiles(id,full_name,username,account_kind) values
  ('98000000-0000-0000-0000-000000000001','Catalog Admin','test.catalog.admin','staff'),
  ('98000000-0000-0000-0000-000000000002','Catalog Learner','test.catalog.learner','student');
insert into public.user_global_roles(user_id,role) values ('98000000-0000-0000-0000-000000000001','admin');
create function pg_temp.catalog_program() returns uuid language sql security definer set search_path='' as $$
  select id from public.programs where code='C01';
$$;
create function pg_temp.offer(p_description text default 'Published course') returns jsonb language sql as $$
  select jsonb_build_object('description_ar',p_description,'outline_ar','First unit','language','ar',
    'mode','live','pricing','monthly','amount','25.50','currency','USD','private_key','must not leak');
$$;
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims',json_build_object('sub',p,'aal','aal2','role','authenticated')::text,true);
$$;

select ok(has_function_privilege('anon','public.learning_catalog()','execute')
  and not has_function_privilege('anon','public.learning_catalog_admin()','execute'), 'visitors can only access published offers');
select is(public.learning_catalog(),'[]'::jsonb,'catalogue starts without public offers');
select pg_temp.login('98000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$select public.learning_catalog_save(pg_temp.catalog_program(),0,'publish',pg_temp.offer())$$,
  '42501','catalog_forbidden','student cannot publish an offer');
reset role;
select pg_temp.login('98000000-0000-0000-0000-000000000001');
set local role authenticated;
select ok((select count(*) from jsonb_array_elements(public.learning_catalog_admin()) e where e->>'code' in
  ('C01','C02','C03','C04','C05','C06','C07','C08'))=8,'all eight coded courses are editable');
select lives_ok($$select public.learning_catalog_save(pg_temp.catalog_program(),0,'save',pg_temp.offer())$$,'admin can save a draft');
select is(public.learning_catalog(),'[]'::jsonb,'draft remains private');
select throws_ok($$select public.learning_catalog_save(pg_temp.catalog_program(),0,'publish',pg_temp.offer())$$,
  'P0001','catalog_conflict','stale editor cannot overwrite a draft');
select throws_ok($$select public.learning_catalog_save(pg_temp.catalog_program(),1,'publish',pg_temp.offer(''))$$,
  'P0001','catalog_incomplete','a public offer requires a description');
select lives_ok($$select public.learning_catalog_save(pg_temp.catalog_program(),1,'publish',pg_temp.offer())$$,'admin publishes a valid offer');
select is(public.learning_catalog()->0->>'amount','25.50','public snapshot contains the monthly price');
select ok(not (public.learning_catalog()->0 ? 'private_key'),'public snapshot strips unknown input');
select public.learning_catalog_save(pg_temp.catalog_program(),2,'save',pg_temp.offer('Updated draft'));
select is(public.learning_catalog()->0->>'description_ar','Published course','editing a draft preserves the published version');
select public.learning_catalog_save(pg_temp.catalog_program(),3,'withdraw','{}'::jsonb);
select is(public.learning_catalog(),'[]'::jsonb,'withdrawal hides the offer immediately');
reset role;

select * from finish();
rollback;
