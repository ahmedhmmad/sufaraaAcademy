begin;
select no_plan();

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',p,'aal','aal2','role','authenticated')::text,true)
$$;
create function pg_temp.err(p_statement text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_statement;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id,name,code,country_code,currency,timezone) values
  ('c0000000-0000-0000-0000-00000000000a','مركز المالية','CA','EG','EGP','UTC'),
  ('c0000000-0000-0000-0000-00000000000b','مركز آخر','CB','EG','EGP','UTC');
-- Exercise local funding after center disbursements have been enabled.
update public.centers set finance_disbursement_enabled=true where code in ('CA','CB');

insert into public.profiles (id,full_name,username,account_kind) values
  ('a0000000-0000-0000-0000-000000000001','مدير المالية','opening.admin','staff'),
  ('a0000000-0000-0000-0000-000000000002','معلم المركز','opening.teacher','staff');
insert into public.user_global_roles (user_id,role) values ('a0000000-0000-0000-0000-000000000001','admin');
insert into public.center_memberships (user_id,center_id,role) values
  ('a0000000-0000-0000-0000-000000000002','c0000000-0000-0000-0000-00000000000a','teacher');
insert into public.accounts (id,code,name,type,subtype,currency,center_id) values
  ('d0000000-0000-0000-0000-000000000001','OP-USD-A','صندوق دولار','asset','treasury','USD','c0000000-0000-0000-0000-00000000000a'),
  ('d0000000-0000-0000-0000-000000000002','OP-EGP','صندوق جنيه للمركز','asset','bank','EGP','c0000000-0000-0000-0000-00000000000a'),
  ('d0000000-0000-0000-0000-000000000003','OP-GBP-A','صندوق إسترليني','asset','treasury','GBP','c0000000-0000-0000-0000-00000000000a'),
  ('d0000000-0000-0000-0000-000000000004','OP-USD-B','صندوق دولار ب','asset','treasury','USD','c0000000-0000-0000-0000-00000000000b'),
  ('d0000000-0000-0000-0000-000000000005','OP-EGP-B','صندوق جنيه ب','asset','treasury','EGP','c0000000-0000-0000-0000-00000000000b'),
  ('d0000000-0000-0000-0000-000000000006','OP-LEGACY','حقوق سابقة','equity','general','EGP',null);
insert into public.finance_fx_quotes (id,rate_date,rates,observations) values
  ('e0000000-0000-0000-0000-000000000001','2025-02-02','{"USD":1,"ILS":"3.2","EGP":"51.2","GBP":0.8,"EUR":0.9}','[]');

create temp table results (key text primary key,value jsonb);
grant all on results to authenticated;
create function pg_temp.result(p_key text) returns jsonb language sql as $$ select value from results where key = p_key $$;
create function pg_temp.id(p_key text) returns uuid language sql as $$ select (pg_temp.result(p_key)->>'id')::uuid $$;
create function pg_temp.opening(p_suffix text,p_account_suffix text,p_currency text,p_amount numeric,p_mode text,
  p_on date default '2025-02-02',p_operation uuid default gen_random_uuid(),p_quote uuid default null)
returns jsonb language sql as $$
  select public.record_finance_opening(('c0000000-0000-0000-0000-00000000000' || p_suffix)::uuid,
    ('d0000000-0000-0000-0000-00000000000' || p_account_suffix)::uuid,p_currency,p_amount,p_on,
    p_mode,'محضر الجرد 77',p_operation,p_quote)
$$;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select private.insert_journal_entry('2025-02-02','EGP','قيود سابقة',
  '[{"account_id":"d0000000-0000-0000-0000-000000000002","debit":1000},{"account_id":"d0000000-0000-0000-0000-000000000006","credit":1000}]',
  null,null,'manual',null);
select private.insert_journal_entry('2025-02-03','EGP','قيود لاحقة',
  '[{"account_id":"d0000000-0000-0000-0000-000000000002","debit":200},{"account_id":"d0000000-0000-0000-0000-000000000006","credit":200}]',
  null,null,'manual',null);
set local role authenticated;
insert into results values ('new',pg_temp.opening('a','1','USD',10,'equity','2025-02-02',
  'f0000000-0000-0000-0000-000000000001','e0000000-0000-0000-0000-000000000001'));
