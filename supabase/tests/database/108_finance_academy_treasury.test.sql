begin;
select no_plan();

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',p,'aal','aal2','role','authenticated')::text,true)
$$;

insert into public.centers(id,name,code,country_code,currency,timezone) values
  ('c0000000-0000-0000-0000-00000000000a','مركز أ','TR-A','EG','EGP','UTC'),
  ('c0000000-0000-0000-0000-00000000000b','مركز ب','TR-B','EG','EGP','UTC');
insert into public.profiles(id,full_name,username,account_kind) values
  ('a0000000-0000-0000-0000-000000000001','مدير المالية','treasury.admin','staff'),
  ('a0000000-0000-0000-0000-000000000002','محاسب المركز','treasury.center','staff');
insert into public.user_global_roles(user_id,role) values ('a0000000-0000-0000-0000-000000000001','admin');
insert into public.user_permission_grants(user_id,permission,center_id,granted_by,reason) values
  ('a0000000-0000-0000-0000-000000000002','finance.read','c0000000-0000-0000-0000-00000000000a','a0000000-0000-0000-0000-000000000001','Treasury test'),
  ('a0000000-0000-0000-0000-000000000002','finance.post_entry','c0000000-0000-0000-0000-00000000000a','a0000000-0000-0000-0000-000000000001','Treasury test');
insert into public.finance_fx_quotes(id,rate_date,rates,observations) values
  ('e0000000-0000-0000-0000-000000000001','2025-03-04','{"USD":1,"ILS":3.2,"EGP":51.2,"GBP":0.8,"EUR":0.9}','[]');

create temp table results(key text primary key,value jsonb);
grant all on results to authenticated;
create function pg_temp.field(p_key text,p_field text) returns text language sql as $$
  select value ->> p_field from results where key=p_key
$$;
create function pg_temp.academy_balance(p_snapshot jsonb,p_account uuid) returns numeric language sql as $$
  select coalesce((select (a ->> 'amount')::numeric from jsonb_array_elements(p_snapshot -> 'academy_cashboxes') a
    where a ->> 'id'=p_account::text),0)
$$;
create function pg_temp.receive(p_owner uuid,p_amount numeric,p_account uuid default null) returns jsonb language sql as $$
  select public.record_finance_receipt(p_center := p_owner, p_operation := gen_random_uuid(),
    p_on := '2025-03-04',p_amount := p_amount,p_currency := 'EGP',p_method := 'cash',p_account := p_account)
$$;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into results values ('baseline',public.finance_workflows(p_tab := 'academy-revenue',p_currency := 'EGP'));
insert into results values
  ('academy',pg_temp.receive(null,1000)),
  ('a',pg_temp.receive('c0000000-0000-0000-0000-00000000000a',100)),
  ('b',pg_temp.receive('c0000000-0000-0000-0000-00000000000b',300));
select is(pg_temp.field('academy','center_id'),null,'academy receipt has its own scope');
select is((select count(distinct value ->> 'account_id')::int from results),3,'one currency uses three independent cashboxes');
select is(public.create_finance_cashbox('c0000000-0000-0000-0000-00000000000a','EGP'),
  pg_temp.field('a','account_id')::uuid,'treasury setup reuses the existing center cashbox');
select throws_ok($$ select pg_temp.receive('c0000000-0000-0000-0000-00000000000a',10,pg_temp.field('academy','account_id')::uuid) $$,
  'P0001','validation_failed','center revenue cannot go into the academy cashbox');
select throws_ok($$ select pg_temp.receive('c0000000-0000-0000-0000-00000000000a',10,pg_temp.field('b','account_id')::uuid) $$,
  'P0001','validation_failed','center revenue cannot go into another center cashbox');
select throws_ok($$ select pg_temp.receive(null,10,pg_temp.field('a','account_id')::uuid) $$,
  'P0001','validation_failed','academy revenue cannot go into a center cashbox');
select throws_ok($$ select public.record_finance_opening('c0000000-0000-0000-0000-00000000000a',
  pg_temp.field('academy','account_id')::uuid,'EGP',10,'2025-03-04','equity','محضر الجرد',gen_random_uuid()) $$,
  'P0001','validation_failed','opening cash for a center cannot use the academy treasury');
select is(public.record_finance_receipt(p_center := null,p_id := pg_temp.field('academy','id')::uuid,
    p_quote := 'e0000000-0000-0000-0000-000000000001') #>> '{rates,EGP}','51.2','pending academy receipt can fix its dated rate');
select is(array(select r ->> 'id' from jsonb_array_elements(
    public.finance_workflows(p_tab := 'academy-revenue',p_currency := 'EGP') -> 'receipts') r
    where r ->> 'id' in (select value ->> 'id' from results)),
  array[pg_temp.field('academy','id')],'academy filter shows only the academy receipt');
select is(pg_temp.academy_balance(public.finance_workflows(p_tab := 'academy-revenue',p_currency := 'EGP'),
    pg_temp.field('academy','account_id')::uuid)
  - pg_temp.academy_balance((select value from results where key='baseline'),pg_temp.field('academy','account_id')::uuid),
  1000::numeric,'academy treasury increases by the academy receipt');
select public.set_finance_center_disbursement('c0000000-0000-0000-0000-00000000000a',true);
insert into results values ('expense',public.save_finance_expense('c0000000-0000-0000-0000-00000000000a',
  'مصروف المركز',101,'EGP',gen_random_uuid()));
select public.decide_finance_expense(pg_temp.field('expense','id')::uuid,true);
select is(public.pay_finance_voucher(pg_temp.field('expense','id')::uuid)->>'sufficient','false',
  'neither academy cash nor other centers can cover a center voucher');
reset role;

select is((select l.credit from public.journal_lines l join public.accounts a on a.id=l.account_id
  where l.entry_id=pg_temp.field('academy','entry_id')::uuid and a.code='4300-EGP'),1000::numeric,
  'academy receipt credits the academy income account');
select is((select a.center_id::text from public.accounts a where a.id=pg_temp.field('a','account_id')::uuid),
  'c0000000-0000-0000-0000-00000000000a','center cashbox is owned by the center');
-- Simulate a center reservation historically booked against the academy bank balance.
insert into public.finance_receipts(operation,center_id,received_on,amount,remaining,currency,method,account_id,entered_by)
values (gen_random_uuid(),'c0000000-0000-0000-0000-00000000000a','2025-03-04',70,70,'EGP','cash',
  pg_temp.field('academy','account_id')::uuid,'a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.academy_balance(public.finance_workflows(p_tab := 'academy-revenue',p_currency := 'EGP'),
    pg_temp.field('academy','account_id')::uuid)
  - pg_temp.academy_balance((select value from results where key='baseline'),pg_temp.field('academy','account_id')::uuid),930::numeric,
  'historical center reserves are not included in the academy treasury balance');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(public.finance_workflows(p_tab := 'academy-revenue')->>'academy',null,'a scoped reader cannot access the academy scope');
select is(public.finance_workflows(p_tab := 'academy-revenue')->>'academy_cashboxes',null,'a scoped reader cannot access academy cash balances');
select is(public.finance_workflows(p_tab := 'academy-revenue')->'receipts','[]'::jsonb,'a scoped reader cannot access academy receipts');
select throws_ok($$ select pg_temp.receive(null,1) $$,'P0001','forbidden','a center cashier cannot record academy revenue');
select lives_ok($$ select pg_temp.receive('c0000000-0000-0000-0000-00000000000a',1) $$,
  'a center cashier can record revenue for their own center');
reset role;

select * from finish();
rollback;
