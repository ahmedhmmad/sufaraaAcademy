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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end),'');
end
$$;

insert into public.centers(id,name,code,country_code,currency,timezone) values
  ('c0000000-0000-0000-0000-00000000000a','مركز اختبار العكس','REV','EG','EGP','UTC');
-- Exercise local funding after center disbursements have been enabled.
update public.centers set finance_disbursement_enabled=true where code in ('REV');

insert into public.profiles(id,full_name,username,account_kind) values
  ('a0000000-0000-0000-0000-000000000001','مدير المالية','reversal.admin','staff'),
  ('a0000000-0000-0000-0000-000000000002','مشرف المركز','reversal.center','staff'),
  ('a0000000-0000-0000-0000-000000000003','معلم المركز','reversal.teacher','staff'),
  ('a0000000-0000-0000-0000-000000000004','المشرف العام','reversal.general','staff');
insert into public.user_global_roles(user_id,role) values
  ('a0000000-0000-0000-0000-000000000001','admin'),
  ('a0000000-0000-0000-0000-000000000004','general_supervisor');
insert into public.center_memberships(user_id,center_id,role) values
  ('a0000000-0000-0000-0000-000000000002','c0000000-0000-0000-0000-00000000000a','center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003','c0000000-0000-0000-0000-00000000000a','teacher');
insert into public.accounts(id,code,name,type,subtype,currency,center_id) values
  ('d0000000-0000-0000-0000-000000000001','REV-USD','صندوق الدولار','asset','bank','USD','c0000000-0000-0000-0000-00000000000a');
insert into public.finance_fx_quotes(id,rate_date,rates,observations) values
  ('e0000000-0000-0000-0000-000000000001','2025-01-29','{"USD":1,"ILS":"5.12","EGP":"51.2","GBP":0.8,"EUR":0.9}','[]');
create temp table results(key text primary key,value jsonb) on commit drop;
grant all on results to authenticated,service_role;
create function pg_temp.result(p_key text) returns jsonb language sql as $$ select value from results where key=p_key $$;
create function pg_temp.id(p_key text) returns uuid language sql as $$ select (pg_temp.result(p_key)->>'id')::uuid $$;
create function pg_temp.pay(p_id uuid) returns jsonb language sql as $$
  select public.pay_finance_voucher(p_id,public.pay_finance_voucher(p_id),array['cash'])
$$;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into results values ('egp',public.record_finance_receipt(
  p_center := 'c0000000-0000-0000-0000-00000000000a',p_operation := gen_random_uuid(),p_on := '2025-01-29',
  p_amount := 100,p_currency := 'EGP',p_method := 'cash',p_quote := 'e0000000-0000-0000-0000-000000000001'));
insert into results values ('usd',public.record_finance_opening(
  'c0000000-0000-0000-0000-00000000000a','d0000000-0000-0000-0000-000000000001','USD',50,'2025-01-29',
  'equity','محضر اختبار الرصيد الافتتاحي',gen_random_uuid(),'e0000000-0000-0000-0000-000000000001'));
insert into results values ('legacy',public.save_finance_expense(
  'c0000000-0000-0000-0000-00000000000a','مصروف قبل الترقية',300,'EGP',gen_random_uuid()));
select public.decide_finance_expense(pg_temp.id('legacy'),true);
select ok(not has_function_privilege('authenticated','private.pay_finance_voucher_core(uuid,jsonb,text[])','EXECUTE'),
  'authenticated users cannot bypass the attempt check by calling the core');
reset role;
-- Simulate a voucher disbursed before the migration, when it had no payment attempt marker.
select private.pay_finance_voucher_core(pg_temp.id('legacy'),private.pay_finance_voucher_core(pg_temp.id('legacy'),null,null),array['cash']);
select is((select payment_attempt from public.finance_vouchers where id=pg_temp.id('legacy')),0,'old paid voucher has attempt zero');
select is((select remaining from public.finance_receipts where id=pg_temp.id('usd')),46.09::numeric,'original foreign debit includes rounding');
insert into results select 'old-entry',to_jsonb(j) from public.journal_entries j
  where j.source_id=pg_temp.id('legacy') and j.source_type='finance_voucher' order by number limit 1;

set local role authenticated;
select is(pg_temp.err($$ select public.reverse_journal_entry(pg_temp.id('old-entry'),'محاولة عكس قيد منفرد') $$),
  'invalid_state|finance_linked_entry','a voucher leg cannot be individually reversed');
select is(pg_temp.err($$ select public.reverse_finance_voucher(pg_temp.id('legacy'),0,' ') $$),
  'validation_failed','reversal requires a meaningful reason');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(pg_temp.err($$ select public.reverse_finance_voucher(pg_temp.id('legacy'),0,'رفض دون صلاحية') $$),'forbidden','reversal is server-authorized');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
