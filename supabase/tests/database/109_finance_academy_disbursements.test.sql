begin;
select no_plan();
create temp table results(key text primary key, value jsonb);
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
create function pg_temp.expense(p_center uuid,p_currency text,p_amount numeric) returns jsonb language sql as $$
  select public.save_finance_expense(p_center,'مصروف تجريبي',p_amount,p_currency,gen_random_uuid())
$$;
create function pg_temp.receipt(p_center uuid,p_currency text,p_amount numeric) returns jsonb language sql as $$
  select public.record_finance_receipt(p_center := p_center,p_operation := gen_random_uuid(),p_on := '2025-04-05',
    p_amount := p_amount,p_currency := p_currency,p_method := 'cash',p_quote := 'e9000000-0000-0000-0000-000000000001')
$$;

insert into public.centers(id,name,code,country_code,currency,timezone) values
  ('c9000000-0000-0000-0000-000000000001','مركز ١','DFA','EG','EGP','UTC'),
  ('c9000000-0000-0000-0000-000000000002','مركز ٢','DFB','EG','EGP','UTC');
insert into public.profiles(id,full_name,username,account_kind) values
  ('a9000000-0000-0000-0000-000000000001','مدير المالية','disburse.admin','staff'),
  ('a9000000-0000-0000-0000-000000000002','محاسب مركز','disburse.center','staff');
insert into public.user_global_roles(user_id,role) values ('a9000000-0000-0000-0000-000000000001','admin');
insert into public.user_permission_grants(user_id,permission,center_id,granted_by,reason)
select 'a9000000-0000-0000-0000-000000000002',p,'c9000000-0000-0000-0000-000000000001',
  'a9000000-0000-0000-0000-000000000001','Treasury test'
from unnest(array['finance.read','finance.pay','finance.reverse','expenses.create','expenses.approve']) p;
insert into public.finance_fx_quotes(id,rate_date,rates,observations) values
  ('e9000000-0000-0000-0000-000000000001','2025-04-05','{"USD":1,"ILS":3,"EGP":50,"GBP":0.8,"EUR":0.9}','[]');
select is((select count(*)::int from public.centers where id::text like 'c9000000-%' and finance_disbursement_enabled),
  0,'center payout starts disabled');

