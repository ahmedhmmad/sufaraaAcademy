begin;
select no_plan();

create temp table results(key text primary key,value jsonb);
grant all on results to authenticated;
create function pg_temp.f(p_key text) returns jsonb language sql as $$ select value from results where key=p_key $$;
create function pg_temp.id(p_key text) returns uuid language sql as $$ select (pg_temp.f(p_key)->>'id')::uuid $$;
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',p,'aal','aal2','role','authenticated')::text,true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail=pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb->>'reason' end),'');
end
$$;
create function pg_temp.move(p_from int,p_to int,p_amount numeric,p_operation uuid default null,p_expected numeric default null,
  p_quote uuid default null,p_on date default '2025-06-02') returns jsonb language sql as $$
  select public.finance_academy_transfer(('db000000-0000-0000-0000-00000000000'||p_from)::uuid,
    ('db000000-0000-0000-0000-00000000000'||p_to)::uuid,p_on,p_amount,'مرجع التحويل 111',p_operation,p_expected,p_quote)
$$;

insert into public.centers(id,name,code,country_code,currency,timezone) values
  ('cb000000-0000-0000-0000-000000000001','مركز التحويل','ATC','EG','EGP','UTC');
insert into public.profiles(id,full_name,username,account_kind) values
  ('ab000000-0000-0000-0000-000000000001','محاسب التحويل','academy.transfer.admin','staff'),
  ('ab000000-0000-0000-0000-000000000002','محاسب المركز','academy.transfer.center','staff');
insert into public.user_global_roles(user_id,role) values ('ab000000-0000-0000-0000-000000000001','admin');
insert into public.user_permission_grants(user_id,permission,center_id,granted_by,reason)
select 'ab000000-0000-0000-0000-000000000002',p,'cb000000-0000-0000-0000-000000000001',
  'ab000000-0000-0000-0000-000000000001','Treasury test'
from unnest(array['finance.read','finance.post_entry']) p;
insert into public.accounts(id,code,name,type,subtype,currency,center_id) values
  ('db000000-0000-0000-0000-000000000001','AT-USD','مصدر دولار','asset','treasury','USD',null),
  ('db000000-0000-0000-0000-000000000002','AT-USD-B','بنك دولار','asset','bank','USD',null),
  ('db000000-0000-0000-0000-000000000003','AT-EGP','صندوق جنيه','asset','treasury','EGP',null),
  ('db000000-0000-0000-0000-000000000004','AT-C','صندوق مركز','asset','treasury','USD','cb000000-0000-0000-0000-000000000001'),
  ('db000000-0000-0000-0000-000000000005','AT-EQUITY','إثبات سابق','equity','general','USD',null);
insert into public.finance_fx_quotes(id,rate_date,rates,observations) values
  ('eb000000-0000-0000-0000-000000000001','2025-06-02','{"USD":1,"ILS":3,"EGP":50,"GBP":0.8,"EUR":0.9}','[]'),
  ('eb000000-0000-0000-0000-000000000002','2025-06-03','{"USD":1,"ILS":3,"EGP":51,"GBP":0.8,"EUR":0.9}','[]');

select pg_temp.login('ab000000-0000-0000-0000-000000000001');
select private.insert_journal_entry('2025-06-01','USD','رصيد دفتري سابق',
  '[{"account_id":"db000000-0000-0000-0000-000000000001","debit":10},{"account_id":"db000000-0000-0000-0000-000000000005","credit":10}]',
  null,null,'manual',null);
insert into public.finance_receipts(operation,center_id,received_on,amount,remaining,currency,method,account_id,entered_by)
values (gen_random_uuid(),'cb000000-0000-0000-0000-000000000001','2025-06-01',5,5,'USD','cash',
  'db000000-0000-0000-0000-000000000001','ab000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into results values ('opening',public.record_finance_opening(null,'db000000-0000-0000-0000-000000000001',
  'USD',20,'2025-06-02','equity','محضر الجرد',gen_random_uuid()));
select is(pg_temp.err($$ select pg_temp.move(1,2,26) $$),'invalid_state|insufficient_balance',
  'a transfer cannot spend the historical center reserve');
select is(pg_temp.err($$ select pg_temp.move(1,2,6,null,null,null,'2025-06-01') $$),'invalid_state|insufficient_balance',
  'backdated transfer cannot use the later opening');
select is(pg_temp.err($$ select pg_temp.move(1,4,1) $$),'validation_failed|finance_transfer_cashbox','a center box is rejected');
select is(pg_temp.err($$ select pg_temp.move(1,1,1) $$),'validation_failed|finance_transfer_fields','same account is rejected');
select is(pg_temp.move(1,2,23)->>'rate','1','same currency previews rate one without a quote');
select is((select count(*)::int from jsonb_array_elements(public.finance_academy_transfer_data()->'transfers') t
  where t->>'reference'='مرجع التحويل 111'),0,'preview writes no transfer');
insert into results values ('same',pg_temp.move(1,2,23,'fb000000-0000-0000-0000-000000000001',23));
select is((pg_temp.f('same')->>'destination_amount')::numeric,23::numeric,'same currency moves the exact amount');
select is(jsonb_array_length(pg_temp.f('same')->'source_lots'),1,'tracked lots and unreserved cash can fund one transfer');
select is(pg_temp.move(1,2,23,'fb000000-0000-0000-0000-000000000001',23)->>'id',pg_temp.id('same')::text,
  'confirming the same operation twice returns one transfer even though its source now has insufficient funds');