insert into public.fiscal_periods(country_code,year,month,status)
  values ('ALL',extract(year from current_date),extract(month from current_date),'closed');
set local role authenticated;
select is(pg_temp.err($$ select public.reverse_finance_voucher(pg_temp.id('legacy'),0,'اختبار الفترة المقفلة') $$),
  'invalid_state|period_closed','reversal obeys the closing period');
reset role;
delete from public.fiscal_periods where country_code='ALL' and year=extract(year from current_date) and month=extract(month from current_date);
select is((select remaining from public.finance_receipts where id=pg_temp.id('usd')),46.09::numeric,'failed reversal keeps original balances');
select is((select count(*)::int from public.finance_voucher_reversals where voucher_id=pg_temp.id('legacy')),0,'failed reversal saves no history');

set local role authenticated;
insert into results values ('undo',public.reverse_finance_voucher(pg_temp.id('legacy'),0,'  تصحيح دفعة قديمة  '));
select is(pg_temp.result('undo')->>'reason','تصحيح دفعة قديمة','audited reason is stored');
select is((public.reverse_finance_voucher(pg_temp.id('legacy'),0,'إعادة الطلب')->>'id')::uuid,pg_temp.id('undo'),
  'retry returns the original reversal');
select is(jsonb_array_length(public.finance_workflows('expenses')->'voucher_metadata'->pg_temp.id('legacy')::text->'reversals'),
  1,'authorized finance screen exposes one reversal history item');
reset role;
select is((select status from public.finance_vouchers where id=pg_temp.id('legacy')),'approved','voucher is ready for a corrected payout');
select is((select remaining from public.finance_receipts where id=pg_temp.id('egp')),100::numeric,'EGP returned to the exact receipt');
select is((select remaining from public.finance_receipts where id=pg_temp.id('usd')),50::numeric,'USD returned to the opening lot including rounding');
select is((select sum(debit-credit) from public.journal_lines where account_id='d0000000-0000-0000-0000-000000000001'),
  50::numeric,'original USD cashbox ledger is restored');
select is((select count(*)::int from public.journal_entries where source_type='finance_voucher_reversal' and source_id=pg_temp.id('undo')),
  3,'one linked reversing entry per existing original leg');
select ok(not exists (
  select 1 from public.journal_entries r join public.journal_lines l on l.entry_id=r.id
    left join public.journal_lines o on o.entry_id=r.reverses_id and o.account_id=l.account_id and o.debit=l.credit and o.credit=l.debit
    where r.source_type='finance_voucher_reversal' and r.source_id=pg_temp.id('undo') and o.id is null
),'reversal swaps the original debit and credit on every ledger account');

set local role authenticated;
insert into results values ('plan',public.pay_finance_voucher(pg_temp.id('legacy')));
select is(public.pay_finance_voucher(pg_temp.id('legacy'),pg_temp.result('plan'),array['bank'])->>'payment_attempt',
  '1','corrected payment gets its own attempt');
select is((public.reverse_finance_voucher(pg_temp.id('legacy'),0,'إعادة الطلب القديم')->>'id')::uuid,pg_temp.id('undo'),
  'replay of the old reversal never reverses a later payment');
select is(public.pay_finance_voucher(pg_temp.id('legacy'),pg_temp.result('plan'),array['bank'])->>'status','paid',
  'retry of the current payment does not charge again');
insert into results values ('undo2',public.reverse_finance_voucher(pg_temp.id('legacy'),1,'تصحيح الصرف الجديد'));
select is(pg_temp.err($$ select public.pay_finance_voucher(pg_temp.id('legacy'),pg_temp.result('plan'),array['bank']) $$),
  'conflict|finance_plan_changed','old confirmation cannot spend again after reversal');
reset role;
select is((select remaining from public.finance_receipts where id=pg_temp.id('usd')),50::numeric,'new attempt also restores the original currency exactly');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
insert into results values ('request',public.create_request(p_center := 'c0000000-0000-0000-0000-00000000000a',
  p_title := 'شراء مصاحف للاختبار',p_items := '[{"name":"مصحف","quantity":1,"unit_price":25}]',p_currency := 'EGP'));
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.decide_request(pg_temp.id('request'),'approved');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.decide_request(pg_temp.id('request'),'approved');
select public.start_request_execution(pg_temp.id('request'));
reset role;
insert into results select 'purchase',to_jsonb(v) from public.finance_vouchers v where request_id=pg_temp.id('request');
set local role authenticated;
select is(pg_temp.pay(pg_temp.id('purchase'))->>'status','awaiting_invoice','purchase awaits invoice after payment');
select is(public.finance_invoice_attempt(pg_temp.id('request')),1,'upload form is tied to its current attempt');
reset role;
set local role service_role;
insert into results values ('invoice',public.store_finance_invoice_for_payment(pg_temp.id('request'),1,
  'a0000000-0000-0000-0000-000000000001','aal2','33333333-3333-3333-3333-333333333333.pdf','فاتورة سابقة.pdf',123,'application/pdf'));
