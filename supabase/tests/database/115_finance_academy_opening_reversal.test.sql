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
create function pg_temp.opening(p_account uuid,p_currency text,p_amount numeric,p_mode text,p_center uuid default null) returns jsonb
language sql as $$
  select public.record_finance_opening(p_center,p_account,p_currency,p_amount,'2025-09-01',
    p_mode,'محضر افتتاح',gen_random_uuid())
$$;

insert into public.centers(id,name,code,country_code,currency,timezone) values
  ('c1100000-0000-0000-0000-000000000001','مركز اختبار الافتتاح','ORV','EG','EGP','UTC');
insert into public.profiles(id,full_name,username,account_kind) values
  ('a1100000-0000-0000-0000-000000000001','محاسب الافتتاح','academy.opening.reversal','staff'),
  ('a1100000-0000-0000-0000-000000000002','محاسب المركز','academy.opening.reverse.scoped','staff');
insert into public.user_global_roles(user_id,role) values ('a1100000-0000-0000-0000-000000000001','admin');
insert into public.user_permission_grants(user_id,permission,center_id,granted_by,reason) values
  ('a1100000-0000-0000-0000-000000000002','finance.reverse','c1100000-0000-0000-0000-000000000001',
    'a1100000-0000-0000-0000-000000000001','Treasury test');
insert into public.accounts(id,code,name,type,subtype,currency,center_id) values
  ('d1100000-0000-0000-0000-000000000001','OR-ILS','صندوق افتتاح مقيّد','asset','bank','ILS',null),
  ('d1100000-0000-0000-0000-000000000002','OR-USD','صندوق افتتاح غير مقيّد','asset','treasury','USD',null),
  ('d1100000-0000-0000-0000-000000000003','OR-EGP','صندوق مصروف الافتتاح','asset','treasury','EGP',null),
  ('d1100000-0000-0000-0000-000000000004','OR-EUR','صندوق تحويل الافتتاح','asset','treasury','EUR',null),
  ('d1100000-0000-0000-0000-000000000005','OR-EUR-T','صندوق مستلم','asset','treasury','EUR',null),
  ('d1100000-0000-0000-0000-000000000006','OR-EQUITY','رصيد سابق','equity','general','ILS',null),
  ('d1100000-0000-0000-0000-000000000007','OR-CENTER','صندوق مركز','asset','treasury','EGP','c1100000-0000-0000-0000-000000000001');
insert into public.finance_fx_quotes(id,rate_date,rates,observations) values
  ('e1100000-0000-0000-0000-000000000001','2025-09-01','{"USD":1,"ILS":3,"EGP":50,"GBP":0.8,"EUR":0.9}','[]');

select pg_temp.login('a1100000-0000-0000-0000-000000000001');
select private.insert_journal_entry('2025-09-01','ILS','الرصيد المثبت مسبقًا',
  '[{"account_id":"d1100000-0000-0000-0000-000000000001","debit":120},{"account_id":"d1100000-0000-0000-0000-000000000006","credit":120}]',
  null,null,'manual',null);
set local role authenticated;
insert into results values
  ('existing',pg_temp.opening('d1100000-0000-0000-0000-000000000001','ILS',80,'existing')),
  ('equity',pg_temp.opening('d1100000-0000-0000-0000-000000000002','USD',70,'equity')),
  ('spent',pg_temp.opening('d1100000-0000-0000-0000-000000000003','EGP',100,'equity')),
  ('moved',pg_temp.opening('d1100000-0000-0000-0000-000000000004','EUR',50,'equity')),
  ('center',pg_temp.opening('d1100000-0000-0000-0000-000000000007','EGP',10,'equity','c1100000-0000-0000-0000-000000000001'));
select is(pg_temp.err($$ select public.reverse_finance_academy_opening(pg_temp.id('equity'),' ') $$),
  'validation_failed','a reason is required');
select is(pg_temp.err($$ select public.reverse_finance_academy_opening(pg_temp.id('center'),'افتتاح المركز') $$),
  'not_found','the academy workflow does not reverse a center opening');
select is(pg_temp.err($$ select public.reverse_journal_entry((pg_temp.f('equity')->>'entry_id')::uuid,'عكس القيد مباشرة') $$),
  'invalid_state|finance_linked_entry','journal-only reversal cannot bypass the opening workflow');

insert into results values ('voucher',public.save_finance_expense(null,'مصروف من الافتتاح',40,'EGP',gen_random_uuid()));
select public.decide_finance_expense(pg_temp.id('voucher'),true);
select is(public.pay_finance_voucher(pg_temp.id('voucher')) #>> '{rows,0,receipt_id}',pg_temp.id('spent')::text,
  'the voucher uses the opening lot');
select public.pay_finance_voucher(pg_temp.id('voucher'),public.pay_finance_voucher(pg_temp.id('voucher')),array['cash']);
select is(pg_temp.err($$ select public.reverse_finance_academy_opening(pg_temp.id('spent'),'عكس بعد الصرف') $$),
  'invalid_state|finance_receipt_reverse_used','prior spending blocks reversal');