select is(pg_temp.err($$ select pg_temp.move(1,2,22,'fb000000-0000-0000-0000-000000000001',23) $$),
  'idempotency_key_reused','an operation key cannot change the transfer');
select is(pg_temp.err($$ select pg_temp.move(2,3,3) $$),'validation_failed|finance_transfer_rate','cross currency requires a rate');
select is(pg_temp.err($$ select pg_temp.move(2,3,3,null,null,'eb000000-0000-0000-0000-000000000002') $$),
  'validation_failed|finance_rate_date','quote must belong to the transfer date');
select is((pg_temp.move(2,3,3,null,null,'eb000000-0000-0000-0000-000000000001')->>'destination_amount')::numeric,
  150::numeric,'priced preview computes the destination amount');
select is(pg_temp.err($$ select pg_temp.move(2,3,3,gen_random_uuid(),153,'eb000000-0000-0000-0000-000000000001') $$),
  'conflict|finance_transfer_plan','confirmation cannot use another destination amount');
select is((public.finance_academy_transfer('db000000-0000-0000-0000-000000000002',
  'db000000-0000-0000-0000-000000000003','2025-06-02',3,'إيصال الصراف',p_rates:='{"USD":1,"ILS":3,"EGP":44,"GBP":0.8,"EUR":0.9}',
  p_source:='كشف الصراف',p_reason:='سعر التنفيذ')->>'destination_amount')::numeric,132::numeric,
  'manual rates use an authorized source and reason');
insert into results values ('exchange',pg_temp.move(2,3,3,gen_random_uuid(),150,'eb000000-0000-0000-0000-000000000001'));
select is((pg_temp.move(3,2,0.75,null,null,'eb000000-0000-0000-0000-000000000001')->>'destination_amount')::numeric,
  0.02::numeric,'conversion rounds once to the destination minor unit');
select is((pg_temp.f('exchange')->>'rate')::numeric,50::numeric,'the cross-currency rate is persisted');
select is(pg_temp.f('exchange')->>'quote_id','eb000000-0000-0000-0000-000000000001','the exact quote is persisted');
select is((select count(*)::int from jsonb_array_elements(public.finance_workflows('academy-revenue')->'receipts') x
  where x->>'method'='transfer'),0,'internal transfers are excluded from revenue receipts');
select is((select count(*)::int from jsonb_array_elements(public.finance_workflows('academy-revenue')->'balances') x
  where x->>'method'='transfer' and exists (
    select 1 from jsonb_array_elements(x->'lots') l
    where l->>'id' in (pg_temp.f('same')->>'destination_receipt_id',pg_temp.f('exchange')->>'destination_receipt_id'))),
  2,'destination lots appear in available balances');
select is(public.record_finance_receipt(p_center:=null,p_id:=(pg_temp.f('same')->>'destination_receipt_id')::uuid,
  p_quote:='eb000000-0000-0000-0000-000000000001') #>> '{rates,EGP}','50','same-currency lot can gain rates for later spending');
insert into results values ('voucher',public.save_finance_expense(null,'مصروف من صندوق التحويل',60,'EGP',gen_random_uuid()));
select public.decide_finance_expense(pg_temp.id('voucher'),true);
select is(public.pay_finance_voucher(pg_temp.id('voucher')) #>> '{rows,0,receipt_id}',
  pg_temp.f('exchange')->>'destination_receipt_id','destination lot is directly spendable from the academy treasury');
reset role;

select is((select count(*)::int from public.journal_entries where source_type='finance_academy_transfer' and source_id=pg_temp.id('same')),
  1,'same-currency transfer creates one balanced journal');
select is((select count(*)::int from public.journal_entries where source_type='finance_academy_transfer' and source_id=pg_temp.id('exchange')),
  2,'currency exchange creates a journal in each currency');
select is((select count(*)::int from public.journal_lines l join public.journal_entries j on j.id=l.entry_id
  join public.accounts a on a.id=l.account_id where j.source_type='finance_academy_transfer'
    and j.source_id in (pg_temp.id('same'),pg_temp.id('exchange')) and a.type in ('income','expense')),0,
  'neither transfer posts to income or expense');
select is((select remaining from public.finance_receipts where id=pg_temp.id('opening')),0::numeric,'source opening lot was reduced');
select is((select remaining from public.finance_receipts where account_id='db000000-0000-0000-0000-000000000001'
  and center_id is not null),5::numeric,'historic center reserve was untouched');
select is((select remaining from public.finance_receipts where id=(pg_temp.f('same')->>'destination_receipt_id')::uuid),
  20::numeric,'cross-currency transfer consumes the new source lot');
select is(pg_temp.err($$ select public.reverse_journal_entry(
  (select id from public.journal_entries where source_type='finance_academy_transfer' and source_id=pg_temp.id('exchange') limit 1),
  'عكس قيد واحد') $$),'invalid_state|finance_linked_entry','a linked transfer leg cannot be reversed by itself');

select pg_temp.login('ab000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$ select pg_temp.move(1,2,1) $$),'forbidden','a center cashier cannot transfer academy funds');
select is(pg_temp.err($$ select public.finance_academy_transfer_data() $$),'forbidden','a center reader cannot see the transfer history');
reset role;

set constraints all immediate;
select * from finish();
rollback;
