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
create function pg_temp.receipt(p_account uuid,p_currency text,p_amount numeric,p_center uuid default null) returns jsonb language sql as $$
  select public.record_finance_receipt(p_center := p_center,p_operation := gen_random_uuid(),p_on := '2025-08-01',
    p_amount := p_amount,p_currency := p_currency,p_method := 'cash',p_account := p_account)
$$;

insert into public.centers(id,name,code,country_code,currency,timezone) values
  ('cf000000-0000-0000-0000-000000000001','مركز الاختبار','RXR','EG','EGP','UTC');
insert into public.profiles(id,full_name,username,account_kind) values
  ('af000000-0000-0000-0000-000000000001','محاسب الإيراد','academy.income.reversal','staff'),
  ('af000000-0000-0000-0000-000000000002','محاسب مركز','academy.income.scoped','staff');
insert into public.user_global_roles(user_id,role) values ('af000000-0000-0000-0000-000000000001','admin');
insert into public.user_permission_grants(user_id,permission,center_id,granted_by,reason) values
  ('af000000-0000-0000-0000-000000000002','finance.reverse','cf000000-0000-0000-0000-000000000001',
    'af000000-0000-0000-0000-000000000001','Treasury test');
insert into public.accounts(id,code,name,type,subtype,currency,center_id) values
  ('df000000-0000-0000-0000-000000000001','AR-USD','بنك الإيراد','asset','bank','USD',null),
  ('df000000-0000-0000-0000-000000000002','AR-EGP','صندوق المصروف','asset','treasury','EGP',null),
  ('df000000-0000-0000-0000-000000000003','AR-EUR','صندوق مصدر التحويل','asset','treasury','EUR',null),
  ('df000000-0000-0000-0000-000000000004','AR-EUR-T','صندوق استقبال التحويل','asset','treasury','EUR',null),
  ('df000000-0000-0000-0000-000000000005','AR-C-EGP','صندوق مركز','asset','treasury','EGP','cf000000-0000-0000-0000-000000000001');
insert into public.finance_fx_quotes(id,rate_date,rates,observations) values
  ('ef000000-0000-0000-0000-000000000001','2025-08-01','{"USD":1,"ILS":3,"EGP":50,"GBP":0.8,"EUR":0.9}','[]');

