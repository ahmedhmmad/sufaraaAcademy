begin;
select no_plan();

create temp table results(key text primary key,value jsonb);
grant all on results to authenticated;
create function pg_temp.f(p_key text) returns jsonb language sql as $$ select value from results where key=p_key $$;
create function pg_temp.id(p_key text) returns uuid language sql as $$ select (pg_temp.f(p_key)->>'id')::uuid $$;
create function pg_temp.lot(p_key text) returns uuid language sql as $$
  select (pg_temp.f(p_key)->>'destination_receipt_id')::uuid
$$;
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
create function pg_temp.balance(p_account uuid) returns numeric language sql as $$
  select coalesce(sum(debit-credit),0) from public.journal_lines where account_id=p_account
$$;

insert into public.centers(id,name,code,country_code,currency,timezone) values
  ('ce000000-0000-0000-0000-000000000001','مركز العكس','RTR','EG','EGP','UTC');
insert into public.profiles(id,full_name,username,account_kind) values
  ('ae000000-0000-0000-0000-000000000001','محاسب العكس','academy.transfer.reversal','staff'),
  ('ae000000-0000-0000-0000-000000000002','محاسب المركز','academy.transfer.scoped','staff');
insert into public.user_global_roles(user_id,role) values ('ae000000-0000-0000-0000-000000000001','admin');
insert into public.user_permission_grants(user_id,permission,center_id,granted_by,reason) values
  ('ae000000-0000-0000-0000-000000000002','finance.reverse','ce000000-0000-0000-0000-000000000001',
    'ae000000-0000-0000-0000-000000000001','Treasury test');
insert into public.accounts(id,code,name,type,subtype,currency) values
  ('de000000-0000-0000-0000-000000000001','ATR-USD-A','صندوق المصدر','asset','treasury','USD'),
  ('de000000-0000-0000-0000-000000000002','ATR-USD-B','بنك الدولار','asset','bank','USD'),
  ('de000000-0000-0000-0000-000000000003','ATR-EGP','صندوق الجنيه','asset','treasury','EGP'),
  ('de000000-0000-0000-0000-000000000004','ATR-EQUITY','رصيد سابق','equity','general','USD');
insert into public.finance_fx_quotes(id,rate_date,rates,observations) values
  ('ee000000-0000-0000-0000-000000000001','2025-07-02','{"USD":1,"ILS":3,"EGP":50.12,"GBP":0.8,"EUR":0.9}','[]'),
  ('ee000000-0000-0000-0000-000000000002',current_date,'{"USD":1,"ILS":3,"EGP":60,"GBP":0.8,"EUR":0.9}','[]');

select pg_temp.login('ae000000-0000-0000-0000-000000000001');
select private.insert_journal_entry('2025-07-01','USD','رصيد غير مخصص',
  '[{"account_id":"de000000-0000-0000-0000-000000000001","debit":10},{"account_id":"de000000-0000-0000-0000-000000000004","credit":10}]',
  null,null,'manual',null);
set local role authenticated;
insert into results values ('initial',public.record_finance_opening(null,'de000000-0000-0000-0000-000000000001',
  'USD',100,'2025-07-01','equity','مرجع رصيد المصدر',gen_random_uuid()));
insert into results values ('same',public.finance_academy_transfer('de000000-0000-0000-0000-000000000001',
  'de000000-0000-0000-0000-000000000002','2025-07-02',105,'تحويل داخلي',gen_random_uuid(),105));
insert into results values ('fx',public.finance_academy_transfer('de000000-0000-0000-0000-000000000002',
  'de000000-0000-0000-0000-000000000003','2025-07-02',2.01,'تحويل بين عملتين',gen_random_uuid(),100.74,
  'ee000000-0000-0000-0000-000000000001'));
select is(pg_temp.err($$ select public.reverse_finance_academy_transfer(pg_temp.id('same'),'تحويل تابع قائم') $$),
  'invalid_state|finance_transfer_reverse_in_use','an upstream transfer cannot be reversed while a downstream transfer uses it');
select is(pg_temp.err($$ select public.reverse_finance_academy_transfer(pg_temp.id('fx'),'  ') $$),
  'validation_failed','a reason is required');
insert into results values ('voucher',public.save_finance_expense(null,'صرف من التحويل',40,'EGP',gen_random_uuid()));
select public.decide_finance_expense(pg_temp.id('voucher'),true);
select is(public.pay_finance_voucher(pg_temp.id('voucher')) #>> '{rows,0,receipt_id}',pg_temp.lot('fx')::text,
  'voucher spends the destination lot');
select public.pay_finance_voucher(pg_temp.id('voucher'),public.pay_finance_voucher(pg_temp.id('voucher')),array['cash']);
select is(pg_temp.err($$ select public.reverse_finance_academy_transfer(pg_temp.id('fx'),'تصحيح بعد الصرف') $$),
  'invalid_state|finance_transfer_reverse_in_use','a spent destination lot blocks reversal');