select is(pg_temp.result('new')->>'method','opening','new funds are registered as an opening lot');
select is(pg_temp.result('new')->>'opening_reference','محضر الجرد 77','opening reference is saved');
select is(pg_temp.result('new') #>> '{rates,EGP}','51.2','opening date rate is frozen');
select is((pg_temp.opening('a','1','USD',10,'equity','2025-02-02','f0000000-0000-0000-0000-000000000001')->>'id')::uuid,
  pg_temp.id('new'),'retry returns the same opening lot');
select is(pg_temp.err($$ select pg_temp.opening('a','1','USD',12,'equity','2025-02-02','f0000000-0000-0000-0000-000000000001') $$),
  'idempotency_key_reused','retry cannot change amount');
select is(pg_temp.err($$ select pg_temp.opening('a','1','USD',10,'equity') $$),
  'duplicate|finance_opening_duplicate','a second opening for the same center and account is rejected');
select is(pg_temp.err($$ select pg_temp.opening('a','4','USD',10,'equity') $$),'validation_failed|finance_opening_account',
  'opening cannot use the cashbox of another center');
select is(pg_temp.err($$ select pg_temp.opening('a','1','EGP',10,'equity') $$),'validation_failed|finance_opening_account',
  'opening currency must match the selected cashbox');
select is(pg_temp.err($$ select pg_temp.opening('a','3','GBP',1.001,'equity') $$),'validation_failed',
  'more than two decimal places are rejected');
select is(pg_temp.err($$ select pg_temp.opening('a','3','GBP',10,'equity','2025-02-03',gen_random_uuid(),
  'e0000000-0000-0000-0000-000000000001') $$),'validation_failed|finance_rate_date','a different date quote is rejected');
reset role;
select is((select count(*)::int from public.finance_receipts where account_id = 'd0000000-0000-0000-0000-000000000003'),
  0,'invalid quote rolls the opening record back atomically');
select is((select sum(credit) from public.journal_lines l join public.accounts a on a.id=l.account_id
  where l.entry_id=(pg_temp.result('new')->>'entry_id')::uuid and a.code='3000-USD' and a.type='equity'),
  10::numeric,'unbooked opening is credited to equity');
select is((select count(*)::int from public.journal_lines l join public.accounts a on a.id=l.account_id
  where l.entry_id=(pg_temp.result('new')->>'entry_id')::uuid and a.type='income'),0,'opening creates no income line');
select is((select net from (select sum(debit-credit) net from public.journal_lines
  where account_id='d0000000-0000-0000-0000-000000000001') x),10::numeric,'new opening funds the exact selected cashbox');

set local role authenticated;
select is(pg_temp.err($$ select pg_temp.opening('a','2','EGP',1100,'existing') $$),'invalid_state|finance_opening_unavailable',
  'later deposits cannot be counted as opening funds');
insert into results values ('existing',pg_temp.opening('a','2','EGP',800,'existing'));
select ok(pg_temp.result('existing')->>'entry_id' is null,'a booked balance is reserved without a new posting');
select is(pg_temp.err($$ select pg_temp.opening('b','2','EGP',300,'existing') $$),'validation_failed|finance_opening_account',
  'another center cannot use a separately owned cashbox');
insert into results values ('pending',pg_temp.opening('a','3','GBP',15,'equity'));
select ok(pg_temp.result('pending')->>'rates' is null,'opening can wait for an exact-dated quote');
select is(public.record_finance_receipt(p_center := 'c0000000-0000-0000-0000-00000000000a',
  p_id := pg_temp.id('pending'),p_quote := 'e0000000-0000-0000-0000-000000000001') #>> '{rates,EGP}','51.2',
  'existing completion RPC fixes the rate for a waiting opening lot');
select ok(exists (select 1 from jsonb_array_elements(public.finance_workflows('revenue')->'balances') b
  where b->>'method'='opening' and b->>'currency'='USD'),'the available balance identifies its opening source');
reset role;
select is((select sum(debit-credit) from public.journal_lines where account_id='d0000000-0000-0000-0000-000000000002'),
  1200::numeric,'reserving recorded funds leaves the cashbox ledger unchanged');
insert into public.fiscal_periods(country_code,year,month,status) values ('ALL',2025,1,'closed');
set local role authenticated;
select is(pg_temp.err($$ select pg_temp.opening('b','5','EGP',10,'equity','2025-01-02') $$),
  'invalid_state|period_closed','a new equity posting respects the existing period close');
reset role;
set local role authenticated;
select is(pg_temp.err($$ select public.reverse_journal_entry((pg_temp.result('new')->>'entry_id')::uuid,'تصحيح تجريبي') $$),
  'invalid_state|finance_linked_entry','an opening journal is protected from individual reversal');
insert into results values ('voucher',public.save_finance_expense('c0000000-0000-0000-0000-00000000000a',
  'مصروف برصيد افتتاحي',1000,'EGP',gen_random_uuid()));
select public.decide_finance_expense(pg_temp.id('voucher'),true);
insert into results values ('plan',public.pay_finance_voucher(pg_temp.id('voucher')));
select is(array(select x->>'currency' from jsonb_array_elements(pg_temp.result('plan')->'rows') x),
  array['EGP','USD'],'voucher allocator spends the opening lot in the requested currency first, then another opening currency');
select is(pg_temp.result('plan') #>> '{rows,1,method}','opening','the conversion displays its opening source');
select is((pg_temp.result('plan') #>> '{rows,1,covered}')::numeric,200::numeric,
  'foreign opening balance covers the remaining target amount');
select is(public.pay_finance_voucher(pg_temp.id('voucher'),pg_temp.result('plan'),array['cash'])->>'status','paid',
  'the regular voucher RPC consumes both opening lots');
reset role;
select is((select remaining from public.finance_receipts where id=pg_temp.id('new')),6.09::numeric,'exact lot balance decreases by 3.91 USD');
select is((select remaining from public.finance_receipts where id=pg_temp.id('existing')),0::numeric,'booked opening is exhausted first');
select is((select count(*)::int from public.journal_lines l join public.accounts a on a.id=l.account_id
  join public.journal_entries j on j.id = l.entry_id
  where a.type='income' and j.source_id in (pg_temp.id('new'),pg_temp.id('existing'),pg_temp.id('pending'),pg_temp.id('voucher'))),
  0,'registering and paying from opening lots creates no income entries');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$ select pg_temp.opening('b','5','EGP',100,'equity') $$),'forbidden','unprivileged user cannot register an opening');
reset role;
set constraints all immediate;
select * from finish();
rollback;