select pg_temp.login('a9000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into results values
  ('academy-egp',pg_temp.receipt(null,'EGP',50)),('academy-usd',pg_temp.receipt(null,'USD',10)),
  ('center-egp',pg_temp.receipt('c9000000-0000-0000-0000-000000000001','EGP',1000)),
  ('academy',pg_temp.expense(null,'EGP',150)),
  ('for-center',pg_temp.expense('c9000000-0000-0000-0000-000000000001','EGP',100)),
  ('for-center-2',pg_temp.expense('c9000000-0000-0000-0000-000000000002','EGP',100));
select is(pg_temp.f('academy')->>'center_id',null,'academy expense is recorded without center ownership');
select is(public.decide_finance_expense(pg_temp.id('academy'),true)->>'status','approved','academy expense can be approved');
select is((select count(*)::int from unnest(array['ILS','USD','EGP','GBP','EUR']) c
  where pg_temp.expense(null,c,1)->'amounts' ? c),5,'an academy expense accepts each supported payout currency');
select ok(public.finance_voucher_can_attach(pg_temp.id('academy')),'academy expenses support attachments');
select public.decide_finance_expense(pg_temp.id('for-center'),true);
select public.decide_finance_expense(pg_temp.id('for-center-2'),true);
insert into results values ('academy-plan',public.pay_finance_voucher(pg_temp.id('academy')));
select is(array(select x->>'receipt_id' from jsonb_array_elements(pg_temp.f('academy-plan')->'rows') x),
  array[pg_temp.id('academy-egp')::text,pg_temp.id('academy-usd')::text],'academy uses EGP first and then its own USD');
select is(public.pay_finance_voucher(pg_temp.id('academy'),pg_temp.f('academy-plan'),array['cash'])->>'status','paid',
  'academy expense disburses from academy receipts');
select is((select count(*)::int from jsonb_array_elements(public.finance_workflows('academy-expenses')->'vouchers') x
  where x->>'id' in (pg_temp.id('academy')::text,pg_temp.id('for-center')::text)),1,'academy filter excludes center vouchers');
insert into results values ('center-plan',public.pay_finance_voucher(pg_temp.id('for-center')));
select is(pg_temp.f('center-plan')->>'funding_scope','academy','a center voucher uses academy funds by default');
select is(pg_temp.f('center-plan') #>> '{rows,0,receipt_id}',pg_temp.id('academy-usd')::text,'the center receipt is excluded from funding');
select is(public.pay_finance_voucher(pg_temp.id('for-center'),pg_temp.f('center-plan'),array['bank'])->>'paid_from_academy','true',
  'center voucher records the actual funding owner');
reset role;

select is((select remaining from public.finance_receipts where id=pg_temp.id('center-egp')),1000::numeric,
  'the cash of the suspended center is untouched');
select is((select sum(l.debit) from public.journal_lines l join public.accounts a on a.id=l.account_id
  join public.journal_entries e on e.id=l.entry_id
  where e.source_type='finance_voucher' and e.source_id=pg_temp.id('academy') and a.code='5400-EGP'),150::numeric,
  'academy expense has its own expense account');
select is(pg_temp.err($$ select private.insert_journal_entry(current_date,'EGP','صرف مباشر من خزينة موقوفة',
  jsonb_build_array(jsonb_build_object('account_id',(select id from public.accounts where code='5400-EGP'),'debit',5),
    jsonb_build_object('account_id',(pg_temp.f('center-egp')->>'account_id')::uuid,'credit',5)),null,null,'manual',null) $$),
  'invalid_state|finance_center_treasury_disabled','manual or legacy journal credits cannot bypass the freeze');

select pg_temp.login('a9000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$ select pg_temp.expense(null,'EGP',1) $$),'forbidden','a center operator cannot create an academy expense');
select is(pg_temp.err($$ select public.pay_finance_voucher(pg_temp.id('for-center')) $$),'forbidden','scoped payment rights do not grant use of academy money');
select is(pg_temp.err($$ select public.reverse_finance_voucher(pg_temp.id('for-center'),1,'سبب تجريبي') $$),'forbidden',
  'scoped reversal rights do not grant access to academy money');
select is(pg_temp.err($$ select public.set_finance_center_disbursement('c9000000-0000-0000-0000-000000000001',true) $$),'forbidden',
  'a center operator cannot enable their own cashbox');
reset role;

select pg_temp.login('a9000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.set_finance_center_disbursement('c9000000-0000-0000-0000-000000000001',true);
select is(public.reverse_finance_voucher(pg_temp.id('for-center'),1,'تصحيح الصرف المركزي')->>'paid_from_academy','true',
  'reversal restores the original academy disbursement after enabling the center');
select is(public.pay_finance_voucher(pg_temp.id('for-center'))->>'funding_scope','center','enabling a center changes new payment previews');
select is(pg_temp.err($$ select public.pay_finance_voucher(pg_temp.id('for-center'),pg_temp.f('center-plan'),array['bank']) $$),
  'conflict|finance_plan_changed','a previously confirmed central plan cannot be replayed');
select is(public.pay_finance_voucher(pg_temp.id('for-center'),
  public.pay_finance_voucher(pg_temp.id('for-center')),array['cash'])->>'paid_from_academy','false','reactivated center uses its own receipt');
select public.set_finance_center_disbursement('c9000000-0000-0000-0000-000000000001',false);
select is(public.reverse_finance_voucher(pg_temp.id('for-center'),2,'إعادة الرصيد إلى المركز')->>'paid_from_academy','false',
  'reversal still restores the original center cash when it is paused again');
select is(public.reverse_finance_voucher(pg_temp.id('academy'),1,'تصحيح مصروف الأكاديمية')->>'paid_from_academy','true',
  'academy voucher can be reversed without a center');
select is(public.reverse_finance_voucher(pg_temp.id('academy'),1,'طلب مكرر')->>'reason','تصحيح مصروف الأكاديمية',
  'a retry returns the original academy reversal');
reset role;
select is((select remaining from public.finance_receipts where id=pg_temp.id('academy-usd')),10::numeric,
  'both reversals restored the original academy USD');
select is((select remaining from public.finance_receipts where id=pg_temp.id('center-egp')),1000::numeric,
  'the paid center balance was restored without reactivating it');

select * from finish();
rollback;