select is((select t->>'destination_intact' from jsonb_array_elements(public.finance_academy_transfer_data()->'transfers') t
  where t->>'id'=pg_temp.id('fx')::text),'false','the transfer list reports that the destination lot is used');
reset role;
select is((select count(*)::int from public.finance_academy_transfer_reversals
  where transfer_id in (pg_temp.id('same'),pg_temp.id('fx'))),0,'failed reversals leave no reversal record');

select pg_temp.login('ae000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$ select public.reverse_finance_academy_transfer(pg_temp.id('fx'),'اختبار الصلاحية') $$),
  'forbidden','a center-scoped reversal permission cannot reverse an academy transfer');
reset role;

select pg_temp.login('ae000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.reverse_finance_voucher(pg_temp.id('voucher'),1,'تصحيح الصرف أولًا');
select public.set_period_status(extract(year from current_date)::int,extract(month from current_date)::int,true);
select is(pg_temp.err($$ select public.reverse_finance_academy_transfer(pg_temp.id('fx'),'فترة مقفلة') $$),
  'invalid_state|period_closed','a reversal respects the current fiscal close');
reset role;
select is((select remaining from public.finance_receipts where id=pg_temp.lot('fx')),100.74::numeric,'failed posting restores the incoming lot');
select is((select remaining from public.finance_receipts where id=pg_temp.lot('same')),102.99::numeric,'failed posting leaves the original source unchanged');
update public.fiscal_periods set status='open' where country_code='ALL' and status='closed'
  and year=extract(year from current_date) and month=extract(month from current_date);

set local role authenticated;
insert into results values ('fx-reversal',public.reverse_finance_academy_transfer(pg_temp.id('fx'),'تصحيح سعر التحويل المسجل'));
select is(public.reverse_finance_academy_transfer(pg_temp.id('fx'),'إعادة إرسال الطلب')->>'id',pg_temp.id('fx-reversal')::text,
  'duplicate requests return the original reversal');
select is((select t#>>'{reversal,reason}' from jsonb_array_elements(public.finance_academy_transfer_data()->'transfers') t
  where t->>'id'=pg_temp.id('fx')::text),'تصحيح سعر التحويل المسجل','the original reason is shown');
select is((select jsonb_array_length(t#>'{reversal,entries}') from jsonb_array_elements(public.finance_academy_transfer_data()->'transfers') t
  where t->>'id'=pg_temp.id('fx')::text),2,'both reversal journal numbers are visible');
reset role;
select is(pg_temp.balance('de000000-0000-0000-0000-000000000002'),105::numeric,
  'currency reversal restores the exact original USD, despite a newer rate');
select is(pg_temp.balance('de000000-0000-0000-0000-000000000003'),0::numeric,'currency reversal debits the exact received EGP');
select ok(not exists (
  select r.currency,n.account_id,n.debit,n.credit
  from public.journal_entries r join public.journal_lines n on n.entry_id=r.id
    where r.source_type='finance_academy_transfer_reversal' and r.source_id=pg_temp.id('fx-reversal')
  except
  select e.currency,l.account_id,l.credit,l.debit
  from public.journal_entries e join public.journal_lines l on l.entry_id=e.id
    where e.source_type='finance_academy_transfer' and e.source_id=pg_temp.id('fx')
),'all reversal lines exactly mirror their original journal lines');

set local role authenticated;
insert into results values ('same-reversal',public.reverse_finance_academy_transfer(pg_temp.id('same'),'تصحيح التحويل الداخلي'));
reset role;
select is(pg_temp.balance('de000000-0000-0000-0000-000000000001'),110::numeric,'same-currency reversal restores booked and unallocated cash');
select is((select remaining from public.finance_receipts where id=pg_temp.id('initial')),100::numeric,'only the original lot amount is restored');
select is(pg_temp.balance('de000000-0000-0000-0000-000000000002'),0::numeric,'original destination no longer holds the funds');
select is((select count(*)::int from public.finance_receipts where id in (pg_temp.lot('fx'),pg_temp.lot('same')) and remaining>0),0,
  'reversed destination lots are retired and cannot fund further spending');
select is((select count(*)::int from public.finance_academy_transfer_reversals where transfer_id=pg_temp.id('fx')),1,
  'only one reversal record exists per transfer');
select is((select count(*)::int from public.journal_entries where source_type='finance_academy_transfer_reversal'
  and source_id=pg_temp.id('same-reversal')),1,'same-currency reversal posts one linked journal');
select is((select count(*)::int from public.journal_lines l join public.journal_entries e on e.id=l.entry_id
  join public.accounts a on a.id=l.account_id where e.source_type='finance_academy_transfer_reversal'
    and e.source_id in (pg_temp.id('fx-reversal'),pg_temp.id('same-reversal')) and a.type in ('income','expense')),0,
  'the reversal does not post income or expense');

set constraints all immediate;
select * from finish();
rollback;