reset role;
set local role authenticated;
insert into results values ('purchase-undo',public.reverse_finance_voucher(pg_temp.id('purchase'),1,'تصحيح حوالة الشراء'));
reset role;
select is((select status from public.requests where id=pg_temp.id('request')),'in_execution','completed purchase returns to execution');
select is((select action from public.request_events where request_id=pg_temp.id('request') and action='payment_reversed'),
  'payment_reversed','request has a visible reversal event');
select is((select invoice_id from public.finance_voucher_reversals where id=pg_temp.id('purchase-undo')),
  pg_temp.id('invoice'),'prior invoice stays on the historical payment');
select ok(exists (select 1 from public.request_attachments where id=pg_temp.id('invoice')),'previous attachment stays on the request');
set local role authenticated;
select is(pg_temp.pay(pg_temp.id('purchase'))->>'payment_attempt','2','purchase may be repaid as a new attempt');
select is(public.finance_invoice_attempt(pg_temp.id('request')),2,'new payment needs its own invoice');
reset role;
set local role service_role;
select is(pg_temp.err($$ select public.store_finance_invoice_for_payment(pg_temp.id('request'),1,
  'a0000000-0000-0000-0000-000000000001','aal2','44444444-4444-4444-4444-444444444444.pdf','فاتورة قديمة.pdf',123,'application/pdf') $$),
  'conflict|finance_invoice_payment_changed','stale invoice cannot be attached to the corrected payment');
reset role;
set local role authenticated;
select public.reverse_finance_voucher(pg_temp.id('purchase'),2,'عكس شراء قبل إرفاق الفاتورة');
reset role;
select is((select remaining from public.finance_receipts where id=pg_temp.id('egp')),100::numeric,'purchase reversal before invoice returns the funds');

insert into public.pay_lines(id,center_id,user_id,payee_name,section,amount,currency,frequency,start_month) values
  ('b0000000-0000-0000-0000-000000000001','c0000000-0000-0000-0000-00000000000a','a0000000-0000-0000-0000-000000000003',
    'معلم المركز','hifz',10,'EGP','monthly','2025-01-01');
set local role authenticated;
select public.finance_payroll_action('c0000000-0000-0000-0000-00000000000a','2025-04-01','prepare');
select public.finance_payroll_action('c0000000-0000-0000-0000-00000000000a','2025-04-01','submit',1);
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
insert into results values ('book',public.finance_payroll_action('c0000000-0000-0000-0000-00000000000a','2025-04-01','approve',2));
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select pg_temp.pay((pg_temp.result('book')->>'voucher_id')::uuid);
select public.reverse_finance_voucher((pg_temp.result('book')->>'voucher_id')::uuid,1,'تصحيح دفعة رواتب');
reset role;
select is((select status from public.finance_payroll where id=pg_temp.id('book')),'approved','original approved book stays approved');
select is((select status from public.finance_vouchers where id=(pg_temp.result('book')->>'voucher_id')::uuid),
  'approved','salary payment is ready for a new payment');
select is((select count(*)::int from public.journal_entries j where j.source_type='finance_payroll'
    and j.source_id=(pg_temp.result('book')->>'voucher_id')::uuid
    and not exists (select 1 from public.journal_entries r where r.reverses_id=j.id)),1,
  'accrual remains posted while only the payment is reversed');
select is((select remaining from public.finance_receipts where id=pg_temp.id('egp')),100::numeric,'payroll reversal restores the original lot');

set local role authenticated;
select pg_temp.pay(pg_temp.id('legacy'));
reset role;
update public.accounts set active=false where code='5300-EGP';
set local role authenticated;
select is(pg_temp.err($$ select public.reverse_finance_voucher(pg_temp.id('legacy'),2,'تحقق من التراجع الكامل') $$),
  'not_found','inactive original ledger account causes a checked failure');
reset role;
select is((select remaining from public.finance_receipts where id=pg_temp.id('usd')),46.09::numeric,'late error rolls back restoring the balance');
select is((select count(*)::int from public.finance_voucher_reversals where voucher_id=pg_temp.id('legacy')),2,
  'late error leaves no reversal record');
select is((select status from public.finance_vouchers where id=pg_temp.id('legacy')),'paid',
  'late error leaves payment state unchanged');

set constraints all immediate;
select * from finish();
rollback;