select public.reverse_finance_voucher(pg_temp.id('voucher'),1,'إعادة الصرف');
select is(pg_temp.err($$ select public.reverse_finance_academy_opening(pg_temp.id('spent'),'عكس بعد رد الصرف') $$),
  'invalid_state|finance_receipt_reverse_used','spending history blocks reversal after the lot is restored');
insert into results values ('transfer',public.finance_academy_transfer('d1100000-0000-0000-0000-000000000004',
  'd1100000-0000-0000-0000-000000000005','2025-09-01',50,'تحويل رصيد الافتتاح',gen_random_uuid(),50));
select is(pg_temp.err($$ select public.reverse_finance_academy_opening(pg_temp.id('moved'),'عكس بعد التحويل') $$),
  'invalid_state|finance_receipt_reverse_used','prior transfer blocks reversal');
select public.reverse_finance_academy_transfer(pg_temp.id('transfer'),'إعادة التحويل');
select is(pg_temp.err($$ select public.reverse_finance_academy_opening(pg_temp.id('moved'),'عكس بعد رد التحويل') $$),
  'invalid_state|finance_receipt_reverse_used','transfer history blocks reversal after the lot is restored');
reset role;

select pg_temp.login('a1100000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$ select public.reverse_finance_academy_opening(pg_temp.id('existing'),'صلاحية محلية') $$),
  'forbidden','center-scoped reversal permission cannot reverse an academy opening');
reset role;

select pg_temp.login('a1100000-0000-0000-0000-000000000001');
set local role authenticated;
select public.set_period_status(extract(year from current_date)::int,extract(month from current_date)::int,true);
select is(pg_temp.err($$ select public.reverse_finance_academy_opening(pg_temp.id('equity'),'فترة مُقفلة') $$),
  'invalid_state|period_closed','a journal-backed reversal obeys the fiscal close');
insert into results values ('reverse-existing',public.reverse_finance_academy_opening(pg_temp.id('existing'),'تصحيح تخصيص الرصيد'));
select is(public.reverse_finance_academy_opening(pg_temp.id('existing'),'طلب مكرر')->>'id',pg_temp.id('reverse-existing')::text,
  'retry returns the original reversal even when no journal was posted');
select is(public.finance_workflows('academy-revenue')#>array['receipt_reversal_metadata',pg_temp.id('existing')::text,'reversal','entries'],
  '[]'::jsonb,'the screen identifies an opening released without a journal');
reset role;
select is((select remaining from public.finance_receipts where id=pg_temp.id('equity')),70::numeric,
  'failed posting rolls back the reservation and reversal');
select is((select sum(debit-credit) from public.journal_lines where account_id='d1100000-0000-0000-0000-000000000001'),
  120::numeric,'releasing an existing opening leaves the underlying cash balance intact');
select is((select count(*)::int from public.journal_entries where source_type='finance_academy_receipt_reversal'
  and source_id=pg_temp.id('reverse-existing')),0,'releasing an existing opening posts no journal');
update public.fiscal_periods set status='open' where country_code='ALL' and year=extract(year from current_date)
  and month=extract(month from current_date);

set local role authenticated;
insert into results values ('reverse-equity',public.reverse_finance_academy_opening(pg_temp.id('equity'),'تصحيح محضر الافتتاح'));
select is(public.finance_workflows('academy-revenue')#>>array['receipt_reversal_metadata',pg_temp.id('equity')::text,'reversal','reason'],
  'تصحيح محضر الافتتاح','the original opening row retains the reversal reason');
select is(pg_temp.err($$ select public.record_finance_receipt(p_center:=null,p_id:=pg_temp.id('equity'),
  p_quote:='e1100000-0000-0000-0000-000000000001') $$),'invalid_state|finance_receipt_reversed',
  'a reversed opening cannot be priced later');
reset role;
select is((select count(*)::int from public.journal_entries where source_type='finance_academy_receipt_reversal'
  and source_id=pg_temp.id('reverse-equity') and reverses_id=(pg_temp.f('equity')->>'entry_id')::uuid),1,
  'the equity reversal posts one journal linked to its original');
select is((select sum(l.debit) from public.journal_lines l join public.journal_entries e on e.id=l.entry_id
  join public.accounts a on a.id=l.account_id where e.source_type='finance_academy_receipt_reversal'
    and e.source_id=pg_temp.id('reverse-equity') and a.code='3000-USD'),70::numeric,'the reversing journal debits the original equity');
select is((select sum(debit-credit) from public.journal_lines where account_id='d1100000-0000-0000-0000-000000000002'),
  0::numeric,'journal-backed reversal removes the exact amount from the original treasury');

set local role authenticated;
select is(pg_temp.opening('d1100000-0000-0000-0000-000000000001','ILS',65,'existing')->>'amount','65.00',
  'the corrected allocation can be registered in the same cashbox');
select is(pg_temp.opening('d1100000-0000-0000-0000-000000000002','USD',55,'equity')->>'amount','55.00',
  'the corrected equity opening can be registered in the same cashbox');
select is(pg_temp.err($$ select pg_temp.opening('d1100000-0000-0000-0000-000000000002','USD',12,'equity') $$),
  'duplicate|finance_opening_duplicate','only one unreversed opening for an academy cashbox is allowed');
reset role;
set constraints all immediate;
select * from finish();
rollback;