select pg_temp.login('af000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into results values
  ('free',pg_temp.receipt('df000000-0000-0000-0000-000000000001','USD',13.14)),
  ('spent',pg_temp.receipt('df000000-0000-0000-0000-000000000002','EGP',100)),
  ('moved',pg_temp.receipt('df000000-0000-0000-0000-000000000003','EUR',25)),
  ('center',pg_temp.receipt('df000000-0000-0000-0000-000000000005','EGP',3,'cf000000-0000-0000-0000-000000000001')),
  ('opening',public.record_finance_opening(null,'df000000-0000-0000-0000-000000000004','EUR',5,'2025-08-01',
    'equity','رصيد افتتاحي',gen_random_uuid()));
select is(pg_temp.err($$ select public.reverse_finance_academy_receipt(pg_temp.id('free'),' ') $$),
  'validation_failed','reversal requires a reason');
select is(pg_temp.err($$ select public.reverse_finance_academy_receipt(pg_temp.id('center'),'إيراد مركز') $$),
  'not_found','this workflow does not reverse center revenue');
select is(pg_temp.err($$ select public.reverse_finance_academy_receipt(pg_temp.id('opening'),'عكس الافتتاح') $$),
  'not_found','an opening balance is not an academy income receipt');
select is(pg_temp.err($$ select public.reverse_journal_entry((pg_temp.f('free')->>'entry_id')::uuid,'محاولة عكس القيد مباشرة') $$),
  'invalid_state|finance_linked_entry','a generic reversal cannot bypass the receipt workflow');

insert into results values ('voucher',public.save_finance_expense(null,'مصروف من الإيراد',40,'EGP',gen_random_uuid()));
select public.decide_finance_expense(pg_temp.id('voucher'),true);
select is(public.pay_finance_voucher(pg_temp.id('voucher')) #>> '{rows,0,receipt_id}',pg_temp.id('spent')::text,'voucher uses this receipt');
select public.pay_finance_voucher(pg_temp.id('voucher'),public.pay_finance_voucher(pg_temp.id('voucher')),array['cash']);
select is(pg_temp.err($$ select public.reverse_finance_academy_receipt(pg_temp.id('spent'),'إيراد سبق صرفه') $$),
  'invalid_state|finance_receipt_reverse_used','partial spending blocks reversal');
select public.reverse_finance_voucher(pg_temp.id('voucher'),1,'إعادة الصرف إلى الدفعة');
select is(pg_temp.err($$ select public.reverse_finance_academy_receipt(pg_temp.id('spent'),'إيراد بعد رد الصرف') $$),
  'invalid_state|finance_receipt_reverse_used','the historical voucher still blocks reversal after cash has returned');

insert into results values ('transfer',public.finance_academy_transfer('df000000-0000-0000-0000-000000000003',
  'df000000-0000-0000-0000-000000000004','2025-08-01',25,'تحويل كامل للرصيد',gen_random_uuid(),25));
select is(pg_temp.err($$ select public.reverse_finance_academy_receipt(pg_temp.id('moved'),'إيراد سبق تحويله') $$),
  'invalid_state|finance_receipt_reverse_used','transferring the whole lot blocks reversal');
select public.reverse_finance_academy_transfer(pg_temp.id('transfer'),'إعادة التحويل إلى الدفعة');
select is(pg_temp.err($$ select public.reverse_finance_academy_receipt(pg_temp.id('moved'),'إيراد بعد رد التحويل') $$),
  'invalid_state|finance_receipt_reverse_used','the historical transfer still blocks reversal after cash has returned');
select is(public.finance_workflows('academy-revenue')#>>array['receipt_reversal_metadata',pg_temp.id('moved')::text,'used'],
  'true','receipt history exposes used eligibility even when the balance is restored');
reset role;

select pg_temp.login('af000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$ select public.reverse_finance_academy_receipt(pg_temp.id('free'),'سبب مركز') $$),
  'forbidden','center-scoped reversal permission cannot act on academy income');
reset role;

select pg_temp.login('af000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.set_period_status(extract(year from current_date)::int,extract(month from current_date)::int,true);
select is(pg_temp.err($$ select public.reverse_finance_academy_receipt(pg_temp.id('free'),'فترة محاسبية مقفلة') $$),
  'invalid_state|period_closed','current fiscal close blocks reversal');
reset role;
select is((select remaining from public.finance_receipts where id=pg_temp.id('free')),13.14::numeric,
  'a failed reversal leaves the entire original lot');
select is((select count(*)::int from public.finance_academy_receipt_reversals
  where receipt_id in (pg_temp.id('free'),pg_temp.id('spent'),pg_temp.id('moved'))),0,'failed reversals leave no correction record');
update public.fiscal_periods set status='open' where country_code='ALL' and year=extract(year from current_date)
  and month=extract(month from current_date);

set local role authenticated;
insert into results values ('reverse',public.reverse_finance_academy_receipt(pg_temp.id('free'),'تصحيح إيراد مكرر بالخطأ'));
select is(public.reverse_finance_academy_receipt(pg_temp.id('free'),'إعادة إرسال الطلب')->>'id',pg_temp.id('reverse')::text,
  'a duplicate request returns the first correction');
select is(public.finance_workflows('academy-revenue')#>>array['receipt_reversal_metadata',pg_temp.id('free')::text,'reversal','reason'],
  'تصحيح إيراد مكرر بالخطأ','the reversal reason remains visible on the original receipt');
select is(pg_temp.err($$ select public.record_finance_receipt(p_center:=null,p_id:=pg_temp.id('free'),
  p_quote:='ef000000-0000-0000-0000-000000000001') $$),'invalid_state|finance_receipt_reversed',
  'a reversed receipt cannot update its historical rate');
reset role;

select is((select remaining from public.finance_receipts where id=pg_temp.id('free')),0::numeric,'reversed receipt cannot fund spending');
select is((select coalesce(sum(debit-credit),0) from public.journal_lines where account_id='df000000-0000-0000-0000-000000000001'),
  0::numeric,'the exact amount is deducted from the original bank account');
select is((select count(*)::int from public.journal_entries where source_type='finance_academy_receipt_reversal'
  and source_id=pg_temp.id('reverse') and reverses_id=(pg_temp.f('free')->>'entry_id')::uuid),1,'one reversing journal links to the original');
select is((select sum(l.debit) from public.journal_lines l join public.journal_entries e on e.id=l.entry_id
  join public.accounts a on a.id=l.account_id where e.source_type='finance_academy_receipt_reversal'
    and e.source_id=pg_temp.id('reverse') and a.code='4300-USD'),13.14::numeric,'the reversal cancels the original academy income');
set constraints all immediate;
select * from finish();
rollback;
